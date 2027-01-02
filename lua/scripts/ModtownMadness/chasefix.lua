-- Modtown Madness 2: play-test 26 chase fixes (chase-fixes branch).
--
-- * Still by displacement (stillByDisplacement): a car wedged against a
--   wall with the throttle held spins its wheels (physics speed 3-5 m/s)
--   and creeps ~2 m in 20 s. main.lua's playerStill() judged by speed and
--   throttle, so it counted as "moving": a chasing cop 8-14 m off never
--   busted you, and with no cop near the escape count ran (pt26_wall_spin).
--   Here the car's position is sampled while you're in it; when it has
--   gone less than stillMoved m from every spot of the last stillWindow s
--   it's still, whatever the wheels do.
-- * Reset grace (bustResetGrace): the game's water reset (and any other
--   jump of the player car the game makes) puts the car back on a kerb,
--   maybe right beside the cops: at 3 stars you were busted ~2 s later.
--   For bustResetGrace s after such a jump no bust can start.
--
-- main.lua calls update(dt, ...) each frame of updateWanted; carStill(),
-- moved() and graceLeft() answer from what it saw.

local C = {}
local cfg, log = nil, function() end

local samples = {}  -- { t, x, z } of the car while you're in it, oldest first
local now = 0
local last = nil     -- the car's position last frame (nil: on foot / just got in)
local grace = 0      -- s of reset grace left
local footGrace = 0  -- ...that counts on foot as well
local waterResets = nil
local stats = { graces = 0, jumps = 0, waterResets = 0, lastWhy = nil, lastJump = nil }

local function flat(ax, az, bx, bz) local dx, dz = ax - bx, az - bz; return math.sqrt(dx * dx + dz * dz) end

function C.init(config, logFn)
  cfg = config
  log = logFn or log
  C.reset()
end

function C.reset()
  samples, now, last, grace, footGrace, waterResets = {}, 0, nil, 0, 0, nil
  stats = { graces = 0, jumps = 0, waterResets = 0, lastWhy = nil, lastJump = nil }
end

local function startGrace(why)
  local g = tonumber(cfg.bustResetGrace) or 0
  if g <= 0 then return end
  grace = g
  stats.graces, stats.lastWhy = stats.graces + 1, why
  log("reset grace: %s: no bust for %.1f s", why, g)
end

-- s without a bust from now (missions.lua: the stars come while you stand at
-- a kerb; with a cop parked near it you were BUSTED 2.4 s after "Go!")
-- foot: on foot too (store.lua); without it only a car is let off
function C.headStart(why, s, foot)
  if foot then footGrace = math.max(footGrace, s) end
  if s <= grace then return end
  grace = s
  stats.graces, stats.lastWhy = stats.graces + 1, why
  log("head start: %s: no bust for %.1f s", why, s)
end

-- s left without a bust on foot
function C.footGraceLeft() return footGrace end

-- Each frame (main.lua's updateWanted). inCar: you drive `pos` (the car's
-- position); resets: the water reset count (world.carWaterStats().resets).
function C.update(dt, inCar, pos, resets)
  now = now + dt
  if grace > 0 then grace = math.max(0, grace - dt) end
  footGrace = math.max(0, footGrace - dt)
  if resets and waterResets and resets > waterResets then
    stats.waterResets = stats.waterResets + 1
    startGrace("the game's water reset")
  end
  waterResets = resets
  if not inCar or not pos then
    samples, last = {}, nil
    return
  end
  -- a jump no car drives: the game put it somewhere (its water reset, a
  -- reset of its own); also the mod's own moves and test teleports
  local jump = tonumber(cfg.bustResetJump) or 20
  if last and flat(pos.x, pos.z, last.x, last.z) > jump then
    stats.jumps = stats.jumps + 1
    stats.lastJump = flat(pos.x, pos.z, last.x, last.z)
    samples = {}
    startGrace(string.format("the car jumped %.0f m", stats.lastJump))
  end
  last = { x = pos.x, z = pos.z }
  local every = cfg.stillSample or 0.1
  local n = #samples
  if n == 0 or now - samples[n].t >= every then samples[n + 1] = { t = now, x = pos.x, z = pos.z } end
  -- keep one sample at or past the window's start
  local window = cfg.stillWindow or 2.0
  while #samples > 2 and now - samples[2].t >= window do table.remove(samples, 1) end
end

-- The farthest the car is now from any spot of the last stillWindow s, or
-- nil while there isn't stillWindow s of it yet (just got in, a jump).
function C.moved()
  local n = #samples
  if n < 2 then return nil end
  local window = cfg.stillWindow or 2.0
  if now - samples[1].t < window * 0.9 then return nil end
  local p = samples[n]
  local far = 0
  for k = 1, n - 1 do
    local d = flat(p.x, p.z, samples[k].x, samples[k].z)
    if d > far then far = d end
  end
  return far
end

-- In a car: has it stayed put (stillMoved m) for stillWindow s?
function C.carStill()
  if not cfg.stillByDisplacement then return false end
  local m = C.moved()
  return m ~= nil and m < (cfg.stillMoved or 1.0)
end

function C.graceLeft() return grace end
function C.stats() return stats end

return C
