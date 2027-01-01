-- Modtown Madness 2 autotest: faults a review of the feel branch claimed, each
-- made to happen with real keys and mouse. From main.lua.
--
--   feelfix to=<mode>[+<mode>...]
--     legs      gun out, sidestepping (or standing turned), E at your own car:
--               the hips must be straight all through the shot
--     legsbust  the same, arrested while sidestepping
--     jack      a star, gun out, running at a stopped traffic car, E: the body
--               stays where you stopped until you are in (jackold: footMouse off)
--     device    left button held 2 s on foot: shots and metres. Run it with the
--               control device set to the mouse in the player's settings
--     bound     handbrake on A in the player's settings: A, then 1, then W A S D
--   raw_window to=graphics|plain
--     Cruise, mouse, back to the menu, (Options > Graphics > Done,) Cruise
--     again: the mouse must still be counted

local D = {}
local T, H, co
local fails = 0
local still  -- a traffic car held where it is
local DEG = 180 / math.pi
local FLAG = "modtown_rawwindow_flag.txt"

local function v(x, y, z) return Vector3(x, y, z) end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function key(k, down) T.log("KEYS %s %s", down and "down" or "up", k) end
local function tap(k) T.log("KEYS tap %s", k) end
local function api() return H.onfootApi() end
local function gun() return api().gun().state() end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function bodyAt() return api().getPed():GetMatrix():GetRow(3) end
local function legsNow() return math.abs((api().getPed().Legs or 0) * DEG) end

local function noise()
  local c = H.modCfg
  c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
  c.streetLife = false
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery = 1e9, 1e9
end

local function getOut()
  T.log("KEYS release"); wait(0.2)
  if not api().isOnFoot() then
    tap("E"); wait(1)
    local t = os.clock()
    while (not api().isOnFoot() or api().entryCam().busy() or api().entryCam().blending()) and os.clock() - t < 6 do coroutine.yield() end
    wait(0.3)
  end
  return ok(api().isOnFoot(), "on foot")
end
local function drawGun(out)
  if gun().out then return end
  tap("F"); wait(0.6)
  ok(gun().out, "the gun is out")
end
-- beside your car, `along` m towards its front, `off` m from its middle, on its left, facing `h`
local function beside(along, off, h)
  local c = Player.Car:GetICS():GetMatrix()
  local b, r = c:GetRow(2), c:GetRow(0)
  local p = c:GetRow(3) - b * along - r * off
  local g = PHYS:Collide(p + v(0, 2, 0), p - v(0, 4, 0))
  local face = math.atan(-b.x, -b.z)
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), face + (h or 0))
  local f = api().footCam()
  if f.on() then f.state().used = true end
  wait(0.4)
end

local MODE = {}

function MODE.legs()
  if not getOut() then return end
  for _, how in ipairs({ "side", "stand" }) do
    if not getOut() then return end
    drawGun()
    beside(-1.5, 2.0)
    if how == "side" then
      -- (the camera across the car: D goes along it)
      beside(-1.5, 2.2, math.pi / 2)
      key("D", true); wait(0.5)
    else
      T.log("MOUSE move %.0f 0 200", 42 / (H.modCfg.mouseCamSpeed or 0.12) / (H.modCfg.footMouseAim or 1)); wait(0.6)
    end
    local before = legsNow()
    tap("E")
    local t, most, n, busy, held = os.clock(), 0, 0, false, false
    while os.clock() - t < 3 and api().isOnFoot() do
      coroutine.yield()
      if api().entryCam().busy() then
        if not busy then busy = true; coroutine.yield() end -- (the frame of the key itself still walked)
        most, n = math.max(most, legsNow()), n + 1
        if n == 12 then T.log("SHOT ff_legs_%s", how) end
      end
    end
    T.log("KEYS release")
    ok(before > 15 and n > 5 and most < 1, "%s: legs %.0f degrees before E; in the shot (%d frames) %.0f at most", how, before, n, most)
    wait(1.5)
  end
end

function MODE.legsbust()
  if not getOut() then return end
  drawGun(); beside(-1.5, 5, 0)
  key("D", true); wait(0.7)
  local before = legsNow()
  api().forceRespawn("busted")
  coroutine.yield(); coroutine.yield()
  local t, most, n = os.clock(), 0, 0
  while api().respawnPending() and os.clock() - t < 4 do
    most, n = math.max(most, legsNow()), n + 1
    if n == 30 then T.log("SHOT ff_legsbust") end
    coroutine.yield()
  end
  T.log("KEYS release")
  ok(before > 15 and n > 5 and most < 1, "arrested: legs %.0f degrees before; in the wait (%d frames) %.0f at most", before, n, most)
  wait(1.5)
end

local function jack(label)
  H.modCfg.jackAnim = false  -- (the old pause; jackmoves has the moves)
  T.log("KEYS release"); wait(0.3)
  if not getOut() then return end
  H.modCfg.enterCamShot = false -- (as with a star)
  -- a car on the road, near, held still
  local best, t = nil, os.clock()
  while not best and os.clock() - t < 25 do
    local here = Player.Car:GetICS():GetPosition()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local o = AIMAP:Vehicle(i)
      if o and api().reactions.live(o) then
        local d = o:GetMatrix():GetRow(3):Dist(here)
        if d > 12 and d < 160 and (not best or d < best.d) then best = { o = o, d = d, i = i } end
      end
    end
    coroutine.yield()
  end
  if not ok(best, "a traffic car") then return end
  local o = best.o
  still = o; wait(2.5)
  local m = o:GetMatrix()
  local c, r = m:GetRow(3), m:GetRow(0)
  local p = c - r * 7.5
  local g = PHYS:Collide(p + v(0, 2, 0), p - v(0, 6, 0))
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(r.x, r.z))
  local f = api().footCam()
  if f.on() then f.state().used = true end
  api().raiseWanted("feelfix"); wait(0.2)
  drawGun()
  key("SPACE", true); key("W", true)
  t = os.clock()
  while os.clock() - t < 3 and flat(bodyAt(), o:GetMatrix():GetRow(3)) > 2.95 do coroutine.yield() end
  c = o:GetMatrix():GetRow(3)
  local n0 = api().jackStats().started
  tap("E")
  t = os.clock()
  while not api().jackInProgress() and os.clock() - t < 1 do coroutine.yield() end
  if not api().jackInProgress() then
    local e, c0 = api().inputStats(), api().lastEnterChoice()
    T.log("  no carjack: presses %d, handled %d, on foot %s, choice %s, wanted %d, in the air %s, down %s, jacks %d (was %d)", e.presses, e.handled, tostring(api().isOnFoot()),
      c0 and c0.target and tostring(c0.target.kind) or "none", api().getWanted(), tostring(api().isInAir()), tostring(api().isDown()), api().jackStats().started, n0)
    for k, n in pairs(e.ignored) do T.log("  ignored: %s %d", k, n) end
    T.log("SHOT ff_%s_none", label); wait(0.4)
  end
  if ok(api().jackInProgress(), "%s: the carjack has begun (%.1f m from its middle, it does %.1f m/s)", label, flat(bodyAt(), c), o.Speed) then
    local at, far, n, last = api().getPosition(), 0, 0, nil
    while api().jackInProgress() and os.clock() - t < 2 do
      far, last = math.max(far, flat(bodyAt(), at)), bodyAt()
      n = n + 1
      if n == 24 then T.log("SHOT ff_%s", label) end
      coroutine.yield()
    end
    ok(far < (label == "jackold" and 2.1 or 0.3), "%s: %d frames of reaching for the door, the body went %.2f m off, now %.2f m from the car's middle", label, n, far, flat(last, c))
  end
  T.log("KEYS release")
  still = nil
  api().clearWanted()
  H.modCfg.enterCamShot = true
  wait(1.5)
end
function MODE.jack() jack("jack") end
function MODE.jackold() H.modCfg.footMouse = false; wait(0.3); jack("jackold"); H.modCfg.footMouse = true end

function MODE.device()
  local dev = ioKeyboard.Device
  T.log("RESULT ok control device %s (0 the mouse, 1 the keyboard)", tostring(dev))
  if not getOut() then return end
  beside(-6, 2.5, 0)
  local s0, p0 = gun().shots, api().getPosition()
  -- (the first press of a game is lost to the game itself: docs/lua-api-notes.md, GetHeldButton)
  if dev == 0 then T.log("MOUSE click LEFT"); wait(0.5); s0, p0 = gun().shots, api().getPosition() end
  T.log("MOUSE down LEFT"); wait(1.0)
  T.log("  the button held: throttle %.2f", Input:GetThrottle())
  T.log("SHOT ff_device%d", dev); wait(1.2); T.log("MOUSE up LEFT"); wait(0.4)
  local shots, far = gun().shots - s0, flat(api().getPosition(), p0)
  T.log("  held 2.2 s: %d shots, gun out %s, %.1f m gone, wanted %d, mouse held %s", shots, tostring(gun().out), far, api().getWanted(), tostring(ioMouse.Held))
  if dev == 0 then ok(shots == 0 and not gun().out and far > 1.5, "steered by mouse: the left button walks (%.1f m) and doesn't shoot (%d)", far, shots)
  else ok(shots > 3 and far < 0.5, "keyboard: the left button shoots (%d), no step (%.1f m)", shots, far) end
  local a, h = api().getHeading() * DEG, api().footCam()
  T.log("MOUSE move 300 0 300"); wait(0.6)
  local st = Input:GetSteering()
  T.log("  the mouse 300 to the right: heading %.0f -> %.0f, foot camera on %s, steering %.2f", a, api().getHeading() * DEG, tostring(h.on()), st)
  T.log("SHOT ff_device%d_turned", dev); wait(0.4)
  local p1 = api().getPosition()
  key("UP", true); wait(1); key("UP", false)
  T.log("  UP: %.1f m", flat(api().getPosition(), p1))
end

function MODE.bound()
  local hb, up = ioKeyboard.GetBoundKey(10), ioKeyboard.GetBoundKey(21)
  T.log("RESULT ok handbrake on key %s, shift up on %s, wasd %s", tostring(hb), tostring(up), tostring(H.modCfg.wasd))
  wait(1)
  local function read(k)
    key(k, true); wait(0.5)
    local h, s, th = Input:GetHandBrake(), Input:GetSteering(), Input:GetThrottle()
    if k == "1" then T.log("SHOT ff_bound_1") end
    key(k, false); wait(0.4)
    T.log("  %s held: handbrake %.1f, steering %.2f, throttle %.2f", k, h, s, th)
    return h, s
  end
  local ha, sa = read("A")
  local h1, s1 = read("1")
  local hs = read("SPACE")
  local hd, sd = read("D")
  if H.modCfg.wasd then
    ok(ha < 0.5 and math.abs(sa) > 0.5, "A steers (%.2f), no handbrake (%.1f)", sa, ha)
    if hb == 30 then ok(h1 > 0.5, "1 does what A did: the handbrake (%.1f)", h1)
    else ok(h1 < 0.5 and hs > 0.5, "stock keys: 1 is no handbrake (%.1f), Space is (%.1f)", h1, hs) end
    ok(hd < 0.5 and math.abs(sd) > 0.5 and sd * sa < 0, "D steers the other way (%.2f)", sd)
  else
    ok((ha > 0.5) == (hb == 30) and h1 < 0.5 and math.abs(sa) < 0.1, "wasd off: A handbrake %.1f, 1 handbrake %.1f", ha, h1)
  end
end

-------------------------------------------------------------------------------
-- raw_window
-------------------------------------------------------------------------------
local W = {}
local function flag(text)
  if text then local f = io.open(FLAG, "w"); f:write(text, " ", os.time(), "\n"); f:close(); return end
  local f = io.open(FLAG, "r")
  if not f then return nil end
  local phase, t = (f:read("*l") or ""):match("^(%S+) (%d+)")
  f:close()
  if not t or os.time() - tonumber(t) > 300 then os.remove(FLAG); return nil end
  return phase
end
local function counted(label)
  -- car, then on foot
  wait(1)
  local x = ioMouse.TotalX
  local function yaw() local z = Player.CamView.CurrentCamera:GetMatrix():GetRow(2); return math.atan(-z.x, -z.z) * DEG end
  local a = yaw()
  T.log("MOUSE move 400 0 300"); wait(0.8)
  local n, turned = ioMouse.TotalX - x, (yaw() - a + 180) % 360 - 180
  T.log("SHOT rw_%s", label); wait(0.4)
  ok(math.abs(n - 400) < 12 and math.abs(turned) > 30, "%s: 400 steps sent, %d counted, the camera turned %.0f degrees; held %s", label, n, turned, tostring(ioMouse.Held))
end



function D.register(scenarios, t, helpers)
  T, H = t, helpers
  local list = os.getenv("MODTOWN_TEST_TO") or ""
  scenarios.feelfix = {
    { at = 30, run = function()
        noise()
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          wait(1.5)
          for mode in (list ~= "" and list or "legs+legsbust+jack"):gmatch("[^+]+") do
            T.log("---- %s", mode)
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode); return end
            MODE[mode]()
          end
          T.log("RESULT %s feelfix: %d failed", fails == 0 and "ok" or "FAIL", fails)
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        if still then pcall(function() still:SetSpeedCap(0) end) end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.log("KEYS release"); T.quit() end
      end },
    { at = 1e9, done = true },
  }
  scenarios.feelfix.noTraffic = not list:find("jack")
  -- (the player's own settings are read by the menu)
  scenarios.feelfix.menuStays = function() return list:find("device") ~= nil or list:find("bound") ~= nil end

  local phase
  scenarios.raw_window = {
    { at = 30, run = function()
        phase = flag()
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          if phase == "menu" then
            os.remove(FLAG)
            counted("second")
            T.quit()
          else
            counted("first")
            flag("ended")
            T.log("ending the game (Game:BeDone)")
            Game:BeDone()
          end
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil end
      end },
    { at = 1e9, done = true },
  }
  scenarios.raw_window.noTraffic = true
  -- in the menu between the two: true while it is to stay up
  local menuCo
  scenarios.raw_window.menuStays = function() return menuCo ~= false and flag() == "ended" end
  scenarios.raw_window.menuHold = function()
    if menuCo == nil then
      if flag() ~= "ended" then menuCo = false; return false end
      menuCo = coroutine.create(function()
        wait(3)
        T.log("SHOT rw_menu"); wait(1)
        if list ~= "plain" then
          for step in (os.getenv("MODTOWN_TEST_KEYS") or ""):gmatch("[^+]+") do
            local x, y = step:match("^M(-?%d+)_(-?%d+)$")
            if x then T.log("MOUSE move %s %s 400", x, y); wait(0.8)
            elseif step == "CLICK" then T.log("MOUSE click LEFT"); wait(1.2)
            elseif tonumber(step) then wait(tonumber(step)) elseif step:match("^%l") then T.log("SHOT rw_%s", step); wait(0.6)
            else tap(step); wait(0.7) end
          end
        end
        flag("menu")
      end)
    end
    if not menuCo then return false end
    local good, err = coroutine.resume(menuCo)
    if not good then T.log("RESULT FAIL menu: %s", tostring(err)); menuCo = false; return false end
    if coroutine.status(menuCo) == "dead" then menuCo = false; return false end
    return true
  end
end

return D
