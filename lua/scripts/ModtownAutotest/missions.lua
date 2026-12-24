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
  T.log("KEYS tap M"); wait(1.5)
  ok(st().m == nil and said("All missions done"), "M now: '%s'", msg())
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
