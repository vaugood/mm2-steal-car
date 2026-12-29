-- Modtown Madness 2 autotest: GTA-style driving (feel branch,
-- ModtownMadness/drivefeel.lua and the hook's driveFeel). From main.lua.
--
--   drivefeel [to=<mode>+<mode>...] [car=<name>] [cfg=<key>:<value>]
--     Every mode runs twice in the same place: driveFeel = false (the
--     control, 0.4.0's driving), then true. Keys are real ones (KEYS lines,
--     tools/GameKeys.ps1): run-info.txt must have no SKIPPED line.
--     `soft` as the first mode: the hook puts the same values straight into
--     the car instead, no window in front needed. That shows what the
--     physics do with them, NOT that a key gets there.
--       tap       parked: how long to full lock and back
--       base      0-100 km/h, the most in 24 s, 30 m/s to 0: metres (bridge)
--       slalom    20 m/s, left and right by turns, 0.8 s each
--       fast      40 m/s, full lock right, left, right, let go: does it stay straight
--       hb90 hb180  15 and 18 m/s: arrow and Space until it is most of the way
--                 round, let go: where it ends up
--       slide     20 m/s: Space and arrow 0.4 s, arrow and gas 3 s, let go
--       spin      thrown into a slide without the handbrake: is it caught
--       roll      28 m/s, full lock one way and the other: on its wheels?
--       jump      from 3.5 m up at 22 m/s, leaning and turning: how it lands
--       tip       put on two wheels, 35, 50 and 60 degrees over (feelLand off)
--       kerb      12 m/s over the kerb at 30 degrees
--       hill      the steep street: brakes downhill, full gas uphill
--       police    no other car is touched: a traffic car's and this car's own
--                 numbers before, during and after
--       find      looks for open level ground (for OPEN below)
--     Lines: "TR <mode> <on|off> t v slide yaw steer wheel ground up" ten
--     times a second (degrees, m/s, rad/s, + right), "M <mode> <on|off> ..."
--     the numbers that count, RESULT where there's a right and a wrong.

local D = { frames = { on = { n = 0, s = 0, worst = 0 }, off = { n = 0, s = 0, worst = 0 } } }
local T, H, co
local fails, soft, label = 0, false, "off"
local DEG = 180 / math.pi

local function v(x, y, z) return Vector3(x, y, z) end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function wrap(a) return (a + 180) % 360 - 180 end
local function ics() return Player.Car:GetICS() end

-- measured here, from the car's matrix and velocity, not by the hook
local function now()
  local m, vel = ics():GetMatrix(), ics().Velocity
  local r, u, b = m:GetRow(0), m:GetRow(1), m:GetRow(2)
  local along, across = -(vel.x * b.x + vel.y * b.y + vel.z * b.z), vel.x * r.x + vel.y * r.y + vel.z * r.z
  local s = math.sqrt(along * along + across * across)
  return { speed = s, along = along, slide = s > 1 and math.atan(-across, along) * DEG or 0, heading = math.atan(-b.x, b.z) * DEG, up = u.y, pos = m:GetRow(3), roll = math.asin(math.max(-1, math.min(1, r.y))) * DEG }
end

-- ---- the controls: real keys, or the hook's
local want = { steer = 0, up = false, down = false, space = false }
local sent = {}
local function press(k, on) if (sent[k] or false) ~= on then sent[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end end
local function controls(steer, up, down, space)
  want.steer, want.up, want.down, want.space = steer or 0, up or false, down or false, space or false
  if soft then return end
  press("LEFT", want.steer < 0); press("RIGHT", want.steer > 0)
  press("UP", want.up); press("DOWN", want.down); press("SPACE", want.space)
end

-- one frame; trace and peaks
local tr = { mode = "", t0 = 0, at = 0, last = nil }
local function frame()
  if soft then driveFeel.TestInput(want.steer, want.up and 1 or 0, want.down and 1 or 0, want.space and 1 or 0) end
  local before = os.clock()
  coroutine.yield()
  local n = now()
  local t = os.clock()
  local f = D.frames[label]
  f.n, f.s, f.worst = f.n + 1, f.s + t - before, math.max(f.worst, t - before)
  if tr.last and t > tr.t then n.yaw = wrap(n.heading - tr.last.heading) / DEG / (t - tr.t) else n.yaw = 0 end
  tr.last, tr.t = n, t
  if t - tr.at > 0.1 then
    tr.at = t
    T.log("TR %s %s %.2f v=%.1f slide=%.0f yaw=%.2f steer=%.2f wheel=%.1f ground=%d up=%.2f", tr.mode, label, t - tr.t0, n.speed, n.slide, n.yaw, driveFeel.SteerNow, driveFeel.WheelNow, driveFeel.Ground, n.up)
  end
  return n
end
-- until fn(n) or s seconds; returns the last frame and the time it took
local function run(s, fn)
  local t = os.clock()
  local n
  repeat n = frame() until (fn and fn(n)) or os.clock() - t >= s
  return n, os.clock() - t
end
local function shot(n) T.log("SHOT df_%s_%s", n, label) end
local function M(fmt, ...) T.log("M %s %s " .. fmt, tr.mode, label, ...) end

-- ---- places
local road, bridge0
local OPEN = { -1425, 45.9, 1710, 0 }  -- sf: level and clear for 90 m round (-1425, 1650); from MODE.find
local function matrixAt(p, h) local c, s = math.cos(h / DEG), math.sin(h / DEG); return Matrix34(c, 0, s, 0, 1, 0, -s, 0, c, p.x, p.y, p.z) end
local function put(at, speed)
  local b = at:GetRow(2)
  ics():SetMatrix(at)
  ics().Velocity, ics().AngVelocity = v(-b.x * speed, 0, -b.z * speed), v(0, 0, 0)
  tr.last, tr.t0 = nil, os.clock()
end
local function bridge()
  if bridge0 then return bridge0 end
  local path = AIMAP:Path(({ AIMAP:MapComponentType(569) })[2])
  local n = path.NumVerts
  local a, b, o = path:GetSidewalkVertex(0, 0, 0), path:GetSidewalkVertex(n - 1, 0, 0), path:GetSidewalkVertex(0, 0, 1)
  local f, w = b - a, o - a
  local len = math.sqrt(f.x * f.x + f.z * f.z)
  local p = v(a.x + f.x / len * 10 + w.x * 0.5, a.y, a.z + f.z / len * 10 + w.z * 0.5)
  local g = PHYS:Collide(v(p.x, a.y + 3, p.z), v(p.x, a.y - 5, p.z))
  p.y = (g and g.Point.y or a.y) + 0.8
  bridge0 = matrixAt(p, math.atan(f.x, -f.z) * DEG)
  return bridge0
end
local function open()
  if OPEN then return matrixAt(v(OPEN[1], OPEN[2] + 0.5, OPEN[3]), OPEN[4] or 0) end
  return bridge()
end
-- standing still there, then up to `speed` with the gas, straight
local function go(at, speed)
  controls(); put(at, 0); run(0.8)
  -- (the wheels stand still at first and would brake it: held at that speed until they turn)
  tr.last, tr.t0 = nil, os.clock()
  controls(0, true)
  run(0.9, function() local y, b = ics().Velocity.y, ics():GetMatrix():GetRow(2); ics().Velocity = v(-b.x * speed, y, -b.z * speed) end)
  run(0.1)
  return now()
end

local MODE = {}

function MODE.tap()
  controls(); put(open(), 0); run(1.2)
  controls(1)
  local full, last = nil, 0
  local _, t = run(1.5, function() last = math.abs(Player.Car.CarSim.Steering); return last > 0.98 end)
  full = t; run(0.3); controls(0)
  local _, back = run(1.5, function() return math.abs(Player.Car.CarSim.Steering) < 0.02 end)
  M("full lock after %.2f s (%.2f), straight again after %.2f s", full, last, back)
  if label == "on" then ok(full > 0.2 and full < 0.6 and back > 0.08 and back < 0.4, "steering builds up in %.2f s and comes back in %.2f s", full, back) end
end

function MODE.base()
  controls(); put(bridge(), 0); run(1.5)
  controls(0, true)
  local _, t = run(20, function(n) return n.speed >= 27.8 end)
  local top = 0  -- (the bridge is 1550 m: the end of it comes after 26 s)
  run(math.max(0, 24 - t), function(x) top = math.max(top, x.speed) end)
  D.base = D.base or {}
  local b = { t = t, top = top }
  shot("top")
  go(bridge(), 30)
  local p = now(); local v0 = p.speed
  controls(0, false, true)
  local e, s = run(8, function(x) return x.along < 0.5 end)
  b.stop = e.pos:Dist(p.pos) * (30 / v0) ^ 2
  M("0-100 km/h %.2f s, at most %.1f m/s in 24 s, 30 m/s to 0 in %.1f m, %.2f s", b.t, b.top, b.stop, s)
  D.base[label] = b
  controls()
  if label == "on" and D.base.off then
    local o = D.base.off
    ok(math.abs(b.t - o.t) < 0.05 * o.t + 0.1 and math.abs(b.top - o.top) < 0.03 * o.top, "acceleration and top speed as stock: %.2f / %.2f s, %.1f / %.1f m/s", b.t, o.t, b.top, o.top)
    ok(b.stop < o.stop * 0.95, "it stops shorter: %.1f m, stock %.1f m", b.stop, o.stop)
  end
end

function MODE.slalom()
  go(open(), 20)
  local most, yaw, up = 0, 0, 1
  for i = 1, 6 do
    controls(i % 2 == 1 and 1 or -1, true)
    run(i == 1 and 0.4 or 0.8, function(n) most, yaw, up = math.max(most, math.abs(n.slide)), math.max(yaw, math.abs(n.yaw)), math.min(up, n.up) end)
  end
  shot("slalom")
  controls(0, true); local n = run(1.5)
  M("most slide %.0f, yaw %.2f, up %.2f, speed at the end %.1f, slide %.0f", most, yaw, up, n.speed, n.slide)
  if label == "on" then ok(up > 0.7 and math.abs(n.slide) < 12, "slalom: straight again (slide %.0f)", n.slide) end
end

function MODE.fast()
  local a = go(open(), 40)
  local most, up = 0, 1
  local function peak(n) most, up = math.max(most, math.abs(n.slide)), math.min(up, n.up) end
  controls(1, true); run(0.35, peak)
  controls(-1, true); run(0.7, peak)
  controls(1, true); run(0.35, peak)
  controls(0, true); local n = run(1.5, peak)
  M("%.0f m/s: most slide %.0f, up %.2f; %.1f s later slide %.0f, yaw %.2f", a.speed, most, up, 1.5, n.slide, n.yaw)
  if label == "on" then ok(most < 25 and math.abs(n.slide) < 6, "stable at %.0f m/s: slide at most %.0f, then %.0f", a.speed, most, n.slide) end
end

local function handbrake(speed, till, wanted)
  local a = go(open(), speed)
  local turned, last, most = 0, a.heading, 0
  local function count(n) turned = turned + wrap(n.heading - last); last = n.heading; most = math.max(most, math.abs(n.slide)); return turned end
  controls(1, false, false, true)
  local _, t = run(3, function(n) return count(n) >= till end)
  shot("hb" .. wanted)
  controls(0, wanted == 90)
  local straight
  local t0 = os.clock()
  local n = run(2.0, function(x) count(x); if not straight and math.abs(x.slide) < 8 then straight = os.clock() - t0 end end)
  M("from %.0f m/s: %.0f degrees after %.2f s, ends at %.0f, slide %.0f, %.1f m/s, straight after %s s", a.speed, till, t, turned, n.slide, n.speed, straight and string.format("%.2f", straight) or "-")
  return turned, t, n
end
function MODE.hb90()
  local turned, t, n = handbrake(15, 70, 90)
  if label == "on" then ok(t < 1.6 and turned > 65 and turned < 125 and math.abs(n.slide) < 15, "a quarter turn: 70 degrees in %.2f s, ends at %.0f, slide %.0f", t, turned, n.slide) end
end
function MODE.hb180()
  local turned, t = handbrake(18, 150, 180)
  if label == "on" then ok(t < 2.6 and turned > 145 and turned < 215, "half a turn: 150 degrees in %.2f s, ends at %.0f", t, turned) end
end

function MODE.slide()
  local a = go(open(), 20)
  controls(1, true, false, true); run(0.4)
  controls(1, true)
  local sum, count, most, slow, up = 0, 0, 0, 0, 1
  local t0 = os.clock()
  run(2.5, function(n)
    most, up = math.max(most, math.abs(n.slide)), math.min(up, n.up)
    if os.clock() - t0 > 0.5 then sum, count = sum + math.abs(n.slide), count + 1 end
  end)
  shot("slide")
  local mean, held = count > 0 and sum / count or 0, now().speed
  controls(0, true)
  local _, back = run(2.5, function(n) return math.abs(n.slide) < 6 end)
  M("from %.0f m/s: slide %.0f on average, %.0f at most, %.1f m/s after it, straight %.2f s after letting go", a.speed, mean, most, held, back)
  if label == "on" then
    ok(mean > 18 and mean < 60 and most < 80, "a slide is held: %.0f degrees on average, %.0f at most", mean, most)
    ok(back < 1.3, "and caught in %.2f s", back)
  end
end

function MODE.spin()
  local at = open()
  controls(); put(at, 0); run(1)
  -- the car 35 degrees round from the way it goes, and turning on
  local m = matrixAt(at:GetRow(3), now().heading + 35)
  ics():SetMatrix(m)
  local b = at:GetRow(2)
  ics().Velocity = v(-b.x * 20, 0, -b.z * 20)
  tr.last, tr.t0 = nil, os.clock()
  local most = 0
  controls(0, true)
  local _, t = run(3, function(n) most = math.max(most, math.abs(n.slide)); return math.abs(n.slide) < 5 end)
  local n = run(0.8)
  M("35 degrees round at 20 m/s: %.0f at most, under 5 after %.2f s, then %.0f", most, t, n.slide)
  if label == "on" then ok(most < 70 and t < 2 and math.abs(n.slide) < 12, "caught: %.0f at most, %.2f s, then %.0f", most, t, n.slide) end
end

function MODE.roll()
  go(open(), 28)
  local up = 1
  local function low(n) up = math.min(up, n.up) end
  controls(1, true); run(0.7, low); controls(-1, true, false, true); run(0.7, low); controls(1, true); run(0.7, low)
  controls(); local n = run(2, low)
  M("least up %.2f, at the end %.2f", up, n.up)
  if label == "on" then ok(n.up > 0.9, "on its wheels: %.2f, least %.2f", n.up, up) end
end

function MODE.jump()
  local at = bridge()
  controls(); put(at, 0); run(1)
  local h = now().heading
  local a = math.rad(28)
  local m0 = matrixAt(at:GetRow(3) + v(0, 3.5, 0), h)
  local r, b = m0:GetRow(0), m0:GetRow(2)
  -- (leaning 28 degrees to the side)
  local r2, u2 = v(r.x * math.cos(a), math.sin(a), r.z * math.cos(a)), v(-r.x * math.sin(a), math.cos(a), -r.z * math.sin(a))
  ics():SetMatrix(Matrix34(r2.x, r2.y, r2.z, u2.x, u2.y, u2.z, b.x, b.y, b.z, at.m30, at.m31 + 3.5, at.m32))
  ics().Velocity = v(-b.x * 22, 5, -b.z * 22)
  tr.last, tr.t0 = nil, os.clock()
  controls(0, true)
  local down = run(3, function(n) return driveFeel.Ground > 0 and os.clock() - tr.t0 > 0.3 end)
  local n = run(2)
  M("leaning 28 degrees: lands at %.0f degrees, up %.2f, 2 s later up %.2f, slide %.0f", down.roll, down.up, n.up, n.slide)
  if label == "on" then ok(math.abs(down.roll) < 20 and n.up > 0.95, "lands at %.0f degrees, on its wheels (%.2f)", down.roll, n.up) end
end

-- on the two wheels of one side and still going over (feelLand off, so that only feelRoll helps)
function MODE.tip()
  local c = H.modCfg
  c.feelLand = false; H.onfootApi().driveFeel().apply()
  for _, lean in ipairs({ 35, 50, 60 }) do
    local at = open()
    controls(); put(at, 0); run(0.8)
    local m, a = ics():GetMatrix(), math.rad(lean)
    local r, b, p = m:GetRow(0), m:GetRow(2), m:GetRow(3)
    ics():SetMatrix(Matrix34(r.x * math.cos(a), math.sin(a), r.z * math.cos(a), -r.x * math.sin(a), math.cos(a), -r.z * math.sin(a), b.x, b.y, b.z, p.x, p.y + 0.8 * math.sin(a), p.z))
    ics().Velocity = v(-b.x * 15, 0, -b.z * 15)
    tr.last, tr.t0 = nil, os.clock()
    controls(0, true)
    local up = 1
    local n = run(3, function(x) up = math.min(up, x.up) end)
    M("leaning %d degrees: least up %.2f, 3 s later %.2f", lean, up, n.up)
    if label == "on" then ok(n.up > 0.9, "from %d degrees back on its wheels: %.2f", lean, n.up) end
  end
  c.feelLand = true; H.onfootApi().driveFeel().apply()
end

function MODE.kerb()
  controls(); put(road, 0); run(1)
  local h = now().heading
  put(matrixAt(road:GetRow(3), h + 30), 12)
  local up, slide = 1, 0
  controls(0, true)
  local n = run(1.6, function(x) up, slide = math.min(up, x.up), math.max(slide, math.abs(x.slide)) end)
  shot("kerb")
  M("least up %.2f, slide %.0f at most, %.1f m/s after it", up, slide, n.speed)
  controls()
  if label == "on" then ok(up > 0.7, "over the kerb: least up %.2f", up) end
end

function MODE.hill()
  controls(); put(road, 0); run(1)
  controls(0, true); run(5, function(n) return n.speed > 14 end)
  local n0 = run(1.5)
  controls(0, false, true)
  local e, s = run(6, function(n) return n.along < 0.5 end)
  M("down (nose %.0f degrees): from %.1f m/s to 0 in %.1f m, %.2f s", math.asin(-ics():GetMatrix().m21) * DEG, n0.speed, e.pos:Dist(n0.pos), s)
  controls(0, false, false, true); run(0.8)
  local m = ics():GetMatrix()
  ics():SetMatrix(Matrix34(-m.m00, -m.m01, -m.m02, m.m10, m.m11, m.m12, -m.m20, -m.m21, -m.m22, m.m30, m.m31 + 0.2, m.m32))
  run(0.8)
  controls(0, true)
  local n = run(4)
  M("up: %.1f m/s after 4 s", n.speed)
  shot("hill"); controls()
end

local FIELDS = { "StaticFric", "SlidingFric", "SteeringLimit", "BrakeCoef", "HandbrakeCoef", "MaterialFriction" }
local function numbers(car)
  local s = car.CarSim
  local out = { SSSValue = s.SSSValue, SSSThreshold = s.SSSThreshold, Mass = car:GetICS().Mass }
  for i = 0, 3 do
    local w = s:GetWheel(i)
    for _, f in ipairs(FIELDS) do local good, x = pcall(function() return w[f] end); if good and type(x) == "number" and f ~= "MaterialFriction" then out[f .. i] = x end end
  end
  local g = car.Gyro
  if g then for _, f in ipairs({ "Drift", "Spin180", "Reverse180", "Pitch", "Roll" }) do local good, x = pcall(function() return g[f] end); if good and type(x) == "number" then out["gyro" .. f] = x end end end
  return out
end
local function same(a, b)
  local n, bad = 0, {}
  for k, x in pairs(a) do n = n + 1; if x ~= b[k] then bad[#bad + 1] = string.format("%s %s -> %s", k, tostring(x), tostring(b[k])) end end
  return #bad == 0, n, table.concat(bad, ", ")
end
function MODE.police()
  controls(); put(open(), 0); run(1)
  local mine = numbers(Player.Car)
  local s0 = driveFeel.Steps
  put(open(), 20); controls(1, true, false, true); run(0.5); controls(-1, true); run(0.5); controls(0, false, true); run(1)
  local good, n, what = same(mine, numbers(Player.Car))
  ok(good and n > 5, "%d numbers of the car as before%s%s", n, good and "" or ": ", what)
  ok(driveFeel.Steps > s0, "steps measured: %d", driveFeel.Steps - s0)
  -- not driven for a while: nothing is done to the car
  controls(); run(0.3)
end

function MODE.find()
  if label == "off" then return end
  local best = {}
  for x = -2400, 2400, 25 do
    for z = -2800, 2400, 25 do
      local g = PHYS:Collide(v(x, 150, z), v(x, -20, z))
      if g and g.Normal.y > 0.99 and g.Point.y > 2 then  -- (lower is the sea)
        local y, clear = g.Point.y, 1e9
        for k = 0, 15 do
          local dx, dz = math.cos(k * math.pi / 8), math.sin(k * math.pi / 8)
          local h = PHYS:Collide(v(x, y + 0.6, z), v(x + dx * 90, y + 0.6, z + dz * 90))
          clear = math.min(clear, h and h.NormalizedDistance * 90 or 90)
          if clear < 50 then break end
        end
        if clear >= 50 then
          local flat = true
          for k = 0, 15 do
            for r = 10, 40, 10 do
              local px, pz = x + math.cos(k * math.pi / 8) * r, z + math.sin(k * math.pi / 8) * r
              local q = PHYS:Collide(v(px, y + 3, pz), v(px, y - 3, pz))
              if not q or math.abs(q.Point.y - y) > 0.3 + r * 0.03 then flat = false end
            end
          end
          if flat then best[#best + 1] = { x, y, z, clear } end
        end
      end
    end
    coroutine.yield()
  end
  table.sort(best, function(a, b) return a[4] > b[4] end)
  for i = 1, math.min(#best, 12) do T.log("OPEN %.0f %.2f %.0f clear %.0f", table.unpack(best[i])) end
  T.log("RESULT ok find: %d places", #best)
end

function D.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.drivefeel = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
        c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
        c.bustTime, c.starEvery = 1e9, 1e9
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          local t0 = os.clock(); while os.clock() - t0 < 1.5 do coroutine.yield() end
          if not ok(type(driveFeel) == "table", "the hook has driveFeel") then return end
          local n = now()
          road = matrixAt(n.pos, n.heading)
          local list = os.getenv("MODTOWN_TEST_TO")
          if not list or list == "" then list = "tap+slalom+hb90+hb180+slide+jump" end
          for mode in list:gmatch("[^+]+") do
            if mode == "soft" then soft = true; T.log("controls: the hook's, NOT keys")
            elseif not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode); return
            else
              for _, on in ipairs({ false, true }) do
                c.driveFeel, label = on, on and "on" or "off"
                tr.mode, tr.last = mode, nil
                T.log("---- %s %s", mode, label)
                -- (a car on its roof or damaged isn't what the next one measures)
                pcall(function() Player.Car:ClearDamage() end)
                MODE[mode]()
              end
            end
          end
          controls()
          for _, k in ipairs({ "off", "on" }) do local f = D.frames[k]; T.log("M frames %s %.2f ms on average, %.0f at worst, %d frames", k, f.s / math.max(1, f.n) * 1000, f.worst * 1000, f.n) end
          T.log("RESULT %s drivefeel: %d failed", fails == 0 and "ok" or "FAIL", fails)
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
  scenarios.drivefeel.noTraffic = true
end

return D
