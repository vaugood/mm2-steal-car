-- Modtown Madness 2 autotest: missions 6 to 10 (missions2.lua), the review's
-- modes: every phase of each, however it ends there. They go into
-- mission2's (missions2.lua here), with its helpers. The phases are reached
-- by staging (put there, hits and wrecks handed out), M and E are real:
--
--   mission2 to=<mode> [city=london]
--         phases_<n>     every phase of mission n: line 2 and what's after the
--                        stars fit with and without the small map, M M gives up,
--                        nothing left behind, M starts it again
--         endat_<n>-<k>  the level ends in phase k of mission n; the next level is as new
--         waterat_<n>-<k>  out of the car in phase k and into the bay (sf): it fails, M again
--         offat_<n>-<k>  the missions switched off in phase k: nothing left behind
--         mmessages      M M M: nothing old comes back on line 1
--         looseram       6 with cfg=gun:false: rammed to a stop with real keys
--         courier        E at the courier's stopped car, yours far away
--         dutyafter      (car=vpcop) a police call after a mission and the other way round
--         above          (sf) 7's line at the foot of the wall below a case says so
--         resetjump      the mod's onReset (a restart of the race or level) in the middle of a jump or dive: E still works

local F = {}

function F.add(MODE, t)
  local T, H, api, st, v, flat, carPos, line, msg = t.T, t.H, t.api, t.st, t.v, t.flat, t.carPos, t.line, t.msg
  local ok, wait, untilTrue, shot, said, key, hotText = t.ok, t.wait, t.untilTrue, t.shot, t.said, t.key, t.hotText
  local persist, quarry, chaser = t.persist, t.quarry, t.chaser

  local function hits(m, phase)
    for _ = 1, 14 do if m.phase == "chase" or m.phase == "find" then quarry().hit(); wait(0.1) end end
    ok(untilTrue(4, function() return m.phase == phase end), "it's stopped (%s)", m.phase)
  end
  local function run(m)
    ok(untilTrue(20, function() return m.phase == "chase" end), "it runs")
  end
  local function onFootAt(p)
    t.outOfCar(); api().placePed(v(p.x, p.y, p.z), 0)
  end
  local function wreckOne(m)
    local left = m.left
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and not cop.IsDamagedOut and not m.counted[i] then
        m.yours[i] = "shot"
        cop.Car.CarDamage:AddDamage(cop.Car.CarDamage.MaxDamage * 1.1)
        ok(untilTrue(2, function() return m.left < left or m.phase ~= "wreck" end), "one wrecked")
        return
      end
    end
  end
  local function chaseIt(m) if m.phase == "find" then chaser().behindIt(45) end run(m) end
  local function case(m)
    local got = m.got
    onFootAt(m.case.at)
    ok(untilTrue(3, function() return m.got > got end), "case %d", m.got)
  end
  -- how to get into each phase from the one before
  local STEPS = {
    [6] = { { "find" }, { "chase", chaseIt }, { "bag", function(m) hits(m, "bag") end },
            { "run", function(m) 
                onFootAt(v(m.at.x + 2.5, m.at.y, m.at.z))
                -- (shot on a hill it may roll on a little: put beside it again)
                local s = untilTrue(1, function() return m.phase == "run" end)
                for _ = 1, 8 do
                  if not s then onFootAt(v(m.at.x + 2.5, m.at.y, m.at.z)); s = untilTrue(1, function() return m.phase == "run" end) end
                end
                local p, q = api().getPosition(), quarry().pos()
                ok(s, "the bag after %.1f s (you %s, the car %s, planned %s, down %s)", s or -1, T.vecStr(p), q and T.vecStr(q) or "-", tostring(m.next), tostring(api().isDown()))
              end } },
    [7] = { { "cases" }, { "cases", case }, { "cases", function(m) case(m) end } },
    [8] = { { "wreck" }, { "wreck", wreckOne }, { "lose", function(m) wreckOne(m); wreckOne(m); untilTrue(2, function() return m.phase == "lose" end) end } },
    [9] = { { "meet" }, { "boarding", function(m) t.driveTo(m.spot, "director"); untilTrue(4, function() return m.phase ~= "meet" end) end },
            { "shoot", function(m) untilTrue(12, function() return m.phase == "shoot" end) end },
            { "studio", function(m) m.got = m.goal; untilTrue(2, function() return m.phase == "studio" end) end } },
    [10] = { { "find" }, { "chase", chaseIt }, { "case", function(m) hits(m, "case"); untilTrue(8, function() return m.shown end) end },
             { "run", function(m) onFootAt(m.at); ok(untilTrue(6, function() return m.phase == "run" end), "the case taken") end } },
  }
  local function start(n)
    if api().getWanted() > 0 then api().clearWanted(); wait(0.5) end
    persist().data().missions = n - 1
    if api().isOnFoot() then
      H.CJ.placeCar(v(api().getPosition().x + 2.6, api().getPosition().y + 0.4, api().getPosition().z), v(0, 0, 1)); wait(0.8)
      key("tap", "E"); untilTrue(6, function() return not api().isOnFoot() end)
    end
    H.placeOnOpenRoad(T); wait(1)
    return t.tapM(n)
  end
  -- mission n in its phase k
  local function upTo(n, k)
    H.modCfg.bustTime, H.modCfg.copGuns = 1e6, false
    local m = start(n)
    for i = 2, k do STEPS[n][i][2](m) end
    ok(st().m == m and m.phase == STEPS[n][k][1], "mission %d in phase %d (%s)", n, k, m.phase)
    return m
  end
  local function fits(what)
    for _, map in ipairs({ 1, 0 }) do
      H.CJ.setMap(map); wait(0.7)
      local max, room = map == 1 and 30 or 40, map == 1 and 23 or 26
      local l, h = api().getWanted() == 0 and line() or "", hotText()
      ok(#l <= max and #h <= room and h ~= "nil" and h ~= "", "%s, map %d: '%s' (%d), after the stars '%s' (%d)", what, map, l, #l, h, #h)
    end
  end
  local function kept() local k = 0; for _, e in ipairs(api().jobs.missions and require("scripts/ModtownMadness/quarry").debug().olds or {}) do if e.entry and e.entry.keep and e.done then k = k + 1 end end return k end

  function MODE.phases(n)
    for k = 1, #STEPS[n] do
      local m = upTo(n, k)
      local name = string.format("mission %d, phase %d (%s)", n, k, m.phase)
      fits(name .. (api().isOnFoot() and " on foot" or " in the car"))
      ok(t.Q().mapTarget() or m.phase == "lose", "a place on the map")
      shot(n .. "_phase" .. k)
      key("tap", "M"); wait(0.6); key("tap", "M"); wait(0.6)
      ok(st().m == nil and st().last.why == "given up" and st().done == n - 1, "%s: given up, '%s'", name, msg())
      t.clean(name); ok(kept() == 0, "no car kept")
    end
  end
  function MODE.endat(n, k)
    if t.secondLevel() then
      persist().data().missions = n - 1
      t.tapM(n); wait(2); T.log("line '%s'", line())
      return
    end
    upTo(n, k); shot("endat")
    t.endLevel()
  end
  function MODE.waterat(n, k)
    local m = upTo(n, k)
    H.modCfg.missionOutTime = 60
    t.outOfCar()
    api().placePed(v(-665, 0.2, -800), math.atan(-0.88, 0.48)); wait(0.5)
    key("down", "UP")
    local s = untilTrue(25, function() return api().respawnPending() end)
    key("up", "UP")
    ok(s, "in the bay after %.0f s: %s", s or -1, tostring(api().respawnPending()))
    shot("water")
    t.failed("wasted", n); t.again(n)
    ok(m ~= st().m, "a new one")
  end
  function MODE.offat(n, k)
    upTo(n, k)
    H.modCfg.missions = false; wait(1)
    ok(st().m == nil, "switched off: %s, line '%s'", tostring(st().last.why), line())
    t.clean("off")
    H.modCfg.missions = true
    if api().getWanted() > 0 then api().clearWanted() end
    wait(1); t.tapM(n)
  end
  function MODE.mmessages()
    persist().data().missions = 5
    t.tapM(6); wait(3)
    local function from(i) return table.concat(t.seen, " | ", i) end
    local a = #t.seen + 1
    key("tap", "M"); wait(0.5); key("tap", "M"); wait(5)
    ok(from(a):find("Mission given up") and not from(a):find("given up.*again: give up"), "M M: '%s'", from(a))
    local b = #t.seen + 1
    t.tapM(6); wait(2); key("tap", "M"); wait(0.4); key("tap", "M"); wait(0.4); key("tap", "M"); wait(6)
    ok(st().m and not from(b):find("given up.*again: give up") and not from(b):find("given up.*Mission 6.*given up"), "M M M at once: '%s'", from(b))
  end
  function MODE.looseram()
    H.modCfg.bustTime = 999
    local m = start(6)
    chaser().behindIt(40)
    chaser().go(12)
    local s = untilTrue(120, function() return m.phase == "bag" or st().m ~= m end)
    chaser().halt()
    T.log("%d rams, %d hits; line '%s'", quarry().debug().stats.rams, quarry().debug().stats.hits, line())
    ok(m.phase == "bag" and quarry().debug().stats.hits == 0, "stopped without the gun after %.0f s: %s", s or -1, tostring(m.stoppedBy))
    shot("6_rammed")
  end
  function MODE.courier()
    local m = upTo(10, 3)
    local q = quarry().pos()
    t.outOfCar()
    local home = carPos()
    H.CJ.placeCar(v(home.x + 200, home.y, home.z), v(0, 0, 1)); wait(0.5)
    local s = quarry().car().CarSim.Size
    local r = quarry().car():GetICS():GetMatrix():GetRow(0)
    local side = (m.at.x - q.x) * r.x + (m.at.z - q.z) * r.z > 0 and -1 or 1  -- (not where the case is)
    api().placePed(v(q.x + r.x * side * (s.x / 2 + 0.8), q.y, q.z + r.z * side * (s.x / 2 + 0.8)), 0); wait(0.5)
    local name = api().getCarName()
    key("tap", "E"); wait(4)
    T.log("E at its door: on foot %s, car '%s' (was '%s'), message '%s', phase %s", tostring(api().isOnFoot()), tostring(api().getCarName()), tostring(name), msg(), m.phase)
    shot("10_door")
    ok(st().m == m and not st().err and not quarry().debug().err, "nothing broken")
    if api().isOnFoot() then
      api().placePed(m.at, 0)
      ok(untilTrue(5, function() return m.phase == "run" end), "the case")
      api().placePed(v(q.x + r.x * side * (s.x / 2 + 0.8), q.y, q.z + r.z * side * (s.x / 2 + 0.8)), 0); wait(0.5)
      key("tap", "E")
      ok(untilTrue(8, function() return not api().isOnFoot() end), "then its car is yours: '%s'", tostring(api().getCarName()))
      wait(2); ok(st().m == m, "still on, %.2f damaged", Player.Car.CarDamage.DamageAmount / Player.Car.CarDamage.MaxDamage)
    end
  end
  function MODE.dutyafter()
    local pol = require("scripts/ModtownMadness/police")
    local function call(what) ok(untilTrue(30, function() return pol.state().call end), "%s: a call, line '%s'", what, line()) end
    upTo(6, 2)
    key("tap", "G"); wait(3)
    ok(not pol.active(), "no police work during a mission")
    key("tap", "M"); wait(0.6); key("tap", "M"); wait(0.6)
    ok(st().m == nil, "given up"); call("right after a mission")
    local cash = persist().cash()
    ok(untilTrue(20, function() return quarry().state() ~= "none" end), "the suspect")
    chaser().behindIt(45)
    for _ = 1, 14 do if pol.state().call then quarry().hit(); wait(0.1) end end
    ok(untilTrue(3, function() return persist().cash() > cash end), "stopped: $%d; '%s'", persist().cash() - cash, msg())
    for _, n in ipairs({ 10, 7, 8, 9 }) do
      call("before mission " .. n)
      persist().data().missions = n - 1
      local m = t.tapM(n); wait(2)
      ok(not pol.active() and st().m == m and (quarry().state() ~= "none") == (n == 10), "mission %d: off duty, quarry %s, line '%s'", n, quarry().state(), line())
      key("tap", "M"); wait(0.6); key("tap", "M"); wait(0.6)
    end
    call("and after them")
  end
  -- (sf only: the terrace's wall is 4 m high)
  function MODE.above()
    persist().data().missions = 6
    local m = t.tapM(7)
    m.case.at, m.case.walk = v(-372.0, 69.82, -445.5), 62
    t.outOfCar()
    local function at(p, what)
      api().placePed(p, math.atan(m.case.at.x - p.x, m.case.at.z - p.z)); wait(1.2)
      local q = api().getPosition()
      T.log("%s: you at %s, line '%s'", what, T.vecStr(q), line())
      return line()
    end
    H.CJ.setMap(1)
    local below = at(v(-370.0, 66.1, -438.8), "at the foot of the wall")
    shot("7_above")
    local level = at(v(-372.0, 69.9, -449.5), "beside it")
    ok(m.got > 0 or not level:find("above"), "control: on its level nothing about above")
    ok(below:find("above") and #below <= 30, "the foot of the wall: '%s' (%d)", below, #below)
  end
  function MODE.resetjump()
    for _, k in ipairs({ "LSHIFT", "LCTRL" }) do
      t.outOfCar()
      key("tap", k)
      ok(untilTrue(2, function() return api().isInAir() or api().isDown() end), "%s: in the air or down", k)
      T.log("the mod's onReset (what the game's restart calls)"); modsystem.getMod("modtownmadness").onReset(); wait(1)
      ok(not api().isOnFoot(), "the reset puts you in the car")
      key("tap", "E")
      ok(untilTrue(6, function() return api().isOnFoot() end), "E gets you out")
      wait(1.5); key("tap", "E")
      ok(untilTrue(6, function() return not api().isOnFoot() end), "and in"); wait(1.5)
    end
  end
end

return F
