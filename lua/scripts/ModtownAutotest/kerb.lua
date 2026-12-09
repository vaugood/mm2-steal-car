-- Modtown Madness 2 autotest: driving into a kerb (traffic-feel branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   kerb_hit [to=<car>[+<car>..][@<speeds>:<angles>]]
--       Finds a straight kerb near the city's open road (a low step: a
--       horizontal ray 7 cm above the road hits a near-vertical face that a
--       ray 60 cm up doesn't, 5-50 cm high, the same 4 and 8 m to each side,
--       with 10 m+ of open pavement behind it at every trial angle). For
--       each car in turn (default vpbullet+va_taxi_f+va_compact_s+va_bus_f;
--       the start car, vpbullet, is the stock control; others are rebuilt
--       with Player:ReInit as a stolen traffic car is) and each speed
--       (default 10,20,30 m/s): first a control trial along the road (no
--       kerb), then one per angle (default 15,30,45 degrees between the
--       car's heading and the kerb line). Each: the car is placed on the
--       road, settles, real UP is held, its velocity is set along the road
--       for 1 s (so wheels and gearbox catch up), then it is turned towards
--       the kerb and pushed until 0.1 s before its front corner reaches the
--       kerb point; then the physics is left alone. `KERB` line per trial:
--       speed +0.35 s and +0.6 s after the release as a % of the control's
--       at the same moment, the largest drop within 0.1 s, the speed
--       towards the kerb, how far the centre got past the kerb line at
--       +0.9 s: `climbed` (0.5 m+), `BLOCKED (wall)` (didn't, and kept
--       under 50 %) or `did not climb`. `KERB summary` per car. No verdict:
--       compare the cars (and tools/make-traffic-tuning.ps1 -KeepBounds,
--       the old bounds, as the control). Shots `kerb_<car>_<v>_<a>`.
--
-- The same spot, kerb point and run-up are used for every car, so the
-- stock car is the control for the traffic cars.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a) return math.sqrt(a.x * a.x + a.z * a.z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function groundAt(p, up, down)
  local hit = PHYS:Collide(v(p.x, p.y + (up or 3), p.z), v(p.x, p.y - (down or 6), p.z))
  return hit and hit.Point.y or nil
end

local function ray(a, dir, len)
  local hit = PHYS:Collide(a, a + dir * len)
  if not hit then return nil end
  return hit.NormalizedDistance * len, hit
end

-------------------------------------------------------------------------------
-- finding a kerb
-------------------------------------------------------------------------------
-- A kerb seen from `o` (on the road) along `dir`: the point on its face,
-- the face normal (flat, towards the road), its height.
local kerbDebug = false
local function kerbAlong(o, g, dir)
  local d1, h1 = ray(v(o.x, g + 0.07, o.z), dir, 25)
  local d2 = ray(v(o.x, g + 0.6, o.z), dir, 25)
  if kerbDebug then
    T.log("KERB ray (%.2f, %.2f): low %s n %s | high %s", dir.x, dir.z, tostring(d1 and string.format("%.2f", d1)),
          h1 and T.vecStr(h1.Normal) or "-", tostring(d2 and string.format("%.2f", d2)))
  end
  if not d1 or math.abs(h1.Normal.y) > 0.5 then return nil end
  if d2 and d2 < d1 + 1.5 then return nil end  -- a wall, not a step
  local n = v(h1.Normal.x, 0, h1.Normal.z)
  local nl = flat(n)
  if nl < 0.5 then return nil end
  n = n * (1 / nl)
  if dot(n, dir) > -0.5 then return nil end     -- glancing: look straight at it instead
  local p = h1.Point
  local road = groundAt(p + n * 0.5, 1, 2)
  local top = groundAt(p - n * 0.6, 2, 2)
  if not road or not top then return nil end
  local h = top - road
  if h < 0.05 or h > 0.5 then return nil end
  return { p = v(p.x, road, p.z), n = n, h = h, d = d1, road = road, top = top }
end

local function kerbFrom(o)
  local g = groundAt(o, 3, 10) or o.y
  local best = nil
  for i = 0, 35 do
    local a = i * math.pi / 18
    local dir = v(math.sin(a), 0, math.cos(a))
    local k = kerbAlong(o, g, dir)
    if k then
      -- look at it square on, and check it runs straight 8 m each way
      local sq = kerbAlong(o, g, k.n * -1)
      if sq then
        local kdir = v(sq.n.z, 0, -sq.n.x)
        local ok = true
        for _, s in ipairs({ -8, -4, 4, 8 }) do
          local o2 = o + kdir * s
          local g2 = groundAt(o2, 3, 10) or g
          local k2 = kerbAlong(o2, g2, sq.n * -1)
          if not k2 or math.abs(k2.d - sq.d) > 0.3 or math.abs(k2.h - sq.h) > 0.08 then ok = false end
        end
        if ok and (not best or sq.d < best.d) then sq.k = kdir; best = sq end
      end
    end
  end
  return best
end

-- room on the pavement past kerb point `p` for a car heading `d`
local function pavementClear(kb, p, d)
  return ray(p - kb.n * 0.3 + v(0, kb.h + 0.6, 0), d, 20) or 20
end

local function headingFor(kb, a)
  local th = math.rad(a)
  return kb.n * -math.sin(th) + kb.k * math.cos(th)
end

-- the nearest straight kerb with 10 m+ of open pavement behind it at every
-- trial angle: from the start, then from points up to 80 m off along the
-- four axes (the sf start is in a junction)
local function findKerb(o, angles)
  for s = 0, 80, 10 do
    for _, d in ipairs({ v(0, 0, 1), v(0, 0, -1), v(1, 0, 0), v(-1, 0, 0) }) do
      local o2 = o + d * s
      if s == 0 or not PHYS:Collide(v(o.x, o.y + 1, o.z), v(o2.x, o.y + 1, o2.z)) then
        local kb = kerbFrom(v(o2.x, o.y, o2.z))
        if kb then
          local ok = true
          for _, a in ipairs(angles) do
            local hd = headingFor(kb, a)
            for _, off in ipairs({ -3, 0, 3 }) do
              if pavementClear(kb, kb.p + kb.k * off, hd) < 10 then ok = false end
            end
          end
          if ok then kb.from = o2; return kb end
        end
      end
      if s == 0 then break end
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- trials
-------------------------------------------------------------------------------
local K  -- run state

local function carGeometry(name)
  local car = Player.Car
  local sim = car.CarSim
  local s = sim.Size
  local m = car:GetICS():GetMatrix()
  local o = m:GetRow(3)
  local parts = {}
  for i = 0, 3 do
    local w = sim:GetWheel(i)
    local p = w:GetPosition() - o
    parts[#parts + 1] = string.format("w%d r %.3f at (%.2f, %.2f, %.2f) ext %.2f lim %.2f",
      i, w.Radius, dot(p, m:GetRow(0)), dot(p, m:GetRow(1)), dot(p, m:GetRow(2)), w.SuspensionExtent, w.SuspensionLimit)
  end
  local cg = sim.CenterOfGravity
  T.log("KERB car %s: size (%.2f, %.2f, %.2f) mass %.0f cg (%.2f, %.2f, %.2f) | %s", name, s.x, s.y, s.z,
        sim.Mass, cg.x, cg.y, cg.z, table.concat(parts, " | "))
end

local function parseList(s, default)
  if not s or s == "" then return default end
  local out = {}
  for x in s:gmatch("[^,]+") do out[#out + 1] = tonumber(x) end
  return out
end

local function setup()
  local spec = to()
  local carsPart, trialPart = spec:match("^([^@]*)@?(.*)$")
  local cars = {}
  for c in (carsPart or ""):gmatch("[^+]+") do cars[#cars + 1] = c end
  if #cars == 0 then cars = { "vpbullet", "va_taxi_f", "va_compact_s", "va_bus_f" } end
  local sp, an = (trialPart or ""):match("^([^:]*):?(.*)$")
  K = { cars = cars, speeds = parseList(sp, { 10, 20, 30 }), angles = parseList(an, { 15, 30, 45 }),
        ci = 0, trials = {}, results = {} }
  for _, s in ipairs(K.speeds) do
    K.trials[#K.trials + 1] = { v = s, a = 0 }  -- the control: along the road
    for _, a in ipairs(K.angles) do K.trials[#K.trials + 1] = { v = s, a = a } end
  end
end

-- the car's rough half extents (width, length), from its wheels: after
-- Player:ReInit, CarSim.Size is still the previous car's (see
-- docs/lua-api-notes.md, "Player car and car swapping")
local function halfSize()
  local sim = Player.Car.CarSim
  local m = Player.Car:GetICS():GetMatrix()
  local o = m:GetRow(3)
  local hw, hl = 0, 0
  for i = 0, 3 do
    local w = sim:GetWheel(i)
    local p = w:GetPosition() - o
    hw = math.max(hw, math.abs(dot(p, m:GetRow(0))) + 0.25)
    hl = math.max(hl, math.abs(dot(p, m:GetRow(2))) + w.Radius + 0.6)
  end
  return hw, hl
end

local function startCar(T)
  K.ci = K.ci + 1
  local name = K.cars[K.ci]
  if not name then return false end
  local cur = tostring(Player.Car.CarDamage.Name)
  if name ~= cur then
    T.reinit(name, true)
  end
  K.car, K.ti, K.carResults, K.control = name, 0, {}, {}
  return true
end

local RUN = 1.0  -- s of run-up along the road (wheels and gearbox catch up)

local function placeFor(trial)
  local kb = K.kerb
  local th = math.rad(trial.a)
  local d = headingFor(kb, trial.a)   -- heading after the turn: towards the kerb at `a` to its line
  local hw, hl = halfSize()
  local turn
  local reach, gap = 0, 0
  if trial.a > 0 then
    -- the nearest front corner: `reach` towards the kerb from the centre
    reach = hl * math.sin(th) + hw * math.cos(th)
    gap = trial.v * math.sin(th) * 0.25          -- 0.25 s from the turn to the kerb
    local perp = reach + gap
    -- turn where the corner then meets the kerb at the kerb point
    turn = kb.p + kb.n * perp - kb.k * (gap / math.tan(th) + hl * math.cos(th) - hw * math.sin(th))
  else
    turn = kb.p + kb.n * (hw + 2.5)              -- the control: along the road, no kerb
  end
  local start = turn - kb.k * (trial.v * RUN)
  local g = groundAt(v(start.x, kb.road + 1, start.z), 2, 4) or kb.road
  local pos = v(start.x, g + 0.35, start.z)
  local blocked = ray(v(start.x, kb.road + 0.6, start.z), kb.k, trial.v * RUN + 2)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = pos
  Player.Car:Reset()  -- (puts the physics there, clears damage)
  sim.ResetPosition = keep
  Player.Car:GetICS():SetMatrix(carMatrix(pos, kb.k))
  Player.Car:GetICS().Velocity = v(0, 0, 0)
  pcall(function() Player.Car:ClearDamage() end)
  return { d = d, reach = reach, turn = turn, runBlocked = blocked }
end

local function perpOf(p)  -- the car centre's distance from the kerb line (> 0: road side)
  return dot(p - K.kerb.p, K.kerb.n)
end

local function speedAt(t, dt)
  for _, e in ipairs(t.samples) do if e.t >= t.release + dt then return e.v, e end end
  local last = t.samples[#t.samples]
  return last.v, last
end

local function finishTrial(T, t)
  local v35, e35 = speedAt(t, 0.35)
  local v60 = speedAt(t, 0.6)
  local _, e90 = speedAt(t, 0.9)
  local drop = 0  -- the largest drop within 0.1 s
  local s = t.samples
  for i, e in ipairs(s) do
    for j = i + 1, #s do
      if s[j].t - e.t > 0.1 then break end
      drop = math.max(drop, e.v - s[j].v)
    end
  end
  local r = { car = K.car, v = t.v, a = t.a, v35 = v35, v60 = v60, drop = drop, past = -e90.perp,
              towards = e35.towards }
  if t.a == 0 then
    K.control[t.v] = r
    T.log("KERB %s %2d m/s control (along the road, no kerb): +0.35 s %.1f m/s | +0.6 s %.1f m/s%s",
          K.car, t.v, v35, v60, t.runBlocked and string.format(" | run-up blocked at %.1f m", t.runBlocked) or "")
    return
  end
  local c = K.control[t.v]
  r.kept35 = c and 100 * v35 / math.max(0.1, c.v35) or 100 * v35 / t.v
  r.kept60 = c and 100 * v60 / math.max(0.1, c.v60) or 100 * v60 / t.v
  r.climbed = r.past > 0.5
  r.blocked = not r.climbed and r.kept35 < 50
  table.insert(K.carResults, r)
  table.insert(K.results, r)
  T.log("KERB %s %2d m/s %2d deg: +0.35 s %.1f m/s (%.0f%% of the control) | +0.6 s %.1f (%.0f%%) | biggest 0.1 s drop %.1f m/s | towards the kerb +0.35 s %.1f m/s | centre %.2f m past the kerb at +0.9 s | %s%s",
        K.car, t.v, t.a, v35, r.kept35, v60, r.kept60, drop, e35.towards, r.past,
        r.climbed and "climbed" or (r.blocked and "BLOCKED (wall)" or "did not climb"),
        t.runBlocked and string.format(" | run-up blocked at %.1f m", t.runBlocked) or "")
end

local function trialTick(T, now)
  local t = K.trial
  local ics = Player.Car:GetICS()
  local p = ics:GetPosition()
  local vel = ics.Velocity
  if t.phase == "settle" then
    if now - t.t0 > 1.2 then
      T.log("KEYS down UP")
      t.phase, t.t1 = "keys", now
    end
  elseif t.phase == "keys" then
    if now - t.t1 > 0.4 then t.phase, t.t2 = "run", now end
  elseif t.phase == "run" then
    -- along the road at the trial speed, then turn towards the kerb
    ics.Velocity = K.kerb.k * t.v + v(0, vel.y, 0)
    if dot(p - t.turn, K.kerb.k) >= 0 or now - t.t2 > RUN + 1.5 then
      if t.a > 0 then
        ics:SetMatrix(carMatrix(v(p.x, p.y, p.z), t.d))
        ics.AngVelocity = v(0, 0, 0)
      end
      t.phase, t.t4 = "push", now
    end
  elseif t.phase == "push" then
    ics.Velocity = t.d * t.v + v(0, vel.y, 0)
    -- release 0.1 s before the corner reaches the kerb (the control: 0.15 s on)
    local done
    if t.a > 0 then done = perpOf(p) - t.reach <= t.v * math.sin(math.rad(t.a)) * 0.1
    else done = now - t.t4 >= 0.15 end
    if done or now - t.t4 > 1.0 then
      t.phase, t.release = "free", now
      t.samples = {}
    end
  elseif t.phase == "free" then
    local sp = math.sqrt(vel.x * vel.x + vel.z * vel.z)
    local towards = -dot(v(vel.x, 0, vel.z), K.kerb.n)
    table.insert(t.samples, { t = now, v = sp, y = p.y, perp = perpOf(p), towards = towards })
    if not t.shot and now - t.release > 0.3 and t.a > 0 then
      t.shot = true
      T.log("SHOT kerb_%s_%d_%d", K.car, t.v, t.a)
    end
    if now - t.release > 1.0 then
      T.log("KEYS up UP")
      finishTrial(T, t)
      t.phase, t.t3 = "after", now
    end
  elseif t.phase == "after" then
    if now - t.t3 > 0.4 then K.trial = nil end
  end
  -- film from the road side, square on to the kerb point
  if K.film then
    local c = K.kerb.p
    H.aimFreecam(c + K.kerb.n * 14 + v(0, 4, 0) - K.kerb.k * 2, c + v(0, 0.5, 0))
  end
end

local function summary(T)
  local n, kept, climbed, walls = 0, 0, 0, 0
  for _, r in ipairs(K.carResults) do
    n = n + 1
    kept = kept + r.kept35
    if r.climbed then climbed = climbed + 1 end
    if r.blocked then walls = walls + 1 end
  end
  T.log("KERB summary %s: %d trials, speed kept at +0.35 s %.0f%% of the control on average, climbed %d, blocked like a wall %d",
        K.car, n, kept / math.max(1, n), climbed, walls)
end

local function kerbTick(T, frame)
  if not K or K.done then return end
  local now = os.clock()
  if K.phase == "find" then
    local o = T.carPos()
    local kb = findKerb(o, K.angles)
    if not kb then
      kerbDebug = true
      kerbFrom(o)
      T.log("RESULT FAIL kerb_hit: no straight kerb found from %s", T.vecStr(o))
      K.done = true; T.quit(); return
    end
    K.kerb = kb
    T.log("KERB found: point %s, face normal (%.2f, %.2f), height %.2f m (road %.2f, pavement %.2f), %.1f m from the start",
          T.vecStr(kb.p), kb.n.x, kb.n.z, kb.h, kb.road, kb.top, kb.d)
    for _, a in ipairs(K.angles) do
      T.log("KERB pavement clear past the kerb point at %d deg: %.1f m", a, pavementClear(kb, kb.p, headingFor(kb, a)))
    end
    K.phase = "car"
    K.film = true
  elseif K.phase == "car" then
    if not startCar(T) then
      K.phase = "end"; K.tEnd = now
      return
    end
    K.phase, K.tCar = "geom", now
  elseif K.phase == "geom" then
    if now - K.tCar > 0.5 then
      carGeometry(K.car)
      K.phase = "trials"
    end
  elseif K.phase == "trials" then
    if not K.trial then
      K.ti = K.ti + 1
      local tr = K.trials[K.ti]
      if not tr then
        summary(T)
        K.phase = "car"
        return
      end
      local pl = placeFor(tr)
      K.trial = { v = tr.v, a = tr.a, d = pl.d, reach = pl.reach, turn = pl.turn, runBlocked = pl.runBlocked,
                  phase = "settle", t0 = now }
    else
      trialTick(T, now)
    end
  elseif K.phase == "end" then
    if now - K.tEnd > 1.0 then K.done = true; T.quit() end
  end
end

local function kerbHit()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        setup()
        T.log("kerb_hit: cars %s, speeds %s m/s, angles %s deg", table.concat(K.cars, ", "),
              table.concat(K.speeds, ","), table.concat(K.angles, ","))
        -- no wanted level from speeding about
        pcall(function() H.modCfg.wantedStars = false end)
      end },
    { at = 90, run = function(T) K.phase = "find" end },
    { from = 90, to = 1e9, each = function(T, frame) kerbTick(T, frame) end },
    { at = 60 * 600, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.kerb_hit = kerbHit()
end

return F
