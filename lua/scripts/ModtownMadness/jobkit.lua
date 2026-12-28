-- Modtown Madness 2: small pieces the point-to-point jobs share
-- (job-types branch: delivery.lua, getaway.lua). A spot ahead of the car
-- to start a job at, a drop-off some way off, "stopped there", the car's
-- damage, money text.

local K = {}

local function v(x, y, z) return Vector3(x, y, z) end
function K.flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
function K.money(n) return string.format("$%d", math.floor(n + 0.5)) end

-- spots to keep jobs away from (jobs.lua: the garages, whose zone would
-- answer a stop there with "Wrong car"): avoid(p) -> true to skip p
local avoid = nil
function K.setAvoid(fn) avoid = fn end
function K.avoided(p) return avoid ~= nil and avoid(p) or false end

-- the car you're in: damage (1: DamageAmount = MaxDamage), with what a tough
-- body gave back (upgrades.lua): cargo gets every knock all the same. So it
-- goes past 1 with a tough body (stopped at 1, no knock counted after that):
-- for differences, not for a share
function K.carDamage()
  local ok, f = pcall(function()
    local d = Player.Car.CarDamage
    if not d.MaxDamage or d.MaxDamage <= 0 then return 0 end
    return math.max(0, d.DamageAmount / d.MaxDamage + require("scripts/ModtownMadness/upgrades").spared())
  end)
  return ok and f or 0
end

-- a kerb spot ahead of the car (H.kerbSpot: main.lua's pavement finder),
-- `ahead` m along its heading (also 0.6x and 1.5x that, then the same
-- 35 degrees to either side), at least lo and at most hi m from it:
-- { walk, kerb, fwd } or nil. (The side tries: kerb spots are the middles
-- of the AI map's pavement segments, and on London's Mall one long segment
-- is the garage's own spot, so every point straight ahead gave the spot
-- the garages keep jobs away from.)
function K.spotAhead(H, ahead, lo, hi)
  if not H.kerbSpot then return nil end
  local m = Player.Car.Instance:GetMatrix()
  local c = m:GetRow(3)
  local back = m:GetRow(2)
  local l = math.sqrt(back.x * back.x + back.z * back.z)
  if l < 1e-6 then return nil end
  local fx, fz = -back.x / l, -back.z / l
  for _, turn in ipairs({ 0, 0.61, -0.61 }) do
    local cs, sn = math.cos(turn), math.sin(turn)
    local fwd = v(fx * cs - fz * sn, 0, fx * sn + fz * cs)
    for _, k in ipairs({ 1.0, 0.6, 1.5 }) do
      local s = H.kerbSpot(c + fwd * (ahead * k), c, lo)
      if s and K.flat(s.walk, c) <= hi and not K.avoided(s.kerb) then return s end
    end
  end
  return nil
end

-- a kerb lo..hi m (straight line) from `from` in a random direction: the
-- spot, or the nearest miss of `tries` tries (spot.tries: which one).
-- A point that lands in the bay or off the map snaps to a far-off kerb
-- (in sf, often the Golden Gate bridge): spots more than snapMax from
-- their point are skipped.
function K.destination(H, rnd, from, lo, hi, tries, snapMax)
  if not H.kerbSpot then return nil end
  local best = nil
  for k = 1, tries or 8 do
    local a = rnd() * 2 * math.pi
    local d = lo + rnd() * (hi - lo)
    local anchor = v(from.x + math.cos(a) * d, from.y, from.z + math.sin(a) * d)
    local s = H.kerbSpot(anchor, from, lo * 0.8)
    if s and not K.avoided(s.kerb) and K.flat(s.kerb, anchor) <= (snapMax or 1e9) then
      local got = K.flat(s.kerb, from)
      s.tries = k
      if got >= lo * 0.8 and got <= hi * 1.15 then return s end
      if not best or math.abs(got - d) < math.abs(K.flat(best.kerb, from) - d) then best = s end
    end
  end
  -- (none near its point, e.g. at the water's edge: any, as before)
  if not best and snapMax then return K.destination(H, rnd, from, lo, hi, tries) end
  return best
end

-- stopped (under `speed` m/s) for `time` s; keeps the count in t.still
function K.stoppedFor(t, dt, carSpeed, speed, time)
  if carSpeed < speed then t.still = (t.still or 0) + dt else t.still = 0 end
  return t.still >= time
end

return K
