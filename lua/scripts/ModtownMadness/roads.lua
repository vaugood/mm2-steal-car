-- Modtown Madness 2: distances along the road graph (job-types branch).
--
-- The AI map's roads as a graph, as the chase autopilot reads them
-- (ModtownAutotest/chase.lua): every aiPath with two aiIntersections
-- (GetIntersection(0/1)) is an edge, its centre line (GetCenterVertex) its
-- shape and length; the intersections are the nodes. A point is put on
-- the nearest edge (projected onto its centre line); the route between
-- two points is the shortest way along the edges (Dijkstra), from where
-- each point sits on its edge, plus the hops from the points to their
-- edges. Every path counts as driveable both ways (one-way streets are not
-- told apart: the AI map's lane counts per side would say which, but not
-- which way side 0 runs; see PLAN.md "More job types").
--
-- Built lazily once per level (R.reset at each level start); about 600
-- paths, a few ms. Used by the jobs (taxi.lua, delivery.lua, getaway.lua)
-- to pay by the road distance rather than the straight line.

local R = {}

local G = nil       -- { nodes = { [id] = { id, c, out = { { e, to } } } }, edges = { { id, a, b, pts, cum, len } } }
local stats = { builds = 0, routes = 0, fallbacks = 0, ms = 0 }

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function build()
  local t0 = os.clock()
  G = { nodes = {}, edges = {}, skipped = 0 }
  for i = 0, AIMAP.NumIntersections - 1 do
    local I = AIMAP:Intersection(i)
    if I then
      local c = I.Center
      G.nodes[i] = { id = i, c = v(c.x, c.y, c.z), out = {} }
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
      -- the points run from A to B
      if flat(pts[1], A.c) > flat(pts[n], A.c) then A, B = B, A end
      local cum = { 0 }
      for k = 2, n do cum[k] = cum[k - 1] + flat(pts[k], pts[k - 1]) end
      -- (the hop from each node's centre to the path's ends: the crossing)
      local ea, eb = flat(A.c, pts[1]), flat(pts[n], B.c)
      local e = { id = i, a = A, b = B, pts = pts, cum = cum, len = cum[n], ea = ea, eb = eb }
      G.edges[#G.edges + 1] = e
      A.out[#A.out + 1] = { e = e, to = B, w = ea + cum[n] + eb }
      B.out[#B.out + 1] = { e = e, to = A, w = ea + cum[n] + eb }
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

-- p on the nearest edge: { e, s (m along it from its A end), off (m from p) }
local function locate(p)
  local best = nil
  for _, e in ipairs(graph().edges) do
    local pts = e.pts
    for k = 1, #pts - 1 do
      local a, b = pts[k], pts[k + 1]
      local dx, dz = b.x - a.x, b.z - a.z
      local l2 = dx * dx + dz * dz
      local t = 0
      if l2 > 1e-6 then t = math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l2)) end
      local qx, qz = a.x + dx * t, a.z + dz * t
      local d = math.sqrt((p.x - qx) ^ 2 + (p.z - qz) ^ 2)
      -- (a point between two levels of road, e.g. under a bridge: the one at its height)
      local dy = math.abs(p.y - (a.y + (b.y - a.y) * t))
      local score = d + (dy > 6 and dy * 2 or 0)
      if not best or score < best.score then
        best = { e = e, s = e.cum[k] + math.sqrt(l2) * t, off = d, score = score }
      end
    end
  end
  return best
end

-- the shortest way between two points along the roads: metres, and a
-- table with how it was found; nil when there's no graph or no way (then
-- the caller uses the straight line)
function R.distance(p, q)
  local ok, d, info = pcall(function()
    local g = graph()
    if #g.edges == 0 then return nil, { why = "no road graph" } end
    local lp, lq = locate(p), locate(q)
    if not (lp and lq) then return nil, { why = "not near a road" } end
    local hops = lp.off + lq.off
    -- the same road: along it (or round by the junctions, below, if shorter)
    local same = lp.e == lq.e and math.abs(lp.s - lq.s) or nil
    -- Dijkstra over the nodes from p's edge's two ends
    local dist, done = {}, {}
    local e1 = lp.e
    dist[e1.a.id] = lp.s + e1.ea
    dist[e1.b.id] = (e1.len - lp.s) + e1.eb
    if e1.a == e1.b then dist[e1.a.id] = math.min(lp.s + e1.ea, e1.len - lp.s + e1.eb) end
    local e2 = lq.e
    local goalA, goalB = e2.a.id, e2.b.id
    local toA, toB = lq.s + e2.ea, (e2.len - lq.s) + e2.eb
    local best = same or 1e18
    local visited = 0
    while true do
      -- the nearest open node (a linear scan: a few hundred nodes)
      local u, du = nil, 1e18
      for id, d0 in pairs(dist) do
        if not done[id] and d0 < du then u, du = id, d0 end
      end
      if not u or du >= best then break end
      done[u] = true
      visited = visited + 1
      if u == goalA then best = math.min(best, du + toA) end
      if u == goalB then best = math.min(best, du + toB) end
      for _, o in ipairs(g.nodes[u].out) do
        local nd = du + o.w
        if not done[o.to.id] and nd < (dist[o.to.id] or 1e18) then dist[o.to.id] = nd end
      end
    end
    if best >= 1e18 then return nil, { why = "no way between them", visited = visited } end
    return best + hops, { visited = visited, same = same ~= nil, hops = hops, fromPath = e1.id, toPath = e2.id }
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

function R.reset() G = nil end
function R.stats()
  local g = G
  return { builds = stats.builds, routes = stats.routes, fallbacks = stats.fallbacks, ms = stats.ms,
           edges = g and #g.edges or 0, skipped = g and g.skipped or 0 }
end

return R
