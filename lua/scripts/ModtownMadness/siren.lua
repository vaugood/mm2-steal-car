-- Modtown Madness 2: the siren of the police car you drive.
--
-- sirenKey toggles the light bar (vehSiren.Active: its lights spin and
-- glow) and the siren sound (the police audio's StartSiren / StopSiren) of
-- the player car, if it has a light bar: the police model, i.e. a stolen
-- police car. That's what the game itself does for the horn key in a police
-- car (mmGame::UpdateHorn 0x4145B0: flips vehSiren.Active, then the audio
-- container's StartSiren / StopSiren), so the two keys agree. The sound is
-- only touched through vehPoliceCarAudio: the container's StartSiren
-- (0x4D18B0) reads the police audio pointer without a null check.
--
-- With sirenYield on, a traffic car going your way in a strip ahead of your
-- car pulls over while the siren is on: it brakes (the AI's own speed cap),
-- slides towards its kerb (aiVehicleSpline:SetSideOffset, modtown hook
-- hook-yield: the AI's solved matrix shifted sideways) to where the mod
-- parks cars at a kerb, stops there, and once you're past it, gone, or the
-- siren is off, slides back into its lane and drives on. Both the cap and
-- the offset let go by themselves a few AI updates after we stop setting
-- them. Only normal traffic (aiGoalRandomDrive) takes them. On a hook
-- without SetSideOffset it only slows and stops.
--
-- With copSirenYield on, police cars chasing with their siren (InPursuit)
-- are sirens too (cop-siren-yield): traffic ahead of a cop going its way
-- pulls over the same way, then drives on once the cop is past. Only cars
-- that can actually pull over (the kerb lane, copSirenMinPull or more of
-- room) yield to a cop: an inner-lane car stopping dead in front of a cop
-- would only block it. The cops are looked at each frame (positions), the
-- traffic around them only every copSirenScan s, and only the
-- copSirenMaxCops cops nearest you within copSirenNear, so the cost stays
-- small at 5 stars.
--
-- With sirenOncoming on, traffic coming the other way yields to a siren too
-- (yours or a cop's; oncoming-yield): a car heading against the siren in a
-- wider strip ahead of it (sirenOncomingWidth; the strip's length grows with
-- the closing speed, sirenOncomingLead) slows, moves over to its own kerb
-- (at most sirenOncomingPullMax) and stops there until the siren is past.
-- An oncoming car isn't in the siren's lane, so it yields even when it can't
-- pull over (it only slows and stops).

local S = {}

local cfg = nil
local log = function() end
local opts = {}  -- copOnDuty(i) -> bool (not a stolen cop), playerPos() -> Vector3, wanted() -> stars

local stats = nil
local capped = {}  -- [traffic index] = true: slowed for the siren this frame
-- yielding[traffic index] = { cap = m/s, off = m shown sideways, target = m,
--   phase = "over" / "back", lastPos = Vector3, t = s in this phase,
--   behindFor = s since you were last behind it }
local yielding = {}
local hookOk = nil  -- the traffic cars have SetSideOffset (modtown hook, hook-yield)
local lastClock = nil
local copScanIn = 0  -- s to the next scan for traffic ahead of chasing cops
local lightHoldSet = nil  -- what we last told the hook (SetRedLightHold)
local sources = {}   -- this frame's sirens: { key, pos, fwd, right, range, speed, cop }
local noPullUntil = {} -- traffic car -> os.clock() until which cops' scans skip it (it had no room to pull over)
local noPullKerb = {}  -- traffic car -> +1 / -1: its kerb's side along its X row (nil: unknown), for those
local steerState = {}  -- per cop key, steering by offset: { car, off (latched), sgn, eff, probeIn, room, what, blocked }
local offsetHook = nil -- aiPoliceOfficer has SetSteerOffset (modtown hook, cop-steer)
local maskHook = nil   -- PHYS.CollideMask (same hook)

local function newStats()
  return { toggles = 0, refused = 0, capped = 0, offOnExit = 0, offOnSwitch = 0, last = nil,
           copScans = 0, copScanChecks = 0, copScanTime = 0, copScanMax = 0, yieldStartedCop = 0, copSkippedNoPull = 0 }
end
stats = newStats()

function S.init(config, logFn, options)
  cfg = config
  log = logFn or log
  opts = options or {}
end

function S.reset()
  stats = newStats()
  capped = {}
  yielding, hookOk, lastClock, copScanIn, sources, lightHoldSet, noPullUntil = {}, nil, nil, 0, {}, nil, {}
  noPullKerb = {}
  steerState, offsetHook, maskHook = {}, nil, nil
end

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- the player car's vehSiren, if it has a light bar
local function playerSiren()
  local ok, s = pcall(function() return Player.Car.Siren end)
  if ok and s ~= nil then
    local okL, lights = pcall(function() return s.HasLights end)
    if okL and lights then return s end
  end
  return nil
end

local function activeAudio()
  local ok, a = pcall(function() return Player.Car.Audio:GetActiveAudio() end)
  if ok then return a end
  return nil
end

local function policeAudio()
  local a = activeAudio()
  if a ~= nil and tostring(a.___type) == "class<vehPoliceCarAudio>" then return a end
  return nil
end

function S.hasSiren() return playerSiren() ~= nil end

function S.isOn()
  local s = playerSiren()
  return s ~= nil and s.Active == true
end

-- what the siren is doing now, for logs and tests (the sound's own state
-- isn't readable from Lua: `sound` is what we last told it)
function S.state()
  local s = playerSiren()
  local a = activeAudio()
  return { hasLights = s ~= nil, active = s ~= nil and s.Active == true, lights = s and s.LightCount or 0,
           audio = a ~= nil and tostring(a.___type) or "none", policeAudio = policeAudio() ~= nil,
           sound = stats.last and stats.last.audio and stats.last.on or false,
           toggles = stats.toggles, refused = stats.refused, capped = stats.capped }
end

function S.stats() return stats end
function S.capped() return capped end

function S.set(on, why)
  local s = playerSiren()
  if not s then
    stats.refused = stats.refused + 1
    log("siren: '%s' has no light bar (%s)", tostring(Player.Car.CarDamage.Name), why)
    return false
  end
  s.Active = on
  local audio = policeAudio()
  if audio then
    if on then audio:StartSiren(0) else audio:StopSiren() end
  end
  stats.last = { on = on, why = why, audio = audio ~= nil, clock = os.clock() }
  log("siren %s (%s; sound %s)", on and "on" or "off", why, audio and (on and "started" or "stopped") or "none: no police audio")
  return true
end

-- the siren key
function S.toggle(why)
  stats.toggles = stats.toggles + 1
  local s = playerSiren()
  return S.set(not (s and s.Active), why or "siren key")
end

-- off (before the player car is rebuilt or left); true if it was on
function S.off(why, counter)
  if not S.isOn() then return false end
  S.set(false, why)
  if counter then stats[counter] = (stats[counter] or 0) + 1 end
  return true
end

-------------------------------------------------------------------------------
-- traffic pulling over for the siren (cfg.sirenYield; modtown hook)
-------------------------------------------------------------------------------
local function lerp(a, b, k) return a + (b - a) * k end

-- Where this car would stop at its kerb, as an offset along its own X row
-- (m:GetRow(0)); nil when its road has no kerb we can read. Its road is
-- AIMAP:Path(CurrentRoadId), its lane CurrentLane on one of the path's two
-- sides (the side whose lane line it's on); the stop point is between that
-- side's outer lane line and its pavement line (sirenPullKerb).
-- With `inner`, a car in the lane next to the kerb lane gets nil, "inner",
-- and the offset to the kerb lane's line as a third value.
local function kerbOffset(amb, m, shifted, inner)
  -- (CurrentRoadId is -1 for a car off the road network: the modtown hook
  -- checks the road pointer the game's own read crashed on; older hooks crash)
  local ok, id = pcall(function() return amb.CurrentRoadId end)
  if not ok or type(id) ~= "number" or id < 0 then return nil, "no road" end
  local path
  ok, path = pcall(function() return AIMAP:Path(id) end)
  if not ok or path == nil then return nil, "no path" end
  local n = path.NumVerts
  if not n or n < 2 then return nil, "no verts" end
  local lane = amb.CurrentLane
  -- (less the side offset it's shown with: its rail stays where it was)
  local pos = m:GetRow(3) - m:GetRow(0) * (shifted or 0)
  local best, bs, bside, bk = math.huge, nil, nil, 0
  for side = 0, 1 do
    if path:GetLaneCount(side) > lane then
      for s = 0, n - 2 do
        local a, b = path:GetLaneVertex(s, lane, side), path:GetLaneVertex(s + 1, lane, side)
        local abx, abz = b.x - a.x, b.z - a.z
        local len2 = abx * abx + abz * abz
        local k = len2 > 0 and math.max(0, math.min(1, ((pos.x - a.x) * abx + (pos.z - a.z) * abz) / len2)) or 0
        local px, pz = a.x + abx * k - pos.x, a.z + abz * k - pos.z
        local d = px * px + pz * pz
        if d < best then best, bs, bside, bk = d, s, side, k end
      end
    end
  end
  if not bs then return nil, "lane not on path" end
  if best > 1.5 * 1.5 then return nil, string.format("%.1f m off its lane line (changing lanes)", math.sqrt(best)) end
  local lanes = path:GetLaneCount(bside)
  local function laneAt(l) return lerp(path:GetLaneVertex(bs, l, bside), path:GetLaneVertex(bs + 1, l, bside), bk) end
  -- (cop-yield-fix) the other rows at the car: side 0's rows run backwards
  -- against the centre row and side 1's (lua-api-notes "AI map roads"), so
  -- section bs of the car's lane isn't section bs of the centre row or of
  -- the other side's pavement. Both ways are tried and the one beside the
  -- car taken (a few path sides don't follow the rule). Read at bs, a
  -- side-0 car on a sf bend got a centre and pavements 70 m off, took the
  -- far pavement for its kerb and was pulled 3.5 m the wrong way, into the
  -- other lane (cop_yield to=curve). (On a straight road the wrong section
  -- is only further along, so the side still came out right.)
  -- sirenRowMatch false = read at bs (the control).
  local here = laneAt(lane)
  local function rowAt(get)
    local a = lerp(get(bs), get(bs + 1), bk)
    if not cfg.sirenRowMatch then return a end
    local b = lerp(get(n - 1 - bs), get(n - 2 - bs), bk)
    return ((a.x - here.x) ^ 2 + (a.z - here.z) ^ 2 <= (b.x - here.x) ^ 2 + (b.z - here.z) ^ 2) and a or b
  end
  local function walkAt(side) return rowAt(function(s) return path:GetSidewalkVertex(s, 0, side) end) end
  local centre = rowAt(function(s) return path:GetCenterVertex(s) end)
  -- the kerb lane is the side's end lane nearer a pavement: the last one
  -- in sf, lane 0 in London (siren_yield to=inner London: a car in
  -- London's kerb lane, taken for an inner one, was moved 3.8 m out into
  -- the middle of the road). (Not the one farther from the centre line:
  -- sf path 258 has its centre row off to one side.)
  local kerbLane, step = lanes - 1, -1
  if lanes > 1 then
    local function toWalk(v)
      local best = math.huge
      for side = 0, 1 do
        if path:GetSidewalkCount(side) > 0 then
          local w = walkAt(side)
          best = math.min(best, (w.x - v.x) ^ 2 + (w.z - v.z) ^ 2)
        end
      end
      return best
    end
    if toWalk(laneAt(0)) < toWalk(laneAt(lanes - 1)) then kerbLane, step = 0, 1 end
  end
  local outer = laneAt(kerbLane)
  if lane ~= kerbLane then
    -- the lane next to the kerb lane: over into the kerb lane, if asked
    -- (sirenInnerShift: only once it's clear beside it)
    if inner and lane == kerbLane + step then return nil, "inner", dot(outer - pos, m:GetRow(0)) end
    return nil, string.format("lane %d of %d: not the kerb lane (%d)", lane, lanes, kerbLane)
  end
  -- the pavement on the same side of the road's centre line as its lane
  -- (siren_yield London: the side's own sidewalk row was across the road,
  -- and a car was pulled into the oncoming lane)
  local outx, outz = outer.x - centre.x, outer.z - centre.z
  local walk, wd = nil, math.huge
  for side = 0, 1 do
    if path:GetSidewalkCount(side) > 0 then
      local w = walkAt(side)
      local d = (w.x - outer.x) ^ 2 + (w.z - outer.z) ^ 2
      if (w.x - centre.x) * outx + (w.z - centre.z) * outz > 0 and d < wd then walk, wd = w, d end
    end
  end
  if not walk then return nil, "no pavement on its side" end
  local stop = lerp(outer, walk, cfg.sirenPullKerb)
  return dot(stop - pos, m:GetRow(0))
end

local function hasHook(amb)
  if hookOk == nil then
    local ok, f = pcall(function() return amb.SetSideOffset end)
    hookOk = ok and f ~= nil
    log("siren yield: %s", hookOk and "hook speed cap + side offset" or "no SetSideOffset (older hook): slowing only")
  end
  return hookOk
end

-- its road ends at a traffic light that isn't green, within
-- trafficRedLightRange (modtown hook GetJunctionAhead: control 1 = light,
-- light state 3 = green)
local function redAhead(amb)
  if cfg.trafficRedLightHold == false then return false end
  local ok, kind, light, d = pcall(function() return amb:GetJunctionAhead() end)
  return ok and kind == 1 and type(light) == "number" and light >= 0 and light ~= 3
         and type(d) == "number" and d > 0 and d <= (cfg.trafficRedLightRange or 25)
end

local function approach(x, target, step)
  if x < target then return math.min(target, x + step) end
  return math.max(target, x - step)
end

local function letGo(amb)
  pcall(function() amb:ClearSpeedCap() end)
  if hookOk then pcall(function() amb:ClearSideOffset() end) end
end

-- How far over traffic car `amb` (matrix am) would pull, and why: the kerb
-- spot, limited to sirenPullMax and to the room a level ray finds.
local function pullTarget(amb, am, pullMax)
  local target, k, why = 0, nil, "no hook side offset"
  local inner = nil
  pullMax = pullMax or cfg.sirenPullMax
  if hasHook(amb) then
    local innerK
    k, why, innerK = kerbOffset(amb, am, nil, cfg.sirenInnerShift)
    if why == "inner" and innerK then
      -- next to the kerb lane: stops in its lane, moves over once the kerb
      -- lane beside it is clear (laneClear, in the update)
      inner = math.max(-cfg.sirenInnerMax, math.min(cfg.sirenInnerMax, innerK))
      why = string.format("inner lane: over %.2f m once the kerb lane is clear", inner)
    end
    if k then
      target, why = k, "to the kerb"
      if math.abs(k) > pullMax then
        target, why = k > 0 and pullMax or -pullMax, string.format("towards the kerb (%.2f m off)", k)
      end
      -- never into anything: a level ray from its centre that way
      -- (a kerb face, a wall: the city only, not other cars)
      local half = math.max(amb.LSideDistance, amb.RSideDistance)
      local dir = am:GetRow(0) * (target > 0 and 1 or -1)
      local c = am:GetRow(3)
      local g = PHYS:Collide(c + Vector3(0, 2, 0), c - Vector3(0, 3, 0))
      local from = Vector3(c.x, (g and g.Point.y or c.y) + 0.08, c.z)  -- below a 0.15 m kerb's top
      local reach = math.abs(target) + half + cfg.sirenPullClear
      local hit = PHYS:Collide(from, from + dir * reach)
      if hit then
        local room = hit.NormalizedDistance * reach - half - cfg.sirenPullClear
        if room < math.abs(target) then
          target = math.max(0, room) * (target > 0 and 1 or -1)
          why = string.format("%s, %.2f m to a kerb face", why, hit.NormalizedDistance * reach)
        end
      end
    end
  end
  return target, k, why, inner
end

-- The traffic cars shown this frame: { i, amb, am, x, z }, read once a frame
-- however often they're gone through (at 5 stars laneClear alone went through
-- all 300 several times a frame, a matrix and a vector each). Only for telling
-- which are near: a yielding car is moved within the frame.
local shown = nil
local function shownCars()
  if shown then return shown end
  shown = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local am = amb:GetMatrix()
      shown[#shown + 1] = { i = i, amb = amb, am = am, x = am.m30, z = am.m32 }
    end
  end
  return shown
end

-- Can traffic car i (matrix am, shown where it is now) move `by` m sideways
-- (along its X row) into the kerb lane? Nothing in the strip it would sweep,
-- from sirenInnerAhead m in front of it to sirenInnerGap m behind it (other
-- traffic as shown, your car, cops), and nothing coming up that lane from
-- behind within sirenInnerBehind m at over 2 m/s. Returns true, or false
-- and what's in the way.
local function laneClear(i, amb, am, by)
  local p, fwd, right = am:GetRow(3), am:GetRow(2) * -1.0, am:GetRow(0)
  local sgn = by > 0 and 1 or -1
  local half = math.max(amb.LSideDistance, amb.RSideDistance)
  local front, back = amb.FrontBumperDistance, amb.BackBumperDistance
  local reach = math.abs(by) + half + 1.2 + cfg.sirenInnerSideGap  -- (1.2: half a car beside it)
  local function blocks(q, qfront, qback, speed, qfwd)
    local d = q - p
    if math.abs(d.y) > 6 or d.x * d.x + d.z * d.z > 3600 then return false end
    local lat = dot(d, right) * sgn
    if lat < 1.0 or lat > reach then return false end
    local along = dot(d, fwd)
    if along - qback < front + cfg.sirenInnerAhead and along + qfront > -back - cfg.sirenInnerGap then return true end
    return along < 0 and along > -cfg.sirenInnerBehind and speed > 2 and dot(qfwd, fwd) > 0.7
  end
  local px, pz = p.x, p.z
  for _, c in ipairs(shownCars()) do
    local dx, dz = c.x - px, c.z - pz
    if c.i ~= i and dx * dx + dz * dz < 4000 then  -- (`blocks` looks 60 m far)
      local o = c.amb
      local om = o:GetMatrix()
      if blocks(om:GetRow(3), o.FrontBumperDistance, o.BackBumperDistance, o.Speed, om:GetRow(2) * -1.0) then
        return false, "traffic #" .. c.i
      end
    end
  end
  local function carBlocks(car)
    local ics = car:GetICS()
    local m = ics:GetMatrix()
    local fv = m:GetRow(2) * -1.0
    return blocks(m:GetRow(3), 2.6, 2.6, math.abs(dot(ics.Velocity, fv)), fv)
  end
  if carBlocks(Player.Car) then return false, "your car" end
  for c = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(c)
    if cop and cop.Car and carBlocks(cop.Car) then return false, "cop #" .. c end
  end
  return true
end

-- this frame's sirens: yours (a stolen police car with the siren on) and
-- the chasing cops nearest you (copSirenYield)
local function findSources(onFoot)
  sources = {}
  if cfg.sirenYield and not onFoot and S.isOn() then
    local ics = Player.Car:GetICS()
    local m = ics:GetMatrix()
    local fwd = m:GetRow(2) * -1.0
    sources[1] = { key = "you", pos = m:GetRow(3), fwd = fwd, right = m:GetRow(0),
                   range = cfg.sirenYieldRange, speed = 99, v = math.max(0, dot(ics.Velocity, fwd)) }
  end
  if not cfg.copSirenYield or hookOk == false then return end
  -- (play-test 24) only a chase with stars: the game's own chase at 0 stars
  -- (a traffic offence) kept traffic pulled over beside a parked cop
  if cfg.copSirenYieldStarsOnly ~= false and opts.wanted and opts.wanted() <= 0 then return end
  local okP, me = pcall(function() return opts.playerPos and opts.playerPos() or Player.Car:GetICS():GetPosition() end)
  if not okP or me == nil then return end
  local cops = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop ~= nil and cop.Car ~= nil and cop.InPursuit and not cop.IsDamagedOut
       and (not opts.copOnDuty or opts.copOnDuty(i)) then
      local ics = cop.Car:GetICS()
      local m = ics:GetMatrix()
      local p = m:GetRow(3)
      local dm = p:Dist(me)
      if dm < cfg.copSirenNear then cops[#cops + 1] = { i = i, cop = cop, m = m, p = p, d = dm, v = ics.Velocity } end
    end
  end
  table.sort(cops, function(a, b) return a.d < b.d end)
  for n = 1, math.min(#cops, cfg.copSirenMaxCops) do
    local c = cops[n]
    local fwd = c.m:GetRow(2) * -1.0
    local speed = dot(c.v, fwd)
    sources[#sources + 1] = { key = "cop" .. c.i, cop = c.i, pos = c.p, fwd = fwd, right = c.m:GetRow(0), speed = speed,
                              v = math.max(0, speed), ics = c.cop.Car:GetICS(),
                              range = math.max(cfg.sirenYieldRange, math.min(cfg.copSirenRangeMax, speed * cfg.copSirenLead)) }
  end
end

-- traffic car i (matrix am) is in source s's strip ahead: how far ahead, or nil
-- (onc: the oncoming strip, onc m long, sirenOncomingWidth wide)
local function inStrip(s, am, extra, onc)
  local d = am:GetRow(3) - s.pos
  local ahead = dot(d, s.fwd)
  local range, width, rise = s.range, cfg.sirenYieldWidth, 6
  -- (the long oncoming strip climbs with the road: sf's hills rise ~15 %;
  -- oncoming_yield sf, a limo 80 m ahead on a hill was out of a flat 6 m)
  if onc then range, width, rise = onc, cfg.sirenOncomingWidth, 6 + 0.15 * math.abs(ahead) end
  if ahead > -(extra and cfg.sirenYieldPassed or 0) and ahead < range + (extra or 0)
     and math.abs(dot(d, s.right)) < width + (extra and 3 or 0) and math.abs(d.y) < rise then
    return ahead
  end
  return nil
end

-- how far ahead of siren s oncoming car amb starts to yield: the closing
-- speed x sirenOncomingLead, between sirenYieldRange and sirenOncomingRangeMax
local function oncomingRange(s, amb)
  return math.max(cfg.sirenYieldRange, math.min(cfg.sirenOncomingRangeMax,
                  ((s.v or 0) + math.max(0, amb.Speed)) * cfg.sirenOncomingLead))
end

-- the traffic cars shown now (not yielding), as shownCars, read once per
-- scan round however many sirens look at them
local function liveCars()
  local list = {}
  for _, c in ipairs(shownCars()) do
    if yielding[c.i] == nil and not (opts and opts.ignore and opts.ignore(c.i)) then list[#list + 1] = c end
  end
  return list
end

-- cars ahead of source s going its way start yielding (cars: liveCars())
local function scanAhead(s, cars)
  local cop = s.cop ~= nil
  if cop and s.speed < cfg.copSirenMinSpeed then return end
  -- (more-cops, sirenScanNear) cars farther off than any strip reaches are
  -- skipped before the strip tests: with 12 cops a scan round took
  -- 10-40 ms (London 5 stars, 34 fps). Neither strip reaches past this
  local reach = nil
  if cfg.sirenScanNear then
    reach = math.max(s.range or 0, cfg.sirenOncoming and cfg.sirenOncomingRangeMax or 0)
            + math.max(cfg.sirenYieldWidth, cfg.sirenOncoming and cfg.sirenOncomingWidth or 0) + 5
    reach = reach * reach
  end
  local sx, sz = s.pos.x, s.pos.z
  for _, c in ipairs(cars) do
    local i, amb, am = c.i, c.amb, c.am
    local far = false
    if reach then
      local dx, dz = c.x - sx, c.z - sz
      far = dx * dx + dz * dz > reach
    end
    if yielding[i] == nil and not far then
      if cop then stats.copScanChecks = stats.copScanChecks + 1 end
      local heading = dot(am:GetRow(2) * -1.0, s.fwd)
      local ahead = heading > cfg.sirenYieldHeading and inStrip(s, am)
      if cfg.sirenOncoming and heading < -cfg.sirenOncomingHeading and not amb.InAccident
         and (s.v or 0) >= cfg.sirenOncomingMinSpeed then
        -- coming the other way
        local onc = inStrip(s, am, nil, oncomingRange(s, amb))
        if onc and onc > 0 then
          local target, k, why, inner = pullTarget(amb, am, cfg.sirenOncomingPullMax)
          local shiftNow = false
          if inner and cop and math.abs(inner) >= cfg.copSirenMinPull and laneClear(i, amb, am, inner) then
            target, shiftNow = inner, true
          end
          yielding[i] = { cap = amb.Speed, off = 0, target = target, phase = "over", t = 0, behindFor = 0,
                          lastPos = am:GetRow(3), speed0 = amb.Speed, kerb = k, why = why, src = s.key,
                          innerTarget = inner, inner = shiftNow or nil, oncoming = true }
          if shiftNow then stats.innerShifts = (stats.innerShifts or 0) + 1 end
          stats.yieldStarted = (stats.yieldStarted or 0) + 1
          stats.yieldOncoming = (stats.yieldOncoming or 0) + 1
          if cop then stats.yieldStartedCop = stats.yieldStartedCop + 1 end
          log("siren: oncoming traffic #%d yields to %s (%.0f m ahead, %.1f m/s, lane %d, pull %.2f m: %s)", i, s.key, onc,
              amb.Speed, amb.CurrentLane, target, tostring(why))
        end
      end
      if yielding[i] == nil and ahead and ahead > 0 and not (cop and (noPullUntil[i] or 0) > os.clock()) and not amb.InAccident then
        local target, k, why, inner = pullTarget(amb, am)
        local shiftNow = false
        if cop and inner and math.abs(inner) >= cfg.copSirenMinPull and laneClear(i, amb, am, inner) then
          -- for a cop an inner-lane car moves over at once, or not at all
          target, shiftNow = inner, true
        end
        -- (cop-yield-fix) a car in the kerb lane whose kerb face is near (a
        -- van 2.3 m wide in a one-lane sf street: 0.58 m of room) yields
        -- with what room it has, down to copSirenMinPullKerb: stopped by
        -- its kerb it's out of the way of a cop steered round it; driving
        -- on at 17 m/s it was in the cop's lane as it passed (cop_yield
        -- to=wide)
        local minPull = cfg.copSirenMinPull
        if k ~= nil and not shiftNow and cfg.copSirenMinPullKerb then minPull = math.min(minPull, cfg.copSirenMinPullKerb) end
        if cop and math.abs(target) < minPull then
          -- (an inner-lane car stopped in front of a cop only blocks it)
          -- (its kerb, its lane, the cars beside it: not worth checking
          -- again every scan)
          stats.copSkippedNoPull = stats.copSkippedNoPull + 1
          if noPullUntil[i] == nil then
            log("siren: traffic #%d can't pull over for %s (%.0f m ahead, %.1f m/s, lane %d, pull %.2f m: %s)", i, s.key, ahead,
                amb.Speed, amb.CurrentLane, target, tostring(why))
          end
          noPullUntil[i] = os.clock() + (cfg.copSirenNoPullRecheck or 1.0)
          -- (which way its kerb is, along its X row, for steerCops)
          local kd = k or inner
          noPullKerb[i] = kd and (kd >= 0 and 1 or -1) or nil
        else
          yielding[i] = { cap = amb.Speed, off = 0, target = target, phase = "over", t = 0, behindFor = 0,
                          lastPos = am:GetRow(3), speed0 = amb.Speed, kerb = k, why = why, src = s.key,
                          innerTarget = inner, inner = shiftNow or nil }
          if shiftNow then stats.innerShifts = (stats.innerShifts or 0) + 1 end
          stats.yieldStarted = (stats.yieldStarted or 0) + 1
          if cop then stats.yieldStartedCop = stats.yieldStartedCop + 1 end
          log("siren: traffic #%d yields to %s (%.0f m ahead, %.1f m/s, lane %d, pull %.2f m)", i, s.key, ahead, amb.Speed,
              amb.CurrentLane, target)
        end
      end
    end
  end
end

-- An inner-lane car moved over into the kerb lane still has its rail (what
-- the cars behind it queue on) in its own lane, so kerb-lane traffic coming
-- up behind it doesn't see it. Those cars (not yielding themselves) brake to
-- stop sirenInnerGuardGap m behind it, with the speed cap, while it's over.
local guardIn = 0
local function guardShifted(dt)
  guardIn = guardIn - dt
  local scan = guardIn <= 0
  if scan then guardIn = 0.25 end
  for i, e in pairs(yielding) do
    if e.inner and math.abs(e.off) > 0.5 then
      local amb = AIMAP:Vehicle(i)
      local am = amb:GetMatrix()
      local p, fwd, right = am:GetRow(3), am:GetRow(2) * -1.0, am:GetRow(0)
      local half = math.max(amb.LSideDistance, amb.RSideDistance)
      if scan then
        e.guards = {}
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = j ~= i and yielding[j] == nil and AIMAP:Vehicle(j)
          if o and o.Instance.Flags ~= 0 and not o.InAccident then
            local om = o:GetMatrix()
            local d = om:GetRow(3) - p
            local along = dot(d, fwd)
            if along < 0 and along > -cfg.sirenInnerGuardRange and math.abs(dot(d, right)) < half + 0.6
               and math.abs(d.y) < 6 and dot(om:GetRow(2) * -1.0, fwd) > 0.7 then
              e.guards[j] = true
            end
          end
        end
      end
      for j in pairs(e.guards or {}) do
        local o = AIMAP:Vehicle(j)
        if o and o.Instance.Flags ~= 0 and yielding[j] == nil then
          local gap = -dot(o:GetMatrix():GetRow(3) - p, fwd) - amb.BackBumperDistance - o.FrontBumperDistance
          local cap = math.sqrt(2 * cfg.sirenYieldDecel * math.max(0, gap - cfg.sirenInnerGuardGap))
          if cap < o.Speed + 2 then
            if pcall(function() o:SetSpeedCap(cap) end) then
              if not e.guarded or not e.guarded[j] then
                e.guarded = e.guarded or {}
                e.guarded[j] = true
                stats.innerGuarded = (stats.innerGuarded or 0) + 1
                log("siren: traffic #%d brakes behind #%d (moved over into its lane), %.1f m back", j, i, gap)
              end
            end
          end
        end
      end
    end
  end
end

-- A chasing cop doesn't steer round a car stopped at the kerb: its AI keeps
-- its line and drove into a truck that could pull over only 0.91 m
-- (cop_yield to=wide London: centres 1.2 m apart across, rear-ended at
-- 26 m/s). With copSirenSteer, a cop that would pass a yielding car (going
-- its way) with less than copSirenSteerGap m between the bodies is steered
-- round it, away from that car's kerb:
-- - "offset" (cop-steer; modtown hook aiPoliceOfficer:SetSteerOffset): its
--   AI drives a line beside its route, so far over that the gap is
--   copSirenSteerGap, worked out once per car (the route line doesn't move
--   with the cop) and kept while the car is beside or ahead of it; first
--   the side it goes to is probed (probeSide) and the offset kept short of
--   what's there;
-- - "slide" (oncoming-yield; an older hook): the sideways part of its
--   velocity set (its AI's steering can't be reached from Lua otherwise), at
--   most copSirenSteerMax m/s, timed to be clear by the time it gets there.
--   It shows as a slight crab, and the AI steers back meanwhile.
local steerLoggedAt = {}  -- (per cop key: only for the log; stale keys are harmless)

local function steerMode(cop)
  if cfg.copSirenSteerMode ~= "offset" then return "slide" end
  if offsetHook == nil then
    local ok, f = pcall(function() return cop.SetSteerOffset end)
    offsetHook = ok and f ~= nil
    local okM, fm = pcall(function() return PHYS.CollideMask end)
    maskHook = okM and fm ~= nil
    if offsetHook and cfg.copSirenSteerLook then
      local l = cfg.copSirenSteerLook
      pcall(function() aiPoliceOfficer.SetSteerLookahead(l[1], l[2], l[3]) end)
    end
    -- (cop-steer-2 hook) the road line: older hooks have no SetSteerMode
    if offsetHook and cfg.copSirenSteerLine then
      local okS = pcall(function() aiPoliceOfficer.SetSteerMode(cfg.copSirenSteerLine) end)
      log("siren: the hook's steering line mode %s", okS and tostring(cfg.copSirenSteerLine) or "- (older hook)")
    end
    log("siren: cops steer round traffic by %s%s", offsetHook and "the hook's steering offset" or "sliding (no SetSteerOffset: older hook)",
        offsetHook and (maskHook and ", probing parked cars too" or ", no CollideMask: world rays only") or "")
  end
  return offsetHook and "offset" or "slide"
end

local function flat(vec)
  local l = math.sqrt(vec.x * vec.x + vec.z * vec.z)
  if l < 1e-4 then return Vector3(0, 0, 0) end
  return Vector3(vec.x / l, 0, vec.z / l)
end

-- How far (m) cop source s can move sideways along dir (flat unit vector)
-- before its side is copSirenSteerClear m from something, looking up to
-- `reach` m, along its next `span` m: level rays out of its centre line
-- at 0, span / 2 and span m ahead, at kerb height (0.08 m over the ground:
-- a kerb face, a wall) and at 0.7 m (walls; with CollideMask also banger
-- instances: parked cars, street furniture); traffic cars (but `skip`) and
-- other cops in that strip. Returns room (reach when nothing) and what.
-- pts (cop-steer-2, optional): the points the rays start from, { pos, dir,
-- a (m on, for the log) }, instead of straight ahead of the cop (on a bend
-- the point 30 m along its heading is in the outside wall: cop_yield sf
-- curve, a "kerb/wall 30 m ahead" 0.24 m off)
local function probeSide(s, dir, reach, span, skip, pts)
  local half, clear = cfg.copSirenSteerHalf, cfg.copSirenSteerClear
  reach = math.min(reach, cfg.copSirenSteerProbeReachMax or reach)  -- (crash-log: never a long probe)
  local room, what = reach, nil
  local len = reach + half + clear
  local function limit(dist, name)
    local r = dist - half - clear
    if r < room then room, what = r, name end
  end
  if not pts then
    pts = {}
    for _, a in ipairs({ 0, span * 0.5, span }) do pts[#pts + 1] = { pos = s.pos + s.fwd * a, dir = dir, a = a } end
  end
  for _, pt in ipairs(pts) do
    local c, a, dir = pt.pos, pt.a, pt.dir
    local g = PHYS:Collide(c + Vector3(0, 3, 0), c - Vector3(0, 4, 0))
    local gy = g and g.Point.y or (c.y - 0.5)
    for _, h in ipairs({ 0.08, 0.7 }) do
      local from = Vector3(c.x, gy + h, c.z)
      local to = from + dir * len
      local hit = PHYS:Collide(from, to)
      -- (not the road itself: a rise or camber under a level ray, cop_yield
      -- London: "kerb" 0.00 m off 30 m ahead; a kerb face or wall stands up)
      if hit and hit.Normal.y < 0.7 and hit.NormalizedDistance * len > 0.3 then
        limit(hit.NormalizedDistance * len, string.format("%s %.0f m ahead", h < 0.5 and "kerb/wall" or "wall", a))
      end
      if maskHook and h > 0.5 then
        -- 2 = INST_BANGER (parked cars are bangers); 8 = INST_VEHICLE skipped
        local okB, hb = pcall(function() return PHYS:CollideMask(from, to, 2, 8) end)
        if okB and hb and hb.Normal.y < 0.7 then limit(hb.NormalizedDistance * len, string.format("banger %.0f m ahead", a)) end
      end
    end
  end
  local function body(p, halfO, lenO, name)
    local d = p - s.pos
    if math.abs(d.y) > 4 then return end
    local along = dot(d, s.fwd)
    if along < -(lenO + 3) or along > span + lenO + 3 then return end
    local lat = d.x * dir.x + d.z * dir.z
    if lat > 0.5 then limit(lat - halfO, name) end
  end
  -- (a car so far off can't be in the strip: it's `span` m long, `reach` wide)
  local sx, sz, near = s.pos.x, s.pos.z, (span + reach + 25) ^ 2
  for _, c in ipairs(shownCars()) do
    if c.i ~= skip then
      local j, o = c.i, c.amb
      if (c.x - sx) ^ 2 + (c.z - sz) ^ 2 < near then
        body(o:GetMatrix():GetRow(3), math.max(o.LSideDistance, o.RSideDistance),
             math.max(o.FrontBumperDistance, o.BackBumperDistance), "traffic #" .. j)
      end
    end
  end
  for c = 0, AIMAP.NumPolice - 1 do
    if c ~= s.cop then
      local cop = AIMAP:Police(c)
      if cop and cop.Car then body(cop.Car:GetICS():GetPosition(), 1.0, 2.6, "cop #" .. c) end
    end
  end
  pcall(function() body(Player.Car:GetICS():GetPosition(), 1.0, 2.6, "your car") end)
  -- (cop-steer-2) the cars you left behind (the mod's stand-ins: vehicles,
  -- not bangers, so CollideMask(.., 2, 8) skips them)
  if opts.parkedCars then
    for _, e in ipairs(opts.parkedCars() or {}) do
      pcall(function()
        local sz = e.car.CarSim.Size
        body(e.car:GetICS():GetPosition(), (sz and sz.x > 1 and sz.x < 3.5) and sz.x / 2 or 1.0,
             (sz and sz.z > 2 and sz.z < 15) and sz.z / 2 or 2.6, "parked stand-in")
      end)
    end
  end
  return math.max(0, room), what
end

-- (cop-steer-2) where the probe's rays start: from the cop, half way, beside
-- the car (at the cop's distance across it now) and 5 m past its front,
-- across the car's own heading there: on a bend the rays stay on the road
-- (copSirenSteerProbeAlongCar; false: straight ahead of the cop, as before)
local function probePoints(s, p, sgn, carSide)
  if not (cfg.copSirenSteerProbeAlongCar and p and p.carPos) then return nil end
  local dirCop = flat(s.right) * sgn
  local dirCar = p.cr * carSide  -- (across the car: on a bend the cop's right isn't its)
  local beside = p.carPos + p.cr * p.latC
  -- (the cop's own spot only once it's near: a kerb beside it 40 m back,
  -- before a bend, isn't in the way of the pass; cop_yield sf curve)
  local pts = {}
  if p.ahead < 15 then pts[1] = { pos = s.pos, dir = dirCop, a = 0 } end
  if p.ahead > 6 then pts[#pts + 1] = { pos = (s.pos + beside) * 0.5, dir = flat(dirCop + dirCar), a = p.ahead * 0.5 } end
  pts[#pts + 1] = { pos = beside, dir = dirCar, a = p.ahead }
  pts[#pts + 1] = { pos = beside + p.cf * (p.front + 5), dir = dirCar, a = p.ahead + p.front + 5 }
  return pts
end

-- "offset" mode for cop source s: steer round car p.i (p nil: none). move =
-- the needed move (to the cop's right, +) as measured now, carV its speed
-- along the cop, tight = still under 0.2 m apart. p.side: the side it
-- passes on (the car's X row), p.moveOther: the move passing on the other
-- side would take, p.gapAlong: m between the cop's front and the car's
-- back. Sets the hook's offset.
local function steerByOffset(s, cop, p, move, carV, tight)
  local st = steerState[s.key]
  local now = os.clock()
  local i = p and p.i
  if i == nil then
    if st then
      steerState[s.key] = nil
      pcall(function() cop:ClearSteerOffset() end)
    end
    return false
  end
  if not st or st.car ~= i then
    -- (bend-side1) the line it had, so a jump right after the change of car
    -- still snaps (-151330: the line jumped 2.2 m 0.25 s after it changed
    -- cars, the offset eased after it at 5 m/s and passed 0.03 m apart)
    st = { car = i, probeIn = 0, room = nil, side = p.side, kerbKnown = p.kerbKnown,
           line = cfg.copSirenSteerAtCar and st and st.line or nil, onc = p.onc }
    steerState[s.key] = st
    stats.copSteerEpisodes = (stats.copSteerEpisodes or 0) + 1
    if p.onc then
      stats.copSteerOnc = (stats.copSteerOnc or 0) + 1
      log("siren: %s steers round oncoming traffic #%d (%.0f m ahead, %.2f m across its heading, move %.2f m)", s.key, i,
          p.ahead or 0, p.latC or 0, move)
    end
  end
  -- (cop-steer-2) which way it's asked to move, flips counted (both modes)
  if math.abs(move) > 0.05 then
    local sg = move > 0 and 1 or -1
    if st.moveSgn and st.moveSgn ~= sg then
      st.flips = (st.flips or 0) + 1
      stats.copSteerSideFlips = (stats.copSteerSideFlips or 0) + 1
    end
    st.moveSgn = sg
  end
  -- the line it should drive, measured from the AI's own line: where it is
  -- (the hook's SteerLine; 0 until its steering has started, when it's on
  -- its line by definition) + the move still needed. Not latched: the
  -- hook eases the offset at copSirenSteerRate.
  local okL, line = pcall(function() return cop.SteerLine end)
  line = (okL and type(line) == "number") and line or 0
  -- the AI's line jumps when its target does (near point to the far route
  -- end: 0 -> -7.3 -> +3.8 m in 0.5 s, cop_yield sf): the hook's eased
  -- offset then aims metres off where the cop is and spun it. Snap the
  -- offset on such a jump, and never clamp it back past where the cop is.
  local jumped = st.line ~= nil and math.abs(line - st.line) > 1.0
  st.line = line
  st.also, st.atCar = p.also, p.atCar  -- (for tests: another car it steers further out for; measured at the car)
  -- (bend-side1) a spot measured at the car on the hook's line: as far as
  -- the hook goes (on a slanted line the offset isn't the cop's distance
  -- from its route)
  local maxOff = p.atCar and (cfg.copSirenSteerAtCarMax or 5.8) or cfg.copSirenSteerOffsetMax
  local lo = math.min(-maxOff, line)
  local hi = math.max(maxOff, line)
  st.off = math.max(lo, math.min(hi, line + move))
  local sgn = move >= 0 and 1 or -1
  local dt = now - (st.at or now)
  st.probeIn = st.probeIn - dt
  st.at = now
  local span = cfg.copSirenSteerOffsetAhead * 0.6
  local slack = cfg.copSirenSteerGap - 0.2  -- room short of the wanted move that still passes
  local probed = false
  if cfg.copSirenSteerProbe and st.probeIn <= 0 then
    st.probeIn = cfg.copSirenSteerProbeEvery
    st.room, st.what, st.sgn = nil, nil, sgn
    probed = true
    if math.abs(move) > 0.05 then
      local okP, room, what = pcall(probeSide, s, flat(s.right) * sgn, math.abs(move), span, i, probePoints(s, p, sgn, st.side or p.side))
      if okP and what then st.room, st.what = room, what end  -- (nothing found: no limit)
    end
  end
  -- kept short of what the probe found that way (room from where it is now)
  local eff = st.off
  st.blocked = false
  if st.room and st.sgn == sgn then
    eff = math.min(st.off * sgn, line * sgn + st.room) * sgn
    st.blocked = (st.off - eff) * sgn > slack
    if math.abs(eff - st.off) > 0.05 and not st.limitLogged then
      st.limitLogged = true
      stats.copSteerLimited = (stats.copSteerLimited or 0) + 1
      log("siren: %s steering round traffic #%d kept to %.2f m (wanted %.2f): %s %.2f m off%s", s.key, i, eff, st.off,
          tostring(st.what), st.room, st.blocked and "; too little room: slows" or "")
    end
  end
  -- (cop-yield-fix) an offset the hook can't give (it clamps at 6 m): on
  -- a bend the AI's target swaps to one past the bend and its line through
  -- that target runs 14 m off the cop (cop_yield to=curve sf, a side-1
  -- car); held at 6 m the cop was pulled 8 m sideways, across into the car
  -- it was passing, and rear-ended it at 26 m/s. Counted as no room:
  -- it follows the car (copSirenSteerFollow) until the line is back in
  -- range. copSirenSteerHookMax false = the control
  st.outOfRange = cfg.copSirenSteerHookMax and math.abs(eff) > cfg.copSirenSteerHookMax or nil
  if st.outOfRange then
    st.blocked = true
    if not st.rangeLogged then
      st.rangeLogged = true
      stats.copSteerOutOfRange = (stats.copSteerOutOfRange or 0) + 1
      log("siren: %s round traffic #%d: wants %.2f m off its line, past the hook's %.1f m: follows", s.key, i, eff,
          cfg.copSirenSteerHookMax)
    end
  end
  -- (bend-side0) round an oncoming car stopped at its kerb: no follow and
  -- no crawl when the probe finds too little room (following a car coming
  -- the other way stops the cop dead in the road: the next cop ran into
  -- it); only the pass cap of a tight pass
  if st.onc then st.blocked, st.outOfRange = false, nil end
  -- (cop-steer-2) too little room on its side: the other side, taken once
  -- if it's clear; neither clear: follow the car instead of squeezing past
  if st.blocked and cfg.copSirenSteerSideLatch and probed and not st.outOfRange then
    st.otherClear = nil
    local mo = p.moveOther or 0
    -- (only a pass within copSirenSteerOffsetMax: across a car pulled over
    -- to its kerb is further than that; cop_yield sf curve, it was taken and
    -- the cop ran into the car)
    -- (and never across a car pulled over to a known kerb: only one whose
    -- kerb is unknown, a car with no room in a one-lane street)
    if not st.switched and not st.kerbKnown and math.abs(mo) > 0.05 and math.abs(line + mo) <= cfg.copSirenSteerOffsetMax then
      local sgnO = mo >= 0 and 1 or -1
      local okP, roomO, whatO = pcall(probeSide, s, flat(s.right) * sgnO, math.abs(mo), span, i, probePoints(s, p, sgnO, -(st.side or p.side)))
      st.otherClear = okP and (whatO == nil or roomO >= math.abs(mo) - slack)
      st.otherWhat = okP and whatO or "?"
      if st.otherClear then
        st.switched, st.side, st.moveSgn = true, -(st.side or p.side), nil  -- (not counted as a flip)
        stats.copSteerSideSwitches = (stats.copSteerSideSwitches or 0) + 1
        log("siren: %s round traffic #%d: too little room (%s %.2f m off), passes on the other side (%s)", s.key, i,
            tostring(st.what), st.room or -1, whatO and string.format("%s %.2f m off", whatO, roomO) or "clear")
      end
    end
  end
  if st.blocked and cfg.copSirenSteerFollow and cfg.copSirenSteerSideLatch and not st.switched
     and (st.followT or 0) < (cfg.copSirenSteerFollowMax or 6) then
    if not st.follow then
      st.follow = true
      stats.copSteerFollows = (stats.copSteerFollows or 0) + 1
      log("siren: %s round traffic #%d: no room on either side (%s; other side %s), follows it", s.key, i,
          tostring(st.what), tostring(st.otherWhat))
    end
  elseif st.follow and not st.blocked then
    st.follow = false  -- room again: passes
  elseif st.follow and (st.followT or 0) >= (cfg.copSirenSteerFollowMax or 6) then
    st.follow = false
    log("siren: %s followed traffic #%d %.1f s: creeps past", s.key, i, st.followT)
  end
  if st.follow then
    -- hold where it is (no squeezing into the gap), at the car's speed,
    -- copSirenSteerFollowGap m back
    st.followT = (st.followT or 0) + dt
    stats.copSteerFollowFrames = (stats.copSteerFollowFrames or 0) + 1
    eff = line
  end
  st.eff = eff
  local ok = pcall(function() cop:SetSteerOffset(st.eff, jumped and 1000 or cfg.copSirenSteerRate) end)
  if st.follow then
    local gapA = p.gapAlong or 99
    local cap = math.max(0, carV + (gapA - (cfg.copSirenSteerFollowGap or 8)) * 0.8)
    if gapA < (cfg.copSirenSteerFollowGap or 8) * 0.5 then cap = 0 end
    pcall(function()
      local has = cop.SpeedCap
      if not has or has < 0 or has > cap then cop:SetSpeedCap(cap) end
    end)
  elseif st.blocked then
    stats.copSteerBlockedFrames = (stats.copSteerBlockedFrames or 0) + 1
    local cap = carV + (cfg.copSirenSteerBlockedSpeed or 4)
    if s.v > cap then
      pcall(function()
        local has = cop.SpeedCap
        if not has or has < 0 or has > cap then cop:SetSpeedCap(cap) end
      end)
    end
  end
  if ok and (steerLoggedAt[s.key] or 0) < now - 1 then
    steerLoggedAt[s.key] = now
    log("siren: %s steers %.2f m beside its route round traffic #%d (now %.2f m; probe room %s%s)", s.key, st.eff, i,
        move, st.room and string.format("%.2f m", st.room) or "-", st.what and (": " .. st.what) or "")
  end
  return ok
end

local function steerCops()
  if not cfg.copSirenSteer then return end
  for _, s in ipairs(sources) do
    local copObj = s.cop and AIMAP:Police(s.cop)
    local mode = copObj and steerMode(copObj)
    if s.cop and s.ics and mode == "offset" then
      -- path-relative: a car stays the one it steers round while it's
      -- ahead or beside it, however far over the cop is by now
      local st = steerState[s.key]
      local pick, pickMove, pickV, tight = nil, 0, 0, false
      -- (bend-side1) the line in SteerLine units: the hook's own (every
      -- mode with copSirenSteerAtCar; the road line only, before)
      local okLn, lineNow = pcall(function() return copObj.SteerLine end)
      lineNow = (okLn and type(lineNow) == "number") and lineNow or nil
      local atCar = cfg.copSirenSteerAtCar or (cfg.copSirenSteerLine or 2) ~= 0
      local watch = cfg.copSirenSteerWatch or 0
      local oncOn = cfg.copSirenSteerOncoming  -- (bend-side0)
      -- (bend-side1) mode 0's line runs through the AI's target along the
      -- direction to it: with the target under 30 m off (the hook then aims
      -- at it moved sideways, not along the line) or nearer than the car,
      -- the direction swings and a spot beside the car read 5.8 m one way,
      -- then -2.3 the other (-153027): measured at the car only past both
      local tgtDist = math.huge
      if (cfg.copSirenSteerLine or 0) == 0 then
        local okD, dbg = pcall(function() return copObj.SteerDebug end)
        tgtDist = (okD and dbg and type(dbg.z) == "number") and dbg.z or 0
      end
      -- (bend-side1) ... and under 30 m the hook aims straight at the target
      -- moved `offset` along the line's right (lua-api-notes): the target T
      -- and that right r are worked out from SteerLineAt (linear: (pos - T)
      -- . r) and the target's distance, so the offset whose aim point puts
      -- the cop's straight path through a spot can be solved for
      -- (copSirenSteerNearAim). Without it the cop was held on that line
      -- through the near target and drifted in beside the car (0.07-0.19 m
      -- apart, -153834)
      local near = nil
      if atCar and cfg.copSirenSteerAtCar and cfg.copSirenSteerNearAim and lineNow and tgtDist > 2 and tgtDist < 30 then
        pcall(function()
          local c = s.pos
          local l0 = copObj:SteerLineAt(c)
          local rx, rz = copObj:SteerLineAt(c + Vector3(1, 0, 0)) - l0, copObj:SteerLineAt(c + Vector3(0, 0, 1)) - l0
          if math.abs(l0) > 1e6 or math.abs(rx * rx + rz * rz - 1) > 0.05 or math.abs(l0) >= tgtDist then return end
          -- the line's direction (the hook's anchor: right = (-a.z, a.x))
          local ax, az = rz, -rx
          local along = math.sqrt(tgtDist * tgtDist - l0 * l0)
          local tx, tz = -rx * l0 + ax * along, -rz * l0 + az * along  -- T - cop
          local function cross(ux, uz, vx, vz) return ux * vz - uz * vx end
          near = { tx = tx, tz = tz, rx = rx, rz = rz, cross = cross, d = tgtDist }
          -- the offset that aims straight along the cop's heading (held)
          local h = s.fwd
          local k = cross(rx, rz, h.x, h.z)
          if math.abs(k) > 0.05 then near.hold = -cross(tx, tz, h.x, h.z) / k end
        end)
      end
      -- the near-aim offset whose straight path from the cop passes point q
      -- (nil: q not well short of the target, or no solution)
      local function nearAim(q)
        if not near then return nil end
        local qx, qz = q.x - s.pos.x, q.z - s.pos.z
        local dq = math.sqrt(qx * qx + qz * qz)
        if dq < 2 or dq > near.d - 2 or qx * near.tx + qz * near.tz <= 0 then return nil end
        local k = near.cross(near.rx, near.rz, qx, qz)
        if math.abs(k) < 0.05 * dq then return nil end
        return -near.cross(near.tx, near.tz, qx, qz) / k
      end
      -- side: the side to pass on, along the car's X row (nil: worked out).
      -- Returns the candidate { pick fields, move, v } or nil
      local function look(i, kerbDir, keep, side)
        local amb = AIMAP:Vehicle(i)
        if not (amb and amb.Instance.Flags ~= 0) then return end
        local am = amb:GetMatrix()
        local d = am:GetRow(3) - s.pos
        local ahead = dot(d, s.fwd)
        local back, front = amb.BackBumperDistance, amb.FrontBumperDistance
        if ahead > -(front + 2.5) and ahead < cfg.copSirenSteerOffsetAhead and math.abs(d.y) < 4 then
          -- across the car's own heading (it's on its lane): measured across
          -- the cop's, a cop 40 m back and 2 degrees off read the car 1.4 m
          -- off where it was and steered too little (cop_yield London)
          local cr = am:GetRow(0)
          local latC = -dot(d, cr)  -- the cop, to the car's right (+)
          -- (bend-side0) an oncoming car: where the cop's heading takes it
          -- when it's abreast of the car, not where it is now across the
          -- car's heading: past a kink the car faces along the road beyond
          -- it, and a cop 20 m back cutting the inside read 5 m off it, then
          -- the other side of it, while its heading ran between the car and
          -- its kerb (-011143, hit at 4.3 s)
          local skew = 0
          if oncOn and yielding[i] and yielding[i].oncoming then
            local cf = am:GetRow(2) * -1.0
            local den = dot(s.fwd, cf)
            local tA = den < -0.5 and dot(d, cf) / den or -1
            if tA > 0 then
              latC = dot(s.fwd * tA - d, cr)
              -- (bend-side0) a car stopped slanted across the cop's course (at
              -- the kink, 12-16 deg): the nearer of the cop's courses abreast of
              -- its two ends, and the cop's own length slanted across it
              -- (copSirenSteerOncomingSkew = the cop's half length; held 3.4 m
              -- off its line, 0.4 m short of the 3.7 asked, it touched a car
              -- 1.6 m over at the kink, -020022)
              local sk = cfg.copSirenSteerOncomingSkew
              if sk then
                local function latAt(e) return dot(s.fwd * ((dot(d, cf) + e) / den) - d, cr) end
                local l1, l2 = latAt(front), latAt(-back)
                if l1 * l2 > 0 then latC = math.abs(l1) < math.abs(l2) and l1 or l2 end
                skew = sk * math.sqrt(math.max(0, 1 - den * den))
              end
            end
          end
          local half = math.max(amb.LSideDistance, amb.RSideDistance) + skew
          local need = half + cfg.copSirenSteerHalf + cfg.copSirenSteerGap
          -- (cop-yield-fix) where the cop will be across the car when it gets
          -- there, at the rate it's closing in sideways now (at most
          -- copSirenSteerPredict s on): on a bend the cop's AI heads for a
          -- target past the bend, across the car's lane; a cop 4.5 m out
          -- drifted in to 1.9 m and rear-ended the car, looked at only once
          -- under `need`, 13 m back (cop_yield to=curve sf, path 301 side 1)
          local latP = latC
          local horizon = cfg.copSirenSteerPredict or 0
          if horizon > 0 then
            local closingNow = s.v - math.max(0, amb.Speed * dot(am:GetRow(2) * -1.0, s.fwd))
            local tP = math.max(0, math.min(horizon, (ahead - back - 2.5) / math.max(closingNow, 1)))
            local vLat = dot(s.ics.Velocity, cr) - amb.Speed * dot(am:GetRow(2) * -1.0, cr)
            latP = latC + vLat * tP
          end
          if keep or math.abs(latC) < need + watch or math.abs(latP) < need then
            -- it passes on the side away from the car's kerb (unknown: the
            -- side it's on already); move: to the cop's right (+)
            side = side or (kerbDir and -kerbDir or (latC >= 0 and 1 or -1))
            -- (only a drift in towards the car counts: one outwards is mostly
            -- the steering itself, and would stop it half-way)
            if side * latP > side * latC then latP = latC end
            -- already further out than that on its side: hold, never pull in
            -- (cop_yield sf: kept, it was drawn from 2.0 m to 0.76 m apart)
            local flip = dot(cr, s.right) >= 0 and 1 or -1
            local move = side * latP >= need and 0 or (side * need - latP) * flip
            -- (and what passing on the other side would take)
            local moveOther = -side * latC >= need and 0 or (-side * need - latC) * flip
            -- (bend-side0) the move to the spot itself, held or not (raw: a
            -- cop further out may come back in this far)
            local raw = (side * need - latP) * flip
            -- (cop-steer-2) on the hook's own line where it can: the spot
            -- beside the car measured across the road line (on a bend the car's
            -- X row and the cop's right aren't parallel: the flip above read the
            -- wrong way on a 98 deg sf bend)
            -- out: which way is further from the car, in offset units (+ = the
            -- cop's right)
            local out, measured = side * flip, false
            local naS, naO = nil, nil
            if near then
              local c, crf = am:GetRow(3), flat(cr)
              naS, naO = nearAim(c + crf * (side * need)), nearAim(c + crf * (-side * need))
            end
            if naS and naO then
              -- (bend-side1) a near target (mode 0): the aim offset whose
              -- straight path passes the spot, or straight on if that
              -- passes further out (at most copSirenSteerHoldMax further)
              out = naS >= naO and 1 or -1
              local o = naS
              if near.hold and out * near.hold >= out * naS then
                o = near.hold
                local hm = cfg.copSirenSteerHoldMax
                if hm and out * (o - naS) > hm then o = naS + out * hm end
              end
              move, moveOther, measured, raw = o - lineNow, naO - lineNow, true, naS - lineNow
              stats.copSteerNearAim = (stats.copSteerNearAim or 0) + 1
            elseif atCar and lineNow and tgtDist >= 30 and ahead + front + 5 < tgtDist then
              local okA, la, lo = pcall(function()
                local c = am:GetRow(3)
                local crf = flat(cr)
                return copObj:SteerLineAt(c + crf * (side * need)), copObj:SteerLineAt(c + crf * (-side * need))
              end)
              if okA and type(la) == "number" and math.abs(la) < 1e6 and type(lo) == "number" and math.abs(lo) < 1e6 then
                if cfg.copSirenSteerAtCar then
                  -- (bend-side1) at the car: the line through the spot beside
                  -- it, unless the cop's own line (held where it is) passes
                  -- further out there already
                  out = la >= lo and 1 or -1
                  raw = la - lineNow + (latC - latP) * flip
                  move = out * lineNow >= out * la and 0 or raw
                  -- held no further out than copSirenSteerHoldMax past that
                  -- spot: held 7 m out across the bend, in the other lane, a
                  -- cop hit a van stopped at that kerb (-152151)
                  local hm = cfg.copSirenSteerHoldMax
                  if move == 0 and hm and out * (lineNow - la) > hm then move = la + out * hm - lineNow end
                  moveOther = -out * lineNow >= -out * lo and 0 or lo - lineNow
                  measured = true
                else
                  raw = la - lineNow + (latC - latP) * flip
                  if move ~= 0 then move = raw end
                  if moveOther ~= 0 then moveOther = lo - lineNow end
                end
              end
            end
            -- (the watch band: only a car it needs no move for yet, or one it
            -- is to steer round on this side)
            if not keep and math.abs(latC) >= need and math.abs(latP) >= need and move ~= 0 and not measured then return end
            local closing = s.v - math.max(0, amb.Speed * dot(am:GetRow(2) * -1.0, s.fwd))
            -- (an oncoming car shows the cop its front)
            local nearEnd = dot(am:GetRow(2) * -1.0, s.fwd) < 0 and front or back
            return { i = i, ahead = ahead, side = side, moveOther = moveOther,
                     gapAlong = ahead - nearEnd - 2.5, carPos = am:GetRow(3), cr = flat(cr),
                     cf = flat(am:GetRow(2) * -1.0), latC = latC, flip = flip, front = front, out = out, atCar = measured, raw = raw,
                     kerbKnown = kerbDir ~= nil or (keep and st and st.kerbKnown) or false,
                     move = move, v = s.v - closing,
                     -- (bend-side0) past an oncoming car on its heading's course
                     -- under `need` off: the pass cap too (copSirenSteerPassSpeed);
                     -- at 20-28 m/s the AI's cut into the bend beat the offset and
                     -- it clipped cars 0.5-1 m off (-012249, -014706)
                     tight = math.abs(latC) < ((oncOn and yielding[i] and yielding[i].oncoming) and need
                                               or half + cfg.copSirenSteerHalf + 0.2) }
          end
        end
        return nil
      end
      local function take(c, latched)
        if c and (latched or not pick or c.ahead < pick.ahead) then pick, pickMove, pickV = c, c.move, c.v end
        if c and c.tight then tight = true end
      end
      -- the other cars it would pass now: { car index, kerb side }; onc:
      -- the oncoming cars yielding instead (copSirenSteerOncoming), "both":
      -- both kinds
      local function others(fn, onc)
        for i, e in pairs(yielding) do
          if (onc == "both" and (oncOn or not e.oncoming)) or (onc ~= "both" and (not e.oncoming) == (not onc)) then
            local pull = e.target ~= 0 and e.target or e.off
            -- (an oncoming one only once it's pulled over to a known kerb,
            -- and only heading against the cop: not the cars at 45 deg in
            -- a junction, nor one with nowhere to go)
            local okO = not e.oncoming or (pull ~= 0 and pcall(function()
              local amb = AIMAP:Vehicle(i)
              if dot(amb:GetMatrix():GetRow(2) * -1.0, s.fwd) > -0.8 then error("across") end
            end))
            if okO then fn(i, pull ~= 0 and (pull > 0 and 1 or -1) or nil) end
          end
        end
        if onc == true then return end
        local now = os.clock()
        for i, untilT in pairs(noPullUntil) do
          if untilT < now - 2 then noPullUntil[i], noPullKerb[i] = nil, nil
          elseif yielding[i] == nil then fn(i, noPullKerb[i]) end
        end
      end
      if st and (s.v > 2 or st.follow) then
        -- (bend-side0) latched on an oncoming car: a car going its way that
        -- needs steering round comes first
        if st.onc and s.v > 5 then others(function(i, kerbDir) take(look(i, kerbDir)) end) end
        -- (cop-steer-2) the side picked for this car stays (copSirenSteerSideLatch)
        if not pick then
          take(look(st.car, nil, true, cfg.copSirenSteerSideLatch and st.side or nil), true)
          if pick then pick.onc = st.onc end
        end
        if not pick then st = nil end
      end
      if pick and cfg.copSirenSteerLatchOthers and s.v > 5 then
        -- (bend-side1) the others on its side count too: the furthest out
        -- any of them needs (the latched car is still the episode's)
        local opp = nil  -- (bend-side0) the oncoming car on the other side that needs the cop furthest its way
        others(function(i, kerbDir)
          if i == pick.i then return end
          local c = look(i, kerbDir)
          if c and c.tight then tight = true end
          -- (only one past the car's front: one the cop reaches first, as on
          -- the side-1 bend where a van stops at the far kerb before the
          -- car, it pulled the cop in at the car it was about to pass, and
          -- -031301 touched that car)
          if oncOn and c and c.out ~= pick.out and c.raw and yielding[i] and yielding[i].oncoming
             and c.ahead > pick.ahead + (pick.front or 0)
             and (not opp or c.raw * c.out > opp.raw * opp.out) then opp = c end
          if c and c.out == pick.out and c.move * c.out > pickMove * pick.out then
            pickMove = c.move
            pick.also, pick.alsoAhead = i, c.ahead
            if not (st and st.alsoLogged == i) then
              if st then st.alsoLogged = i end
              stats.copSteerAlso = (stats.copSteerAlso or 0) + 1
              log("siren: %s steering round traffic #%d: traffic #%d %.0f m ahead needs it further out (%.2f m)", s.key,
                  pick.i, i, c.ahead, c.move)
            end
          end
        end, "both")
        -- (bend-side0) and between it and an oncoming car stopped at its
        -- kerb on the other side: a cop held further out than the car it
        -- steers round needs comes back in towards that car as far as the
        -- oncoming one needs (at most to that car's own spot: no room for
        -- both and the car it passes keeps its gap; half way between them
        -- was in play when the cop touched a wide side-1 car, -0.07 m,
        -- -031301). Held
        -- 2.45 m off the car it passed, it went by an oncoming taxi 0.45 m
        -- off and clipped it (-012249)
        if opp and cfg.copSirenSteerOncomingCorridor ~= false and pickMove * opp.out < opp.raw * opp.out then
          local lim = pick.raw or pickMove
          local new = opp.raw
          if new * pick.out < lim * pick.out then new = lim end
          if new ~= pickMove then
            pickMove = new
            pick.between = opp.i
            if not (st and st.betweenLogged == opp.i) then
              if st then st.betweenLogged = opp.i end
              stats.copSteerBetween = (stats.copSteerBetween or 0) + 1
              log("siren: %s steering round traffic #%d: keeps off oncoming traffic #%d %.0f m ahead too (move %.2f m)", s.key,
                  pick.i, opp.i, opp.ahead, new)
            end
          end
        end
      end
      if not pick and s.v > 5 then
        others(function(i, kerbDir) take(look(i, kerbDir)) end)
        -- (bend-side0) then the oncoming ones
        if not pick and oncOn then
          others(function(i, kerbDir) take(look(i, kerbDir)) end, true)
          if pick then pick.onc = true end
        end
      end
      local ok = steerByOffset(s, copObj, pick, pickMove, pickV, tight)
      if pick then
        local cap = pickV + (cfg.copSirenSteerPassSpeed or 1e9)
        if tight and s.v > cap then
          pcall(function()
            local has = copObj.SpeedCap
            if not has or has < 0 or has > cap then copObj:SetSpeedCap(cap) end
          end)
        end
        if ok then stats.copSteered = (stats.copSteered or 0) + 1 end
      end
    elseif s.cop and s.ics and s.v > 5 then
      local want, why, carV, tight = nil, nil, 0, false
      -- kerbDir: +1 / -1, the car's kerb along its X row (nil: unknown)
      local function around(i, kerbDir)
        local amb = AIMAP:Vehicle(i)
        if not (amb and amb.Instance.Flags ~= 0) then return end
        local am = amb:GetMatrix()
        local d = am:GetRow(3) - s.pos
        local ahead = dot(d, s.fwd)
        local back, front = amb.BackBumperDistance, amb.FrontBumperDistance
        if ahead > -(front + 2.5) and ahead < cfg.copSirenSteerAhead and math.abs(d.y) < 4 then
          local lat = dot(d, s.right)  -- the car's centre, to the cop's right (+)
          local half = math.max(amb.LSideDistance, amb.RSideDistance)
          local need = half + cfg.copSirenSteerHalf + cfg.copSirenSteerGap
          if math.abs(lat) < need then
            -- its kerb, in the cop's frame: the cop passes on the other side
            -- (unknown: the side the cop is on already)
            local kerb = kerbDir and dot(am:GetRow(0), s.right) * kerbDir or lat
            local sgn = kerb >= 0 and 1 or -1
            -- the cop must get to lat = sgn * need: move by lat - sgn * need,
            -- in the time it takes to close up (a moving car: closing speed)
            local move = lat - sgn * need
            local closing = s.v - math.max(0, amb.Speed * dot(am:GetRow(2) * -1.0, s.fwd))
            local t = math.max(0.25, (ahead - back - 2.5) / math.max(closing, 1))
            local w = math.max(-cfg.copSirenSteerMax, math.min(cfg.copSirenSteerMax, move / t))
            if not want or math.abs(w) > math.abs(want) then want, why, carV = w, i, s.v - closing end
            -- (still less than 0.2 m between the bodies: slow down too)
            if math.abs(lat) < half + cfg.copSirenSteerHalf + 0.2 then tight = true end
          end
        end
      end
      for i, e in pairs(yielding) do
        if not e.oncoming then
          local pull = e.target ~= 0 and e.target or e.off
          around(i, pull ~= 0 and (pull > 0 and 1 or -1) or nil)
        end
      end
      -- and cars that had no room to pull over for a cop (cop_yield to=wide
      -- sf: a van in a one-lane street, rear-ended at 3.6 s)
      local now = os.clock()
      for i, untilT in pairs(noPullUntil) do
        if untilT < now - 2 then noPullUntil[i], noPullKerb[i] = nil, nil
        elseif yielding[i] == nil then around(i, noPullKerb[i]) end
      end
      if want then
        local ok = pcall(function()
          local vel = s.ics.Velocity
          local vl = dot(vel, s.right)
          if (want > 0 and vl < want) or (want < 0 and vl > want) then
            s.ics.Velocity = vel + s.right * (want - vl)
          end
        end)
        -- and, while still that tight, no faster than copSirenSteerPassSpeed
        -- past the car (cop_yield to=wide sf: steered 2.4 m over, it still
        -- swiped a van at 35 m/s); a lower cap set by the mod's own cop
        -- braking stays
        local cap = carV + (cfg.copSirenSteerPassSpeed or 1e9)
        if tight and s.v > cap then
          pcall(function()
            local cop = AIMAP:Police(s.cop)
            local has = cop.SpeedCap
            if not has or has < 0 or has > cap then cop:SetSpeedCap(cap) end
          end)
        end
        if ok then
          stats.copSteered = (stats.copSteered or 0) + 1
          if (steerLoggedAt[s.key] or 0) < os.clock() - 1 then
            steerLoggedAt[s.key] = os.clock()
            log("siren: %s steers %.1f m/s sideways round traffic #%d", s.key, want, why)
          end
        end
      end
    end
  end
end

-- the hook's red-light hold (cfg.trafficRedLightHold; tests flip it per run)
local function applyLightHold()
  local want = cfg.trafficRedLightHold ~= false
  if lightHoldSet == want then return end
  local ok = pcall(function() aiVehicleSpline.SetRedLightHold(want) end)
  lightHoldSet = want
  log("red-light hold: %s", ok and tostring(want) or "not in this hook")
  stats.lightHold = ok and want or nil
end

-- every frame (also on foot: chasing cops, and letting go of yielding cars)
function S.update(onFoot)
  applyLightHold()
  capped, shown = {}, nil
  local now = os.clock()
  local dt = lastClock and math.min(math.max(now - lastClock, 0), 0.1) or (1 / 60)
  lastClock = now
  findSources(onFoot)
  local sirenOn = #sources > 0
  if not sirenOn and next(yielding) == nil then return end
  local here = Player.Car:GetICS():GetPosition()
  -- cars ahead of a siren going its way start yielding: yours every frame,
  -- the cops' every copSirenScan s
  copScanIn = copScanIn - dt
  local copScan = copScanIn <= 0
  if copScan then copScanIn = cfg.copSirenScan or 0.1 end
  local t0 = copScan and os.clock()
  local scannedCops = false
  local cars = nil
  for _, s in ipairs(sources) do
    if s.cop == nil then cars = cars or liveCars(); scanAhead(s, cars)
    elseif copScan then
      -- (the first one finds out whether the hook can shift cars)
      if hookOk == nil and AIMAP.NumAmbientVehicles > 0 and AIMAP:Vehicle(0) then hasHook(AIMAP:Vehicle(0)) end
      if hookOk then cars = cars or liveCars(); scanAhead(s, cars); scannedCops = true end
    end
  end
  if scannedCops then
    local took = os.clock() - t0
    stats.copScans = stats.copScans + 1
    stats.copScanTime = stats.copScanTime + took
    stats.copScanMax = math.max(stats.copScanMax, took)
  end
  -- yielding cars: over to the kerb and stopped while a siren is behind
  -- them; then back into the lane and on
  for i, e in pairs(yielding) do
    local amb = AIMAP:Vehicle(i)
    local am = amb and amb:GetMatrix()
    local p = am and am:GetRow(3)
    if not amb or amb.Instance.Flags == 0 or amb.InAccident or p:Dist(e.lastPos) > 15 then
      -- gone, hidden (stolen), crashed or recycled: let go
      if amb then letGo(amb) end
      yielding[i] = nil
      stats.yieldDropped = (stats.yieldDropped or 0) + 1
    else
      e.lastPos = p
      e.t = e.t + dt
      -- any siren still behind it keeps it over (the next cop of a chase)
      local behind = false
      for _, s in ipairs(sources) do
        -- (an oncoming car: the siren still coming at it, in the long strip,
        -- and moving: traffic gets by a siren that has stopped)
        if (not e.oncoming or (s.v or 0) >= cfg.sirenOncomingMinSpeed)
           and inStrip(s, am, 10, e.oncoming and cfg.sirenOncomingRangeMax or nil) then behind = true; break end
      end
      e.behindFor = behind and 0 or e.behindFor + dt
      if e.phase == "over" and e.behindFor > (sirenOn and cfg.sirenYieldHold or 0.3) then
        e.phase, e.t = "back", 0
        log("siren: traffic #%d drives on (%.2f m over, %.0f m from you)", i, e.off, p:Dist(here))
      end
      local want
      if e.phase == "over" then
        e.off = approach(e.off, e.target, cfg.sirenPullRate * dt)
        local over = math.abs(e.target - e.off) < 0.05
        -- a car caught changing lanes creeps on until it's on a lane line:
        -- stopped mid-change, the AI never set off again (siren_yield sf,
        -- a van 3.5 m off its lane: still standing 4 s after the cap went)
        e.recheck = (e.recheck or 0) - dt
        if e.recheck <= 0 then
          e.recheck = 0.25
          local _, w = kerbOffset(amb, am, hookOk and e.target ~= 0 and e.off or 0)
          local was = e.changing
          e.changing = w ~= nil and w:find("changing lanes", 1, true) ~= nil
          if e.changing ~= was then log("siren: traffic #%d %s", i, e.changing and "is changing lanes: creeps on" or "is in its lane") end
          -- an inner-lane car: over into the kerb lane once it's slow and
          -- the kerb lane beside it is clear; stopped where it is if
          -- something comes into the way mid-move
          if cfg.sirenInnerShift and e.innerTarget and not e.changing then
            if not e.inner and e.target == 0 and amb.Speed <= cfg.sirenInnerMaxSpeed then
              -- where it is now (siren_yield to=inner London: its AI had
              -- changed lanes meanwhile, and the shift worked out at the
              -- start took it 3.8 m past the lane it was then in)
              local kNow, wNow, innerNow = kerbOffset(amb, am, nil, true)
              if wNow == "inner" and innerNow then
                e.innerTarget = math.max(-cfg.sirenInnerMax, math.min(cfg.sirenInnerMax, innerNow))
              elseif kNow then
                local tk, _, why2 = pullTarget(amb, am, e.oncoming and cfg.sirenOncomingPullMax or nil)
                e.innerTarget, e.target, e.why = nil, tk, "now in the kerb lane: " .. tostring(why2)
                log("siren: traffic #%d is in the kerb lane now: pulls %.2f m", i, tk)
              else
                e.innerTarget = nil
              end
            end
            if e.innerTarget and not e.inner and e.target == 0 and amb.Speed <= cfg.sirenInnerMaxSpeed then
              local ok, by = laneClear(i, amb, am, e.innerTarget)
              if ok then
                e.target, e.inner = e.innerTarget, true
                stats.innerShifts = (stats.innerShifts or 0) + 1
                log("siren: traffic #%d (inner lane) moves over %.2f m: the kerb lane is clear", i, e.target)
              elseif e.blockedBy ~= by then
                e.blockedBy = by
                stats.innerWaits = (stats.innerWaits or 0) + 1
              end
            elseif e.inner and not over then
              local ok, by = laneClear(i, amb, am, e.target - e.off)
              if not ok then
                e.target = e.off
                stats.innerFrozen = (stats.innerFrozen or 0) + 1
                log("siren: traffic #%d (inner lane) stops moving over at %.2f m: %s in the way", i, e.off, tostring(by))
              end
            end
          end
        end
        over = math.abs(e.target - e.off) < 0.05
        want = (over and not e.changing) and 0 or (e.inner and cfg.sirenInnerSpeed or cfg.sirenYieldSpeed)
        if over and amb.Speed < 0.3 and not e.stoppedAt then
          e.stoppedAt = e.t
          stats.yieldStopped = (stats.yieldStopped or 0) + 1
          log("siren: traffic #%d stopped %.2f m over after %.1f s (from %.1f m/s)", i, e.off, e.t, e.speed0)
        end
      else
        want = cfg.sirenResumeSpeed
        -- stopped short of a red light: slide back in where it stands (the
        -- AI's own kick would roll it up to the line meanwhile); the hook
        -- then holds it there until green (trafficRedLightHold)
        if amb.Speed < 0.5 and redAhead(amb) then
          want = 0
          if not e.lightWait then e.lightWait = true; stats.yieldLightWait = (stats.yieldLightWait or 0) + 1 end
        end
        e.off = approach(e.off, 0, cfg.sirenPullRate * dt)
      end
      e.cap = math.max(want, math.min(e.cap, amb.Speed) - cfg.sirenYieldDecel * dt)
      if e.phase == "back" and e.off == 0 then
        letGo(amb)
        yielding[i] = nil
        stats.yieldDone = (stats.yieldDone or 0) + 1
      else
        if pcall(function() amb:SetSpeedCap(e.cap) end) then
          capped[i] = true
          stats.capped = stats.capped + 1
        end
        if hookOk and e.target ~= 0 then pcall(function() amb:SetSideOffset(e.off) end) end
      end
    end
  end
  -- (more-cops) what each part costs (s, for tests: copWatch)
  local t1 = os.clock()
  steerCops()
  local t2 = os.clock()
  guardShifted(dt)
  stats.steerTime = (stats.steerTime or 0) + (t2 - t1)
  stats.guardTime = (stats.guardTime or 0) + (os.clock() - t2)
end

-- tests: the cars yielding now
function S.yielding() return yielding end
function S.sources() return sources end  -- (tests: this frame's sirens)
-- tests: cops steering by offset now (per cop key), and whether the hook can
function S.copSteer() return steerState, offsetHook end

-- tests: "kerb", "inner" (next to the kerb lane) or nil, as the pull-over sees
-- traffic car amb's lane
function S.laneRole(amb)
  local k, why = kerbOffset(amb, amb:GetMatrix(), 0, true)
  return k and "kerb" or (why == "inner" and "inner" or nil)
end

return S
