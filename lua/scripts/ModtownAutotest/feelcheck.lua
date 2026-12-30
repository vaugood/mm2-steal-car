-- Modtown Madness 2 autotest: trying to prove the feel branch's driving bad.
-- Uses nothing of the branch's hook, so the same file runs on master's
-- scripts with master's hook: the traces of the two can be compared.
--
--   feelcheck to=<mode>[:<n>][+<mode>...] [car=<name>] [cfg=driveFeel:false,...]
--     trace[:n]    six manoeuvres n times, "FT <what> <run> <t> <heading> <m/s>
--                  <along> <across> <roll>" every 0.05 s from when the car
--                  itself got the key (real keys come 30 to 100 ms late)
--     reverse      flat out backwards; the handbrake and an arrow in reverse
--     settle       ten ways to upset the car, then only the gas: does it wobble,
--                  spin, come straight
--     wild[:s[:seed]]  s seconds of quick random keys at speed on open ground:
--                  spins, rolls, wobbling, standing still with the gas held
--     donut        Space, gas and an arrow from standing
--     bump         a shove from the side at 20 m/s, as from a police car
--     wall[:n]     into the house fronts of a street (sf) at three angles and
--                  speeds, n ways of steering each: does the car climb, roll
--     wasd[:n]     the arrows against W A S D, the same manoeuvres by turns
-- Real keys: run-info.txt must have no SKIPPED line.

local F = {}
local T, H, co
local DEG = 180 / math.pi
local function v(x, y, z) return Vector3(x, y, z) end
local function ics() return Player.Car:GetICS() end
local function wrap(a) return (a + 180) % 360 - 180 end
local OPEN = { -1425, 45.9, 1710 }  -- sf: level and clear for 90 m round (-1425, 1650)

local function now()
  local m, vel = ics():GetMatrix(), ics().Velocity
  local r, u, b = m:GetRow(0), m:GetRow(1), m:GetRow(2)
  local along, across = -(vel.x * b.x + vel.y * b.y + vel.z * b.z), vel.x * r.x + vel.y * r.y + vel.z * r.z
  local s = math.sqrt(along * along + across * across)
  return { t = os.clock(), speed = s, along = along, slide = s > 1 and math.atan(-across, along) * DEG or 0, heading = math.atan(-b.x, b.z) * DEG, up = u.y, roll = math.asin(math.max(-1, math.min(1, r.y))) * DEG, pos = m:GetRow(3) }
end

local sent = {}
local function press(k, on) if (sent[k] or false) ~= on then sent[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end end
local function keys(steer, up, down, space)
  press("LEFT", (steer or 0) < 0); press("RIGHT", (steer or 0) > 0)
  press("UP", up or false); press("DOWN", down or false); press("SPACE", space or false)
end

local last
local function frame()
  coroutine.yield()
  local n = now()
  n.yaw = last and n.t > last.t and n.t - last.t < 0.2 and wrap(n.heading - last.heading) / (n.t - last.t) or 0
  last = n
  return n
end
local function run(s, fn)
  local t, n = os.clock(), nil
  repeat n = frame() until (fn and fn(n)) or os.clock() - t >= s
  return n, os.clock() - t
end
local function put(x, y, z, speed)
  ics():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, x, y, z))
  ics().Velocity, ics().AngVelocity = v(0, 0, -(speed or 0)), v(0, 0, 0)
  last = nil
end
-- on open ground, straight, at that speed (the wheels turning)
local function go(speed)
  keys(); put(OPEN[1], OPEN[2] + 0.5, OPEN[3]); run(0.8)
  pcall(function() Player.Car:ClearDamage() end)
  if speed <= 0 then return now() end
  keys(0, true)
  run(0.9, function() local y, b = ics().Velocity.y, ics():GetMatrix():GetRow(2); ics().Velocity = v(-b.x * speed, y, -b.z * speed) end)
  run(0.1)
  return now()
end

local MODE = {}

-- ---- the same on both branches
local function got()  -- the car has the key
  local s = Player.Car.CarSim
  return math.abs(s.Steering) > 0.02 or s.Brake > 0.1 or s.Handbrake > 0.1
end
local TRACE = {
  { "arrow20", 20, { { 1.2, 1, false } }, 2.2 },
  { "swerve30", 30, { { 0.4, 1, true }, { 0.6, -1, true } }, 2.0 },
  { "hand18", 18, { { 0.7, 1, false, false, true } }, 2.2 },
  { "brake28", 28, { { 3.5, 0, false, true } }, 3.4 },
  { "brakeback15", 15, { { 5, 0, false, true } }, 5 },
  { "gas0", 0, { { 5, 0, true } }, 5 },
}
function MODE.trace(n)
  for k = 1, tonumber(n) or 3 do
    for _, w in ipairs(TRACE) do
      local a = go(w[2])
      local rows, t0, at = {}, nil, 0
      local hp = a.heading
      local since, step = os.clock(), 1
      local s = w[3][1]
      keys(s[2], s[3], s[4], s[5])
      while true do
        local n0 = frame()
        if not t0 and (w[1] == "gas0" and n0.speed > 0.3 or w[1] ~= "gas0" and got()) then t0 = os.clock() end
        if step <= #w[3] and t0 and os.clock() - t0 >= (step == 1 and s[1] or s[1] + w[3][1][1]) then
          step = step + 1
          s = w[3][step]
          if s then keys(s[2], s[3], s[4], s[5]) else keys(0, w[1] ~= "gas0") end
        end
        if t0 and os.clock() - t0 >= at then
          at = at + 0.05
          rows[#rows + 1] = string.format("FT %s %d %.3f %.2f %.3f %.3f %.3f %.2f", w[1], k, os.clock() - t0, wrap(n0.heading - hp), n0.speed, n0.along, n0.speed * math.sin(-n0.slide / DEG), n0.roll)
        end
        if t0 and os.clock() - t0 > w[4] or os.clock() - since > 10 then break end
      end
      for _, r in ipairs(rows) do T.log("%s", r) end
      keys()
    end
  end
  T.log("RESULT ok trace")
end

function MODE.reverse()
  -- from rest, and straight on from braking: the same way up to 10 m/s backwards?
  local up = 1
  for _, from in ipairs({ 0, 5, 15, 28 }) do
    local n = go(from); local most, at, line = 0, {}, {}
    keys(0, false, true)
    local t0, said = os.clock(), 0
    run(6, function(x)
      local s = Player.Car.CarSim
      most = math.max(most, -x.along)
      for _, w in ipairs({ 1, 5, 10, 15 }) do if not at[w] and x.along < -w then at[w] = os.clock() end end
      if x.along < 1 and os.clock() - said > 0.1 and #line < 14 then said = os.clock(); line[#line + 1] = string.format("%.1f/%.2f/%.2f", x.along, s.Brake, s.Engine and s.Engine.Throttle or -1) end
    end)
    T.log("FC reverse from %.0f m/s: 1 to 5 m/s backwards in %.2f s, 1 to 10 in %.2f, 1 to 15 in %.2f, at most %.1f | speed/brake/gas %s", n.speed, (at[5] or 0) - (at[1] or 0), (at[10] or 0) - (at[1] or 0), (at[15] or 0) - (at[1] or 0), most, table.concat(line, " "))
  end
  for _, hand in ipairs({ false, true }) do
    go(0); keys(0, false, true); run(3)
    local a, turned, h = now(), 0, now().heading
    keys(1, false, not hand, hand)
    run(1.4, function(n) turned = turned + wrap(n.heading - h); h = n.heading; up = math.min(up, n.up) end)
    keys(0, true)
    local t0, went = os.clock(), nil
    run(3, function(n) turned = turned + wrap(n.heading - h); h = n.heading; up = math.min(up, n.up); if not went and n.along > 5 then went = os.clock() - t0 end end)
    T.log("FC reverse %s at %.1f m/s: turned %.0f degrees, least up %.2f, away forwards after %s s, slide %.0f", hand and "handbrake" or "arrow", a.speed, turned, up, went and string.format("%.2f", went) or "-", now().slide)
  end
end

-- only the gas from here: how long till straight, how often the nose changes side
local function settle(name, before)
  local most, up, flips, sign, done = 0, 1, 0, 0, nil
  keys(0, true)
  local t0, h, turned = os.clock(), now().heading, 0
  run(2.5, function(n)
    turned = turned + wrap(n.heading - h); h = n.heading
    most, up = math.max(most, math.abs(n.slide)), math.min(up, n.up)
    if math.abs(n.yaw) > 8 then
      local s = n.yaw > 0 and 1 or -1
      if s ~= sign then flips = flips + 1; sign = s end
    end
    if math.abs(n.slide) < 4 and math.abs(n.yaw) < 12 then done = done or os.clock() - t0 else done = nil end
  end)
  T.log("FC settle %s: %.0f deg slide, %.1f m/s when let go; most %.0f, straight for good after %s s, nose changed side %d times, turned %.0f more, least up %.2f, %.1f m/s", name, before.slide, before.speed, most, done and string.format("%.2f", done) or "-", math.max(0, flips - 1), turned, up, now().speed)
end
local UPSETS = {
  { "flick 20", 20, { { 0.35, 1, true, false, true } } },
  { "hold slide 22", 22, { { 0.4, 1, true, false, true }, { 1.2, 1, true } } },
  { "slide other way 22", 22, { { 0.4, 1, true, false, true }, { 0.5, 1, true }, { 0.5, -1, true } } },
  { "brake and arrow 28", 28, { { 0.8, 1, false, true } } },
  { "handbrake 35", 35, { { 0.5, -1, true, false, true } } },
  { "swerves 35", 35, { { 0.35, 1, true }, { 0.5, -1, true }, { 0.5, 1, true } } },
  { "swerves 50", 50, { { 0.3, 1, true }, { 0.45, -1, true }, { 0.3, 1, true } } },
  { "Space only 25", 25, { { 1.0, 0, true, false, true } } },
  { "taps 25", 25, { { 0.12, 1, true }, { 0.12, -1, true }, { 0.12, 1, true }, { 0.12, -1, true }, { 0.12, 1, true }, { 0.12, -1, true } } },
  { "Space tapped 25", 25, { { 0.12, 1, true, false, true }, { 0.15, 1, true }, { 0.12, 1, true, false, true }, { 0.15, 1, true } } },
}
function MODE.settle()
  for _, u in ipairs(UPSETS) do
    go(u[2])
    for _, s in ipairs(u[3]) do keys(s[2], s[3], s[4], s[5]); run(s[1]) end
    settle(u[1], now())
  end
end

function MODE.wild(secs, seed)
  local rnd = tonumber(seed) or 1
  local function random() rnd = (rnd * 1103515245 + 12345) % 2147483648; return (rnd // 65536) / 32768 end
  go(20)
  local t0, next, spins, rolls, stuck, flips = os.clock(), 0, 0, 0, 0, 0
  local round, slow, h, onRoof = 0, 0, now().heading, false
  local k = { 0, true, false, false }
  local most, sign, sum, count, spinAt = 0, 0, 0, 0, 0
  while os.clock() - t0 < (tonumber(secs) or 60) do
    if os.clock() >= next then
      next = os.clock() + 0.12 + random() * 0.8
      local a = random()
      k = { a < 0.35 and -1 or a < 0.7 and 1 or 0, random() < 0.8, false, random() < 0.25 }
      if not k[2] then k[3] = random() < 0.4 end
      keys(k[1], k[2], k[3], k[4])
    end
    local n = frame()
    sum, count = sum + n.speed, count + 1
    -- (going backwards past sideways at speed: a spin)
    if n.speed > 6 and math.abs(n.slide) > 120 and not k[3] then if spinAt == 0 then spinAt = os.clock(); spins = spins + 1; T.log("FC wild spin: slide %.0f at %.1f m/s, keys %d %s %s", n.slide, n.speed, k[1], tostring(k[2]), tostring(k[4])) end
    elseif math.abs(n.slide) < 60 then spinAt = 0 end
    if n.up < 0.4 then if not onRoof then rolls = rolls + 1; onRoof = true; T.log("FC wild roll: at %.1f m/s", n.speed) end elseif n.up > 0.8 then onRoof = false end
    if k[2] and not k[4] and n.speed < 1 then slow = slow + 1; if slow == 60 then stuck = stuck + 1 end else slow = 0 end
    most = math.max(most, math.abs(n.slide))
    local p = n.pos
    if onRoof and n.speed < 1 or (p.x - OPEN[1]) ^ 2 + (p.z - OPEN[3] + 60) ^ 2 > 80 ^ 2 then go(20); next, onRoof, spinAt = 0, false, 0 end
  end
  keys()
  T.log("FC wild: %d spins, %d rolls, %d times stuck, most slide %.0f, %.1f m/s on average", spins, rolls, stuck, most, sum / count)
end

function MODE.donut()
  go(0); local turned, up, h, far = 0, 1, now().heading, 0
  local p0 = now().pos
  keys(1, true, false, true)
  run(4, function(n) turned = turned + wrap(n.heading - h); h = n.heading; up = math.min(up, n.up); far = math.max(far, n.pos:Dist(p0)) end)
  T.log("FC donut with Space: %.0f degrees in 4 s, %.1f m away at most, %.1f m/s", turned, far, now().speed)
  keys(1, true); local t2 = 0
  run(3, function(n) t2 = t2 + wrap(n.heading - h); h = n.heading; up = math.min(up, n.up) end)
  T.log("FC donut then gas: %.0f degrees in 3 s, %.1f m/s, slide %.0f, least up %.2f", t2, now().speed, now().slide, up)
end

function MODE.bump()
  for _, w in ipairs({ { 1.5, 3 }, { 2.5, 5 }, { 4, 6 } }) do
    go(20)
    local m = ics():GetMatrix()
    local r = m:GetRow(0)
    ics().Velocity = ics().Velocity + v(r.x * w[2], 0, r.z * w[2])
    ics().AngVelocity = v(0, w[1], 0)
    settle(string.format("shove %.1f rad/s %d m/s", w[1], w[2]), now())
  end
end

-- the arrows and the letters must do the same: each at 20 m/s, in the order A B B A
function MODE.wasd(n)
  local pairs_ = { { { "UP", "LEFT" }, { "W", "A" } }, { { "UP", "RIGHT" }, { "W", "D" } }, { { "LEFT" }, { "A" } }, { { "DOWN" }, { "S" } } }
  for _, q in ipairs(pairs_) do
    local sum, got = { 0, 0 }, { {}, {} }
    for k = 1, tonumber(n) or 2 do
      for _, i in ipairs(k % 2 == 1 and { 1, 2 } or { 2, 1 }) do
        local a = go(20); keys()
        run(0.3)
        local h, turned = now().heading, 0
        for _, x in ipairs(q[i]) do T.log("KEYS down %s", x) end
        run(1.5, function(x) turned = turned + wrap(x.heading - h); h = x.heading end)
        for _, x in ipairs(q[i]) do T.log("KEYS up %s", x) end
        local r = q[1][1] == "DOWN" and now().speed or turned
        sum[i] = sum[i] + r; got[i][#got[i] + 1] = string.format("%.1f", r)
        run(0.5)
      end
    end
    local d = math.abs(sum[1] - sum[2]) / (tonumber(n) or 2)
    T.log("RESULT %s %s: %s | %s: %s", d < 12 and "ok" or "FAIL", table.concat(q[1], "+"), table.concat(got[1], " "), table.concat(q[2], "+"), table.concat(got[2], " "))
  end
end

-- how the driver goes on: straight, the arrow into the wall, a handbrake slide along it, off the gas
local WALLWAYS = { { "gas", 0, true }, { "arrow in", 1, true }, { "handbrake in", 1, true, false, true }, { "arrow in, no gas", 1 }, { "arrow away", -1, true } }
function MODE.wall(n)
  local over, high, sum, runs, stay = 0, 0, 0, 0, 0
  for _, deg in ipairs({ 12, 25, 45 }) do
    for _, speed in ipairs({ 15, 22, 30 }) do
      for k = 1, math.min(tonumber(n) or #WALLWAYS, #WALLWAYS) do
        local w = WALLWAYS[k]
        local x, z = -520, -668
        local g = PHYS:Collide(v(x, 40, z), v(x, 0, z))
        local a = (-90 + deg) / DEG  -- (0 is -Z, + to the right; the houses are on the right going to -X)
        local c, s = math.cos(a), math.sin(a)
        keys()
        pcall(function() Player.Car:ClearDamage() end)
        ics():SetMatrix(Matrix34(c, 0, s, 0, 1, 0, -s, 0, c, x, (g and g.Point.y or 20) + 0.6, z))
        ics().Velocity, ics().AngVelocity = v(0, 0, 0), v(0, 0, 0)
        last = nil
        run(0.5)
        keys(0, true)
        run(0.6, function() local b = ics():GetMatrix():GetRow(2); ics().Velocity = v(-b.x * speed, ics().Velocity.y, -b.z * speed) end)
        keys(w[2], w[3], w[4], w[5])
        local least, up7, lastV, knock = 1, 0, nil, 0
        local t0, shot = os.clock(), false
        run(3, function(q)
          least = math.min(least, q.up)
          if q.up < 0.7 then up7 = up7 + 1 end
          if q.up < 0.6 and not shot then shot = true; T.log("SHOT wall_%d_%d_%d", deg, speed, k) end
          local vel = ics().Velocity
          if lastV then knock = math.max(knock, math.sqrt((vel.x - lastV.x) ^ 2 + (vel.z - lastV.z) ^ 2)) end
          lastV = v(vel.x, vel.y, vel.z)
        end)
        keys(); local e = run(1)
        runs = runs + 1; sum = sum + least
        if least < 0.7 then high = high + 1 end
        if least < 0.3 then over = over + 1 end
        if e.up < 0.5 then stay = stay + 1 end
        T.log("FC wall %d deg %d m/s, %s: knock %.0f, least up %.2f, %d frames under 0.7, %.2f at the end, %.1f m/s", deg, speed, w[1], knock, least, up7, e.up, e.speed)
      end
    end
  end
  T.log("FC wall: %d runs, least up %.2f on average, under 0.7 in %d, under 0.3 in %d, not on its wheels at the end %d", runs, sum / runs, high, over, stay)
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.feelcheck = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
        c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
        c.bustTime, c.starEvery, c.boomOwn = 1e9, 1e9, false
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          run(1.5)
          for word in (os.getenv("MODTOWN_TEST_TO") or "trace"):gmatch("[^+]+") do
            local args = {}
            for a in word:gmatch("[^:]+") do args[#args + 1] = a end
            local fn = MODE[table.remove(args, 1)]
            if fn then fn(table.unpack(args)) else T.log("RESULT FAIL no mode '%s'", word) end
          end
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
  scenarios.feelcheck.noTraffic = true
end

return F
