-- Modtown Madness 2: stunts (the stunts branch): small cash for good driving.
--
-- Jumps: all wheels off the ground (vehCarSim:OnGround()) for stuntAirMin s,
-- taken off at stuntJumpSpeed or more, and landed clean: stuntLandTime s
-- after the touch-down the car is upright, still driving, not wrecked and
-- not in the water. Bigger air, more cash; the same take-off spot pays less
-- each time (stuntSpotPay). Nothing for one a car shoved you into, for a
-- jump cut by a reset or a car switch, or for lying on the roof (that isn't
-- free fall: stuntFallMin).
--
-- Near misses: a car driving in traffic or a police car that was ahead of
-- you and is behind you now, its body never further than stuntNearGap from
-- yours when you passed it, untouched, at stuntNearSpeed or more and
-- stuntNearClosing or more past it. Another within stuntComboTime s counts
-- up the combo (stuntComboPay). Any bump ends it (a cop's bullet is damage
-- too, but no bump: D.shotDamage). The same car pays again
-- only after stuntCarAgain s.
--
-- The cash and the personal bests are persist.lua's (P.stunt); the file is
-- written once a combo or a jump is over, not at every near miss.
-- On HUD line 1 a near miss shows only on a free line, and while you're
-- wanted or on a job only a finished combo does, so nothing that matters
-- waits for one.

local X = {}

local career = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")
local missions = require("scripts/ModtownMadness/missions")
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local rampage = require("scripts/ModtownMadness/rampage")

local cfg, log, D = nil, function() end, {}
local S = nil
local sqrt, abs, max, min = math.sqrt, math.abs, math.max, math.min

local KEY = "stunt"
local TRACK = 14    -- m between the middles of two cars (plus their half lengths) a pass is followed in
local GONE = 6      -- m between the bodies at which a pass is over

function X.reset()
  S = { t = 0, near = {}, skip = {}, paidCar = {}, spots = {}, cops = {}, copsIn = 0, combo = nil, pend = {},
        last = nil, vel = nil, fly = nil, land = nil, touchAt = -99, unsaved = false,
        stats = { jumps = 0, flights = 0, misses = 0, passes = 0, bumps = 0, cash = 0, teleports = 0 } }
end

-- missions: fn(kind, e) at each near miss ("miss": e.n in a row), jump ("jump":
-- e.metres, e.from) and bump ("bump": e.jolt, m/s). nil: no more. All gone at
-- the next level's start. With stunts = false they're told all the same, no cash
local listeners = {}

function X.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  listeners = {}
  X.reset()
end

function X.listen(name, fn) listeners[name] = fn end
local function tell(kind, e)
  for name, fn in pairs(listeners) do
    local ok, err = pcall(fn, kind, e)
    if not ok then log("stunt: listener '%s' error: %s", name, tostring(err)) end
  end
end

local function money(n) return string.format("$%d", n) end
local function trace(kind, e) if X.trace then X.trace(kind, e) end end

-- wanted, or a job or mission running: its messages come first
local function quiet()
  return D.wanted() > 0 or missions.active() or taxi.busy() or delivery.busy() or getaway.busy() or rampage.busy()
end

-- line 1 free, or ours
local function lineFree()
  local h = hudline.state()
  return h == nil or ((h.cur == nil or not h.cur.up or h.cur.key == KEY) and #h.queue == 0)
end

local function say(text, secs, kind, wait)
  if not cfg.stunts then return false end
  local free = lineFree()
  if not free and not wait then return false end
  D.hud(text, secs, kind, KEY)
  S.lastText = text
  -- (a line-1 message blanks line 2 until the next refresh: the jobs' text back at once)
  local line = free and D.wanted() == 0 and D.line2 and D.line2()
  if line and line ~= "" then pcall(function() Player.HUD:SetMessage2(hudline.pad(line)) end) end
  return true
end

local function pay(amount, jump, combo)
  if not cfg.stunts then return false end
  S.stats.cash = S.stats.cash + amount
  S.unsaved = true
  return career.stunt(amount, jump, combo)
end

-------------------------------------------------------------------------------
-- jumps
-------------------------------------------------------------------------------
-- how much of its pay a jump from `p` is worth: less at each go from the
-- same spot, all of it again stuntSpotForget s after the last
local function spotShare(p)
  local spot, list = nil, S.spots
  for i = #list, 1, -1 do
    local s = list[i]
    if S.t - s.at > cfg.stuntSpotForget then table.remove(list, i)
    elseif s.p:Dist(p) < cfg.stuntSpotRange then spot = s end
  end
  if not spot then spot = { p = p, n = 0 }; list[#list + 1] = spot end
  spot.n, spot.at = spot.n + 1, S.t
  return cfg.stuntSpotPay[spot.n] or 0
end

function X.jumpPay(air)
  return min(cfg.stuntJumpMax, cfg.stuntJumpBase + cfg.stuntJumpPerSec * max(0, air - cfg.stuntAirMin))
end

local function round5(x) return math.floor(x / 5 + 0.5) * 5 end

local function jumped(f)
  local amount = round5(X.jumpPay(f.air) * spotShare(f.from))
  local metres = math.floor(f.dist + 0.5)
  local best = pay(amount, metres, nil)
  S.stats.jumps = S.stats.jumps + 1
  log("stunt: jump %d m, %.2f s, %+.1f m: $%d%s", metres, f.air, f.to.y - f.from.y, amount, best and " (best)" or "")
  local text = string.format("%s %d m, %.1f s", best and "Best jump!" or "Jump!", metres, f.air)
  if amount > 0 then text = text .. "  " .. money(amount) end
  say(text, 2.5, quiet() and "hint" or "info", true)
  tell("jump", { metres = metres, from = f.from })
end

-- why a flight doesn't count, or nil
local function flightFault(f)
  if f.air < cfg.stuntAirMin then return "short" end
  if f.speed < cfg.stuntJumpSpeed then return "slow" end
  if f.shoved then return "shoved" end
  -- free fall: down by g every second, whatever the take-off (a car on its
  -- roof or hung up on something has no wheel on the ground either)
  if f.fall < cfg.stuntFallMin then return "not free fall" end
  if f.dist < cfg.stuntJumpDist then return "no distance" end
  return nil
end

local function wrecked(dmg) return dmg.MaxDamage > 0 and dmg.DamageAmount >= dmg.MaxDamage end

local function updateJump(p, vel, speed, m, dmg)
  local sim = Player.Car.CarSim
  local ground = sim:OnGround()
  ground = ground ~= 0 and ground ~= false
  local f, l = S.fly, S.land
  if not ground then
    if not f then
      if l and S.t - l.touch < 0.06 then
        -- (one wheel clipped a kerb: the same flight)
        S.fly, S.land = l, nil
        l.touch = nil
      else
        -- (a hop while the last landing is settling belongs to that landing)
        if l then l.hop = true end
        S.fly = { from = p, at = S.t, vy = vel.y, speed = speed, dmg = l and l.dmg or dmg.DamageAmount, hop = l ~= nil,
                  shoved = S.t - S.touchAt < 1.0, wet = D.waterEntries() }
      end
    end
  elseif f then
    S.fly = nil
    if not f.hop or S.t - f.at >= cfg.stuntAirMin then
      f.touch, f.to, f.air = S.t, p, S.t - f.at
      f.dist = sqrt((p.x - f.from.x) ^ 2 + (p.z - f.from.z) ^ 2)
      f.fall = max(f.fall or 0, (f.vy - (S.fallVy or vel.y)) / max(0.01, f.air))
      f.fault = flightFault(f)
      S.stats.flights = S.stats.flights + 1
      trace("flight", f)
      if not f.fault then
        -- (a big bounce: one jump, the longer of the two flights)
        if l and l.air >= f.air then l.touch = S.t
        else
          f.dmg = l and l.dmg or f.dmg
          S.land = f
        end
      end
    end
  end
  S.fallVy = vel.y  -- (the frame before the touch-down)
  l = S.land
  if l and not S.fly and S.t - l.touch >= cfg.stuntLandTime then
    S.land = nil
    local up = m:GetRow(1).y
    local why = up < 0.7 and "not upright" or speed < cfg.stuntLandSpeed and "stopped" or wrecked(dmg) and "wrecked"
                or dmg.DamageAmount - l.dmg > cfg.stuntLandDamage * dmg.MaxDamage and "crashed"
                or D.waterEntries() ~= l.wet and "in the water" or nil
    trace("landing", { fault = why, up = up, speed = speed, damage = (dmg.DamageAmount - l.dmg) / max(1, dmg.MaxDamage) })
    if why then log("stunt: jump of %.0f m, %.2f s doesn't count: %s", l.dist, l.air, why) else jumped(l) end
  end
end

-------------------------------------------------------------------------------
-- near misses
-------------------------------------------------------------------------------
-- a car's box on the ground: middle, half sizes, its right and back axes
local function box(m, front, back, side)
  local p, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
  local rl, bl = sqrt(r.x * r.x + r.z * r.z), sqrt(b.x * b.x + b.z * b.z)
  if rl < 0.3 or bl < 0.3 then return nil end  -- (on its side)
  local o = { rx = r.x / rl, rz = r.z / rl, bx = b.x / bl, bz = b.z / bl, hw = side, hl = (front + back) / 2, y = p.y }
  local mid = (back - front) / 2
  o.x, o.z = p.x + o.bx * mid, p.z + o.bz * mid
  return o
end

local function cornerGap(a, b)  -- the nearest of b's corners to a's box, squared
  local best = math.huge
  for i = -1, 1, 2 do
    for j = -1, 1, 2 do
      local dx = b.x + b.rx * b.hw * i + b.bx * b.hl * j - a.x
      local dz = b.z + b.rz * b.hw * i + b.bz * b.hl * j - a.z
      local ex = max(0, abs(dx * a.rx + dz * a.rz) - a.hw)
      local ez = max(0, abs(dx * a.bx + dz * a.bz) - a.hl)
      best = min(best, ex * ex + ez * ez)
    end
  end
  return best
end
local function gapOf(a, b) return sqrt(min(cornerGap(a, b), cornerGap(b, a))) end

local function endCombo()
  local c = S.combo
  S.combo = nil
  if not c then return end
  trace("combo", c)
  if c.n > 1 then log("stunt: %d near misses in a row: $%d", c.n, c.cash) end
  -- (waits for a free line: in a chase one is nearly always up)
  if c.quiet and c.n > 1 then say(string.format("%d near misses  %s", c.n, money(c.cash)), 1.5, "hint", true) end
end

local function missed(e)
  local c = S.combo or { n = 0, cash = 0 }
  S.combo = c
  c.n, c.at = c.n + 1, S.t
  local closer = 1 - min(1, e.gap / cfg.stuntNearGap)
  local base = cfg.stuntNearPay[1] + (cfg.stuntNearPay[2] - cfg.stuntNearPay[1]) * closer
  local amount = round5(base * (cfg.stuntComboPay[min(c.n, #cfg.stuntComboPay)]))
  c.cash = c.cash + amount
  S.stats.misses = S.stats.misses + 1
  local best = pay(amount, nil, c.n)
  log("stunt: near miss of %s, %.2f m at %.0f m/s, x%d: $%d%s", e.key, e.gap, e.speed, c.n, amount, best and " (best)" or "")
  tell("miss", { n = c.n })
  if quiet() then c.quiet = true; return end
  local text = c.n == 1 and "Near miss!  " .. money(amount)
               or string.format("%s x%d  %s", best and "Best near miss" or "Near miss", c.n, money(amount))
  say(text, 1.5, "hint")
end

local function passed(e)
  S.stats.passes = S.stats.passes + 1
  local fault = e.touched and "touched" or e.gap > cfg.stuntNearGap and "wide" or e.speed < cfg.stuntNearSpeed and "slow"
                or e.closing < cfg.stuntNearClosing and "alongside" or e.theirs < cfg.stuntNearMoving and "standing"
                or S.t - (S.paidCar[e.key] or -1e9) < cfg.stuntCarAgain and "again" or nil
  e.fault = fault
  trace("pass", e)
  if not fault then
    S.paidCar[e.key] = S.t
    S.pend[#S.pend + 1] = { at = S.t + 0.3, e = e }  -- (paid once nothing came of it)
  end
end

local function updateNear(p, vel, speed, m)
  local size = Player.Car.CarSim.Size
  local mine = nil
  -- key: a traffic index, or -1 - a police index; theirVel(om): asked for only when it's near
  local function look(key, om, theirVel, front, back, side)
    local op = om:GetRow(3)
    local e = S.near[key]
    local far = TRACK + front + size.z / 2
    local dx, dz = op.x - p.x, op.z - p.z
    local d2 = dx * dx + dz * dz
    if d2 > far * far then
      -- (not looked at again before it could be here, both of us at 45 m/s)
      S.skip[key] = S.t + min(0.4, (sqrt(d2) - far) / 90)
      return
    end
    if abs(op.y - p.y) > 2.5 then return end
    mine = mine or box(m, size.z / 2, size.z / 2, size.x / 2)
    local other = mine and box(om, front, back, side)
    if not other then return end
    local along = (other.x - mine.x) * mine.bx + (other.z - mine.z) * mine.bz  -- (+: behind you)
    if not e then
      e = { key = key < 0 and "police #" .. (-1 - key) or "traffic #" .. key, ahead = along < 0, gap = math.huge }
      S.near[key] = e
    end
    e.seen = S.t
    local gap = gapOf(mine, other)
    if gap < e.gap then
      theirVel = theirVel(om)
      local vx, vz = vel.x - theirVel.x, vel.z - theirVel.z
      e.gap, e.speed, e.closing = gap, speed, sqrt(vx * vx + vz * vz)
      e.theirs = sqrt(theirVel.x * theirVel.x + theirVel.z * theirVel.z)
    end
    e.now = gap
    if gap < cfg.stuntTouchGap then
      e.touched = true
      -- (a police car at your side pushes without a jolt; the boxes of a
      -- traffic car just passed can meet too, with no contact at all: only
      -- a bump makes that a shove)
      if key < 0 then S.touchAt = S.t end
    end
    if e.ahead and not e.done and along > 0 and (gap > GONE or along > mine.hl + other.hl) then
      e.done = true
      passed(e)
    end
  end
  for _, i in ipairs(D.nearTraffic(p, 25) or {}) do
    local amb = S.t >= (S.skip[i] or 0) and AIMAP:Vehicle(i)
    if amb and D.live(amb) then
      look(i, amb:GetMatrix(), function(om) return om:GetRow(2) * -(amb.Speed or 0) end, amb.FrontBumperDistance, amb.BackBumperDistance,
           max(amb.LSideDistance, amb.RSideDistance))
    end
  end
  -- (the police cars about: looked up 4 times a second)
  S.copsIn = S.copsIn - S.dt
  if S.copsIn <= 0 then
    S.copsIn, S.cops = 0.25, {}
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and not D.stolen()[i] and cop.Car.Instance:GetMatrix():GetRow(3):Dist(p) < 60 then S.cops[#S.cops + 1] = i end
    end
  end
  for _, i in ipairs(S.cops) do
    if not D.stolen()[i] and S.t >= (S.skip[-1 - i] or 0) then
      local car = AIMAP:Police(i).Car
      look(-1 - i, car.Instance:GetMatrix(), function() return car:GetICS().Velocity end, 2.4, 2.4, 1.0)
    end
  end
  for key, e in pairs(S.near) do if e.seen ~= S.t then S.near[key] = nil end end
end

-- a bump: whatever is near was touched, the combo is over
local function bump(jolt, damage)
  S.stats.bumps = S.stats.bumps + 1
  trace("bump", { jolt = jolt, damage = damage })
  tell("bump", { jolt = jolt })
  for _, e in pairs(S.near) do
    e.touched = true
    -- (shoved: a real jolt with a moving car right there; e.now is a frame old)
    if jolt > cfg.stuntBump and (e.now or 99) < 1 and (e.theirs or 0) > cfg.stuntNearMoving then S.touchAt = S.t end
  end
  S.pend = {}
  endCombo()
end

-------------------------------------------------------------------------------
-- every frame. active: you drive (not on foot, getting in or out, busted...)
-------------------------------------------------------------------------------
local function drop()
  S.near, S.skip, S.pend, S.fly, S.land, S.last, S.vel = {}, {}, {}, nil, nil, nil, nil
  endCombo()
end

local function save()
  if S.unsaved and not S.combo then S.unsaved = false; career.save("stunts") end
end

function X.update(dt, active)
  if not S or not (cfg.stunts or next(listeners)) then return end
  S.t, S.dt = S.t + dt, dt
  if not active then
    if S.last then drop(); save() end
    return
  end
  local car = Player.Car
  local ics = car:GetICS()
  local q, w = ics:GetPosition(), ics.Velocity
  local p, vel = Vector3(q.x, q.y, q.z), Vector3(w.x, w.y, w.z)  -- (copies: both are live)
  local dmg = car.CarDamage
  local switches = D.switches()
  -- put somewhere else (a reset, a respawn, a test), or another car
  if S.last then
    local moved, could = p:Dist(S.last), max(sqrt(vel.x ^ 2 + vel.y ^ 2 + vel.z ^ 2), S.speed3 or 0) * dt * 1.5 + 2
    if switches ~= S.switches or moved > could then
      S.stats.teleports = S.stats.teleports + 1
      trace("teleport", { moved = moved, could = could })
      drop()
    end
  end
  local speed = sqrt(vel.x * vel.x + vel.z * vel.z)
  if S.last then
    local jolt = sqrt((vel.x - S.vel.x) ^ 2 + (vel.z - S.vel.z) ^ 2)
    -- (less what the cops' shots did: copguns.lua adds its hits up)
    local shots = D.shotDamage()
    local hurt = dmg.DamageAmount - S.dmg - max(0, shots - S.shots) * dmg.MaxDamage
    if jolt > cfg.stuntBump + 20 * dt or hurt > 1 then bump(jolt, hurt) end
    if speed > 8 then updateNear(p, vel, speed, car.Instance:GetMatrix()) elseif next(S.near) then S.near = {} end
    updateJump(p, vel, speed, ics:GetMatrix(), dmg)
    if S.pend[1] and S.t >= S.pend[1].at then missed(table.remove(S.pend, 1).e) end
    if S.combo and not S.pend[1] and S.t - S.combo.at > cfg.stuntComboTime then endCombo() end
    save()
  end
  S.shots = D.shotDamage()
  S.last, S.vel, S.dmg, S.switches, S.speed3 = p, vel, dmg.DamageAmount, switches, sqrt(speed * speed + vel.y * vel.y)
end

-- tests
function X.state() return S end

return X
