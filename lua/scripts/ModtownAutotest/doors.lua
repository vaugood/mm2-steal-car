-- Modtown Madness 2 autotest: car doors (doors.lua). cardoors to=<mode>[+...]
-- (cardoors_calm: the same without traffic):
--   own      your own car, parked: its door at 0, a third, two thirds and open, from six places
--   right    the same door on the right
--   traffic  a traffic car of the same model, held
-- and with real keys (a door and the moves together):
--   filmio   out of your car and in again, slowed down
--   filmjack a carjack of that model, slowed down (its driver's side); how far the body jumps at the swap
--   io       out and in at full speed, twice; the door shut and the car drivable after each
--   skip     E again on the way out and on the way in
--   stars    at 1 star: in and out at once, no door
--   parked   your car left for another, and taken again
--   roof     on its roof: out and in at once, no door (as before)
--   shoved   pushed 3 m sideways while you climb out: you stand on the ground, clear of it
--   each:a,b each of these cars, left beside yours: its door looked at, in by it, out again
--   bail     out of it at 10 m/s: the door flies open and shuts
local P = {}
local T, H, co
local held, calm = nil, true

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function D() return modsystem.getMod("modtownmadness").doors end
local fails, n = 0, 0
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do if fn() then return os.clock() - t end coroutine.yield() end
end
local function key(how, k) T.log("KEYS %s %s", how, k) end
local function shot(name) n = n + 1; T.log("SHOT cd_%03d_%s", n, name); wait(0.25) end

local function getOut()
  if api().isOnFoot() then return end
  untilTrue(5, function() return T.carSpeed() < 0.5 end)
  key("tap", "E")
  need(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() and not api().jackInProgress() end), "on foot"); wait(0.4)
end

-- the camera at a place of the car (out to `side`, up, back), looking at another
local target = nil
local function look(m, side, from, at)
  local function spot(p) return m:GetRow(3) + m:GetRow(0) * (side * p[1]) + v(0, p[2], 0) + m:GetRow(2) * p[3] end
  local p, t = spot(from), spot(at)
  target = target or Matrix34()
  target.m30, target.m31, target.m32 = t.x, t.y, t.z
  local cam = Player.XCam
  local flat = math.sqrt((p.x - t.x) ^ 2 + (p.z - t.z) ^ 2)
  cam.Target, cam.AzimuthLock, cam.Azimuth = target, true, math.atan(p.x - t.x, p.z - t.z)
  local down = math.max(0, math.atan(p.y - t.y, flat))
  cam.Distance, cam.Height, cam.Incline = flat / math.cos(down), 0, down
  if not Player.CamView:IsCurrentCamera(cam) then Player.CamView:SetCam(cam) end
end

local VIEWS = {
  side = { { 4.2, 1.0, 0.2 }, { 0, 0.8, 0.1 } },
  back = { { 2.6, 1.3, 3.0 }, { 0.5, 0.8, -0.1 } },
  front = { { 3.0, 1.3, -3.0 }, { 0.5, 0.8, 0.0 } },
  near = { { 2.4, 1.2, 0.9 }, { 0.3, 0.7, 0.0 } },
  top = { { 2.4, 3.2, 1.0 }, { 0.4, 0.6, 0.0 } },
  far = { { -4.0, 1.5, 0.5 }, { 0, 0.8, 0.0 } },
}

local function film(name, inst, side, matrix)
  need(D().shape(inst) ~= nil, "%s: a car with a door ('%s')", name, tostring(inst:GetName()))
  api().setCameraOverride(true)
  look(matrix(), side, VIEWS.side[1], VIEWS.side[2]); wait(0.3)
  shot(name .. "_shut")
  look(matrix(), side, VIEWS.far[1], VIEWS.far[2]); wait(0.1)
  shot(name .. "_farshut")
  look(matrix(), side, VIEWS.side[1], VIEWS.side[2]); wait(0.1)
  local drawn = vehCarDoors.GetDrawn()
  for _, share in ipairs({ 0.01, 0.35, 0.7, 1 }) do
    D().to(inst, side, share, 0); wait(0.1)
    shot(string.format("%s_side%d", name, share * 100))
  end
  for _, k in ipairs({ "back", "front", "near", "top", "far" }) do
    look(matrix(), side, VIEWS[k][1], VIEWS[k][2]); wait(0.1)
    shot(name .. "_" .. k)
  end
  ok(vehCarDoors.GetDrawn() > drawn + 20, "%s: the open door was drawn (%d times), cut in %.1f ms", name, vehCarDoors.GetDrawn() - drawn, vehCarDoors.GetCutMs())
  D().to(inst, side, 0, 0.3); wait(0.5)
  ok(D().share() == 0 and vehCarDoors.GetOpen() == 0, "%s: shut again", name)
  api().setCameraOverride(false)
end

local function own(name, side)
  getOut()
  local car = Player.Car
  local m = car.Instance:GetMatrix()
  -- (you, out of the picture)
  local q = m:GetRow(3) + m:GetRow(2) * 9
  api().placePed(v(q.x, api().getPosition().y, q.z), 0); wait(0.3)
  film(name, car.Instance, side, function() return car.Instance:GetMatrix() end)
end

local MODE = {}
function MODE.own() own("own", -1) end
function MODE.right() own("right", 1) end
function MODE.traffic()
  getOut()
  local best
  need(untilTrue(60, function()
    local here = api().getPosition()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a and api().reactions.live(a) and a.State == 0 and D().shape(a.Instance) then
        local d = a:GetMatrix():GetRow(3):Dist(here)
        if not best or d < best.d then best = { a = a, d = d } end
      end
    end
    return best
  end), "a traffic car with a door")
  held = best.a
  untilTrue(4, function() return held.Speed < 0.1 end)
  local m = held:GetMatrix()
  local q = m:GetRow(3) + m:GetRow(2) * 9
  api().placePed(q, 0); wait(0.5)
  film("traffic", held.Instance, -1, function() return held:GetMatrix() end)
  held = nil
end

local function busy() return api().jackInProgress() or api().entryCam().busy() end
local function pictures(name, every, most, after)
  local t0 = 0
  local function snap(tag) if os.clock() > t0 then n = n + 1; T.log("SHOT cd_%03d_%s", n, tag); t0 = os.clock() + every end end
  untilTrue(most, function() snap(name); return not busy() end)
  untilTrue(after, function() snap(name .. "_after") end)
end
-- beside the car on `side`, `out` m from its side and `back` m behind its middle, facing it
local function stand(m, half, side, out, back)
  local q = m:GetRow(3) + m:GetRow(0) * (side * (half + out)) + m:GetRow(2) * back
  local g = PHYS:Collide(v(q.x, q.y + 1.5, q.z), v(q.x, q.y - 3, q.z))
  local f = m:GetRow(0) * -side
  api().placePed(v(q.x, g and g.Point.y or q.y, q.z), math.atan(f.x, f.z)); wait(0.3)
end
local function mine() return Player.Car.Instance:GetMatrix(), Player.Car.CarSim.Size.x / 2 end
local function shutNow(name)
  ok(untilTrue(1.5, function() return D().share() == 0 and vehCarDoors.GetOpen() == 0 end), "%s: the door is shut again", name)
end
local function outBy(name, most)
  untilTrue(5, function() return T.carSpeed() < 0.5 end)
  key("tap", "E")
  need(untilTrue(1, function() return api().isOnFoot() end), "%s: out", name)
  local t0 = os.clock()
  local top = 0
  need(untilTrue(6, function() top = math.max(top, vehCarDoors.GetOpen()); return not busy() end), "%s: done", name)
  ok(os.clock() - t0 <= most, "%s: %.2f s (at most %.1f)", name, os.clock() - t0, most)
  return top
end
local function inBy(name, most)
  key("tap", "E")
  local t0 = os.clock()
  local top = 0
  need(untilTrue(6, function() top = math.max(top, vehCarDoors.GetOpen()); return not api().isOnFoot() end), "%s: in", name)
  ok(os.clock() - t0 <= most, "%s: %.2f s (at most %.1f)", name, os.clock() - t0, most)
  return top
end

function MODE.filmio()
  local c = H.modCfg
  c.doorExitTime, c.doorEnterTime = 4, 4
  getOut()  -- (and in again, for a picture of the way out from the start)
  c.doorEnterTime = 0.5
  stand(select(1, mine()), select(2, mine()), -1, 1.4, 1.2); inBy("warm", 6); wait(1)
  c.doorEnterTime = 4
  key("tap", "E"); untilTrue(1, busy)
  pictures("out", 0.33, 8, 1.2)
  local m, half = mine()
  stand(m, half, -1, 1.6, -1.5)
  key("tap", "E"); untilTrue(1, busy)
  pictures("in", 0.33, 8, 1.2)
  ok(not api().isOnFoot(), "filmio: in")
  c.doorExitTime, c.doorEnterTime = 1, 1
end

local function findOne()
  local best
  untilTrue(25, function()
    local here = api().getPosition()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a and api().reactions.live(a) and a.State == 0 and D().shape(a.Instance) then
        local d = a:GetMatrix():GetRow(3):Dist(here)
        if not best or d < best.d then best = { a = a, d = d } end
      end
    end
    return best
  end)
  if not best then return nil end
  held = best.a
  untilTrue(4, function() return held.Speed < 0.1 end)
  return held
end
local function jackOne(name, slow)
  getOut()
  local a = findOne()
  if not a then T.log("INFO %s: NOT TESTED, no such car came by", name); return end
  stand(a:GetMatrix(), math.max(a.LSideDistance, a.RSideDistance), -1, 1.5, 1.6); wait(0.6)
  H.modCfg.jackAnimTime = slow and 5 or 1.35
  local was = a:GetMatrix():GetRow(3)
  was = v(was.x, was.y, was.z)
  key("tap", "E"); need(untilTrue(1.5, busy), "%s: started", name)
  if slow then pictures(name, 0.33, 9, 0) else
    wait(0.9); shot(name .. "_mid"); untilTrue(4, function() return not busy() end) end
  held = nil
  ok(not api().isOnFoot(), "%s: in", name)
  for k = 1, 4 do
    local p = Player.Car.Instance:GetMatrix():GetRow(3)
    T.log("INFO %s: the body %d frames after: %.3f m off (up %.3f)", name, k, p:Dist(was), p.y - was.y)
    if k == 1 then n = n + 1; T.log("SHOT cd_%03d_%s_swap", n, name) end
    coroutine.yield()
  end
  local off = Player.Car.Instance:GetMatrix():GetRow(3):Dist(was)
  ok(off < 0.1, "%s: the body doesn't jump at the swap (%.3f m)", name, off)
  wait(0.6); T.log("INFO %s: settled %.3f m up", name, Player.Car.Instance:GetMatrix():GetRow(3).y - was.y)
  shutNow(name); shot(name .. "_after")
  H.modCfg.jackAnimTime = 1.35
end
function MODE.filmjack() jackOne("filmjack", true) end
function MODE.jack() jackOne("jack", false) end
function MODE.io()
  for k, side in ipairs({ -1, 1 }) do
    if api().isOnFoot() then error("in the car first", 0) end
    ok(outBy("out " .. k, 1.3) > 0.95, "out %d: the door was open", k); shot("io_out")
    shutNow("out " .. k)
    local p, q = api().getPosition(), nil
    key("down", "UP"); wait(0.7); key("up", "UP"); q = api().getPosition()
    ok(p:Dist(q) > 0.7, "out %d: you walk, %.1f m", k, p:Dist(q))
    local m, half = mine()
    stand(m, half, side, 1.3, -0.4)
    ok(inBy("in " .. k, 2.6) > 0.95, "in %d: the door was open", k)
    shutNow("in " .. k)
    key("down", "UP"); wait(1.2); key("up", "UP"); shot("io_drive")
    ok(T.carSpeed() > 2, "in %d: it drives, %.1f m/s", k, T.carSpeed())
    key("down", "DOWN"); untilTrue(4, function() return T.carSpeed() < 0.6 end); key("up", "DOWN"); wait(0.3)
  end
end
function MODE.skip()
  key("tap", "E"); need(untilTrue(1, busy), "skip: getting out"); wait(0.3); key("tap", "E")
  ok(untilTrue(0.4, function() return not busy() end) and api().isOnFoot(), "skip: out at once"); shot("skip_out"); shutNow("skip out")
  local m, half = mine(); stand(m, half, -1, 1.3, 0.4)
  key("tap", "E"); need(untilTrue(1, busy), "skip: getting in"); wait(0.3); key("tap", "E")
  ok(untilTrue(0.4, function() return not busy() end) and not api().isOnFoot(), "skip: in at once"); shutNow("skip in")
end
function MODE.stars()
  calm = false; api().raiseWanted("test"); wait(0.3)
  outBy("stars out", 0.2); wait(0.5)
  local m, half = mine(); stand(m, half, -1, 1.0, 0.3)
  inBy("stars in", 0.3); ok(vehCarDoors.GetOpen() == 0, "stars: no door"); calm = true; wait(0.5)
end
function MODE.parked()
  getOut()
  -- (a Mustang somebody left, beside yours)
  local o = Player.Car:GetICS():GetMatrix()
  local p = o:GetRow(3) + o:GetRow(0) * 5
  local m = Matrix34(o.m00, o.m01, o.m02, o.m10, o.m11, o.m12, o.m20, o.m21, o.m22, p.x, p.y, p.z)
  local e = api().parkCar("vpbullet", 1, m); wait(1)
  stand(e.car.Instance:GetMatrix(), e.car.CarSim.Size.x / 2, 1, 1.3, 1.0); wait(0.5)
  local was = e.car.Instance:GetMatrix():GetRow(3); was = v(was.x, was.y, was.z)
  key("tap", "E"); need(untilTrue(1, busy), "parked: getting in"); wait(0.9); shot("parked_mid")
  ok(untilTrue(4, function() return not api().isOnFoot() end), "parked: in")
  n = n + 1; T.log("SHOT cd_%03d_parked_in", n)
  coroutine.yield()
  local off = Player.Car.Instance:GetMatrix():GetRow(3):Dist(was)
  ok(off < 0.1 and D().share() > 0, "parked: the body doesn't jump (%.3f m), the door still open (%.2f)", off, D().share())
  shutNow("parked"); ok(#api().parkedCars() == 1, "parked: your first car stays (%d)", #api().parkedCars())
end
function MODE.each(list)
  getOut()
  local m0 = Player.Car:GetICS():GetMatrix()
  local o = Matrix34(m0.m00, m0.m01, m0.m02, m0.m10, m0.m11, m0.m12, m0.m20, m0.m21, m0.m22, m0.m30, m0.m31, m0.m32)
  local at = 0
  for name in list:gmatch("[^,]+") do
    at = 1 - at  -- (two places, 11 m apart: yours is on the other)
    local p = o:GetRow(3) + o:GetRow(2) * (11 * at) + v(0, 0.1, 0)
    for _, e in ipairs({ table.unpack(api().parkedCars()) }) do api().removeParked(e) end
    local e = api().parkCar(name, 0, Matrix34(o.m00, o.m01, o.m02, o.m10, o.m11, o.m12, o.m20, o.m21, o.m22, p.x, p.y, p.z)); wait(0.8)
    local inst, half = e.car.Instance, e.car.CarSim.Size.x / 2
    local function where() return inst:GetMatrix() end
    if ok(D().shape(inst) ~= nil, "%s: has a door ('%s')", name, tostring(inst:GetName())) then
      stand(where(), half, -1, 1.3, 3.5)
      api().setCameraOverride(true)
      look(where(), -1, VIEWS.side[1], VIEWS.side[2]); wait(0.2); shot(name .. "_shut")
      D().to(inst, -1, 1, 0); wait(0.1); shot(name .. "_side")
      for _, k in ipairs({ "back", "near", "front" }) do look(where(), -1, VIEWS[k][1], VIEWS[k][2]); wait(0.1); shot(name .. "_" .. k) end
      D().to(inst, 1, 1, 0); look(where(), 1, VIEWS.near[1], VIEWS.near[2]); wait(0.1); shot(name .. "_right")
      T.log("INFO %s: cut in %.1f ms", name, vehCarDoors.GetCutMs())
      D().shut(); api().setCameraOverride(false)
      H.modCfg.doorEnterTime, H.modCfg.doorExitTime = 2, 2
      stand(where(), half, -1, 1.3, 1.0); wait(0.2)
      local was = where():GetRow(3); was = v(was.x, was.y, was.z)
      key("tap", "E"); need(untilTrue(1, busy), "%s: getting in", name)
      untilTrue(3, function() return D().share() > 0.9 end)
      for k = 1, 4 do n = n + 1; T.log("SHOT cd_%03d_%s_in%d", n, name, k); wait(0.3) end
      need(untilTrue(5, function() return not api().isOnFoot() end), "%s: in", name); coroutine.yield()
      local off = Player.Car.Instance:GetMatrix():GetRow(3):Dist(was)
      ok(off < 0.1, "%s: the body doesn't jump (%.3f m)", name, off)
      shutNow(name .. " in"); wait(0.6)
      key("tap", "E"); need(untilTrue(1, busy), "%s: getting out", name); wait(0.55)
      for k = 1, 4 do n = n + 1; T.log("SHOT cd_%03d_%s_out%d", n, name, k); wait(0.38) end
      need(untilTrue(4, function() return api().isOnFoot() and not busy() end), "%s: out", name)
      shutNow(name .. " out")
    end
  end
  H.modCfg.doorEnterTime, H.modCfg.doorExitTime = 1, 1
end
function MODE.roof()
  local m = Player.Car:GetICS():GetMatrix()
  local p = m:GetRow(3)
  Player.Car:GetICS():SetMatrix(Matrix34(-m.m00, -m.m01, -m.m02, -m.m10, -m.m11, -m.m12, m.m20, m.m21, m.m22, p.x, p.y + 0.5, p.z))
  -- (the game soon puts it on its wheels again: be quick)
  local low = untilTrue(1, function() return Player.Car.Instance:GetMatrix():GetRow(1).y < 0 end)
  wait(0.3); n = n + 1; T.log("SHOT cd_%03d_roof", n)
  T.log("INFO roof: over after %s s, %.1f m/s", tostring(low), T.carSpeed())
  local up = Player.Car.Instance:GetMatrix():GetRow(1).y
  need(up < 0, "roof: it lies on its roof (%.2f)", up)
  key("tap", "E"); need(untilTrue(1, function() return api().isOnFoot() end), "roof: out")
  ok(not api().jackInProgress() and vehCarDoors.GetOpen() == 0, "roof: at once, no door"); wait(1.0); shot("roof_out")
  up = Player.Car.Instance:GetMatrix():GetRow(1).y
  key("tap", "E"); local top = 0
  local got = untilTrue(3, function() top = math.max(top, vehCarDoors.GetOpen()); return not api().isOnFoot() end)
  ok(got and (up < 0.7) == (top == 0), "roof: in again (%.2f upright), the door %.2f open", up, top)
  wait(0.5)
end
function MODE.shoved()
  key("tap", "E"); need(untilTrue(1, function() return api().jackInProgress() end), "shoved: getting out"); wait(0.35)
  local m = Player.Car:GetICS():GetMatrix()
  local p = m:GetRow(3) + m:GetRow(0) * 3
  Player.Car:GetICS():SetMatrix(Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x, p.y, p.z))
  need(untilTrue(2, function() return not busy() end), "shoved: done"); wait(0.3); shot("shoved")
  local q = api().getPosition()
  local g = PHYS:Collide(v(q.x, q.y + 1, q.z), v(q.x, q.y - 3, q.z))
  local c, half = mine()
  local d = q - c:GetRow(3)
  ok(g and math.abs(g.Point.y - q.y) < 0.25 and math.abs(d:Dot(c:GetRow(0))) > half + 0.2, "shoved: on the ground, %.2f m from its side", math.abs(d:Dot(c:GetRow(0))) - half)
  stand(c, half, -1, 1.3, 0.4); inBy("shoved in", 3)
end
function MODE.bail()
  key("down", "UP"); need(untilTrue(12, function() return T.carSpeed() > 11 end), "bail: 11 m/s"); key("up", "UP")
  key("tap", "E"); local top = 0
  for k = 1, 6 do top = math.max(top, vehCarDoors.GetOpen()); n = n + 1; T.log("SHOT cd_%03d_bail", n); wait(0.28) end
  ok(api().isOnFoot() and top > 0.95, "bail: out, the door open (%.2f)", top); shutNow("bail"); wait(1.5)
end

function P.register(scenarios, t, h)
  T, H = t, h
  scenarios.cardoors = {
    { at = 30, run = function()
        local c = H.modCfg
        c.bustTime = 1e6
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.streetLife = false, false, false, false, false, false
        c.doors = true
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          wait(1.5)
          for mode in (os.getenv("MODTOWN_TEST_TO") or "own"):gmatch("[^+]+") do
            local name, arg = mode:match("^(%w+):?(.*)$")
            local good, err = pcall(MODE[name], arg)
            if not good and err ~= "stop" then ok(false, "%s: %s", mode, tostring(err)) end
            key("release", ""); held = nil
            api().setCameraOverride(false)
            if not good then shot("fail_" .. name); wait(0.5) end
          end
          T.log("INFO %d failed", fails); wait(0.3)
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if held then pcall(function() held:SetSpeedCap(0) end) end
        if not co then return end
        if calm then api().clearWanted("test") end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL cardoors: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.quit() end
      end },
    { at = 1e9, done = true },
  }
  -- (without traffic: nothing parks against the door)
  scenarios.cardoors_calm = setmetatable({ noTraffic = true }, { __index = scenarios.cardoors })
  for k, e in ipairs(scenarios.cardoors) do scenarios.cardoors_calm[k] = e end
end
return P
