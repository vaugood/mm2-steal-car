-- Modtown Madness 2: cars that burn and go bang, shots that clear the
-- street, and jumping out of a moving car (gta-boom branch).
--
-- 1. Shot panic (boomPanic): a shot of yours makes the people within
--    boomPanicRadius m of the muzzle dive, turn and run or throw their arms
--    up (peddodge.startle, with the odds of B.reaction), and one car near
--    you honk. At most every boomPanicEvery s.
-- 2. Traffic and police cars (boomTraffic): one you have already stopped or
--    wrecked can be aimed at again, after everything else (gun.lua).
--    boomHitsTraffic / boomHitsCop more hits set it on fire: the driver gets
--    out and runs, boomFuse s later it explodes. A traffic car is on rails
--    and can't be thrown, so it's hidden then (as a stolen one is) and one of
--    the mod's own cars of the same model and paint (what the cars you leave
--    behind are) is thrown up in its place and stays as a burnt-out wreck.
-- 3. Your own car (boomOwn): at full damage it burns, boomOwnFuse s with a
--    countdown on line 1, and explodes. The game's own answer to full damage
--    is to stop the car (one frame at full is enough) and mend it 3 s later:
--    the damage is held just under full, and the mending undone, so it still
--    drives while it burns (after that stop, if the game was first). Not on a
--    mission, a job or a chase (D.exempt). Lying on the roof never starts a
--    fire, only full damage does.
-- 4. Bailing out (boomBail): E in a car faster than maxExitSpeed is a jump
--    out with the stock dive, along the way the car goes and off to one
--    side; it costs health by speed and never the last of it. The car rolls
--    on. The slow exit (exitCar in main.lua) is as it was.
--
-- A blast doesn't set anything else on fire (no chains).
--
-- For others:
--   B.blast(pos, opts)  a blast at pos. opts (all optional): what ("other"),
--                       byPlayer (then it's the crime "explosion"),
--                       radius (boomRadius)
--   B.listen(name, fn)  or B.listen(fn): fn{ pos, what = "traffic" / "cop" /
--                       "own" / opts.what, byPlayer, index }, until the level's
--                       end. byPlayer: you shot it (your own car: false)
--   B.burning()         how many cars burn now (nil: none), and the s left
--                       of your own car's fuse (nil: it doesn't burn)
--
-- main.lua calls init, attach (level start) and update (every frame);
-- gun.lua shot() and more() / moreHit().

local B = {}

local cfg, log, D = nil, function() end, {}
local S = nil
local node, ptx, rule = nil, nil, nil  -- (kept for good, as gun.lua's)
local snd = nil
local listeners = {}

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

function B.reset()
  S = { t = 0, fires = {}, extra = {}, dead = {}, shells = {}, honked = {}, own = nil, ownDead = false, ownWas = false,
        calmTill = 0, switches = nil, panicAt = -99, roll = nil,
        stats = { panics = 0, startled = 0, honks = 0, fires = 0, blasts = 0, bails = 0, refused = 0, shells = 0, out = 0 } }
end

-- deps: see main.lua's onStateBegin
function B.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  listeners = {}
  if cfg.crimes and cfg.boomCrime then cfg.crimes.explosion = cfg.boomCrime end
  B.reset()
end

function B.listen(name, fn)
  if type(name) == "function" then name, fn = tostring(name), name end
  listeners[name] = fn
end

local function hud(text, secs, kind, now) D.hud(text, secs, kind or "info", "boom", now) end
-- (chatter: only when line 1 is free)
local function chat(text, secs) if not D.lineBusy() then hud(text, secs) end end

-------------------------------------------------------------------------------
-- fire and smoke
-------------------------------------------------------------------------------
local RULE = { "Velocity", "VelocityVar", "Life", "LifeVar", "Mass", "MassVar", "Drag", "DragVar", "Damp", "DampVar", "Radius",
               "RadiusVar", "DRadius", "DRadiusVar", "DAlpha", "DAlphaVar", "DRotation", "DRotationVar", "TexFrameStart",
               "TexFrameEnd", "Gravity", "Height", "Intensity", "BirthFlags" }

-- o: n, pos, spread, vel, velVar, life, r, grow, fade, col, clear (m from the
-- camera: nearer, nothing: smoke round the camera made the screen black)
local function puff(o)
  local ok, err = pcall(function()
    local eye = Player.CamView.CurrentCamera:GetMatrix():GetRow(3)
    if o.pos:Dist(eye) < o.clear then S.kept = (S.kept or 0) + 1; return end
    if not ptx then
      ptx = asParticles()
      ptx:Init(200, 2, 2)
      ptx:SetTexture("fxpt8")
    end
    if not rule then
      rule = asBirthRule()
      local g = vehCarDamage.EngineSmokeRule
      for _, k in ipairs(RULE) do rule[k] = g[k] end
      -- (picture 0: once a car near full damage has smoked, the game's rule
      -- has 2, black smoke, and the fire was black)
      rule.DAlphaVar, rule.TexFrameStart, rule.TexFrameEnd = 0, 0, 0
    end
    rule.Position, rule.PositionVar = o.pos, v(o.spread, o.spread * 0.5, o.spread)
    local d = o.drift
    rule.Velocity, rule.VelocityVar = v(d and d.x or 0, o.vel, d and d.z or 0), v(o.velVar, o.velVar * 0.6, o.velVar)
    rule.Life, rule.LifeVar = o.life, o.life * 0.25
    rule.Radius, rule.RadiusVar, rule.DRadius = o.r, o.r * 0.3, o.grow
    rule.DAlpha, rule.Gravity, rule.Color = o.fade, o.gravity or 0, o.col
    ptx:Blast(o.n, rule)
  end)
  if not ok and not S.err then S.err = tostring(err); log("boom: particle error %s", S.err) end
end

local ORANGE, YELLOW, SOOT
local function flames(p, big, drift, tall)  -- (drift: along with a moving car; tall: seen over the roof from behind)
  puff({ n = big and 3 or 1, pos = p, spread = 0.7, vel = tall and 4 or 3.4, velVar = 0.8, life = 0.6, r = tall and 1.1 or 0.8, grow = -0.004, fade = -5, drift = drift,
         col = math.random() < 0.35 and YELLOW or ORANGE, clear = cfg.boomFlameClear or 3 })
end
local function soot(p)
  puff({ n = 1, pos = v(p.x, p.y + 0.9, p.z), spread = 0.4, vel = 2.4, velVar = 0.5, life = 1.8, r = 0.9, grow = 0.02, fade = -2,
         col = SOOT, clear = cfg.gunSmokeClear or 9 })
end
-- (near the camera, as your own car's is, a smaller one: else it fills the screen)
local function fireball(p)
  local up = v(p.x, p.y + 1.0, p.z)
  local ok, eye = pcall(function() return Player.CamView.CurrentCamera:GetMatrix():GetRow(3) end)
  local k = ok and clamp(eye:Dist(up) / 12, 0.45, 1) or 1
  local clear = cfg.boomFlameClear or 3
  puff({ n = 14, pos = up, spread = 0.8 * k, vel = 3, velVar = 4 * k, life = 0.5, r = 2.6 * k, grow = 0.08 * k, fade = -8, col = YELLOW, clear = clear })
  puff({ n = 60, pos = up, spread = 1.4 * k, vel = 6 * k, velVar = 9 * k, life = 1.0, r = 1.6 * k, grow = 0.04 * k, fade = -4, col = ORANGE, clear = clear })
  puff({ n = 22, pos = v(p.x, p.y + 2.0, p.z), spread = 1.4, vel = 4, velVar = 3, life = 2.6, r = 1.8, grow = 0.03, fade = -2, col = SOOT,
         clear = 12 })
end

local function draw()
  if not ptx or ptx.NumActive <= 0 then return end
  rglWorldIdentity()
  local blend = rglEnableDisable(RGL_BLEND, true)
  ptx:Cull()
  rglEnableDisable(RGL_BLEND, blend)
end
B.draw = draw

-- (a wave loaded in the middle of the game froze it once: docs/lua-api-notes.md)
local function loadSound()
  snd = nil
  if not cfg.boomSound then return end
  local ok, err = pcall(function()
    local s = AudSoundBase(AudSoundBase.Get2DFlags(), 2)
    if s:Load(cfg.boomSound, 0) then snd = s end
  end)
  log("boom: sound %s: %s", tostring(cfg.boomSound), ok and (snd and "loaded" or "not there") or tostring(err))
end

function B.attach()
  if Game == nil or cfg.boom == false then return end
  ORANGE, YELLOW, SOOT = Vector4(1, 0.45, 0.05, 1), Vector4(1, 0.85, 0.35, 1), Vector4(0.12, 0.12, 0.12, 1)
  if ptx then pcall(function() ptx:Reset() end) end
  if node == nil then
    node = luaNode("modtownBoom")
    node.AutoDeclareCullable = true
    node.Cull = function()
      local ok, err = pcall(B.draw)
      if not ok and not B.lastError then B.lastError = tostring(err); log("boom draw error: %s", B.lastError) end
    end
  end
  Game:AddChild(node)
  loadSound()
end

-------------------------------------------------------------------------------
-- 1. a shot of yours
-------------------------------------------------------------------------------
-- what a pedestrian d m from the noise does: "run" (turned round first if it
-- walks towards it), "dive" or "brace" (arms up)
function B.reaction(d)
  local r = math.random()
  if d < 10 then return r < 0.45 and "dive" or r < 0.8 and "run" or "brace" end
  return r < 0.65 and "run" or r < 0.9 and "brace" or "dive"
end

-- one car near you honks: tried every frame for a while, as a car can only
-- when the game has given it a voice (most have none at any moment)
local function honk(p)
  local near = {}
  for _, i in ipairs(D.nearTraffic(p, 25) or {}) do
    local amb = AIMAP:Vehicle(i)
    if amb and D.live(amb) and not S.dead["traffic" .. i] and S.t - (S.honked[i] or -99) > 8 then
      local d = amb:GetMatrix():GetRow(3):Dist(p)
      if d < (cfg.boomPanicHorn or 25) then near[#near + 1] = { i = i, d = d, amb = amb } end
    end
  end
  table.sort(near, function(a, b) return a.d < b.d end)
  for _, c in ipairs(near) do
    local ok, played = pcall(function() return c.amb:PlayAvoidanceHorn() end)
    if ok and played then
      S.honked[c.i], S.honkTill = S.t, nil
      S.stats.honks, S.stats.honker = S.stats.honks + 1, c.i
      return
    end
  end
end

-- gun.lua: you fired from `from`
function B.shot(from)
  if not S or cfg.boom == false or not cfg.boomPanic then return end
  if S.t - S.panicAt < (cfg.boomPanicEvery or 1.5) then return end
  S.panicAt = S.t
  S.stats.panics = S.stats.panics + 1
  S.stats.startled = S.stats.startled + (D.startle(from, cfg.boomPanicRadius or 30, 10, cfg.boomPanicMax or 10, 0.6, B.reaction) or 0)
  S.honkTill = S.t + 1.2
end

-------------------------------------------------------------------------------
-- 2. cars on fire
-------------------------------------------------------------------------------
-- a car's matrix now; nil: gone (put somewhere else, repaired, far off)
local function matrixOf(f)
  local m
  if f.kind == "own" then m = Player.Car.Instance:GetMatrix()
  elseif f.kind == "parked" then
    if not D.isParked(f.entry) then return nil end
    m = f.entry.car:GetICS():GetMatrix()
  elseif f.kind == "cop" then
    local cop = AIMAP:Police(f.i)
    if not (cop and cop.Car) or D.stolen()[f.i] or not cop.IsDamagedOut then return nil end
    m = cop.Car.Instance:GetMatrix()
  else
    local amb = AIMAP:Vehicle(f.i)
    if not amb or not D.live(amb) then return nil end
    m = amb:GetMatrix()
  end
  local p = m:GetRow(3)
  if f.pos and p:Dist(f.pos) > 25 then return nil end
  f.pos = p
  return m
end

-- the game's own smoke from a car this damaged is drawn over the fire, thick
-- and black: none while it burns and for the fireball (soot() smokes then)
local function clearSmoke(f)
  if B.testSmoke or f.kind == "traffic" or f.dead and f.smoke < (cfg.boomSmoke or 20) - 1.5 then return end
  local car = f.kind == "own" and Player.Car or f.kind == "parked" and f.entry.car or AIMAP:Police(f.i).Car
  local own = car.CarDamage.EngineSmokeParticles
  if own then own:Reset() end
end

local function speedOf(kind, i)
  if kind == "cop" then local w = AIMAP:Police(i).Car:GetICS().Velocity; return math.sqrt(w.x * w.x + w.z * w.z) end
  return AIMAP:Vehicle(i).Speed or 0
end

-- gun.lua: is a car you have stopped (wrecked) still worth a shot?
function B.more(kind, i)
  if not S or cfg.boom == false or not cfg.boomTraffic then return false end
  return not S.dead[kind .. i] and speedOf(kind, i) < 1
end

local function driverOut(f, m)
  local ok, err = pcall(function() D.driverOut(f.kind, f.i, m) end)
  if not ok then log("boom: driver error %s", tostring(err)) end
end

local function ignite(kind, i, m)
  local f = { kind = kind, i = i, left = cfg.boomFuse or 4, wait = 0, pos = m:GetRow(3) }
  S.fires[#S.fires + 1] = f
  S.dead[kind .. i] = f
  S.stats.fires = S.stats.fires + 1
  log("boom: %s #%d on fire, %.1f s", kind, i, f.left)
  driverOut(f, m)
  if f.pos:Dist(D.playerPos()) < (cfg.boomRadius or 10) * 1.5 and D.wanted() == 0 then chat("It's going to blow!", 2.0) end
  return f
end

-- gun.lua: one more hit on such a car
function B.moreHit(kind, i)
  local k = kind .. i
  local e = S.extra[k]
  local m = matrixOf({ kind = kind, i = i })
  if not m then return end
  local p = m:GetRow(3)
  if not e or p:Dist(e.pos) > 25 then e = { n = 0 }; S.extra[k] = e end  -- (another car under the same number)
  e.n, e.pos = e.n + 1, p
  if e.n >= (kind == "cop" and cfg.boomHitsCop or cfg.boomHitsTraffic or 4) then S.extra[k] = nil; ignite(kind, i, m) end
end

-- can't be got into: burning or burnt out
function B.hot(kind, i)
  if not S or cfg.boom == false then return false end
  if kind == "own" then return S.ownDead or S.own ~= nil end
  return S.dead[kind .. (i or "")] ~= nil
end

-- E next to such a car, and no other: why not
function B.toast(pos)
  if not S or cfg.boom == false then return nil end
  local function near(p) return p and flat(p, pos) < 4.5 and math.abs(p.y - pos.y) < 2.5 end
  for _, f in ipairs(S.fires) do if not f.dead and near(f.pos) then return "It's on fire!" end end
  if S.ownDead and near(Player.Car.Instance:GetMatrix():GetRow(3)) then return "This one is toast" end
  for _, e in ipairs(S.shells) do if D.isParked(e) and near(e.car:GetICS():GetPosition()) then return "This one is toast" end end
  for _, f in pairs(S.dead) do if near(f.pos) then return "This one is toast" end end
  return nil
end

function B.burning()
  if not S or #S.fires == 0 then return nil end
  return #S.fires, S.own and S.own.left or nil
end

-------------------------------------------------------------------------------
-- the blast
-------------------------------------------------------------------------------
-- a car of the mod's or the police thrown away from p
local function shove(ics, p, radius, most)
  local q = ics:GetPosition()
  local dx, dz = q.x - p.x, q.z - p.z
  local d = math.sqrt(dx * dx + dz * dz)
  if d > radius or math.abs(q.y - p.y) > 4 then return nil end
  if d < 0.1 then dx, dz, d = 1, 0, 1 end
  local k = most * (1 - d / radius)
  local w = ics.Velocity
  ics.Velocity = v(w.x + dx / d * k, w.y + k * 0.6, w.z + dz / d * k)
  return k / most
end

function B.blast(pos, opts)
  if not S then return end
  opts = opts or {}
  local radius = opts.radius or cfg.boomRadius or 10
  local here = D.playerPos()
  local d = pos:Dist(here)
  S.stats.blasts = S.stats.blasts + 1
  S.lastBlast = { pos = pos, what = opts.what, d = d, at = S.t }
  log("boom: %s at %.1f, %.1f, %.1f, %.1f m from you", tostring(opts.what), pos.x, pos.y, pos.z, d)
  fireball(pos)
  if snd then pcall(function() snd:PlayOnce((cfg.boomVolume or 1) * clamp(1.1 - d / 120, 0.2, 1), 1.0) end) end
  -- people: the near ones dive, the rest run
  D.startle(pos, radius * 2.5, radius * 1.2, 12, 0.3, function(q) return q < radius * 1.2 and "dive" or "run" end)
  -- cars: yours, the ones left behind, the police
  local most = cfg.boomPush or 6
  for _, e in ipairs(D.parked()) do if e ~= opts.skip and not e.driver and not e.keep then shove(e.car:GetICS(), pos, radius, most) end end
  D.eachCop(function(i, cop) if not (opts.what == "cop" and opts.index == i) then shove(cop.Car:GetICS(), pos, radius, most) end end)
  local onFoot = D.onFoot()
  if opts.what ~= "own" then
    -- (you in it: gently, crashes are blamed on you by the jolt)
    local k = shove(Player.Car:GetICS(), pos, radius, onFoot and most or math.min(most, 2.5))
    if k and not onFoot and not D.exempt() then
      local dmg = Player.Car.CarDamage
      local room = dmg.MaxDamage * (cfg.boomCarMax or 0.9) - dmg.DamageAmount
      if room > 0 then dmg:AddDamage(math.min(room, dmg.MaxDamage * (cfg.boomCarHurt or 0.25) * k)) end
    end
  end
  if onFoot and d < radius and math.abs(pos.y - here.y) < 3 then
    -- on foot: thrown away from it; only right beside it can it finish you
    local close = d < 2
    local hurt = close and (cfg.boomHurtClose or 70) or (cfg.boomHurt or 45) * (1 - (d - 2) / math.max(1, radius - 2))
    if not close then hurt = math.min(hurt, D.health() - 5) end
    local l = math.max(0.1, flat(here, pos))
    D.blastFoot(math.floor(math.max(0, hurt)), v((here.x - pos.x) / l, 0, (here.z - pos.z) / l), 2 + 3.5 * (1 - d / radius))
  end
  if opts.byPlayer then D.crime("explosion", pos) end
  local now = {}  -- (a copy: fn may add or drop listeners)
  for name, fn in pairs(listeners) do now[name] = fn end
  for name, fn in pairs(now) do
    local ok, err = pcall(fn, { pos = pos, what = opts.what or "other", byPlayer = opts.byPlayer == true, index = opts.index })
    if not ok then log("boom: listener '%s' error: %s", name, tostring(err)) end
  end
end

-- a stand-in is a new car: it looks like a wreck only with a wreck's damage
local function ruin(car) car.CarDamage:AddDamage(car.CarDamage.MaxDamage) end

-- up it goes, turning over
local function throw(ics, m)
  local back, right = m:GetRow(2), m:GetRow(0)
  local s = math.random() < 0.5 and -1 or 1
  local up = cfg.boomThrow or 7
  ics.Velocity = v(right.x * s, up, right.z * s)
  local w = cfg.boomSpin or 3.6
  ics.AngVelocity = v(back.x * w * s, 0.6 * s, back.z * w * s)
end

-- the burnt-out wreck a traffic car leaves: one of the mod's own cars thrown
-- up in its place; nil: no room for one, or not a model that can be made
local function shell(f, m)
  local amb = AIMAP:Vehicle(f.i)
  local name = D.modelOf(amb)
  if not name or not D.canDrive(name) then return nil end
  for k = #S.shells, 1, -1 do if not D.isParked(S.shells[k]) then table.remove(S.shells, k) end end
  local list = D.parked()
  while #S.shells > 0 and (#S.shells >= (cfg.boomShells or 2) or D.leftCars() >= cfg.maxParkedCars) do
    D.removeParked(table.remove(S.shells, 1))
  end
  if D.leftCars() >= cfg.maxParkedCars then return nil end  -- (the cars you left stay)
  local variant = amb.Instance.Variant
  amb.Instance.Flags = 0
  local e = D.parkCar(name, variant, m)
  e.burnt = true
  -- (first in the list: the first to go when you leave one more car)
  for k, q in ipairs(list) do if q == e then table.remove(list, k); table.insert(list, 1, e) break end end
  ruin(e.car)
  throw(e.car:GetICS(), m)
  S.shells[#S.shells + 1] = e
  S.stats.shells = S.stats.shells + 1
  return e
end

local function explode(f, m)
  local p = m:GetRow(3)
  local inIt = f.kind == "own" and not D.onFoot()
  local what = f.kind == "parked" and "own" or f.kind
  f.dead, f.left, f.smoke = true, nil, cfg.boomSmoke or 20
  if f.kind == "traffic" then
    local copy = D.copyMatrix(m)
    local ok, e = pcall(shell, f, copy)
    if not ok then log("boom: shell error %s", tostring(e)); e = nil end
    if e then S.dead["traffic" .. f.i] = nil; f.kind, f.entry = "parked", e end
  elseif f.kind == "cop" then throw(AIMAP:Police(f.i).Car:GetICS(), m)
  elseif f.kind == "own" then
    S.own, S.ownDead, S.roll = nil, true, nil
    throw(Player.Car:GetICS(), m)
  elseif f.entry then
    ruin(f.entry.car)
    throw(f.entry.car:GetICS(), m)
    S.shells[#S.shells + 1] = f.entry
  end
  B.blast(p, { what = what, byPlayer = what ~= "own", index = f.i, skip = f.entry })
  if inIt then D.waste() end
end

-------------------------------------------------------------------------------
-- 3. your own car
-------------------------------------------------------------------------------
local function putOut(why)
  if not S.own then return end
  for k, f in ipairs(S.fires) do if f == S.own then table.remove(S.fires, k) break end end
  S.own = nil
  S.stats.out = S.stats.out + 1
  log("boom: your car's fire is out (%s)", why)
end

local function updateOwn(dt)
  if not cfg.boomOwn then return end
  local sw = D.switches()
  if S.switches ~= sw then  -- (another car: a fresh one)
    if S.switches then
      putOut("another car")
      S.ownDead, S.calmTill = false, S.t + (cfg.boomOwnCalm or 5)
      for k = #S.fires, 1, -1 do if S.fires[k].kind == "own" then table.remove(S.fires, k) end end
    end
    S.switches = sw
  end
  local dmg = Player.Car.CarDamage
  local max = dmg.MaxDamage
  if S.ownDead then
    -- (held under full: the game would stop it and mend it in 3.5 s)
    dmg.DamageAmount = max * 0.98
    return
  end
  local share = max > 0 and dmg.DamageAmount / max or 0
  if S.own then
    if D.busted() then return putOut("respawn") end
    if D.exempt() then return putOut("a job") end
    if share < 0.9 then
      -- (the game's own mending comes once, 2.5 to 3.5 s after the full damage)
      local since = S.t - S.own.fullAt
      if D.repairs() ~= S.own.repairs or since < 2 or since > 4.5 then hud("Fire's out", 1.5, "event"); return putOut("repaired") end
      dmg:AddDamage(max * 0.98)
      log("boom: mended by the game after %.1f s: burning on", since)
    elseif share >= 0.99 then dmg.DamageAmount = max * 0.98; S.own.fullAt = S.t end
    local n = math.ceil(S.own.left)
    if n ~= S.own.said and n > 0 then
      S.own.said = n
      if not D.onFoot() then hud(string.format("On fire! Get out: %d", n), 1.1, "event", true)
      elseif S.own.pos:Dist(D.playerPos()) < 25 then hud(string.format("Get clear: %d", n), 1.1, "event", true) end
    end
    return
  end
  if share < 1 or S.t < S.calmTill or D.busted() or D.exempt() then return end
  dmg.DamageAmount = max * 0.98
  local f = { kind = "own", left = cfg.boomOwnFuse or 6, wait = 0, fullAt = S.t, repairs = D.repairs() }
  S.own = f
  S.fires[#S.fires + 1] = f
  S.stats.fires = S.stats.fires + 1
  matrixOf(f)
  log("boom: your car is on fire, %.0f s", f.left)
end

-- main.lua: the car you were in was left as `entry` for another one
function B.left(entry)
  if not S or cfg.boom == false or not entry then return end
  local f = S.own
  if f then f.kind, f.entry, entry.burnt, S.own = "parked", entry, true, nil end  -- (it burns on)
  if S.ownDead then
    entry.burnt = true
    ruin(entry.car)
    S.shells[#S.shells + 1] = entry
    for _, q in ipairs(S.fires) do if q.kind == "own" then q.kind, q.entry = "parked", entry end end
  end
end

function B.onReset()
  if not S then return end
  putOut("reset")
  S.ownDead, S.roll, S.calmTill = false, nil, S.t + (cfg.boomOwnCalm or 5)
  for k = #S.fires, 1, -1 do if S.fires[k].kind == "own" then table.remove(S.fires, k) end end
end

-------------------------------------------------------------------------------
-- 4. bailing out
-------------------------------------------------------------------------------
-- how far from `from` along `dir` (up to dist) you can slide: walls, steps,
-- edges, water, cars; ox, oz: the way out from the car, 0.7 m more on that side
local function slideRoom(from, dir, dist, ox, oz)
  local p, done = from, 0
  while done < dist do
    local k = math.min(1, dist - done)
    local a = v(p.x, p.y + 0.8, p.z)
    local q = v(p.x + dir.x * k, p.y + 0.8, p.z + dir.z * k)
    if PHYS:Collide(a, v(q.x + dir.x * 0.5, q.y, q.z + dir.z * 0.5)) then break end
    local g = PHYS:Collide(q, v(q.x, q.y - 1.6, q.z))
    if not g then break end
    local n = v(q.x, g.Point.y, q.z)
    if D.wet(n) then break end
    local e = PHYS:Collide(v(q.x + ox * 0.7, q.y, q.z + oz * 0.7), v(q.x + ox * 0.7, q.y - 1.6, q.z + oz * 0.7))
    if not e or D.wet(e.Point) then break end
    p, done = n, done + k
  end
  return math.min(done, D.clearOfCars(from, dir, done)), p
end

-- E in a car going `speed`: { spot, dir, dist, hurt, side }, or nil and what
-- to say
function B.bailPlan(speed)
  if not S or cfg.boom == false or not cfg.boomBail then return nil end
  local function no(text, why)
    S.stats.refused, S.lastRefused = S.stats.refused + 1, why
    log("bail: no (%s)", why)
    return nil, text
  end
  if speed > (cfg.bailMax or 45) then return no("Slow down first", "too fast") end
  local m = Player.Car.Instance:GetMatrix()
  local c, up, right = m:GetRow(3), m:GetRow(1), m:GetRow(0)
  if up.y < 0.7 then return no("Not upside down", "tipped over") end
  local under = PHYS:Collide(v(c.x, c.y + 0.5, c.z), v(c.x, c.y - 1.8, c.z))
  if not under then return no("Land first", "in the air") end
  local w = Player.Car:GetICS().Velocity
  local vl = math.max(0.1, math.sqrt(w.x * w.x + w.z * w.z))
  local fx, fz = w.x / vl, w.z / vl
  local rl = math.max(0.1, math.sqrt(right.x * right.x + right.z * right.z))
  local half = Player.Car.CarSim.Size.x / 2
  local off = math.max(cfg.exitSideOffset or 2.2, half + 1.1)
  local why = {}
  for _, s in ipairs({ D.driverSide(), -D.driverSide() }) do
    local ox, oz = right.x / rl * s, right.z / rl * s
    local name = s < 0 and "left" or "right"
    local tries = #why
    local base = v(c.x, under.Point.y + 0.8, c.z)
    local spot = v(c.x + ox * off, under.Point.y, c.z + oz * off)
    local g = PHYS:Collide(v(spot.x, spot.y + 0.8, spot.z), v(spot.x, spot.y - 1.2, spot.z))
    local safe = cfg.bailSafe ~= false  -- (false: tests, nothing is looked at)
    if not safe then g = { Point = spot } end
    if not safe then -- (go)
    elseif fx * ox + fz * oz > 0.35 then why[#why + 1] = name .. ": the car slides that way"
    elseif PHYS:Collide(base, v(spot.x + ox * 0.5, base.y, spot.z + oz * 0.5)) then why[#why + 1] = name .. ": wall"
    elseif not g then why[#why + 1] = name .. ": no ground"
    elseif D.wet(g.Point) then why[#why + 1] = name .. ": water"
    elseif D.carAt(spot, 0.6) then why[#why + 1] = name .. ": a car"
    end
    if #why == tries then
      -- along with the car, bailAside m off its way
      local dist = clamp(speed * (cfg.bailSlide or 0.5), cfg.diveDistance or 4.4, cfg.bailSlideMax or 14)
      local lat = math.min(cfg.bailAside or 2.5, dist * 0.7)
      local along = math.sqrt(dist * dist - lat * lat)
      local dir = v((fx * along + ox * lat) / dist, 0, (fz * along + oz * lat) / dist)
      local l = math.sqrt(dir.x * dir.x + dir.z * dir.z)
      dir = v(dir.x / l, 0, dir.z / l)
      spot = v(spot.x, g.Point.y + 0.05, spot.z)
      local room = safe and slideRoom(spot, dir, dist, ox, oz) or dist
      if room >= (cfg.bailRoom or 2.5) then
        local hurt = math.floor(clamp((speed - (cfg.bailHurtFrom or 5)) * (cfg.bailHurtPer or 1.5), 0, cfg.bailHurtMax or 50))
        local door = half + (cfg.bailFlyOut or 0.3)
        return { spot = spot, door = v(c.x + ox * door, spot.y, c.z + oz * door), dir = dir, dist = math.min(dist, room), hurt = hurt, side = name, speed = speed,
                 heading = math.atan(fx, fz) }
      end
      why[#why + 1] = string.format("%s: %.1f m of room", name, room)
    end
  end
  return no("No room to jump out", table.concat(why, "; "))
end

-- main.lua: you're out; the car goes on by itself
function B.bailed(plan)
  S.stats.bails = S.stats.bails + 1
  S.lastBail = plan
  S.roll = { s = plan.speed, till = S.t + 8 }
  log("bail: out at %.1f m/s on the %s, %.1f m, %.0f health", plan.speed, plan.side, plan.dist, plan.hurt)
end

-- (parked, the car has its brakes on: its speed is kept up from here till it
-- has run out or hit something)
local function updateRoll(dt)
  local r = S.roll
  if not r then return end
  local ics = Player.Car:GetICS()
  local w = ics.Velocity
  local s = math.sqrt(w.x * w.x + w.z * w.z)
  local want = r.s - (cfg.bailDrag or 4) * dt
  if not D.onFoot() or D.busted() or S.t > r.till or want < 1 or s < r.s - (cfg.bailBump or 4) then
    log("bail: the car stops rolling at %.1f m/s (%.1f wanted)", s, want)
    S.roll = nil
    return
  end
  r.s = want
  if s > 0.1 and s < want then ics.Velocity = v(w.x / s * want, w.y, w.z / s * want) end
end

-------------------------------------------------------------------------------
-- every frame, whatever state you're in
-------------------------------------------------------------------------------
function B.update(dt)
  if not S or cfg.boom == false then return end
  S.t = S.t + dt
  updateOwn(dt)
  updateRoll(dt)
  if S.honkTill then
    if S.t > S.honkTill then S.honkTill = nil else honk(D.playerPos()) end
  end
  local here = #S.fires > 0 and D.playerPos()
  for k = #S.fires, 1, -1 do
    local f = S.fires[k]
    local m = matrixOf(f)
    local far = m and f.pos:Dist(here)
    if not m and f == S.own then putOut("the car was moved")
    elseif not m or (far > (cfg.gunForget or 200) and f.kind ~= "own") then
      table.remove(S.fires, k)
      if not f.dead then log("boom: %s #%s gone, no blast", f.kind, tostring(f.i)) end
      if f.i and S.dead[f.kind .. f.i] == f and not m then S.dead[f.kind .. f.i] = nil end
    else
      pcall(clearSmoke, f)
      f.wait = f.wait - dt
      if f.wait <= 0 then
        f.wait = 0.06
        if far < 150 then
          local back = m:GetRow(2)
          -- (another's car: near the roof, or it hides the fire from behind)
          local tall = f.kind ~= "own"
          local z, high = tall and 0.7 or 1.5, tall and 1.3 or 0.9
          local p = v(f.pos.x - back.x * z, f.pos.y + high - back.y * z, f.pos.z - back.z * z)
          local l = f.last
          f.last = { x = p.x, z = p.z, t = S.t }
          local w = l and S.t - l.t
          local drift = w and w > 0 and w < 0.5 and v((p.x - l.x) / w * 0.9, 0, (p.z - l.z) / w * 0.9) or nil
          -- (burnt out: smoke, and flames for the first few seconds)
          if not f.dead or f.smoke > (cfg.boomSmoke or 20) - 6 then flames(p, not f.dead, drift, tall) end
          f.odd = not f.odd
          if f.odd then soot(p) end
        end
      end
      if f.dead then
        f.smoke = f.smoke - dt
        if f.smoke <= 0 then table.remove(S.fires, k) end
      else
        f.left = f.left - dt
        if f.left <= 0 then explode(f, m) end
      end
    end
  end
  -- burnt-out ones the game has mended or moved are cars again; so is a
  -- traffic car gunForget m off: gun.lua lets go of it there and it drives on
  if next(S.dead) then
    S.checkIn = (S.checkIn or 0) - dt
    if S.checkIn <= 0 then
      S.checkIn = 0.5
      local me = D.playerPos()
      for k, f in pairs(S.dead) do
        if not matrixOf(f) or f.kind == "traffic" and f.pos:Dist(me) > (cfg.gunForget or 200) then S.dead[k] = nil end
      end
    end
  end
  if ptx and ptx.NumActive > 0 then ptx:Update() end
end

-- tests
function B.state() return S end
function B.sound()
  return { loaded = snd ~= nil, play = function(x) snd:PlayOnce(x, 1.0) end, playing = function() return snd.IsPlaying end }
end
function B.rule() return rule end
function B.particles() return ptx and ptx.NumActive or 0 end

return B
