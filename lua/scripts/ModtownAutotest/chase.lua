-- Modtown Madness 2 autotest: a real chase at 1-5 stars, driven by an
-- autopilot with real keys.
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   stars_run [to=<stars>[_noram][_nocap][_old][_nosight][_seed<n>][_kick|_warp]]
--       4 stars (to=1..5 for others) and the cops come; once the first one
--       is within 120 m, drive away with real keys (UP / DOWN / LEFT /
--       RIGHT): the autopilot below drives the AI map's road graph like a
--       person escaping (see "the autopilot"). Up to 150 s. Logs a CHASE
--       line every second (stars, the escape count against the escape time,
--       nearest chasing cop, speed and target speed, steering, damage),
--       every cop contact (CONTACT: jolt, who drove at whom, damage, how
--       far the car was thrown off its line in 1 s, spin) and every other
--       bump (BUMP: traffic or wall). RESULT lines: how it ended (lost them
--       / busted / still wanted, and when), time beyond the escape
--       distance, contacts, damage; the autopilot's own record (legs,
--       stuck / backed out, new routes, time off the route, walls and
--       traffic hit, key lag); sanity. FAILs only on a flip (roof below the
--       horizon for 1 s+), a launch (8 m/s+ upwards off the car's own
--       heading, or 2 m+ higher in the air than its take-off speed
--       explains) or a teleport (a jump in position no speed explains):
--       ramming has to stay sane; cresting sf's hills is none of these.
--       Whether escaping is possible is read off the RESULT.
--       _noram: copRamFrom off (cops brake and box in as at 1-3 stars),
--       for comparison; _nocap: copChaseOver off (the game's own chase,
--       rubber band and all, while you drive away); _old: the chase tuning
--       before escape-tuning (no car sight, calm count reset, old alert
--       ranges / caps / bust and escape scales); _nosight: carSight off.
--       _hard: brakes late, faster into corners, the handbrake into sharp
--       ones (feel: compare cfg=driveFeel:true with false).
--       _seed<n>: the autopilot's random seed (default: the clock; logged).
--       _close: a chase already under way: the car is put on its road
--       facing the longer way along it, and the two nearest chasing cops
--       are put 25 / 38 m behind it on that road, facing it, in sight; car
--       and cops start at 15 m/s (see closeStart). Without it the chase
--       starts once a cop comes within 120 m (sf: ~100 m off, unseen).
--       Controls for the sanity check, must FAIL: _kick (the car is given
--       12 m/s upwards 10 s in), _warp (moved 40 m ahead 10 s in).
--       Shots run_start, run_<n> every 20 s, run_end.
--
-- Keys reach the game 30-100 ms after the KEYS line (run.ps1 polls the log
-- every 30 ms); the autopilot checks with ioKeyboard.GetKey that a key
-- change has landed before it makes the next steering change, and logs
-- the lag it saw.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function unit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return v(0, 0, 0), 0 end
  return v(a.x / l, 0, a.z / l), l
end
local function fdot(a, b) return a.x * b.x + a.z * b.z end

-------------------------------------------------------------------------------
-- the road graph: AI map intersections (nodes) and paths (edges)
-------------------------------------------------------------------------------
-- Every aiPath runs between two aiIntersections (GetIntersection(0/1));
-- its centre line (GetCenterVertex) goes from one stop line to the other.
-- Width is the whole road. Paths are driven both ways.
local G
local MEDIAN_MIN = 3.2 -- m from the centre line to both inner lanes: a road with a median...
-- ...and no more than this share of the road's half width: London's AI map
-- puts the inner lanes 6-10 m off the centre of its wide roads (half width
-- 12-16 m, share 0.43-0.63) with no median there, and driving those lanes
-- hit the kerbside walls at 6-12 m off the centre (3-star wall hits 0-2 ->
-- 3-8 a run); sf's real medians (paths 258/259/304) are 5 m on 17.5-22.5 m
local MEDIAN_SHARE = 0.35
local function buildGraph(T)
  G = { nodes = {}, edges = {}, n = 0 }
  for i = 0, AIMAP.NumIntersections - 1 do
    local I = AIMAP:Intersection(i)
    if I then
      local c = I.Center
      G.nodes[i] = { id = i, c = v(c.x, c.y, c.z), out = {} }
      G.n = G.n + 1
    end
  end
  local skipped, flipped = 0, 0
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    local ia = n >= 2 and path:GetIntersection(0) or nil
    local ib = n >= 2 and path:GetIntersection(1) or nil
    local A, B = ia and G.nodes[ia.ID], ib and G.nodes[ib.ID]
    if A and B then
      local pts = {}
      for s = 0, n - 1 do
        local q = path:GetCenterVertex(s)
        pts[#pts + 1] = v(q.x, q.y, q.z)
      end
      -- the points run from A to B
      if flat(pts[1], A.c) > flat(pts[n], A.c) then A, B = B, A; flipped = flipped + 1 end
      local len = 0
      for k = 2, n do len = len + flat(pts[k], pts[k - 1]) end
      -- its sharpest bend between two points ~10 m apart (radians): sf's
      -- path 389 winds 1.6 km round the waterfront piers, 6 m wide, with
      -- bends the car can't take and walls in them
      local bend = 0
      for k = 2, n - 1 do
        local a, b = k - 1, k + 1
        while a > 1 and flat(pts[a], pts[k]) < 5 do a = a - 1 end
        while b < n and flat(pts[b], pts[k]) < 5 do b = b + 1 end
        local u1, u2 = unit(pts[k] - pts[a]), unit(pts[b] - pts[k])
        bend = math.max(bend, math.acos(math.max(-1, math.min(1, fdot(u1, u2)))))
      end
      local okF, fl = pcall(function() return path.Flags end)
      -- a median: the inner lanes of both sides well off the centre line
      -- (lanes run from the centre out; an undivided road's inner lane
      -- centres are ~2 m off it). Its centre line is no place to drive:
      -- sf's path 259 has posts or trees down it every ~20 m
      local med = 0
      pcall(function()
        local mid = math.floor(n / 2)
        local c = path:GetCenterVertex(mid)
        local d = {}
        for side = 0, 1 do
          if path:GetLaneCount(side) > 0 then
            local lv = path:GetLaneVertex(mid, 0, side)
            d[#d + 1] = math.sqrt((lv.x - c.x) ^ 2 + (lv.z - c.z) ^ 2)
          end
        end
        local inner = #d == 2 and math.min(d[1], d[2]) or 0
        if inner > MEDIAN_MIN and inner <= MEDIAN_SHARE * (path.Width or 8) / 2 then med = inner end
      end)
      local e = { id = i, a = A, b = B, pts = pts, len = len, hw = math.max(3, (path.Width or 8) / 2), bend = bend,
                  fl = okF and fl or 0, med = med }
      G.edges[#G.edges + 1] = e
      A.out[#A.out + 1] = { e = e, dir = 1, to = B }
      B.out[#B.out + 1] = { e = e, dir = -1, to = A }
    else
      skipped = skipped + 1
    end
  end
  local winding, medians = 0, 0
  local flags = {}
  for _, e in ipairs(G.edges) do
    if e.bend > 1.2 then winding = winding + 1 end
    if e.med > 0 then medians = medians + 1 end
    flags[e.fl] = (flags[e.fl] or 0) + 1
  end
  local fs = {}
  for f, c in pairs(flags) do fs[#fs + 1] = string.format("%d:%d", f, c) end
  table.sort(fs)
  T.log("autopilot: path flags (value:count) %s", table.concat(fs, " "))
  T.log("autopilot: road graph %d intersections, %d paths (%d without two intersections, %d listed B to A, %d with a bend over 70 deg, %d with a median)",
        G.n, #G.edges, skipped, flipped, winding, medians)
end

-- a leg's points in driving order
local function legPts(leg)
  local pts, out = leg.e.pts, {}
  if leg.dir == 1 then
    for k = 1, #pts do out[k] = pts[k] end
  else
    for k = #pts, 1, -1 do out[#out + 1] = pts[k] end
  end
  return out
end

-- the edge nearest p (within 6 m of its height), its segment, and the way
-- along it that fwd points; prefer = -1 asks for the other way
local function localize(p, fwd)
  local best
  for _, e in ipairs(G.edges) do
    local pts = e.pts
    for k = 1, #pts - 1 do
      local a, b = pts[k], pts[k + 1]
      local u, len = unit(b - a)
      if len > 0.3 and math.abs(p.y - a.y) < 6 then
        local along = math.max(0, math.min(len, (p.x - a.x) * u.x + (p.z - a.z) * u.z))
        local q = a + u * along
        local off = flat(p, q)
        local c = fdot(u, fwd)
        local score = math.max(0, off - e.hw) * 2 + off * 0.3 + (1 - math.abs(c)) * 4
        if not best or score < best.score then
          best = { e = e, k = k, dir = c >= 0 and 1 or -1, off = off, score = score }
        end
      end
    end
  end
  return best
end

-- p projected onto segment k of edge e
local function onSegment(e, k, p)
  local a, b = e.pts[k], e.pts[k + 1]
  local u, len = unit(b - a)
  local along = math.max(0, math.min(len, (p.x - a.x) * u.x + (p.z - a.z) * u.z))
  return v(a.x + u.x * along, a.y + (b.y - a.y) * (len > 0 and along / len or 0), a.z + u.z * along)
end

-- The point d m back along the road from q (on segment k of edge e, the car
-- driving `dir`), through intersections onto the path that carries on most
-- nearly straight. Returns the point, the way from there towards the car,
-- and that road's half width.
local function backAlong(e, k, dir, q, d)
  local pts = e.pts
  local chain = {}
  if dir == 1 then for j = k, 1, -1 do chain[#chain + 1] = pts[j] end
  else for j = k + 1, #pts do chain[#chain + 1] = pts[j] end end
  local node = dir == 1 and e.a or e.b
  local cur, left, lastU, hw = q, d, nil, e.hw
  for _ = 1, 6 do
    for _, p in ipairs(chain) do
      local u, seg = unit(p - cur)
      if seg > 0.01 then
        if seg >= left then
          local r = cur + u * left
          return v(r.x, cur.y + (p.y - cur.y) * left / seg, r.z), u * -1, hw
        end
        left, cur, lastU = left - seg, p, u
      end
    end
    -- on through the intersection
    local best, bs
    for _, opt in ipairs(node.out) do
      if opt.e ~= e then
        local lp = legPts(opt)
        local j = 2
        while j < #lp and flat(lp[j], lp[1]) < 10 do j = j + 1 end
        local s = lastU and fdot(lastU, unit(lp[j] - lp[1])) or 0
        if not bs or s > bs then best, bs = opt, s end
      end
    end
    if not best or (bs or 0) < 0.5 then break end
    e, node, hw = best.e, best.to, best.e.hw
    chain = legPts(best)
  end
  -- no road on: straight back
  local u = lastU or v(0, 0, 1)
  local r = cur + u * left
  return v(r.x, cur.y, r.z), u * -1, hw
end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function groundAt(p)
  local hit = PHYS:Collide(v(p.x, p.y + 4, p.z), v(p.x, p.y - 6, p.z))
  return hit and hit.Point.y or nil
end

-------------------------------------------------------------------------------
-- the autopilot
-------------------------------------------------------------------------------
-- Drives like a person escaping, with real keys only:
--   * route: legs along the road graph, chosen at each intersection two legs
--     ahead (away from chasing cops, no U-turns or dead ends, turning off
--     while a cop is close, roads not driven lately);
--   * steering: pure pursuit on the route (look-ahead grows with speed),
--     shifted sideways round traffic and cops in the way; the wanted
--     steering is tracked against the car's own steering (vehCarSim.
--     Steering), and a key change isn't followed by another until the game
--     has seen it (ioKeyboard.GetKey), so the runner's key lag doesn't make
--     it overshoot;
--   * speed: full throttle up to vmax, braking early enough for the
--     sharpest bend ahead (bends measured over 20 m of route);
--   * recovery: stuck (throttle held, under 2 m/s for 0.9 s) or facing
--     well off the route at low speed: back up 0.6-1.6 s steering so the
--     nose swings towards the route, then on; stuck three times in the same
--     spot: a new route the other way. Off the route (over the road's edge
--     + 6 m for 1.5 s, e.g. thrown by a cop): a new route from the nearest
--     road.
local ap
local BRAKE = 6.0        -- m/s^2 the speed plan counts on
local ACT_LAG = 0.35     -- s: a key not seen by the game after this is taken as seen

local DIK = {}
local function dik(name)
  if DIK[name] == nil then
    local ok, val = pcall(function() return _G["DIK_" .. name] end)
    DIK[name] = ok and val or false
  end
  return DIK[name]
end
local function keySeen(name)
  local code = dik(name)
  if not code then return nil end
  local ok, down = pcall(ioKeyboard.GetKey, code)
  if not ok then return nil end
  return down and true or false
end

-- _turn: a driver who turns off the road at junctions (breaks the cops' line
-- of sight) instead of keeping straight on, once the nearest cop is 45 m+
-- behind (closer: straight on, to open the gap). Without it the autopilot
-- turns off only with a cop within 60 m and otherwise keeps straight on.
local turnMode = false
-- how the next legs are picked, from the chasing cops' distance: "turn"
-- (off the road, out of sight) or "straight" (keep the speed)
local function legMode(cops, here)
  local near = math.huge
  for _, cp in ipairs(cops) do near = math.min(near, flat(cp, here)) end
  if turnMode then return near > 45 and "turn" or "straight" end
  return near < 60 and "turn" or "straight"
end
local function apKey(name, down)
  if (ap.keys[name] or false) == down then return end
  ap.keys[name] = down
  ap.sent[name] = { at = os.clock(), down = down }
  T.log("KEYS %s %s", down and "down" or "up", name)
end

-- true while a change of this key hasn't reached the game yet
local function inFlight(name)
  local s = ap.sent[name]
  if not s or s.seen then return false end
  local now = os.clock()
  local seen = keySeen(name)
  if seen == s.down then
    s.seen = true
    ap.lag[#ap.lag + 1] = now - s.at
    return false
  end
  if now - s.at > ACT_LAG then s.seen = true; ap.lagLost = ap.lagLost + 1; return false end
  return true
end

-- the route polyline
local function polyReset(here, hw, med)
  ap.poly, ap.cum, ap.hws, ap.meds, ap.i, ap.s = { here }, { 0 }, { hw }, { med or 0 }, 1, 0
end
local function polyAdd(p, hw, med)
  local n = #ap.poly
  local d = flat(p, ap.poly[n])
  if d < 0.5 then return end
  ap.poly[n + 1] = p
  ap.cum[n + 1] = ap.cum[n] + d
  ap.hws[n + 1] = hw
  ap.meds[n + 1] = med or 0
end
-- half width of the road the car is on
local function hwHere() return ap.hws[math.min(#ap.hws, ap.i + 1)] or 6 end
-- the median's half width where the car is (0: none)
local function medHere() return ap.meds[math.min(#ap.meds, ap.i + 1)] or 0 end

local function polyEnd() return ap.cum[#ap.cum] end

-- point and direction `s` m along the route
local function polyAt(s)
  local poly, cum = ap.poly, ap.cum
  local n = #poly
  if n < 2 then return poly[1], ap.startDir end
  if s <= 0 then return poly[1], unit(poly[2] - poly[1]) end
  if s >= cum[n] then return poly[n], unit(poly[n] - poly[n - 1]) end
  local lo, hi = 1, n
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if cum[mid] <= s then lo = mid else hi = mid end
  end
  local u = unit(poly[hi] - poly[lo])
  return poly[lo] + u * (s - cum[lo]), u
end

-- the car's place on the route: arc length and signed sideways offset (+ right)
local function polyProject(here)
  local poly, cum = ap.poly, ap.cum
  local best, bs, bl, bi
  for k = math.max(1, ap.i - 2), math.min(#poly - 1, ap.i + 25) do
    local a, b = poly[k], poly[k + 1]
    local u, len = unit(b - a)
    if len > 0.01 then
      local along = math.max(0, math.min(len, (here.x - a.x) * u.x + (here.z - a.z) * u.z))
      local q = a + u * along
      local d = flat(here, q)
      if not best or d < best then
        best, bs, bi = d, cum[k] + along, k
        bl = (here.x - a.x) * -u.z + (here.z - a.z) * u.x  -- + to the right of the route
      end
    end
  end
  if bi then ap.i, ap.s, ap.lat, ap.dist = bi, bs, bl, best end
end

local function chasers()
  local list = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      list[#list + 1] = cop.Car.Instance:GetMatrix():GetRow(3)
    end
  end
  return list
end

-- how good it is to take `opt` (an out entry) at the end of a leg heading inDir
local function optScore(opt, inDir, prevEdge, cops, chased)
  local pts = legPts(opt)
  local n = #pts
  -- the leg's first heading, ~10 m in (stop line to stop line)
  local k = 2
  while k < n and flat(pts[k], pts[1]) < 10 do k = k + 1 end
  local d0 = unit(pts[k] - pts[1])
  local c = math.max(-1, math.min(1, fdot(inDir, d0)))
  local turn = math.acos(c)
  local s = 0
  if opt.e == prevEdge then s = s - 6 end                  -- straight back
  if #opt.to.out <= 1 then s = s - 3 end                   -- dead end
  if turn > 2.2 then s = s - 2.5 end                       -- hairpin
  -- a cop close behind: turn off (out of sight); else straight on and
  -- keep the speed (turning at every junction kept London's cops 30 m
  -- behind a car doing 8-10 m/s)
  if chased == "turn" then
    if turnMode then s = s + 1.2 * math.sin(turn) else s = s + 0.6 * math.sin(turn) + 0.2 * c end
  else s = s + 0.8 * c end
  if opt.e.len < 15 then s = s - 0.3 end
  -- main roads: a narrow road that winds sharply is where it crashes
  if opt.e.bend > 1.2 then s = s - 3 elseif opt.e.bend > 0.8 then s = s - 1 end
  if opt.e.hw < 4 then s = s - 0.5 end
  -- a long single-lane path (6 m wide or less) isn't a road to flee along:
  -- London's path 592 (345 m, half width 3) runs round Trafalgar Square's
  -- paved plaza, where _turn left the road and wedged against its wall
  if opt.e.hw <= 3 and opt.e.len > 100 then s = s - 3 end
  -- and a short one is a tight link between two 90-degree turns: London's
  -- paths 250 (4 m) and 252 (32 m) near (766, 338), in a sunken road with
  -- walls, where _turn wedged (low-star-balance)
  if opt.e.hw <= 3 and opt.e.len <= 100 then s = s - 1.5 end
  s = s - 0.8 * (ap.visits[opt.e.id] or 0)
  -- where it got stuck or hit a wall hard before: not that way again
  for _, b in ipairs(ap.badSpots) do
    for j = 1, n, math.max(1, math.floor(n / 8)) do
      if flat(b, pts[j]) < 20 then s = s - 2; break end
    end
  end
  -- cops: none on the leg, and its far end away from them
  local endP = pts[n]
  local nearestEnd = 400
  for _, cp in ipairs(cops) do
    nearestEnd = math.min(nearestEnd, flat(cp, endP))
    for j = 1, n, math.max(1, math.floor(n / 6)) do
      if flat(cp, pts[j]) < 18 then s = s - 2.5; break end
    end
  end
  s = s + nearestEnd / 200
  return s + math.random() * 0.4, turn
end

-- routes.lua (job_route): picks the next leg itself (chooser(node, lastEdge,
-- inDir) -> an out entry of node, or nil for the autopilot's own pick)
local chooser = nil
-- m of route kept planned ahead (routes.lua shortens it: a leg chosen 160 m
-- ahead was chosen before the guidance covered that junction)
local lookahead = 160

-- appends the best next leg at the route's end node
local function extendRoute(cops, chased)
  local last = ap.legs[#ap.legs]
  local node = last.to
  local poly = ap.poly
  local n = #poly
  local inDir = n >= 2 and unit(poly[n] - poly[n - 1]) or ap.startDir
  local best, bestScore, bestTurn
  local picked = chooser and chooser(node, last.e, inDir) or nil
  if picked then
    local pts = legPts(picked)
    local k = 2
    while k < #pts and flat(pts[k], pts[1]) < 10 do k = k + 1 end
    best, bestScore, bestTurn = picked, 0, math.acos(math.max(-1, math.min(1, fdot(inDir, unit(pts[k] - pts[1])))))
  end
  for _, opt in ipairs(picked and {} or node.out) do
    local s, turn = optScore(opt, inDir, last.e, cops, chased)
    -- one more leg ahead, at half weight
    local pts = legPts(opt)
    local nd = unit(pts[#pts] - pts[math.max(1, #pts - 1)])
    local s2
    for _, opt2 in ipairs(opt.to.out) do
      local x = optScore(opt2, nd, opt.e, cops, chased)
      if not s2 or x > s2 then s2 = x end
    end
    s = s + 0.5 * (s2 or -3)
    if not bestScore or s > bestScore then best, bestScore, bestTurn = opt, s, turn end
  end
  if not best then return false end
  if best.e == last.e then ap.deadEnds = ap.deadEnds + 1 end
  ap.legs[#ap.legs + 1] = { e = best.e, dir = best.dir, to = best.to }
  ap.visits[best.e.id] = (ap.visits[best.e.id] or 0) + 1
  ap.junctions = ap.junctions + 1
  if bestTurn > 0.6 then ap.turns = ap.turns + 1 end
  local lp = legPts(best)
  -- across the intersection: by its centre when the legs' ends are far
  -- apart (a straight line between them can cut through a building)
  local gap = flat(ap.poly[#ap.poly], lp[1])
  if gap > 12 and #ap.poly >= 2 then
    local c = node.c
    local e1, e2 = ap.poly[#ap.poly], lp[1]
    local u, len = unit(e2 - e1)
    local off = math.abs((c.x - e1.x) * u.z - (c.z - e1.z) * u.x)
    if off > 3 then polyAdd(v(c.x, (e1.y + e2.y) / 2, c.z), best.e.hw, 0); ap.viaCentre = ap.viaCentre + 1 end
  end
  for _, p in ipairs(lp) do polyAdd(p, best.e.hw, best.e.med) end
  T.log("LEG path %d (%.0f m, half width %.1f, median %.1f, flags %d, sharpest bend %.0f deg) from node %d %s to node %d %s, turn %.0f deg, ends %.0f m apart, score %.2f of %d ways",
        best.e.id, best.e.len, best.e.hw, best.e.med, best.e.fl, math.deg(best.e.bend), node.id, T.vecStr(node.c), best.to.id, T.vecStr(best.to.c), math.deg(bestTurn), gap,
        bestScore, #node.out)
  return true
end

-- a new route from where the car is; back = start the other way
local function newRoute(T, why, back)
  local m = Player.Car.Instance:GetMatrix()
  local here = m:GetRow(3)
  local fwd = unit(m:GetRow(2) * -1)
  if back then fwd = fwd * -1 end
  local at = localize(here, fwd)
  if not at then T.log("autopilot: no road near %s (%s)", T.vecStr(here), why); return false end
  ap.startDir = fwd
  polyReset(here, at.e.hw, at.e.med)
  local leg = { e = at.e, dir = at.dir, to = at.dir == 1 and at.e.b or at.e.a }
  ap.legs = { leg }
  ap.visits[at.e.id] = (ap.visits[at.e.id] or 0) + 1
  local pts = at.e.pts
  -- (from the first point ahead of the car: the car may stand off the
  -- centre line, beside the segment's start)
  local function ahead(p) return fdot(p - here, fwd) > 3 end
  -- (none ahead: the car is past the leg's end, in its intersection; the
  -- next leg is picked from there, along the way the car faces)
  if at.dir == 1 then for k = at.k + 1, #pts do if ahead(pts[k]) then polyAdd(pts[k], at.e.hw, at.e.med) end end
  else for k = at.k, 1, -1 do if ahead(pts[k]) then polyAdd(pts[k], at.e.hw, at.e.med) end end end
  local cops = chasers()
  for _ = 1, 4 do
    if polyEnd() > lookahead then break end
    if not extendRoute(cops, legMode(cops, here)) then break end
  end
  ap.replans = ap.replans + 1
  T.log("autopilot: route (%s) from %s: path %d %s, %.1f m off its centre, %d legs, %.0f m", why, T.vecStr(here), at.e.id,
        at.dir == 1 and "A to B" or "B to A", at.off, #ap.legs, polyEnd())
  return true
end

-- target speed for the route ahead: vmax, or less for the bends to come
-- (a bend of phi over 20 m of route has a radius of about 20 / phi; the
-- car holds ALAT m/s^2 sideways)
local ALAT = 7.0
-- _hard: brakes late, takes corners half as fast again and pulls the
-- handbrake into the sharp ones (feel branch: driveFeel on against off).
-- Same rules for both but one: with driveFeel on it watches the steering
-- build up instead of pressing in pulses.
local hard = false
local function vTurn(phi) return math.max(hard and 13 or 8, math.sqrt((hard and 16 or ALAT) * 20 / phi)) end
local function speedPlan(speed, vmax)
  local lim, at = vmax, nil
  local horizon = speed * speed / (2 * (hard and 11 or BRAKE)) + 30
  local s0 = ap.s
  for d = 4, horizon, 3 do
    local _, d1 = polyAt(s0 + d - 10)
    local _, d2 = polyAt(s0 + d + 10)
    local phi = math.acos(math.max(-1, math.min(1, fdot(d1, d2))))
    if phi > 0.12 then
      -- (into a narrow road the turn is tighter: London's 7 m wide ones)
      local k = 1
      while k < #ap.cum and ap.cum[k] < s0 + d do k = k + 1 end
      local vt = vTurn(phi) * math.max(0.7, math.min(1, ((ap.hws[k] or 6) + 3) / 9))
      local allow = math.sqrt(vt * vt + 2 * (hard and 11 or BRAKE) * math.max(0, d - 8))
      if allow < lim then lim, at = allow, d end
    end
  end
  return lim, at
end

-- F.ap.daring(gap): past the next moving car ahead at that gap (m between the
-- bodies), the side that needs less steering and is free: the offset to
-- drive at till it's behind, or nil (missions3.lua, near misses on purpose)
local function daringOffset(obs, myV, room, base, probes)
  local now = os.clock()
  if ap.dare and now < ap.dare.till then return ap.dare.off end
  ap.dare = nil
  -- (the one that takes the least steering in the time there is; 3 m/s sideways at most)
  local best, o, bestK
  for _, c in ipairs(obs) do
    if c.half and c.ahead > 6 and c.closing > 8 and math.abs(myV - c.closing) > 2 then
      local time = c.ahead / c.closing
      for side = -1, 1, 2 do
        local off = c.lat + side * (Player.Car.CarSim.Size.x / 2 + c.half + ap.daring)
        local k = math.abs(off - (ap.lat or 0)) / math.max(0.1, time - 0.4) + time * 0.3
        local free = math.abs(off) <= room + 0.5 and math.abs(off - (ap.lat or 0)) < 3 * math.max(0, time - 0.4) + 0.6
        for _, x in ipairs(obs) do
          if x ~= c and x.ahead < c.ahead + 15 and math.abs(x.lat - off) < 2.2 then free = false end
        end
        for d, sh in pairs(probes) do if sh < c.ahead + 12 and math.abs(base + d - off) < 1.4 then free = false end end
        if free and (not best or k < bestK) then best, o, bestK = off, c, k end
      end
    end
  end
  -- (held till it's alongside: that near it isn't in the list any more)
  if best then ap.dared = { off = best, at = now } end
  if best and o.ahead < 10 then ap.dare = { off = best, till = now + (o.ahead + 4) / o.closing } end
  return best
end

-- sideways offsets from the route the autopilot may drive at (m, + right)
local OFFSETS = { 0, -1.8, 1.8, -3.6, 3.6, -5.4, 5.4, -7.2, 7.2 }

-- Fixed objects on the route (low-star-balance): rays along the route,
-- one per offset, at bonnet height, in short pieces (long probes can
-- overflow the city collision, lua-api-notes). sf's path 259 runs its
-- centre line along a median with posts/trees ~20 m apart (the car hit
-- (-110.6, -175.5), (-106, -155.6), (-101.3, -135.9)... at 22 m/s and
-- wedged there in most 3-5 star close runs); rays don't hit cars, so
-- traffic and cops are still handled by positions. Hits with an upward
-- normal are the road itself (a crest) and don't count. Returns
-- { [offset] = metres ahead of the car to the first hit } (nil: clear),
-- recomputed every PROBE_EVERY s.
local PROBE_EVERY = 0.1
local PROBE_STEP = 15     -- m per ray
local PROBE_HEIGHT = 0.7  -- m above the route's centre line
-- _noprobe: the old autopilot (no rays, no median lane, no remembered
-- objects), for comparison
local probeOff = false
-- the traffic's side of the road: +1 right (sf), -1 left (London)
local function laneSide()
  return string.lower(tostring(Level.Name)) == "london" and -1 or 1
end
local function probeStatic(here, speed, room, base)
  if probeOff then return {} end
  local now = os.clock()
  if ap.probes and now - (ap.probeAt or 0) < PROBE_EVERY then return ap.probes end
  ap.probeAt = now
  local out = {}
  local look = math.min(65, 12 + speed * 1.5)
  local s0 = ap.s + 3
  for _, d in ipairs(OFFSETS) do
    local off = base + d
    if math.abs(off) <= room + 0.01 then
      local prev
      local s = s0
      while s < ap.s + look do
        local p, u = polyAt(s)
        local q = v(p.x - u.z * off, p.y + PROBE_HEIGHT, p.z + u.x * off)
        if prev then
          ap.rays = (ap.rays or 0) + 1
          local hit = PHYS:Collide(prev, q)
          if hit and hit.Normal.y < 0.6 then
            out[d] = (s - PROBE_STEP - ap.s) + hit.NormalizedDistance * PROBE_STEP
            if d == 0 then ap.probeHit = hit.Point end
            ap.rayHits = (ap.rayHits or 0) + 1
            if ap.rayHits <= 5 or ap.rayHits % 200 == 0 then
              T.log("autopilot: ray hit %d at %s (offset %.1f, %.0f m ahead, normal y %.2f)", ap.rayHits, T.vecStr(hit.Point), off,
                    out[d], hit.Normal.y)
            end
            break
          end
        end
        prev = q
        s = s + PROBE_STEP
      end
    end
  end
  ap.probes = out
  return out
end

-- sideways offset from the route to get round traffic, cops and fixed
-- objects ahead; returns the offset and the distance to anything that
-- can't be passed
local function avoid(here, fwd, speed)
  local look = ap.daring and 90 or 10 + speed * 1.4
  local obs = {}
  local myV = fdot(Player.Car:GetICS().Velocity, fwd)
  local prev, seen = ap.obsPrev or {}, {}
  -- (speeds from the positions a frame apart: ambient cars have no velocity here)
  local function consider(key, p, dt, half)
    seen[key] = p
    local rel = p - here
    local ahead = fdot(rel, fwd)
    if ahead > 3.5 and ahead < look and math.abs(p.y - here.y) < 4 then
      local closing = myV
      if prev[key] and dt > 0 then closing = myV - fdot(p - prev[key], fwd) / dt end
      if closing > 2 then
        local q, u = polyAt(ap.s + ahead)
        local lat = (p.x - q.x) * -u.z + (p.z - q.z) * u.x
        obs[#obs + 1] = { ahead = ahead, lat = lat, closing = closing, half = half }
      end
    end
  end
  local dt = os.clock() - (ap.obsAt or os.clock())
  ap.obsAt = os.clock()
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb then
      local p = amb:GetMatrix():GetRow(3)
      if flat(p, here) < look + 15 then consider("a" .. i, p, dt, math.max(amb.LSideDistance, amb.RSideDistance)) end
    end
  end
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      if flat(p, here) < look + 15 then consider("c" .. i, p, dt) end
    end
  end
  -- a roadblock's cars (heat.lua), each across the road: its middle and ends
  local heat = api().heat
  if heat then
    heat.eachBlockCar(function(k, p)
      local r = Player.Car.Instance:GetMatrix():GetRow(0)
      for e = -1, 1 do consider("b" .. k .. e, v(p.x + r.x * 2.2 * e, p.y, p.z + r.z * 2.2 * e), dt) end
    end)
  end
  -- fixed objects the car has hit (BUMP): kept, and steered round like a
  -- stopped car next time (rays don't see every post: see probeStatic)
  for i, p in ipairs(ap.objects) do
    if flat(p, here) < look + 15 then consider("o" .. i, p, dt) end
  end
  ap.obsPrev = seen
  -- (around the centre line: keeping to a lane on the city's side of the
  -- road hit more kerbs and walls, London 3 -> 10-13 a run. But on a road
  -- with a median the centre line runs down the median: sf's path 259 has
  -- posts or trees on it every ~20 m, which the car hit at 22-30 m/s and
  -- wedged on in most 3-5 star close runs. There: the inner lane on the
  -- traffic's side.)
  local hw = hwHere()
  local base = 0
  local med = medHere()
  if med > 0 and not probeOff then base = laneSide() * math.min(med, hw - 2) end
  -- (told of a roadblock's gap: on that side till it's past, as a person would)
  local b = heat and heat.state() and heat.state().block
  if b and b.warned and b.along and b.along < 4 and b.d < 130 then
    local _, u = polyAt(ap.s + 5)
    if fdot(u, b.spot.u) > 0.9 then base = b.spot.gapAt end
  end
  local room = math.max(0, hw - 1.6)
  local probes = probeStatic(here, speed, room, base)
  if ap.daring then
    local off = daringOffset(obs, myV, room, base, probes)
    if off then return off, nil end
    local near = {}
    for _, x in ipairs(obs) do if x.ahead < 10 + speed * 1.4 then near[#near + 1] = x end end
    obs = near
  end
  if #obs == 0 and not probes[0] then return base, nil end
  local best, bestCost, bestBlock
  for _, d in ipairs(OFFSETS) do
    local off = base + d
    if math.abs(off) <= room + 0.01 then
      local cost, block = math.abs(d) * 0.08 + math.abs(off - (ap.off or 0)) * 0.05, nil
      for _, o in ipairs(obs) do
        if math.abs(o.lat - off) < 2.6 then
          cost = cost + 30 / (o.ahead + 5)
          if not block or o.ahead < block then block = o.ahead end
        end
      end
      -- a fixed object (post, tree, wall) on this line
      local sh = probes[d]
      if sh then
        cost = cost + 40 / (sh + 5)
        if not block or sh < block then block = sh end
      end
      if not bestCost or cost < bestCost then best, bestCost, bestBlock = off, cost, block end
    end
  end
  if probes[0] and best and best ~= base then
    local now = os.clock()
    if now - (ap.staticLogAt or 0) > 2 then
      ap.staticLogAt = now
      ap.staticDodges = (ap.staticDodges or 0) + 1
      T.log("autopilot: fixed object %.0f m ahead on the route's line at %s, driving %.1f m %s of it", probes[0],
            T.vecStr(ap.probeHit or here), math.abs(best), best > 0 and "right" or "left")
    end
  end
  return best or base, bestBlock
end

local function apStart(T, trace)
  if not G then buildGraph(T) end
  ap = { keys = {}, sent = {}, lag = {}, lagLost = 0, legs = {}, visits = {}, junctions = 0, turns = 0, deadEnds = 0,
         replans = 0, recoveries = 0, stuckFor = 0, offFor = 0, offTime = 0, mode = "drive", off = 0, steerSign = nil,
         wallHits = 0, trafficHits = 0, stuckSpots = {}, badSpots = {}, uturns = 0, lastSteerAt = 0, viaCentre = 0,
         objects = {},
         }
  ap.trace = trace and true or false
  return newRoute(T, "start")
end

local function apStop()
  if not ap then return end
  for k, down in pairs(ap.keys) do if down then apKey(k, false) end end
end

local function setSteer(dir) -- -1 left, 0 none, 1 right
  apKey(dir < 0 and "RIGHT" or "LEFT", false)
  if dir ~= 0 then apKey(dir < 0 and "LEFT" or "RIGHT", true) else apKey("RIGHT", false) end
end
local function setPedal(p) -- 1 throttle, -1 brake / reverse, 0 none
  if p > 0 then apKey("DOWN", false); apKey("UP", true)
  elseif p < 0 then apKey("UP", false); apKey("DOWN", true)
  else apKey("UP", false); apKey("DOWN", false) end
end

local function apTick(T, dt, vmax, cops)
  local m = Player.Car.Instance:GetMatrix()
  local here = m:GetRow(3)
  local fwd = unit(m:GetRow(2) * -1)
  local right = unit(m:GetRow(0))
  local speed = T.carSpeed()
  local vel = Player.Car:GetICS().Velocity
  local fwdSpeed = fdot(vel, fwd)
  local now = os.clock()
  -- yaw rate (+ turning right)
  local yawRate = 0
  if ap.lastFwd and dt > 0 then yawRate = fdot(fwd - ap.lastFwd, ap.lastRight) / dt end
  ap.lastFwd, ap.lastRight = fwd, right
  ap.yawF = (ap.yawF or 0) + (yawRate - (ap.yawF or 0)) * math.min(1, dt * 12)  -- (frame-to-frame it is noisy)
  yawRate = ap.yawF
  -- the car's own steering (+ right once the sign is learnt)
  local okS, rawSteer = pcall(function() return Player.Car.CarSim.Steering end)
  rawSteer = okS and rawSteer or nil
  if rawSteer and not ap.steerSign and ap.keys.RIGHT and not ap.keys.LEFT and ap.sent.RIGHT and ap.sent.RIGHT.seen
     and math.abs(rawSteer) > 0.25 then
    ap.steerSign = rawSteer > 0 and 1 or -1
    T.log("autopilot: RIGHT gives vehCarSim.Steering %.2f (sign %d)", rawSteer, ap.steerSign)
  end
  local steerNow = rawSteer and rawSteer * (ap.steerSign or 1) or nil
  ap.steerNow = steerNow

  inFlight("UP"); inFlight("DOWN")  -- (key lag stats)
  polyProject(here)
  local chased = legMode(cops, here)
  -- keep ~160 m of route ahead; drop what's behind now and then
  local guard = 0
  while polyEnd() - ap.s < lookahead and guard < 4 do
    guard = guard + 1
    if not extendRoute(cops, chased) then break end
  end
  if ap.i > 60 then
    local keep = ap.i - 2
    local poly, cum, hws, meds = {}, {}, {}, {}
    for k = keep, #ap.poly do
      poly[#poly + 1] = ap.poly[k]; cum[#cum + 1] = ap.cum[k] - ap.cum[keep]; hws[#hws + 1] = ap.hws[k]; meds[#meds + 1] = ap.meds[k]
    end
    ap.s = ap.s - ap.cum[keep]
    ap.poly, ap.cum, ap.hws, ap.meds, ap.i = poly, cum, hws, meds, 3
    while #ap.legs > 3 do table.remove(ap.legs, 1) end
  end

  -- off the route: a new one from the nearest road
  local hw = hwHere()
  if (ap.dist or 0) > hw + 6 then ap.offFor = ap.offFor + dt; ap.offTime = ap.offTime + dt else ap.offFor = 0 end
  if ap.offFor > 1.5 and ap.mode == "drive" then
    ap.offFor = 0
    newRoute(T, string.format("%.0f m off the route", ap.dist or 0))
    polyProject(here)
  end

  -- where to: a point ahead on the route, shifted round whatever is in the way
  local off, block = avoid(here, fwd, speed)
  ap.off = (ap.off or 0) + (off - (ap.off or 0)) * math.min(1, dt * 4)
  local L = math.max(7, math.min(22, 5 + speed * 0.45))
  local tp, tu = polyAt(ap.s + L)
  local target = tp + v(-tu.z, 0, tu.x) * ap.off
  local d = target - here
  local ang = math.atan(fdot(d, right), fdot(d, fwd))
  ap.ang = ang

  -- speed
  local vt, bendAt = speedPlan(speed, vmax)
  if block then vt = math.min(vt, math.max(5, math.sqrt(2 * BRAKE * math.max(0, block - 6)))) end
  if math.abs(ang) > 0.9 then vt = math.min(vt, 7) end
  -- in a bend: no more throttle than holds the speed
  if math.abs(ang) > 0.3 and bendAt and bendAt < 12 then vt = math.min(vt, speed) end
  ap.vt, ap.bendAt, ap.block = vt, bendAt, block

  -- recovering: back up with the wheel turned so the nose comes round
  if ap.mode == "reverse" then
    local t = now - ap.modeAt
    setPedal(-1)
    setSteer(ap.revSteer)
    local done = t > ap.revFor or (t > 0.6 and math.abs(fwdSpeed) < 0.6 and t > 0.9) or (t > 0.6 and math.abs(ang) < 0.3)
    if done then
      ap.mode, ap.modeAt = "drive", now
      ap.stuckFor = 0
      setPedal(0)
    end
    return
  end

  -- stuck: throttle held and not moving; or facing well off the route, slow
  local tryingFwd = ap.keys.UP
  if (tryingFwd and fwdSpeed < 2.0) or (speed < 4 and math.abs(ang) > 1.6) then ap.stuckFor = ap.stuckFor + dt
  else ap.stuckFor = math.max(0, ap.stuckFor - dt * 2) end
  if ap.stuckFor > 0.9 and now - (ap.modeAt or 0) > 0.8 then
    ap.recoveries = ap.recoveries + 1
    ap.stuckFor = 0
    -- the same spot again and again: go the other way
    local again = 0
    for _, sp in ipairs(ap.stuckSpots) do if flat(sp, here) < 10 then again = again + 1 end end
    ap.stuckSpots[#ap.stuckSpots + 1] = here
    ap.badSpots[#ap.badSpots + 1] = here
    if again >= 2 then
      ap.uturns = ap.uturns + 1
      ap.stuckSpots = {}
      newRoute(T, "stuck here 3 times, the other way", true)
      polyProject(here)
      local tp2 = polyAt(ap.s + 8)
      local d2 = tp2 - here
      ang = math.atan(fdot(d2, right), fdot(d2, fwd))
    end
    ap.mode, ap.modeAt = "reverse", now
    ap.revSteer = ang > 0 and -1 or 1
    ap.revFor = math.abs(ang) > 1.2 and 1.6 or 1.0
    T.log("autopilot: stuck at %s (%.1f m/s, facing %.0f deg off the route), backing out %.1f s (%d)", T.vecStr(here), speed,
          math.deg(ang), ap.revFor, ap.recoveries)
    return
  end

  -- pedals
  if speed > vt + 3 and fwdSpeed > 4 then setPedal(-1)
  elseif speed > vt then setPedal(0)
  else setPedal(1) end

  -- steering: pure pursuit for the wheel angle, plus yaw-rate feedback;
  -- the car's steering is brought to that with the keys
  local rStar = 2 * math.max(speed, 3) * math.sin(ang) / L
  local want = math.atan(2 * 2.7 * math.sin(ang) / L) / 0.45 + 0.25 * (rStar - yawRate)
  if fwdSpeed < -1 then want = -want end
  want = math.max(-1, math.min(1, want))
  ap.want = want
  if ap.trace then
    T.log("TRACE %.1f m/s steer %s want %.2f ang %.1f yaw %.2f keys %s%s seen %s%s", speed, rawSteer and string.format("%.3f", rawSteer) or "-",
          want, math.deg(ang), yawRate, ap.keys.LEFT and "L" or "", ap.keys.RIGHT and "R" or "", keySeen("LEFT") and "L" or "",
          keySeen("RIGHT") and "R" or "")
  end
  inFlight("LEFT"); inFlight("RIGHT")  -- (key lag stats)
  if hard then
    -- (0.3 s of handbrake at most, then not again for 1.5 s)
    local pull = ap.pullAt and now - ap.pullAt < 0.3
    if not pull and speed > 11 and math.abs(ang) > 0.5 and now - (ap.pullAt or 0) > 1.8 then ap.pullAt, ap.pulls, pull = now, (ap.pulls or 0) + 1, true end
    apKey("SPACE", pull and math.abs(ang) > 0.25 or false)
  end
  -- Keyboard steering takes the wheel from 0 to full lock in ~0.12 s
  -- (vehCarSim.Steering, +0.15 a frame) and the opposite key snaps it back,
  -- so with 50 ms of key lag it can't be held at a part value by watching
  -- it (that chattered left-right). Pulses instead: the key held for
  -- |want| of each 0.18 s (never under ~2 frames: a press and release in
  -- one frame is lost), released, never the opposite key for a correction.
  local mag, dir = math.abs(want), want > 0 and 1 or -1
  if hard and cfg().driveFeel and mag >= 0.08 and mag <= 0.85 then
    -- (steering that builds up can be watched and held near the wanted
    -- share; pulses this short never build up. As a player learns it.)
    local s = (steerNow or 0) * dir + (ap.keys[dir > 0 and "RIGHT" or "LEFT"] and 0.1 or -0.1)
    setSteer(s < mag and dir or 0); ap.pwmDir = nil
  elseif mag < 0.08 then
    setSteer(0); ap.pwmDir = nil
  elseif mag > 0.85 then
    setSteer(dir); ap.pwmDir = nil
  else
    local period = math.max(0.18, 0.04 / mag)
    if ap.pwmDir ~= dir then ap.pwmDir, ap.pwm0 = dir, now end
    local phase = (now - ap.pwm0) % period
    setSteer(phase < mag * period and dir or 0)
  end
end

local function median(t)
  if #t == 0 then return -1 end
  local c = {}
  for i, x in ipairs(t) do c[i] = x end
  table.sort(c)
  return c[math.max(1, math.floor((#c + 1) / 2))]
end

-------------------------------------------------------------------------------
-- stars_run
-------------------------------------------------------------------------------
local sr
local function groundBelow(p)
  local hit = PHYS:Collide(v(p.x, p.y + 0.5, p.z), v(p.x, p.y - 30, p.z))
  return hit and hit.Point.y or nil
end

local function chasersNear(here)
  local n, nearest, list = 0, math.huge, {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      n = n + 1
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      nearest = math.min(nearest, d)
      list[#list + 1] = { i = i, cop = cop, d = d }
    end
  end
  return n, nearest, list
end

-- _close: a chase already under way. At the start the car is put on its
-- road (the open-road spot), along it the way with more road ahead, and
-- when the chase starts the nearest two chasing cops are put 25 and 38 m
-- behind it on the same road (back through intersections along the most
-- nearly straight path; on past traffic), facing it, with a clear line of
-- sight; car and cops start rolling at CLOSE_SPEED. Without it the cops
-- come from wherever they are (sf: ~100 m off, out of sight).
local CLOSE_SPEED = 15     -- m/s
local CLOSE_GAPS = { 25, 38 } -- m behind the car
local CLOSE_BACK = 50      -- m of the car's road wanted behind it

local function trafficNear(p, r)
  local n = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and flat(amb:GetMatrix():GetRow(3), p) < r then n = n + 1 end
  end
  return n
end

-- _start<n>: other start spots (x, z) for the close start, so a city isn't
-- judged on one road (low-star-balance: every sf close run left over the
-- same crest). The car is moved there, then put on the nearest road as
-- usual. sf 1: the flat waterfront road north of (-41.7, 25.4) (path 304,
-- with a median); the others are respawn anchors (on the AI map's roads,
-- open sky). (sf (-745.8, 48.3) was tried: a 72 m road down one of sf's
-- steep hills, the car hopped its crests.)
local START_SPOTS = {
  sf = { { 0.0, 89.0 }, { -651.3, -737.6 }, { -1189.3, 1022.2 } },
  london = { { 78.6, -56.4 }, { -369.8, -318.7 }, { 990.6, 34.3 } },
}
-- the top ground at (x, z): short downward probes from high up (a long
-- vertical probe can overflow the city collision, lua-api-notes)
local function topGround(x, z)
  for y = 200, -60, -20 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 20, z))
    if hit then return hit.Point.y end
  end
  return nil
end

local function closePlaceCar(T, startN)
  if not G then buildGraph(T) end
  local ics = Player.Car:GetICS()
  if startN then
    local city = string.lower(tostring(Level.Name))
    local sp = START_SPOTS[city] and START_SPOTS[city][startN]
    if sp then
      local gy = topGround(sp[1], sp[2])
      local f = unit(ics:GetMatrix():GetRow(2) * -1)
      ics:SetMatrix(carMatrix(v(sp[1], (gy or 0) + 0.6, sp[2]), f))
      ics.Velocity = v(0, 0, 0)
      T.log("close start: start spot %d (%.1f, %.1f), ground %s", startN, sp[1], sp[2], gy and string.format("%.1f", gy) or "not found")
    else
      T.log("close start: no start spot %d for city '%s'", startN, city)
    end
  end
  local m = ics:GetMatrix()
  local here = m:GetRow(3)
  local fwd = unit(m:GetRow(2) * -1)
  local at = localize(here, fwd)
  if not at then T.log("close start: no road near the car at %s", T.vecStr(here)); return end
  local e, k = at.e, at.k
  local q = onSegment(e, k, here)
  local function lenFrom(dir)
    local s, cur = 0, q
    if dir == 1 then for j = k + 1, #e.pts do s = s + flat(cur, e.pts[j]); cur = e.pts[j] end
    else for j = k, 1, -1 do s = s + flat(cur, e.pts[j]); cur = e.pts[j] end end
    return s
  end
  local a1, a2 = lenFrom(1), lenFrom(-1)
  local dir = a1 >= a2 and 1 or -1
  -- slide along the road so the cops behind are on it too (CLOSE_BACK m
  -- behind the car where the road is long enough; the sf spot is at the
  -- road's very start, and a cop put back through the junction stood on
  -- the pavement round the corner)
  local behind, ahead = math.min(a1, a2), math.max(a1, a2)
  local want = math.min(CLOSE_BACK, (behind + ahead) * 0.6)
  if behind < want then
    local opts = legPts({ e = e, dir = dir })
    local s, cur = 0, opts[1]
    for j = 2, #opts do
      local u, seg = unit(opts[j] - cur)
      if s + seg >= want then q = cur + u * (want - s); break end
      s, cur = s + seg, opts[j]
    end
    local bk, bd
    for j = 1, #e.pts - 1 do
      local d = flat(onSegment(e, j, q), q)
      if not bd or d < bd then bk, bd = j, d end
    end
    k = bk
    q = onSegment(e, k, q)
    T.log("close start: slid %.0f m along the road (%.0f m of it behind)", want - behind, want)
    a1, a2 = lenFrom(1), lenFrom(-1)
  end
  local f = unit(e.pts[k + 1] - e.pts[k]) * dir
  local right = v(-f.z, 0, f.x)
  local lat = math.max(-(e.hw - 2), math.min(e.hw - 2, fdot(here - q, right)))
  -- (a road with a median: on the traffic's side of it, not on the
  -- median's palm trees, where sf's start spot 1 first put car and cops)
  if e.med > 0 then lat = laneSide() * math.min(e.med, e.hw - 2) end
  local pos = q + right * lat
  pos = v(pos.x, (groundAt(pos) or pos.y) + 0.6, pos.z)
  ics:SetMatrix(carMatrix(pos, f))
  ics.Velocity = v(0, 0, 0)
  sr.close = { e = e, k = k, dir = dir, q = q, f = f, lat = lat, pos = pos }
  T.log("close start: car put on path %d (half width %.1f) at %s, %.1f m right of its centre, facing %s (%.0f m of this road ahead, %.0f m behind)",
        e.id, e.hw, T.vecStr(pos), lat, dir == 1 and "A to B" or "B to A", math.max(a1, a2), math.min(a1, a2))
end

-- puts the nearest chasing cops behind the car; true once done
local function closeStart(T, list, now)
  local c = sr.close
  if not c then return true end
  if #list == 0 or (#list < #CLOSE_GAPS and now - sr.w0 < 8) then
    if now - sr.w0 > 40 then T.log("close start: no cop chasing after 40 s"); return true end
    return false
  end
  table.sort(list, function(x, y) return x.d < y.d end)
  local here = T.carPos()
  local mid
  for idx = 1, math.min(#CLOSE_GAPS, #list) do
    local cop, was = list[idx].cop, list[idx].d
    local p, u, hw, gap
    for try = 0, 3 do
      gap = CLOSE_GAPS[idx] + try * 6
      p, u, hw = backAlong(c.e, c.k, c.dir, c.q, gap)
      local side = v(-u.z, 0, u.x)
      -- (the second one a lane over: towards the centre, or away from the
      -- median on a road with one)
      local inward = c.lat > 0 and -3.5 or 3.5
      if c.e.med > 0 then inward = -inward end
      local off = c.lat + (idx == 2 and inward or 0)
      off = math.max(-(hw - 2), math.min(hw - 2, off))
      p = p + side * off
      if trafficNear(p, 5) == 0 then break end
    end
    p = v(p.x, (groundAt(p) or p.y) + 0.6, p.z)
    local ics = cop.Car:GetICS()
    ics:SetMatrix(carMatrix(p, u))
    ics.Velocity = u * CLOSE_SPEED
    ics.AngVelocity = v(0, 0, 0)
    pcall(function()
      local r = Level:FindRoomId(p, cop.Car.Instance.CurrentRoom or 0)
      if r and r > 0 then Level:MoveToRoom(cop.Car.Instance, r) end
    end)
    T.log("close start: cop #%d (was %.0f m off) put %.0f m behind you at %s, facing you, %d m/s (gap asked %d m)",
          list[idx].i, was, flat(p, here), T.vecStr(p), CLOSE_SPEED, gap)
    mid = p
  end
  local ics = Player.Car:GetICS()
  ics.Velocity = c.f * CLOSE_SPEED
  -- from above: the car and the cops behind it
  if mid then
    local look = v((here.x + mid.x) / 2, here.y, (here.z + mid.z) / 2)
    H.aimFreecam(look + v(0, 45, 0) + c.f * -8, look)
    sr.closeShotAt = now
  end
  return true
end

local function srEnd(T, how)
  if sr.ended then return end
  sr.ended = os.clock()
  apStop()
  T.log("KEYS release")
  local now = os.clock()
  local dur = sr.t0 and now - sr.t0 or 0
  local c = sr.contacts
  local maxJolt, maxOff, maxDmg, maxSpin = 0, 0, 0, 0
  local by = { mine = 0, theirs = 0 }
  for _, k in ipairs(c) do
    maxJolt = math.max(maxJolt, k.jolt)
    maxOff = math.max(maxOff, k.off or 0)
    maxDmg = math.max(maxDmg, k.dmg or 0)
    maxSpin = math.max(maxSpin, k.spin or 0)
    if k.mine >= k.theirs then by.mine = by.mine + 1 else by.theirs = by.theirs + 1 end
  end
  local dmg = Player.Car.CarDamage.DamageAmount - sr.dmg0
  local maxD = Player.Car.CarDamage.MaxDamage
  local info = api().wantedInfo()
  local ss = api().copsight.stats()
  T.log("RESULT stars_run escape: %s; lost by %s; sight: %d sightings, lost sight %d times (blocked %d, range %d), searches %d, longest unseen %.1f s; bust timer max %.2f s",
        how, tostring(info.lostBy), ss.sightings or 0, ss.lostSight or 0, ss.lostBlocked or 0, ss.lostRange or 0, ss.searches or 0,
        ss.maxUnseen or 0, sr.maxBusted or 0)
  T.log("RESULT stars_run %d stars%s: %s after %.1f s of driving; %.0f m driven, avg %.1f m/s, top %.1f m/s; beyond the escape distance (%.0f m) %.1f s in all, longest %.1f s (escape time %.1f s); nearest chasing cop: median %.0f m; most chasing %d",
        sr.stars, sr.noram and " (no ram)" or "", how, dur, sr.dist, dur > 0 and sr.dist / dur or 0, sr.top, sr.escD, sr.beyond,
        sr.beyondMax, sr.escT, (function()
          local t = {}
          for _, x in ipairs(sr.nearestSamples) do t[#t + 1] = x end
          table.sort(t)
          return t[math.max(1, math.floor(#t / 2))] or -1
        end)(), sr.mostChasing)
  T.log("RESULT stars_run contacts: %d with cops (%d you drove at, %d they drove at), max jolt %.1f m/s, max thrown off the line %.1f m in 1 s, max spin %.0f deg, max damage per contact +%.0f; damage +%.0f in all (max %.0f%s); busts held off none",
        #c, by.mine, by.theirs, maxJolt, maxOff, math.deg(maxSpin), maxDmg, dmg, maxD or -1,
        Player.IsMaxDamaged and ", wrecked" or "")
  -- a launch is upward speed the car's own heading doesn't explain (a ram
  -- from below or the side), or a climb in the air beyond what the speed it
  -- left the ground with gives (vy^2 / 2g + 2 m; 8 m/s as before for the speed); cresting sf's hills
  -- does neither (the ground falls away under the car, the car doesn't
  -- rise). A teleport is a jump in position no speed explains.
  local why = {}
  if sr.flipT >= 1.0 then why[#why + 1] = "flip" end
  if sr.maxExcessVy > 8 then why[#why + 1] = string.format("launch (%.1f m/s upwards off the car's heading)", sr.maxExcessVy) end
  if sr.maxRiseX > 2.0 then why[#why + 1] = string.format("launch (rose %.1f m more in the air than its take-off speed gives)", sr.maxRiseX) end
  if sr.maxWarp > 0 then why[#why + 1] = string.format("teleport (%.0f m in one frame)", sr.maxWarp) end
  T.log("RESULT %sstars_run sanity%s: tilted (roof under the horizon) %.1f s, min up %.2f; max upward speed %.1f m/s (%.1f off the car's heading); max rise in the air %.1f m (%.1f m beyond its take-off speed), airborne %d times, longest %.1f s; max height above the ground %.1f m (crests count); largest jump in one frame %.1f m; the game reset the car %d times",
        #why > 0 and "FAIL " or "", #why > 0 and " (" .. table.concat(why, ", ") .. ")" or "", sr.flipT, sr.minUp, sr.maxVy,
        sr.maxExcessVy, sr.maxRise, sr.maxRiseX, sr.airs, sr.maxAir, sr.maxHeight, sr.maxStep, sr.resets)
  local lagMs = ap and median(ap.lag) * 1000 or -1
  local lagMax = 0
  if ap then for _, x in ipairs(ap.lag) do lagMax = math.max(lagMax, x) end end
  T.log("RESULT stars_run autopilot: %d legs (%d turns off), %d dead ends, stuck %d times (backed out), %d U-turns after being stuck in one spot, %d new routes, %.1f s off the route, %d times across an intersection by its centre; walls/objects hit %d, traffic hit %d; fixed objects steered round %d (%d rays, %d hits; %d objects remembered from hits%s); stars %d at the start, %d at most; key lag median %.0f ms, max %.0f ms (%d samples, %d never seen); seed %d",
        ap and ap.junctions or 0, ap and ap.turns or 0, ap and ap.deadEnds or 0, ap and ap.recoveries or 0, ap and ap.uturns or 0,
        ap and math.max(0, ap.replans - 1) or 0, ap and ap.offTime or 0, ap and ap.viaCentre or 0, sr.wallHits, sr.trafficHits,
        ap and ap.staticDodges or 0, ap and ap.rays or 0, ap and ap.rayHits or 0, ap and #ap.objects or 0, sr.noProbe and ", rays off" or "", sr.stars, sr.maxStars or sr.stars,
        lagMs, lagMax * 1000, ap and #ap.lag or 0, ap and ap.lagLost or 0, sr.seed)
  local hs = api().heat and api().heat.state()
  if hs then
    local h, no = hs.stats, {}
    for w, n in pairs(h.no or {}) do no[#no + 1] = w .. " " .. n end
    T.log("RESULT stars_run roadblocks: %d put out, %d warned of, %d passed, %d turned off, %d cars hit, %d traffic held; %.3f ms a frame (%.1f worst); none: %s; frames %d in %.1f s",
          h.blocks, h.warned, h.passed, h.dropped, h.hits, h.held, h.ms / math.max(1, h.frames), h.msMax, table.concat(no, ", "), h.frames, now - (sr.w0 or now))
  end
  if hard then T.log("RESULT stars_run handbrake turns: %d", ap and ap.pulls or 0) end
  T.log("SHOT run_end")
end

local function srTick(T, frame)
  if not sr or sr.ended then
    if sr and sr.ended and os.clock() - sr.ended > 1.5 and not sr.quit then sr.quit = true; T.quit() end
    return
  end
  local a = api()
  local now = os.clock()
  local dt = now - (sr.last or now)
  sr.last = now
  local here = T.carPos()
  local n, nearest, list = chasersNear(here)
  if not sr.t0 then
    -- waiting for the first cop to come near
    if frame % 60 == 0 then T.log("waiting: %d chasing, nearest %.0f m", n, nearest) end
    local go
    if sr.close then
      go = closeStart(T, list, now)
      if go then n, nearest = chasersNear(here) end
    else
      go = nearest < 120 or now - sr.w0 > 40
    end
    if go then
      sr.t0, sr.lastPos, sr.dmg0 = now, here, Player.Car.CarDamage.DamageAmount
      local info = a.wantedInfo()
      sr.escD, sr.escT = info.escapeDistance, info.escapeTime
      T.log("chase starts: %d chasing, nearest %.0f m; escape: %.0f m for %.1f s, bust %.2f s, ram %s",
            n, nearest, sr.escD, sr.escT, info.bustTime, tostring(info.ram))
      if not apStart(T, sr.mode:find("trace")) then T.log("RESULT FAIL stars_run: the autopilot found no road"); srEnd(T, "no road"); return end
      T.log("SHOT run_start")
    end
    return
  end
  if sr.closeShotAt then
    if not sr.closeShot and now - sr.closeShotAt > 0.25 then sr.closeShot = true; T.log("SHOT close_start") end
    if now - sr.closeShotAt > 0.8 then sr.closeShotAt = nil; Player.CamView:SetCam(Player.NearCam) end
  end
  local pend = a.respawnPending()
  if pend then srEnd(T, string.upper(pend)); return end
  if a.getWanted() == 0 then srEnd(T, "LOST THEM"); return end
  if now - sr.t0 > 150 then srEnd(T, "STILL WANTED"); return end
  local copPos = {}
  for _, c in ipairs(list) do copPos[#copPos + 1] = c.cop.Car.Instance:GetMatrix():GetRow(3) end
  apTick(T, dt, sr.vmax, copPos)
  -- controls for the sanity check (must FAIL): a kick upwards, a jump ahead
  if not sr.controlDone and now - sr.t0 > 10 then
    if sr.mode:find("kick") then
      sr.controlDone = true
      local ics = Player.Car:GetICS()
      local vk = ics.Velocity
      ics.Velocity = v(vk.x, vk.y + 12, vk.z)
      T.log("control: kicked the car 12 m/s upwards")
    elseif sr.mode:find("warp") then
      sr.controlDone = true
      local mm = Player.Car.Instance:GetMatrix()
      local f = unit(mm:GetRow(2) * -1)
      local ics = Player.Car:GetICS()
      ics:SetPosition(ics:GetPosition() + f * 40 + v(0, 0.5, 0))
      T.log("control: moved the car 40 m ahead")
      here = T.carPos()
    end
  end
  -- distance, speed
  local speed = T.carSpeed()
  local step = flat(here, sr.lastPos)
  sr.maxStep = math.max(sr.maxStep, step)
  if step > (sr.lastSpeed or speed) * dt * 2 + 8 then
    -- the game puts a car that is stuck or in the water back on a road
    -- by itself (it drove into sf's bay once): that isn't a teleport by
    -- the mod; anything else is
    local reset = (sr.lastSpeed or speed) < 3 and (sr.slowFor or 0) > 1.0
    if reset then sr.resets = sr.resets + 1 else sr.maxWarp = math.max(sr.maxWarp, step) end
    T.log("WARP at +%.1f s: %.1f m in one frame (%.3f s) at %.1f m/s from %s%s", now - sr.t0, step, dt, speed,
          T.vecStr(sr.lastPos), reset and string.format(" (the game's reset: stopped %.1f s before)", sr.slowFor) or "")
    sr.takeoffY, sr.airAt = nil, nil
    if ap then newRoute(T, "after a jump in position") end
  end
  if speed < 3 then sr.slowFor = (sr.slowFor or 0) + dt else sr.slowFor = 0 end
  sr.lastSpeed = speed
  sr.dist = sr.dist + step
  sr.lastPos = here
  sr.top = math.max(sr.top, speed)
  sr.mostChasing = math.max(sr.mostChasing, n)
  if nearest > sr.escD then
    sr.beyondRun = sr.beyondRun + dt
    sr.beyond = sr.beyond + dt
    sr.beyondMax = math.max(sr.beyondMax, sr.beyondRun)
  else
    sr.beyondRun = 0
  end
  -- attitude
  local m = Player.Car.Instance:GetMatrix()
  local up = m:GetRow(1)
  sr.minUp = math.min(sr.minUp, up.y)
  local function context()
    local best, bd = nil, math.huge
    for _, cc in ipairs(list) do if cc.d < bd then best, bd = cc, cc.d end end
    local lc = sr.lastContact
    return string.format("you %.1f m/s; nearest cop #%s %.1f m doing %.1f m/s; last contact %s", speed,
      best and best.i or "-", bd, best and T.carSpeed(best.cop.Car) or 0,
      lc and string.format("cop #%d %.1f s ago (jolt %.1f, cop %.1f m/s)", lc.cop, now - lc.at, lc.jolt, lc.copSpeed) or "none")
  end
  if up.y < 0.3 and not sr.tilted then
    sr.tilted = now
    T.log("TILT at +%.1f s: up %.2f; %s", now - sr.t0, up.y, context())
    T.log("SHOT run_tilt")
  elseif up.y > 0.8 and sr.tilted then
    T.log("TILT over after %.1f s", now - sr.tilted)
    sr.tilted = nil
  end
  if up.y < 0 then sr.flipT = sr.flipT + dt end
  local vel = Player.Car:GetICS().Velocity
  if vel.y > 6 and not (sr.launchAt and now - sr.launchAt < 2) then
    sr.launchAt = now
    T.log("LAUNCH at +%.1f s: %.1f m/s upwards; %s", now - sr.t0, vel.y, context())
  end
  sr.maxVy = math.max(sr.maxVy, vel.y)
  -- upward speed off the car's own heading (driving up a slope is along it)
  do
    local f3 = m:GetRow(2) * -1
    local fl = math.sqrt(f3.x * f3.x + f3.y * f3.y + f3.z * f3.z)
    if fl > 1e-6 then
      local along = (vel.x * f3.x + vel.y * f3.y + vel.z * f3.z) / fl
      local excess = vel.y - along * f3.y / fl
      if excess > sr.maxExcessVy then sr.maxExcessVy = excess end
    end
  end
  -- in the air: how far it climbs above where it left the ground, against
  -- what its take-off speed gives
  local okG, onGround = pcall(function() return Player.Car.CarSim:OnGround() end)
  local grounded
  if okG and onGround ~= nil then grounded = onGround ~= 0 and onGround ~= false
  else local g = groundBelow(here); grounded = g ~= nil and here.y - g < 1.2 end
  if grounded then
    if sr.airAt then sr.maxAir = math.max(sr.maxAir, now - sr.airAt) end
    sr.airAt, sr.takeoffY, sr.takeoffVy = nil, here.y, math.max(0, vel.y)
  else
    if not sr.airAt then sr.airAt = now; sr.airs = sr.airs + 1; sr.takeoffY = sr.takeoffY or here.y end
    local rise = here.y - (sr.takeoffY or here.y)
    sr.maxRise = math.max(sr.maxRise, rise)
    local x = rise - (sr.takeoffVy or 0) ^ 2 / (2 * 9.81)
    if x > sr.maxRiseX then
      sr.maxRiseX = x
      if x > 2.0 and not sr.riseLogged then
        sr.riseLogged = true
        T.log("RISE at +%.1f s: %.1f m above take-off (take-off %.1f m/s up); %s", now - sr.t0, rise, sr.takeoffVy or 0, context())
      end
    end
  end
  local stars = a.getWanted()
  if sr.lastStars and stars ~= sr.lastStars then
    local cs = a.crimeStats()
    local last = cs.last
    T.log("STARS %d -> %d at +%.1f s; last crime %s", sr.lastStars, stars, now - sr.t0,
          last and string.format("%s %.1f s ago (seen %s)", last.kind, now - last.at, tostring(last.seen)) or "none")
    -- the HUD line at the change (and what the mod last put there)
    sr.starShots = (sr.starShots or 0) + 1
    if sr.starShots <= 4 then
      local hud = a.wantedInfo().hud
      T.log("HUD at the change: '%s'", tostring(hud))
      T.log("SHOT stars_%d_to_%d", sr.lastStars, stars)
    end
  end
  sr.lastStars = stars
  sr.maxStars = math.max(sr.maxStars or 0, stars)
  if frame % 10 == 0 then
    local g = groundBelow(here)
    if g then sr.maxHeight = math.max(sr.maxHeight, here.y - g - 0.6) end
  end
  -- cop contacts: a jolt with a cop body close
  if sr.vel then
    local dv = v(vel.x - sr.vel.x, vel.y - sr.vel.y, vel.z - sr.vel.z)
    local jolt = math.sqrt(dv.x * dv.x + dv.y * dv.y + dv.z * dv.z)
    local hjolt = math.sqrt(dv.x * dv.x + dv.z * dv.z)
    if jolt >= 3 then
      local best, bd = nil, math.huge
      for _, c in ipairs(list) do if c.d < bd then best, bd = c, c.d end end
      if not (best and bd < 7) and hjolt >= 3 and now - (sr.lastBump or 0) > 0.7 then
        -- not a cop: traffic or the world
        sr.lastBump = now
        local traffic = false
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb and amb:GetMatrix():GetRow(3):Dist(here) < 7 then traffic = true; break end
        end
        if traffic then sr.trafficHits = sr.trafficHits + 1 else sr.wallHits = sr.wallHits + 1 end
        if not traffic and hjolt > 6 then ap.badSpots[#ap.badSpots + 1] = here end
        -- what it hit: about at the front bumper, along the way it was going
        if not traffic and hjolt > 6 and not probeOff then
          local hd = unit(v(sr.vel.x, 0, sr.vel.z))
          ap.objects[#ap.objects + 1] = here + hd * 2.5
        end
        T.log("BUMP at +%.1f s at %s: %s, jolt %.1f m/s at %.1f m/s (mode %s, target %.0f m/s, steer err %.0f deg, %.1f m off the route)",
              now - sr.t0, T.vecStr(here), traffic and "traffic" or "wall/object", jolt, math.sqrt(sr.vel.x ^ 2 + sr.vel.z ^ 2), ap.mode,
              ap.vt or 0, math.deg(ap.ang or 0), ap.lat or 0)
      end
      if best and bd < 7 and (not sr.lastContact or now - sr.lastContact.at > 0.7) then
        local cp = best.cop.Car.Instance:GetMatrix():GetRow(3)
        local dir = unit(cp - here)
        local cv = best.cop.Car:GetICS().Velocity
        local k = { at = now, cop = best.i, jolt = jolt, mine = fdot(sr.vel, dir), theirs = -fdot(cv, dir),
                    speed = math.sqrt(sr.vel.x ^ 2 + sr.vel.z ^ 2), copSpeed = math.sqrt(cv.x ^ 2 + cv.z ^ 2),
                    pos = here, vel = v(sr.vel.x, 0, sr.vel.z), dmg0 = Player.Car.CarDamage.DamageAmount, yaw0 = math.atan(m:GetRow(2).x, m:GetRow(2).z) }
        sr.contacts[#sr.contacts + 1] = k
        sr.lastContact = k
        sr.pending[#sr.pending + 1] = k
      end
    end
  end
  sr.vel = v(vel.x, vel.y, vel.z)
  -- 1 s after a contact: how far off the line it would have taken, damage, spin
  for idx = #sr.pending, 1, -1 do
    local k = sr.pending[idx]
    if now - k.at >= 1.0 then
      table.remove(sr.pending, idx)
      local expect = k.pos + k.vel * (now - k.at)
      local dir = unit(k.vel)
      local off = here - expect
      k.off = math.abs(off.x * dir.z - off.z * dir.x)  -- sideways off the line it was on
      k.dmg = Player.Car.CarDamage.DamageAmount - k.dmg0
      local yaw1 = math.atan(m:GetRow(2).x, m:GetRow(2).z)
      local dy = math.abs(yaw1 - k.yaw0)
      if dy > math.pi then dy = 2 * math.pi - dy end
      k.spin = dy
      T.log("CONTACT %d cop #%d at %.1f s: jolt %.1f m/s, you %.1f m/s (%.1f towards it), cop %.1f m/s (%.1f towards you); 1 s later: thrown %.1f m off your line, turned %.0f deg, damage +%.0f",
            #sr.contacts, k.cop, k.at - sr.t0, k.jolt, k.speed, k.mine, k.copSpeed, k.theirs, k.off, math.deg(dy), k.dmg)
    end
  end
  local winfo = a.wantedInfo()
  sr.maxBusted = math.max(sr.maxBusted or 0, winfo.bustedFor or 0)
  if frame % 60 == 0 then
    local info = winfo
    sr.nearestSamples[#sr.nearestSamples + 1] = nearest
    T.log("CHASE +%.0fs %d stars calm %.1f/%.1f s | sight %s | bust %.2f/%.2f x%.2f | %d chasing, nearest %.0f m | car %.1f m/s (target %.0f%s%s), %s, steer err %.0f deg, steering %.2f (want %.2f), %.1f m off the route (shift %.1f), keys %s%s%s%s | damage +%.0f",
          now - sr.t0, info.stars, info.calmFor, info.escapeTime, tostring(info.sight), info.bustedFor or 0, info.bustTime,
          info.bustRate or 1, n, nearest, speed, ap.vt or 0, ap.bendAt and string.format(", bend at %.0f m", ap.bendAt) or "",
          ap.block and string.format(", blocked at %.0f m", ap.block) or "", ap.mode, math.deg(ap.ang or 0), ap.steerNow or -9,
          ap.want or 0, ap.lat or 0, ap.off or 0,
          ap.keys.UP and "U" or "", ap.keys.DOWN and "D" or "", ap.keys.LEFT and "L" or "", ap.keys.RIGHT and "R" or "",
          Player.Car.CarDamage.DamageAmount - sr.dmg0)
  end
  local shotN = math.floor((now - sr.t0) / 20)
  if shotN > (sr.shots or 0) then sr.shots = shotN; T.log("SHOT run_%d", shotN) end
end

local function starsRun()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local mode = to()
        local stars = tonumber(mode:match("^(%d)")) or 4
        local c = cfg()
        sr = { stars = stars, mode = mode, noram = mode:find("noram") ~= nil, w0 = os.clock(), dist = 0, top = 0, beyond = 0,
               beyondRun = 0, beyondMax = 0, minUp = 1, flipT = 0, maxHeight = 0, maxVy = 0, maxExcessVy = 0, maxRise = 0,
               maxRiseX = 0, airs = 0, resets = 0, maxAir = 0, maxStep = 0, maxWarp = 0, wallHits = 0, trafficHits = 0, contacts = {},
               pending = {}, nearestSamples = {}, mostChasing = 0, vmax = 36 }
        if sr.noram then c.copRamFrom = 99; T.log("copRamFrom off (comparison: cops brake and box in)") end
        if mode:find("nocap") then c.copChaseOver = nil; T.log("copChaseOver off (comparison: the game's own chase while you drive)") end
        if mode:find("old") then
          -- the tuning before escape-tuning (2026-12-07), for comparison
          c.carSight, c.calmDecay, c.bustStruggleRate = false, nil, 1.0
          c.alertRange = { 250, 450, 800, 1000, 1200 }
          c.copChaseOver, c.copChaseFarOver, c.copChaseMinCap, c.copChaseNear = { 3, 4, 5, 6, 8 }, 0.0, 0, nil
          c.bustCoastSpeed = nil
          c.bustTimeScale = { 1.0, 1.0, 0.85, 0.75, 0.6 }
          c.escapeDistanceScale = { 1.0, 1.1, 1.25, 1.4, 1.6 }
          T.log("old chase tuning (comparison: before escape-tuning)")
        end
        if mode:find("nosight") then c.carSight = false; T.log("carSight off (only the distance rule)") end
        -- _pin: the stars stay at the starting level (maxWanted): the
        -- autopilot's own crashes and the long-chase star otherwise raise
        -- them mid-run, so a "2 star" run was mostly a 3-4 star one
        if mode:find("pin") then c.maxWanted = stars; T.log("stars pinned at %d (maxWanted)", stars) end
        -- _nospot: London's carSpotRange off (the tuning before london-escape)
        if mode:find("nospot") then c.carSpotRange = nil; T.log("carSpotRange off (comparison)") end
        turnMode = mode:find("turn") ~= nil
        probeOff = mode:find("noprobe") ~= nil
        hard = mode:find("hard") ~= nil
        sr.noProbe = probeOff
        if probeOff then T.log("autopilot: no rays for fixed objects (_noprobe, comparison)") end
        if turnMode then T.log("autopilot: turns off the road at junctions (_turn)") end
        if mode:find("close") then closePlaceCar(T, tonumber(mode:match("start(%d)") or "")) end
        -- the autopilot's choices are random: seed<n> repeats a run's
        sr.seed = tonumber(mode:match("seed(%d+)") or "") or (os.time() % 100000)
        math.randomseed(sr.seed)
        T.log("autopilot seed %d", sr.seed)
      end },
    { at = 60, run = function(T)
        for _ = 1, sr.stars do api().raiseWanted("test") end
        local info = api().wantedInfo()
        T.log("wanted %d stars: cops %d, alert %.0f m, ram %s, escape %.0f m / %.1f s, bust %.2f s", info.stars, info.cops,
              info.alertRange, tostring(info.ram), info.escapeDistance, info.escapeTime, info.bustTime)
        local sp = cfg().carSpotRange
        T.log("car sight %s m, spot again %s m (city '%s')", tostring(cfg().carSightRange[math.min(sr.stars, 5)]),
              type(sp) == "table" and tostring(sp[math.min(sr.stars, #sp)]) or tostring(sp), string.lower(tostring(Level.Name)))
      end },
    { from = 61, to = 1e9, each = function(T, frame) srTick(T, frame) end },
    { at = 20000, done = true },
  }
end

-- the autopilot for other scenarios (routes.lua): start / tick / stop, a
-- chooser for the legs, the road graph and its state
F.ap = {
  start = function(T0) return apStart(T0) end,
  tick = function(T0, dt, vmax, copPos) apTick(T0, dt, vmax, copPos or {}) end,
  stop = function() apStop() end,
  daring = function(gap) ap.daring = gap end,
  setChooser = function(fn) chooser = fn end,
  newRoute = function(T0, why, back) return newRoute(T0, why, back) end,
  setLookahead = function(m) lookahead = m or 160 end,
  state = function() return ap end,
  graph = function() return G end,
  legPts = function(leg) return legPts(leg) end,
}

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.stars_run = starsRun()
end

return F
