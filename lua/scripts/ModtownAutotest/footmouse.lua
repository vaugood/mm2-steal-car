-- Modtown Madness 2 autotest: the mouse on foot, running by the camera and
-- aiming (feel branch, footcam.lua). From main.lua.
--
--   footmouse [to=<mode>+<mode>...] [city=london] [cfg=footMouse:false]
--     Real mouse, clicks and keys. Where the camera looks is read off the
--     camera that is drawn, the way the ped faces off its own matrix.
--       orbit    a turn by the mouse is that many degrees, up and down to
--                the limits; 8 s alone: it stays, standing and running
--       dirs     W A S D and the arrows, eight directions: where you go in
--                the picture; every frame: facing the way you go
--       turn     running, the other way: how long, never more than half a turn
--       keys     nobody at the mouse: the camera comes round; then it is
--                touched: it stays
--       aim      gun out: you face the camera's way and go eight ways
--       stand    gun out, turning on the spot: the feet
--       aimkeys  gun out, arrows only: LEFT / RIGHT turn you
--       click    left click and F: draw and shoot; not in the car
--       hits     a car and a person 20 m off, from 90 degrees beside them:
--                s to the first hit and shots needed; the same as in 0.4.0
--       jump dive  which way
--       fp       first person
--       walls cars ground  the camera never behind something
--       inout inout_wanted  the camera's steps getting out and in
--       hill     up and down a steep street
--       pause    the pointer free, nothing turned
--       off      footMouse = false: the mouse does nothing, LEFT turns you
--       fps      frame times, and what it costs
--     Shots fm_*. RESULT FAIL lines say what is wrong.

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
local function shot(n) T.log("SHOT fm_%s", n); wait(0.35) end
local function api() return H.onfootApi() end
local function fc() return api().footCam() end
local function gun() return api().gun().state() end
local function wrap(a) return (a + 180) % 360 - 180 end
local function perDeg() return 1 / (H.modCfg.mouseCamSpeed or 0.12) end
local function cam() return Player.CamView.CurrentCamera:GetMatrix() end
-- the drawn camera: the way it looks (heading, degrees) and how far down
local function view()
  local z = cam():GetRow(2)
  return math.atan(-z.x, -z.z) * DEG, math.asin(math.max(-1, math.min(1, z.y))) * DEG
end
local function face() local b = api().getPed():GetMatrix():GetRow(2); return math.atan(-b.x, -b.z) * DEG end
local function mouse(dx, dy, ms)
  T.log("MOUSE move %.0f %.0f %d", dx, dy, ms or 300)
  wait((ms or 300) / 1000 + 0.35)
end
-- turns the picture right by `deg`
local function look(deg, ms) mouse(deg * perDeg() / (gun().out and H.modCfg.footMouseAim or 1), 0, ms) end

local function noise()
  local c = H.modCfg
  c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
  c.streetLife = false
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery = 1e9, 1e9
end

-- the change-view key: the game's own change of view takes a moment
local function person(first)
  if api().isFirstPerson() == first then return true, 0 end
  tap("C")
  local t = os.clock()
  while api().isFirstPerson() ~= first and os.clock() - t < 4 do coroutine.yield() end
  local took = os.clock() - t
  wait(0.4)
  return api().isFirstPerson() == first, took
end

local home, homeH
-- on foot at the start, facing along the street, everything let go
local function fresh(used)
  T.log("KEYS release"); wait(0.2)
  if not api().isOnFoot() then
    tap("E"); wait(1); local t = os.clock()
    while (not api().isOnFoot() or api().entryCam().busy() or api().entryCam().blending()) and os.clock() - t < 6 do coroutine.yield() end
    wait(0.3)
  end
  if not home then
    local m = Player.Car:GetICS():GetMatrix()
    local b, c, r = m:GetRow(2), m:GetRow(3), m:GetRow(0)
    homeH = math.atan(-b.x, -b.z)
    home = c - b * 14 + r * -1.5
    local g = PHYS:Collide(home + v(0, 3, 0), home - v(0, 6, 0))
    home = v(home.x, g and g.Point.y or api().getPosition().y, home.z)
  end
  local t = os.clock()
  while gun().out and os.clock() - t < 10 do coroutine.yield() end
  if not person(false) then T.log("RESULT FAIL still in first person"); fails = fails + 1 end
  api().placePed(home, homeH)
  if fc().on() then fc().state().used, fc().state().jitter = used ~= false, 0 end
  wait(0.4)
end

local function turnedBy(s0, s1) return wrap(s1 - s0) end

local MODE = {}

function MODE.orbit()
  fresh()
  ok(ioMouse.Held, "on foot the mouse is held")
  shot("orbit_0")
  for _, q in ipairs({ { 90, "right90" }, { -180, "left90" }, { 270, "round180" } }) do
    local a = view(); look(q[1], 500); local b = view()
    ok(math.abs(wrap(a - b - q[1])) < 2, "mouse %+d degrees: the view turned %.1f to the right", q[1], wrap(a - b))
    shot("orbit_" .. q[2])
  end
  local a, t, most = view(), os.clock(), 0
  while os.clock() - t < 8 do most = math.max(most, math.abs(wrap(view() - a))); coroutine.yield() end
  ok(most < 0.5, "8 s without the mouse, standing: the view moved %.2f degrees", most)
  key("W", true); key("D", true); key("SPACE", true)
  t, most = os.clock(), 0
  while os.clock() - t < 5 do most = math.max(most, math.abs(wrap(view() - a))); coroutine.yield() end
  T.log("KEYS release")
  ok(most < 0.5, "5 s running with W D: the view moved %.2f degrees", most)
  fresh()
  mouse(0, 1500, 400); local _, e = view()
  ok(math.abs(e - H.modCfg.footMouseHigh) < 1, "mouse towards you: looks %.0f down (limit %d)", e, H.modCfg.footMouseHigh)
  shot("orbit_high")
  mouse(0, -2500, 400); _, e = view()
  ok(math.abs(e - H.modCfg.footMouseLow) < 1, "mouse away: looks %.0f down (limit %d)", e, H.modCfg.footMouseLow)
  shot("orbit_low")
end

-- holds keys `s` s; the way gone in the picture (+ right), m, the worst angle
-- between facing and going (after `settle` s), the most turned in a frame
local function go(keys, s, settle, label)
  local p0, a0 = api().getPosition(), view()
  local last, lastF, worst, step, mid = p0, face(), 0, 0, nil
  for _, k in ipairs(keys) do key(k, true) end
  local t, moved = os.clock(), nil
  local from
  while os.clock() - t < s do
    coroutine.yield()
    local p, f = api().getPosition(), face()
    local d = math.sqrt((p.x - last.x) ^ 2 + (p.z - last.z) ^ 2)
    if d > 0.02 and not moved then moved = os.clock() end
    if moved and os.clock() - moved > settle and d > 0.02 then
      from = from or last
      worst = math.max(worst, math.abs(wrap(math.atan(p.x - last.x, p.z - last.z) * DEG - f)))
    end
    step = math.max(step, math.abs(wrap(f - lastF)))
    last, lastF = p, f
    if label and not mid and os.clock() - t > s * 0.5 then mid = true; T.log("SHOT fm_%s", label) end
  end
  T.log("KEYS release"); wait(0.35)
  from = from or p0
  return wrap(a0 - math.atan(last.x - from.x, last.z - from.z) * DEG), math.sqrt((last.x - from.x) ^ 2 + (last.z - from.z) ^ 2), worst, step
end

local EIGHT = { { { "W" }, 0 }, { { "W", "D" }, 45 }, { { "D" }, 90 }, { { "S", "D" }, 135 }, { { "S" }, 180 }, { { "S", "A" }, -135 }, { { "A" }, -90 }, { { "W", "A" }, -45 } }
local ARROW = { W = "UP", A = "LEFT", S = "DOWN", D = "RIGHT" }

function MODE.dirs()
  for _, set in ipairs({ "wasd", "arrows" }) do
    for _, run in ipairs({ false, true }) do
      for _, q in ipairs(EIGHT) do
        fresh()
        look(35, 100)  -- (not along the street: the camera's way counts)
        local keys = {}
        for _, k in ipairs(q[1]) do keys[#keys + 1] = set == "wasd" and k or ARROW[k] end
        local name = table.concat(keys, "")
        if run then keys[#keys + 1] = "SPACE" end
        local way, far, off, step = go(keys, run and 1.0 or 1.4, 0.35, set == "wasd" and (run and "run_" or "walk_") .. name)
        ok(math.abs(wrap(way - q[2])) < 5 and far > 0.8 and off < 8, "%s %s: went %.0f degrees (wanted %d), %.1f m; facing off by %.1f at most, turned %.0f a frame at most",
          run and "run" or "walk", name, way, q[2], far, off, step)
      end
    end
  end
end

function MODE.turn()
  for _, q in ipairs({ { "W", "S" }, { "A", "D" }, { "W", "A" } }) do
    fresh()
    key("SPACE", true); key(q[1], true); wait(0.9)
    local f0, last, sum, t, done = face(), face(), 0, nil, nil
    key(q[2], true); key(q[1], false)
    local t0 = os.clock()
    local goal = wrap(f0 + (q[2] == "A" and 90 or 180))
    while os.clock() - t0 < 1.2 do
      coroutine.yield()
      local f = face()
      if not t and math.abs(wrap(f - f0)) > 2 then t = os.clock(); T.log("SHOT fm_turn_%s%s", q[1], q[2]) end
      sum = sum + math.abs(wrap(f - last)); last = f
      if t and not done and math.abs(wrap(f - goal)) < 5 then done = os.clock() - t end
    end
    T.log("KEYS release")
    ok(done and done < 0.6 and sum < 200, "running %s then %s: turned round in %.2f s, %.0f degrees in all", q[1], q[2], done or -1, sum)
  end
end

function MODE.keys()
  fresh(false)
  local a = view()
  key("SPACE", true); key("UP", true); wait(0.6)
  local h0 = face()
  key("LEFT", true); wait(1.2); shot("keys_upleft"); key("LEFT", false); wait(0.4)
  ok(math.abs(wrap(view() - face())) < 4 and wrap(face() - h0) > 50, "UP LEFT for about 1.5 s: turned %.0f degrees left, the camera %.0f from behind you", wrap(face() - h0), wrap(view() - face()))
  T.log("KEYS release"); wait(0.3)
  fresh(false); a = view()
  key("DOWN", true); wait(1.2)
  local during = wrap(view() - a)
  shot("keys_down"); T.log("KEYS release"); wait(2.2)
  ok(math.abs(during) < 3, "DOWN: the camera stayed (%.1f degrees)", during)
  ok(math.abs(wrap(view() - face())) < 4 and math.abs(wrap(view() - a)) > 170, "let go: the camera behind you (%.1f off)", wrap(view() - face()))
  shot("keys_down_after")
  fresh(false); a = view()
  key("LEFT", true); wait(1.0); T.log("KEYS release"); wait(0.1)
  T.log("  LEFT for 1 s: the camera came %.0f degrees round", wrap(view() - a))
  -- one deliberate movement and it stays for good
  fresh(false)
  look(40, 200); a = view()
  key("LEFT", true); wait(1.5); T.log("KEYS release"); wait(2)
  ok(fc().state().used and math.abs(wrap(view() - a)) < 0.5, "the mouse touched: the camera stays (%.2f degrees)", wrap(view() - a))
  -- a jolt of the desk doesn't count
  fresh(false)
  for _ = 1, 5 do mouse(4, 2, 50) end
  ok(not fc().state().used, "a few steps now and then don't count as using it")
end

function MODE.aim()
  for _, run in ipairs({ false, true }) do
    for _, q in ipairs(EIGHT) do
      fresh()
      tap("F"); wait(0.5)
      look(35, 150)
      local keys = {}
      for _, k in ipairs(q[1]) do keys[#keys + 1] = k end
      local name = table.concat(keys, "")
      if run then keys[#keys + 1] = "SPACE" end
      local a, lastP, most, t, off = view(), api().getPosition(), 0, os.clock(), 0
      local p0 = lastP
      for _, k in ipairs(keys) do key(k, true) end
      local mid
      while os.clock() - t < 1.3 do
        coroutine.yield()
        off = math.max(off, math.abs(wrap(face() - view())))
        if not mid and os.clock() - t > 0.8 then mid = true; T.log("SHOT fm_aim_%s_%s", run and "run" or "walk", name) end
      end
      local p = api().getPosition()
      local s = fc().state()
      local legs, back = s.legs * DEG, s.back
      T.log("KEYS release")
      local way, far = wrap(a - math.atan(p.x - p0.x, p.z - p0.z) * DEG), math.sqrt((p.x - p0.x) ^ 2 + (p.z - p0.z) ^ 2)
      -- the legs' own way must be the way you go
      local legsWay = wrap(-legs + (back and 180 or 0))
      ok(math.abs(wrap(way - q[2])) < 6 and far > 0.8 and off < 3 and math.abs(wrap(legsWay - q[2])) < 6,
        "gun out, %s %s: went %.0f (wanted %d), %.1f m; facing %.1f off the camera at most; legs %.0f%s", run and "run" or "walk", name, way, q[2], far, off, legs, back and " backwards" or "")
      wait(0.3)
    end
  end
end

function MODE.stand()
  fresh()
  tap("F"); wait(0.5)
  local n = 0
  for i = 1, 6 do
    look(25, 200)
    local s = fc().state()
    n = math.max(n, math.abs(s.legs * DEG))
    ok(math.abs(wrap(face() - view())) < 2, "turned %d: facing the camera's way (%.1f off), feet %.0f degrees behind", i * 25, wrap(face() - view()), s.legs * DEG)
    shot("stand_" .. i)
  end
  ok(n < H.modCfg.footLegsStand + 5 and n > 15, "the feet stay, %.0f degrees at most", n)
end

function MODE.aimkeys()
  fresh(false)
  tap("F"); wait(0.5)
  local a = view()
  key("LEFT", true); wait(0.5); key("LEFT", false); wait(0.3)
  ok(wrap(view() - a) > 40 and math.abs(wrap(view() - face())) < 3, "gun out, LEFT 0.5 s: turned %.0f degrees left, camera with you", wrap(view() - a))
  local p = api().getPosition()
  a = view(); key("DOWN", true); wait(1); shot("aimkeys_down"); key("DOWN", false); wait(0.2)
  local q = api().getPosition()
  ok(math.abs(wrap(math.atan(q.x - p.x, q.z - p.z) * DEG - a - 180)) < 6 and math.abs(wrap(face() - a)) < 3, "DOWN: backwards %.1f m, still facing ahead", q:Dist(p))
end

function MODE.click()
  fresh()
  local s = gun()
  local n0 = s.shots
  T.log("MOUSE click LEFT"); wait(0.6)
  ok(gun().out and gun().shots == n0, "a left click draws the gun (shots %d)", gun().shots - n0)
  for _ = 1, 3 do T.log("MOUSE click LEFT"); wait(0.6) end
  ok(gun().shots - n0 == 3, "3 left clicks: %d shots", gun().shots - n0)
  shot("click")
  n0 = gun().shots
  T.log("MOUSE down LEFT"); wait(2); T.log("MOUSE up LEFT"); wait(0.5)
  local held = gun().shots - n0
  n0 = gun().shots
  key("F", true); wait(2); key("F", false); wait(0.5)
  local f = gun().shots - n0
  ok(held >= 5 and math.abs(held - f) <= 1, "held 2 s: left button %d shots, F %d", held, f)
  n0 = gun().shots
  -- (back at the car)
  local c = Player.Car:GetICS():GetMatrix()
  api().placePed(c:GetRow(3) + c:GetRow(0) * -1.9, homeH); wait(0.4)
  tap("E"); wait(3.5)
  if ok(not api().isOnFoot(), "in the car") then
    T.log("MOUSE click LEFT"); wait(0.5); T.log("MOUSE click LEFT"); wait(0.6)
    -- (mouseClick: the first draws it, the second shoots)
    local want = H.modCfg.mouseClick and 1 or 0
    ok(gun().shots - n0 == want and gun().out == (want == 1), "two clicks in the car: %d shots (wanted %d), gun out %s", gun().shots - n0, want, tostring(gun().out))
  end
end

-- How long and how many shots it takes to hit one chosen car (person), from
-- 90 degrees beside it: a player who turns at once and shoots while the
-- crosshair is on it. The mouse: one flick, up to 4 degrees off; before: the
-- arrows, let go when it is nearly ahead. Hits on anything else don't count.
local function chosen(kind, here)
  local n = kind == "ped" and AIMAP.NumPedestrians or AIMAP.NumAmbientVehicles
  for i = 0, n - 1 do
    local p
    if kind == "ped" then
      local o = AIMAP:Pedestrian(i)
      p = o and o.State == 0 and o.Position
    else
      local o = AIMAP:Vehicle(i)
      p = o and api().reactions.live(o) and not (gun().hurt[i] and gun().hurt[i].stop) and o:GetMatrix():GetRow(3)
    end
    local d = p and p:Dist(here) or 0
    if d > 10 and d < (kind == "ped" and 25 or 45) and api().copsight.lineClear(here + v(0, 1.3, 0), p + v(0, 0.8, 0)) then return i end
  end
end
local function trial(kind, way)
  H.modCfg.footMouse = way == "mouse"
  wait(0.2)
  fresh()
  local here, i, t = api().getPosition(), nil, os.clock()
  while not i and os.clock() - t < 20 do i = chosen(kind, here); coroutine.yield() end
  if not i then return nil end
  local function to()
    local p = kind == "ped" and AIMAP:Pedestrian(i).Position or AIMAP:Vehicle(i):GetMatrix():GetRow(3)
    return math.atan(p.x - here.x, p.z - here.z) * DEG
  end
  api().placePed(here, (to() + 90) / DEG)
  if fc().on() then fc().state().used = true end
  tap("F"); wait(0.6)
  local function hits() return kind == "ped" and gun().peds or gun().hurt[i] and gun().hurt[i].hits or 0 end
  local n, h0, t1, first = gun().shots, hits(), os.clock(), nil
  if way == "mouse" then
    T.log("MOUSE move %.0f 0 250", (wrap(view() - to()) + math.random(-4, 4)) * perDeg() / H.modCfg.footMouseAim)
  else key("RIGHT", true) end
  local fire, turning = false, true
  while os.clock() - t1 < 6 and not first do
    coroutine.yield()
    if way == "old" and turning and math.abs(wrap(api().getHeading() * DEG - to())) < 12 then turning = false; key("RIGHT", false) end
    local g = gun().target
    local want = g ~= nil and g.kind == kind and g.i == i
    if want ~= fire then fire = want; if way == "mouse" then T.log("MOUSE %s LEFT", want and "down" or "up") else key("F", want) end end
    if hits() > h0 then first = os.clock() - t1 end
  end
  T.log("KEYS release")
  return first or false, gun().shots - n
end
function MODE.hits()
  H.modCfg.gunStopHits = 99
  for _, kind in ipairs({ "traffic", "ped" }) do
    H.modCfg.gunPeds = kind == "ped"
    local out = { mouse = { n = 0, all = 0, t = 0, s = 0 }, old = { n = 0, all = 0, t = 0, s = 0 } }
    for k = 1, 16 do
      local way = k % 2 == 1 and "mouse" or "old"
      local first, shots = trial(kind, way)
      if first ~= nil then
        local o = out[way]
        o.all = o.all + 1
        if first then o.n, o.t, o.s = o.n + 1, o.t + first, o.s + shots end
      end
    end
    for k, o in pairs(out) do T.log("RESULT ok hits, %s, %s: %d of %d, %.2f s and %.1f shots to the first", kind, k, o.n, o.all, o.t / math.max(1, o.n), o.s / math.max(1, o.n)) end
  end
  H.modCfg.footMouse, H.modCfg.gunPeds = true, true
end

function MODE.jump()
  for _, q in ipairs({ { "D", 90 }, { "S", 180 }, { "W", 0 } }) do
    for _, armed in ipairs({ false, true }) do
      fresh()
      if armed then tap("F"); wait(0.5) end
      local a = view()
      key("SPACE", true); key(q[1], true); wait(0.6)
      local p = api().getPosition()
      tap("LSHIFT"); wait(0.35)
      local up = api().isInAir()
      T.log("SHOT fm_jump_%s%s", q[1], armed and "_gun" or "")
      wait(0.3)
      local r = api().getPosition()
      T.log("KEYS release"); wait(0.8)
      ok(up and math.abs(wrap(a - math.atan(r.x - p.x, r.z - p.z) * DEG - q[2])) < 6, "%s and jump%s: in the air %s, the way %.0f, %.1f m", q[1], armed and ", gun out" or "", tostring(up), wrap(a - math.atan(r.x - p.x, r.z - p.z) * DEG), r:Dist(p))
    end
  end
end

function MODE.dive()
  for _, q in ipairs({ { nil, -90 }, { "D", 90 }, { "A", -90 } }) do
    fresh()
    look(20, 100)
    local a = view()
    if q[1] then key(q[1], true); wait(0.4) end
    local p = api().getPosition()
    tap("LCTRL"); wait(0.8)
    local down = api().isDown()
    shot("dive_" .. (q[1] or "none"))
    if q[1] then key(q[1], false) end
    wait(0.4)
    local r = api().getPosition()
    ok(down and math.abs(wrap(a - math.atan(r.x - p.x, r.z - p.z) * DEG - q[2])) < 8, "dive with %s: the way %.0f, %.1f m; the view moved %.1f", q[1] or "nothing", wrap(a - math.atan(r.x - p.x, r.z - p.z) * DEG), r:Dist(p), wrap(view() - a))
    local t, f, most = os.clock(), nil, 0
    while api().isDown() and os.clock() - t < 4 do coroutine.yield() end
    f = face()
    t = os.clock()
    while os.clock() - t < 0.6 do most = math.max(most, math.abs(wrap(face() - f))); coroutine.yield() end
    ok(most < 2, "up again: the body doesn't swing round (%.1f degrees)", most)
  end
end

function MODE.fp()
  fresh()
  local yes, took = person(true)
  if not ok(yes, "first person, %.2f s after the key", took) then return end
  shot("fp")
  local a = view(); look(60, 300)
  ok(math.abs(wrap(a - view()) - 60) < 2 and math.abs(wrap(face() - view())) < 3, "mouse 60: the view %.0f, you face it", wrap(a - view()))
  mouse(0, -200, 200); local _, e = view()
  ok(e < 0, "mouse away: looks up (%.0f down)", e); shot("fp_up"); mouse(0, 200, 200)
  for _, q in ipairs({ { "A", -90 }, { "S", 180 } }) do
    local way, far = go({ q[1] }, 1, 0.2)
    ok(math.abs(wrap(way - q[2])) < 6 and far > 0.5, "%s: %.0f, %.1f m", q[1], way, far)
  end
  tap("F"); wait(0.6); T.log("MOUSE click LEFT"); T.log("SHOT fm_fp_gun"); wait(0.6)
  yes, took = person(false)
  ok(yes, "and back, after %.2f s", took)
end

-- turns the camera all the way round while `s` s; frames with something
-- between the ped's head and the drawn camera
local function round(label, s, extra)
  local bad, frames, least, worst = 0, 0, 1e9, 0
  ok(not api().isFirstPerson(), "%s: in third person", label)
  T.log("MOUSE move %.0f 0 %d", 360 * perDeg(), s * 1000)
  local t, n = os.clock(), 0
  while os.clock() - t < s + 0.6 do
    coroutine.yield()
    local p, q = api().getPosition(), cam():GetRow(3)
    local head = v(p.x, p.y + 1.55, p.z)
    frames = frames + 1
    local h = PHYS:Collide(head, q)
    local g = PHYS:Collide(q + v(0, 0.02, 0), q - v(0, 0.12, 0))
    if h or g or extra and extra(q) then bad = bad + 1; if h then worst = math.max(worst, h.Point:Dist(q)) end end
    least = math.min(least, q:Dist(head))
  end
  ok(bad == 0, "%s: %d of %d frames behind or in something (%.2f m past it at worst); nearest %.2f m", label, bad, frames, worst, least)
  for i = 1, 4 do look(90, 200); shot(label .. "_" .. i) end
end

function MODE.walls()
  fresh()
  local best
  for k = 0, 31 do
    local d = v(math.cos(k * math.pi / 16), 0, math.sin(k * math.pi / 16))
    local o = home + v(0, 1, 0)
    local h = PHYS:Collide(o, o + d * 40)
    if h and math.abs(h.Normal.y) < 0.1 and (not best or h.Point:Dist(o) < best.d) then best = { d = h.Point:Dist(o), at = h.Point, n = h.Normal } end
  end
  if not ok(best, "a wall near") then return end
  local p = best.at + best.n * 0.6
  local g = PHYS:Collide(p + v(0, 1.5, 0), p - v(0, 4, 0))
  api().placePed(v(p.x, g and g.Point.y or p.y - 1, p.z), math.atan(best.n.x, best.n.z))
  fc().state().used = true
  wait(0.6)
  round("walls", 3)
end

function MODE.cars()
  fresh()
  local m = Player.Car:GetICS():GetMatrix()
  local size = Player.Car.CarSim.Size
  api().placePed(m:GetRow(3) + m:GetRow(0) * (size.x / 2 + 0.6), homeH)
  fc().state().used = true
  wait(0.6)
  local function inside(q)
    local c = Player.Car:GetICS():GetMatrix()
    local d = q - c:GetRow(3)
    local function dot(r) return d.x * r.x + d.y * r.y + d.z * r.z end
    return math.abs(dot(c:GetRow(0))) < size.x / 2 and math.abs(dot(c:GetRow(2))) < size.z / 2 and dot(c:GetRow(1)) < size.y * 0.6
  end
  round("cars", 3, inside)
  -- (lower: at the height of its body)
  local _, e = view()
  mouse(0, (-6 - e) * perDeg(), 200)
  round("carslow", 3, inside)
end

function MODE.ground()
  fresh()
  mouse(0, -700, 300)
  round("ground", 2)
end

local function camName()
  for _, n in ipairs({ "NearCam", "FarCam", "XCam", "DashCam", "PovCam" }) do
    local o, y = pcall(function() return Player.CamView:IsCurrentCamera(Player[n]) end)
    if o and y then return n end
  end
  return "?"
end
local function inout(label)
  local last, cur, n, big, lastA
  local function watch(s, what)
    local t, worst = os.clock(), 0
    local lastStep = -1  -- (a camera just set shows its old place for a frame or two: one cut)
    n = 0
    while os.clock() - t < s do
      coroutine.yield()
      local c = cam()
      local p, name = c:GetRow(3), camName()
      local a, e = view()
      if last then
        local step, turn = p:Dist(last), math.abs(wrap(a - lastA))
        if step > 1.0 or turn > 12 then if os.clock() - lastStep > 0.1 then n = n + 1 end; lastStep = os.clock(); T.log("  %s %.2f s: %s -> %s, a step of %.1f m, %.0f degrees", what, os.clock() - t, tostring(cur), name, step, turn) end
        worst = math.max(worst, step)
      end
      last, cur, lastA = p, name, a
    end
    T.log("  %s: %d steps over 1 m or 12 degrees, the biggest %.1f m", what, n, worst)
    return n
  end
  local c = Player.Car:GetICS():GetMatrix()
  api().placePed(c:GetRow(3) + c:GetRow(0) * -1.9, homeH); wait(0.5)
  if api().isOnFoot() then tap("E"); wait(3.5) end
  if not ok(not api().isOnFoot(), "in the car first") then return end
  T.log("SHOT fm_%s_0", label); wait(0.4); last = nil
  tap("E")
  T.log("SHOT fm_%s_out", label)
  local a = watch(3, "out")
  ok(api().isOnFoot(), "out"); shot(label .. "_foot")
  look(70, 200); last = nil
  tap("E")
  local b = watch(3, "in")
  ok(not api().isOnFoot(), "in"); shot(label .. "_car")
  return a, b
end
function MODE.inout()
  fresh()
  local a, b = inout("inout")
  -- (the cut to the shot across the car is meant: one each way)
  ok(a and a <= 1 and b <= 1, "with the shot: %s cuts out, %s in", tostring(a), tostring(b))
end
function MODE.inout_wanted()
  fresh()
  H.modCfg.enterCamShot = false  -- (as with stars: no shot)
  local a, b = inout("inoutw")
  ok(a == 0 and b == 0, "without it: %s jumps out, %s in", tostring(a), tostring(b))
  H.modCfg.enterCamShot = true
end

function MODE.hill()
  fresh()
  -- the steepest way within 60 m along the street
  local best
  for k = -12, 12 do
    local f = v(math.sin(homeH), 0, math.cos(homeH))
    local o = home + f * (k * 6)
    local g1 = PHYS:Collide(o + v(0, 12, 0), o - v(0, 25, 0))
    local q = o + f * 4
    local g2 = PHYS:Collide(q + v(0, 12, 0), q - v(0, 25, 0))
    if g1 and g2 then
      local s = (g2.Point.y - g1.Point.y) / 4
      if not best or math.abs(s) > math.abs(best.s) then best = { s = s, p = g1.Point } end
    end
  end
  if not ok(best, "a slope") then return end
  for _, way in ipairs({ "W", "S", "D" }) do
    api().placePed(best.p, homeH); fc().state().used = true; wait(0.4)
    key("SPACE", true); key(way, true)
    local t, worst = os.clock(), 0
    while os.clock() - t < 1.2 do
      coroutine.yield()
      local p = api().getPosition()
      local g = PHYS:Collide(p + v(0, 1, 0), p - v(0, 2, 0))
      worst = math.max(worst, g and math.abs(g.Point.y - p.y) or 9)
    end
    T.log("SHOT fm_hill_%s", way); wait(0.2)
    T.log("KEYS release"); wait(0.3)
    ok(worst < 0.15, "slope %.0f%%, %s: feet %.2f m off the ground at most", best.s * 100, way, worst)
  end
end

function MODE.pause()
  fresh()
  look(30, 200)
  local x, a, t = ioMouse.TotalX, view(), os.clock()
  -- (no click here: the pointer is free, and the pause menu's Exit is in the middle)
  T.log("KEYS tap ESC"); T.log("MOUSE move 5 0 900"); T.log("MOUSE state"); T.log("MOUSE move 700 0 500"); T.log("KEYS tap ESC")
  while os.clock() - t < 4.5 do coroutine.yield() end
  ok(math.abs(ioMouse.TotalX - x) < 10 and math.abs(wrap(view() - a)) < 2 and not gun().out, "paused, mouse 705: counted %d, the view %.1f, gun out %s", ioMouse.TotalX - x, wrap(view() - a), tostring(gun().out))
end

function MODE.off()
  fresh()
  H.modCfg.footMouse = false
  wait(0.3)
  -- (first: the pointer, free now, is still on the picture)
  T.log("MOUSE click LEFT"); wait(0.5)
  ok(not gun().out, "a click does nothing")
  fresh()
  local a = view()
  look(90, 300)
  ok(math.abs(wrap(view() - a)) < 0.5 and not ioMouse.Held, "footMouse off: the mouse turns %.1f degrees, held %s", wrap(view() - a), tostring(ioMouse.Held))
  local p, f = api().getPosition(), face()
  key("LEFT", true); wait(0.5); key("LEFT", false); wait(0.3)
  local q = api().getPosition()
  ok(q:Dist(p) < 0.1 and wrap(face() - f) > 40 and math.abs(wrap(view() - face())) < 3, "LEFT: turned %.0f degrees on the spot (%.2f m), the camera behind you", wrap(face() - f), q:Dist(p))
  shot("off")
  H.modCfg.footMouse = true
  wait(0.2)
end

function MODE.fps()
  local function measure(label)
    wait(1)
    local t, n, worst, last = os.clock(), 0, 0, os.clock()
    while os.clock() - t < 4 do coroutine.yield(); n = n + 1; local now = os.clock(); worst = math.max(worst, now - last); last = now end
    T.log("RESULT ok fps %s: %.2f ms a frame, worst %.1f ms", label, (os.clock() - t) / n * 1000, worst * 1000)
  end
  for _ = 1, 2 do
    H.modCfg.footMouse = false; fresh(); key("UP", true); measure("off, walking"); key("UP", false)
    H.modCfg.footMouse = true; fresh(); key("UP", true); measure("on, walking"); key("UP", false)
    tap("F"); wait(0.3); key("D", true); measure("on, gun out, sidestep"); key("D", false)
  end
  local n, p = 1000, api().getPosition()
  local t = os.clock()
  for _ = 1, n do fc().camera(p, 0) end
  local c = (os.clock() - t) / n * 1000
  local w = api().footWall()
  t = os.clock()
  for _ = 1, n do w.camera(p + v(0, 1.2, 0), v(0, 0, 1), 4.5, 0.8, 0) end
  T.log("RESULT ok cost: the camera %.3f ms a frame (0.4.0's %.3f)", c, (os.clock() - t) / n * 1000)
end

function D.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.footmouse = {
    { at = 30, run = function()
        noise()
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          wait(1.5)
          ok(fc().on(), "the mouse on foot is there and on")
          local list = os.getenv("MODTOWN_TEST_TO")
          if not list or list == "" then list = "orbit+dirs+turn+keys+aim+stand+aimkeys+click+jump+dive+fp+walls+cars+ground+hill+inout+inout_wanted+pause+off" end
          for mode in list:gmatch("[^+]+") do
            T.log("---- %s", mode)
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode); return end
            MODE[mode]()
          end
          T.log("RESULT %s footmouse: %d failed", fails == 0 and "ok" or "FAIL", fails)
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
  scenarios.footmouse.noTraffic = not (os.getenv("MODTOWN_TEST_TO") or ""):find("hits")
end

return D
