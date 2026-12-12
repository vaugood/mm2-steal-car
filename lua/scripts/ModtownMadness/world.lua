-- Modtown Madness 2: where you are in the city's geometry.
--
--   * the ground under a spot, and whether a spot is on the city's top
--     surface (respawn spots: London's AI map has pavements on Tube
--     platforms and in the void under the streets);
--   * deep water (drowning on foot).
--
-- Vertical probes are kept short (one long vertical PHYS:Collide can crash
-- the renderer in some rooms: docs/lua-api-notes.md, "Ped ground snap").

local W = {}

local cfg = nil
local log = function() end

local function v(x, y, z) return Vector3(x, y, z) end

function W.init(config, logFn)
  cfg = config
  log = logFn or log
end

-- Ground height under `p` (nil if none within reach): 4 m up to 20 m down.
function W.groundAt(p)
  local hit = PHYS:Collide(p + v(0, 4, 0), p - v(0, 20, 0))
  return hit and hit.Point.y or nil
end

-- Nothing solid from `height` m above `p` down to 1.5 m above it, in
-- probes of respawnProbeStep. False under a street, a bridge or a roof.
function W.openAbove(p, height)
  local step = cfg.respawnProbeStep or 20
  local top = p.y + height
  local bottom = p.y + 1.5
  while top > bottom do
    local low = math.max(bottom, top - step)
    if PHYS:Collide(v(p.x, top, p.z), v(p.x, low, p.z)) then return false end
    top = low
  end
  return true
end

-- A spot on the city's top surface: ground right under it, within
-- respawnGroundGap of the spot's own height, and open sky above.
function W.onTopSurface(p)
  local g = W.groundAt(p)
  if g == nil or math.abs(g - p.y) > (cfg.respawnGroundGap or 1.5) then return false end
  return W.openAbove(v(p.x, g, p.z), cfg.respawnOpenAbove or 40)
end

-------------------------------------------------------------------------------
-- deep water
-------------------------------------------------------------------------------
-- The ped's ground snap stands it on the sea bed (sf bay: a flat floor at
-- y -2 under the water), so you could walk out across the bay and lose any
-- wanted level. The game resets a car that ends up below the water level
-- of a room flagged HasWater (mmSingleRoam::EscapeDeepWater: a splash,
-- then back on the road); on foot that's drowning (main.lua: WASTED, the
-- normal wasted respawn). Room and water level from the level itself:
-- Level:FindRoomId, GetRoomInfo(room).Flags & 4 (HasWater),
-- Level:GetWaterLevel(room).
local water = nil
local function newWater()
  return { room = nil, level = nil, depth = nil, inFor = 0, drowned = 0, checkIn = 0 }
end
water = newWater()

function W.reset() water = newWater() end
function W.waterStats() return water end

-- Water depth over the feet at `p` (nil: not in a water room).
function W.waterDepth(p)
  local ok, depth = pcall(function()
    local room = Level:FindRoomId(p, water.room or -1)
    water.room = (room and room > 0) and room or nil
    if not water.room then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then water.level = nil; return nil end
    water.level = Level:GetWaterLevel(room)
    return water.level - p.y
  end)
  water.depth = ok and depth or nil
  return water.depth
end

-- Each frame on foot. True once you've been in water deeper than
-- drownDepth for drownTime: drowned. `paused` (in the air, respawning)
-- resets the timer.
function W.updateWater(dt, pos, paused)
  if not cfg.drown or paused or pos == nil then water.inFor = 0; return false end
  if water.inFor == 0 then  -- dry: look every 0.2 s; in the water: every frame
    water.checkIn = water.checkIn - dt
    if water.checkIn > 0 then return false end
    water.checkIn = 0.2
  end
  local depth = W.waterDepth(pos)
  if not (depth and depth > cfg.drownDepth) then water.inFor = 0; return false end
  water.inFor = water.inFor + dt
  if water.inFor < cfg.drownTime then return false end
  water.inFor = 0
  water.drowned = water.drowned + 1
  log("DROWNED at %.1f, %.1f, %.1f (water level %.2f, %.2f m deep)", pos.x, pos.y, pos.z, water.level or -1, depth)
  return true
end

-------------------------------------------------------------------------------
-- a car in deep water
-------------------------------------------------------------------------------
-- In a car the game handles the water itself: "Sleep with the fishes!",
-- then (mmSingleRoam::HitWaterHandler -> EscapeDeepWater, mm2hook) the
-- player's mmPlayer::Reset puts the car back at vehCarSim.ResetPosition /
-- ResetRotation (vehCarSim::Reset 0x4CBA70: the matrix made from a turn
-- about Y by ResetRotation, at ResetPosition). The game sets that spot
-- once, where Cruise starts you; Player:ReInit (stealing, buying, the
-- busted / wasted respawn) sets it to the world origin, so after any
-- rebuild the water put you on a gravel lot at (0, 0.1, 0.15) among the
-- traffic cars parked there (play-test 2026-12-10; water_reset).
-- main.lua now leaves the spot where it puts a rebuilt car; here, as soon
-- as the car is under a water room's level, the spot becomes the kerb of
-- the road nearest to where it went in (`findSpot`: main.lua's
-- sidewalkSpot). The game's message also moves the HUD's two message
-- lines up to mid-screen (mmHUD +0xA20, the `position` of SetMessage;
-- mmHUD::Update 0x42DBC0), and the mod's own lines (the stars, the job
-- line) only ever set line 2, so they stayed there: after the reset
-- `hudFix` puts the lines back at the bottom.
local carWater = nil
function W.resetCar()
  carWater = { checkIn = 0, dry = nil, wet = false, wetFor = 0, last = nil, hudIn = nil,
               stats = { entered = 0, spots = 0, resets = 0, origin = 0, hudFixed = 0, lastSpot = nil, lastReset = nil } }
end
W.resetCar()
function W.carWaterStats() return carWater.stats end

local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end

-- Water over the car's origin at `p` (nil: not a water room). Its own room
-- hint: the on-foot one above belongs to the ped.
local function carDepth(p)
  local ok, depth = pcall(function()
    local room = Level:FindRoomId(p, carWater.room or -1)
    carWater.room = (room and room > 0) and room or nil
    if not carWater.room then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then return nil end
    return Level:GetWaterLevel(room) - p.y
  end)
  return ok and depth or nil
end

-- The reset spot: `pos`, facing `fwd` (flat). ResetRotation is the turn
-- about Y: 0 faces -Z (an identity matrix), so the angle is atan2(-x, -z).
function W.setResetSpot(car, pos, fwd)
  local sim = car.CarSim
  sim.ResetPosition = pos
  if fwd then sim.ResetRotation = math.atan(-fwd.x, -fwd.z) end
end

-- Each frame in a car. `hooks`: findSpot(p) -> { kerb, fwd } or nil,
-- hudFix() puts the HUD's lines back at the bottom.
function W.updateCar(dt, car, hooks)
  local cw = carWater
  local p = car:GetICS():GetPosition()
  -- the game's reset: a jump after the water
  if cw.last and cw.wetFor > 0 and flat(p, cw.last) > (cfg.waterResetJump or 40) then
    local s = cw.stats
    s.resets = s.resets + 1
    local atOrigin = math.sqrt(p.x * p.x + p.z * p.z) < 5
    if atOrigin then s.origin = s.origin + 1 end
    s.lastReset = { from = cw.last, to = v(p.x, p.y, p.z) }
    log("water: the game reset the car from %.1f, %.1f, %.1f to %.1f, %.1f, %.1f (%.0f m)%s", cw.last.x, cw.last.y, cw.last.z,
        p.x, p.y, p.z, flat(p, cw.last), atOrigin and ": the world origin" or "")
    cw.wet, cw.wetFor, cw.hudIn = false, 0, cfg.waterHudFixDelay or 1.0
  end
  cw.last = v(p.x, p.y, p.z)
  if cw.hudIn then
    cw.hudIn = cw.hudIn - dt
    if cw.hudIn <= 0 then
      cw.hudIn = nil
      cw.stats.hudFixed = cw.stats.hudFixed + 1
      if hooks.hudFix then pcall(hooks.hudFix) end
    end
  end
  if cw.wetFor > 0 then cw.wetFor = cw.wetFor + dt; if cw.wetFor > 20 then cw.wetFor = 0 end end
  cw.checkIn = cw.checkIn - dt
  if cw.checkIn > 0 then return end
  cw.checkIn = cfg.waterCheckEvery or 0.25
  local depth = carDepth(p)
  if not (depth and depth > 0) then
    -- dry: where it went in from, if it does
    local up = car:GetICS():GetMatrix():GetRow(1)
    if up.y > 0.8 then cw.dry = v(p.x, p.y, p.z) end
    cw.wet = false
    return
  end
  if cw.wet then return end
  cw.wet, cw.wetFor = true, dt
  local s = cw.stats
  s.entered = s.entered + 1
  local from = cw.dry or p
  log("water: the car is %.2f m under at %.1f, %.1f, %.1f (went in from %.1f, %.1f)", depth, p.x, p.y, p.z, from.x, from.z)
  if not cfg.waterResetToRoad or not hooks.findSpot then return end
  local ok, spot = pcall(hooks.findSpot, from)
  if not ok or not spot then log("water: no kerb found near %.0f, %.0f: the reset spot stays", from.x, from.z); return end
  local kerb = spot.kerb
  local g = W.groundAt(kerb)
  kerb = v(kerb.x, (g or kerb.y) + 0.6, kerb.z)
  -- along the road, the way that leads away from the water
  local fwd = spot.fwd
  local away = v(kerb.x - p.x, 0, kerb.z - p.z)
  if fwd.x * away.x + fwd.z * away.z < 0 then fwd = v(-fwd.x, 0, -fwd.z) end
  W.setResetSpot(car, kerb, fwd)
  s.spots = s.spots + 1
  s.lastSpot, s.lastFwd, s.lastFrom = kerb, fwd, from
  log("water: reset spot set to the kerb at %.1f, %.1f, %.1f (%.0f m from where the car went in)", kerb.x, kerb.y, kerb.z, flat(kerb, from))
end

return W
