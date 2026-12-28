-- Modtown Madness 2: what the stars do to a chase (gta-heat branch).
--
-- * H.lost(): nil, or 0..1: how far the escape has got while no cop sees
--   you, from the timers the chase already has (for the HUD). Plus a short
--   "They lost you" once a search.
-- * Car swap (heatSwap): get into another car while no cop has seen you for
--   heatSwapUnseen s and the time left is halved, once a chase, until a cop
--   sees you again.
-- * Each new star tier said once a chase, in one line (heatTiers).
-- * Roadblocks (roadBlocks) at roadBlockFrom stars and up: two police cars
--   of the mod's own (main.lua's parked cars, so nobody drives them) angled
--   across the road you're driving, lights on. Put there out of sight,
--   roadBlockNear m or more ahead along the road, only where the road is
--   wide enough for a gap of roadBlockGap m: a whole lane at the road's
--   edge (your side of a two-way street). Said about roadBlockWarn m before
--   it, with the side the gap is on. Gone once you're past it and it's
--   behind the camera, or once you've turned off and can't see it. Traffic
--   stops short of the cars (its own AI doesn't know them); the chasing cops
--   never reach them, for the block goes first.
--
-- wanted.lua asks H.need (the escape's times) and H.blockCars (the cops'
-- cap); main.lua calls init / reset at each level start and update each frame.

local H = {}
local roads = require("scripts/ModtownMadness/roads")
local copsight = require("scripts/ModtownMadness/copsight")

local cfg, log, D = nil, function() end, {}
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end

function H.reset()
  S = { t = 0, wanted = 0, said = {}, lostSaid = false, lostSaidAt = -99, switches = nil, swapUsed = false, bonus = nil,
        block = nil, cands = nil, planAt = 0, nextBlockAt = 0, highFor = 0,
        stats = { lost = 0, swaps = 0, swapRefused = nil, tiers = 0, blocks = 0, warned = 0, passed = 0, dropped = 0, hits = 0,
                  held = 0, why = {}, ms = 0, msMax = 0, frames = 0, placeMs = 0 } }
end

-- deps: hud, wanted, onFoot, respawning, playerPos, speed, switches, model, lastCrime, parkCar, removeParked,
-- parked, carsNear, live, chasing (cops after you now), policeModel, goals (points to keep clear of),
-- callOffFar (wanted.lua: the farthest cops sent home), mission (one is running), escape (wanted.lua: the escape's counts), when (hudline.lua),
-- offer (payoff.lua: a garage has its price for you)
function H.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  H.reset()
end

-------------------------------------------------------------------------------
-- the escape: how far it has got, and the car swap
-------------------------------------------------------------------------------
-- the time needed on a count (which: "sight" / "calm") that has `T` to go in
-- all: after a swap half of what was left then
function H.need(T, which)
  local b = S and S.bonus
  if not b then return T end
  local had = b[which] or 0
  if T <= had then return T end
  return had + (T - had) * (cfg.heatSwapLeft or 0.5)
end

function H.lost()
  if not S or D.wanted() <= 0 or D.respawning() then return nil end
  local e = D.escape()
  if e.seen or (e.unseenFor or 0) < (cfg.heatLostAfter or 1.5) then return nil end
  return math.max(0, math.min(1, e.progress))
end

local function updateLost(e)
  if e.seen or not e.unseenFor then S.lostSaid = false return end
  if S.lostSaid or cfg.heatLostText == false or e.unseenFor < (cfg.heatLostSay or 3) or not e.everSeen then return end
  if S.t - S.lostSaidAt < 15 then S.lostSaid = true return end
  S.lostSaid, S.lostSaidAt = true, S.t
  S.stats.lost = S.stats.lost + 1
  D.hud(D.onFoot() and "They lost you. Stay hidden!" or "They lost you. Keep going!", 2.5, "event",
        D.when("heat-lost", function() return S ~= nil and S.lostSaid and D.wanted() > 0 end))
end

local function updateSwap(e)
  local n = D.switches()
  local before = S.switches
  S.switches = n
  if S.bonus and e.seen then S.bonus = nil; log("heat: seen in the new car, the swap no longer counts") end
  -- (the car they know: the one you're in while a cop sees you)
  if not S.known or (e.seen and not D.onFoot()) then S.known = D.model() end
  if not before or n == before or D.respawning() then return end
  local why = nil
  if cfg.heatSwap == false then why = "off"
  elseif S.swapUsed then why = "once a chase"
  elseif e.seen or (e.unseenFor or 0) < (cfg.heatSwapUnseen or 3) then why = "not unseen long enough"
  elseif D.model() == S.known then why = "same model and paint"
  elseif string.lower(D.model()):find("cop") then why = "a police car"
  else
    local c = D.lastCrime()
    if c and c.seen and os.clock() - c.at < 10 then why = "seen taking it" end
  end
  S.stats.swapRefused = why
  if why then log("heat: car changed (%s): no bonus, %s", D.model(), why) return end
  S.swapUsed = true
  S.bonus = { sight = e.lostFor or 0, calm = e.calmFor or 0 }
  S.stats.swaps = S.stats.swaps + 1
  log("heat: into a '%s' unseen (%.1f s): the time left is cut to x%.2f", D.model(), e.unseenFor, cfg.heatSwapLeft or 0.5)
  D.hud("New car! They want the old one", 3.0, "event", D.when("heat-swap", function() return D.wanted() > 0 end))
end

-------------------------------------------------------------------------------
-- star tiers
-------------------------------------------------------------------------------
local function blocksOn()
  if not cfg.roadBlocks then return false end
  local c = cfg.roadBlockCities
  return not c or c[D.city()] == true
end

local function updateTier(w)
  if w == S.wanted then return end
  local up = w > S.wanted
  S.wanted = w
  if w == 0 then S.said, S.swapUsed, S.bonus, S.known, S.lostSaid = {}, false, nil, nil, false return end
  if not up or S.said[w] or cfg.heatTiers == false then return end
  for n = 1, w do S.said[n] = true end
  local text = (cfg.heatTierText or {})[w]
  if w == 3 and not blocksOn() then text = cfg.heatTierNoBlocks end
  if w == 4 and cfg.copGuns == false then text = nil end
  if not text then return end
  S.stats.tiers = S.stats.tiers + 1
  -- ("info": under the crime that brought the star, up when the line is free)
  -- (not at a garage that offers a pay-off: its price waits for the same free
  -- line, below an "info", and was dropped or 8 s late: shop_fixes)
  D.hud(text, 2.5, "info", D.when("heat-tier", function() return D.wanted() == w and not D.offer() end))
end

-------------------------------------------------------------------------------
-- roadblocks: where
-------------------------------------------------------------------------------
-- the lanes of edge e crossing the point p (its road's flat direction u,
-- r to the right): { off (m to the right of p), own (drives along u) }
local function lanesAt(e, towardB, p, r)
  local path = AIMAP:Path(e.id)
  local n, list = path.NumVerts, {}
  for side = 0, 1 do
    for l = 0, path:GetLaneCount(side) - 1 do
      local best, bx, bz
      local a = path:GetLaneVertex(0, l, side)
      local ax, az = a.x, a.z
      if ax ~= 0 or az ~= 0 then  -- (lanes with no points: all 0)
        for s = 1, n - 1 do
          local b = path:GetLaneVertex(s, l, side)
          local dx, dz = b.x - ax, b.z - az
          local l2 = dx * dx + dz * dz
          local k = l2 > 0 and math.max(0, math.min(1, ((p.x - ax) * dx + (p.z - az) * dz) / l2)) or 0
          local x, z = ax + dx * k, az + dz * k
          local d = (x - p.x) ^ 2 + (z - p.z) ^ 2
          if not best or d < best then best, bx, bz = d, x, z end
          ax, az = b.x, b.z
        end
        list[#list + 1] = { off = (bx - p.x) * r.x + (bz - p.z) * r.z, own = (side == 1) == towardB }
      end
    end
  end
  table.sort(list, function(a, b) return a.off < b.off end)
  return list
end

local HALF = 1.9          -- m from a lane's middle to its edge

-- Can a block stand on edge e, s m along it from its A end, for a car going
-- towards B (or A)? Everything but the view and the cars there now.
-- Returns { p, u, r, gapSide, gapAt, cars = { { p, f } }, lo, hi } or nil, why.
local function spotAt(e, towardB, s, pick)
  local along = towardB and s or e.len - s        -- m driven on this road up to it
  if along < (cfg.roadBlockRun or 45) then return nil, "junction before" end
  if e.len - along < 15 then return nil, "junction behind" end
  local k = 1
  while k < #e.pts - 1 and e.cum[k + 1] < s do k = k + 1 end
  local a, b = e.pts[k], e.pts[k + 1]
  local seg = math.max(0.01, e.cum[k + 1] - e.cum[k])
  local t = math.max(0, math.min(1, (s - e.cum[k]) / seg))
  local p = v(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)
  local ux, uz = (b.x - a.x) / seg, (b.z - a.z) / seg
  if not towardB then ux, uz = -ux, -uz end
  if math.abs(b.y - a.y) / seg > (cfg.roadBlockSlope or 0.08) then return nil, "steep" end
  -- straight on the way up to it
  for j = 1, #e.pts - 1 do
    local m = (e.cum[j] + e.cum[j + 1]) / 2
    local d = towardB and s - m or m - s
    if d > -20 and d < 60 then
      local l = math.max(0.01, e.cum[j + 1] - e.cum[j])
      local x, z = (e.pts[j + 1].x - e.pts[j].x) / l, (e.pts[j + 1].z - e.pts[j].z) / l
      if math.abs(x * ux + z * uz) < 0.97 then return nil, "bend" end
    end
  end
  local u, r = v(ux, 0, uz), v(-uz, 0, ux)
  local lanes = lanesAt(e, towardB, p, r)
  local n = #lanes
  if n < 2 then return nil, "narrow" end
  local two = false
  for i = 2, n do if lanes[i].own ~= lanes[1].own then two = true end end
  -- the gap: the lane at the edge of your side; one-way, either edge
  local gap
  if two then gap = lanes[n].own and lanes[n] or lanes[1].own and lanes[1] or nil
  else gap = (pick or math.random(2)) == 1 and lanes[1] or lanes[n] end
  if not gap or not gap.own then return nil, "no lane of yours" end
  local side = gap == lanes[n] and 1 or -1
  -- a median (posts, trees) between the two ways: no
  if two then
    for i = 2, n do
      if lanes[i].own ~= lanes[i - 1].own and lanes[i].off - lanes[i - 1].off > 6.4 then return nil, "median" end
    end
  end
  local size = H.carSize or { x = 2.0, z = 5.4 }
  local yaw = math.rad(cfg.roadBlockAngle or 62)
  local cw = size.z * math.sin(yaw) + size.x * math.cos(yaw)       -- m of road a car takes
  local free = math.max((cfg.roadBlockGap or 4.5) - HALF, 2.2)     -- from the gap lane's middle to the first car
  local farEdge = (side == 1 and lanes[1].off or lanes[n].off) - side * HALF
  local c1 = gap.off - side * (free + cw / 2)
  local c2 = c1 - side * (cw + 0.5)
  -- (all of the first on the road; the second no farther over than its edge)
  if (c1 - side * cw / 2 - farEdge) * side < -0.6 then return nil, "narrow" end
  local back = 0
  if (c2 - side * cw / 2 - farEdge) * side < -0.6 then
    c2 = farEdge + side * (cw / 2 - 0.6)
    back = 5.0  -- (behind the first)
  end
  local spot = { p = p, u = u, r = r, side = side, gapAt = gap.off, lanes = n, two = two, width = (lanes[n].off - lanes[1].off) + 2 * HALF,
                 e = e, s = s, towardB = towardB, gap = free + HALF, cars = {} }
  for i, off in ipairs({ c1, c2 }) do
    local q = p + r * off + u * (i == 2 and back or 0)
    local hit = PHYS:Collide(v(q.x, p.y + 3, q.z), v(q.x, p.y - 4, q.z))
    if not hit then return nil, "no ground" end
    if hit.Normal.y < 0.985 or math.abs(hit.Point.y - p.y) > 1.2 then return nil, "uneven" end
    -- (noses towards the gap, a little your way)
    local fx, fz = r.x * side * math.sin(yaw) - ux * math.cos(yaw), r.z * side * math.sin(yaw) - uz * math.cos(yaw)
    local up = hit.Normal
    spot.cars[i] = { p = v(q.x, hit.Point.y, q.z), f = v(fx, 0, fz), up = v(up.x, up.y, up.z) }
  end
  spot.lo = math.min(c1, c2) - cw / 2
  spot.hi = math.max(c1, c2) + cw / 2
  -- nothing standing in the gap (walls, posts, parked cars), nor where the cars go
  local function strip(off, d0, d1)
    local prev = nil
    for d = d0, d1, 11 do
      local x, z = p.x + r.x * off + ux * d, p.z + r.z * off + uz * d
      local g = PHYS:Collide(v(x, p.y + 4, z), v(x, p.y - 6, z))
      if not g then return "no ground" end
      local q = v(x, g.Point.y + 0.8, z)
      if prev then
        if PHYS:Collide(prev, q) then return "wall" end
        local ok, b2 = pcall(function() return PHYS:CollideMask(prev, q, 2, 8) end)
        if ok and b2 then return "prop" end
      end
      prev = q
    end
  end
  for _, off in ipairs({ gap.off - side * 1.8, gap.off, gap.off + side * 1.5 }) do
    local w = strip(off, -33, 33)
    if w then return nil, w .. " in the gap" end
  end
  for _, off in ipairs({ c1, c2 }) do
    local w = strip(off, -11, 11)
    if w then return nil, w .. " in its place" end
  end
  return spot
end
H.spotAt = spotAt

-- the road you're on and straight on from it: places between near and far m
-- ahead, { e, towardB, s, d }
local function ahead(here, fwd, near, far)
  local at = roads.locate(here)
  if not at or at.off > at.e.hw + 5 then return nil, "off the road" end
  local e = at.e
  local a, b = e.pts[at.k], e.pts[at.k + 1]
  local l = math.max(0.01, flat(a, b))
  local along = ((b.x - a.x) * fwd.x + (b.z - a.z) * fwd.z) / l
  if math.abs(along) < 0.6 then return nil, "not along the road" end
  local towardB = along > 0
  local list, d0 = {}, towardB and -at.s or -(e.len - at.s)   -- (d0: m from you to this road's start)
  for _ = 1, 8 do
    local step = cfg.roadBlockStep or 15
    for x = step, e.len, step do
      local d = d0 + x
      if d >= near and d <= far then list[#list + 1] = { e = e, towardB = towardB, s = towardB and x or e.len - x, d = d } end
    end
    d0 = d0 + e.len + (towardB and e.eb or e.ea)
    if d0 > far then break end
    -- straight on at the junction
    local node = towardB and e.b or e.a
    local back = towardB and e.outB or e.outA     -- (from the junction back along this road)
    local best, bestDot = nil, 0.8
    for _, o in ipairs(node.out) do
      if o.e ~= e and o.ok then
        local w = o.fromA and o.e.outA or o.e.outB
        local dot = -(w.x * back.x + w.z * back.z)
        if dot > bestDot then best, bestDot = o, dot end
      end
    end
    if not best then break end
    e, towardB = best.e, best.fromA
    d0 = d0 + (towardB and e.ea or e.eb)
  end
  return list
end
H.ahead = ahead

-- a spot's cars seen from `eye`? (their roofs and sides)
local function seenFrom(eye, spot)
  for _, c in ipairs(spot.cars) do
    for _, y in ipairs({ 1.6, 0.8 }) do
      if copsight.lineClear(eye, v(c.p.x, c.p.y + y, c.p.z)) then return true end
    end
  end
  return false
end

-- no traffic so near its cars, on its way to them, that it couldn't stop
function H.roomToStop(spot)
  local p, u, r = spot.p, spot.u, spot.r
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and D.live(amb) then
      local m = amb:GetMatrix()
      local q = m:GetRow(3)
      local dx, dz = q.x - p.x, q.z - p.z
      if math.abs(dx) < 60 and math.abs(dz) < 60 and math.abs(q.y - p.y) < 8 then
        local a, lat = dx * u.x + dz * u.z, dx * r.x + dz * r.z
        if lat > spot.lo - 1.3 and lat < spot.hi + 1.3 then
          local bk, sp = m:GetRow(2), amb.Speed or 0
          local h = -(bk.x * u.x + bk.z * u.z)
          if math.abs(a) < 9 or (a * h < 0 and math.abs(a) < 16 + sp * sp / 8) then return false end
        end
      end
    end
  end
  return true
end

local function dynamicOk(spot, here)
  -- out of your sight now...
  if seenFrom(v(here.x, here.y + 2.5, here.z), spot) then return nil, "in sight" end
  -- ...and in plain view from roadBlockView m before it, or its road's start
  local along = spot.towardB and spot.s or spot.e.len - spot.s
  local d = math.min(cfg.roadBlockView or 90, along)
  local x, z = spot.p.x - spot.u.x * d, spot.p.z - spot.u.z * d
  local g = PHYS:Collide(v(x, spot.p.y + 12, z), v(x, spot.p.y - 12, z))
  if not g then return nil, "no ground before it" end
  if not copsight.lineClear(v(x, g.Point.y + 1.3, z), v(spot.p.x, spot.p.y + 1.2, spot.p.z)) then return nil, "behind a crest" end
  for _, q in pairs(D.goals()) do
    if flat(q, spot.p) < (cfg.roadBlockGoal or 150) then return nil, "near the goal" end
  end
  local busy = false
  for _, c in ipairs(spot.cars) do D.carsNear(c.p, 8, function() busy = true end) end
  if busy then return nil, "cars there" end
  if not H.roomToStop(spot) then return nil, "traffic coming" end
  return true
end
H.dynamicOk = dynamicOk

-------------------------------------------------------------------------------
-- roadblocks: putting them there and taking them away
-------------------------------------------------------------------------------
local function matrixFor(c)
  -- right, up, back: the car's axes on the slope
  local up, f = c.up, c.f
  local k = f.x * up.x + f.y * up.y + f.z * up.z
  local fx, fy, fz = f.x - up.x * k, f.y - up.y * k, f.z - up.z * k
  local l = math.max(0.01, math.sqrt(fx * fx + fy * fy + fz * fz))
  fx, fy, fz = fx / l, fy / l, fz / l
  local rx, ry, rz = fy * up.z - fz * up.y, fz * up.x - fx * up.z, fx * up.y - fy * up.x
  return Matrix34(rx, ry, rz, up.x, up.y, up.z, -fx, -fy, -fz, c.p.x, c.p.y + (cfg.roadBlockLift or 0.05), c.p.z)
end

local function lights(entry, on)
  pcall(function() entry.car.Siren.Active = on end)
end

local function isParked(entry)
  for _, e in ipairs(D.parked()) do if e == entry then return true end end
  return false
end

-- the next of its two cars, one a frame (building one takes 5-15 ms the first time)
local function putCar(b)
  local i = #b.entries + 1
  local model = D.policeModel()
  local t0 = os.clock()
  local ok, e = pcall(D.parkCar, model, 0, matrixFor(b.spot.cars[i]))
  if not ok or not e then
    log("heat: roadblock car '%s' failed: %s", tostring(model), tostring(e))
    return false
  end
  e.keep = true
  pcall(function() e.car:ClearDamage() end)
  H.carSize = H.carSize or { x = e.car.CarSim.Size.x, z = e.car.CarSim.Size.z }
  lights(e, true)
  b.entries[i] = e
  b.todo = #b.spot.cars - i
  S.stats.placeMs = math.max(S.stats.placeMs, (os.clock() - t0) * 1000)
  return true
end

-- (also for tests) the block on `spot`
function H.place(spot, why)
  if S.block then return false end
  local b = { spot = spot, entries = {}, at = S.t, best = math.huge, hold = {}, scanAt = 0, why = why }
  if not putCar(b) then S.nextBlockAt = S.t + 60 return false end
  S.block = b
  local st = S.stats
  st.blocks, st.last = st.blocks + 1, spot
  log("heat: roadblock at %.0f, %.0f, %.0f (%.0f m off): %d lanes, %.1f m wide, gap %.1f m on the %s", spot.p.x, spot.p.y,
      spot.p.z, flat(spot.p, D.playerPos()), spot.lanes, spot.width, spot.gap, spot.side == 1 and "right" or "left")
  return true
end

local function release(b, i)
  local amb = AIMAP:Vehicle(i)
  if amb then pcall(function() amb:ClearSpeedCap() end) end
  b.hold[i] = nil
end

function H.clearBlock(why)
  local b = S and S.block
  if not b then return end
  S.block = nil
  for i in pairs(b.hold) do release(b, i) end
  for _, e in ipairs(b.entries) do
    lights(e, false)
    e.block, e.keep = nil, nil
    if isParked(e) then D.removeParked(e) end
  end
  S.stats.why[why] = (S.stats.why[why] or 0) + 1
  log("heat: roadblock gone after %.1f s (%s)", S.t - b.at, why)
end

-- traffic held: capped along a braking curve to a stop before the cars (its
-- AI drives on rails and doesn't know them)
local function capHeld(b)
  local p, u = b.spot.p, b.spot.u
  for i, way in pairs(b.hold) do
    local amb = AIMAP:Vehicle(i)
    if not amb then b.hold[i] = nil
    else
      local q = amb:GetMatrix():GetRow(3)
      local a = math.abs((q.x - p.x) * u.x + (q.z - p.z) * u.z)
      -- (the second car may stand 5 m behind the first)
      local gap = a - amb.FrontBumperDistance - (way > 0 and 7 or 12)
      amb:SetSpeedCap(math.sqrt(2 * 4 * math.max(0, gap)))
    end
  end
end

-- traffic heading for the cars
local function holdTraffic(b)
  local sp = b.spot
  local p, u, r = sp.p, sp.u, sp.r
  if S.t >= b.scanAt then
    b.scanAt = S.t + 0.25
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      local want = nil
      if amb and D.live(amb) then
        local m = amb:GetMatrix()
        local q = m:GetRow(3)
        local dx, dz = q.x - p.x, q.z - p.z
        if math.abs(dx) < 90 and math.abs(dz) < 90 and math.abs(q.y - p.y) < 8 then
          local bk = m:GetRow(2)
          local h = -(bk.x * u.x + bk.z * u.z)            -- (+: your way)
          local a, lat = dx * u.x + dz * u.z, dx * r.x + dz * r.z
          if math.abs(h) > 0.7 and a * h < 0 and lat > sp.lo - 1.3 and lat < sp.hi + 1.3 then want = h > 0 and 1 or -1 end
        end
      end
      if want then
        if not b.hold[i] then S.stats.held = S.stats.held + 1 end
        b.hold[i] = want
      elseif b.hold[i] then release(b, i) end
    end
  end
  capHeld(b)
end

-- can you see it? (your camera; far off, a car is still a dot: the line counts)
local function inView(b, here)
  if flat(b.spot.p, here) > 500 then return false end  -- (a respawn across the city)
  local ok, cam, bk = pcall(function()
    local m = Player.CamView.CurrentCamera:GetMatrix()
    return m:GetRow(3), m:GetRow(2)
  end)
  if not ok then return true end
  for _, e in ipairs(b.entries) do
    local q = e.car:GetICS():GetPosition()
    local dx, dz = q.x - cam.x, q.z - cam.z
    local d = math.max(0.1, math.sqrt(dx * dx + dz * dz))
    local l = math.max(0.01, math.sqrt(bk.x * bk.x + bk.z * bk.z))
    local cosA = -(dx * bk.x + dz * bk.z) / (d * l)
    if d < 6 or (cosA > 0.35 and copsight.lineClear(cam, v(q.x, q.y + 1.0, q.z))) then return true end
  end
  return false
end

local function updateBlock(b, here)
  local sp = b.spot
  local dx, dz = here.x - sp.p.x, here.z - sp.p.z
  local d = math.sqrt(dx * dx + dz * dz)
  local along = dx * sp.u.x + dz * sp.u.z
  local lat = dx * sp.r.x + dz * sp.r.z
  -- (put somewhere else: released, discharged)
  local lx, lz = b.lx or here.x, b.lz or here.z
  b.lx, b.lz = here.x, here.z
  if (here.x - lx) ^ 2 + (here.z - lz) ^ 2 > 150 * 150 then H.clearBlock("you're elsewhere") return end
  b.d, b.along, b.lat = d, along, lat
  if d < b.best then b.best = d end
  holdTraffic(b)
  if b.todo > 0 and not putCar(b) then H.clearBlock("no car") return end
  -- one of them taken (E), or thrown out of the parked cars
  for k = #b.entries, 1, -1 do
    if not isParked(b.entries[k]) then b.entries[k].block = nil; lights(b.entries[k], false); table.remove(b.entries, k) end
  end
  if #b.entries == 0 then H.clearBlock("taken") return end
  if not b.warned and not D.onFoot() and along < 0 and math.abs(lat) < 25 and d < (cfg.roadBlockWarn or 150) then
    b.warned = true
    S.stats.warned = S.stats.warned + 1
    S.stats.warnedAt = d
    D.hud(sp.side == 1 and "Roadblock! Gap on the right" or "Roadblock! Gap on the left", 3.0, "event",
          D.when("heat-block", function() return S ~= nil and S.block == b and not b.done end), true)
  end
  if not b.done then
    if along > 8 and d < 60 then
      b.done, b.doneAt = "passed", S.t
      S.stats.passed = S.stats.passed + 1
      S.stats.passLat = lat
    elseif D.wanted() == 0 or D.respawning() then b.done, b.doneAt = "chase over", S.t
    elseif d > b.best + 60 or d > (cfg.roadBlockFar or 430) + 60 then b.done, b.doneAt = "turned off", S.t
    elseif S.t - b.at > (cfg.roadBlockLife or 60) and d > 25 then b.done, b.doneAt = "too long", S.t end
    if b.done and b.done ~= "passed" then S.stats.dropped = S.stats.dropped + 1 end
  end
  if b.done and S.t >= (b.lookAt or 0) then
    b.lookAt = S.t + 0.2
    if not inView(b, here) then H.clearBlock(b.done) end
  end
end

-- What takes 30-40 ms the first time, done just after the level starts and not
-- in a chase: the road graph, two police cars for the pool.
function H.warm()
  S.warm = true
  if not blocksOn() then return end
  roads.graph()
  local p, two = D.playerPos(), {}
  for i = 1, 2 do
    local ok, e = pcall(D.parkCar, D.policeModel(), 0, Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x + 6 * i, p.y + 60, p.z))
    if ok and e then e.keep = true; two[#two + 1] = e end
  end
  for _, e in ipairs(two) do e.block, e.keep = nil, nil; D.removeParked(e) end
  S.warmed = true
end

local function why(w) S.stats.no = S.stats.no or {}; S.stats.no[w] = (S.stats.no[w] or 0) + 1; S.stats.lastNo = w end

local function copCap() return type(cfg.starCops) == "table" and cfg.starCops[#cfg.starCops] or cfg.starCops or 5 end

local function planBlock(w, dt)
  if not blocksOn() or w < (cfg.roadBlockFrom or 3) or D.onFoot() or D.respawning() then
    S.highFor, S.cands = 0, nil
    return
  end
  S.highFor = S.highFor + dt
  if S.highFor < (cfg.roadBlockFirst or 12) or S.t < S.nextBlockAt then return end
  if S.missionAt and S.t - S.missionAt < (cfg.roadBlockMission or 20) then return end
  local here = D.playerPos()
  if S.cands then
    -- one place a frame looked at closely
    local c = table.remove(S.cands, 1)
    if not c then S.cands = nil; S.planAt = S.t + 0.7 return end
    local spot, no = spotAt(c.e, c.towardB, c.s)
    if not spot then why(no) return end
    if flat(spot.p, here) < (cfg.roadBlockNear or 250) then why("too near") return end
    local ok, no2 = dynamicOk(spot, here)
    if not ok then why(no2) return end
    S.cands = nil
    local cap = copCap()
    local over = D.chasing() + 2 - cap
    if over > 0 and not D.callOffFar(over, cfg.roadBlockCopFar or 120) then why("cop cap") return end
    if H.place(spot, "chase") then S.nextBlockAt = S.t + (cfg.roadBlockEvery or 60) end
    return
  end
  if S.t < S.planAt then return end
  S.planAt = S.t + 0.7
  if D.speed() < (cfg.roadBlockSpeed or 10) then why("slow") return end
  local cap = copCap()
  local over = D.chasing() + 2 - cap
  if over > 0 and not D.callOffFar(over, cfg.roadBlockCopFar or 120, true) then why("cop cap") return end
  local fwd = roads.carHeading()
  if not fwd then return end
  local list, no = ahead(here, fwd, (cfg.roadBlockNear or 250) + 10, cfg.roadBlockFar or 430)
  if not list then why(no) return end
  if #list == 0 then why("no road ahead") return end
  S.cands = list
end

function H.traffic() if S and S.block then capHeld(S.block) end end

-- the block's cars, for wanted.lua: how many (the cops' cap), and each one's
-- place (hitting one is ramming a cop)
function H.blockCars() return S and S.block and #S.block.entries or 0 end
function H.eachBlockCar(fn)
  if not S or not S.block then return end
  for k, e in ipairs(S.block.entries) do fn(k, e.car:GetICS():GetPosition()) end
end
function H.blockHit() S.stats.hits = S.stats.hits + 1 end

-------------------------------------------------------------------------------
function H.update(dt)
  if not S then return end
  local t0 = os.clock()
  S.t = S.t + dt
  local w = D.wanted()
  local ok, err = pcall(function()
    updateTier(w)
    if D.mission() then S.missionAt = S.missionAt or S.t else S.missionAt = nil end
    if w > 0 then
      local e = D.escape()
      updateLost(e)
      updateSwap(e)
    else
      S.switches = D.switches()
      if not S.warm and S.t > 1 then H.warm() end
    end
    if S.block then updateBlock(S.block, D.playerPos()) else planBlock(w, dt) end
  end)
  if not ok then
    S.err = tostring(err)
    log("heat: error: %s", S.err)
    pcall(H.clearBlock, "error")
    S.nextBlockAt = S.t + 60
  end
  local ms = (os.clock() - t0) * 1000
  if S.warmed then S.warmed = nil; log("heat: got ready in %.0f ms", ms) return end
  local st = S.stats
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

function H.stop() if S then H.clearBlock("level end") end end
-- tests
function H.state() return S end
function H.deps() return D end
function H.blocksOn() return blocksOn() end

return H
