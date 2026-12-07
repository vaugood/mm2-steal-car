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
--
-- In a car nothing changes (the old rule in main.lua: the cops' own AI
-- follows the car). Needs the modtown hook (aiPoliceOfficer:SetChaseTarget);
-- main.lua only calls this when the hook has it and cfg.copSight is on.
--
-- Interface (main.lua):
--   S.start(pos)                   on foot and wanted: they know you're at pos
--   S.stop()                       in a car again, or not wanted
--   S.update(dt, here, chasers)    sets c.target / c.td on each chaser
--   S.lost()                       true once they've lost you
--   S.state(), S.stats()           for logs and tests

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
local cops = {}            -- cop index -> per-cop state
local nextHudAt = 0
local stats = nil

local function newStats()
  return { probes = 0, probeTime = 0, maxProbeTime = 0, checks = 0, sightings = 0, lostSight = 0,
           searches = 0, maxUnseen = 0, offRoad = nil, range = nil, seenBy = nil, seenAt = nil }
end
stats = newStats()

function S.init(config, logFn, hudFn)
  cfg = config
  log = logFn or log
  hud = hudFn or hud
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
  local seg = { a.x, a.z, b.x, b.z }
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

-- Flat distance from p to the nearest traffic lane (outer lane line), up to
-- about one cell (40 m); farther returns `CELL`.
function S.roadDistance(p)
  if grid == nil then buildGrid() end
  local cx, cz = math.floor(p.x / CELL), math.floor(p.z / CELL)
  local best = CELL
  for x = cx - 1, cx + 1 do
    for z = cz - 1, cz + 1 do
      local list = grid[cellKey(x, z)]
      if list then
        for _, s in ipairs(list) do
          local d = segDist(p.x, p.z, s)
          if d < best then best = d end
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
      break
    end
    prev = p
  end
  local ms = (os.clock() - t0) * 1000
  stats.probeTime = stats.probeTime + ms
  if ms > stats.maxProbeTime then stats.maxProbeTime = ms end
  return clear, hitAt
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
  log("copsight: on (they know you're at %.0f, %.0f)", pos.x, pos.z)
end

function S.stop()
  if active then log("copsight: off") end
  active, cops = false, {}
end

function S.isActive() return active end
function S.lost() return active and lostFor >= cfg.sightLoseTime end

-- Can the cop at `cp` see the player at `here`? (rng = sight range now)
local function sees(cp, here, rng)
  local d = cp:Dist(here)
  if d > rng then return false, d end
  if d < cfg.sightAlways then return true, d end
  local eye = v(cp.x, cp.y + cfg.sightEyeHeight, cp.z)
  local head = v(here.x, here.y + cfg.sightTargetHeight, here.z)
  return (S.lineClear(eye, head)), d
end

-- chasers: list of { i, cop, d } (main.lua); sets c.target (where it
-- should drive) and c.td (its distance to that). still: the player isn't
-- moving; noneLeft: no cop could come (all wrecked or cooling down).
function S.update(dt, here, chasers, still, noneLeft)
  if not active then return end
  local now = os.clock()
  local offRoad = S.roadDistance(here)
  local rng = offRoad > cfg.sightOffRoadDistance and cfg.sightRangeOffRoad or cfg.sightRange
  stats.offRoad, stats.range = offRoad, rng

  local seenBy, seenD = nil, nil
  for _, c in ipairs(chasers) do
    local st = cops[c.i]
    if not st then
      -- stagger the first checks so they don't all land in one frame
      st = { checkIn = (c.i % 4) * cfg.sightInterval / 4, sees = false, best = math.huge, stall = 0 }
      cops[c.i] = st
    end
    local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
    c.pos = cp
    st.checkIn = st.checkIn - dt
    if st.checkIn <= 0 then
      st.checkIn = cfg.sightInterval
      st.sees, st.d = sees(cp, here, rng)
      stats.checks = stats.checks + 1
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
    stats.seenBy, stats.seenAt = seenBy, now
    for _, st in pairs(cops) do st.best, st.stall, st.search = math.huge, 0, nil end
  else
    if seenNow then
      stats.lostSight = stats.lostSight + 1
      log("copsight: out of sight at %.0f, %.0f (%.0f m off the road, sight range %.0f m)", lkp.x, lkp.z, offRoad, rng)
      say("Out of sight")
    end
    seenNow = false
    unseenFor = unseenFor + dt
    if unseenFor > stats.maxUnseen then stats.maxUnseen = unseenFor end
  end

  -- where each cop goes: you (seen), the LKP, or a search point around it
  for _, c in ipairs(chasers) do
    local st = cops[c.i]
    local cp = c.pos
    if seenNow then
      c.target, c.td = here, c.d
    else
      local dl = flat(cp, lkp)
      -- got there, or as close as the roads allow (no 5 m closer for a while)
      if dl < st.best - 5 then st.best, st.stall = dl, 0 else st.stall = st.stall + dt end
      local arrived = dl < cfg.sightSearchRadius
                      or (st.stall >= cfg.sightSearchStall and dl < cfg.sightSearchReach)
      if dl < cfg.sightSearchRadius then searchedClose = true end
      if arrived and not searched then
        searched = true
        stats.searches = stats.searches + 1
        log("copsight: cop #%d searching around the last known position (%.0f m from it)", c.i, dl)
        say("The cops are searching")
      end
      if arrived and (st.search == nil or now >= st.searchUntil or flat(cp, st.search) < 8) then
        local a = math.random() * 2 * math.pi
        local r = cfg.sightSearchSpread * (0.4 + 0.6 * math.random())
        st.search = v(lkp.x + math.sin(a) * r, lkp.y, lkp.z + math.cos(a) * r)
        st.searchUntil = now + cfg.sightSearchHop
      end
      c.target = st.search or lkp
      c.td = c.target:Dist(cp)
    end
  end
  -- Nobody chasing: if no cop can come, or you keep moving (main.lua only
  -- dispatches a far cop to a player who stands still, like in a car),
  -- the time counts as if they had searched.
  if #chasers == 0 and (noneLeft or not still) then
    lostFor = lostFor + dt
  elseif searched and not seenNow and (searchedClose or flat(here, lkp) > cfg.sightSearchRadius) then
    -- (a cop that got stuck short of the LKP hasn't looked there: you
    -- don't lose them by staying where they last saw you)
    lostFor = lostFor + dt
  end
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
