-- Modtown Madness 2 autotest: crash dents (dents branch). From main.lua.
--
--   dents [to=<mode>+<mode>...] [car=<name>] [cfg=dents:false]
--     The car is put in front of a flat wall, given the speed it needs and
--     driven into it with real keys held; then it is put back on the same
--     spot and photographed from the same angles, close up.
--       front10 front20 front30   head-on at about that many m/s
--       side       sliding sideways into it at 12 m/s
--                  (its speed is set and it is held just off the ground; no key slides a car)
--       rear       backing into it at 12 m/s (real DOWN)
--       side20 rear20  the same at 20 m/s
--       many       five hits at 15 m/s, a picture after each
--       lamps      hit at both ends at 20 m/s, brake lights on
--       repair     vehCar:ClearDamage (what the garage does): no dents, as before
--       reset      vehCar:Reset the same
--       swap       another car (as when you steal one) after a hit, and back
--       chase      the game's own chase, near and first-person cameras after a hit
--       traffic    into three moving traffic cars from behind, 18 m/s faster (no FAIL)
--       angles     eight headings into the wall, undented each time
--       chain      25 hits, any heading and speed, pictures after 5, 10 and 25; then steering locks
--       pov        a crash seen from each of the game's cameras: they must all dent
--       level      (alone in the list) a crash, the level ended and loaded again, twice (the other city in between)
--       fps        frame times over 5 s, dented and repaired
--     Default: front10+front20+front30+side+rear+many+repair+fps.
--     Every mode starts undented. RESULT FAIL when hits leave no dents (or do
--     with cfg=dents:false), or a repair leaves some. Whether it looks right
--     is for the pictures: SHOT dt_<mode>_<view>.

local D = {}
local T, H, co
local ground0, W -- W: the wall: { at, n, y }
local fails = 0

local function v(x, y, z) return Vector3(x, y, z) end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function on() return H.modCfg.dents == true end
local function have() return type(vehCarDents) == "table" end
local function hits() return have() and vehCarDents.GetHits() or 0 end
local function key(k, down) T.log("KEYS %s %s", down and "down" or "up", k) end

local function noise()
  local c = H.modCfg
  c.carJobs, c.taxiFares, c.deliveries, c.getaways, c.streetlife, c.contacts = false, false, false, false, false, false
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery = 1e9, 1e9
end

-- a flat wall with RUN m of level, empty ground straight in front of it
local RUN = 24
local function level(p, y)
  local g = PHYS:Collide(v(p.x, y + 1.5, p.z), v(p.x, y - 1.5, p.z))
  return g and g.Normal.y > 0.985 and math.abs(g.Point.y - y) < 0.35 and g.Point.y or nil
end
local function good(at, n, y)
  local s = v(n.z, 0, -n.x)
  for a = -4, 4, 1 do
    for _, h in ipairs({ 0.4, 1.0, 1.8 }) do
      local o = v(at.x, y + h, at.z) + n * 2 + s * a
      local hit = PHYS:Collide(o, o - n * 3)
      if not hit or math.abs(hit.NormalizedDistance * 3 - 2) > 0.12 then return false end
    end
  end
  for a = -4, 4, 2 do
    local o = v(at.x, y + 0.7, at.z) + s * a
    if PHYS:Collide(o + n * RUN, o + n * 0.3) or PHYS:Collide(o + n * 0.3, o + n * RUN) then return false end
    for k = 1, RUN, 2 do if not level(at + n * k + s * a, y) then return false end end
  end
  return true
end
local function findWall()
  local p0 = T.carPos()
  local tried = 0
  for r = 0, 45 do
    for i = 0, math.max(0, r * 6 - 1) do
      local a = i / math.max(1, r * 6) * 2 * math.pi
      local p = p0 + v(math.cos(a) * r * 14, 0, math.sin(a) * r * 14)
      local g = PHYS:Collide(v(p.x, p0.y + 25, p.z), v(p.x, p0.y - 25, p.z))
      if g and g.Normal.y > 0.985 then
        local y = g.Point.y
        for k = 0, 15 do
          local d = v(math.cos(k * math.pi / 8), 0, math.sin(k * math.pi / 8))
          local o = v(p.x, y + 0.7, p.z)
          local h = PHYS:Collide(o, o + d * 30)
          if h and math.abs(h.Normal.y) < 0.05 then
            local n = v(h.Normal.x, 0, h.Normal.z)
            tried = tried + 1
            if n.x * d.x + n.z * d.z < 0 and good(h.Point, n, y) then
              W = { at = v(h.Point.x, y, h.Point.z), n = n, y = y }
              T.log("wall at %s normal %s after %d tries, %.0f m off", T.vecStr(W.at), T.vecStr(n), tried, r * 14)
              return true
            end
          end
          if tried % 20 == 19 then tried = tried + 1; coroutine.yield() end
        end
      end
    end
  end
  return false
end

-- the car `d` m from the wall (its middle), nose along `f`
local function put(d, f, up)
  local g = level(W.at + W.n * d, W.y) or W.y
  local back = v(-f.x, 0, -f.z)
  local p = W.at + W.n * d
  Player.Car:GetICS():SetMatrix(Matrix34(back.z, 0, -back.x, 0, 1, 0, back.x, 0, back.z, p.x, g + 0.7 + (up or 0), p.z))
  local ics = Player.Car:GetICS()
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
end
local function toWall() return W.n * -1.0 end
local function along() return v(W.n.z, 0, -W.n.x) end

-- camera round the car: right, up, ahead of its middle, in its own axes; looks at `at` (same)
local VIEWS = {
  front = { { 1.9, 1.5, 4.0 }, { 0, 0.5, 0.8 } },
  nose = { { 0.2, 1.1, 4.4 }, { 0, 0.45, 1.5 } },
  flank = { { 4.2, 1.1, 0.4 }, { 0, 0.5, 0.4 } },
  left = { { -3.6, 1.5, 1.6 }, { 0, 0.5, 0 } },
  side = { { -4.0, 1.2, -1.2 }, { 0, 0.5, 0 } },
  tail = { { 1.9, 1.5, -4.0 }, { 0, 0.5, -0.8 } },
  top = { { 0.3, 4.6, 2.2 }, { 0, 0.3, 0.9 } },
  frontl = { { -1.9, 1.5, 4.0 }, { 0, 0.5, 0.8 } },
  taill = { { -1.9, 1.5, -4.0 }, { 0, 0.5, -0.8 } },
  far = { { 9, 4, 34 }, { 0, 0.5, 0 } },
}
local scale = 1
local function look(name)
  local m = Player.Car.Instance:GetMatrix()
  local r, u, f, p = m:GetRow(0), m:GetRow(1), m:GetRow(2) * -1.0, m:GetRow(3)
  local function at(q, k) return p + r * (q[1] * k) + u * (q[2] * k) + f * (q[3] * k) end
  local V = VIEWS[name]
  local c, t = at(V[1], name == "far" and 1 or scale), at(V[2], scale)
  -- (Player.XCam: the free camera stays 10 m up; docs/lua-api-notes.md, "Camera")
  local cam = Player.XCam
  if not Player.CamView:IsCurrentCamera(cam) then Player.CamView:SetCam(cam) end
  T.setCamTarget(cam, t)
  local flat = math.sqrt((c.x - t.x) ^ 2 + (c.z - t.z) ^ 2)
  cam.Azimuth, cam.Incline, cam.Height = math.atan(c.x - t.x, c.z - t.z), math.atan(c.y - t.y, flat), 0
  cam.Distance = math.sqrt(flat * flat + (c.y - t.y) ^ 2)
end
-- (the free camera wants aiming every frame)
local function hold(name, s) local t = os.clock(); while os.clock() - t < s do look(name); coroutine.yield() end end
local function shots(tag, views)
  tag = tag:gsub("-", "m")  -- (a picture's name takes no minus)
  put(14, along()); wait(1.6)
  for _, n in ipairs(views) do
    hold(n, 0.5)
    T.log("SHOT dt_%s_%s", tag, n); hold(n, 0.45)
  end
end
local function repair() Player.Car:ClearDamage(); wait(0.1) end

local function note(what)
  local d = Player.Car.CarDamage
  if have() then
    T.log("RESULT %s: %d dents, last %.1f m/s %.3f m, hit %.3f ms (longest %.3f), paint %.3f ms, copies %d in %.3f ms, %d vertices, damage %.0f %%", what, hits(),
      vehCarDents.GetStrength(), vehCarDents.GetDepth(), vehCarDents.GetHitMs(), vehCarDents.GetMaxHitMs(), vehCarDents.GetPaintMs(), vehCarDents.GetCopies(),
      vehCarDents.GetBuildMs(), vehCarDents.GetVertices(), 100 * d.DamageAmount / d.MaxDamage)
  end
end

-- nobody else's car within `r` m of the run up to the wall (8 s at most)
local function clear(r)
  local t0 = os.clock()
  while os.clock() - t0 < 8 do
    local free = true
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and amb.Instance.Flags ~= 0 then
        local p = amb:GetMatrix():GetRow(3)
        for d = 2, 18, 4 do if p:Dist(W.at + W.n * d) < r then free = false end end
      end
    end
    if free then return end
    coroutine.yield()
  end
  T.log("traffic still in the way")
end

-- into the wall: nose along `f`, moving at `speed`, `k` held
local crashCam -- nil: the near one
local function crash(speed, f, k, tag)
  local size = Player.Car.CarSim.Size
  local half = (math.abs(f.x * W.n.x + f.z * W.n.z) > 0.5 and size.z or size.x) / 2
  put(half + 3 + speed * 0.45, f)
  local fly = tag:sub(1, 4) == "side"  -- (sideways its tyres and the kerb stop it: over them)
  Player.CamView:SetCam(crashCam or Player.NearCam)
  wait(0.7); clear(7)
  if fly then put(half + 3 + speed * 0.45, f, -0.35) end
  if k then key(k, true) end
  wait(0.15)
  Player.Car:GetICS().Velocity = W.n * -speed
  local t, top, last = os.clock(), 0, 0
  while os.clock() - t < 3 do
    -- (the standing wheels hold it back: kept at the speed up to 1.5 m before the wall)
    local q = T.carPos() - W.at
    if q.x * W.n.x + q.z * W.n.z > half + 1.5 then
      local now = Player.Car:GetICS().Velocity
      Player.Car:GetICS().Velocity = v(-W.n.x * speed, fly and 0 or now.y, -W.n.z * speed)
      Player.Car:GetICS().AngVelocity = v(0, 0, 0)
    end
    coroutine.yield()
    local s = T.carSpeed()
    if last - s > 3 then break end
    last = s; top = math.max(top, s)
  end
  T.log("%s: hit the wall at %.1f m/s (%s)", tag, last, last - T.carSpeed() > 3 and "stopped dead" or "no stop seen")
  wait(0.25)
  if k then key(k, false) end
  wait(0.8)
  note(tag)
  return last
end
local function dented(tag, before)
  if on() then ok(hits() > (before or 0), "%s: %d dents", tag, hits()) else ok(hits() == 0, "%s: dents off, none", tag) end
end

local MODE = {}
for _, s in ipairs({ 10, 20, 30 }) do
  MODE["front" .. s] = function()
    shots("before" .. s, { "front", "nose", "flank" })
    crash(s, toWall(), "UP", "front" .. s); dented("front" .. s)
    shots("front" .. s, { "front", "nose", "flank", "left", "top" })
  end
end
function MODE.side()
  shots("beforeside", { "left", "side" })
  crash(12, along(), nil, "side"); dented("side")
  shots("side", { "left", "side", "top" })
end
function MODE.side20()
  crash(20, along(), nil, "side20"); dented("side20")
  shots("side20", { "left", "side", "top" })
end
function MODE.rear()
  shots("beforerear", { "tail" })
  crash(12, W.n, "DOWN", "rear"); dented("rear")
  shots("rear", { "tail", "flank" })
end
function MODE.rear20()
  crash(20, W.n, "DOWN", "rear20"); dented("rear20")
  shots("rear20", { "tail", "flank" })
end
-- the lamps on a dented car: brake lights with the real hand brake held (night: headlights too)
function MODE.lamps()
  crash(20, W.n, "DOWN", "lamps rear"); crash(20, toWall(), "UP", "lamps front"); dented("lamps")
  put(14, along()); wait(1.6)
  key("SPACE", true)
  for _, n in ipairs({ "tail", "taill", "front", "nose" }) do hold(n, 0.5); T.log("SHOT dt_lamps_%s", n); hold(n, 0.45) end
  key("SPACE", false)
end
function MODE.many()
  for i = 1, 5 do
    local n = hits()
    crash(15, toWall(), "UP", "many" .. i); if i == 1 then dented("many" .. i, n) end
    shots("many" .. i, i == 5 and { "front", "nose", "flank", "left", "top" } or { "front" })
  end
end
function MODE.repair()
  crash(20, toWall(), "UP", "repair"); dented("repair")
  Player.Car:ClearDamage(); wait(0.2)
  ok(hits() == 0, "repaired: %d dents", hits())
  shots("repaired", { "front", "nose", "flank" })
end
function MODE.reset()
  crash(20, toWall(), "UP", "reset"); dented("reset")
  Player.Car:Reset(); wait(0.5)
  ok(hits() == 0, "reset: %d dents", hits())
  shots("reset", { "front" })
end
function MODE.swap()
  local was = tostring(Player.Car.CarDamage.Name)
  crash(20, toWall(), "UP", "swap"); dented("swap")
  local other = was == "vpbullet" and "vpford" or "vpbullet"
  for i, name in ipairs({ other, was, other, was }) do
    put(14, along()); wait(0.8)
    H.onfootApi().jobs.missions.spareCar(name)
    local t0 = os.clock()
    while tostring(Player.Car.CarDamage.Name) ~= name and os.clock() - t0 < 3 do coroutine.yield() end
    -- (at once: traffic may run into it where it stands)
    ok(tostring(Player.Car.CarDamage.Name) == name and hits() == 0, "swap %d: in a '%s', %d dents, %d copies", i, tostring(Player.Car.CarDamage.Name), hits(),
      have() and vehCarDents.GetCopies() or 0)
    wait(1.5)
    if i <= 2 then shots("swap" .. i, { "front" }) end
    crash(20, toWall(), "UP", "swap" .. i); dented("swap" .. i)
    if i <= 2 then shots("swaphit" .. i, { "front" }) end
  end
end
function MODE.chase()
  crash(25, toWall(), "UP", "chase"); dented("chase")
  shots("chase", { "far" })
  for _, c in ipairs({ "NearCam", "FarCam", "DashCam", "PovCam", "HoodCam" }) do
    local there, cam = pcall(function() return Player[c] end)
    if there and cam then
      Player.CamView:SetCam(cam); wait(1.0); T.log("SHOT dt_cam_%s", c); wait(0.45)
    else T.log("no camera %s", c) end
  end
  -- the game's own: real C through them
  Player.CamView:SetCam(Player.NearCam); wait(0.5)
  for i = 1, 4 do T.log("KEYS tap C"); wait(1.0); T.log("SHOT dt_key_%d", i); wait(0.45) end
end
-- `deg` off straight at the wall
local function turned(deg)
  local a, w = math.rad(deg), toWall()
  return v(w.x * math.cos(a) + w.z * math.sin(a), 0, -w.x * math.sin(a) + w.z * math.cos(a))
end
-- the end and the side that met the wall
local function hitSide(a)
  local f, w = turned(a), toWall()
  local right = -f.z * w.x + f.x * w.z > 0
  return { (math.abs(a) < 90 and "front" or "tail") .. (right and "" or "l"), right and "flank" or "left" }
end
function MODE.angles()
  for _, a in ipairs({ 20, -20, 45, -45, 70, -110, 135, 160 }) do
    repair()
    crash(18, turned(a), math.abs(a) < 90 and "UP" or "DOWN", "angle" .. a); dented("angle" .. a)
    shots("angle" .. a, hitSide(a))
  end
end
function MODE.chain()
  H.modCfg.boom = false  -- (a wreck burns, blows up and leaves you on foot)
  local seed = 7
  local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
  for i = 1, 25 do
    local a = rnd() < 0.6 and (rnd() - 0.5) * 90 or rnd() * 360
    if Player.Car.CarDamage.DamageAmount > 0.8 * Player.Car.CarDamage.MaxDamage then Player.Car.CarDamage.DamageAmount = 0 end  -- (dents stay)
    crash(8 + rnd() * 22, turned(a), math.cos(math.rad(a)) > 0 and "UP" or "DOWN", string.format("chain%d (%.0f deg)", i, a))
    if i == 5 or i == 10 or i == 25 then shots("chain" .. i, { "front", "nose", "flank", "left", "side", "tail", "top" }) end
  end
  dented("chain")
  for _, k in ipairs({ "LEFT", "RIGHT" }) do
    put(14, along()); wait(1.0); key(k, true); hold("front", 1.2); T.log("SHOT dt_steer%s_front", k); hold("front", 0.45)
    hold("flank", 0.4); T.log("SHOT dt_steer%s_flank", k); hold("flank", 0.45); key(k, false)
  end
end
function MODE.pov()
  for _, c in ipairs({ "NearCam", "FarCam", "DashCam", "PovCam", "HoodCam" }) do
    local there, cam = pcall(function() return Player[c] end)
    if there and cam then
      repair(); crashCam = cam
      crash(20, toWall(), "UP", "pov " .. c); dented("pov " .. c)
      T.log("SHOT dt_pov_%s", c); wait(0.45)
    end
  end
  crashCam = nil
end
local FLAG = "modtown_dents_level.txt"
function MODE.level()
  local f = io.open(FLAG); local n = f and tonumber(f:read("*l")) or 0; if f then f:close() end
  ok(hits() == 0, "level %d (%s) starts clean: %d dents", n, tostring(MMSTATE.CityName), hits())
  crash(20, toWall(), "UP", "level" .. n); dented("level" .. n)
  shots("level" .. n, { "front" })
  if n >= 2 then os.remove(FLAG); return end
  f = io.open(FLAG, "w"); f:write(n + 1, "\n"); f:close()
  T.log("ending level %d", n)
  Game:BeDone(); wait(120)
end
-- three moving traffic cars, driven into from behind 18 m/s faster than they go
function MODE.traffic()
  for n = 1, 3 do
    local best
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and amb.Instance.Flags ~= 0 and amb.State == 0 and amb.Speed > 3 then
        local m = amb:GetMatrix()
        local p, b = m:GetRow(3), m:GetRow(2)
        local q = v(p.x + b.x * 14, p.y, p.z + b.z * 14)
        local y = level(q, p.y)
        if math.abs(b.y) < 0.05 and y and not PHYS:Collide(v(q.x, y + 1, q.z), v(p.x, p.y + 1, p.z)) then
          local d = p:Dist(T.carPos())
          if not best or d < best.d then best = { i = i, amb = amb, d = d, q = v(q.x, y + 0.6, q.z), b = b } end
        end
      end
    end
    if not best then T.log("no traffic car to hit"); return end
    repair()
    local ics, b = Player.Car:GetICS(), best.b
    ics:SetMatrix(Matrix34(b.z, 0, -b.x, 0, 1, 0, b.x, 0, b.z, best.q.x, best.q.y, best.q.z))
    Player.CamView:SetCam(Player.NearCam)
    key("UP", true)
    local t0, last = os.clock(), 0
    while os.clock() - t0 < 7 do
      local c = best.amb:GetMatrix():GetRow(3) - T.carPos()
      if c.x * -b.x + c.z * -b.z > 7 then ics.Velocity = b * -(math.max(0, best.amb.Speed) + 18); ics.AngVelocity = v(0, 0, 0) end
      coroutine.yield()
      local s = T.carSpeed()
      if last - s > 2 then break end
      last = s
    end
    T.log("traffic %d: into #%d at %.1f m/s, %.1f after", n, best.i, last, T.carSpeed())
    wait(0.3); key("UP", false); wait(0.8)
    note("traffic" .. n)
    for _, view in ipairs({ "front", "nose" }) do hold(view, 0.5); T.log("SHOT dt_traffic%d_%s", n, view); hold(view, 0.45) end
  end
end
local function frames(what)
  put(14, along()); wait(1.0); hold("front", 0.5)
  local n, t0, last, worst = 0, os.clock(), os.clock(), 0
  while os.clock() - t0 < 5 do
    look("front"); coroutine.yield()
    local t = os.clock(); worst = math.max(worst, t - last); last = t; n = n + 1
  end
  local dt = os.clock() - t0
  T.log("RESULT fps %s: %.1f fps, %.2f ms a frame, longest %.1f ms", what, n / dt, 1000 * dt / n, worst * 1000)
end
function MODE.fps()
  crash(30, toWall(), "UP", "fps")
  frames("dented"); repair(); frames("repaired")
  crash(30, toWall(), "UP", "fps"); frames("dented again"); repair(); frames("repaired again")
end

function D.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.dents = {
    -- (a passing car got between the car and the wall)
    noTraffic = not (os.getenv("MODTOWN_TEST_TO") or ""):find("traffic"),
    { at = 30, run = function()
        noise()
        H.placeOnOpenRoad(T)
        co = coroutine.create(function()
          require("scripts/ModtownMadness/dents").apply(H.modCfg, T.log)
          if have() then vehCarDents.Debug = true end
          wait(1.5)
          if not findWall() then T.log("RESULT FAIL no wall"); return end
          local size = Player.Car.CarSim.Size
          scale = math.max(1, size.z / 4.6)
          T.log("car %s size %s, dents %s", tostring(Player.Car.CarDamage.Name), T.vecStr(size), tostring(on()))
          local list = os.getenv("MODTOWN_TEST_TO")
          if not list or list == "" then list = "front10+front20+front30+side+rear+many+repair+fps" end
          crash(12, along(), nil, "side: a parked car out of the way")
          for mode in list:gmatch("[^+]+") do
            T.log("---- %s", mode)
            repair()
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode); return end
            MODE[mode]()
          end
          T.log("RESULT %s dents: %d failed", fails == 0 and "ok" or "FAIL", fails)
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
end

return D
