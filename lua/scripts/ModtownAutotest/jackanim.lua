-- Modtown Madness 2 autotest: the moves of a carjack (jackanim.lua) and C on
-- foot (carjack-anim). jackmoves to=<mode>[+<mode>...] [city=london], real keys:
--   film    at the driver's door, slowed down, a picture every 0.35 s
--   filmside  the same from the passenger's side; filmfoot: the camera on foot
--   real    at full speed: in within the time, the driver out, nobody left bent
--   side    from the passenger's side
--   stars   at 1 star: in within carjackPause
--   skip    E again: in at once, the driver out
--   gone    the car vanishes meanwhile: on foot, upright, E works again
--   bust    a bust meanwhile
--   police  a police car; filmpolice: slowed down
--   cam     C on foot: never the parked car's camera, first person and back
--   resetjack  the mod's reset meanwhile, then out again and on
--   again   at 1 star, E again: not in any sooner
--   long    a bus or a lorry, slowed down; van: a van; limo; hill: a tall one on a slope
--   off     jackAnim = false: as before
local P = {}
local T, H, co
local held, calm = nil, true  -- (calm: no stars, whatever you do)

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function J() return modsystem.getMod("modtownmadness").jackanim end
local fails = 0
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
local n = 0
local function shot(name) n = n + 1; T.log("SHOT jm_%03d_%s", n, name) end
local function groundY(p) local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z)); return g and g.Point.y end
local function side()
  local s = H.modCfg.carjackDriverSide
  return s[string.lower(tostring(MMSTATE.CityName))] or s.default
end

local function getOut()
  if api().isOnFoot() then return end
  wait(0.6); key("tap", "E")
  need(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() and not api().jackInProgress() end), "on foot"); wait(0.4)
end

local used = {}
-- beside the nearest traffic car on `s` (1 right), 2 m out and 1.5 m back; it is held
-- (long: true a bus or a lorry, "van" a tall one no longer than a pickup, "limo", "hill" a tall one on a slope)
local function beside(s, long)
  local function dims(a)
    local h = a.Instance:GetData().Size.y
    return h, a.FrontBumperDistance + a.BackBumperDistance, long and J().along(a.FrontBumperDistance, a.BackBumperDistance, h) or 0
  end
  local function kind(a)
    local h, len = dims(a)
    if long == "van" then return h > 2.1 and len <= 6.5 end
    if long == "limo" then return h <= 2.1 and len > 6.5 end
    if long == "hill" then return h > 2.1 and math.abs(a:GetMatrix():GetRow(2).y) > 0.08 end
    return not long or h > 2.1 and len > 6.5
  end
  local here, best = api().getPosition(), nil
  local function look() for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and not used[i] and api().reactions.live(amb) and amb.State == 0 then
      local m = amb:GetMatrix()
      local c, x, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
      local half = math.max(amb.LSideDistance, amb.RSideDistance)
      local q = c + x * (s * (half + 1.7)) + b * (1.5 - select(3, dims(amb)))
      local y = groundY(q)
      if half < (long and 2 or 1.3) and kind(amb) and (long == "hill" or math.abs(b.y) < 0.06) and y and math.abs(y - c.y) < 1.5 and J().canFilm(m, amb.FrontBumperDistance, amb.BackBumperDistance, half, s, (dims(amb))) then
        local d = c:Dist(here)
        if not best or d < best.d then best = { i = i, amb = amb, d = d, q = v(q.x, y, q.z), x = x * -s } end
      end
    end
  end return best end
  -- (the rare ones: wait for one to come by)
  untilTrue(long and 50 or 0.1, look)
  need(best, "a car to take"); held, used[best.i] = best.amb, true
  api().placePed(best.q, math.atan(best.x.x, best.x.z))
  untilTrue(3, function() return best.amb.Speed < 0.1 end); wait(0.2)
  local m = best.amb:GetMatrix()
  local half = math.max(best.amb.LSideDistance, best.amb.RSideDistance)
  best.q = m:GetRow(3) + m:GetRow(0) * (s * (half + 1.7)) + m:GetRow(2) * (1.5 - select(3, dims(best.amb)))
  best.q.y = groundY(best.q) or best.q.y
  api().placePed(best.q, math.atan(best.x.x, best.x.z)); wait(0.9)
  T.log("INFO the car: %.2f m high, %.2f m long, its seat %.2f m ahead of the centre, slope %.2f", (dims(best.amb)), select(2, dims(best.amb)), J().along(best.amb.FrontBumperDistance, best.amb.BackBumperDistance, (dims(best.amb))), -m:GetRow(2).y)
  return best
end

local function pictures(name, every, most)
  local t0 = os.clock()
  untilTrue(most, function()
    if os.clock() - t0 > 0 then shot(name); t0 = os.clock() + every end
    return not api().jackInProgress()
  end)
  untilTrue(2.1, function() if os.clock() - t0 > 0 then shot(name .. "_after"); t0 = os.clock() + every end end)
end
local function film(name, s, long)
  getOut()
  local c = H.modCfg
  local was, cap = c.jackAnimTime, c.enterCamShot
  c.jackAnimTime = 5
  beside(s, long); shot(name .. "_before"); wait(0.35)
  key("tap", "E"); untilTrue(1, function() return api().jackInProgress() end)
  pictures(name, 0.35, 8)
  c.jackAnimTime = was
  ok(not api().isOnFoot(), "%s: in the car", name)
  held = nil
end
local MODE = {}
function MODE.film() H.modCfg.carjackDriverFallChance = 1; H.modCfg.carjackKerbFallOnRoad = true; film("film", side()) end
function MODE.long() film("long", side(), true) end
function MODE.van() film("van", side(), "van") end
function MODE.limo() film("limo", side(), "limo") end
function MODE.hill() film("hill", side(), "hill") end
function MODE.filmside() film("filmside", -side()) end
function MODE.filmfoot() H.modCfg.enterCamShot = false; film("filmfoot", side()); H.modCfg.enterCamShot = true end

local function take(name, limit, during)
  local d0 = api().carjack.stats().spawned
  local s0 = api().jackStats().done
  key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "%s: started", name)
  local t0 = os.clock()
  if during then during() end
  local got = untilTrue(4, function() return not api().jackInProgress() end)
  local took = os.clock() - t0
  ok(got and not api().isOnFoot() and api().jackStats().done == s0 + 1 and took <= limit, "%s: in after %.2f s (at most %.2f)", name, took, limit)
  held = nil
  local ds = api().carjack.drivers()
  ok(api().carjack.stats().spawned == d0 + 1 and ds[#ds] and ds[#ds].phase ~= "pulled", "%s: the driver is out (%s)", name, ds[#ds] and ds[#ds].phase or "none")
  local d, at = ds[#ds], ds[#ds] and ds[#ds].pos
  wait(1.2)
  if d and at then T.log("INFO %s: at %.1f %.2f %.1f, ground %s, car's road %.2f", name, d.pos.x, d.entry.p:GetMatrix():GetRow(3).y, d.pos.z, tostring(groundY(d.pos)), d.door.y) end
  if d and at then ok(math.abs(d.entry.p:GetMatrix():GetRow(3).y - (groundY(d.pos) or 1e9)) < 0.3, "%s: his feet are on the ground, %s", name, d.phase) end
end
function MODE.real() getOut(); beside(side()); take("real", 2.6, function() wait(0.7); shot("real") end); shot("real_after"); wait(0.4) end
function MODE.side() getOut(); beside(-side()); take("side", 2.6, function() wait(0.7); shot("side") end); shot("side_after"); wait(0.4) end
function MODE.stars()
  getOut(); beside(side())
  calm = false; api().raiseWanted("test"); wait(0.1)
  take("stars", H.modCfg.carjackPause + 0.1, function() wait(0.25); shot("stars") end); shot("stars_after"); wait(0.4)
  calm = true
end
function MODE.skip() getOut(); beside(side()); take("skip", 0.75, function() wait(0.45); key("tap", "E") end); shot("skip_after"); wait(0.4) end
function MODE.gone()
  getOut(); beside(side()); key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "gone: started")
  wait(0.7)
  need(untilTrue(1, function() if held then held.Instance.Flags = 0 end return not api().jackInProgress() end), "gone: aborted"); held = nil
  ok(api().isOnFoot(), "gone: not in it")
  wait(0.5); shot("gone"); wait(0.4)
  local p = api().getPosition()
  ok(api().isOnFoot() and math.abs(p.y - (groundY(p) or 1e9)) < 0.3, "gone: on foot, on the ground")
  local q = p; key("down", "UP"); wait(1); key("up", "UP"); p = api().getPosition()
  ok(p:Dist(q) > 1, "gone: walks on, %.1f m", p:Dist(q)); shot("gone_walk"); wait(0.4)
  beside(side()); take("gone, next car", 2.6)
end
function MODE.again()
  getOut(); beside(side())
  calm = false; api().raiseWanted("test"); wait(0.1)
  key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "again: started")
  local t0 = os.clock(); wait(0.15); key("tap", "E")
  ok(untilTrue(2, function() return not api().jackInProgress() end) and os.clock() - t0 > H.modCfg.carjackPause - 0.08, "again: in after %.2f s", os.clock() - t0)
  held = nil; wait(0.6); calm = true
end
function MODE.resetjack()
  getOut(); beside(side()); key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "reset: started")
  wait(0.4)
  modsystem.getMod("modtownmadness").onReset(); held = nil; wait(0.4); shot("reset")
  ok(not api().jackInProgress() and not api().isOnFoot() and J().state == nil, "reset: in your car, the moves are over")
  local ds = api().carjack.drivers()
  for _, d in ipairs(ds) do ok(d.phase ~= "pulled", "reset: the driver is let go (%s)", d.phase) end
  getOut()
  ok(api().getPed().SnapToGround == true, "reset: your feet follow the ground")
  beside(side()); take("reset, next car", 2.6)
end
function MODE.bust()
  getOut(); beside(side()); key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "bust: started"); calm = false
  wait(1.0); api().forceRespawn("busted"); wait(0.3); shot("bust"); held = nil
  ok(not api().jackInProgress() and J().state == nil, "bust: the moves are over")
  need(untilTrue(14, function() return not api().respawnPending() end), "bust: released"); wait(1); shot("bust_after"); wait(0.4); calm = true
end
local function cop()
  local m = Player.Car.Instance:GetMatrix()
  local c, b, x = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local k = AIMAP:Police(0)
  k.Car.CarSim.ResetPosition = v(c.x - b.x * 11, c.y + 0.5, c.z - b.z * 11)
  k.Car.CarSim.ResetRotation = math.atan(b.x, b.z); k:Reset(); k.ChasePlayers = false; wait(1)
  m = k.Car.Instance:GetMatrix(); c, b, x = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local s = side()
  local q = c + x * (s * (k.Car.CarSim.Size.x / 2 + 1.6)) + b * 1.2
  q.y = groundY(q) or q.y
  api().placePed(q, math.atan(-s * x.x, -s * x.z)); wait(0.6)
end
function MODE.police()
  getOut(); H.placeOnOpenRoad(T); wait(1); cop(); shot("police_before"); wait(0.3)
  key("tap", "E")
  need(untilTrue(1.5, function() return api().jackInProgress() end), "police: started")
  wait(0.8); shot("police")
  ok(untilTrue(4, function() return not api().isOnFoot() end) and tostring(api().getCarName()):find("cop"), "police: in a %s", tostring(api().getCarName()))
  -- (it stays where it stood: it was put 0.5 m up once, and fell)
  local function body() return Player.Car.Instance:GetMatrix():GetRow(3).y end
  local top, low, first = -1e9, 1e9, body()
  untilTrue(1.2, function() local y = body(); top, low = math.max(top, y), math.min(low, y) end)
  ok(top - low < 0.08, "police: it doesn't drop as you take it (%.3f m; first %.3f over its lowest)", top - low, first - low)
  wait(1.5); shot("police_after"); wait(0.4); api().clearWanted("test")
end
function MODE.cam()
  getOut()
  local far, other = 0, 0
  local function watch(s, first)
    local t0, done = os.clock(), nil
    untilTrue(s, function()
      local c = Player.CamView.CurrentCamera
      local d = c:GetMatrix():GetRow(3):Dist(api().getPosition())
      far = math.max(far, d)
      if not Player.CamView:IsCurrentCamera(Player.XCam) then other = other + 1 end
      if not done and api().isFirstPerson() == first then done = os.clock() - t0 end
    end)
    return done
  end
  -- (well away from the car: its camera would show)
  key("down", "UP"); wait(1.5); key("up", "UP"); wait(0.5); shot("cam0")
  for k = 1, 3 do
    key("tap", "C"); local a = watch(0.5, true); shot("cam_first"); watch(0.8, true)
    key("tap", "C"); local b = watch(0.5, false); shot("cam_third"); watch(0.8, false)
    ok(a and b and a < 0.35 and b < 0.35, "cam: first person after %.2f s, third after %.2f", a or -1, b or -1)
  end
  ok(far < 8 and other <= 6, "cam: never further than %.1f m from you, %d frames of another camera", far, other)
end
function MODE.off()
  H.modCfg.jackAnim = false
  getOut(); beside(side()); take("off", H.modCfg.carjackPause + 0.1); ok(J().state == nil, "off: no moves")
  H.modCfg.jackAnim = true
end

function P.register(scenarios, t, h)
  T, H = t, h
  scenarios.jackmoves = {
    { at = 30, run = function()
        local c = H.modCfg
        c.bustTime = 1e6
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.streetLife = false, false, false, false, false, false
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          wait(1.5)
          for mode in (os.getenv("MODTOWN_TEST_TO") or "real"):gmatch("[^+]+") do
            local good, err = pcall(MODE[mode])
            if not good and err ~= "stop" then ok(false, "%s: %s", mode, tostring(err)) end
            key("release", ""); held = nil
            if not good then shot("fail_" .. mode); wait(0.5) end
          end
          T.log("INFO %d failed", fails); wait(0.3)
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if held then pcall(function() held:SetSpeedCap(0) end) end
        if not co then return end
        if calm then api().clearWanted("test") end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL jackmoves: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end
return P
