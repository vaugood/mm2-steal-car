-- the fixes after the play-test of 0.3.19's four new features together
-- (docs/testing.md, `nextfix`): nextfix to=<mode>
--   chord        E with jump / dive in one frame, at your car and at a
--                traffic car: in, and E gets you out again; then jump and
--                dive by themselves still work
--   health       on foot, 5 stars, firing: your health is on screen all the
--                while you're hurt, WASTED at once
--                (cfg=healthByStars:false: the control, FAILs)
--   healthjob    the same in a mission with the small map on: the way there
--                and your health take turns
--   wasted       shot down with a crime's message just up: WASTED at once
--   shotup       mission 2: the cops' shots don't count, your crashes do
--   suspectfoot  out of the police car beside the suspect: shot on foot,
--                paid; back in and G: the row goes on
--                (cfg=policeFootTime:0: the control, FAILs)
--   suspectcar   the car you shot to a stop, taken: damaged
--                (cfg=quarryHurtLeft:0: the control, FAILs)
--   pages        P with big numbers, without and with the small map, and a
--                message in between: every page fits and is seen
--   costab       a 5-star chase, the four features on and off in turn every
--                3 s: frame and Lua times (costaa: "off" does nothing)
local F = { said = {} }
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function Q() return api().quarry() end
local function P() return require("scripts/ModtownMadness/police") end
local function gun() return api().gun().state() end
local function cg() return api().copguns().state() end
local function persist() return api().persist end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function check(c, fmt, ...) T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...) return c end
local function need(c, fmt, ...) if not check(c, fmt, ...) then error("stop", 0) end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do if fn() then return os.clock() - t end coroutine.yield() end
end
local function shot(n) T.log("SHOT nf_%s", n); wait(0.45) end
local function share() local d = Player.Car.CarDamage; return d.DamageAmount / d.MaxDamage end
local function line2() local j = api().jobs.state(); return tostring(j and j.line) end
local function line1() local c = api().hudLine().cur; return c and c.up and c.text or "" end
local function stars(n) for _ = 1, 8 do if api().getWanted() < n then api().raiseWanted("test") end end end
local function chasing()
  local n, pos = 0, {}
  for i = 0, AIMAP.NumPolice - 1 do
    local c = AIMAP:Police(i)
    if c and c.Car and c.InPursuit then n = n + 1; pos[#pos + 1] = c.Car.Instance:GetMatrix():GetRow(3) end
  end
  return n, pos
end
local function copBehind(m0, k)
  local cop = AIMAP:Police(0)
  local sim = cop.Car.CarSim
  local p, b = m0:GetRow(3), m0:GetRow(2)
  sim.ResetPosition = v(p.x + b.x * k, p.y + b.y * k + 0.3, p.z + b.z * k)
  sim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  return cop
end


local MODE = {}

-------------------------------------------------------------------------------
local function beside(car, k)
  local m = car.Instance:GetMatrix()
  local p, r = m:GetRow(3), m:GetRow(0)
  api().placePed(v(p.x - r.x * k, p.y, p.z - r.z * k), math.atan(r.x, r.z)); wait(0.8)
end
local function outWithE(what)
  local n = 0
  for i = 1, 4 do
    n = i
    T.log("KEYS tap E"); wait(3)
    if api().isOnFoot() then break end
  end
  check(api().isOnFoot() and n == 1, "%s: E gets you out: %s after %d press(es)", what, tostring(api().isOnFoot()), n)
  if not api().isOnFoot() then api().forceRespawn("busted"); wait(9) end
end
-- (the jump key a frame before E: E is refused in the air; tried again)
local function chord(k2)
  local inCar
  for _ = 1, 4 do
    beside(Player.Car, 1.8)
    if k2 then T.log("KEYS down %s", k2) end
    T.log("KEYS down E"); wait(0.15)
    T.log("KEYS release"); wait(4)
    inCar = not api().isOnFoot()
    if inCar then break end
    T.log("  (%s first: E refused)", tostring(k2))
  end
  if not check(inCar, "%s + E at your car: in it", tostring(k2)) then return end
  check(not api().isInAir() and not api().isDown(), "  not in the air (%s) or down (%s) in there", tostring(api().isInAir()), tostring(api().isDown()))
  outWithE(tostring(k2) .. " + E")
end
function MODE.chord()
  H.modCfg.hitMinSpeed = 1e6
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot(), "on foot")
  for _, k in ipairs({ "none", "LSHIFT", "LCTRL", "LSHIFT", "LCTRL" }) do chord(k ~= "none" and k or nil) end
  -- alone they still work
  local m = Player.Car.Instance:GetMatrix()
  local p, r = m:GetRow(3), m:GetRow(0)
  api().placePed(v(p.x - r.x * 3.5, p.y, p.z - r.z * 3.5), math.atan(m:GetRow(2).x, m:GetRow(2).z)); wait(1)
  T.log("KEYS tap LSHIFT"); local a = untilTrue(1, function() return api().isInAir() end)
  check(a, "Left Shift alone: a jump"); wait(2)
  T.log("KEYS tap LCTRL"); a = untilTrue(1, function() return api().isDown() end)
  check(a, "Left Ctrl alone: a dive"); shot("dive"); wait(4)
  -- E refused (no car in reach) with a jump: the jump still counts
  api().placePed(v(p.x - r.x * 9, p.y, p.z - r.z * 9), 0); wait(1)
  T.log("KEYS down E"); T.log("KEYS down LSHIFT"); a = untilTrue(1, function() return api().isInAir() end); T.log("KEYS release")
  check(a, "E with no car in reach + Left Shift: a jump"); wait(2.5)
  -- a traffic car, standing
  local got = false
  for _ = 1, 20 do
    local best, bd
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local c = AIMAP:Vehicle(i)
      if c and c.Instance and c.Instance.Flags ~= 0 then
        local d = c:GetMatrix():GetRow(3):Dist(api().getPosition())
        if d > 12 and d < 200 and (not bd or d < bd) then best, bd = c, d end
      end
    end
    if best then
      local t = os.clock()
      while os.clock() - t < 1.2 do pcall(function() best:SetSpeedCap(0) end) coroutine.yield() end
      local q = best:GetMatrix(); local a1, b1 = q:GetRow(3), q:GetRow(0)
      api().placePed(v(a1.x - b1.x * 2.0, a1.y, a1.z - b1.z * 2.0), math.atan(b1.x, b1.z)); wait(0.1)
      T.log("KEYS down LSHIFT"); T.log("KEYS down E"); wait(0.15); T.log("KEYS release")
      got = untilTrue(5, function() return not api().isOnFoot() end)
      if got then break end
    end
    wait(0.5)
  end
  if check(got, "LSHIFT + E at a traffic car: in it") then
    api().clearWanted(); wait(1.5)
    T.log("KEYS down SPACE"); wait(1.5); T.log("KEYS up SPACE")
    outWithE("carjack with LSHIFT")
  end
end

-------------------------------------------------------------------------------
function MODE.health()
  H.modCfg.bustTime = 1e6
  copBehind(Player.Car.Instance:GetMatrix(), 25)
  stars(5)
  AIMAP:Police(0).ChasePlayers = true
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot(), "on foot, %d stars", api().getWanted())
  api().setHealth(60)  -- (the end sooner)
  T.log("KEYS tap F"); wait(0.6)
  T.log("KEYS down F")
  local t0, last, gone, hidden, longest, seen, all, n = os.clock(), os.clock(), nil, 0, 0, 0, 0, 0
  untilTrue(150, function()
    if api().respawnPending() then gone = os.clock() return true end
    local now = os.clock()
    local want = tostring(math.floor(api().getHealth() + 0.5))
    local on = line1():find("ealth " .. want .. "$") or tostring(api().wantedInfo().hud):find("ealth " .. want .. "$")
    all = all + now - last
    if on then seen, hidden = seen + now - last, 0 else hidden = hidden + now - last; longest = math.max(longest, hidden) end
    last = now
    if now - t0 > 6 + n * 12 and n < 3 then n = n + 1; T.log("  %.0f s: health %s, l1 '%s' l2 '%s'", now - t0, want, line1(), tostring(api().wantedInfo().hud)); T.log("SHOT nf_health%d", n) end
  end)
  T.log("KEYS up F")
  need(gone, "shot down after %.0f s", (gone or 0) - t0)
  local at = untilTrue(4, function() for _, x in ipairs(F.said) do if x.text == "WASTED" then return true end end end)
  local when; for _, x in ipairs(F.said) do if x.text == "WASTED" then when = x.t break end end
  shot("wasted")
  check(all > 0 and longest < 1, "your health was on screen %.0f %% of %.0f s, hidden %.1f s at most (%d shots, %d crimes)", seen / all * 100, all, longest, gun().shots, #api().crimes())
  check(at and when - gone < 0.2, "WASTED %.2f s after you went down", at and when - gone or -1)
  untilTrue(15, function() return not api().respawnPending() end); wait(1)
  check(api().getHealth() == H.modCfg.maxHealth and not line2():find("ealth"), "back: health %.0f, l1 '%s' l2 '%s'", api().getHealth(), line1(), line2())
  shot("back")
end

-- the small map on, in a mission: the way there after the stars, your health in its place just after a hit
function MODE.healthjob()
  H.modCfg.bustTime = 1e6
  H.CJ.setMap(1)
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot(), "on foot")
  local function hud() return tostring(api().wantedInfo().hud) end
  copBehind(Player.Car.Instance:GetMatrix(), 25)
  T.log("KEYS tap M"); wait(1)
  need(api().jobs.missions.active(), "a mission: '%s'", line1())
  stars(4); AIMAP:Police(0).ChasePlayers = true
  api().setHealth(64); wait(1)
  check(hud():find("passenger") and #hud() <= 30, "hurt a while ago: '%s'", hud()); shot("hj_job")
  local s = untilTrue(60, function() return hud():find("Health") end)
  check(s and #hud() <= 30, "hit: '%s' (health %.0f)", hud(), api().getHealth()); wait(0.6); shot("hj_hit")
  s = untilTrue(6, function() return hud():find("passenger") end)
  check(s, "and back after %.1f s: '%s'", s or -1, hud())
  api().jobs.missions.respawning("busted"); wait(0.3)
  check(hud():find("Health"), "no mission: '%s'", hud()); shot("hj_none")
  H.CJ.setMap(0)
end

-- shot down with a crime's message fresh on line 1 all the time (the worst case)
function MODE.wasted()
  H.modCfg.bustTime = 1e6
  copBehind(Player.Car.Instance:GetMatrix(), 25)
  stars(5)
  AIMAP:Police(0).ChasePlayers = true
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot(), "on foot, %d stars", api().getWanted())
  api().setHealth(2)
  local n, last = 0, 0
  local s = untilTrue(90, function()
    if api().respawnPending() then return true end
    if os.clock() - last > 0.4 then n, last = n + 1, os.clock(); api().hudMessage(n % 2 == 0 and "Shots fired!" or "Shot at a cop!", 2.0, "event", "wanted") end
  end)
  need(s, "shot down after %.0f s", s or -1)
  local t = os.clock()
  wait(0.15)
  check(line1() == "WASTED", "0.15 s later line 1 says '%s'", line1())
  T.log("SHOT nf_wasted_now")
  local at = untilTrue(4, function() return line1() == "WASTED" end)
  T.log("WASTED up %.2f s after", os.clock() - t); wait(1)
  local again = 0
  untilTrue(8, function() local l = line1(); if l == "Shots fired!" or l == "Shot at a cop!" then again = again + 1 end return not api().respawnPending() end)
  check(at and again == 0, "no crime's message after it (%d frames)", again)
end

-------------------------------------------------------------------------------
function MODE.shotup()
  persist().data().missions = 1
  T.log("KEYS tap M"); wait(3)
  local m = api().jobs.missions.state().m
  need(m and m.n == 2, "mission 2: '%s'", line2())
  local e = m.car
  T.log("KEYS tap E"); wait(3)
  local g = e.car:GetICS():GetMatrix(); local p, r = g:GetRow(3), g:GetRow(0)
  for _, side in ipairs({ -1, 1 }) do
    if api().isOnFoot() then
      api().placePed(v(p.x + r.x * side * 1.9, p.y, p.z + r.z * side * 1.9), math.atan(-r.x * side, -r.z * side)); wait(1)
      T.log("KEYS tap E"); wait(4)
    end
  end
  need(m.phase == "deliver", "in the marked car: '%s'", line2())
  H.modCfg.bustTime = 1e6
  H.placeOnOpenRoad(T); wait(1)
  copBehind(Player.Car.Instance:GetMatrix(), 15)
  stars(4); AIMAP:Police(0).ChasePlayers = true
  -- 0.3 of a wreck failed it
  local s = untilTrue(100, function() return cg().car > 0.33 or not api().jobs.missions.active() end)
  T.log("after %s s: %d hits of %d shots, %.2f damage of theirs, car %.2f, condition %.2f", tostring(s), cg().hits, cg().shots, cg().car, share(), m.cond)
  shot("shotup")
  need(api().jobs.missions.active() and cg().car > 0.33, "still on with %.2f shot out of it: '%s' l2 '%s'", cg().car, line1(), tostring(api().wantedInfo().hud))
  -- (the cars that came to shoot bump it too)
  local hurt = math.max(0, share() - cg().car)
  check(math.abs(m.cond - (1 - hurt / 0.3)) < 0.03, "condition %.2f: what the shots didn't do, %.2f", m.cond, hurt)
  H.modCfg.copGuns = false
  local c0, d = m.cond, Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * 0.09); wait(0.5)
  check(not api().jobs.missions.active() or math.abs(c0 - m.cond - 0.3) < 0.1, "a crash (0.09) still counts: %.2f -> %.2f", c0, m.cond)
  -- out and in again (E): as it was
  api().clearWanted(); wait(1)
  local c1 = m.cond
  T.log("KEYS down SPACE"); wait(1.5); T.log("KEYS up SPACE")
  T.log("KEYS tap E"); wait(3)
  local out = api().isOnFoot()
  if out then beside(Player.Car, 1.8); T.log("KEYS tap E"); wait(3.5) end
  need(out and m.inIt, "out (%s) and in it again (%s)", tostring(out), tostring(m.inIt))
  check(math.abs(m.cond - c1) < 0.12, "  as it was: %.2f -> %.2f", c1, m.cond)
  d = Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * 0.31); wait(0.5)
  local l = api().jobs.missions.state().last
  check(not api().jobs.missions.active() and l and l.why == "smashed up", "0.31 more: failed (%s) '%s'", tostring(l and l.why), line1())
  shot("smashed")
end

-------------------------------------------------------------------------------
local function call()
  T.log("KEYS tap G"); wait(0.5)
  local s = untilTrue(25, function() return P().state().call end)
  need(s, "a call: %s", line1())
end
local function putBehind(back)
  Q().flee("the test")
  wait(3)
  H.modCfg.quarrySpeed, H.modCfg.quarryEaseSpeed = 0, 0
  untilTrue(10, function() return Q().speed() < 1 end)
  local m = Q().matrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  H.CJ.placeCar(v(p.x + b.x * back, p.y + 0.3, p.z + b.z * back), v(-b.x, 0, -b.z))
end

function MODE.suspectfoot()
  call(); putBehind(14); wait(1.0)
  H.modCfg.quarryBoxTime, H.modCfg.quarryWedged = 60, 60
  local c0 = persist().cash()
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot(), "on foot, %.0f m from the suspect", Q().dist() or -1)
  need(P().state().call and Q().state() ~= "none", "the call is still on")
  local q, me = Q().pos(), api().getPosition()
  api().setHeading(math.atan(q.x - me.x, q.z - me.z)); wait(0.3)
  T.log("l1 '%s' l2 '%s'", line1(), line2())
  shot("sf_out")
  T.log("KEYS tap F"); wait(0.6)
  local t = gun().target
  check(t and t.kind == "quarry", "the gun is on the suspect (%s)", tostring(t and t.kind))
  T.log("KEYS down F")
  local s = untilTrue(10, function() return P().state().stats.stopped > 0 end)
  T.log("KEYS up F"); wait(0.3)
  check(s and persist().cash() > c0, "stopped on foot after %.1f s, %d shots: cash %d -> %d, stars %d, '%s'", s or -1, gun().shots, c0, persist().cash(), api().getWanted(), line1())
  shot("sf_got")
  wait(3)
  beside(Player.Car, 1.8)
  T.log("KEYS tap E"); wait(3)
  T.log("KEYS tap G"); wait(1)
  check(not api().isOnFoot() and P().active() and P().state().row == 1, "back in, G: on duty, %d in a row; l2 '%s'", P().state().row, line2())
  s = untilTrue(25, function() return P().state().call end)
  check(s, "the next call after %.0f s, pays %s: '%s'", s or -1, tostring(s and P().state().call.pay), line1())
  -- out again, the suspect far off: dropped, as before
  T.log("KEYS down SPACE"); wait(1.5); T.log("KEYS up SPACE")
  T.log("%.0f m off", Q().dist() or -1)
  T.log("KEYS tap E"); wait(1.5)
  check(api().isOnFoot() and not P().active(), "out far from the suspect: off duty, '%s'", line1())
end
-- out beside it and nothing done: dropped after policeFootTime s
function MODE.suspectwait()
  H.modCfg.policeFootTime = 6
  call(); putBehind(14); wait(1.0)
  H.modCfg.quarryBoxTime, H.modCfg.quarryWedged = 60, 60
  T.log("KEYS tap E"); wait(3)
  need(api().isOnFoot() and P().active(), "on foot, the call still on: '%s'", line2())
  local s = untilTrue(10, function() return not P().active() end)
  check(s and Q().state() == "none", "dropped %.1f s later: '%s' l2 '%s'", s or -1, line1(), line2())
end
function MODE.suspectcar()
  call(); putBehind(14); wait(0.5)
  T.log("KEYS tap F"); wait(0.5); T.log("KEYS down F")
  local s = untilTrue(12, function() return P().state().stats.stopped > 0 end)
  T.log("KEYS up F")
  need(s, "stopped after %.1f s: '%s'", s or -1, line1())
  local list = api().getParkedCars()
  local e = list[#list]
  T.log("KEYS tap E"); wait(3)
  local m = e.car:GetICS():GetMatrix()
  local p, r = m:GetRow(3), m:GetRow(0)
  api().placePed(v(p.x - r.x * 1.9, p.y, p.z - r.z * 1.9), math.atan(r.x, r.z)); wait(0.8)
  T.log("KEYS tap E"); wait(4)
  need(not api().isOnFoot() and string.lower(tostring(api().getCarName())) == e.basename, "in the suspect's '%s'", tostring(e.basename))
  check(share() > 0.3 and share() < 0.7, "its damage %.2f", share())
  local a = T.carPos(); a = v(a.x, a.y, a.z)
  T.log("KEYS down UP"); wait(3); T.log("KEYS up UP")
  check(flat(a, T.carPos()) > 5, "it drives: %.0f m in 3 s", flat(a, T.carPos()))
  shot("suspectcar")
  T.log("KEYS down SPACE"); wait(2.5); T.log("KEYS up SPACE")
  T.log("KEYS tap E"); wait(3)
  beside(Player.Car, 1.8)
  T.log("KEYS tap E"); wait(3)
  T.log("out and in: on foot %s, damage %.2f", tostring(api().isOnFoot()), share())
end

-------------------------------------------------------------------------------
function MODE.pages()
  local d = persist().data()
  d.cash, d.jobs_car, d.jobs_fare, d.jobs_delivery, d.jobs_getaway, d.jobs_police = 1234567, 123, 114, 105, 87, 64
  d.cars_stolen, d.best_escape, d.busted, d.wasted, d.foot_m = 345, 95, 123, 108, 123456
  d.repairs, d.cars_bought, d.resprays, d.missions, d.best_jump, d.best_combo = 112, 113, 114, 5, 118, 12
  persist().setExtra("packages_sf", "fffff"); persist().setExtra("packages_london", "7ffff")
  -- map off, map on, map on with a message in the middle of page 2
  for round, map in ipairs({ 0, 1, 1 }) do
    H.CJ.setMap(map); wait(0.5)
    local want = persist().statsPages()
    F.said = {}
    T.log("KEYS tap P")
    local lastT, n, t0, told, mid, long, up = "", 0, os.clock(), false, 0, 0, {}
    local was = os.clock()
    untilTrue(60, function()
      local h = api().hudLine()
      local c = h.cur and h.cur.up and h.cur or nil
      local now = os.clock()
      if c and c.key == "stats" then
        up[c.text] = (up[c.text] or 0) + now - was
        if c.text ~= lastT then lastT = c.text; n = n + 1; T.log("page %d: %d characters '%s'", n, #c.text, c.text); T.log("SHOT nf_pages%d_%d", round, n) end
        if h.pos ~= 0 then mid = mid + 1 end
        long = math.max(long, #c.text)
      end
      was = now
      if round == 3 and n == 2 and not told and up[lastT] > 0.4 then told = true; api().hudMessage("New order: a test ($700)", 4.0) end
      return now - t0 > 2 and not persist().state().pages and not (c and c.key == "stats")
    end)
    local seen, least = 0, 99
    for _, t in ipairs(want) do if up[t] then seen = seen + 1; least = math.min(least, up[t]) else T.log("  never shown: '%s'", t) end end
    check(seen == #want and least >= 1, "round %d (map %d%s): %d of %d pages seen, each %.1f s or more, in %.0f s", round, map, told and ", a message in between" or "", seen, #want, least, os.clock() - t0)
    check(mid == 0 and long <= (map == 1 and 30 or 40), "  at the bottom all along (%d frames not), the longest %d characters", mid, long)
    wait(1)
  end
  H.CJ.setMap(0)
  -- P again stops them
  T.log("KEYS tap P"); wait(1); T.log("KEYS tap P"); wait(0.5)
  check(not persist().state().pages, "P again: stopped")
end

-- one chase, the four features on and off in turn every 3 s (to=costaa: "off" changes nothing, the control)
local function costab(real)
  H.modCfg.bustTime = 1e6
  copBehind(Player.Car.Instance:GetMatrix(), 25)
  stars(5)
  T.log("KEYS tap F"); wait(1)
  H.pilot.start(false)
  local off, times = false, { [false] = {}, [true] = {} }
  local FOUR = { pickups = true, stunts = true, police = true, footgun = true }
  for path, m in pairs(package.loaded) do
    local name = type(path) == "string" and path:match("ModtownMadness/([%w_]+)$")
    if name and type(m) == "table" and type(m.update) == "function" and name ~= "main" then
      local fn = m.update
      m.update = function(...)
        if off and real and FOUR[name] then return end
        local t = os.clock()
        local a, b, c = fn(...)
        local s = times[off]
        s[name] = (s[name] or 0) + os.clock() - t
        return a, b, c
      end
    end
  end
  local dts, last, t0 = { [false] = {}, [true] = {} }, os.clock(), os.clock()
  local sw, n = t0, 0
  local shots = { [false] = 0, [true] = 0 }
  while os.clock() - t0 < 114 do
    local b = os.clock()
    H.pilot.tick(b - last, 25, {})
    local sh = cg().shots
    coroutine.yield()
    local now = os.clock()
    if now - sw > 0.2 then local l = dts[off]; l[#l + 1] = now - last end
    shots[off] = shots[off] + cg().shots - sh
    last = now
    if now - sw > 3 then
      sw, off, n = now, not off, n + 1
      if off and real then api().pickups().state().near = {} end
      if n % 6 == 0 then stars(5); T.log("KEYS tap F") end
    end
  end
  H.pilot.stop()
  for _, o in ipairs({ false, true }) do
    local l = dts[o]; table.sort(l)
    local s = 0; for _, x in ipairs(l) do s = s + x end
    local parts = {}
    for name, t in pairs(times[o]) do parts[#parts + 1] = { name, t / #l * 1000 } end
    table.sort(parts, function(a, b) return a[2] > b[2] end)
    local w = {}
    for i = 1, math.min(12, #parts) do w[i] = string.format("%s %.2f", parts[i][1], parts[i][2]) end
    T.log("RESULT ok costab four %s: %d frames, mean %.2f ms (%.1f fps), median %.2f, p99 %.1f; cop shots %d; Lua ms a frame: %s", o and (real and "off" or "on (control)") or "on", #l, s / #l * 1000, #l / s,
          l[#l // 2 + 1] * 1000, l[math.floor(#l * 0.99)] * 1000, shots[o], table.concat(w, ", "))
  end
end
function MODE.costab() costab(true) end
function MODE.costaa() costab(false) end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.nextfix = {
    { at = 30, run = function()
        local mode = os.getenv("MODTOWN_TEST_TO") or "chord"
        H.placeOnOpenRoad(T)
        api().watchHud(function(text)
          text = tostring(text)
          T.log("HUD '%s'", text)
          F.said[#F.said + 1] = { t = os.clock(), text = text }
        end)
        persist().useFile(false)
        co = coroutine.create(function() wait(2.0); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL nextfix: %s", tostring(err)) end
          T.quit()
        end
      end },
  }
end

return F
