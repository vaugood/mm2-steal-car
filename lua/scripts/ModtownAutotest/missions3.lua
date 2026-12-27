-- Modtown Madness 2 autotest: missions 9 and 10 (missions2.lua). Its modes
-- go into mission2's (missions2.lua here), with its helpers:
--
--   mission2 to=<mode> [city=london]
--         film      9 from start to pay: the car put before each stop; near
--                   misses past police cars rolling at half a metre and jumps
--                   (thrown up), with real UP; refused at the studio with a
--                   star, then paid
--         filmstudio  the same, the studio too far off at the end: another
--         filmjump  a short jump, a long one, the same take-off again
--         filmcrash into a police car (real UP): they complain, it goes on
--         filmcar   E out and into another car within the time: it goes on
--         filmout, filmlate  out of the car too long; the time runs out
--         filmgone  control: the same near misses standing still (nothing) and
--                   after giving up (cash as ever, nothing filmed)
--         filmrate_<s>-<m/s>  no staging: the autopilot past cars on purpose for 240
--                   s, how many points come by when (no goal)
--         drive9    no staging, the autopilot to the pay
--         vault     10 from start to pay: 85 m behind it, UP / LEFT / RIGHT and F
--                   until it stops, real E out, walked to the case, 4 stars, E in,
--                   5 half way, the hideout; then "The end!" and the picker
--         vaultcar  control: the car driven over the case doesn't take it; your
--                   car left on the case: it's put down again
--         vaultunder  police cars put on the case: moved each time; vaultloose:
--                   nowhere to put it: its car on foot does
--         vaultfoot arrived on foot; vaultother: in another car; vaultfast: driven
--                   through too fast (control)
--         vaultlost it gets away; vaultbusted, vaultwasted: with the case
--         vaultshots  stood still on foot with 4 stars: shot at
--         save10    all done, the file read again: the picker
--         pick10    the picker through all ten, shots; the P pages
--         drive10   no staging, busts and shots on, the autopilot
--         busted_, wasted_, giveup_, level_, nowhere_ 9 and 10: missions2.lua

local F = {}

function F.add(MODE, t)
  local T, H, api, st, v, flat, carPos, line, msg = t.T, t.H, t.api, t.st, t.v, t.flat, t.carPos, t.line, t.msg
  local ok, wait, untilTrue, shot, said, key, hotText = t.ok, t.wait, t.untilTrue, t.shot, t.said, t.key, t.hotText
  local persist, quarry, chaser, P = t.persist, t.quarry, t.chaser, t.P
  local function stunts() return require("scripts/ModtownAutotest/stunts") end
  local function counters() return api().stunts().state().stats end

  -----------------------------------------------------------------------------
  -- 9
  -----------------------------------------------------------------------------
  local function aboard()
    local m = t.begin(9)
    ok(m.phase == "meet" and flat(carPos(), m.spot.walk) < 450, "the director waits %.0f m off, line '%s'", flat(carPos(), m.spot.walk), line())
    t.driveTo(m.spot, "director")
    if not untilTrue(12, function() return m.phase == "shoot" end) then
      -- (traffic can shove the car off while they walk to it: once more)
      T.log("not aboard: phase %s, %.1f m from the kerb, %.1f m/s, line '%s'", m.phase, flat(carPos(), m.spot.kerb), T.carSpeed(), line()); shot("9_notin")
      t.driveTo(m.spot, "director")
      untilTrue(12, function() return m.phase == "shoot" end)
    end
    ok(m.phase == "shoot", "aboard: %d points in %.0f s, the studio %.0f m off; message '%s'", m.goal, m.time, m.dest and flat(carPos(), m.dest.kerb) or -1, msg())
    wait(1.5); T.log("line: '%s', after the stars '%s'", line(), hotText()); shot("9_action")
    ok(#line() <= 30, "line 2 fits beside the small map (%d characters)", #line())
    return m
  end
  -- real near misses until fn()
  local function misses(m, goes, fn)
    for _ = 1, goes do
      if fn() then return true end
      local n, got = counters().misses, m.got
      stunts().convoy(2.7, 5)
      wait(0.5)
      T.log("convoy: %d near misses, %d points more; '%s', line '%s'", counters().misses - n, m.got - got, msg(), line())
    end
    return fn()
  end
  -- far: filmstudio, a studio "too far off" (over 100 m): another one
  function MODE.filmstudio() MODE.film(100) end
  function MODE.film(far)
    H.modCfg.bustTime = 999
    local m = aboard()
    m.left = 600  -- (the staging takes longer than the driving would)
    H.modCfg.missionFilmFar = far or H.modCfg.missionFilmFar
    local first = m.dest
    ok(misses(m, 4, function() return m.got > 0 end), "near misses: %d of %d; message '%s'", m.got, m.goal, msg())
    shot("9_points"); T.log("line: '%s', after the stars '%s'", line(), hotText())
    ok(misses(m, 12, function() return m.phase == "studio" end), "all %d points", m.goal)
    ok(said("That's a wrap! To the studio"), "said so")
    wait(1.5); T.log("line: '%s'", line()); shot("9_wrap")
    ok(not m.moving and (m.dest ~= first) == (far ~= nil or flat(carPos(), first.kerb) > H.modCfg.missionFilmFar), "%s studio, %.0f m off", m.dest == first and "the first" or "another", flat(carPos(), m.dest.kerb))
    api().raiseWanted("test"); wait(0.5)
    t.driveTo(m.dest, "studio"); wait(1.5)
    ok(st().m == m and said("Lose the cops first"), "at the studio with %d star(s): refused; after the stars '%s'", api().getWanted(), hotText())
    local cash = persist().cash()
    api().clearWanted(); wait(1)
    if st().m then t.driveTo(m.dest, "studio") end
    t.paid(9, cash)
    t.clean("done")
    ok(untilTrue(20, function() return said("mission 10, The last job") end), "then the hint for mission 10")
  end
  function MODE.filmjump()
    H.modCfg.bustTime = 999
    H.modCfg.missionFilmSpot = 5000  -- (the test's take-offs are never the same to the metre)
    local m = aboard()
    m.left = 600
    local function jump(up)
      m.got = 0
      local j, got = counters().jumps, 0
      -- (near misses on the way don't count here)
      H.modCfg.stuntNearGap = 0
      for _ = 1, 4 do
        if stunts().hop(up) and untilTrue(4, function() return counters().jumps > j end) then break end
      end
      key("up", "UP"); wait(0.5)
      ok(counters().jumps > j, "a jump of %s m", tostring(persist().data().best_jump))
      return m.got - got
    end
    H.modCfg.missionFilmLong = 100
    ok(jump(10) == 2, "shorter than missionFilmLong (100 here): 2 points; message '%s'", msg()); shot("9_jump")
    ok(jump(10) == 0 and said("We have that jump already"), "from the same place: nothing, '%s'", msg())
    m.jumps = {}
    H.modCfg.missionFilmLong = 1
    ok(jump(10) == 3, "a long one: 3")
  end
  function MODE.filmcrash()
    H.modCfg.bustTime = 999
    local m = aboard()
    H.placeOnOpenRoad(T); wait(0.5)
    local mt = Player.Car.Instance:GetMatrix()
    local p, b = mt:GetRow(3), mt:GetRow(2)
    local cop = AIMAP:Police(0)
    local sim = cop.Car.CarSim
    sim.ResetPosition, sim.ResetRotation = v(p.x - b.x * 35, p.y - b.y * 35 + 0.4, p.z - b.z * 35), math.atan(b.x, b.z)
    cop:Reset(); cop.ChasePlayers = false
    wait(0.5)
    key("down", "UP")
    local hit = untilTrue(8, function() return m.crashes end)
    key("up", "UP")
    ok(hit and st().m == m and m.phase == "shoot", "a crash: '%s', still on", msg())
    shot("9_crash")
  end
  function MODE.filmcar()
    H.modCfg.missionOutTime = 25
    local m = aboard()
    api().jobs.missions.spareCar("vpbug"); wait(1.5)
    ok(st().m == m and m.phase == "shoot", "in another car ('%s'): still on", tostring(api().getCarName()))
    t.outOfCar(); T.log("on foot: line '%s'", line()); shot("9_foot")
    key("tap", "E")
    ok(untilTrue(8, function() return not api().isOnFoot() end) and st().m == m, "out and in again: still on")
  end
  function MODE.filmout()
    H.modCfg.missionOutTime = 4
    aboard(); t.outOfCar()
    t.failed("left the car", 9); t.again(9)
  end
  function MODE.filmlate()
    local m = aboard()
    m.left = 3
    t.failed("too slow", 9); t.again(9)
  end
  function MODE.filmgone()
    H.modCfg.bustTime = 999
    local m = aboard()
    m.left = 600
    local n = counters().passes
    stunts().convoy(2.7, 0); wait(0.5)
    ok(counters().passes > n and m.got == 0, "control: %d standing cars passed: no points", counters().passes - n)
    key("tap", "M"); wait(0.5); key("tap", "M"); wait(1)
    ok(st().m == nil, "given up")
    local before = counters().misses
    for _ = 1, 4 do if counters().misses == before then stunts().convoy(2.7, 5); wait(0.5) end end
    ok(counters().misses > before and m.got == 0 and not said("Near miss! 1 of"), "near misses after it (%d): only the cash, '%s'", counters().misses - before, msg())
    t.clean("given up")
  end
  -- past moving cars on purpose with the autopilot; each(): every frame
  local GAP = 0.4
  local function showOff(m, limit, fn, vmax)
    t.pilot(m, "stunts", false, vmax or 26, limit, fn, function() H.pilot.daring(GAP) end)
  end
  function MODE.filmrate(secs, vmax)
    secs = secs or 240
    H.modCfg.bustTime = 999
    H.modCfg.missionFilmGoal = { default = 9999 }
    local m = aboard()
    m.left = secs
    local t0, marks, nextAt, faults = os.clock(), {}, 15, {}
    api().stunts().trace = function(kind, e) 
      if kind ~= "pass" then return end
      local k = e.fault or "paid"
      faults[k] = (faults[k] or 0) + 1
      local a = H.pilot.state()
      T.log("PASS %s gap %.2f at %.0f m/s, theirs %.0f, closing %.0f: %s; %s", e.key, e.gap, e.speed, e.theirs, e.closing, k,
            a.dared and os.clock() - a.dared.at < 1.5 and string.format("meant, wanted %.1f, was %.1f off the line", a.dared.off, a.lat or 0) or "not meant")
    end
    showOff(m, secs + 30, function()
      local s = os.clock() - t0
      if s >= nextAt then marks[#marks + 1] = string.format("%d", m.got); nextAt = nextAt + 15 end
      return m.left < 1
    end, vmax)
    local f = {}
    for k, n in pairs(faults) do f[#f + 1] = k .. " " .. n end
    ok(st().m == m, "RATE %d points in %d s (%d near misses, %d jumps, %d crashes), every 15 s: %s; passes: %s", m.got, secs, counters().misses, counters().jumps, m.crashes or 0,
       table.concat(marks, ", "), table.concat(f, ", "))
  end
  function MODE.drive9()
    local m, cash = t.begin(9), persist().cash()
    local t0 = os.clock()
    t.pilotTo(m, function() return m.spot.kerb end, "to the director", 25)
    if st().m == m then t.driveTo(m.spot, "director"); untilTrue(12, function() return m.phase == "shoot" end) end
    if st().m == m then showOff(m, m.time + 10, function() return m.phase == "studio" end) end
    T.log("RESULT filmed %d of %d, %.0f s left of %.0f, %d crashes", m.got, m.goal, m.left or -1, m.time, m.crashes or 0)
    if st().m == m then shot("9_filmed") end
    while st().m == m and flat(carPos(), m.dest.kerb) > 25 do
      if api().getWanted() > 0 then t.shake(m) end
      t.pilot(m, "to the studio", true, 18, 300, function() return flat(carPos(), m.dest.kerb) < 25 or api().getWanted() > 0 end)
    end
    if st().m == m then t.driveTo(m.dest, "studio") end
    untilTrue(4, function() return st().m == nil end)
    shot("9_driven")
    ok(st().last and st().last.why == "done", "mission 9 driven: %s, $%d, %.0f s in all", tostring(st().last and st().last.why), persist().cash() - cash, os.clock() - t0)
  end

  -----------------------------------------------------------------------------
  -- 10
  -----------------------------------------------------------------------------
  -- on foot with real UP + SPACE to at(), round what's in the way
  local function footTo(at, done, limit)
    key("down", "UP"); key("down", "SPACE")
    local from, since, side, till, tries = api().getPosition(), os.clock(), 1, 0, 0
    local s = untilTrue(limit, function()
      if done() then return true end
      local p, now, q = api().getPosition(), os.clock(), at()
      if flat(p, from) > 1.5 then from, since = p, now
      elseif now - since > 0.7 then tries = tries + 1; local k = 0.6 + 0.6 * tries; side, till, from, since = -side, now + k, p, now + k end
      api().setHeading(math.atan(q.x - p.x, q.z - p.z) + (now < till and side * 1.4 or 0))
    end)
    key("up", "UP"); key("up", "SPACE")
    return s
  end
  local function intoCar()
    for _ = 1, 4 do
      key("tap", "E")
      if untilTrue(5, function() return not api().isOnFoot() or st().m == nil end) then return not api().isOnFoot() end
      footTo(carPos, function() return flat(api().getPosition(), carPos()) < 2 end, 4)
    end
    return false
  end
  -- up to the stopped car, out, to the case, back in; false: the mission is over
  local function brake(m)
    key("down", "SPACE")
    local s = untilTrue(8, function() return m.shown and T.carSpeed() < 0.5 or st().m ~= m end)
    key("up", "SPACE")
    ok(s, "stopped; the case lies there, %.0f m off", flat(carPos(), m.at))
  end
  local function fetch(m)
    brake(m)
    local b, p = Player.Car:GetICS():GetMatrix():GetRow(2), carPos()
    if st().m == m and flat(p, m.at) > 15 and (m.at.x - p.x) * b.x + (m.at.z - p.z) * b.z < 0 then
      chaser().go(3)
      untilTrue(25, function() return st().m ~= m or flat(carPos(), m.at) < 11 end)
      chaser().halt()
    end
    T.log("%.0f m to the case, line '%s'", flat(carPos(), m.at), line()); shot("10_case")
    t.outOfCar()
    T.log("on foot: line '%s'", line())
    local seen = false
    local s = footTo(function() return m.at end, function()
      if not seen and flat(api().getPosition(), m.at) < 5 then seen = true; T.log("SHOT m2_10_near") end
      return m.phase == "run" or st().m ~= m
    end, 30)
    if not s then
      local q = api().getPosition()
      T.log("you at %.1f, %.1f, %.1f, health %.0f, down %s; the case at %.1f, %.1f, %.1f, its car at %.1f, %.1f", q.x, q.y, q.z, api().getHealth(), tostring(api().isDown()),
            m.at.x, m.at.y, m.at.z, quarry().pos().x, quarry().pos().z)
      shot("10_unreached")
    end
    ok(s, "the case: %s after %.1f s on foot, message '%s', %d stars", m.phase, s or -1, msg(), api().getWanted())
    if st().m ~= m then return false end
    T.log("after the stars '%s'", hotText()); shot("10_taken")
    footTo(carPos, function() return flat(api().getPosition(), carPos()) < 2.5 or st().m ~= m end, 12)
    return st().m == m and intoCar()
  end
  local function tenth()
    local m = t.begin(10)
    ok(m.phase == "find" and quarry().state() == "far", "a '%s' %.0f m off, line '%s'", tostring(m.label), quarry().dist(), line())
    return m
  end
  -- it's stopped, without the chase
  local function stopped()
    local m = tenth()
    chaser().behindIt(40); wait(0.5)
    for _ = 1, 12 do if m.phase ~= "case" then quarry().hit(); wait(0.2) end end
    ok(untilTrue(3, function() return m.phase == "case" end), "it's stopped")
    ok(untilTrue(8, function() return m.shown end), "the case lies %.1f m from the car's middle", flat(m.at, quarry().pos()))
    return m
  end
  local function take(m)
    t.outOfCar()
    api().placePed(v(m.at.x, m.at.y, m.at.z), 0)
    ok(untilTrue(5, function() return m.phase == "run" end), "the case taken, %d stars", api().getWanted())
  end
  function MODE.vault()
    H.modCfg.bustTime = 999
    local m = tenth()
    chaser().behindIt(85)
    ok(t.hunt(m, 120) and m.phase == "case", "it stopped (%s) after %.0f s; message '%s'", tostring(m.stoppedBy), m.chased or -1, msg())
    ok(fetch(m), "back in the car")
    ok(api().getWanted() == 4, "4 stars (%d)", api().getWanted())
    wait(4); T.log("%d cops after you, after the stars '%s'", (t.chasing()), hotText()); shot("10_run")
    ok(P().extras().drawn > 0, "the case was drawn (%d times)", P().extras().drawn)
    local cash = persist().cash()
    t.driveTo(m.dest, "hideout")
    ok(m.raised and m.starsAtEnd == 5, "5 stars on the way (%s)", tostring(m.starsAtEnd))
    t.paid(10, cash)
    ok(untilTrue(6, function() return api().getWanted() == 0 end), "the cops are called off")
    t.clean("done")
    ok(untilTrue(20, function() return said("The end! M: replay any mission") end), "then the end; '%s'", msg())
    shot("10_end")
    key("tap", "M"); wait(1)
    ok(st().m == nil and st().pick and st().pick.n == 1, "M: the picker, '%s'", msg())
  end
  function MODE.vaultcar()
    H.modCfg.bustTime = 999
    local m = stopped()
    local a = m.at
    local q = quarry().debug().q.car:GetICS():GetMatrix()
    local f = q:GetRow(2)
    local l = math.sqrt(f.x * f.x + f.z * f.z)
    H.CJ.placeCar(v(a.x, a.y, a.z), v(f.x / l, 0, f.z / l)); wait(0.3)
    T.log("your car on it: %.1f m from its middle", flat(carPos(), a))
    ok(not m.taken and m.phase == "case", "control: a car on it doesn't take it")
    ok(untilTrue(3, function() return flat(m.at, a) > 1 end), "put down again %.1f m off; line '%s'", flat(m.at, a), line())
    shot("10_moved")
    take(m)
  end
  function MODE.vaultunder()
    H.modCfg.bustTime = 999
    local m = stopped()
    for i = 0, 1 do
      local a = m.at
      local sim = AIMAP:Police(i).Car.CarSim
      sim.ResetPosition, sim.ResetRotation = v(a.x, a.y + 0.4, a.z), 0
      AIMAP:Police(i):Reset(); AIMAP:Police(i).ChasePlayers = false
      ok(untilTrue(4, function() return flat(m.at, a) > 1 end), "police car #%d on the case: put down again %.1f m off", i, flat(m.at, a))
    end
    shot("10_under")
    take(m)
  end
  function MODE.vaultloose()
    H.modCfg.bustTime = 999
    -- (getting out asks with directions: that still works)
    local W = require("scripts/ModtownMadness/world")
    local wet = W.wetSpot
    W.wetSpot = function(p, dirs, extra) if not dirs then return "a test" end return wet(p, dirs, extra) end
    local m = tenth()
    chaser().behindIt(40); wait(0.5)
    for _ = 1, 12 do if m.phase ~= "case" then quarry().hit(); wait(0.2) end end
    ok(untilTrue(8, function() return m.loose end) and not m.shown, "nowhere to put the case: line '%s'", line())
    t.outOfCar()
    local q = quarry().pos()
    api().placePed(v(q.x + 15, q.y, q.z), 0); wait(1)
    ok(m.phase == "case", "15 m off: not yet")
    api().placePed(v(q.x + 3, q.y, q.z), 0)
    ok(untilTrue(3, function() return m.phase == "run" end), "at its car on foot: you have it, %d stars", api().getWanted())
  end
  function MODE.vaultfoot()
    H.modCfg.bustTime = 1e6
    H.modCfg.copGuns = false
    local m = stopped(); take(m)
    local cash, w = persist().cash(), m.dest.walk
    api().placePed(v(w.x + m.dest.fwd.x * 32, w.y, w.z + m.dest.fwd.z * 32), 0); wait(1)
    ok(st().m == m and m.raised, "32 m off on foot: not yet; after the stars '%s'", hotText()); shot("10_foot")
    ok(footTo(function() return w end, function() return st().m ~= m end, 20), "walked in")
    t.paid(10, cash)
  end
  function MODE.vaultother()
    H.modCfg.bustTime = 999
    local m = stopped(); take(m)
    ok(intoCar(), "in the car")
    api().jobs.missions.spareCar("vpbug"); wait(1)
    ok(st().m == m, "in another car ('%s')", tostring(api().getCarName()))
    local cash = persist().cash()
    t.driveTo(m.dest, "hideout"); t.paid(10, cash)
  end
  -- control: through the hideout at 15 m/s, then slowly
  function MODE.vaultfast()
    H.modCfg.bustTime = 999
    local m = stopped(); take(m)
    ok(intoCar(), "in the car")
    local d = m.dest
    local lane, dir = H.CJ.approachLine({ pos = d.kerb, fwd = d.fwd, walk = d.walk })
    H.CJ.placeCar(lane - dir * 12, dir)
    Player.Car:GetICS().Velocity = v(dir.x * 15, 0, dir.z * 15)
    key("down", "UP")
    local near = 99
    untilTrue(1.0, function() near = math.min(near, flat(carPos(), d.kerb)) end)
    T.log("line '%s', after the stars '%s'", line(), hotText())
    key("up", "UP")
    ok(near < 15 and st().m == m, "control: past it (%.0f m) at %.0f m/s: not in", near, T.carSpeed())
    local cash = persist().cash()
    t.driveTo(d, "hideout"); t.paid(10, cash)
  end
  function MODE.vaultlost()
    local m = tenth()
    chaser().behindIt(45)
    key("down", "SPACE")
    ok(untilTrue(20, function() return m.phase == "chase" end), "it runs, you stand")
    t.failed("got away", 10, 90)
    key("up", "SPACE")
    t.again(10)
  end
  local function lostWith(kind)
    H.modCfg.bustTime = 999
    local m = stopped(); take(m)
    api().forceRespawn(kind)
    t.failed(kind, 10); t.again(10)
  end
  function MODE.vaultbusted() lostWith("busted") end
  function MODE.vaultwasted() lostWith("wasted") end
  function MODE.vaultshots()
    H.modCfg.bustTime = 1e6
    local m = stopped(); take(m)
    local h0 = api().getHealth()
    local s = untilTrue(120, function() return st().m ~= m end)
    local g = api().copguns().state()
    ok(s and st().last.why == "wasted" and g.foot > 0, "stood there with the case: %s after %.0f s, %d shots, %d hits (health %.0f before)", tostring(st().last.why), s or -1, g.shots, g.foot, h0)
    t.clean("after it")
  end
  function MODE.save10()
    H.modCfg.bustTime = 999
    os.remove(H.modCfg.saveFileTest); os.remove(H.modCfg.saveFileTest .. ".bak")
    persist().useFile()
    local m = stopped(); take(m)
    ok(intoCar(), "in the car")
    t.driveTo(m.dest, "hideout")
    untilTrue(4, function() return st().m == nil end)
    persist().useFile()
    ok(st().done == 10 and persist().cash() == H.modCfg.missionPay[10], "the file read again: %d done, cash $%d", st().done, persist().cash())
    api().clearWanted(); wait(4)
    key("tap", "M"); wait(0.7)
    ok(st().m == nil and st().pick and st().pick.n == 1, "M: the picker, '%s'", msg())
  end
  function MODE.pick10()
    persist().data().missions = 10
    H.CJ.setMap(1)
    for n = 1, 10 do
      key("tap", "M"); wait(0.7)
      ok(st().pick and st().pick.n == n and msg():find(st().pick.n .. " " .. t.Q().LIST[n].name, 1, true), "M shows %d: '%s' (%d characters)", n, msg(), #msg())
      if n >= 8 then shot("pick" .. n) end
    end
    wait(4); H.CJ.setMap(0)
    -- (9 again, half pay)
    for _ = 1, 10 do key("tap", "M"); wait(0.7) end
    wait(4.5)
    if st().m then key("tap", "M"); wait(0.5); key("tap", "M"); wait(1) end
    T.log("last picked: %s", tostring(st().last and st().last.n))
    H.CJ.setMap(1)
    key("tap", "P")
    ok(untilTrue(25, function() return said("Missions done 10") end), "the P page"); shot("page")
    wait(3)
  end
  -- 10 done: 10 again for half the pay, no "The end!" this time
  function MODE.again10()
    H.modCfg.bustTime = 999
    persist().data().missions = 10
    for _ = 1, 10 do key("tap", "M"); wait(0.7) end
    ok(untilTrue(6, function() return st().m end) and st().m.n == 10, "10 starts")
    local m = st().m
    chaser().behindIt(40); wait(0.5)
    for _ = 1, 12 do if m.phase ~= "case" then quarry().hit(); wait(0.2) end end
    ok(untilTrue(8, function() return m.shown end), "the case lies there")
    take(m); ok(intoCar(), "in the car")
    local cash = persist().cash()
    t.driveTo(m.dest, "hideout"); untilTrue(4, function() return st().m == nil end)
    ok(st().last.why == "done" and persist().cash() - cash == 10000 and st().done == 10, "again pays $%d, %d done", persist().cash() - cash, st().done)
    ok(untilTrue(20, function() return said("play a mission again") end) and not said("The end!"), "the usual hint")
  end
  function MODE.drive10()
    local m, cash = t.begin(10), persist().cash()
    local t0 = os.clock()
    t.pilotTo(m, function() return quarry().pos() or carPos() end, "to the courier", 58, 26)
    if st().m == m then t.hunt(m, 120) end
    local chased = os.clock() - t0
    if st().m == m and m.phase == "case" then
      fetch(m)
    end
    local t1 = os.clock()
    if st().m == m then
      t.pilot(m, "to the hideout", true, function()
        local d = flat(carPos(), m.dest.kerb)
        return d < 30 and 4 or d < 70 and 9 or 24
      end, 240, function() return false end)
    end
    untilTrue(4, function() return st().m == nil end)
    shot("10_driven")
    local g = api().copguns().state()
    ok(st().last and st().last.why == "done", "mission 10 driven: %s (%s), $%d, %.0f s to the stop, %.0f s with the case, raised %s, %s stars at the end, %d shots at you, %d hits",
       tostring(st().last and st().last.why), tostring(st().last and st().last.phase), persist().cash() - cash, chased, os.clock() - t1, tostring(m.raised), tostring(m.starsAtEnd), g.shots, g.hits)
  end
end

return F
