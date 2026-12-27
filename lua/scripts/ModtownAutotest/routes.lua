-- Modtown Madness 2 autotest: route guidance for the jobs (job-routes
-- branch: route.lua, roads.lua). Registered from main.lua.
--
--   route_probe
--       What the AI map says about one-way streets: lane counts per side
--       for every path (PATHS line), on which side of the path's vertex
--       order side 0's lanes lie (SIDES), every lane line in a grid (whose
--       vertices may run backwards against the centre line's), then traffic
--       cars matched to their nearest lane line by geometry (LANECAR: side,
--       heading against the vertex order) for 10 s where the car starts
--       and 4 s at each of 4 long one-way paths. RESULT lines: the rule
--       found ("side 0 runs against the vertex order", ...)
--       and how many traffic cars broke it.
--
--   job_route [to=off|detour|<garage name>]
--       Follows the route guidance to a car order's garage with the chase
--       autopilot (real UP / DOWN / LEFT / RIGHT): the other jobs off, the
--       city's garages cut to one 500-1300 m off by road (or the one named),
--       an order posted. At each junction the autopilot asks what the HUD's
--       guidance says there and takes the road that word means (FOLLOW
--       lines: "Left" = the exit nearest 90 degrees left, no word = the
--       straightest, ...), not the planned road itself. Every junction the
--       car drives through is measured (JUNCTION: its heading 40 m before
--       and 30 m after) against the turn the guidance had planned there.
--       Every new line 2 text is logged (LINE). RESULT lines: arrived (within
--       25 m of the garage, FAIL after 240 s), words (FAIL when at more than
--       one junction the word meant another road than the planned one), the
--       turns driven by heading (for reading), the instructions given,
--       reroutes, the guidance's cost. Shots jr_start, jr_turn_<n>
--       (a turn under 60 m away), jr_map (HUD map on: the yellow next-turn
--       triangle), jr_arrive.
--       to=detour: at the first announced turn the autopilot goes another
--       way: the guidance must reroute (RESULT FAIL if no reroute is
--       counted) and still get it there. to=off (jobRoutes false): the
--       control: line 2 must be the old "<garage> N m <direction>" for 10 s
--       and never a turn.
--
--   route_start [to=foot|still|<n>|w<s>]
--       The guidance at a job's start in a junction (polish-release): the
--       open-road start and n (6) junctions of 3+ roads, facing out along a
--       road and in from it; at each, w (6) s moving about with real keys
--       (on foot LEFT 0.6 s while walking on, UP; in the car a crawl and a stop;
--       to=still: none). Line 2's instruction changes are counted, and its
--       flip-backs (A, B, A within 4 s): RESULT FAIL if any spot flips back.

local X = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function jobs() return api().jobs end
local function city() return string.lower(tostring(MMSTATE.CityName)) end

-------------------------------------------------------------------------------
-- route_probe
-------------------------------------------------------------------------------
local P

-- the nearest centre-line section of `path` to p, and the vertex-order
-- tangent there
local function nearestSection(path, p)
  local n = path.NumVerts
  local best, bk
  for k = 0, n - 1 do
    local c = path:GetCenterVertex(k)
    local d = flat(c, p)
    if not best or d < best then best, bk = d, k end
  end
  local k0 = math.min(bk, n - 2)
  local a, b = path:GetCenterVertex(k0), path:GetCenterVertex(k0 + 1)
  local tx, tz = b.x - a.x, b.z - a.z
  local l = math.sqrt(tx * tx + tz * tz)
  if l < 1e-6 then return bk, nil end
  return bk, v(tx / l, 0, tz / l)
end

local function pathStats()
  local counts = { two = 0, one0 = 0, one1 = 0, none = 0 }
  local sides = { two = { left = 0, right = 0 }, one0 = { left = 0, right = 0, centre = 0 }, one1 = { left = 0, right = 0, centre = 0 } }
  local onePaths = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    if n >= 2 then
      local l0, l1 = path:GetLaneCount(0), path:GetLaneCount(1)
      local kind = (l0 > 0 and l1 > 0) and "two" or (l0 > 0 and "one0") or (l1 > 0 and "one1") or "none"
      counts[kind] = counts[kind] + 1
      if kind ~= "none" then
        local mid = math.floor((n - 1) / 2)
        local _, t = nearestSection(path, path:GetCenterVertex(mid))
        local side = kind == "one1" and 1 or 0
        local lane = path:GetLaneVertex(mid, 0, side)
        local c = path:GetCenterVertex(mid)
        -- + : right of the vertex order (x right of t = (-t.z, t.x) in MM2's
        -- frame, as chase.lua's polyProject)
        local lat = t and ((lane.x - c.x) * -t.z + (lane.z - c.z) * t.x) or 0
        local sd = path:GetSideDirection(mid)
        local sdl = t and (sd.x * -t.z + sd.z * t.x) or 0
        local word = math.abs(lat) < 0.5 and "centre" or (lat > 0 and "right" or "left")
        if kind == "two" and word == "centre" then word = "right" end
        sides[kind][word] = (sides[kind][word] or 0) + 1
        if kind ~= "two" then onePaths[#onePaths + 1] = i end
        if P.logged < 40 or kind ~= "two" then
          P.logged = P.logged + 1
          T.log("SIDES path %d %s lanes %d/%d sidewalks %d/%d width %.1f: side %d lane 0 is %.1f m %s of the vertex order (SideDirection %.2f across it)",
                i, kind, l0, l1, path:GetSidewalkCount(0), path:GetSidewalkCount(1), path.Width, side, math.abs(lat), word, sdl)
        end
      end
    end
  end
  T.log("PATHS %s: %d two-way, %d with lanes on side 0 only, %d on side 1 only, %d with none", city(), counts.two, counts.one0,
        counts.one1, counts.none)
  for k, s in pairs(sides) do
    T.log("PATHS %s: lane 0 of side %s lies: left %d, right %d, centre %d", k, k == "one1" and "1" or "0", s.left, s.right, s.centre or 0)
  end
  P.onePaths = onePaths
end

-- every lane line of the AI map in 30 m cells (the traffic cars' own
-- CurrentRoadId crashed the game at once: Guru Meditation reading car 0's
-- at frame 60, sf and London; so the car's lane is found by geometry)
local CELL = 30
local function laneGrid()
  local g, n, skipped = {}, 0, 0
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local nv = path and path.NumVerts or 0
    local l0, l1 = path:GetLaneCount(0), path:GetLaneCount(1)
    local kind = (l0 > 0 and l1 > 0) and "two" or "one"
    for side = 0, 1 do
      local cnt = path:GetLaneCount(side)
      -- (some paths' lane vertices are garbage, km off: skipped; a side's
      -- lane vertices may run the other way from the centre line's: rev)
      local okSide, rev = cnt > 0 and nv >= 2, false
      if okSide then
        local fwdOk, revOk = true, true
        for k = 0, nv - 1, math.max(1, math.floor(nv / 4)) do
          local q = path:GetLaneVertex(k, 0, side)
          if flat(path:GetCenterVertex(k), q) > path.Width / 2 + 5 then fwdOk = false end
          if flat(path:GetCenterVertex(nv - 1 - k), q) > path.Width / 2 + 5 then revOk = false end
        end
        okSide, rev = fwdOk or revOk, (not fwdOk) and revOk
        P.revCount[side .. (rev and "rev" or "fwd")] = (P.revCount[side .. (rev and "rev" or "fwd")] or 0) + (okSide and 1 or 0)
      end
      if cnt > 0 and not okSide then skipped = skipped + 1 end
      if okSide then
        for lane = 0, cnt - 1 do
          for k = 0, nv - 2 do
            local a, b = path:GetLaneVertex(k, lane, side), path:GetLaneVertex(k + 1, lane, side)
            local seg = { path = i, side = side, lane = lane, kind = kind, rev = rev, a = v(a.x, a.y, a.z), b = v(b.x, b.y, b.z) }
            n = n + 1
            for cx = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL) do
              for cz = math.floor(math.min(a.z, b.z) / CELL), math.floor(math.max(a.z, b.z) / CELL) do
                local key = cx * 100000 + cz
                g[key] = g[key] or {}
                table.insert(g[key], seg)
              end
            end
          end
        end
      end
    end
  end
  T.log("lane grid: %d lane segments, %d path sides skipped (lane vertices off the road); lane vertex order against the centre line's: side 0 same %d / reversed %d, side 1 same %d / reversed %d",
        n, skipped, P.revCount["0fwd"] or 0, P.revCount["0rev"] or 0, P.revCount["1fwd"] or 0, P.revCount["1rev"] or 0)
  return g
end

local function nearestLane(p)
  local best, bs, bu
  local cx, cz = math.floor(p.x / CELL), math.floor(p.z / CELL)
  for dx = -1, 1 do
    for dz = -1, 1 do
      for _, seg in ipairs(P.grid[(cx + dx) * 100000 + cz + dz] or {}) do
        if math.abs(seg.a.y - p.y) < 4 then
          local ux, uz = seg.b.x - seg.a.x, seg.b.z - seg.a.z
          local l = math.sqrt(ux * ux + uz * uz)
          if l > 0.1 then
            ux, uz = ux / l, uz / l
            local t = math.max(0, math.min(l, (p.x - seg.a.x) * ux + (p.z - seg.a.z) * uz))
            local d = math.sqrt((p.x - seg.a.x - ux * t) ^ 2 + (p.z - seg.a.z - uz * t) ^ 2)
            if not best or d < best then best, bs, bu = d, seg, v(ux, 0, uz) end
          end
        end
      end
    end
  end
  return bs, best, bu
end

local function sample()
  if not P.grid then P.grid = laneGrid() end
  local here = Player.Car:GetICS():GetPosition()
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local ok, err = pcall(function()
        local m = amb:GetMatrix()
        local p = m:GetRow(3)
        if flat(p, here) > 150 then return end
        local back = m:GetRow(2)
        local f = v(-back.x, 0, -back.z)
        local seg, d, u = nearestLane(p)
        if not seg or d > 1.5 then return end
        -- (against the centre line's vertex order)
        if seg.rev then u = v(-u.x, 0, -u.z) end
        local along = f.x * u.x + f.z * u.z
        if math.abs(along) < 0.85 then return end -- (turning, changing lanes)
        local key = i .. ":" .. seg.path
        if P.seen[key] then return end
        P.seen[key] = true
        local dir = along > 0 and "along" or "against"
        local tk = seg.kind .. seg.side .. dir
        P.tally[tk] = (P.tally[tk] or 0) + 1
        if seg.kind == "one" then
          P.onesSeen[seg.path] = P.onesSeen[seg.path] or {}
          P.onesSeen[seg.path][dir] = (P.onesSeen[seg.path][dir] or 0) + 1
        end
        if seg.kind == "one" or P.twoLogged < 30 then
          if seg.kind == "two" then P.twoLogged = P.twoLogged + 1 end
          T.log("LANECAR car %d on %s-way path %d, side %d lane %d (%.1f m off its line), driving %s the vertex order",
                i, seg.kind, seg.path, seg.side, seg.lane, d, dir)
        end
      end)
      if not ok and not P.err then P.err = tostring(err); T.log("probe error: %s", P.err) end
    end
  end
end

local function summary()
  local t = P.tally
  local function g(k) return t[k] or 0 end
  T.log("RESULT traffic on two-way paths: side 0 along %d / against %d; side 1 along %d / against %d", g("two0along"),
        g("two0against"), g("two1along"), g("two1against"))
  T.log("RESULT traffic on one-way paths: side 0 along %d / against %d; side 1 along %d / against %d", g("one0along"),
        g("one0against"), g("one1along"), g("one1against"))
  local s0 = g("two0along") + g("one0along") >= g("two0against") + g("one0against") and "along" or "against"
  local s1 = g("two1along") + g("one1along") >= g("two1against") + g("one1against") and "along" or "against"
  local broke = (s0 == "along" and (g("two0against") + g("one0against")) or (g("two0along") + g("one0along")))
              + (s1 == "along" and (g("two1against") + g("one1against")) or (g("two1along") + g("one1along")))
  local total = 0
  for _, n in pairs(t) do total = total + n end
  T.log("RESULT rule (%s): side 0 traffic runs %s the vertex order, side 1 %s; %d of %d traffic cars broke it", city(), s0, s1,
        broke, total)
  local paths = 0
  for _ in pairs(P.onesSeen) do paths = paths + 1 end
  T.log("RESULT one-way paths with traffic seen: %d of %d", paths, #P.onePaths)
end

local function routeProbe()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        P = { logged = 0, seen = {}, tally = {}, onesSeen = {}, twoLogged = 0, revCount = {} }
        pathStats()
      end },
    -- (traffic only lives near the player: 10 s where the car starts, then
    -- 4 s at each of 4 one-way paths, the longest first; to=stay: no moves)
    { from = 60, to = 60 * 26, each = function(T, f)
        local since = f - 660
        if since >= 0 and since % 240 == 0 and not to():find("stay") then
          local k = math.floor(since / 240) + 1
          local list = {}
          for _, id in ipairs(P.onePaths) do
            local path = AIMAP:Path(id)
            if path.Width > 6 and path:GetSidewalkCount(1) > 0 then list[#list + 1] = id end
          end
          table.sort(list, function(a, b) return AIMAP:Path(a).NumVerts > AIMAP:Path(b).NumVerts end)
          local id = list[k]
          if id then
            local path = AIMAP:Path(id)
            local mid = math.floor((path.NumVerts - 1) / 2)
            local c, c2 = path:GetCenterVertex(mid), path:GetCenterVertex(mid + 1)
            local d = v(c2.x - c.x, 0, c2.z - c.z)
            local l = math.max(1e-3, math.sqrt(d.x * d.x + d.z * d.z))
            d = v(d.x / l, 0, d.z / l)
            T.log("putting the car on one-way path %d at %s", id, T.vecStr(c))
            H.CJ.placeCar(v(c.x, c.y, c.z), d)
            P.quietUntil = f + 60
            T.log("car put on one-way path %d", id)
          end
        end
        if f % 20 == 0 and f >= (P.quietUntil or 0) then sample() end
      end },
    { at = 60 * 26 + 1, run = function(T) summary() end },
    { at = 60 * 26 + 30, done = true },
  }
end

-------------------------------------------------------------------------------
-- job_route
-------------------------------------------------------------------------------
local R
local AP = nil

local function fdot(a, b) return a.x * b.x + a.z * b.z end
local function unitFlat(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return v(0, 0, 0) end
  return v(a.x / l, 0, a.z / l)
end
-- + to the right (MM2: the right of f is (-f.z, f.x))
local function turnAngle(a, b) return math.atan(b.x * -a.z + b.z * a.x, a.x * b.x + a.z * b.z) end
local function carHeading()
  local m = Player.Car:GetICS():GetMatrix()
  return unitFlat(m:GetRow(2) * -1)
end
local function route() return jobs().route end
local function shownGuide()
  local st = route().state()
  return st and st.shown
end
local function line() return tostring(jobs().state() and jobs().state().line) end
local function sideOf(word)
  if not word then return "straight" end
  if word:lower():find("left") then return "left" end
  if word:lower():find("right") then return "right" end
  return "other"
end

-- the autopilot asks at each junction: the exit the guidance's word means
local function follow(node, lastE, inDir)
  -- (the way in along the last road's own end, as route.lua measures it:
  -- the autopilot's line runs via the junction's centre when the roads'
  -- ends are far apart, which skews its own last direction)
  if lastE and lastE.pts then
    local pts, n = lastE.pts, #lastE.pts
    local atB = lastE.b == node
    local i0 = atB and n or 1
    local st = atB and -1 or 1
    local j = i0 + st
    while j > 1 and j < n and flat(pts[j], pts[i0]) < 12 do j = j + st end
    j = math.max(1, math.min(n, j))
    local d = unitFlat(pts[i0] - pts[j])
    if d.x ~= 0 or d.z ~= 0 then inDir = d end
  end
  local g = shownGuide()
  local plan = nil
  if g then for _, j in ipairs(g.junctions) do if j.node == node.id then plan = j break end end end
  local opts = {}
  for _, o in ipairs(node.out) do
    if o.e ~= lastE then
      local pts = AP.legPts(o)
      local k = 2
      while k < #pts and flat(pts[k], pts[1]) < 12 do k = k + 1 end
      opts[#opts + 1] = { o = o, ang = turnAngle(inDir, unitFlat(pts[k] - pts[1])) }
    end
  end
  if #opts == 0 then return nil end
  local word = plan and plan.word or nil
  local function straightest(except)
    local b
    for _, x in ipairs(opts) do
      if x.o.e.id ~= except and (not b or math.abs(x.ang) < math.abs(b.ang)) then b = x end
    end
    return b
  end
  local pick, why
  if R.detour and plan and word and not R.detoured and word ~= "U-turn" then
    pick = straightest(plan.out)
    if not pick then pick = opts[1] end
    R.detoured = { node = node.id, word = word, took = pick.o.e.id, planned = plan.out, at = os.clock() }
    why = "detour (another way on purpose)"
  elseif not plan then
    pick, why = straightest(), "not on the planned way: straightest"
  elseif not word then
    pick, why = straightest(), "no word: straight on"
  elseif word == "U-turn" then
    return nil
  else
    local sgn = sideOf(word) == "left" and -1 or 1
    -- the roads off to that side, least turned first
    local side = {}
    for _, x in ipairs(opts) do if sgn * x.ang >= math.rad(30) then side[#side + 1] = x end end
    table.sort(side, function(p1, p2) return sgn * p1.ang < sgn * p2.ang end)
    if word:find("Keep") then
      for _, x in ipairs(opts) do
        if math.abs(x.ang) < math.rad(50) and (not pick or sgn * x.ang > sgn * pick.ang) then pick = x end
      end
    elseif word:find("Sharp") then pick = side[#side]
    elseif word:find("Slight") then pick = side[1]
    else
      for _, x in ipairs(side) do
        if not pick or math.abs(sgn * x.ang - math.pi / 2) < math.abs(sgn * pick.ang - math.pi / 2) then pick = x end
      end
    end
    pick = pick or straightest()
    why = "'" .. word .. "'"
  end
  local planned = plan and plan.out or -1
  R.follows[#R.follows + 1] = { node = node.id, word = word, took = pick.o.e.id, planned = planned, onPlan = plan ~= nil }
  T.log("FOLLOW node %d: %s: took path %d (%.0f deg), planned path %d%s", node.id, why, pick.o.e.id, math.deg(pick.ang), planned,
        plan and (pick.o.e.id == planned and " (same)" or " (OTHER)") or "")
  return pick.o
end

-- a junction driven through: heading 40 m before and 30 m after
local function trackJunctions(here)
  local g = jobs().roads.graph()
  local hd = carHeading()
  for id, n in pairs(g.nodes) do
    local d = flat(here, n.c)
    local tr = R.track[id]
    if R.skipNode[id] and d > 45 then R.skipNode[id] = nil end
    if not tr and d < 40 and math.abs(here.y - n.c.y) < 8 and not R.skipNode[id] then
      local sg = shownGuide()
      local plan = nil
      if sg then for _, j in ipairs(sg.junctions) do if j.node == id then plan = j break end end end
      tr = { inH = hd, minD = d, plan = plan, line = line(), onPlan = plan ~= nil }
      R.track[id] = tr
    elseif tr then
      tr.minD = math.min(tr.minD, d)
      if d > 40 and tr.minD >= 15 then R.track[id] = nil
      elseif d > 30 and tr.minD < 15 then
        R.track[id] = nil
        local ang = turnAngle(tr.inH, hd)
        local got = math.abs(ang) < math.rad(35) and "straight" or (ang > 0 and "right" or "left")
        local want = tr.plan and sideOf(tr.plan.word) or nil
        local ok = want == got or (tr.plan and tr.plan.word and tr.plan.word:find("Keep") and got == "straight")
        local j = { node = id, ang = math.deg(ang), got = got, want = want, word = tr.plan and tr.plan.word, onPlan = tr.onPlan, ok = ok,
                    line = tr.line }
        R.junctions[#R.junctions + 1] = j
        T.log("JUNCTION node %d: turned %.0f deg (%s); planned %s%s; line then '%s'", id, j.ang, got,
              tr.onPlan and ("'" .. tostring(tr.plan.word or "straight on") .. "'") or "nothing (not on the way)",
              tr.onPlan and (ok and ", matches" or ", DIFFERENT") or "", tr.line)
      end
    end
  end
end

local function jrEnd(why)
  if AP then AP.stop() end
  R.phase = "end"
  R.endAt = os.clock()
  local here = Player.Car:GetICS():GetPosition()
  local onPlan, matched, words, wordsOk = 0, 0, 0, 0
  for _, j in ipairs(R.junctions) do
    if j.onPlan then
      onPlan = onPlan + 1
      if j.ok then matched = matched + 1 end
      if j.word then words = words + 1; if j.ok then wordsOk = wordsOk + 1 end end
    end
  end
  local st = route().state()
  local hist = st and st.history or {}
  local said = {}
  for _, h in ipairs(hist) do said[#said + 1] = string.format("'%s'%s", h.text, h.rerouted and " (rerouted)" or "") end
  T.log("RESULT instructions given (%d): %s", #hist, table.concat(said, " | "))
  local rs = jobs().roads.stats()
  local s2 = st and st.stats or { calls = 0, ms = 0, maxMs = 0, trees = 0, reroutes = 0, mapDraws = 0 }
  T.log("RESULT route cost: %d guides, %.2f ms average, %.2f ms worst; %d ways planned, %.1f ms average; %d locates, %.3f ms average; graph %d paths, %d one-way; map icon drawn %d times",
        s2.calls, s2.calls > 0 and s2.ms / s2.calls or 0, s2.maxMs, rs.trees, rs.trees > 0 and rs.treeMs / rs.trees or 0, rs.locates,
        rs.locates > 0 and rs.locateMs / rs.locates or 0, rs.edges, rs.oneWay, s2.mapDraws)
  T.log("RESULT autopilot: %d new routes for the guidance's way, %d turned round; wanted %d time(s) on the way (called off)", R.replans,
        R.turnRounds, R.wantedCleared)
  T.log("RESULT reroutes: %d%s", s2.reroutes, R.detoured and string.format(" (detour at node %d: said '%s', took path %d, planned %d)",
        R.detoured.node, R.detoured.word, R.detoured.took, R.detoured.planned) or "")
  -- the verdict: at each junction on the planned way where the guidance
  -- said a turn, the exit that word means (FOLLOW) is the planned one. The
  -- headings measured through the junctions are for reading: London's
  -- junctions of up to 8 roads, some 30 m apart, and the autopilot's own
  -- line through them (it has taken the road beside the one it chose) blur
  -- them.
  local fWords, fSame = 0, 0
  for _, f in ipairs(R.follows) do
    if f.onPlan and f.word and f.word ~= "U-turn" and not (R.detoured and R.detoured.node == f.node) then
      fWords = fWords + 1
      if f.took == f.planned then fSame = fSame + 1 end
    end
  end
  local okTurns = fWords - fSame <= 1
  T.log("RESULT %s words: at %d junctions the guidance said a turn; its word meant the planned road at %d", okTurns and "ok" or "FAIL",
        fWords, fSame)
  T.log("RESULT turns driven: %d junctions on the planned way, %d turned as planned by heading (%d of %d with a turn word); %d off the way",
        onPlan, matched, wordsOk, words, #R.junctions - onPlan)
  if R.detour then
    if s2.reroutes >= 1 then T.log("RESULT ok detour: rerouted %d time(s)", s2.reroutes)
    else T.log("RESULT FAIL detour: no reroute counted") end
  end
  if why == "arrived" then
    T.log("RESULT ok arrived at the %s %.0f s after setting off (%.1f m from it; %.0f m by road at the start, %.0f m straight)", R.g.name,
          os.clock() - R.startAt, flat(here, R.g.pos), R.road0 or -1, R.straight0 or -1)
  else
    T.log("RESULT FAIL not arrived: %s (%.0f m from the %s)", why, flat(here, R.g.pos), R.g.name)
  end
end

-- the autopilot's legs ahead against the guidance's way (after a new
-- instruction): planned another way (chosen before the guidance changed,
-- e.g. after a reroute): a new route from here; "Turn round": the
-- autopilot turns round (a new route the other way, at most every 8 s)
local function checkLegs(now)
  local g = shownGuide()
  if not g then return end
  if g.word == "Turn round" then
    if now - (R.turnRoundAt or 0) > 8 and now - R.startAt > 2 then
      R.turnRoundAt = now
      R.turnRounds = R.turnRounds + 1
      T.log("REPLAN the guidance says turn round: a new route the other way")
      AP.newRoute(T, "turn round (guidance)", true)
    end
    return
  end
  local hist = route().state().history
  if #hist == R.histSeen then return end
  R.histSeen = #hist
  local ap = AP.state()
  local legs = ap and ap.legs or {}
  local i = nil
  for k, leg in ipairs(legs) do if leg.e.id == g.edge then i = k end end
  if not i then return end
  for k, j in ipairs(g.junctions) do
    local leg, prev = legs[i + k], legs[i + k - 1]
    if not leg then break end
    if prev.to.id ~= j.node or leg.e.id ~= j.out then
      R.replans = R.replans + 1
      T.log("REPLAN the autopilot's leg %d (path %d from node %d) isn't the guidance's (path %d from node %d): a new route", k, leg.e.id,
            prev.to.id, j.out, j.node)
      AP.newRoute(T, "the guidance's way")
      return
    end
  end
end

local function jrTick()
  if not R or R.phase == "end" then
    if R and R.phase == "end" and os.clock() - R.endAt > 1.5 and not R.quit then R.quit = true; T.quit() end
    return
  end
  local now = os.clock()
  local dt = now - (R.lastAt or now)
  R.lastAt = now
  local a = api()
  local here = Player.Car:GetICS():GetPosition()
  -- line 2's texts
  local l = line()
  if l ~= R.lastLine then R.lastLine = l; T.log("LINE '%s'", l) end
  if R.phase == "setup" then
    if not jobs().order() then
      if now - (R.postAt or 0) > 1 then R.postAt = now; jobs().postOrder(nil, { hot = false }) end
      return
    end
    if not R.orderAt then R.orderAt = now end
    if now - R.orderAt < 1.5 then return end
    local o = jobs().order()
    T.log("order: a %s to the %s at %s", o.label, o.garage.name, T.vecStr(o.garage.pos))
    if R.off then
      T.log("SHOT jr_start")
      R.phase, R.t = "control", now
      return
    end
    -- the car facing the way the route goes (the autopilot doesn't turn
    -- round on the spot)
    local g = route().guideNow(R.g.pos)
    if g and (g.back or g.wrong) and not R.turned then
      R.turned = true
      local m = Player.Car:GetICS():GetMatrix()
      local f = carHeading()
      H.CJ.placeCar(m:GetRow(3), v(-f.x, 0, -f.z))
      T.log("the route starts behind the car: turned round (guide '%s')", tostring(g.word))
      R.orderAt = now
      return
    end
    T.log("SHOT jr_start")
    R.shotAt = now
    R.phase = "drive_wait"
  elseif R.phase == "drive_wait" then
    if now - R.shotAt < 0.8 then return end
    AP = H.chase.ap
    AP.setChooser(follow)
    AP.setLookahead(80)
    if not AP.start(T) then return jrEnd("the autopilot found no road") end
    R.phase, R.startAt = "drive", now
    -- (junctions the car starts in aren't measured: no heading before them)
    for id, n in pairs(jobs().roads.graph().nodes) do if flat(here, n.c) < 40 then R.skipNode[id] = true end end
  elseif R.phase == "control" then
    -- jobRoutes off: the old line, never a turn
    if H.TJ.isRouteLine(l) then
      T.log("RESULT FAIL control: a turn on line 2 with jobRoutes off: '%s'", l)
      R.phase, R.endAt = "end", now
      return
    end
    if now - R.t > 10 then
      local o = jobs().order()
      local okOld = l:find(o.garage.name .. " %d+ m") ~= nil
      T.log("RESULT %s control: line 2 '%s' (the old text, %s)", okOld and "ok" or "FAIL", l, okOld and "name, distance, direction" or "not the old form")
      T.log("SHOT jr_off")
      R.phase, R.endAt = "end", now
    end
  elseif R.phase == "drive" then
    if a.respawnPending() or a.isOnFoot() then return jrEnd("busted or out of the car") end
    -- (a crash into traffic or a ped can make you wanted: line 2 is the
    -- stars' then; called off at once, counted)
    if a.getWanted and a.getWanted() > 0 or false then
      R.wantedCleared = R.wantedCleared + 1
      T.log("wanted while driving: called off (%d)", R.wantedCleared)
      a.clearWanted()
    end
    AP.tick(T, dt, R.vmax)
    trackJunctions(here)
    checkLegs(now)
    local d = flat(here, R.g.pos)
    -- shots: a turn close ahead (3), the map once
    local g = shownGuide()
    if g and g.word and g.turnDist and g.turnDist < 60 and g.word ~= "Turn round" and R.turnShots < 3 and now - (R.turnShotAt or 0) > 4 then
      R.turnShots, R.turnShotAt = R.turnShots + 1, now
      T.log("SHOT jr_turn_%d", R.turnShots)
      T.log("turn shot %d: line '%s'", R.turnShots, l)
    end
    if not R.mapOn and now - R.startAt > 12 then R.mapOn = now; H.CJ.setMap(1) end
    if R.mapOn and not R.mapShot and now - R.mapOn > 1.0 then R.mapShot = true; T.log("SHOT jr_map"); T.log("map shot: line '%s'", l) end
    if R.mapShot and not R.mapOff and now - R.mapOn > 2.5 then R.mapOff = true; H.CJ.setMap(0) end
    if d < 25 then
      T.log("SHOT jr_arrive")
      return jrEnd("arrived")
    end
    if now - R.startAt > (R.limit or 180) then return jrEnd(string.format("%.0f s without getting there", now - R.startAt)) end
  end
end

local function jobRoute()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        local c = H.modCfg
        R = { phase = "setup", off = t:find("off") ~= nil, detour = t:find("detour") ~= nil, follows = {}, track = {}, junctions = {},
              turnShots = 0, vmax = 16, limit = 240, histSeen = 0, replans = 0, turnRounds = 0, skipNode = {}, wantedCleared = 0 }
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
        c.carJobFirstDelay = 999
        if R.off then c.jobRoutes = false end
        -- the garage: 500-1300 m off by road (nearest 850 m), or the one named
        local here = Player.Car:GetICS():GetPosition()
        local best, bestScore
        for _, g in ipairs(jobs().garages()) do
          local d = jobs().roads.distance(here, g.pos) or flat(here, g.pos) * 1.3
          local named = t ~= "" and t:find(g.name, 1, true) ~= nil
          local score = named and -1 or math.abs(d - 850) + ((d < 500 or d > 1300) and 1000 or 0)
          T.log("garage '%s' at %s: %.0f m by road, %.0f m straight", g.name, T.vecStr(g.pos), d, flat(here, g.pos))
          if not bestScore or score < bestScore then best, bestScore = g, score end
        end
        R.g = jobs().setGarage(best.pos, best.name, false)
        R.road0 = jobs().roads.distance(here, R.g.pos)
        R.straight0 = flat(here, R.g.pos)
        T.log("job_route (to=%s): jobRoutes %s, roadOneWay %s, city %s; destination the %s at %s, %.0f m by road, %.0f m straight", t,
              tostring(c.jobRoutes), tostring(c.roadOneWay), city(), R.g.name, T.vecStr(R.g.pos), R.road0 or -1, R.straight0)
      end },
    { from = 31, to = 1e9, each = function(T, f)
        local ok, err = pcall(jrTick)
        if not ok then T.log("RESULT FAIL job_route error: %s", tostring(err)); if R then R.phase, R.endAt = "end", os.clock() end end
      end },
    { at = 60 * 240, done = true },
  }
end

-------------------------------------------------------------------------------
-- route_start: the guidance at the start of a job, standing in a junction
-------------------------------------------------------------------------------
local RS

-- the instruction part of a line 2 text: "Left now", "Turn round", "Left in 80 m" -> "Left in"
local function instrOf(l)
  local w = l:match("^[^:]*: (.-) %- ") or l:match("^(.-) %- ")
  if not w then return "(no turn)" end
  return (w:gsub(" ?%d+ m$", ""):gsub(" in$", ""):gsub("^%l", string.upper))
end

local function rsSpots(g)
  local graph = jobs().roads.graph()
  local cands = {}
  for id, n in pairs(graph.nodes) do
    local d = flat(n.c, g.pos)
    if #n.out >= 3 and d > 300 and d < 1500 then cands[#cands + 1] = n end
  end
  table.sort(cands, function(a, b) return a.id < b.id end)
  local spots, want = {}, tonumber(to():match("(%d+)")) or 6
  local step = math.max(1, math.floor(#cands / want))
  for i = 1, #cands, step do
    local n = cands[i]
    if #spots >= want * 2 then break end
    local o = n.out[1]
    local d = o.fromA and o.e.outA or o.e.outB
    -- facing out along a road, and facing in from it (as if just arrived)
    spots[#spots + 1] = { node = n, dir = v(d.x, 0, d.z), how = "facing out along path " .. o.e.id }
    spots[#spots + 1] = { node = n, dir = v(-d.x, 0, -d.z), how = "facing in from path " .. o.e.id }
  end
  return spots, #cands
end

local function rsPlace(s)
  local p = s.node.c
  if RS.foot then
    api().placePed(v(p.x, p.y + 0.2, p.z), math.atan(s.dir.x, s.dir.z))
    api().setHeading(math.atan(s.dir.x, s.dir.z))
  else
    H.CJ.placeCar(v(p.x, p.y, p.z), s.dir)
  end
end

local function rsTick()
  if not RS or RS.phase == "end" then
    if RS and RS.phase == "end" and os.clock() - RS.endAt > 1.5 and not RS.quit then RS.quit = true; T.quit() end
    return
  end
  local now = os.clock()
  local a = api()
  local l = line()
  if l ~= RS.lastLine then RS.lastLine = l; T.log("LINE '%s'", l) end
  if a.getWanted() > 0 then a.clearWanted("test: not about the cops"); T.log("wanted: called off by the test") end
  if RS.phase == "setup" then
    if not jobs().order() then
      if now - (RS.postAt or 0) > 1 then RS.postAt = now; jobs().postOrder(nil, { hot = false }) end
      return
    end
    if RS.foot and not a.isOnFoot() then
      if now - (RS.tapAt or 0) > 1.5 then RS.tapAt = now; T.log("KEYS tap E") end
      return
    end
    local o = jobs().order()
    T.log("order: a %s to the %s at %s", o.label, o.garage.name, T.vecStr(o.garage.pos))
    RS.i, RS.phase = 0, "next"
  elseif RS.phase == "next" then
    RS.i = RS.i + 1
    local s = RS.spots[RS.i]
    if not s then
      local flick, total, blinks, changes = 0, 0, 0, {}
      for _, r in ipairs(RS.results) do
        total = total + r.changes
        blinks = blinks + r.blinks
        if r.blinks > 0 then flick = flick + 1 end
        changes[#changes + 1] = r.changes .. "/" .. r.blinks
      end
      T.log("RESULT spots %d (%s, %s, %s): instruction changes / flip-backs per spot %s; %d changes, %d flip-backs in all",
            #RS.results, RS.foot and "on foot" or "in the car", RS.still and "standing still" or "moving about", city(),
            table.concat(changes, " "), total, blinks)
      T.log("RESULT %s no flicker at a job's start in a junction: %d of %d spots flipped back (A, B, A within 4 s)",
            flick == 0 and "ok" or "FAIL", flick, #RS.results)
      local st = route().state()
      T.log("RESULT route stats: %d guides, %d held back by the hold", st.stats.calls, st.stats.held or 0)
      RS.phase, RS.endAt = "end", now
      return
    end
    rsPlace(s)
    RS.spot = { s = s, at = now, seen = {}, changes = 0, base = nil, texts = {}, start = nil, blinks = 0, keys = {} }
    T.log("SPOT %d: junction %d (%d roads) at %s, %s", RS.i, s.node.id, #s.node.out, T.vecStr(s.node.c), s.how)
    RS.phase = "watch"
  elseif RS.phase == "watch" then
    local sp = RS.spot
    local dt = now - sp.at
    if dt < 0.7 then if dt < 0.3 then rsPlace(sp.s) end return end
    -- moving about the junction as you do at a job's start (to=still: not):
    -- on foot a short turn and a walk (UP, LEFT for 0.6 s), in the car a crawl
    -- (UP 1.2 s with LEFT, then DOWN to a stop)
    local function hold(k, on)
      if on and not sp.keys[k] then sp.keys[k] = true; T.log("KEYS down %s", k)
      elseif not on and sp.keys[k] then sp.keys[k] = nil; T.log("KEYS up %s", k) end
    end
    if not RS.still then
      local mt = dt - 0.7
      if RS.foot then
        -- (a quarter turn, then on: spinning on the spot changes the answer for real)
        hold("UP", mt < RS.watch - 0.5); hold("LEFT", mt < 0.6)
      else
        hold("UP", mt < 1.2); hold("LEFT", mt < 1.2)
        hold("DOWN", mt >= 1.2 and mt < RS.watch - 0.5 and T.carSpeed() > 0.3)
      end
    end
    local here = H.onfootApi().isOnFoot() and a.getPosition() or Player.Car:GetICS():GetPosition()
    if not sp.start then sp.start = here end
    local ins = instrOf(l)
    if not sp.base then
      sp.base, sp.last = ins, ins
      sp.texts[#sp.texts + 1] = l
    elseif ins ~= sp.last then
      sp.changes = sp.changes + 1
      -- a flip-back: to the one before within 4 s of leaving it (A, B, A)
      if sp.prev == ins and dt - sp.lastAt < 4.0 then sp.blinks = sp.blinks + 1 end
      sp.prev, sp.last, sp.lastAt = sp.last, ins, dt
      sp.texts[#sp.texts + 1] = string.format("%.1fs '%s'", dt, l)
    end
    if not sp.lastAt then sp.lastAt = dt end
    if dt > 2.5 and not sp.shot and RS.i <= 4 then sp.shot = true; T.log("SHOT rs_%d", RS.i) end
    if dt > 0.7 + RS.watch then
      hold("UP", false); hold("LEFT", false); hold("DOWN", false)
      local moved = flat(here, sp.start)
      local g = shownGuide()
      T.log("SPOT %d result: %d instruction change(s), %d flip-back(s) in %.0f s (moved %.1f m): first '%s'%s; now '%s' (turn %.0f m, back %s, edge %s)",
            RS.i, sp.changes, sp.blinks, RS.watch, moved, sp.texts[1], sp.changes > 0 and (", then " .. table.concat(sp.texts, ", ", 2)) or "",
            l, g and g.turnDist or -1, tostring(g and g.back), tostring(g and g.edge))
      RS.results[#RS.results + 1] = { changes = sp.changes, moved = moved, blinks = sp.blinks }
      RS.phase = "next"
    end
  end
end

local function routeStart()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        local c = H.modCfg
        RS = { phase = "setup", foot = t:find("foot") ~= nil, still = t:find("still") ~= nil, results = {}, watch = tonumber(t:match("w(%d+)")) or 6 }
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
        c.carJobFirstDelay = 999
        local here = Player.Car:GetICS():GetPosition()
        local list = jobs().garages()
        local g = list[1]
        RS.g = jobs().setGarage(g.pos, g.name, false)
        RS.spots, RS.cands = rsSpots(RS.g)
        -- first the open-road start itself (sf: right on a junction's centre, where job_route's line flickered)
        table.insert(RS.spots, 1, { node = { id = -1, c = here, out = {} }, dir = carHeading(), how = "the open-road start" })
        T.log("route_start (to=%s): %s, destination the %s at %s; %d spots at %d junctions of 3+ roads 300-1500 m from it; hold %s",
              t, RS.foot and "on foot" or "in the car", RS.g.name, T.vecStr(RS.g.pos), #RS.spots, RS.cands, tostring(c.jobRouteHold))
      end },
    { from = 31, to = 1e9, each = function(T, f)
        local ok, err = pcall(rsTick)
        if not ok then T.log("RESULT FAIL route_start error: %s", tostring(err)); if RS then RS.phase, RS.endAt = "end", os.clock() end end
      end },
    { at = 60 * 200, done = true },
  }
end

-- the same autopilot for missions.lua: follows the line 2 way (follow true)
-- or drives off away from copPos (false)
X.pilot = {
  start = function(followWay)
    AP = H.chase.ap
    R = { follows = {}, histSeen = 0, replans = 0, turnRounds = 0, startAt = os.clock(), follow = followWay }
    AP.setChooser(followWay and follow or nil)
    AP.setLookahead(followWay and 80 or 160)
    return AP.start(T)
  end,
  tick = function(dt, vmax, copPos)
    AP.tick(T, dt, vmax, copPos)
    if R.follow then checkLegs(os.clock()) end
  end,
  -- (after start) past moving cars on purpose, this many m between the bodies
  daring = function(gap) AP.daring(gap) end, state = function() return AP.state() end,
  stop = function() if AP then AP.stop(); AP.setChooser(nil); AP.setLookahead(160) end end,
}

function X.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.route_probe = routeProbe()
  scenarios.job_route = jobRoute()
  scenarios.route_start = routeStart()
end

return X
