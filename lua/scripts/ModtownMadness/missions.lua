-- Modtown Madness 2: the mission chain (missions branch).
--
-- cfg.missionKey (M) starts the next mission anywhere; one after the
-- other, each paid once, the number done is saved (persist.lua). M twice
-- gives one up; a failed one is started again with M. Nothing happens
-- without the key but one hint line per level. While a mission runs the
-- other jobs wait (jobs.lua: no offers, the car order kept but quiet).
-- With all of them done M picks one to play again, for missionReplayPay of
-- its pay: each M shows the next, missionPickTime s without one starts it.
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
--     mission fails, and up to half the pay goes with it (your driving: the
--     cops' shots don't count). Leaving it is fine: the line leads back to it.
--
--   3 "Getaway driver" (kind "crew"): someone waits at a kerb; once they're
--     in, missionGetawayStars stars at once. Lose the cops, then stop at
--     the drop-off. No clock.
--   4 "Black and white" (kind "cop"): the line leads to a police car
--     standing still (any other one will do); take it: missionCopStars
--     stars. Lose them in that car.
--   5 "The big one" (kind "crew", bank): pick them up, stop at the bank,
--     wait missionBankTime s for them to come out and get in: missionBigStars[1]
--     stars, [2] half way to the hideout. The cops needn't be lost: get to
--     the hideout and slow down (missionHideoutSpeed; at 4-5 stars they
--     shove a stopped car about, so no full stop) and they're called off.
--   In 3 and 5 they follow you into another car; missionOutTime s on foot
--   fails it.
--   6 to 10: missions2.lua.
--
-- Busted or wasted fails any of them. The passenger is one of taxi.lua's peds,
-- the car one of main.lua's parked cars (entry.keep: not cleared away when
-- you leave too many others). jobs.lua calls init / update / lineText /
-- wantedText / mapTarget / respawning / stop.

local Q = {}
local K = require("scripts/ModtownMadness/jobkit")
local roads = require("scripts/ModtownMadness/roads")
local hudline = require("scripts/ModtownMadness/hudline")
local career = require("scripts/ModtownMadness/persist")
local taxi = require("scripts/ModtownMadness/taxi")
local more = require("scripts/ModtownMadness/missions2")

local LIST = {
  { kind = "ride", name = "Running late" },
  { kind = "car", name = "One careful owner" },
  { kind = "crew", name = "Getaway driver" },
  { kind = "cop", name = "Black and white" },
  { kind = "crew", name = "The big one", bank = true },
}
for _, d in ipairs(more.LIST) do LIST[#LIST + 1] = d end

local cfg, log, H, rnd, hud
local S = nil
local flat, money = K.flat, K.money

local function on() return cfg and cfg.carJobs and cfg.missions and true or false end
local function v(x, y, z) return Vector3(x, y, z) end
local function done() return math.floor(career.data().missions or 0) end
local function model() return string.lower(tostring(H.carModel())) end
local function price(n, again) return math.floor(((cfg.missionPay or {})[n] or 1500) * (again and cfg.missionReplayPay or 1)) end
local function pay(m) return price(m.n, m.again) end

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
    if m.aboard and not H.onFoot() and H.carSpeed() < (why == "done" and 7 or 3) then
      taxi.peds.putOut(m.entry, why == "done" and m.dest or nil, why)
    else taxi.peds.hide(m.entry) end
  end
  if m.car then m.car.keep = nil end
  more.stop(m, why)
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
  S.finale = m.n == #LIST and not m.again
  finish("done")
  hud(string.format("Mission %d done! %s", m.n, money(amount)), 4.0)
  S.hintIn, S.hintAgain = cfg.missionNextDelay or 8.0, false
end

local function atKerb(here, spot, r)
  return flat(here, spot.kerb) < r and math.abs(here.y - spot.kerb.y) < 4
end

-- at a stop: within missionStopRadius of its kerb, and from then on up to
-- missionStopSlack further ("stop here" at 18 m, stopped at 20.4: "20 m
-- ahead" and nothing happened, play-test 31)
local function atStop(here, spot)
  spot.near = atKerb(here, spot, (cfg.missionStopRadius or 20) + (spot.near and cfg.missionStopSlack or 0))
  return spot.near
end

-- stopped there; with the cops after you: "Lose the cops first", false
-- (said once a stop; line 2 says it as long as you're there: Q.wantedText)
local function stoppedClean(m, dt)
  if not m.cleanAt or S.t - m.cleanAt > 1 then m.refused = nil end
  m.cleanAt = S.t
  if not K.stoppedFor(m, dt, H.carSpeed(), cfg.missionStopSpeed or 0.8, cfg.missionStopTime or 0.6) then return false end
  if H.wanted() == 0 then return true end
  if not m.refused then
    m.refused = true
    S.stats.refused = S.stats.refused + 1
    hud(cfg.carJobRefuseText or "Lose the cops first", 3.0, nil, hudline.when("job-wanted", function() return H.wanted() > 0 end))
  end
  return false
end

local function roadTo(here, dest)
  local rd = roads.distance(here, dest.kerb, not H.onFoot() and roads.carHeading() or nil)
  return rd or flat(here, dest.kerb) * 1.4
end

-- one try at a kerb lo-hi m off, in a random direction (nil: none there)
local function kerbAt(here, lo, hi)
  local a, d = rnd() * 2 * math.pi, lo + rnd() * (hi - lo)
  local at = v(here.x + math.cos(a) * d, here.y, here.z + math.sin(a) * d)
  local s = H.kerbSpot(at, here, lo * 0.8)
  if not s or K.avoided(s.kerb) or flat(s.kerb, at) > (cfg.jobDestSnapMax or 200) then return nil end
  local got = flat(s.kerb, here)
  return got >= lo * 0.8 and got <= hi * 1.15 and s or nil
end

-- a building behind the pavement there (m from it), `h` m up; nil: none
-- within missionWallMax (a bridge, a park, the waterfront)
local function wall(spot, h)
  local w, k = spot.walk, spot.kerb
  local dx, dz = w.x - k.x, w.z - k.z
  local l = math.sqrt(dx * dx + dz * dz)
  if l < 0.1 then return nil end
  dx, dz = dx / l, dz / l
  -- (8 m at a time: long rays can break the collision code)
  for d = 0, (cfg.missionWallMax or 24) - 8, 8 do
    local a = v(w.x + dx * d, w.y + h, w.z + dz * d)
    local g = PHYS:Collide(a, v(a.x + dx * 8, a.y, a.z + dz * 8))
    if g then return d + flat(g.Point, a) end
  end
  return nil
end

-- the AI map's flags of the road there: 2 an alley, 4 a freeway
local function roadFlags(p)
  local good, fl = pcall(function() return AIMAP:Path(roads.locate(p).e.id).Flags end)
  return good and fl or 0
end

-- a stop: a kerb in a street (no freeway or alley) with a building behind it (tall: one of missionTallWall m
-- too), no more than missionRoadMax x `hi` m by road (one across the water
-- from you was 2 km round for 500 m straight); else the best of what came
-- up. near: the road distance doesn't matter. step: called after each try
-- and each road distance, to spread them over frames
local function drivable(here, lo, hi, tall, near, step)
  local best, bestScore, roadsTried = nil, nil, 0
  for _ = 1, near and 12 or cfg.missionStopTries or 40 do
    local s = kerbAt(here, lo, hi)
    if step then step() end
    if s then
      s.flags = roadFlags(s.kerb)
      s.wall = s.flags & 6 == 0 and wall(s, 3.5) or nil
      s.tall = s.wall and wall(s, cfg.missionTallWall or 14) or nil
      -- (0: right; the building first, then the way there)
      local score = (s.wall and 0 or 4) + (tall and not s.tall and 1 or 0)
      if not near and (not bestScore or score <= bestScore) and roadsTried < 4 then
        roadsTried = roadsTried + 1
        s.road = roadTo(here, s)
        score = score + math.max(0, s.road / (hi * (cfg.missionRoadMax or 1.5)) - 1) * 2
        if step then step() end
      elseif not near then score = score + 2 end
      if not bestScore or score < bestScore then best, bestScore = s, score end
      if score == 0 then break end
    end
  end
  -- (nowhere like that: any kerb)
  return best or K.destination(H, rnd, here, lo, hi, 10, cfg.jobDestSnapMax or 200)
end

-- the next stop, worked out while they walk to the car (or you to it): m.next
-- (false: none) once planned(m)
-- the nearest of missionBanks, missionBankMin-Far m off; nil: none
local function bankSpot(from)
  local best, bestD
  for _, p in ipairs((cfg.missionBanks or {})[H.city()] or {}) do
    local d = flat(from, v(p[1], 0, p[2]))
    if d >= (cfg.missionBankMin or 350) and d <= (cfg.missionBankFar or 1500) and (not bestD or d < bestD) then best, bestD = p, d end
  end
  if not best then return nil end
  local p = v(best[1], best[3], best[2])
  local s = H.kerbSpot(p, p, 0)
  return s and flat(s.kerb, p) < 25 and s or nil
end
local function plan(m, from, lo, hi, tall)
  m.next = nil
  m.planning = coroutine.create(function() return tall and bankSpot(from) or drivable(from, lo, hi, tall, false, coroutine.yield) end)
end
local function planned(m)
  if not m.planning then return true end
  local good, spot = coroutine.resume(m.planning)
  if good and coroutine.status(m.planning) ~= "dead" then return false end
  if not good then log("mission %d: planning: %s", m.n, tostring(spot)) end
  m.planning, m.next = nil, good and spot or false
  return true
end
-- where someone who gets in wants to go
local function planRide(m, from)
  if m.kind == "ride" then plan(m, from, cfg.missionRideMin or 700, cfg.missionRideMax or 1300)
  elseif m.kind == "film" then plan(m, from, cfg.missionFilmMin or 500, cfg.missionFilmMax or 1000)
  elseif m.bank and not m.robbed then plan(m, from, cfg.missionBankMin or 350, cfg.missionBankMax or 700, true)
  elseif m.bank then plan(m, from, cfg.missionHideoutMin or 1000, cfg.missionHideoutMax or 1700)
  else plan(m, from, cfg.missionGetawayMin or 800, cfg.missionGetawayMax or 1400) end
end

-------------------------------------------------------------------------------
-- 1: the ride
-------------------------------------------------------------------------------
local ride = {}

-- someone at a kerb near you (rides and crews)
local function waiting(m, here)
  m.spot = drivable(here, cfg.missionMeetMin or 150, cfg.missionMeetMax or 350, false, true)
  if not m.spot then return false end
  m.entry = taxi.peds.take()
  if not m.entry then return false end
  taxi.peds.stand(m.entry, m.spot.walk, m.spot.kerb)
  setPhase(m, "meet")
  log("mission %d: '%s' waits at %.1f, %.1f, %.1f (%.0f m from you)", m.n, m.entry.name, m.spot.walk.x, m.spot.walk.y, m.spot.walk.z,
      flat(m.spot.walk, here))
  return true
end

-- phases "meet" and "boarding" at m.spot: true once they're in the car
local function pickUp(m, dt, here)
  local peds = taxi.peds
  if m.phase == "meet" then
    -- (they wave: nobody else at the kerb does)
    if flat(here, m.spot.walk) < (cfg.missionWaveDist or 70) and (not m.facedAt or S.t - m.facedAt > (cfg.missionWaveEvery or 2.0)) then
      m.facedAt = S.t
      peds.stand(m.entry, peds.pos(m.entry), here)
      if cfg.missionWave ~= false then peds.wave(m.entry) end
    end
    peds.update(m.entry)
    if H.onFoot() or not atKerb(here, m.spot, cfg.missionPickRadius or 14) then m.still = 0 return false end
    if stoppedClean(m, dt) then m.stopPos = here; planRide(m, here); setPhase(m, "boarding") end
    return false
  end
  if H.onFoot() or flat(here, m.stopPos) > 3 then
    hud("Wait for them to get in", 2.0)
    peds.stand(m.entry, peds.pos(m.entry), here)
    setPhase(m, "meet")
    return false
  end
  local ready = planned(m)
  if not ((peds.walkToCar(m.entry) and ready) or S.t - m.phaseAt > (cfg.missionBoardTime or 10)) then return false end
  peds.aboard(m.entry)
  m.aboard = true
  return true
end

-- out of the car with them aboard for missionOutTime s: true (failed)
local function leftThem(m, dt)
  if not H.onFoot() then m.outFor = nil return false end
  m.outFor = (m.outFor or 0) + dt
  if m.outFor <= (cfg.missionOutTime or 20) then return false end
  fail("left the car", "Mission failed: you left them behind")
  return true
end

function ride.start(m, here) return waiting(m, here) end

function ride.update(m, dt, here)
  if m.phase == "meet" or m.phase == "boarding" then
    if not pickUp(m, dt, here) then return end
    m.dest = m.next
    if not m.dest then return fail("no drop-off", "Mission: never mind") end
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
    if leftThem(m, dt) or H.onFoot() then return end
    if not atStop(here, m.dest) then m.still = 0 return end
    if stoppedClean(m, dt) then
      complete(pay(m), string.format(", %.0f s left of %.0f", m.left, m.time))
    end
  end
end

-- "Time 2:05: left - drop-off" ("2:05 left" read as time left); short: "2:05: "
local function clock(s) s = math.max(0, math.ceil(s)); return string.format("%d:%02d", s // 60, s % 60) end

local function meetLine(m, here, place, who)
  if m.phase == "boarding" then return "They're getting in..." end
  if atKerb(here, m.spot, cfg.missionPickRadius or 14) then
    return H.onFoot() and "Come back in a car" or who:sub(1, 1):upper() .. who:sub(2) .. ": stop here"
  end
  return place(m.spot.kerb, H.onFoot() and "Get a car: " or "", who)
end

function ride.line(m, here, place)
  if m.phase ~= "ride" then return meetLine(m, here, place, "passenger") end
  local t = clock(m.left) .. ": "
  if H.onFoot() then return t .. "Get back in the car!" end
  if atStop(here, m.dest) then return t .. "Drop-off: stop here" end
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
    local s = drivable(here, cfg.missionCarMin or 250, cfg.missionCarMax or 600, false, true)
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
  plan(m, m.at, cfg.missionDropMin or 700, cfg.missionDropMax or 1300)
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
    if not planned(m) or not inIt then return end
    m.dest = m.next
    if not m.dest then return fail("no lock-up", "Mission: never mind") end
    m.car = nil
    m.dmg0, m.cond, m.warned = K.carDamage(), 1, 1
    m.dmgWas, m.shot, m.shotSeen = m.dmg0, 0, H.shotDamage()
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
    m.still, m.shotSeen = 0, H.shotDamage()
    return
  end
  if m.car then m.car.keep = nil; m.car = nil end
  m.at = v(here.x, here.y, here.z)
  -- (less the cops' shots; mended, by a change of cars or a repair, those are gone too)
  local dmg, shots = K.carDamage(), H.shotDamage()
  m.shot = dmg < m.dmgWas - 0.001 and 0 or m.shot + shots - m.shotSeen
  m.dmgWas, m.shotSeen = dmg, shots
  m.cond = math.max(0, 1 - math.max(0, dmg - m.dmg0 - m.shot) / (cfg.missionCarDamage or 0.3))
  if m.cond <= 0 then return fail("smashed up", "Mission failed: you smashed it up") end
  if m.warned - m.cond >= 0.15 then
    m.warned = m.cond
    S.lineDirty = true
    hud(string.format("Careful! Car %d%%", math.floor(m.cond * 100 + 0.5)), 2.0, "info", "mission-car")
  end
  if not atStop(here, m.dest) then m.still = 0 return end
  if stoppedClean(m, dt) then
    local name, walk = m.model, m.dest.walk
    complete(math.floor(pay(m) * (0.5 + 0.5 * m.cond) + 0.5), string.format(", car %.0f %%", m.cond * 100))
    H.deliverCar(name, walk)
  end
end

function car.line(m, here, place)
  if m.phase == "find" or not m.inIt then
    if flat(here, m.at) < 12 then return string.format(H.onFoot() and "%s: go to its door, E" or "%s: get out and take it", m.label) end
    return place(m.at, "", "the " .. m.label)
  end
  local c = string.format("%d%%: ", math.floor(m.cond * 100 + 0.5))
  if atStop(here, m.dest) then return c .. "Lock-up: stop here" end
  return place(m.dest.kerb, "Car " .. c, "lock-up", nil, c)
end

function car.target(m) return (m.phase == "find" or not m.inIt) and m.at or m.dest.kerb end

-------------------------------------------------------------------------------
-- 3 and 5: the getaway; the bank first
-------------------------------------------------------------------------------
local crew = {}

function crew.start(m, here)
  m.bank = LIST[m.n].bank
  m.who = m.bank and "partner" or "robber"
  return waiting(m, here)
end

local function go(m, here)
  m.dest = m.next
  if not m.dest then return fail("no drop-off", "Mission: never mind") end
  m.road, m.far = roadTo(here, m.dest), flat(here, m.dest.kerb)
  setPhase(m, "run")
  local stars = m.bank and (cfg.missionBigStars or { 4, 5 })[1] or cfg.missionGetawayStars or 3
  log("mission %d: go, %d stars; drop-off at %.1f, %.1f, %.1f, %.0f m by road", m.n, stars, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z, m.road)
  H.headStart(cfg.missionHeadStart or 5)
  H.setWanted(stars, "mission", m.bank and "Go, go, go! To the hideout!" or "Go! Lose the cops!")
end

function crew.update(m, dt, here)
  local peds = taxi.peds
  if m.phase == "meet" or m.phase == "boarding" then
    if not pickUp(m, dt, here) then return end
    if not m.bank or m.robbed then return go(m, here) end
    m.job = m.next
    if not m.job then return fail("no bank", "Mission: never mind") end
    setPhase(m, "bank")
    log("mission %d: aboard; the bank at %.1f, %.1f, %.1f (%.0f m, %.0f by road)", m.n, m.job.kerb.x, m.job.kerb.y, m.job.kerb.z, flat(here, m.job.kerb),
        roadTo(here, m.job))
    hud("To the bank. Nice and easy", 4.0)
  elseif m.phase == "bank" then
    if leftThem(m, dt) or H.onFoot() then return end
    if not atStop(here, m.job) then m.still = 0 return end
    if not stoppedClean(m, dt) then return end
    -- out, over the pavement, and in at the door
    m.aboard = false
    m.spot = m.job
    peds.getOut(m.entry, m.job.walk)
    setPhase(m, "inside")
    hud("Wait here. Keep it running", 4.0)
  elseif m.phase == "inside" then
    local t = S.t - m.phaseAt
    if not m.inside then
      if not (peds.walk(m.entry, m.job.walk) or t > 6) then return end
      m.inside = true
      peds.aboard(m.entry)  -- (hidden, kept)
    end
    if t < (cfg.missionBankTime or 10) then return end
    m.robbed, m.inside = true, nil
    peds.stand(m.entry, m.job.walk, here)
    setPhase(m, "meet")
    hud("Here they come!", 2.0)
  elseif m.phase == "run" then
    if leftThem(m, dt) or H.onFoot() then return end
    if m.bank then
      local up = (cfg.missionBigStars or { 4, 5 })[2] or 5
      if not m.raised and flat(here, m.dest.kerb) < m.far * 0.5 then
        m.raised = true
        H.setWanted(up, "mission", "Every cop in town!")
      end
      if atStop(here, m.dest) and H.carSpeed() < (cfg.missionHideoutSpeed or 6) then
        m.starsAtEnd = H.wanted()
        complete(pay(m), string.format(", %d stars at the hideout", m.starsAtEnd))
        if m.starsAtEnd > 0 then H.callOff("The hideout: they've lost you") end
      end
      return
    end
    if H.wanted() == 0 and not m.lostAt then
      m.lostAt = S.t
      S.lineDirty = true
      log("mission %d: the cops are lost after %.0f s", m.n, S.t - m.phaseAt)
    end
    if not atStop(here, m.dest) then m.still = 0 return end
    if stoppedClean(m, dt) then complete(pay(m), string.format(", %.0f s", S.t - m.phaseAt)) end
  end
end

function crew.line(m, here, place)
  if m.phase == "inside" then return "Wait for them..." end
  if m.phase == "meet" or m.phase == "boarding" then return meetLine(m, here, place, m.who) end
  if H.onFoot() then return "Get back in a car!" end
  local spot, name = m.dest, m.bank and "hideout" or "drop-off"
  if m.phase == "bank" then spot, name = m.job, "bank" end
  if atStop(here, spot) then return name:sub(1, 1):upper() .. name:sub(2) .. ": stop here" end
  return place(spot.kerb, "", name)
end

function crew.hot(m, here, place, room)
  if m.phase == "inside" then return "wait here" end
  if m.phase == "run" and H.onFoot() then return "get a car!" end
  if m.phase == "run" and m.bank and atStop(here, m.dest) then return "hideout: slow down" end
  if m.phase == "run" then return place(m.dest.kerb, "", m.bank and "hideout" or "drop-off", room) end
  return place(crew.target(m), "", m.phase == "bank" and "bank" or m.who, room)
end

function crew.target(m)
  if m.phase == "run" then return m.dest.kerb end
  return m.phase == "bank" and m.job.kerb or m.spot.kerb
end

-------------------------------------------------------------------------------
-- 4: the police car
-------------------------------------------------------------------------------
local cop = {}

-- the nearest police car standing by a road, past `lo` m
local function standingCop(here, lo)
  local best, bestD
  for _, c in ipairs(H.copCars()) do
    local d = flat(c.pos, here)
    if d > lo and d < (cfg.missionCopMax or 1500) and (not bestD or d < bestD) then
      local s = H.kerbSpot(c.pos, c.pos, 0)
      if s and flat(s.kerb, c.pos) < (cfg.missionCopRoad or 25) and math.abs(s.kerb.y - c.pos.y) < 4 then best, bestD = c, d end
    end
  end
  return best
end

function cop.start(m, here)
  local c = standingCop(here, 0)
  if not c then return false end
  m.i, m.at, m.taken = c.i, c.pos, H.copsTaken()
  setPhase(m, "find")
  log("mission %d: police car #%d '%s' stands at %.1f, %.1f, %.1f (%.0f m from you)", m.n, c.i, c.model, m.at.x, m.at.y, m.at.z, flat(m.at, here))
  return true
end

function cop.update(m, dt, here)
  if m.phase == "find" then
    if H.copsTaken() ~= m.taken and not H.onFoot() then
      m.switch = H.switches()
      setPhase(m, "lose")
      log("mission %d: in a police car ('%s')", m.n, model())
      H.headStart(cfg.missionHeadStart or 5)
      H.setWanted(cfg.missionCopStars or 4, "mission", "They want it back! Lose them")
      return
    end
    -- the one meant drove off or was wrecked: the nearest other
    m.lookIn = (m.lookIn or 1) - dt
    if m.lookIn > 0 then return end
    m.lookIn = 1
    for _, c in ipairs(H.copCars()) do if c.i == m.i and flat(c.pos, m.at) < 10 then m.at = c.pos return end end
    local c = standingCop(here, 0)
    if c then
      log("mission %d: police car #%s is gone; #%d instead (%.0f m)", m.n, tostring(m.i), c.i, flat(c.pos, here))
      m.i, m.at = c.i, c.pos
      S.lineDirty = true
    else m.i = nil end
    return
  end
  if H.switches() ~= m.switch then return fail("changed cars", "Mission failed: you left the police car") end
  if H.onFoot() then
    m.outFor = (m.outFor or 0) + dt
    if m.outFor > (cfg.missionOutTime or 20) then fail("left the car", "Mission failed: you left the police car") end
    return
  end
  m.outFor = nil
  if H.wanted() == 0 then complete(pay(m), string.format(", lost them after %.0f s", S.t - m.phaseAt)) end
end

function cop.line(m, here, place)
  if m.phase == "lose" then return "Get back in the police car!" end
  if not m.i then return "Find a police car" end
  if flat(here, m.at) < 12 then return H.onFoot() and "Police car: go to its door, E" or "Police car: get out and take it" end
  return place(m.at, "", "police car")
end

function cop.hot(m, here, place, room)
  if m.phase == "lose" then return H.onFoot() and "get back in!" or "lose them" end
  return m.i and place(m.at, "", "police car", room) or nil
end

function cop.target(m) return m.phase == "find" and m.i and m.at or nil end

local KIND = { ride = ride, car = car, crew = crew, cop = cop }
for k, kind in pairs(more.KIND) do KIND[k] = kind end

-------------------------------------------------------------------------------
-- the key
-------------------------------------------------------------------------------
local function start(n, here)
  local d = LIST[n]
  local m = { n = n, kind = d.kind, name = d.name, startedAt = S.t, again = n <= done() }
  S.m = m
  local ok, made = pcall(KIND[d.kind].start, m, here)
  if not ok then log("mission %d: start error: %s", n, tostring(made)); S.err = tostring(made) end
  if not (ok and made) then
    if m.entry then taxi.peds.hide(m.entry) end
    more.stop(m, "no start")
    S.m = nil
    H.hud("No mission here: try another street", 3.0, nil, nil, true)
    return false
  end
  S.stats.started = S.stats.started + 1
  S.hintIn = nil
  -- (given up at once: its name doesn't come back up after "Mission given up")
  H.hud(string.format("Mission %d: %s", n, d.name), 4.0, nil, hudline.when("mission-start", function() return S ~= nil and S.m == m end), true)
  return true
end

-- (answers to the key: up at once, whatever line 1 shows)
local function answer(text, secs, kind, key) H.hud(text, secs, kind, key, true) end

-- why a mission can't start now (said): true
local function refused(busy)
  if busy then answer("Finish your job first", 3.0) return true end
  if H.wanted() == 0 then return false end
  answer(cfg.carJobRefuseText or "Lose the cops first", 3.0, nil, hudline.when("job-wanted", function() return H.wanted() > 0 end))
  return true
end

local function begin(n, here)
  S.giveUpAt = nil
  if start(n, here) and Q.onStart then Q.onStart() end
end

-- all done: the one to play again (n past the last: none)
local function pick(n)
  local k, d = cfg.missionKeyName or "M", LIST[n]
  local t = cfg.missionPickTime or 3.0
  S.pick = { n = n, left = t }
  S.hintIn = nil
  -- (one you've gone past, or that has started, doesn't come back up)
  local key = hudline.when("mission-pick", function() return S ~= nil and S.pick ~= nil end)
  if d then answer(string.format("%d %s, %s (%s: next)", n, d.name, money(price(n, true)), k), t + 0.5, nil, key)
  else answer(string.format("No mission (%s: the first)", k), t, nil, key) end
end

local function updatePick(dt, here, busy)
  local p = S.pick
  p.left = p.left - dt
  if p.left > 0 then return end
  S.pick = nil
  if LIST[p.n] and not refused(busy) then begin(p.n, here) end
end

local function keyPressed(here, busy)
  local hud = answer
  if S.m then
    if S.giveUpAt and S.t - S.giveUpAt < 4 then
      S.giveUpAt = nil
      log("mission %d given up", S.m.n)
      finish("given up")
      -- (nor this one over a mission started at once)
      hud("Mission given up", 3.0, nil, hudline.when("mission-over", function() return S ~= nil and S.m == nil end))
    else
      S.giveUpAt = S.t
      -- (given up: it doesn't come back up after "Mission given up")
      local m = S.m
      hud((cfg.missionKeyName or "M") .. " again: give up the mission", 3.0, nil,
          hudline.when("mission-giveup", function() return S ~= nil and S.m == m and S.giveUpAt ~= nil end))
    end
    return
  end
  local n = done() + 1
  if refused(busy) then S.pick = nil return end
  -- (contacts.lua: what the job is first, the next M takes it)
  if LIST[n] and Q.onAsk and Q.onAsk(n) then S.hintIn = nil return end
  if LIST[n] then return begin(n, here) end
  -- (a failed or given up one first)
  if S.pick then pick(LIST[S.pick.n] and S.pick.n + 1 or 1)
  else pick(S.last and S.last.why ~= "done" and S.last.n or 1) end
end

-------------------------------------------------------------------------------
-- module interface (jobs.lua)
-------------------------------------------------------------------------------
function Q.init(config, logger, hooks, rndFn, hudFn)
  cfg, log, H, rnd, hud = config, logger, hooks, rndFn, hudFn
  S = { t = 0, m = nil, hintIn = cfg.missionHintDelay or 12.0, lineDirty = false,
        stats = { started = 0, done = 0, failed = 0, refused = 0, mapDraws = 0 } }
  more.init(cfg, log, H, rnd, hud, {
    setPhase = setPhase, fail = fail, complete = complete, pay = pay, atStop = atStop, stoppedClean = stoppedClean, roadTo = roadTo,
    plan = plan, planned = planned, clock = clock, now = function() return S.t end,
    waiting = waiting, pickUp = pickUp, leftThem = leftThem, meetLine = meetLine,
    current = function() return S and S.m end, running = function(m) return S ~= nil and S.m == m end, dirty = function() S.lineDirty = true end,
  })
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
  if S.pick then updatePick(dt, here, busy) end
  if S.m then
    local ok, err = pcall(KIND[S.m.kind].update, S.m, dt, here)
    if not ok then
      log("mission: error: %s", tostring(err)); S.err = tostring(err)
      if S.m then fail("error", "Mission: never mind") end
    end
  elseif S.hintIn then
    S.hintIn = S.hintIn - dt
    if S.hintIn <= 0 and not busy and not Q.quiet and H.wanted() == 0 and not (Q.onHold and Q.onHold()) then  -- (quiet: police work, police.lua; onHold: contacts.lua)
      S.hintIn = nil
      local n = done() + 1
      local k = cfg.missionKeyName or "M"
      -- (waiting its turn when the stars come: dropped, the pay-off hint is next)
      local key = hudline.when("mission-hint", function() return S ~= nil and not S.m and H.wanted() == 0 end)
      if S.hintAgain then hud(k .. ": try the mission again", 4.0, "hint", key)
      elseif S.finale then S.finale = nil; hud("The end! " .. k .. ": replay any mission", 6.0)
      elseif LIST[n] then
        hud(string.format("%s: mission %d, %s", k, n, LIST[n].name), 4.0, "hint", key)
        if Q.onHint then Q.onHint(n) end
      else hud(k .. ": play a mission again", 4.0, "hint", key) end
    end
  end
end

function Q.active() return S ~= nil and S.m ~= nil end
function Q.picking() return S ~= nil and S.pick ~= nil end  -- (about to start)

function Q.lineText(here, place)
  local m = S and S.m
  local t = m and KIND[m.kind].line(m, here, place) or nil
  return t and (t:gsub("^%l", string.upper))
end

-- after the stars on line 2 while you're wanted
function Q.wantedText(here, place, room)
  local m = S and S.m
  if not m then return nil end
  if m.cleanAt and S.t - m.cleanAt < 0.3 and not H.onFoot() then
    return room < 25 and (cfg.carJobRefuseText or "Lose the cops first") or "Here: lose the cops first"
  end
  if KIND[m.kind].hot then return KIND[m.kind].hot(m, here, place, room) end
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
  if S then S.pick = nil end
  if S and S.m then fail(kind, kind == "busted" and "Mission failed: busted" or "Mission failed: wasted") end
end

function Q.stop()
  if S and S.m and S.m.entry then taxi.peds.hide(S.m.entry) end
  if S and S.m then more.stop(S.m, "level end") end
  S = nil
end

-- tests
function Q.state() return S and { m = S.m, stats = S.stats, last = S.last, paid = S.paid, err = S.err, done = done(), pick = S.pick } end
Q.LIST = LIST
Q.roadFlags = roadFlags
function Q.bankSpot(from) return bankSpot(from) end
function Q.stopSpot(here, lo, hi, tall, step) return drivable(here, lo, hi, tall, false, step) end
function Q.kerbSpot(p) return H.kerbSpot(p, p, 0) end
-- tests: you're in a `name` now, 8 m up the road, your car left parked
function Q.spareCar(name)
  local m = Player.Car:GetICS():GetMatrix()
  local f, p = m:GetRow(2), m:GetRow(3)
  H.switchCar(name, 0, Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x - f.x * 8, p.y + 0.3, p.z - f.z * 8))
end

return Q
