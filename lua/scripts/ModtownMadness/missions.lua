-- Modtown Madness 2: the mission chain (missions branch).
--
-- cfg.missionKey (M) starts the next mission anywhere; one after the
-- other, each paid once, the number done is saved (persist.lua). M twice
-- gives one up; a failed one is started again with M. Nothing happens
-- without the key but one hint line per level. While a mission runs the
-- other jobs wait (jobs.lua: no offers, the car order kept but quiet).
--
--   1 "Running late" (kind "ride"): a passenger waits at a kerb a few
--     streets off; stop beside them, they get in, and must be at the
--     drop-off before the time runs out (the way along the roads at
--     missionRideSpeed + missionRideGrace s). Stars don't end it, but they
--     won't get in or out with the cops after you. Getting out: back in
--     the same car within missionOutTime s.
--   2 "One careful owner" (kind "car"): a car of missionCars is parked at
--     a kerb; take it (E) and stop at the lock-up with it. The damage from
--     then on, as a share of missionCarDamage, is its condition: at 0 % the
--     mission fails, and up to half the pay goes with it. Leaving it is
--     fine: the line leads back to it.
--
-- Busted or wasted fails either. The passenger is one of taxi.lua's peds,
-- the car one of main.lua's parked cars (entry.keep: not cleared away when
-- you leave too many others). jobs.lua calls init / update / lineText /
-- wantedText / mapTarget / respawning / stop.

local Q = {}
local K = require("scripts/ModtownMadness/jobkit")
local roads = require("scripts/ModtownMadness/roads")
local hudline = require("scripts/ModtownMadness/hudline")
local career = require("scripts/ModtownMadness/persist")
local taxi = require("scripts/ModtownMadness/taxi")

local LIST = {
  { kind = "ride", name = "Running late" },
  { kind = "car", name = "One careful owner" },
}

local cfg, log, H, rnd, hud
local S = nil
local flat, money = K.flat, K.money

local function on() return cfg and cfg.carJobs and cfg.missions and true or false end
local function v(x, y, z) return Vector3(x, y, z) end
local function done() return math.floor(career.data().missions or 0) end
local function model() return string.lower(tostring(H.carModel())) end
local function pay(n) return (cfg.missionPay or {})[n] or 1500 end

local function setPhase(m, phase)
  m.phase, m.phaseAt, m.still = phase, S.t, 0
  S.lineDirty = true
end

-------------------------------------------------------------------------------
-- ending one
-------------------------------------------------------------------------------
local function finish(why)
  local m = S.m
  S.m = nil
  S.lineDirty = true
  S.last = { n = m.n, why = why, phase = m.phase, t = S.t }
  if m.entry then
    if m.phase == "ride" and not H.onFoot() and H.carSpeed() < 3 then
      taxi.peds.putOut(m.entry, why == "done" and m.dest or nil, why)
    else taxi.peds.hide(m.entry) end
  end
  if m.car then m.car.keep = nil end
end

local function fail(why, text)
  local m = S.m
  log("mission %d failed: %s (%s)", m.n, why, m.phase)
  S.stats.failed = S.stats.failed + 1
  finish(why)
  hud(text, 4.0)
  S.hintIn, S.hintAgain = cfg.missionAgainDelay or 6.0, true
end

local function complete(amount, note)
  local m = S.m
  S.stats.done = S.stats.done + 1
  career.missionDone(m.n, amount)
  log("mission %d done: paid %s%s", m.n, money(amount), note or "")
  S.paid = { n = m.n, pay = amount, condition = m.cond, left = m.left }
  finish("done")
  hud(string.format("Mission %d done! %s", m.n, money(amount)), 4.0)
  S.hintIn, S.hintAgain = cfg.missionNextDelay or 8.0, false
end

local function atKerb(here, spot, r)
  return flat(here, spot.kerb) < r and math.abs(here.y - spot.kerb.y) < 4
end

-- stopped there; with the cops after you: "Lose the cops first", false
local function stoppedClean(m, dt)
  if not K.stoppedFor(m, dt, H.carSpeed(), cfg.missionStopSpeed or 0.8, cfg.missionStopTime or 0.6) then return false end
  if H.wanted() == 0 then return true end
  if not m.refusedAt or S.t - m.refusedAt > (cfg.carJobRefuseRepeat or 4.0) then
    m.refusedAt = S.t
    S.stats.refused = S.stats.refused + 1
    hud(cfg.carJobRefuseText or "Lose the cops first", 3.0, nil, hudline.when("job-wanted", function() return H.wanted() > 0 end))
  end
  return false
end

local function roadTo(here, dest)
  local rd = roads.distance(here, dest.kerb, not H.onFoot() and roads.carHeading() or nil)
  return rd or flat(here, dest.kerb) * 1.4
end

local function destination(here, lo, hi)
  return K.destination(H, rnd, here, lo, hi, 10, cfg.jobDestSnapMax or 200)
end

-------------------------------------------------------------------------------
-- 1: the ride
-------------------------------------------------------------------------------
local ride = {}

function ride.start(m, here)
  m.spot = destination(here, cfg.missionMeetMin or 150, cfg.missionMeetMax or 350)
  if not m.spot then return false end
  m.entry = taxi.peds.take()
  if not m.entry then return false end
  taxi.peds.stand(m.entry, m.spot.walk, m.spot.kerb)
  setPhase(m, "meet")
  log("mission %d: '%s' waits at %.1f, %.1f, %.1f (%.0f m from you)", m.n, m.entry.name, m.spot.walk.x, m.spot.walk.y, m.spot.walk.z,
      flat(m.spot.walk, here))
  return true
end

function ride.update(m, dt, here)
  local peds = taxi.peds
  if m.phase == "meet" then
    if flat(here, m.spot.walk) < 40 and (not m.facedAt or S.t - m.facedAt > 1) then
      m.facedAt = S.t
      peds.stand(m.entry, peds.pos(m.entry), here)
    end
    peds.update(m.entry)
    if H.onFoot() or not atKerb(here, m.spot, cfg.missionStopRadius or 12) then m.still = 0 return end
    if stoppedClean(m, dt) then m.stopPos = here; setPhase(m, "boarding") end
  elseif m.phase == "boarding" then
    if H.onFoot() or flat(here, m.stopPos) > 3 then
      hud("Wait for them to get in", 2.0)
      peds.stand(m.entry, peds.pos(m.entry), here)
      return setPhase(m, "meet")
    end
    if not (peds.walkToCar(m.entry) or S.t - m.phaseAt > (cfg.taxiBoardTime or 8)) then return end
    m.dest = destination(here, cfg.missionRideMin or 700, cfg.missionRideMax or 1300)
    if not m.dest then return fail("no drop-off", "Mission: never mind") end
    peds.aboard(m.entry)
    m.road = roadTo(here, m.dest)
    m.time = m.road / (cfg.missionRideSpeed or 13) + (cfg.missionRideGrace or 25)
    m.left, m.switch = m.time, H.switches()
    setPhase(m, "ride")
    log("mission %d: aboard; drop-off at %.1f, %.1f, %.1f, %.0f m by road, %.0f s", m.n, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z,
        m.road, m.time)
    hud(string.format("I'm late! You have %d seconds", math.floor(m.time)), 4.0)
  elseif m.phase == "ride" then
    m.left = m.left - dt
    if m.left <= 0 then return fail("too slow", "Mission failed: too late") end
    if H.switches() ~= m.switch then return fail("changed cars", "Mission failed: you left them behind") end
    if H.onFoot() then
      m.outFor = (m.outFor or 0) + dt
      if m.outFor > (cfg.missionOutTime or 20) then return fail("left the car", "Mission failed: you left them behind") end
      return
    end
    m.outFor = nil
    if not atKerb(here, m.dest, cfg.missionStopRadius or 12) then m.still = 0 return end
    if stoppedClean(m, dt) then
      complete(pay(m.n), string.format(", %.0f s left of %.0f", m.left, m.time))
    end
  end
end

-- "Time 2:05: left - drop-off" ("2:05 left" read as time left); short: "2:05: "
local function clock(s) s = math.max(0, math.ceil(s)); return string.format("%d:%02d", s // 60, s % 60) end

function ride.line(m, here, place)
  if m.phase == "boarding" then return "They're getting in..." end
  if m.phase == "meet" then
    if atKerb(here, m.spot, cfg.missionStopRadius or 12) then return H.onFoot() and "Come back in a car" or "Passenger: stop here" end
    return place(m.spot.kerb, "", "passenger")
  end
  local t = clock(m.left) .. ": "
  if H.onFoot() then return t .. "Get back in the car!" end
  if atKerb(here, m.dest, cfg.missionStopRadius or 12) then return t .. "Drop-off: stop here" end
  return place(m.dest.kerb, "Time " .. t, "drop-off", nil, t)
end

function ride.target(m) return m.phase == "ride" and m.dest.kerb or m.spot.kerb end

-------------------------------------------------------------------------------
-- 2: the car
-------------------------------------------------------------------------------
local car = {}

function car.start(m, here)
  local mine = model()
  for _, c in ipairs((cfg.missionCars or {})[H.city()] or (cfg.missionCars or {}).default or {}) do
    if c[1] ~= mine and H.canDrive(c[1]) then m.model, m.label = c[1], c[2] break end
  end
  if not m.model then return false end
  -- a kerb with nothing standing on it
  for _ = 1, 6 do
    local s = destination(here, cfg.missionCarMin or 250, cfg.missionCarMax or 600)
    local g = s and PHYS:Collide(s.kerb + v(0, 3, 0), s.kerb - v(0, 6, 0))
    if g and H.kerbClear(s.kerb) then
      m.spot = s
      -- facing the way the traffic on that side goes (kerb on the right, London the left)
      local d = s.fwd
      local right = (s.walk.x - s.kerb.x) * -d.z + (s.walk.z - s.kerb.z) * d.x > 0
      if right == (H.city() == "london") then d = v(-d.x, 0, -d.z) end
      local p = v(s.kerb.x, g.Point.y, s.kerb.z)
      m.car = H.parkCar(m.model, 0, Matrix34(-d.z, 0, d.x, 0, 1, 0, -d.x, 0, -d.z, p.x, p.y + (cfg.missionCarLift or 0.3), p.z))
      break
    end
  end
  if not m.car then return false end
  m.car.keep = true
  m.at = m.spot.kerb
  setPhase(m, "find")
  log("mission %d: a '%s' parked at %.1f, %.1f, %.1f (%.0f m from you)", m.n, m.model, m.at.x, m.at.y, m.at.z, flat(m.at, here))
  return true
end

-- the car itself, not another of its model: you're in one of its model,
-- and it was within reach of where the car last stood
local function driving(m, here)
  if H.onFoot() or model() ~= m.model then m.inIt = false
  elseif not m.inIt then m.inIt = flat(here, m.at) < 15 end
  return m.inIt
end

function car.update(m, dt, here)
  local inIt = driving(m, here)
  if m.phase == "find" then
    if not inIt then return end
    m.dest = destination(here, cfg.missionDropMin or 700, cfg.missionDropMax or 1300)
    if not m.dest then return fail("no lock-up", "Mission: never mind") end
    m.car = nil
    m.dmg0, m.cond, m.warned = K.carDamage(), 1, 1
    m.road = roadTo(here, m.dest)
    career.count("carsStolen")
    setPhase(m, "deliver")
    log("mission %d: in the '%s'; lock-up at %.1f, %.1f, %.1f, %.0f m by road", m.n, m.model, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z, m.road)
    hud("Nice. Now don't scratch it!", 4.0)
    return
  end
  if not inIt then
    -- left somewhere: it's a parked car once you've taken another; not to be cleared away
    if not H.onFoot() and not m.car then
      for _, e in ipairs(H.parked()) do
        if e.basename == m.model and flat(e.car:GetICS():GetPosition(), m.at) < 15 then m.car = e; e.keep = true end
      end
      if not m.car then return fail("the car is gone", "Mission failed: the car is gone") end
    end
    m.still = 0
    return
  end
  if m.car then m.car.keep = nil; m.car = nil end
  m.at = v(here.x, here.y, here.z)
  m.cond = math.max(0, 1 - math.max(0, K.carDamage() - m.dmg0) / (cfg.missionCarDamage or 0.3))
  if m.cond <= 0 then return fail("smashed up", "Mission failed: you smashed it up") end
  if m.warned - m.cond >= 0.15 then
    m.warned = m.cond
    S.lineDirty = true
    hud(string.format("Careful! Car %d%%", math.floor(m.cond * 100 + 0.5)), 2.0, "info", "mission-car")
  end
  if not atKerb(here, m.dest, cfg.missionStopRadius or 12) then m.still = 0 return end
  if stoppedClean(m, dt) then
    local name = m.model
    complete(math.floor(pay(m.n) * (0.5 + 0.5 * m.cond) + 0.5), string.format(", car %.0f %%", m.cond * 100))
    H.deliverCar(name)
  end
end

function car.line(m, here, place)
  if m.phase == "find" or not m.inIt then
    if flat(here, m.at) < 12 then return string.format(H.onFoot() and "%s: E to get in" or "%s: get out and take it", m.label) end
    return place(m.at, "", "the " .. m.label)
  end
  local c = string.format("%d%%: ", math.floor(m.cond * 100 + 0.5))
  if atKerb(here, m.dest, cfg.missionStopRadius or 12) then return c .. "Lock-up: stop here" end
  return place(m.dest.kerb, "Car " .. c, "lock-up", nil, c)
end

function car.target(m) return (m.phase == "find" or not m.inIt) and m.at or m.dest.kerb end

local KIND = { ride = ride, car = car }

-------------------------------------------------------------------------------
-- the key
-------------------------------------------------------------------------------
local function start(n, here)
  local d = LIST[n]
  local m = { n = n, kind = d.kind, name = d.name, startedAt = S.t }
  S.m = m
  local ok, made = pcall(KIND[d.kind].start, m, here)
  if not ok then log("mission %d: start error: %s", n, tostring(made)); S.err = tostring(made) end
  if not (ok and made) then
    if m.entry then taxi.peds.hide(m.entry) end
    S.m = nil
    H.hud("No mission here: try another street", 3.0, nil, nil, true)
    return false
  end
  S.stats.started = S.stats.started + 1
  S.hintIn = nil
  H.hud(string.format("Mission %d: %s", n, d.name), 4.0, nil, nil, true)
  return true
end

local function keyPressed(here, busy)
  -- (answers to the key: up at once, whatever line 1 shows)
  local function hud(text, secs, kind, key) H.hud(text, secs, kind, key, true) end
  if S.m then
    if S.giveUpAt and S.t - S.giveUpAt < 4 then
      S.giveUpAt = nil
      log("mission %d given up", S.m.n)
      finish("given up")
      hud("Mission given up", 3.0)
    else
      S.giveUpAt = S.t
      hud((cfg.missionKeyName or "M") .. " again: give up the mission", 3.0)
    end
    return
  end
  local n = done() + 1
  if not LIST[n] then return hud("All missions done", 3.0) end
  if busy then return hud("Finish your job first", 3.0) end
  if H.wanted() > 0 then
    return hud(cfg.carJobRefuseText or "Lose the cops first", 3.0, nil, hudline.when("job-wanted", function() return H.wanted() > 0 end))
  end
  S.giveUpAt = nil
  if start(n, here) and Q.onStart then Q.onStart() end
end

-------------------------------------------------------------------------------
-- module interface (jobs.lua)
-------------------------------------------------------------------------------
function Q.init(config, logger, hooks, rndFn, hudFn)
  cfg, log, H, rnd, hud = config, logger, hooks, rndFn, hudFn
  S = { t = 0, m = nil, hintIn = cfg.missionHintDelay or 12.0, lineDirty = false,
        stats = { started = 0, done = 0, failed = 0, refused = 0, mapDraws = 0 } }
end

-- busy: another job is running
function Q.update(dt, here, busy)
  if not S then return end
  S.t = S.t + dt
  if not on() then
    if S.m then finish("switched off") end
    return
  end
  if career.pressed(cfg.missionKey) then keyPressed(here, busy) end
  if S.m then
    local ok, err = pcall(KIND[S.m.kind].update, S.m, dt, here)
    if not ok then
      log("mission: error: %s", tostring(err)); S.err = tostring(err)
      if S.m then fail("error", "Mission: never mind") end
    end
  elseif S.hintIn then
    S.hintIn = S.hintIn - dt
    if S.hintIn <= 0 and not busy and H.wanted() == 0 then
      S.hintIn = nil
      local n = done() + 1
      local k = cfg.missionKeyName or "M"
      if S.hintAgain then hud(k .. ": try the mission again", 4.0, "hint", "mission")
      elseif LIST[n] then hud(string.format("%s: mission %d, %s", k, n, LIST[n].name), 4.0, "hint", "mission") end
    end
  end
end

function Q.active() return S ~= nil and S.m ~= nil end

function Q.lineText(here, place)
  local m = S and S.m
  local t = m and KIND[m.kind].line(m, here, place) or nil
  return t and (t:gsub("^the ", "The "))
end

-- after the stars on line 2 while you're wanted
function Q.wantedText(here, place, room)
  local m = S and S.m
  if not m then return nil end
  if m.phase == "ride" then return place(m.dest.kerb, clock(m.left) .. ": ", "drop-off", room, clock(m.left) .. ": ") end
  return place(KIND[m.kind].target(m), "", m.phase == "deliver" and m.inIt and "lock-up" or (m.label or "passenger"), room)
end

function Q.takeLineRefresh()
  if S and S.lineDirty then S.lineDirty = false return true end
  return false
end

function Q.mapTarget() local m = S and S.m; return m and KIND[m.kind].target(m) or nil end
function Q.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end

function Q.respawning(kind)
  if S and S.m then fail(kind, kind == "busted" and "Mission failed: busted" or "Mission failed: wasted") end
end

function Q.stop()
  if S and S.m and S.m.entry then taxi.peds.hide(S.m.entry) end
  S = nil
end

-- tests
function Q.state() return S and { m = S.m, stats = S.stats, last = S.last, paid = S.paid, err = S.err, done = done() } end
Q.LIST = LIST
-- tests: you're in a `name` now, 8 m up the road, your car left parked
function Q.spareCar(name)
  local m = Player.Car:GetICS():GetMatrix()
  local f, p = m:GetRow(2), m:GetRow(3)
  H.switchCar(name, 0, Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x - f.x * 8, p.y + 0.3, p.z - f.z * 8))
end

return Q
