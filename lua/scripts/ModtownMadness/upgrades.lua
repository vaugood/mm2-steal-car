-- Modtown Madness 2: things worth saving for (the gta-money branch).
--
-- Bought on foot at a garage, among the cars for sale (shop.lua: N looks
-- through them, U buys), yours for good and for every car you drive. Kept in
-- the career file as keys persist.lua doesn't count (up_nitro=1, up_body=2,
-- up_vest=38).
--
--   * nitro: hold nitroKey in a car with a wheel on the ground: nitroPush
--     m/s2 more for nitroTime s in all, full again nitroFill s later. It's a
--     push on the car's velocity, not more engine. The police cars' speed cap
--     goes by yours (wanted.lua), so for them you're as fast as before it
--     plus nitroCopGain m/s each second, until that has caught up with you (nitroCopLag s after it at least):
--     a gap opens (U.chaseSpeed).
--   * tough body (two levels): part of each step of damage is given back the
--     frame it's done, and the cops' bullets do that much less (copguns.lua).
--     What's given back is remembered as long as the car isn't mended or
--     changed: fragile cargo and the missions' "don't scratch it" count it
--     (jobkit.lua), so those are as hard as without.
--   * armour vest: vestPoints that go before your health does, on foot,
--     whatever hits you. Gone when used up, busted or wasted.
--
-- main.lua: init and attach (level start), update (every frame, before the
-- cops shoot and before anything reads the damage), absorb (where on-foot
-- damage lands).

local U = {}

local persist = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")

local cfg, log, D = nil, function() end, {}
local S = nil
local node, sound = nil, nil
local colours = nil
local sqrt, min, max = math.sqrt, math.min, math.max

local function on(part) return cfg ~= nil and cfg.upgrades and (part == nil or cfg[part]) and true or false end
local function num(key) return tonumber(persist.extra(key) or "") or 0 end
local function set(key, n) persist.setExtra(key, n > 0 and string.format("%d", math.ceil(n)) or nil) end

-------------------------------------------------------------------------------
-- what there is, what it costs, what you have
-------------------------------------------------------------------------------
local function bodyLevel() return on("upgradeBody") and min(num("up_body"), #cfg.bodyScale) or 0 end
local function hasNitro() return on("upgradeNitro") and num("up_nitro") > 0 end
local function vest() return on("upgradeVest") and num("up_vest") or 0 end

local ITEMS = {
  nitro = {
    on = "upgradeNitro",
    next = function() if not hasNitro() then return cfg.nitroLabel, cfg.nitroPrice end end,
    buy = function() set("up_nitro", 1); S.charge = cfg.nitroTime; return cfg.nitroBoughtText end,
  },
  body = {
    on = "upgradeBody",
    next = function()
      local n = bodyLevel() + 1
      if cfg.bodyPrice[n] then return cfg.bodyLabel[n], cfg.bodyPrice[n] end
    end,
    buy = function() set("up_body", bodyLevel() + 1); return cfg.bodyLabel[bodyLevel()] .. " fitted" end,
  },
  vest = {
    on = "upgradeVest",
    next = function() if vest() < cfg.vestPoints then return cfg.vestLabel, cfg.vestPrice end end,
    buy = function() set("up_vest", cfg.vestPoints); return cfg.vestBoughtText end,
  },
}

-- shop.lua: the names of the ones on sale; one's label and price now (nil:
-- you have it); you've paid for it: what to say
function U.list()
  local list = {}
  if S and on() then
    for _, id in ipairs(cfg.upgradeOrder) do if on(ITEMS[id].on) then list[#list + 1] = id end end
  end
  return list
end
function U.offer(id) return ITEMS[id].next() end
function U.buy(id)
  local text = ITEMS[id].buy()
  log("upgrades: '%s' bought: nitro %s, body %d, vest %d", id, tostring(hasNitro()), bodyLevel(), vest())
  return text
end

-- for the stats pages (P)
function U.owned()
  local t = {}
  if hasNitro() then t[#t + 1] = cfg.nitroLabel end
  if bodyLevel() > 0 then t[#t + 1] = cfg.bodyLabel[bodyLevel()] end
  if vest() > 0 then t[#t + 1] = string.format("%s %d", cfg.vestLabel, vest()) end
  return t
end

-------------------------------------------------------------------------------
-- the vest
-------------------------------------------------------------------------------
-- 0..1, nil without one
function U.armour()
  local n = vest()
  return n > 0 and min(1, n / cfg.vestPoints) or nil
end
function U.armourPoints() return vest() end

-- `damage` lands on you, on foot: what's left of it for your health
function U.absorb(damage, source)
  local n = vest()
  if n <= 0 or damage <= 0 then return damage end
  local take = min(n, damage)
  set("up_vest", n - take)
  log("upgrades: the vest took %.0f of %.0f (%s), %d left", take, damage, tostring(source), vest())
  if vest() <= 0 then D.hud(cfg.vestGoneText, 2.0, "info", "vest") end
  return damage - take
end

-- a new one, on the house (perks.lua): true if it's better than yours
function U.giveVest()
  if not on("upgradeVest") or vest() >= cfg.vestPoints then return false end
  set("up_vest", cfg.vestPoints)
  return true
end

-------------------------------------------------------------------------------
-- the body
-------------------------------------------------------------------------------
function U.carDamageScale()
  local n = bodyLevel()
  return n > 0 and cfg.bodyScale[n] or 1
end

-- the share of a wreck given back on this car so far (just changed cars: the
-- jobs ask before our next update, and the last car's isn't this one's)
function U.spared() return S and S.switches == D.switches() and S.spared or 0 end

local function updateBody(d, amount, most)
  local shots, switches = D.shotDamage(), D.switches()
  if D.burning() then  -- (on fire, boom.lua holds the damage where it wants it)
    S.dmg, S.spared = nil, 0
    return
  end
  if S.dmg == nil or switches ~= S.switches then
    S.spared = 0
  elseif amount < S.dmg - 0.001 * most then
    S.spared = 0  -- (mended)
  else
    local scale = U.carDamageScale()
    -- (less the cops' shots: those were made smaller as they hit)
    local step = amount - S.dmg - max(0, shots - S.shots) * most
    if scale < 1 and step > 0 and S.dmg < most then  -- (a wreck stays one)
      local back = step * (1 - scale)
      amount = amount - back
      d.DamageAmount = amount
      S.spared = S.spared + back / most
    end
  end
  S.dmg, S.shots, S.switches = amount, shots, switches
end

-------------------------------------------------------------------------------
-- nitro
-------------------------------------------------------------------------------
-- how fast the police think you are (their cap: wanted.lua)
function U.chaseSpeed(speed)
  return S and S.asIf and min(speed, S.asIf) or speed
end

-- how full it is, 0..1; nil without it
function U.nitro() return S and hasNitro() and S.charge / cfg.nitroTime or nil end

local function lineFree()
  local h = hudline.state()
  return h == nil or (h.cur == nil or not h.cur.up) and #h.queue == 0
end

local function updateNitro(dt, driving, pressed, held, wreck)
  local full = cfg.nitroTime
  S.driving = driving
  if not hasNitro() then S.burning, S.asIf = false, nil; return end
  local go, vel, back, speed = false, nil, nil, 0
  if driving and (held or S.asIf) then
    vel = Player.Car:GetICS().Velocity
    speed = sqrt(vel.x * vel.x + vel.z * vel.z)
  end
  if driving and held and not wreck then
    if pressed then
      if S.charge >= cfg.nitroLeast then S.armed, S.fresh = true, true
      else
        S.stats.empty = S.stats.empty + 1
        D.hud(string.format("Nitro: full in %.0f s", math.ceil((full - S.charge) / full * cfg.nitroFill)), 1.5, "info", "nitro")
      end
    end
    if S.armed and S.charge > 0 then
      local ground = Player.Car.CarSim:OnGround()
      back = Player.Car.Instance:GetMatrix():GetRow(2)  -- (cars face -Z)
      go = ground ~= 0 and ground ~= false and -(vel.x * back.x + vel.z * back.z) > -1
    end
  end
  if not held then S.armed = false end
  if go then
    if not S.burning then
      if S.fresh then S.stats.burns = S.stats.burns + 1 end
      S.asIf = min(S.asIf or 1e9, max(speed, cfg.nitroCopLeast))
      if sound and S.fresh then  -- (not again after a bump)
        local ok = pcall(function() sound:PlayOnce(cfg.nitroVolume, 1.0) end)
        if not ok then sound = nil end
      end
      S.fresh = false
    end
    S.charge = max(0, S.charge - dt)
    if S.charge <= 0 then S.armed, S.refill = false, true end
    if speed < cfg.nitroTop then
      local a = cfg.nitroPush * dt
      Player.Car:GetICS().Velocity = Vector3(vel.x - back.x * a, vel.y - back.y * a, vel.z - back.z * a)
    end
  elseif S.charge < full and not (S.armed and held) then
    S.charge = min(full, S.charge + dt * full / cfg.nitroFill)
    -- (chatter: only on a free line)
    if S.charge >= full and S.refill then
      S.refill = false
      if driving and D.wanted() == 0 and not U.screen() and lineFree() then D.hud(cfg.nitroReadyText, 1.5, "hint", "nitro") end
    end
  end
  S.burning = go
  -- the cops' idea of your speed comes up to yours again
  if S.asIf then
    S.asIf = S.asIf + cfg.nitroCopGain * dt
    -- (not before nitroCopLag s after the last of it: braking for the next
    -- corner put them right behind you again)
    S.lag = go and cfg.nitroCopLag or S.lag - dt
    if S.lag <= 0 and S.asIf >= speed then S.asIf = nil end
  end
end

-------------------------------------------------------------------------------
-- every frame. driving: in the car, in control
-------------------------------------------------------------------------------
function U.update(dt, driving, respawning, pressed, held)
  if not S or not on() then return end
  S.t = S.t + dt
  if respawning and vest() > 0 then set("up_vest", 0); log("upgrades: the vest is gone (%s)", respawning) end
  local d = Player.Car.CarDamage
  local amount, most = d.DamageAmount, d.MaxDamage
  if most > 0 and bodyLevel() > 0 then updateBody(d, amount, most) else S.dmg, S.spared = nil, 0 end
  updateNitro(dt, driving, pressed, held, amount >= most)
end

-------------------------------------------------------------------------------
-- the flames, and how full it is (screen.lua, if it's there)
-------------------------------------------------------------------------------
-- a flame from the back of the car: a pyramid, four sides, both ways round
local function flame(x, y, z, w, l)
  local tx, ty, tz = x, y, z + l
  for k = 0, 3 do
    local a, b = k, (k + 1) % 4
    local ax, ay = (a == 0 or a == 3) and -w or w, a < 2 and -w or w
    local bx, by = (b == 0 or b == 3) and -w or w, b < 2 and -w or w
    vglVertex(x + ax, y + ay, z); vglVertex(x + bx, y + by, z); vglVertex(tx, ty, tz)
    vglVertex(tx, ty, tz); vglVertex(x + bx, y + by, z); vglVertex(x + ax, y + ay, z)
  end
end

local function draw()
  if not S or not S.burning then return end
  colours = colours or { Vector4(1.0, 0.45, 0.05, 1), Vector4(0.45, 0.75, 1.0, 1) }
  local s = Player.Car.CarSim.Size
  -- (the model stands on its origin; its tail is a little past Size)
  local long = 0.75 + 0.15 * math.sin(S.t * 61) + 0.1 * math.sin(S.t * 97)
  rglWorldMatrix(Player.Car.Instance:GetMatrix())
  vglUnbindTexture()
  local depth = rglEnableDisable(RGL_DEPTH_TEST, true)
  for k = 1, 2 do
    vglBegin(DRAWMODE_TRIANGLELIST, 0)
    rglSetColor(colours[k])
    local w, l = k == 1 and 0.12 or 0.07, k == 1 and long * 0.5 or long  -- (the blue one sticks out of the orange)
    flame(-s.x * 0.28, s.y * 0.28, s.z / 2 + 0.05 + 0.01 * k, w, l)
    flame(s.x * 0.28, s.y * 0.28, s.z / 2 + 0.05 + 0.01 * k, w, l)
    vglEnd()
  end
  rglEnableDisable(RGL_DEPTH_TEST, depth)
  rglWorldIdentity()
  S.drawn = S.drawn + 1
end

-- how full the nitro is, 0..1, and is it burning; nil: full, or none, or on foot
function U.nitroLeft()
  if not S or not S.driving or not hasNitro() or S.charge >= cfg.nitroTime then return nil end
  return S.charge / cfg.nitroTime, S.burning
end

local function drawGauge()
  if not U.nitroLeft() or cfg.hudBar ~= false then return end  -- (hudbar.lua draws it with the rest)
  local g, screen = cfg.nitroGauge, U.screen()
  screen.rect(g[1], g[2], g[3], g[4], "black")
  screen.rect(g[1], g[2], g[3] * S.charge / cfg.nitroTime, g[4], S.burning and "orange" or "blue")
end

-- screen.lua (another branch's drawn HUD), nil without it
local screen = nil
function U.screen()
  if screen == nil then
    local ok, m = pcall(require, "scripts/ModtownMadness/screen")
    screen = ok and type(m) == "table" and m or false
  end
  return screen or nil
end

function U.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, charge = cfg.nitroTime or 0, armed = false, burning = false, asIf = nil, lag = 0, dmg = nil, shots = 0, switches = nil,
        spared = 0, drawn = 0, stats = { burns = 0, empty = 0 } }
  if on() then log("upgrades: nitro %s, body %d, vest %d", tostring(hasNitro()), bodyLevel(), vest()) end
end

-- from the mod's onStateBegin, after init: our node joins this game's
function U.attach()
  sound = nil
  if Game == nil or not on("upgradeNitro") then return end
  if node == nil then
    node = luaNode("modtownUpgrades")  -- kept for good, as pickups.lua's
    node.AutoDeclareCullable = true
    node.Cull = function()
      local t0 = U.timing and os.clock()
      local ok, err = pcall(draw)
      if t0 then U.timing(os.clock() - t0) end
      if not ok and not U.lastError then U.lastError = tostring(err); log("upgrades draw error: %s", U.lastError) end
    end
  end
  Game:AddChild(node)
  if cfg.nitroSound then
    local ok, err = pcall(function()
      local s = AudSoundBase(AudSoundBase.Get2DFlags(), 1)
      local got = s:Load(cfg.nitroSound, 0)
      log("upgrades: sound %s loaded: %s", cfg.nitroSound, tostring(got))
      if got then sound = s end
    end)
    if not ok then log("upgrades: sound error %s", tostring(err)) end
  end
  local screen = U.screen()
  if screen and not U.gauge then U.gauge = true; screen.onDraw(drawGauge) end  -- (once a Lua load)
end

-- tests
function U.state() return S end
function U.useScreen(m) screen = m; m.onDraw(drawGauge) end

return U
