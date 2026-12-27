-- Modtown Madness 2 autotest: missions 6 to 10 (missions2.lua; the modes
-- for 9 and 10 are in missions3.lua here, every phase of each and mixes
-- with police work in missions4.lua). Registered from main.lua.
--
--   mission2 to=<mode> [city=london]
--       Real M starts one. The travel is staged where it says so.
--         loose    6 from start to pay: put 85 m behind the thief, then real UP /
--                  LEFT / RIGHT and F until it stops, stopped beside it, 2 stars,
--                  refused at the drop-off, the cops called off, paid
--         loosefoot  the bag taken walking up to the car (real UP)
--         looselost  it runs, you stand: it gets away; M again
--         duty     (car=vpcop) M with a police call on: the thief isn't let go with it
--         drops    7 from start to pay: put on the road by each case, real E out,
--                  the way run with real UP + SPACE
--         cases_<a>-<b>  each place of missionspots.lua walked to from its road
--         incar    control: a car doesn't take a case; given up: they're gone
--         late, clock  the time runs out; it waits while you're still on foot
--         rounds   rounds from all over the city
--         noise    8 from start to pay: a police car put ahead three times, shot
--                  (F), a wreck counts once, the cops called off
--         noiseram, noisefoot  one rammed (real UP), one shot on foot
--         noiseself  control: one that wrecks itself doesn't count
--         noisefew, noisenone  all but one / all wrecked before: they come back
--         busted_<n>, wasted_<n>, giveup_<n>, level_<n>  mission n ended so
--         nowhere_<n>  control: nowhere to do it: "try another street"
--         save, pick   6 done, the file read again; the picker
--         (9 and 10: see missions3.lua)
--         drive6, drive7, drive8  no staging, busts on, the autopilot (keys)
--         spots    works out missionspots.lua: for each hidden package's place
--                  a spot some way back towards the road, with the way there

local F = {}
local T, H
local co
local world = require("scripts/ModtownMadness/world")

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function Q() return api().jobs.missions end
local function st() return Q().state() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function carPos() return Player.Car:GetICS():GetPosition() end
local function line() return tostring(api().jobs.state().line) end
local function msg() local c = api().hudLine().cur; return tostring(c and c.text) end

local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then error("stop", 0) end
end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
  return nil
end
local function shot(n) T.log("SHOT m2_%s", n); wait(0.45) end
local seen = {}  -- every line-1 message
local function said(text) for _, s in ipairs(seen) do if s:find(text, 1, true) then return true end end return false end

local MODE = {}

local function outOfCar()
  if api().isOnFoot() then return end
  -- (it won't let you out of a moving car)
  if T.carSpeed() > 1 then
    T.log("KEYS down SPACE")
    untilTrue(8, function() return T.carSpeed() < 0.5 end)
    T.log("KEYS up SPACE")
  end
  T.log("KEYS tap E")
  ok(untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() end), "E: on foot")
  wait(0.5)
end

-- every package place: 5-10 m back along the way to the road, 9 m or more
-- from it; each logged as a line of missionspots.lua
function MODE.spots()
  outOfCar()
  local n = 0
  local wayOut = require("scripts/ModtownAutotest/pickups").wayOut
  local city = string.lower(tostring(MMSTATE.CityName))
  for i, s in ipairs(require("scripts/ModtownMadness/pickupspots")[city].packages) do
    api().placePed(v(s[1] + 3, s[2], s[3]), 0)
    wait(0.5)
    local way = wayOut(v(s[1], s[2], s[3]))
    local found = nil
    if way then
      for k = math.min(#way - 9, 12), 5, -1 do
        local e = way[k]
        local p = v(e.x, e.y, e.z)
        local tight = false
        for j = 0, 7 do
          local a = j * math.pi / 4
          if PHYS:Collide(v(p.x, p.y + 0.7, p.z), v(p.x + math.sin(a) * 1.0, p.y + 0.7, p.z + math.cos(a) * 1.0)) then tight = true end
        end
        if not tight and world.openAbove(p, 40) then found = k break end
      end
    end
    if found then
      n = n + 1
      local e, r = way[found], way[#way]
      T.log("CASE { at = { %.1f, %.2f, %.1f }, road = { %.1f, %.2f, %.1f }, walk = %d, name = %q },", e.x, e.y, e.z, r.x, r.y, r.z, #way - found, s[4])
    else T.log("CASE -- none: %q (%s)", s[4], way and #way .. " m" or "no way") end
  end
  ok(n >= 10, "%d places", n)
end

-------------------------------------------------------------------------------
-- shared
-------------------------------------------------------------------------------
local function chaser() return require("scripts/ModtownAutotest/police").chaser end
local function P() return api().pickups() end
local function quarry() return api().quarry() end
local function gun() return api().gun().state() end
local function key(how, k) T.log("KEYS %s %s", how, k) end
local function hotText() return tostring(api().jobs.wantedText()) end
local function here() return api().isOnFoot() and api().getPosition() or carPos() end

local function tapM(n)
  key("tap", "M")
  local t = untilTrue(4, function() return st().m ~= nil end)
  local m = st().m
  ok(t and m.n == n, "M starts mission %d (%s; message '%s', err %s)", n, m and m.name or "none", msg(), tostring(st().err))
  return m
end
local function begin(n)
  persist().data().missions = n - 1
  local m = tapM(n)
  H.CJ.setMap(1)
  wait(1.5); T.log("line: '%s'", line()); shot(n .. "_start")
  wait(2.5); T.log("line: '%s', message '%s'", line(), msg()); shot(n .. "_brief")
  return m
end
local function paid(n, cash)
  local t = untilTrue(4, function() return st().m == nil end)
  wait(0.5); shot(n .. "_done")
  ok(t and st().last.why == "done" and persist().cash() - cash == H.modCfg.missionPay[n] and st().done == n,
     "mission %d paid $%d, done %d; message '%s'", n, persist().cash() - cash, st().done, msg())
end
-- nothing of a mission left behind
local function clean(what)
  local cases, n = P().extras().all, 0
  for _ in pairs(cases) do n = n + 1 end
  ok(n == 0 and quarry().state() == "none" and not st().err, "%s: %d cases left, quarry %s, error %s", what, n, quarry().state(), tostring(st().err))
end
local function failed(why, n, limit)
  local t = untilTrue(limit or 10, function() return st().m == nil end)
  ok(t and st().last.why == why, "failed: %s; message '%s'; missions done %d", tostring(st().last and st().last.why), msg(), st().done)
  shot(n .. "_failed")
  clean("after it")
end
local function again(n)
  ok(untilTrue(20, function() return not api().respawnPending() end), "you're back")
  T.log("hint to try again: %s", tostring(untilTrue(15, function() return said("try the mission again") end)))
  tapM(n)
end
local function driveTo(spot, label)
  local D = H.TJ.driveStart(spot.kerb, spot.fwd, spot.walk, label)
  local model = string.lower(tostring(api().getCarName()))
  while true do
    local r = H.TJ.driveTick(D, model)
    if D.fail then
      if st().last and os.clock() - (D.t or 0) < 25 and st().m == nil then break end
      ok(false, "drive to the %s: %s", label, D.fail)
    end
    if r == "stopped" then break end
    coroutine.yield()
  end
  H.TJ.keys(nil)
end
local function chasing()
  local n, pos = 0, {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then n = n + 1; pos[n] = cop.Car:GetICS():GetPosition() end
  end
  return n, pos
end
-- the autopilot (keys): follow: along line 2's way; until fn(); each: every frame
local function pilot(m, label, follow, vmax, limit, fn, each)
  local t0, last, most = os.clock(), os.clock(), 0
  if not H.pilot.start(follow) then ok(false, "no road for the autopilot") end
  local done
  while st().m == m do
    local now = os.clock()
    done = fn()
    if done then break end
    if now - t0 > limit then H.pilot.stop(); ok(false, "%s: not done after %.0f s", label, limit) end
    local n, pos = chasing()
    most = math.max(most, n)
    H.pilot.tick(now - last, type(vmax) == "function" and vmax() or vmax, pos)
    last = now
    if each then each() end
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("DRIVE %s: %.0f s, up to %d cops after you, wanted %d, damage %.0f %%, %s", label, os.clock() - t0, most, api().getWanted(),
        100 * Player.Car.CarDamage.DamageAmount / Player.Car.CarDamage.MaxDamage, st().m == m and "done" or tostring(st().last and st().last.why))
end
local function shake(m) pilot(m, "shaking them off", false, 36, 240, function() return api().getWanted() == 0 end) end
local function pilotTo(m, at, label, within, vmax)
  pilot(m, label, true, vmax or 18, 300, function() return flat(carPos(), at()) < within end)
end
-- the end of the level in the middle of a mission; the next level: as new
local FLAG = "modtown_mission2_test.flag"
local function secondLevel()
  local f = io.open(FLAG, "r")
  if not f then return false end
  f:close(); os.remove(FLAG)
  clean("the next level")
  ok(st().m == nil and not api().gun().lastError and not P().lastError and not quarry().lastError, "no mission, no draw errors")
  return true
end
local function endLevel()
  local f = io.open(FLAG, "w"); f:write("1"); f:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end

-------------------------------------------------------------------------------
-- 6
-------------------------------------------------------------------------------
-- real keys after it, F while the crosshair is on it, until it stops or is gone
local function hunt(m, seconds, over, keep)
  chaser().go(over or 4, keep or 16)
  key("tap", "F")
  local held, outAt, t0, n, far = false, 0, os.clock(), 0, 0
  local t = untilTrue(seconds, function()
    local t = gun().target
    local on = t ~= nil and t.kind == "quarry"
    if not gun().out and (quarry().dist() or 999) < 60 and os.clock() - outAt > 1 then outAt = os.clock(); key("tap", "F") end
    if on ~= held then held = on; key(on and "down" or "up", "F") end
    if quarry().fleeing() then
      far = math.max(far, quarry().dist())
      if n == 0 then n = os.clock() elseif n > 0 and os.clock() - n > 2 then n = -1; T.log("line: '%s'", line()); T.log("SHOT m2_%d_chase", m.n) end
    end
    return m.phase == "bag" or m.phase == "case" or st().m ~= m
  end)
  if held then key("up", "F") end
  chaser().halt()
  T.log("HUNT %s: %.0f s, up to %.0f m behind, %d hits, %d rams, stars %d", m.phase, t or -1, far, quarry().debug().stats.hits, quarry().debug().stats.rams, api().getWanted())
  return t
end
-- up to the stopped car with real keys, and stop
local function toBag(m)
  local d0 = flat(carPos(), m.at)
  chaser().go(3)
  local t = untilTrue(25, function() return m.phase == "run" or flat(carPos(), m.at) < 8 end)
  chaser().halt()
  key("down", "SPACE")
  T.log("%.0f m to it, %.1f s; line '%s'", d0, t or -1, line())
  local got = untilTrue(6, function() return m.phase == "run" or st().m ~= m end)
  key("up", "SPACE")
  T.log("stopped %.1f m from it at %.1f m/s, drop-off %s", flat(carPos(), quarry().pos() or m.at), H.carSpeed and H.carSpeed() or -1, m.next and "picked" or "not picked yet")
  ok(got and m.phase == "run", "stopped beside it: the bag, %d stars; message '%s'", api().getWanted(), msg())
end
local function sixth()
  local m = begin(6)
  ok(m.phase == "find" and quarry().state() == "far", "a '%s' %.0f m off, line '%s'", tostring(m.label), quarry().dist(), line())
  return m
end

function MODE.loose()
  H.modCfg.bustTime = 999
  local m = sixth()
  chaser().behindIt(85)
  ok(hunt(m, 90) and m.phase == "bag", "it stopped (%s) after %.0f s; message '%s'", tostring(m.stoppedBy), m.chased or -1, msg())
  shot("6_stopped"); T.log("line: '%s'", line())
  ok(quarry().debug().drawn and quarry().debug().drawn > 30, "the marker was drawn (%s times)", tostring(quarry().debug().drawn))
  toBag(m)
  ok(api().getWanted() == math.max(H.modCfg.missionLooseStars, api().getWanted()) and quarry().state() == "none", "%d stars, the car let go", api().getWanted())
  wait(1); T.log("after the stars '%s'", hotText()); shot("6_run")
  driveTo(m.dest, "drop-off")
  wait(1.5)
  ok(st().m == m and said("Lose the cops first"), "at the drop-off with %d stars: refused", api().getWanted())
  local cash = persist().cash()
  api().clearWanted(); wait(1)
  if st().m then driveTo(m.dest, "drop-off") end
  paid(6, cash)
  clean("done")
  ok(untilTrue(20, function() return said("mission 7") end), "then the hint for mission 7")
end
-- walked up to with real UP
function MODE.loosefoot()
  H.modCfg.bustTime = 999
  local m = sixth()
  chaser().behindIt(40); wait(0.5)
  for _ = 1, 12 do if m.phase ~= "bag" then quarry().hit(); wait(0.2) end end
  ok(untilTrue(3, function() return m.phase == "bag" end), "it's stopped")
  wait(4)
  local q = m.at
  local b = quarry().debug().q.car:GetICS():GetMatrix():GetRow(2)
  H.CJ.placeCar(v(q.x + b.x * 16, q.y, q.z + b.z * 16), v(-b.x, 0, -b.z)); wait(1)
  outOfCar()
  wait(1)
  ok(m.phase == "bag", "16 m off, out of the car: not yet; line '%s'", line())
  shot("6_foot")
  key("down", "UP")
  local t = untilTrue(15, function()
    local p = api().getPosition()
    api().setHeading(math.atan(m.at.x - p.x, m.at.z - p.z))
    return m.phase == "run"
  end)
  key("up", "UP")
  T.log("%.1f m from its middle", flat(api().getPosition(), m.at))
  ok(t, "walked up to it: the bag after %.1f s, %d stars, message '%s'", t or -1, api().getWanted(), msg())
  wait(1); T.log("after the stars '%s'", hotText()); shot("6_foot_bag")
end
function MODE.looselost()
  local m = sixth()
  chaser().behindIt(45)
  key("down", "SPACE")
  ok(untilTrue(20, function() return m.phase == "chase" end), "it runs, you stand")
  local t0 = os.clock()
  failed("got away", 6, 90)
  T.log("gone after %.0f s", os.clock() - t0)
  key("up", "SPACE")
  ok(untilTrue(1, function() return said("they got away") end) ~= nil, "said so")
  again(6)
end
local function forced(n, kind)
  local m = begin(n)
  if n == 6 then chaser().behindIt(45); wait(4); T.log("phase %s", m.phase) end
  api().forceRespawn(kind)
  failed(kind, n); again(n)
end
function MODE.busted(n) forced(n, "busted") end
function MODE.wasted(n) forced(n, "wasted") end
function MODE.giveup(n)
  local m = begin(n)
  if n == 6 then chaser().behindIt(45); wait(3); T.log("phase %s", m.phase) end
  key("tap", "M"); wait(1)
  ok(st().m == m and said("again: give up"), "one M: still on, '%s'", msg())
  key("tap", "M"); wait(1)
  ok(st().m == nil and st().last.why == "given up", "M again: given up, '%s'", msg())
  clean("given up")
  -- (nothing left listening: a wreck now changes nothing)
  ok(st().done == n - 1, "%d done", st().done)
end
function MODE.level(n)
  if secondLevel() then tapM(n) return end
  local m = begin(n)
  if n == 6 then chaser().behindIt(45); wait(3) end
  T.log("phase %s", m.phase)
  endLevel()
end
-- control: no car that near: no mission
function MODE.nowhere(n)
  local c = H.modCfg
  c.missionLooseNear, c.missionLooseFar = 1, 2
  c.missionDropsAll = 50
  c.missionNoiseKeep = 0
  c.missionVaultNear, c.missionVaultFar = 1, 2
  c.taxiFares = false
  if n == 9 then require("scripts/ModtownMadness/taxi").peds.take = function() return nil end end  -- (nobody to wait)
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = n == 8 and AIMAP:Police(i)
    if cop and cop.Car then cop.Car.CarDamage:AddDamage(cop.Car.CarDamage.MaxDamage * 1.1) end
  end
  wait(1)
  persist().data().missions = n - 1
  key("tap", "M"); wait(1)
  ok(st().m == nil and said("try another street"), "control: no mission %d here, '%s'", n, msg())
  shot(n .. "_nowhere")
  clean("not started")
end
-- (car=vpcop) on duty with a suspect: M takes the call off, and the thief stays ours
function MODE.duty()
  key("tap", "G")
  local pol = require("scripts/ModtownMadness/police")
  ok(untilTrue(30, function() return pol.state().call end), "on duty, a call")
  persist().data().missions = 5
  local m = tapM(6)
  wait(3)
  ok(not pol.active() and st().m == m and quarry().state() ~= "none" and quarry().model() ~= nil, "off duty; the thief's '%s' is still there (%s)", tostring(quarry().model()), quarry().state())
end
-- no staging: the autopilot and the driver, busts on
function MODE.drive6()
  local m, cash = begin(6), persist().cash()
  local t0 = os.clock()
  pilotTo(m, function() return quarry().pos() or carPos() end, "to the thief", 58, 26)
  if st().m == m then hunt(m, 120) end
  if st().m == m then toBag(m); shake(m) end
  if st().m == m then pilotTo(m, function() return m.dest.kerb end, "to the drop-off", 25) end
  if st().m == m then driveTo(m.dest, "drop-off") end
  untilTrue(4, function() return st().m == nil end)
  shot("6_driven")
  ok(st().last.why == "done", "mission 6 driven: %s, $%d, %.0f s in all", st().last.why, persist().cash() - cash, os.clock() - t0)
end

-------------------------------------------------------------------------------
-- 7
-------------------------------------------------------------------------------
local function wayTo(c)
  local way, n = require("scripts/ModtownAutotest/pickups").wayOut(c.at)
  ok(way, "case %d (%s): a way of %s m on foot, %d m in the list (%s cells)", c.n or 0, tostring(c.name), way and #way or "?", c.walk, tostring(n))
  return way
end
local function walk(way, name, done) return require("scripts/ModtownAutotest/pickups").walkIn(way, #way, name, done) end
local function found() local s = P().state(); return s and P().found(s.city) or 0 end

function MODE.drops()
  local m = begin(7)
  ok(#m.cases == 3, "3 cases, %.0f m by road, %.0f m on foot, %.0f s; line '%s'", m.road, m.foot, m.time, line())
  local cash, f0 = persist().cash(), found()
  for k = 1, 3 do
    local c = m.case
    -- (the search takes its time: not off the clock)
    local left, way = m.left, wayTo(c)
    m.left = left
    -- (7 m past the way's end: not in its way)
    H.CJ.placeCar(v(c.road.x + c.fwd.x * 7, c.road.y, c.road.z + c.fwd.z * 7), c.fwd); wait(1.2)
    ok(st().m == m and not c.got, "by the road, in the car: line '%s'", line())
    shot("7_road" .. k)
    outOfCar()
    T.log("on foot: line '%s'", line())
    local got = walk(way, "case" .. k, function() return c.got end)
    ok(got, "case %d taken on foot, %.0f s left", k, m.left)
    if k < 3 then
      wait(0.8); T.log("line: '%s', message '%s'", line(), msg()); shot("7_got" .. k)
      ok(m.got == k and m.case ~= c, "%d of 3, the next is %s", m.got, tostring(m.case and m.case.name))
      key("tap", "E"); wait(1)
      if api().isOnFoot() then
        local cm = Player.Car:GetICS():GetMatrix()
        local p, r = cm:GetRow(3), cm:GetRow(0)
        api().placePed(v(p.x - r.x * 2, p.y, p.z - r.z * 2), math.atan(r.x, r.z)); wait(0.8); key("tap", "E")
        ok(untilTrue(8, function() return not api().isOnFoot() end), "back in the car")
      end
      wait(1)
    end
  end
  paid(7, cash)
  ok(found() == f0, "parcels found: %d before, %d after", f0, found())
  clean("done")
  ok(untilTrue(20, function() return said("mission 8") end), "then the hint for mission 8")
end
-- every place of the list walked to from the road
function MODE.cases(a, b)
  outOfCar()
  local city, bad = P().state().city, 0
  local list = require("scripts/ModtownMadness/missionspots")[city]
  for i = a, math.min(b, #list) do
    local s = list[i]
    local c = { n = i, name = s.name, at = v(s.at[1], s.at[2], s.at[3]), walk = s.walk, road = v(s.road[1], s.road[2], s.road[3]) }
    api().placePed(v(c.at.x + 2.5, c.at.y, c.at.z), 0); wait(0.5)
    local got = false
    local way = wayTo(c)
    P().show("t", c.at, function() got = true end)
    local t = walk(way, string.format("spot%02d", i), function() return got end)
    P().hide("t")
    if not t or math.abs(#way - s.walk) > 15 or flat(way[#way], c.road) > 15 then bad = bad + 1 end
    T.log("RESULT %s place %d '%s': %s in %.1f s, %d m; the road %.0f m from the list's", t and "ok" or "FAIL", i, s.name, t and "taken" or "not reached", t or -1, #way, flat(way[#way], c.road))
  end
  ok(bad == 0, "%d bad places", bad)
end
-- control: a car driven over a case (real UP) doesn't take it, you on foot do;
-- given up, the mission's are gone
function MODE.incar()
  H.placeOnOpenRoad(T); wait(1)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local at, got = v(p.x - b.x * 15, p.y - b.y * 15, p.z - b.z * 15), nil
  at.y = require("scripts/ModtownMadness/world").groundAt(at)
  P().show("t", at, function(n) got = n end)
  wait(0.5); shot("7_over")
  local near = 99
  key("down", "UP")
  untilTrue(5, function() near = math.min(near, flat(carPos(), at)); return near < 3 and flat(carPos(), at) > 8 end)
  key("up", "UP")
  ok(near < 1.5 and not got, "the car over the case (%.1f m from its middle): not taken", near)
  outOfCar()
  api().placePed(at, 0)
  ok(untilTrue(2, function() return got end), "you on foot there: taken (%s)", tostring(got))
  P().hide("t")
  local mi = begin(7)
  local at7 = mi.case.at
  key("tap", "M"); wait(0.5); key("tap", "M"); wait(1)
  clean("given up")
  local n = P().extras().taken
  api().placePed(at7, 0); wait(1.5)
  ok(P().extras().taken == n, "given up: on the case's place nothing")
end
function MODE.late()
  local m = begin(7)
  ok(m.left < m.time, "in the car: the clock runs (%.1f of %.1f)", m.left, m.time)
  m.left = 3
  failed("too slow", 7); again(7)
end
-- started on foot: no clock until you're in a car
function MODE.clock()
  outOfCar()
  persist().data().missions = 6
  local m = tapM(7)
  wait(3)
  ok(m.left == m.time, "on foot: the clock waits; line '%s'", line())
  shot("7_clock")
  key("tap", "E")
  ok(untilTrue(8, function() return not api().isOnFoot() end), "in the car")
  ok(untilTrue(5, function() return m.left < m.time end), "now it runs")
end
-- how rounds come out all over the city
function MODE.rounds()
  local R = require("scripts/ModtownMadness/missions2").round
  local n, none, sum, most = 0, 0, 0, 0
  for i = 0, AIMAP.NumIntersections - 1, 3 do
    local p = AIMAP:Intersection(i).Center
    local t = os.clock()
    local r, k = R(p)
    n, most = n + 1, math.max(most, os.clock() - t)
    if not r then none = none + 1; T.log("none from %.0f, %.0f", p.x, p.z) else sum = sum + r.sum end
    coroutine.yield()
  end
  T.log("RESULT ok %d places: %d with no round, %.0f m on average, %.1f ms the longest", n, none, sum / math.max(1, n - none), most * 1000)
end
function MODE.drive7()
  local m, cash = begin(7), persist().cash()
  local left, ways = m.left, {}
  for _, c in ipairs(m.cases) do ways[c.n] = wayTo(c) end
  m.left = left
  local t0 = os.clock()
  while st().m == m do
    local c = m.case
    -- (someone run over on the way: off with the cops first)
    -- (out where line 2 says so)
    local function there() return flat(carPos(), c.at) < 18 or flat(carPos(), c.road) < 25 end
    while st().m == m and not there() do
      if api().getWanted() > 0 then shake(m) end
      local close = flat(carPos(), c.road) < 45
      pilot(m, "to case " .. c.n, true, close and 9 or 18, 300, function()
        local d = flat(carPos(), c.road)
        return there() or api().getWanted() > 0 or (d < 45) ~= close
      end)
    end
    if st().m ~= m then break end
    outOfCar()
    local way = ways[c.n]
    -- (from where you got out to the way's end, along it, and back)
    local function go(list, name, done)
      key("down", "UP"); key("down", "SPACE")
      local k, from, since, side, sideTill, tries = 1, api().getPosition(), os.clock(), 1, 0, 0
      local t = untilTrue(25 + #list * 0.6, function()
        local p, now = api().getPosition(), os.clock()
        for j = math.min(#list, k + 6), k, -1 do if flat(list[j], p) < 0.8 then k = math.min(#list, j + 1) break end end
        -- (your own car, a lamp post: round it, one side and then the other)
        if flat(p, from) > 1.5 then from, since = p, now
        elseif now - since > 0.8 then tries = tries + 1; local s = 0.8 + 0.7 * tries; side, sideTill, from, since = -side, now + s, p, now + s; T.log("something in the way at %.1f, %.1f", p.x, p.z) end
        api().setHeading(math.atan(list[k].x - p.x, list[k].z - p.z) + (now < sideTill and side * 1.5 or 0))
        return done(k) or st().m ~= m
      end)
      key("up", "UP"); key("up", "SPACE")
      if not t then shot("7_foot_stuck") end
      T.log("ON FOOT %s: %s s, %.0f s left", name, t and string.format("%.1f", t) or "never", m.left)
      return t
    end
    local there, back = {}, {}
    for k = #way, 1, -1 do there[#there + 1] = way[k] end
    for k = 1, #way do back[k] = way[k] end
    local got = go(there, "to case " .. c.n, function() return c.got end)
    if st().m ~= m or m.got == 3 then break end
    ok(got, "case %d reached", c.n)
    -- (traffic may shove it meanwhile: where it is now)
    back[#back + 1] = carPos()
    ok(go(back, "back", function() back[#back] = carPos(); return flat(api().getPosition(), carPos()) < 2.5 end), "back at the car")
    if st().m ~= m then break end
    local into
    for _ = 1, 3 do
      key("tap", "E")
      into = untilTrue(5, function() return not api().isOnFoot() end)
      if into then break end
      local p = api().getPosition()
      T.log("E: not in, %.1f m from the car's middle", flat(p, carPos()))
      go({ carPos() }, "nearer", function() return flat(api().getPosition(), carPos()) < 2 end)
    end
    ok(into, "in it")
  end
  untilTrue(4, function() return st().m == nil end)
  shot("7_driven")
  ok(st().last.why == "done", "mission 7 driven: %s, $%d, %.0f s left of %.0f (%.0f s)", st().last.why, persist().cash() - cash, m.left, m.time, os.clock() - t0)
end

-------------------------------------------------------------------------------
-- 8
-------------------------------------------------------------------------------
-- police car `i` k m ahead of you, facing as you do
local function copAhead(i, k)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local cop = AIMAP:Police(i)
  local sim = cop.Car.CarSim
  local r, a = sim.ResetPosition, sim.ResetRotation
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = v(p.x - b.x * k, p.y - b.y * k + 0.3, p.z - b.z * k)
  sim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  sim.ResetPosition, sim.ResetRotation = keep, a
  cop.ChasePlayers = false
  return cop
end
local function whole()
  local n = 0
  for i = 0, AIMAP.NumPolice - 1 do local c = AIMAP:Police(i); if c and c.Car and not c.IsDamagedOut then n = n + 1 end end
  return n
end
local function holdCop(i) api().clearWanted(); wait(0.3); H.placeOnOpenRoad(T); wait(1); return copAhead(i, 22) end
local function shootCop(m, i)
  local cop = holdCop(i); wait(0.8)
  local left = m.left
  key("tap", "F")
  local on = untilTrue(3, function() return gun().target and gun().target.kind == "cop" end)
  -- (traffic drives in between: again)
  for _ = 1, 5 do
    if on then break end
    cop = holdCop(i)
    on = untilTrue(2, function() return gun().target and gun().target.kind == "cop" end)
  end
  if not on then
    local p, me, t = cop.Car.Instance:GetMatrix():GetRow(3), carPos(), gun().target
    T.log("police car at %.1f, %.1f, %.1f, you %.1f, %.1f, %.1f, gun out %s, target %s, wrecked %s", p.x, p.y, p.z, me.x, me.y, me.z, tostring(gun().out), t and t.kind or "none", tostring(cop.IsDamagedOut))
    shot("8_noaim")
  end
  ok(on, "the crosshair is on a police car")
  key("down", "F")
  local t = untilTrue(12, function() return m.left < left or st().m ~= m end)
  key("up", "F")
  return cop, t
end
local function lost(m)
  ok(m.phase == "lose" and api().getWanted() >= H.modCfg.missionNoiseEnd, "3 wrecked: lose them, %d stars; message '%s'", api().getWanted(), msg())
  ok(said("That'll do! Now lose them"), "said so")
  wait(1); T.log("after the stars '%s'", hotText()); shot("8_lose")
  ok(st().m == m, "still wanted: not done")
  local cash = persist().cash()
  api().clearWanted()
  paid(8, cash)
end
function MODE.noise()
  H.modCfg.bustTime = 999
  local m = begin(8)
  ok(m.left == 3 and m.cop, "3 to wreck, %d whole police cars, the nearest %.0f m off; line '%s', %d stars, after the stars '%s'", m.whole, m.cop.d, line(), api().getWanted(), hotText())
  for k = 1, 3 do
    local cop, t = shootCop(m, k)
    -- (whichever of them the crosshair took: others are after you by then)
    ok(t and (k > 1 or cop.IsDamagedOut) and m.left == 3 - k, "police car %d shot to a wreck in %.1f s: %d to go; message '%s'", k, t or -1, m.left, msg())
    if k == 1 then
      wait(1); T.log("line: '%s', after the stars '%s'", line(), hotText()); shot("8_first")
      cop.Car.CarDamage:AddDamage(cop.Car.CarDamage.MaxDamage); wait(1)
      ok(m.left == 2, "the wreck hit again: still %d to go", m.left)
    end
  end
  lost(m)
end
-- real UP into it again and again
function MODE.noiseram()
  H.modCfg.bustTime = 999
  local m = begin(8)
  local cop = holdCop(1)
  local n = 0
  local t = untilTrue(100, function()
    if m.left < 3 then return true end
    n = n + 1
    local p, me = cop.Car:GetICS():GetPosition(), Player.Car:GetICS():GetMatrix():GetRow(3)
    H.placeOnOpenRoad(T); Player.Car.CarDamage.DamageAmount = 0
    cop = copAhead(1, 30)
    local d = cop.Car.CarDamage
    d:AddDamage((F.dmg or 0) * d.MaxDamage)  -- (as it was: Reset repaired it)
    m.dmg[1], m.ramIn = d.DamageAmount, 0
    wait(0.6)
    key("down", "UP")
    local top = 0
    untilTrue(6, function() top = math.max(top, T.carSpeed()); return m.rams and m.rams >= n or m.left < 3 end)
    wait(0.4); key("up", "UP")
    F.dmg = d.DamageAmount / d.MaxDamage
    T.log("RAM %d at %.0f m/s: it's %.0f %% damaged, you %.0f %%, %s, %d to go", n, top, 100 * F.dmg, 100 * Player.Car.CarDamage.DamageAmount / Player.Car.CarDamage.MaxDamage, tostring(m.yours[1]), m.left)
    if n == 1 then shot("8_ram") end
    return n >= 14
  end)
  ok(m.left == 2, "rammed to a wreck in %d goes, %d to go", n, m.left)
end
-- control: a police car that wrecks itself, and one with you far off, don't count
function MODE.noiseself()
  H.modCfg.bustTime = 999
  local m = begin(8)
  local cop = holdCop(2); wait(0.5)
  cop.Car.CarDamage:AddDamage(cop.Car.CarDamage.MaxDamage * 1.1); wait(1)
  ok(cop.IsDamagedOut and m.left == 3, "control: wrecked by itself 22 m from you: still %d", m.left)
end
function MODE.noisefoot()
  H.modCfg.bustTime = 1e6
  local m = begin(8)
  holdCop(1); outOfCar()
  local cop = copAhead(1, 18); wait(0.8)
  key("tap", "F")
  untilTrue(3, function() return gun().target and gun().target.kind == "cop" end)
  key("down", "F")
  local t = untilTrue(20, function()
    local p, c = api().getPosition(), cop.Car.Instance:GetMatrix():GetRow(3)
    api().setHeading(math.atan(c.x - p.x, c.z - p.z))
    return m.left < 3
  end)
  key("up", "F")
  ok(t and m.left == 2, "shot to a wreck on foot in %.1f s: %d to go", t or -1, m.left)
  T.log("line: '%s', after the stars '%s'", line(), hotText()); shot("8_foot")
end
-- every police car but one wrecked beforehand: they come back, whole, out of sight, and count
function MODE.noisenone() MODE.noisefew(true) end
function MODE.noisefew(none)
  H.modCfg.bustTime = 999
  for i = none and 0 or 1, AIMAP.NumPolice - 1 do
    local d = AIMAP:Police(i).Car.CarDamage
    d:AddDamage(d.MaxDamage * 1.1)
  end
  wait(1.5)
  local w0 = whole()
  local m = begin(8)
  ok(w0 <= 2 and m.left == 3, "%d whole at the start, wrecks from before don't count", w0)
  local seenAt = {}
  local t = untilTrue(60, function() return whole() >= H.modCfg.missionNoiseKeep end)
  ok(t, "%d whole again after %.0f s (%d put back)", whole(), t or -1, m.mended or 0)
  wait(5)
  ok(whole() == H.modCfg.missionNoiseKeep, "and no more than that (%d)", whole())
  for i = 1, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if not cop.IsDamagedOut and not cop.InPursuit then
      ok(cop:ChaseVehicle(Player.Car), "#%d, put back, takes up the chase", i)
      cop:CancelPursuit()
      break
    end
  end
  local cop, s = shootCop(m, 3)
  ok(s and m.left == 2, "one of them wrecked counts: %d to go", m.left)
end
-- no staging: along line 2's way to police cars, F when the crosshair's on one
-- (Left Ctrl behind you when they're after you), busts on
function MODE.drive8()
  local m, cash = begin(8), persist().cash()
  local t0 = os.clock()
  local held, back, backAt, fAt, lowest = false, false, os.clock(), 0, 3
  local function shoot()
    local now = os.clock()
    if (chasing()) > 0 then
      if now - backAt > 3 then backAt, back = now, not back; key(back and "down" or "up", "LCTRL") end
    elseif back then back = false; key("up", "LCTRL") end
    local t = gun().target
    local on = t ~= nil and t.kind == "cop"
    if not gun().out and now - fAt > 1.5 and m.cop and flat(carPos(), m.cop.p) < 80 then fAt = now; key("tap", "F") end
    if on ~= held then held = on; key(on and "down" or "up", "F") end
    if m.left < lowest then lowest = m.left; T.log("WRECK: %d to go after %.0f s, %d stars, line '%s', hot '%s'", m.left, now - t0, api().getWanted(), line(), hotText()); T.log("SHOT m2_8_wreck%d", 3 - m.left) end
  end
  while st().m == m and m.phase == "wreck" do
    local after = (chasing()) > 0
    pilot(m, after and "with them after you" or "to a police car", not after, after and 20 or 16, 300, function()
      return m.phase ~= "wreck" or ((chasing()) > 0) ~= after
    end, shoot)
    if os.clock() - t0 > 420 then break end
  end
  if held then key("up", "F") end
  if back then key("up", "LCTRL") end
  local wrecks = os.clock() - t0
  if st().m == m then shake(m) end
  untilTrue(4, function() return st().m == nil end)
  shot("8_driven")
  ok(st().last and st().last.why == "done", "mission 8 driven: %s with %d to go, $%d, wrecks %.0f s, %.0f s in all", tostring(st().last and st().last.why), m.left,
     persist().cash() - cash, wrecks, os.clock() - t0)
end

-------------------------------------------------------------------------------
-- the chain
-------------------------------------------------------------------------------
-- 6 done with a real (test) file, read again: 7 is next
function MODE.save()
  H.modCfg.bustTime = 999
  os.remove(H.modCfg.saveFileTest); os.remove(H.modCfg.saveFileTest .. ".bak")
  persist().useFile()
  local m = begin(6)
  chaser().behindIt(40); wait(0.5)
  for _ = 1, 12 do if m.phase ~= "bag" then quarry().hit(); wait(0.2) end end
  untilTrue(3, function() return m.phase == "bag" end); wait(4)
  toBag(m)
  api().clearWanted(); wait(1)
  driveTo(m.dest, "drop-off")
  untilTrue(4, function() return st().m == nil end)
  persist().useFile()
  ok(st().done == 6 and persist().cash() == H.modCfg.missionPay[6], "the file read again: %d done, cash $%d (%s)", st().done, persist().cash(),
     tostring(persist().stats().lastLoad))
  tapM(7)
end
-- all done: M picks; 7 again pays half; a player with 5 done is offered 6
function MODE.pick()
  persist().data().missions = 5
  ok(untilTrue(20, function() return said("mission 6, Loose ends") end), "5 done: the hint offers 6")
  persist().data().missions = #Q().LIST
  local function M() key("tap", "M"); wait(0.7) end
  for _ = 1, 7 do M() end
  ok(st().pick and st().pick.n == 7 and msg():find("7 Dead drops, $3000", 1, true), "the picker: '%s'", msg())
  shot("pick")
  ok(untilTrue(6, function() return st().m ~= nil end) and st().m.n == 7, "7 starts")
  local m, cash = st().m, persist().cash()
  outOfCar()
  while st().m == m do api().placePed(v(m.case.at.x + 3, m.case.at.y, m.case.at.z), math.rad(-90)); wait(0.5); api().placePed(m.case.at, 0); wait(0.8) end
  ok(st().last.why == "done" and persist().cash() - cash == 3000 and st().done == #Q().LIST, "again pays $%d, %d done", persist().cash() - cash, st().done)
  -- (failed or given up: that one first)
end

function F.register(scenarios, t, h)
  T, H = t, h
  local tools = {
    T = T, H = H, api = api, st = st, Q = Q, persist = persist, v = v, flat = flat, carPos = carPos, line = line, msg = msg, ok = ok, wait = wait,
    untilTrue = untilTrue, shot = shot, said = said, outOfCar = outOfCar, chaser = chaser, P = P, quarry = quarry,
    key = key, hotText = hotText, here = here, tapM = tapM, begin = begin, paid = paid, clean = clean, failed = failed, again = again,
    driveTo = driveTo, chasing = chasing, pilot = pilot, pilotTo = pilotTo, shake = shake, hunt = hunt,
    seen = seen, secondLevel = secondLevel, endLevel = endLevel,
  }
  require("scripts/ModtownAutotest/missions3").add(MODE, tools)
  require("scripts/ModtownAutotest/missions4").add(MODE, tools)
  scenarios.mission2 = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) seen[#seen + 1] = tostring(text) end)
        local mode, a, b = (os.getenv("MODTOWN_TEST_TO") or "loose"):match("^([%a%d]+)_?(%d*)%-?(%d*)$")
        co = coroutine.create(function() wait(2.0); MODE[mode](tonumber(a), tonumber(b)) end)
      end },
    { from = 31, to = 1e9, each = function()
        chaser().tick()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          H.TJ.keys(nil)
          chaser().halt()
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL mission2: %s", tostring(err)) end
          T.log("messages: %s", table.concat(seen, " | "))
          T.quit()
        end
      end },
  }
end

return F
