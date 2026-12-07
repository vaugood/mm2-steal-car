-- Modtown Madness 2: a chasing cop blocks the way out ahead of your car.
--
-- When your car is slow or stopped and the cops close in (they brake and
-- stop around you, see steerCops in main.lua), one of them (the blocker)
-- doesn't stop behind you: it drives round your car and stops in front of
-- it, on your car's line, so driving straight off runs into it. The others
-- close in from behind as before.
--
-- Needs the modtown hook (aiPoliceOfficer SetChaseTarget / SetSpeedCap,
-- set every frame): the blocker is sent to a point instead of your car, and
-- its speed is capped along a braking curve to that point. A cop coming from
-- behind first aims beside your car (copBlockPassOffset to the side), so it
-- passes you instead of driving through you (the cops' route ignores the
-- player's car), then turns in to the point ahead. No point is used where a
-- wall would be in the way (rays from your car); a blocker that stops
-- getting closer is given up for a while (stuck), and the normal box-in
-- takes over. Busting is unchanged: the blocker stops within bustDistance.

local B = {}

local cfg = nil
local log = function() end

local blocker = nil  -- { i, phase = "pass"/"block"/"hold", side = 1/-1, hold = spot, best, stuckT, t }
local banned = {}    -- cop index -> os.clock() until which it isn't picked again
local stats = nil

local function newStats()
  return { picked = 0, frames = 0, passFrames = 0, blockFrames = 0, holdFrames = 0, noRoom = 0, stuck = 0, released = 0,
           why = nil, point = nil, phase = nil, cop = nil }
end
stats = newStats()

function B.init(config, logFn)
  cfg = config
  log = logFn or log
end

function B.reset()
  blocker, banned = nil, {}
  stats = newStats()
end

-- Is a blocker holding its spot in front of the car?
function B.holding() return blocker ~= nil and blocker.phase == "hold" end

-- tests: counters, and the current blocker ({ i, phase, ... } or nil)
function B.stats() return stats, blocker end

local function v(x, y, z) return Vector3(x, y, z) end

local function flatUnit(a)
  local len = math.sqrt(a.x * a.x + a.z * a.z)
  if len < 1e-6 then return v(0, 0, -1) end
  return v(a.x / len, 0, a.z / len)
end

local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

-- No wall within `len` m along `dir` from `from`, at the centre and
-- `half` m to either side (rays ~1 m up; PHYS:Collide doesn't see cars).
local function stripClear(from, dir, right, len, half)
  for _, off in ipairs({ 0, -half, half }) do
    local o = from + right * off + v(0, 1.0, 0)
    if PHYS:Collide(o, o + dir * len) then return false end
  end
  return true
end

-- Road under `p` within a few metres of height `y` (not a drop or a roof).
local function groundNear(p, y)
  local hit = PHYS:Collide(v(p.x, y + 3, p.z), v(p.x, y - 4, p.z))
  return hit ~= nil
end

-- Where a blocker should stop for the car with matrix `m` moving at `vel`:
-- { pos, fwd, right, point } or nil and why not.
local function blockGeometry(m, vel)
  local pos = m:GetRow(3)
  local fwd = flatUnit(m:GetRow(2) * -1.0)  -- cars face -Z
  local right = flatUnit(m:GetRow(0))
  local rolling = math.max(0, vel.x * fwd.x + vel.z * fwd.z)
  local ahead = cfg.copBlockAhead + rolling * cfg.copBlockLead
  if not stripClear(pos, fwd, right, ahead + cfg.copBlockClear, 1.2) then return nil, "wall ahead" end
  local point = pos + fwd * ahead
  if not groundNear(point, pos.y) then return nil, "no road ahead" end
  return { pos = pos, fwd = fwd, right = right, point = point }
end

-- How far (up to `len`) from `from` along `dir` before a wall, ~1 m up.
local function clearDist(from, dir, len)
  local o = from + v(0, 1.0, 0)
  local hit = PHYS:Collide(o, o + dir * len)
  return hit and hit.NormalizedDistance * len or len
end

-- Can a cop pass the car on side `s` (1 right, -1 left): no wall between
-- the car and the passing line, nor along it from behind the car to the
-- spot ahead.
local function sideClear(g, s)
  local off = cfg.copBlockPassOffset
  if clearDist(g.pos, g.right * s, off + 1.2) < off + 1.2 then return false end
  return stripClear(g.pos + g.right * (s * off) - g.fwd * 10, g.fwd, g.right, cfg.copBlockAhead + 10, 1.0)
end

-- The AI's route asks for `distance to its end - 12.5` m/s (the hook's copy
-- of FollowPerpetrator), so a cop whose chase target is within ~12.5 m
-- stops. The point it is sent to is therefore kept far enough off (a
-- "carrot" further along the line it should drive), and the speed cap
-- (a braking curve to the real spot) is what stops it.
local function carrotDistance(cap)
  return math.max(cfg.copBlockCarrot, 12.5 + cap + 2)
end

local function speedTo(d, stop)
  return math.sqrt(2 * cfg.copBrakeDecel * math.max(0, d - stop))
end

function B.release(why)
  if blocker then
    stats.released = stats.released + 1
    stats.lastRelease = why
    log("cop #%d stops blocking (%s)", blocker.i, why)
  end
  blocker = nil
end

-- One frame of blocking. `chasers`: { { i, cop, d } } (chasing cops), `car`:
-- the player's vehCar, slow or stopped (or driving at a blocker that holds). Steers the blocker (SetChaseTarget
-- + SetSpeedCap) and returns { [cop index] = true } for the cops it
-- steered, which the caller then leaves alone; nil when nobody blocks.
function B.steer(chasers, car, dt)
  local ics = car:GetICS()
  local g, why = blockGeometry(car.Instance:GetMatrix(), ics.Velocity)
  stats.why = why
  if not g then
    if blocker then B.release(why) end
    stats.noRoom = stats.noRoom + 1
    return nil
  end
  stats.point = g.point
  local now = os.clock()
  local byIndex = {}
  for _, c in ipairs(chasers) do byIndex[c.i] = c end
  if blocker and not byIndex[blocker.i] then B.release("not chasing") end
  if not blocker then
    -- the chaser nearest to the point ahead (a cop coming from the front
    -- or a side road gets there without passing the car)
    local best, bestD = nil, math.huge
    for _, c in ipairs(chasers) do
      if not (banned[c.i] and banned[c.i] > now) and not c.cop.IsDamagedOut then
        local p = c.cop.Car.Instance:GetMatrix():GetRow(3)
        local r = p - g.pos
        -- not one already close behind the car: it would have to pull out
        -- round it from a standstill and shoves it (seen in sf)
        local behind = r.x * g.fwd.x + r.z * g.fwd.z < 0
        if not (behind and flatDist(p, g.pos) < cfg.copBlockPickMin) then
          local d = flatDist(p, g.point)
          if d < bestD then best, bestD = c, d end
        end
      end
    end
    if not best then return nil end
    blocker = { i = best.i, phase = nil, side = nil, best = math.huge, stuckT = 0, t = 0 }
    stats.picked = stats.picked + 1
    log("cop #%d blocks the way ahead (%.0f m from the spot)", best.i, bestD)
  end
  local c = byIndex[blocker.i]
  local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
  local rel = cp - g.pos
  local lz = rel.x * g.fwd.x + rel.z * g.fwd.z      -- ahead of the car's centre
  local lx = rel.x * g.right.x + rel.z * g.right.z  -- to its right
  -- there and stopped: hold that spot (full brake) while it's still in
  -- front of the car, so driving at it runs into it; if the car gets level
  -- with it or turns away, block anew
  if blocker.phase == "hold" then
    local r = blocker.hold - g.pos
    local hz, hx = r.x * g.fwd.x + r.z * g.fwd.z, r.x * g.right.x + r.z * g.right.z
    if hz < cfg.copBlockHoldMin or math.abs(hx) > cfg.copBlockHoldSide then
      blocker.phase, blocker.hold = "block", nil
      blocker.best, blocker.stuckT = math.huge, 0
    else
      c.cop:SetChaseTarget(blocker.hold)
      c.cop:SetSpeedCap(0)
      stats.holdFrames = stats.holdFrames + 1
      stats.frames = stats.frames + 1
      stats.phase, stats.cop, stats.target = "hold", blocker.i, blocker.hold
      return { [c.i] = true }
    end
  end
  -- behind the car: pass it on one side first (hysteresis: back to passing
  -- only if it falls well behind again)
  if blocker.phase ~= "pass" and lz < cfg.copBlockPassUntil - 4 then blocker.phase = "pass" end
  if blocker.phase ~= "block" and lz >= cfg.copBlockPassUntil then blocker.phase = "block" end
  if blocker.phase == nil then blocker.phase = lz < cfg.copBlockPassUntil and "pass" or "block" end
  -- right behind the car, in line with it: it can't pull out from there
  -- without pushing the car; leave it to the normal box-in (it stops)
  if blocker.phase == "pass" and lz < 0 and lz > -cfg.copBlockInLine and math.abs(lx) < 2.4 then
    banned[blocker.i] = now + cfg.copBlockBanTime
    B.release("in line right behind the car")
    return nil
  end
  -- speed: a braking curve to the spot ahead, and slow while passing close
  local dPoint = flatDist(cp, g.point)
  local cap = speedTo(dPoint, cfg.copBlockStop)
  local near = flatDist(cp, g.pos) < cfg.copBlockPassNear
  if near then cap = math.min(cap, cfg.copBlockPassSpeed) end
  local reach = carrotDistance(cap)
  local target
  if blocker.phase == "pass" and near then
    -- onto a line copBlockPassOffset to the side of the car, aiming `reach`
    -- ahead of the cop along it (it closes in on the line as it goes)
    local s = blocker.side or (lx >= 0 and 1 or -1)
    if not sideClear(g, s) then s = -s end
    if not sideClear(g, s) then
      banned[blocker.i] = now + cfg.copBlockBanTime
      stats.noRoom = stats.noRoom + 1
      B.release("no room to pass")
      return nil
    end
    blocker.side = s
    local base = g.pos + g.right * (s * cfg.copBlockPassOffset)
    local along = lz + reach
    if along > 2 then along = math.min(along, clearDist(base, g.fwd, along + 2) - 2) end
    target = base + g.fwd * along
    stats.passFrames = stats.passFrames + 1
  else
    -- to the spot, and on past it along the same line (walls permitting)
    local dir = g.point - cp
    local len = math.sqrt(dir.x * dir.x + dir.z * dir.z)
    if len > 0.5 then
      dir = v(dir.x / len, 0, dir.z / len)
      local extra = math.max(0, reach - len)
      extra = math.max(0, math.min(extra, clearDist(g.point, dir, extra + 2) - 2))
      target = g.point + dir * extra
    else
      target = g.point
    end
    if blocker.phase == "pass" then stats.passFrames = stats.passFrames + 1 else stats.blockFrames = stats.blockFrames + 1 end
  end
  local vel = c.cop.Car:GetICS().Velocity
  if blocker.phase == "block" and dPoint < cfg.copBlockHoldRadius and math.sqrt(vel.x * vel.x + vel.z * vel.z) < 1.0 then
    blocker.phase, blocker.hold = "hold", cp
    log("cop #%d holds %.1f m ahead of the car, %.1f m to the side", blocker.i, lz, lx)
  end
  stats.phase, stats.cop, stats.target = blocker.phase, blocker.i, target
  stats.frames = stats.frames + 1
  c.cop:SetChaseTarget(target)
  if cap < cfg.copBrakeFrom then c.cop:SetSpeedCap(cap) end

  -- stuck (in a wall, a jam, routed the wrong way): give it up for a while
  blocker.t = blocker.t + dt
  if dPoint < blocker.best - 2 then
    blocker.best, blocker.stuckT = dPoint, 0
  elseif dPoint > cfg.copBlockStop + 4 then
    blocker.stuckT = blocker.stuckT + dt
    if blocker.stuckT >= cfg.copBlockStuckTime then
      stats.stuck = stats.stuck + 1
      banned[blocker.i] = now + cfg.copBlockBanTime
      B.release(string.format("stuck %.0f m from the spot", dPoint))
      return nil
    end
  end
  return { [c.i] = true }
end

return B
