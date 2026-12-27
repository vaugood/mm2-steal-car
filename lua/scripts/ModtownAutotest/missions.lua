-- Modtown Madness 2 autotest: the mission chain (missions branch,
-- missions.lua). Registered from main.lua.
--
--   mission to=<mode> [city=london]
--       Real M starts it, the car is put 35 m before each stop and driven
--       in with real UP / DOWN (taxijobs.lua), real E gets out and in.
--         ride      mission 1 from start to pay; then the hint for 2
--         car       mission 2 (1 set as done): E out by the car, E into it,
--                   10 % damage, E out and in again on the way, delivered
--         late      1, the clock cut to 3 s: fails; M starts it again
--         out       1, E out with them aboard: fails (missionOutTime 4 s)
--         smash     2, 40 % damage: fails
--         busted / wasted   2, forced on the way: fails, M starts it again
--         giveup    1, M twice; M while wanted is refused
--         wanted    1, stars at the pick-up: they wait; clean: they get in
--         other     2, another car of the model isn't the one: nothing;
--                   and three cars left behind don't clear it away
--         save      1 done, the save file read again: M starts 2
--         getaway   mission 3: 3 stars, refused at the drop-off, the
--                   cops called off (clearWanted), paid
--         cop       mission 4: real E into the police car; copleft: out of
--                   it too long; copgone: the car meant isn't there
--         big       mission 5: the bank, 4 then 5 stars, the hideout with
--                   them after you; bigbusted: busted at the bank
--         drive3 / drive4 / drive5   the same with the autopilot driving
--                   (keys) and busts on: how hard it is, no verdict on one run
--         spots     48 stops picked: a building behind each; shots of 8
--         banks / vaults   shots to pick missionBanks from / each of them
--         replay    all of them done: M picks (1, 2, .. none, 1), waits, 1 starts;
--                   half pay, as many done as before; refused while wanted
--         off       control, cfg missions false: M does nothing
--       RESULT lines; FAIL on any step that doesn't come.

local F = {}
local T, H
local co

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
local seen = {}  -- every line-1 message
local function said(text) for _, s in ipairs(seen) do if s:find(text, 1, true) then return true end end return false end

local function tapM(n)
  T.log("KEYS tap M")
  local t = untilTrue(4, function() return st().m ~= nil end)
  local m = st().m
  ok(t and m.n == n, "M starts mission %d (%s; message '%s', err %s)", n, m and m.name or "none", msg(), tostring(st().err))
  return m
end

-- driven to a stop at `spot`; the car driven is `model`
local function driveTo(spot, label)
  local D = H.TJ.driveStart(spot.kerb, spot.fwd, spot.walk, label)
  local model = string.lower(tostring(api().getCarName()))
  while true do
    -- (it may have counted the stop already)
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

local function getOut()
  T.log("KEYS tap E")
  ok(untilTrue(5, function() return api().isOnFoot() end), "E gets you out")
  local h0 = api().getHealth()
  wait(1.2)
  T.log("out: health %.0f, then %.0f", h0, api().getHealth())
end

-- to the left door of the car at matrix m, and E
local function getInto(m, model)
  local p, r = m:GetRow(3), m:GetRow(0)
  local at = p - r * 2.0
  local g = PHYS:Collide(at + v(0, 2, 0), at - v(0, 4, 0))
  api().placePed(v(at.x, g and g.Point.y or at.y, at.z), math.atan(r.x, r.z))
  local h0 = api().getHealth()
  wait(0.8)
  T.log("at the door: health %.0f before, %.0f now, down %s", h0, api().getHealth(), tostring(api().isDown()))
  T.log("KEYS tap E")
  local t = untilTrue(6, function() return not api().isOnFoot() and string.lower(tostring(api().getCarName())) == model end)
  if not t then
    local pp = api().getPosition()
    T.log("not in: health %.0f, down %s, on foot %s, car '%s', door at %s, ped at %s", api().getHealth(), tostring(api().isDown()),
          tostring(api().isOnFoot()), tostring(api().getCarName()), T.vecStr(at), pp and T.vecStr(pp) or "?")
    T.log("SHOT ms_not_in"); wait(0.5)
  end
  ok(t, "E gets you into the '%s'", model)
  wait(0.5)
end

local function toRide()
  local m = tapM(1)
  ok(m.phase == "meet" and flat(carPos(), m.spot.walk) < 450, "the passenger waits %.0f m off", flat(carPos(), m.spot.walk))
  H.CJ.setMap(1)
  wait(1.5)
  T.log("SHOT ms_start"); wait(0.5)
  T.log("line: '%s'", line())
  return m
end
local function board(m)
  local t = untilTrue(12, function() return m.phase == "ride" end)
  ok(t, "aboard %.1f s after the stop: drop-off %.0f m by road, %.0f s", t or -1, m.road or -1, m.time or -1)
  wait(1.5)
  T.log("SHOT ms_aboard"); wait(0.4)
  T.log("line: '%s', message '%s'", line(), msg())
end

local function toCar()
  persist().data().missions = 1
  local m = tapM(2)
  ok(m.phase == "find" and m.car and flat(carPos(), m.at) < 700, "a '%s' parked %.0f m off", tostring(m.model), flat(carPos(), m.at))
  H.CJ.setMap(1)
  wait(1.5)
  T.log("SHOT ms_start"); wait(0.4)
  T.log("line: '%s'", line())
  return m
end
local function takeCar(m)
  -- your car 25 m behind it on the road, the shot, then on foot to its door
  local d = m.spot.fwd
  local lane = H.CJ.approachLine({ pos = m.spot.kerb, fwd = m.spot.fwd, walk = m.spot.walk })
  H.CJ.placeCar(lane - d * 14, d)
  wait(1.5)
  T.log("SHOT ms_mark"); wait(0.4)
  local cm = m.car.car:GetICS():GetMatrix()
  local g = PHYS:Collide(cm:GetRow(3) + v(0, 2, 0), cm:GetRow(3) - v(0, 4, 0))
  T.log("the car: %.1f m from its kerb spot, %.2f m over the ground, upright %.2f", flat(cm:GetRow(3), m.spot.kerb),
        g and cm:GetRow(3).y - g.Point.y or -1, cm:GetRow(1).y)
  getOut()
  getInto(m.car.car:GetICS():GetMatrix(), m.model)
  ok(untilTrue(2, function() return m.phase == "deliver" end), "you have it: lock-up %.0f m by road; message '%s'", m.road or -1, msg())
end
local function damage(share)
  local d = Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * share)
end
local function failed(why)
  local t = untilTrue(8, function() return st().m == nil end)
  ok(t and st().last.why == why, "failed: %s; message '%s'; missions done %d", tostring(st().last and st().last.why), msg(), st().done)
end
local function again(n)
  ok(untilTrue(20, function() return api().respawnPending() == nil or api().respawnPending() == false end), "you're back")
  local shown = untilTrue(15, function() return said("try the mission again") end)
  T.log("hint to try again: %s", tostring(shown))
  local m = tapM(n)
  ok(m ~= nil, "again after a failure")
end

local MODE = {}
function MODE.ride()
  local m = toRide()
  driveTo(m.spot, "passenger")
  T.log("SHOT ms_boarding")
  board(m)
  local cash = persist().cash()
  driveTo(m.dest, "drop-off")
  local t = untilTrue(4, function() return st().m == nil end)
  T.log("SHOT ms_done"); wait(0.4)
  local want = H.modCfg.missionPay[1]
  ok(t and st().last.why == "done" and persist().cash() - cash == want and st().done == 1, "mission 1 paid $%d, done %d; message '%s'",
     persist().cash() - cash, st().done, msg())
  T.log("save: %s", persist().render():match("missions=%d+"))
  ok(untilTrue(20, function() return said("mission 2") end), "then the hint for mission 2")
end
function MODE.car()
  local m = toCar()
  takeCar(m)
  wait(0.5)
  T.log("SHOT ms_have"); wait(0.4)
  T.log("line: '%s'", line())
  damage(0.1)
  wait(0.6)
  ok(math.abs(m.cond - (1 - 0.1 / H.modCfg.missionCarDamage)) < 0.05, "10 %% damage: car %.0f %%; message '%s'", m.cond * 100, msg())
  getOut()
  wait(0.5)
  T.log("line on foot: '%s'", line())
  getInto(Player.Car:GetICS():GetMatrix(), m.model)
  ok(st().m == m and m.inIt and math.abs(m.cond - 0.667) < 0.1, "out and back in: still on, car %.0f %%", m.cond * 100)
  local cash = persist().cash()
  driveTo(m.dest, "lock-up")
  local t = untilTrue(4, function() return st().m == nil end)
  wait(0.6)
  T.log("SHOT ms_done"); wait(0.4)
  local want = math.floor(H.modCfg.missionPay[2] * (0.5 + 0.5 * m.cond) + 0.5)
  ok(t and st().last.why == "done" and persist().cash() - cash == want and st().done == 2, "mission 2 paid $%d of $%d (car %.0f %%), done %d; message '%s'",
     persist().cash() - cash, H.modCfg.missionPay[2], m.cond * 100, st().done, msg())
  ok(untilTrue(3, function() return api().isOnFoot() end), "you're out of the car at the lock-up")
  ok(untilTrue(20, function() return said("mission 3") end), "then the hint for mission 3")
end

-------------------------------------------------------------------------------
-- 3-5. The cops are real; busts held off except in the drives
-------------------------------------------------------------------------------
local function chasing()
  local n, pos = 0, {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then n = n + 1; pos[n] = cop.Car:GetICS():GetPosition() end
  end
  return n, pos
end
local function begin(n)
  persist().data().missions = n - 1
  local m = tapM(n)
  H.CJ.setMap(1)
  wait(1.5)
  T.log("SHOT ms_start"); wait(0.4)
  T.log("line: '%s'", line())
  return m
end
local function hotText() return tostring(api().jobs.wantedText()) end
local function paid(n, cash)
  local t = untilTrue(4, function() return st().m == nil end)
  wait(0.5)
  T.log("SHOT ms_done"); wait(0.4)
  ok(t and st().last.why == "done" and persist().cash() - cash == H.modCfg.missionPay[n] and st().done == n,
     "mission %d paid $%d, done %d; message '%s'", n, persist().cash() - cash, st().done, msg())
end
local function crewAboard(m, phase, shot)
  T.log("SHOT ms_boarding")
  ok(untilTrue(12, function() return m.phase == phase end), "they're in: phase %s, wanted %d; message '%s'", m.phase, api().getWanted(), msg())
  if phase == "run" then
    wait(0.3)
    local g = api().wantedInfo().grace or 0
    ok(g > 3 and g <= 5, "a head start: no bust for %.1f s more", g)
  end
  wait(1.5)
  T.log("SHOT ms_%s", shot); wait(0.4)
  T.log("line: '%s', after the stars '%s'", line(), hotText())
end
local function bank(m)
  driveTo(m.job, "bank")
  ok(untilTrue(3, function() return m.phase == "inside" end), "at the bank: they go in; message '%s'", msg())
  wait(1.0)
  T.log("SHOT ms_bank"); wait(0.4)
  T.log("line: '%s'", line())
  local t = untilTrue(20, function() return m.phase ~= "inside" end)
  ok(t, "out again after %.1f s; message '%s'", (t or -1) + 1.4, msg())
end

function MODE.getaway()
  H.modCfg.bustTime = 999
  local m = begin(3)
  driveTo(m.spot, "robber")
  crewAboard(m, "run", "go")
  ok(api().getWanted() == 3, "3 stars at once (%d)", api().getWanted())
  wait(4)
  T.log("%d cops after you", (chasing()))
  driveTo(m.dest, "drop-off")
  wait(1.5)
  ok(st().m == m and said("Lose the cops first"), "at the drop-off with %d stars: refused", api().getWanted())
  T.log("SHOT ms_refused"); wait(0.4)
  local cash = persist().cash()
  api().clearWanted()
  wait(1)
  if st().m then driveTo(m.dest, "drop-off") end
  paid(3, cash)
end

-- your car 12 m from the police car, then on foot to its door, and E
local function takeCop(m)
  local cop = AIMAP:Police(m.i)
  local cm = cop.Car:GetICS():GetMatrix()
  local p, r, f = cm:GetRow(3), cm:GetRow(0), cm:GetRow(2)
  local s = api().jobs.missions.kerbSpot(p)
  local lane, dir = H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
  H.CJ.placeCar(lane - dir * 14, dir)
  wait(1.5)
  T.log("SHOT ms_cop"); wait(0.4)
  T.log("line: '%s' (police car #%d, %.0f m)", line(), m.i, flat(carPos(), m.at))
  getOut()
  p = cop.Car:GetICS():GetPosition()
  for _, side in ipairs({ -1, 1 }) do
    if not api().isOnFoot() then break end
    local at = p + r * (side * 1.9)
    local g = PHYS:Collide(at + v(0, 2, 0), at - v(0, 4, 0))
    api().placePed(v(at.x, g and g.Point.y or at.y, at.z), math.atan(r.x * side, r.z * side))
    wait(0.8)
    T.log("KEYS tap E")
    untilTrue(5, function() return not api().isOnFoot() end)
  end
  ok(untilTrue(2, function() return m.phase == "lose" end), "in the police car ('%s'), %d stars; message '%s'", tostring(api().getCarName()),
     api().getWanted(), msg())
end
function MODE.cop()
  H.modCfg.bustTime = 999
  local m = begin(4)
  ok(m.i and flat(carPos(), m.at) < 1500, "police car #%s stands %.0f m off", tostring(m.i), flat(carPos(), m.at))
  takeCop(m)
  ok(api().getWanted() == H.modCfg.missionCopStars, "%d stars", api().getWanted())
  wait(1.5)
  T.log("SHOT ms_have"); wait(0.4)
  T.log("after the stars '%s'", hotText())
  wait(4)
  T.log("%d cops after you", (chasing()))
  local cash = persist().cash()
  api().clearWanted()
  paid(4, cash)
end
function MODE.copleft()
  H.modCfg.missionOutTime = 4
  H.modCfg.bustTime = 999
  local m = begin(4)
  takeCop(m); getOut()
  T.log("on foot, after the stars '%s'", hotText())
  api().clearWanted(); wait(1)
  ok(st().m == m, "lost them on foot: not done yet; line '%s'", line())
  failed("left the car")
end
function MODE.copgone()
  local m = begin(4)
  local i = m.i
  local cop = AIMAP:Police(i)
  local mt = cop.Car:GetICS():GetMatrix()
  cop.Car:GetICS():SetMatrix(Matrix34(mt.m00, mt.m01, mt.m02, mt.m10, mt.m11, mt.m12, mt.m20, mt.m21, mt.m22, mt.m30 + 4000, mt.m31, mt.m32))
  ok(untilTrue(4, function() return m.i and m.i ~= i end), "police car #%d gone: #%s instead, line '%s'", i, tostring(m.i), line())
end

function MODE.big()
  H.modCfg.bustTime = 999
  local m = begin(5)
  driveTo(m.spot, "partner")
  crewAboard(m, "bank", "tobank")
  ok(api().getWanted() == 0, "not wanted yet")
  bank(m)
  crewAboard(m, "run", "go")
  ok(api().getWanted() == 4, "4 stars (%d)", api().getWanted())
  wait(4)
  T.log("%d cops after you", (chasing()))
  local cash = persist().cash()
  driveTo(m.dest, "hideout")
  T.log("stars at the hideout: %s", tostring(m.starsAtEnd))
  ok(m.raised and m.starsAtEnd == 5, "5 stars on the way (%s)", tostring(m.starsAtEnd))
  paid(5, cash)
  ok(untilTrue(6, function() return api().getWanted() == 0 end), "the cops are called off")
  wait(4)
  T.log("KEYS tap M"); wait(1.5)
  -- (missions2.lua's are next; there was only the picker after 5 once)
  ok(st().m and st().m.n == 6, "M now: mission %s, '%s'", tostring(st().m and st().m.n), msg())
end
function MODE.bigbusted()
  H.modCfg.bustTime = 999
  local m = begin(5)
  driveTo(m.spot, "partner"); crewAboard(m, "bank", "tobank"); bank(m)
  api().forceRespawn("busted"); failed("busted"); again(5)
end

-- real driving: the autopilot (keys) follows line 2, the cops' busts on.
-- Only the last metres to a kerb you must stop dead at are placed.
local function pilotTo(m, spot, label, vmax, limit, within)
  local t0, last, most = os.clock(), os.clock(), 0
  if not H.pilot.start(true) then ok(false, "no road for the autopilot") end
  while st().m == m do
    local now = os.clock()
    local d = flat(carPos(), spot().kerb)
    if d < within then break end
    if now - t0 > limit then H.pilot.stop(); ok(false, "%s: not there after %.0f s (%.0f m off)", label, limit, d) end
    local n, pos = chasing()
    most = math.max(most, n)
    local top = vmax
    if within < 5 then top = d < 30 and 4 or d < 70 and 9 or vmax end
    H.pilot.tick(now - last, top, pos)
    last = now
    if now - t0 > 12 and not m.driveShot then m.driveShot = true; T.log("SHOT ms_drive"); T.log("line: '%s', after the stars '%s'", line(), hotText()) end
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("DRIVE %s: %.0f s, up to %d cops after you, damage %.0f %%, %s", label, os.clock() - t0, most,
        100 * Player.Car.CarDamage.DamageAmount / Player.Car.CarDamage.MaxDamage, st().m == m and "there" or tostring(st().last and st().last.why))
end
local function shake(m, limit)
  local t0, last, most = os.clock(), os.clock(), 0
  H.pilot.start(false)
  while st().m == m and api().getWanted() > 0 do
    local now = os.clock()
    if now - t0 > limit then H.pilot.stop(); ok(false, "still wanted after %.0f s", limit) end
    local n, pos = chasing()
    most = math.max(most, n)
    H.pilot.tick(now - last, 36, pos)
    last = now
    if now - t0 > 12 and not m.driveShot then m.driveShot = true; T.log("SHOT ms_drive"); T.log("after the stars '%s'", hotText()) end
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("DRIVE shaking them off: %.0f s, up to %d cops, wanted %d, %s", os.clock() - t0, most, api().getWanted(),
        st().m == m and "on" or tostring(st().last and st().last.why))
end
local function drove(n, cash)
  T.log("SHOT ms_done"); wait(0.4)
  ok(st().last and st().last.why == "done", "mission %d driven: %s, $%d", n, tostring(st().last and st().last.why), persist().cash() - cash)
end
function MODE.drive3()
  local m, cash = begin(3), persist().cash()
  pilotTo(m, function() return m.spot end, "to the robber", 16, 120, 25)
  driveTo(m.spot, "robber"); crewAboard(m, "run", "go")
  shake(m, 180)
  if st().m == m then pilotTo(m, function() return m.dest end, "to the drop-off", 18, 200, 25) end
  if st().m == m then driveTo(m.dest, "drop-off") end
  untilTrue(4, function() return st().m == nil end)
  drove(3, cash)
end
function MODE.drive4()
  local m, cash = begin(4), persist().cash()
  takeCop(m)
  shake(m, 180)
  untilTrue(2, function() return st().m == nil end)
  drove(4, cash)
end
function MODE.drive5()
  local m, cash = begin(5), persist().cash()
  driveTo(m.spot, "partner"); crewAboard(m, "bank", "tobank"); bank(m); crewAboard(m, "run", "go")
  pilotTo(m, function() return m.dest end, "to the hideout", 24, 220, 3)
  untilTrue(2, function() return st().m == nil end)
  drove(5, cash)
end
function MODE.late()
  local m = toRide(); driveTo(m.spot, "passenger"); board(m)
  m.left = 3; failed("too slow"); T.log("SHOT ms_late"); again(1)
end
function MODE.out()
  H.modCfg.missionOutTime = 4
  local m = toRide(); driveTo(m.spot, "passenger"); board(m)
  getOut(); wait(0.5)
  T.log("line on foot: '%s'", line()); T.log("SHOT ms_out")
  failed("left the car")
end
function MODE.smash()
  local m = toCar(); takeCar(m); damage(0.4); failed("smashed up"); T.log("SHOT ms_smash"); wait(0.4)
end
local function forced(kind)
  local m = toCar(); takeCar(m)
  api().forceRespawn(kind)
  failed(kind); T.log("SHOT ms_" .. kind); again(2)
end
function MODE.busted() forced("busted") end
function MODE.wasted() forced("wasted") end
function MODE.giveup()
  api().raiseWanted("test"); wait(0.5)
  T.log("KEYS tap M"); wait(1.5)
  ok(st().m == nil and said("Lose the cops first"), "M while wanted refused: '%s'", msg())
  api().clearWanted(); wait(4)
  toRide()
  T.log("KEYS tap M"); wait(1.0)
  ok(st().m ~= nil and said("again: give up"), "one M: still on, '%s'", msg())
  T.log("KEYS tap M"); wait(1.0)
  ok(st().m == nil and st().last.why == "given up", "M again: given up, '%s'", msg())
end
function MODE.wanted()
  local m = toRide()
  driveTo({ kerb = m.spot.kerb, fwd = m.spot.fwd, walk = m.spot.walk }, "passenger")
  if m.phase == "boarding" then m.phase = "meet" end
  H.modCfg.bustTime = 999
  api().raiseWanted("test")
  wait(3)
  ok(m.phase == "meet" and st().stats.refused > 0, "wanted: they don't get in ('%s', after the stars '%s')", msg(), tostring(api().jobs.wantedText()))
  api().clearWanted()
  board(m)
end
function MODE.other()
  local m = toCar()
  -- another of the model, 30 m+ from the marked one
  api().jobs.missions.spareCar(m.model)
  wait(1)
  ok(st().m and m.phase == "find", "in another '%s': still to find", tostring(api().getCarName()))
  for k = 1, 5 do api().jobs.missions.spareCar(k % 2 == 0 and "vpbug" or "vpford"); wait(0.6) end
  local there = false
  for _, e in ipairs(api().getParkedCars()) do if e == m.car then there = true end end
  ok(there, "five cars left behind: the marked one is still there (%d parked)", #api().getParkedCars())
end
function MODE.save()
  -- mission 1 done with a real (test) file, read again: 2 is next
  os.remove(H.modCfg.saveFileTest); os.remove(H.modCfg.saveFileTest .. ".bak")
  persist().useFile()
  local m = toRide(); driveTo(m.spot, "passenger"); board(m); driveTo(m.dest, "drop-off")
  untilTrue(4, function() return st().m == nil end)
  persist().useFile()
  ok(st().done == 1 and persist().cash() == H.modCfg.missionPay[1], "the file read again: %d mission(s) done, cash $%d (%s)", st().done, persist().cash(),
     tostring(persist().stats().lastLoad))
  tapM(2)
end
-- where stops come out: a building behind them, not a bridge (rays); and
-- how long picking one takes (one frame)
function MODE.spots()
  for _, p in ipairs({ { -528, 542, "cutting" }, { -427, 1011, "under the freeway" }, { -581, -783, "shirts" }, { -334, 106, "wide street" }, { -724, 812, "?" }, { -626, 413, "street" }, { -1103, 973, "street" } }) do
    pcall(function()
      local e = require("scripts/ModtownMadness/roads").locate(v(p[1], 20, p[2])).e
      local path = AIMAP:Path(e.id)
      T.log("ROAD %s: path %d flags %d lanes %d/%d walks %d/%d speed %s half width %.1f", p[3], e.id, path.Flags, path:GetLaneCount(0), path:GetLaneCount(1),
            path:GetSidewalkCount(0), path:GetSidewalkCount(1), tostring(path.SpeedLimit or path.BaseSpeedLimit), path.HalfWidth or path.Width or -1)
    end)
  end
  local n, bare, low, far, worst, sum = 0, 0, 0, 0, 0, 0
  local froms = {}
  for _, g in ipairs(api().jobs.garages() or {}) do froms[#froms + 1] = g.pos or (g.spot and g.spot.kerb) end
  froms[#froms + 1] = carPos()
  local hi = H.modCfg.missionBankMax
  for k = 1, 48 do
    local tall = k % 2 == 0
    local from = froms[k % #froms + 1]
    local t = os.clock()
    -- (in the game's steps: the longest one is the longest frame)
    local top, steps, total = 0, 0, 0
    local function step() local d = os.clock() - t; top = math.max(top, d); total = total + d; steps = steps + 1; t = os.clock() end
    local s = Q().stopSpot(from, tall and 350 or 700, tall and 700 or 1300, tall, step)
    step(); t = top * 1000
    worst, sum = math.max(worst, t), sum + t
    n = n + 1
    if not s.wall then bare = bare + 1 end
    if tall and not s.tall then low = low + 1 end
    if s.road and s.road > (tall and 700 or 1300) * 1.5 then far = far + 1 end
    T.log("SPOT %d %s (%.0f, %.0f, %.0f) flags %s wall %s tall %s road %.0f, %.0f ms (%d steps, %.0f ms)", k, tall and "bank" or "stop", s.kerb.x, s.kerb.y, s.kerb.z, tostring(s.flags),
          s.wall and string.format("%.0f", s.wall) or "-", s.tall and string.format("%.0f", s.tall) or "-", s.road or -1, t, steps, total * 1000)
    wait(0.1)
    if k <= 8 then
      H.CJ.placeCar(H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk }) - s.fwd * 14, s.fwd)
      wait(1.0); T.log("SHOT sp_%d", k); wait(0.4)
    end
  end
  ok(bare <= 2 and low <= 8 and far <= 4, "%d stops: %d with no building, %d of 24 banks not tall, %d far round; longest step %.0f ms mean, worst %.0f", n, bare, low, far, sum / n, worst)
end
-- shots of tall-building stops all over the city, from across the road: to
-- pick missionBanks from
function MODE.banks()
  local got = {}
  math.randomseed(7)
  for _ = 1, 400 do
    if #got >= 24 then break end
    local I = AIMAP:Intersection(math.random(0, AIMAP.NumIntersections - 1))
    local s = I and Q().stopSpot(I.Center, 0, 120, true, function() end)
    local new = s and s.tall and s.tall < 14 and s.wall < 10
    for _, g in ipairs(got) do if new and flat(g.kerb, s.kerb) < 130 then new = false end end
    if new then
      got[#got + 1] = s
      local out = v(s.kerb.x - s.walk.x, 0, s.kerb.z - s.walk.z)
      local l = math.sqrt(out.x ^ 2 + out.z ^ 2); out = v(out.x / l, 0, out.z / l)
      -- in the lane, nose turned to the building
      local d = v(s.fwd.x * 0.6 - out.x * 0.8, 0, s.fwd.z * 0.6 - out.z * 0.8)
      H.CJ.placeCar(s.kerb + out * 5 - s.fwd * 9, d)
      wait(0.9)
      T.log("BANK %d { %.0f, %.0f } y %.0f wall %.0f tall %.0f", #got, s.kerb.x, s.kerb.z, s.kerb.y, s.wall, s.tall)
      T.log("SHOT bk_%02d", #got); wait(0.4)
    end
    coroutine.yield()
  end
end
-- missionBanks: each found again, a tall building there; shots
function MODE.vaults()
  local good, list = 0, H.modCfg.missionBanks[string.lower(tostring(MMSTATE.CityName))]
  for k, p in ipairs(list) do
    H.modCfg.missionBanks = { sf = { p }, london = { p } }
    local s = Q().bankSpot(v(p[1] + 400, 0, p[2]))
    if s and flat(s.kerb, v(p[1], 0, p[2])) < 3 then good = good + 1 end
    T.log("VAULT %d at %.0f, %.0f: %s", k, p[1], p[2], s and string.format("%.1f m off, y %.1f", flat(s.kerb, v(p[1], 0, p[2])), s.kerb.y) or "none")
    if s then
      H.CJ.placeCar(H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk }) - s.fwd * 16, s.fwd)
      wait(1.0); T.log("SHOT bk_%02d", k); wait(0.4)
    end
  end
  ok(good == #list, "%d of %d banks where they should be", good, #list)
end
function MODE.replay()
  local all = #Q().LIST
  persist().data().missions = all
  ok(untilTrue(20, function() return said("play a mission again") end), "the hint to play one again")
  local function M() T.log("KEYS tap M"); wait(0.7) end
  local names = Q().LIST
  for n = 1, all do
    M()
    ok(st().m == nil and st().pick and st().pick.n == n and msg():find(names[n].name, 1, true), "M shows %d: '%s'", n, msg())
    if n == 3 then T.log("SHOT ms_pick"); wait(0.3) end
  end
  M(); ok(st().pick and st().pick.n == all + 1, "then none: '%s'", msg())
  wait(4); ok(st().m == nil and st().pick == nil, "none: nothing starts")
  api().raiseWanted("test"); wait(0.5)
  M(); ok(st().pick == nil and said("Lose the cops first"), "wanted: refused '%s'", msg())
  api().clearWanted(); wait(4)
  M(); api().raiseWanted("test"); wait(3.5)
  ok(st().m == nil and st().pick == nil, "wanted while picking: not started ('%s')", msg())
  api().clearWanted(); wait(4)
  M()
  ok(untilTrue(5, function() return st().m ~= nil end) and st().m.n == 1, "left alone: 1 starts, '%s'", msg())
  local m = st().m
  driveTo(m.spot, "passenger"); board(m)
  local cash = persist().cash()
  driveTo(m.dest, "drop-off")
  local t = untilTrue(4, function() return st().m == nil end)
  wait(0.4); T.log("SHOT ms_done"); wait(0.4)
  local got = persist().cash() - cash
  ok(t and got == H.modCfg.missionPay[1] * 0.5 and st().done == all, "again paid $%d, done %d; '%s'", got, st().done, msg())
  -- given up: that one first
  wait(1); M(); M()
  ok(untilTrue(5, function() return st().m ~= nil end) and st().m.n == 2, "M M: 2 starts")
  wait(1); M(); M()
  ok(st().m == nil, "given up")
  local before = seen
  seen = {}
  wait(1); M()
  ok(st().pick and st().pick.n == 2, "M: 2 first now, '%s'", msg())
  wait(2)
  ok(not said("Mission 2:"), "given up: its name doesn't come back up")
  -- one gone past doesn't come back on line 1: "3 Getaway" did, twice
  local n3 = 0
  for _, s in ipairs(before) do if s:find("3 Getaway driver", 1, true) then n3 = n3 + 1 end end
  ok(n3 == 1, "'3 Getaway driver' came up %d time(s), picked once", n3)
end
function MODE.off()
  T.log("KEYS tap M"); wait(2)
  ok(st().m == nil and #seen >= 0 and not said("ission"), "control: missions off, M does nothing ('%s')", msg())
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.mission = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) seen[#seen + 1] = tostring(text) end)
        local mode = os.getenv("MODTOWN_TEST_TO") or "ride"
        co = coroutine.create(function() wait(2.0); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          H.TJ.keys(nil)
          if not good and err ~= "stop" then T.log("RESULT FAIL mission: %s", tostring(err)) end
          T.log("messages: %s", table.concat(seen, " | "))
          T.quit()
        end
      end },
  }
end

return F
