-- Modtown Madness 2 autotest: the mouse camera in cars and W A S D (feel
-- branch). From main.lua.
--
--   mousecam [to=<mode>+<mode>...] [car=<name>] [cfg=mouseCam:false]
--     Real mouse movement, clicks and keys throughout (tools/GameKeys.ps1).
--     The angle is always read off the camera that is drawn: where it is
--     round the car, 0 behind it, 180 in front, + on the car's right.
--       keys      what the game's controls are bound to (no FAIL)
--       sum       mouse steps sent = steps counted, also far past the
--                 screen's edge; clicks counted
--       orbit     parked: a quarter turn each way, up and down to the limits
--       hold      parked for 8 s with the camera at the side: it stays
--       low high  driving at about 8 and 30 m/s: the camera to the side, let
--                 go; when it starts back and when it is behind the car
--       reverse   DOWN held: looks backwards; then UP: forwards again
--       off       mouseCam = false: the mouse does nothing
--       wasd      W S A D against the arrows; their stock functions don't
--                 happen, and do on the keys in wasdMoved
--       wasdoff   wasd = false: they do what they do in the stock game
--       gears     manual: 1 shifts up (it was A), Z down; pictures only
--       gun       F, then the mouse far to the side: straight ahead stays in view
--       shots     E out and in with the camera turned: no jump but the cuts
--       cams      C through the game's cameras: outside ones turn, others don't
--       walls     round the car next to a wall: the camera never behind it
--       pause     the game paused (Esc): the mouse is let go and counts nothing
--       guard     a click outside the picture is refused by the runner (run-info.txt)
--       away      another window in front for 1.5 s: the pointer is free
--       map       the full-screen map: the mouse is let go
--       hill      pictures all round the car on a steep street, down and up
--       busted wasted   from a turned camera: the mouse is let go
--       foot      on foot: W A D against UP LEFT RIGHT
--       fps       frame times: off, on, on and turned
--     Default: all but keys, hill, pause, away, busted, wasted, foot and fps. RESULT FAIL lines say what is wrong.

local D = {}
local T, H, co
local fails = 0
local DEG = 180 / math.pi

local function v(x, y, z) return Vector3(x, y, z) end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function key(k, down) T.log("KEYS %s %s", down and "down" or "up", k) end
local function tap(k) T.log("KEYS tap %s", k) end
local function shot(n) T.log("SHOT mc_%s", n); wait(0.35) end
local function mc() return H.onfootApi().mouseCam() end
local function wrap(a) return (a + 180) % 360 - 180 end

local function noise()
  local c = H.modCfg
  c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery = 1e9, 1e9
end

local function cam() return Player.CamView.CurrentCamera:GetMatrix() end
-- the drawn camera round the car: angle, elevation (degrees), distance; and
-- the angle it looks at (0: the way the car points)
local function seen()
  local m, c = Player.Car:GetICS():GetMatrix(), cam()
  local d = c:GetRow(3) - m:GetRow(3)
  local r, b, z = m:GetRow(0), m:GetRow(2), c:GetRow(2)
  local x, y = d.x * r.x + d.z * r.z, d.x * b.x + d.z * b.z
  local flat = math.sqrt(d.x * d.x + d.z * d.z)
  local lx, ly = z.x * r.x + z.z * r.z, z.x * b.x + z.z * b.z
  return math.atan(x, y) * DEG, math.atan(d.y - 1.6, flat) * DEG, math.sqrt(flat * flat + (d.y - 1.6) ^ 2), math.atan(lx, ly) * DEG
end
local function speed() return T.carSpeed() end
local function forwards()
  local ics = Player.Car:GetICS()
  local vel, b = ics.Velocity, ics:GetMatrix():GetRow(2)
  return -(vel.x * b.x + vel.z * b.z)
end
local function heading() local b = Player.Car:GetICS():GetMatrix():GetRow(2); return math.atan(b.x, b.z) * DEG end

-- moves the mouse and waits until it has arrived
local function mouse(dx, dy, ms)
  T.log("MOUSE move %.0f %.0f %d", dx, dy, ms or 300)
  wait((ms or 300) / 1000 + 0.35)
end
local perDeg = function() return 1 / (H.modCfg.mouseCamSpeed or 0.12) end

local start
local function put(speedTo, at)
  local ics = Player.Car:GetICS()
  at = at or start
  ics:SetMatrix(at)
  local b = at:GetRow(2)
  ics.Velocity, ics.AngVelocity = v(-b.x * (speedTo or 0), 0, -b.z * (speedTo or 0)), v(0, 0, 0)
end
local function still() key("SPACE", true); local t = os.clock(); while speed() > 0.3 and os.clock() - t < 6 do coroutine.yield() end; key("SPACE", false); wait(0.3) end
local function fresh()
  T.log("KEYS release")
  put(0); mc().reset(); wait(1.5)
end

-- drives with the real UP key at about `at` m/s while fn() is true
local function driving(at, fn)
  local down = false
  while fn() do
    local want = speed() < at
    if want ~= down then down = want; key("UP", want) end
    coroutine.yield()
  end
  if down then key("UP", false) end
end

-- (sf: the Golden Gate Bridge, the only straight long enough)
local function bridge()
  local path = AIMAP:Path(({ AIMAP:MapComponentType(569) })[2])
  local n = path.NumVerts
  local a, b = path:GetSidewalkVertex(0, 0, 0), path:GetSidewalkVertex(n - 1, 0, 0)
  local o = path:GetSidewalkVertex(0, 0, 1)  -- the other pavement
  local f, w = b - a, o - a
  local len, wide = math.sqrt(f.x * f.x + f.z * f.z), math.sqrt(w.x * w.x + w.z * w.z)
  f, w = v(f.x / len, 0, f.z / len), v(w.x / wide, 0, w.z / wide)
  local p = a + f * 10 + w * (wide * 0.5)
  local g = PHYS:Collide(v(p.x, a.y + 3, p.z), v(p.x, a.y - 5, p.z))
  T.log("bridge: %.0f m long, %.0f m wide, from %s, ground %s", len, wide, T.vecStr(p), g and string.format("%.1f", g.Point.y) or "none")
  -- (forwards is -row 2)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, p.x, (g and g.Point.y or a.y) + 0.7, p.z)
end

local MODE = {}

function MODE.keys()
  local n = { [0] = "map toggle", "full screen map", "map zoom", "rotating map", "hud toggle", "steering", "steer left", "steer right", "throttle", "brakes",
    "handbrake", "change camera", "thrill cam", "horn", "look left", "look right", "look back", "look forward", "wide angle", "dashboard", "transmission",
    "shift up", "shift down", "reverse", "next checkpoint", "prev checkpoint", "cd player", "cd start/stop", "cd prev", "cd next", "mirror", "camera pan", "opponent position", "chat" }
  T.log("control device %d", ioKeyboard.Device)
  for i = 0, 33 do T.log("bound: %-18s %d", n[i], ioKeyboard.GetBoundKey(i)) end
end

function MODE.sum()
  put(0); wait(1)
  if not ok(ioMouse.Held == true, "the mouse is held while driving") then return end
  for _, m in ipairs({ { 1000, 0, 500 }, { -1000, 0, 100 }, { 0, 700, 400 }, { 0, -700, 400 }, { 7000, 0, 1500 }, { -7000, 0, 1500 }, { 333, -217, 900 } }) do
    local x, y = ioMouse.TotalX, ioMouse.TotalY
    mouse(m[1], m[2], m[3])
    ok(ioMouse.TotalX - x == m[1] and ioMouse.TotalY - y == m[2], "sent %d %d in %d ms, counted %d %d", m[1], m[2], m[3], ioMouse.TotalX - x, ioMouse.TotalY - y)
  end
  for i, b in ipairs({ "LEFT", "RIGHT" }) do
    local n = ioMouse.GetButtonPressCount(i - 1)
    for _ = 1, 3 do T.log("MOUSE click %s", b); wait(0.3) end
    ok(ioMouse.GetButtonPressCount(i - 1) - n == 3, "%s: 3 clicks, counted %d", b, ioMouse.GetButtonPressCount(i - 1) - n)
    T.log("MOUSE down %s", b); wait(0.3)
    local held = ioMouse.GetHeldButton(i - 1)
    T.log("MOUSE up %s", b); wait(0.3)
    ok(held == true and ioMouse.GetHeldButton(i - 1) == false, "%s: held %s, let go %s", b, tostring(held), tostring(not ioMouse.GetHeldButton(i - 1)))
  end
end

function MODE.orbit()
  fresh()
  local a0, e0, d0 = seen()
  shot("orbit_0")
  -- the view turns right: the camera goes to the car's left (-)
  for _, q in ipairs({ { 90, "right90" }, { -180, "left90" }, { 270, "round180" } }) do
    local a = seen()
    mouse(q[1] * perDeg(), 0, 500)
    local b, _, d = seen()
    ok(math.abs(wrap(a - b - q[1])) < 6, "mouse %+d degrees: camera %.0f -> %.0f (distance %.1f, was %.1f)", q[1], a, b, d, d0)
    shot("orbit_" .. q[2])
  end
  fresh()
  mouse(0, 1500, 500)
  local _, e = seen()
  ok(math.abs(e - H.modCfg.mouseCamHigh) < 3, "mouse towards you: elevation %.0f -> %.0f (limit %d)", e0, e, H.modCfg.mouseCamHigh)
  shot("orbit_high")
  mouse(0, -1500, 500)
  _, e = seen()
  ok(e < e0 - 2 and e > H.modCfg.mouseCamLow - 3, "mouse away: elevation %.0f (limit %d)", e, H.modCfg.mouseCamLow)
  shot("orbit_low")
end

function MODE.hold()
  fresh()
  mouse(90 * perDeg(), 0, 400)
  local a, t, most = seen(), os.clock(), 0
  while os.clock() - t < 8 do most = math.max(most, math.abs(wrap(seen() - a))); coroutine.yield() end
  ok(math.abs(a) > 60 and most < 3, "parked 8 s with the camera at %.0f: moved %.1f degrees at most", a, most)
  shot("hold")
end

-- from the last mouse step to: the first move back, and behind the car
local function returns(name, at, lo, hi, road)
  fresh()
  if road then put(0, road); wait(1.5) end
  put(at, road)
  local t = os.clock()
  driving(at, function() return os.clock() - t < 1.0 end)
  T.log("MOUSE move %.0f 0 200", 90 * perDeg())
  t = os.clock()
  local s0, last, lastA, turned, back, done = mc().state().inputs, nil, seen(), 0, nil, nil
  local jump, peak, sum, n = 0, 0, 0, 0
  driving(at, function()
    local now, s, a = os.clock(), mc().state(), seen()
    if s.inputs ~= s0 then s0, last = s.inputs, now; peak = a
    elseif last then
      sum, n = sum + speed(), n + 1
      if not back and math.abs(wrap(a - peak)) > 5 and math.abs(a) < math.abs(peak) then back = now - last end
      if not done and math.abs(a) < 10 then done = now - last end
      jump = math.max(jump, math.abs(wrap(a - lastA)))
      if now - last > 1 and not D[name] then D[name] = true; T.log("SHOT mc_%s_side", name) end
    end
    lastA = a
    return now - t < 9 and not (done and now - last > done + 0.5)
  end)
  T.log("KEYS release")
  shot(name .. "_back")
  ok(back and done and back > lo and back < hi, "%s: %.1f m/s on average, camera at %.0f; starts back after %.2f s, behind the car after %.2f s, biggest step in a frame %.1f degrees",
    name, sum / math.max(1, n), peak, back or -1, done or -1, jump)
end
function MODE.low() returns("low", 8, 1.5, 2.6) end
function MODE.high() returns("high", 30, 0.8, 1.5, start and bridge()) end

function MODE.reverse()
  fresh()
  T.log("reverse: camera %.0f", (seen()))
  key("DOWN", true)
  local t, at, jump, last, moving = os.clock(), nil, 0, seen(), nil
  local nextLog = 0
  while os.clock() - t < 6 do
    local a, _, _, l = seen()
    if forwards() < -1.5 and not moving then moving = os.clock() end
    if moving and not at and math.abs(a) > 170 then at = os.clock() - moving end
    jump = math.max(jump, math.abs(wrap(a - last))); last = a
    if os.clock() - t > nextLog then nextLog = nextLog + 0.5; T.log("  %.1f s: %.1f m/s forwards, camera at %.0f, looks %.0f, mode %s", os.clock() - t, forwards(), a, l, tostring(Player.NearCam.ReverseMode)) end
    coroutine.yield()
  end
  shot("reverse")
  ok(at ~= nil, "backwards: in front of the car %.2f s after it got going, biggest step in a frame %.1f degrees", at or -1, jump)
  key("DOWN", false); key("UP", true)
  t, at, moving = os.clock(), nil, nil
  while os.clock() - t < 6 do
    if forwards() > 1.5 and not moving then moving = os.clock() end
    if moving and not at and math.abs(seen()) < 10 then at = os.clock() - moving end
    coroutine.yield()
  end
  key("UP", false)
  shot("reverse_after")
  ok(at ~= nil, "forwards again: behind the car after %.2f s", at or -1)
end

function MODE.off()
  local was = H.modCfg.mouseCam
  H.modCfg.mouseCam = false
  -- (the car rolls a little: the same with and without the mouse)
  local flat = bridge()
  fresh(); put(0, flat); wait(2)
  mouse(0, 0, 400)
  local a, e = seen()
  put(0, flat); wait(2)
  mouse(750, 400, 400)
  local b, f = seen()
  ok(math.abs(wrap(a - b)) < 2 and math.abs(e - f) < 2 and ioMouse.Held == true, "mouseCam off: camera %.1f/%.1f without the mouse, %.1f/%.1f with it; still held: %s", a, e, b, f, tostring(ioMouse.Held))
  -- the game's own look backwards in reverse is back
  ok(Player.NearCam.ReverseMode == 1, "the game's ReverseMode: %s", tostring(Player.NearCam.ReverseMode))
  shot("off")
  H.modCfg.mouseCam = was
end

local function run(k, s)
  put(0, D.flat); wait(1.5)
  local p, h = T.carPos(), heading()
  for _, x in ipairs(k) do key(x, true) end
  wait(s)
  local f, turned = forwards(), wrap(heading() - h)
  T.log("KEYS release"); wait(0.2)
  return f, turned
end
local function near() return Player.CamView:IsCurrentCamera(Player.NearCam) end
local function dash() local o, y = pcall(function() return Player.CamView:IsCurrentCamera(Player.DashCam) end); return o and y end
local function fov() return Player.CamView.CurrentCamera.FOV end

function MODE.wasd()
  fresh()
  local f0 = fov()
  D.flat = bridge()
  -- (in the order A B B A: a run leaves the engine and the gears as they are for the next)
  for _, q in ipairs({ { "W", "UP", 1 }, { "S", "DOWN", -1 } }) do
    run({ q[2] }, 2)
    local a1, b1, b2, a2 = run({ q[1] }, 2), run({ q[2] }, 2), run({ q[2] }, 2), run({ q[1] }, 2)
    local a, b = (a1 + a2) / 2, (b1 + b2) / 2
    ok(a * q[3] > 2 and math.abs(a - b) < math.abs(b) * 0.1, "%s: %.1f and %.1f m/s after 2 s (%s: %.1f and %.1f)", q[1], a1, a2, q[2], b1, b2)
  end
  local _, a = run({ "W", "A" }, 2)
  local _, l = run({ "UP", "LEFT" }, 2)
  ok(math.abs(a) > 5 and a * l > 0, "W A: turned %.0f degrees (UP LEFT: %.0f)", a, l)
  local _, r = run({ "W", "D" }, 2)
  local _, r2 = run({ "UP", "RIGHT" }, 2)
  ok(math.abs(r) > 5 and r * r2 > 0 and r * a < 0, "W D: turned %.0f degrees (UP RIGHT: %.0f)", r, r2)
  D.flat = nil
  put(0); wait(1.5)
  ok(near() and math.abs(fov() - f0) < 0.01, "still the near camera, not wide: %s, FOV %.1f (was %.1f)", tostring(near()), fov(), f0)
  shot("wasd")
  tap("6"); wait(1.0); shot("wasd_wide")  -- (black bars: only the picture tells)
  tap("6"); wait(1.0); shot("wasd_narrow")
  tap("7"); wait(1.5)
  local on = dash(); shot("wasd_dash")
  tap("7"); wait(1.5)
  ok(on and near(), "7 (was D): dashboard %s, and back %s", tostring(on), tostring(near()))
end

-- manual gears: A (shift up) moved to 1, Z (down) is where it was. No gear
-- to read from Lua: the number in the dashboard's rev counter tells
function MODE.gears()
  put(0, bridge()); wait(1.5)
  tap("7"); wait(1.5)
  tap("T"); wait(0.6)
  key("W", true); wait(1.5)
  shot("gears_0")
  for i, k in ipairs({ "A", "1", "Z" }) do tap(k); wait(0.5); shot("gears_" .. i .. k) end
  key("W", false)
  tap("T"); wait(0.6)
  tap("7"); wait(1.5)
end

function MODE.wasdoff()
  H.modCfg.wasd = false
  fresh()
  local w = run({ "W" }, 1.5)
  wait(0.5)
  shot("wasdoff_wide")
  ok(math.abs(w) < 1, "wasd off, W: %.1f m/s (wide angle: the picture)", w)
  tap("W"); wait(1)
  H.modCfg.wasd = true; wait(0.2)
end

function MODE.gun()
  fresh()
  tap("F"); wait(0.6)
  mouse(120 * perDeg(), 0, 400)
  wait(0.5)
  local a, _, _, l = seen()
  shot("gun")
  ok(math.abs(a) < H.modCfg.mouseCamGunYaw + 4 and math.abs(a) > 10, "gun out, mouse 120 degrees: camera at %.0f, looks %.0f", a, l)
  -- (gone after gunAway s: the mouse has the whole way again)
  wait(H.modCfg.gunAway + 0.5)
  mouse(60 * perDeg(), 0, 300)
  local b = seen()
  ok(math.abs(wrap(b - a)) > 50, "gun away: camera %.0f -> %.0f", a, b)
end

function MODE.shots()
  fresh()
  mouse(100 * perDeg(), 0, 400)
  shot("shots_before")
  local last, cur, steps = cam():GetRow(3), nil, {}
  local function name()
    for _, n in ipairs({ "NearCam", "FarCam", "XCam", "DashCam", "PovCam", "FreeCam", "PointCam" }) do
      local o, y = pcall(function() return Player.CamView:IsCurrentCamera(Player[n]) end)
      if o and y then return n end
    end
    return "transition"
  end
  local function watch(s, label)
    local t = os.clock()
    while os.clock() - t < s do
      local p, n = cam():GetRow(3), name()
      local step = p:Dist(last)
      if n ~= cur then T.log("  %s %.2f s: %s (step %.2f m), camera at %.0f", label, os.clock() - t, n, step, (seen())); cur = n
      else
        -- (in the first moments the cuts themselves: one more frame each way, with mouseCam off just the same)
        if step > 0.8 and os.clock() - t > 0.2 then steps[#steps + 1] = string.format("%s %.2f s %.2f m", label, os.clock() - t, step) end
      end
      last = p
      coroutine.yield()
    end
  end
  tap("E"); watch(0.8, "out"); T.log("SHOT mc_shots_out"); watch(3.5, "out")
  ok(H.onfootApi().isOnFoot(), "on foot")
  local foot = H.onfootApi().footCam().on()  -- (footcam.lua: it is used there too)
  ok(ioMouse.Held == foot, "on foot the mouse is %s", foot and "held" or "free")
  shot("shots_foot")
  last = cam():GetRow(3)
  tap("E"); watch(0.8, "in"); T.log("SHOT mc_shots_in"); watch(3.5, "in")
  ok(not H.onfootApi().isOnFoot(), "in the car")
  local a = seen()
  ok(math.abs(a) < 10, "behind the car after getting in: %.0f", a)
  ok(#steps == 0, "camera jumps of 0.8 m+ in a frame other than cuts: %s", #steps == 0 and "none" or table.concat(steps, ", "))
  shot("shots_after")
end

function MODE.cams()
  fresh()
  for i = 1, 6 do
    local n = "?"
    for _, k in ipairs({ "NearCam", "FarCam", "DashCam", "PovCam", "IndCam", "ThrillCam" }) do
      local o, y = pcall(function() return Player.CamView:IsCurrentCamera(Player[k]) end)
      if o and y then n = k; break end
    end
    local _, _, _, a = seen()
    mouse(80 * perDeg(), 0, 300)
    local _, _, _, b = seen()
    shot("cams_" .. i)
    local turned = math.abs(wrap(a - b)) > 40
    ok(turned == (n == "NearCam" or n == "FarCam" or n == "IndCam") and ioMouse.Held == true, "%s: view %.0f -> %.0f, mouse held %s", n, a, b, tostring(ioMouse.Held))
    mouse(-80 * perDeg(), 0, 300)
    tap("C"); wait(1.6)
  end
end

function MODE.walls()
  -- a wall within 25 m, the car 2.5 m from it, along it
  local p0, best = start:GetRow(3), nil
  for k = 0, 31 do
    local d = v(math.cos(k * math.pi / 16), 0, math.sin(k * math.pi / 16))
    for _, off in ipairs({ 0, 10, -10, 20, -20 }) do
      local b = start:GetRow(2)
      local o = v(p0.x + b.x * off, p0.y + 1, p0.z + b.z * off)
      local h = PHYS:Collide(o, o + d * 40)
      if h and math.abs(h.Normal.y) < 0.1 and (not best or h.Point:Dist(o) < best.d) then best = { d = h.Point:Dist(o), at = h.Point, n = h.Normal } end
    end
  end
  if not ok(best ~= nil, "a wall near the start") then return end
  local n = best.n
  local p = best.at + n * 2.5
  local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 4, p.z))
  mc().reset()
  Player.Car:GetICS():SetMatrix(Matrix34(n.x, 0, n.z, 0, 1, 0, -n.z, 0, n.x, p.x, (g and g.Point.y or p.y - 1) + 0.7, p.z))
  Player.Car:GetICS().Velocity = v(0, 0, 0)
  wait(2)
  local bad, frames, worst, least = 0, 0, 0, 1e9
  T.log("MOUSE move %.0f 0 3000", 360 * perDeg())
  local t, s1, s2 = os.clock(), false, false
  while os.clock() - t < 3.8 do
    local c = Player.Car:GetICS():GetMatrix():GetRow(3)
    local q = cam():GetRow(3)
    frames = frames + 1
    local top = v(c.x, c.y + 1.6, c.z)
    local h = PHYS:Collide(top, q)  -- something between the car and the camera
    if h then bad = bad + 1; worst = math.max(worst, h.Point:Dist(q)) end
    least = math.min(least, q:Dist(top))
    coroutine.yield()
  end
  ok(bad == 0, "round the car 2.5 m from a wall: %d of %d frames with something in between (%.1f m past it at worst); nearest to the car %.1f m", bad, frames, worst, least)
  for i = 1, 4 do mouse(90 * perDeg(), 0, 300); shot("walls_" .. i) end
end

function MODE.hill()
  -- the steep street below the start, nose down and nose up: the picture
  for _, q in ipairs({ { "down", 0 }, { "up", 180 } }) do
    fresh()
    put(0)
    local t = os.clock()
    driving(10, function() return os.clock() - t < 5 end)
    if q[2] == 180 then
      local m = Player.Car:GetICS():GetMatrix()
      Player.Car:GetICS():SetMatrix(Matrix34(-m.m00, -m.m01, -m.m02, m.m10, m.m11, m.m12, -m.m20, -m.m21, -m.m22, m.m30, m.m31 + 0.3, m.m32))
    end
    key("SPACE", true); wait(2)
    for k = 0, 3 do
      T.log("  %s, turned %d: elevation %.0f, reach %.2f, nose %.0f degrees", q[1], k * 90, (select(2, seen())), camOrbit.Reach, math.asin(-Player.Car:GetICS():GetMatrix().m21) * DEG)
      shot("hill_" .. q[1] .. k * 90)
      mouse(90 * perDeg(), 0, 300)
    end
    key("SPACE", false)
  end
end

-- Nothing of ours runs meanwhile: the runner does these lines one by one
-- (a mouse move takes its time) and notes the pointer's freedom in run-info.txt
function MODE.pause()
  fresh()
  mouse(60 * perDeg(), 0, 200)
  local x, a = ioMouse.TotalX, seen()
  local t = os.clock()
  T.log("MOUSE state")
  T.log("KEYS tap ESC")
  T.log("MOUSE move 5 0 900")
  T.log("MOUSE state")
  T.log("MOUSE move 700 0 500")
  T.log("SHOT mc_pause")  -- (the camera still at the side)
  T.log("KEYS tap ESC")
  T.log("KEYS tap W")  -- (at once: not the wide angle, black bars in mc_pause_after)
  local longest, last = 0, os.clock()
  while os.clock() - t < 5 do coroutine.yield(); longest = math.max(longest, os.clock() - last); last = os.clock() end
  ok(longest > 1, "the game was paused for %.1f s", longest)
  ok(math.abs(ioMouse.TotalX - x) < 10 and math.abs(wrap(seen() - a)) < 2, "paused, mouse 705: counted %d, camera %.0f -> %.0f", ioMouse.TotalX - x, a, (seen()))
  ok(ioMouse.Held == true, "held again afterwards")
  shot("pause_after")
end

-- The runner's own guard (GameKeys.ps1): a press while the pointer is outside
-- the game's picture must be SKIPPED. Read run-info.txt: MIDDLE click sent,
-- then (paused, pointer at the screen's edge) SKIPPED, then sent again.
function MODE.guard()
  local d0 = ioMouse.TotalX
  T.log("MOUSE state"); T.log("MOUSE click MIDDLE"); wait(0.5)
  T.log("KEYS tap ESC")
  T.log("MOUSE move 5 0 900")
  T.log("MOUSE state")
  T.log("MOUSE move -6000 0 500")
  T.log("MOUSE click MIDDLE")
  T.log("SHOT mc_guard")
  T.log("KEYS tap ESC")
  wait(2)
  T.log("MOUSE state"); T.log("MOUSE click MIDDLE"); wait(0.5)
  ok(math.abs(ioMouse.TotalX - d0) < 20, "guard: back in the game, mouse counted %d", ioMouse.TotalX - d0)
end

function MODE.away()
  fresh()
  local x = ioMouse.TotalX
  T.log("MOUSE state"); T.log("MOUSE away 1500"); T.log("MOUSE state")
  local t = os.clock()
  while os.clock() - t < 4 do coroutine.yield() end
  ok(ioMouse.Held == true, "held again once the game is in front; counted %d meanwhile", ioMouse.TotalX - x)
  T.log("MOUSE state"); wait(0.3)
end

-- (the full-screen map stands the game still as well)
function MODE.map()
  fresh()
  mouse(60 * perDeg(), 0, 200)
  local a, x, t = seen(), ioMouse.TotalX, os.clock()
  T.log("KEYS tap Q")
  T.log("MOUSE move 5 0 900")
  T.log("MOUSE state")
  T.log("MOUSE move 700 0 500")
  T.log("SHOT mc_map")
  T.log("KEYS tap Q")
  while os.clock() - t < 5 do coroutine.yield() end
  ok(ioMouse.TotalX - x < 10 and math.abs(wrap(seen() - a)) < 2, "full-screen map, mouse 705: counted %d, camera %.0f -> %.0f", ioMouse.TotalX - x, a, (seen()))
  ok(ioMouse.Held == true, "map closed: held again")
end

local function thrown(kind)
  fresh()
  mouse(100 * perDeg(), 0, 400)
  local last, big, t = cam():GetRow(3), {}, os.clock()
  H.onfootApi().forceRespawn(kind)
  local free = true
  while os.clock() - t < 12 do
    local p = cam():GetRow(3)
    if p:Dist(last) > 0.8 then big[#big + 1] = string.format("%.2f s %.1f m", os.clock() - t, p:Dist(last)) end
    last = p
    if os.clock() - t > 1.5 and not D["shot" .. kind] then D["shot" .. kind] = true; T.log("SHOT mc_%s", kind) end
    if ioMouse.Held and os.clock() - t < 1 and os.clock() - t > 0.2 then free = false end
    coroutine.yield()
  end
  T.log("  %s: camera steps over 0.8 m: %s", kind, table.concat(big, ", "))
  ok(free, "%s: the mouse is let go", kind)
  shot(kind .. "_after")
end
function MODE.busted() thrown("busted") end
function MODE.wasted() thrown("wasted") end

-- on foot W A S D do what the arrows do there
function MODE.foot()
  fresh()
  tap("E"); wait(4.5)
  local api = H.onfootApi()
  if not ok(api.isOnFoot(), "on foot") then return end
  local p0, h0 = api.getPosition(), api.getHeading()
  local function go(k, s)
    api.placePed(p0, h0); wait(0.5)
    for _, x in ipairs(k) do key(x, true) end
    wait(s)
    T.log("KEYS release"); wait(0.3)
    return api.getPosition():Dist(p0), wrap((api.getHeading() - h0) * DEG)
  end
  local w, u = go({ "W" }, 1.5), go({ "UP" }, 1.5)
  ok(w > 1 and math.abs(w - u) < u * 0.25, "W: %.1f m in 1.5 s (UP: %.1f)", w, u)
  for _, q in ipairs({ { "A", "LEFT" }, { "D", "RIGHT" } }) do
    local _, a = go({ q[1] }, 0.6)
    local _, l = go({ q[2] }, 0.6)
    ok(math.abs(a) > 5 and a * l > 0, "%s: turned %.0f degrees (%s: %.0f)", q[1], a, q[2], l)
  end
  shot("foot")
  tap("E"); wait(4)
end

function MODE.fps()
  local c = H.modCfg
  local function measure(label)
    wait(1)
    local t, n, worst, last = os.clock(), 0, 0, os.clock()
    while os.clock() - t < 4 do
      coroutine.yield()
      n = n + 1
      local now = os.clock(); worst = math.max(worst, now - last); last = now
    end
    T.log("RESULT ok fps %s: %.2f ms a frame, %.0f fps, worst %.1f ms", label, (os.clock() - t) / n * 1000, n / (os.clock() - t), worst * 1000)
  end
  for round = 1, 2 do
    fresh()
    c.mouseCam, c.wasd = false, false; measure("off")
    c.mouseCam, c.wasd = true, true; measure("on, mouse still")
    -- turned a little: the game's camera sees the same street
    mouse(4 * perDeg(), 0, 100); measure("on, turned 4 degrees")
    mouse(86 * perDeg(), 0, 200); measure("on, turned 90 degrees")
  end
  -- (the game holds 60 a second: what our part itself takes)
  local n = 5000
  local t = os.clock()
  for _ = 1, n do mc().update(0, true) end
  local lua = (os.clock() - t) / n * 1000
  local top = Player.Car:GetICS():GetMatrix():GetRow(3) + v(0, 1.6, 0)
  local q = cam():GetRow(3)
  t = os.clock()
  for _ = 1, n do PHYS:Collide(top, q) end
  local ray = (os.clock() - t) / n * 1000
  T.log("RESULT ok cost: mousecam.update %.4f ms, one ray %.4f ms (five a frame while turned)", lua, ray)
end

function D.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.mousecam = {
    { at = 30, run = function()
        noise()
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          wait(1.5)
          local m = Player.Car:GetICS():GetMatrix()
          start = Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
          if not ok(mc().available(), "the hook has the mouse camera") then return end
          local list = os.getenv("MODTOWN_TEST_TO")
          if not list or list == "" then list = "sum+orbit+hold+low+high+reverse+off+wasd+wasdoff+gun+shots+cams+map+walls" end
          for mode in list:gmatch("[^+]+") do
            T.log("---- %s", mode)
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode); return end
            MODE[mode]()
          end
          T.log("RESULT %s mousecam: %d failed", fails == 0 and "ok" or "FAIL", fails)
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.log("KEYS release"); T.quit() end
      end },
    { at = 1e9, done = true },
  }
  scenarios.mousecam.noTraffic = true
end

return D
