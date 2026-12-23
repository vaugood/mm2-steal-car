-- Modtown Madness 2: cops have to see you (escaping on foot).
--
-- While you're on foot and wanted, the chasing cops only know where you are
-- while one of them can see you: you're within its sight range and nothing
-- in the city blocks the line between its car and you (a PHYS:Collide
-- segment, probed in short pieces: see "probes" below). What they saw last
-- is your last known position (LKP). Unseen, they drive to the LKP; once one
-- of them has got there (or as close as the roads allow) they search the
-- roads around it. If nobody spots you for `sightLoseTime` s after that,
-- you've lost them. Off the road network (parks, alleys, plazas: farther
-- than `sightOffRoadDistance` from any traffic lane) they see less far,
-- since they can't drive in after you and have to look from the road.
-- Search points are on the road network, preferably ones the LKP can be seen
-- from. A cop that gets no closer to where it's sent (the route's last leg
-- runs straight at the point: off the road it gets held up behind
-- buildings, on ledges, behind your parked car) is re-routed to a road
-- point near its target (`sightReroute*`, see route() below).
--
-- In a car (cfg.carSight, escape-tuning) the same, with a longer sight range
-- per star and the line ending at the car's roof: while a cop sees you the
-- cops' own chase follows the car; unseen, main.lua sends them to the LKP /
-- search points instead. Needs the modtown hook
-- (aiPoliceOfficer:SetChaseTarget); main.lua only calls this when the hook
-- has it and cfg.copSight (on foot) / cfg.carSight (in a car) is on.
--
-- Interface (main.lua):
--   S.start(pos)                   on foot and wanted: they know you're at pos
--   S.stop()                       in a car again, or not wanted
--   S.update(dt, here, chasers)    sets c.target / c.td on each chaser
--   S.lost()                       true once they've lost you
--   S.state(), S.stats(), S.copInfo(i)  for logs and tests
--   S.nearestRoad(p, maxR)         the nearest point on the road network

local S = {}

local cfg = nil
local log = function() end
local hud = function() end

local active = false
local lkp = nil            -- last known position (Vector3)
local seenNow = false
local unseenFor = 0        -- s since any cop saw you
local searched = false     -- a cop reached the LKP (or got as close as it can) since the last sighting
local searchedClose = false -- one really got there (within sightSearchRadius)
local lostFor = 0          -- s unseen since it was searched
local everSeen = false     -- a cop saw you since start()
local cops = {}            -- cop index -> per-cop state
local nextHudAt = 0
local stats = nil

local function newStats()
  return { probes = 0, probeTime = 0, maxProbeTime = 0, checks = 0, sightings = 0, lostSight = 0,
           lostBlocked = 0, lostRange = 0, searches = 0, maxUnseen = 0, offRoad = nil, range = nil,
           seenBy = nil, seenAt = nil,
           -- re-routing: times a cop was found stuck, re-routed, got to its road point, gave up;
           -- stuckCops: cop index -> times stuck
           stuck = 0, reroutes = 0, reached = 0, gaveUp = 0, stuckCops = {} }
end
stats = newStats()

local resend = nil         -- main.lua: fn(c) re-sends a chasing cop (a fresh ChaseVehicle)

function S.init(config, logFn, hudFn, resendFn)
  cfg = config
  log = logFn or log
  hud = hudFn or hud
  resend = resendFn
end

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b)
  local dx, dz = a.x - b.x, a.z - b.z
  return math.sqrt(dx * dx + dz * dz)
end

-------------------------------------------------------------------------------
-- distance to the road network: the outermost traffic lane of each AI-map
-- path side (one-way sides: the centre line), in a grid of 40 m cells.
-------------------------------------------------------------------------------
local CELL = 40
local grid = nil           -- "cx:cz" -> list of segments { ax, az, bx, bz }

local function cellKey(cx, cz) return cx * 100000 + cz end

local function addSegment(a, b)
  local seg = { a.x, a.z, b.x, b.z, a.y, b.y }
  local cx0, cx1 = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL)
  local cz0, cz1 = math.floor(math.min(a.z, b.z) / CELL), math.floor(math.max(a.z, b.z) / CELL)
  if (cx1 - cx0 + 1) * (cz1 - cz0 + 1) > 400 then return 0 end -- bad map data
  for cx = cx0, cx1 do
    for cz = cz0, cz1 do
      local k = cellKey(cx, cz)
      local list = grid[k]
      if not list then list = {}; grid[k] = list end
      list[#list + 1] = seg
    end
  end
  return 1
end

local function buildGrid()
  grid = {}
  local t0, segs = os.clock(), 0
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    if n >= 2 then
      for side = 0, 1 do
        local lanes = path:GetLaneCount(side)
        local prev = nil
        for s = 0, n - 1 do
          local p = lanes > 0 and path:GetLaneVertex(s, lanes - 1, side) or path:GetCenterVertex(s)
          if prev then segs = segs + addSegment(prev, p) end
          prev = p
        end
      end
    end
  end
  log("copsight: road grid %d segments in %.0f ms", segs, (os.clock() - t0) * 1000)
end

local function segDist(px, pz, s)
  local ax, az, bx, bz = s[1], s[2], s[3], s[4]
  local dx, dz = bx - ax, bz - az
  local l2 = dx * dx + dz * dz
  local k = 0
  if l2 > 0 then k = math.max(0, math.min(1, ((px - ax) * dx + (pz - az) * dz) / l2)) end
  local x, z = ax + dx * k - px, az + dz * k - pz
  return math.sqrt(x * x + z * z)
end

local ROAD_LEVEL = 3 -- the height difference counts this many times in nearestRoad

-- nearest point of segment s to (px, pz): distance, x, z, y
local function segNearest(px, pz, s, py)
  local ax, az, bx, bz = s[1], s[2], s[3], s[4]
  local dx, dz = bx - ax, bz - az
  local l2 = dx * dx + dz * dz
  local k = 0
  if l2 > 0 then k = math.max(0, math.min(1, ((px - ax) * dx + (pz - az) * dz) / l2)) end
  local x, z = ax + dx * k, az + dz * k
  local y = s[5] + (s[6] - s[5]) * k
  -- (a road on another level, above or below, counts as further off)
  local dy = py and (y - py) * ROAD_LEVEL or 0
  return math.sqrt((x - px) ^ 2 + (z - pz) ^ 2 + dy * dy), x, z, y
end

local function nearAny(x, z, list, r)
  if not list then return false end
  for _, q in ipairs(list) do
    local dx, dz = q.x - x, q.z - z
    if dx * dx + dz * dz < r * r then return true end
  end
  return false
end

-- The point on the road network (outer lane line) nearest p, within maxR,
-- skipping points within `avoidR` of any point in `avoid`. A height difference
-- counts ROAD_LEVEL times (not the road on the level above or below).
-- Returns the point (Vector3; y from the AI map, not the ground) and that
-- distance, or nil.
-- (foot-chase-3, cfg.roadPointLevel) points more than that many m above or
-- below p are skipped: the road "nearest" the sf sculpture pool (y 5) was
-- the raised road west of it (y 15), and cops sent there (re-routed, or to
-- the road's edge by you) drove across the pool and were stuck in it.
function S.nearestRoad(p, maxR, avoid, avoidR)
  if grid == nil then buildGrid() end
  local lvl = cfg and tonumber(cfg.roadPointLevel) or nil
  local n = math.ceil(maxR / CELL)
  local cx, cz = math.floor(p.x / CELL), math.floor(p.z / CELL)
  local bd, bx, bz, by = maxR, nil, nil, nil
  for x = cx - n, cx + n do
    for z = cz - n, cz + n do
      local list = grid[cellKey(x, z)]
      if list then
        for _, s in ipairs(list) do
          local d, qx, qz, qy = segNearest(p.x, p.z, s, p.y)
          if d < bd and not nearAny(qx, qz, avoid, avoidR or 0) and not (lvl and math.abs(qy - p.y) > lvl) then
            bd, bx, bz, by = d, qx, qz, qy
          end
        end
      end
    end
  end
  if not bx then return nil end
  return v(bx, by, bz), bd
end

-- Flat distance from p to the nearest traffic lane (outer lane line), up to
-- about one cell (40 m); farther returns `CELL`.
-- (foot-chase-2, play-test 28) a lane more than cfg.roadDistanceLevel m
-- above or below p (at the lane's nearest point) doesn't count: sf's AI
-- path 388 runs over the Ferry Building sculpture at y 18, and the pool
-- under it (y 5) read 0-14 m "from a lane". nil / false: flat (the old way)
function S.roadDistance(p)
  if grid == nil then buildGrid() end
  local cx, cz = math.floor(p.x / CELL), math.floor(p.z / CELL)
  local best = CELL
  local level = cfg and tonumber(cfg.roadDistanceLevel) or nil
  for x = cx - 1, cx + 1 do
    for z = cz - 1, cz + 1 do
      local list = grid[cellKey(x, z)]
      if list then
        for _, s in ipairs(list) do
          if level then
            local d, _, _, y = segNearest(p.x, p.z, s, nil)
            if d < best and math.abs(y - p.y) <= level then best = d end
          else
            local d = segDist(p.x, p.z, s)
            if d < best then best = d end
          end
        end
      end
    end
  end
  return best
end

-------------------------------------------------------------------------------
-- probes: is the line from a to b clear of the city?
-- PHYS:Collide(start, end) gathers the city polygons inside the segment's
-- bounds; a very long segment (the free camera's 1500 m one) can hit
-- sdlPage16::CollideSegment's "Primitive too large, raise maxPolys" case,
-- which corrupts memory (docs/lua-api-notes.md, "Renderer crash"). So the
-- line is probed in pieces of at most cfg.sightProbeStep m.
-------------------------------------------------------------------------------
function S.lineClear(a, b)
  local d = a:Dist(b)
  local n = math.max(1, math.ceil(d / cfg.sightProbeStep))
  local t0 = os.clock()
  local clear, hitAt = true, nil
  local prev = a
  for i = 1, n do
    local k = i / n
    local p = v(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, a.z + (b.z - a.z) * k)
    local hit = PHYS:Collide(prev, p)
    stats.probes = stats.probes + 1
    if hit then
      clear = false
      hitAt = d * ((i - 1) + hit.NormalizedDistance) / n
      S.lastHit = { y = hit.Point.y, ny = hit.Normal.y }
      break
    end
    prev = p
  end
  local ms = (os.clock() - t0) * 1000
  stats.probeTime = stats.probeTime + ms
  if ms > stats.maxProbeTime then stats.maxProbeTime = ms end
  return clear, hitAt
end

-- (foot-chase-4, sightDeepCover) how many of eight level lines from p,
-- sightCoverRange m long and sightCoverHeight m above p, are blocked: the sf
-- sculpture pool (its grass rim 2-5 m up, the sculpture's legs) blocks most,
-- the open Ferry Building apron few. Kept for 1 s while p stays within 2 m.
local coverAt = nil
function S.cover(p)
  local now = os.clock()
  if coverAt and now - coverAt.t < 1 and flat(coverAt, p) < 2 then return coverAt.n end
  local r, h = cfg.sightCoverRange or 20, cfg.sightCoverHeight or 1.5
  local n = 0
  local from = v(p.x, p.y + h, p.z)
  for k = 0, 7 do
    local a = k * math.pi / 4
    if not S.lineClear(from, v(p.x + math.sin(a) * r, p.y + h, p.z + math.cos(a) * r)) then n = n + 1 end
  end
  coverAt = { x = p.x, z = p.z, t = now, n = n }
  return n
end

-- (foot-chase-4, copFootStandOff) can a car drive straight from a to b (a
-- ped's feet) over flat open ground? The ground every 4 m along the way
-- within maxDy of b's height (no basin, ledge or steps; no ground: water)
-- and a line 0.8 m above it clear (walls, fences, railings). Returns ok and
-- why not.
function S.flatWay(a, b, maxDy)
  local d = flat(a, b)
  local n = math.max(1, math.floor(d / 4))
  for k = 1, n do
    local f = k / n
    local x, z = a.x + (b.x - a.x) * f, a.z + (b.z - a.z) * f
    local hit = PHYS:Collide(v(x, b.y + maxDy + 2, z), v(x, b.y - maxDy - 2, z))
    if not hit then return false, string.format("no ground %.0f m from you", d * (1 - f)) end
    if math.abs(hit.Point.y - b.y) > maxDy then
      return false, string.format("ground %.1f m off your height %.0f m from you", hit.Point.y - b.y, d * (1 - f))
    end
  end
  local clear, at = S.lineClear(v(a.x, b.y + 0.8, a.z), v(b.x, b.y + 0.8, b.z))
  if not clear then return false, string.format("blocked %.0f m from the cop", at or -1) end
  return true, "flat"
end

-------------------------------------------------------------------------------
-- the chase
-------------------------------------------------------------------------------
function S.reset()
  active, lkp, seenNow, unseenFor, searched, lostFor, cops, nextHudAt = false, nil, false, 0, false, 0, {}, 0
  grid = nil
  stats = newStats()
end

local function say(text)
  local now = os.clock()
  if now < nextHudAt then return end
  nextHudAt = now + 2.5
  hud(text)
end

function S.start(pos)
  -- they know where you are (the crime, or where you left the car), but
  -- nobody has you in sight yet
  active, lkp, seenNow, unseenFor, searched, lostFor, cops, searchedClose = true, pos, false, 0, false, 0, {}, false
  everSeen = false
  log("copsight: on (they know you're at %.0f, %.0f)", pos.x, pos.z)
end
-- a cop has seen you since start() (the car rule only counts a broken sight)
function S.everSeen() return active and everSeen end

function S.stop()
  if active then log("copsight: off") end
  active, cops = false, {}
end

function S.isActive() return active end
-- (cop-unstick) cop i was moved (copunstick.lua): its route state starts over
function S.forget(i) cops[i] = nil end
-- (loseTime: main.lua scales sightLoseTime by the wanted level)
function S.lost(loseTime) return active and lostFor >= (loseTime or cfg.sightLoseTime) end

-- Can the cop at `cp` see the player at `here`? (rng = sight range now)
-- Returns seen, distance, and where the line was blocked (m from the cop) or nil.
local targetHeight = nil   -- (S.update opts: in a car, the line ends at the roof)
local alwaysD = nil        -- (S.update opts: in a car, carSightAlways)
local function sees(cp, here, rng)
  local d = cp:Dist(here)
  if d > rng then return false, d, nil end
  if d < (alwaysD or cfg.sightAlways) then return true, d, nil end
  local eye = v(cp.x, cp.y + cfg.sightEyeHeight, cp.z)
  local head = v(here.x, here.y + (targetHeight or cfg.sightTargetHeight), here.z)
  local clear, at = S.lineClear(eye, head)
  return clear, d, at, (not clear) and S.lastHit or nil, eye.y
end

-------------------------------------------------------------------------------
-- re-routing: a cop that gets no closer to where it's sent (held up behind a
-- building, on a ledge, in a pocket off the road: the route's last leg runs
-- straight at the point) goes to a point on the road network instead: first
-- the road point nearest its target, then road points around the target,
-- away from the ones it already got stuck on the way to. Once there it
-- stays (looking) while the target stays put; a target that moves on (a
-- seen player running) or a new one starts over.
-------------------------------------------------------------------------------
local function resetProgress(st) st.pBest, st.pT, st.slowT, st.anchor = math.huge, 0, 0, nil end

local function dropDetour(st)
  st.detour, st.detourFor, st.detourKind, st.reachedAt, st.tries, st.avoid, st.gaveUp = nil, nil, nil, nil, 0, {}, false
  resetProgress(st)
end

-- Where cop `ci` (state st, at cp) should drive to get to `goal` (`key`
-- names the goal: "seen", "lkp" or a search point). Returns the point.
local function route(c, st, cp, goal, key, dt, now)
  local ci = c.i
  if st.goalKey ~= key then
    -- a new goal: keep a detour only if it's about the same place (lost
    -- sight of a player who was by the road point the cop already went to)
    if st.goal == nil or flat(goal, st.goal) > cfg.sightRerouteKeep then dropDetour(st) else resetProgress(st) end
    st.goalKey = key
  elseif st.detour and flat(goal, st.detourFor) > cfg.sightRerouteKeep then
    dropDetour(st) -- the target moved on: straight at it again
  end
  st.goal = goal
  local presnap = nil
  if not st.detour and cfg.sightRouteNear and flat(cp, goal) > cfg.sightRouteNear then
    presnap = S.nearestRoad(goal, CELL)
  end
  local aim = st.detour or presnap or goal
  local da = flat(cp, aim)
  if st.detour and da < cfg.sightRerouteReach then
    if not st.reachedAt then
      st.reachedAt = now
      stats.reached = stats.reached + 1
      log("copsight: cop #%d got to its road point (%s), %.0f m from its target", ci, st.detourKind, flat(cp, goal))
    end
    return aim
  end
  -- stuck: no closer for a while and still about where it was (held up),
  -- or no closer for a long while (driving round in circles); a cop
  -- driving away is usually just taking the long way round
  -- (slowT: s it has stayed within sightRerouteMoved m of one spot)
  if da < st.pBest - cfg.sightRerouteGain then
    st.pBest, st.pT, st.slowT, st.anchor = da, 0, 0, cp
  else
    st.pT = st.pT + dt
    if st.anchor == nil or flat(cp, st.anchor) > cfg.sightRerouteMoved then
      st.anchor, st.slowT = cp, 0
    else
      st.slowT = st.slowT + dt
    end
  end
  -- (a cop that sees you stays where it is: sent off to the road it would
  -- only lose sight of you)
  if key == "seen" and st.sees then st.pT, st.slowT, st.anchor = 0, 0, cp end
  if st.gaveUp or da < cfg.sightRerouteMin
     or (st.slowT < cfg.sightRerouteTime and st.pT < cfg.sightRerouteLong) then return aim end

  -- stuck
  stats.stuck = stats.stuck + 1
  stats.stuckCops[ci] = (stats.stuckCops[ci] or 0) + 1
  resetProgress(st)
  st.tries = (st.tries or 0) + 1
  st.avoid = st.avoid or {}
  st.avoid[#st.avoid + 1] = aim
  if st.detour and resend and st.slowT >= cfg.sightRerouteTime then
    -- held up on the way to a road point too: wedged (backing up and
    -- driving into the same wall). A fresh chase resets its driving; one
    -- wedged again after that is dropped from the chase (another comes)
    st.wedged = (st.wedged or 0) + 1
    local drop = st.wedged > cfg.sightRerouteResends
    if drop then stats.dropped = (stats.dropped or 0) + 1 else stats.resent = (stats.resent or 0) + 1 end
    log("copsight: cop #%d wedged %.0f m from its road point: %s", ci, da, drop and "dropped" or "re-sent")
    resend(c, drop)
    if drop then return aim end
  end
  if st.tries > cfg.sightRerouteTries then
    st.gaveUp = true
    stats.gaveUp = stats.gaveUp + 1
    log("copsight: cop #%d stuck %.0f m from its target (%s) after %d re-routes: gives up on it", ci, flat(cp, goal), key, st.tries - 1)
    return aim
  end
  local pt, kind = nil, nil
  if not st.detour and not presnap then
    -- the target off the road: the nearest road point to it
    local snap, sd = S.nearestRoad(goal, cfg.sightRerouteSnap)
    if snap and sd > 8 and flat(snap, cp) > cfg.sightRerouteReach then pt, kind = snap, "nearest road" end
  end
  if not pt then
    -- (the target is on the road, or that didn't work): around it
    for _ = 1, 12 do
      local a = math.random() * 2 * math.pi
      local r = cfg.sightRerouteSpread * (0.4 + 0.6 * math.random())
      local q = v(goal.x + math.sin(a) * r, goal.y, goal.z + math.cos(a) * r)
      local snap = S.nearestRoad(q, CELL, st.avoid, cfg.sightRerouteAvoid)
      if snap and flat(snap, cp) > cfg.sightRerouteMin then pt, kind = snap, "road nearby"; break end
    end
  end
  if not pt then
    st.gaveUp = true
    stats.gaveUp = stats.gaveUp + 1
    log("copsight: cop #%d stuck %.0f m from its target (%s), no road point to send it to: gives up on it", ci, flat(cp, goal), key)
    return aim
  end
  stats.reroutes = stats.reroutes + 1
  log("copsight: cop #%d stuck %.0f m from %s (%s, %.0f m off the road): re-routed to the %s point (%.0f, %.0f), %.0f m away, %.0f m from the target",
      ci, da, st.detour and "its road point" or "its target", key, S.roadDistance(cp), kind, pt.x, pt.z, flat(cp, pt), flat(pt, goal))
  st.detour, st.detourFor, st.detourKind, st.reachedAt = pt, goal, kind, nil
  return pt
end

-- A point to search: random, about sightSearchSpread around the LKP, on the
-- road network (sightSearchOnRoads); of sightSearchTries such points, the
-- first one the LKP can be seen from (a clear line, within sight range),
-- else the last.
-- (foot-chase-3, sightSearchAvoidDeep) does the straight line from a to b
-- cross a place deep off the road network (sightDeepOffRoad m from a lane)?
function S.crossesDeep(a, b)
  local d = flat(a, b)
  local n = math.floor(d / 5)
  for k = 1, n - 1 do
    local f = k / n
    local p = v(a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f)
    if S.roadDistance(p) >= (cfg.sightDeepOffRoad or 28) then return true end
  end
  return false
end

function S.searchPoint(at, from)
  -- (foot-chase-3, sightSearchLevel) road points more than
  -- roadDistanceLevel m above or below where they last saw you aren't
  -- searched (as they don't count as "the road" there): sf's AI path 388
  -- runs over the Ferry Building sculpture (y 12-18) above its pool (y 5),
  -- and a cop sent there drove across the grass rim and rolled down into
  -- the pool (busted there, pt28_hide to=1_pool). Off-level points are
  -- skipped (up to as many extra tries). false: any height (the old way)
  local level = cfg.sightSearchLevel and tonumber(cfg.roadDistanceLevel) or nil
  local tries = math.max(1, cfg.sightSearchTries)
  local q, last, valid = nil, nil, 0
  for _ = 1, tries * ((level or cfg.sightSearchRoadOnly or cfg.sightSearchAvoidDeep) and 2 or 1) do
    local a = math.random() * 2 * math.pi
    local r = cfg.sightSearchSpread * (0.4 + 0.6 * math.random())
    q = v(at.x + math.sin(a) * r, at.y, at.z + math.cos(a) * r)
    local snapped = nil
    if cfg.sightSearchOnRoads then snapped = S.nearestRoad(q, CELL); q = snapped or q end
    if cfg.sightSearchOnRoads and cfg.sightSearchRoadOnly and not snapped then
      -- (foot-chase-3, sightSearchRoadOnly) no lane near it: not searched
      stats.searchOffRoad = (stats.searchOffRoad or 0) + 1
    elseif level and math.abs(q.y - at.y) > level then
      stats.searchOffLevel = (stats.searchOffLevel or 0) + 1
    elseif from and cfg.sightSearchAvoidDeep and S.crossesDeep(from, q) then
      -- (foot-chase-3) the cop's way there (its route's last leg runs
      -- straight) crosses a place deep off the road: cops sent across the sf
      -- sculpture's grass rim to a search point dropped into the pool and
      -- were stuck in it, beside you (pt28_hide to=3_pool)
      stats.searchDeep = (stats.searchDeep or 0) + 1
    else
      valid, last = valid + 1, q
      if cfg.sightSearchTries <= 1 then break end
      if flat(q, at) < cfg.sightRange then
        -- (the AI map's height is about the road's)
        local eye = v(q.x, q.y + 0.6 + cfg.sightEyeHeight, q.z)
        local head = v(at.x, at.y + cfg.sightTargetHeight, at.z)
        if S.lineClear(eye, head) then
          stats.searchViews = (stats.searchViews or 0) + 1
          return q, valid
        end
      end
      if valid >= tries then break end
    end
  end
  stats.searchBlind = (stats.searchBlind or 0) + 1
  -- (none valid: the road point nearest the LKP, else the last point)
  if not last and cfg.sightSearchRoadOnly then last = S.nearestRoad(at, 80) end
  return last or q, nil
end

-- chasers: list of { i, cop, d } (main.lua); sets c.target (where it
-- should drive) and c.td (its distance to that). still: the player isn't
-- moving; noneLeft: no cop could come (all wrecked or cooling down).
-- opts (in a car, main.lua): { range = sight range, targetHeight = m above
-- `here` the sight line ends }; nil: on foot (sightRange / sightRangeOffRoad).
function S.update(dt, here, chasers, still, noneLeft, opts)
  if not active then return end
  local now = os.clock()
  local offRoad = S.roadDistance(here)
  local rng = offRoad > cfg.sightOffRoadDistance and cfg.sightRangeOffRoad or cfg.sightRange
  -- (foot-chase-3) deep in a place off the road network (sightDeepOffRoad m
  -- or more from a lane), sightRangeDeep: the sf sculpture pool is 31-32 m
  -- from the plaza's lane, and a cop waiting at the road's edge saw you in
  -- it from 26-30 m for a minute on end (London's park, 40 m in, was out of
  -- the 35 m range from its edge). nil: sightRangeOffRoad (the old way)
  stats.cover = nil
  if not opts and cfg.sightRangeDeep and offRoad >= (cfg.sightDeepOffRoad or 28) then
    -- (foot-chase-4, sightDeepCover) ...in cover only: on the open Ferry
    -- Building apron (28 m from a lane) a cop 24 m off couldn't see you
    local cover = tonumber(cfg.sightDeepCover)
    local n = cover and S.cover(here) or nil
    stats.cover = n
    if not cover or n >= cover then
      rng = math.min(rng, cfg.sightRangeDeep)
    else
      stats.openDeep = (stats.openDeep or 0) + dt
    end
  end
  if opts and opts.range then rng = opts.range end
  -- (in a car, opts.spotRange: once they've lost sight of you, a cop has to
  -- get this close to spot you again; keeping you in sight works out to
  -- `rng`. London's long straight roads: round a corner, the cop that comes
  -- round it after you saw you again 50-90 m down the next road)
  local spotRng = rng
  if opts and opts.spotRange and everSeen and not seenNow then spotRng = math.min(rng, opts.spotRange) end
  targetHeight = opts and opts.targetHeight or nil
  alwaysD = opts and opts.always or nil
  stats.offRoad, stats.range = offRoad, rng

  local seenBy, seenD = nil, nil
  for _, c in ipairs(chasers) do
    local st = cops[c.i]
    if not st then
      -- stagger the first checks so they don't all land in one frame
      st = { checkIn = (c.i % 4) * cfg.sightInterval / 4, sees = false, best = math.huge, stall = 0, tries = 0, avoid = {} }
      resetProgress(st)
      cops[c.i] = st
    end
    local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
    c.pos = cp
    st.checkIn = st.checkIn - dt
    if st.checkIn <= 0 then
      st.checkIn = cfg.sightInterval
      st.sees, st.d, st.hitAt, st.hit, st.eyeY = sees(cp, here, spotRng)
      st.rng = spotRng
      stats.checks = stats.checks + 1
      -- (foot-cops) its officer is out on foot: his eyes count too (only
      -- with a clear line, however close)
      if c.officer and not st.sees then
        local f = c.officer
        local d = f:Dist(here)
        if d <= spotRng and S.lineClear(v(f.x, f.y + 1.6, f.z), v(here.x, here.y + (targetHeight or cfg.sightTargetHeight), here.z)) then
          st.sees, st.d, st.hitAt = true, d, nil
          stats.officerSaw = (stats.officerSaw or 0) + 1
        end
      end
    end
    if st.sees and (seenD == nil or st.d < seenD) then seenBy, seenD = c.i, st.d end
  end

  if seenBy then
    if not seenNow then
      stats.sightings = stats.sightings + 1
      log("copsight: spotted by cop #%d at %.0f m (unseen %.1f s, %.0f m off the road)", seenBy, seenD, unseenFor, offRoad)
      if stats.lostSight > 0 then say("Spotted!") end
    end
    seenNow, lkp, unseenFor, searched, lostFor, searchedClose = true, here, 0, false, 0, false
    everSeen = true
    stats.seenBy, stats.seenAt = seenBy, now
    for _, st in pairs(cops) do st.best, st.stall, st.search, st.atLkp = math.huge, 0, nil, nil end
  else
    if seenNow then
      stats.lostSight = stats.lostSight + 1
      -- why: the cop that saw last is now out of range, or the line is blocked
      local last = stats.seenBy and cops[stats.seenBy]
      local why = "no chaser"
      if last and last.hitAt then
        stats.lostBlocked = stats.lostBlocked + 1
        why = string.format("cop #%d %.0f m off, line blocked %.0f m from it", stats.seenBy, last.d or -1, last.hitAt)
      elseif last and last.d then
        stats.lostRange = stats.lostRange + 1
        why = string.format("cop #%d %.0f m off, out of range (%.0f m)", stats.seenBy, last.d, last.rng or rng)
      end
      stats.lostWhy = why
      log("copsight: out of sight at %.0f, %.0f (%.0f m off the road, sight range %.0f m%s): %s", lkp.x, lkp.z, offRoad, rng,
          stats.cover and string.format(", cover %d/8", stats.cover) or "", why)
      say("Out of sight")
    end
    seenNow = false
    unseenFor = unseenFor + dt
    if unseenFor > stats.maxUnseen then stats.maxUnseen = unseenFor end
  end

  -- where each cop goes: you (seen), the LKP, or a search point around it
  for _, c in ipairs(chasers) do
    local st = cops[c.i]
    -- (foot-cops) its officer out on foot looks for you, the car waits
    local cp = c.officer or c.pos
    local goal, key
    if seenNow then
      goal, key = here, "seen"
    else
      local dl = flat(cp, lkp)
      -- got there, or as close as the roads allow
      if dl < st.best - 5 then st.best, st.stall = dl, 0 else st.stall = st.stall + dt end
      local onLkp = st.goalKey == "lkp"
      if cfg.sightReroute and onLkp and st.detour and st.reachedAt then
        -- re-routed to the road point nearest the LKP and got there: it
        -- looked from as close as a car gets
        -- (it doesn't count as having looked at the LKP itself: standing
        -- where they last saw you still doesn't lose them)
        st.atLkp = true
      elseif cfg.sightReroute and onLkp and st.gaveUp then
        st.atLkp = true
      end
      local arrived = dl < cfg.sightSearchRadius or st.atLkp
                      or (not cfg.sightReroute and st.stall >= cfg.sightSearchStall and dl < cfg.sightSearchReach)
      if dl < cfg.sightSearchRadius then searchedClose = true end
      if arrived and not searched then
        searched = true
        stats.searches = stats.searches + 1
        log("copsight: cop #%d searching around the last known position (%.0f m from it)", c.i, dl)
        say("The cops are searching")
      end
      if arrived then
        -- a new search point: none yet, time's up, got there (it stops
        -- ~12.5 m short of a point by itself), or it was stuck on the way
        local done = st.search and st.goalKey == st.searchKey
                     and ((st.detour and st.reachedAt) or st.gaveUp)
        if st.search == nil or now >= st.searchUntil or flat(cp, st.search) < cfg.sightRerouteReach or done then
          st.search = S.searchPoint(lkp, cp)
          st.searchUntil = now + cfg.sightSearchHop
          st.searchN = (st.searchN or 0) + 1
          st.searchKey = "search " .. st.searchN
          log("copsight: cop #%d search point %d at (%.0f, %.0f, %.0f), %.0f m from the last known position (y %.0f)",
              c.i, st.searchN, st.search.x, st.search.y, st.search.z, flat(st.search, lkp), lkp.y)
        end
      end
      if st.search then goal, key = st.search, st.searchKey else goal, key = lkp, "lkp" end
    end
    if cfg.sightReroute and not c.officer then
      goal = route(c, st, cp, goal, key, dt, now)
    else
      st.goalKey = key
    end
    c.target = goal
    c.td = rawequal(goal, here) and c.d or goal:Dist(cp)
  end
  -- Nobody chasing: if no cop can come, or you keep moving (main.lua only
  -- dispatches a far cop to a player who stands still, like in a car),
  -- the time counts as if they had searched.
  if opts and opts.holdLost then
    -- (chase-fixes, in a car) sitting still near where they last saw you:
    -- the count holds (main.lua, carSightStillHold)
    stats.held = (stats.held or 0) + dt
  elseif #chasers == 0 and (noneLeft or not still) then
    lostFor = lostFor + dt
  elseif not seenNow then
    local rate = 0
    if searched and (searchedClose or flat(here, lkp) > cfg.sightSearchRadius) then
      -- (a cop that got stuck short of the LKP hasn't looked there: you
      -- don't lose them by staying where they last saw you)
      rate = 1
    end
    if not opts and everSeen and cfg.sightLoseOffRoad and offRoad > cfg.sightOffRoadDistance
       and (not searched or cfg.sightLoseOffRoadAlways) then
      -- (pt27-fixes, play-test 27) on foot, hidden off the road network
      -- where no car gets (the sf sculpture's pool): the cops never reached
      -- the last known position, so the search never started and you never
      -- lost them (unseen 30-45 s). There the count runs anyway, at this rate
      -- (foot-chase-2, play-test 28: also once the search has started
      -- (sightLoseOffRoadAlways): a far cop that "gave up" on the LKP set
      -- `searched`, and hidden where they last saw you the count froze)
      rate = math.max(rate, tonumber(cfg.sightLoseOffRoad) or 0.5)
      stats.offRoadLose = (stats.offRoadLose or 0) + dt
    end
    if not opts and everSeen and cfg.sightLoseFar and #chasers > 0 then
      -- (foot-chase-2, play-test 28) on foot, unseen, and every chasing cop
      -- far off (a close-in cop that overshot a turning ped was routed 300+
      -- m away and no search ever started): the count runs at full rate
      local far = true
      for _, c in ipairs(chasers) do
        if c.pos and flat(c.pos, here) < cfg.sightLoseFar then far = false; break end
      end
      if far then
        rate = math.max(rate, 1)
        stats.farLose = (stats.farLose or 0) + dt
      end
    end
    lostFor = lostFor + dt * rate
  end
end

-- per chasing cop, for logs: { key = what it's after, detour = road point or
-- nil, kind, reached, tries, stuckFor = s without progress, sees, d, hitAt }
function S.copInfo(i)
  local st = cops[i]
  if not st then return nil end
  return { key = st.goalKey, detour = st.detour, kind = st.detourKind, reached = st.reachedAt ~= nil,
           tries = st.tries or 0, gaveUp = st.gaveUp, stuckFor = st.slowT or 0, noProgress = st.pT or 0,
           sees = st.sees, d = st.d, hitAt = st.hitAt, hit = st.hit, eyeY = st.eyeY }
end

function S.state()
  return { active = active, seen = seenNow, lkp = lkp, unseenFor = unseenFor, searched = searched, lostFor = lostFor }
end

function S.stats() return stats end

-- one line for logs: "seen" / "unseen 4.2 s, searching 1.0 s"
function S.status()
  if not active then return "off" end
  if seenNow then return "seen" end
  return string.format("unseen %.1fs%s", unseenFor, searched and string.format(", searched %.1fs", lostFor) or "")
end

return S
