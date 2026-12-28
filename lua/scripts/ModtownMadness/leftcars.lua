-- Modtown Madness 2: cars you left don't block the road for good (play-test 31).
--
-- A car standing in a lane holds the traffic up: what comes along queues
-- behind it (or runs into it), and the cars that want into that road wait
-- at the junction before it through every green light. The garages' rings
-- lie on the kerb lane, so every delivery did this. Once you're leftCarAside
-- m away the car is put on the pavement beside it, off the lane.
--
-- The car you're driving, one at home, a mission's, a roadblock's and the
-- street events' cars stay where they are.
--
--   L.init(config, log, deps)   L.update(dt, here)   L.stats()

local L = {}
local cfg, log, D
local S = { next = 0, moved = 0, none = 0 }
local seen = setmetatable({}, { __mode = "k" })  -- where each one was looked at
local last = setmetatable({}, { __mode = "k" })  -- where each one was a second ago

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

function L.init(config, logFn, deps)
  cfg, log, D = config, logFn, deps
  S = { next = 0, moved = 0, none = 0 }
  seen = setmetatable({}, { __mode = "k" })
  last = setmetatable({}, { __mode = "k" })
end
function L.stats() return S end

local function free(q, skip)
  for _, c in ipairs(D.cars()) do
    if c.ref ~= skip and flat(c.p, q) < 5.5 then return false end
  end
  return true
end

-- the place on the pavement beside a car at matrix m, facing the car's way
-- along it; nil: it isn't in a road's lane (or stands on the pavement already)
local function aside(m, ref)
  local p = m:GetRow(3)
  local q, dir = D.pavement(p, cfg.leftCarReach or 9)
  if not q or flat(p, q) < 1.2 or math.abs(p.y - q.y) > 2 then return nil end
  if m.m20 * dir.x + m.m22 * dir.z > 0 then dir = dir * -1.0 end
  for _, a in ipairs({ 0, 6, -6, 12, -12 }) do
    local at = q + dir * a
    local y = D.groundAt(at)
    if y and math.abs(y - p.y) < 1.5 and D.topSurface(Vector3(at.x, y, at.z)) and free(at, ref) then
      return Matrix34(-dir.z, 0, dir.x, 0, 1, 0, -dir.x, 0, -dir.z, at.x, y + 0.4, at.z)
    end
  end
end

function L.update(dt, here)
  if not cfg.leftCarAside then return end
  S.next = S.next - dt
  if S.next > 0 then return end
  S.next = 1.0
  for _, c in ipairs(D.cars()) do
    -- (not one that still rolls: you jumped out of it, or it was hit)
    local still = last[c.ref] and flat(last[c.ref], c.p) < 0.2
    last[c.ref] = { x = c.p.x, z = c.p.z }
    if c.mine and still and flat(c.p, here) > cfg.leftCarAside then
      local known = seen[c.ref]
      -- (each once where it stands)
      if not known or flat(known, c.p) > 2 then
        local m = aside(c.m, c.ref)
        if m then
          c.move(m)
          S.moved = S.moved + 1
          log("left car '%s' put on the pavement, %.1f m off its lane (you're %.0f m off)", c.name, flat(c.p, m:GetRow(3)), flat(c.p, here))
        else S.none = S.none + 1 end
        local p = m and m:GetRow(3) or c.p
        seen[c.ref] = { x = p.x, z = p.z }
        return
      end
    end
  end
end

return L
