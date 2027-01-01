-- Modtown Madness 2: the driver of a carjacked car
--
-- When you take a traffic car on foot (main.lua, "carjack"), its driver
-- gets out: a stock pedestrian (pedScriptedPed, a random model and outfit)
-- appears at the driver's door, stands there shocked for a moment, either
-- falls (the stock dive, moved by us: animations play in place) or not,
-- then runs off away from the car and you, and walks on. Once it's far from
-- you it is put away (scripted peds can't be removed, so they're pooled).
--
-- Ground: the peds' own (hook) snap stays off, as for the player's ped: it
-- probes with an unbounded radius and crashes the game in some rooms
-- (docs/lua-api-notes.md, "Ped ground snap"). Feet go on the ground with a
-- short PHYS:Collide here (groundSnapAbove / groundSnapBelow).
--
-- The officer of a police car you steal (main.lua, "stealing police cars")
-- gets out the same way; with copStealOfficer = "stay" it doesn't run: it
-- backs off a few metres and stands, turned to face you (eject's opts).
--
-- Where it runs (carjackFleeKerb, "kerb flee"): to the nearest pavement,
-- read from the AI map's sidewalk lines (the line the city's own peds walk;
-- aiPath:GetSidewalkVertex), going round the car's front or back when that
-- pavement is on the car's far side and paying extra for one across the
-- road's centre line (oncoming traffic). Before each leg that crosses road
-- it looks at the traffic (cars, cops, your car: where each will be over the
-- next few seconds against where it will be) and waits at the kerb or the
-- door for a gap. Then it runs along the pavement away from you, on to the
-- next pavement at a junction, walks once it has run carjackKerbRun, and is
-- put away once it's carjackDriverHideDist from you and out of your sight.
-- Then it goes back to normal life (carjackDriverStay, "stays about"):
-- with the modtown hook (ped-handoff) it is handed to the city's own ped AI
-- (carjackHandoff): a city ped of the same model is put on its pavement at
-- its feet, walking its way, in its outfit (aiPedestrian:PlaceOnPath), and
-- the scripted one is put away the same frame; from then on the game owns
-- it. Until that works (no such ped yet, or the stock hook) it stays about
-- as a scripted pedestrian: it walks the pavements on (turning back at a
-- dead end), dives out of your way when you drive or sprint at it, and is
-- put away only out of your sight (carjackDriverStayHide) or far off
-- (carjackDriverStayFar).
-- With carjackFleeKerb off it runs straight away from the car and you,
-- turning only at walls (the old way; no pavement data needed).
--
-- Nearby pedestrians react (carjackStartle): peddodge.startle, the stock
-- dives and braces, away from the car; ones already walking away from it
-- run off (pedStartleRun).
--
-- Tunables: carjackDriver* (and copStealOfficer*), carjackKerb*,
-- carjackCross*, carjackStartle* in config.lua.

local C = {}
local peddodge = require("scripts/ModtownMadness/peddodge")
local reactions = require("scripts/ModtownMadness/reactions")  -- (play-fixes-7: live(amb), not the game's frozen pool)

local cfg, log = nil, function() end
local pool = {}       -- { p = pedScriptedPed, name = ..., busy = bool }
local drivers = {}    -- active drivers, oldest first
local handed = {}     -- drivers handed to the city's ped AI (phase "ambient"), followed until the game recycles them
local keepAlive = {}  -- peds are never released (their level instance stays)
local stats = { spawned = 0, falls = 0, hidden = 0, recycled = 0, blocked = 0,
                kerb = 0, noKerb = 0, around = 0, crossCentre = 0, crossWaits = 0, crossWaitTime = 0,
                crossGaveUp = 0, hops = 0, lineEnds = 0, outOfSight = 0, startled = 0, gridMs = -1, gridSegs = 0,
                -- staying about (carjackDriverStay): dives out of your way, turns
                -- back at a dead end, put away far off in sight, recycled while
                -- in sight (a pop: the pool ran out)
                dodges = 0, turnBacks = 0, farHidden = 0, recycledSeen = 0,
                -- hand-off to the city's ped AI (carjackHandoff): done, tries
                -- with no ped of that model to be had, refused by the hook,
                -- donors off the free list / off another path, metres between
                -- the driver and where the ped was put (sum, max), handed peds
                -- later recycled by the game
                handoffs = 0, handoffNoDonor = 0, handoffRefused = 0, handoffFree = 0, handoffFar = 0,
                handoffErr = 0, handoffMaxErr = 0, handoffGone = 0 }
-- the player's motion (C.update): flat velocity, smoothed, for the dodges
local motion = { pos = nil, vx = 0, vz = 0 }
local hiddenSpot = Vector3(9000, -200, 9000)

-- the stock dive (anim/pedmodel_*.csv, 30 fps): WALK_xDIVE 24 frames +
-- xDIVE_GROUNDx 10 move the body, GROUND_STANDx 44 gets up (as main.lua)
local DIVE_MOVE_TIME = 34 / 30
local DIVE_TOTAL_TIME = (24 + 10 + 44) / 30

local function v(x, y, z) return Vector3(x, y, z) end

local function flatUnit(a)
  local len = math.sqrt(a.x * a.x + a.z * a.z)
  if len < 1e-6 then return v(0, 0, 1) end
  return v(a.x / len, 0, a.z / len)
end

local function rotate(d, a)  -- about y
  local c, s = math.cos(a), math.sin(a)
  return v(d.x * c + d.z * s, 0, -d.x * s + d.z * c)
end

local function prop(p, name)
  local ok, val = pcall(function() return p[name] end)
  if ok then return val end
  return nil
end

-- body facing `dir` (peds face -Z, like cars)
local function faceMatrix(pos, dir)
  local back = v(-dir.x, 0, -dir.z)
  local side = v(back.z, 0, -back.x)  -- up x back
  return Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, pos.x, pos.y, pos.z)
end

local function ownSnap(p) return cfg.ownGroundSnap and prop(p, "SnapToGround") ~= nil end

-- feet at `pos`, on the ground below it (keeps the height where there's none)
local function place(p, pos)
  if not ownSnap(p) then p:SetPosition(pos) return end
  local hit = PHYS:Collide(pos + v(0, cfg.groundSnapAbove, 0), pos - v(0, cfg.groundSnapBelow, 0))
  local y = hit and hit.Point.y or pos.y
  p:SetPosition(v(pos.x, y, pos.z))
end

local function wallAhead(pos, dir, dist)
  local o = pos + v(0, cfg.wallCheckHeight, 0)
  return PHYS:Collide(o, o + dir * dist) ~= nil
end

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

-------------------------------------------------------------------------------
-- pavements: the AI map's sidewalk lines (kerb flee)
-------------------------------------------------------------------------------
-- lines[n] = { path = index, side = 0/1, pts = { Vector3 } } (sidewalk 0 of
-- that path side: the line the city's own peds walk); grid: 20 m cells ->
-- { line, k } (segment pts[k] .. pts[k + 1]). Built the first time a driver
-- needs it (sf: see stats.gridMs).
local CELL = 20
local lines, grid = nil, nil

local function cellKey(cx, cz) return cx * 100000 + cz end

local function buildGrid()
  local t0 = os.clock()
  lines, grid = {}, {}
  local segs = 0
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    if n >= 2 then
      for side = 0, 1 do
        if path:GetSidewalkCount(side) > 0 then
          local pts = {}
          for s = 0, n - 1 do pts[#pts + 1] = path:GetSidewalkVertex(s, 0, side) end
          local line = { path = i, side = side, pts = pts }
          lines[#lines + 1] = line
          for k = 1, n - 1 do
            local a, b = pts[k], pts[k + 1]
            local len = flat(a, b)
            if len > 0.05 and len < cfg.carjackKerbMaxSeg then
              local cx0, cx1 = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL)
              local cz0, cz1 = math.floor(math.min(a.z, b.z) / CELL), math.floor(math.max(a.z, b.z) / CELL)
              for cx = cx0, cx1 do
                for cz = cz0, cz1 do
                  local key = cellKey(cx, cz)
                  local list = grid[key]
                  if not list then list = {}; grid[key] = list end
                  list[#list + 1] = { line = line, k = k }
                end
              end
              segs = segs + 1
            end
          end
        end
      end
    end
  end
  stats.gridMs = (os.clock() - t0) * 1000
  stats.gridSegs = segs
  log("carjack: %d sidewalk segments (%d lines) in %.0f ms", segs, #lines, stats.gridMs)
end

-- every sidewalk segment with a cell within r of p (may repeat)
local function segsNear(p, r)
  if not grid then buildGrid() end
  local out, seen = {}, {}
  for cx = math.floor((p.x - r) / CELL), math.floor((p.x + r) / CELL) do
    for cz = math.floor((p.z - r) / CELL), math.floor((p.z + r) / CELL) do
      local list = grid[cellKey(cx, cz)]
      if list then
        for _, e in ipairs(list) do
          if not seen[e] then seen[e] = true; out[#out + 1] = e end
        end
      end
    end
  end
  return out
end

-- nearest point of segment a..b to p (flat; y from the segment), and k 0..1
local function nearestOn(a, b, p)
  local dx, dz = b.x - a.x, b.z - a.z
  local l2 = dx * dx + dz * dz
  local k = 0
  if l2 > 0 then k = math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / l2)) end
  return a + (b - a) * k, k
end

-- the pavement line's point nearest p within r m, and the line's direction there
function C.pavementNear(p, r)
  local best, at, dir = r, nil, nil
  for _, e in ipairs(segsNear(p, r)) do
    local a, b = e.line.pts[e.k], e.line.pts[e.k + 1]
    local q = nearestOn(a, b, p)
    local d = flat(q, p)
    if d < best then
      local l = flat(a, b)
      best, at, dir = d, q, v((b.x - a.x) / l, 0, (b.z - a.z) / l)
    end
  end
  return at, dir
end

local function legClear(a, b)
  local h = v(0, cfg.wallCheckHeight, 0)
  return PHYS:Collide(a + h, b + h) == nil
end

-- which side of path `line.path`'s centre line p is on at section k-1 (sign)
local function centreSide(line, k, p)
  local path = AIMAP:Path(line.path)
  local s = math.max(0, math.min(k - 1, path.NumVerts - 1))
  local c, sd = path:GetCenterVertex(s), path:GetSideDirection(s)
  return (p.x - c.x) * sd.x + (p.z - c.z) * sd.z
end

-- The way to the pavement from `door` for the car at matrix `m` (`half`
-- wide, `front` / `back` bumper distances, the door on `side`): { pts =
-- waypoints (the last one on the sidewalk line), line, k, at, len, around,
-- cross } or nil.
local function kerbRoute(m, half, front, back, side, door)
  local c = m:GetRow(3)
  local right = flatUnit(m:GetRow(0))
  local fwd = flatUnit(m:GetRow(2)) * -1.0
  local cands = {}
  for _, e in ipairs(segsNear(door, cfg.carjackKerbSearch)) do
    local a, b = e.line.pts[e.k], e.line.pts[e.k + 1]
    local q, kk = nearestOn(a, b, door)
    local d = flat(q, door)
    if d < cfg.carjackKerbSearch and math.abs(q.y - door.y) < cfg.carjackKerbHeight then
      local r = { line = e.line, k = e.k, at = q, pts = {} }
      local beyond = ((q.x - c.x) * right.x + (q.z - c.z) * right.z) * side
      if beyond > half - 0.2 then
        r.pts[1], r.len = q, d
      else
        -- on the car's far side: round its front (or its back, if that's shorter)
        local out = right * (side * (half + 0.4))
        local wf = c + fwd * (front + cfg.carjackKerbAround) + out
        local wb = c - fwd * (back + cfg.carjackKerbAround) + out
        local lf, lb = flat(door, wf) + flat(wf, q), flat(door, wb) + flat(wb, q)
        local w = lf <= lb + 1.0 and wf or wb
        r.pts[1], r.pts[2], r.len, r.around = w, q, math.min(lf, lb + 1.0), true
      end
      -- crossing the centre line: through the oncoming lanes
      local sc, sq = centreSide(e.line, e.k, c), centreSide(e.line, e.k, q)
      r.cross = (sc > 0) ~= (sq > 0) and math.abs(sc) > 0.5
      r.cost = r.len + (r.cross and cfg.carjackKerbCross or 0)
      cands[#cands + 1] = r
    end
  end
  table.sort(cands, function(x, y) return x.cost < y.cost end)
  for n = 1, math.min(#cands, 8) do
    local r = cands[n]
    local from, ok = door, true
    for _, w in ipairs(r.pts) do
      if not legClear(from, w) then ok = false break end
      from = w
    end
    if ok then return r end
  end
  return nil
end

-- Would a car's body get within carjackCrossGap of a ped running a..b
-- (starting now, at carjackFleeSpeed), or of one standing at a (`b` nil, for
-- carjackCrossStand s)? Every traffic car, cop and your car, moving on
-- straight at its speed; a body is its centre line +-carjackCarHalfLength.
-- Returns the closest gap seen (nil: none near).
local function trafficOnLeg(a, b)
  local len = b and flat(a, b) or 0
  if b and len < 0.5 then return nil end
  local dir = b and flatUnit(b - a) or v(0, 0, 0)
  local speed = b and cfg.carjackFleeSpeed or 0
  local horizon = b and math.min(cfg.carjackCrossLook, len / speed + 1.0) or cfg.carjackCrossStand
  local reach = horizon * 30 + len + 10
  local half = cfg.carjackCarHalfLength
  local worst = nil
  local function check(pos, vx, vz)
    local sp2 = vx * vx + vz * vz
    if sp2 < 1.5 * 1.5 then return end
    if flat(pos, a) > reach then return end
    local sp = math.sqrt(sp2)
    local hx, hz = vx / sp * half, vz / sp * half
    local t = 0
    while t <= horizon do
      local k = math.min(len, t * speed)
      local px, pz = a.x + dir.x * k, a.z + dir.z * k
      local cx, cz = pos.x + vx * t, pos.z + vz * t
      -- nearest point of the body's centre line to the ped
      local ax, az = cx - hx, cz - hz
      local u = ((px - ax) * hx + (pz - az) * hz) / (2 * half * half)
      u = math.max(0, math.min(1, u))
      local g = math.sqrt((px - ax - 2 * hx * u) ^ 2 + (pz - az - 2 * hz * u) ^ 2)
      if g < cfg.carjackCrossGap and (worst == nil or g < worst) then worst = g end
      t = t + 0.1
    end
  end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and reactions.live(amb) then  -- (play-fixes-7: not the game's frozen pool)
      local m = amb:GetMatrix()
      local f = flatUnit(m:GetRow(2)) * -amb.Speed
      check(m:GetRow(3), f.x, f.z)
    end
  end
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local ics = cop.Car:GetICS()
      local vel = ics.Velocity
      check(ics:GetPosition(), vel.x, vel.z)
    end
  end
  if Player and Player.Car then
    local ics = Player.Car:GetICS()
    local vel = ics.Velocity
    check(ics:GetPosition(), vel.x, vel.z)
  end
  return worst
end

-- At a pavement's end (`p`, running along `dir`): the next pavement within
-- carjackKerbHop, the one carrying on most nearly the same way and away
-- from `from` (you). { line, idx, dir, start } or nil. `wander`: (staying
-- about, past its run) "away from you" no longer counts, the hop may reach
-- carjackWanderHop m, turn a corner (only a hop straight back is out) and
-- climb carjackWanderSlope (sf's hills: the next pavement across a junction
-- is often more than carjackKerbHeight higher).
local function nextPavement(line, idx, p, dir, from, wander)
  local best, bestScore = nil, -math.huge
  local why = { ends = 0, far = 0, back = 0, away = 0, wall = 0 }  -- (why none: for the log)
  local away = flatUnit(p - from)
  local k = math.max(1, math.min(idx, #line.pts - 1))
  local mySide = centreSide(line, k, p) > 0
  local reach = wander and cfg.carjackWanderHop or cfg.carjackKerbHop
  local backDot = wander and -0.75 or -0.2
  for _, e in ipairs(segsNear(p, reach)) do
    if e.line ~= line then
      local n = #e.line.pts
      local ends = {}
      if e.k == 1 then ends[#ends + 1] = { idx = 1, step = 1 } end
      if e.k == n - 1 then ends[#ends + 1] = { idx = n, step = -1 } end
      for _, en in ipairs(ends) do
        local s = e.line.pts[en.idx]
        local nxt = e.line.pts[en.idx + en.step]
        local d = flat(s, p)
        local dy = math.abs(s.y - p.y)
        local near = d < reach and (dy < cfg.carjackKerbHeight or (wander and dy < d * cfg.carjackWanderSlope))
        why.ends = why.ends + 1
        if not near then why.far = why.far + 1 end
        if near then
          local nd = flatUnit(nxt - s)
          -- (over to the other side of the road it came along: only if nothing else)
          local across = (centreSide(line, k, s) > 0) ~= mySide
          -- the hop itself mustn't double back (a short pavement at a corner)
          local leg = flatUnit(s - p)
          local back = d > 2 and (leg.x * dir.x + leg.z * dir.z) < backDot
          local awayDot = wander and 0 or (nd.x * away.x + nd.z * away.z)
          local score = (nd.x * dir.x + nd.z * dir.z) + 0.7 * awayDot - 2 * d / reach
                        - (across and 3 or 0)
          if back then why.back = why.back + 1
          elseif awayDot <= -0.3 then why.away = why.away + 1
          elseif score > bestScore then
            if legClear(p, s) then
              best, bestScore = { line = e.line, idx = en.idx + en.step, dir = en.step, start = s, across = across, d = d }, score
            else
              why.wall = why.wall + 1
            end
          end
        end
      end
    end
  end
  return best, why
end

-- a sight line from you to it, probed in short pieces (long probes can crash)
local function seen(from, to)
  local a, b = from + v(0, 1.5, 0), to + v(0, 1.4, 0)
  local n = math.max(1, math.ceil(a:Dist(b) / (cfg.sightProbeStep or 10)))
  local prev = a
  for i = 1, n do
    local k = i / n
    local q = a + (b - a) * k
    if PHYS:Collide(prev, q) then return false end
    prev = q
  end
  return true
end

-------------------------------------------------------------------------------
-- the ped pool
-------------------------------------------------------------------------------
local function hide(d)
  d.entry.p:Stop()
  d.entry.p:SetPosition(hiddenSpot)
  d.entry.busy = false
  stats.hidden = stats.hidden + 1
end

-- the hook keeps its feet on the ground (not while it sits in a car)
function C.feet(p, on)
  if not ownSnap(p) and prop(p, "SnapToGround") ~= nil and p.SnapToGround ~= on then p.SnapToGround = on end
end

local function takePed(playerPos, want, outfit)
  local city = AIMAP.CityData
  local name = want or city:GetGoodWeatherPedName(math.random(0, city.NumPedTypes - 1))
  local entry = nil
  for _, e in ipairs(pool) do
    if not e.busy and e.name == name then entry = e break end
  end
  if entry == nil and #pool < cfg.carjackDriverPool then
    local p = pedScriptedPed()
    p:Init(name)
    -- a new ped starts with the hook's snap on: off before it's ever placed
    if ownSnap(p) then p.SnapToGround = false end
    entry = { p = p, name = name }
    table.insert(pool, entry)
    table.insert(keepAlive, p)
  end
  if entry == nil then
    -- none free of that model: any free one, else the oldest driver's
    for _, e in ipairs(pool) do
      if not e.busy then entry = e break end
    end
    if entry == nil and #drivers > 0 then
      -- the oldest, or (staying about) the one out of your sight, else the farthest
      local pick = 1
      if cfg.carjackDriverStay and playerPos then
        local best = -1
        for n, d in ipairs(drivers) do
          local score = flat(d.pos, playerPos) + (seen(playerPos, d.pos) and 0 or 1000)
          if score > best then pick, best = n, score end
        end
        if best < 1000 then stats.recycledSeen = stats.recycledSeen + 1 end
      end
      local old = table.remove(drivers, pick)
      hide(old)
      stats.recycled = stats.recycled + 1
      entry = old.entry
    end
  end
  if entry == nil then return nil end
  entry.busy = true
  pcall(function() entry.p:Straight() end)  -- (jackanim.lua's pose; a hook without it)
  C.feet(entry.p, true)
  local count = prop(entry.p, "VariantCount")
  -- (foot-cops) an officer: the outfit footcop.lua uses
  if outfit and entry.name == want then pcall(function() entry.p.Variant = outfit end)
  elseif count and count > 1 then entry.p.Variant = math.random(0, count - 1) end
  return entry
end

-------------------------------------------------------------------------------
-- drivers
-------------------------------------------------------------------------------

-- Where the driver's door is for a car at matrix `m` (cars face -Z, row 0
-- is the car's right), `half` its half width; side -1 = left.
function C.doorSpot(m, half, side, along)
  local right = flatUnit(m:GetRow(0))
  local fwd = flatUnit(m:GetRow(2)) * -1.0
  return m:GetRow(3) + right * (side * (half + cfg.carjackDoorGap)) + fwd * (along or cfg.carjackDoorForward), right * side
end

-- The driver of the car at matrix `m` gets out at its door. `half`: the
-- car's half width, `side`: -1 left / 1 right, `playerPos`: where you are.
-- `fall`: true / false, or nil for the configured chance. `opts` (optional):
--   stay    after the shock it backs off `backOff` m from the car and then
--           stands, turned to face you (a police officer whose car you took)
--   life    s before it's put away (default carjackDriverLife)
--   officer marks it (tests)
--   pulled  it stays in the car until C.release (jackanim.lua moves it),
--           along = its seat, m ahead of the car's centre
-- Returns the driver record (or nil if no ped could be had).
function C.eject(m, half, side, playerPos, fall, opts)
  opts = opts or {}
  local entry = takePed(playerPos, opts.officer and cfg.footCopModel or nil, opts.officer and cfg.footCopOutfit or nil)
  if entry == nil then return nil end
  local door, out = C.doorSpot(m, half, side, opts.along)
  -- you're standing in the doorway: it gets out a little further forward
  if playerPos and math.sqrt((door.x - playerPos.x) ^ 2 + (door.z - playerPos.z) ^ 2) < cfg.carjackDoorClear then
    door = door + flatUnit(m:GetRow(2)) * -cfg.carjackDoorClear  -- (row 2 points backwards)
  end
  if fall == nil then fall = math.random() < cfg.carjackDriverFallChance end
  -- away from the car (its door side), and away from you
  local away = out
  if playerPos then
    local fromYou = flatUnit(door - playerPos)
    away = flatUnit(out + fromYou * cfg.carjackFleeFromPlayer)
  end
  -- kerb flee: the way to the nearest pavement (and the fall goes that way)
  local route = nil
  if cfg.carjackFleeKerb and not opts.stay then
    local ok, r = pcall(kerbRoute, m, half, opts.front or half * 2.2, opts.back or half * 2.2, side, door)
    if not ok then log("carjack: kerb route error: %s", tostring(r)) end
    route = ok and r or nil
    if route then
      away = flatUnit(route.pts[1] - door)
      stats.kerb = stats.kerb + 1
      if route.around then stats.around = stats.around + 1 end
      if route.cross then stats.crossCentre = stats.crossCentre + 1 end
    else
      stats.noKerb = stats.noKerb + 1
    end
  end
  local p = entry.p
  local faceYou = playerPos and flatUnit(playerPos - door) or out * -1.0
  p:Stop()
  p:SetMatrix(faceMatrix(door, faceYou))
  place(p, door)
  if opts.pulled then C.feet(p, false)
  else p:PlayAnimation("STAND_ANTIC", false) end  -- chains into ANTIC: shocked, hands up
  p:Update()
  local d = { entry = entry, door = door, carPos = m:GetRow(3), away = away, fall = fall, phase = opts.pulled and "pulled" or "shock", t = 0,
              life = 0, pos = p:GetMatrix():GetRow(3), ran = 0, walked = 0, model = entry.name,
              variant = prop(p, "Variant"), stay = opts.stay, backOff = opts.backOff or 4.0,
              maxLife = opts.life or cfg.carjackDriverLife, officer = opts.officer,
              carFwd = flatUnit(m:GetRow(2)) * -1.0, youAt = playerPos or m:GetRow(3),
              route = route, firstRoute = route, ri = 1, kerb = route ~= nil, crossWait = 0, hops = 0, onKerbAt = nil }
  table.insert(drivers, d)
  stats.spawned = stats.spawned + 1
  log("carjack: %s '%s' (outfit %s) out at %.1f, %.1f, %.1f (%s)%s", opts.officer and "officer" or "driver", entry.name,
      tostring(d.variant), door.x, door.y, door.z, opts.stay and "stays" or (fall and "falls" or "runs"),
      route and string.format("; pavement %.1f m off%s%s", route.len, route.around and ", round the car" or "",
                              route.cross and ", across the road" or "") or "")
  -- people nearby react (peddodge.lua: stock dives and braces, away from the car)
  if cfg.carjackStartle and not opts.officer then
    local ok, n = pcall(function()
      return peddodge.startle(m:GetRow(3), cfg.carjackStartleRadius, cfg.carjackStartleDive, cfg.carjackStartleMax,
                              cfg.carjackStartleDelay)
    end)
    if ok then stats.startled = stats.startled + (n or 0) else log("carjack: startle error: %s", tostring(n)) end
  end
  return d
end

-- A driver pulled out of the car (phase "pulled") is let go at `at` and falls
-- or stumbles towards `dir`; then as always.
function C.release(d, at, dir)
  if d.phase ~= "pulled" then return end
  local p = d.entry.p
  C.feet(p, true)
  place(p, at)
  d.pos, d.thrown = p:GetMatrix():GetRow(3), dir
  d.phase, d.t = "shock", d.fall and cfg.carjackDriverShock or 0
  p:PlayAnimation("STAND_ANTIC", false)
end

-- a free direction near `dir` (no wall within `dist`), or nil
local function freeDir(pos, dir, dist)
  for _, a in ipairs({ 0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9 }) do
    local d = rotate(dir, a)
    if not wallAhead(pos, d, dist) then return d end
  end
  return nil
end

local function startFall(d)
  local p = d.entry.p
  local dist = cfg.carjackFallDistance
  local o = d.pos + v(0, cfg.wallCheckHeight, 0)
  local hit = PHYS:Collide(o, o + d.away * (dist + 0.5))
  if hit then dist = math.max(0, hit.NormalizedDistance * (dist + 0.5) - 0.5) end
  -- body side-on, the fall going to its left (LDIVE)
  local bodyFwd = v(-d.away.z, 0, d.away.x)
  -- (thrown out of a car: it still faces the way the car does)
  local right = d.thrown ~= nil and bodyFwd.x * d.carFwd.x + bodyFwd.z * d.carFwd.z < 0
  if right then bodyFwd = bodyFwd * -1.0 end
  p:Stop()
  p:SetMatrix(faceMatrix(d.pos, bodyFwd))
  place(p, d.pos)
  p:PlayAnimation(right and "WALK_RDIVE" or "WALK_LDIVE", false)  -- chains into lying down and getting up
  d.phase, d.t, d.from, d.dist = "fall", 0, d.pos, dist
  stats.falls = stats.falls + 1
end

local function startMoving(d, phase)
  d.phase, d.t = phase, 0
end

-------------------------------------------------------------------------------
-- kerb flee
-------------------------------------------------------------------------------
-- One step towards `target`: true once there, nil if walled in.
local function stepTo(d, target, run)
  if flat(d.pos, target) < 0.9 then return true end
  local dir = freeDir(d.pos, flatUnit(target - d.pos), cfg.wallCheckDistance)
  if dir == nil then return nil end
  local p = d.entry.p
  d.away = dir
  p:TravelTo(d.pos + dir * 2.0, run)
  p:Update()
  local m = p:GetMatrix():GetRow(3)
  place(p, m)
  local step = flat(m, d.pos)
  if run then d.ran = d.ran + step else d.walked = d.walked + step end
  return false
end

local staying
-- off the kerb flee for good: the old straight run / walk from here
local function goStraight(d, why)
  d.kerb = false
  d.straightWhy = why
  startMoving(d, d.ran < cfg.carjackFleeRun and "run" or "walk")
end

-- at the pavement: which way along it (away from you; a little bias to
-- the way the car came from, for a pavement right beside the car)
local function joinLine(d, line, k, at)
  local t = flatUnit(line.pts[k + 1] - line.pts[k])
  local fromYou = flatUnit(at - d.youAt)
  local score = (t.x * fromYou.x + t.z * fromYou.z) - cfg.carjackKerbBackBias * (t.x * d.carFwd.x + t.z * d.carFwd.z)
  d.line = line
  d.dir = score >= 0 and 1 or -1
  d.idx = d.dir > 0 and k + 1 or k
end

-- staying about as a pedestrian after the flee (carjackDriverStay)
function staying(d) return cfg.carjackDriverStay and cfg.carjackFleeKerb and not d.stay end

-- (staying about) you coming at it, driving or sprinting: the way to dive
-- (flat unit vector, off your line), or nil
local function dodgeDir(d)
  local pos = motion.pos
  if not pos then return nil end
  local sp = math.sqrt(motion.vx * motion.vx + motion.vz * motion.vz)
  if sp < cfg.carjackDriverDodgeSpeed then return nil end
  local dx, dz = motion.vx / sp, motion.vz / sp
  local rx, rz = d.pos.x - pos.x, d.pos.z - pos.z
  local along = rx * dx + rz * dz
  local lat = rx * dz - rz * dx  -- + = left of your line
  if along <= 0 or along > sp * cfg.carjackDriverDodgeTime or math.abs(lat) > cfg.carjackDriverDodgeWidth
     or math.abs(d.pos.y - pos.y) > 2.5 then
    return nil
  end
  local s = lat >= 0 and 1 or -1
  local out = v(dz * s, 0, -dx * s)
  if wallAhead(d.pos, out, cfg.carjackFallDistance + 0.5) then
    if wallAhead(d.pos, out * -1.0, cfg.carjackFallDistance + 0.5) then return nil end
    out = out * -1.0
  end
  return out
end

-- after a dive (or anything else that took it off its pavement): back to
-- the nearest point of the pavement it was walking, then on along it
local function resumeLine(d)
  local a = d.line.pts[d.idx - d.dir] or d.line.pts[d.idx]
  local q = nearestOn(a, d.line.pts[d.idx], d.pos)
  d.route = { pts = { q } }
  d.ri, d.legChecked, d.legForce = 1, false, nil
  d.next = { line = d.line, idx = d.idx, dir = d.dir }
  startMoving(d, "tokerb")
end

-------------------------------------------------------------------------------
-- hand-off to the city's ped AI (carjackHandoff, modtown hook ped-handoff)
-------------------------------------------------------------------------------
local handoffOk = nil -- nil: not checked this level

local function handoffSupported(p)
  if handoffOk == nil then
    local ped = AIMAP.NumPedestrians > 0 and AIMAP:Pedestrian(0)
    handoffOk = ped and prop(ped, "ListState") ~= nil and prop(ped, "PlaceOnPath") ~= nil
                and prop(p, "ModelId") ~= nil and prop(ped.Instance.AnimationInstance, "ModelId") ~= nil or false
    log("carjack: hand-off to the city's peds %s", handoffOk and "available" or "not available (hook)")
  end
  return handoffOk
end

-- a city ped to become driver `d`: same model; one off every path (the
-- free list: not drawn) first, else the farthest one walking a path at
-- least carjackHandoffDonorDist from you and (unless carjackHandoffDonorSeen)
-- out of your sight. Returns { i, ped, free } or nil, why.
local function findDonor(d, playerPos)
  local want = prop(d.entry.p, "ModelId")
  if not want or want == 0 then return nil, "no model" end
  local busy = {}
  for _, h in ipairs(handed) do busy[h.ambient.i] = true end
  local far, same = {}, 0
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and not busy[i] and ped.Instance.AnimationInstance.ModelId == want then
      same = same + 1
      local ls = ped.ListState
      if ls == 2 then return { i = i, ped = ped, free = true } end
      if ls == 1 and ped.State == 0 and not peddodge.isActive(i) then
        local dd = playerPos and flat(ped.Position, playerPos) or 1e9
        if dd >= cfg.carjackHandoffDonorDist then far[#far + 1] = { i = i, ped = ped, d = dd } end
      end
    end
  end
  -- (a few at random each try: the farthest ones can all stand in one long
  -- open view, sf: 17 tries in a row found the 4 farthest in sight)
  for n = #far, 2, -1 do
    local k = math.random(1, n)
    far[n], far[k] = far[k], far[n]
  end
  for n = 1, math.min(cfg.carjackHandoffDonorChecks or 6, #far) do
    local c = far[n]
    if cfg.carjackHandoffDonorSeen or not playerPos or not seen(playerPos, c.ped.Position) then return c end
  end
  -- (none out of sight after 3 tries: one so far off it's a speck, if there is one)
  local best = nil
  for _, c in ipairs(far) do
    if (d.hoTries or 0) >= 3 and c.d >= (cfg.carjackHandoffDonorFar or 1e9) and (best == nil or c.d > best.d) then best = c end
  end
  if best then best.seenFar = true; return best end
  return nil, string.format("%d of that model, %d far enough, none of %d looked at out of sight", same, #far,
                            math.min(cfg.carjackHandoffDonorChecks or 6, #far))
end

local function handoff(d, playerPos)
  local donor, why = findDonor(d, playerPos)
  if not donor then
    stats.handoffNoDonor = stats.handoffNoDonor + 1
    d.handoffWhy = why
    return false
  end
  local ped, line = donor.ped, d.line
  local target = line.pts[d.idx]
  local facing = flatUnit(target - d.pos)
  local was = ped.Position
  local ok, placed = pcall(function() return ped:PlaceOnPath(AIMAP:Path(line.path), line.side, d.pos, facing) end)
  if not ok or not placed then
    stats.handoffRefused = stats.handoffRefused + 1
    d.handoffWhy = ok and "refused" or tostring(placed)
    log("carjack: hand-off to ped #%d refused (%s)", donor.i, d.handoffWhy)
    return false
  end
  if d.variant then pcall(function() ped.Instance.AnimationInstance.Variant = d.variant end) end
  local at = ped.Position
  local err = flat(at, d.pos)
  local h = ped.Heading
  local dot = math.sin(h) * facing.x + math.cos(h) * facing.z
  -- the scripted one goes the same frame
  local p = d.entry.p
  p:Stop()
  p:SetPosition(hiddenSpot)
  d.entry.busy = false
  stats.handoffs = stats.handoffs + 1
  if donor.free then stats.handoffFree = stats.handoffFree + 1 else stats.handoffFar = stats.handoffFar + 1 end
  stats.handoffErr = stats.handoffErr + err
  stats.handoffMaxErr = math.max(stats.handoffMaxErr, err)
  if donor.seenFar then stats.handoffFarSeen = (stats.handoffFarSeen or 0) + 1 end
  d.ambient = { i = donor.i, at = d.life, err = err, from = was, free = donor.free, last = at, dot = dot, seenFar = donor.seenFar,
                fromYou = playerPos and flat(was, playerPos) or -1 }
  d.phase, d.pos = "ambient", at
  log("carjack: driver '%s' (outfit %s) handed to city ped #%d (%s, was %.0f m from you) on path %d side %d at %.1f, %.1f: %.2f m off, heading . its way %.2f",
      d.model, tostring(d.variant), donor.i, donor.free and "free" or (donor.seenFar and "off another path, in sight but far" or "off another path"), d.ambient.fromYou,
      line.path, line.side, at.x, at.z, err, dot)
  return true
end

-- a handed driver, each frame: where its city ped is; false once the game
-- has taken that ped elsewhere (off its path: you left the area; or a jump)
local function followHanded(d, dt)
  local a = d.ambient
  local ped = AIMAP:Pedestrian(a.i)
  d.life = d.life + dt
  if not ped then d.hiddenWhy = "no ped" return false end
  local pos = ped.Position
  local ls = ped.ListState
  if ls ~= 1 or flat(pos, a.last) > cfg.pedDodgeRecycleJump then
    d.hiddenWhy = ls ~= 1 and "freed by the game (left the area)" or "moved elsewhere by the game"
    stats.handoffGone = stats.handoffGone + 1
    log("carjack: handed ped #%d %s, %.0f s after the hand-off", a.i, d.hiddenWhy, d.life - a.at)
    a.gone = d.life
    return false
  end
  a.last, d.pos = pos, pos
  return true
end

local function kerbPhase(d, dt)
  local p = d.entry.p
  -- (it always runs over the road: to the pavement, and across a junction)
  local run = d.ran < cfg.carjackKerbRun or d.phase ~= "along"
  if d.phase == "waitcross" then
    -- at the kerb (or the door), waiting for a gap in the traffic
    p:Update()
    d.crossWait = d.crossWait + dt
    stats.crossWaitTime = stats.crossWaitTime + dt
    d.recheck = (d.recheck or 0) - dt
    if d.recheck <= 0 then
      d.recheck = 0.2
      local target = d.route.pts[d.ri]
      if trafficOnLeg(d.pos, target) == nil then
        d.phase = "tokerb"
      elseif trafficOnLeg(d.pos, nil) then
        -- (a car coming at where it stands: going on is no worse)
        stats.crossDodges = (stats.crossDodges or 0) + 1
        d.phase = "tokerb"
      elseif d.t > cfg.carjackCrossMaxWait then
        stats.crossGaveUp = stats.crossGaveUp + 1
        d.legForce = true  -- (no more stops on this leg: it would wait for ever in a stream)
        d.phase = "tokerb"
      end
    end
    return
  end
  if d.phase == "tokerb" then
    local target = d.route.pts[d.ri]
    -- a leg over the road: look at the traffic first
    if not d.legChecked then
      d.legChecked = true
      local gap = trafficOnLeg(d.pos, target)
      if gap then
        stats.crossWaits = stats.crossWaits + 1
        d.crossWaits = (d.crossWaits or 0) + 1
        p:Stop()
        d.phase, d.t, d.recheck = "waitcross", 0, 0.2
        log("carjack: driver waits for traffic (a car %.1f m from its way)", gap)
        return
      end
    end
    -- on the way over: a car coming that would hit it if it ran on, but
    -- not if it stopped: it stops (and waits) where it is
    d.legRecheck = (d.legRecheck or 0) - dt
    if d.legRecheck <= 0 and not d.legForce then
      d.legRecheck = 0.2
      local gap = trafficOnLeg(d.pos, target)
      d.lastGap = gap or false
      if gap and not trafficOnLeg(d.pos, nil) then
        stats.crossWaits = stats.crossWaits + 1
        stats.crossStops = (stats.crossStops or 0) + 1
        d.crossWaits = (d.crossWaits or 0) + 1
        p:Stop()
        d.phase, d.t, d.recheck = "waitcross", 0, 0.2
        return
      end
    end
    local r = stepTo(d, target, run)
    if r == nil then
      stats.blocked = stats.blocked + 1
      goStraight(d, "walled in on the way to the pavement")
    elseif r then
      d.ri, d.legChecked, d.legForce = d.ri + 1, false, nil
      if d.ri > #d.route.pts then
        if d.next then
          d.line, d.idx, d.dir, d.next = d.next.line, d.next.idx, d.next.dir, nil
        else
          joinLine(d, d.route.line, d.route.k, d.route.at)
          d.onKerbAt = d.onKerbAt or d.life
        end
        d.phase = "along"
      end
    end
    return
  end
  -- along the pavement
  if staying(d) then
    -- (staying about) you coming at it: it dives aside, then walks on
    d.dodgeIn = (d.dodgeIn or 0) - dt
    if d.dodgeIn <= 0 then
      d.dodgeIn = 0.1
      local out = dodgeDir(d)
      if out then
        stats.dodges = stats.dodges + 1
        d.dodges = (d.dodges or 0) + 1
        d.away, d.resume = out, true
        log("carjack: driver dives out of your way (%.1f m/s)", math.sqrt(motion.vx ^ 2 + motion.vz ^ 2))
        startFall(d)
        return
      end
    end
    -- walking its pavement after its run: hand it to the city's ped AI
    if cfg.carjackHandoff and d.ran >= cfg.carjackKerbRun and d.line and handoffSupported(p) then
      d.alongT = (d.alongT or 0) + dt
      if d.alongT >= cfg.carjackHandoffDelay and d.life >= (d.hoNext or 0)
         and (d.hoTries or 0) < cfg.carjackHandoffTries and (C.handoffGate == nil or C.handoffGate(d)) then
        d.hoTries = (d.hoTries or 0) + 1
        if handoff(d, motion.pos) then return end
        d.hoNext = d.life + cfg.carjackHandoffRetry
      end
    end
  end
  local target = d.line.pts[d.idx]
  local r = stepTo(d, target, run)
  if r == nil then
    stats.blocked = stats.blocked + 1
    d.skips = (d.skips or 0) + 1
    if d.skips > 3 then goStraight(d, "walled in on the pavement") return end
    r = true -- (a post or a corner: on to the next point)
  end
  if r then
    local ni = d.idx + d.dir
    local nxt = d.line.pts[ni]
    if nxt == nil or flat(nxt, target) >= cfg.carjackKerbMaxSeg or math.abs(nxt.y - target.y) > cfg.carjackKerbHeight then
      -- the pavement ends (a junction): over to the next one
      stats.lineEnds = stats.lineEnds + 1
      local prev = d.line.pts[d.idx - d.dir]
      local dir = prev and flatUnit(target - prev) or d.away
      local np, why = nextPavement(d.line, d.idx, target, dir, d.youAt, staying(d) and d.ran >= cfg.carjackKerbRun)
      if np then
        if np.across then stats.hopsAcross = (stats.hopsAcross or 0) + 1 end
        log("carjack: driver on to the next pavement %.1f m off%s", np.d, np.across and " (across the road)" or "")
        stats.hops = stats.hops + 1
        d.hops = d.hops + 1
        d.route = { pts = { np.start } }
        d.ri, d.legChecked, d.next, d.legForce = 1, false, np, nil
        d.phase = "tokerb"
      elseif staying(d) and prev then
        -- (staying about) a dead end: back the way it came, like the city's peds
        stats.turnBacks = stats.turnBacks + 1
        log("carjack: driver turns back at %.1f, %.1f (path %d end; pavement ends near %d: too far %d, doubling back %d, towards you %d, walled %d)",
            target.x, target.z, d.line.path, why.ends, why.far, why.back, why.away, why.wall)
        d.dir = -d.dir
        d.idx = d.idx + d.dir
      else
        d.away = dir
        goStraight(d, "no pavement after the junction")
      end
    else
      d.idx = ni
    end
  end
end

-- one frame for a driver; false once it's put away
-- (gta-street) the officer whose car you drive off in runs after it, shouting,
-- for officerRunTime s, then stands and watches you go. Only for the look: he
-- can't catch you and nobody is told. True while he runs. C.shout(d): what he shouts
function C.runAfter(d, dt, playerPos)
  if not d.officer or not cfg.officerRuns or not playerPos then return false end
  local off = flat(playerPos, d.pos)
  if d.phase ~= "chase" then
    if d.chased or off < cfg.officerRunFrom or off > cfg.officerRunLose then return false end
    d.phase, d.t, d.chased, d.chaseFrom = "chase", 0, true, d.pos
    stats.officerRuns = (stats.officerRuns or 0) + 1
    log("carjack: the officer runs after you (%.0f m)", off)
  end
  local given = d.t > cfg.officerRunTime or off > cfg.officerRunLose
  if not given and off < 2.5 then  -- (he's caught up, you've stalled: he stands by the car)
    d.entry.p:Stop()
    d.entry.p:Update()
  elseif given or stepTo(d, playerPos, true) == nil then
    d.entry.p:Stop()
    d.phase, d.t, d.faced = "watch", 0, nil
    log("carjack: the officer gives up after %.0f m", flat(d.pos, d.chaseFrom))
    return false
  end
  if C.shout and not d.shouted then d.shouted = C.shout(d) end
  return true
end

local function updateDriver(d, dt, playerPos)
  local p = d.entry.p
  d.t, d.life = d.t + dt, d.life + dt
  if d.phase == "pulled" then
    p:Update()
    return true
  elseif d.phase == "shock" then
    if d.t >= cfg.carjackDriverShock then
      if d.stay then startMoving(d, "backoff")
      else
        -- (kerb flee) no fall into the path of a car: it runs instead
        if d.fall and d.kerb then
          local to = d.pos + d.away * cfg.carjackFallDistance
          -- (nor one that leaves it lying in the road, unless carjackKerbFallOnRoad)
          local onRoad = d.route and (d.route.around or d.route.len > cfg.carjackFallDistance + 2.0)
          if trafficOnLeg(d.pos, to) or trafficOnLeg(to, nil) or (onRoad and not cfg.carjackKerbFallOnRoad) then
            d.fall = false
            stats.fallsSkipped = (stats.fallsSkipped or 0) + 1
          end
        end
        if d.fall and d.thrown then d.away = d.thrown end
        if d.fall then startFall(d) else startMoving(d, d.kerb and "tokerb" or "run") end
      end
    end
    p:Update()
  elseif d.phase == "backoff" then
    -- (an officer) a few steps back from the car, then it stands and watches
    local dir = freeDir(d.pos, d.away, cfg.wallCheckDistance)
    if dir == nil or d.walked >= d.backOff or d.t > 6 then
      p:Stop()
      d.phase, d.t = "watch", 0
      d.faced = nil
    elseif C.runAfter(d, dt, playerPos) then
      -- (gta-street: after you)
    else
      d.away = dir
      p:TravelTo(d.pos + dir * 2.0, false)
      p:Update()
      local m = p:GetMatrix():GetRow(3)
      place(p, m)
      d.walked = d.walked + math.sqrt((m.x - d.pos.x) ^ 2 + (m.z - d.pos.z) ^ 2)
    end
  elseif d.phase == "chase" then
    C.runAfter(d, dt, playerPos)
  elseif d.phase == "watch" and C.runAfter(d, dt, playerPos) then
    -- (gta-street: after you)
  elseif d.phase == "watch" then
    -- turned to face you (re-turned when you've moved round it)
    if playerPos then
      local to = flatUnit(playerPos - d.pos)
      if d.faced == nil or (to.x * d.faced.x + to.z * d.faced.z) < 0.94 then
        p:SetMatrix(faceMatrix(d.pos, to))
        place(p, d.pos)
        d.faced = to
      end
    end
    p:Update()
  elseif d.phase == "fall" then
    local k = math.min(1, d.t / DIVE_MOVE_TIME)
    local eased = 1 - (1 - k) * (1 - k)
    place(p, d.from + d.away * (d.dist * eased))
    p:Update()
    if d.t >= DIVE_TOTAL_TIME then
      p:Stop()
      if d.resume and d.kerb and d.line then d.resume = nil; resumeLine(d)
      else startMoving(d, d.kerb and "tokerb" or "run") end
    end
  elseif d.kerb and (d.phase == "tokerb" or d.phase == "waitcross" or d.phase == "along") then
    kerbPhase(d, dt)
  elseif d.phase == "run" or d.phase == "walk" then
    local dir = freeDir(d.pos, d.away, cfg.wallCheckDistance)
    if dir == nil then
      -- boxed in: stand (and turn round a little later)
      if d.phase ~= "stuck" then stats.blocked = stats.blocked + 1 end
      p:Stop()
      d.phase, d.t = "stuck", 0
    else
      d.away = dir
      local run = d.phase == "run"
      p:TravelTo(d.pos + dir * 2.0, run)
      p:Update()
      local m = p:GetMatrix():GetRow(3)
      place(p, m)
      local step = math.sqrt((m.x - d.pos.x) ^ 2 + (m.z - d.pos.z) ^ 2)
      if run then d.ran = d.ran + step else d.walked = d.walked + step end
      if run and d.ran >= cfg.carjackFleeRun then d.phase = "walk" end
      if not run and d.walked >= cfg.carjackFleeWalk then p:Stop(); d.phase = "stand" end
    end
  elseif d.phase == "stuck" then
    p:Update()
    if d.t > 1.0 then d.away = d.away * -1.0; startMoving(d, "walk") end
  else -- stand
    p:Update()
  end
  if d.phase == "ambient" then return false end -- (handed to the city's ped AI: C.update follows it)
  d.pos = p:GetMatrix():GetRow(3)
  -- far from you (or old): put away
  local stay = staying(d)
  local dist = playerPos and flat(d.pos, playerPos) or 0
  local far = playerPos and dist > (stay and cfg.carjackDriverStayFar or cfg.carjackDriverForget)
  if far then
    d.hiddenWhy = stay and "far off" or "far"
    if stay then stats.farHidden = stats.farHidden + 1 end
  end
  -- (kerb flee) out of your sight some way off: put away too
  if not far and cfg.carjackFleeKerb and not d.stay and playerPos and d.phase ~= "shock" and d.phase ~= "fall" then
    d.sightIn = (d.sightIn or 0) - dt
    if d.sightIn <= 0 then
      d.sightIn = 0.5
      if dist > (stay and cfg.carjackDriverStayHide or cfg.carjackDriverHideDist) and not seen(playerPos, d.pos) then
        far = true
        d.hiddenWhy = "out of sight"
        stats.outOfSight = stats.outOfSight + 1
      end
    end
  end
  local maxLife = d.maxLife or cfg.carjackDriverLife
  if stay then maxLife = math.max(maxLife, cfg.carjackDriverStayLife) end
  if not far and d.life > maxLife then d.hiddenWhy = "old" end
  if far or d.life > maxLife then
    hide(d)
    return false
  end
  return true
end

-------------------------------------------------------------------------------
-- module
-------------------------------------------------------------------------------
function C.init(config, logFn)
  cfg, log = config, logFn or log
end

-- new level: the old peds went with it (kept alive, unused)
function C.reset()
  pool, drivers, handed = {}, {}, {}
  handoffOk = nil
  lines, grid = nil, nil
  motion = { pos = nil, vx = 0, vz = 0 }
end

function C.update(dt, playerPos)
  if cfg and cfg.carjackStartle then pcall(peddodge.updateStartles) end
  -- your motion (for the drivers' dodges), smoothed
  if playerPos and motion.pos and dt > 0 then
    local ix, iz = (playerPos.x - motion.pos.x) / dt, (playerPos.z - motion.pos.z) / dt
    if ix * ix + iz * iz > 60 * 60 then ix, iz = 0, 0 end -- (teleported)
    local k = math.min(1, dt * 10)
    motion.vx, motion.vz = motion.vx + (ix - motion.vx) * k, motion.vz + (iz - motion.vz) * k
  else
    motion.vx, motion.vz = 0, 0
  end
  motion.pos = playerPos
  if #handed > 0 then
    local still = {}
    for _, d in ipairs(handed) do
      local ok, alive = pcall(followHanded, d, dt)
      if ok and alive then still[#still + 1] = d end
    end
    handed = still
  end
  if #drivers == 0 then return end
  local keep = {}
  for _, d in ipairs(drivers) do
    local ok, alive = pcall(updateDriver, d, dt, playerPos)
    if not ok then
      log("carjack driver error: %s", tostring(alive))
      pcall(hide, d)
    elseif alive then
      keep[#keep + 1] = d
    elseif d.phase == "ambient" then
      handed[#handed + 1] = d
    end
  end
  drivers = keep
end

-- tests: the active drivers { pos, door, carPos, phase, fall, life, model, variant,
-- kerb (still on the kerb flee), route { pts, len, around, cross }, onKerbAt (s),
-- crossWait (s), hops, straightWhy, hiddenWhy }
function C.drivers() return drivers end
-- (gta-street) the pavements and the walking, for streetlife.lua's people
C.walks = { near = segsNear, on = nearestOn, next = nextPavement, clear = freeDir, ownSnap = ownSnap, hidden = hiddenSpot, unit = flatUnit }
-- tests: drivers handed to the city's ped AI, still followed ({ ambient =
-- { i = ped index, at, err, from, free, gone } } plus the driver fields)
function C.handed() return handed end
-- tests: C.handoffGate = function(d) -> false to put a hand-off off a frame
-- tests: the pavement route a driver would take from `door` (no side effects)
function C.kerbRoute(m, half, front, back, side, door) return kerbRoute(m, half, front, back, side, door) end
-- tests: traffic on a leg a..b (closest predicted gap, or nil)
function C.trafficOnLeg(a, b) return trafficOnLeg(a, b) end

function C.stats() return stats end
-- (foot-cops) for footcop.lua: a body matrix facing `dir`, feet on the ground, can you see a point
C.faceMatrix, C.place, C.seen = faceMatrix, place, seen

return C
