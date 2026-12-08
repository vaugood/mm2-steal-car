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

return W
