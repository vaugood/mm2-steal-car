-- Modtown Madness 2 autotest: escaping on foot (copsight.lua).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   sight_probe [city=..]   finds places off the road network (parks, plazas)
--                           and checks the sight-line probes against the city
--   foot_hide [city=..] [to=off|road]
--                           on foot and wanted, run (real UP + SPACE) from
--                           the road into a place cars can't follow; the cops
--                           lose sight of you, search and lose you. to=road:
--                           run along the road in plain view instead (the
--                           control: busted or still wanted). to=off: copsight
--                           off (the old rule). Suffix _norr: re-routing off
--   foot_seen_lost [city=..] [to=stand]
--                           the same place, but stand at the route's start
--                           until a cop within 70 m has seen you, then run in
--                           (must end LOST THEM, after being seen and losing
--                           sight); to=stand: the control, stay there in view
--                           (must not end lost)

local F = {}

local T, H
local R = {}               -- route helpers defined further down (foot_hide)
local quietRoutes = false
local PASS_IN, PASS_HIDDEN = 15, 0.7 -- passages: m in that must be hidden, from this share of the road points

local function api() return H.onfootApi() end
local function sight() return api().copsight end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b)
  local dx, dz = a.x - b.x, a.z - b.z
  return math.sqrt(dx * dx + dz * dz)
end

-- ground height at x, z near height `ref` (nil if none): probed down from
-- ref + 20 to ref - 20 in pieces of `groundStep` m (long probes can
-- overflow the city collision, see copsight.lua)
local groundStep = 4
local function groundNear(x, z, ref)
  local y = ref + 20
  while y > ref - 20 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - groundStep, z))
    if hit then return hit.Point.y, hit.Normal.y end
    y = y - groundStep
  end
  return nil
end

-------------------------------------------------------------------------------
-- off-road places: points 20 m apart over the city, kept when they're far
-- from every traffic lane (copsight.roadDistance) and there's open ground
-- near road height (not a roof: a building's roof is far above the road).
-------------------------------------------------------------------------------
local STEP = 20
local probe

local function nearestLaneY(p)
  -- height of the nearest intersection: a reference for "road level"
  local best, bestD = nil, math.huge
  for i = 0, AIMAP.NumIntersections - 1 do
    local c = AIMAP:Intersection(i).Center
    local d = flat(c, p)
    if d < bestD then best, bestD = c, d end
  end
  return best and best.y or 0, bestD
end

local function offroadStart()
  local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
  for i = 0, AIMAP.NumIntersections - 1 do
    local c = AIMAP:Intersection(i).Center
    x0, x1 = math.min(x0, c.x), math.max(x1, c.x)
    z0, z1 = math.min(z0, c.z), math.max(z1, c.z)
  end
  probe = { x0 = x0, x1 = x1, z0 = z0, z1 = z1, x = x0, z = z0, cells = {}, n = 0, kept = 0, t0 = os.clock() }
  T.log("offroad: scanning x %.0f..%.0f, z %.0f..%.0f every %d m", x0, x1, z0, z1, STEP)
end

-- a few hundred points per frame; true when done
local function offroadTick()
  local p = probe
  for _ = 1, 300 do
    if p.x > p.x1 then return true end
    local pt = v(p.x, 0, p.z)
    p.n = p.n + 1
    local rd = sight().roadDistance(pt)
    if rd >= 25 then
      local ref, refD = nearestLaneY(pt)
      if refD < 400 then
        local y, ny = groundNear(p.x, p.z, ref)
        if y and ny and ny > 0.85 and math.abs(y - ref) < 8 then
          local cx, cz = math.floor((p.x - p.x0) / STEP + 0.5), math.floor((p.z - p.z0) / STEP + 0.5)
          p.cells[cx * 10000 + cz] = { x = p.x, y = y, z = p.z, rd = rd, cx = cx, cz = cz }
          p.kept = p.kept + 1
        end
      end
    end
    p.z = p.z + STEP
    if p.z > p.z1 then p.z, p.x = p.z0, p.x + STEP end
  end
  return false
end

-- connected groups of kept points, biggest first
local function offroadClusters()
  local seen, clusters = {}, {}
  for k, c in pairs(probe.cells) do
    if not seen[k] then
      local list, stack = {}, { c }
      seen[k] = true
      while #stack > 0 do
        local cur = table.remove(stack)
        list[#list + 1] = cur
        for dx = -1, 1 do
          for dz = -1, 1 do
            local kk = (cur.cx + dx) * 10000 + (cur.cz + dz)
            local n = probe.cells[kk]
            if n and not seen[kk] then seen[kk] = true; stack[#stack + 1] = n end
          end
        end
      end
      local sx, sz, deep = 0, 0, list[1]
      for _, q in ipairs(list) do
        sx, sz = sx + q.x, sz + q.z
        if q.rd > deep.rd then deep = q end
      end
      clusters[#clusters + 1] = { n = #list, cx = sx / #list, cz = sz / #list, deep = deep, pts = list }
    end
  end
  table.sort(clusters, function(a, b) return a.n > b.n end)
  return clusters
end

-------------------------------------------------------------------------------
-- sight lines: from a point, 16 directions out to 60 m at head height
-------------------------------------------------------------------------------
local function fan(label, p)
  local parts = {}
  local eye = v(p.x, p.y + 1.4, p.z)
  for i = 0, 15 do
    local a = i * math.pi / 8
    local to = eye + v(math.sin(a), 0, math.cos(a)) * 60
    local clear, at = sight().lineClear(eye, to)
    parts[#parts + 1] = clear and "--" or string.format("%.0f", at)
  end
  T.log("FAN %s at (%.0f, %.1f, %.0f), road %.0f m: hits per 22.5 deg from +z: %s", label, p.x, p.y, p.z,
        sight().roadDistance(p), table.concat(parts, " "))
end

-- the spot where the free camera's 1500 m probe overflowed CollideSegment
-- (docs/lua-api-notes.md, "Renderer crash"): many short sight probes there
local function stress(T)
  local c = v(-509, 0, -613)
  local y = groundNear(c.x, c.z, 20) or 20
  local t0, n, hits = os.clock(), 0, 0
  math.randomseed(7)
  for _ = 1, 400 do
    local a = v(c.x + (math.random() - 0.5) * 160, y + 0.5 + math.random() * 3, c.z + (math.random() - 0.5) * 160)
    local ang = math.random() * 2 * math.pi
    local b = a + v(math.sin(ang), (math.random() - 0.5) * 0.2, math.cos(ang)) * 90
    local clear = sight().lineClear(a, b)
    n = n + 1
    if not clear then hits = hits + 1 end
  end
  local st = sight().stats()
  T.log("RESULT stress: %d sight lines of 90 m (%d probes so far) near (-509, -613), %d blocked, %.1f ms total, worst line %.2f ms",
        n, st.probes, hits, (os.clock() - t0) * 1000, st.maxProbeTime)
end

-------------------------------------------------------------------------------
-- scenarios
-------------------------------------------------------------------------------
local function city() return string.lower(tostring(Level and Level.Name or MMSTATE.CityName)) end

-- city-wide: sight lines of 90 m from random pavement points (the AI map's
-- sidewalk lines) at head height, in random directions, 200 a frame
local function linesStress(T, frame, st)
  for _ = 1, 200 do
    local path = AIMAP:Path(math.random(0, AIMAP.NumPaths - 1))
    local n = path and path.NumVerts or 0
    local side = math.random(0, 1)
    if n >= 2 and path:GetSidewalkCount(side) > 0 then
      local p = path:GetSidewalkVertex(math.random(0, n - 1), 0, side)
      local a = v(p.x, p.y + 1.3 + math.random() * 0.3, p.z)
      local ang = math.random() * 2 * math.pi
      local b = a + v(math.sin(ang), (math.random() - 0.5) * 0.1, math.cos(ang)) * (20 + math.random() * 70)
      local clear = sight().lineClear(a, b)
      st.n = st.n + 1
      if not clear then st.hits = st.hits + 1 end
    end
  end
end

local function sightProbe()
  local clusters
  local mode = os.getenv("MODTOWN_TEST_TO") or "shots"
  if mode == "scan20" then groundStep = 20 end
  if mode == "lines" then
    local st = { n = 0, hits = 0 }
    return {
      { at = 30, run = function(T) H.placeOnOpenRoad(T); math.randomseed(11) end },
      { from = 60, to = 1000, each = function(T, frame)
          if st.n >= 6000 then return end
          linesStress(T, frame, st)
          if st.n >= 6000 or frame % 60 == 0 then
            local s = sight().stats()
            T.log("lines: %d (%d blocked), %d probes, %.0f ms, worst line %.2f ms", st.n, st.hits, s.probes, s.probeTime, s.maxProbeTime)
          end
          if st.n >= 6000 then T.log("RESULT lines: %d sight lines city-wide, no crash so far", st.n); T.quit() end
        end },
      { at = 1100, done = true },
    }
  end
  return {
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 100, run = function(T)
        T.log("on foot: %s", tostring(api().isOnFoot()))
        local p = api().getPosition()
        fan("open road", p)
        offroadStart()
      end },
    { from = 101, to = 2000, each = function(T, frame)
        if not probe or probe.done then return end
        if offroadTick() then
          probe.done = frame
          T.log("offroad: %d points, %d off the road network, %.1f s", probe.n, probe.kept, os.clock() - probe.t0)
          clusters = offroadClusters()
          for i = 1, math.min(12, #clusters) do
            local c = clusters[i]
            T.log("OFFROAD #%d: %d points (~%d m2), centre (%.0f, %.0f), deepest (%.0f, %.1f, %.0f) %.0f m from a lane",
                  i, c.n, c.n * STEP * STEP, c.cx, c.cz, c.deep.x, c.deep.y, c.deep.z, c.deep.rd)
          end
          if mode == "scan" or mode == "scan20" then T.log("RESULT scan done (ground probes %d m)", groundStep); T.quit() end
          if mode == "passages" then
            -- every kept point of the 12 biggest places (up to 600), inside out
            probe.pass, probe.cands = {}, {}
            for i = 1, math.min(12, #clusters) do
              for _, q in ipairs(clusters[i].pts) do probe.pass[#probe.pass + 1] = { c = i, p = q } end
            end
            while #probe.pass > 600 do table.remove(probe.pass, math.random(#probe.pass)) end
            quietRoutes = true
            T.log("passages: %d points to try", #probe.pass)
          end
          if mode == "barriers" then
            -- every kept point of the 12 biggest places, from the inside out
            probe.todo, probe.found = {}, 0
            for i = 1, math.min(12, #clusters) do
              for _, q in ipairs(clusters[i].pts) do probe.todo[#probe.todo + 1] = { c = i, p = q } end
            end
            quietRoutes = true
            T.log("barriers: %d points to try", #probe.todo)
          end
        end
      end },
    { from = 102, to = 20000, each = function(T, frame)
        if mode ~= "barriers" or not probe or not probe.todo then return end
        local t0 = os.clock()
        while #probe.todo > 0 and os.clock() - t0 < 0.05 do
          local it = table.remove(probe.todo)
          probe.n = (probe.n or 0) + 1
          if probe.n <= 3 then T.log("barriers: trying #%d at %s", it.c, T.vecStr(it.p)); R.trace = true else R.trace = false end
          local hs = R.findRouteOut(v(it.p.x, it.p.y, it.p.z))
          if hs and hs.barrier then
            probe.found = probe.found + 1
            probe.per = probe.per or {}
            probe.per[it.c] = (probe.per[it.c] or 0) + 1
            if probe.per[it.c] <= 4 then T.log("BARRIER place #%d from %s: %d m route from %s, %s %d m in", it.c, T.vecStr(hs.route[#hs.route]),
                  (#hs.route - 1) * 5, T.vecStr(hs.route[1]), hs.barrierWhy, hs.barrier) end
          end
        end
        if #probe.todo == 0 then
          T.log("RESULT barriers: %d routes with a car barrier", probe.found)
          probe.todo = nil
          T.quit()
        end
      end },
    { from = 102, to = 20000, each = function(T, frame)
        if mode ~= "passages" or not probe or not probe.pass then return end
        local t0 = os.clock()
        while #probe.pass > 0 and os.clock() - t0 < 0.05 do
          local it = table.remove(probe.pass)
          local all = {}
          R.findRouteOut(v(it.p.x, it.p.y, it.p.z), all)
          for _, hs in ipairs(all) do
            local sc = R.passageScore(hs)
            if sc then sc.c = it.c; probe.cands[#probe.cands + 1] = sc end
          end
        end
        if #probe.pass == 0 then
          table.sort(probe.cands, function(a, b)
            if a.hides ~= b.hides then return a.hides > b.hides end
            return a.len > b.len
          end)
          local seenStart = {}
          local n = 0
          for _, c in ipairs(probe.cands) do
            -- one per start spot (10 m cells)
            local k = math.floor(c.s.x / 10) .. ":" .. math.floor(c.s.z / 10)
            if not seenStart[k] and n < 15 then
              seenStart[k] = true
              n = n + 1
              T.log("PASSAGE #%d (place #%d): from %s to %s, %d m, end %.0f m from a lane; seen from %d road points, %d of them can't see %d m in",
                    n, c.c, T.vecStr(c.s), T.vecStr(c.e), c.len, c.deep, c.sees, c.hides, PASS_IN)
            end
          end
          local w = probe.why or {}
          T.log("RESULT passages: %d candidates (routes rejected: %s short, %s step, %s narrow, %s not seen from the road, %s seen 15 m in)", #probe.cands,
                tostring(w.short), tostring(w.step), tostring(w.narrow), tostring(w.unseen), tostring(w.inview))
          probe.pass = nil
          T.quit()
        end
      end },
    { from = 102, to = 2600, each = function(T, frame)
        if mode == "barriers" or mode == "passages" then return end
        if not probe or not probe.done or not clusters then return end
        local k = frame - probe.done
        -- overhead shots of the four biggest, with a sight fan from each
        local i = k // 120 + 1
        if i <= math.min(4, #clusters) then
          local c = clusters[i].deep
          local p = v(c.x, c.y, c.z)
          if k % 120 == 1 then
            if mode ~= "nocam" then api().setCameraOverride(true) end
            if mode ~= "noplace" then api().placePed(p) end
            if mode ~= "nofan" then fan("offroad #" .. i, p) end
          end
          if mode ~= "nocam" then H.aimFreecam(p + v(0.1, 90, 60), p) end
          if k % 120 == 90 then T.log("SHOT offroad_%d", i) end
        elseif i == math.min(4, #clusters) + 1 and k % 120 == 1 then
          if city() == "sf" then stress(T) end
          T.quit()
        end
      end },
    { at = 20100, done = true },
  }
end

-------------------------------------------------------------------------------
-- foot_hide: a way off the road on foot. From pavement points near the
-- city's anchor (a park found by sight_probe), straight lines in 16
-- directions, walked in 5 m steps: open ground at about the same height
-- (no step over 1.5 m), nothing at waist height in the way, ending at least
-- 45 m out and 35 m from every traffic lane.
-------------------------------------------------------------------------------
local HIDE = {
  -- inside points from `sight_probe to=barriers`: open ground 25 m+ from
  -- any lane, reached from a road by a straight walk with a gap narrower
  -- than a car near its start.
  -- sf place #11, from the north: 50 m from (-517, 949) up onto a raised
  -- lot (stairs/a 0.9 m step 21 m in). The one sf spot where the chasing
  -- cop got held up (40 m off the road, ~60 m short). Tried and failed
  -- (alternatives below): the "narrower than a car" gaps were building
  -- walls the ped stopped at too, and cops drove onto the lots and down
  -- the place #12 stairs.
  sf = { x = -526.85, y = 23.98, z = 900.02 },
  -- london place #1 (the south-west park): 105 m from (-379, -812), narrow 5 m in
  london = { x = -418.72, y = 5.0, z = -908.99 },
}
-- other candidates from the same list, run with `foot_hide to=altN`
local HIDE_ALT = {
  sf = {
    { x = -526.85, y = 23.88, z = 860.02 },   -- #11, 45 m from (-552, 823): ped stuck, cop drove in
    { x = -1206.85, y = 51.32, z = 480.02 },  -- #10, 45 m from (-1163, 489): ped stuck at a wall
    { x = -1206.85, y = 51.08, z = 500.02 },  -- #10, 45 m from (-1163, 509): busted at the wall
    { x = -546.85, y = 23.84, z = 860.02 },   -- #11, 30 m from (-564, 835): ped stuck at a wall
    { x = -606.85, y = 24.29, z = 660.02 },   -- #12, 30 m from (-613, 631): the cop followed
  },
  london = {},
}

-- foot_seen_lost: passages from `sight_probe to=passages` (a road spot in
-- view of the road around it, a straight walk in that's hidden from there
-- 15 m in, ending deep off the road). s: the road end, e: the far end.
local SEEN_LOST = {
  -- sf place #11 from the east: 90 m, seen from 20 road points 35-75 m off,
  -- 17 of which don't see 15 m in; the end 40 m from a lane. (Place #10's
  -- 60 m walk along a building held the ped up at its corner.)
  sf = { s = { x = -358.58, y = 23.46, z = 897.58 }, e = { x = -446.85, y = 18.07, z = 880.02 } },
  -- london place #7 from the north: 95 m, seen from 12 road points, 6 of
  -- which don't see 25 m in (none in London hides 15 m in from 70 %).
  -- Tried first: place #2 (a 0.8 m step, a roof) and place #9 (709.93,
  -- 424.66) -> (641.28, 411.01), where a cop parked by the entrance saw
  -- you from 17 m at once and followed you in: busted 3 of 3)
  london = { s = { x = 421.28, y = -0.15, z = 586.01 }, e = { x = 421.28, y = 0.00, z = 491.01 } },
}

-- ground near height y at x, z (probes of 4 m)
local function groundAround(x, z, y)
  local hit = PHYS:Collide(v(x, y + 4, z), v(x, y - 1, z))
  if not hit then hit = PHYS:Collide(v(x, y - 1, z), v(x, y - 6, z)) end
  if hit and hit.Normal.y > 0.8 then return hit.Point.y end
  return nil
end

local diag = { logged = 0, noground = 0, step = 0, wall = 0, far = 0, maxRoad = 0, tries = 0 }
local focus = nil -- anchor: log why routes toward it stop
local function why(r, q, reason)
  if not focus or diag.logged >= 40 then return end
  local to = v(focus.x - r.x, 0, focus.z - r.z)
  if flat(r, focus) > 150 then return end
  local d = v(q.x - r.x, 0, q.z - r.z)
  local c = (d.x * to.x + d.z * to.z) / math.max(1e-3, flat(d, v(0, 0, 0)) * flat(to, v(0, 0, 0)))
  if c < 0.9 then return end
  diag.logged = diag.logged + 1
  T.log("route from %s stops at %s: %s (road %.0f m)", T.vecStr(r), T.vecStr(q), reason, sight().roadDistance(q))
end
local function tryRoute(r, ang)
  local dir = v(math.sin(ang), 0, math.cos(ang))
  diag.tries = diag.tries + 1
  -- the AI map's height isn't the ground's
  local gy = groundNear(r.x, r.z, r.y)
  if not gy then diag.noground = diag.noground + 1; return nil end
  r = v(r.x, gy, r.z)
  local pts, prev, deep = { r }, r, nil
  for s = 1, 22 do
    local q = r + dir * (s * 5)
    local y = groundAround(q.x, q.z, prev.y)
    if not y then diag.noground = diag.noground + 1; why(r, q, "no ground"); break end
    if math.abs(y - prev.y) > 1.5 then diag.step = diag.step + 1; why(r, q, string.format("step %.1f m", y - prev.y)); break end
    q = v(q.x, y, q.z)
    if not sight().lineClear(v(prev.x, prev.y + 0.9, prev.z), v(q.x, q.y + 0.9, q.z)) then diag.wall = diag.wall + 1; why(r, q, "wall"); break end
    pts[#pts + 1] = q
    prev = q
    local rd = sight().roadDistance(q)
    if rd > diag.maxRoad then diag.maxRoad = rd end
    if s >= 9 and rd >= 35 then deep = #pts end
    if s == 22 then diag.far = diag.far + 1 end
  end
  if not deep then return nil end
  local route = {}
  for i = 1, deep do route[i] = pts[i] end
  return route
end

-- The outer-lane vertex nearest the route's start (where the car goes),
-- with the road's direction there.
local function nearestLane(route)
  local r = route[1]
  local hs, bd = nil, math.huge
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      local lanes = n >= 2 and path:GetLaneCount(side) or 0
      if lanes > 0 then
        for s = 0, n - 1 do
          local lane = path:GetLaneVertex(s, lanes - 1, side)
          local d = flat(lane, r)
          if d < bd then
            local s2 = s < n - 1 and s + 1 or s - 1
            local along = path:GetLaneVertex(s2, lanes - 1, side) - lane
            bd = d
            hs = { route = route, path = i, side = side, section = s, lane = lane,
                   fwd = (s2 > s) and along or along * -1.0 }
          end
        end
      end
    end
  end
  return hs
end

-- Where along a route (from the road) a car couldn't follow, within the
-- first 40 m: a step up (over 0.5 m between ground samples 1 m apart) or a
-- gap narrower than a car (lines 1.2 m to both sides of the walking line,
-- 0.6 m up, are blocked). Returns metres from the start and why, or nil.
local function routeBarrier(route)
  for i = 2, math.min(#route, 9) do
    local a, b = route[i - 1], route[i]
    local y = a.y
    for t = 1, 5 do
      local k = t / 5
      local g = groundAround(a.x + (b.x - a.x) * k, a.z + (b.z - a.z) * k, y)
      if g and g - y > 0.5 then return (i - 2) * 5 + t, string.format("step up %.2f m", g - y) end
      if g then y = g end
    end
    -- both sides: one blocked line is a lamp post or the stairs' edge (a
    -- cop drove down the stairs beside a lawn in sf after one like that)
    local d = v(b.x - a.x, 0, b.z - a.z)
    local l = math.sqrt(d.x * d.x + d.z * d.z)
    local off = v(-d.z / l * 1.2, 0, d.x / l * 1.2)
    local blocked = 0
    for _, sgn in ipairs({ 1, -1 }) do
      local o = off * sgn
      if not sight().lineClear(v(a.x + o.x, a.y + 0.6, a.z + o.z), v(b.x + o.x, b.y + 0.6, b.z + o.z)) then
        blocked = blocked + 1
      end
    end
    if blocked == 2 then return (i - 2) * 5, "narrower than a car" end
  end
  return nil
end

-- better: a car barrier first, then shorter
local function better(r, best)
  if best == nil then return true end
  if (r.barrier ~= nil) ~= (best.barrier ~= nil) then return r.barrier ~= nil end
  return #r.route < #best.route
end

-- The other way round: from the anchor (inside the park) out in 32
-- directions until the line reaches the road (under 7 m from a lane).
-- Returns the route from the road into the park, and the lane to stage at.
local function findRouteOut(anchor, all)
  local gy = groundNear(anchor.x, anchor.z, anchor.y)
  if not gy then T.log("route out: no ground at the anchor"); return nil end
  local p0 = v(anchor.x, gy, anchor.z)
  local best
  for k = 0, 31 do
    local ang = k * math.pi / 16
    local dir = v(math.sin(ang), 0, math.cos(ang))
    local pts, prev, why2 = { p0 }, p0, "too far"
    for s = 1, 40 do
      local q = p0 + dir * (s * 5)
      if R.trace then T.log("  out k %d s %d q %s prev.y %.2f", k, s, T.vecStr(q), prev.y) end
      local y = groundAround(q.x, q.z, prev.y)
      if not y then why2 = "no ground"; break end
      if math.abs(y - prev.y) > 1.5 then why2 = string.format("step %.1f", y - prev.y); break end
      q = v(q.x, y, q.z)
      if not sight().lineClear(v(prev.x, prev.y + 0.9, prev.z), v(q.x, q.y + 0.9, q.z)) then why2 = "wall"; break end
      pts[#pts + 1] = q
      prev = q
      if sight().roadDistance(q) < 7 then why2 = nil; break end
    end
    if not quietRoutes then T.log("route out %2d (%3.0f deg): %s after %d m (road %.0f m)", k, math.deg(ang), why2 or "ROAD", (#pts - 1) * 5, sight().roadDistance(prev)) end
    if not why2 then
      local route = {}
      for i = #pts, 1, -1 do route[#route + 1] = pts[i] end
      local c = { route = route }
      if all then all[#all + 1] = c end
      if R.trace then T.log("  out k %d: barrier check of %d points", k, #route) end
      c.barrier, c.barrierWhy = routeBarrier(route)
      if better(c, best) then best = c end
    end
  end
  if not best then return nil end
  local hs = nearestLane(best.route)
  hs.barrier, hs.barrierWhy = best.barrier, best.barrierWhy
  return hs
end

R.findRouteOut = findRouteOut

-- A passage into an off-road place, for foot_seen_lost: the route's road
-- end S should be in view of the road around it (road points 35-75 m off
-- with a clear line to S), and 15 m in it should be hidden from most of
-- those (round a building corner); the far end deep off the road. (London:
-- 25 m in, from half of them: no 15 m candidate there.)
function R.passageScore(hs)
  if city() == "london" then PASS_IN, PASS_HIDDEN = 25, 0.5 end
  local route = hs.route
  local n = #route
  local len = (n - 1) * 5
  local S, E = route[1], route[n]
  local deep = sight().roadDistance(E)
  probe.why = probe.why or { short = 0, unseen = 0, inview = 0 }
  if len < 40 or deep < 25 then probe.why.short = probe.why.short + 1; return nil end
  -- room for the ped: the walk is clear 1.2 m to both sides too (a line
  -- clear in the middle along a wall held the ped up at the corner)
  -- and no step a ped can't walk up (ground every 1 m within 0.4 m)
  local y = route[1].y
  for i = 2, n do
    local a, b = route[i - 1], route[i]
    for t = 1, 5 do
      local g = groundAround(a.x + (b.x - a.x) * t / 5, a.z + (b.z - a.z) * t / 5, y)
      if not g or math.abs(g - y) > 0.4 then probe.why.step = (probe.why.step or 0) + 1; return nil end
      y = g
    end
  end
  for i = 2, n do
    local a, b = route[i - 1], route[i]
    local dx, dz = b.x - a.x, b.z - a.z
    local l = math.sqrt(dx * dx + dz * dz)
    for _, sg in ipairs({ 1.2, -1.2 }) do
      local ox, oz = -dz / l * sg, dx / l * sg
      if not sight().lineClear(v(a.x + ox, a.y + 0.9, a.z + oz), v(b.x + ox, b.y + 0.9, b.z + oz)) then
        probe.why.narrow = (probe.why.narrow or 0) + 1
        return nil
      end
    end
  end
  local inner = route[math.min(n, PASS_IN // 5 + 1)]
  local sees, hides = 0, 0
  for k = 0, 23 do
    local a = k * math.pi / 12
    for _, r in ipairs({ 35, 55, 75 }) do
      local q = v(S.x + math.sin(a) * r, S.y, S.z + math.cos(a) * r)
      local P = sight().nearestRoad(q, 8)
      if P and flat(P, S) > 25 then
        local eye = v(P.x, P.y + 1.9, P.z)
        if sight().lineClear(eye, v(S.x, S.y + 1.4, S.z)) then
          sees = sees + 1
          if not sight().lineClear(eye, v(inner.x, inner.y + 1.4, inner.z)) then hides = hides + 1 end
        end
      end
    end
  end
  if sees < 3 then probe.why.unseen = probe.why.unseen + 1; return nil end
  if hides < sees * PASS_HIDDEN then probe.why.inview = probe.why.inview + 1; return nil end
  return { s = S, e = E, len = len, deep = deep, sees = sees, hides = hides }
end

local function findRoute(anchor)
  local best
  local t0 = os.clock()
  for i = 0, AIMAP.NumPaths - 1 do
    if best and best.barrier and os.clock() - t0 > 4 then break end
    if os.clock() - t0 > 8 then break end
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      if n >= 2 and path:GetSidewalkCount(side) > 0 and path:GetLaneCount(side) > 0 then
        for s = 0, n - 1 do
          local r = path:GetSidewalkVertex(s, 0, side)
          if flat(r, anchor) < 300 then
            for k = 0, 15 do
              local route = tryRoute(r, k * math.pi / 8)
              if route then
                local c = { route = route }
                c.barrier, c.barrierWhy = routeBarrier(route)
                if better(c, best) then
                  -- (the path's own lane can be far off: bad map data, 100 m gaps)
                  best = nearestLane(route)
                  best.barrier, best.barrierWhy = c.barrier, c.barrierWhy
                end
              end
            end
          end
        end
      end
    end
  end
  return best
end

-- the car on the outer lane beside the route's start, along the road.
-- far: instead, at least this many metres along the road from the route's
-- start (away from it), so it isn't in the cops' way at the start (a cop
-- held up behind your parked car can't see round it: foot_seen_lost)
local function stageCar(T, hs, far)
  local p, f = hs.lane, hs.fwd
  if far then
    local path = AIMAP:Path(hs.path)
    local n, lanes = path.NumVerts, path:GetLaneCount(hs.side)
    local nxt = hs.route[math.min(3, #hs.route)]
    local best
    for _, step in ipairs({ 1, -1 }) do
      local s = hs.section
      local q = path:GetLaneVertex(s, lanes - 1, hs.side)
      while s + step >= 0 and s + step < n and flat(q, hs.route[1]) < far do
        s = s + step
        q = path:GetLaneVertex(s, lanes - 1, hs.side)
      end
      local prev = path:GetLaneVertex(s - step >= 0 and s - step < n and s - step or s, lanes - 1, hs.side)
      local c = { p = q, f = q - prev, d = flat(q, hs.route[1]), away = flat(q, nxt) }
      if c.d >= far and (not best or c.away > best.away) then best = c end
    end
    if best then
      p, f = best.p, best.f
      if f.x * f.x + f.z * f.z < 0.01 then f = hs.fwd end
      T.log("car staged far: %.0f m along the road from the route's start", best.d)
    else
      T.log("car staged near: the road doesn't run %d m from the route's start", far)
      far = nil
    end
  end
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  f = v(f.x / l, 0, f.z / l)
  -- 10 m along the road, away from where the route goes (not in its way)
  local nxt = hs.route[math.min(3, #hs.route)]
  local a, b = p + f * 10, p - f * 10
  if not far then p = flat(a, nxt) > flat(b, nxt) and a or b end
  -- the ground near the route's start (not an overpass above it)
  local y = (groundAround(p.x, p.z, far and p.y or hs.route[1].y) or (far and p.y) or hs.route[1].y) + 0.6
  local back = f * -1.0
  local side = v(back.z, 0, -back.x) -- up x back
  Player.Car:GetICS():SetMatrix(Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, p.x, y, p.z))
  T.log("car staged at %s, facing (%.2f, %.2f)", T.vecStr(v(p.x, y, p.z)), f.x, f.z)
  return v(p.x, y, p.z)
end

local function nearestCop(here)
  local best, bi
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      if not best or d < best then best, bi = d, i end
    end
  end
  return best, bi
end

-- copsight's view of cop i: what it's after, re-route, last sight check
local function copDetail(i, p)
  local ci = sight().copInfo and sight().copInfo(i)
  if not ci then return "" end
  local s = string.format(" -> %s", tostring(ci.key))
  if ci.detour then
    s = s .. string.format(" via %s (%.0f, %.0f) %.0fm%s", ci.kind, ci.detour.x, ci.detour.z, flat(p, ci.detour), ci.reached and " reached" or "")
  end
  if ci.noProgress >= 1 then s = s .. string.format(" noprog %.0fs/slow %.0fs", ci.noProgress, ci.stuckFor) end
  if ci.tries > 0 then s = s .. string.format(" tries %d%s", ci.tries, ci.gaveUp and " gave up" or "") end
  if ci.d then
    local hit = ""
    if ci.hit and ci.eyeY then hit = string.format("(dy %.1f ny %.2f)", ci.hit.y - ci.eyeY, ci.hit.ny) end
    s = s .. (ci.sees and " SEES" or (ci.hitAt and string.format(" blocked@%.0fm%s", ci.hitAt, hit) or " out of range"))
  end
  return s
end

-- re-route counters for RESULT lines
local function rerouteStats()
  local st = sight().stats()
  local n = 0
  for _ in pairs(st.stuckCops or {}) do n = n + 1 end
  return string.format("stuck %d (%d cops), re-routed %d, reached road point %d, gave up %d; lost sight: blocked %d, out of range %d",
                       st.stuck or 0, n, st.reroutes or 0, st.reached or 0, st.gaveUp or 0, st.lostBlocked or 0, st.lostRange or 0)
end

local function copsLine(T, label)
  local here = api().getPosition()
  local parts = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      local ok, tgt = pcall(function() return cop.HasChaseTarget end)
      parts[#parts + 1] = string.format("#%d %.0fm (road %.0fm) %.1fm/s st%s%s%s", i, p:Dist(here), sight().roadDistance(p),
                                        T.carSpeed(cop.Car), tostring(cop.State), (ok and tgt) and " tgt" or "", copDetail(i, p))
    end
  end
  local st = sight().state()
  T.log("HIDE %s wanted %d, me %s (road %.0f m), sight: %s, lkp %s | %s", label, api().getWanted(), T.vecStr(here),
        sight().roadDistance(here), sight().status(), st.lkp and string.format("(%.0f, %.0f) %.0f m off", st.lkp.x, st.lkp.z, flat(st.lkp, here)) or "-",
        #parts > 0 and table.concat(parts, " | ") or "none chasing")
end

-- seenFirst (foot_seen_lost): stand at the route's start until a cop
-- within 70 m has actually seen you, then run (to=stand: the control, stay
-- standing there in view).
local function footHide(seenFirst)
  local mode = os.getenv("MODTOWN_TEST_TO") or "hide"
  local stand = false
  if seenFirst then
    stand = mode:match("^stand") ~= nil
    mode = mode:gsub("^stand", ""):gsub("^lose", "")
    if mode == "" then mode = "hide" end
  end
  -- `_norr`: re-routing off (before/after comparisons)
  -- `_far`: the car staged 60 m+ along the road (not in the cops' way)
  local far = mode:match("_far$") ~= nil
  if far then mode = mode:gsub("_far$", ""); if mode == "" then mode = "hide" end end
  local norr = mode:match("_norr$") ~= nil
  if norr then mode = mode:gsub("_norr$", ""); if mode == "" then mode = "hide" end end
  local alt = tonumber(mode:match("^alt(%d+)$") or "")
  if alt then mode = "hide" end
  local hs, h = nil, {}
  return {
    { at = 30, run = function(T)
        if mode == "off" then H.modCfg.copSight = false; T.log("copsight OFF (control: the old rule)") end
        if norr then H.modCfg.sightReroute = false end
        T.log("mode %s%s, re-routing %s", mode, seenFirst and (stand and ", seen first, then stand (control)" or ", seen first, then run") or "",
              H.modCfg.sightReroute and "on" or "OFF")
        local a = HIDE[city()]
        if alt then a = (HIDE_ALT[city()] or {})[alt]; T.log("alternative hiding place %d", alt) end
        if not a then T.log("RESULT FAIL no hiding place for city %s", city()); T.quit(); return end
        local t0 = os.clock()
        focus = v(a.x, 0, a.z)
        -- from the city's inside point out to the road (the place was picked
        -- for it); the search from the pavements is a fallback
        local pass = seenFirst and SEEN_LOST[city()]
        if pass then
          -- a straight walk from s to e, points every 5 m on the ground
          local route, prev = {}, pass.s
          local L = flat(pass.s, pass.e)
          local k = math.max(1, math.floor(L / 5 + 0.5))
          for i = 0, k do
            local f = i / k
            local x, z = pass.s.x + (pass.e.x - pass.s.x) * f, pass.s.z + (pass.e.z - pass.s.z) * f
            local y = groundAround(x, z, prev.y) or prev.y
            route[#route + 1] = v(x, y, z)
            prev = route[#route]
          end
          hs = nearestLane(route)
          T.log("passage: from %s to %s, %.0f m", T.vecStr(route[1]), T.vecStr(route[#route]), L)
        else
          hs = findRouteOut(v(a.x, a.y, a.z)) or findRoute(focus)
        end
        T.log("route search: %d tries, stopped by: no ground %d, step %d, wall %d; %d ran 110 m; deepest %.0f m from a lane",
              diag.tries, diag.noground, diag.step, diag.wall, diag.far, diag.maxRoad)
        if not hs then T.log("RESULT FAIL no route off the road near (%.0f, %.0f)", a.x, a.z); T.quit(); return end
        local r, e = hs.route[1], hs.route[#hs.route]
        T.log("route: path %d side %d section %d, from %s to %s, %.0f m, %d points, %.0f m from a lane at the end (%.1f s to find); car barrier: %s",
              hs.path, hs.side, hs.section, T.vecStr(r), T.vecStr(e), flat(r, e), #hs.route, sight().roadDistance(e), os.clock() - t0,
              hs.barrier and string.format("%s %d m in", hs.barrierWhy, hs.barrier) or "NONE (cars can follow)")
        local carAt = stageCar(T, hs, (seenFirst or far) and 60 or nil)
        if mode == "road" then
          -- the control: the same start, then straight along the pavement
          -- (points every 5 m, parallel to the road), away from the staged
          -- car, in plain view. Held up (a lamp post, a railing, a ped), it
          -- stands there. (Into the road itself: a railing kept the ped off
          -- it in London.)
          local rd = sight().roadDistance
          local base = r
          -- along the road: across the distance-to-a-lane slope here
          local gx = rd(r + v(1, 0, 0)) - rd(r - v(1, 0, 0))
          local gz = rd(r + v(0, 0, 1)) - rd(r - v(0, 0, 1))
          local f = v(-gz, 0, gx)
          local l = math.sqrt(f.x * f.x + f.z * f.z)
          if l < 0.01 then f = hs.fwd; l = math.sqrt(f.x * f.x + f.z * f.z) end
          f = v(f.x / l, 0, f.z / l)
          if flat(base + f * 10, carAt) < flat(base - f * 10, carAt) then f = f * -1 end
          T.log("control: from %s (%.1f m from a lane), heading (%.2f, %.2f)", T.vecStr(base), rd(base), f.x, f.z)
          local route = { r }
          for k = 0, 24 do
            local q = base + f * (5 * k)
            route[#route + 1] = v(q.x, groundAround(q.x, q.z, r.y) or r.y, q.z)
          end
          hs.route = route
          T.log("control: running along the pavement instead, %d points to %s", #hs.route, T.vecStr(hs.route[#hs.route]))
        end
      end },
    { at = 70, run = function(T) T.log("KEYS tap E") end },
    { at = 120, run = function(T)
        T.log("on foot after E: %s", tostring(api().isOnFoot()))
        -- a few metres, to the route's start (the car can be in the way)
        api().placePed(hs.route[1])
        H.modCfg.copCooldown = 4.0
        api().raiseWanted("test crime")
        h.t0, h.wp = os.clock(), 1
        h.p0, h.ms0 = sight().stats().probes, sight().stats().probeTime
        T.log("SHOT wanted")
      end },
    { from = 121, to = 20000, each = function(T, frame)
        if not h.t0 or h.done then return end
        local here = api().getPosition()
        local t = os.clock() - h.t0
        local d, ci = nearestCop(here)
        if frame % 60 == 0 then copsLine(T, string.format("%5.1fs", t)) end
        -- 1. wait until a cop has seen us and is close: then run
        if not h.runAt then
          if api().getWanted() == 0 then
            T.log("RESULT FAIL wanted level gone before a cop came (%s)", tostring(api().respawnPending() or "lost"))
            h.done, h.quitAt = true, frame + 30
            return
          end
          local st = sight().state()
          local seen = (mode == "off") or st.seen
          if seenFirst then
            -- only once a cop on our level (not one on an overpass) has
            -- seen us for 0.5 s from within 70 m
            local by = sight().stats().seenBy
            local bd, dy = nil, nil
            if st.seen and by and AIMAP:Police(by) then
              local cp = AIMAP:Police(by).Car.Instance:GetMatrix():GetRow(3)
              bd, dy = cp:Dist(here), cp.y - here.y
            end
            if bd and bd < 70 and math.abs(dy) < 4 then h.seenSince = h.seenSince or os.clock() else h.seenSince = nil end
            if h.seenSince and os.clock() - h.seenSince >= 0.5 then
              h.runAt, h.runFrom, h.sightingsAtRun = os.clock(), here, sight().stats().sightings
              T.log("SEEN by cop #%d %.0f m off (%.1f m above us) for 0.5 s (%s), %.1f s after the wanted level; sightings %d: %s", by, bd, dy, sight().status(), t,
                    h.sightingsAtRun, stand and "stand here (control)" or "run (UP + SPACE)")
              copsLine(T, "spotted")
              h.camAt = frame
              api().setCameraOverride(true)
              h.spotShot = frame + 12
              if stand then
                h.arrived = os.clock()
              else
                T.log("KEYS down SPACE")
                T.log("KEYS down UP")
              end
            elseif t > 75 then
              T.log("RESULT FAIL never seen from within 70 m in 75 s (sightings %d, nearest cop %s m)", sight().stats().sightings,
                    d and string.format("%.0f", d) or "-")
              T.log("RESULT re-route: %s", rerouteStats())
              T.log("SHOT never_seen")
              h.done, h.quitAt = true, frame + 60
            end
            return
          end
          -- run once a cop is close: seen within 90 m, or anyway within 70 m
          -- (or within 160 m after 30 s: a cop held up off the road)
          if d and ((seen and d < 90) or d < 70 or (t > 30 and d < 160)) then
            h.runAt, h.runFrom = os.clock(), here
            T.log("cop #%d %.0f m off and we're seen (%s): run (UP + SPACE)", ci, d, sight().status())
            T.log("SHOT spotted")
            T.log("KEYS down SPACE")
            T.log("KEYS down UP")
          elseif t > 60 then
            T.log("RESULT FAIL no cop came within 70 m in 60 s (wanted %d)", api().getWanted())
            h.done, h.quitAt = true, frame + 30
          end
          return
        end
        -- 2. run along the route, steering by heading (the keys run)
        if not h.arrived then
          local wp = hs.route[h.wp]
          if flat(here, wp) < 2.5 then
            h.wp = h.wp + 1
            if h.wp > #hs.route then
              h.arrived = os.clock()
              T.log("KEYS release")
              T.log("arrived %.1f s after starting to run, %.0f m from the start, %.0f m from a lane", h.arrived - h.runAt,
                    flat(here, h.runFrom), sight().roadDistance(here))
              copsLine(T, "arrived")
              h.shotAt = frame + 20
              return
            end
            wp = hs.route[h.wp]
          end
          api().setHeading(math.atan(wp.x - here.x, wp.z - here.z))
          -- stuck (a wall or kerb the route check missed): fail early
          h.prog = h.prog or { p = here, t = os.clock() }
          -- held up (a ledge): jump, like a player would, once a second
          h.jp = h.jp or { p = here, t = os.clock() }
          if flat(here, h.jp.p) > 0.6 then h.jp = { p = here, t = os.clock() }
          elseif os.clock() - h.jp.t > 0.5 then
            T.log("held up at %s: jump", T.vecStr(here))
            T.log("KEYS tap LSHIFT")
            h.jumps = (h.jumps or 0) + 1
            h.jp = { p = here, t = os.clock() + 0.5 }
          end
          if flat(here, h.prog.p) > 1.5 then h.prog = { p = here, t = os.clock() }
          elseif os.clock() - h.prog.t > 3 and mode == "road" then
            -- the control: held up on the pavement (a lamp post, a ped):
            -- stand there, in plain view by the road
            h.arrived = os.clock()
            T.log("KEYS release")
            T.log("control: held up at %s after %.0f m, %.0f m from a lane: standing here", T.vecStr(here),
                  flat(here, h.runFrom), sight().roadDistance(here))
            h.shotAt = frame + 20
            return
          elseif os.clock() - h.prog.t > 3 then
            T.log("KEYS release")
            T.log("RESULT FAIL stuck at %s, waypoint %d of %d", T.vecStr(here), h.wp, #hs.route)
            T.log("SHOT stuck")
            h.done, h.quitAt = true, frame + 60
            return
          end
          if os.clock() - h.runAt > 40 then
            T.log("KEYS release")
            T.log("RESULT FAIL stuck on the way: waypoint %d of %d, %.1f m off", h.wp, #hs.route, flat(here, wp))
            T.log("SHOT stuck")
            h.done, h.quitAt = true, frame + 60
          end
        end
        -- from 4 s into the run: from above, framing us and the nearest cop
        if not h.camAt and os.clock() - h.runAt > 4 then h.camAt = frame; api().setCameraOverride(true) end
        if h.camAt then
          local hereNow = api().getPosition()
          local cd, cn = nearestCop(hereNow)
          local mid = hereNow
          local span = 30
          if cn and cd < 120 then
            local cp = AIMAP:Police(cn).Car.Instance:GetMatrix():GetRow(3)
            mid = v((hereNow.x + cp.x) / 2, (hereNow.y + cp.y) / 2, (hereNow.z + cp.z) / 2)
            span = math.max(30, cd)
          end
          H.aimFreecam(mid + v(0.1, span * 0.9 + 15, span * 0.6 + 10), mid)
          if frame == h.camAt + 15 and not seenFirst then T.log("SHOT escaping") end
        end
        if h.spotShot and frame == h.spotShot then T.log("SHOT spotted") end
        if h.shotAt and frame == h.shotAt then T.log("SHOT hiding") end
        -- seen first: the moment they lose sight of us
        if seenFirst and not h.oos and not sight().state().seen then
          h.oos = os.clock()
          T.log("OUT OF SIGHT %.1f s after %s, %.0f m from where we were seen, %.0f m from a lane: %s", h.oos - h.runAt,
                stand and "being seen (standing)" or "starting to run", flat(here, h.runFrom), sight().roadDistance(here),
                tostring(sight().stats().lostWhy))
          copsLine(T, "out of sight")
          h.oosShot = frame + 6
        elseif seenFirst and h.oos and not h.oosAgain and sight().state().seen then
          h.oosAgain = true
          T.log("seen again %.1f s after losing sight (%s)", os.clock() - h.oos, sight().status())
        end
        if h.oosShot and frame == h.oosShot then T.log("SHOT out_of_sight") end
        if (h.arrived or h.oos) and not h.searchShot and sight().state().searched then
          h.searchShot = frame + 30
        end
        if h.searchShot and frame == h.searchShot then T.log("SHOT searching") end
        -- 3. the outcome
        local w, how = api().getWanted(), api().respawnPending()
        if w == 0 then
          h.done = true
          local st = sight().stats()
          local lost = how == nil
          local ok
          if mode == "road" or stand then ok = not lost elseif mode == "off" then ok = true else ok = lost end
          if seenFirst and not stand and (st.sightings < 1 or (h.sightingsAtRun or 0) < 1 or not h.oos) then
            ok = false
            T.log("RESULT FAIL lost them without having been seen first and then losing sight (sightings %d, out of sight %s)",
                  st.sightings, tostring(h.oos ~= nil))
          end
          T.log("RESULT %s%s %.1f s after the wanted level, %.1f s after starting to run%s; sightings %d, lost sight %d, searches %d, longest unseen %.1f s; %d sight probes, %.0f ms (worst line %.2f ms)",
                ok and "" or "FAIL ", lost and "LOST THEM" or string.upper(tostring(how)), t, os.clock() - h.runAt,
                h.arrived and string.format(", %.1f s after reaching the hiding place", os.clock() - h.arrived) or " (before reaching it)",
                st.sightings, st.lostSight, st.searches, st.maxUnseen, st.probes - h.p0, st.probeTime - h.ms0, st.maxProbeTime)
          T.log("RESULT re-route: %s", rerouteStats())
          if seenFirst then
            T.log("RESULT seen first: sightings %d (at the run %d), lost sight %d (blocked %d, out of range %d), first loss: %s",
                  st.sightings, h.sightingsAtRun or 0, st.lostSight, st.lostBlocked or 0, st.lostRange or 0, tostring(st.lostWhy))
          end
          T.log("SHOT %s", lost and "lost_them" or "busted")
          h.quitAt = frame + 90
        elseif t > (seenFirst and (h.runAt - h.t0) + 90 or 100) then
          h.done = true
          local ok = mode ~= "hide" or stand
          local st = sight().stats()
          T.log("RESULT %sSTILL WANTED after %.0f s (%s); sightings %d, lost sight %d, searches %d", ok and "" or "FAIL ", t, sight().status(),
                st.sightings, st.lostSight, st.searches)
          T.log("RESULT re-route: %s", rerouteStats())
          T.log("SHOT still_wanted")
          h.quitAt = frame + 90
        end
      end },
    { from = 122, to = 20100, each = function(T, frame)
        if h.quitAt and frame >= h.quitAt then T.quit() end
      end },
    { at = 20200, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.sight_probe = sightProbe()
  scenarios.foot_hide = footHide()
  scenarios.foot_seen_lost = footHide(true)
end

return F
