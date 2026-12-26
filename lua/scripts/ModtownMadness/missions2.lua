-- Modtown Madness 2: missions 6 to 10 of the chain (missions.lua runs them).
--
--   6 "Loose ends" (kind "loose"): someone ran off with your money. Their car
--     (quarry.lua: marked) is near; within missionLooseFlee m it runs. Stop
--     it (shots, rams, boxed in), then stop beside it or walk up to it: you
--     have the bag, missionLooseStars stars, and a drop-off to reach with no
--     cops after you. It gets away: failed.
--   7 "Dead drops" (kind "drops"): three orange cases (pickups.lua, P.show)
--     lie at places of missionspots.lua, on foot only; all three before the
--     time runs out (the ways along the roads at missionDropsSpeed, the last
--     bits there and back at missionDropsRun, missionDropsStop s a stop,
--     missionDropsGrace s). The clock starts in a car. Any order will do.
--   8 "Make some noise" (kind "noise"): wreck missionNoiseCars police cars,
--     shot or rammed (one that wrecks itself doesn't count), then lose the
--     cops. None near at the start: missionNoiseStars stars. The game never
--     repairs a wrecked police car, so when few are left the wrecks out of
--     your sight are put back at their posts.
--   9 "Stunt driver" (kind "film"): a director waits at a kerb; with them
--     aboard missionFilmGoal points in missionFilmTime s: near misses and
--     jumps (stunts.lua tells of them). Then to the studio, no cops after
--     you. Crashes only make them complain; out of the car as in 1, 3, 5.
--   10 "The last job" (kind "vault"): a courier's car (quarry.lua) runs as
--     in 6. Stopped, its case lies on the ground beside it: taken on foot
--     only. missionVaultStars[1] stars then, [2] half way to the hideout;
--     there, on foot or slowly in any car, the cops are called off.
--
-- For missions.lua: LIST (added to its own), init, stop(m, why) (however a
-- mission ends; also when it couldn't start), and KIND[kind] with
--   start(m, here) -> true, or false: "No mission here"
--   update(m, dt, here)
--   line(m, here, place)       line 2; hot(m, here, place, room): after the stars
--   target(m)                  for the map (nil: none)
--   stop(m, why)               puts back all it took (called twice at worst)
-- X is what it gets from missions.lua: setPhase, fail(why, text),
-- complete(amount, note), pay(m), atKerb, stoppedClean, roadTo, plan /
-- planned (a stop picked over some frames: m.next), clock(s), now(),
-- running(m), dirty() (line 2 anew); someone waiting at a kerb: waiting,
-- pickUp, leftThem, meetLine.

local M = { LIST = {
  { kind = "loose", name = "Loose ends" },
  { kind = "drops", name = "Dead drops" },
  { kind = "noise", name = "Make some noise" },
  { kind = "film", name = "Stunt driver" },
  { kind = "vault", name = "The last job" },
} }

local K = require("scripts/ModtownMadness/jobkit")
local hudline = require("scripts/ModtownMadness/hudline")
local roads = require("scripts/ModtownMadness/roads")
local quarry = require("scripts/ModtownMadness/quarry")
local pickups = require("scripts/ModtownMadness/pickups")
local police = require("scripts/ModtownMadness/police")
local gun = require("scripts/ModtownMadness/gun")
local copunstick = require("scripts/ModtownMadness/copunstick")
local spots = require("scripts/ModtownMadness/missionspots")
local world = require("scripts/ModtownMadness/world")

local cfg, log, H, rnd, hud, X
local flat = K.flat

local function v(x, y, z) return Vector3(x, y, z) end

-- the longest of these that fits line 2 (or `room`)
local function first(list, room)
  local max = room or hudline.lineMax(cfg.jobLineMax or 40)
  for _, t in ipairs(list) do if #t <= max then return t end end
  return list[#list]:sub(1, max)
end

-- "Thief 85 m ahead left"; pre: "1:20: "
local function straight(pre, name, here, p, room)
  local d = string.format("%d m", math.floor(flat(here, p) / 5 + 0.5) * 5)
  local w = H.direction(p)
  return first({ string.format("%s%s %s%s", pre, name, d, w and " " .. w or ""), string.format("%s%s %s", pre, name, d), pre .. d }, room)
end

-- what to do, once: after the mission's name has had its time on line 1
local function brief(m, text)
  if m.told or X.now() - m.startedAt < 2.5 then return end
  m.told = true
  hud(text, 4.0, nil, hudline.when("mission-brief", function() return X.running(m) end))
end

-------------------------------------------------------------------------------
-- a car that runs from you (6 and 10); m.who: "thief"
-------------------------------------------------------------------------------
local function findRunner(m)
  local c = quarry.pick({ near = m.from, far = m.to })
  if not c then return false end
  m.mine, m.label = true, c.label
  log("mission %d: the %s is in a '%s', %.0f m from you", m.n, m.who, c.model, quarry.dist())
  return true
end

local function runnerStart(m, who, near, far)
  -- (a police call has the one car there is: it'd let ours go later)
  police.withdraw("mission")
  m.who, m.from, m.to = who, near, far
  if not findRunner(m) then return false end
  X.setPhase(m, "find")
  return true
end

-- (a moving target near you: the line often)
local function lineOften(m)
  if m.phase ~= "run" and X.now() - (m.lineAt or 0) > 0.2 then m.lineAt = X.now(); X.dirty() end
end

-- phases "find" and "chase": true once it has stopped
local function runDown(m)
  local st = quarry.state()
  if m.phase == "find" then
    if st == "gone" or st == "none" then
      -- (you drove off the other way; else the game took the car: another one)
      if quarry.why() == "far" then return X.fail("got away", "Mission failed: they got away") end
      m.tries = (m.tries or 0) + 1
      if m.tries > 5 or not findRunner(m) then return X.fail("no " .. m.who, "Mission: never mind") end
      X.dirty()
      return
    end
    if not quarry.fleeing() and st ~= "stopped" and quarry.dist() < (cfg.missionLooseFlee or 60) then quarry.flee("you") end
    if quarry.fleeing() or quarry.state() == "stopped" then
      X.setPhase(m, "chase")
      hud("They're running! Stop them", 3.0)
    end
    return
  end
  if st == "gone" or st == "none" then
    log("mission %d: the %s is gone (%s)", m.n, m.who, tostring(quarry.why()))
    return X.fail("got away", "Mission failed: they got away")
  end
  if st ~= "stopped" then return end
  m.stoppedBy, m.chased = quarry.why(), X.now() - m.phaseAt
  m.at = quarry.pos()
  log("mission %d: the %s stopped (%s) after %.0f s", m.n, m.who, m.stoppedBy, m.chased)
  return true
end

-- line 2 meanwhile
local function runnerLine(m, here, place, room)
  local p = quarry.pos()
  if not p or quarry.state() == "gone" then return "Where did they go?" end
  if quarry.dist() < (cfg.missionLooseLine or 120) then
    return straight("", m.phase == "chase" and "Stop them:" or m.who:sub(1, 1):upper() .. m.who:sub(2) .. ":", here, p, room)
  end
  return place(quarry.navTarget(), "", m.who, room)
end

-------------------------------------------------------------------------------
-- 6: loose ends
-------------------------------------------------------------------------------
local loose = {}

function loose.start(m) return runnerStart(m, "thief", cfg.missionLooseNear or 130, cfg.missionLooseFar or 450) end

function loose.update(m, dt, here)
  lineOften(m)
  if m.phase == "find" or m.phase == "chase" then
    if m.phase == "find" then brief(m, first({ "A thief has your money: get it back", "Get your money back" })) end
    if not runDown(m) then return end
    X.plan(m, m.at, cfg.missionLooseDropMin or 700, cfg.missionLooseDropMax or 1300)
    X.setPhase(m, "bag")
    hud("Got them! Now take the bag", 3.0)
  elseif m.phase == "bag" then
    local ready = X.planned(m)
    m.at = quarry.pos() or m.at
    local d, foot = flat(here, m.at), H.onFoot()
    if math.abs(here.y - m.at.y) > 4 or d > (foot and (cfg.missionBagFoot or 6.5) or (cfg.missionBagCar or 9)) then m.still = 0 return end
    if not foot and not K.stoppedFor(m, dt, H.carSpeed(), 1.5, 0.4) then return end
    if not ready then return end
    m.dest = m.next
    if not m.dest then return X.fail("no drop-off", "Mission: never mind") end
    m.mine = nil
    quarry.release()  -- (a parked car from now on)
    X.setPhase(m, "run")
    m.road = X.roadTo(here, m.dest)
    log("mission %d: the bag taken %s; drop-off at %.1f, %.1f, %.1f, %.0f m by road", m.n, foot and "on foot" or "from the car",
        m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z, m.road)
    H.headStart(cfg.missionHeadStart or 5)
    local stars = cfg.missionLooseStars or 2
    if H.wanted() >= stars then hud("You have the bag! Lose the cops", 4.0)
    else H.setWanted(stars, "mission", "You have the bag! Lose the cops") end
  elseif m.phase == "run" then
    if H.onFoot() or not X.atKerb(here, m.dest, cfg.missionStopRadius or 20) then m.still = 0 return end
    if X.stoppedClean(m, dt) then X.complete(X.pay(m), string.format(", %.0f s with the bag", X.now() - m.phaseAt)) end
  end
end

function loose.line(m, here, place, room)
  if m.phase == "run" then
    if H.onFoot() then return room and "get a car!" or "Get back in a car!" end
    if X.atKerb(here, m.dest, cfg.missionStopRadius or 20) and not room then return "Drop-off: stop here" end
    return place(m.dest.kerb, "", "drop-off", room)
  end
  if m.phase == "bag" then
    if flat(here, m.at) > (cfg.missionLooseLine or 120) then return place(m.at, "", "the bag", room) end
    if not H.onFoot() and flat(here, m.at) < (cfg.missionBagCar or 9) then return "Stop here: take the bag" end
    return straight("", "The bag:", here, m.at, room)
  end
  return runnerLine(m, here, place, room)
end
loose.hot = loose.line

function loose.target(m)
  if m.phase == "run" then return m.dest.kerb end
  return m.phase == "bag" and m.at or quarry.mapTarget()
end

function loose.stop(m)
  if m.mine then m.mine = nil; quarry.release() end
end

-------------------------------------------------------------------------------
-- 7: dead drops
-------------------------------------------------------------------------------
local drops = {}

-- three of the city's places, the ways from you to the first and from one to
-- the next not too short or long: one of the few shortest rounds, by chance
local function round(here)
  local lo, hi, all = cfg.missionDropsNear or 80, cfg.missionDropsLeg or 1100, cfg.missionDropsAll or 2400
  local near = {}
  for _, s in ipairs(spots[H.city()] or {}) do
    local d = flat(here, v(s.road[1], 0, s.road[3]))
    if d < all then near[#near + 1] = { s = s, d = d } end
  end
  table.sort(near, function(a, b) return a.d < b.d end)
  for k = #near, 10, -1 do near[k] = nil end
  local function leg(a, b) return math.sqrt((a.road[1] - b.road[1]) ^ 2 + (a.road[3] - b.road[3]) ^ 2) end
  local list = {}
  for _, a in ipairs(near) do
    if a.d >= lo and a.d <= hi then
      for _, b in ipairs(near) do
        local ab = b ~= a and leg(a.s, b.s)
        if ab and ab >= lo and ab <= hi then
          for _, c in ipairs(near) do
            local bc = c ~= a and c ~= b and leg(b.s, c.s)
            if bc and bc >= lo and bc <= hi and a.d + ab + bc <= all then list[#list + 1] = { a.s, b.s, c.s, sum = a.d + ab + bc } end
          end
        end
      end
    end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) return a.sum < b.sum end)
  return list[1 + math.floor(rnd() * math.min(12, #list))], #list
end

local function nextCase(m)
  m.case = nil
  for _, c in ipairs(m.cases) do if not c.got then m.case = c break end end
  m.dest = m.case and { kerb = m.case.road, walk = m.case.at, fwd = m.case.fwd } or nil
end

function drops.start(m, here)
  -- (by road it can be twice as far as straight: a few tries, the shortest kept)
  local r, n, by
  for _ = 1, cfg.missionDropsTries or 5 do
    local t, k = round(here)
    if not t then return false end
    local d, from = 0, here
    for _, s in ipairs(t) do
      local to = v(s.road[1], s.road[2], s.road[3])
      d, from = d + (roads.distance(from, to) or flat(from, to) * 1.4), to
    end
    if not by or d < by then r, n, by = t, k, d end
    if by <= (cfg.missionDropsRoad or 3000) then break end
  end
  m.cases, m.road, m.foot = {}, by, 0
  for k, s in ipairs(r) do
    local c = { n = k, name = s.name, walk = s.walk, at = v(s.at[1], s.at[2], s.at[3]), road = v(s.road[1], s.road[2], s.road[3]) }
    local on = roads.locate(c.road)
    local a, b = on.e.pts[on.k], on.e.pts[on.k + 1]
    local l = math.max(0.1, flat(a, b))
    c.fwd = v((b.x - a.x) / l, 0, (b.z - a.z) / l)
    m.foot = m.foot + s.walk * (k < #r and 2 or 1)
    m.cases[k] = c
  end
  m.time = m.road / (cfg.missionDropsSpeed or 11) + m.foot / (cfg.missionDropsRun or 5.5) + #r * (cfg.missionDropsStop or 9) + (cfg.missionDropsGrace or 45)
  m.left, m.got = m.time, 0
  for _, c in ipairs(m.cases) do
    m.shown = true
    pickups.show("case" .. c.n, c.at, function() c.got = true; m.took = c end)
    log("mission %d: case %d at %.1f, %.1f, %.1f (%s), %.0f m on foot", m.n, c.n, c.at.x, c.at.y, c.at.z, c.name, c.walk)
  end
  nextCase(m)
  X.setPhase(m, "cases")
  log("mission %d: %.0f m by road, %.0f m on foot, %.0f s (one of %d rounds)", m.n, m.road, m.foot, m.time, n)
  return true
end

function drops.update(m, dt)
  brief(m, first({ string.format("3 orange cases, %s. Go!", X.clock(m.time)), "3 orange cases" }))
  if not H.onFoot() then m.running = true end
  if m.took then
    local c = m.took
    m.took, m.running, m.got = nil, true, m.got + 1
    log("mission %d: case %d taken, %d of 3, %.0f s left", m.n, c.n, m.got, m.left)
    if m.got == #m.cases then return X.complete(X.pay(m), string.format(", %.0f s left of %.0f", m.left, m.time)) end
    nextCase(m)
    X.dirty()
    hud(string.format("Case %d of %d. Next one!", m.got, #m.cases), 3.0)
  end
  if not m.running then return end
  m.left = m.left - dt
  if m.left <= 0 then return X.fail("too slow", "Mission failed: too late") end
end

function drops.line(m, here, place, room)
  local c, t = m.case, X.clock(m.left) .. ": "
  local d = flat(here, c.at)
  if H.onFoot() then
    -- (the last bit; else back to the car)
    if d < c.walk + 40 then
      local s, up = straight(t, "Case", here, c.at, room), c.at.y - here.y
      -- (under Coit Tower's terrace "5 m ahead" is a bare wall: up the steps)
      if d < 25 and math.abs(up) > (cfg.missionDropsLevel or 2.5) then return first({ s .. (up > 0 and ", above" or ", below"), s }, room) end
      return s
    end
    return first({ t .. "Back to your car", "Back to your car" }, room)
  end
  -- (by its road, not just near: Coit Tower from below the hill is a minute's run)
  local out = cfg.missionDropsOut or 30
  if d < out * 0.7 or flat(here, c.road) < out then
    local s = straight("", "", here, c.at):gsub("^ ", "")
    return first({ t .. "Get out: case " .. s, t .. "Out: case " .. s, t .. "Get out: " .. s, t .. "out: " .. s, t .. s, t .. "get out" }, room)
  end
  -- (no number: "case 1 380 m" reads as 1380)
  return place(c.road, room and t or "Time " .. t, "case", room, t)
end
drops.hot = drops.line

function drops.target(m) return m.case and m.case.at end

function drops.stop(m)
  if not m.shown then return end
  m.shown = nil
  for _, c in ipairs(m.cases) do pickups.hide("case" .. c.n) end
end

-------------------------------------------------------------------------------
-- 8: make some noise
-------------------------------------------------------------------------------
local noise = {}

local function wrecked(cop)
  local d = cop.Car.CarDamage
  return cop.IsDamagedOut or d.DamageAmount >= d.MaxDamage
end

-- the police cars that aren't stolen: fn(i, cop, position)
local function eachCop(fn)
  local taken = H.stolen()
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and not taken[i] then fn(i, cop, cop.Car:GetICS():GetPosition()) end
  end
end

-- how many could still be wrecked, and the nearest (kept until another is
-- half as far); a wreck out of your sight put back at its post when few are
local function lookRound(m, here)
  local whole, best, bestD, cur, mend = 0, nil, nil, nil, nil
  local clear = cfg.missionNoiseClear or 150
  eachCop(function(i, cop, p)
    local d = flat(p, here)
    if not wrecked(cop) and cop.PoliceState ~= 12 then  -- (12: in the water)
      whole = whole + 1
      if m.cop and m.cop.i == i then cur = { i = i, d = d, p = p } end
      if not bestD or d < bestD then best, bestD = { i = i, d = d, p = p }, d end
    elseif not mend and d > clear and not copunstick.inView(p) then
      local post = cop.Car.CarSim.ResetPosition
      if flat(post, here) > clear and not copunstick.inView(post) then mend = { i = i, cop = cop } end
    end
  end)
  m.whole = whole
  if whole < (cfg.missionNoiseKeep or 8) and mend then
    local ok, err = pcall(function() mend.cop:Reset(); mend.cop.ChasePlayers = true end)
    m.mended = (m.mended or 0) + 1
    log("mission %d: %d whole police cars left: wreck #%d back at its post (%s)", m.n, whole, mend.i, ok and "reset" or tostring(err))
  end
  local c = cur and bestD > cur.d * 0.5 and cur or best
  if c then
    -- (the way there is worked out anew only when it has moved)
    local same = m.cop and m.cop.i == c.i
    c.nav = same and flat(m.cop.nav, c.p) < 30 and m.cop.nav or v(c.p.x, c.p.y, c.p.z)
  end
  m.cop = c
end

function noise.start(m, here)
  m.left, m.dmg, m.yours, m.counted = cfg.missionNoiseCars or 3, {}, {}, {}
  lookRound(m, here)
  if not m.cop and m.mended then lookRound(m, here) end  -- (all of them wrecks: the first one back)
  if not m.cop then return false end
  -- (wrecks from before the mission don't count)
  eachCop(function(i, cop)
    m.dmg[i] = cop.Car.CarDamage.DamageAmount
    m.counted[i] = wrecked(cop) or nil
  end)
  m.listening = true
  gun.onHit("noise", function(hit) if hit.kind == "cop" then m.yours[hit.index] = "shot" end end)
  X.setPhase(m, "wreck")
  log("mission %d: %d whole police cars, the nearest %.0f m off", m.n, m.whole, m.cop.d)
  if m.cop.d > (cfg.missionNoiseNear or 300) then m.call = true end
  return true
end

-- your car into a police car: a jolt since the last frame, one of them within
-- reach and you were driving at it (one that drives into you isn't your ram).
-- The game's own damage from it is next to nothing: some is added
local function rams(m, dt, here)
  local w = Player.Car:GetICS().Velocity
  local x, z, was = w.x, w.z, m.v
  m.v = { x = x, z = z }
  m.ramIn = (m.ramIn or 0) - dt
  if not was or H.onFoot() or m.ramIn > 0 or (x - was.x) ^ 2 + (z - was.z) ^ 2 < 1 then return end
  local best, bi, bestD, speed = nil, nil, cfg.missionNoiseReach or 7, nil
  eachCop(function(i, cop, p)
    local d = flat(p, here)
    if d >= bestD or d < 0.1 or wrecked(cop) then return end
    local s = (was.x * (p.x - here.x) + was.z * (p.z - here.z)) / d
    if s >= (cfg.missionNoiseRamMin or 5) then best, bi, bestD, speed = cop, i, d, s end
  end)
  if not best then return end
  local dmg = best.Car.CarDamage
  dmg:AddDamage(dmg.MaxDamage * speed / (cfg.missionNoiseRam or 60))
  m.yours[bi], m.rams, m.ramIn = "rammed", (m.rams or 0) + 1, 0.8
  log("mission %d: police car #%d rammed at %.1f m/s: %.0f %% damaged", m.n, bi, speed, 100 * dmg.DamageAmount / dmg.MaxDamage)
end

local function count(m, dt, here)
  rams(m, dt, here)
  m.checkIn = (m.checkIn or 0) - dt
  if m.checkIn > 0 then return end
  m.checkIn = 0.1
  eachCop(function(i, cop, p)
    local d = cop.Car.CarDamage.DamageAmount
    local was = m.dmg[i] or d
    m.dmg[i] = d
    if d < was * 0.5 then m.yours[i], m.counted[i] = nil, nil end  -- (repaired: a new car)
    if not m.counted[i] and wrecked(cop) then
      m.counted[i] = true
      if m.yours[i] and m.left > 0 then
        m.left = m.left - 1
        log("mission %d: police car #%d wrecked (%s), %d to go", m.n, i, m.yours[i], m.left)
        -- (at once: the shots' own messages would hold it up)
        if m.left > 0 then H.hud(string.format("Police car wrecked: %d to go", m.left), 3.0, nil, "mission-noise", true) end
        X.dirty()
      else log("mission %d: police car #%d wrecked, not by you", m.n, i) end
    end
  end)
end

function noise.update(m, dt, here)
  if m.phase == "wreck" then
    brief(m, first({ string.format("Wreck %d police cars: shoot or ram", m.left), "Wreck police cars" }))
    if m.call then
      m.call = nil
      H.setWanted(cfg.missionNoiseStars or 3, "mission", "That got their attention!")
    end
    count(m, dt, here)
    if m.left <= 0 then
      if H.wanted() < (cfg.missionNoiseEnd or 2) then H.setWanted(cfg.missionNoiseEnd or 2, "mission", "Shots fired!") end
      m.wreckedIn = X.now() - m.phaseAt
      noise.stop(m)
      X.setPhase(m, "lose")
      H.hud("That'll do! Now lose them", 4.0, nil, "mission-noise", true)
      return
    end
    m.lookIn = (m.lookIn or 2) - dt
    if m.lookIn <= 0 then m.lookIn = 2; lookRound(m, here) end
  elseif H.wanted() == 0 then
    X.complete(X.pay(m), string.format(", %.0f s of noise, lost them after %.0f s", m.wreckedIn, X.now() - m.phaseAt))
  end
end

function noise.line(m, here, place, room)
  if m.phase == "lose" then return "Lose the cops" end
  local pre = string.format("%d to go: ", m.left)
  local c = m.cop
  if not c then return first({ pre .. "find a police car", pre .. "find one" }, room) end
  if flat(here, c.p) < 80 then return room and string.format("wreck %d more", m.left) or first({ pre .. "wreck that police car", pre .. "wreck it" }) end
  return place(c.nav, pre, "police car", room, pre)
end
function noise.hot(m, here, place, room)
  if m.phase == "lose" then return "lose them" end
  return noise.line(m, here, place, room)
end

function noise.target(m) return m.phase == "wreck" and m.cop and m.cop.nav or nil end

function noise.stop(m)
  if m.listening then m.listening = nil; gun.onHit("noise", nil) end
end

-------------------------------------------------------------------------------
-- 9: stunt driver
-------------------------------------------------------------------------------
local film = {}
local GRUMBLES = { "Miss them, I said!", "Mind my camera!", "Easy! I'm filming here!", "Cut! That was no stunt!" }

local function perCity(t, default) return t and (t[H.city()] or t.default) or default end

function film.start(m, here)
  m.got, m.goal, m.time = 0, perCity(cfg.missionFilmGoal, 6), perCity(cfg.missionFilmTime, 180)
  return X.waiting(m, here)
end

-- a stunt (stunts.lua): its points; a crash: they complain
local function filmed(m, kind, e)
  local now = X.now()
  if kind == "bump" then
    if H.onFoot() or e.jolt < (cfg.missionFilmCrash or 4) or now - (m.grumbledAt or -99) < (cfg.missionFilmGrumble or 6) then return end
    m.grumbledAt, m.crashes = now, (m.crashes or 0) + 1
    H.hud(GRUMBLES[(m.crashes - 1) % #GRUMBLES + 1], 2.0, nil, "film-crash", true)
    return
  end
  if m.phase ~= "shoot" then return end
  local points, what = 1, "Near miss!"
  if kind == "jump" then
    what = "Great jump!"
    points = (cfg.missionFilmJump or 2) + (e.metres >= (cfg.missionFilmLong or 25) and 1 or 0)
    for _, p in ipairs(m.jumps) do
      if flat(p, e.from) < (cfg.missionFilmSpot or 40) then hud("We have that jump already", 2.5) return end
    end
    m.jumps[#m.jumps + 1] = e.from
  elseif e.n > 1 then points, what = cfg.missionFilmCombo or 2, string.format("Near miss x%d!", e.n) end
  m.got = math.min(m.goal, m.got + points)
  log("mission %d: %s, %d point(s): %d of %d, %.0f s left", m.n, kind == "jump" and e.metres .. " m jump" or "near miss", points, m.got, m.goal, m.left)
  if m.got < m.goal then H.hud(string.format("%s %d of %d", what, m.got, m.goal), 2.0, nil, "film", true) end
  X.dirty()
end

function film.update(m, dt, here)
  if m.phase == "meet" or m.phase == "boarding" then
    brief(m, first({ "A film director wants stunts", "Meet the film director" }))
    if not X.pickUp(m, dt, here) then return end
    m.dest = m.next
    if not m.dest then return X.fail("no studio", "Mission: never mind") end
    m.told, m.left, m.jumps, m.listening = true, m.time, {}, true
    H.stunts.listen("film", function(kind, e) if X.running(m) then filmed(m, kind, e) end end)
    X.setPhase(m, "shoot")
    log("mission %d: aboard; %d points in %.0f s, the studio at %.1f, %.1f, %.1f", m.n, m.goal, m.time, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z)
    hud("Action! Just miss moving cars!", 4.0)
    -- (London has next to no jumps)
    if H.city() ~= "london" then hud("Jumps count for 2 or 3", 3.0, nil, hudline.when("film-jumps", function() return X.running(m) end)) end
    return
  end
  if m.phase == "shoot" then
    if m.got >= m.goal then
      X.setPhase(m, "studio")
      log("mission %d: on film with %.0f s left of %.0f", m.n, m.left, m.time)
      H.hud("That's a wrap! To the studio", 4.0, nil, "film", true)
      -- (you drove a long way off for it: another studio, nearer)
      m.moving = flat(here, m.dest.kerb) > (cfg.missionFilmFar or 1200)
      if m.moving then X.plan(m, here, cfg.missionFilmMin or 500, cfg.missionFilmMax or 1000) end
      return
    end
    m.left = m.left - dt
    if m.left <= 0 then return X.fail("too slow", "Mission failed: too few stunts") end
  end
  if m.moving and X.planned(m) then
    m.moving, m.dest = nil, m.next or m.dest
    log("mission %d: a studio nearer to you: %.1f, %.1f, %.1f", m.n, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z)
    X.dirty()
  end
  if X.leftThem(m, dt) or H.onFoot() or m.phase == "shoot" then return end
  if not X.atKerb(here, m.dest, cfg.missionStopRadius or 20) then m.still = 0 return end
  if X.stoppedClean(m, dt) then X.complete(X.pay(m), string.format(", on film with %.0f s left of %.0f", m.left, m.time)) end
end

function film.line(m, here, place, room)
  if m.phase == "meet" or m.phase == "boarding" then
    if room then return place(m.spot.kerb, "", "director", room) end
    return X.meetLine(m, here, place, "director")
  end
  if m.phase == "shoot" then
    local t = X.clock(m.left) .. ": "
    if H.onFoot() then return first({ t .. "Get back in the car!", t .. "get back in!" }, room) end
    local n = string.format("%s%d of %d", t, m.got, m.goal)
    return first({ n .. " - near misses, jumps", n .. " - near misses", n .. " near misses", n .. " stunts", n }, room)
  end
  if H.onFoot() then return room and "get a car!" or "Get back in a car!" end
  if X.atKerb(here, m.dest, cfg.missionStopRadius or 20) and not room then return "Studio: stop here" end
  return place(m.dest.kerb, "", "studio", room)
end
film.hot = film.line

function film.target(m) return m.dest and m.dest.kerb or m.spot.kerb end

function film.stop(m)
  if m.listening then m.listening = nil; H.stunts.listen("film", nil) end
end

-------------------------------------------------------------------------------
-- 10: the last job
-------------------------------------------------------------------------------
local vault = {}

function vault.start(m) return runnerStart(m, "courier", cfg.missionVaultNear or 130, cfg.missionVaultFar or 450) end

-- is p under a car's box (+ `more` m round it)? mt its matrix, w half its
-- width, front and back from its middle
local function inBox(p, mt, w, front, back, more)
  local q, r, b = mt:GetRow(3), mt:GetRow(0), mt:GetRow(2)
  local x, z = p.x - q.x, p.z - q.z
  local along = x * b.x + z * b.z  -- (+: behind)
  return math.abs(p.y - q.y) < 3 and math.abs(x * r.x + z * r.z) < w + more and along < back + more and along > -front - more
end
-- the cars about `at`, for covered(): yours, those left standing, the
-- courier's, police, traffic
local function carsBy(at)
  local list = {}
  local function add(mt, front, back, w) list[#list + 1] = { mt = mt, front = front, back = back, w = w } end
  local function own(car) local s = car.CarSim.Size; add(car:GetICS():GetMatrix(), s.z / 2, s.z / 2, s.x / 2) end
  own(Player.Car)
  for _, e in ipairs(H.parked()) do if flat(e.car:GetICS():GetPosition(), at) < 20 then own(e.car) end end
  H.carsNear(at, 20, function(_, mt, _, front, back, side) add(mt, front, back, side) end)
  return list
end
local function covered(p, more, cars)
  for _, c in ipairs(cars) do if inBox(p, c.mt, c.w, c.front, c.back, more) then return true end end
  return false
end

-- the ground by its car: a side (the one nearest you), else before it, else
-- behind (where the traffic it holds up stops). No wall between, not much
-- higher or lower, dry, no car on it; nil: nowhere
local function caseSpot(car, here, cars)
  local mt, s = car:GetICS():GetMatrix(), car.CarSim.Size
  local q, b = mt:GetRow(3), mt:GetRow(2)
  -- (it may lie on its side: the way it points on the ground)
  local l = math.sqrt(b.x * b.x + b.z * b.z)
  local fx, fz = l > 0.3 and b.x / l or 1, l > 0.3 and b.z / l or 0
  local y = world.groundAt(q)
  if not y then return nil end
  local list = {}
  for k, far in ipairs({ 1.6, 2.6 }) do
    for n, d in ipairs({ { fz, -fx, s.x / 2 }, { -fz, fx, s.x / 2 }, { -fx, -fz, s.z / 2 }, { fx, fz, s.z / 2 } }) do
      local p = v(q.x + d[1] * (d[3] + far), y, q.z + d[2] * (d[3] + far))
      list[#list + 1] = { p = p, x = d[1], z = d[2], d = flat(p, here) + 1000 * math.max(2, n) + 100 * k }
    end
  end
  table.sort(list, function(a, c) return a.d < c.d end)
  for _, c in ipairs(list) do
    local p = c.p
    local g = world.groundAt(p)
    if g and math.abs(g - y) < 1.2 and not PHYS:Collide(v(q.x, y + 1.0, q.z), v(p.x + c.x * 0.6, math.max(y, g) + 1.0, p.z + c.z * 0.6))
       and not world.wetSpot(v(p.x, g, p.z)) and not covered(p, 0.6, cars) then return v(p.x, g, p.z) end
  end
  return nil
end

-- the case put down, again once a car has stood on it for a second. Nowhere
-- to: reaching the car on foot does (m.loose)
local function layCase(m, dt, here)
  m.lookIn = (m.lookIn or 0) - dt
  if m.lookIn > 0 then return end
  m.lookIn = 0.5
  local car = quarry.car()
  if not car then m.loose = not m.shown return end
  local w = car:GetICS().Velocity
  if not m.shown and w.x * w.x + w.z * w.z > 1 and X.now() - m.phaseAt < 4 then return end  -- (it still rolls)
  local cars = carsBy(quarry.pos())
  if m.shown then
    m.under = covered(m.at, 0.3, cars) and (m.under or 0) + 1 or 0
    if m.under == 0 then m.loose = false end
    if m.under < 2 then return end
  end
  local at = caseSpot(car, here, cars)
  if not at then
    m.loose = true
    if not m.shown then m.at = quarry.pos() or m.at end
    return
  end
  log("mission %d: the case lies at %.1f, %.1f, %.1f, %.1f m from the middle of its car%s", m.n, at.x, at.y, at.z, flat(at, quarry.pos()), m.shown and " (moved)" or "")
  m.at, m.shown, m.loose, m.under = at, true, false, 0
  pickups.show("vault", at, function() m.taken = true end)
end

local function away(m, here)
  m.dest = m.next
  if not m.dest then return X.fail("no hideout", "Mission: never mind") end
  vault.stop(m)
  X.setPhase(m, "run")
  m.road, m.far = X.roadTo(here, m.dest), flat(here, m.dest.kerb)
  log("mission %d: the case taken; the hideout at %.1f, %.1f, %.1f, %.0f m by road", m.n, m.dest.kerb.x, m.dest.kerb.y, m.dest.kerb.z, m.road)
  H.headStart(cfg.missionHeadStart or 5)
  local stars = (cfg.missionVaultStars or { 4, 5 })[1]
  if H.wanted() >= stars then hud("You have it! To the hideout!", 4.0)
  else H.setWanted(stars, "mission", "You have it! To the hideout!") end
end

function vault.update(m, dt, here)
  lineOften(m)
  if m.phase == "find" or m.phase == "chase" then
    if m.phase == "find" then brief(m, "A courier has the vault's case") end
    if not runDown(m) then return end
    X.plan(m, m.at, cfg.missionHideoutMin or 1000, cfg.missionHideoutMax or 1700)
    X.setPhase(m, "case")
    hud("Got them! Get out for the case", 4.0)
  elseif m.phase == "case" then
    local ready = X.planned(m)
    if not m.taken then
      layCase(m, dt, here)
      m.taken = m.loose and H.onFoot() and flat(here, m.at) < (cfg.missionBagFoot or 6.5) and math.abs(here.y - m.at.y) < 4
    end
    if m.taken and ready then away(m, here) end
  elseif m.phase == "run" then
    if not m.raised and flat(here, m.dest.kerb) < m.far * 0.5 then
      m.raised = true
      H.setWanted((cfg.missionVaultStars or { 4, 5 })[2], "mission", "Every cop in town!")
    end
    if not X.atKerb(here, m.dest, cfg.missionStopRadius or 20) then return end
    if not H.onFoot() and H.carSpeed() >= (cfg.missionHideoutSpeed or 6) then return end
    m.starsAtEnd = H.wanted()
    X.complete(X.pay(m), string.format(", %s, %d stars at the hideout, %.0f s with the case", H.onFoot() and "on foot" or "in a car", m.starsAtEnd, X.now() - m.phaseAt))
    if m.starsAtEnd > 0 then H.callOff("The hideout: they've lost you") end
  end
end

function vault.line(m, here, place, room)
  if m.phase == "run" then
    if X.atKerb(here, m.dest, cfg.missionStopRadius or 20) and not H.onFoot() then return room and "hideout: slow down" or "Hideout: slow down" end
    return place(m.dest.kerb, "", "hideout", room)
  end
  if m.phase == "case" then
    local d = flat(here, m.at)
    if d > (cfg.missionLooseLine or 120) then return place(m.at, "", "the case", room) end
    if H.onFoot() or d > (cfg.missionVaultOut or 25) then return straight("", "The case:", here, m.at, room) end
    local s = straight("", "", here, m.at):gsub("^ ", "")
    return first({ "Get out: the case, " .. s, "Get out: case " .. s, "Get out: " .. s, "Get out" }, room)
  end
  return runnerLine(m, here, place, room)
end
vault.hot = vault.line

function vault.target(m)
  if m.phase == "run" then return m.dest.kerb end
  return m.phase == "case" and m.at or quarry.mapTarget()
end

function vault.stop(m)
  if m.shown then m.shown = nil; pickups.hide("vault") end
  if m.mine then m.mine = nil; quarry.release() end  -- (stopped: a parked car from now on)
end

-------------------------------------------------------------------------------
M.KIND = { loose = loose, drops = drops, noise = noise, film = film, vault = vault }

function M.init(config, logger, hooks, rndFn, hudFn, tools)
  cfg, log, H, rnd, X = config, logger, hooks, rndFn, tools
  -- (a mission's own message waiting for line 1 goes when the mission does:
  -- "They're running!" came up after "Mission given up"; each its own key,
  -- so they still wait for one another)
  local said = 0
  hud = function(text, secs, kind, key, now)
    local m = X.current()
    if not key and m then
      said = said + 1
      key = hudline.when("mission-said" .. said, function() return X.running(m) end)
    end
    hudFn(text, secs, kind, key, now)
  end
end

function M.stop(m, why)
  local k = M.KIND[m.kind]
  if not k then return end
  local ok, err = pcall(k.stop, m, why)
  if not ok then log("mission %d: stop error: %s", m.n, tostring(err)) end
end

-- tests
M.round = round

return M
