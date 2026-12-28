-- Modtown Madness 2: the road graph: distances and routes along the roads
-- (job-types branch; one-way streets, routes and the grid: job-routes).
--
-- The AI map's roads as a graph, as the chase autopilot reads them
-- (ModtownAutotest/chase.lua): every aiPath with two aiIntersections
-- (GetIntersection(0/1)) is an edge, its centre line (GetCenterVertex) its
-- shape and length; the intersections are the nodes. A point is put on
-- the nearest edge (projected onto its centre line, found through a grid
-- of 40 m cells); the route between two points is the shortest way along
-- the edges (Dijkstra), from where each point sits on its edge, plus the
-- hops from the points to their edges.
--
-- One-way streets (job-routes, roadOneWay): a path's lanes are on side 0,
-- side 1 or both (GetLaneCount); traffic on side 1 drives along the centre
-- line's vertex order and traffic on side 0 against it, in sf and London
-- alike (route_probe: every traffic car seen; docs/lua-api-notes.md). So a
-- path with lanes on side 1 only can be driven only along its vertex order,
-- one with side 0 only only against it. (A path with no lanes at all
-- counts both ways.)
--
-- Built lazily once per level (R.reset at each level start); about 600
-- paths, a few ms. Used by the jobs (taxi.lua, delivery.lua, getaway.lua)
-- to pay by the road distance rather than the straight line, and by
-- route.lua for the turn-by-turn guidance (R.tree, R.from).

local R = {}

local G = nil       -- { nodes = { [id] = { id, c, out = { o }, inn = { o } } }, edges = { e }, grid = { [key] = { edge, segment, edge, segment... } } }
local stats = { builds = 0, routes = 0, fallbacks = 0, ms = 0, trees = 0, treeMs = 0, locates = 0, locateMs = 0 }
local opts = { oneWay = true }

local CELL = 40

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function unitFlat(x, z)
  local l = math.sqrt(x * x + z * z)
  if l < 1e-6 then return v(0, 0, 0) end
  return v(x / l, 0, z / l)
end

-- the way out of an edge's end along its first ~12 m (from pts[i] stepping by s)
local function leaveDir(pts, i, s)
  local n = #pts
  local j = i + s
  while j > 1 and j < n and flat(pts[j], pts[i]) < 12 do j = j + s end
  j = math.max(1, math.min(n, j))
  return unitFlat(pts[j].x - pts[i].x, pts[j].z - pts[i].z)
end

local function gridAdd(g, e, k)
  local a, b = e.pts[k], e.pts[k + 1]
  for cx = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL) do
    for cz = math.floor(math.min(a.z, b.z) / CELL), math.floor(math.max(a.z, b.z) / CELL) do
      local key = cx * 100000 + cz
      local cell = g[key]
      if not cell then cell = {}; g[key] = cell end
      -- (edge, segment, edge, segment...: a table for each pair was a good
      -- part of what every garbage clean-up has to go through)
      cell[#cell + 1] = e
      cell[#cell + 1] = k
    end
  end
end

local function build()
  local t0 = os.clock()
  G = { nodes = {}, edges = {}, skipped = 0, oneWay = 0, grid = {}, segs = 0 }
  for i = 0, AIMAP.NumIntersections - 1 do
    local I = AIMAP:Intersection(i)
    if I then
      local c = I.Center
      G.nodes[i] = { id = i, c = v(c.x, c.y, c.z), out = {}, inn = {} }
    end
  end
  for i = 0, AIMAP.NumPaths - 1 do
    local ok = pcall(function()
      local path = AIMAP:Path(i)
      local n = path and path.NumVerts or 0
      local ia = n >= 2 and path:GetIntersection(0) or nil
      local ib = n >= 2 and path:GetIntersection(1) or nil
      local A, B = ia and G.nodes[ia.ID], ib and G.nodes[ib.ID]
      if not (A and B) then G.skipped = G.skipped + 1 return end
      local pts = {}
      for s = 0, n - 1 do
        local q = path:GetCenterVertex(s)
        pts[#pts + 1] = v(q.x, q.y, q.z)
      end
      -- the points (in the path's vertex order) run from A to B
      if flat(pts[1], A.c) > flat(pts[n], A.c) then A, B = B, A end
      local cum = { 0 }
      for k = 2, n do cum[k] = cum[k - 1] + flat(pts[k], pts[k - 1]) end
      -- (the hop from each node's centre to the path's ends: the crossing)
      local ea, eb = flat(A.c, pts[1]), flat(pts[n], B.c)
      -- which way it may be driven: side 1's lanes run A to B (the vertex
      -- order), side 0's B to A
      local l0, l1 = path:GetLaneCount(0), path:GetLaneCount(1)
      local ab, ba = l1 > 0, l0 > 0
      if not ab and not ba then ab, ba = true, true end
      local e = { id = i, a = A, b = B, pts = pts, cum = cum, len = cum[n], ea = ea, eb = eb, ab = ab, ba = ba,
                  lanes0 = l0, lanes1 = l1, hw = (path.Width or 8) / 2,
                  outA = leaveDir(pts, 1, 1), outB = leaveDir(pts, n, -1) }
      if ab ~= ba then G.oneWay = G.oneWay + 1 end
      G.edges[#G.edges + 1] = e
      local w = ea + cum[n] + eb
      -- out: the ways on from a node; inn: the ways into it (both with the
      -- edge's direction rule in `ok`, checked when one-way streets count)
      local fa = { e = e, from = A, to = B, w = w, ok = ab, fromA = true }
      local fb = { e = e, from = B, to = A, w = w, ok = ba, fromA = false }
      A.out[#A.out + 1] = fa
      B.out[#B.out + 1] = fb
      B.inn[#B.inn + 1] = fa
      A.inn[#A.inn + 1] = fb
      for k = 1, n - 1 do gridAdd(G.grid, e, k); G.segs = G.segs + 1 end
    end)
    if not ok then G.skipped = G.skipped + 1 end
  end
  stats.builds = stats.builds + 1
  stats.ms = (os.clock() - t0) * 1000
end

local function graph()
  if not G then build() end
  return G
end

-- may a step along an out / inn entry be driven?
local function legal(o) return o.ok or not opts.oneWay end

-- p on segment k of edge e: { e, s (m along it from its A end), off, score, k }
local function onSeg(e, k, p)
  local a, b = e.pts[k], e.pts[k + 1]
  local dx, dz = b.x - a.x, b.z - a.z
  local l2 = dx * dx + dz * dz
  local t = 0
  if l2 > 1e-6 then t = math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l2)) end
  local qx, qz = a.x + dx * t, a.z + dz * t
  local d = math.sqrt((p.x - qx) ^ 2 + (p.z - qz) ^ 2)
  -- (a point between two levels of road, e.g. under a bridge: the one at its height)
  local dy = math.abs(p.y - (a.y + (b.y - a.y) * t))
  local score = d + (dy > 6 and dy * 2 or 0)
  return { e = e, k = k, s = e.cum[k] + math.sqrt(l2) * t, off = d, score = score }
end

-- p on the nearest edge: the grid's 3 x 3 cells round p, else every edge
-- (p far from any road; near = true: not, nil instead: route.lua's every
-- refresh, where a full scan took up to 94 ms in London); prefer = an edge
-- kept while it's within `keep` m of the best (no flicker between the
-- roads at a junction). fwd (a flat unit heading, or nil): of roads as
-- near as the nearest (within TIE m), the one you may drive the way you
-- face: London has one-way pairs on one centre line, and the pay distance
-- took the other way's road (play-test 22: 1219 m paid, 1094 m guided).
local TIE = 1.0
local function legalAlong(r, fwd)
  local e = r.e
  local a, b = e.pts[r.k], e.pts[r.k + 1]
  local towardB = ((b.x - a.x) * fwd.x + (b.z - a.z) * fwd.z) >= 0
  return (towardB and e.ab) or (not towardB and e.ba) or not opts.oneWay
end
local function locate(p, prefer, keep, near, fwd, tie)
  local t0 = os.clock()
  local g = graph()
  local best, pref = nil, nil
  local all = fwd and {} or nil
  local cx, cz = math.floor(p.x / CELL), math.floor(p.z / CELL)
  for dx = -1, 1 do
    for dz = -1, 1 do
      local cell = g.grid[(cx + dx) * 100000 + cz + dz]
      for i = 1, cell and #cell or 0, 2 do
        local e = cell[i]
        local r = onSeg(e, cell[i + 1], p)
        if not best or r.score < best.score then best = r end
        if prefer and e == prefer and (not pref or r.score < pref.score) then pref = r end
        if all then all[#all + 1] = r end
      end
    end
  end
  if (not best or best.score > CELL) and not near then
    -- (nothing within a cell: the long way round, every segment)
    for _, e in ipairs(g.edges) do
      for k = 1, #e.pts - 1 do
        local r = onSeg(e, k, p)
        if not best or r.score < best.score then best = r end
      end
    end
  end
  if pref and best and pref.score <= best.score + (keep or 0) then best = pref end
  -- (after the kept road too: it may be the other way's road of a pair)
  if all and best and not legalAlong(best, fwd) then
    local alt = nil
    for _, r in ipairs(all) do
      if r.e ~= best.e and r.score <= best.score + (tie or TIE) and legalAlong(r, fwd) and (not alt or r.score < alt.score) then alt = r end
    end
    if alt then best = alt; stats.ties = (stats.ties or 0) + 1 end
  end
  stats.locates = stats.locates + 1
  stats.locateMs = stats.locateMs + (os.clock() - t0) * 1000
  return best
end

-------------------------------------------------------------------------------
-- a small binary heap of { d, id }
-------------------------------------------------------------------------------
local function hpush(h, d, id)
  local n = #h + 1
  h[n] = { d, id }
  while n > 1 do
    local p = n // 2
    if h[p][1] <= h[n][1] then break end
    h[p], h[n] = h[n], h[p]
    n = p
  end
end
local function hpop(h)
  local n = #h
  if n == 0 then return nil end
  local top = h[1]
  h[1] = h[n]
  h[n] = nil
  n = n - 1
  local i = 1
  while true do
    local l, r, m = 2 * i, 2 * i + 1, i
    if l <= n and h[l][1] < h[m][1] then m = l end
    if r <= n and h[r][1] < h[m][1] then m = r end
    if m == i then break end
    h[i], h[m] = h[m], h[i]
    i = m
  end
  return top[1], top[2]
end

-------------------------------------------------------------------------------
-- distances (the jobs' pay)
-------------------------------------------------------------------------------
-- the shortest way between two points along the roads: metres, and a
-- table with how it was found; nil when there's no graph or no way (then
-- the caller uses the straight line). With one-way streets counted and no
-- legal way (a dead end of one-way streets), the way ignoring them.
local function distanceOnce(p, q, fwd)
  local g = graph()
  if #g.edges == 0 then return nil, { why = "no road graph" } end
  local lp, lq = locate(p, nil, nil, nil, fwd), locate(q)
  if not (lp and lq) then return nil, { why = "not near a road" } end
  local hops = lp.off + lq.off
  local e1, e2 = lp.e, lq.e
  -- the same road: along it, the way it may be driven (or round by the
  -- junctions, below, if shorter)
  local same = nil
  if e1 == e2 then
    if lq.s >= lp.s and (e1.ab or not opts.oneWay) then same = lq.s - lp.s end
    if lq.s <= lp.s and (e1.ba or not opts.oneWay) then same = lp.s - lq.s end
  end
  -- Dijkstra over the nodes from p's edge's two ends
  local dist, done, h = {}, {}, {}
  local function seed(id, d) if d < (dist[id] or 1e18) then dist[id] = d; hpush(h, d, id) end end
  if e1.ba or not opts.oneWay then seed(e1.a.id, lp.s + e1.ea) end
  if e1.ab or not opts.oneWay then seed(e1.b.id, (e1.len - lp.s) + e1.eb) end
  -- into q's edge from its A end (driving A to B) or its B end
  local goalA = (e2.ab or not opts.oneWay) and e2.a.id or nil
  local goalB = (e2.ba or not opts.oneWay) and e2.b.id or nil
  local toA, toB = lq.s + e2.ea, (e2.len - lq.s) + e2.eb
  local best = same or 1e18
  local visited = 0
  while true do
    local du, u = hpop(h)
    if not u or du >= best then break end
    if not done[u] then
      done[u] = true
      visited = visited + 1
      if u == goalA then best = math.min(best, du + toA) end
      if u == goalB then best = math.min(best, du + toB) end
      for _, o in ipairs(g.nodes[u].out) do
        if legal(o) and not done[o.to.id] then seed(o.to.id, du + o.w) end
      end
    end
  end
  if best >= 1e18 then return nil, { why = "no way between them", visited = visited } end
  return best + hops, { visited = visited, same = same ~= nil, hops = hops, fromPath = e1.id, toPath = e2.id,
                        oneWay = opts.oneWay }
end

-- fwd: the way you face at p (R.carHeading()), for a road shared by both
-- ways of a one-way pair; nil: the nearest road
function R.distance(p, q, fwd)
  local ok, d, info = pcall(function()
    local d, info = distanceOnce(p, q, fwd)
    if not d and opts.oneWay and info and info.why == "no way between them" then
      -- (no legal way: as if every street were two-way, said so)
      opts.oneWay = false
      local ok2, d2, info2 = pcall(distanceOnce, p, q, fwd)
      opts.oneWay = true
      if ok2 and d2 then info2.oneWayIgnored = true; return d2, info2 end
    end
    return d, info
  end)
  stats.routes = stats.routes + 1
  if not ok then
    stats.fallbacks = stats.fallbacks + 1
    return nil, { why = "error: " .. tostring(d) }
  end
  if not d then stats.fallbacks = stats.fallbacks + 1 end
  return d, info
end

-- the road distance, or the straight line when there's none: metres, and
-- "road" / "straight"
function R.distanceOr(p, q)
  local d, info = R.distance(p, q)
  if d then return d, "road", info end
  return flat(p, q), "straight", info
end

-------------------------------------------------------------------------------
-- routes to one point (route.lua): a tree of the shortest legal ways to it
-------------------------------------------------------------------------------
-- R.tree(q): Dijkstra backwards from q: for every node the distance to q
-- (D) and the step to take (nxt: an out entry, or "goal": into q's edge
-- from there). One search per destination; any position is then routed
-- from its edge's ends (R.from) without searching again.
function R.tree(q)
  local t0 = os.clock()
  local g = graph()
  if #g.edges == 0 then return nil end
  local lq = locate(q)
  if not lq then return nil end
  local e2 = lq.e
  local T = { q = q, lq = lq, D = {}, nxt = {}, oneWay = opts.oneWay }
  local D, nxt, done, h = T.D, T.nxt, {}, {}
  local function seed(id, d, step) if d < (D[id] or 1e18) then D[id] = d; nxt[id] = step; hpush(h, d, id) end end
  if e2.ab or not opts.oneWay then seed(e2.a.id, lq.s + e2.ea + lq.off, "goal") end
  if e2.ba or not opts.oneWay then seed(e2.b.id, (e2.len - lq.s) + e2.eb + lq.off, "goal") end
  local n = 0
  while true do
    local du, u = hpop(h)
    if not u then break end
    if not done[u] then
      done[u] = true
      n = n + 1
      -- every way into u: its start node can go on to u
      for _, o in ipairs(g.nodes[u].inn) do
        if legal(o) and not done[o.from.id] then seed(o.from.id, du + o.w, o) end
      end
    end
  end
  T.reached = n
  T.ms = (os.clock() - t0) * 1000
  stats.trees = stats.trees + 1
  stats.treeMs = stats.treeMs + T.ms
  return T
end

-- From p (heading fwd, a flat unit vector or nil) along tree T: the best
-- way on from p's edge. Returns { at = locate result, first = { node,
-- dist (m to it), back (true: the way the car isn't facing) }, total (m to
-- q), steps = { out entries from that node on }, direct = true when q is
-- straight along p's own edge }, or nil. uturn: m added to a way that
-- starts behind the car; prefer / keep: locate's hysteresis. legalOnly
-- (play-test 22): a way up a one-way street the wrong way counts only when
-- there's no legal one (else, with only 2 x uturn added, it won whenever it
-- was 120 m+ shorter: "Turn round" on a one-way street driven the legal
-- way, and a distance other than the one R.distance pays by).
function R.from(T, p, fwd, uturn, prefer, keep, legalOnly)
  if not T then return nil end
  -- (guidance: London's overlapping paths round a square run up to ~13 m
  -- apart; on the other way's path you'd be told to turn round, job_route)
  local at = locate(p, prefer, keep, true, fwd, legalOnly and (tonumber(legalOnly) or 8) or nil)
  if not at then return nil end
  local e = at.e
  -- the edge's direction where p is (A to B)
  local a, b = e.pts[at.k], e.pts[at.k + 1]
  local u = unitFlat(b.x - a.x, b.z - a.z)
  local facesB = fwd and (fwd.x * u.x + fwd.z * u.z) or 0
  local function cost(towardB)
    if fwd and math.abs(facesB) > 0.3 and ((facesB > 0) ~= towardB) then return uturn or 0, true end
    return 0, false
  end
  local cands = {}
  local lq = T.lq
  if e == lq.e then
    for _, towardB in ipairs({ true, false }) do
      local okDir = (towardB and (e.ab or not T.oneWay)) or (not towardB and (e.ba or not T.oneWay))
      if okDir and ((towardB and lq.s >= at.s) or (not towardB and lq.s <= at.s)) then
        local pen, back = cost(towardB)
        cands[#cands + 1] = { d = math.abs(lq.s - at.s) + lq.off, pen = pen, back = back, direct = true, towardB = towardB }
      end
    end
  end
  -- (on a one-way street the wrong way round: still routed, as if you'd
  -- turn; with legalOnly only when no legal way is left)
  for _, towardB in ipairs({ true, false }) do
    local node = towardB and e.b or e.a
    local dn = T.D[node.id]
    if dn then
      local along = towardB and (e.len - at.s + e.eb) or (at.s + e.ea)
      local pen, back = cost(towardB)
      local wrong = T.oneWay and not (towardB and e.ab or (not towardB and e.ba))
      if wrong then pen = pen + (uturn or 0) end
      cands[#cands + 1] = { d = along + dn, pen = pen, back = back, node = node, dist = along, wrong = wrong, towardB = towardB }
    end
  end
  local anyLegal = false
  for _, c in ipairs(cands) do if not c.wrong then anyLegal = true end end
  local best = nil
  for _, c in ipairs(cands) do
    if not (legalOnly and anyLegal and c.wrong) and (not best or c.d + c.pen < best.d + best.pen) then best = c end
  end
  if not best then return nil end
  -- (way: the flat unit direction you go along p's edge, where p is)
  local way = best.towardB and u or v(-u.x, 0, -u.z)
  local r = { at = at, total = best.d + at.off, back = best.back, wrong = best.wrong, direct = best.direct, steps = {}, way = way }
  if best.node then
    r.first = { node = best.node, dist = best.dist, towardB = best.node == e.b }
    -- the steps on from there (out entries), until the one into q's edge
    local node, guard = best.node, 0
    while guard < 200 do
      guard = guard + 1
      local s = T.nxt[node.id]
      if s == nil or s == "goal" then break end
      r.steps[#r.steps + 1] = s
      node = s.to
    end
  end
  return r
end

function R.reset() G = nil end
-- the player car's flat heading (the jobs' pay distances), or nil
function R.carHeading()
  local ok, f = pcall(function()
    local back = Player.Car.Instance:GetMatrix():GetRow(2)
    local l = math.sqrt(back.x * back.x + back.z * back.z)
    if l < 1e-4 then return nil end
    return v(-back.x / l, 0, -back.z / l)
  end)
  return ok and f or nil
end
-- options: { oneWay = true / false } (jobs.lua, from config roadOneWay)
function R.configure(o)
  if o and o.oneWay ~= nil then opts.oneWay = o.oneWay and true or false end
end
function R.graph() return graph() end
function R.locate(p, prefer, keep) return locate(p, prefer, keep) end
function R.stats()
  local g = G
  return { builds = stats.builds, routes = stats.routes, fallbacks = stats.fallbacks, ms = stats.ms,
           edges = g and #g.edges or 0, skipped = g and g.skipped or 0, oneWay = g and g.oneWay or 0, segs = g and g.segs or 0,
           trees = stats.trees, treeMs = stats.treeMs, locates = stats.locates, locateMs = stats.locateMs,
           oneWayOn = opts.oneWay }
end

return R
