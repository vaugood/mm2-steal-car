-- Modtown Madness 2 autotest: shooting on foot (foot-gun branch, footgun.lua).
-- Registered from main.lua.
--
--   footgun_poses   the stock ped sequences side by side, from the front and
--                   the side (which one suits a gun in the hand?), and a dive
--                   held on the ground by leaving Update out
--   aimarm_poses    the arm held out and the pistol, from four sides (to=N: N pistols; to=night)

--
--   footgun to=<mode> [city=london]      real keys, on foot
--         car      a traffic car held 18 m ahead: F draws, F held shoots, it
--                  smokes and stops; first person (C) too; onHit is called
--         walk     UP held while shooting: you walk (and run) and shoot
--         cop      a police car 18 m ahead: wrecked after gunCopHits
--         ped      a pedestrian: one hit, down, up again
--         officer  the officer who gets out after you: hit, down, up, after
--                  you again; footGunOfficerQuit hits: back to his car
--         arm      (aim-arm) the arm up, down while running and in a dive, away
--         armcop   (aim-arm) the officer points his pistol at you
--         officer2 the same, BUSTED while he's down, then respawned
--         bustmsg  shooting till a real bust: BUSTED! shows at once
--         mark     G.prefer: the marked traffic car, not the police car nearer
--         busy     no shots in the air, diving, getting in, busted; the gun is
--                  still out after a jump and a dive, away in the car
--         jack     a carjack with the gun out and F held: no shots, then the
--                  car is yours and F draws the gun in it
--         reset    the mod's onReset (called from Lua) with the gun out: in the
--                  car, gun away, the car's camera
--         level    shoot, end the level (Game:BeDone), shoot again in the next
--         map      F on foot doesn't turn the game's map round
--         drown    off sf's pier with UP and F held: a real drowning
--         stage    listeners registered from an onHit call: from the next hit on
--         markcar  prefer() from the car
--         wall     nothing to aim at: the shots go straight ahead
--         fps      what it costs a frame, gun out and away
--         off      control, cfg footGun false: F on foot does nothing, F in
--                  the car still draws

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end

-------------------------------------------------------------------------------
-- footgun_poses
-------------------------------------------------------------------------------
local SEQ = { "STAND", "STAND2", "ANTIC", "ANTIC2", "WALK_ANTIC", "BACKUP", "BACKUP_WALK", "STAND_ANTIC" }
local PO = nil
local camM = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0)
local function closeCam(c, at)
  local cam = Player.XCam
  camM.m30, camM.m31, camM.m32 = at.x, at.y, at.z
  cam.Target, cam.AzimuthLock = camM, true
  cam.Azimuth = math.atan(c.x - at.x, c.z - at.z)
  cam.Distance = math.sqrt((c.x - at.x) ^ 2 + (c.z - at.z) ^ 2)
  cam.Height, cam.Incline = c.y - at.y, 0
  if not Player.CamView:IsCurrentCamera(cam) then Player.CamView:SetCam(cam) end
end
local function face(p, q, f)  -- (peds face -Z)
  p:SetMatrix(Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, q.x, q.y, q.z))
  p:SetPosition(q)
end
local function poses()
  return {
    { at = 30, run = function() H.placeOnOpenRoad(T) end },
    { at = 60, run = function()
        local m = Player.Car.Instance:GetMatrix()
        local c, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
        local f = v(-b.x, 0, -b.z)
        PO = { peds = {}, at = {}, mid = c + f * 12, f = f, r = v(r.x, 0, r.z), t0 = os.clock() }
        H.modCfg.carJobs = false
        local hit = PHYS:Collide(v(PO.mid.x, c.y + 3, PO.mid.z), v(PO.mid.x, c.y - 12, PO.mid.z))
        PO.y = hit and hit.Point.y or c.y
        for k, s in ipairs(SEQ) do
          local p = pedScriptedPed()
          p:Init("pedmodel_man")
          pcall(function() p.SnapToGround = false end)
          PO.peds[k] = p
          local q = PO.mid + PO.r * ((k - 4.5) * 1.1)
          PO.at[k] = v(q.x, PO.y, q.z)
          face(p, PO.at[k], PO.f * -1.0)
          p:PlayAnimation(s, true)
          T.log("%d: %s, %d frames", k, s, p:GetSequenceFrameCount(s))
        end
      end },
    { from = 61, to = 1e9, each = function()
        if not PO then return end
        local t = os.clock() - PO.t0
        local side = t > 4 and t < 7
        for k, p in ipairs(PO.peds) do
          if side and not PO.side then face(p, PO.at[k], PO.f * -0.3 + PO.r * 0.95) end
          if t > 7 and not PO.dive then p:PlayAnimation("WALK_LDIVE", false) end
          -- (the dive: 1-4 held at 34 frames for 2 s, 5-8 run on)
          if not (t > 7 + 34 / 30 and t < 7 + 34 / 30 + 2 and k <= 4) then p:Update() end
        end
        PO.side, PO.dive = side or PO.side, t > 7 or PO.dive
        local at = v(PO.mid.x, PO.y + 1.0, PO.mid.z)
        closeCam(at - PO.f * 6, at)
        for i, s in ipairs({ 0.5, 1.5, 2.5, 5, 6, 8.0, 9.0, 9.9, 10.6, 11.6 }) do
          if t > s and (PO.n or 0) < i then PO.n = i; T.log("SHOT fgp_%02d", i) end
        end
        if t > 13 then PO = nil; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- aimarm_poses: the arm and the pistol (the hook's Aim and Gun), seen from the
-- front, the side, behind and close to
-------------------------------------------------------------------------------
-- name, model, share, degrees to the right, degrees up, kick, animation
local ARMS = {
  { "down", "pedmodel_man", 0, 0, 0, 0, "STAND" },
  { "ahead", "pedmodel_man", 1, 0, 0, 0, "STAND" },
  { "up30", "pedmodel_man", 1, 0, 30, 0, "STAND" },
  { "down30", "pedmodel_man", 1, 0, -30, 0, "STAND" },
  { "right80", "pedmodel_man", 1, 80, 0, 0, "STAND" },
  { "left45", "pedmodel_woman", 1, -45, 0, 0, "STAND" },
  { "kick, walking", "pedmodel_woman", 1, 0, 0, 0.45, "WALK" },
  { "running, half way", "pedmodel_man", 0.5, 0, 0, 0, "RUN" },
}
local function armPoses()
  return {
    { at = 30, run = function() H.placeOnOpenRoad(T) end },
    { at = 60, run = function()
        local m = Player.Car.Instance:GetMatrix()
        local c, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
        local f = v(-b.x, 0, -b.z)
        PO = { peds = {}, at = {}, mid = c + f * 12, f = f, r = v(r.x, 0, r.z), t0 = os.clock() }
        H.modCfg.carJobs = false
        local hit = PHYS:Collide(v(PO.mid.x, c.y + 3, PO.mid.z), v(PO.mid.x, c.y - 12, PO.mid.z))
        PO.y = hit and hit.Point.y or c.y
        for k, a in ipairs(ARMS) do
          local p = pedScriptedPed()
          p:Init(a[2])
          pcall(function() p.SnapToGround = false end)
          p.Gun = k <= (tonumber(os.getenv("MODTOWN_TEST_TO") or "") or 8)  -- (to=N: N pistols)
          PO.peds[k] = p
          local q = PO.mid + PO.r * ((k - 4.5) * 1.3)
          PO.at[k] = v(q.x, PO.y, q.z)
          p:PlayAnimation(a[7], true)
          T.log("%d: %s", k, a[1])
        end
      end },
    { from = 61, to = 1e9, each = function()
        if not PO then return end
        local t = os.clock() - PO.t0
        -- from the front, the right, behind; then the second one close to
        local view = t < 2 and 1 or t < 4 and 2 or t < 6 and 3 or 4
        local f = view == 1 and PO.f * -1.0 or view == 2 and PO.r * 0.97 + PO.f * -0.24 or view == 3 and PO.f or PO.r
        for k, p in ipairs(PO.peds) do
          local a = ARMS[k]
          face(p, PO.at[k], f)
          local h, e = math.rad(a[4]), math.rad(a[5])
          local rx, rz = -f.z, f.x
          p:Aim(v((f.x * math.cos(h) + rx * math.sin(h)) * math.cos(e), math.sin(e), (f.z * math.cos(h) + rz * math.sin(h)) * math.cos(e)), a[3], a[6])
          p:Update()
        end
        local n = view == 4 and (t < 8 and 2 or 7) or nil
        local at = n and v(PO.at[n].x, PO.y + 1.4, PO.at[n].z) or v(PO.mid.x, PO.y + 1.0, PO.mid.z)
        closeCam(at - PO.f * (n and 1.7 or 6), at)
        for i, s in ipairs({ 1.2, 3.2, 5.2, 7.2, 9.2 }) do
          if t > s and (PO.n or 0) < i then PO.n = i; T.log("SHOT arm_%02d", i) end
        end
        if t > 10 then PO = nil; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- footgun
-------------------------------------------------------------------------------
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
local function shot(n) T.log("SHOT fg_%s", n); wait(0.4) end
local function key(how, k) T.log("KEYS %s %s", how, k) end
local held, hits, failed = {}, {}, false
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function lineAt(a, b) return (api().copsight.lineClear(v(a.x, a.y + 1.2, a.z), v(b.x, b.y + 1.2, b.z))) end
local function groundY(p) local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z)); return g and g.Point.y end

local function getOut()
  key("tap", "E")
  ok(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() end), "on foot")
  wait(0.3)
end
-- on foot `back` m behind the nearest traffic car driving straight on, which is held
local function behindTraffic(back)
  local here, best = api().getPosition(), nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and api().reactions.live(amb) and amb.State == 0 and amb.Speed > 3 then
      local m = amb:GetMatrix()
      local p, b = m:GetRow(3), m:GetRow(2)
      local q = v(p.x + b.x * back - b.z * 2.5, p.y + b.y * back, p.z + b.z * back + b.x * 2.5)
      local y = groundY(q)
      if math.abs(b.y) < 0.05 and y and math.abs(y - p.y) < 1.5 and lineAt(q, p) then
        local d = p:Dist(here)
        if not best or d < best.d then best = { i = i, amb = amb, d = d, q = v(q.x, y, q.z) } end
      end
    end
  end
  ok(best, "a traffic car to shoot at: #%s, %.0f m off", tostring(best and best.i), best and best.d or -1)
  held[#held + 1] = best.amb
  api().placePed(best.q, 0)
  local function look() local c = best.amb:GetMatrix():GetRow(3); api().setHeading(math.atan(c.x - best.q.x, c.z - best.q.z)) end
  look(); wait(0.5); look()
  return best
end
-- police #0 `k` m ahead of you
local function copAhead(k, side)
  local p, h = api().getPosition(), api().getHeading()
  local f = v(math.sin(h), 0, math.cos(h))
  local cop = AIMAP:Police(0)
  local sim = cop.Car.CarSim
  local q = v(p.x + f.x * k - f.z * (side or 0), p.y, p.z + f.z * k + f.x * (side or 0))
  sim.ResetPosition = v(q.x, (groundY(q) or p.y) + 0.5, q.z)
  sim.ResetRotation = math.atan(-f.x, -f.z)
  cop:Reset()
  cop.ChasePlayers = false
  return cop
end
local function target(kind, s)
  return untilTrue(s or 3, function() return st().target and st().target.kind == kind end)
end

local MODE = {}
function MODE.car()
  getOut()
  local t = behindTraffic(18)
  key("tap", "F")
  ok(untilTrue(2, function() return st().out end), "F draws the gun on foot")
  ok(target("traffic"), "the crosshair is on a car"); shot("car1_aim")
  key("down", "F")
  untilTrue(3, function() return st().shots > 0 end); T.log("SHOT fg_car2_fire")
  local at
  ok(untilTrue(6, function() for i, h in pairs(st().hurt) do if h.hits >= H.modCfg.gunSmokeHits then at = i end end return at end), "hit %d times", H.modCfg.gunSmokeHits)
  key("up", "F"); key("tap", "C")
  ok(untilTrue(2, function() return api().isFirstPerson() end), "first person"); wait(0.5); shot("car3_fp")
  key("down", "F"); wait(0.2); shot("car4_fpfire")
  local n = untilTrue(8, function() return st().stopped > 0 end)
  key("up", "F")
  ok(n, "stopped after %d shots, %d hits", st().shots, st().hits)
  key("tap", "C"); wait(1.5); shot("car5_smoke")
  local last = hits[#hits]
  ok(#hits == st().hits and last.kind == "traffic" and last.done and last.onFoot and last.pos,
     "onHit called %d times, the last %s #%s done %s, %d hits", #hits, last.kind, tostring(last.index), tostring(last.done), last.hits)
  ok(AIMAP:Vehicle(last.index).Speed < 0.5, "standing still, crimes %d", #api().crimes())
end
function MODE.walk()
  getOut(); behindTraffic(35)
  key("tap", "F"); wait(0.6)
  for _, how in ipairs({ "walk", "run" }) do
    local p0, s0 = api().getPosition(), st().shots
    if how == "run" then key("down", "SPACE") end
    key("down", "UP"); key("down", "F")
    local t0 = os.clock()
    while os.clock() - t0 < 1.4 do coroutine.yield() end
    T.log("SHOT fg_walk_%s", how); wait(0.6)
    key("release", ""); wait(0.3)
    local d = flat(api().getPosition(), p0)
    ok(d > 2 and st().shots - s0 >= 4, "%s: %.1f m and %d shots in 2 s", how, d, st().shots - s0)
  end
end
function MODE.cop()
  getOut(); behindTraffic(45)
  -- (hit, it's after you: it drives off round the traffic, out of the crosshair's
  -- cone after 4 or 5 hits unless you turn with it, and could bust you first)
  H.modCfg.bustTime = 1e6
  local cop = copAhead(18); wait(1)
  key("tap", "F")
  ok(target("cop"), "the crosshair is on the police car"); shot("cop1")
  key("down", "F")
  local n = untilTrue(20, function()
    local p, c = api().getPosition(), cop.Car.Instance:GetMatrix():GetRow(3)
    api().setHeading(math.atan(c.x - p.x, c.z - p.z))
    return st().cops > 0
  end)
  key("up", "F")
  ok(n and cop.IsDamagedOut, "wrecked after %d shots, wanted %d", st().shots, api().getWanted())
  ok(api().getWanted() > 0, "wanted for it")
  ok(hits[#hits].kind == "cop" and hits[#hits].done, "onHit: cop, done")
  wait(1.2); shot("cop2")
end
function MODE.ped()
  getOut()
  local me, best = api().getPosition(), nil
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and ped.State == 0 then
      local p = ped.Position
      local d = p:Dist(me)
      if d < 200 and (not best or d < best.d) then
        for a = 0, 7 do
          local q = v(p.x - math.sin(a * 0.785) * 10, p.y, p.z - math.cos(a * 0.785) * 10)
          local y = groundY(q)
          if y and math.abs(y - p.y) < 0.4 and lineAt(q, p) then best = { i = i, d = d, q = v(q.x, y, q.z), h = a * 0.785 }; break end
        end
      end
    end
  end
  ok(best, "a pedestrian to aim at")
  H.modCfg.gunPedLast = -3  -- (this test: people before cars)
  api().placePed(best.q, best.h)
  key("tap", "F")
  ok(target("ped", 6), "the crosshair is on a pedestrian"); wait(0.2); shot("ped1")
  key("tap", "F")
  ok(untilTrue(2, function() return st().peds >= 1 end), "one hit")
  local i = hits[#hits].index
  ok(hits[#hits].kind == "ped" and hits[#hits].done, "onHit: ped #%d, down", i)
  wait(0.7); shot("ped2")
  local up = untilTrue(12, function() return not api().peddodge.isActive(i) end)
  ok(up, "up again %.1f s later", up or -1); shot("ped3")
end
local function O() return api().footCop().state() end
local function faceHim()
  local o, p = O(), api().getPosition()
  if o then api().setHeading(math.atan(o.pos.x - p.x, o.pos.z - p.z)) end
end
local function officerOut()
  getOut(); behindTraffic(45)
  H.modCfg.bustTime = 1e6
  local cop = copAhead(20, 0); wait(0.5)
  for _ = 1, 2 do api().raiseWanted("test") end
  cop.ChasePlayers = true
  local t = untilTrue(40, function() if cop.InPursuit and not O() then cop:SetSpeedCap(0) end return O() end)
  ok(t, "an officer gets out"); faceHim()
end
local function shootHim(n)
  local o = O()
  ok(untilTrue(6, function() faceHim() return st().target and st().target.kind == "officer" end), "the crosshair is on the officer (%s, %.0f m)", o.phase, flat(o.pos, api().getPosition()))
  shot("off" .. n .. "a")
  key("tap", "F")
  ok(untilTrue(2, function() faceHim() return O() and O().phase == "fall" end), "hit %d: down he goes", n)
  ok(hits[#hits].kind == "officer" and hits[#hits].index == o.i, "onHit: officer of cop #%d", hits[#hits].index)
end
function MODE.officer()
  officerOut()
  key("tap", "F"); wait(0.4)
  for n = 1, H.modCfg.footGunOfficerQuit do
    shootHim(n)
    wait(1.4); shot("off" .. n .. "b")
    ok(st().target == nil or st().target.kind ~= "officer", "not aimed at while he's down")
    local up = untilTrue(6, function() return not O() or O().phase ~= "fall" end)
    ok(up, "up again %.1f s after the hit, now %s", 1.8 + (up or 0), O() and O().phase or "put away")
    if n < H.modCfg.footGunOfficerQuit then
      ok(O() and O().phase == "chase", "after you again")
      wait(0.8); shot("off" .. n .. "c")
    end
  end
  ok(not O() or O().phase == "back", "he has had enough: back to his car")
  shot("off_back")
  local e = untilTrue(30, function() return O() == nil end)
  ok(e, "%s %.0f s later, wanted %d", tostring(api().footCop().stats().lastEnd), e or -1, api().getWanted())
end
-- (aim-arm) the pistol lowered while you run, raised again, in a dive; the
-- officer pointing his at you, seen in first person; none at 1 star
local function armOf(who) local ar = api().aimArm().arms()[who]; return ar and ar.share or nil end
function MODE.arm()
  getOut(); behindTraffic(35)
  key("tap", "F")
  ok(untilTrue(2, function() return armOf("you") == 1 end), "the arm is up"); shot("arm1_up")
  key("down", "SPACE"); key("down", "UP")
  ok(untilTrue(3, function() return armOf("you") == 0 end), "it hangs while you run"); shot("arm2_run")
  key("release", "")
  ok(untilTrue(3, function() return armOf("you") == 1 end), "up again when you stop")
  key("tap", "LCTRL"); wait(0.35); T.log("SHOT fg_arm3_dive")
  ok(untilTrue(2, function() return armOf("you") ~= nil and armOf("you") < 0.2 end), "down in a dive")
  ok(untilTrue(6, function() return armOf("you") == 1 end), "up after it")
  ok(untilTrue(12, function() return armOf("you") == nil end), "gone with the gun"); shot("arm4_away")
end
function MODE.armcop()
  officerOut()
  H.modCfg.footCopStop = 3.5  -- (not right in your face)
  key("tap", "C"); wait(1.5)  -- (the view goes by way of the car's camera first: armfp)
  local up = untilTrue(10, function() faceHim() return armOf("officer") == 1 end)
  ok(up, "the officer points his pistol at you, %.1f m off", O() and flat(O().pos, api().getPosition()) or -1)
  T.log("SHOT fg_cop1"); untilTrue(1.2, function() faceHim() end)
  T.log("SHOT fg_cop2"); untilTrue(1.2, function() faceHim() end)
  T.log("SHOT fg_cop3"); untilTrue(0.5, function() faceHim() end)
  H.modCfg.aimCopStars = 9
  ok(untilTrue(1, function() faceHim() return armOf("officer") == nil end), "no pistol below aimCopStars")
  T.log("SHOT fg_cop4"); untilTrue(0.5, function() faceHim() end)
end
-- the switch to first person with the officer out, a picture every 0.35 s
-- (cfg=aimArm:false is the control)
function MODE.armfp()
  officerOut()
  H.modCfg.footCopStop = 3.5
  for n = 1, 2 do
    key("tap", "C")
    for i = 1, 5 do
      untilTrue(0.35, function() faceHim() end)
      local c, p = Player.CamView.CurrentCamera:GetMatrix():GetRow(3), api().getPosition()
      T.log("SHOT fg_fp%d%d", n, i)
      T.log("INFO first %s, camera %.2f %.2f %.2f, you %.2f %.2f %.2f, officer's arm %s", tostring(api().isFirstPerson()), c.x, c.y, c.z, p.x, p.y, p.z, tostring(armOf("officer")))
    end
    key("tap", "C"); wait(0.6)
  end
end
function MODE.officer2()
  officerOut()
  key("tap", "F"); wait(0.4)
  shootHim(1)
  api().forceRespawn("busted")
  local s0 = st().shots
  key("down", "F"); wait(1.5); shot("busted")
  ok(st().shots == s0 and not st().out, "BUSTED: no shots, the gun is away")
  ok(untilTrue(12, function() return not api().respawnPending() end), "released"); key("up", "F"); wait(1)
  ok(O() == nil, "the officer is gone (%s)", tostring(api().footCop().stats().lastEnd))
  key("tap", "F"); wait(0.6)
  ok(st().out and st().foot, "F draws again after the respawn"); shot("respawned")
end
function MODE.bustmsg()
  -- shooting till the bust: "BUSTED!" is read before you're taken away, not
  -- after the crimes' own messages
  getOut(); behindTraffic(45)
  H.modCfg.gunCopHits = 1000
  local cop, said = copAhead(6), nil
  api().watchHud(function(text) T.log("INFO HUD '%s'", text); if text == "BUSTED!" then said = said or os.clock() end end)
  wait(0.5)
  for _ = 1, 2 do api().raiseWanted("test") end
  cop.ChasePlayers = true
  key("tap", "F"); wait(0.4); key("down", "F")
  local kinds, k, t0 = { "cop_shot", "ped_shot", "shooting" }, 0, 0
  ok(untilTrue(40, function()
    -- (what holding F into a crowd with cops about does)
    if os.clock() - t0 > 0.4 then t0 = os.clock(); k = k + 1; api().crime(kinds[k % 3 + 1]) end
    return api().respawnPending()
  end), "%s", tostring(api().respawnPending()))
  local b = os.clock()
  wait(1); T.log("SHOT fg_bustmsg")
  untilTrue(12, function() return not api().respawnPending() end)
  key("up", "F")
  ok(said and said - b < 0.5, "BUSTED! on the HUD %.1f s after the bust", said and said - b or -1)
end
function MODE.mark()
  getOut()
  local t = behindTraffic(30)
  copAhead(14, -3); wait(1)
  key("tap", "F")
  ok(target("cop"), "unmarked: the police car comes first"); shot("mark1")
  G().prefer("traffic", t.i)
  ok(untilTrue(2, function() local x = st().target; return x and x.kind == "traffic" and x.i == t.i end), "marked: traffic #%d", t.i)
  shot("mark2")
  key("down", "F")
  ok(untilTrue(8, function() return st().stopped > 0 end), "stopped")
  key("up", "F")
  ok(G().preferred() == nil and hits[#hits].index == t.i and hits[#hits].done, "the mark is dropped, onHit told")
end
function MODE.busy()
  H.modCfg.gunCone, H.modCfg.gunAway = 25, 30
  getOut()
  key("tap", "F"); wait(0.6); ok(st().out, "drawn")
  local function none(name, on, key2)
    key("down", "F"); wait(0.5); key("tap", key2)
    ok(untilTrue(2, on), name)
    wait(0.05)
    local s0, n = st().shots, 0
    while on() do
      n = n + 1
      if n == 10 then T.log("SHOT fg_busy_%s", name:gsub(" ", "")) end
      if st().shots ~= s0 and on() then ok(false, "%s: a shot", name) end
      coroutine.yield()
    end
    ok(n > 10 and st().out, "%s: no shot in %d frames, still out", name, n)
    ok(untilTrue(1.5, function() return st().shots > s0 end), "shoots again after it")
    key("up", "F"); wait(0.3)
  end
  none("in the air", api().isInAir, "LSHIFT")
  none("diving", api().isDown, "LCTRL")
  ok(not st().looking, "no looking back")
  -- into your own car, F held
  local m = Player.Car.Instance:GetMatrix()
  local c, r = m:GetRow(3), m:GetRow(0)
  api().placePed(v(c.x - r.x * 2, c.y, c.z - r.z * 2), api().getHeading()); wait(0.3)
  key("tap", "E"); wait(0.15)
  local s0 = st().shots
  key("down", "F"); wait(0.3); T.log("SHOT fg_busy_getin")
  local early = false
  untilTrue(6, function() if st().shots > s0 and api().entryCam().busy() then early = true end return not api().isOnFoot() end)
  key("up", "F")
  ok(not api().isOnFoot() and not early, "getting in: no shot")
  wait(0.5); ok(not st().foot, "in the car: the gun on foot is away")
  if not st().out then key("tap", "F"); wait(0.4) end
  ok(st().out, "F draws it in the car"); wait(0.3); shot("busy_incar")
end
function MODE.jack()
  getOut()
  local t = behindTraffic(12); wait(0.8)
  local m = t.amb:GetMatrix()
  local c, r = m:GetRow(3), m:GetRow(0)
  local q = v(c.x - r.x * 2.2, c.y, c.z - r.z * 2.2)
  q.y = groundY(q) or c.y
  api().placePed(q, math.atan(r.x, r.z)); wait(0.3)
  key("tap", "F"); wait(0.6); ok(st().out, "drawn"); shot("jack1")
  key("tap", "E"); wait(0.2)
  local s0, bad = st().shots, 0
  key("down", "F")
  local n = untilTrue(10, function()
    if api().isOnFoot() and st().shots > s0 then bad = bad + 1 end
    return not api().isOnFoot()
  end)
  key("up", "F"); held = {}
  ok(n and bad == 0, "the car is yours (%s), no shot during the carjack", tostring(api().getCarName()))
  ok(not st().foot, "the gun on foot is away"); wait(0.5)
  if not st().out then key("tap", "F"); wait(0.4) end
  ok(st().out, "F draws it in the car"); shot("jack2")
end
function MODE.reset()
  getOut()
  key("tap", "F"); wait(1); ok(st().out and st().foot, "drawn")
  modsystem.getMod("modtownmadness").onReset(); wait(1)
  ok(not api().isOnFoot() and not st().out and not st().foot, "after the reset: in the car, the gun away")
  ok(Player.CamView:IsCurrentCamera(Player.NearCam), "the car's camera"); shot("reset")
end
local FLAG = "modtown_footgun_level.txt"
function MODE.level()
  local f = io.open(FLAG, "r")
  local second = f ~= nil
  if f then f:close(); os.remove(FLAG) end
  getOut(); behindTraffic(18)
  key("tap", "F"); ok(target("traffic"), "%s level: the crosshair is on a car", second and "second" or "first")
  key("down", "F")
  ok(untilTrue(5, function() return #hits >= 2 end), "%d hits, onHit called %d times", st().hits, #hits)
  T.log("SHOT fg_level%d", second and 2 or 1); wait(0.4)
  if second then key("up", "F"); return end
  key("release", "")
  f = io.open(FLAG, "w"); f:write("1"); f:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end
function MODE.map()
  getOut()
  local function orient() return tostring(Player.HUD.Map:GetOrient()) end
  Player.HUD.Map:SetMapMode(1); wait(0.5)
  local a = orient(); shot("map1")
  key("tap", "F"); wait(0.6); local b = orient(); shot("map2")
  key("tap", "F"); wait(0.6); local c = orient()
  key("tap", "LSHIFT"); wait(0.2); key("tap", "F"); wait(1.2); local d = orient(); shot("map3")
  ok(a == b and b == c and c == d, "the map's way round: %s, F %s, F %s, F in the air %s", a, b, c, d)
end
function MODE.wall()
  H.modCfg.footGunCone, H.modCfg.footGunPedCone = 0, 0
  getOut()
  key("tap", "F"); wait(0.5); shot("wall1")
  key("down", "F"); wait(1.2); shot("wall2"); key("up", "F")
  key("tap", "C"); wait(1); shot("wall3_fp"); key("down", "F"); wait(0.6); shot("wall4_fp"); key("up", "F")
  ok(st().shots >= 4 and st().hits == 0, "%d shots straight ahead, no hits", st().shots)
end
function MODE.drown()
  -- (respawnfix.lua's pier) into the bay with UP and F held: a real drowning
  getOut()
  H.modCfg.gunAway = 60
  api().placePed(v(-665, 2, -800), math.pi); wait(0.5)
  key("tap", "F"); wait(0.6); ok(st().out and st().foot, "drawn"); shot("drown1")
  key("down", "UP"); key("down", "F")
  local wet, last = 0, st().shots
  ok(untilTrue(25, function()
    -- (under water, before you've drowned: no shots either)
    local n = st().shots
    if api().waterStats().inFor > 0.05 and n > last then wet = wet + 1 end
    last = n
    return api().respawnPending()
  end), "%s at %s", tostring(api().respawnPending()), T.vecStr(api().getPosition()))
  ok(last > 5 and wet == 0, "%d shots on the way, %d while drowning", last, wet)
  wait(0.1)
  local s0 = st().shots
  shot("drown2")
  untilTrue(12, function() return not api().respawnPending() end)
  ok(st().shots == s0 and not st().out, "WASTED: no shots with F held, the gun is away"); key("release", ""); wait(1)
  ok(api().isOnFoot() and not st().out, "on land again, the gun away"); shot("drown3")
  key("tap", "F"); wait(0.6); ok(st().out and st().foot, "F draws again"); shot("drown4")
end
function MODE.stage()
  -- a mission's next stage registered from onHit: not told of the hit that started it
  getOut(); behindTraffic(18)
  local n1, late = 0, 0
  G().onHit("s1", function()
    n1 = n1 + 1
    G().onHit("s1", nil)
    for k = 1, 12 do G().onHit("s2_" .. k, function() late = late + 1 end) end
  end)
  key("tap", "F"); ok(target("traffic"), "the crosshair is on a car"); wait(0.3)
  key("tap", "F"); wait(0.8)
  ok(#hits == 1 and n1 == 1, "one hit, the first stage told once")
  ok(late == 0, "the next stage's listeners told of it %d times", late)
  key("tap", "F"); wait(0.8)
  ok(#hits == 2 and n1 == 1 and late == 12, "the next hit: only the next stage (%d of 12)", late)
end
function MODE.markcar()
  -- prefer() from the car: a marked traffic car over a police car nearer
  H.modCfg.gunCone = 40
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if not best and amb and api().reactions.live(amb) and amb.State == 0 and amb.Speed > 3 then
      local t = amb:GetMatrix()
      local p, k = t:GetRow(3), t:GetRow(2)
      local q = v(p.x + k.x * 30, p.y + k.y * 30, p.z + k.z * 30)
      local y = groundY(q)
      if math.abs(k.y) < 0.05 and y and math.abs(y - p.y) < 1.5 and lineAt(q, p) then best = { i = i, amb = amb, q = v(q.x, y + 0.5, q.z), f = v(-k.x, 0, -k.z) } end
    end
  end
  ok(best, "a traffic car ahead"); held[1] = best.amb
  H.CJ.placeCar(best.q, best.f); wait(1)
  local m = Player.Car.Instance:GetMatrix()
  local c, b = m:GetRow(3), m:GetRow(2)
  local cop = AIMAP:Police(0)
  cop.Car.CarSim.ResetPosition = v(c.x - b.x * 12 + b.z * 3.5, c.y + 0.5, c.z - b.z * 12 - b.x * 3.5)
  cop.Car.CarSim.ResetRotation = math.atan(b.x, b.z); cop:Reset(); cop.ChasePlayers = false; wait(1)
  key("tap", "F"); ok(target("cop"), "unmarked: the police car")
  G().prefer("traffic", best.i)
  ok(untilTrue(2, function() local x = st().target; return x and x.kind == "traffic" and x.i == best.i end), "marked: traffic #%d", best.i)
  shot("markcar")
  key("down", "F"); ok(untilTrue(8, function() return st().stopped > 0 end), "stopped"); key("up", "F")
  ok(G().preferred() == nil and hits[#hits].index == best.i and hits[#hits].onFoot == false, "the mark is dropped, onHit: not on foot")
end
function MODE.fps()
  H.modCfg.gunAway = 60
  getOut()
  local g, f, sum, n = G(), modsystem.getMod("modtownmadness").footgun, 0, 0
  local worst = 0
  for _, m in ipairs({ g, f }) do
    local u = m.update
    m.update = function(...)
      local t = os.clock(); u(...); local e = os.clock() - t
      sum, worst = sum + e, math.max(worst, e)
    end
  end
  for _, how in ipairs({ "away", "out" }) do
    if how == "out" then key("tap", "F"); wait(1) end
    sum, worst, n = 0, 0, 0
    local t0 = os.clock()
    while os.clock() - t0 < 6 do n = n + 1; coroutine.yield() end
    T.log("RESULT ok fps gun %s: %.1f fps, %.3f ms a frame, worst %.1f ms", how, n / 6, sum / n * 1000, worst * 1000)
  end
end
function MODE.off()
  ok(H.modCfg.footGun == false, "control: footGun off")
  getOut()
  Player.HUD.Map:SetMapMode(1); wait(0.5)
  local a = tostring(Player.HUD.Map:GetOrient())
  key("tap", "F"); wait(0.6)
  T.log("RESULT ok (without footGun) the map's way round: %s, F on foot: %s", a, tostring(Player.HUD.Map:GetOrient()))
  key("down", "F"); wait(1); shot("off_foot"); key("up", "F")
  ok(not st().out and st().shots == 0, "F on foot: nothing")
  key("tap", "E"); wait(5)
  ok(not api().isOnFoot(), "in the car")
  key("tap", "F"); wait(0.6)
  ok(st().out, "F in the car draws"); shot("off_car")
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.footgun_poses = poses()
  scenarios.aimarm_poses = armPoses()
  scenarios.aimarm_poses.menuLoaded = function() if os.getenv("MODTOWN_TEST_TO") == "night" then MMSTATE.TimeOfDay = 3 end end
  scenarios.footgun = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        local mode = os.getenv("MODTOWN_TEST_TO") or "car"
        co = coroutine.create(function()
          wait(1.5)
          H.modCfg.gunTracer = 0.4  -- (a shot's line and flash long enough for the pictures)
          G().onHit("test", function(x) hits[#hits + 1] = x end)
          MODE[mode]()
        end)
      end },
    { from = 31, to = 1e9, each = function()
        for _, a in ipairs(held) do a:SetSpeedCap(0) end
        if not co then return end
        local good, err = coroutine.resume(co)
        if failed then return end
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL footgun: %s", tostring(err)) end
          T.log("INFO shots %d hits %d drawn %d, draw error %s, health %s", st().shots, st().hits, st().drawn, tostring(G().lastError), tostring(api().getHealth()))
          if good then T.quit() return end
          failed = true
          -- (a moment before quitting: the picture was of nothing)
          co = coroutine.create(function() shot("zz_fail"); wait(0.3); T.quit() end)
        end
      end },
  }
end

return F
