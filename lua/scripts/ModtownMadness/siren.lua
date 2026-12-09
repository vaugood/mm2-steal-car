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

local S = {}

local cfg = nil
local log = function() end
local opts = {}  -- copOnDuty(i) -> bool (not a stolen cop), playerPos() -> Vector3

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
  local ok, path = pcall(function() return AIMAP:Path(amb.CurrentRoadId) end)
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
  local centre = lerp(path:GetCenterVertex(bs), path:GetCenterVertex(bs + 1), bk)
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
          local w = lerp(path:GetSidewalkVertex(bs, 0, side), path:GetSidewalkVertex(bs + 1, 0, side), bk)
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
      local w = lerp(path:GetSidewalkVertex(bs, 0, side), path:GetSidewalkVertex(bs + 1, 0, side), bk)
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
local function pullTarget(amb, am)
  local target, k, why = 0, nil, "no hook side offset"
  local inner = nil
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
      if math.abs(k) > cfg.sirenPullMax then
        target, why = k > 0 and cfg.sirenPullMax or -cfg.sirenPullMax, string.format("towards the kerb (%.2f m off)", k)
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
  for j = 0, AIMAP.NumAmbientVehicles - 1 do
    if j ~= i then
      local o = AIMAP:Vehicle(j)
      if o and o.Instance.Flags ~= 0 then
        local om = o:GetMatrix()
        if blocks(om:GetRow(3), o.FrontBumperDistance, o.BackBumperDistance, o.Speed, om:GetRow(2) * -1.0) then
          return false, "traffic #" .. j
        end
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
    local m = Player.Car:GetICS():GetMatrix()
    sources[1] = { key = "you", pos = m:GetRow(3), fwd = m:GetRow(2) * -1.0, right = m:GetRow(0),
                   range = cfg.sirenYieldRange, speed = 99 }
  end
  if not cfg.copSirenYield or hookOk == false then return end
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
                              range = math.max(cfg.sirenYieldRange, math.min(cfg.copSirenRangeMax, speed * cfg.copSirenLead)) }
  end
end

-- traffic car i (matrix am) is in source s's strip ahead: how far ahead, or nil
local function inStrip(s, am, extra)
  local d = am:GetRow(3) - s.pos
  local ahead = dot(d, s.fwd)
  if ahead > -(extra and cfg.sirenYieldPassed or 0) and ahead < s.range + (extra or 0)
     and math.abs(dot(d, s.right)) < cfg.sirenYieldWidth + (extra and 3 or 0) and math.abs(d.y) < 6 then
    return ahead
  end
  return nil
end

-- the traffic cars shown now (not yielding): { i, amb, am }, read once per
-- scan round however many sirens look at them
local function liveCars()
  local list = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and yielding[i] == nil and amb.Instance.Flags ~= 0 then
      list[#list + 1] = { i = i, amb = amb, am = amb:GetMatrix() }
    end
  end
  return list
end

-- cars ahead of source s going its way start yielding (cars: liveCars())
local function scanAhead(s, cars)
  local cop = s.cop ~= nil
  if cop and s.speed < cfg.copSirenMinSpeed then return end
  for _, c in ipairs(cars) do
    local i, amb, am = c.i, c.amb, c.am
    if yielding[i] == nil then
      if cop then stats.copScanChecks = stats.copScanChecks + 1 end
      local ahead = inStrip(s, am)
      if ahead and ahead > 0 and not (cop and (noPullUntil[i] or 0) > os.clock()) and not amb.InAccident
         and dot(am:GetRow(2) * -1.0, s.fwd) > cfg.sirenYieldHeading then
        local target, k, why, inner = pullTarget(amb, am)
        local shiftNow = false
        if cop and inner and math.abs(inner) >= cfg.copSirenMinPull and laneClear(i, amb, am, inner) then
          -- for a cop an inner-lane car moves over at once, or not at all
          target, shiftNow = inner, true
        end
        if cop and math.abs(target) < cfg.copSirenMinPull then
          -- (an inner-lane car stopped in front of a cop only blocks it)
          -- (its kerb, its lane, the cars beside it: not worth checking
          -- again every scan)
          stats.copSkippedNoPull = stats.copSkippedNoPull + 1
          noPullUntil[i] = os.clock() + (cfg.copSirenNoPullRecheck or 1.0)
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
  capped = {}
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
        if inStrip(s, am, 10) then behind = true; break end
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
                local tk, _, why2 = pullTarget(amb, am)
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
  guardShifted(dt)
end

-- tests: the cars yielding now
function S.yielding() return yielding end

-- tests: "kerb", "inner" (next to the kerb lane) or nil, as the pull-over sees
-- traffic car amb's lane
function S.laneRole(amb)
  local k, why = kerbOffset(amb, amb:GetMatrix(), 0, true)
  return k and "kerb" or (why == "inner" and "inner" or nil)
end

return S
