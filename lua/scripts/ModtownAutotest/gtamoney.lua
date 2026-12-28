-- Modtown Madness 2 autotest: upgrades and perks (gta-money branch,
-- ModtownMadness/upgrades.lua, perks.lua, shop.lua). Registered from main.lua.
--
--   gta_money to=<mode> [city=london] [car=vpcab for hop]
--     probe    which keys the game itself uses in a car (C as the control),
--              and whether a write to DamageAmount sticks
--     nitro    real Left Shift: without it, with it, empty, filling up, in the
--              air, first person, on foot (the jump)
--     gap      three stars, a cop 14 m behind, the autopilot, Left Shift: a gap
--              (eight chases, by turns with and without, about 100 s);
--              controls gap_none (no nitro) and gap_cap (the cops' cap goes by
--              your real speed) must FAIL
--     body     the same crash with no, a tough and a tank body; what cargo feels
--     bullets  real cops' hits on the car, without and with a tank body
--     wreck    the same crash from 99 % damage: a wreck without
--     vest     shot at on foot: the vest, then health; busted; the free one
--     knock    run over with a vest on
--     shop     real U / N / P at the first garage: short, enough, bought
--     perks    counters to perks, the lines, an old save, the fifth package
--     hop      (car=vpcab) real X; control hop_car (another car) must FAIL;
--              hop_fast: no jump paid at 22 m/s; its control hop_paid must FAIL
--     copcar   a police car taken with real E: one star; control copcar_none must FAIL
--     burnbust busted, then wasted in the car, with Left Shift down: the nitro stops
--     save     the file, then the level ended and begun again
--     gauge    what screen.lua is asked for (a stand-in)
--     cost     ms a frame
--     off      all three switches off: as before
--   any of them with _map after it (shop_map): the small map on
--   delivery_job_tank, mission_tank to=car: those tests with a tank body on

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function persist() return api().persist end
local function U() return api().upgrades() end
local function K() return api().perks() end
local function shop() return api().shop end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  return c
end
local function must(c, ...) if not ok(c, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT %s", n); wait(0.4) end
local function tap(k) T.log("KEYS tap %s", k) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local MODE = {}

local function seen()
  local s = {}
  for _, name in ipairs({ "NearCam", "FarCam", "IndCam", "DashCam", "PovCam", "XCam", "ThrillCam" }) do
    local good, yes = pcall(function() return Player.CamView:IsCurrentCamera(Player[name]) end)
    if good and yes then s.cam = name end
  end
  local function get(k, fn) local good, x = pcall(fn); s[k] = good and tostring(x) or "?" end
  get("map", function() return Player.HUD.Map:GetCurrentMapMode() end)
  get("throttle", function() return string.format("%.1f", Input:GetThrottle()) end)
  get("brake", function() return string.format("%.1f", Input:GetBrakes()) end)
  get("hand", function() return string.format("%.1f", Input:GetHandBrake()) end)
  get("steer", function() return string.format("%.1f", Input:GetSteering()) end)
  get("pan", function() return string.format("%.2f", Input:GetCamPan()) end)
  get("gear", function() return Player.Car.CarSim.Transmission.Gear end)
  get("speed", function() return string.format("%.0f", T.carSpeed()) end)
  return s
end
local function differ(a, b)
  local t = {}
  for k, x in pairs(a) do if b[k] ~= x then t[#t + 1] = string.format("%s %s -> %s", k, x, tostring(b[k])) end end
  table.sort(t)
  return table.concat(t, ", ")
end
function MODE.probe()
  H.modCfg.upgrades, H.modCfg.perks = false, false
  pcall(function() Input:PrintIODev() end)
  H.placeOnOpenRoad(T); wait(1.5)
  shot("money_key_none")
  for _, k in ipairs({ "C", "LSHIFT", "X", "V", "Y", "O" }) do
    local a, heldDiff = seen(), ""
    T.log("KEYS down %s", k)
    wait(0.7)
    heldDiff = differ(a, seen())
    shot("money_key_" .. k)
    T.log("KEYS up %s", k)
    wait(0.8)
    local after = differ(a, seen())
    T.log("RESULT key %s: held: %s; after: %s", k, heldDiff == "" and "nothing" or heldDiff, after == "" and "nothing" or after)
  end
  local d = Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * 0.6)
  wait(0.5); shot("money_dmg60")
  local a = d.DamageAmount / d.MaxDamage
  d.DamageAmount = d.MaxDamage * 0.1
  wait(1.0)
  local b = d.DamageAmount / d.MaxDamage
  shot("money_dmg10")
  ok(math.abs(a - 0.6) < 0.01 and math.abs(b - 0.1) < 0.01, "damage %.3f, written down to %.3f a second later", a, b)
  -- does the write count for the game: a wreck?
  d.DamageAmount = d.MaxDamage * 0.95
  d:AddDamage(d.MaxDamage * 0.1); d.DamageAmount = d.MaxDamage * 0.5
  T.log("KEYS down UP"); wait(2); T.log("KEYS up UP")
  T.log("RESULT past the wreck and back in one frame: %.1f m/s after 2 s of UP", T.carSpeed())
  wait(1)
  d:AddDamage(d.MaxDamage * 0.6); wait(1.5)
  local v0 = T.carSpeed()
  T.log("KEYS down UP"); wait(2); T.log("KEYS up UP")
  T.log("RESULT control, a wreck: %.1f m/s, after 2 s of UP %.1f", v0, T.carSpeed())
end

-------------------------------------------------------------------------------
-- pieces
-------------------------------------------------------------------------------
local lines = {}
local function listen()
  lines = {}
  api().watchHud(function(t) lines[#lines + 1] = { t = os.clock(), text = t }; T.log("HUD (%d) '%s'", #t, t) end)
end
local function said(s, from)
  for i = #lines, 1, -1 do
    if lines[i].t >= (from or 0) and lines[i].text:find(s, 1, true) then return lines[i].text end
  end
end
local function longest()
  local n, which = 0, ""
  for _, l in ipairs(lines) do if #l.text > n then n, which = #l.text, l.text end end
  return n, which
end
-- (what's in the save, by hand; "Nitro" as if bought)
local function own(key, n) persist().setExtra(key, n and tostring(n) or nil) end
local function vest() return U().armourPoints() end
local function share() local d = Player.Car.CarDamage; return d.DamageAmount / d.MaxDamage end
local function getOut()
  T.log("KEYS down SPACE")
  untilTrue(1.2, function() Player.Car:GetICS().Velocity = v(0, 0, 0) end)
  tap("E")
  local out = untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() end)
  T.log("KEYS up SPACE")
  must(out, "out of the car with E")
end
local function getIn()
  local m = Player.Car.Instance:GetMatrix()
  local s = Player.Car.CarSim.Size
  api().placePed(m:GetRow(3) + m:GetRow(0) * -(s.x / 2 + 0.7))
  wait(0.4); tap("E")
  must(untilTrue(10, function() return not api().isOnFoot() and not api().entryCam().busy() end), "in the car with E")
end
local function noCops()
  local c = H.modCfg
  c.alertRange, c.dispatchRange, c.bustTime = { 0, 0, 0, 0, 0 }, 0, 999
end
local function putCop(i, ahead, aside)
  local cop = AIMAP:Police(i)
  local m = Player.Car.Instance:GetMatrix()
  local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local x, z = p.x - b.x * ahead + r.x * (aside or 0), p.z - b.z * ahead + r.z * (aside or 0)
  local hit = PHYS:Collide(v(x, p.y + 4, z), v(x, p.y - 8, z))
  cop.Car.CarSim.ResetPosition = v(x, (hit and hit.Point.y or p.y) + 0.6, z)
  cop.Car.CarSim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  return cop
end

-------------------------------------------------------------------------------
-- nitro
-------------------------------------------------------------------------------
-- UP held from 15 m/s on the open road, shift held for 3 s or not: { v (after 3 s), d }
local function sprint(shift, name)
  H.placeOnOpenRoad(T); wait(0.6)
  U().state().charge = H.modCfg.nitroTime
  local b, p = Player.Car.Instance:GetMatrix():GetRow(2), T.carPos()
  p = v(p.x, p.y, p.z)
  Player.Car:GetICS().Velocity = v(-b.x * 15, 0, -b.z * 15)
  T.log("KEYS down UP"); wait(0.3)
  if shift then T.log("KEYS down LSHIFT") end
  wait(1.2)
  if name then T.log("SHOT %s", name) end
  wait(1.8)
  local r = { v = T.carSpeed(), d = flat(T.carPos(), p) }
  if shift then T.log("KEYS up LSHIFT") end
  T.log("KEYS up UP")
  return r
end
function MODE.nitro()
  local c = H.modCfg
  noCops(); listen()
  local a = sprint(true, "money_nitro_none")
  ok(U().state().stats.burns == 0, "Left Shift without nitro: nothing burns")
  own("up_nitro", 1)
  local z = sprint(true, "money_nitro_on")
  local drawn, left = U().state().drawn, U().state().charge
  ok(z.v - a.v > 6 and z.d - a.d > 8, "3 s of UP: %.1f m/s and %.0f m without, %.1f m/s and %.0f m with nitro", a.v, a.d, z.v, z.d)
  ok(drawn > 30 and not U().lastError, "flames drawn in %d frames (error %s)", drawn, tostring(U().lastError))
  ok(left < 0.6, "%.2f s left in the bottle", left)
  wait(0.5)
  -- empty: a word, no push; full again after nitroFill s
  U().state().charge, U().state().refill = 0.2, true
  local t0, burns = os.clock(), U().state().stats.burns
  T.log("KEYS down LSHIFT"); wait(0.4); shot("money_nitro_empty"); T.log("KEYS up LSHIFT")
  ok(said("Nitro: full in", t0) and U().state().stats.burns == burns, "empty: '%s'", tostring(said("Nitro: full in", t0)))
  T.log("KEYS down SPACE")
  local secs = untilTrue(35, function() return U().nitro() >= 1 end)
  wait(0.3); T.log("KEYS up SPACE")
  local line = said(c.nitroReadyText, t0)
  ok(secs and secs > 24 and secs < 30, "full again %.1f s later, '%s'", secs or -1, tostring(line))
  ok(line == nil or not U().screen(), "with the drawn gauge no line about it")
  -- in the air: no push, and none of it used
  H.placeOnOpenRoad(T); wait(0.6)
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  Player.Car:GetICS().Velocity = v(-b.x * 20, 14, -b.z * 20)
  wait(0.25)
  local v0, q0 = T.carSpeed(), U().state().charge
  T.log("KEYS down LSHIFT"); wait(0.7)
  local v1, q1 = T.carSpeed(), U().state().charge
  T.log("KEYS up LSHIFT")
  ok(math.abs(v1 - v0) < 2 and q1 >= q0 - 0.01, "in the air with Left Shift: %.1f -> %.1f m/s, bottle %.2f -> %.2f", v0, v1, q0, q1)
  -- first person, then on foot it's the jump
  wait(2)
  tap("C"); wait(1.2)
  sprint(true, "money_nitro_first")
  H.placeOnOpenRoad(T); wait(1)
  getOut()
  burns = U().state().stats.burns
  tap("LSHIFT")
  ok(untilTrue(1, function() return api().isInAir() end) and U().state().stats.burns == burns, "on foot Left Shift jumps")
end

-- why nothing was seen: four ways to draw a quad side by side over the boot
function MODE.flame()
  noCops(); own("up_nitro", 1)
  H.modCfg.nitroPush, H.modCfg.nitroTime = 0, 30
  H.placeOnOpenRoad(T); wait(0.5)
  U().state().charge = 30
  T.log("KEYS down SPACE"); T.log("KEYS down LSHIFT"); wait(1)
  shot("money_flame_module")
  local err
  local node = luaNode("moneyFlameTest")
  node.AutoDeclareCullable = true
  local function tri(x, y, z)
    for _, q in ipairs({ { -0.2, 0, 0.2, 0, 0, 0.5 }, { 0.2, 0, -0.2, 0, 0, 0.5 } }) do
      vglVertex(x + q[1], y + q[2], z); vglVertex(x + q[3], y + q[4], z); vglVertex(x + q[5], y + q[6], z)
    end
  end
  node.Cull = function()
    local good, e = pcall(function()
      local g = Player.Car.Instance:GetMatrix()
      local m = Matrix34(g.m00, g.m01, g.m02, g.m10, g.m11, g.m12, g.m20, g.m21, g.m22, g.m30, g.m31, g.m32)
      local s = Player.Car.CarSim.Size
      local red = Vector4(1, 0.2, 0, 1)
      for k = 1, 4 do
        rglWorldMatrix(k == 3 and m or g)
        vglUnbindTexture()
        local c, d
        if k == 4 then c = rglEnableDisable(RGL_CULL_FACE, false) end
        d = rglEnableDisable(RGL_DEPTH_TEST, true)
        if k ~= 2 then rglSetColor(red) end
        vglBegin(DRAWMODE_TRIANGLELIST, 0)
        if k ~= 1 then rglSetColor(red) end
        tri(-1.5 + k * 0.6, s.y * 0.6, s.z / 2)
        vglEnd()
        if c ~= nil then rglEnableDisable(RGL_CULL_FACE, c) end
        rglEnableDisable(RGL_DEPTH_TEST, d)
      end
      rglWorldIdentity()
    end)
    if not good then err = err or tostring(e) end
  end
  Game:AddChild(node)
  wait(0.6); shot("money_flame_ways")
  local s = Player.Car.CarSim.Size
  T.log("RESULT size %.2f %.2f %.2f, error %s, module drawn %d error %s, burning %s", s.x, s.y, s.z, tostring(err), U().state().drawn, tostring(U().lastError), tostring(U().state().burning))
  node.Cull = function() end
end

-- three stars, a cop right behind, the autopilot: how far off it is
-- _none: without the nitro; _cap: the cops keep to your real speed (what it'd be without U.chaseSpeed)
local function gap(shift, secs, seed)
  local c = H.modCfg
  c.bustTime = 999
  own("up_nitro", 1)
  H.placeOnOpenRoad(T); wait(0.5)
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  local cop = putCop(0, -14)
  cop.Car:ClearDamage()
  wait(0.3)
  for _ = 1, 3 do api().raiseWanted("test") end
  Player.Car:GetICS().Velocity = v(-b.x * 18, 0, -b.z * 18)
  cop.Car:GetICS().Velocity = v(-b.x * 18, 0, -b.z * 18)
  if seed then math.randomseed(seed) end
  must(H.pilot.start(false), "the autopilot has a road")
  local t0, last, lit, row = os.clock(), os.clock(), false, {}
  local nextAt = 0
  while os.clock() - t0 < (secs or 14) do
    local now = os.clock()
    H.pilot.tick(now - last, 55)
    last = now
    local t = now - t0
    if shift and t > 2 and not lit then lit = true; T.log("KEYS down LSHIFT") end
    if t >= nextAt then
      local q = cop.Car:GetICS()
      row[#row + 1] = T.carPos():Dist(q:GetPosition())
      T.log("GAP %.0f s: %.0f m, you %.1f m/s (to them %.1f), it %.1f m/s, cap %s, in pursuit %s", t, row[#row], T.carSpeed(),
            U().chaseSpeed(T.carSpeed()), math.sqrt(q.Velocity.x ^ 2 + q.Velocity.z ^ 2), tostring(cop.SpeedCap), tostring(cop.InPursuit))
      nextAt = nextAt + 1
    end
    coroutine.yield()
  end
  H.pilot.stop(); T.log("KEYS release")
  T.log("SHOT money_gap")
  T.log("RESULT gap (m) each second: %s", (function() local s = {}; for i, d in ipairs(row) do s[i] = string.format("%.0f", d) end return table.concat(s, " ") end)())
  return row
end
-- One chase says little (the same drive without nitro opens 0 to 20 m): eight
-- of them, by turns with and without, and the means. m more by 5 s after the key
local function opened(shift, note)
  local sum = { [true] = 0, [false] = 0 }
  for k = 1, 8 do
    local with = k % 2 == 0
    api().clearWanted("test"); U().state().charge, U().state().asIf = 3, nil
    local r = gap(with and shift, 8.5, math.ceil(k / 2))  -- (a pair goes down the same streets)
    local more = r[8] - r[3]
    sum[with] = sum[with] + more / 4
    T.log("RESULT chase %d, %s: %+.0f m", k, with and shift and "Left Shift" or "without", more)
    wait(0.5)
  end
  ok(sum[true] - sum[false] > 12, "%smean of 4: %+.0f m with nitro, %+.0f m without", note or "", sum[true], sum[false])
end
function MODE.gap() opened(true) end
function MODE.gap_none() opened(false, "(control, must FAIL) ") end
function MODE.gap_cap() H.modCfg.nitroCopGain = 1000; opened(true, "(control, must FAIL) ") end

-------------------------------------------------------------------------------
-- the body
-------------------------------------------------------------------------------
-- a police car across the road ahead, driven into at 25 m/s: the damage
local crashes = 0
local function crash(level, before)
  own("up_body", nil)
  H.placeOnOpenRoad(T); wait(0.4)
  Player.Car:ClearDamage(); wait(0.1)
  if before then local d = Player.Car.CarDamage; d.DamageAmount = d.MaxDamage * before; wait(0.1) end
  own("up_body", level > 0 and level or nil); wait(0.1)
  crashes = crashes + 1
  local cop = putCop(crashes % 5, 22)  -- (another one each time: a wrecked one stays where it is)
  cop.ChasePlayers = false
  wait(0.3)
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  Player.Car:GetICS().Velocity = v(-b.x * 28, 0, -b.z * 28)
  wait(1.6)
  return share(), require("scripts/ModtownMadness/jobkit").carDamage()
end
function MODE.body()
  noCops()
  H.modCfg.crimes = {}
  for level = 0, 2 do
    local scale = ({ [0] = 1, 0.6, 0.35 })[level]
    local kept, felt, n = 0, 0, 0
    for _ = 1, 5 do
      if n == 2 then break end
      local x, y = crash(level)
      T.log("CRASH level %d: damage %.4f, as cargo feels it %.4f", level, x, y)
      if y > 0.002 then kept, felt, n = kept + x, felt + y, n + 1 end
    end
    ok(n > 0 and math.abs(kept / felt - scale) < 0.03, "level %d, %d crashes at 28 m/s: %.4f of a wreck, cargo and the missions' cars feel %.4f: x %.2f", level, n, kept, felt, kept / math.max(felt, 1e-9))
  end
  -- one big knock
  local d = Player.Car.CarDamage
  Player.Car:ClearDamage(); wait(0.2)
  d:AddDamage(d.MaxDamage * 0.5); wait(0.2)
  T.log("SHOT money_body")
  ok(math.abs(share() - 0.175) < 0.002, "half a wreck in one knock leaves %.3f", share())
  -- the cops' bullets
  ok(math.abs(U().carDamageScale() - 0.35) < 1e-6, "a bullet does x %.2f", U().carDamageScale())
  Player.Car:ClearDamage(); wait(0.3)
  ok(U().spared() == 0, "mended: nothing given back so far")
end
-- shot at in the car by real cops, level 0 and 2
function MODE.bullets()
  local c = H.modCfg
  c.bustTime, c.copGunFirst, c.copGunEvery, c.copGunEach, c.copGunCarAim, c.copGunRange = 999, 0, 0.15, 0, 100, 150
  c.copRamFrom = 99
  H.placeOnOpenRoad(T); wait(0.4)
  for i = 0, 2 do putCop(i, 24 + 8 * i, 3) end
  for _ = 1, 4 do api().raiseWanted("test") end
  local cg = api().copguns().state()
  local function per()
    local h, s = cg.hits, cg.car
    untilTrue(10, function() return cg.hits >= h + 5 end)
    return (cg.car - s) / math.max(1, cg.hits - h), cg.hits - h
  end
  local a, n = per()
  own("up_body", 2); wait(0.1)
  local d0, s0, sp0 = share(), cg.car, U().spared()
  local b, k = per()
  wait(0.1)
  shot("money_bullets")
  ok(n >= 5 and k >= 5 and math.abs(b / a - 0.35) < 0.02, "a hit does %.4f, with a tank body %.4f (%d and %d hits)", a, b, n, k)
  T.log("RESULT damage +%.4f while the shots did %.4f and %.4f was given back", share() - d0, cg.car - s0, U().spared() - sp0)
end
-- nearly a wreck, then the crash: the tank body saves it, without it a wreck
function MODE.wreck()
  noCops(); H.modCfg.crimes = {}
  local d = {}
  for _, level in ipairs({ 0, 2 }) do
    for _ = 1, 6 do  -- (some miss)
      local _, felt = crash(level, 0.993)
      if felt > 0.9985 then break end
    end
    d[level] = share()
    T.log("KEYS release"); wait(0.5); T.log("KEYS down DOWN"); wait(2.5); T.log("KEYS up DOWN")
    T.log("RESULT level %d from 99.3 %%: damage %.4f after the crash, %.1f m/s after 2.5 s backing off", level, d[level], T.carSpeed())
    shot("money_wreck" .. level)
  end
  ok(d[0] >= 1 and d[2] < 1, "the crash that wrecks the car doesn't wreck the tank body")
end

-------------------------------------------------------------------------------
-- the vest
-------------------------------------------------------------------------------
function MODE.vest()
  local c = H.modCfg
  c.bustTime, c.copGunFirst, c.copGunEvery, c.copGunEach, c.copGunFootAim, c.copGunRange = 999, 0, 0.35, 0, 100, 150
  c.footCops = false
  listen()
  own("up_vest", 50)
  H.placeOnOpenRoad(T); wait(0.4)
  getOut()
  for i = 0, 2 do putCop(i, 18 + 7 * i, 3) end
  for _ = 1, 4 do api().raiseWanted("test") end
  local cg = api().copguns().state()
  must(untilTrue(12, function() return cg.foot >= 3 end), "shot three times")
  T.log("RESULT after %d hits: vest %d, health %.0f", cg.foot, vest(), api().getHealth())
  ok(vest() < 50 and api().getHealth() == 100, "the vest takes it, not you")
  shot("money_vest_line")
  must(untilTrue(20, function() return vest() == 0 and api().getHealth() < 100 end), "used up after %d hits, then your health: %.0f", cg.foot, api().getHealth())
  ok(cg.foot * c.copGunFootHit >= 50 and math.abs(cg.foot * c.copGunFootHit - 50 - (100 - api().getHealth())) < 4.1, "%d hits of %d: 50 for the vest, %.0f for you",
     cg.foot, c.copGunFootHit, 100 - api().getHealth())
  untilTrue(4, function() return said(c.vestGoneText) end)
  ok(said(c.vestGoneText), "'%s'", tostring(said(c.vestGoneText)))
  shot("money_vest_gone")
  api().clearWanted("test")
  -- busted with one on: gone; the free one after a bust comes with the perk only
  own("up_vest", 50)
  api().forceRespawn("busted")
  must(untilTrue(12, function() return not api().respawnPending() end), "released")
  ok(vest() == 0, "busted: the vest is gone (%d)", vest())
  wait(1)
  persist().data().jobs_police = 5
  api().forceRespawn("wasted")
  must(untilTrue(12, function() return not api().respawnPending() end), "discharged")
  ok(vest() == 50, "five suspects stopped: a free vest after it (%d)", vest())
  untilTrue(6, function() return said(c.perkVestText) end)
  ok(said(c.perkVestText), "'%s'", tostring(said(c.perkVestText)))
  shot("money_vest_free")
end
-- run over by a car: real traffic can't be timed, so your parked car's cop does it
function MODE.knock()
  listen(); noCops()
  own("up_vest", 50)
  H.placeOnOpenRoad(T); wait(0.4)
  getOut()
  local cop = putCop(0, 22)
  local m = Player.Car.Instance:GetMatrix()
  local b, p = m:GetRow(2), m:GetRow(3)
  api().placePed(v(p.x - b.x * 12, p.y, p.z - b.z * 12))
  wait(0.3)
  local t0 = os.clock()
  while os.clock() - t0 < 2.5 and vest() == 50 do
    local w = cop.Car:GetICS().Velocity
    cop.Car:GetICS().Velocity = v(b.x * 9, w.y, b.z * 9)
    coroutine.yield()
  end
  wait(0.4); shot("money_knock")
  ok(vest() < 50 and api().getHealth() == 100 and api().isDown(), "knocked down at 9 m/s: vest %d, health %.0f, '%s'", vest(), api().getHealth(), tostring(said("Health")))
end

-------------------------------------------------------------------------------
-- the shop
-------------------------------------------------------------------------------
function MODE.shop()
  local c = H.modCfg
  noCops(); listen()
  local d = persist().data()
  d.cash = 1125
  pcall(function() api().jobs.state().nextIn = 600 end)
  local g = api().jobs.garages()[1]
  local _, dir = H.CJ.approachLine(g)
  H.CJ.placeCar(g.pos, dir)
  T.log("KEYS down SPACE"); wait(1.5)
  -- damaged: the price against the cash, short, on the house
  local dmg = Player.Car.CarDamage
  dmg:AddDamage(dmg.MaxDamage * 0.3)
  d.cash = 9000
  untilTrue(12, function() return said("repair $") end)
  shot("money_repair")
  ok(said("U: repair $750 of $9000"), "'%s'", tostring(said("repair $")))
  d.cash, api().shop.state().hintIn = 15, 0
  untilTrue(6, function() return said("Repair $750: $735 short") end)
  ok(said("Repair $750: $735 short"), "'%s'", tostring(said("short")))
  shot("money_repair_short")
  untilTrue(4, function() return T.carSpeed() < 0.5 end)
  tap("U"); untilTrue(4, function() return said("Not enough") end)
  ok(said("Not enough: $735 short") and share() > 0.29, "U: '%s', damage still %.2f", tostring(said("Not enough")), share())
  d.jobs_car = 5
  wait(3.2); api().shop.state().hintIn = 0
  untilTrue(8, function() return said("on the house") end)
  shot("money_repair_free")
  tap("U"); wait(0.8)
  ok(share() < 0.01 and d.cash == 15 and said("Repaired, on the house"), "five orders: free, damage %.2f, cash %d", share(), d.cash)
  T.log("KEYS up SPACE")
  d.cash = 1125
  -- on foot: the offers
  getOut()
  local t0 = os.clock()
  untilTrue(9, function() return said("Nitro $10000") end)
  ok(said("Nitro $10000: $8875 short"), "'%s'", tostring(said("Nitro", t0)))
  shot("money_offer_short")
  untilTrue(9, function() return said("N: next offer", t0) end)
  ok(said("N: next offer (1 of 9)", t0), "'%s'", tostring(said("N: next", t0)))
  tap("U"); untilTrue(4, function() return said("Not enough: $8875", t0) end)
  ok(said("Not enough: $8875 short", t0) and not U().nitro(), "U without the cash: '%s'", tostring(said("Not enough", t0)))
  d.cash = 31000
  wait(1.6)
  local want = { { "U: Tough body $5000 of $31000" }, { "U: Vest $400 of $31000" }, { "U: New Beetle $2000 of $31000" } }
  for i, w in ipairs(want) do
    tap("N"); wait(0.7)
    ok(said(w[1], t0), "N: '%s'", lines[#lines].text)
    if i == 1 then shot("money_offer") end
  end
  for i = 1, 6 do tap("N"); wait(0.6) end
  ok(lines[#lines].text == "U: Nitro $10000 of $31000", "round again: '%s'", lines[#lines].text)
  -- bought, one after the other
  tap("U"); wait(0.8); shot("money_bought_nitro")
  ok(U().nitro() == 1 and d.cash == 21000 and d.spent >= 10000 and said(c.nitroBoughtText), "nitro: cash %d, '%s'", d.cash, lines[#lines].text)
  tap("U"); wait(0.8)
  ok(U().carDamageScale() == 1 and d.cash == 21000 and lines[#lines].text == "U: Tough body $5000 of $21000", "U again shows the next: '%s'", lines[#lines].text)
  tap("U"); wait(1.8)
  ok(U().carDamageScale() == 0.6 and d.cash == 16000, "and once more takes it, the tough body: x %.2f, cash %d", U().carDamageScale(), d.cash)
  tap("U"); wait(0.8); tap("U"); wait(1.8)
  ok(U().carDamageScale() == 0.35 and d.cash == 6000, "and the tank body: x %.2f, cash %d", U().carDamageScale(), d.cash)
  tap("U"); wait(0.8); tap("U"); wait(1.8)
  ok(vest() == 50 and d.cash == 5600, "and a vest: %d, cash %d", vest(), d.cash)
  d.cash = 600
  tap("N"); wait(1); shot("money_all_bought")
  ok(lines[#lines].text:find("Mini Cooper $2000: $1400 short", 1, true), "only cars are left: '%s'", lines[#lines].text)
  tap("P"); untilTrue(40, function() return said("Next: ") end)
  shot("money_page_next")
  ok(said("Nitro  Tank body  Vest 50") and said("Perks: free repairs"), "P: '%s', '%s', '%s'", tostring(said("Tank body  ")), tostring(said("Perks")), tostring(said("Next")))
  -- wanted: nothing sold
  api().raiseWanted("test"); own("up_vest", nil); wait(1)
  tap("U"); wait(1)
  ok(vest() == 0 and d.cash == 600, "wanted: nothing sold")
  local n, which = longest()
  T.log("RESULT longest line %d: '%s'", n, which)
end

-------------------------------------------------------------------------------
-- perks
-------------------------------------------------------------------------------
function MODE.perks()
  local c = H.modCfg
  noCops(); listen()
  local P, d = persist(), persist().data()
  wait(0.5)
  ok(not K().has("hop") and K().scale("payoff") == 1 and K().scale("copcar") == 1 and K().scale("repair") == 1, "a fresh career has none")
  for i = 1, 4 do P.earn("fare", 100) end
  untilTrue(5, function() return said("Next: taxi hop") end)
  shot("money_next")
  ok(said("Next: taxi hop in 1 fare") and not K().has("hop"), "'%s'", tostring(said("Next:")))
  wait(3)
  P.earn("fare", 100)
  untilTrue(5, function() return said("New perk") end)
  shot("money_perk")
  ok(K().has("hop") and said("New perk: taxi hop"), "'%s'", tostring(said("New perk")))
  untilTrue(6, function() return said(c.perkText.hop) end)
  shot("money_perk_sub")
  ok(said(c.perkText.hop), "then '%s'", tostring(said("Boing")))
  -- the pay-off
  local before = api().payoff.price(3)
  for _ = 1, 5 do P.earn("getaway", 100) end
  ok(before == 1500 and api().payoff.price(3) == 1050, "three stars paid off: $%d, after five getaways $%d", before, api().payoff.price(3))
  -- the heat of a stolen police car
  for _, n in ipairs({ 9, 10 }) do
    d.jobs_police = n
    api().crime("cop_car_steal"); wait(0.3)
    T.log("RESULT a police car taken after %d suspects: %d star(s), heat %.0f", n, api().getWanted(), api().getHeat())
    ok(api().getWanted() == (n == 9 and 2 or 1), "as it should be")
    api().clearWanted("test"); wait(4)
  end
  -- an old save read: everything at once, not a word
  wait(6)
  local f = "modtown_save_money_test.txt"
  local h = io.open(f, "wb"); h:write("version=1\ncash=500\njobs_fare=9\njobs_car=7\njobs_getaway=6\njobs_police=12\n"); h:close()
  local t0 = os.clock()
  P.useFile(f); wait(2)
  local all = K().has("hop") and K().has("repair") and K().has("payoff") and K().has("vest") and K().has("copcar")
  ok(all and not said("perk", t0) and not said("Next", t0), "an old save: all five, quietly")
  P.useFile(false); os.remove(f)
  -- packages: a real one, the fifth (the first four marked)
  wait(0.5)
  local x = api().pickups()
  local city = x.state().city
  own("packages_" .. city, "f")
  H.placeOnOpenRoad(T); wait(0.5); getOut()
  local s = x.spots(city).packages[5]
  t0 = os.clock()
  api().placePed(v(s[1], s[2], s[3])); wait(1.5)
  untilTrue(6, function() return said("5 packages", t0) end)
  shot("money_present")
  ok(persist().cash() == 700 and vest() == 50 and said("5 packages: $500 and a vest", t0), "the fifth package: cash %d, vest %d, '%s'", persist().cash(), vest(), tostring(said("5 packages", t0)))
  local n, which = longest()
  T.log("RESULT longest line %d: '%s'", n, which)
end
-- car=vpcab: X
function MODE.hop()
  noCops(); listen()
  local X = api().stunts()
  local flights = {}
  X.trace = function(kind, e) if kind == "flight" and e.air > 0.3 then flights[#flights + 1] = e; T.log("FLIGHT %.2f s, %.1f m: %s", e.air, e.dist, tostring(e.fault)) end end
  H.placeOnOpenRoad(T); wait(1)
  tap("X"); wait(0.8)
  ok(K().state().stats.hops == 0, "X without the perk: nothing")
  persist().data().jobs_fare = 5
  wait(0.5)
  local cash = persist().cash()
  T.log("KEYS down UP"); wait(2.0)
  local y, top = T.carPos().y, 0
  tap("X")
  T.log("SHOT money_hop")
  local t0 = os.clock()
  while os.clock() - t0 < 1.5 do top = math.max(top, T.carPos().y - y); coroutine.yield() end
  tap("X"); wait(0.5)
  ok(K().state().stats.hops == 1 and top > 1, "'%s' hops %.1f m up; X again 1.5 s later: %d hop(s)", tostring(api().getCarName()), top, K().state().stats.hops)
  wait(2.6); T.log("KEYS up UP")
  tap("X"); wait(2)
  ok(K().state().stats.hops == 2, "and again after 4 s")
  ok(#flights >= 1 and X.state().stats.jumps == 0 and persist().cash() == cash, "%d flights, no jump paid, the first is '%s'", #flights, tostring(flights[1] and flights[1].fault))
end
-- at 20 m/s, off a crest's edge or not: no jump paid. hop_paid: stunts.lua never told, must FAIL
local function fast(told)
  noCops(); listen()
  persist().data().jobs_fare = 5
  -- (a hop on the flat is too short for a paid jump anyway: with easy rules only "shoved" is left)
  local c = H.modCfg
  c.stuntAirMin, c.stuntJumpSpeed, c.stuntJumpDist, c.stuntFallMin = 0.3, 5, 4, 0
  local X, paid = api().stunts(), 0
  X.trace = function(kind, e) if kind == "flight" and e.air > 0.3 then T.log("FLIGHT %.2f s, %.1f m: %s", e.air, e.dist, tostring(e.fault)) end end
  for _ = 1, 3 do
    H.placeOnOpenRoad(T); wait(0.8)
    local b, j, n = Player.Car.Instance:GetMatrix():GetRow(2), X.state().stats.jumps, K().state().stats.hops
    Player.Car:GetICS().Velocity = v(-b.x * 22, 0, -b.z * 22)
    T.log("KEYS down UP"); wait(0.3)
    for _ = 1, 4 do
      tap("X")
      if untilTrue(0.4, function() return K().state().stats.hops > n end) then break end
    end
    untilTrue(3, function() if not told then X.state().touchAt = -99 end end)
    T.log("KEYS up UP")
    paid = paid + X.state().stats.jumps - j
  end
  ok(paid == 0 and K().state().stats.hops == 3, "%s%d hops at 22 m/s, %d jumps paid", told and "" or "(control, must FAIL) ", K().state().stats.hops, paid)
end
function MODE.hop_fast() fast(true) end
function MODE.hop_paid() fast(false) end
-- any other car: X does nothing
function MODE.hop_car()
  noCops()
  persist().data().jobs_fare = 5
  H.placeOnOpenRoad(T); wait(1)
  tap("X"); wait(1)
  ok(K().state().stats.hops > 0, "(control, must FAIL) '%s' hopped %d times", tostring(api().getCarName()), K().state().stats.hops)
end
-- a real police car taken with E, with and without the perk (_none)
local function copcar(n)
  H.modCfg.alertRange = { 0, 0, 0, 0, 0 }; H.modCfg.dispatchRange, H.modCfg.bustTime = 0, 999
  listen()
  persist().data().jobs_police = n
  H.placeOnOpenRoad(T); wait(0.5); getOut()
  local cop = putCop(0, 0, 5)
  cop.ChasePlayers = false
  wait(0.6)
  local m = cop.Car.Instance:GetMatrix()
  api().placePed(m:GetRow(3) + m:GetRow(0) * -1.9); wait(0.4)
  tap("E")
  must(untilTrue(10, function() return not api().isOnFoot() and not api().entryCam().busy() end), "in the police car with E")
  wait(0.5); shot("money_copcar" .. n)
  T.log("RESULT '%s' taken: %d star(s)", tostring(api().getCarName()), api().getWanted())
  return api().getWanted()
end
function MODE.copcar() ok(copcar(10) == 1, "one star with the fleet deal") end
function MODE.copcar_none() ok(copcar(9) == 1, "(control, must FAIL) one star without the fleet deal") end

-------------------------------------------------------------------------------
-- the save, the switches, the cost
-------------------------------------------------------------------------------
local FLAG, FILE = "modtown_money_flag.txt", "modtown_save_money_test.txt"
function MODE.burnbust()
  noCops(); listen()
  own("up_nitro", 1); own("up_body", 2)
  for _, kind in ipairs({ "busted", "wasted" }) do
    sprint(false)
    U().state().charge = 3
    T.log("KEYS down UP"); T.log("KEYS down LSHIFT")
    ok(untilTrue(2, function() return U().state().burning end), "%s: burning before it", kind)
    wait(0.4)
    api().forceRespawn(kind)
    wait(0.3)
    local q, drawn = U().state().charge, U().state().drawn
    shot("money_burn_" .. kind)
    ok(not U().state().burning and U().state().drawn == drawn and U().state().charge >= q and q > 1, "%s: it stops, %.2f s left", kind, q)
    must(untilTrue(12, function() return not api().respawnPending() end), "back")
    wait(0.5)
    ok(not U().state().burning and U().nitro() and U().carDamageScale() == 0.35, "nitro and body kept, the held key does nothing")
    T.log("KEYS release"); wait(1.5)
    if api().isOnFoot() then api().enterCar() end
    wait(2)
  end
end
function MODE.save()
  local flag = io.open(FLAG, "r")
  if flag then
    flag:close(); os.remove(FLAG)
    persist().useFile(FILE)
    listen(); wait(1)
    ok(U().nitro() == 1 and U().carDamageScale() == 0.35 and vest() == 38, "level begun again: nitro %s, body x %.2f, vest %d", tostring(U().nitro()), U().carDamageScale(), vest())
    ok(K().has("hop") and not said("perk"), "the perk is there, quietly")
    local a = sprint(true, "money_nitro_again")
    ok(U().state().stats.burns == 1 and U().state().drawn > 30 and not U().lastError, "nitro burns: %.1f m/s, drawn %d", a.v, U().state().drawn)
    os.remove(FILE); os.remove(FILE .. ".bak")
    return
  end
  os.remove(FILE); os.remove(FILE .. ".bak")
  local P = persist()
  P.useFile(FILE)
  P.data().jobs_fare = 6
  for _, id in ipairs({ "nitro", "body", "body", "vest" }) do U().buy(id) end
  U().absorb(12, "test")
  P.earn("fare", 10)
  local h = io.open(FILE, "rb"); local text = h:read("a"); h:close()
  ok(text:find("up_nitro=1", 1, true) and text:find("up_body=2", 1, true) and text:find("up_vest=38", 1, true), "in the file")
  sprint(true)
  local g = io.open(FLAG, "w"); g:write("ended"); g:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end

function MODE.off()
  local c = H.modCfg
  c.upgrades, c.perks, c.shopShowCash = false, false, false
  listen(); noCops()
  own("up_nitro", 1); own("up_body", 2); own("up_vest", 50)
  local d = persist().data()
  d.jobs_fare, d.jobs_police, d.jobs_getaway, d.jobs_car, d.cash = 20, 20, 20, 20, 9000
  sprint(true)
  ok(U().state().stats.burns == 0, "no nitro")
  ok(U().carDamageScale() == 1 and U().armour() == nil and U().absorb(10, "test") == 10, "no body, no vest")
  ok(api().payoff.price(2) == 1000 and api().shop.repairPrice(10) == 250, "the pay-off $%d, a repair $%d", api().payoff.price(2), api().shop.repairPrice(10))
  api().crime("cop_car_steal"); ok(api().getWanted() == 2, "a police car: %d stars", api().getWanted()); api().clearWanted("test")
  local g = api().jobs.garages()[1]
  local _, dir = H.CJ.approachLine(g)
  H.CJ.placeCar(g.pos, dir); wait(1); getOut()
  untilTrue(9, function() return said("U buy") end)
  shot("money_off")
  ok(said("New Beetle $2000: U buy, N next"), "'%s'", tostring(said("U buy")))
  local pages = table.concat(persist().statsPages(), " | ")
  ok(not pages:find("Next") and not pages:find("Perk") and not pages:find("Nitro"), "P: %s", pages)
end

-- ms a frame of both modules, burning and not; and with a stand-in for
-- screen.lua: the gauge and the title are asked for as agreed
function MODE.cost()
  noCops()
  own("up_nitro", 1); own("up_body", 2); own("up_vest", 50)
  persist().data().jobs_fare = 5
  local mods = { { U(), "update" }, { K(), "update" } }
  local sum, n, most = 0, 0, 0
  for _, m in ipairs(mods) do
    local fn = m[1][m[2]]
    m[1][m[2]] = function(...)
      local t = os.clock(); fn(...); t = os.clock() - t
      sum, most = sum + t, math.max(most, t); if m[1] == mods[1][1] then n = n + 1 end
    end
  end
  local function report(what) T.log("RESULT cost %s: %.4f ms a frame, at most %.2f ms (%d frames)", what, 1000 * sum / math.max(1, n), 1000 * most, n); sum, n, most = 0, 0, 0 end
  -- (os.clock ticks every 1 ms: only means over many frames say anything)
  T.log("KEYS down SPACE"); wait(12); report("standing"); T.log("KEYS up SPACE")
  local drawing, m = 0, 0
  U().timing = function(t) drawing, m = drawing + t, m + 1 end
  H.modCfg.nitroPush, H.modCfg.nitroTime = 0, 30
  U().state().charge = 30
  T.log("KEYS down SPACE"); T.log("KEYS down LSHIFT"); wait(1); sum, n, most, drawing, m = 0, 0, 0, 0, 0
  wait(12); report("burning")
  T.log("RESULT cost of the flames: %.4f ms a frame (%d frames)", 1000 * drawing / math.max(1, m), m)
  U().timing = nil
end
function MODE.gauge()
  noCops()
  local rects, titles, bad = 0, {}, 0
  local draw
  local fake = {
    rect = function(x, y, w, h, colour)
      rects = rects + 1
      if not (x >= 0 and y >= 0 and x + w <= 1 and y + h <= 1) or not ({ white = 1, red = 1, green = 1, yellow = 1, blue = 1, orange = 1, black = 1 })[colour] then bad = bad + 1 end
    end,
    onDraw = function(fn) draw = fn end,
    title = function(text, sub, secs, colour) titles[#titles + 1] = string.format("%s / %s / %.0f s / %s", text, sub, secs, colour) end,
    busy = function() return false end,
  }
  local real = U().screen()
  T.log("RESULT screen.lua here: %s", tostring(real ~= nil))
  H.modCfg.hudBar = false  -- (hudbar.lua draws it otherwise: gta_next to=pt_corner)
  U().useScreen(fake)
  own("up_nitro", 1)
  sprint(true)
  rects = 0  -- (the real one's frames so far)
  draw()
  ok(rects == 2 and bad == 0, "the gauge: %d boxes, %d wrong", rects, bad)
  U().state().charge = 3; rects = 0; draw()
  ok(rects == 0, "full: none")
  for _ = 1, 5 do persist().earn("fare", 1) end
  wait(1)
  ok(#titles == 1, "the title: %s", tostring(titles[1]))
end

function F.register(scenarios, t, h)
  T, H = t, h
  local all = {
    { at = 30, run = function()
        local c = H.modCfg
        local mode = os.getenv("MODTOWN_TEST_TO") or "probe"
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.missions = false, false, false, false, false
        -- (the garages are the car orders': none posted)
        c.carJobs, c.carJobFirstDelay = mode:find("^shop") ~= nil or mode == "off", 600
        co = coroutine.create(function() 
          wait(1.0)
          local name, map = mode:gsub("_map$", "")
          if map > 0 then pcall(function() Player.HUD.Map:SetMapMode(1) end); wait(0.5) end
          MODE[name]()
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL gta_money: %s", tostring(err)) end
          T.quit()
        end
      end },
  }
  -- (save: the level ended, the menu, Cruise again)
  all.stateEnd = function() T.log("level ended") end
  all.menuTick = function(_, frame) if frame % 30 == 0 then T.log("menu, frame %d", frame) end end
  scenarios.gta_money = all
  -- the cargo's and the missions' own tests, their knocks and pay, with a tank body on
  for _, name in ipairs({ "delivery_job", "mission" }) do
    local copy = {}
    for key, step in pairs(scenarios[name]) do if type(key) ~= "number" then copy[key] = step end end
    copy[1] = { at = 29, run = function() own("up_body", 2); T.log("RESULT with a tank body: x %.2f", U().carDamageScale()) end }
    for _, step in ipairs(scenarios[name]) do copy[#copy + 1] = step end
    scenarios[name .. "_tank"] = copy
  end
end

return F
