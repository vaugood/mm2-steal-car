-- Modtown Madness 2 autotest: burning cars, shot panic, bailing out (gta-boom
-- branch, boom.lua). Registered from main.lua.
--
--   boom to=<mode> [city=london]
--         (cfg=boom:false, or the part's own switch, is each one's control:
--         it FAILs, except off)
--     shot panic
--         panic      on foot among people: one shot, they run, dive, arms up
--         paniccar   the same from the car
--         honk       behind a traffic car: one honks (cfg=boomPanicHorn:0)
--     traffic and police cars
--         traffic    F held at a traffic car on foot: stopped, on fire, the
--                    driver runs, it explodes, the wreck can't be got into
--         trafficcar the same from the car
--         cop        a police car
--         near       a blast 5 m from you: hurt, down, up again
--         close      1 m from you: WASTED only if it takes all your health
--         incar      one 5 m from your car: damaged, not on fire
--         shove      the car you left near one is pushed
--     your own car
--         own        full damage, you stay in: countdown, bang, WASTED, a new car
--         ownreal    the same after a real crash with the damage near full
--         ownout     full damage at speed, E: out, it rolls on and goes off
--         owndash    the same from the dashboard and with the small map on
--         ownfix     mended before it goes off: the fire is out
--         ownmend    the game's own mending in the middle: burns on
--         ownroof    on its roof, not at full damage: no fire
--         ownjob     on a delivery: no fire
--         ownstreet  the same with the hot car (streetlife.lua)
--         ownbody    on fire with a tank body bought, mended by the game: burns on,
--                    the hospital line. ownbody_x: the body doesn't know: must FAIL
--         ownmoved   put somewhere else while it burns: out
--         ownbust    busted while it burns: the new car doesn't
--         ownswap    into another car while it burns: the one left goes off
--         level      a fire at the level's end, and a new level
--     jumping out
--         bail       E at 4, 8, 15, 25 and 40 m/s
--         bailfly    the flight out of the door in pictures, then the old start
--         bailreset  a reset in mid-air
--         bailmany   25 places in the city: never in a wall, the water or the car
--                    (control: cfg=bailSafe:false, here and for bailwater)
--         bailwall   walls both sides: refused
--         bailwater  along sf's waterfront
--         slow       E below maxExitSpeed: the usual way out
--         keys       driven there with UP, then E
--     cost           ms a frame, nothing going on and a fire
--     off            boom false: as before
--     probe_*        raw engine calls, none of boom.lua

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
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
local function shot(n) T.log("SHOT bm_%s", n); wait(0.4) end
local function key(how, k) T.log("KEYS %s %s", how, k) end

local MODE = {}

-------------------------------------------------------------------------------
-- probes (raw engine calls, none of boom.lua)
-------------------------------------------------------------------------------
local function dmg() return Player.Car.CarDamage end
-- your car at full damage: what does the game itself do with it?
local function watchWreck(s, name)
  local d = dmg()
  d:AddDamage(d.MaxDamage * 1.02)
  local p0, n = T.carPos(), 0
  local t0 = os.clock()
  while os.clock() - t0 < s do
    local t = os.clock() - t0
    if t >= n then
      local vel = Player.Car:GetICS().Velocity
      T.log("PROBE %s t %.1f damage %.2f max %s moved %.1f speed %.1f onfoot %s near cam %s", name, t, d.DamageAmount / d.MaxDamage,
            tostring(Player.IsMaxDamaged), T.carPos():Dist(p0), vel:Mag(), tostring(api().isOnFoot()), tostring(Player.CamView:IsCurrentCamera(Player.NearCam)))
      n = n + 1
      if n == 2 or n == 8 then T.log("SHOT bm_%s_%d", name, n) end
    end
    coroutine.yield()
  end
end
function MODE.probe_wreck()
  key("down", "UP"); wait(2)
  watchWreck(14, "wreckcar"); key("up", "UP")
end
function MODE.probe_wreckfoot()
  key("tap", "E"); wait(4)
  watchWreck(14, "wreckfoot")
end
-- a stand-in thrown up, its parts off
function MODE.probe_shell()
  local m = Player.Car.Instance:GetMatrix()
  local c, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local cars = {}
  for k, name in ipairs({ "vpbug", "vpcab", "va_sedans_s" }) do
    local car = vehCar()
    car:Init(name, 0, 0, false, false)
    local p = v(c.x - b.x * 14 + r.x * (k - 2) * 5, c.y + 0.3, c.z - b.z * 14 + r.z * (k - 2) * 5)
    car.CarSim.ResetPosition = p
    car:Reset()
    car:GetICS():SetMatrix(Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x, p.y, p.z))
    Level:Reparent(car.Instance)
    cars[k] = car
  end
  local function run(s, fn)
    local t0 = os.clock()
    while os.clock() - t0 < s do
      for _, car in ipairs(cars) do car.CarSim.Handbrake = 1; car.CarSim.Brake = 1; PHYS:DeclareMover(car.Instance, 2, 0x1B) end
      if fn then fn() end
      coroutine.yield()
    end
  end
  run(1.5); T.log("SHOT bm_shell0"); run(0.4)
  for k, car in ipairs(cars) do
    local i = car.Instance
    T.log("PROBE shell %d mass %s", k, tostring(car:GetICS().Mass))
    T.log("PROBE shell %d room %s breakables %s wheels %s", k, tostring(i.CurrentRoom), tostring(i.Breakables), tostring(i.WheelBreakables))
    local ok1, e1 = pcall(function() i.Breakables:EjectAll(i.CurrentRoom) end)
    local ok2, e2 = true, "skipped"
    if k ~= 2 then ok2, e2 = pcall(function() i:EjectOneshot() end) end
    T.log("PROBE shell %d parts %s %s, wheels %s %s", k, tostring(ok1), tostring(e1), tostring(ok2), tostring(e2))
    local d = car.CarDamage
    d:AddDamage(d.MaxDamage)
    local ics = car:GetICS()
    ics.Velocity = v(0, 6 + k, 0)
    ics.AngVelocity = v(b.x * 2, 0.5, b.z * 2)
  end
  run(0.35); T.log("SHOT bm_shell1"); run(0.5); T.log("SHOT bm_shell2"); run(3); T.log("SHOT bm_shell3"); run(0.5)
  for k, car in ipairs(cars) do
    local p = car:GetICS():GetPosition()
    T.log("PROBE shell %d came down at %.1f %.1f %.1f, up %.2f", k, p.x - c.x, p.y - c.y, p.z - c.z, car:GetICS():GetMatrix():GetRow(1).y)
  end
end
-- your car left to roll: what the parked car does at 20 m/s, and with its speed kept up
function MODE.probe_roll()
  for _, how in ipairs({ "parked", "kept" }) do
    H.placeOnOpenRoad(T); wait(0.7)
    local ics = Player.Car:GetICS()
    local b = Player.Car.Instance:GetMatrix():GetRow(2)
    ics.Velocity = v(-b.x * 20, 0, -b.z * 20)
    coroutine.yield()
    Player.Car:SetDrivable(false, 3)
    local p0, t0, n = T.carPos(), os.clock(), 0
    local s = 20
    while os.clock() - t0 < 4 do
      local t = os.clock() - t0
      local vel = ics.Velocity
      if how == "kept" then
        s = 20 - 2 * t
        local l = math.max(0.1, math.sqrt(vel.x * vel.x + vel.z * vel.z))
        if l > 2 then ics.Velocity = v(vel.x / l * s, vel.y, vel.z / l * s) end
      end
      if t >= n * 0.5 then
        n = n + 1
        T.log("PROBE roll %s t %.1f moved %.1f speed %.1f yaw %.2f", how, t, T.carPos():Dist(p0), vel:Mag(), ics.AngVelocity.y)
        if n == 3 then T.log("SHOT bm_roll_%s", how) end
      end
      coroutine.yield()
    end
    Player.Car:SetDrivable(true, 3)
  end
end
-- the explosion wave, loaded by boom.lua at the level's start
function MODE.probe_sound()
  local snd = api().boom().sound()
  ok(snd.loaded, "the explosion wave is loaded")
  snd.play(1.0); wait(0.1)
  ok(snd.playing(), "it plays")
  local t = untilTrue(12, function() return not snd.playing() end)
  ok(t, "it stops by itself after %.1f s", (t or 0) + 0.1)
end
-- the damage held just under full every frame: does the game leave the car alone?
function MODE.probe_hold()
  H.modCfg.boomOwn = false
  key("down", "UP"); wait(1.5)
  local d = dmg()
  d:AddDamage(d.MaxDamage * 1.02)
  coroutine.yield()
  local t0, n = os.clock(), 0
  while os.clock() - t0 < 8 do
    if d.DamageAmount > 0.99 * d.MaxDamage then d.DamageAmount = d.MaxDamage * 0.98 end
    if os.clock() - t0 >= n then n = n + 1; T.log("PROBE hold t %d damage %.2f speed %.1f", n - 1, d.DamageAmount / d.MaxDamage, T.carSpeed()) end
    coroutine.yield()
  end
end

-------------------------------------------------------------------------------
-- boom.lua
-------------------------------------------------------------------------------
local function BM() return api().boom() end
local function S() return BM().state() end
local function G() return api().gun().state() end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function lineAt(a, b) return (api().copsight.lineClear(v(a.x, a.y + 1.2, a.z), v(b.x, b.y + 1.2, b.z))) end
local function groundY(p) local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z)); return g and g.Point.y end
local held, heard, said = {}, {}, {}
F.each = function()
  for _, a in ipairs(held) do if api().reactions.live(a) then a:SetSpeedCap(0) end end
end
local function begin()
  BM().listen("test", function(e) heard[#heard + 1] = e end)
  api().watchHud(function(text) said[#said + 1] = text; T.log("INFO HUD '%s'", text) end)
end
local function wasSaid(pat) for _, x in ipairs(said) do if x:find(pat) then return true end end return false end
local function getOut()
  key("tap", "E")
  ok(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() end), "on foot")
  wait(0.3)
end
-- a traffic car driving straight on, held, and a free spot `back` m behind it, `side` m aside
local function behind(back, side)
  local here, best = T.carPos(), nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and api().reactions.live(amb) and amb.State == 0 and amb.Speed > 3 then
      local m = amb:GetMatrix()
      local p, b = m:GetRow(3), m:GetRow(2)
      local q = v(p.x + b.x * back - b.z * side, p.y + b.y * back, p.z + b.z * back + b.x * side)
      local y = groundY(q)
      if math.abs(b.y) < 0.05 and y and math.abs(y - p.y) < 1.5 and lineAt(q, p) then
        local d = p:Dist(here)
        if not best or d < best.d then best = { i = i, amb = amb, d = d, q = v(q.x, y, q.z), f = v(-b.x, 0, -b.z) } end
      end
    end
  end
  ok(best, "a traffic car: #%s, %.0f m off", tostring(best and best.i), best and best.d or -1)
  held[#held + 1] = best.amb
  return best
end
local function footBehind(back)
  getOut()
  local t = behind(back, 2.5)
  api().placePed(t.q, 0)
  local function look() local c = t.amb:GetMatrix():GetRow(3); api().setHeading(math.atan(c.x - t.q.x, c.z - t.q.z)) end
  look(); wait(0.6); look()
  return t
end
local function copAhead(k)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  if api().isOnFoot() then local h = api().getHeading(); p, b = api().getPosition(), v(-math.sin(h), 0, -math.cos(h)) end
  local q = v(p.x - b.x * k, p.y, p.z - b.z * k)
  local cop = AIMAP:Police(0)
  cop.Car.CarSim.ResetPosition = v(q.x, (groundY(q) or p.y) + 0.5, q.z)
  cop.Car.CarSim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset(); cop.ChasePlayers = false
  return cop
end
-- F held till something burns, then till it goes off
local function shootTillBang(name, kind, turn)
  key("tap", "F"); wait(0.5)
  key("down", "F")
  local t = untilTrue(35, function() if turn then turn() end return S().stats.fires > 0 end)
  key("up", "F")
  ok(t, "on fire %.1f s after F went down, %d shots", t or -1, G().shots)
  local f = S().fires[1]
  ok(f.kind == kind and BM().burning() == 1 and select(2, BM().burning()) == nil, "burning() 1, a %s #%s, %.1f s left", f.kind, tostring(f.i), f.left)
  wait(0.9); T.log("SHOT bm_%s_fire1", name)
  T.log("INFO %d particles, %s puffs kept back, gun.lua's %s kept back, error %s", BM().particles(), tostring(S().kept), tostring(G().smokeKept), tostring(S().err or G().smokeErr or BM().lastError))
  local out = #api().carjack.drivers()
  wait(1.5); T.log("SHOT bm_%s_fire2", name)
  ok(out > 0, "%d driver(s) out and running", out)
  ok(untilTrue(6, function() return S().stats.blasts > 0 end), "it goes off")
  wait(0.12); T.log("SHOT bm_%s_bang1", name); wait(0.3); T.log("SHOT bm_%s_bang2", name); wait(0.7); T.log("SHOT bm_%s_bang3", name)
  ok(#heard == 1 and heard[1].what == kind and heard[1].byPlayer, "listeners told once: %s, byPlayer %s", heard[1] and heard[1].what, tostring(heard[1] and heard[1].byPlayer))
  wait(3); shot(name .. "_wreck")
  return f
end
local function crimesOf(kind) local n = 0; for _, c in ipairs(api().crimes()) do if c.kind == kind then n = n + 1 end end return n end

function MODE.traffic()
  local t = footBehind(16)
  local f = shootTillBang("traffic", "traffic")
  ok(crimesOf("explosion") == 1, "one crime 'explosion'")
  ok(S().stats.shells == 1 and f.entry, "a wreck of the mod's own in its place")
  local c = f.entry.car:GetICS():GetMatrix()
  local p, up = c:GetRow(3), c:GetRow(1)
  T.log("INFO wreck %.1f m from where it stood, up %.2f", p:Dist(heard[1].pos), up.y)
  -- E beside it: no
  local h = api().getHeading()
  api().placePed(v(p.x - math.sin(h) * 2.8, groundY(p) or p.y, p.z - math.cos(h) * 2.8), h); wait(0.5)
  key("tap", "E"); wait(1.0); shot("traffic_toast")
  ok(api().isOnFoot() and wasSaid("toast"), "E beside the wreck: refused, and says why")
  ok(untilTrue(25, function() return #S().fires == 0 end), "it stops smoking")
end
function MODE.trafficcar()
  local t = behind(18, 0)
  H.CJ.placeCar(v(t.q.x, t.q.y + 0.5, t.q.z), t.f); wait(1)
  shootTillBang("tcar", "traffic")
  T.log("INFO your car's damage %.2f", dmg().DamageAmount / dmg().MaxDamage)
end
function MODE.cop()
  getOut()
  H.modCfg.bustTime, H.modCfg.copGuns = 1e6, false
  H.modCfg.gunPeds, H.modCfg.boomHitsTraffic = false, 1e6
  -- (shot at, it's after you and drives round the traffic: turn with it; the
  -- car is marked, or the traffic in front of it burns first)
  local cop = copAhead(16); wait(1)
  api().gun().prefer("cop", 0)
  local f = shootTillBang("cop", "cop", function()
    local p, c = api().getPosition(), cop.Car.Instance:GetMatrix():GetRow(3)
    api().setHeading(math.atan(c.x - p.x, c.z - p.z))
  end)
  ok(AIMAP:Police(f.i).IsDamagedOut, "the police car is a wreck")
end
-- a police car you shot burns orange, siren or not, wherever the cops are; the
-- game's rule for engine smoke has the picture of black smoke by then (control)
function MODE.probe_copshot()
  getOut()
  H.modCfg.bustTime, H.modCfg.copGuns, H.modCfg.boomFuse, H.modCfg.boomHurt = 1e6, false, 1e6, 0
  H.modCfg.gunPeds, H.modCfg.boomHitsTraffic = false, 1e6
  local cop = copAhead(16); wait(1)
  api().gun().prefer("cop", 0)
  key("tap", "F"); wait(0.5); key("down", "F")
  ok(untilTrue(35, function()
    local p, c = api().getPosition(), cop.Car.Instance:GetMatrix():GetRow(3)
    api().setHeading(math.atan(c.x - p.x, c.z - p.z))
    return S().stats.fires > 0
  end), "it burns")
  key("up", "F")
  local B, mine, game = BM(), BM().rule(), vehCarDamage.EngineSmokeRule
  local function look(name, s)
    wait(s or 1.2)
    T.log("PROBE copshot %s: siren %s, picture %s, the game's %s", name, tostring(cop.Car.Siren.Active), tostring(mine.TexFrameStart), tostring(game.TexFrameStart))
    T.log("SHOT bm_cs_%s", name); wait(0.3)
  end
  look("asis")
  local on = false
  local each = F.each
  F.each = function() each(); if on ~= nil then cop.Car.Siren.Active = on end end
  look("nosiren", 1.5)
  on = nil
  local c = cop.Car.Instance:GetMatrix():GetRow(3)
  local h = api().getHeading()
  B.blast(v(c.x - math.cos(h) * 7, c.y + 0.5, c.z + math.sin(h) * 7), { what = "test", radius = 0.1 }); wait(0.2); T.log("SHOT bm_cs_beside"); wait(3)
  api().setHeading(h + 2.4); wait(1); local p = api().getPosition()
  B.blast(v(p.x + math.sin(h + 2.4) * 14, p.y + 0.5, p.z + math.cos(h + 2.4) * 14), { what = "test", radius = 0.1 }); wait(0.2); T.log("SHOT bm_cs_away"); wait(3)
  api().setHeading(h); wait(1)
  mine.TexFrameStart, mine.TexFrameEnd = 2, 2; look("control")
  mine.TexFrameStart, mine.TexFrameEnd = 0, 0; look("again")
  F.each = each
end

-------------------------------------------------------------------------------
-- panic
-------------------------------------------------------------------------------
-- a spot on the ground with the most people within 25 m
local function crowd()
  local best
  local ps = {}
  for i = 0, AIMAP.NumPedestrians - 1 do
    local q = AIMAP:Pedestrian(i)
    if q and q.State == 0 and q.Position:Dist(T.carPos()) < 250 then ps[#ps + 1] = q.Position end
  end
  for _, p in ipairs(ps) do
    local n = 0
    for _, q in ipairs(ps) do if q:Dist(p) < 25 then n = n + 1 end end
    if not best or n > best.n then best = { n = n, p = p } end
  end
  ok(best and best.n >= 4, "%d people within 25 m of a spot", best and best.n or 0)
  return best.p
end
local function panicShot(name)
  local dodge = api().peddodge
  local seen = {}
  api().peddodge.trace = function(fmt, ...)
    local ok1, x = pcall(string.format, fmt, ...)
    x = ok1 and x or fmt
    local k = x:find("runs off") and "run" or x:find("dives") and "dive" or x:find("braces") and "brace" or nil
    if k then seen[k] = (seen[k] or 0) + 1 end
  end
  key("tap", "F"); wait(0.6)
  shot(name .. "0")
  key("tap", "F"); wait(0.5); T.log("SHOT bm_%s1", name); wait(0.6); T.log("SHOT bm_%s2", name); wait(0.8); T.log("SHOT bm_%s3", name)
  key("down", "F"); wait(4.2); key("up", "F")
  T.log("INFO %d shots, panics %d, queued %d, honks %d; run %d dive %d brace %d", G().shots, S().stats.panics, S().stats.startled, S().stats.honks,
        seen.run or 0, seen.dive or 0, seen.brace or 0)
  local near = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a and api().reactions.live(a) and a:GetMatrix():GetRow(3):Dist(api().isOnFoot() and api().getPosition() or T.carPos()) < 25 then near = near + 1 end
  end
  T.log("INFO traffic within 25 m now: %d, last to honk #%s", near, tostring(S().stats.honker))
  if name == "honk" then ok(S().stats.honks > 0, "%d honk(s)", S().stats.honks) return end
  ok(G().shots >= 8, "%d shots", G().shots)
  ok(S().stats.panics >= 3 and S().stats.panics <= 5, "%d panics in 6 s", S().stats.panics)
  local kinds = 0; for _ in pairs(seen) do kinds = kinds + 1 end
  ok((seen.run or 0) + (seen.dive or 0) + (seen.brace or 0) >= 4 and kinds >= 2, "at least four react, in %d ways", kinds)
end
function MODE.panic()
  H.modCfg.gunPeds, H.modCfg.gunRange, H.modCfg.footGunRange = false, 1, 1
  getOut()
  local p = crowd()
  api().placePed(p, 0); wait(0.8)
  panicShot("panic")
end
-- behind a traffic car: somebody honks (control: cfg=boomPanicHorn:0)
function MODE.honk()
  H.modCfg.gunPeds, H.modCfg.gunRange = false, 1
  local t = behind(9, 0)
  H.CJ.placeCar(v(t.q.x, t.q.y + 0.5, t.q.z), t.f); wait(0.5)
  panicShot("honk")
end
function MODE.paniccar()
  H.modCfg.gunPeds, H.modCfg.gunRange = false, 1
  local p = crowd()
  -- the road nearest them
  local q = api().respawnSpotFor("wasted", p)
  local near, bd
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and api().reactions.live(amb) then
      local m = amb:GetMatrix(); local d = m:GetRow(3):Dist(p)
      if d < 30 and (not bd or d < bd) then near, bd = m, d end
    end
  end
  if near then local b, c = near:GetRow(2), near:GetRow(3); H.CJ.placeCar(v(c.x + b.x * 9, c.y + 0.4, c.z + b.z * 9), v(-b.x, 0, -b.z))
  else H.CJ.placeCar(v(p.x, p.y + 0.6, p.z), v(0, 0, 1)) end
  wait(1)
  panicShot("paniccar")
end

-------------------------------------------------------------------------------
-- a blast near you
-------------------------------------------------------------------------------
local function ahead(k) local p, h = api().getPosition(), api().getHeading(); return v(p.x + math.sin(h) * k, p.y + 0.5, p.z + math.cos(h) * k) end
function MODE.near()
  getOut()
  BM().blast(ahead(5), { what = "test" })
  local h = api().getHealth()
  wait(0.12); T.log("SHOT bm_near1"); wait(0.3); T.log("SHOT bm_near2"); wait(0.6); T.log("SHOT bm_near3")
  ok(h < 80 and h > 50 and api().isDown(), "health %d, down", h)
  ok(untilTrue(4, function() return not api().isDown() end), "up again"); shot("near4")
  api().setHealth(20)
  BM().blast(ahead(4), { what = "test" }); wait(0.2)
  ok(api().getHealth() == 5 and not api().respawnPending(), "with 20 health, 4 m off: %d left", api().getHealth())
  untilTrue(4, function() return not api().isDown() end)
  key("tap", "C"); ok(untilTrue(2, function() return api().isFirstPerson() end), "first person"); wait(0.5)
  api().setHealth(100); BM().blast(ahead(6), { what = "test" })
  wait(0.12); T.log("SHOT bm_near5_fp"); wait(0.4); T.log("SHOT bm_near6_fp"); wait(1.0); T.log("SHOT bm_near7_fp"); wait(0.5)
  local h2 = api().getHealth()
  untilTrue(4, function() return not api().isDown() end)
  BM().blast(ahead(14), { what = "test" }); wait(0.2)
  ok(api().getHealth() == h2 and not api().isDown(), "14 m off: nothing")
end
function MODE.close()
  getOut()
  BM().blast(ahead(1), { what = "test" }); wait(0.2)
  ok(api().getHealth() == 30 and not api().respawnPending(), "1 m off: %d left", api().getHealth())
  untilTrue(4, function() return not api().isDown() end)
  BM().blast(ahead(1), { what = "test" }); wait(0.2)
  ok(api().respawnPending() == "wasted", "again: WASTED"); shot("close")
  ok(untilTrue(12, function() return not api().respawnPending() end) and api().getHealth() == 100, "back, health %d", api().getHealth())
end
function MODE.incar()
  local m = Player.Car.Instance:GetMatrix()
  local c, b = m:GetRow(3), m:GetRow(2)
  key("down", "UP"); wait(1); key("up", "UP")
  for n = 1, 5 do
    m = Player.Car.Instance:GetMatrix(); c, b = m:GetRow(3), m:GetRow(2)
    BM().blast(v(c.x - b.x * 5, c.y, c.z - b.z * 5), { what = "test" })
    wait(0.1); T.log("SHOT bm_incar%d", n); wait(0.7)
    T.log("INFO blast %d: damage %.2f", n, dmg().DamageAmount / dmg().MaxDamage)
  end
  local x = dmg().DamageAmount / dmg().MaxDamage
  ok(x > 0.4 and x <= 0.91 and not BM().burning(), "damage %.2f, no fire", x)
end
function MODE.shove()
  getOut()
  local m = Player.Car.Instance:GetMatrix()
  local c, r = m:GetRow(3), m:GetRow(0)
  local p0 = v(c.x, c.y, c.z)
  api().placePed(v(c.x - r.x * 14, c.y, c.z - r.z * 14), math.atan(r.x, r.z)); wait(0.5)
  BM().blast(v(c.x - r.x * 2, c.y, c.z - r.z * 2), { what = "test" })
  wait(0.15); T.log("SHOT bm_shove1"); wait(2); shot("shove2")
  ok(T.carPos():Dist(p0) > 0.7, "your car moved %.1f m", T.carPos():Dist(p0))
end

-------------------------------------------------------------------------------
-- your own car
-------------------------------------------------------------------------------
local function push(speed)
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  Player.Car:GetICS().Velocity = v(-b.x * speed, -b.y * speed, -b.z * speed)
end
local function wreckIt() local d = dmg(); d:AddDamage(d.MaxDamage * 1.02) end
local function onFire()
  wreckIt()
  local t = untilTrue(1, function() return S().own end)
  ok(t, "full damage: your car burns")
end
function MODE.own()
  key("down", "UP"); wait(1.5)
  onFire(); wait(1.2); T.log("SHOT bm_own1"); wait(1.5); T.log("SHOT bm_own2")
  ok(T.carSpeed() > 5, "it still drives: %.1f m/s", T.carSpeed())
  ok(untilTrue(7, function() return S().stats.blasts > 0 end), "it goes off"); key("up", "UP")
  wait(0.12); T.log("SHOT bm_own3"); wait(0.4); T.log("SHOT bm_own4"); wait(0.8); T.log("SHOT bm_own5")
  ok(api().respawnPending() == "wasted", "you with it: %s", tostring(api().respawnPending()))
  for k = 6, 1, -1 do ok(wasSaid("Get out: " .. k), "line 1 counted %d", k) end
  ok(heard[1] and heard[1].what == "own" and not heard[1].byPlayer, "listeners told: own")
  ok(untilTrue(12, function() return not api().respawnPending() end), "back"); wait(2); shot("own6")
  ok(not BM().burning() and not BM().hot("own") and dmg().DamageAmount == 0, "the car at the kerb is a sound one")
  local c = Player.Car.Instance:GetMatrix(); local q = c:GetRow(3) - c:GetRow(0) * 2.2
  api().placePed(q, 0); wait(0.3); key("tap", "E")
  ok(untilTrue(6, function() return not api().isOnFoot() end), "and you get into it")
end
-- a real crash with the damage near full: driven at the houses beside the road. The
-- game sees the full damage first, stops the car and mends it
function MODE.ownreal()
  local d = dmg()
  local t
  for k = 1, 6 do
    local m = Player.Car.Instance:GetMatrix(); local c, r = m:GetRow(3), m:GetRow(0)
    local g = k % 2 == 0 and -1 or 1
    H.CJ.placeCar(v(c.x, c.y + 0.3, c.z), v(r.x * g, 0, r.z * g)); wait(0.4)
    d.DamageAmount = d.MaxDamage * 0.97
    push(28)
    t = untilTrue(3, function() return S().own end)
    if t then T.log("INFO crash %d", k) break end
  end
  ok(t, "a crash set it on fire"); T.log("SHOT bm_ownreal1")
  key("down", "UP")
  local t0 = os.clock()
  while os.clock() - t0 < 7 and S().stats.blasts == 0 do T.log("INFO %.1f m/s, damage %.2f", T.carSpeed(), d.DamageAmount / d.MaxDamage); wait(0.7) end
  key("up", "UP"); T.log("SHOT bm_ownreal2")
  wait(0.3)
  ok(S().stats.blasts == 1 and api().respawnPending() == "wasted", "it burned %.1f s and went off", os.clock() - t0)
end
function MODE.ownout()
  key("down", "UP"); wait(3)
  onFire(); wait(0.2); T.log("INFO %.1f m/s", T.carSpeed())
  key("tap", "E")
  ok(untilTrue(2, function() return api().isOnFoot() end), "E: out"); key("up", "UP")
  wait(0.3); T.log("SHOT bm_ownout1"); wait(0.5); T.log("SHOT bm_ownout2")
  ok(untilTrue(8, function() return S().stats.blasts > 0 end), "it goes off, %.0f m from you", api().getPosition():Dist(T.carPos()))
  wait(0.12); T.log("SHOT bm_ownout3"); wait(0.4); T.log("SHOT bm_ownout4"); wait(3); shot("ownout5")
  ok(not api().respawnPending() and api().getHealth() > 5, "you're alive, health %d", api().getHealth())
  ok(BM().hot("own"), "the car is toast")
  local c = T.carPos(); api().placePed(v(c.x + 2.6, c.y, c.z), 0); wait(0.5)
  key("tap", "E"); wait(1)
  ok(api().isOnFoot() and wasSaid("toast"), "E at it: refused, and says why"); shot("ownout6")
  wait(6); ok(BM().hot("own") and dmg().DamageAmount > 0, "still a wreck 10 s later (the game mends one in 3.5 s)")
end
function MODE.owndash()
  Player.HUD.Map:SetMapMode(1); wait(0.4)
  onFire(); wait(0.5)
  for k = 1, 6 do key("tap", "C"); wait(0.55); T.log("SHOT bm_owndash%d", k) end
  untilTrue(4, function() return S().stats.blasts > 0 end); wait(0.15); T.log("SHOT bm_owndash7"); wait(0.8); T.log("SHOT bm_owndash8"); wait(0.4)
  ok(api().respawnPending() == "wasted", "WASTED")
end
function MODE.ownfix()
  onFire(); wait(2.3)
  api().shop.stats().repairs = api().shop.stats().repairs + 1; Player.Car:ClearDamage(); wait(0.3)  -- (as shop.lua does)
  ok(not BM().burning() and wasSaid("Fire's out"), "mended: the fire is out"); shot("ownfix")
  key("down", "UP"); wait(6); key("up", "UP"); ok(T.carSpeed() > 3, "and it drives"); ok(S().stats.blasts == 0 and not api().respawnPending(), "no bang")
end
-- the game's own mending, 3 s after a full damage it saw (probe_hold): burns on
function MODE.ownmend()
  onFire(); wait(3); Player.Car:ClearDamage(); wait(0.3)
  ok(BM().burning() and dmg().DamageAmount > 0.9 * dmg().MaxDamage, "mended by the game: it burns on")
  ok(untilTrue(6, function() return S().stats.blasts > 0 end), "and goes off")
end
function MODE.ownroof()
  local m = Player.Car.Instance:GetMatrix()
  local d = dmg(); d:AddDamage(d.MaxDamage * 0.9)
  Player.Car:GetICS():SetMatrix(Matrix34(-m.m00, -m.m01, -m.m02, -m.m10, -m.m11, -m.m12, m.m20, m.m21, m.m22, m.m30, m.m31 + 1, m.m32))
  local n, t0 = 0, os.clock()
  while os.clock() - t0 < 12 do
    if d.DamageAmount >= d.MaxDamage then d.DamageAmount = 0.95 * d.MaxDamage end
    if Player.Car.Instance:GetMatrix():GetRow(1).y < 0 then n = n + 1 end
    if BM().burning() then break end
    coroutine.yield()
  end
  shot("ownroof")
  ok(n > 60 and not BM().burning(), "%d frames on the roof, no fire", n)
end
-- the body gives back part of what a knock adds, and the fire puts the damage back
-- after the game's own mending: not a knock
function MODE.ownbody(broken)
  local P = require("scripts/ModtownMadness/persist")
  P.setExtra("up_body", "2"); P.earn("test", 5000)
  if broken then local hot = BM().hot; BM().hot = function(x) if x == "own" then return false end return hot(x) end end
  local d = dmg()
  onFire(); wait(0.3)
  local low, given, t0, mended = 1, 0, os.clock(), nil
  local t = untilTrue(8, function()
    if S().stats.blasts > 0 then return true end
    if not mended and os.clock() - t0 > 2.5 then mended = os.clock(); Player.Car:ClearDamage() end
    if mended and os.clock() - mended < 0.3 then return end
    low, given = math.min(low, d.DamageAmount / d.MaxDamage), math.max(given, api().upgrades().spared())
  end)
  ok(low > 0.97 and given < 0.001, "with a tank body: damage %.3f at least, %.3f given back", low, given)
  ok(t, "it goes off %.1f s later", t or -1)
  ok(untilTrue(12, function() return not api().respawnPending() and wasSaid("^Hospital") end), "back"); wait(0.3); shot("ownbody")
  ok(wasSaid("mind the bang"), "the hospital line knows why")
end
function MODE.ownbody_x() MODE.ownbody(true) end
function MODE.ownstreet() MODE.ownjob(api().streetlife()) end
function MODE.ownjob(who)
  local mod = modsystem.getMod("modtownmadness")
  local D = who or api().jobs.delivery
  local real = D.busy
  D.busy = function() return true end
  wreckIt(); wait(2)
  ok(not BM().burning(), "on a job: no fire"); wait(4)
  ok(dmg().DamageAmount == 0, "the game mends it itself, as before")
  D.busy = real
  onFire(); wait(0.5); D.busy = function() return true end; wait(0.3)
  ok(not BM().burning(), "a job begins: the fire is out"); D.busy = real
end
-- the game takes the car out of the water (or anything else puts it elsewhere)
function MODE.ownmoved()
  onFire(); wait(1)
  local c = T.carPos(); H.CJ.placeCar(v(c.x + 60, c.y + 1, c.z), v(0, 0, 1)); wait(0.2)
  ok(not BM().burning() and not BM().hot("own"), "moved 60 m in one go: the fire is out"); wait(7)
  ok(S().stats.blasts == 0 and not api().respawnPending(), "no bang")
end
function MODE.ownbust()
  onFire(); wait(1); api().forceRespawn("busted"); wait(0.5); shot("ownbust")
  ok(not BM().burning(), "busted: the fire is out")
  ok(untilTrue(12, function() return not api().respawnPending() end), "released"); wait(7)
  ok(S().stats.blasts == 0 and not BM().hot("own"), "no bang, the car is a sound one")
end
function MODE.ownswap()
  local t = footBehind(10)
  onFire()
  local m = t.amb:GetMatrix(); local c, r = m:GetRow(3), m:GetRow(0)
  local q = v(c.x - r.x * 2.2, c.y, c.z - r.z * 2.2); q.y = groundY(q) or c.y
  api().placePed(q, math.atan(r.x, r.z)); wait(0.3)
  key("tap", "E"); held = {}
  ok(untilTrue(5, function() return not api().isOnFoot() end), "in the other car"); wait(0.2)
  ok(not S().own and BM().burning() == 1 and S().fires[1].kind == "parked", "the one you left burns on, this one doesn't")
  ok(untilTrue(8, function() return S().stats.blasts > 0 end), "it goes off"); wait(1)
  ok(not api().respawnPending() and not BM().hot("own"), "you're fine")
end
local FLAG = "modtown_boom_level.txt"
function MODE.level()
  local f = io.open(FLAG, "r")
  local second = f ~= nil
  if f then f:close(); os.remove(FLAG) end
  ok(not BM().burning() and BM().sound().loaded, "%s level: nothing burns, the sound is loaded", second and "second" or "first")
  if second then
    MODE.traffic(); return
  end
  local t = footBehind(16)
  key("tap", "F"); wait(0.4); key("down", "F")
  ok(untilTrue(25, function() return BM().burning() end), "a car burns"); key("release", "")
  f = io.open(FLAG, "w"); f:write("1"); f:close()
  T.log("ending the level (Game:BeDone)"); Game:BeDone(); wait(60)
end

-------------------------------------------------------------------------------
-- jumping out
-------------------------------------------------------------------------------
-- watches a jump: the least room between you and your car's body, walls, water
local function watchJump(s)
  local size = Player.Car.CarSim.Size
  local r = { gap = math.huge, drop = 0, wall = 0 }
  local t0, p0, y = os.clock(), api().getPosition(), nil
  while os.clock() - t0 < s and not api().respawnPending() do
    local p = api().getPosition()
    local m = Player.Car.Instance:GetMatrix()
    local d = p - m:GetRow(3)
    local lx = math.abs(d.x * m.m00 + d.y * m.m01 + d.z * m.m02) - size.x / 2
    local lz = math.abs(d.x * m.m20 + d.y * m.m21 + d.z * m.m22) - size.z / 2
    local gap = lx > 0 and lz > 0 and math.sqrt(lx * lx + lz * lz) or math.max(lx, lz)
    if math.abs(d.y) < 2.5 and gap < r.gap then r.gap, r.gapAt = gap, os.clock() - t0 end
    r.trace = r.trace or {}
    if #r.trace < 8 then
      local f = api().lastFly()
      r.trace[#r.trace + 1] = string.format("%.3f:%.2f/%.2f h%.2f", os.clock() - t0, lx, lz, f and f.h or -1)
    end
    if y then
      r.drop = math.max(r.drop, y - p.y)
      if math.abs(y - p.y) > 0.5 then
        local f = api().lastFly()
        T.log("INFO step %.2f -> %.2f at %.2f s, flight %s, %s", y, p.y, os.clock() - t0, tostring(f and f.h), T.vecStr(p))
      end
    end
    y = p.y
    coroutine.yield()
  end
  r.slid = flat(api().getPosition(), p0)
  local p = api().getPosition()
  for a = 0, 7 do
    if PHYS:Collide(v(p.x, p.y + 0.9, p.z), v(p.x + math.sin(a * 0.785) * 0.25, p.y + 0.9, p.z + math.cos(a * 0.785) * 0.25)) then r.wall = r.wall + 1 end
  end
  r.ground = groundY(p); r.wasted = api().respawnPending()
  return r
end
function MODE.bail()
  for _, s in ipairs({ 4, 8, 15, 25, 40 }) do
    H.placeOnOpenRoad(T); wait(0.5)
    api().setHealth(100)
    push(s); wait(0.05); local v0 = T.carSpeed(); key("tap", "E")
    ok(untilTrue(1.5, function() push(s) return api().isOnFoot() end), "E at %.1f m/s: out", v0)
    local n0 = os.clock()
    T.log("SHOT bm_bail%d_1", s)
    local r = watchJump(0.5); T.log("SHOT bm_bail%d_2", s)
    local r2 = watchJump(0.6); T.log("SHOT bm_bail%d_3", s)
    local r3 = watchJump(2.2); T.log("SHOT bm_bail%d_4", s)
    local b = S().lastBail
    local want = 100 - math.floor(math.max(0, math.min(50, (b.speed - 5) * 1.5)))
    ok(math.abs(api().getHealth() - want) < 1, "health %.0f (%.1f m/s)", api().getHealth(), b.speed)
    ok(math.min(r.gap, r2.gap, r3.gap) > 0.2, "never nearer than %.2f m to the car", math.min(r.gap, r2.gap, r3.gap))
    ok(not api().isDown() and not r3.wasted and r3.wall == 0, "on your feet, slid %.1f m", r.slid + r2.slid)
    local d = T.carPos():Dist(api().getPosition())
    ok(s < 8 or d > s * 0.6, "the car rolled on: %.0f m off", d)
    wait(0.3)
    local c = Player.Car.Instance:GetMatrix(); local w = untilTrue(8, function() return T.carSpeed() < 1 end)
    c = Player.Car.Instance:GetMatrix(); api().placePed(c:GetRow(3) - c:GetRow(0) * 2.2, 0); wait(0.3); key("tap", "E")
    ok(untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end), "back in after the car had stopped (%.1f s)", w or -1)
  end
end
-- (bail-fly) one jump per picture, later each time; then the same with the old
-- start. Every frame of the first half second goes into the log.
local flyOnce
function flyOnce(name, delay, s, try)
  if api().isOnFoot() then modsystem.getMod("modtownmadness").onReset(); wait(0.3) end
  H.placeOnOpenRoad(T); wait(0.4); api().setHealth(100)
  if api().isOnFoot() then T.log("INFO %s: not in the car", name); return false end
  local before = api().lastFly()
  push(s); wait(0.05); key("tap", "E")
  -- (a picture is about 0.1 s late: asked for with the key, it shows the first moment)
  local asked = delay < 0
  if asked then T.log("SHOT fly_%s", name) end
  local out = untilTrue(1.5, function() push(s) return api().isOnFoot() end)
  local t0 = os.clock()
  while os.clock() - t0 < 1.0 do
    local f, p = api().lastFly(), api().getPosition()
    if not asked and os.clock() - t0 >= delay then asked = true; T.log("SHOT fly_%s", name) end
    if os.clock() - t0 < 0.6 then T.log("INFO %s %.3f: h %.2f, at %s", name, os.clock() - t0, f and f.h or 0, T.vecStr(p)) end
    coroutine.yield()
  end
  local f = api().lastFly()
  if f == before then f = nil end  -- (no flight this time)
  local had = api().getHealth()
  wait(2.2)
  if api().getHealth() < had - 1 and (try or 1) < 4 then  -- (run over after it: the traffic's doing)
    T.log("INFO %s: hit by the traffic afterwards, once more", name); wait(3)
    return flyOnce(name, delay, s, (try or 1) + 1)
  end
  return out and api().isOnFoot() and not api().isDown() and not api().respawnPending(), f
end
function MODE.bailfly()
  local delays = { -1, 0, 0.1, 0.2, 0.35, 0.6 }
  for i, d in ipairs(delays) do
    local good, f = flyOnce("new" .. i, d, 15)
    ok(good and f and f.frame and f.frame >= H.modCfg.bailFlyFrame, "jump %d: starts at frame %s after %s tries, up to %.2f m, back on your feet", i, tostring(f and f.frame), tostring(f and f.waits), f and f.top or -1)
    local p = api().getPosition(); local g = groundY(p)
    ok(g and math.abs(p.y - g) < 0.15, "feet on the road (%.2f m)", g and p.y - g or -1)
  end
  H.modCfg.bailFly = false
  for i, d in ipairs(delays) do 
    local good, f = flyOnce("old" .. i, d, 15); ok(good and not f, "old start, jump %d", i)
  end
  H.modCfg.bailFly = true
  key("down", "UP"); wait(0.8); key("up", "UP"); wait(0.2); key("tap", "LSHIFT"); wait(1.5)
  local p = api().getPosition(); local g = groundY(p)
  ok(g and math.abs(p.y - g) < 0.15, "walked and jumped after it: feet on the road")
end
-- a reset with you in the air: out of sight, and your feet follow the ground
-- again the next time you get out
function MODE.bailreset()
  for i = 1, 3 do
    H.placeOnOpenRoad(T); wait(0.4)
    push(15); wait(0.05); key("tap", "E")
    ok(untilTrue(1.5, function() push(15) return api().isOnFoot() and (api().lastFly() or {}).t0 ~= nil end), "in the air")
    wait(0.05 * i)
    ok((api().lastFly().h or 0) > 0.05, "reset at %.2f m", api().lastFly().h or 0)
    modsystem.getMod("modtownmadness").onReset(); wait(0.3)
    local at = api().getPed():GetMatrix():GetRow(3)
    T.log("INFO after the reset: %s", T.vecStr(at))
    local bails = S().stats.bails; push(0); key("tap", "E")
    ok(untilTrue(6, function() if not api().isOnFoot() then push(0) end; return api().isOnFoot() and not api().entryCam().busy() end), "out"); wait(0.3)
    ok(S().stats.bails == bails, "the usual way, not a jump")
    ok(api().getPed().SnapToGround == true, "the feet follow the ground: %s", tostring(api().getPed().SnapToGround))
    ok(at.x > 8000, "out of sight (%s)", T.vecStr(at))
    modsystem.getMod("modtownmadness").onReset(); wait(0.3)
  end
end
function MODE.keys()
  key("down", "UP"); wait(4); local s = T.carSpeed(); key("tap", "E")
  ok(untilTrue(2, function() return api().isOnFoot() end), "driven to %.1f m/s, E: out", s); key("up", "UP")
  wait(0.3); T.log("SHOT bm_keys1"); wait(0.5); T.log("SHOT bm_keys2"); wait(2.5); shot("keys3")
  ok(not api().isDown() and not api().respawnPending(), "on your feet, health %.0f", api().getHealth())
  local p0 = api().getPosition(); key("down", "UP"); wait(1.5); key("up", "UP")
  ok(flat(p0, api().getPosition()) > 1.5, "and you walk")
end
function MODE.bailmany()
  -- (raw places all over the city: where traffic drives, half of them with the
  -- car turned, so that walls, corners, kerbs and edges come up)
  local n, bad, no, worst = 0, 0, {}, math.huge
  local sum = H.modCfg.boomBail
  for k = 1, 25 do
    local i = math.floor((k - 1) * AIMAP.NumAmbientVehicles / 25)
    local amb = AIMAP:Vehicle(i)
    if amb then
      local m = amb:GetMatrix(); local p, b = m:GetRow(3), m:GetRow(2)
      local a = k % 2 == 0 and (k * 0.7) or 0
      local fx, fz = -b.x * math.cos(a) - b.z * math.sin(a), -b.z * math.cos(a) + b.x * math.sin(a)
      if api().isOnFoot() then
        local c = Player.Car.Instance:GetMatrix()
        modsystem.getMod("modtownmadness").onReset(); wait(0.1)
      end
      H.CJ.placeCar(v(p.x - b.z * 3, p.y + 0.4, p.z + b.x * 3), v(fx, 0, fz)); wait(0.6)
      api().setHealth(100)
      local s = 6 + (k * 7) % 30
      local r0 = S().stats.refused
      push(s); wait(0.05); key("tap", "E")
      local out = untilTrue(0.7, function() return api().isOnFoot() or S().stats.refused > r0 end)
      if api().isOnFoot() then
        n = n + 1
        local r = watchJump(3.0)
        local wet = r.wasted ~= nil
        local good = r.gap > 0.15 and r.wall == 0 and not wet and r.drop < 1.2 and r.ground
        worst = math.min(worst, r.gap)
        T.log("INFO jump %d at %.0f m/s: %.1f m, gap %.2f, walls %d, step down %.2f, %s%s", k, s, r.slid, r.gap, r.wall, r.drop, tostring(r.wasted), good and "" or " BAD")
        local f = api().lastFly()
        T.log("INFO   nearest at %.2f s, pushed %s, frame %s, %s tries; %s", r.gapAt or -1, tostring(f and f.pushed), tostring(f and f.frame), tostring(f and f.waits), table.concat(r.trace, "  "))
        if not good then bad = bad + 1; shot("many" .. k) end
      else
        no[#no + 1] = S().lastRefused or "nothing"
        T.log("INFO jump %d at %.0f m/s: refused: %s", k, s, tostring(S().lastRefused))
      end
    end
  end
  ok(n >= 10, "%d jumps, %d refused", n, #no)
  ok(bad == 0, "%d of them bad; nearest to the car %.2f m", bad, worst)
end
function MODE.slow()
  push(2); wait(0.05); key("tap", "E")
  ok(untilTrue(2, function() return api().isOnFoot() end), "E at 2 m/s: out")
  ok(S().stats.bails == 0 and api().getHealth() == 100 and not api().isDown(), "the usual way, nothing lost")
  shot("slow")
end
function MODE.bailwall()
  -- no room either side: the check itself is told there's no way
  H.modCfg.bailRoom = 100
  push(12); wait(0.05); key("tap", "E"); wait(0.5)
  ok(not api().isOnFoot() and wasSaid("No room"), "refused (%s), and says so", tostring(S().lastRefused)); shot("bailwall")
  H.modCfg.bailRoom, H.modCfg.bailMax = 2.5, 10
  push(14); wait(0.05); key("tap", "E"); wait(0.5)
  ok(not api().isOnFoot() and wasSaid("Slow down first"), "faster than bailMax: Slow down first"); shot("bailfast")
end
function MODE.bailwater()
  -- the pier in sf's bay (footgun to=drown), along its south edge, both ways
  local n, dry, no = 0, 0, 0
  local edge, y = nil, groundY(v(-665, 1, -800))
  for z = -800, -900, -0.5 do
    local g = groundY(v(-665, y, z))
    if not g or g < y - 0.8 then edge = z break end
    y = g
  end
  ok(edge, "the pier's edge: z %s, y %.1f", tostring(edge), y)
  for k = 0, 9 do
    if api().isOnFoot() then modsystem.getMod("modtownmadness").onReset(); wait(0.2) end
    local g = k % 2 == 0 and 1 or -1
    local z = edge + 1.5 + math.floor(k / 2) * 0.8
    H.CJ.placeCar(v(-665 - 6 * g, y + 0.6, z), v(g, 0, 0)); wait(0.7)
    T.log("INFO pier %d: the car at %s", k, T.vecStr(T.carPos()))
    local r0 = S().stats.refused
    push(12); wait(0.05); key("tap", "E")
    untilTrue(0.7, function() return api().isOnFoot() or S().stats.refused > r0 end)
    if api().isOnFoot() then
      n = n + 1
      untilTrue(6, function() return api().respawnPending() end)
      local wet = api().respawnPending()
      T.log("INFO pier %d: out %s, to %s, %s", k, tostring(S().lastBail.side), T.vecStr(api().getPosition()), tostring(wet))
      if not wet then dry = dry + 1 else shot("wet" .. k); untilTrue(12, function() return not api().respawnPending() end) end
    else no = no + 1; T.log("INFO pier %d: refused: %s", k, tostring(S().lastRefused)) end
  end
  T.log("INFO %d refused", no)
  ok(dry == n and n + no == 10, "%d jumps on the pier, %d dry", n, dry)
end

function MODE.cost()
  local B, sum, n, worst = BM(), 0, 0, 0
  local u = B.update
  B.update = function(...) local t = os.clock(); u(...); local e = os.clock() - t; sum, worst, n = sum + e, math.max(worst, e), n + 1 end
  local d, dsum = B.draw, 0
  B.draw = function() local t = os.clock(); d(); dsum = dsum + os.clock() - t end
  local function part(name, s)
    sum, worst, n, dsum = 0, 0, 0, 0; wait(s)
    T.log("RESULT ok cost %s: %.3f ms a frame and %.3f drawing, worst %.2f ms, %d particles", name, sum / n * 1000, dsum / n * 1000, worst * 1000, B.particles())
  end
  part("nothing going on", 5)
  onFire(); part("your car on fire", 4)
  local t = os.clock(); B.shot(T.carPos()); T.log("RESULT ok cost a panic: %.2f ms", (os.clock() - t) * 1000)
  part("after a panic", 1.2)
  t = os.clock(); B.blast(T.carPos() + v(0, 0, 30), { what = "test" }); T.log("RESULT ok cost a blast: %.2f ms", (os.clock() - t) * 1000)
  part("the blast's fire", 1.5)
  B.update, B.draw = u, d
end
function MODE.off()
  ok(H.modCfg.boom == false, "control: boom off")
  push(12); wait(0.05); key("tap", "E"); wait(0.6)
  ok(not api().isOnFoot() and not wasSaid("room") and not wasSaid("Slow"), "E at speed: nothing, as before")
  wreckIt(); wait(1.5); ok(not BM().burning(), "full damage: no fire"); wait(3.5)
  ok(dmg().DamageAmount == 0, "the game has mended it")
  local t = footBehind(16)
  key("tap", "F"); wait(0.5); key("down", "F")
  ok(untilTrue(15, function() return G().stopped > 0 end), "a traffic car stopped"); wait(3)
  key("up", "F")
  ok(#S().fires == 0 and S().stats.panics == 0 and not (G().target and G().target.i == t.i), "no fire, no panic, not aimed at any more")
end

function F.register(scenarios, t, h)
  T, H = t, h
  local failed = false
  scenarios.boom = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        local mode = os.getenv("MODTOWN_TEST_TO") or "traffic"
        co = coroutine.create(function() wait(1.5); begin(); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        if F.each then F.each() end
        if not co then return end
        local good, err = coroutine.resume(co)
        if failed then return end
        if coroutine.status(co) == "dead" then
          co = nil
          key("release", "")
          if not good and err ~= "stop" then T.log("RESULT FAIL boom: %s", tostring(err)) end
          if good then T.quit() return end
          failed = true
          co = coroutine.create(function() shot("zz_fail"); wait(0.3); T.quit() end)
        end
      end },
  }
end

return F
