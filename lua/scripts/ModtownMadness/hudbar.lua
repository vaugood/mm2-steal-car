-- Modtown Madness 2: the standing HUD (gta-hud branch), top right corner,
-- drawn with screen.lua:
--   * your cash, counting to its new value over hudCashTime s, with the
--     sum that came or went beside it (+$250 green, -$640 red);
--   * five stars while you're wanted. When no cop sees you they flash, and
--     a thin bar under them fills as the escape gets on (heat.lua's lost()
--     when that module is there; else copsight's unseenFor and the wanted
--     level's own rules);
--   * your health while it's below full, your armour when upgrades.lua
--     sells you some, the nitro while it isn't full;
--   * up to hudCopTicks blinking marks at the edge of the picture for the
--     nearest cops chasing you within hudCopRange m, on the side they are:
--     the bottom edge is behind you. None for one in front of you: look.
--
-- With it on, the stars and the health aren't written on HUD line 2 any
-- more (wanted.lua), so a job's target has the line. W.info().hud still
-- tells the old text (tests).
--
-- hudBar false: nothing drawn, line 2 as before.
-- main.lua: init (level start), update (every frame).

local B = {}

local cfg, log, D = nil, function() end, {}
local screen = require("scripts/ModtownMadness/screen")
local copsight = require("scripts/ModtownMadness/copsight")
local heat, upgrades = nil, nil   -- (other branches' modules, when they're there)
local S = nil

function B.on() return cfg ~= nil and cfg.hudBar ~= false end

local function optional(name)
  local ok, m = pcall(require, "scripts/ModtownMadness/" .. name)
  return ok and type(m) == "table" and m or nil
end

-- a five-pointed star, points up; { x, y, ... } round its middle
local STAR = {}
for k = 0, 9 do
  local r, a = k % 2 == 0 and 1 or 0.45, k * math.pi / 5
  STAR[2 * k + 1], STAR[2 * k + 2] = math.sin(a) * r, -math.cos(a) * r
end

local function money(n) return "$" .. string.format("%d", n) end

function B.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  heat, upgrades = optional("heat"), optional("upgrades")
  S = { t = 0, pollIn = 0, stars = 0, cops = {}, n = 0, lost = nil, blink = false,
        cash = nil, shown = 0, from = 0, countT = 0, text = "$0", delta = 0, deltaT = 0, deltaText = nil }
  for i = 1, 16 do S.cops[i] = { d = 0, x = 0, y = 0, z = 0 } end
  if B.on() then screen.onDraw(B.draw) end
end

-- 0..1 how far the escape has got while nobody sees you, or nil
local function lostNow()
  if S.stars <= 0 then return nil end
  if heat and heat.lost then
    local ok, v = pcall(heat.lost)
    return ok and tonumber(v) or nil
  end
  local w = D.info()
  local st = copsight.state()
  local far = (w.calmFor or 0) / math.max(0.1, w.escapeTime or 1)
  if st.active then
    if st.seen or (st.unseenFor or 0) <= (cfg.hudLostAfter or 3) then return nil end
    -- (as wanted.lua counts it: on foot unseen so long in all too, in the
    -- car only once they have seen you, or by distance)
    local share = 0
    if D.onFoot() then
      local scale = (w.sightLoseTime or 1) / math.max(0.1, cfg.sightLoseTime or 1)
      local least = (tonumber(cfg.sightLoseMinUnseen) or 0) * scale
      share = (st.lostFor or 0) / math.max(0.1, w.sightLoseTime or 1)
      if least > 0 then share = math.min(share, (st.unseenFor or 0) / least) end
    else
      share = far
      if copsight.everSeen() then share = math.max(share, (st.lostFor or 0) / math.max(0.1, w.carSightLoseTime or 1)) end
    end
    return math.min(1, share)
  end
  -- (no cop sight: out of every cop's reach for a while)
  if (w.calmFor or 0) > (cfg.hudLostAfter or 3) then return math.min(1, far) end
  return nil
end

local function poll()
  -- (the dashboard's roof lining is drawn over the top of the window: below it)
  S.top = Player.HUD.DashView.Active and (cfg.hudDashTop or 0.11) or 0
  S.stars, S.max = D.wanted(), D.maxStars()
  local was = S.lost ~= nil
  S.lost = lostNow()
  if was ~= (S.lost ~= nil) and S.stars > 0 then log("hudbar: %s", S.lost and "nobody sees you" or "they see you") end
  S.health = D.health() / math.max(1, cfg.maxHealth or 100)
  S.armour = nil
  if upgrades and upgrades.armour then
    local ok, v = pcall(upgrades.armour)
    S.armour = ok and tonumber(v) or nil
  end
  -- the nearest cops after you
  S.n = 0
  local most = cfg.hudCopTicks or 4
  if S.stars <= 0 or most <= 0 then return end
  local here, r = D.playerPos(), cfg.hudCopRange or 150
  local list, n = S.cops, 0
  D.forEachCop(function(i, cop)
    if n >= #list or not cop.InPursuit then return end
    local p = cop.Car:GetICS():GetPosition()
    local dx, dy, dz = p.x - here.x, p.y - here.y, p.z - here.z
    local d = math.sqrt(dx * dx + dy * dy + dz * dz)
    if d > r then return end
    n = n + 1
    local c = list[n]
    c.i, c.d, c.x, c.z = i, d, dx, dz
  end)
  -- (the nearest `most` to the front)
  for a = 1, math.min(most, n) do
    local best = a
    for b = a + 1, n do if list[b].d < list[best].d then best = b end end
    list[a], list[best] = list[best], list[a]
  end
  S.n = math.min(most, n)
end

function B.update(dt)
  if not S or not B.on() then return end
  S.t = S.t + dt
  S.pollIn = S.pollIn - dt
  if S.pollIn <= 0 then S.pollIn = cfg.hudBarEvery or 0.2; poll() end
  -- the cash
  local cash = math.floor((D.cash() or 0) + 0.5)
  if S.cash == nil then
    S.cash, S.shown, S.text = cash, cash, money(cash)
  elseif cash ~= S.cash then
    local add = cash - S.cash
    -- (sums that follow each other closely are one: near misses)
    if S.deltaT > 0 and (S.delta > 0) == (add > 0) then S.delta = S.delta + add else S.delta = add end
    S.deltaT = cfg.hudCashFlash or 2.5
    S.deltaText = (S.delta >= 0 and "+" or "-") .. money(math.abs(S.delta))
    S.cash, S.from, S.countT = cash, S.shown, cfg.hudCashTime or 0.6
  end
  if S.countT > 0 then
    S.countT = math.max(0, S.countT - dt)
    local k = 1 - S.countT / (cfg.hudCashTime or 0.6)
    local now = math.floor(S.from + (S.cash - S.from) * k + 0.5)
    if now ~= S.shown then S.shown, S.text = now, money(now) end
  end
  if S.deltaT > 0 then S.deltaT = S.deltaT - dt end
end

local function bar(y, share, colour)
  local w, h = 0.23 / screen.ratio, 0.016
  local x = 1 - 0.03 / screen.ratio - w
  screen.rect(x - 0.004 / screen.ratio, y - 0.004, w + 0.008 / screen.ratio, h + 0.008, "black", 0.55)
  if share > 0 then screen.rect(x, y, w * math.min(1, share), h, colour, 1) end
end

-- where a mark goes: out to the edge of the picture, above the message
-- lines, below what stands in the corner (it was drawn over your health)
function B.tickAt(side, ahead, size)
  local s = math.min(0.47 / math.max(1e-3, math.abs(side)), (ahead > 0 and 0.30 or 0.28) / math.max(1e-3, math.abs(ahead)))
  local x, y = 0.5 + side * s, 0.48 - ahead * s
  local out = size * 1.35
  if x + out / screen.ratio > 1 - 0.27 / screen.ratio then y = math.max(y, (S.below or 0) + out) end
  return x, y
end

local function ticks()
  local cam = screen.camera
  if S.n == 0 or not cam or D.bigMap() then return end
  -- (the camera's right and forward on the ground)
  local rx, rz, fx, fz = cam.m00, cam.m02, -cam.m20, -cam.m22
  local fl = math.sqrt(fx * fx + fz * fz)
  if fl < 0.05 then return end
  fx, fz = fx / fl, fz / fl
  local range = cfg.hudCopRange or 150
  for k = 1, S.n do
    local c = S.cops[k]
    local side, ahead = c.x * rx + c.z * rz, c.x * fx + c.z * fz
    local l = math.sqrt(side * side + ahead * ahead)
    if l > 0.5 then
      side, ahead = side / l, ahead / l
      if ahead < 0.8 then  -- (37 degrees either way is in the picture)
        local near = 1 - math.min(1, c.d / range)
        local size = 0.018 + 0.016 * near
        local x, y = B.tickAt(side, ahead, size)
        local red = (math.floor(S.t * 5) + k) % 2 == 0
        screen.poly(B.tickShape(side, ahead, 1.35), x, y, size, "black", 0.35 + 0.35 * near)
        screen.poly(B.tickShape(side, ahead, 1), x, y, size, red and "red" or "blue", 0.45 + 0.55 * near)
      end
    end
  end
end

-- an arrow head pointing (side, ahead) on the screen
local shape = { 0, 0, 0, 0, 0, 0 }
function B.tickShape(side, ahead, k)
  local x, y = side * k, -ahead * k
  shape[1], shape[2] = x, y
  shape[3], shape[4] = -x * 0.6 - y * 0.8, -y * 0.6 + x * 0.8
  shape[5], shape[6] = -x * 0.6 + y * 0.8, -y * 0.6 - x * 0.8
  return shape
end

function B.draw()
  if not S or not B.on() or S.cash == nil then return end
  local right, top = 1 - 0.03 / screen.ratio, S.top or 0
  screen.text(S.text, right, top + 0.035, 0.045, "green", 1, "right")
  if S.deltaT > 0 and S.deltaText then
    screen.text(S.deltaText, right - screen.width(S.text, 0.045) - 0.03 / screen.ratio, top + 0.043, 0.032,
                S.delta >= 0 and "yellow" or "red", math.min(1, S.deltaT / 0.4), "right")
  end
  if D.scene() then return end  -- (BUSTED / WASTED: only the cash)
  local y = top + 0.095
  if S.stars > 0 then
    local size = 0.021
    local lit = S.lost == nil or math.floor(S.t * 5) % 2 == 0
    for k = 1, S.max do
      local x = right - ((S.max - k) * 0.047 + size) / screen.ratio
      screen.poly(STAR, x, y + size, size * 1.35, "black", 0.6)
      if k <= S.stars then screen.poly(STAR, x, y + size, size, lit and "yellow" or "grey", 1)
      else screen.poly(STAR, x, y + size, size * 0.8, "grey", 0.45) end
    end
    y = y + 0.055
    if S.lost then
      local w = 0.23 / screen.ratio
      screen.rect(right - w, y, w, 0.008, "black", 0.55)
      if S.lost > 0 then screen.rect(right - w, y, w * S.lost, 0.008, "white", 0.9) end
      y = y + 0.02
    end
  end
  if S.health and S.health < 0.995 then bar(y + 0.004, S.health, S.health < 0.3 and "red" or "orange"); y = y + 0.03 end
  if S.armour and S.armour > 0 then bar(y + 0.004, S.armour, "blue"); y = y + 0.03 end
  -- (it was on the back of the car, under line 2: play-test 31)
  local nitro, burning
  if upgrades and upgrades.nitroLeft then nitro, burning = upgrades.nitroLeft() end
  if nitro then
    screen.text("NITRO", right - 0.25 / screen.ratio, y + 0.002, 0.02, "white", 1, "right")
    bar(y + 0.004, nitro, burning and "orange" or "white")
    y = y + 0.03
  end
  S.below = y
  ticks()
end

-- tests
function B.state() return S end

return B
