-- Modtown Madness 2: taxi fares (more-jobs branch).
--
-- Driving a taxi (any model in cfg.taxiModels: sf's va_taxi_f, London's
-- black cab), a fare is offered a few seconds later: a pedestrian waiting
-- on the pavement 40-250 m ahead ("Fare waiting 120 m ahead left", HUD line
-- 2; a map icon). Stop beside them (within taxiPickupRadius, under
-- taxiStopSpeed): they walk to the car and get in (hidden: Lua can't seat a
-- ped in a car). The drop-off is a kerb on the AI map's road graph 300-1200
-- m from the pick-up ("Drop-off 640 m ahead right"); stop there and they
-- get out at the kerb side and walk off along the pavement. The fare is
-- paid by the distance along the roads (roads.lua, taxiFareRoad; the
-- straight line when off), taxiFareBase + taxiFarePerKm, less
-- the damage done since the pick-up and a cut for every second over the
-- expected time. Leaving the taxi or getting wanted cancels the fare (a
-- passenger aboard gets out and walks off).
--
-- The waiting / passenger ped is a pedScriptedPed (a random stock model and
-- outfit, as carjack.lua's drivers; pooled per level, never released).
-- Ground: the hook's snap unless ownGroundSnap (as carjack.lua).
--
-- jobs.lua drives it: init / update / lineText / renderMap / stop, and
-- shares its session total and HUD line 2. Tunables: taxi* in config.lua.

local X = {}
local roads = require("scripts/ModtownMadness/roads")
local K = require("scripts/ModtownMadness/jobkit")  -- (K.avoided: not at a garage)

local cfg, log, H, session, rnd, hud
local S = nil
local keepAlive = {}  -- peds are never released (their level instance stays)
local hiddenSpot = Vector3(9100, -200, 9100)

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function flatUnit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return v(0, 0, 1) end
  return v(a.x / l, 0, a.z / l)
end
local function money(n) return string.format("$%d", math.floor(n + 0.5)) end
local function prop(p, name)
  local ok, val = pcall(function() return p[name] end)
  if ok then return val end
  return nil
end
-- body facing `dir` (peds face -Z, like cars)
local function faceMatrix(pos, dir)
  local back = v(-dir.x, 0, -dir.z)
  local side = v(back.z, 0, -back.x)
  return Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, pos.x, pos.y, pos.z)
end
local function ownSnap(p) return cfg.ownGroundSnap and prop(p, "SnapToGround") ~= nil end
local function place(p, pos)
  if not ownSnap(p) then p:SetPosition(pos) return end
  local hit = PHYS:Collide(pos + v(0, cfg.groundSnapAbove, 0), pos - v(0, cfg.groundSnapBelow, 0))
  p:SetPosition(v(pos.x, hit and hit.Point.y or pos.y, pos.z))
end

local function on() return cfg and cfg.carJobs and cfg.taxiFares and true or false end

local function isTaxi(model)
  return model and cfg.taxiModels and cfg.taxiModels[string.lower(tostring(model))] and true or false
end

local function carMatrix() return Player.Car.Instance:GetMatrix() end

local function carDamage()
  local ok, f = pcall(function()
    local d = Player.Car.CarDamage
    if not d.MaxDamage or d.MaxDamage <= 0 then return 0 end
    return math.max(0, math.min(1, d.DamageAmount / d.MaxDamage))
  end)
  return ok and f or 0
end

-------------------------------------------------------------------------------
-- peds
-------------------------------------------------------------------------------
local function takePed()
  local entry
  -- a random model: a free ped of it, else a new one (pool permitting), else any free one
  local city = AIMAP.CityData
  local name = city:GetGoodWeatherPedName(rnd(city.NumPedTypes) - 1)
  for _, e in ipairs(S.pool) do
    if not e.busy and e.name == name then entry = e break end
  end
  if not entry and #S.pool >= (cfg.taxiPedPool or 4) then
    for _, e in ipairs(S.pool) do
      if not e.busy then entry = e break end
    end
  end
  if not entry and #S.pool < (cfg.taxiPedPool or 4) then
    local p = pedScriptedPed()
    p:Init(name)
    if ownSnap(p) then p.SnapToGround = false end
    entry = { p = p, name = name }
    S.pool[#S.pool + 1] = entry
    keepAlive[#keepAlive + 1] = p
  end
  if not entry and #S.walkers > 0 then
    -- the oldest one walking off
    local w = table.remove(S.walkers, 1)
    entry = w.entry
  end
  if not entry then return nil end
  entry.busy = true
  local count = prop(entry.p, "VariantCount")
  if count and count > 1 then entry.p.Variant = rnd(count) - 1 end
  return entry
end

local function hidePed(entry)
  if not entry then return end
  pcall(function()
    entry.p:Stop()
    entry.p:SetPosition(hiddenSpot)
  end)
  entry.busy = false
end

local function pedPos(entry) return entry.p:GetMatrix():GetRow(3) end

-- one walking step towards `target`; true once there
local function walkTo(entry, target)
  local p = entry.p
  local at = pedPos(entry)
  if flat(at, target) < 0.8 then return true end
  local dir = flatUnit(target - at)
  p:TravelTo(at + dir * 2.0, false)
  p:Update()
  place(p, pedPos(entry))
  return false
end

-- a ped out of the car at the kerb side, walking off along the pavement
local function putOut(entry, spot, why)
  if not entry then return end
  local ok, err = pcall(function()
    local m = carMatrix()
    local c, right = m:GetRow(3), flatUnit(m:GetRow(0))
    local toWalk = spot and spot.walk or (c + right * 3.0)
    local side = ((toWalk.x - c.x) * right.x + (toWalk.z - c.z) * right.z) >= 0 and 1 or -1
    local door = c + right * (side * (cfg.taxiDoorGap or 1.4))
    local p = entry.p
    p:Stop()
    p:SetMatrix(faceMatrix(door, right * side))
    place(p, door)
    p:Update()
    -- along the pavement, the way the car was facing
    local fwd = flatUnit(m:GetRow(2)) * -1.0
    local walk = spot and spot.walk or (door + right * (side * 2.5))
    S.walkers[#S.walkers + 1] = { entry = entry, pts = { walk, walk + fwd * 30.0 }, k = 1, t = 0, from = door, why = why }
  end)
  if not ok then log("taxi: putting the passenger out: %s", tostring(err)); hidePed(entry) end
end

local function updateWalkers(dt, here)
  local keep = {}
  for _, w in ipairs(S.walkers) do
    w.t = w.t + dt
    local ok, alive = pcall(function()
      local at = pedPos(w.entry)
      if w.t > (cfg.taxiWalkOffTime or 12) or (here and flat(at, here) > (cfg.taxiWalkOffFar or 60)) then return false end
      local pt = w.pts[w.k]
      if not pt then w.entry.p:Stop(); w.entry.p:Update(); return true end
      if walkTo(w.entry, pt) then w.k = w.k + 1 end
      w.walked = flat(pedPos(w.entry), w.from)
      return true
    end)
    if ok and alive then keep[#keep + 1] = w else
      if not ok then log("taxi: walker: %s", tostring(alive)) end
      S.stats.walkedOff = S.stats.walkedOff + 1
      S.lastWalker = { walked = w.walked or 0, t = w.t, why = w.why }
      hidePed(w.entry)
    end
  end
  S.walkers = keep
end

-- the same peds for missions.lua's passenger
X.peds = {
  take = function() return takePed() end,
  hide = hidePed, pos = pedPos, putOut = putOut,
  update = function(entry) entry.p:Update() end,
  stand = function(entry, pos, facing)
    entry.p:Stop()
    entry.p:SetMatrix(faceMatrix(pos, flatUnit(facing - pos)))
    place(entry.p, pos)
    entry.p:Update()
  end,
  -- both arms up (the game has no wave); stand() ends it
  wave = function(entry) entry.p:PlayAnimation("STAND_ANTIC", false); entry.p:Update() end,
  -- one step to the nearer front door; true once there
  walkToCar = function(entry)
    local m = carMatrix()
    local c, right, at = m:GetRow(3), flatUnit(m:GetRow(0)), pedPos(entry)
    local side = ((at.x - c.x) * right.x + (at.z - c.z) * right.z) >= 0 and 1 or -1
    return walkTo(entry, c + right * (side * (cfg.taxiDoorGap or 1.4)))
  end,
  aboard = function(entry) hidePed(entry); entry.busy = true end,
  -- out of the car on `pos`'s side, to walk there (walk: one step; true once there)
  getOut = function(entry, pos)
    local m = carMatrix()
    local c, right = m:GetRow(3), flatUnit(m:GetRow(0))
    local side = ((pos.x - c.x) * right.x + (pos.z - c.z) * right.z) >= 0 and 1 or -1
    local door = c + right * (side * (cfg.taxiDoorGap or 1.4))
    entry.p:Stop()
    entry.p:SetMatrix(faceMatrix(door, right * side))
    place(entry.p, door)
    entry.p:Update()
  end,
  walk = function(entry, pos) return walkTo(entry, pos) end,
}

-------------------------------------------------------------------------------
-- fares
-------------------------------------------------------------------------------
local function setLine0() S.lineDirty = true end

local function makeOffer()
  local m = carMatrix()
  local c = m:GetRow(3)
  -- (ahead, then to the sides; not at a garage: jobkit.lua)
  local spot = K.spotAhead(H, cfg.taxiOfferAhead or 120, cfg.taxiOfferMin or 40, cfg.taxiOfferMax or 250)
  if not spot then return false end
  local entry = takePed()
  if not entry then return false end
  local p = entry.p
  local toRoad = flatUnit(spot.kerb - spot.walk)
  p:Stop()
  p:SetMatrix(faceMatrix(spot.walk, toRoad))
  place(p, spot.walk)
  p:Update()
  S.fares = S.fares + 1
  S.fare = { n = S.fares, phase = "offer", entry = entry, spot = spot, offeredAt = S.t, offerFrom = c, model = entry.name }
  S.stats.offers = S.stats.offers + 1
  log("taxi: fare #%d offered: '%s' waiting at %.1f, %.1f, %.1f (%.0f m from you)", S.fares, entry.name, spot.walk.x, spot.walk.y,
      spot.walk.z, flat(spot.walk, c))
  hud(cfg.taxiOfferText or "Fare waiting: pick them up", 3.0)
  setLine0()
  return true
end

-- the drop-off: a kerb taxiFareMin..taxiFareMax from the pick-up
-- (jobkit.lua: not at a garage, not snapped from far off)
local function pickDestination(from)
  return K.destination(H, rnd, from, cfg.taxiFareMin or 300, cfg.taxiFareMax or 1200, cfg.taxiDestTries or 8,
                       cfg.jobDestSnapMax or 200)
end

local function endFare(why, text, paidOut)
  local f = S.fare
  if not f then return end
  S.fare = nil
  S.nextIn = cfg.taxiNextDelay or 5.0
  if f.phase == "offer" or f.phase == "boarding" then
    -- they walk off from where they stand
    local at = pedPos(f.entry)
    local fwd = f.spot.fwd or v(1, 0, 0)
    S.walkers[#S.walkers + 1] = { entry = f.entry, pts = { f.spot.walk, f.spot.walk + fwd * 30.0 }, k = 1, t = 0, from = at, why = why }
  elseif f.phase == "aboard" then
    if paidOut ~= false and H.carSpeed() < (cfg.taxiOutSpeed or 3.0) then putOut(f.entry, paidOut and f.dest or nil, why)
    else hidePed(f.entry) end
  end
  S.last = { n = f.n, why = why, phase = f.phase, text = text }
  setLine0()
  if why ~= "paid" then
    S.stats.cancelled = S.stats.cancelled + 1
    session.faresCancelled = (session.faresCancelled or 0) + 1
    log("taxi: fare #%d %s (%s)", f.n, why, f.phase)
  end
  if text then hud(text, 3.0) end
end

local function payFare()
  local f = S.fare
  local straight = flat(f.pickup, f.dest.kerb)
  local dist = f.route or straight
  local base = (cfg.taxiFareBase or 100) + (cfg.taxiFarePerKm or 600) * dist / 1000
  local dmg = math.max(0, carDamage() - f.dmg0)
  local dmgCut = math.floor(base * dmg * (cfg.taxiFareDamageCut or 2.0) + 0.5)
  local elapsed = S.t - f.pickedAt
  local late = math.max(0, elapsed - f.expected)
  local lateCut = math.floor(late * (cfg.taxiFareLatePerSec or 4) + 0.5)
  local cut = math.min(math.floor(base * (cfg.taxiFareMaxCut or 0.8) + 0.5), dmgCut + lateCut)
  local pay = math.max(0, math.floor(base + 0.5) - cut)
  session.cash = session.cash + pay
  require("scripts/ModtownMadness/persist").earn("fare", pay)  -- (kept between sessions)
  session.fares = (session.fares or 0) + 1
  S.stats.paid = S.stats.paid + 1
  S.paid = { n = f.n, dist = dist, straight = straight, by = f.routeBy or "straight", base = math.floor(base + 0.5), damage = dmg, dmgCut = dmgCut, elapsed = elapsed,
             expected = f.expected, late = late, lateCut = lateCut, cut = cut, pay = pay, total = session.cash }
  session.lastFare = S.paid
  log("taxi: fare #%d paid: %.0f m (%s; straight %.0f m), base %s, damage %.0f %% (-%s), %.0f s (expected %.0f: -%s), cut %s, paid %s; total %s",
      f.n, dist, S.paid.by, straight, money(S.paid.base), dmg * 100, money(dmgCut), elapsed, f.expected, money(lateCut), money(cut), money(pay),
      money(session.cash))
  local text = cut > 0 and string.format("Fare paid %s (-%s)", money(pay), money(cut)) or string.format("Fare paid %s", money(pay))
  endFare("paid", text, true)
end

local function stoppedFor(dt, f)
  if H.carSpeed() < (cfg.taxiStopSpeed or 0.8) then f.still = (f.still or 0) + dt else f.still = 0 end
  return f.still >= (cfg.taxiStopTime or 0.6)
end

local function updateFare(dt, here, inTaxi)
  local f = S.fare
  if not inTaxi then
    return endFare("left the taxi", f.phase == "offer" and (cfg.taxiLostText or "Fare lost: you left the taxi")
                   or (cfg.taxiCancelText or "Fare cancelled: they got out"))
  end
  if H.wanted() > 0 then
    return endFare("wanted", f.phase == "offer" and "Fare lost: the cops scared them" or "Fare cancelled: cops!")
  end
  if f.phase == "offer" then
    local d = flat(here, pedPos(f.entry))
    if S.t - f.offeredAt > (cfg.taxiOfferTime or 120) or d > (cfg.taxiOfferDrop or 400) then
      return endFare("gave up", cfg.taxiGaveUpText or "The fare gave up waiting")
    end
    -- turned to the taxi once it's near
    if d < 40 and (not f.facedAt or S.t - f.facedAt > 1) then
      f.facedAt = S.t
      local p = f.entry.p
      local at = pedPos(f.entry)
      p:SetMatrix(faceMatrix(at, flatUnit(here - at)))
      place(p, at)
    end
    f.entry.p:Update()
    -- (beside them, or at the kerb spot in front of where they wait: on a
    -- wide pavement they stand well back from the road)
    local near = math.min(d, flat(here, f.spot.kerb)) < (cfg.taxiPickupRadius or 10) and math.abs(here.y - f.spot.walk.y) < 4
    if not near then f.still = 0 end
    if near and stoppedFor(dt, f) then
      f.phase, f.boardAt, f.stopPos, f.still = "boarding", S.t, here, 0
      S.stats.boarded = S.stats.boarded + 1
      log("taxi: fare #%d getting in (taxi %.1f m from them)", f.n, d)
      setLine0()
    end
  elseif f.phase == "boarding" then
    if flat(here, f.stopPos) > 3.0 then
      -- drove off: they stop where they are and wait
      f.phase, f.still = "offer", 0
      f.entry.p:Stop()
      log("taxi: fare #%d: the taxi drove off while they got in", f.n)
      hud("Wait for them to get in", 2.0)
      return
    end
    local m = carMatrix()
    local c, right = m:GetRow(3), flatUnit(m:GetRow(0))
    local at = pedPos(f.entry)
    local side = ((at.x - c.x) * right.x + (at.z - c.z) * right.z) >= 0 and 1 or -1
    local door = c + right * (side * (cfg.taxiDoorGap or 1.4))
    local there = walkTo(f.entry, door)
    if there or S.t - f.boardAt > (cfg.taxiBoardTime or 8) then
      f.walkedIn = flat(f.spot.walk, pedPos(f.entry))
      hidePed(f.entry)
      f.entry.busy = true
      f.dest = pickDestination(here)
      if not f.dest then
        f.phase = "aboard"
        return endFare("no drop-off", "Fare: never mind")
      end
      f.phase, f.pickedAt, f.pickup, f.dmg0 = "aboard", S.t, here, carDamage()
      local dist = flat(here, f.dest.kerb)
      -- paid by the way along the roads (taxiFareRoad), expected time from it
      f.route, f.routeBy = nil, "straight"
      if cfg.taxiFareRoad ~= false then
        local rd, info = roads.distance(here, f.dest.kerb, roads.carHeading())
        if rd then f.route, f.routeBy = rd, "road"
        else log("taxi: no road distance (%s): paid by the straight line", tostring(info and info.why)) end
      end
      if f.route then
        f.expected = f.route / (cfg.taxiFareSpeed or 10) + (cfg.taxiFareGrace or 20)
      else
        f.expected = dist * (cfg.taxiRouteFactor or 1.5) / (cfg.taxiFareSpeed or 10) + (cfg.taxiFareGrace or 20)
      end
      S.stats.pickedUp = S.stats.pickedUp + 1
      log("taxi: fare #%d aboard (%s, walked %.1f m in %.1f s); drop-off at %.1f, %.1f, %.1f, %.0f m (try %d; by road %s), expected %.0f s",
          f.n, there and "reached the door" or "timed out", f.walkedIn, S.t - f.boardAt, f.dest.kerb.x, f.dest.kerb.y, f.dest.kerb.z,
          dist, f.dest.tries or 0, f.route and string.format("%.0f m", f.route) or "-", f.expected)
      hud(string.format("Fare aboard: drop-off %.0f m", f.route or dist), 3.0)
      setLine0()
    end
  elseif f.phase == "aboard" then
    local d = flat(here, f.dest.kerb)
    local inside = d < (cfg.taxiDropRadius or 12) and math.abs(here.y - f.dest.kerb.y) < 4
    if inside ~= f.inZone then
      f.inZone = inside
      if inside then log("taxi: fare #%d: at the drop-off (%.1f m)", f.n, d) end
    end
    if inside and stoppedFor(dt, f) then
      f.dropDist = d
      payFare()
    elseif not inside then
      f.still = 0
    end
  end
end

-------------------------------------------------------------------------------
-- module interface (jobs.lua)
-------------------------------------------------------------------------------
function X.init(config, logger, hooks, sessionTable, rndFn, hudFn)
  cfg, log, H, session, rnd, hud = config, logger, hooks, sessionTable, rndFn, hudFn
  S = { t = 0, fare = nil, fares = 0, nextIn = cfg.taxiFirstDelay or 3.0, pool = {}, walkers = {}, lineDirty = false,
        stats = { offers = 0, boarded = 0, pickedUp = 0, paid = 0, cancelled = 0, walkedOff = 0, mapDraws = 0 }, active = false }
end

-- blocked: another job is running (no new offer)
function X.update(dt, here, blocked)
  if not S then return end
  S.t = S.t + dt
  if #S.walkers > 0 then updateWalkers(dt, here) end
  if not on() then
    if S.fare then endFare("switched off", nil) end
    return
  end
  local inTaxi = not H.onFoot() and isTaxi(H.carModel())
  if S.fare then
    local ok, err = pcall(updateFare, dt, here, inTaxi)
    if not ok then
      log("taxi: fare error: %s", tostring(err))
      S.err = tostring(err)
      local f = S.fare
      S.fare = nil
      if f then hidePed(f.entry) end
    end
    return
  end
  if not inTaxi or H.wanted() > 0 or blocked then
    S.nextIn = math.max(S.nextIn, cfg.taxiFirstDelay or 3.0)
    return
  end
  S.nextIn = S.nextIn - dt
  if S.nextIn <= 0 then
    local ok, made = pcall(makeOffer)
    if not ok then log("taxi: offer error: %s", tostring(made)); S.err = tostring(made) end
    if not (ok and made) then S.nextIn = 2.0 end
  end
end

-- HUD line 2 while a fare is offered or aboard (nil: none); place(target,
-- pre, label): jobs.lua's text for a target (the next turn, or the direction)
function X.lineText(here, place)
  local f = S and S.fare
  if not f then return nil end
  if f.phase == "boarding" then return cfg.taxiBoardingText or "Fare getting in..." end
  local target = f.phase == "offer" and f.spot.walk or f.dest.kerb
  -- (pt27-fixes) the offer's line: to the kerb beside the fare, where you
  -- stop (as the getaway's), not to the fare on the pavement 2-5 m on
  local lineTarget = (f.phase == "offer" and cfg.jobLineTrue ~= false and f.spot.kerb) or target
  local d = flat(here, target)
  if f.phase == "offer" then
    if math.min(d, flat(here, f.spot.kerb)) < (cfg.taxiPickupRadius or 10) then return "Fare: stop beside them" end
    return place(lineTarget, "", "Fare waiting")
  end
  if d < (cfg.taxiDropRadius or 12) then return "Drop-off: stop here" end
  return place(target, "", "Drop-off")
end

-- the line changed: jobs.lua refreshes it now (once)
function X.takeLineRefresh()
  if S and S.lineDirty then S.lineDirty = false return true end
  return false
end

-- an offer dropped without a word (a mission starts)
function X.withdraw() if S and S.fare then endFare("withdrawn", nil) end end

-- a fare aboard (the garage won't take the car then)
function X.busy() return S and S.fare and S.fare.phase ~= "offer" or false end
function X.active() return S and S.fare ~= nil or false end

function X.mapTarget()
  local f = S and S.fare
  if not f then return nil end
  if f.phase == "aboard" then return f.dest.kerb end
  return f.spot.walk
end
function X.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end

function X.stop()
  if S then
    if S.fare then hidePed(S.fare.entry) end
    for _, w in ipairs(S.walkers) do hidePed(w.entry) end
  end
  S = nil
end

-- tests
function X.state()
  if not S then return nil end
  local f = S.fare
  return { fare = f, phase = f and f.phase, stats = S.stats, paid = S.paid, last = S.last, walkers = S.walkers,
           lastWalker = S.lastWalker, nextIn = S.nextIn, err = S.err,
           pedPos = f and f.entry and f.phase ~= "aboard" and pedPos(f.entry) or nil }
end
function X.isTaxi(model) return isTaxi(model) end

return X
