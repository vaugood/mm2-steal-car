-- Modtown Madness 2 autotest: shooting from the car (shooting branch,
-- gun.lua). Registered from main.lua.
--
--   gun to=<mode> [city=london]
--         car      a traffic car held 25 m ahead: real F draws, F held
--                  shoots: it smokes, then is stopped; shots
--         moving   the same with the car driving on: it rolls to a stop
--         cop      a police car put 25 m ahead: wrecked by gunCopHits
--         wall     nothing to aim at: the shots go straight ahead
--         keys     the gun goes away by itself; F on foot draws it too (no look-back)
--         back     Left Ctrl held: looking back, F wrecks a police car behind
--         ped      a pedestrian: one hit, down, up again
--         chase    a real chase, driven by the autopilot: shooting back
--         tap      short looks and a bust while looking back: the camera
--         copcar, copfoot, coplow, copwait, copcost   cops shoot back: at the
--                  car, on foot, not at 3 stars, not in a head start; the cost
--         map      F doesn't turn the game's map round
--         smoke    puffs of five colours side by side
--         off      control, cfg gun false: F does nothing

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function G() return api().gun() end
local function st() return G().state() end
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
end
local function shot(n) T.log("SHOT %s", n); wait(0.4) end

-- the nearest live traffic car driving straight on, and you `back` m behind it
local held, chase, St = nil, nil, nil
local function behindTraffic(back)
  local here, best = T.carPos(), nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and api().reactions.live(amb) and amb.State == 0 and amb.Speed > 5 then
      local m = amb:GetMatrix()
      local p, b = m:GetRow(3), m:GetRow(2)
      local q = v(p.x + b.x * back, p.y + b.y * back, p.z + b.z * back)
      if math.abs(b.y) < 0.05 and api().copsight.lineClear(v(p.x, p.y + 1, p.z), v(q.x, q.y + 1, q.z)) then
        local d = p:Dist(here)
        if not best or d < best.d then best = { i = i, amb = amb, d = d, q = q, f = v(-b.x, 0, -b.z) } end
      end
    end
  end
  ok(best, "a traffic car to shoot at: #%s, %.0f m off", tostring(best and best.i), best and best.d or -1)
  H.CJ.placeCar(best.q, best.f)
  return best
end

local MODE = {}

local function shootAt(t, hold)
  held = hold and t or nil
  wait(1.0)
  T.log("KEYS tap F")
  ok(untilTrue(2, function() return st().out end), "F draws the gun")
  untilTrue(2, function() return st().target end)
  wait(0.3); shot("gun_aim")
  T.log("target %s #%s", tostring(st().target and st().target.kind), tostring(st().target and st().target.i))
  local first = st().target
  ok(first, "the crosshair is on a car")
  T.log("KEYS down F")
  wait(0.5); shot("gun_fire")
  -- (whichever car the crosshair is on: the first may turn off)
  local at = nil
  ok(untilTrue(6, function() for i, h in pairs(st().hurt) do if h.hits >= H.modCfg.gunSmokeHits then at = i end end return at end),
     "hit %d times", H.modCfg.gunSmokeHits)
  local n = untilTrue(8, function() return st().stopped > 0 end)
  for i, h in pairs(st().hurt) do if h.stop then at = i end end
  T.log("KEYS up F")
  if chase then T.log("KEYS up UP"); T.log("KEYS down SPACE"); chase = nil end
  ok(n, "stopped after %d shots", st().shots)
  held = nil
  local amb = AIMAP:Vehicle(at)
  local s = untilTrue(6, function() return amb.Speed < 0.1 end)
  ok(s, "standing still %.1f s later", s or -1)
  T.log("KEYS down UP"); wait(0.8); T.log("KEYS up UP"); T.log("KEYS down SPACE")
  wait(1.5); shot("gun_smoke")
  wait(4)
  ok(st().hurt[at] and amb.Speed < 0.1, "still standing 6 s later (%.2f m/s)", amb.Speed)
  shot("gun_smoke2")
end
function MODE.car() shootAt(behindTraffic(25), true) end
-- (real UP keeps you behind it)
function MODE.moving()
  local t = behindTraffic(18)
  chase = { amb = t.amb }
  shootAt(t, false)
end
function MODE.cop()
  behindTraffic(45)
  wait(0.5)
  local cop = AIMAP:Police(0)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local sim = cop.Car.CarSim
  sim.ResetPosition = v(p.x - b.x * 25, p.y - b.y * 25 + 0.3, p.z - b.z * 25)
  sim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  cop.ChasePlayers = false
  wait(1.0)
  local q = cop.Car.Instance:GetMatrix():GetRow(3)
  T.log("cop at %.1f %.1f %.1f, you at %.1f %.1f %.1f, back %.2f %.2f %.2f, damaged out %s, model %s", q.x, q.y, q.z, p.x, p.y, p.z, b.x, b.y, b.z,
        tostring(cop.IsDamagedOut), tostring(cop.Car.CarDamage.Name))
  shot("gun_cop0")
  T.log("KEYS tap F")
  ok(untilTrue(3, function() return st().target and st().target.kind == "cop" end), "the crosshair is on the police car")
  shot("gun_cop")
  T.log("KEYS down F")
  local n = untilTrue(8, function() return st().cops > 0 end)
  T.log("KEYS up F")
  local d = cop.Car.CarDamage
  ok(n and cop.IsDamagedOut, "wrecked after %d shots (damage %.0f of %.0f), stars %d", st().shots, d.DamageAmount, d.MaxDamage, api().getWanted())
  ok(api().getWanted() > 0, "wanted for it")
  wait(1.5); shot("gun_cop2")
end
-- smoke in five colours side by side, 12 m ahead
function MODE.smoke()
  local m = Player.Car.Instance:GetMatrix()
  local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local cols = { Vector4(1, 1, 1, 1), Vector4(0.6, 0.6, 0.6, 0.8), Vector4(0.3, 0.3, 0.3, 1), Vector4(0.1, 0.1, 0.1, 1), Vector4(1, 0.2, 0.2, 1) }
  local t0 = os.clock()
  while os.clock() - t0 < 2.5 do
    for k, c in ipairs(cols) do
      G().smoke(v(p.x - b.x * 12 + r.x * (k - 3) * 2.5, p.y + 1, p.z - b.z * 12 + r.z * (k - 3) * 2.5), true, c)
    end
    if not St and os.clock() - t0 > 1.5 then St = true; T.log("SHOT gun_smokes") end
    wait(0.05)
  end
end
function MODE.wall()
  H.modCfg.gunCone = 0
  T.log("KEYS tap F"); wait(0.6); shot("gun_wall")
  T.log("KEYS down F"); wait(1.5); shot("gun_wall2"); T.log("KEYS up F")
  ok(st().shots > 3 and st().hits == 0, "%d shots straight ahead, %d hits", st().shots, st().hits)
end
local function orient() return tostring(Player.HUD.Map:GetOrient()) end
local function copAt(k)  -- police #0 k m behind (-: ahead)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local cop = AIMAP:Police(0)
  local sim = cop.Car.CarSim
  sim.ResetPosition = v(p.x + b.x * k, p.y + b.y * k + 0.3, p.z + b.z * k)
  sim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  cop.ChasePlayers = false
  return cop
end
-- Left Ctrl held: the camera looks back, F shoots the police car behind;
-- let go: the camera you had is back. The same from the next camera (C)
function MODE.back()
  local near = Player.NearCam
  behindTraffic(45); wait(0.5)
  local cop = copAt(20); wait(1.0)
  ok(Player.CamView:IsCurrentCamera(near), "the near camera to start with")
  T.log("KEYS down LCTRL")
  local seen = untilTrue(2, function() return st().target and st().target.kind == "cop" end)
  local cp, me = cop.Car.Instance:GetMatrix():GetRow(3), T.carPos()
  local clear, at = api().copsight.lineClear(v(me.x, me.y + 1, me.z), v(cp.x, cp.y + 1, cp.z))
  T.log("police car %.1f m off, %.1f m higher, line clear %s (%s), damaged out %s", cp:Dist(me), cp.y - me.y, tostring(clear), tostring(at), tostring(cop.IsDamagedOut))
  if not seen then shot("gun_back") end
  ok(seen, "looking back: the crosshair is on the police car behind")
  wait(0.4); shot("gun_back")
  T.log("KEYS down F"); wait(0.6); shot("gun_back2")
  local n = untilTrue(6, function() return st().cops > 0 end)
  T.log("KEYS up F")
  ok(n and cop.IsDamagedOut, "wrecked after %d shots back, wanted %d", st().back, api().getWanted())
  shot("gun_back3")
  T.log("KEYS up LCTRL")
  ok(untilTrue(1, function() return Player.CamView:IsCurrentCamera(near) end), "let go: the near camera again")
  api().clearWanted(); wait(1); shot("gun_back4")
  T.log("KEYS tap C"); wait(1.5)
  local pov = not Player.CamView:IsCurrentCamera(near)
  T.log("KEYS down LCTRL"); wait(0.6)
  ok(Player.CamView:IsCurrentCamera(Player.XCam), "back again from the next camera")
  -- getting out while looking back
  T.log("KEYS tap E"); wait(0.3); T.log("KEYS up LCTRL"); wait(4)
  ok(api().isOnFoot() and not st().looking, "E while looking back: on foot")
  shot("gun_back5")
  T.log("KEYS tap E"); wait(5)
  ok(not api().isOnFoot() and pov, "back in the car")
  shot("gun_back6")
end
-- a real chase: the autopilot (real keys) drives off with stars, Left Ctrl
-- and F held 3 s of every 5; a chasing police car gets wrecked
function MODE.chase()
  behindTraffic(45); wait(0.5)
  copAt(40).ChasePlayers = true  -- (London's first cops can be 150 m off and never catch up)
  for _ = 1, 3 do api().raiseWanted("test") end
  if not H.pilot.start(false) then T.log("(autopilot: no route yet)") end
  local t0, last, look, looks, on, shots0 = os.clock(), os.clock(), false, 0, 0, 0
  local frames, shotAt, should, got, logAt = 0, 0, 0, 0, 0
  while os.clock() - t0 < 45 and st().cops < 1 do
    local now = os.clock()
    H.pilot.tick(now - last, 22)
    last = now
    local want = now - t0 > 6 and (now - t0) % 5 < 3
    if want ~= look then
      look = want
      if look then looks = looks + 1 end
      T.log("KEYS %s LCTRL", look and "down" or "up"); T.log("KEYS %s F", look and "down" or "up")
    end
    if look and st().looking then
      -- the nearest police car after you, and whether it should be aimed at
      local m = Player.Car.Instance:GetMatrix()
      local me, b, near = m:GetRow(3), m:GetRow(2), nil
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car and not cop.IsDamagedOut then
          local p = cop.Car.Instance:GetMatrix():GetRow(3)
          local dx, dz = p.x - me.x, p.z - me.z
          local d = math.sqrt(dx * dx + dz * dz)
          if not near or d < near.d then near = { i = i, d = d, p = p, off = math.deg(math.acos(math.max(-1, math.min(1, (dx * b.x + dz * b.z) / math.max(0.1, d))))) } end
        end
      end
      local could = near and near.d < 70 and near.off < 40
      if could then should = should + 1; if st().target then got = got + 1 end end
      if now - logAt > 0.5 then
        logAt = now
        T.log("look %d: nearest cop %.0f m, %.0f deg off straight back, line %s, target %s", looks, near and near.d or -1, near and near.off or -1,
              tostring(near and near.d < 100 and (api().copsight.lineClear(v(me.x, me.y + 1, me.z), v(near.p.x, near.p.y + 1, near.p.z)))), tostring(st().target and st().target.i))
      end
      frames = frames + 1
      if st().target then
        on = on + 1
        if st().target.kind ~= "cop" then T.log("RESULT FAIL looking back, but aiming at a %s", st().target.kind) end
      end
      if (now - t0) % 5 > 1.5 and now - shotAt > 4 and st().target then shotAt = now; T.log("SHOT gun_chase%d", looks) end
    end
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("KEYS release"); shot("gun_chase_end")
  T.log("chase: a police car was behind in range %.0f %% of the time looking back, aimed at in %.0f %% of that", 100 * should / math.max(1, frames), 100 * got / math.max(1, should))
  T.log("chase: %.0f s, %d looks, on a police car %.0f %% of them, %d shots back, %d hits, wrecked %d, wanted %d, speed %.0f", os.clock() - t0, looks,
        100 * on / math.max(1, frames), st().back, st().hits, st().cops, api().getWanted(), T.carSpeed())
  ok(st().hits > 0, "hit a chasing police car")
end
-- the camera comes back however short the look, and after a bust during one
function MODE.tap()
  local near = Player.NearCam
  for k, s in ipairs({ 0.05, 0.1, 0.2, 0.4, 0.1 }) do
    T.log("KEYS down LCTRL"); wait(s); T.log("KEYS up LCTRL"); wait(1.2)
    ok(Player.CamView:IsCurrentCamera(near) and not st().looking, "tap %d (%.2f s): the near camera again", k, s)
  end
  shot("gun_tap")
  local x = Player.XCam
  local d0, h0, l0 = x.Distance, x.Height, x.AzimuthLock
  T.log("KEYS down LCTRL"); wait(0.8)
  ok(st().looking and x.Distance ~= d0, "looking back")
  api().forceRespawn("busted"); wait(1); shot("gun_bust"); wait(6)
  T.log("KEYS up LCTRL"); wait(1)
  ok(api().isOnFoot() and not st().looking and Player.CamView:IsCurrentCamera(x), "busted while looking back: on foot, its camera")
  shot("gun_bust2")
  T.log("KEYS tap E"); wait(5)
  ok(not api().isOnFoot() and Player.CamView:IsCurrentCamera(near), "in the car: the near camera")
  ok(math.abs(x.Distance - d0) < 0.01 and math.abs(x.Height - h0) < 0.01 and x.AzimuthLock == l0, "the orbit camera's own settings are back (%.2f, %.2f)", x.Distance, x.Height)
  shot("gun_bust3")
end
-- a pedestrian in front: one hit, down, up again
function MODE.ped()
  local best
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and ped.State == 0 then
      local p = ped.Position
      local d = p:Dist(T.carPos())
      if d < 150 and (not best or d < best.d) then
        for a = 0, 7 do
          local f = v(math.sin(a * 0.785), 0, math.cos(a * 0.785))
          local q = p - f * 18
          local g = PHYS:Collide(q + v(0, 2, 0), q - v(0, 2, 0))
          if g and math.abs(g.Point.y - p.y) < 0.4 and api().copsight.lineClear(q + v(0, 1.2, 0), p + v(0, 1.2, 0)) then
            best = { i = i, d = d, q = v(q.x, g.Point.y + 0.6, q.z), f = f }
            break
          end
        end
      end
    end
  end
  ok(best, "a pedestrian to aim at")
  H.CJ.placeCar(best.q, best.f)
  H.modCfg.gunPedLast = -3  -- (this test: people before cars)
  wait(0.8); T.log("KEYS tap F"); wait(0.5); shot("gun_ped0")
  T.log("ped #%d at %.1f of you, state %d, supported %s, active %s; target %s", best.i, AIMAP:Pedestrian(best.i).Position:Dist(T.carPos()),
        AIMAP:Pedestrian(best.i).State, tostring(api().peddodge.ready()), tostring(api().peddodge.isActive(best.i)), tostring(st().target and st().target.kind))
  ok(untilTrue(8, function() return st().target and st().target.kind == "ped" end), "the crosshair is on a pedestrian")
  shot("gun_ped")
  local t = st().target
  ok(t and t.kind == "ped", "still on one")
  T.log("KEYS tap F")
  ok(untilTrue(2, function() return st().peds == 1 end), "one hit")
  local i = t.i
  ok(untilTrue(1, function() return api().peddodge.isActive(i) end), "ped #%d goes down", i)
  wait(0.5); shot("gun_ped2"); wait(0.4); shot("gun_ped3")
  local up = untilTrue(12, function() return not api().peddodge.isActive(i) end)
  ok(up, "up again %.1f s later, state %s", up or -1, tostring(AIMAP:Pedestrian(i).State))
end
-- cops shoot back (copguns.lua). `stars` stars, a police car 20 m behind you
-- that sees you, no busts
local function cg() return api().copguns().state() end
local function share() local d = Player.Car.CarDamage; return d.DamageAmount / d.MaxDamage end
local function underFire(stars, k)
  behindTraffic(45); wait(0.5)
  H.modCfg.bustTime, H.modCfg.footCop = 1e6, false
  local cop = copAt(k or 20)
  for _ = 1, stars do api().raiseWanted("test") end
  cop.ChasePlayers = true
  return cop
end
function MODE.copcar()
  underFire(4)
  ok(untilTrue(15, function() return cg().shots > 0 end), "they shoot at 4 stars")
  shot("gun_cg_car")
  ok(untilTrue(25, function() return cg().car > 0 end), "a hit on the car, damage %.3f", share())
  shot("gun_cg_car2")
  -- the shot itself, looking back (its line kept 1 s for the picture)
  H.modCfg.copGunTracer = 1
  T.log("KEYS down LCTRL"); wait(0.6)
  local s0 = cg().shots
  ok(untilTrue(10, function() return cg().shots > s0 end), "another shot"); shot("gun_cg_back")
  T.log("KEYS up LCTRL"); wait(0.3)
  H.modCfg.copGunTracer = 0.1
  -- never past copGunCarMax
  local d = Player.Car.CarDamage
  d.DamageAmount = d.MaxDamage * 0.84
  local n = cg().hits
  ok(untilTrue(40, function() return cg().hits >= n + 3 end), "three more hits")
  ok(share() < 0.86, "damage stays at %.3f", share())
  shot("gun_cg_car3")
end
function MODE.copfoot()
  underFire(4); wait(0.5)
  T.log("KEYS tap E"); wait(3)
  ok(api().isOnFoot(), "on foot")
  ok(untilTrue(30, function() return cg().foot > 0 end), "hit on foot, health %d", api().getHealth())
  shot("gun_cg_foot")
  ok(api().getHealth() < 100 and not api().respawnPending(), "hurt, still up")
  local t0, h0, n0 = os.clock(), api().getHealth(), cg().foot
  H.modCfg.copGunFootHit = 40
  local gone = untilTrue(40, function() return api().respawnPending() == "wasted" end)
  ok(gone, "WASTED (hits made bigger)")
  shot("gun_cg_foot2"); wait(8)
  ok(api().getHealth() == 100 and api().getWanted() == 0, "back with full health, no stars")
end
function MODE.coplow()
  underFire(3); wait(20)
  ok(api().getWanted() == 3 and cg().shots == 0, "3 stars for 20 s: %d shots", cg().shots)
end
function MODE.copwait()  -- a mission's head start
  underFire(4)
  local x = require("scripts/ModtownMadness/chasefix")
  x.headStart("test", 12)
  local s0 = cg().shots
  local early = untilTrue(11, function() return cg().shots > s0 end)
  ok(not early, "no shot in the head start")
  ok(untilTrue(20, function() return cg().shots > s0 end), "they shoot after it")
end
-- how much it costs: 50 s of a 5-star chase, driven by the autopilot; the
-- control is cfg=copGuns:false
function MODE.copcost()
  underFire(5, 40)
  H.modCfg.bustTime = 1e6
  H.pilot.start(false)
  local t0, last, near, frames, busts, i = os.clock(), os.clock(), 0, 0, 0, 0
  while os.clock() - t0 < 50 do
    local now = os.clock()
    H.pilot.tick(now - last, 25); last = now
    if now - t0 > 12 * (i + 1) then i = i + 1; T.log("SHOT gun_cost%d", i) end
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("COST %.0f s, wanted %d, %d shots, %d hits, %d blocked; bullets %.2f of the car, damage in all %.2f", os.clock() - t0, api().getWanted(), cg().shots, cg().hits, cg().blocked, cg().car, share())
end
-- the same on foot at 5 stars, standing for 20 s, then running for 20 s
function MODE.copfootcost()
  underFire(5, 20); wait(0.5)
  T.log("KEYS tap E"); wait(3)
  ok(api().isOnFoot(), "on foot")
  for _, how in ipairs({ "standing", "running" }) do
    if how == "running" then T.log("KEYS down UP"); T.log("KEYS down SPACE") end
    local t0, h0, s0, n0 = os.clock(), api().getHealth(), cg().shots, cg().foot
    untilTrue(20, function() return api().respawnPending() ~= nil end)
    T.log("COST %s %.0f s: health %.0f to %.0f, %d shots, %d hits (%d health of them)", how, os.clock() - t0, h0, api().getHealth(), cg().shots - s0, cg().foot - n0, (cg().foot - n0) * H.modCfg.copGunFootHit)
    shot("gun_fc_" .. how)
    if api().respawnPending() then break end
  end
end
-- does F turn the game's map round (its "Rotating Map" key)?
function MODE.map()
  Player.HUD.Map:SetMapMode(1); wait(0.5)
  local a = orient(); T.log("KEYS tap F"); wait(0.6); local b = orient(); T.log("KEYS tap F"); wait(0.6)
  T.log("orient %s, F: %s, F: %s", a, b, orient())
  ok(a == b and b == orient(), "F leaves the map's way round alone")
end
function MODE.keys()
  H.modCfg.gunAway = 3
  T.log("KEYS tap F"); ok(untilTrue(2, function() return st().out end), "out"); wait(4)
  ok(not st().out and st().shots == 0, "away by itself, %d shots", st().shots)
  T.log("KEYS tap E"); wait(4)
  ok(api().isOnFoot(), "on foot")
  T.log("KEYS tap F"); wait(1)
  ok(st().out and st().foot and st().shots == 0, "F on foot: drawn")
  T.log("KEYS down LCTRL"); wait(0.5); T.log("KEYS up LCTRL")
  ok(not st().looking and api().isDown(), "Left Ctrl on foot: the dive, no looking back")
end
function MODE.off()
  T.log("KEYS tap F"); wait(1); T.log("KEYS down F"); wait(1.5); T.log("KEYS up F")
  ok(not st().out and st().shots == 0, "control: gun off, F does nothing")
  shot("gun_off")
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.gun = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        local mode = os.getenv("MODTOWN_TEST_TO") or "car"
        co = coroutine.create(function() wait(2.0); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        if chase then
          local up = T.carSpeed() < chase.amb.Speed + 1 and T.carPos():Dist(chase.amb:GetMatrix():GetRow(3)) > 14
          if up ~= chase.up then chase.up = up; T.log("KEYS %s UP", up and "down" or "up") end
        end
        if held and held.amb then held.amb:SetSpeedCap(0) end
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL gun: %s", tostring(err)) end
          T.log("shots %d hits %d drawn %d, draw error %s, smoke error %s, sound playing %s", st().shots, st().hits, st().drawn, tostring(G().lastError), tostring(st().smokeErr), tostring(st().heard))
          T.quit()
        end
      end },
  }
end

return F
