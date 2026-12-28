-- Modtown Madness 2: one car to run down (police-work branch).
--
-- A marked traffic car that runs from you: police.lua's suspects, and
-- anything else that needs a car chased (missions).
--
-- The game's traffic can't be made to go faster: its speed is the road's
-- limit, and Lua can only cap it (docs/lua-api-notes.md, "Traffic that
-- flees"). So the car starts as an ordinary traffic car, picked some way
-- off and left alone. When it runs (Q.flee) the traffic car is hidden, as
-- a stolen one is, and a car of the mod's own of the same model and paint
-- (vehCar, what the cars you leave behind are) stands in its place, driven
-- from here: along the lanes of the AI map's roads, by setting its speed
-- and turn while its wheels, weight and crashes stay the game's physics.
-- Rammed, it's thrown about like any car, then drives on. Being ours, the
-- game can't recycle it: only distance loses it.
--
-- One at a time:
--   Q.pick(o)      a traffic car o.near-o.far m from you (default quarryNear /
--                  quarryFar), o.ok(model) may turn models down. -> { model, label } or nil
--   Q.flee(why)    it runs from now on (also by itself once hit)
--   Q.state()      "none"; "far" / "near" (within quarryNearDist m); "stopped"
--                  (shot, rammed, boxed in or over on its roof: it stays put);
--                  "gone" (quarryLost m from you, or it couldn't be put on the road)
--   Q.why()        what stopped or lost it: "shot", "rammed", "boxed in", "crashed", "far", ...
--   Q.pos(), Q.dist(), Q.speed(), Q.label(), Q.model(), Q.fleeing()
--   Q.release()    you're done with it: the marker goes; a running one drives
--                  off and is put away out of sight, a stopped one stays as a parked car
--   Q.mapTarget()  where it is, for the HUD map; Q.navTarget() the same for the
--                  route line, moved on only now and then (each move is a route search)
-- The marker over it is drawn while state() is far, near or (3 s) stopped.
-- For gun.lua: Q.matrix() (nil: nothing to shoot at), Q.hit(p). For siren.lua
-- and gun.lua: Q.isTraffic(i): traffic car i is it, before it ran.
--
-- main.lua calls init / reset / attach (level start) and update (every frame).
--
-- (gta-street) Q.new() makes another one with its own car: streetlife.lua's
-- runaway and the police car after it. police.lua and the missions keep the
-- one this module is. Only for those:
--   Q.approach(here, len, gap)  a way len m long that ends by you: { legs, k, at },
--                  and the place gap m further on along it (k2, at2)
--   Q.spawn(o)     a car of the mod's own at once, no traffic car taken:
--                  o.model, o.paint, o.label, o.legs, o.k, o.at (on legs[o.k]),
--                  o.lead (another Q: follow its car, o.gap m behind),
--                  o.avoid() (more cars to go round: { pos, vel, half }). -> bool
-- (without Q.attach: no marker over it.)

local roads = require("scripts/ModtownMadness/roads")

local function make()  -- (to the end of the file)
local Q = {}

local cfg, log, D = nil, function() end, {}
local S = nil
local node = nil

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function turnOf(ax, az, bx, bz) return math.atan(az * bx - ax * bz, ax * bx + az * bz) end -- (+: about +Y)

function Q.reset()
  S = { t = 0, q = nil, olds = {}, near = {}, scanAt = 0, stats = { picked = 0, fled = 0, stopped = 0, gone = 0, rams = 0, hits = 0, unstuck = 0, swaps = 0, ms = 0, msMax = 0, frames = 0 } }
end

function Q.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  Q.reset()
end

local function modelOf(amb)
  local name = amb.Instance:GetName()
  return name and string.lower((name:gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or nil
end

-------------------------------------------------------------------------------
-- the way ahead: points along the lanes, legs added at the end as it goes
-------------------------------------------------------------------------------
-- does this side of the road have lanes? (some paths, sf 379 up and London
-- 540 up, count lanes whose points are all 0,0,0: no traffic drives there)
local function laned(e, side)
  if (side == 1 and e.lanes1 or e.lanes0) < 1 then return false end
  local k = "laned" .. side
  if e[k] == nil then
    local p = AIMAP:Path(e.id):GetLaneVertex(0, 0, side)
    e[k] = p.x ~= 0 or p.z ~= 0
  end
  return e[k]
end

-- the lane an out entry of roads.lua's graph is driven in, as points from
-- its start to its end: the one nearest the road's middle, out of the way
-- of cars at the kerb
local function lanePts(o)
  local path = AIMAP:Path(o.e.id)
  local side = o.fromA and 1 or 0
  local n, lanes = path.NumVerts, path:GetLaneCount(side)
  if lanes < 1 then return nil end
  local best, bestD
  local mid = o.e.pts[math.max(1, #o.e.pts // 2)]
  for l = 0, lanes - 1 do
    local d = math.huge
    for s = 0, n - 1 do d = math.min(d, flat(path:GetLaneVertex(s, l, side), mid)) end
    if not best or d < bestD then best, bestD = l, d end
  end
  local pts = {}
  for s = 0, n - 1 do local p = path:GetLaneVertex(s, best, side); pts[#pts + 1] = v(p.x, p.y, p.z) end
  -- (which way a side's rows run isn't the same everywhere)
  local from = o.fromA and o.e.pts[1] or o.e.pts[#o.e.pts]
  if flat(pts[1], from) > flat(pts[#pts], from) then
    local r = {}
    for k = #pts, 1, -1 do r[#r + 1] = pts[k] end
    pts = r
  end
  return pts, o.e.hw, path.Flags
end

local function addPoint(q, p, hw, one)
  local t = q.trail
  if #t > 0 and flat(t[#t], p) < 0.5 then return end
  t[#t + 1] = { x = p.x, y = p.y, z = p.z, hw = hw or 4, one = one }
end

-- across a junction: a curve from the end of the last lane into the next
local function bridge(q, b, c)
  local t = q.trail
  local a, a0 = t[#t], t[#t - 1]
  if not a0 then return end
  local d = flat(a, b)
  if d < 6 then return end
  local ux, uz = a.x - a0.x, a.z - a0.z
  local wx, wz = c.x - b.x, c.z - b.z
  local lu, lw = math.sqrt(ux * ux + uz * uz), math.sqrt(wx * wx + wz * wz)
  if lu < 0.1 or lw < 0.1 then return end
  ux, uz, wx, wz = ux / lu, uz / lu, wx / lw, wz / lw
  local m = d * 0.4
  local p1, p2 = v(a.x + ux * m, a.y, a.z + uz * m), v(b.x - wx * m, b.y, b.z - wz * m)
  local n = math.max(3, math.ceil(d / 5))
  for i = 1, n - 1 do
    local k = i / n
    local j = 1 - k
    local w0, w1, w2, w3 = j * j * j, 3 * j * j * k, 3 * j * k * k, k * k * k
    addPoint(q, v(a.x * w0 + p1.x * w1 + p2.x * w2 + b.x * w3, a.y + (b.y - a.y) * k, a.z * w0 + p1.z * w1 + p2.z * w2 + b.z * w3), 3, true)
  end
end

local function drivable(o)
  return o.ok and laned(o.e, o.fromA and 1 or 0)
end

-- the road to take on from the end of the trail: away from you, no U-turn,
-- no dead end, no hairpin; some chance
local function bendOf(last, o)  -- degrees turned from leg `last` into leg o
  local din = last.fromA and last.e.outB or last.e.outA   -- (both point into their road from its end)
  local dout = o.fromA and o.e.outA or o.e.outB
  return math.abs(math.deg(turnOf(-din.x, -din.z, dout.x, dout.z)))
end

-- (gta-street) the leg set for it: the rest of its way, then the way the car it follows took
local function setLeg(q)
  if q.plan and q.plan[q.planK] then q.planK = q.planK + 1; return q.plan[q.planK - 1] end
  local l = q.lead and q.lead.legs
  for k = l and #l or 0, 1, -1 do
    if l[k] == q.leg then return l[k + 1] end
  end
end

local function nextLeg(q)
  local last = q.leg
  local set = setLeg(q)
  if set then return set end
  local here = D.playerPos()
  local best, bestS
  for _, o in ipairs(last.to.out) do
    if o.e ~= last.e and drivable(o) then
      local ways = 0
      for _, n in ipairs(o.to.out) do if n.e ~= o.e and drivable(n) then ways = ways + 1 end end
      local bend = bendOf(last, o)
      local s = math.min(300, flat(o.to.c, here)) - math.min(300, flat(o.from.c, here)) + math.random() * 120
      if ways == 0 then s = s - 1000 end
      if bend > 110 then s = s - 300 elseif bend > 60 then s = s - 30 end
      if AIMAP:Path(o.e.id).Flags & 2 ~= 0 then s = s - 150 end  -- (an alley)
      if q.seen[o.e.id] then s = s - 80 end
      if not best or s > bestS then best, bestS = o, s end
    end
  end
  return best
end

local function addLeg(q, o, fromHere)
  local pts, hw, flags = lanePts(o)
  if not pts then return false end
  local first = 1
  if fromHere then
    -- from the nearest place on it on
    local bestD
    for k = 1, #pts - 1 do
      local a, b = pts[k], pts[k + 1]
      local dx, dz = b.x - a.x, b.z - a.z
      local l2 = dx * dx + dz * dz
      local u = l2 > 0 and clamp(((fromHere.x - a.x) * dx + (fromHere.z - a.z) * dz) / l2, 0, 1) or 0
      local p = v(a.x + dx * u, a.y + (b.y - a.y) * u, a.z + dz * u)
      local d = flat(p, fromHere)
      if not bestD or d < bestD then bestD, first = d, k + 1; q.start = p end
    end
    addPoint(q, q.start, hw, flags & 1 ~= 0)
  elseif #q.trail > 1 then
    bridge(q, pts[1], pts[2])
  end
  for k = first, #pts do addPoint(q, pts[k], hw, flags & 1 ~= 0) end
  q.leg = o
  if q.legs then q.legs[#q.legs + 1] = o end
  q.seen[o.e.id] = true
  return true
end

-- the trail from p, going the way f points. False: no road here
local function startTrail(q, p, f)
  q.trail, q.k, q.seen, q.leg = {}, 1, {}, nil
  local g = roads.graph()
  if not g then return false end
  -- the nearest road with lanes; the one the traffic car was on, if it's by it
  local e, k, bestD
  for _, x in ipairs(g.edges) do
    local mine = x.id == q.road and 12 or 0
    if flat(x.pts[1], p) < x.len + 40 and (laned(x, 0) or laned(x, 1)) then
      for i = 1, #x.pts - 1 do
        local a, b = x.pts[i], x.pts[i + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local u = clamp(((p.x - a.x) * dx + (p.z - a.z) * dz) / math.max(0.01, dx * dx + dz * dz), 0, 1)
        local d = flat(v(a.x + dx * u, 0, a.z + dz * u), p) + math.abs(a.y + (b.y - a.y) * u - p.y) * 2 - mine
        if not bestD or d < bestD then e, k, bestD = x, i, d end
      end
    end
  end
  if not e or bestD > 30 then return false end
  local a, b = e.pts[k], e.pts[k + 1]
  local along = (b.x - a.x) * f.x + (b.z - a.z) * f.z > 0
  if not laned(e, along and 1 or 0) then along = not along end
  for _, o in ipairs((along and e.a or e.b).out) do
    if o.e == e and o.fromA == along then
      if not addLeg(q, o, p) then return false end
      while #q.trail < 2 do
        local n = nextLeg(q)
        if not n or not addLeg(q, n) then return false end
      end
      return true
    end
  end
  return false
end

-- where it is on the trail: moves q.k on, drops what's behind, adds legs
-- until there's quarryLook m ahead. -> m from its line (+ right), the unit way there
local function follow(q, p)
  local t = q.trail
  local bestK, bestD, bestU, bestLat
  for k = q.k, math.min(#t - 1, q.k + 5) do
    local a, b = t[k], t[k + 1]
    local dx, dz = b.x - a.x, b.z - a.z
    local l = math.max(0.01, math.sqrt(dx * dx + dz * dz))
    local u = clamp(((p.x - a.x) * dx + (p.z - a.z) * dz) / (l * l), 0, 1)
    local ox, oz = p.x - (a.x + dx * u), p.z - (a.z + dz * u)
    local d = math.sqrt(ox * ox + oz * oz)
    if not bestD or d < bestD - 0.2 then bestK, bestD, bestU, bestLat = k, d, u, (ox * -dz + oz * dx) / l end
  end
  if not bestK then return 0, 0 end
  q.k = bestK
  if q.k > 12 then
    for _ = 1, q.k - 2 do table.remove(t, 1) end
    q.k = 2
  end
  local ahead = 0
  for k = q.k, #t - 1 do ahead = ahead + flat(t[k], t[k + 1]) end
  if ahead < 120 then
    local n = nextLeg(q)
    if n then addLeg(q, n) else q.deadEnd = ahead < 25 end
  end
  return bestLat, bestU
end

-- the trail's point d m on from where it is, and its way there
local function ahead(q, u, d)
  local t = q.trail
  local k = q.k
  local a, b = t[k], t[k + 1]
  local l = flat(a, b)
  d = d + l * u
  while d > l and k < #t - 1 do
    d, k = d - l, k + 1
    a, b = t[k], t[k + 1]
    l = flat(a, b)
  end
  l = math.max(0.01, l)
  local f = math.min(d / l, 1.5)
  local wx, wz = (b.x - a.x) / l, (b.z - a.z) / l
  return a.x + (b.x - a.x) * f, a.z + (b.z - a.z) * f, wx, wz, a
end

-------------------------------------------------------------------------------
-- driving
-------------------------------------------------------------------------------
-- the traffic round it: an eighth of it looked at each frame, as main.lua's
-- nearTraffic (all of it at once takes about 1 ms)
local function scanTraffic(p)
  local n = AIMAP.NumAmbientVehicles
  if n < 1 then return end
  for _ = 1, math.ceil(n / 8) do
    S.scanAt = (S.scanAt + 1) % n
    local amb = AIMAP:Vehicle(S.scanAt)
    S.near[S.scanAt] = amb and D.live(amb) and amb:GetMatrix():GetRow(3):Dist(p) < 80 or nil
  end
end

-- the traffic near q: for a car close behind another (gta-street) that one's
-- list, else its own (which only then needs scanTraffic)
local function nearOf(q)
  local l = q.lead
  if l and q.leadNear and not l.done and l.p and flat(l.p, q.p) < 45 then return q.leadNear end
  return S.near
end

-- how far to the side of its line to drive to get round the traffic ahead
-- (m, + right), and the speed when there's no way round (else nil)
local function dodge(q, p, u, speed, near)
  local reach = 12 + speed * 1.6
  local cars = {}
  local _, _, wx, wz, seg = ahead(q, u, 4)
  for i in pairs(near) do
    local amb = AIMAP:Vehicle(i)
    if amb and D.live(amb) then
      local m = amb:GetMatrix()
      local c, b = m:GetRow(3), m:GetRow(2)
      local dx, dz = c.x - p.x, c.z - p.z
      local d = math.sqrt(dx * dx + dz * dz)
      if d < reach + 15 and dx * wx + dz * wz > -2 and math.abs(c.y - p.y) < 6 then
        -- (across the trail where the car is, not here: bends)
        local x, z, tx, tz = ahead(q, u, math.max(0, d))
        local lat = (c.x - x) * -tz + (c.z - z) * tx
        local toward = -(-b.x * tx - b.z * tz) * amb.Speed  -- (+: coming at us)
        if math.abs(lat) < 7 and d < 10 + math.max(5, speed + toward) * 1.6 then
          cars[#cars + 1] = { lat = lat, d = d, v = -toward, half = math.max(amb.LSideDistance, amb.RSideDistance) }
        end
      end
    end
  end
  for _, c in ipairs(q.avoid and q.avoid() or {}) do  -- (your own car: gta-street)
    local d = flat(c.pos, p)
    if d < reach + 15 and (c.pos.x - p.x) * wx + (c.pos.z - p.z) * wz > -2 and math.abs(c.pos.y - p.y) < 6 then
      local x, z, tx, tz = ahead(q, u, math.max(0, d))
      local lat = (c.pos.x - x) * -tz + (c.pos.z - z) * tx
      if math.abs(lat) < 7 then cars[#cars + 1] = { lat = lat, d = d, v = c.vel.x * tx + c.vel.z * tz, half = c.half } end
    end
  end
  if #cars == 0 then return 0, nil end
  local best, bestS
  -- (a road with a median: the oncoming side is out of reach)
  local list = seg.one and { 0, 1.5, 3, -1.5, -3 } or { 0, -2, 2, -3.6, 3.6, -5 , 5 }
  -- (held up while it runs: over the pavement if need be)
  local tight = q.fleeing and (q.stuck or 0) > 0.4
  if tight then list = { 0, -2, 2, -3.6, 3.6, -5, 5, -(seg.hw + 1.2), seg.hw + 1.2 } end
  for _, o in ipairs(list) do
    if tight or math.abs(o) <= seg.hw then
      local s = math.abs(o) * 0.5 + math.abs(o - (q.off or 0)) * 0.6
      for _, c in ipairs(cars) do
        local gap = math.abs(c.lat - o) - c.half - 1.0
        if gap < 0.5 then s = s + 40 + (reach - math.min(reach, c.d)) + (c.v < 0 and 20 or 0) end
      end
      if not best or s < bestS then best, bestS = o, s end
    end
  end
  if bestS < 40 then return best, nil end
  local slow
  for _, c in ipairs(cars) do
    if math.abs(c.lat - best) - c.half - 1.0 < 0.5 then
      local vmax = math.max(0, c.v) + math.max(0, c.d - 9) * 0.6
      slow = math.min(slow or vmax, vmax)
    end
  end
  return best, slow
end

-- the fastest it may go for the bends in the next 60 m
local function bendSpeed(q, u, top)
  local best = top
  local _, _, px, pz = ahead(q, u, 1)
  for d = 7, 61, 6 do
    local _, _, wx, wz = ahead(q, u, d)
    local a = math.abs(turnOf(px, pz, wx, wz))
    px, pz = wx, wz
    if a > 0.03 then
      local r = 6 / a
      local vb = math.sqrt((cfg.quarryGrip or 8) * math.max(4, r))
      best = math.min(best, math.sqrt(vb * vb + 2 * (cfg.quarryBrake or 7) * math.max(0, d - 6)))
    end
  end
  return best
end

-- the player's car against q's: m between the bodies (about), closing speed
local function playerNear(q, p)
  local ics = Player.Car:GetICS()
  local me = ics:GetPosition()
  local dx, dz = p.x - me.x, p.z - me.z
  local d = math.max(0.1, math.sqrt(dx * dx + dz * dz))
  local a, b = Player.Car.Instance:GetMatrix(), q.car:GetICS():GetMatrix()
  local function half(m, car)
    local f, r, s = m:GetRow(2), m:GetRow(0), car.CarSim.Size
    return math.min(s.z / 2 / math.max(0.05, math.abs(f.x * dx + f.z * dz) / d), s.x / 2 / math.max(0.05, math.abs(r.x * dx + r.z * dz) / d))
  end
  local w = ics.Velocity
  return d - half(a, Player.Car) - half(b, q.car), d, v(w.x, w.y, w.z), dx / d, dz / d
end

local function stop(q, why)
  if q.done or q.lead and why ~= "crashed" then return end  -- (a police car after somebody isn't stopped by a ram)
  q.done, q.why, q.doneAt, q.fleeing = "stopped", why, S.t, false
  S.stats.stopped = S.stats.stopped + 1
  -- (yours if you take it: with the damage you did to it)
  if q.entry then
    q.entry.hurt = (cfg.quarryHurtLeft or 0) * math.min(1, q.ram / (cfg.quarryRamStop or 22) + q.hits / (cfg.quarryStopHits or 10))
  end
  log("quarry: '%s' stopped: %s (%d hits, rammed %.0f m/s in all)", q.model, why, q.hits, q.ram)
end

local function lose(q, why)
  if q.done then return end
  q.done, q.why, q.doneAt, q.fleeing = "gone", why, S.t, false
  S.stats.gone = S.stats.gone + 1
  log("quarry: '%s' gone: %s", q.model, why)
end

local function remove(q)
  if q.entry then
    q.entry.driver, q.entry.keep = nil, nil
    D.removeParked(q.entry)
    q.entry, q.car = nil, nil
  end
end

-- set down on its trail (stuck out of sight, or thrown off the road)
local function putBack(q)
  -- (the same place again: further on along its way each time)
  q.again = q.putAt and flat(q.putAt, q.p) < 40 and (q.again or 0) + 1 or 0
  q.putAt = q.again > 0 and q.putAt or v(q.p.x, q.p.y, q.p.z)
  local x, z, wx, wz, a = ahead(q, q.u or 0, 15 * q.again)
  local y = q.again > 0 and a.y or q.lineY or q.p.y
  local g = PHYS:Collide(v(x, y + 3, z), v(x, y - 5, z))
  local m = Matrix34(-wz, 0, wx, 0, 1, 0, -wx, 0, -wz, x, (g and g.Point.y or y) + 0.7, z)
  q.car.CarSim.ResetPosition = m:GetRow(3)
  q.car:Reset()
  q.car:GetICS():SetMatrix(m)
  Level:Reparent(q.car.Instance)
  q.last, q.prev, q.stuck, q.back, q.loose, q.anchor = nil, nil, 0, nil, 0, nil
  S.stats.unstuck = S.stats.unstuck + 1
  local p = q.p
  S.lastPut = string.format("put back on the road at %.0f, %.0f (it was at %.0f, %.1f, %.0f, line y %.1f, up %.1f, stuck %.1f s, %s)", x, z, p.x, p.y, p.z,
                            q.lineY or 0, q.upY or 0, q.stuckWas or 0, tostring(q.why2))
  log("quarry: %s", S.lastPut)
end

local function drive(q, dt)
  local ics, sim = q.car:GetICS(), q.car.CarSim
  local m = ics:GetMatrix()
  local p, right, up, back = m:GetRow(3), m:GetRow(0), m:GetRow(1), m:GetRow(2)
  local here = D.playerPos()
  local dist = flat(p, here)
  q.p, q.dist = v(p.x, p.y, p.z), dist
  if q.car.Instance.CurrentRoom == 0 then pcall(function() Level:Reparent(q.car.Instance) end) end
  if q.car.Instance.CurrentRoom == 0 then return lose(q, "off the map") end
  PHYS:DeclareMover(q.car.Instance, 2, 0x1B)
  local w = ics.Velocity
  local vel = v(w.x, w.y, w.z)
  local gap, _, myVel, nx, nz = playerNear(q, p)

  if q.done then
    -- stopped for good: it rolls to a stop
    sim.Throttle, sim.Brake, sim.Handbrake, sim.Steering = 0, 0.6, 1, 0
    q.last = nil
    return
  end

  -- a crash: a jolt since what we set last frame. Yours, with your car
  -- against it: how fast you closed on it at most in the last 0.25 s
  local closing = (myVel.x - vel.x) * nx + (myVel.z - vel.z) * nz
  if q.pushes == nil or closing > q.pushes or S.t > q.pushAt + 0.25 then q.pushes, q.pushAt = closing, S.t end
  local jolt = q.prev and vel:Dist(q.prev) or 0
  q.prev = vel
  if jolt > 0 then
    if gap < 1.5 then
      closing = q.pushes
      if closing > (cfg.quarryRamMin or 3) and jolt > 0.6 and S.t > (q.ramAt or -9) + 0.6 then
        q.ramAt, q.ram, q.pushes = S.t, q.ram + closing, nil
        S.stats.rams = S.stats.rams + 1
        log("quarry: rammed at %.1f m/s (%.0f of %.0f)", closing, q.ram, cfg.quarryRamStop or 22)
        q.loose = clamp(closing * 0.09, 0.3, 1.4)
        if q.ram >= (cfg.quarryRamStop or 22) then return stop(q, "rammed") end
      end
    end
    if jolt > 4 and (q.loose or 0) <= 0 then q.loose = 0.35 end
  end

  local fx, fz = -back.x, -back.z
  local fl = math.max(0.05, math.sqrt(fx * fx + fz * fz))
  fx, fz = fx / fl, fz / fl
  local s = -dot(vel, back)
  local lat, u = follow(q, p)
  if q.deadEnd then  -- (no road on from here)
    q.deadEnd = nil
    if dist > 90 then return lose(q, "no road on") end
    if q.fleeing then return stop(q, "dead end") end
  end

  local on, to = q.trail[q.k], q.trail[q.k + 1] or q.trail[q.k]
  q.u, q.lineY = u, on.y + (to.y - on.y) * u
  -- over on its side, or down off the road
  q.upY = up.y
  local wrong = up.y < 0.3 or p.y < q.lineY - 7
  q.over = wrong and (q.over or 0) + dt or 0
  if q.over > 1.5 then
    if q.fleeing and dist < 60 then return stop(q, "crashed") end
    return putBack(q)
  end

  -- going nowhere: boxed in by you, else it backs out; out of sight it's put back
  q.stuck = math.abs(s) < 1.5 and (q.stuck or 0) + dt or math.max(0, (q.stuck or 0) - dt * 2)
  if q.fleeing and S.t - q.fledAt > 3 then
    local held = gap < (cfg.quarryBoxNear or 5) and math.abs(s) < 3
    q.boxed = math.max(0, (q.boxed or 0) + (held and dt or -dt * 0.5))
  else q.boxed = 0 end
  if q.boxed > (cfg.quarryBoxTime or 3) then return stop(q, "boxed in") end
  q.stuckWas = q.stuck
  if math.abs(lat) > 14 and dist > 90 then return putBack(q) end
  -- wedged somewhere (a tree, a wall, a pile-up): not 10 m further in quarryWedged s
  if not q.anchor or flat(q.anchor, p) > 10 then q.anchor, q.anchorAt = v(p.x, p.y, p.z), S.t end
  if S.t - q.anchorAt > (cfg.quarryWedged or 7) then
    if q.fleeing and dist < 60 then return stop(q, "crashed") end
    if dist > 90 then return putBack(q) end
  end
  if q.stuck > 1.6 and not q.back then
    if dist > 90 then return putBack(q) end
    q.back = 1.4
    q.backs = (q.backs or 0) + 1
    if q.backs > 5 and not q.fleeing then return putBack(q) end
  end

  if (q.loose or 0) > 0 then
    q.loose = q.loose - dt
    sim.Throttle, sim.Brake, sim.Handbrake = 0, 0, 0
    q.last, q.s1 = nil, nil
    return
  end

  -- how fast
  local top = q.fleeing and (cfg.quarrySpeed or 26) or (cfg.quarryCalmSpeed or 13)
  if q.fleeing then
    -- (a long chase wears it out)
    top = top - (cfg.quarryTired or 6) * clamp((S.t - q.fledAt - (cfg.quarryTiresAfter or 30)) / 30, 0, 1)
    -- (the further off you are the less it hurries)
    top = top - (top - (cfg.quarryEaseSpeed or 17)) * clamp((dist - (cfg.quarryEaseFrom or 60)) / 60, 0, 1)
  end
  if q.lead then  -- (gta-street: behind the car it's after, or up to it once that has stopped)
    local l = q.lead
    local d = l.p and flat(p, l.p) or 0
    top = clamp((l.done and 0 or l.s or 10) + (d - (q.gap or 20)) * 0.5, 0, 30)
    if top < 1.5 then q.stuck, q.back, q.anchorAt = 0, nil, S.t end
  end
  -- (the worse it's hit the slower it goes)
  top = top * (1 - (cfg.quarryHurtSlow or 0.35) * math.min(1, q.ram / (cfg.quarryRamStop or 22) + q.hits / (cfg.quarryStopHits or 10)))
  q.thinkIn = (q.thinkIn or 0) - dt
  if q.thinkIn <= 0 then
    q.thinkIn = 0.1
    q.want, q.slow = dodge(q, p, u, math.max(5, s), nearOf(q))
    q.bend = bendSpeed(q, u, 60)
  end
  q.off = q.off or lat
  local step = (2 + math.abs(s) * 0.12) * dt
  q.off = q.off + clamp((q.want or 0) - q.off, -step, step)
  top = math.min(top, q.bend or 60, q.slow or 60)
  local tight = math.abs(lat - q.off)
  if tight > 5 then top = math.min(top, 10) end

  -- where to: a point ahead on its line
  local look = clamp(math.abs(s) * 0.55, 6, 16)
  local x, z, wx, wz = ahead(q, u, look)
  x, z = x - wz * q.off, z + wx * q.off
  local tx, tz = x - p.x, z - p.z
  local err = turnOf(fx, fz, tx, tz)
  if math.abs(err) > 1.2 then top = math.min(top, 5) end

  if q.back then
    q.back = q.back - dt
    top, err = -5, -err
    if q.back <= 0 then q.back, q.stuck = nil, 0 end
  end

  if sim:OnGround() == 0 then q.last = nil return end

  -- its own velocity, changed as an engine, brakes and tyres could
  -- (its own engine, gears and drag take some of it off again every frame: made up for)
  if q.last and q.s1 and dt > 0 then
    local lost = clamp((q.s1 - s) / dt, 0, 10)
    q.drag = (q.drag or 0) + (lost - (q.drag or 0)) * math.min(1, dt * 5)
  end
  local a = clamp(top - s, -(cfg.quarryBrake or 7) * 1.4 * dt, ((cfg.quarryPull or 7) + (q.drag or 0)) * dt)
  local side = dot(vel, right)
  local grip = clamp(-side, -14 * dt, 14 * dt)
  local new = v(vel.x - back.x * a + right.x * grip, vel.y - back.y * a + right.y * grip, vel.z - back.z * a + right.z * grip)
  ics.Velocity = new
  q.prev, q.why2 = new, string.format("top %.0f bend %.0f slow %s err %.2f lat %.1f off %.1f%s", top, q.bend or 0, q.slow and math.floor(q.slow) or "-", err, lat, q.off, q.back and " BACK" or "")
  local rate = clamp(2 * math.max(3, math.abs(s)) * math.sin(clamp(err, -1.5, 1.5)) / look, -2.2, 2.2)
  local av = ics.AngVelocity
  local spin = dot(av, up)
  local more = clamp(rate - spin, -25 * dt, 25 * dt)
  ics.AngVelocity = v(av.x + up.x * more, av.y + up.y * more, av.z + up.z * more)
  sim.Handbrake, sim.Brake = 0, (a < -2 * dt and not q.back) and 0.3 or 0
  sim.Throttle = a > 0 and 0.5 or 0
  sim.Steering = clamp((q.back and 0.8 or -0.8) * err, -1, 1)  -- (+: to the right)
  q.spin, q.rate = spin, rate
  q.last, q.s, q.s1 = new, s, s + a
end

-------------------------------------------------------------------------------
-- one car
-------------------------------------------------------------------------------
function Q.pick(o)
  o = o or {}
  if S.q then Q.release() end
  local here = D.playerPos()
  local lo, hi = o.near or cfg.quarryNear or 150, o.far or cfg.quarryFar or 400
  local list = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and D.live(amb) and amb.State == 0 then
      local p = amb:GetMatrix():GetRow(3)
      local d = flat(p, here)
      if d >= lo and d <= hi then
        local model = modelOf(amb)
        local label = model and D.label(model)
        if label and D.canDrive(model) and not (cfg.quarryNot or {})[model] and (not o.ok or o.ok(model)) then
          list[#list + 1] = { i = i, amb = amb, model = model, label = label, d = d, p = p }
        end
      end
    end
  end
  while #list > 0 do
    local q = table.remove(list, math.random(#list))
    local okR, id = pcall(function() return q.amb.CurrentRoadId end)
    if okR and id >= 0 then
      q.paint = q.amb.Instance.Variant
      q.m = q.amb:GetMatrix()
      q.p, q.dist, q.at, q.hits, q.ram = v(q.p.x, q.p.y, q.p.z), q.d, S.t, 0, 0
      S.q = q
      S.stats.picked = S.stats.picked + 1
      log("quarry: traffic #%d '%s' at %.0f, %.0f, %.0f m off (of %d)", q.i, q.model, q.p.x, q.p.z, q.d, #list + 1)
      return { model = q.model, label = q.label }
    end
  end
  return nil
end

-- the parked-car builder's car, taken over by this module
local function take(q, entry)
  q.entry, q.car = entry, entry.car
  entry.driver, entry.keep = true, true
  pcall(function() q.car:ClearDamage() end)
end

-- (gta-street) a way of `len` m along the lanes that ends beside `here`:
-- { legs, k = 1, at = its start }, or nil. The way back from you: at each
-- junction the straightest road in
function Q.approach(here, len, gap)
  local g = roads.graph()
  if not g then return nil end
  local e, bestD
  for _, x in ipairs(g.edges) do
    if flat(x.pts[1], here) < x.len + 40 and (laned(x, 0) or laned(x, 1)) and AIMAP:Path(x.id).Flags & 2 == 0 then
      for i = 1, #x.pts - 1 do
        local a, b = x.pts[i], x.pts[i + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local u = clamp(((here.x - a.x) * dx + (here.z - a.z) * dz) / math.max(0.01, dx * dx + dz * dz), 0, 1)
        local d = flat(v(a.x + dx * u, 0, a.z + dz * u), here) + math.abs(a.y + (b.y - a.y) * u - here.y) * 3
        if not bestD or d < bestD then e, bestD = x, d end
      end
    end
  end
  if not e or bestD > 40 then return nil end
  local ways = {}
  for _, side in ipairs({ e.a, e.b }) do
    for _, o in ipairs(side.out) do if o.e == e and drivable(o) then ways[#ways + 1] = o end end
  end
  if #ways == 0 then return nil end
  local legs = { ways[math.random(#ways)] }
  local function points(o)
    local p = lanePts(o)
    local l = 0
    for k = 2, #p do l = l + flat(p[k - 1], p[k]) end
    return p, l
  end
  -- (from the lane's point nearest you, back)
  local pts = points(legs[1])
  local near, nearD, walked = 1, math.huge, 0
  for k = 1, #pts do local d = flat(pts[k], here); if d < nearD then near, nearD = k, d end end
  local used, k = { [e.id] = true }, near
  local at2, leg2
  local function back(a, b, l, want)  -- `want` m walked, between b and a
    local u = (want - walked) / math.max(0.01, l)
    return v(b.x + (a.x - b.x) * u, b.y + (a.y - b.y) * u, b.z + (a.z - b.z) * u)
  end
  for _ = 1, 12 do
    while k > 1 do
      local a, b = pts[k - 1], pts[k]
      local l = flat(a, b)
      if gap and not at2 and walked + l >= len - gap then
        at2, leg2 = back(a, b, l, math.max(walked, len - gap)), legs[1]
      end
      if walked + l >= len then
        local k2
        for n, o in ipairs(legs) do if o == leg2 then k2 = n end end
        return { legs = legs, k = 1, at = back(a, b, l, len), k2 = k2, at2 = at2 }
      end
      walked, k = walked + l, k - 1
    end
    local best, bestB
    for _, o in ipairs(legs[1].from.inn) do
      if not used[o.e.id] and drivable(o) and AIMAP:Path(o.e.id).Flags & 2 == 0 then
        local b = bendOf(o, legs[1])
        if b < 100 and (not best or b < bestB) then best, bestB = o, b end
      end
    end
    if not best then return nil end
    used[best.e.id] = true
    local first = pts[1]
    table.insert(legs, 1, best)
    pts = points(best)
    k = #pts
    walked = walked + flat(first, pts[#pts])
  end
end

function Q.spawn(o)
  if S.q then Q.release() end
  local q = { model = o.model, label = o.label or o.model, paint = o.paint or 0, i = -1, at = S.t, hits = 0, ram = 0, dist = 0,
              plan = o.legs, planK = o.k + 1, legs = {}, avoid = o.avoid, gap = o.gap, lead = o.lead and o.lead.debug().q, leadNear = o.lead and o.lead.debug().near,
              trail = {}, k = 1, seen = {} }
  if not addLeg(q, o.legs[o.k], o.at) then return false end
  while #q.trail < 2 do
    local n = nextLeg(q)
    if not n or not addLeg(q, n) then return false end
  end
  local a, b = q.trail[1], q.trail[2]
  local l = math.max(0.01, flat(a, b))
  local fx, fz = (b.x - a.x) / l, (b.z - a.z) / l
  local g = PHYS:Collide(v(a.x, a.y + 3, a.z), v(a.x, a.y - 5, a.z))
  local entry = D.parkCar(q.model, q.paint, Matrix34(-fz, 0, fx, 0, 1, 0, -fx, 0, -fz, a.x, (g and g.Point.y or a.y) + 0.6, a.z))
  if not entry then return false end
  take(q, entry)
  local sp = o.speed or 12
  q.car:GetICS().Velocity = v(fx * sp, 0, fz * sp)
  q.p, q.dist, q.fleeing, q.fledAt = v(a.x, a.y, a.z), flat(a, D.playerPos()), true, S.t
  S.q = q
  S.stats.spawned = (S.stats.spawned or 0) + 1
  log("quarry: '%s' put on the road at %.0f, %.0f, %.0f m off%s", q.model, a.x, a.z, q.dist, q.lead and ", after another" or "")
  return true
end

-- the traffic car out, ours in its place
local function own(q)
  local t0 = os.clock()
  local p, f = q.p, q.f or v(0, 0, 1)
  if not startTrail(q, p, f) then return false end
  local b = v(-f.x, 0, -f.z)
  local l = math.max(0.01, math.sqrt(b.x * b.x + b.z * b.z))
  b = v(b.x / l, 0, b.z / l)
  local up = q.up or v(0, 1, 0)
  -- (as it stood, slope and all)
  local m = q.shown and Matrix34(q.shown[1], q.shown[2], q.shown[3], q.shown[4], q.shown[5], q.shown[6], q.shown[7], q.shown[8], q.shown[9], p.x, p.y + 0.15, p.z)
            or Matrix34(b.z, 0, -b.x, 0, 1, 0, b.x, 0, b.z, p.x, p.y + 0.5, p.z)
  local entry = D.parkCar(q.model, q.paint, m)
  if not entry then return false end
  if D.live(q.amb) and not q.recycled then q.amb.Instance.Flags = 0 end
  take(q, entry)
  local sp = q.v or 8
  q.car:GetICS().Velocity = v(f.x * sp, 0, f.z * sp)
  S.stats.swaps = S.stats.swaps + 1
  S.stats.swapMs = (os.clock() - t0) * 1000
  log("quarry: '%s' is ours now, %.0f m off, %.1f m/s (%.1f ms)", q.model, q.dist, sp, S.stats.swapMs)
  return true
end

function Q.flee(why)
  local q = S and S.q
  if not q or q.done or q.fleeing then return false end
  if not q.car then
    local ok, made = pcall(own, q)
    if not ok then log("quarry: error: %s", tostring(made)); S.err = tostring(made) end
    if not (ok and made) then lose(q, "no road there") return false end
  end
  q.fleeing, q.fledAt = true, S.t
  S.stats.fled = S.stats.fled + 1
  log("quarry: '%s' runs (%s), %.0f m off", q.model, tostring(why or "told to"), q.dist)
  return true
end

-- the traffic car before it runs; when the game puts it elsewhere or
-- freezes it (far from you), ours takes over where it last was
local function watch(q)
  local amb = q.amb
  local m = D.live(amb) and amb:GetMatrix()
  local p = m and m:GetRow(3)
  if not p or p:Dist(q.p) > 20 then
    q.recycled = true
    S.stats.recycled = (S.stats.recycled or 0) + 1
    log("quarry: traffic #%d recycled by the game %.0f m from you: ours takes over", q.i, q.dist)
    local ok, made = pcall(own, q)
    if not (ok and made) then lose(q, "recycled") end
    return
  end
  local b = m:GetRow(2)
  local r, up = m:GetRow(0), m:GetRow(1)
  q.p, q.f, q.v, q.s = v(p.x, p.y, p.z), v(-b.x, -b.y, -b.z), amb.Speed, amb.Speed
  q.shown = { r.x, r.y, r.z, up.x, up.y, up.z, b.x, b.y, b.z }
  q.dist = flat(p, D.playerPos())
  local okR, id = pcall(function() return amb.CurrentRoadId end)
  if okR then q.road = id end
end

function Q.release()
  local q = S and S.q
  if not q then return end
  S.q = nil
  if not q.car then return end  -- (a traffic car still: it just drives on)
  if q.done == "gone" then remove(q) return end
  q.fleeing, q.releasedAt = false, S.t
  if q.done == "stopped" then
    S.last = q  -- (its marker, green, a moment longer)
    q.entry.driver, q.entry.keep = nil, nil  -- (a parked car: main.lua holds it)
  end
  S.olds[#S.olds + 1] = q
end

-- shot or stopped: smoke from under the bonnet
local function smoke(q, dt)
  if not q.car or not D.smoke or not (q.done == "stopped" or q.hits >= (cfg.gunSmokeHits or 3)) then return end
  q.smokeIn = (q.smokeIn or 0) - dt
  if q.smokeIn > 0 or flat(q.p, D.playerPos()) > 120 or (q.done and S.t - q.doneAt > 20) then return end
  q.smokeIn = q.done and 0.07 or 0.15
  local b, z = q.car:GetICS():GetMatrix():GetRow(2), q.car.CarSim.Size.z * 0.4
  D.smoke(v(q.p.x - b.x * z, q.p.y + 0.6, q.p.z - b.z * z), q.done == "stopped")
end

-- one you're done with: put away once you're not near it
local function updateOld(q, dt)
  if not q.entry then return false end
  local listed = false
  for _, e in ipairs(D.parked()) do if e == q.entry then listed = true end end
  if not listed then q.entry = nil return false end  -- (you took it, or main.lua put it away)
  if q.done then q.p = q.car:GetICS():GetPosition() else drive(q, dt) end
  smoke(q, dt)
  local d = flat(q.p, D.playerPos())
  local age = S.t - q.releasedAt
  if q.done == "gone" or d > (cfg.quarryClear or 150) or (not q.done and age > 25 and d > 70) then remove(q) return false end
  return true
end

function Q.update(dt)
  if not S or (not S.q and #S.olds == 0) then return end
  S.t = S.t + dt
  local t0 = os.clock()
  local q = S.q
  if q then
    local ok, err = pcall(function()
      if not q.car then
        if not q.done then watch(q) end
      else
        if not q.done and nearOf(q) == S.near then scanTraffic(q.p) end
        drive(q, dt)
      end
      -- (not after you yet: a way off is no reason to lose it)
      if not q.done and q.dist > (q.fleeing and cfg.quarryLost or cfg.quarryLostCalm or 900) then
        q.lostFor = (q.lostFor or 0) + dt
        if q.lostFor > 2 then lose(q, "far") end
      else q.lostFor = 0 end
      smoke(q, dt)
    end)
    if not ok then
      log("quarry: error: %s", tostring(err))
      S.err = tostring(err)
      lose(q, "error")
    end
  end
  for k = #S.olds, 1, -1 do
    local ok, keep = pcall(updateOld, S.olds[k], dt)
    if not ok then log("quarry: error: %s", tostring(keep)); S.err = tostring(keep); pcall(remove, S.olds[k]) end
    if not (ok and keep) then table.remove(S.olds, k) end
  end
  local st, ms = S.stats, (os.clock() - t0) * 1000
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

-------------------------------------------------------------------------------
-- asking
-------------------------------------------------------------------------------
function Q.state()
  local q = S and S.q
  if not q then return "none" end
  return q.done or (q.dist < (cfg.quarryNearDist or 80) and "near" or "far")
end
function Q.why() return S and S.q and S.q.why end
function Q.pos() return S and S.q and S.q.p end
function Q.dist() return S and S.q and S.q.dist end
function Q.speed() return S and S.q and S.q.s or 0 end
function Q.label() return S and S.q and S.q.label end
function Q.model() return S and S.q and S.q.model end
function Q.fleeing() return S ~= nil and S.q ~= nil and S.q.fleeing == true end
function Q.mapTarget() local q = S and S.q; return q and q.done ~= "gone" and q.p or nil end
function Q.navTarget()
  local q = S and S.q
  if not q or q.done == "gone" then return nil end
  if not q.nav or (S.t - q.navAt > 2 and flat(q.nav, q.p) > 25) then q.nav, q.navAt = v(q.p.x, q.p.y, q.p.z), S.t end
  return q.nav
end

function Q.isTraffic(i) local q = S and S.q; return q ~= nil and not q.car and not q.done and q.i == i end
function Q.matrix()
  local q = S and S.q
  if not q or q.done then return nil end
  if q.car then return q.car:GetICS():GetMatrix() end
  return D.live(q.amb) and q.amb:GetMatrix() or nil
end
-- for gun.lua: where shots are meant for it: as Q.matrix, and quarryShotAfter s after it
-- stopped (the trigger still held: no crime, nobody else shot), then with true: whichever way you face
function Q.guard()
  local q = S and (S.q or S.last)
  if q and q.done == "stopped" and q.car and S.t - q.doneAt < (cfg.quarryShotAfter or 1.5) then return q.car:GetICS():GetMatrix(), true end
  return Q.matrix()
end
-- the car itself once it's ours (stopped too), for main.lua's and wanted.lua's car lists
function Q.car() local q = S and S.q; return q and q.car or nil end
-- shot at p
function Q.hit()
  local q = S and S.q
  if not q or q.done then return end
  q.hits = q.hits + 1
  S.stats.hits = S.stats.hits + 1
  log("quarry: hit (%d of %d)", q.hits, cfg.quarryStopHits or cfg.gunStopHits or 6)
  if not q.fleeing then Q.flee("shot at") end
  if q.hits >= (cfg.quarryStopHits or cfg.gunStopHits or 6) then stop(q, "shot") end
end

-------------------------------------------------------------------------------
-- the marker: an arrow pointing down at its roof, seen through walls
-------------------------------------------------------------------------------
local function tri(a, b, c) vglVertex3f(a); vglVertex3f(b); vglVertex3f(c); vglVertex3f(c); vglVertex3f(b); vglVertex3f(a) end

local function draw()
  local q = S and (S.q or S.last)
  if not q or not q.p or q.done == "gone" or (q.done and S.t - q.doneAt > 3) then return end
  if S.t == S.lastDrawn then return end
  S.lastDrawn = S.t
  local cam = Player.CamView.CurrentCamera:GetMatrix()
  local eye, r = cam:GetRow(3), cam:GetRow(0)
  local p = q.p
  if q.car then p = q.car.Instance:GetMatrix():GetRow(3) end
  local d = p:Dist(eye)
  if d < 4 or d > (cfg.quarryMarkRange or 400) then return end
  local k = math.max(0.55, d * (cfg.quarryMarkSize or 0.022))
  local h = p.y + (cfg.quarryMarkHeight or 2.0) + k * (0.25 + 0.2 * math.sin(S.t * 6))
  local function P(x, y) return v(p.x + r.x * x * k, h + y * k, p.z + r.z * x * k) end
  rglWorldIdentity()
  vglUnbindTexture()
  rglEnableDisable(RGL_DEPTH_TEST, false)
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  for pass = 1, 2 do  -- a dark edge, then the colour
    local e = pass == 1 and 0.14 or 0
    if pass == 1 then rglSetColor(Vector4(0, 0, 0, 1))
    elseif q.done then rglSetColor(Vector4(0.2, 0.9, 0.2, 1))
    elseif q.fleeing then rglSetColor(Vector4(1, 0.15, 0.1, 1))
    else rglSetColor(Vector4(1, 0.7, 0.1, 1)) end
    tri(P(0, -e * 1.6), P(-0.8 - e * 1.5, 1 + e), P(0.8 + e * 1.5, 1 + e))
    tri(P(-0.3 - e, 1), P(-0.3 - e, 1.8 + e), P(0.3 + e, 1.8 + e))
    tri(P(-0.3 - e, 1), P(0.3 + e, 1.8 + e), P(0.3 + e, 1))
  end
  vglEnd()
  rglEnableDisable(RGL_DEPTH_TEST, true)
  S.drawn = (S.drawn or 0) + 1
end

-- from the mod's onStateBegin: our node joins this game's
function Q.attach()
  if Game == nil or cfg.policeWork == false and not cfg.missions then return end  -- (missions2.lua has one too)
  if node == nil then
    node = luaNode("modtownQuarry")  -- (kept for good, as gun.lua's)
    node.AutoDeclareCullable = true
    node.Cull = function()
      local ok, err = pcall(draw)
      if not ok and not Q.lastError then Q.lastError = tostring(err); log("quarry draw error: %s", Q.lastError) end
    end
  end
  Game:AddChild(node)
end

-- tests
function Q.debug() return S end

return Q
end

local first = make()
first.new = make
return first
