-- Modtown Madness 2: shooting from the car (shooting branch, a small test).
--
-- F draws the gun: a crosshair comes up. F again (or held) fires. The
-- crosshair sits on the nearest car in front of you, within gunCone degrees
-- of the way you're going (red: on a car, nothing in between), else straight
-- ahead (white). A traffic car smokes after gunSmokeHits hits and rolls to a
-- stop after gunStopHits; a police car takes the game's own damage and is
-- wrecked after gunCopHits. The gun goes away after gunAway s without a
-- shot, and on getting out. A shot a cop sees is a crime ("shooting"),
-- hitting a police car always is ("cop_shot").
-- Left Ctrl held (gunBackKey): the camera looks back over your car and the
-- gun aims behind you, at police cars only.
-- Pedestrians near and well in front are aimed at too, when no car is a
-- better target: one hit knocks them down (their own stock dive, then they
-- get up and walk on, peddodge.lua) and those round them dive or cower.
--
-- On foot (footgun.lua, the `foot` below) it works the same way, with an
-- officer on foot as a target too and no looking back.
-- For missions: G.onHit(name, fn) is told of every hit, G.prefer(kind, i)
-- marks a target the crosshair goes to first.
--
-- No C++: the crosshair, the tracer and the muzzle flash are drawn with the
-- hook's vgl calls from a luaNode's Cull; sparks and smoke are the player
-- car's own (CarDamage.Sparks, .EngineSmokeParticles) set off elsewhere.

local G = {}

local cfg, log, D = nil, function() end, {}
local node, rule, ptx = nil, nil, nil
local S = nil
local lookBack
local mark, listeners = nil, {}  -- (missions': a target to prefer, who is told of hits)
local look, camTarget = nil, nil  -- (looking back: what to put back; the camera's target)

local function v(x, y, z) return Vector3(x, y, z) end

function G.reset()
  S = { t = 0, out = false, idle = 0, cool = 0, scanIn = 0, hurt = {}, copSmoke = {}, shots = 0, hits = 0, stopped = 0, cops = 0, peds = 0, back = 0, drawn = 0 }
end

function G.init(config, logger, deps)
  look = nil  -- (a new level: its cameras are new too)
  cfg, log, D = config, logger or log, deps or {}
  mark, listeners = nil, {}
  G.reset()
end

-- Missions: fn(hit) is called for every shot that hits, until onHit(name, nil)
-- or the level's end (register in your init, which runs after gun.lua's).
-- hit = { kind = "traffic" / "cop" / "ped" / "officer" (a cop on foot),
--   index = its AIMAP index (officer: his car's; "quarry", quarry.lua's car: 0), pos = where it was hit,
--   done = traffic stopped / police car wrecked / person down by this hit,
--   hits = hits on that traffic car so far, onFoot = you were on foot }
function G.onHit(name, fn) listeners[name] = fn end

-- A target the crosshair goes to first, in the car and on foot, while it's in
-- range and in front of you: prefer("traffic" or "cop", index); prefer(nil):
-- none. Dropped once it's stopped or wrecked and at the level's end; a
-- traffic index is another car once the game reuses it, so take it back
-- when your car is gone.
function G.prefer(kind, i) mark = kind and { kind = kind, i = i } or nil end
function G.preferred() return mark end

local function tell(t, p, done, hits)
  if done and mark and mark.kind == t.kind and mark.i == t.i then mark = nil end
  local now = {}  -- (a copy: fn may add or drop listeners, a mission's next stage)
  for name, fn in pairs(listeners) do now[name] = fn end
  for name, fn in pairs(now) do
    local ok, err = pcall(fn, { kind = t.kind, index = t.i, pos = p, done = done == true, hits = hits, onFoot = S.foot ~= nil })
    if not ok then log("gun: onHit '%s' error: %s", tostring(name), tostring(err)) end
  end
end

-- (boom.lua) a car already stopped or wrecked can still be shot at: a few
-- more hits and it burns
local function more(kind, i) return D.more ~= nil and D.more(kind, i) end

-- where the shots leave from and the way the car points
local function muzzle()
  local m = Player.Car.Instance:GetMatrix()
  local c, back, up, right = m:GetRow(3), m:GetRow(2), m:GetRow(1), m:GetRow(0)
  local h, side = cfg.gunHeight or 0.9, cfg.gunSide or -0.9
  return v(c.x + up.x * h + right.x * side, c.y + up.y * h + right.y * side, c.z + up.z * h + right.z * side),
         v(-back.x, -back.y, -back.z)
end

local function along(a, d, k) return v(a.x + d.x * k, a.y + d.y * k, a.z + d.z * k) end

-- a target's aim point now; nil when it's gone
local function aimAt(t)
  local m
  if t.kind == "clerk" then
    local p = S.foot and S.foot.room and S.foot.room.gunTarget()
    return p and v(p.x, p.y + 1.35, p.z) or nil
  elseif t.kind == "extra" then
    local p = G.extra and G.extra.pos()
    return p and v(p.x, p.y + 1.0, p.z) or nil
  elseif t.kind == "ped" then
    local ped = AIMAP:Pedestrian(t.i)
    if not ped or ped.State ~= 0 or D.pedDown(t.i) then return nil end
    local p = ped.Position
    if t.pos and p:Dist(t.pos) > 10 then return nil end  -- (the game put it somewhere else)
    t.pos = p
    return v(p.x, p.y + 1.0, p.z)
  elseif t.kind == "officer" then
    local p, i = nil, nil
    if S.foot then p, i = S.foot.officer() end
    return p and i == t.i and v(p.x, p.y + 1.1, p.z) or nil
  elseif t.kind == "quarry" then
    m = D.quarry.matrix()
    if not m then return nil end
  elseif t.kind == "cop" then
    local cop = AIMAP:Police(t.i)
    if not (cop and cop.Car) or D.stolen()[t.i] or cop.IsDamagedOut and not more("cop", t.i) then return nil end
    m = cop.Car.Instance:GetMatrix()
  else
    local amb = AIMAP:Vehicle(t.i)
    if not amb or not D.live(amb) then return nil end
    m = amb:GetMatrix()
  end
  local p = m:GetRow(3)
  return v(p.x, p.y + (cfg.gunAimHeight or 0.6), p.z)
end

-- (feel) the middle of the picture is on it: `m` a car's matrix, nil: somebody
-- standing at `p`. (The cones go by its middle: near a car you could aim at its
-- door or its wing and shoot through it.)
local function inSight(p, m)
  local f = S.foot
  if not (f and f.eye) then return false end
  local b, r = m and m:GetRow(2), m and 0.75 or 0.3
  for k = -2, 2 do
    local x, y, z
    if m then x, y, z = p.x + b.x * k * 0.8, p.y + b.y * k * 0.8 + 0.2, p.z + b.z * k * 0.8
    else x, y, z = p.x, p.y + 0.9 + k * 0.35, p.z end
    x, y, z = x - f.eye.x, y - f.eye.y, z - f.eye.z
    local t = x * f.look.x + y * f.look.y + z * f.look.z
    if t > 0 and x * x + y * y + z * z - t * t < r * r then return true end
  end
  return false
end

-- how good a target `p` is from `from` facing `fwd` (nil: out of the cone);
-- the angle is taken level, so hills don't matter
local function score(p, from, fwd, range, cone, seen, m)
  local dx, dz = p.x - from.x, p.z - from.z
  local d = math.sqrt(dx * dx + dz * dz)
  range, cone = range or cfg.gunRange, cone or cfg.gunCone
  if d < (S.foot and 0.6 or 2) or d > range then return nil end
  local l = math.sqrt(fwd.x * fwd.x + fwd.z * fwd.z)
  if l < 0.1 then return nil end
  local c = (dx * fwd.x + dz * fwd.z) / (d * l)
  if S.foot and S.foot.point then  -- (feel: aimed with the mouse, up and down count too)
    local dy = p.y + 0.9 - from.y
    c = (dx * fwd.x + dy * fwd.y + dz * fwd.z) / math.sqrt(d * d + dy * dy)
  end
  local off = math.deg(math.acos(math.max(-1, math.min(1, c))))
  if seen and inSight(p, m) then off = 0 end
  if off > cone then return nil end
  return d / range + off / cone, d
end

-- fn(i) for each index in `list`, or 0 to n - 1 without one
local function each(list, n, fn)
  if list then for _, i in ipairs(list) do fn(i) end return end
  for i = 0, n - 1 do fn(i) end
end

-- the car you're after (quarry.lua) anywhere on that side of you: nothing else is aimed at
-- (further off than quarryAimRange, or just out of the cone, the shots hit the traffic,
-- people and cops there: stars). `cone` 180: near you at all
local function after(from, fwd, cone)
  if not D.quarry then return false end
  local m, stopped = D.quarry.guard()
  return m ~= nil and score(m:GetRow(3), from, fwd, cfg.quarryShotFree or 120, stopped and 180 or cone or 90) ~= nil
end

local function scan(from, fwd, back)
  local cands, foot = {}, S.foot
  local range, cone = nil, nil  -- (nil: the car's)
  if foot then range, cone = cfg.footGunRange, foot.cone or cfg.footGunCone end
  local pedCone = foot and (foot.pedCone or cfg.footGunPedCone) or cfg.gunPedCone
  if foot and foot.room then  -- (in the store: nobody but the clerk, whatever goes on in the street)
    local p, wide = foot.room.gunTarget(), cfg.storeRobCone or 12
    return p and (foot.faces(p, wide) or score(p, from, fwd, range, math.max(pedCone, wide), true)) and { kind = "clerk", i = 0 } or nil
  end
  local function add(kind, i, p, range, cone, more, m)
    local s, d = score(p, from, fwd, range, cone, true, m)
    if not s then return end
    s = s + (more or 0)
    local cur = S.target
    if cur and cur.kind == kind and cur.i == i then s = s - (cfg.gunStick or 0.3) end
    if mark and mark.kind == kind and mark.i == i then s = s - (cfg.gunMarkFirst or 3) end
    cands[#cands + 1] = { kind = kind, i = i, s = s, d = d }
  end
  local only, qm = after(from, fwd), D.quarry and D.quarry.matrix()
  each(not only and foot and foot.traffic or nil, (back or only) and 0 or AIMAP.NumAmbientVehicles, function(i)
    local h = S.hurt[i]
    local done = h and h.stop  -- (one you've stopped comes last, till it burns: boom.lua)
    if not (done and not more("traffic", i)) and not (D.quarry and D.quarry.isTraffic(i)) then
      local amb = AIMAP:Vehicle(i)
      if amb and D.live(amb) then
        local m = amb:GetMatrix()
        add("traffic", i, m:GetRow(3), range, cone, done and cfg.boomAimLast, m)
      end
    end
  end)
  for i = 0, only and -1 or AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    local out = cop and cop.Car and cop.IsDamagedOut
    if cop and cop.Car and not D.stolen()[i] and (not out or more("cop", i)) then
      local m = cop.Car.Instance:GetMatrix()
      add("cop", i, m:GetRow(3), range, back and cfg.gunBackCone or cone, out and cfg.boomAimLast or -(cfg.gunCopFirst or 0.3), m)
    end
  end
  if foot and not only then
    local p, i = foot.officer()
    if p then add("officer", i, p, range, cone, -cfg.footGunOfficerFirst) end
  end
  local e = not only and not back and G.extra and G.extra.pos()  -- (somebody of streetlife.lua's: { pos(), hit(from) })
  if e then add("extra", 0, e, foot and cfg.footGunPedRange or cfg.gunPedRange, pedCone, -0.3) end
  if qm then add("quarry", 0, qm:GetRow(3), cfg.quarryAimRange, back and cfg.gunBackCone or cone, -(cfg.quarryAimFirst or 0.8), qm) end
  if cfg.gunPeds and not back and not only and D.pedsOk() then
    each(foot and foot.peds, AIMAP.NumPedestrians, function(i)
      local ped = AIMAP:Pedestrian(i)
      if ped and ped.State == 0 and not D.pedDown(i) then
        add("ped", i, ped.Position, foot and cfg.footGunPedRange or cfg.gunPedRange, pedCone, cfg.gunPedLast)
      end
    end)
  end
  table.sort(cands, function(a, b) return a.s < b.s end)
  for k = 1, math.min(3, #cands) do
    local p = aimAt(cands[k])
    if p and D.lineClear(from, p) then return cands[k] end
  end
  return nil
end

local function wreck(i, amb, h)
  h.stop = true
  h.cap = math.max(0, amb.Speed or 0)
  S.stopped = S.stopped + 1
  S.target = nil
  log("gun: traffic #%d stopped after %d hits", i, h.hits)
end

local function hit(t, p, from)
  if t.kind == "traffic" and S.hurt[t.i] and S.hurt[t.i].stop or t.kind == "cop" and AIMAP:Police(t.i).IsDamagedOut then
    pcall(function() Player.Car.CarDamage.Sparks:RadialBlast(cfg.gunSparks or 12, p, v(0, 2, 0)) end)
    if t.kind == "cop" then D.crime("shooting", p) end
    D.moreHit(t.kind, t.i)
    return
  end
  S.hits = S.hits + 1
  if t.kind == "extra" then
    S.target = nil
    if G.extra then G.extra.hit(from) end
    tell(t, p, true)
    return
  end
  if t.kind == "ped" then
    S.peds, S.target = S.peds + 1, nil
    local down = D.knockPed(t.i, p, from)
    log("gun: ped #%d hit (%s)", t.i, down and "down" or "not down")
    D.crime("ped_shot", p)
    tell(t, p, down)
    return
  end
  if t.kind == "officer" then
    S.officers, S.target = (S.officers or 0) + 1, nil
    local down = S.foot.shootOfficer(p.x - from.x, p.z - from.z)
    log("gun: officer of cop #%d hit (%s)", t.i, down and "down" or "not down")
    D.crime("cop_shot", p)
    tell(t, p, down)
    return
  end
  pcall(function() Player.Car.CarDamage.Sparks:RadialBlast(cfg.gunSparks or 12, p, v(0, 2, 0)) end)
  if t.kind == "quarry" then D.quarry.hit(); tell(t, p, D.quarry.state() == "stopped") return end
  if t.kind == "cop" then
    local cop = AIMAP:Police(t.i)
    local dmg = cop.Car.CarDamage
    dmg:AddDamage(dmg.MaxDamage / cfg.gunCopHits * 1.02)
    D.crime("cop_shot", p)
    if cop.IsDamagedOut or dmg.DamageAmount >= dmg.MaxDamage then
      S.cops, S.target = S.cops + 1, nil
      log("gun: police #%d wrecked", t.i)
    end
    S.copSmoke[t.i] = S.copSmoke[t.i] or 0
    tell(t, p, S.target == nil)
    return
  end
  local amb = AIMAP:Vehicle(t.i)
  local h = S.hurt[t.i] or { hits = 0, smokeIn = 0 }
  S.hurt[t.i] = h
  h.hits, h.pos = h.hits + 1, p
  log("gun: hit traffic #%d (%d)", t.i, h.hits)
  if h.hits == 1 then pcall(function() amb:PlayAvoidanceHorn() end) end
  if h.hits >= cfg.gunStopHits and not h.stop then wreck(t.i, amb, h) end
  tell(t, p, h.stop, h.hits)
end

local function reach() return S.foot and cfg.footGunRange or cfg.gunRange end

local function fire(from, fwd)
  S.shots, S.cool, S.idle = S.shots + 1, 1 / (S.foot and cfg.footGunRate or cfg.gunRate), 0
  local p = S.target and aimAt(S.target)
  local to = p or S.aim or along(from, fwd, reach())
  S.tracer = { a = from, foot = S.foot, b = to, till = S.t + (cfg.gunTracer or 0.07) }
  G.bang()
  if S.foot then S.foot.fired() end
  if S.foot and S.foot.room then  -- (the store: a shot over the clerk's head, no crime yet; store.lua)
    to = S.foot.room.shot(from, to, p ~= nil)
    S.tracer.b = to
    pcall(function() Player.Car.CarDamage.Sparks:RadialBlast(6, to, v(0, 1, 0)) end)
    return
  end
  local here = D.playerPos()
  local wasCop = S.target and S.target.kind ~= "traffic"  -- (its own crime)
  if S.looking then S.back = S.back + 1 end
  if p then hit(S.target, p, from)
  elseif S.aimWall then pcall(function() Player.Car.CarDamage.Sparks:RadialBlast(6, to, v(0, 2, 0)) end) end
  -- (nor is a shot after the car you're chasing that found nothing to hit)
  local free = not p and after(from, fwd, 180)
  if not (p and wasCop) and not free then D.crime("shooting", here) end
  if D.shot then D.shot(from) end  -- (the street clears: boom.lua)
end

-- the cars you've hit: smoke, and the stopped ones held (a cap lasts only a
-- few AI updates, so every frame)
local function updateHurt(dt)
  local here = D.playerPos()
  for i, h in pairs(S.hurt) do
    local amb = AIMAP:Vehicle(i)
    local m = amb and D.live(amb) and amb:GetMatrix()
    local p = m and m:GetRow(3)
    -- gone far, or the game put it somewhere else: a new car
    if not p or p:Dist(here) > (cfg.gunForget or 200) or p:Dist(h.pos) > 25 then
      log("gun: traffic #%d forgotten (%s)", i, p and "far" or "gone")
      S.hurt[i] = nil
    else
      h.pos = p
      if h.stop then
        h.cap = math.max(0, h.cap - (cfg.gunBrake or 6) * dt)
        pcall(function() amb:SetSpeedCap(h.cap) end)
      end
      h.smokeIn = h.smokeIn - dt
      if h.hits >= cfg.gunSmokeHits and h.smokeIn <= 0 and p:Dist(here) < 120 then
        h.smokeIn = h.stop and 0.07 or 0.15
        local back = m:GetRow(2)
        local k = (amb.FrontBumperDistance or 2) * 0.7
        G.smoke(v(p.x - back.x * k, p.y + 0.9, p.z - back.z * k), h.stop)
      end
    end
  end
end

-- police cars you shot: smoke from 3 in 10 of the damage, dark when wrecked,
-- until they're repaired (back on duty) or far off
local function updateCops(dt)
  local here = D.playerPos()
  for i, wait in pairs(S.copSmoke) do
    local cop = AIMAP:Police(i)
    local dmg = cop and cop.Car and not D.stolen()[i] and cop.Car.CarDamage
    local share = dmg and dmg.DamageAmount / dmg.MaxDamage or 0
    local m = share > 0 and cop.Car.Instance:GetMatrix()
    local p = m and m:GetRow(3)
    if not p or p:Dist(here) > (cfg.gunForget or 200) then S.copSmoke[i] = nil
    else
      wait = wait - dt
      if wait <= 0 and share >= 0.3 and p:Dist(here) < 120 then
        local out, back = share >= 1, m:GetRow(2)
        wait = out and 0.07 or 0.15
        G.smoke(v(p.x - back.x * 1.7, p.y + 0.9, p.z - back.z * 1.7), out)
      end
      S.copSmoke[i] = wait
    end
  end
end

-- one puff: the game's engine smoke with our place, bigger and darker for
-- a stopped car
function G.smoke(p, thick, color)
  -- (a wreck rolled up to you: its smoke round the camera made the screen black)
  local okC, eye = pcall(function() return Player.CamView.CurrentCamera:GetMatrix():GetRow(3) end)
  if okC and p:Dist(eye) < (cfg.gunSmokeClear or 9) then S.smokeKept = (S.smokeKept or 0) + 1; return end
  local ok, err = pcall(function()
    local g = vehCarDamage.EngineSmokeRule
    rule = rule or asBirthRule()
    for _, k in ipairs({ "Velocity", "VelocityVar", "Life", "LifeVar", "Mass", "MassVar", "Drag", "DragVar", "Damp", "DampVar", "Radius",
                         "RadiusVar", "DRadius", "DRadiusVar", "DAlpha", "DAlphaVar", "DRotation", "DRotationVar", "TexFrameStart",
                         "TexFrameEnd", "Gravity", "Height", "Intensity", "BirthFlags" }) do
      rule[k] = g[k]
    end
    -- (as it is it's too thin and gone too soon to see from 25 m)
    rule.Life, rule.LifeVar, rule.DAlpha, rule.DAlphaVar = 1.8, 0.4, -2, 0
    rule.Radius, rule.RadiusVar, rule.DRadius = 0.7, 0.2, 0.02
    rule.Velocity, rule.VelocityVar, rule.Gravity = v(0, 1.5, 0), v(0.5, 0.5, 0.5), 2
    rule.Position, rule.PositionVar = p, v(0.25, 0.1, 0.25)
    rule.Color = color or thick and Vector4(0.12, 0.12, 0.12, 1) or Vector4(0.75, 0.75, 0.75, 0.7)
    if not ptx then  -- (kept for good, as the node)
      ptx = asParticles()
      ptx:Init(200, 2, 2)
      ptx:SetTexture("fxpt8")
    end
    ptx:Blast(1, rule)
  end)
  if not ok and not S.smokeErr then S.smokeErr = tostring(err); log("gun: smoke error %s", S.smokeErr) end
end

-- F is also the game's own "Rotating Map" key: a turn of the map that comes
-- with a press of it in the car is taken back
local function keepMap(pressed)
  if pressed then S.pressAt = S.t end
  local ok, err = pcall(function()
    local map = Player.HUD.Map
    local o = map:GetOrient()
    if S.orient == nil or o == S.orient then S.orient, S.turnedAt = o, nil; return end
    if S.pressAt and S.t - S.pressAt < 0.25 then map:SetOrient(S.orient)
    elseif not S.turnedAt then S.turnedAt = S.t
    elseif S.t - S.turnedAt > 0.15 then S.orient, S.turnedAt = o, nil end
  end)
  if not ok and not S.mapErr then S.mapErr = tostring(err); log("gun: map error %s", S.mapErr) end
end

-- looking back: an orbit camera in front of the car, high enough to see over
-- its roof; let go, the camera you had is put back
local CAMS = { "NearCam", "FarCam", "PovCam", "DashCam", "IndCam", "ThrillCam" }
local SET = { "Height", "Distance", "Incline", "Azimuth", "AzimuthLock" }
function lookBack(on)
  if not S or not on and not look then return end
  local view, cam = Player.CamView, Player.XCam
  if not on then
    for _, k in ipairs(SET) do cam[k] = look.set[k] end
    if look.target then pcall(function() cam.Target = look.target end) end
    if view:IsCurrentCamera(cam) then view:SetCam(Player[look.cam]) end
    look, S.looking, S.target, S.scanIn = nil, false, nil, 0
    return
  end
  if not look then
    look = { set = {}, cam = "NearCam" }
    for _, k in ipairs(SET) do look.set[k] = cam[k] end
    local ok, t = pcall(function() return cam.Target end)
    look.target = ok and t or nil
    for _, n in ipairs(CAMS) do
      local ok2, yes = pcall(function() return view:IsCurrentCamera(Player[n]) end)
      if ok2 and yes then look.cam = n; break end
    end
    S.looking, S.target, S.scanIn = true, nil, 0
    camTarget = camTarget or Matrix34()  -- (one for good: the camera keeps a pointer to it)
  end
  local m = Player.Car.Instance:GetMatrix()
  local c, b = m:GetRow(3), m:GetRow(2)
  local l = math.max(0.1, math.sqrt(b.x * b.x + b.z * b.z))
  local fx, fz = -b.x / l, -b.z / l
  local top = v(c.x, c.y + (cfg.gunBackLook or 1.4), c.z)
  local dist, high = cfg.gunBackDist or 6.5, cfg.gunBackHigh or 1.2
  local hit = PHYS:Collide(top, v(top.x + fx * (dist + 0.5), top.y + high, top.z + fz * (dist + 0.5)))
  if hit then dist = math.max(1, dist * hit.NormalizedDistance - 0.3) end
  camTarget.m30, camTarget.m31, camTarget.m32 = top.x, top.y, top.z
  cam.Target, cam.AzimuthLock = camTarget, true
  cam.Azimuth, cam.Distance, cam.Height, cam.Incline = math.atan(fx, fz), dist, high, 0.0
  if not view:IsCurrentCamera(cam) and not view.IsTransitioning then view:SetCam(cam) end
end

-- something else takes the orbit camera (on foot, a reset): what it saves
-- must be the game's own settings, not ours
function G.stopLooking() if look then lookBack(false) end end

-- every frame, whatever state you're in. `can`: in the car, in control
-- (on foot: `foot`, footgun.lua, with its .on)
function G.update(dt, can, pressed, held, back, foot)
  if not S then return end
  S.t = S.t + dt  -- (also the cops' tracers' clock)
  if cfg.gun == false then return end
  S.cool = math.max(0, S.cool - dt)
  updateHurt(dt)
  updateCops(dt)
  if ptx then ptx:Update() end
  if foot and not foot.on then foot = nil end
  if can or foot then keepMap(pressed) end
  if S.foot ~= foot then  -- (in or out of the car: the gun goes away)
    S.foot, S.out, S.target, S.aim, S.tracer = foot, false, nil, nil, nil
  end
  if foot then
    can, back = true, false
    if foot.hold then S.target, S.aim, S.scanIn = nil, nil, 0; return end
  end
  if not can then lookBack(false); S.out, S.target, S.aim = false, nil, nil; return end
  if not S.out then
    if not pressed and not back then return end
    S.out, S.idle, S.scanIn = true, 0, 0
    S.letGo = not (foot and foot.room)  -- (in the store the key that drew it must come up first: no robbery from a long press)
    S.cool = cfg.gunDraw or 0.25
    if foot and foot.room then  -- (it has its own to say)
    elseif foot then
      if not S.toldFoot then S.toldFoot = true; D.hud(D.click() and "F or click: shoot. Ctrl: dive" or "F: shoot. Left Ctrl: dive", 3.0, "info", "gun") end
    elseif not S.told then S.told = true; D.hud(D.carClick and D.carClick() and "F or click: shoot. Ctrl: aim behind" or "F: shoot. Hold Left Ctrl: aim behind", 3.0, "info", "gun") end
    log("gun: out%s", foot and " (on foot)" or "")
  end
  S.idle = S.idle + dt
  if back then S.idle = 0 end
  lookBack(back)
  if S.idle > cfg.gunAway then S.out, S.target = false, nil; log("gun: away"); return end
  local from, fwd
  if foot then from, fwd = foot.aim() else from, fwd = muzzle() end
  if S.looking then fwd = v(-fwd.x, -fwd.y, -fwd.z) end
  S.scanIn = S.scanIn - dt
  if S.scanIn <= 0 then
    S.scanIn = cfg.gunScan or 0.12
    S.target = scan(from, fwd, S.looking)
    if not S.target then
      local clear, at = D.lineClear(from, along(from, fwd, reach()))
      S.aimD, S.aimWall = clear and reach() or math.max(1, (at or reach()) - 0.2), not clear
    end
  end
  if S.target and S.target.kind ~= "quarry" and after(from, fwd) then S.target = nil end  -- (between scans)
  local p = S.target and aimAt(S.target)
  if S.target and not p then S.target = nil end
  S.aim = p or (foot and foot.point and not S.aimWall and foot.point) or along(from, fwd, S.aimD or reach())
  S.dot = foot and foot.point or nil
  if not held then S.letGo = true end
  if (pressed or held and S.letGo) and S.cool <= 0 then fire(from, fwd) end
end

-------------------------------------------------------------------------------
-- drawing
-------------------------------------------------------------------------------
-- a flat quad, both ways round (whatever the culling is set to)
local function quad(a, b, c, d)
  for _, p in ipairs({ a, b, c, a, c, d, c, b, a, d, c, a }) do vglVertex3f(p) end
end

local function bar(at, r, u, x0, y0, x1, y1)
  local function P(x, y) return v(at.x + r.x * x + u.x * y, at.y + r.y * x + u.y * y, at.z + r.z * x + u.z * y) end
  quad(P(x0, y0), P(x1, y0), P(x1, y1), P(x0, y1))
end

-- a shot: the line it takes and the flash where it starts
local function line(a, b, r, u, w, f)
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  rglSetColor(Vector4(1, 0.9, 0.4, 1))
  quad(v(a.x + r.x * w, a.y - w, a.z + r.z * w), v(a.x - r.x * w, a.y + w, a.z - r.z * w),
       v(b.x - r.x * w, b.y + w, b.z - r.z * w), v(b.x + r.x * w, b.y - w, b.z + r.z * w))
  bar(a, r, u, -f, -f * 0.35, f, f * 0.35)
  bar(a, r, u, -f * 0.35, -f, f * 0.35, f)
  vglEnd()
end

-- the cops' shots (copguns.lua)
local function drawTheirs()
  local t = S.theirs
  if not t then return end
  if S.t >= t.till then S.theirs = nil; return end
  local cam = Player.CamView.CurrentCamera:GetMatrix()
  rglWorldIdentity()
  vglUnbindTexture()
  line(t.a, t.b, cam:GetRow(0), cam:GetRow(1), 0.04, 0.45)
end

local function draw()
  if ptx and ptx.NumActive > 0 then
    rglWorldIdentity()
    local blend = rglEnableDisable(RGL_BLEND, true)  -- (without it: black boxes)
    ptx:Cull()
    rglEnableDisable(RGL_BLEND, blend)
  end
  if not S then return end
  drawTheirs()
  if not S.out or S.t == S.lastDrawn then return end
  local cam = Player.CamView.CurrentCamera:GetMatrix()
  local eye, r, u = cam:GetRow(3), cam:GetRow(0), cam:GetRow(1)
  local tr = S.tracer and S.t < S.tracer.till and S.tracer or nil
  S.drawn = S.drawn + 1
  rglWorldIdentity()
  vglUnbindTexture()
  if S.aim then
    -- drawn at the target, as big on screen whatever the distance
    local k = math.max(3, S.aim:Dist(eye)) * (cfg.gunCrossSize or 0.045)
    rglEnableDisable(RGL_DEPTH_TEST, false)
    vglBegin(DRAWMODE_TRIANGLELIST, 0)
    local on = S.target ~= nil
    -- (feel) the middle of the picture, when the crosshair sits on a target beside it
    if on and S.dot and S.foot and S.foot.point then
      local b = cam:GetRow(2)
      local at, w = v(eye.x - b.x * 3, eye.y - b.y * 3, eye.z - b.z * 3), 3 * (cfg.footMouseDot or 0.005)
      rglSetColor(Vector4(0, 0, 0, 1)); bar(at, r, u, -w * 1.7, -w * 1.7, w * 1.7, w * 1.7)
      rglSetColor(Vector4(1, 1, 1, 1)); bar(at, r, u, -w, -w, w, w)
    end
    for pass = 1, 2 do  -- a dark edge, then the colour
      local e = pass == 1 and 0.05 or 0
      rglSetColor(pass == 1 and Vector4(0, 0, 0, 1) or (on and Vector4(1, 0.1, 0.1, 1) or Vector4(1, 1, 1, 1)))
      local w, i, o = (0.06 + e) * k, (0.4 - e) * k, (1.0 + e) * k
      bar(S.aim, r, u, -o, -w, -i, w)
      bar(S.aim, r, u, i, -w, o, w)
      bar(S.aim, r, u, -w, i, w, o)
      bar(S.aim, r, u, -w, -o, w, -i)
    end
    vglEnd()
    rglEnableDisable(RGL_DEPTH_TEST, true)
  end
  if tr then
    local a, near = tr.a, false
    if tr.foot then a, near = tr.foot.hand() end  -- (moves with you)
    line(a, tr.b, r, u, near and 0.008 or 0.03, near and 0.06 or 0.22)
  end
end

-- from the mod's onStateBegin: our node joins this game's
function G.attach()
  if Game == nil or (cfg.gun == false and not cfg.copGuns) then return end
  if node == nil then
    node = luaNode("modtownGun")  -- kept for good, as reactions.lua's
    node.AutoDeclareCullable = true
    node.Cull = function()
      local ok, err = pcall(draw)
      if not ok and not G.lastError then G.lastError = tostring(err); log("gun draw error: %s", G.lastError) end
    end
  end
  Game:AddChild(node)
  G.loadSound()
end

-- the shot: one of the game's own crash sounds, loaded at the level's start
-- (loading a wave mid-game froze the game once: docs/lua-api-notes.md)
local snd = nil
function G.loadSound()
  snd = nil
  if not cfg.gunSound then return end
  local ok, err = pcall(function()
    local s = AudSoundBase(AudSoundBase.Get2DFlags(), 4)
    log("gun: loading %s", cfg.gunSound)
    local got = s:Load(cfg.gunSound, 0)
    log("gun: sound loaded: %s", tostring(got))
    if got then snd = s end
  end)
  if not ok then log("gun: sound error %s", tostring(err)) end
end
local function bang(vol)
  if not snd then return end
  local ok, err = pcall(function() snd:PlayOnce(vol or cfg.gunVolume or 0.9, cfg.gunPitch or 1.0); S.heard = snd.IsPlaying end)
  if not ok then snd = nil; log("gun: sound error %s", tostring(err)) end
end
G.bang = bang

-- a cop's shot from a to b: quieter further off
function G.theirShot(a, b)
  if not S then return end
  S.theirs = { a = a, b = b, till = S.t + (cfg.copGunTracer or 0.1) }
  bang((cfg.gunVolume or 0.9) * math.max(0.25, 0.9 - a:Dist(b) / 80))
end

-- tests
function G.state() return S end

return G
