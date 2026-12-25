-- Modtown Madness 2 autotest: shooting from the car (shooting branch,
-- gun.lua). Registered from main.lua.
--
--   gun to=<mode> [city=london]
--         car      a traffic car held 25 m ahead: real F draws, F held
--                  shoots: it smokes, then is stopped; shots
--         moving   the same with the car driving on: it rolls to a stop
--         cop      a police car put 25 m ahead: wrecked by gunCopHits
--         wall     nothing to aim at: the shots go straight ahead
--         keys     F on foot does nothing; the gun goes away by itself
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
function MODE.keys()
  H.modCfg.gunAway = 3
  T.log("KEYS tap F"); ok(untilTrue(2, function() return st().out end), "out"); wait(4)
  ok(not st().out and st().shots == 0, "away by itself, %d shots", st().shots)
  T.log("KEYS tap E"); wait(4)
  ok(api().isOnFoot(), "on foot")
  T.log("KEYS tap F"); wait(1)
  ok(not st().out and st().shots == 0, "F on foot: nothing")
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
