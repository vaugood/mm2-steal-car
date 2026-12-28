-- Modtown Madness 2: the city follows you on foot (gta-city branch).
--
-- The game keeps traffic and pedestrians on the roads round the player's
-- *car*: every room of the city lists the roads near it, and when the car
-- changes room aiMap::Update takes the old room's roads out of use (their
-- cars and people go back to a free list) and deals free ones onto the new
-- room's (aiMap::AdjustAmbients / AdjustPedestrians(old room, new room,
-- player slot); a road stays in use while any of the slots 0-3 wants it).
-- On foot that left you in an empty city some 200 m from the parked car.
--
-- On foot this module therefore
--   * registers the rooms round the pedestrian in slots 1 to 3, moved on as
--     it walks;
--   * takes the parked car's roads (slot 0) out of use: there is one free
--     list, and the parked car kept nearly all the people on it.
--
-- Traffic (a room lists the roads some 300 m round it, a junction's fewer):
-- the room you're in and the one you came from, so crossing a junction
-- doesn't take roads out of use and fill them again.
-- People (a road's room lists that road and those that join it, no more; all
-- the free ones are dealt at once): in a car you're past before you notice,
-- but on foot 30 people appeared on the next block, 50 m ahead. So the road
-- you're on is held, and one further on the way you walk: people are dealt
-- onto roads that start footCityAhead m off, from roads you've left behind.
-- Which way: from where you walked, not where you look; standing still or
-- looking about changes nothing.
--
-- Back in a car (yours or another) slot 0 gets the car's room back first,
-- then the others are dropped: the roads they have in common are never
-- without an owner, so nothing round you is cleared.
--
-- The game goes on calling the two for slot 0 when the parked car is shoved
-- into another room. That puts some roads back in use; they're taken out
-- again at the next look. All these calls may be repeated: a road that has
-- the slot already is skipped, and so is one that hasn't.
--
-- The room number is a raw table index for the game: only rooms
-- Level:FindRoomId (or the AI map's road) gives, over 0, are passed (0 as
-- "none", as the game does).
--
-- main.lua: init (level start), update (every frame, in every state),
-- stop (level end). A game reset needs nothing: it empties the lists and
-- puts you back in the car, and the hand-back below is right for that too.

local C = {}
local roads = require("scripts/ModtownMadness/roads")

local cfg = nil
local log = function() end
local S = nil

function C.init(config, logger)
  cfg, log = config, logger or log
  S = {
    since = 1e9,         -- s since the last look
    ped = nil,           -- the room you're in
    cars = {},           -- traffic: the rooms slots 1 and 2 have
    near = nil,          -- people: the room of the road you're on (slot 1)...
    ahead = nil,         -- ...and of one further on (slot 2)
    from = nil,          -- where you were at the last choice of those...
    at = nil,            -- ...and at the last look
    edges = nil,         -- path id -> road (roads.lua's graph)
    car = nil,           -- the parked car's room...
    was = nil,           -- ...and the one before (the game may not have moved on from it yet)
    released = false,    -- slot 0's roads are out of use
    back = 0,            -- frames since you got back into a car
    stats = { looks = 0, moves = 0, aheads = 0, handBacks = 0, carMoves = 0, ms = 0, msMax = 0, frames = 0, noRoom = 0 },
  }
end

local function adjustCars(from, to, slot)
  if from ~= to and AIMAP.NumAmbientVehicles > 0 then AIMAP:AdjustAmbients(from, to, slot) end
end
local function adjustPeds(from, to, slot)
  if from ~= to and AIMAP.NumPedestrians > 0 then AIMAP:AdjustPedestrians(from, to, slot) end
end

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function roomAt(p, hint)
  local r = Level:FindRoomId(p, hint or -1)
  return r and r > 0 and r or nil
end

-- the room the game has the player's car in (it looks the same way)
local function carRoom()
  local r = roomAt(Player.Car:GetICS():GetPosition(), S.car or Player.Car.Instance.CurrentRoom)
  if r and r ~= S.car then
    if S.car then S.stats.carMoves = S.stats.carMoves + 1 end
    S.was, S.car = S.car, r
  end
  return S.car
end

-------------------------------------------------------------------------------
-- traffic: this room and the last one
-------------------------------------------------------------------------------
local function moveCars(r, left)
  local h = S.cars
  if h[1] == r or h[2] == r then return end
  -- the slot of the room before the one you just left
  local slot = (h[1] ~= nil and h[1] == left) and 2 or 1
  adjustCars(h[slot] or 0, r, slot)
  h[slot] = r
end

-------------------------------------------------------------------------------
-- people: this road and one further on
-------------------------------------------------------------------------------
local function setNear(r) adjustPeds(S.near or 0, r, 1); S.near = r end

-- (the graph of London's roads takes 50 to 140 ms the first time: done in the
-- level's first frame, not on your first step out of the car)
local function loadEdges()
  if S.edges then return end
  S.edges = {}
  for _, e in ipairs(roads.graph().edges) do S.edges[e.id] = e end
end

local function edgeOf(room)
  local kind, id = AIMAP:MapComponentType(room)
  if kind ~= 1 then return nil end  -- (a junction, a yard: the road stays)
  loadEdges()
  return S.edges[id]
end

local function edgeRoom(e)
  local path = AIMAP:Path(e.id)
  local n = path.NumRooms
  if n < 1 or path:GetSidewalkCount(0) + path:GetSidewalkCount(1) < 1 then return nil end
  local r = path:GetRoomID(n // 2)
  return r and r > 0 and r or nil
end

-- From pos on road e, walking (dx, dz): the first road, straight on, whose
-- far end is `reach` m off (e itself when it's long enough), as a room;
-- and how far off the end of e behind you is.
local function roomAhead(pos, e, dx, dz, reach)
  local da, db = (e.a.c.x - pos.x) * dx + (e.a.c.z - pos.z) * dz, (e.b.c.x - pos.x) * dx + (e.b.c.z - pos.z) * dz
  local node, behind = e.b, e.a
  if da > db then node, behind = e.a, e.b end
  local room, on = nil, e
  for _ = 1, 6 do
    if flat(node.c, pos) >= reach then break end
    local best, bestDot = nil, 0.3
    for _, o in ipairs(node.out) do
      if o.e ~= on and o.to ~= node then
        local ux, uz = o.to.c.x - node.c.x, o.to.c.z - node.c.z
        local l = math.sqrt(ux * ux + uz * uz)
        local d = l > 1 and (ux * dx + uz * dz) / l or 0
        if d > bestDot then
          local r = edgeRoom(o.e)
          if r then best, bestDot, room = o, d, r end
        end
      end
    end
    if not best then break end
    on, node = best.e, best.to
  end
  return room, flat(behind.c, pos)
end

local function movePeds(r, pos)
  if S.near == nil then setNear(r); S.from = pos; return end
  if cfg.footCityAhead == false then
    if r ~= S.near then setNear(r) end
    return
  end
  local e = edgeOf(r)
  local far = flat(pos, S.from)
  if not e then return end
  if far > 60 then  -- (across a park to another road)
    if S.ahead then adjustPeds(S.ahead, 0, 2); S.ahead = nil end
    setNear(r); S.from = pos
    return
  end
  if far < 8 then return end
  local dx, dz = (pos.x - S.from.x) / far, (pos.z - S.from.z) / far
  S.from = pos
  local ahead, behind = roomAhead(pos, e, dx, dz, tonumber(cfg.footCityAhead) or 110)
  if ahead == nil or ahead == r then
    if r ~= S.near then setNear(r) end
    return
  end
  if ahead == S.ahead then
    if r ~= S.near then setNear(r) end
    return
  end
  S.stats.aheads = S.stats.aheads + 1
  if S.ahead then
    -- the old far road's people onto the new one's roads, then this road
    adjustPeds(S.ahead, ahead, 2)
    S.ahead = ahead
    if r ~= S.near then setNear(r) end
  elseif r ~= S.near or behind > 50 then
    -- the first time since the car: nobody is free. The roads joining the
    -- one you left (or are well along) behind you give theirs up; this
    -- road is held meanwhile by slot 3.
    adjustPeds(0, r, 3)
    adjustPeds(S.near, 0, 1)
    adjustPeds(0, ahead, 2)
    adjustPeds(0, r, 1)
    adjustPeds(r, 0, 3)
    S.near, S.ahead = r, ahead
  end
end

-------------------------------------------------------------------------------
-- on foot, and back in a car
-------------------------------------------------------------------------------
local function releaseCar()
  carRoom()
  if S.was then adjustCars(S.was, 0, 0); adjustPeds(S.was, 0, 0) end
  if S.car then adjustCars(S.car, 0, 0); adjustPeds(S.car, 0, 0) end
end

local function onFootLook(pos)
  S.stats.looks = S.stats.looks + 1
  local r = roomAt(Vector3(pos.x, pos.y + 1.0, pos.z), S.ped)
  if not r then S.stats.noRoom = S.stats.noRoom + 1 end
  local p = Vector3(pos.x, pos.y, pos.z)
  local jumped = S.at ~= nil and flat(p, S.at) > 60  -- (a respawn)
  S.at = p
  -- The car's roads first (from the second look on). After a respawn the
  -- game has just put the car's new roads in use, with nobody on them (all
  -- were round the old place): in use already, they'd get nobody from the
  -- call for your room either.
  if S.released then releaseCar() end
  if r and jumped then
    if S.ahead then adjustPeds(S.ahead, 0, 2); S.ahead = nil end
    S.from = p
    setNear(r)
  end
  if r and r ~= S.ped then
    moveCars(r, S.ped)
    S.ped = r
    S.stats.moves = S.stats.moves + 1
  end
  if r and jumped then  -- (the room you left is streets away: its traffic goes)
    for slot = 1, 2 do
      local h = S.cars[slot]
      if h and h ~= r then adjustCars(h, 0, slot); S.cars[slot] = nil end
    end
  end
  if S.ped then movePeds(S.ped, p) end
  if S.ped and not S.released and cfg.footCityRelease ~= false then
    releaseCar()
    S.released = true
    log("city: follows you on foot (room %d; the car's roads, room %s, are out of use)", S.ped, tostring(S.car))
  end
end

-- slot 0 back to the car's room, then the others dropped
local function handBack()
  if S.released then
    local r = carRoom()
    if not r then return end  -- (off the map: the next frame)
    for _, room in pairs({ S.was or 0, 0 }) do adjustCars(room, r, 0) end
    -- People: nobody is free, so roads put in use now would stay empty (a
    -- stolen car's street had 3 people). The game may have put the car's in
    -- use already; those go again, then the slots on foot are moved to the
    -- car's room: roads in both keep their people, the rest move over.
    adjustPeds(r, 0, 0)
    if S.was then adjustPeds(S.was, 0, 0) end
    if S.ahead then adjustPeds(S.ahead, r, 2); S.ahead = r end
    if S.near then adjustPeds(S.near, r, 1); S.near = r end
    adjustPeds(0, r, 0)
  end
  for slot = 1, 2 do if S.cars[slot] then adjustCars(S.cars[slot], 0, slot) end end
  if S.near then adjustPeds(S.near, 0, 1) end
  if S.ahead then adjustPeds(S.ahead, 0, 2) end
  log("city: follows the car again (room %s)", tostring(S.car))
  S.ped, S.cars, S.near, S.ahead, S.from, S.at = nil, {}, nil, nil, nil, nil
  S.car, S.was, S.released = nil, nil, false
  S.stats.handBacks = S.stats.handBacks + 1
end

function C.update(dt, onFoot, pos)
  if not S then return end
  if not S.edges and cfg.footCity ~= false and cfg.footCityAhead ~= false then loadEdges() end
  if not S.ped and not S.released and not (onFoot and pos) then return end
  if onFoot and pos and pos.x ~= pos.x then return end  -- (not a number: main.lua puts you back)
  local t0 = os.clock()
  if onFoot and pos and cfg.footCity ~= false then
    S.back = 0
    S.since = S.since + dt
    if S.since >= (cfg.footCityEvery or 0.25) then
      S.since = 0
      onFootLook(pos)
    end
  elseif S.ped or S.released then
    -- a few frames later: the game has looked at the car you're in now
    -- (a stolen one: another room), and moved slot 0 there itself
    S.since = 1e9
    S.back = S.back + 1
    carRoom()
    if S.back >= (cfg.footCityBackFrames or 5) then handBack() end
  end
  local ms = (os.clock() - t0) * 1000
  local st = S.stats
  st.frames, st.ms, st.msMax = st.frames + 1, st.ms + ms, math.max(st.msMax, ms)
end

-- level end: the roads go with the level
function C.stop() S = nil end

-- for tests: { ped, near, ahead, car, released, stats }
function C.state() return S end

return C
