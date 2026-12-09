-- Modtown Madness 2 autotest: where a carjacked driver runs (driver-flee
-- branch), measured against the AI map independently of carjack.lua.
--
-- Used by main.lua's carjack scenarios (kind "flee": carjack_flee). For a
-- point it finds the nearest road (aiPath centre line, height counted) and
-- says whether the point is on the roadway: closer to the centre line than
-- the kerb, taken as halfway between the outermost lane line and the
-- sidewalk line on that side (a side without a sidewalk: the lane line +
-- 2 m). Junction boxes aren't paths: a point in one counts against the
-- nearest road leading in, so it reads as "off the road" past its kerb line.
-- Also the game's own aiPath:IsPosOnRoad for comparison.

local R = {}

local CELL = 40
local grid = nil

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function build()
  grid = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for s = 0, n - 2 do
      local a, b = path:GetCenterVertex(s), path:GetCenterVertex(s + 1)
      if flat(a, b) < 200 then
        for cx = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL) do
          for cz = math.floor(math.min(a.z, b.z) / CELL), math.floor(math.max(a.z, b.z) / CELL) do
            local k = cx * 100000 + cz
            grid[k] = grid[k] or {}
            table.insert(grid[k], { i = i, s = s })
          end
        end
      end
    end
  end
end

function R.reset() grid = nil end

-- nearest centre-line segment to p: path index, section, distance, k (0..1)
local function nearestCentre(p)
  if not grid then build() end
  local best = nil
  local cx0, cz0 = math.floor(p.x / CELL), math.floor(p.z / CELL)
  for cx = cx0 - 1, cx0 + 1 do
    for cz = cz0 - 1, cz0 + 1 do
      for _, e in ipairs(grid[cx * 100000 + cz] or {}) do
        local path = AIMAP:Path(e.i)
        local a, b = path:GetCenterVertex(e.s), path:GetCenterVertex(e.s + 1)
        local dx, dz = b.x - a.x, b.z - a.z
        local l2 = dx * dx + dz * dz
        local k = 0
        if l2 > 0 then k = math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l2)) end
        local qx, qz, qy = a.x + dx * k, a.z + dz * k, a.y + (b.y - a.y) * k
        local d = math.sqrt((p.x - qx) ^ 2 + (p.z - qz) ^ 2) + 3 * math.abs(p.y - qy)
        if not best or d < best.score then
          best = { score = d, i = e.i, s = e.s, k = k, dist = math.sqrt((p.x - qx) ^ 2 + (p.z - qz) ^ 2) }
        end
      end
    end
  end
  return best
end

-- { onRoad, lat (signed, from the centre line), kerb (|lat| of the kerb on
-- that side), centre (flat m to the centre line), path, game (IsPosOnRoad) }
function R.roadInfo(p)
  local nc = nearestCentre(p)
  if not nc then return { onRoad = false, lat = 0, kerb = 0, centre = 999, path = -1, game = "none" } end
  local path = AIMAP:Path(nc.i)
  local s = (nc.k > 0.5) and (nc.s + 1) or nc.s
  local c = path:GetCenterVertex(s)
  local sd = path:GetSideDirection(s)
  local function lat(q) return (q.x - c.x) * sd.x + (q.z - c.z) * sd.z end
  local pl = lat(p)
  local kerb = nil
  for side = 0, 1 do
    local lanes = path:GetLaneCount(side)
    local walks = path:GetSidewalkCount(side)
    local outer = lanes > 0 and lat(path:GetLaneVertex(s, lanes - 1, side)) or 0
    local edge
    if walks > 0 then
      local sw = lat(path:GetSidewalkVertex(s, 0, side))
      edge = (outer + sw) / 2
      if math.abs(sw - outer) > 15 then edge = outer + (outer >= 0 and 2 or -2) end -- bad map data
    elseif lanes > 0 then
      edge = outer + (outer >= 0 and 2 or -2)
    end
    if edge and ((edge >= 0) == (pl >= 0)) then kerb = math.abs(edge) end
  end
  kerb = kerb or 4
  local game = "?"
  pcall(function()
    local a, b = path:IsPosOnRoad(p, 0)
    if type(a) == "table" then game = tostring(a[1]) .. "/" .. string.format("%.1f", a[2] or -1)
    else game = tostring(a) .. "/" .. (b and string.format("%.1f", b) or "?") end
  end)
  return { onRoad = math.abs(pl) < kerb, lat = pl, kerb = kerb, centre = nc.dist, path = nc.i, game = game }
end

-- Which side of the car the door is on, against the road: is the door
-- towards the road's centre line (traffic keeping to the right with a
-- left-hand drive, or to the left with a right-hand drive)?
function R.doorTowardsCentre(carPos, door)
  local nc = nearestCentre(carPos)
  if not nc then return nil end
  local path = AIMAP:Path(nc.i)
  local c, sd = path:GetCenterVertex(nc.s), path:GetSideDirection(nc.s)
  local lc = (carPos.x - c.x) * sd.x + (carPos.z - c.z) * sd.z
  local ld = (door.x - c.x) * sd.x + (door.z - c.z) * sd.z
  return math.abs(ld) < math.abs(lc), lc, ld, nc.i, path:GetLaneCount(0) > 0 and path:GetLaneCount(1) > 0
end

-- Which side of its road a traffic car drives on: +1 right, -1 left (its
-- heading against the side its lateral offset is on), or 0.
function R.keepsTo(amb)
  local m = amb:GetMatrix()
  local p = m:GetRow(3)
  local nc = nearestCentre(p)
  if not nc then return 0 end
  local path = AIMAP:Path(nc.i)
  local c, sd = path:GetCenterVertex(nc.s), path:GetSideDirection(nc.s)
  local lc = (p.x - c.x) * sd.x + (p.z - c.z) * sd.z
  if math.abs(lc) < 0.5 then return 0 end
  -- the car's right (row 0) against the direction to the centre line
  local r = m:GetRow(0)
  local toCentre = lc > 0 and -1 or 1
  local rightToCentre = (r.x * sd.x + r.z * sd.z) * toCentre
  -- its right points at the centre: it keeps to the left
  return rightToCentre > 0 and -1 or 1
end

-- Over every traffic car on a road with lanes both ways: how many keep to
-- the right, how many to the left.
function R.handedness()
  local right, left = 0, 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local nc = nearestCentre(amb:GetMatrix():GetRow(3))
      local path = nc and AIMAP:Path(nc.i)
      if path and path:GetLaneCount(0) > 0 and path:GetLaneCount(1) > 0 and nc.dist > 1.0 then
        local k = R.keepsTo(amb)
        if k > 0 then right = right + 1 elseif k < 0 then left = left + 1 end
      end
    end
  end
  return right, left
end

return R
