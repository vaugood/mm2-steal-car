-- Modtown Madness 2: automated test runner
--
-- Does nothing unless the MODTOWN_TEST environment variable names a scenario
-- (tools\run.cmd -Test <name> sets it). Then:
--   1. in the main menu, it sets up a Cruise game and starts it;
--   2. in Cruise, it runs the scenario's steps, one per scheduled frame;
--   3. it writes every step to modtown_autotest.log (flushed per line, so the
--      log survives crashes and freezes) and quits the game when done.
--
-- Optional environment variables:
--   MODTOWN_TEST_CITY  city basename (default "sf")
--   MODTOWN_TEST_CAR   player car basename (default "vpbullet")
--   MODTOWN_TEST_MODE  game mode: cruise (default), blitz, checkpoint,
--                      circuit, crashcourse (run-batch mode=...)
--   MODTOWN_TEST_RACE  race number within that mode (default 0; race=...)

local M = {}

-- The autotest runs in every single-player mode (race scenarios: see
-- "game modes" below); the mod decides for itself where it runs.
M.info = {
  name = "Modtown Madness 2 : autotest",
  author = "Modtown Madness 2",
  context = {"menu", "cruise", "blitz", "checkpoint", "circuit", "crashcourse"},
}

local scenarioName = os.getenv("MODTOWN_TEST")
local CITY = os.getenv("MODTOWN_TEST_CITY") or "sf"
-- dents to=level (dents.lua): its second level is the other city
if os.getenv("MODTOWN_TEST") == "dents" then
  local f = io.open("modtown_dents_level.txt")
  if f then if f:read("*l") == "1" then CITY = CITY == "sf" and "london" or "sf" end; f:close() end
end
local CAR = os.getenv("MODTOWN_TEST_CAR") or "vpbullet"
-- the game mode to start (one table: this file is near Lua's 200-local limit)
local GM = {
  mode = string.lower(os.getenv("MODTOWN_TEST_MODE") or "cruise"),
  race = tonumber(os.getenv("MODTOWN_TEST_RACE") or "0") or 0,
  ids = { cruise = GAMEMODE_CRUISE, blitz = GAMEMODE_BLITZ, checkpoint = GAMEMODE_CHECKPOINT,
          circuit = GAMEMODE_CIRCUIT, crashcourse = GAMEMODE_CRASHCOURSE },
  FLAG = "modtown_race_flag.txt", -- race_mode: the game began (see onModLoaded)
  blitzTime = 180,                -- s; blitz time limit when the menu is skipped
  circuitLaps = 2,                -- a circuit's laps when the menu is skipped
}
-- parked_menu: "quit when the menu comes back" (the hook reloads Lua on the
-- way to the menu, so this survives in a file)
local MENU_FLAG = "modtown_menu_flag.txt"

-------------------------------------------------------------------------------
-- logging
-------------------------------------------------------------------------------
local logFile = nil
local function log(fmt, ...)
  local msg = string.format(fmt, ...)
  Display("[autotest] " .. msg)
  if logFile == nil then logFile = io.open("modtown_autotest.log", "a") end
  if logFile then
    logFile:write(os.date("%H:%M:%S "), string.format("%8.3f ", os.clock()), msg, "\n")
    logFile:flush()
  end
end

local function vecStr(v)
  if v == nil then return "nil" end
  return string.format("(%.2f, %.2f, %.2f)", v.x, v.y, v.z)
end

-------------------------------------------------------------------------------
-- shared helpers for scenarios
-------------------------------------------------------------------------------
local T = {}
T.log = log
T.vecStr = vecStr

function T.carPos()
  return Player.Car:GetICS():GetPosition()
end

-- A car's speed in m/s (default: the player's), from its physics velocity.
-- vehCarSim.Speed in Lua is mph (the hook binds GetSpeedMPH), so don't use it.
function T.carSpeed(car)
  local vel = (car or Player.Car):GetICS().Velocity
  return math.sqrt(vel.x * vel.x + vel.y * vel.y + vel.z * vel.z)
end

-- Points a camera's Target at `pos`. The camera keeps a pointer to the
-- matrix (camAppCS::Target), so it must be one that stays alive: a fresh
-- `Matrix34(...)` is freed when Lua collects it (docs/lua-api-notes.md,
-- "Camera"). T.camTargetMatrix lives as long as the Lua state.
function T.setCamTarget(cam, pos)
  if T.camTargetMatrix == nil then T.camTargetMatrix = Matrix34() end
  local m = T.camTargetMatrix
  m.m30, m.m31, m.m32 = pos.x, pos.y, pos.z
  cam.Target = m
end

function T.carState(label)
  local car = Player.Car
  log("%s: car '%s' ICS %s model %s vel %s visible %s",
      label, tostring(car.CarDamage.Name), vecStr(car:GetICS():GetPosition()),
      vecStr(car.Instance:GetMatrix():GetRow(3)), vecStr(car:GetICS().Velocity),
      tostring(car.Instance.Visible))
end

-- Unregisters the car's audio from the 3D sound manager before a rebuild.
-- mmPlayer::ReInit frees the old audio object without removing it from
-- Aud3DObjectManager, which then calls into freed memory on the next frame
-- (see docs/research-swap-crash.md). Aud3DObject:Reset() removes it, but
-- only when the object's 3D flag is set, hence Set3D(true) first.
function T.unregisterCarAudio()
  local container = Player.Car.Audio
  local active = container and container:GetActiveAudio()
  if active then
    active:Set3D(true)
    active:Reset()
    log("car audio unregistered (Set3D(true) + Reset)")
  else
    log("no active car audio to unregister")
  end
end

-- Wraps Player:ReInit with logging and position restore.
function T.reinit(basename, fix)
  local mtx = Player.Car.Instance:GetMatrix()
  if fix then T.unregisterCarAudio() end
  log("ReInit('%s') from '%s'%s", basename, tostring(Player.Car.CarDamage.Name), fix and " [audio fix]" or "")
  Player:ReInit(basename)
  T.carState("after ReInit")
  Player.Car:GetICS():SetMatrix(mtx)
  T.carState("after matrix restore")
end

-------------------------------------------------------------------------------
-- scenarios
--
-- Each scenario is a list of steps: { at = <frame>, run = function(T) end }.
-- Frames count from when Cruise starts updating. The last step should be
-- { at = N, done = true }. Every step runs inside pcall; a Lua error is
-- logged and the run continues. Native crashes end the game, and the log
-- shows the last step reached.
-------------------------------------------------------------------------------
local scenarios = {}

-- Loads Cruise and quits: checks the runner itself.
scenarios.smoke = {
  { at = 30, run = function(T)
      T.carState("start")
      T.log("audio flags %s, city %s", tostring(MMSTATE.AudioFlags), tostring(MMSTATE.CityName))
    end },
  { at = 120, run = function(T) T.carState("frame 120") end },
  { at = 150, done = true },
}

-- Swap scenarios are built from options so each suspected factor can be
-- switched on separately:
--   to       basename to ReInit to ("same" = the current car)
--   at       frame of the swap
--   ped      spawn a scripted pedestrian at frame 30 (and keep updating it)
--   hide     set the car invisible at frame 40 (as the probe's toggle did)
local keepAlive = {}
local testPed = nil

local function swapScenario(opts)
  local at = opts.at or 60
  local steps = {}
  if opts.ped then
    table.insert(steps, { at = 30, run = function(T)
      local city = AIMAP.CityData
      local name = city:GetGoodWeatherPedName(0)
      local p = pedScriptedPed()
      p:Init(name)
      local mtx = Player.Car.Instance:GetMatrix()
      p:SetMatrix(mtx)
      p:SetPosition(mtx:GetRow(3) + mtx:GetRow(0) * 3.0)
      testPed = p
      table.insert(keepAlive, p) -- never released; see the probe mod
      T.log("spawned ped '%s' at %s", name, T.vecStr(p:GetPosition()))
    end })
  end
  if opts.hide then
    table.insert(steps, { at = 40, run = function(T)
      Player.Car.Instance.Visible = false
      T.log("car set invisible")
    end })
  end
  table.insert(steps, { at = at, run = function(T)
    T.reinit(opts.to == "same" and Player.Car.CarDamage.Name or opts.to, opts.fix)
  end })
  table.insert(steps, { at = at + 1, run = function(T) T.carState("frame +1") end })
  table.insert(steps, { at = at + 5, run = function(T) T.carState("frame +5") end })
  table.insert(steps, { at = at + 60, run = function(T) T.carState("frame +60") end })
  table.insert(steps, { at = at + 120, done = true })
  return steps
end

local OTHER_CAR = (CAR == "vppanozgt") and "vpbullet" or "vppanozgt"
scenarios.swap_same       = swapScenario({ to = "same" })
scenarios.swap_other      = swapScenario({ to = OTHER_CAR })
scenarios.swap_late       = swapScenario({ to = "same", at = 3600 })   -- ~1 min in
scenarios.swap_ped        = swapScenario({ to = "same", ped = true })
scenarios.swap_hide       = swapScenario({ to = "same", hide = true })
scenarios.swap_ped_hide   = swapScenario({ to = "same", ped = true, hide = true })
scenarios.swap_manual     = swapScenario({ to = OTHER_CAR, at = 3600, ped = true, hide = true })
-------------------------------------------------------------------------------
-- parking: can Lua override the car's driving inputs each frame?
-------------------------------------------------------------------------------
local function simState(T, label)
  local sim = Player.Car.CarSim
  T.log("%s: speed %.2f thr %.2f brk %.2f hb %.2f pos %s",
        label, T.carSpeed(), sim.Throttle, sim.Brake, sim.Handbrake, T.vecStr(T.carPos()))
end

local function holdThrottle(T)
  local sim = Player.Car.CarSim
  sim.Throttle, sim.Brake, sim.Handbrake = 1.0, 0.0, 0.0
end

local function parkScenario(method)
  local parked = nil
  local steps = {
    { at = 60, run = function(T) simState(T, "before throttle") end },
    { from = 60, to = 240, each = holdThrottle },
    { at = 120, run = function(T) simState(T, "throttle +1s") end },
    { at = 239, run = function(T) simState(T, "throttle +3s") end },
  }
  if method == "brake" then
    table.insert(steps, { from = 240, to = 600, each = function(T)
      local sim = Player.Car.CarSim
      sim.Throttle, sim.Brake, sim.Handbrake, sim.Steering = 0.0, 1.0, 1.0, 0.0
    end })
  elseif method == "freeze" then
    table.insert(steps, { from = 240, to = 600, each = function(T)
      -- keep pushing throttle, as a player's input would, and pin the car
      holdThrottle(T)
      local ics = Player.Car:GetICS()
      if parked == nil then parked = ics:GetMatrix() end
      ics:SetMatrix(parked)
      ics:Zero()
    end })
  end
  table.insert(steps, { at = 300, run = function(T) simState(T, method .. " +1s") end })
  table.insert(steps, { at = 420, run = function(T) simState(T, method .. " +3s") end })
  table.insert(steps, { at = 600, run = function(T) simState(T, method .. " +6s") end })
  table.insert(steps, { at = 660, run = function(T) simState(T, "released +1s") end })
  table.insert(steps, { at = 680, done = true })
  return steps
end
scenarios.drive_then_park   = parkScenario("brake")
scenarios.drive_then_freeze = parkScenario("freeze")

-------------------------------------------------------------------------------
-- raycast: what PHYS:Collide reports around the car (for on-foot walls)
-------------------------------------------------------------------------------
scenarios.raycast = {
  { at = 60, run = function(T)
      local mtx = Player.Car.Instance:GetMatrix()
      local origin = mtx:GetRow(3) + Vector3(0, 1.0, 0)
      T.log("car axes: row0 %s row1 %s row2 %s", T.vecStr(mtx:GetRow(0)),
            T.vecStr(mtx:GetRow(1)), T.vecStr(mtx:GetRow(2)))
      local range = 40.0
      for i = 0, 7 do
        local a = i * math.pi / 4
        local dir = Vector3(math.sin(a), 0, math.cos(a))
        local hit = PHYS:Collide(origin, origin + dir * range)
        if hit then
          T.log("ray %3d deg: hit %.1f m at %s normal %s", i * 45,
                hit.NormalizedDistance * range, T.vecStr(hit.Point), T.vecStr(hit.Normal))
        else
          T.log("ray %3d deg: no hit within %.0f m", i * 45, range)
        end
      end
      local down = PHYS:Collide(origin, origin - Vector3(0, 10, 0))
      T.log("ray down: %s", down and string.format("hit %.2f m below, normal %s",
            down.NormalizedDistance * 10.0, T.vecStr(down.Normal)) or "no hit")
    end },
  { at = 90, done = true },
}

-------------------------------------------------------------------------------
-- on foot: drives the ModtownMadness mod through its API with virtual input
-------------------------------------------------------------------------------
local function onfootApi() return modsystem.getMod("modtownmadness").api end

local function footState(T, label)
  local api = onfootApi()
  local p = api.getPosition()
  T.log("%s: onFoot %s fp %s ped %s pos %s heading %.2f | car %s speed %.2f",
        label, tostring(api.isOnFoot()), tostring(api.isFirstPerson()),
        tostring(api.getPedName()), T.vecStr(p), api.getHeading(),
        T.vecStr(T.carPos()), T.carSpeed())
end

scenarios.onfoot = {
  { at = 60, run = function(T) T.log("exit: %s", tostring(onfootApi().exitCar())); footState(T, "after exit") end },
  { at = 90, run = function(T) T.log("enter (close): %s", tostring(onfootApi().enterCar())); footState(T, "after enter") end },
  { at = 120, run = function(T) T.log("exit again: %s", tostring(onfootApi().exitCar())); footState(T, "after exit 2") end },
  -- walk forward 2 s (the car faces -Z; a wall is ~12 m ahead in sf)
  { at = 121, run = function(T) onfootApi().setVirtualInput({ throttle = 1, brake = 0, steering = 0, run = false }) end },
  { at = 240, run = function(T) footState(T, "walked 2s") end },
  -- run 6 s straight at the wall: should stop short of it
  { at = 241, run = function(T) onfootApi().setVirtualInput({ throttle = 1, brake = 0, steering = 0, run = true }) end },
  { at = 420, run = function(T) footState(T, "ran 3s") end },
  { at = 600, run = function(T)
      footState(T, "ran 6s (wall?)")
      local api = onfootApi()
      local p = api.getPosition() + Vector3(0, 1.0, 0)
      local h = api.getHeading()
      local dir = Vector3(math.sin(h), 0, math.cos(h))
      local hit = PHYS:Collide(p, p + dir * 5.0)
      T.log("ray ahead from ped: %s", hit and string.format("wall %.2f m ahead, normal %s",
            hit.NormalizedDistance * 5.0, T.vecStr(hit.Normal)) or "nothing within 5 m")
    end },
  -- turn on the spot for 1 s, then stop
  { at = 601, run = function(T) onfootApi().setVirtualInput({ throttle = 0, brake = 0, steering = 1, run = false }) end },
  { at = 660, run = function(T) footState(T, "turned 1s") end },
  { at = 661, run = function(T) onfootApi().setVirtualInput({ throttle = 0, brake = 0, steering = 0, run = false }) end },
  -- simulate the change-view key: the game switching to another camera
  { at = 700, run = function(T) Player.CamView:SetCam(Player.NearCam) end },
  { at = 720, run = function(T) footState(T, "after view change 1") end },
  { at = 740, run = function(T) Player.CamView:SetCam(Player.NearCam) end },
  { at = 760, run = function(T) footState(T, "after view change 2") end },
  { at = 780, run = function(T) T.log("enter (far): %s", tostring(onfootApi().enterCar())) end },
  { at = 800, done = true },
}

-- The cruise spawn point varies between runs and is sometimes against a
-- wall, so scenarios that drive first move the car to a known open road.
-- Per city (MMSTATE.CityName): x, z and optionally a heading in degrees
-- (0 = facing -Z, 90 = facing -X); without one, the direction with the most
-- clear road (8 horizontal rays) is used.
--   sf:     the game's own respawn point after falling out of the world.
--   london: a wide straight road east of the cruise spawn, ~80 m clear both
--           ways and ~20 m to each side (found from traffic car positions).
local OPEN_ROAD = {
  sf     = { x = -497.2, z = -664.05 },
  london = { x = 191.6,  z = 198.1, heading = 127 },
}
local function placeOnOpenRoad(T)
  local city = tostring(MMSTATE.CityName)
  local spot = OPEN_ROAD[city]
  local x, z, ref
  if spot then
    x, z, ref = spot.x, spot.z, 100
  else
    -- unknown city: stay where the car is, only straighten it up
    local p = T.carPos()
    x, z, ref = p.x, p.z, p.y + 50
    T.log("placeOnOpenRoad: no spot for city %s, using the car's position", city)
  end
  -- the ground height comes from a downward ray so the car isn't placed
  -- under the road
  local down = PHYS:Collide(Vector3(x, ref, z), Vector3(x, ref - 150, z))
  local y = down and (down.Point.y + 0.6) or 20.5
  local o = Vector3(x, y + 1.0, z)
  local function clearAhead(a)
    local dir = Vector3(-math.sin(a), 0, -math.cos(a))
    local hit = PHYS:Collide(o, o + dir * 40)
    return hit and hit.NormalizedDistance * 40 or 40
  end
  local best, bestA
  if spot and spot.heading then
    bestA = math.rad(spot.heading)
    best = clearAhead(bestA)
  else
    best, bestA = -1, 0
    for i = 0, 7 do
      local a = i * math.pi / 4
      local d = clearAhead(a)
      if d > best then best, bestA = d, a end
    end
  end
  local c, s = math.cos(bestA), math.sin(bestA)
  local m = Matrix34(c, 0, -s,  0, 1, 0,  s, 0, c,  x, y, z)
  Player.Car:GetICS():SetMatrix(m)  -- (ICS:Zero() here hangs the game)
  T.log("placed in %s at (%.1f, %.2f, %.1f) (ground %s), heading %d deg, clear ahead %.1f m",
        city, x, y, z, down and "found" or "not found", math.floor(math.deg(bestA) + 0.5), best)
end

-- rebuild the player car as a traffic model (needs generated tuning files)
-- to=none skips the rebuild (control run).

-- Places the car with placeOnOpenRoad, screenshots it, then drives 2 s
-- straight ahead with the real UP key: the car should cover open road
-- without hitting anything.
scenarios.open_road = {
  { at = 30, run = function(T) T.carState("spawn"); placeOnOpenRoad(T) end },
  { at = 90, run = function(T) T.carState("placed"); T.log("SHOT open_road_placed") end },
  { at = 120, run = function(T) T.openRoadStart = T.carPos(); T.log("KEYS down UP") end },
  { at = 240, run = function(T)
      T.log("KEYS release")
      local a, b = T.openRoadStart, T.carPos()
      local d = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
      T.log("RESULT open_road: drove %.1f m in 2 s, speed %.1f m/s", d, T.carSpeed())
      T.log("SHOT open_road_driven")
    end },
  { at = 330, done = true },
}

-- Lists open-road candidates in the current city (to add one to OPEN_ROAD):
-- traffic cars are on roads, so for each one log the clear distance ahead,
-- behind and to the sides, and the ground height.
local function roadProbe(T)
  local function clear(o, dir, len)
    local hit = PHYS:Collide(o, o + dir * len)
    return hit and hit.NormalizedDistance * len or len
  end
  local cands = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local m = AIMAP:Vehicle(i):GetMatrix()
    local p, z = m:GetRow(3), m:GetRow(2)
    local fwd = Vector3(-z.x, 0, -z.z)
    local side = Vector3(-fwd.z, 0, fwd.x)
    local o = Vector3(p.x, p.y + 1.0, p.z)
    local f, b = clear(o, fwd, 80), clear(o, fwd * -1, 80)
    local l, r = clear(o, side, 20), clear(o, side * -1, 20)
    local down = PHYS:Collide(Vector3(p.x, p.y + 50, p.z), Vector3(p.x, p.y - 50, p.z))
    cands[#cands + 1] = { p = p, f = f, b = b, l = l, r = r, score = math.min(f, b) + math.min(l, r),
      g = down and down.Point.y or -999, h = math.deg(math.atan(-fwd.x, -fwd.z)) }
  end
  table.sort(cands, function(a, b) return a.score > b.score end)
  for i = 1, math.min(8, #cands) do
    local c = cands[i]
    T.log("ROAD cand %s ground %.2f heading %.0f fwd %.1f back %.1f left %.1f right %.1f",
          T.vecStr(c.p), c.g, c.h, c.f, c.b, c.l, c.r)
  end
end
scenarios.road_probe = {
  { at = 30, run = function(T) T.carState("start"); roadProbe(T) end },
  { at = 300, run = roadProbe },
  { at = 600, run = roadProbe },
  { at = 610, done = true },
}

scenarios.traffic_swap = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      local to = os.getenv("MODTOWN_TEST_TO") or "va_compact_s"
      if to ~= "none" then T.reinit(to, true) else T.carState("no rebuild") end
    end },
  { at = 61, run = function(T) T.carState("frame +1") end },
  { at = 62, run = function(T)
      local sim = Player.Car.CarSim
      T.log("carsim: mass %.0f engine hp %.0f speed %.2f", sim.Mass, sim.Engine.MaxHorsePower, T.carSpeed())
    end },
  -- Drive it with real keys (run.ps1 sends them; see tools/GameKeys.ps1):
  -- Lua can't, the game resets the car's inputs every frame. Key presses
  -- arrive up to ~0.3 s after the request.
  { at = 90, run = function(T) T.log("KEYS down UP") end },
  { at = 150, run = function(T)
      local sim = Player.Car.CarSim
      T.log("input: mmInput thr %.2f | sim thr %.2f hb %.2f | gear %s rpm %.0f",
            Input:GetThrottle(), sim.Throttle, sim.Handbrake, tostring(sim.Transmission.Gear), sim.Engine.RPM)
      T.carState("throttle +1s")
    end },
  { at = 270, run = function(T) T.carState("throttle +3s"); T.log("speed %.1f m/s", T.carSpeed()) end },
  { at = 271, run = function(T) T.log("KEYS up UP"); T.log("KEYS down DOWN") end },
  { at = 400, run = function(T) T.log("KEYS release"); T.carState("braked") end },
  { at = 420, done = true },
}

-- on foot with real keys: get out with E, walk with UP. Does the empty car
-- stay put while the walk key is held?
local carAtExit
scenarios.onfoot_keys = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 100, run = function(T) carAtExit = T.carPos(); footState(T, "after E") end },
  { at = 110, run = function(T) T.log("KEYS down UP") end },
  { at = 170, run = function(T) footState(T, "walk key 1s"); T.log("SHOT walking") end },
  { at = 171, run = function(T) T.log("KEYS up UP") end },
  { at = 260, run = function(T)
      footState(T, "stopped")
      T.log("RESULT car moved %.2f m while on foot", T.carPos():Dist(carAtExit))
    end },
  -- back in with E (the ped is beside the car's front), then drive off
  { at = 270, run = function(T) T.log("KEYS tap E") end },
  { at = 310, run = function(T) footState(T, "after E again"); carAtExit = T.carPos() end },
  { at = 320, run = function(T) T.log("KEYS down UP") end },
  { at = 410, run = function(T) T.log("RESULT drove %.2f m after getting back in", T.carPos():Dist(carAtExit)) end },
  { at = 411, run = function(T) T.log("KEYS release") end },
  { at = 420, done = true },
}

-- park_keys: which method keeps the car still while UP is really held?
-- MODTOWN_TEST_TO picks the method (run-batch: to=<method>).
local parkStart
local parkMethods = {
  none        = { },
  neutral     = { each = function(car) car.CarSim.Transmission:SetNeutral() end },
  drivable0   = { once = function(car) car:SetDrivable(false, 0) end },
  drivable1   = { once = function(car) car:SetDrivable(false, 1) end },
  drivable2   = { once = function(car) car:SetDrivable(false, 2) end, undo = function(car) car:SetDrivable(true, 2) end },
  drivable3   = { once = function(car) car:SetDrivable(false, 3) end, undo = function(car) car:SetDrivable(true, 3) end },
  freeze      = { once = function(car) car:GetICS():Freeze() end },
  detach      = { each = function(car) car.CarSim.Drivetrain:Detach() end },
}
local function parkMethod() return parkMethods[os.getenv("MODTOWN_TEST_TO") or "none"] end
scenarios.park_keys = {
  { at = 30, run = placeOnOpenRoad },
  { at = 80, run = function(T)
      parkStart = T.carPos()
      local m = parkMethod()
      T.log("method '%s'", os.getenv("MODTOWN_TEST_TO") or "none")
      if m.once then m.once(Player.Car) end
    end },
  { from = 80, to = 260, each = function(T)
      local m = parkMethod()
      if m.each then m.each(Player.Car) end
    end },
  { at = 90, run = function(T) T.log("KEYS down UP") end },
  { at = 150, run = function(T)
      local sim = Player.Car.CarSim
      T.log("+1s: moved %.2f m, speed %.2f, gear %s, rpm %.0f, sim thr %.2f",
            T.carPos():Dist(parkStart), T.carSpeed(), tostring(sim.Transmission.Gear), sim.Engine.RPM, sim.Throttle)
    end },
  { at = 250, run = function(T)
      T.log("RESULT +2.7s: moved %.2f m, speed %.2f", T.carPos():Dist(parkStart), T.carSpeed())
    end },
  { at = 251, run = function(T) T.log("KEYS release") end },
  -- give control back and check the car drives again
  { at = 260, run = function(T)
      local m = parkMethod()
      if m.undo then m.undo(Player.Car); T.log("undone") end
      parkStart = T.carPos()
    end },
  { at = 270, run = function(T) T.log("KEYS down UP") end },
  { at = 360, run = function(T)
      T.log("AFTER UNDO +1.5s: moved %.2f m, speed %.2f", T.carPos():Dist(parkStart), T.carSpeed())
    end },
  { at = 361, run = function(T) T.log("KEYS release") end },
  { at = 370, done = true },
}

-- traffic_remove: can a traffic car be taken out of the world (for when the
-- player takes it over)? MODTOWN_TEST_TO picks the method.
local victim
local function nearestAmbient(pos)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil then
      local d = amb:GetMatrix():GetRow(3):Dist(pos)
      if best == nil or d < best.dist then best = { amb = amb, index = i, dist = d } end
    end
  end
  return best
end
local function victimState(T, label)
  local inst = victim.amb.Instance
  local p = victim.amb:GetMatrix():GetRow(3)
  local o = p + Vector3(6, 0.8, 0)
  local hit = PHYS:Collide(o, p + Vector3(-6, 0.8, 0))
  T.log("%s: #%d '%s' at %s, flags 0x%X, collidable %s, room %s, ray through it: %s", label, victim.index,
        tostring(inst:GetName()), T.vecStr(p), inst.Flags, tostring(inst:IsCollidable()), tostring(inst.CurrentRoom),
        hit and string.format("hit at %.1f", hit.NormalizedDistance * 12) or "no hit")
end
local removeMethods = {
  none    = function(inst) end,
  detach  = function(inst) inst:Detach() end,
  flags0  = function(inst) inst.Flags = 0 end,
  faraway = function(inst) inst:SetPosition(Vector3(9000, -200, 9000)) end,
}
-- free camera looking at `target` from `pos` (cameras look down -Z).
-- Switching to the free camera (camAICS::MakeActive) probes a segment from
-- y = 1500 down to -5 at wherever the camera still is; at some spots in sf
-- that probe corrupts memory inside CollideSegment ("Primitive too large")
-- and the game crashes at vglBegin+0x45 soon after. So park it outside the
-- city before switching (render_crash; docs/lua-api-notes.md).
local freecamUnsafe = false  -- render_crash to=unsafe: the old way (control)
local function aimFreecam(pos, target)
  local function norm(a) local l = math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z); return Vector3(a.x / l, a.y / l, a.z / l) end
  local back = norm(pos - target)
  local side = norm(Vector3(back.z, 0, -back.x))  -- up x back
  local up = Vector3(back.y * side.z - back.z * side.y, back.z * side.x - back.x * side.z, back.x * side.y - back.y * side.x)
  local cam = Player.FreeCam
  cam.Speed, cam.RotationSpeed = 0, 0
  local switched = false
  if not Player.CamView:IsCurrentCamera(cam) then
    if not freecamUnsafe then cam:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 20000, 0, 20000)) end
    Player.CamView:SetCam(cam)
    switched = true
  end
  cam:SetMatrix(Matrix34(side.x, side.y, side.z, up.x, up.y, up.z, back.x, back.y, back.z, pos.x, pos.y, pos.z))
  -- (crash-log: for the hook's "Primitive too large" report)
  T.freecamNote = { at = os.clock(), pos = pos, switchedAt = switched and os.clock() or (T.freecamNote and T.freecamNote.switchedAt) }
end

scenarios.traffic_remove = {
  { at = 100, run = function(T)
      victim = nearestAmbient(T.carPos())
      if not victim then T.log("no traffic cars"); return end
      T.log("%d traffic cars; nearest %.1f m away, variant %s", AIMAP.NumAmbientVehicles, victim.dist,
            tostring(victim.amb.Instance.Variant))
      victimState(T, "before")
    end },
  -- keep a camera on it: 8 m to the side and 4 m up
  { from = 100, to = 420, each = function(T)
      if victim then
        local p = victim.amb:GetMatrix():GetRow(3)
        aimFreecam(p + Vector3(8, 4, 0), p + Vector3(0, 0.8, 0))
      end
    end },
  { at = 140, run = function(T) T.log("SHOT before") end },
  { at = 170, run = function(T)
      if not victim then return end
      local method = os.getenv("MODTOWN_TEST_TO") or "none"
      removeMethods[method](victim.amb.Instance)
      T.log("applied '%s'", method)
      victimState(T, "after +0")
    end },
  { at = 171, run = function(T) if victim then victimState(T, "after +1 frame") end end },
  { at = 200, run = function(T) T.log("SHOT after") end },
  { at = 230, run = function(T) if victim then victimState(T, "after +1s") end end },
  { at = 400, run = function(T) T.log("SHOT later"); if victim then victimState(T, "after +4s") end end },
  { at = 430, done = true },
}

-- parked_probe: can Lua spawn a parked copy of a car? MODTOWN_TEST_TO picks
-- the method (wrapper = aiVehiclePhysicsWrapper, vehcar = bare vehCar).
-- It goes 12 m ahead of the player car; then we drive into it.
local probe = {}
local function probeState(T, label)
  local car = probe.car
  if not car then T.log("%s: no probe car", label) return end
  local inst = car.Instance
  T.log("%s: ICS %s model %s room %s flags 0x%X visible %s | player %s speed %.2f",
        label, T.vecStr(car:GetICS():GetPosition()), T.vecStr(inst:GetMatrix():GetRow(3)),
        tostring(inst.CurrentRoom), inst.Flags, tostring(inst.Visible), T.vecStr(T.carPos()), T.carSpeed())
end
scenarios.parked_probe = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      local method = os.getenv("MODTOWN_TEST_TO") or "wrapper"
      local basename = tostring(Player.Car.CarDamage.Name)
      local variant = Player.Car.Instance.Variant
      local m = Player.Car.Instance:GetMatrix()
      local pos = m:GetRow(3) - m:GetRow(2) * 12.0
      local spot = Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, pos.x, pos.y, pos.z)
      T.log("method %s, basename '%s' variant %s", method, basename, tostring(variant))
      probe.mover = method:find("mover") ~= nil
      if method:find("wrapper") then
        local w = aiVehiclePhysicsWrapper()
        table.insert(keepAlive, w)
        w:Init(40, basename, false, 0)
        probe.car = w.Car
      else
        local car = vehCar()
        table.insert(keepAlive, car)
        car:Init(basename, variant, 0, false, false)
        probe.car = car
      end
      probeState(T, "after Init")
      if method:find("reset") then
        local sim = probe.car.CarSim
        sim.ResetPosition = pos
        sim.ResetRotation = math.atan(-m:GetRow(2).x, -m:GetRow(2).z)
        probe.car:Reset()
        probeState(T, "after Reset")
      end
      probe.car:GetICS():SetMatrix(spot)
      probeState(T, "after SetMatrix")
      Level:Reparent(probe.car.Instance)
      probeState(T, "after Reparent")
    end },
  { at = 61, run = function(T) probeState(T, "+1") end },
  { from = 61, to = 480, each = function(T)
      if probe.car and probe.mover then
        probe.car.CarSim.Handbrake = 1
        PHYS:DeclareMover(probe.car.Instance, 2, 0x1B)
      end
    end },
  { from = 62, to = 200, each = function(T)
      if probe.car then
        local p = probe.car:GetICS():GetPosition()
        aimFreecam(p + Vector3(7, 4, 7), p + Vector3(0, 0.8, 0))
      end
    end },
  { at = 120, run = function(T) probeState(T, "+1s"); T.log("SHOT probe") end },
  { at = 201, run = function(T) Player.CamView:SetCam(Player.NearCam) end },
  -- drive into it
  { at = 210, run = function(T) T.log("KEYS down UP") end },
  { at = 330, run = function(T) probeState(T, "drove 2s"); T.log("SHOT crash") end },
  { at = 331, run = function(T) T.log("KEYS release") end },
  { at = 420, run = function(T)
      probeState(T, "end")
      T.log("RESULT player %.1f m from probe car", T.carPos():Dist(probe.car:GetICS():GetPosition()))
      T.log("SHOT end")
    end },
  { at = 480, done = true },
}

-- onfoot_parked: steal a traffic car with E; the car you got out of stays
-- parked where you left it. Drive... (staged: the stolen car is moved 20 m
-- up the road), get out with E, walk back with real keys, get in with E and
-- drive it away. The car to steal is one well away from your car and other
-- traffic, and the run FAILs if E got you into any other car.
-- to=near_own (deliberately broken): the ped stands at your own car instead,
-- so E takes your own car back and the run must FAIL.
local pk = {}
local function parkedList() return onfootApi().getParkedCars() end
-- Horizontal distance from pos to a car's body (as the mod measures it for
-- E): a box `side` wide each way, `front` ahead (cars face -Z), `back` behind.
local function bodyDistance(pos, m, front, back, side)
  local d = pos - m:GetRow(3)
  local r0, r2 = m:GetRow(0), m:GetRow(2)
  local lx, lz = d.x * r0.x + d.y * r0.y + d.z * r0.z, d.x * r2.x + d.y * r2.y + d.z * r2.z
  local ex = math.max(0, math.abs(lx) - side)
  local ez = math.max(0, lz - back, -front - lz)
  return math.sqrt(ex * ex + ez * ez)
end
-- A kerb spot near `p` (within `maxDist`), out of the traffic lanes: on the
-- AI map's nearest sidewalk segment (`junctionClear` m from the junctions at
-- the road's ends, default the mod's respawn value; not steep), between
-- the outer lane line and the sidewalk line, where the mod parks your car
-- after a respawn. { pos, fwd (along the segment), fromLane (m from the
-- outer lane's line), gap (lane line to sidewalk line), toWalk (unit, lane
-- to sidewalk) } or nil.
local function kerbSpotNear(p, maxDist, junctionClear)
  local cfg = require("scripts/ModtownMadness/config")
  junctionClear = junctionClear or cfg.respawnJunctionClear
  local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
  local function lerp(a, b, k) return a + (b - a) * k end
  local best, bestD = nil, maxDist
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      local lanes = n >= 2 and path:GetLaneCount(side) or 0
      if lanes > 0 and path:GetSidewalkCount(side) > 0 then
        for s = 0, n - 2 do
          local a, b = path:GetSidewalkVertex(s, 0, side), path:GetSidewalkVertex(s + 1, 0, side)
          local len = flat(a, b)
          if len > 4 and flat(lerp(a, b, 0.5), p) < bestD + len then
            local dx, dz = b.x - a.x, b.z - a.z
            local k = ((p.x - a.x) * dx + (p.z - a.z) * dz) / (len * len)
            k = math.max(0.2, math.min(0.8, k))
            local walk = lerp(a, b, k)
            local lane = lerp(path:GetLaneVertex(s, lanes - 1, side), path:GetLaneVertex(s + 1, lanes - 1, side), k)
            local d = flat(walk, p)
            if d < bestD and flat(lane, walk) < cfg.respawnMaxKerbGap and flat(lane, walk) > 3
               and math.abs(b.y - a.y) / len < cfg.respawnMaxSlope
               and flat(walk, path:GetCenterVertex(0)) > junctionClear
               and flat(walk, path:GetCenterVertex(n - 1)) > junctionClear then
              -- car centre up to 3 m off the outer lane's line (half a lane
              -- plus half a car plus a gap), but 2.5 m short of the sidewalk
              -- line (the pavement starts about 2 m before it in sf)
              local gap = flat(lane, walk)
              local off = math.max(cfg.respawnCarKerb * gap, math.min(gap - 2.5, 3.0))
              local pos = lerp(lane, walk, off / gap)
              local toWalk = Vector3((walk.x - lane.x) / gap, 0, (walk.z - lane.z) / gap)
              best, bestD = { pos = pos, fwd = Vector3(dx / len, 0, dz / len), fromLane = off, gap = gap,
                              toWalk = toWalk }, d
            end
          end
        end
      end
    end
  end
  return best
end
local function parkedState(T, label)
  local list = parkedList()
  local parts = {}
  for i, e in ipairs(list) do
    parts[#parts + 1] = string.format("#%d '%s' paint %s at %s room %s", i, e.basename, tostring(e.variant),
                                      T.vecStr(e.car:GetICS():GetPosition()), tostring(e.car.Instance.CurrentRoom))
  end
  T.log("%s: driving '%s' at %s, on foot %s | %d parked: %s", label, tostring(Player.Car.CarDamage.Name),
        T.vecStr(T.carPos()), tostring(onfootApi().isOnFoot()), #list, table.concat(parts, "; "))
end
scenarios.onfoot_parked = {
  { at = 30, run = placeOnOpenRoad },
  -- get out with E; the car may still be settling after placeOnOpenRoad (too
  -- fast to get out: the E was ignored and the next one got you out instead
  -- of stealing), so tap again until you're out
  { from = 60, to = 98, each = function(T, f)
      if onfootApi().isOnFoot() or T.carSpeed() > 2 or f < (pk.nextTap or 60) then return end
      T.log("KEYS tap E")
      pk.nextTap = f + 25
    end },
  { at = 100, run = function(T)
      footState(T, "got out")
      if not onfootApi().isOnFoot() then T.log("RESULT FAIL never got out of your car"); T.quit(); return end
      pk.oldName = tostring(Player.Car.CarDamage.Name)
      local m = Player.Car:GetICS():GetMatrix()  -- copied: the car is rebuilt later
      pk.oldMtx = Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
      pk.oldSpot = T.carPos()
      -- A traffic car well away from your own car and from other traffic,
      -- so it is clearly the nearest car once the ped stands beside it (on
      -- the open road in London passing traffic is ~2 m from your car, and E
      -- then took your own car back instead).
      local cars = {}
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb ~= nil and amb.Instance.Flags ~= 0 then cars[#cars + 1] = { amb = amb, i = i } end
      end
      local best
      for _, c in ipairs(cars) do
        local p = c.amb:GetMatrix():GetRow(3)
        local d = p:Dist(pk.oldSpot)
        if d >= 12 and d <= 150 then
          local crowd = math.huge
          for _, o in ipairs(cars) do
            if o.i ~= c.i then crowd = math.min(crowd, o.amb:GetMatrix():GetRow(3):Dist(p)) end
          end
          if crowd > 9 and (best == nil or d < best.d) then best = { amb = c.amb, i = c.i, d = d, crowd = crowd } end
        end
      end
      -- (compare traffic cars by index: AIMAP:Vehicle returns a new userdata each call)
      pk.taken, pk.takenIndex = best and best.amb, best and best.i
      pk.ownSize = Player.Car.CarSim.Size
      pk.broken = os.getenv("MODTOWN_TEST_TO") == "near_own"
      T.log("traffic car to steal: %s, %.1f m from your car, next traffic %.1f m from it%s",
            best and tostring(best.amb.Instance:GetName()) or "none", best and best.d or -1,
            best and best.crowd or -1, pk.broken and " (to=near_own: ped placed at your own car instead)" or "")
      if not best then T.log("RESULT FAIL no traffic car to steal"); T.quit() end
    end },
  -- keep the ped beside the traffic car, on its side away from your car,
  -- until the real E lands; note how far each car's body is. The car is
  -- held still (SetSpeedCap(0)): only a stopped or slow car can be carjacked.
  { from = 100, to = 160, each = function(T)
      if pk.taken and not onfootApi().jackInProgress() then pcall(function() pk.taken:SetSpeedCap(0) end) end
      if pk.taken and onfootApi().isOnFoot() then
        local m = pk.taken:GetMatrix()
        local c, side = m:GetRow(3), m:GetRow(0)
        local off = math.max(pk.taken.LSideDistance, pk.taken.RSideDistance) + 0.8
        local a, b = c + side * off, c - side * off
        local spot = (a:Dist(pk.oldSpot) > b:Dist(pk.oldSpot)) and a or b
        if pk.broken then spot = pk.oldSpot + pk.oldMtx:GetRow(0) * (pk.ownSize.x / 2 + 0.6) end
        onfootApi().placePed(spot)
        local tgt = bodyDistance(spot, m, pk.taken.FrontBumperDistance, pk.taken.BackBumperDistance,
                                 math.max(pk.taken.LSideDistance, pk.taken.RSideDistance))
        local own = bodyDistance(spot, pk.oldMtx, pk.ownSize.z / 2, pk.ownSize.z / 2, pk.ownSize.x / 2)
        local other = math.huge
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb ~= nil and i ~= pk.takenIndex and amb.Instance.Flags ~= 0 then
            local am = amb:GetMatrix()
            if am:GetRow(3):Dist(spot) < 15 then
              other = math.min(other, bodyDistance(spot, am, amb.FrontBumperDistance, amb.BackBumperDistance,
                                                   math.max(amb.LSideDistance, amb.RSideDistance)))
            end
          end
        end
        pk.margins = string.format("target body %.2f m, own car %.2f m, other traffic %s", tgt, own,
                                   other < math.huge and string.format("%.2f m", other) or "none within 15 m")
      end
    end },
  { at = 110, run = function(T) T.log("KEYS tap E") end },
  -- (the carjack takes carjackPause after the E)
  { at = 195, run = function(T)
      parkedState(T, "after stealing")
      local list = parkedList()
      local e = list[1]
      local want = tostring(pk.taken.Instance:GetName()):gsub("_[Bb][Oo][Dd][Yy]$", ""):lower()
      local got = tostring(Player.Car.CarDamage.Name):lower()
      local moved = e and e.car:GetICS():GetPosition():Dist(pk.oldSpot) or -1
      T.log("ped when E was pressed: %s", tostring(pk.margins))
      T.log("RESULT stole: on foot %s, driving '%s' (meant '%s'), %d car(s) left parked, old car '%s' %.2f m from where it was left",
            tostring(onfootApi().isOnFoot()), got, want, #list, e and e.basename or "-", moved)
      local why
      if onfootApi().isOnFoot() then why = "still on foot after E"
      elseif got ~= want then why = string.format("got into '%s', not the traffic car '%s'", got, want)
      elseif #list ~= 1 or e.basename ~= pk.oldName then why = string.format("old car '%s' not left parked", pk.oldName)
      elseif moved > 0.5 then why = string.format("old car moved %.2f m", moved) end
      if why then T.log("RESULT FAIL steal: %s", why); T.quit(); return end
      T.log("RESULT ok: stole '%s', '%s' left parked", want, pk.oldName)
      -- staging: the stolen car at the kerb about 20 m up the road from the
      -- old one, out of the traffic lanes (in a lane, passing traffic
      -- shunted it while we sat in it and tried to get out)
      local m = pk.oldMtx
      -- (4 m to its left: from the middle of the road both kerbs are about as
      -- near, and which one won was noise; the right-hand one in sf came out
      -- with a NaN height, and the car was staged at (0, 0, 0))
      local ahead = pk.oldSpot - m:GetRow(2) * 20.0 - m:GetRow(0) * 4.0
      -- (in sf the old car stands in a junction: allow kerbs 10 m from one)
      local kerb = kerbSpotNear(ahead, 60, 10)
      local p, mtx
      if kerb then
        local fwd = kerb.fwd
        local oldFwd = m:GetRow(2) * -1.0
        local along = fwd.x * oldFwd.x + fwd.z * oldFwd.z
        if math.abs(along) < 0.5 then
          -- across the old car's road (sf: the kerb round the corner): face so
          -- you get out (on the car's left) on the old car's side; the sign of
          -- `along` was noise there, and getting out on the far side left the
          -- stolen car between you and the old one (the walk back stuck on it)
          local left = Vector3(fwd.z, 0, -fwd.x)  -- where exitCar puts you (-row 0)
          local toOld = pk.oldSpot - kerb.pos
          if left.x * toOld.x + left.z * toOld.z < 0 then fwd = fwd * -1.0 end
        elseif along < 0 then
          fwd = fwd * -1.0
        end
        local back, ground = fwd * -1.0, PHYS:Collide(kerb.pos + Vector3(0, 4, 0), kerb.pos - Vector3(0, 20, 0))
        p = Vector3(kerb.pos.x, (ground and ground.Point.y or kerb.pos.y) + 0.6, kerb.pos.z)
        local side = Vector3(back.z, 0, -back.x)  -- up x back
        mtx = Matrix34(side.x, 0, side.z, 0, 1, 0, back.x, 0, back.z, p.x, p.y, p.z)
        T.log("staged the stolen car at the kerb %s (%.1f m from the outer lane line, lane-sidewalk gap %.1f m; %.1f m from the old car)",
              T.vecStr(p), kerb.fromLane, kerb.gap, p:Dist(pk.oldSpot))
      else
        p = ahead
        mtx = Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x, p.y + 0.3, p.z)
        T.log("no kerb found near %s: staged the stolen car in the road", T.vecStr(p))
      end
      Player.Car:GetICS():SetMatrix(mtx)
      Player.Car:GetICS().Velocity = Vector3(0, 0, 0)
      Player.Car:GetICS().AngVelocity = Vector3(0, 0, 0)
      T.log("staged facing %s", T.vecStr(mtx:GetRow(2) * -1.0))
    end },
  -- side view of both cars
  { from = 200, to = 262, each = function(T)
      local m = pk.oldMtx
      local mid = pk.oldSpot - m:GetRow(2) * 10.0
      aimFreecam(mid + m:GetRow(0) * 18.0 + Vector3(0, 7, 0), mid)
    end },
  { at = 245, run = function(T)
      parkedState(T, "both cars")
      T.log("free camera current %s; stolen car facing %s", tostring(Player.CamView:IsCurrentCamera(Player.FreeCam)),
            T.vecStr(Player.Car:GetICS():GetMatrix():GetRow(2) * -1.0))
      T.log("SHOT both_cars")
    end },
  { at = 263, run = function(T) Player.CamView:SetCam(Player.NearCam) end },
  -- get out of the stolen car (it's in a traffic lane and can get shunted:
  -- tap again once it's slow), then walk back
  { from = 280, to = 400, each = function(T, f)
      if pk.out then return end
      if onfootApi().isOnFoot() then
        pk.out = f
        footState(T, "out of the stolen car")
        T.log("KEYS down UP"); T.log("KEYS down SPACE")
        pk.walking = true
      elseif f == 400 then
        T.log("RESULT FAIL never got out of the stolen car (speed %.1f)", T.carSpeed())
      elseif T.carSpeed() < 2 and f >= (pk.nextTap2 or 280) then
        T.log("KEYS tap E")
        pk.nextTap2 = f + 25
      end
    end },
  { from = 280, to = 1300, each = function(T, f)
      local api = onfootApi()
      local e = parkedList()[1]
      if not e then return end
      if pk.rewalkAt and f >= pk.rewalkAt and not api.isDown() then
        pk.rewalkAt = nil
        pk.walking = true
        T.log("KEYS down UP"); T.log("KEYS down SPACE")
      end
      if pk.walking then
        local d = e.car:GetICS():GetPosition() - api.getPosition()
        local dist = math.sqrt(d.x * d.x + d.z * d.z)
        -- stuck (against queued traffic between you and the car): walk 90 degrees off for 0.6 s
        if f % 60 == 0 then
          if pk.lastDist and pk.lastDist - dist < 0.5 and not pk.sideUntil then
            pk.sideUntil = f + 36
            T.log("walk back stuck %.1f m from the old car (down %s): sidestepping", dist, tostring(api.isDown()))
            if not pk.stuckShot then pk.stuckShot = true; T.log("SHOT walk_stuck") end
          end
          pk.lastDist = dist
        end
        if pk.sideUntil and f >= pk.sideUntil then pk.sideUntil = nil end
        api.setHeading(math.atan(d.x, d.z) + (pk.sideUntil and math.pi / 2 or 0))
        -- arrived when near its centre, or against its body (walking at a bumper stops ~3.5 m from the centre)
        local s = e.car.CarSim.Size
        local body = bodyDistance(api.getPosition(), e.car:GetICS():GetMatrix(), s.z / 2, s.z / 2, s.x / 2)
        if f == pk.out + 30 then footState(T, "walking back"); T.log("SHOT walk_back") end
        if dist < 3.2 or body < 1.2 then
          pk.walking = false
          pk.arrived = f
          T.log("KEYS release")
          footState(T, string.format("reached the old car (%.1f m from its centre, body %.2f m)", dist, body))
        elseif f == 1300 then
          T.log("RESULT FAIL never reached the old car (%.1f m)", dist)
        end
      end
    end },
  { from = 320, to = 1600, each = function(T, f)
      if pk.arrived and f == pk.arrived + 30 then
        -- what else is in reach (traffic queues behind your parked car at this junction)
        local pos, near = onfootApi().getPosition(), math.huge
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(pos) < 15 then
            near = math.min(near, (bodyDistance(pos, amb:GetMatrix(), amb.FrontBumperDistance, amb.BackBumperDistance,
                                                math.max(amb.LSideDistance, amb.RSideDistance))))
          end
        end
        local e = parkedList()[1]
        local s = e and e.car.CarSim.Size
        local ownBody = e and bodyDistance(pos, e.car:GetICS():GetMatrix(), s.z / 2, s.z / 2, s.x / 2) or -1
        T.log("E at the old car: its body %.2f m, nearest traffic body %s, health %d, down %s",
              ownBody,
              near < 1e6 and string.format("%.2f m", near) or "none within 15 m", math.floor(onfootApi().getHealth()),
              tostring(onfootApi().isDown()))
        -- traffic queueing at this junction sometimes knocks the ped down on arrival and throws it out of
        -- reach: that's not what this scenario tests, so walk back to the car and try again
        local reach = require("scripts/ModtownMadness/config").enterReach
        if (onfootApi().isDown() or ownBody > reach - 0.3) and (pk.rewalks or 0) < 3 then
          pk.rewalks = (pk.rewalks or 0) + 1
          T.log("not at the old car for the E (body %.2f m, down %s): walking to it again (%d)",
                ownBody, tostring(onfootApi().isDown()), pk.rewalks)
          pk.arrived = nil
          pk.rewalkAt = f + 90
          return
        end
        pk.jack0 = onfootApi().jackStats().started
        T.log("SHOT at_old_car"); T.log("KEYS tap E")
      end
      -- (enter-camera: the E's camera shot still running: wait for it, the steps after move with it)
      if pk.arrived and f == pk.arrived + 80 and onfootApi().entryCam().busy() then pk.arrived = pk.arrived + 1 end
      if pk.arrived and f == pk.arrived + 80 then
        local js = onfootApi().jackStats()
        local ch = onfootApi().lastEnterChoice and onfootApi().lastEnterChoice()
        if ch and ch.cands then
          for _, c in ipairs(ch.cands) do
            T.log("E at the old car: candidate %s%s body %.2f m, score %.2f%s", c.kind, c.index and ("#" .. c.index) or "",
                  c.dist, c.score, c == ch.target and " (chosen)" or "")
          end
        end
        if js.started > (pk.jack0 or 0) then
          T.log("the E carjacked a traffic car instead ('%s'%s)", tostring(js.last and js.last.basename),
                js.lastAbort and (", aborted: " .. js.lastAbort) or "")
        end
        parkedState(T, "after E at the old car")
        T.log("RESULT back in: on foot %s, driving '%s' (left '%s'), %d parked, now parked: '%s'",
              tostring(onfootApi().isOnFoot()), tostring(Player.Car.CarDamage.Name), pk.oldName,
              #parkedList(), parkedList()[1] and parkedList()[1].basename or "-")
        if onfootApi().isOnFoot() or tostring(Player.Car.CarDamage.Name) ~= pk.oldName then
          T.log("RESULT FAIL not back in the old car '%s'", pk.oldName)
        end
        pk.start = T.carPos()
        T.log("KEYS down UP")
      end
      if pk.arrived and f == pk.arrived + 140 then T.log("SHOT driving_old_car") end
      if pk.arrived and f == pk.arrived + 170 then
        T.log("RESULT drove the old car %.2f m", T.carPos():Dist(pk.start))
        T.log("KEYS release")
        Player.CamView:SetCam(Player.FreeCam)
      end
      -- look back at where the stolen car was left
      if pk.arrived and f > pk.arrived + 170 then
        local e = parkedList()[1]
        if e then
          local p = e.car:GetICS():GetPosition()
          aimFreecam(p + Vector3(8, 5, 8), p + Vector3(0, 0.8, 0))
        end
      end
      if pk.arrived and f == pk.arrived + 220 then parkedState(T, "end"); T.log("SHOT stolen_car_parked") end
      if pk.arrived and f == pk.arrived + 280 then T.quit() end
    end },
  { at = 1700, done = true },
}

-- parked_menu: leave a car parked, then end the game back to the menu (the
-- level is torn down with a Lua-built car in it) and quit from the menu.
-- to=none skips stealing (control run).
scenarios.parked_menu = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T) T.log("exit: %s", tostring(onfootApi().exitCar())) end },
  { at = 100, run = function(T)
      if os.getenv("MODTOWN_TEST_TO") == "none" then T.log("control: no steal"); return end
      local t = nearestAmbient(onfootApi().getPosition())
      if not t then T.log("no traffic cars"); return end
      local m = t.amb:GetMatrix()
      onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("enter: %s", tostring(onfootApi().enterCar()))
      parkedState(T, "after stealing")
    end },
  { at = 200, run = function(T)
      T.log("ending the game (Game:BeDone)")
      local f = io.open(MENU_FLAG, "w")
      if f then f:write("1"); f:close() end
      Game:BeDone()
    end },
  { at = 600, done = true },
}

-- onfoot_traffic: get out, stand next to a traffic car, get in, drive it
local taken
scenarios.onfoot_traffic = {
  { at = 60, run = function(T) T.log("exit: %s", tostring(onfootApi().exitCar())) end },
  { at = 100, run = function(T)
      taken = nearestAmbient(onfootApi().getPosition())
      if not taken then T.log("no traffic cars"); return end
      local m = taken.amb:GetMatrix()
      -- 2 m to the traffic car's left, then get in straight away (it's moving)
      onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("next to '%s' (#%d, paint %s)", tostring(taken.amb.Instance:GetName()), taken.index,
            tostring(taken.amb.Instance.Variant))
      T.log("enter: %s", tostring(onfootApi().enterCar()))
      T.log("now driving '%s' paint %s; on foot %s; traffic car flags 0x%X", tostring(Player.Car.CarDamage.Name),
            tostring(Player.Car.Instance.Variant), tostring(onfootApi().isOnFoot()), taken.amb.Instance.Flags)
      T.carState("after takeover")
    end },
  { at = 101, run = function(T) T.carState("takeover +1") end },
  { at = 130, run = function(T)
      T.log("carsim: mass %.0f hp %.0f", Player.Car.CarSim.Mass, Player.Car.CarSim.Engine.MaxHorsePower)
      T.log("SHOT takeover")
      carAtExit = T.carPos()
    end },
  { at = 150, run = function(T) T.log("KEYS down UP") end },
  { at = 240, run = function(T)
      T.log("RESULT drove %.2f m in the taken car", T.carPos():Dist(carAtExit))
      T.log("SHOT driving")
    end },
  { at = 250, run = function(T) T.log("KEYS release") end },
  { at = 260, done = true },
}

-- onfoot_hit: stand in front of a moving traffic car, get hit; then dive
-- with the real dive key
local function hitState(T, label)
  local api = onfootApi()
  T.log("%s: health %d, down %s, pos %s", label, math.floor(api.getHealth() + 0.5),
        tostring(api.isDown()), T.vecStr(api.getPosition()))
end
scenarios.onfoot_hit = {
  { at = 60, run = function(T)
      -- this tests getting hit: traffic braking for the ped (traffic_yield)
      -- would stop the car 9 m out
      require("scripts/ModtownMadness/config").trafficYields = false
      T.log("exit: %s", tostring(onfootApi().exitCar()))
    end },
  { at = 100, run = function(T)
      -- the nearest traffic car that's moving
      local best
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Speed > 5 then
          local d = amb:GetMatrix():GetRow(3):Dist(onfootApi().getPosition())
          if not best or d < best.d then best = { amb = amb, d = d, i = i } end
        end
      end
      if not best then T.log("no moving traffic"); return end
      local m = best.amb:GetMatrix()
      -- 9 m ahead of it, facing it (heading 0 = +Z; the car faces -Z, so its back row is our forward)
      local back = m:GetRow(2)
      onfootApi().placePed(m:GetRow(3) - back * 9.0, math.atan(back.x, back.z))
      T.log("in front of #%d '%s' doing %.1f m/s", best.i, tostring(best.amb.Instance:GetName()), best.amb.Speed)
      hitState(T, "placed")
      T.log("SHOT placed")
    end },
  { from = 101, to = 220, each = function(T, frame)
      if frame % 10 == 0 then hitState(T, "frame " .. frame) end
    end },
  { at = 140, run = function(T) T.log("SHOT hit") end },
  { at = 320, run = function(T) hitState(T, "before dive") end },
  { at = 321, run = function(T) T.log("KEYS tap LCTRL") end },
  { at = 340, run = function(T) hitState(T, "diving"); T.log("SHOT dive") end },
  { at = 520, run = function(T) hitState(T, "after dive") end },
  { at = 530, done = true },
}

-- cam_height: how does the free camera pick its height? Set y well above
-- and below the ground+10 seen so far, and try its Height field.
local camTryY
scenarios.cam_height = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      onfootApi().exitCar()
      onfootApi().setCameraOverride(true)
      local cam = Player.FreeCam
      local ok, err = pcall(function() T.log("Height read: %s", tostring(cam.Height)) end)
      if not ok then T.log("Height read error: %s", tostring(err)) end
    end },
  { from = 61, to = 300, each = function(T, frame)
      local cam = Player.FreeCam
      local p = onfootApi().getPosition()
      if frame == 61 then camTryY = p.y + 40 end
      if frame == 120 then camTryY = p.y + 2 end
      if frame == 180 then
        local ok, err = pcall(function() cam.Height = 0 end)
        T.log("set Height = 0: %s", ok and "ok" or tostring(err))
      end
      if frame == 240 then
        local ok, err = pcall(function() cam.Height = -10 end)
        T.log("set Height = -10: %s", ok and "ok" or tostring(err))
      end
      if frame == 119 or frame == 179 or frame == 239 or frame == 299 then
        T.log("frame %d: set y %.2f, camera y %.2f (ground %.2f)", frame, camTryY, cam:GetMatrix():GetRow(3).y, p.y)
      end
      if frame >= 180 then
        -- try lowering the camera's target: is the floor measured from it?
        local ok, err = pcall(function() T.setCamTarget(cam, Vector3(p.x, p.y - 30, p.z)) end)
        if frame == 180 then T.log("write Target: %s", ok and "ok" or tostring(err)) end
      end
      cam:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, camTryY, p.z + 5))
    end },
  { at = 290, run = function(T) T.log("SHOT camtest") end },
  { at = 310, done = true },
}

-- cam_polar: can an orbit camera (XCam, camPolarCS) be centred on the ped
-- by writing its Target each frame?
scenarios.cam_polar = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      onfootApi().exitCar()
      onfootApi().setCameraOverride(true)
      local cam = Player.XCam
      T.log("XCam: Height %s Distance %s Incline %s Azimuth %s AzimuthLock %s",
            tostring(cam.Height), tostring(cam.Distance), tostring(cam.Incline), tostring(cam.Azimuth), tostring(cam.AzimuthLock))
      local ok, err = pcall(function()
        cam.Height, cam.Distance, cam.Incline, cam.AzimuthLock = 2.0, 4.5, 0.2, true
      end)
      T.log("write polar settings: %s", ok and "ok" or tostring(err))
      Player.CamView:SetCam(cam)
    end },
  { from = 61, to = 300, each = function(T, frame)
      local cam = Player.XCam
      local p = onfootApi().getPosition()
      if frame >= 120 then
        local ok, err = pcall(function() T.setCamTarget(cam, p) end)
        if frame == 120 then T.log("write Target: %s", ok and "ok" or tostring(err)) end
      end
      if frame == 119 or frame == 179 or frame == 299 then
        T.log("frame %d: camera %s | ped %s | car %s | current is XCam %s", frame, T.vecStr(cam:GetMatrix():GetRow(3)),
              T.vecStr(p), T.vecStr(T.carPos()), tostring(Player.CamView:IsCurrentCamera(cam)))
      end
    end },
  { at = 115, run = function(T) T.log("SHOT polar_car") end },
  { at = 290, run = function(T) T.log("SHOT polar_target") end },
  { at = 310, done = true },
}

local MCFG = require("scripts/ModtownMadness/config")  -- the mod's config (same table as modCfg below)
-- cam_gc [to=unsafe]: the on-foot camera must never point at freed memory.
-- The orbit camera keeps a pointer to its Target matrix; the mod used to
-- give it a fresh Lua Matrix34 every frame, which Lua may free (and reuse)
-- before the camera reads it. Real keys: get out (E), walk (UP) for 8 s
-- while, every frame after all mods' onUpdate (from our own luaNode), Lua
-- runs two full collectgarbage() cycles and then fills the freed memory
-- with 1024 matrices 40 m above the ped (kept until the next frame). A camera
-- reading freed memory then orbits a point 40 m up, or garbage. FAILs if
-- the camera ever gets more than 12 m from the ped (third person sits
-- ~4.6 m off), or, back in the car (E), the orbit camera's own target
-- wasn't put back. to=unsafe: the mod's old way (the control): must FAIL
-- (or crash). Shots cg_*.
local cg
scenarios.cam_gc = {
  node = true,  -- needs T.nodeTick (see attachTestNode)
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      cg = { max = 0, far = 0, frames = 0, notXCam = 0, spoil = {} }
      cg.unsafe = (os.getenv("MODTOWN_TEST_TO") or "") == "unsafe"
      if cg.unsafe then onfootApi().setUnsafeCameraTarget(true) end
      MCFG.trafficYields = false
      T.log("cam_gc: %s camera target", cg.unsafe and "UNSAFE (old, fresh matrix each frame)" or "kept")
    end },
  { from = 60, to = 120, each = function(T, f)
      if onfootApi().isOnFoot() or T.carSpeed() > 2 or f < (cg.nextTap or 60) then return end
      T.log("KEYS tap E")
      cg.nextTap = f + 25
    end },
  { at = 125, run = function(T)
      footState(T, "got out")
      if not onfootApi().isOnFoot() then T.log("RESULT FAIL cam_gc: never got out"); T.quit(); return end
      local cur, saved = onfootApi().cameraTargets()
      local wm = Player.Car.CarSim:GetWorldMatrixPtr()
      T.log("camera targets: ours %s, the camera's own (saved) %s; car world matrix at %s",
            cur and T.vecStr(cur:GetRow(3)) or "nil", saved and T.vecStr(saved:GetRow(3)) or tostring(saved),
            T.vecStr(wm:GetRow(3)))
      cg.saved = saved
      T.log("SHOT cg_out")
      -- from now on: collect and spoil after every frame's mod updates
      T.nodeTick = function(T)
        -- twice: a userdata with a __gc metamethod (LuaIntf's objects have
        -- one) is only finalized in the cycle that finds it dead; its memory
        -- is freed by the next cycle (Lua 5.3). One collect a frame never
        -- freed the matrix the camera was reading (64 and 4096 spoilers).
        collectgarbage("collect")
        collectgarbage("collect")
        local p = onfootApi().getPosition()
        local spoil = {}
        for i = 1, 1024 do spoil[i] = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y + 40, p.z) end
        cg.spoil = spoil  -- the previous batch becomes garbage for the next collect
        cg.ticks = (cg.ticks or 0) + 1
        -- what the camera's Target points at now (what it reads next)
        local ok, t = pcall(function() return Player.XCam.Target:GetRow(3) end)
        if ok and t then
          local d = t:Dist(p)
          if d > (cg.tmax or 0) then cg.tmax = d end
          if cg.ticks % 60 == 1 then T.log("node: camera target now %s, %.1f m from the ped", T.vecStr(t), d) end
        end
      end
    end },
  { at = 135, run = function(T) T.log("KEYS down UP") end },
  { from = 140, to = 620, each = function(T, f)
      local cam = Player.XCam
      local p = onfootApi().getPosition()
      if not p then return end
      if not Player.CamView:IsCurrentCamera(cam) then cg.notXCam = cg.notXCam + 1 end
      local c = cam:GetMatrix():GetRow(3)
      local d = c:Dist(p)
      cg.frames = cg.frames + 1
      if d > cg.max then cg.max, cg.maxAt, cg.maxCam = d, f, c end
      if d > 12 then cg.far = cg.far + 1 end
      if f % 60 == 0 then
        T.log("f%d camera %s, ped %s: %.1f m apart (gc ticks %d)", f, T.vecStr(c), T.vecStr(p), d, cg.ticks or 0)
      end
      if f % 80 == 0 then
        T.log("SHOT cg_walk_%d", f)
        T.log("f%d (shot) camera %s, %.1f m from the ped", f, T.vecStr(c), d)
      end
    end },
  { at = 620, run = function(T)
      T.log("KEYS up UP")
      T.nodeTick = nil
      T.log("RESULT cam_gc: camera to ped max %.1f m (frame %s, camera at %s), %d of %d frames over 12 m, %d frames not on the orbit camera, %d collections",
            cg.max, tostring(cg.maxAt), T.vecStr(cg.maxCam), cg.far, cg.frames, cg.notXCam, cg.ticks or 0)
      T.log("RESULT cam_gc: the camera's Target, read after each collection, was up to %.1f m from the ped", cg.tmax or -1)
      if cg.far > 0 or cg.notXCam > 0 or (cg.ticks or 0) < 300 then
        T.log("RESULT FAIL cam_gc: the camera left the ped (max %.1f m, %d frames over 12 m, %d off the orbit camera)",
              cg.max, cg.far, cg.notXCam)
      else
        T.log("RESULT ok cam_gc: the camera stayed on the ped through %d collections", cg.ticks)
      end
    end },
  -- back in: the orbit camera gets its own target back
  { at = 650, run = function(T)
      local car = Player.Car.Instance:GetMatrix()
      onfootApi().placePed(car:GetRow(3) - car:GetRow(0) * 2.2)
    end },
  { at = 660, run = function(T) T.log("KEYS tap E") end },
  { at = 720, run = function(T)
      footState(T, "after E")
      local ok, t = pcall(function() return Player.XCam.Target end)
      local tpos = ok and t and t:GetRow(3)
      local spos = cg.saved and cg.saved:GetRow(3)
      T.log("orbit camera target now %s (saved %s), NearCam current %s", tpos and T.vecStr(tpos) or tostring(t),
            spos and T.vecStr(spos) or tostring(cg.saved), tostring(Player.CamView:IsCurrentCamera(Player.NearCam)))
      if onfootApi().isOnFoot() then
        T.log("RESULT FAIL cam_gc: didn't get back in")
      elseif cg.saved and not (tpos and spos and tpos:Dist(spos) < 0.01) then
        T.log("RESULT FAIL cam_gc: the orbit camera's own target wasn't put back")
      end
      T.log("SHOT cg_back_in")
    end },
  { at = 780, done = true },
}

-- exit_speed: getting out at speed, with real keys. Three times: drive
-- (UP) for 1, 2 and 3 s, let go, brake (DOWN) down to 1 m/s and tap E
-- every 0.4 s meanwhile. Each E the mod handles is logged with the car's speed (m/s,
-- from its velocity, and vehCarSim.Speed, which is mph) and whether it got
-- you out; then back in (E). FAILs if you got out faster than maxExitSpeed
-- or were refused below it (0.3 m/s slack), or never got out.
local es
scenarios.exit_speed = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      MCFG.trafficYields = false
      es = { tries = {}, bad = 0, round = 0 }
      T.log("maxExitSpeed %.1f m/s", MCFG.maxExitSpeed)
    end },
  { from = 60, to = 2400, each = function(T, f)
      local api = onfootApi()
      local s = api.inputStats()
      local speed, mph = T.carSpeed(), Player.Car.CarSim.Speed
      -- what the last frame's E did (the mod handles it in its onUpdate,
      -- which runs after ours: compare with the speed read the frame before)
      if es.presses and s.presses > es.presses and es.phase == "tapping" then
        local out = api.isOnFoot()
        local at = out and es.lastSpeed or (s.tooFast or es.lastSpeed)
        T.log("round %d: E at %.2f m/s (CarSim.Speed %.2f, ratio %.2f): %s", es.round, at, es.lastMph or -1,
              (es.lastMph or 0) / math.max(at, 0.01), out and "GOT OUT" or "refused")
        es.tries[#es.tries + 1] = string.format("%.1f%s", at, out and "+" or "-")
        if out and at > MCFG.maxExitSpeed + 0.3 then es.bad = es.bad + 1 end
        if not out and at < MCFG.maxExitSpeed - 0.3 then es.bad = es.bad + 1 end
        if out then
          if es.braking then T.log("KEYS up DOWN"); es.braking = false end
          es.phase, es.until_ = "out", f + 60
          T.log("SHOT es_out_%d", es.round)
        end
      end
      es.presses, es.lastSpeed, es.lastMph = s.presses, speed, mph
      if es.phase == nil then
        -- next round: drive for round seconds
        if es.round >= 3 then es.phase = "done"; return end
        es.round = es.round + 1
        es.phase, es.until_ = "driving", f + 60 * es.round
        T.log("round %d: KEYS down UP for %d s", es.round, es.round)
        T.log("KEYS down UP")
      elseif es.phase == "driving" and f >= es.until_ then
        T.log("round %d: top speed %.1f m/s; KEYS up UP", es.round, speed)
        -- brake (DOWN) until nearly stopped: idle, the car only has its
        -- handbrake on and rolls on down this road at ~4.4 m/s
        T.log("KEYS up UP"); T.log("KEYS down DOWN")
        es.phase, es.nextTap, es.until_, es.braking = "tapping", f + 5, f + 60 * 12, true
      elseif es.phase == "tapping" then
        if es.braking and speed < 1.0 then T.log("KEYS up DOWN"); es.braking = false end
        if f >= es.until_ then
          T.log("RESULT FAIL exit_speed: never got out in round %d", es.round); es.phase = "done"
        elseif f >= es.nextTap then
          T.log("KEYS tap E"); es.nextTap = f + 24
        end
      elseif es.phase == "out" and f >= es.until_ then
        local car = Player.Car.Instance:GetMatrix()
        api.placePed(car:GetRow(3) - car:GetRow(0) * 2.2)
        T.log("KEYS tap E")
        es.phase, es.until_ = "getting_in", f + 50
      elseif es.phase == "getting_in" and f >= es.until_ and api.entryCam().busy() then
        es.until_ = f + 1  -- (enter-camera: the camera shot over getting in still runs)
      elseif es.phase == "getting_in" and f >= es.until_ then
        if api.isOnFoot() then T.log("RESULT FAIL exit_speed: couldn't get back in"); es.phase = "done"; return end
        -- back on the open road for the next round
        placeOnOpenRoad(T)
        es.phase, es.until_ = "settle", f + 40
      elseif es.phase == "settle" and f >= es.until_ then
        es.phase = nil
      elseif es.phase == "done" and not es.reported then
        es.reported = true
        T.log("RESULT exit_speed: E at (m/s, + got out, - refused): %s", table.concat(es.tries, " "))
        if es.bad > 0 then T.log("RESULT FAIL exit_speed: %d E(s) on the wrong side of maxExitSpeed", es.bad)
        else T.log("RESULT ok exit_speed") end
        T.quit()
      end
    end },
  { at = 2420, done = true },
}

-- ped_visible: what the on-foot camera shows, third then first person
scenarios.ped_visible = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T) T.log("exit: %s", tostring(onfootApi().exitCar())); footState(T, "after exit") end },
  { at = 100, run = function(T) T.log("SHOT third_person") end },
  -- what the change-view key does: the game switches to another camera
  { at = 130, run = function(T) Player.CamView:SetCam(Player.NearCam) end },
  { at = 170, run = function(T) footState(T, "after view change"); T.log("SHOT first_person") end },
  { at = 240, done = true },
}
-- police_chase: are there cops in cruise, and does ChaseVehicle bring the
-- nearest one after the player?
local chaser
local function copState(T, label)
  local cop = chaser.cop
  local p = cop.Car.Instance:GetMatrix():GetRow(3)
  T.log("%s: cop #%d at %.1f m, speed %.1f, InPursuit %s, PoliceState %s, State %s", label, chaser.i,
        p:Dist(T.carPos()), T.carSpeed(cop.Car), tostring(cop.InPursuit), tostring(cop.PoliceState), tostring(cop.State))
end
scenarios.police_chase = {
  { at = 60, run = function(T)
      T.log("%d police", AIMAP.NumPolice)
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(T.carPos())
        T.log("  cop #%d '%s' %.0f m away, ChaseRange %s, ChasePlayers %s, state %s",
              i, tostring(cop.Car.CarDamage.Name), d, tostring(cop.ChaseRange), tostring(cop.ChasePlayers), tostring(cop.PoliceState))
        if not chaser or d < chaser.d then chaser = { cop = cop, i = i, d = d } end
      end
    end },
  { at = 61, run = function(T)
      if not chaser then return end
      copState(T, "before")
      chaser.cop:ChaseVehicle(Player.Car)
      chaser.cop:StartSiren()
      copState(T, "after ChaseVehicle")
    end },
  { at = 180, run = function(T) if chaser then copState(T, "+2s") end end },
  { at = 420, run = function(T) if chaser then copState(T, "+6s") end end },
  { at = 780, run = function(T) if chaser then copState(T, "+12s") end end },
  { at = 1140, run = function(T) if chaser then copState(T, "+18s"); T.log("SHOT chase") end end },
  { at = 1200, run = function(T) if chaser then chaser.cop:CancelPursuit(); copState(T, "after CancelPursuit") end end },
  { at = 1320, run = function(T) if chaser then copState(T, "cancel +2s") end end },
  { at = 1330, done = true },
}

-- wanted_busted: steal a traffic car, then sit still: cops should come and
-- bust us
local function nearestChasingCop(T)
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(T.carPos())
      if not best or d < best then best = d end
    end
  end
  return best
end
local function wantedState(T, label)
  local chasing = 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then chasing = chasing + 1 end
  end
  local n = nearestChasingCop(T)
  T.log("%s: wanted %d, %d cops chasing, nearest %s, car speed %.1f m/s", label, onfootApi().getWanted(), chasing,
        n and string.format("%.0f m", n) or "-", T.carSpeed())
end
-- Watches a "sit still and get busted" run: once a second a COPS line with
-- every chasing cop (distance, speed, PoliceState 1 apprehend / 2 follow,
-- ApprehendState 3 ram / 4-5 push / 6-7 block, vehicle State 0 forward /
-- 1 backup / 3 stop) and how fast our car is being shoved; at the end a
-- RESULT line saying how the wanted level ended. bw.start = frame stolen.
-- Speeds here are m/s from the physics velocity (vehCarSim.Speed in Lua
-- is mph). Also tracked: how far our car got shoved from where it stood,
-- its damage, and how fast the first cop to get within 10 m was going
-- (its "impact" speed when it rams), for cops_box / foot_bust.
local bw
local velMps = T.carSpeed
-- With wanted stars a stolen car counts only when a cop sees it
-- (config crimes.car_steal); scenarios about what follows a steal (busts,
-- box-in, respawn) make it count anyway, as stealing did before.
local function stealAlwaysCounts(T)
  local c = require("scripts/ModtownMadness/config")
  if c.crimes and c.crimes.car_steal then c.crimes.car_steal.witness = "always" end
  T.log("car_steal counts unseen (test setup)")
end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function copHookInfo(cop)
  local ok, cap = pcall(function() return cop.SpeedCap end)
  local ok2, tgt = pcall(function() return cop.HasChaseTarget end)
  if not ok or cap == nil then return "" end
  return string.format(" cap%s%s", cap >= 0 and string.format("%.1f", cap) or "-", (ok2 and tgt) and " tgt" or "")
end
local function bustWatchStart(frame)
  -- times are game time (os.clock): the game runs below 60 fps here, so
  -- frame counts understate them
  bw = { start = frame, t0 = os.clock(), minD = math.huge, maxCarSpeed = 0, maxCopSpeedNear = 0,
         carStart = T.carPos(), carMoved = 0, dmg0 = Player.Car.CarDamage.DamageAmount, minCarD = math.huge }
end
local function bustWatch(T, frame)
  if not bw or bw.ended then return end
  local api = onfootApi()
  local here = api.isOnFoot() and api.getPosition() or T.carPos()
  local carPos = T.carPos()
  local parts, nearest = {}, math.huge
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      local d = p:Dist(here)
      local dc = p:Dist(carPos)
      local v = velMps(cop.Car)
      if d < nearest then nearest = d end
      if dc < bw.minCarD then bw.minCarD = dc end
      if d < 20 and v > bw.maxCopSpeedNear then bw.maxCopSpeedNear = v end
      if d < 10 and not bw.impact then
        bw.impact = v
        T.log("first cop within 10 m: #%d at %.1f m/s (%.1f s after the start)", i, v, os.clock() - bw.t0)
      end
      parts[#parts + 1] = string.format("#%d %.0fm (car %.0fm) %.1fm/s ps%s as%s st%s%s", i, d, dc, v, tostring(cop.PoliceState),
                                        tostring(cop.ApprehendState), tostring(cop.State), copHookInfo(cop))
    end
  end
  local carSpeed = velMps(Player.Car)
  if carSpeed > bw.maxCarSpeed then bw.maxCarSpeed = carSpeed end
  local moved = flatDist(carPos, bw.carStart)
  if moved > bw.carMoved then bw.carMoved = moved end
  if nearest < bw.minD then bw.minD = nearest end
  if nearest < 15 and not bw.arrived then
    bw.arrived = os.clock()
    bw.arrivedFrame = frame
    T.log("cop within 15 m %.1f s after the start", bw.arrived - bw.t0)
  end
  if bw.arrivedFrame and frame == bw.arrivedFrame + 20 then T.log("SHOT cop_arrived") end
  -- cops_box / foot_bust: a view from above once a cop is close
  if bw.overview and bw.arrivedFrame and frame >= bw.arrivedFrame + 30 then
    if frame == bw.arrivedFrame + 30 then api.setCameraOverride(true) end
    aimFreecam(here + Vector3(0.1, 22, 14), here)
    if frame == bw.arrivedFrame + 45 then T.log("SHOT cop_overhead") end
  end
  if (frame - bw.start) % 60 == 0 then
    T.log("COPS +%ds (%.1f s) wanted %d car %.1fm/s moved %.1fm | %s", (frame - bw.start) // 60, os.clock() - bw.t0, api.getWanted(),
          carSpeed, moved, #parts > 0 and table.concat(parts, " | ") or "none chasing")
  end
  if api.getWanted() == 0 then
    bw.ended = frame
    local how = api.respawnPending() or "escaped"
    local t = os.clock() - bw.t0
    local after = bw.arrived and string.format("%.1f s after a cop got within 15 m", os.clock() - bw.arrived) or "no cop ever within 15 m"
    local st = api.wantedStats()
    T.log("RESULT %s%s %.1f s after the start, %s; nearest cop %s m, car shoved up to %.1f m/s, cops near us up to %.1f m/s; dispatched %s, re-sent %s",
          (how == "busted") == (bw.expect ~= "not_busted") and "" or "FAIL ", string.upper(how), t, after,
          bw.minD < 1e6 and string.format("%.1f", bw.minD) or "-",
          bw.maxCarSpeed, bw.maxCopSpeedNear, tostring(st.dispatched), tostring(st.resent))
    T.log("SHOT %s", how == "busted" and "busted_moment" or "not_busted")
  end
end
-- The box-in numbers (logged by every run that uses bustWatch; a verdict
-- only when bw.boxCheck is set).
local function bustWatchBox(T)
  if not bw then return end
  local dmg = Player.Car.CarDamage.DamageAmount - (bw.dmg0 or 0)
  local steer, hook = onfootApi().copSteerStats()
  local ok = bw.impact ~= nil and bw.impact < 8.0 and bw.carMoved < 3.0
  T.log("RESULT %sbox: first cop within 10 m at %s m/s, cops within 20 m up to %.1f m/s, car shoved %.1f m (up to %.1f m/s), damage +%.0f; hook %s, capped %d frames, targeted %d",
        (bw.boxCheck and not ok) and "FAIL " or "", bw.impact and string.format("%.1f", bw.impact) or "-", bw.maxCopSpeedNear,
        bw.carMoved, bw.maxCarSpeed, dmg, tostring(hook), steer.capped, steer.targeted)
end
local function bustWatchTimeout(T, frame)
  if bw and not bw.ended then
    bw.ended = frame
    local st = onfootApi().wantedStats()
    T.log("RESULT %sNOT BUSTED in %.0f s (wanted %d); nearest cop %s m (to the car %s m), car shoved up to %.1f m/s, cops near us up to %.1f m/s; dispatched %s, re-sent %s",
          bw.expect == "not_busted" and "" or "FAIL ",
          os.clock() - bw.t0, onfootApi().getWanted(), bw.minD < 1e6 and string.format("%.1f", bw.minD) or "-",
          bw.minCarD < 1e6 and string.format("%.1f", bw.minCarD) or "-",
          bw.maxCarSpeed, bw.maxCopSpeedNear, tostring(st.dispatched), tostring(st.resent))
    T.log("SHOT not_busted")
  end
end

-- Sit still in a stolen car until busted. Fails if the wanted level ends
-- any other way (an "escape" while sitting still) or not within 60 s.
scenarios.wanted_busted = {
  { at = 60, run = function(T) stealAlwaysCounts(T); T.log("exit: %s", tostring(onfootApi().exitCar())) end },
  { at = 100, run = function(T)
      local t = nearestAmbient(onfootApi().getPosition())
      local m = t.amb:GetMatrix()
      onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("steal '%s': %s", tostring(t.amb.Instance:GetName()), tostring(onfootApi().enterCar()))
      wantedState(T, "after stealing")
      bustWatchStart(100)
    end },
  { from = 101, to = 3700, each = function(T, frame)
      bustWatch(T, frame)
      if bw.ended and frame == bw.ended + 1 then bustWatchBox(T) end
      if bw.ended and frame >= bw.ended + 90 then T.quit() end
    end },
  { at = 3700, run = function(T, frame) bustWatchTimeout(T, frame); bustWatchBox(T) end },
  { at = 3790, done = true },
}

-- wanted_escape: the "lost them" path and the cops' cool-down. Escaping for
-- real means outdriving them, so the test shrinks the escape distance (the
-- mod's config table is shared through require).
local modCfg = require("scripts/ModtownMadness/config")
local escapeSeen
local function copDuty(T, label)
  local pursuing, ignoring = 0, 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop.InPursuit then pursuing = pursuing + 1 end
    if not cop.ChasePlayers then ignoring = ignoring + 1 end
  end
  T.log("%s: wanted %d, %d cops pursuing, %d ignoring players", label, onfootApi().getWanted(), pursuing, ignoring)
end
scenarios.wanted_escape = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      modCfg.copCooldown = 4.0
      onfootApi().raiseWanted("test crime")
      copDuty(T, "wanted")
    end },
  -- with no distance needed, sitting still must not lose them...
  { at = 120, run = function(T) copDuty(T, "+1s"); modCfg.escapeDistance = 0; modCfg.escapeTime = 2.0 end },
  { at = 330, run = function(T)
      local w = onfootApi().getWanted()
      T.log("RESULT %ssat still 3.5 s with escape distance 0: wanted %d", w > 0 and "" or "FAIL ", w)
      T.log("KEYS down UP")  -- ...driving off does
    end },
  { from = 331, to = 1500, each = function(T, frame)
      if not escapeSeen and onfootApi().getWanted() == 0 then
        escapeSeen = frame
        T.log("KEYS release")
        copDuty(T, "cleared")
        T.log("RESULT lost them after %.1f s of driving, car at %.1f m/s", (frame - 330) / 60, T.carSpeed())
        T.log("SHOT lost")
      end
      if not escapeSeen and frame == 750 then T.log("KEYS release"); T.log("RESULT FAIL still wanted after 7 s of driving") end
      if escapeSeen and frame == escapeSeen + 120 then copDuty(T, "cleared +2s") end
      if escapeSeen and frame == escapeSeen + 360 then copDuty(T, "cleared +6s (after cool-down)"); T.quit() end
    end },
  { at = 1500, done = true },
}

-- cops_box [to=off]: get out (E), steal a traffic car, sit still. The cops
-- should brake as they close in and stop around the car (boxed in), not
-- ram it: FAILs unless the first cop within 10 m of the car is slower than
-- 8 m/s and the car is shoved less than 3 m, and we're busted. to=off
-- turns the braking off (the game's own chase): the control, must FAIL.
local function copsBoxSteal(T)
  T.log("on foot after E: %s", tostring(onfootApi().isOnFoot()))
  local own, here, t = T.carPos(), onfootApi().getPosition(), nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local p = amb:GetMatrix():GetRow(3)
      local d = p:Dist(here)
      if p:Dist(own) > 10 and (t == nil or d < t.dist) then t = { amb = amb, dist = d } end
    end
  end
  local m = t.amb:GetMatrix()
  onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
  T.log("steal '%s': %s", tostring(t.amb.Instance:GetName()), tostring(onfootApi().enterCar()))
end
scenarios.cops_box = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      stealAlwaysCounts(T)
      if os.getenv("MODTOWN_TEST_TO") == "off" then modCfg.copsBrake = false; T.log("cop braking OFF (control)") end
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 110, run = function(T)
      copsBoxSteal(T)
      wantedState(T, "after stealing")
      bustWatchStart(110)
      bw.boxCheck, bw.overview = true, true
    end },
  { from = 111, to = 3700, each = function(T, frame)
      bustWatch(T, frame)
      if bw.ended and frame == bw.ended + 1 then bustWatchBox(T) end
      if bw.ended and frame >= bw.ended + 90 then T.quit() end
    end },
  { at = 3700, run = function(T, frame) bustWatchTimeout(T, frame); bustWatchBox(T) end },
  { at = 3790, done = true },
}

-- cops_block [to=off|rev|off_rev]: sit still in your own car on the open road with a
-- wanted level. One cop should drive round the car and stop in front of it
-- (copblock.lua) while the others close in from behind. The bust is held
-- off (bustTime 60 s) while they settle. Verdict: within 25 s of the first
-- cop arriving, a chasing cop stands (under 1.5 m/s for 1 s) within a cone
-- ahead of the car (4-16 m ahead of its centre, within 20 degrees of its
-- facing); the cops didn't ram (first cop within 10 m under 8 m/s, car
-- shoved under 3 m). Then a real UP for 3 s: how far the car gets
-- (measured), and with the normal bustTime back, we must be busted.
-- to=off: no blocking (the plain box-in), the control: must FAIL. rev:
-- the car faces the other way along the same road.
-- Shots: cop_arrived, block_view (chase camera), block_overhead,
-- drive_mid, drive_end, busted_moment (from above).
local cb
local function carFrame()
  local m = Player.Car.Instance:GetMatrix()
  local f = m:GetRow(2)
  local fl = math.sqrt(f.x * f.x + f.z * f.z)
  local fwd = Vector3(-f.x / fl, 0, -f.z / fl)  -- cars face -Z
  return m:GetRow(3), fwd, Vector3(-fwd.z, 0, fwd.x)
end
-- every chasing cop relative to the car: { i, lz (ahead), lx (right), v, cone }
local function copsAroundCar()
  local pos, fwd, right = carFrame()
  local out = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local r = cop.Car.Instance:GetMatrix():GetRow(3) - pos
      local lz, lx = r.x * fwd.x + r.z * fwd.z, r.x * right.x + r.z * right.z
      local cone = lz >= 4 and lz <= 16 and math.abs(lx) <= lz * math.tan(math.rad(20))
      out[#out + 1] = { i = i, lz = lz, lx = lx, v = velMps(cop.Car), cone = cone }
    end
  end
  return out
end
local function copsBlockWatch(T, frame)
  if not cb or not bw or bw.ended then return end
  local now = os.clock()
  local dt = cb.last and (now - cb.last) or 0
  cb.last = now
  local cops = copsAroundCar()
  local blockStats, blocker = onfootApi().copblock.stats()
  if (frame - bw.start) % 60 == 30 then
    local parts = {}
    for _, c in ipairs(cops) do
      parts[#parts + 1] = string.format("#%d ahead %.1f right %.1f %.1fm/s%s%s", c.i, c.lz, c.lx, c.v, c.cone and " CONE" or "",
                                        (blocker and blocker.i == c.i) and (" blocker:" .. tostring(blocker.phase)) or "")
    end
    T.log("BLOCK +%ds %s | picked %d pass %d block %d hold %d stuck %d noRoom %d released %d (last: %s) why %s | %s", (frame - bw.start) // 60, cb.phase,
          blockStats.picked, blockStats.passFrames, blockStats.blockFrames, blockStats.holdFrames, blockStats.stuck, blockStats.noRoom, blockStats.released,
          tostring(blockStats.lastRelease), tostring(blockStats.why), #parts > 0 and table.concat(parts, " | ") or "none chasing")
  end
  local pos, fwd = carFrame()
  local function overhead()
    local p = cb.camAt or pos
    aimFreecam(p - cb.camFwd * 4 + Vector3(0, 30, 0), p + cb.camFwd * 6)
  end
  if cb.phase == "wait" then
    local inCone
    for _, c in ipairs(cops) do if c.cone and c.v < 1.5 then inCone = c end end
    cb.inFor = inCone and (cb.inFor + dt) or 0
    local timedOut = bw.arrived and now - bw.arrived > 25
    if cb.inFor >= 1.0 or timedOut then
      cb.phase, cb.f0 = "seen", frame
      local after = bw.arrived and string.format("%.1f s after the first cop got within 15 m", now - bw.arrived) or "no cop arrived"
      if inCone and cb.inFor >= 1.0 then
        T.log("RESULT block: cop #%d stopped %.1f m ahead, %.1f m to the side (%.0f deg), %s; picked %d, stuck %d, no room %d",
              inCone.i, inCone.lz, inCone.lx, math.deg(math.atan(math.abs(inCone.lx), inCone.lz)),
              after, blockStats.picked, blockStats.stuck, blockStats.noRoom)
      else
        local near = {}
        for _, c in ipairs(cops) do near[#near + 1] = string.format("#%d %.1f ahead %.1f right", c.i, c.lz, c.lx) end
        T.log("RESULT FAIL block: no cop stopped in the cone ahead (%s); cops: %s; picked %d, stuck %d, no room %d (why %s)",
              after, #near > 0 and table.concat(near, ", ") or "none", blockStats.picked, blockStats.stuck, blockStats.noRoom,
              tostring(blockStats.why))
      end
      local ok = bw.impact ~= nil and bw.impact < 8.0 and bw.carMoved < 3.0
      T.log("RESULT %sno ram: first cop within 10 m at %s m/s, car shoved %.1f m, damage +%.0f",
            ok and "" or "FAIL ", bw.impact and string.format("%.1f", bw.impact) or "-", bw.carMoved,
            Player.Car.CarDamage.DamageAmount - bw.dmg0)
      T.log("SHOT block_view")
      cb.camAt, cb.camFwd = pos, fwd
    end
  elseif cb.phase == "seen" then
    if frame == cb.f0 + 20 then onfootApi().setCameraOverride(true) end
    if frame >= cb.f0 + 20 then overhead() end
    if frame == cb.f0 + 40 then T.log("SHOT block_overhead") end
    if frame == cb.f0 + 60 then
      cb.phase, cb.driveT0, cb.driveFrom, cb.driveFwd = "drive", now, pos, fwd
      cb.dmgDrive, cb.maxAhead = Player.Car.CarDamage.DamageAmount, 0
      T.log("KEYS down UP")
    end
  elseif cb.phase == "drive" then
    overhead()
    local r = pos - cb.driveFrom
    cb.maxAhead = math.max(cb.maxAhead, r.x * cb.driveFwd.x + r.z * cb.driveFwd.z)
    -- touching a cop: its centre within the two bodies' reach in front of
    -- the car (half lengths ~2.4 m each, half widths ~1 m; low-speed
    -- contacts don't always register damage)
    for _, c in ipairs(cops) do
      if not cb.touched and c.lz > 0 and c.lz < 5.4 and math.abs(c.lx) < 2.3 then
        cb.touched = { i = c.i, at = cb.maxAhead }
        T.log("drive-off: touching cop #%d (%.1f ahead, %.1f right) after %.1f m (%.1f s)", c.i, c.lz, c.lx, cb.maxAhead, now - cb.driveT0)
      end
    end
    if not cb.hitAt and Player.Car.CarDamage.DamageAmount > cb.dmgDrive + 1 then
      cb.hitAt = cb.maxAhead
      local cop, cd = nil, math.huge
      for _, c in ipairs(cops) do
        local d = math.sqrt(c.lz * c.lz + c.lx * c.lx)
        if d < cd then cop, cd = c, d end
      end
      cb.hitCop = cop and cd < 7.0 and cop or nil
      T.log("drive-off: hit something %.1f m ahead of the start (%.1f s); nearest cop %s", cb.hitAt, now - cb.driveT0,
            cop and string.format("#%d %.1f m ahead, %.1f right", cop.i, cop.lz, cop.lx) or "none")
    end
    if not cb.midShot and now - cb.driveT0 > 1.5 then cb.midShot = true; T.log("SHOT drive_mid") end
    if now - cb.driveT0 > 3.3 then  -- the keys arrive ~0.3 s late
      T.log("KEYS release")
      T.log("RESULT %sdrive-off: %s; the car got %.1f m ahead in 3 s (at most), %.1f m/s now, damage +%.0f",
            (cb.hitCop or cb.touched) and "" or "FAIL ",
            cb.hitCop and string.format("ran into cop #%d after %.1f m", cb.hitCop.i, cb.hitAt)
              or cb.touched and string.format("ran into cop #%d after %.1f m (no damage)", cb.touched.i, cb.touched.at)
              or (cb.hitAt and string.format("hit something (not a cop) after %.1f m", cb.hitAt) or "hit nothing"),
            cb.maxAhead, velMps(Player.Car), Player.Car.CarDamage.DamageAmount - cb.dmgDrive)
      T.log("SHOT drive_end")
      modCfg.bustTime = cb.bustTime
      cb.phase = "bust"
    end
  elseif cb.phase == "bust" then
    overhead()
  end
end
scenarios.cops_block = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      cb = { phase = "wait", inFor = 0, bustTime = modCfg.bustTime }
      local to = os.getenv("MODTOWN_TEST_TO") or ""
      cb.rev = to:find("rev") ~= nil
      if to:find("off") then
        modCfg.copsBlock = false; cb.control = true
        T.log("cop blocking OFF (control)")
      end
      modCfg.bustTime = 60  -- held off while the cops settle; put back after the drive-off
    end },
  { at = 60, run = function(T)
      if not cb.rev then return end
      -- facing the other way along the same road (the cops come from elsewhere)
      local m = Player.Car.Instance:GetMatrix()
      local a, c, p = m:GetRow(0), m:GetRow(2), m:GetRow(3)
      Player.Car:GetICS():SetMatrix(Matrix34(-a.x, -a.y, -a.z, m.m10, m.m11, m.m12, -c.x, -c.y, -c.z, p.x, p.y, p.z))
      T.log("turned round: facing the other way")
    end },
  { at = 90, run = function(T)
      onfootApi().raiseWanted("test crime")
      wantedState(T, "wanted")
      bustWatchStart(90)
    end },
  { from = 91, to = 4500, each = function(T, frame)
      bustWatch(T, frame)
      copsBlockWatch(T, frame)
      if bw.ended and frame == bw.ended + 1 then
        bustWatchBox(T)
        if cb.phase ~= "bust" then T.log("RESULT FAIL wanted level ended in phase %s", cb.phase) end
      end
      if bw.ended and frame >= bw.ended + 90 then T.quit() end
    end },
  { at = 4500, run = function(T, frame) bustWatchTimeout(T, frame); bustWatchBox(T) end },
  { at = 4590, done = true },
}

-- foot_bust [to=off]: get out (E), walk off (put on a pavement 100 m+
-- from the car), get a wanted level and stand still. The cops should come
-- to you, not to the car, stop short of you and bust you. FAILs unless
-- busted within 60 s. to=off: cops chase the car (the old behaviour); the
-- control, must FAIL (NOT BUSTED, cops at the car).
scenarios.foot_bust = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      if os.getenv("MODTOWN_TEST_TO") == "off" then
        modCfg.copsChaseOnFoot = false; modCfg.copsBrake = false
        T.log("cops chase on foot OFF (control)")
      end
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 110, run = function(T)
      local api = onfootApi()
      T.log("on foot after E: %s", tostring(api.isOnFoot()))
      -- the nearest pavement 100 m+ off (the respawn fallback, without the
      -- city's anchors)
      local spots, dist = modCfg.respawnSpots, modCfg.respawnFallbackDistance
      modCfg.respawnSpots, modCfg.respawnFallbackDistance = {}, 100
      local spot = api.respawnSpotFor("busted", api.getPosition())
      modCfg.respawnSpots, modCfg.respawnFallbackDistance = spots, dist
      if spot then api.placePed(spot.walk) end
      T.log("ped at %s, %.0f m from the car", T.vecStr(api.getPosition()), api.getPosition():Dist(T.carPos()))
    end },
  { at = 140, run = function(T)
      onfootApi().raiseWanted("test crime")
      wantedState(T, "wanted on foot")
      bustWatchStart(140)
      bw.overview = true
      T.log("SHOT on_foot_wanted")
    end },
  { from = 141, to = 3740, each = function(T, frame)
      bustWatch(T, frame)
      if bw.ended and frame == bw.ended + 1 then
        bustWatchBox(T)
        local api = onfootApi()
        T.log("RESULT busted on foot %s, %.0f m from the car", tostring(api.isOnFoot()), api.getPosition():Dist(T.carPos()))
      end
      if bw.ended and frame >= bw.ended + 90 then T.quit() end
    end },
  { at = 3740, run = function(T, frame) bustWatchTimeout(T, frame); bustWatchBox(T) end },
  { at = 3830, done = true },
}

-- cop_hit: a police car hitting the on-foot player hurts by its speed in
-- m/s (it used vehCarSim.Speed, mph: 2.24x too hard). Get out (E), stand
-- in the road 25 m ahead of the car, wanted, with the cops' braking off
-- and busts off; once a cop is within 60 m and driving over 8 m/s the ped
-- steps into its path (chasing cops stop ~5 m short of you even
-- unbraked: their route's finish radius). Damage is set to 1 per m/s;
-- logs the health lost against the nearest cop's speed (m/s from its
-- velocity, and CarSim.Speed) the frame before. FAILs if never hit in
-- 60 s or the damage is off the cop's m/s speed by more than 30 %.
local ch
scenarios.cop_hit = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      modCfg.copsBrake, modCfg.copsChaseOnFoot, modCfg.bustTime, modCfg.hitDamagePerMps = false, true, 999, 1.0
      modCfg.trafficYields = false
      ch = {}
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 110, run = function(T)
      local m = Player.Car.Instance:GetMatrix()
      onfootApi().placePed(m:GetRow(3) - m:GetRow(2) * 25)  -- cars face -Z
      T.log("on foot %s, ped at %s", tostring(onfootApi().isOnFoot()), T.vecStr(onfootApi().getPosition()))
    end },
  { at = 140, run = function(T) onfootApi().raiseWanted("test crime"); T.log("SHOT cop_hit_wanted") end },
  { from = 141, to = 3700, each = function(T, f)
      local api = onfootApi()
      local p, h = api.getPosition(), api.getHealth()
      if ch.lastHealth and h < ch.lastHealth and not ch.done and ch.v then
        local lost = ch.lastHealth - h
        local ratio = lost / math.max(ch.v, 0.01)
        T.log("RESULT cop_hit: health -%.1f; nearest cop %.1f m away at %.1f m/s (CarSim.Speed %.1f) the frame before: %.2f health per m/s (set 1.0)",
              lost, ch.d, ch.v, ch.mph, ratio)
        if math.abs(ratio - 1) > 0.3 then T.log("RESULT FAIL cop_hit: damage doesn't follow the cop's m/s speed") end
        T.log("SHOT cop_hit")
        ch.done = f
      end
      ch.lastHealth = h
      ch.d = nil
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        local car = cop and cop.Car
        if car then
          local m = car.Instance:GetMatrix()
          local d = m:GetRow(3):Dist(p)
          if not ch.d or d < ch.d then
            local vel, r2 = car:GetICS().Velocity, m:GetRow(2)
            ch.d, ch.v, ch.mph, ch.m = d, math.abs(vel.x * r2.x + vel.y * r2.y + vel.z * r2.z), car.CarSim.Speed, m
          end
        end
      end
      -- chasing cops stop ~5 m short of you even unbraked (their route's
      -- finish radius), so step into the path of one that's still driving
      if ch.placed and f > ch.placed + 120 then ch.placed = nil end
      if not ch.done and not ch.placed and ch.d and ch.d < 60 and ch.v > 8 then
        local spot = ch.m:GetRow(3) - ch.m:GetRow(2) * (ch.v * 0.4 + 4)  -- cars face -Z
        api.placePed(spot)
        ch.placed = f
        T.log("stepped into the path of a cop doing %.1f m/s, %.1f m ahead of it", ch.v, ch.v * 0.4 + 4)
      end
      if f % 120 == 0 and not ch.done then T.log("f%d nearest cop %.0f m, %.1f m/s", f, ch.d or -1, ch.v or -1) end
      if ch.done and f >= ch.done + 60 then T.quit() end
    end },
  { at = 3700, run = function(T) if not ch.done then T.log("RESULT FAIL cop_hit: no cop hit you in 60 s") end end },
  { at = 3720, done = true },
}

-- foot_escape: on foot and wanted, standing still doesn't lose the cops
-- (even with no escape distance), running away (real UP + handbrake =
-- run) does. Like wanted_escape, the escape distance is shrunk: this
-- checks the distance rule, not whether you can outrun a car. That rule
-- is the one cars use; on foot it applies only with copSight off (with it
-- on, cops have to lose sight of you: foot_hide), so this turns it off.
scenarios.foot_escape = {
  { at = 30, run = function(T) placeOnOpenRoad(T); modCfg.copSight = false; T.log("copSight off (the distance rule)") end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 110, run = function(T)
      T.log("on foot after E: %s", tostring(onfootApi().isOnFoot()))
      modCfg.copCooldown = 4.0
      onfootApi().raiseWanted("test crime")
      copDuty(T, "wanted")
    end },
  { at = 170, run = function(T) copDuty(T, "+1s"); modCfg.escapeDistance = 0; modCfg.escapeTime = 2.0 end },
  { at = 380, run = function(T)
      local w = onfootApi().getWanted()
      T.log("RESULT %sstood still 3.5 s with escape distance 0: wanted %d", w > 0 and "" or "FAIL ", w)
      T.log("KEYS down SPACE")
      T.log("KEYS down UP")
      T.escapeFrom = onfootApi().getPosition()
    end },
  { from = 381, to = 1500, each = function(T, frame)
      if not escapeSeen and onfootApi().getWanted() == 0 then
        escapeSeen = frame
        T.log("KEYS release")
        copDuty(T, "cleared")
        T.log("RESULT lost them on foot after %.1f s of running, %.1f m", (frame - 380) / 60,
              onfootApi().getPosition():Dist(T.escapeFrom))
        T.log("SHOT lost_on_foot")
      end
      if not escapeSeen and frame == 800 then T.log("KEYS release"); T.log("RESULT FAIL still wanted after 7 s of running") end
      if escapeSeen and frame == escapeSeen + 360 then copDuty(T, "cleared +6s (after cool-down)"); T.quit() end
    end },
  { at = 1500, done = true },
}

-- escaping on foot (copsight): sight_probe, foot_hide (footescape.lua)
require("scripts/ModtownAutotest/footescape").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- moving the on-foot ped far (teleport.lua): foot_teleport
require("scripts/ModtownAutotest/teleport").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- wanted stars (stars.lua): stars_climb, stars_unseen, stars_escape, stars_cops
require("scripts/ModtownAutotest/stars").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- stealing police cars (copsteal.lua): copsteal_stopped, copsteal_chasing, copsteal_moving
require("scripts/ModtownAutotest/copsteal").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- crime verdicts (crimes.lua): ped_hit_cop, ped_hit_car, traffic_hit
require("scripts/ModtownAutotest/crimes").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- respawn fixes (respawnfix.lua): bust_reverse, respawn_level, enter_level, bust_away, drown
require("scripts/ModtownAutotest/respawnfix").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- a real chase at 4-5 stars, driven with real keys (chase.lua): stars_run
require("scripts/ModtownAutotest/chase").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- respawn anchors per city (anchors.lua): respawn_anchors
require("scripts/ModtownAutotest/anchors").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- fair busts on foot (busts.lua): foot_alongside
require("scripts/ModtownAutotest/busts").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- driving into a kerb, traffic cars against a stock car (kerb.lua): kerb_hit
require("scripts/ModtownAutotest/kerb").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- how a stolen car's cameras frame it (camview.lua): cam_view
require("scripts/ModtownAutotest/camview").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- car-theft orders (carjobs.lua): job_probe, car_job
require("scripts/ModtownAutotest/carjobs").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- taxi fares and hot orders (taxijobs.lua, with carjobs.lua's helpers): taxi_fare, hot_order
require("scripts/ModtownAutotest/taxijobs").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- fragile deliveries and getaway jobs (jobtypes.lua, with carjobs.lua's and taxijobs.lua's helpers): delivery_job, getaway_job
require("scripts/ModtownAutotest/jobtypes").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
})
-- route guidance for the jobs (routes.lua, job-routes; the chase autopilot drives): route_probe, job_route
require("scripts/ModtownAutotest/routes").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
  chase = require("scripts/ModtownAutotest/chase"),
})

-- the player README's controls with real keys (controls.lua): readme_keys
require("scripts/ModtownAutotest/controls").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})

-------------------------------------------------------------------------------
-- chaos: a long random play session with real keys, to find crashes, hangs
-- and broken states nobody scripted. Runs for MODTOWN_TEST_TO minutes
-- (default 10; run-batch: 'chaos city=london to=15', with -TimeoutSec
-- above that). The runner reports crashes/hangs; the scenario itself logs
-- "CHECK FAIL <rule>: ..." whenever an always-true rule breaks, and a
-- RESULT line with counts at the end. MODTOWN_TEST_SEED repeats a run's
-- choices (the game's own traffic still differs).
-------------------------------------------------------------------------------
local chaos
local function chaosLog(fmt, ...) log("chaos %5.1fs " .. fmt, os.clock() - chaos.t0, ...) end

local function chaosFail(rule, fmt, ...)
  chaos.fails[rule] = (chaos.fails[rule] or 0) + 1
  if chaos.fails[rule] <= 3 then -- don't flood the log
    log("CHECK FAIL %s: " .. fmt, rule, ...)
    if chaos.fails[rule] == 1 then log("SHOT fail_%s", rule) end
  end
end

local function groundAt(pos)
  local hit = PHYS:Collide(pos + Vector3(0, 3, 0), pos - Vector3(0, 30, 0))
  return hit and hit.Point.y or nil
end

local function movingTrafficNear(pos, minSpeed, radius)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 and amb.Speed >= minSpeed then
      local d = amb:GetMatrix():GetRow(3):Dist(pos)
      if d < radius and (best == nil or d < best.d) then best = { amb = amb, d = d } end
    end
  end
  return best
end

-- Each action: when it may run, and a start function returning how long it
-- lasts (s). Keys it holds are released before the next action.
local chaosActions = {
  { name = "drive", foot = false, w = 5, start = function(T)
      T.log("KEYS down UP")
      local r = math.random()
      if r < 0.3 then T.log("KEYS down LEFT") elseif r < 0.6 then T.log("KEYS down RIGHT") end
      if math.random() < 0.2 then T.log("KEYS down SPACE") end -- handbrake turns
      return 2 + math.random() * 6
    end },
  { name = "stop_and_exit", foot = false, w = 3, start = function(T)
      chaos.wantExit = true
      return 7
    end },
  { name = "walk", foot = true, w = 4, start = function(T)
      T.log("KEYS down UP")
      if math.random() < 0.5 then T.log("KEYS down SPACE") end
      if math.random() < 0.4 then T.log("KEYS down " .. (math.random() < 0.5 and "LEFT" or "RIGHT")) end
      return 1 + math.random() * 4
    end },
  { name = "jump", foot = true, w = 3, start = function(T)
      if math.random() < 0.6 then T.log("KEYS down UP"); T.log("KEYS down SPACE") end
      T.log("KEYS tap LSHIFT")
      return 1.5
    end },
  { name = "dive", foot = true, w = 2, start = function(T)
      if math.random() < 0.5 then T.log("KEYS down RIGHT") end
      T.log("KEYS tap LCTRL")
      return 3
    end },
  { name = "toggle_view", foot = nil, w = 1, start = function(T)
      T.log("KEYS tap C")
      return 1
    end },
  { name = "steal_traffic", foot = true, w = 3, start = function(T)
      local api = onfootApi()
      local near = nearestAmbient(api.getPosition())
      if not near or near.dist > 80 or near.amb.Instance.Flags == 0 then chaosLog("no traffic near"); return 0.5 end
      local m = near.amb:GetMatrix()
      api.placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("KEYS tap E")
      chaosLog("stealing '%s' %.0f m away", tostring(near.amb.Instance:GetName()), near.dist)
      return 2
    end },
  { name = "back_to_own_car", foot = true, w = 1, start = function(T)
      local m = Player.Car.Instance:GetMatrix()
      onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("KEYS tap E")
      return 2
    end },
  { name = "stand_in_traffic", foot = true, w = 2, start = function(T)
      local api = onfootApi()
      local car = movingTrafficNear(api.getPosition(), 6, 150)
      if not car then chaosLog("no moving traffic"); return 0.5 end
      local m = car.amb:GetMatrix()
      api.placePed(m:GetRow(3) - m:GetRow(2) * 10.0) -- 10 m ahead (cars face -Z)
      chaosLog("standing in front of a car doing %.1f m/s", car.amb.Speed)
      return 4
    end },
  { name = "wanted", foot = nil, w = 1, start = function(T)
      onfootApi().raiseWanted("chaos")
      return 0.5
    end },
}

local function pickChaosAction(onFoot)
  local total, pool = 0, {}
  for _, a in ipairs(chaosActions) do
    if a.foot == nil or a.foot == onFoot then table.insert(pool, a); total = total + a.w end
  end
  local r = math.random() * total
  for _, a in ipairs(pool) do
    r = r - a.w
    if r <= 0 then return a end
  end
  return pool[#pool]
end

local function chaosChecks(T)
  local api = onfootApi()
  if Player == nil or Player.Car == nil then chaosFail("player", "no player car"); return end
  local health = api.getHealth()
  if health < 0 or health > modCfg.maxHealth then chaosFail("health", "health %s", tostring(health)) end
  local carSpeed = math.abs(T.carSpeed())
  if api.isOnFoot() then
    local p = api.getPosition()
    if p == nil or p.x ~= p.x or p.y ~= p.y then chaosFail("ped_pos", "position %s", vecStr(p)); return end
    local g = groundAt(p)
    if g and not api.isInAir() and math.abs(p.y - g) > 1.5 then
      chaosFail("ped_ground", "ped %.2f m off the ground at %s", p.y - g, vecStr(p))
    end
    -- the parked car must stay put (a knock from traffic is allowed briefly).
    -- By its place too: wedged against a wall it shakes, metres a second and no way
    if carSpeed > 2 then
      local m = Player.Car:GetICS():GetMatrix()
      local at = m:GetRow(3)
      if chaos.carMovingFor == 0 then chaos.carFrom = at end
      chaos.carMovingFor = chaos.carMovingFor + 1
      if chaos.carMovingFor >= 3 then
        local gone = at:Dist(chaos.carFrom)
        local what = gone > 3 and chaosFail or function(_, ...) chaosLog("parked car shakes: " .. string.format(...)) end
        what("parked_car", "parked car moving %.1f m/s for %d s, %.1f m gone, upright %.2f, at %s", carSpeed, chaos.carMovingFor, gone, m:GetRow(1).y, vecStr(at))
      end
    else chaos.carMovingFor = 0 end
  else
    chaos.carMovingFor = 0
  end
  local pf = AIMAP.PoliceForce
  local ok, chasers = pcall(function() return pf:GetNumChasers(Player.Car) end)
  if ok and chasers and chasers > (tonumber(HookConfig.Get("MaximumCopsLimit")) or 3) and (tonumber(HookConfig.Get("MaximumCopsLimit")) or 3) > 0 then
    chaosFail("cop_limit", "%d cops chasing", chasers)
  end
  -- player car fell out of the world
  local cp = T.carPos()
  local cg = groundAt(cp)
  if cp.y < -50 then chaosFail("car_fell", "car at %s", vecStr(cp)) end
end

local function chaosTick(T, f)
  local now = os.clock()
  local api = onfootApi()
  if chaos == nil then
    local seed = tonumber(os.getenv("MODTOWN_TEST_SEED") or "") or os.time()
    math.randomseed(seed)
    local minutes = tonumber(os.getenv("MODTOWN_TEST_TO") or "") or 10
    chaos = { t0 = now, stopAt = now + minutes * 60, nextCheck = now + 1, actionEnds = now,
              counts = {}, fails = {}, carMovingFor = 0, nextStat = now + 30 }
    log("chaos: seed %d, %.0f minutes, city %s", seed, minutes, tostring(MMSTATE.CityName))
  end
  if now >= chaos.nextCheck then
    chaos.nextCheck = now + 1
    local ok, err = pcall(chaosChecks, T)
    if not ok then chaosFail("check_error", "%s", tostring(err)) end
  end
  if now >= chaos.nextStat then
    chaos.nextStat = now + 30
    chaosLog("state: %s, health %d, wanted %d, car '%s' %.1f m/s, ped %s", api.isOnFoot() and "on foot" or "driving",
             math.floor(api.getHealth()), api.getWanted(), tostring(Player.Car.CarDamage.Name),
             T.carSpeed(), tostring(api.getPedName()))
  end
  -- stop_and_exit: wait until slow enough, then E
  if chaos.wantExit and math.abs(T.carSpeed()) < modCfg.maxExitSpeed * 0.8 then
    chaos.wantExit = false
    T.log("KEYS tap E")
  end
  -- the mouse all the while: small and wild turns, clicks (feel; not with a hook without it)
  if type(ioMouse.Hold) == "function" and now >= (chaos.nextMouse or 0) and now < chaos.stopAt then
    chaos.nextMouse = now + 0.3 + math.random() * 1.2
    chaos.mouse = (chaos.mouse or 0) + 1
    local far = math.random() < 0.2 and 2500 or 300
    T.log("MOUSE move %d %d %d", math.random(-far, far), math.random(-far // 3, far // 3), math.random(20, 200))
    if math.random() < 0.15 then T.log("MOUSE click %s", math.random() < 0.8 and "LEFT" or "RIGHT") end
    if math.random() < 0.04 then T.log("MOUSE down LEFT") end  -- (up with the action's keys)
  end
  if now < chaos.actionEnds then return end
  T.log("KEYS release")
  chaos.wantExit = false
  if now >= chaos.stopAt then
    local parts = {}
    for name, n in pairs(chaos.counts) do table.insert(parts, name .. "=" .. n) end
    table.sort(parts)
    local failParts, failTotal = {}, 0
    for rule, n in pairs(chaos.fails) do table.insert(failParts, rule .. "=" .. n); failTotal = failTotal + n end
    T.log("RESULT chaos %.1f min: actions %s; mouse %d, check fails %d %s", (now - chaos.t0) / 60,
          table.concat(parts, " "), chaos.mouse or 0, failTotal, table.concat(failParts, " "))
    chaos.actionEnds = math.huge
    chaos.quitAt = f + 90 -- let the last screenshot/keys finish
    return
  end
  if api.isDown() or api.isInAir() then chaos.actionEnds = now + 0.5; return end
  local a = pickChaosAction(api.isOnFoot())
  chaos.counts[a.name] = (chaos.counts[a.name] or 0) + 1
  -- (half the time W A S D instead of the arrows)
  local real, wasd = T.log, modCfg.wasd == true and math.random() < 0.5
  local t = wasd and setmetatable({ log = function(fmt, ...)
    local k = tostring(fmt):match("^KEYS down (%u+)$")
    local to = ({ UP = "W", LEFT = "A", DOWN = "S", RIGHT = "D" })[k]
    if to then real("KEYS down " .. to) else real(fmt, ...) end
  end }, { __index = T }) or T
  local ok, dur = pcall(a.start, t)
  if not ok then chaosFail("action_error", "%s: %s", a.name, tostring(dur)); dur = 1 end
  chaos.actionEnds = now + (dur or 1)
end

scenarios.chaos = {
  { at = 30, run = function(T) placeOnOpenRoad(T); chaos = nil end },
  { from = 60, to = 1e9, each = function(T, f)
      if chaos and chaos.quitAt and f >= chaos.quitAt then T.quit() end
      chaosTick(T, f)
    end },
  { at = 1e9, done = true },
}

-------------------------------------------------------------------------------
-- play: turn-based play for an agent (tools/play.ps1). The game stays
-- paused (ROOT.Paused) between commands. Commands arrive one per line in
-- modtown_play_in.txt as "<id> <command>"; each reply is a block in
-- modtown_play_out.txt ending "<id> done", plus a screenshot
-- modtown_shot_p<id>.png. Commands:
--   step <seconds> [KEY ...]   run the game that long holding those keys
--   tap <KEY> [seconds]        tap a key, then run (default 0.5 s)
--   look                       state + screenshot, game stays paused
--   api <exitCar|enterCar|raiseWanted>
--   map <0|1|2>                the HUD map off / small / big (the map key)
--   garage [name]              the car put on the approach to that car-order garage
--   cash <n>                   set the career's cash
--   near <m>                   the car put that far before the mission's next stop
--   quit
--   and for missions: playmore.lua's (missions, set, auto, stunts, chase, noise, walk, behind, carat, stars)
-- Keys are GameKeys.ps1 names (UP DOWN LEFT RIGHT SPACE LSHIFT LCTRL E C ...).
-- Quits after 10 minutes without a command.
-------------------------------------------------------------------------------
local play = nil

local function playState()
  local api = onfootApi()
  local lines = {}
  local function add(fmt, ...) table.insert(lines, string.format(fmt, ...)) end
  local here = api.isOnFoot() and api.getPosition() or T.carPos()
  local m = Player.Car.Instance:GetMatrix()
  local fwd = api.isOnFoot() and Vector3(math.sin(api.getHeading()), 0, math.cos(api.getHeading())) or (m:GetRow(2) * -1.0)
  add("mode: %s%s", api.isOnFoot() and "on foot" or "driving", api.isFirstPerson() and " (first person)" or "")
  add("position: %s, facing (%.2f, %.2f) [x/z], city %s", vecStr(here), fwd.x, fwd.z, tostring(MMSTATE.CityName))
  add("health %d, wanted %d, %s%s", math.floor(api.getHealth()), api.getWanted(),
      api.isDown() and "knocked down/diving, " or "", api.isInAir() and "in the air, " or "")
  if api.getWanted() > 0 then
    local wi = api.wantedInfo()
    add("chase: escape count %.1f/%.1f s beyond %.0f m | sight %s (lose time %.1f s) | bust timer %.2f/%.2f s x%.2f | lost by %s",
        wi.calmFor or 0, wi.escapeTime or 0, wi.escapeDistance or 0, tostring(wi.sight), wi.carSightLoseTime or 0,
        wi.bustedFor or 0, wi.bustTime or 0, wi.bustRate or 1, tostring(wi.lostBy))
  end
  add("car: '%s' at %s, speed %.1f m/s, %.1f m away", tostring(Player.Car.CarDamage.Name), vecStr(T.carPos()),
      T.carSpeed(), T.carPos():Dist(here))
  local function bearing(p)
    local d = p - here
    local ang = math.deg(math.atan(d.x * fwd.z - d.z * fwd.x, d.x * fwd.x + d.z * fwd.z))
    -- +X is to the right when facing -Z (checked against screenshots), so a
    -- positive cross product here means the target is on the left
    return string.format("%.0f m, %s %.0f deg", math.sqrt(d.x * d.x + d.z * d.z), ang >= 0 and "left" or "right", math.abs(ang))
  end
  local near = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local p = amb:GetMatrix():GetRow(3)
      if p:Dist(here) < 120 then table.insert(near, { d = p:Dist(here), s = string.format("%s (%s, %.1f m/s)", amb.Instance:GetName(), bearing(p), amb.Speed) }) end
    end
  end
  table.sort(near, function(a, b) return a.d < b.d end)
  local list = {}
  for k = 1, math.min(4, #near) do list[k] = near[k].s end
  add("traffic: %s", #list > 0 and table.concat(list, "; ") or "none within 120 m")
  local cops = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      if p:Dist(here) < 300 then table.insert(cops, { d = p:Dist(here), s = string.format("cop #%d (%s%s)", i, bearing(p), cop.InPursuit and ", chasing" or "") }) end
    end
  end
  table.sort(cops, function(a, b) return a.d < b.d end)
  local clist = {}
  for k = 1, math.min(3, #cops) do clist[k] = cops[k].s end
  add("police: %s", #clist > 0 and table.concat(clist, "; ") or "none within 300 m")
  -- play tests: wanted rules and nearest chasing cop at any range
  local wi = api.wantedInfo and api.wantedInfo() or {}
  local nc, nAll, nChasing = 1e9, 1e9, 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      if d < nAll then nAll = d end
      if cop.InPursuit then nChasing = nChasing + 1; if d < nc then nc = d end end
    end
  end
  add("WANTEDINFO stars %s heat %.0f calm %.1f/%.1f escDist %.0f nearestChasing %.0f (%d chasing) nearestAny %.0f bustTime %.2f ram %s hud '%s'",
      tostring(wi.stars), wi.heat or -1, wi.calmFor or -1, wi.escapeTime or -1, wi.escapeDistance or -1, nc, nChasing, nAll,
      wi.bustTime or -1, tostring(wi.ram), tostring(wi.hud))
  local car = Player.Car.Instance:GetMatrix()
  add("carUp %.2f carY %.1f", car:GetRow(1).y, car:GetRow(3).y)
  -- play-test: job line, order, cash (what the HUD should be showing)
  pcall(function()
    local js = api.jobs and api.jobs.state()
    local o = js and js.order
    add("JOB line2 '%s' | order %s | cash %s (file %s)", tostring(js and js.line),
        o and string.format("%s%s $%d to %s at %s", o.hot and "HOT " or "", tostring(o.label), o.pay or 0, tostring(o.garage and o.garage.name), o.garage and vecStr(o.garage.pos) or "?") or "none",
        tostring(api.persist and api.persist.cash()), tostring(api.persist and api.persist.file()))
    local g = api.jobs.garages()
    local gl = {}
    for _, gg in ipairs(g or {}) do gl[#gl + 1] = string.format("%s %.0f m", tostring(gg.name), gg.pos:Dist(here)) end
    add("garages: %s", table.concat(gl, ", "))
    -- the other jobs: phase, where the pick-up / drop-off is (straight line, from your heading)
    local parts = {}
    local function jobPart(name, st, j)
      if not j then return end
      local spot = j.spot and (j.spot.kerb or j.spot.pos)
      local dest = j.dest and (j.dest.kerb or j.dest.pos)
      parts[#parts + 1] = string.format("%s %s: pick-up %s, drop-off %s", name, tostring(j.phase),
        spot and bearing(spot) or "-", dest and bearing(dest) or "-")
    end
    local ts = api.jobs.taxi.state(); if ts then jobPart("taxi", ts, ts.fare) end
    local ds = api.jobs.delivery.state(); if ds then jobPart("cargo", ds, ds.job) end
    local gs = api.jobs.getaway.state(); if gs then jobPart("getaway", gs, gs.job) end
    local ms = api.jobs.missions.state(); local mm = ms and ms.m
    if mm then
      local function at(p) return p and string.format("%s (%.0f, %.0f)", bearing(p), p.x, p.z) or "-" end
      parts[#parts + 1] = string.format("mission %d %s: pick-up %s, car %s, bank %s, dest %s", mm.n, tostring(mm.phase),
        at(mm.spot and mm.spot.kerb), at(mm.at), at(mm.job and mm.job.kerb), at(mm.dest and mm.dest.kerb))
    end
    require("scripts/ModtownAutotest/playmore").state(add)
    if #parts > 0 then add("JOBS %s", table.concat(parts, " | ")) end
    -- the shown route: the word, and where the map's pink turn icon is and points (from your heading)
    local rs = api.jobs.route.state()
    local g = rs and rs.shown
    if g then
      local turnDir = "-"
      if g.turnOut then
        local o = g.turnOut
        local a = math.deg(math.atan(o.x * fwd.z - o.z * fwd.x, o.x * fwd.x + o.z * fwd.z))
        turnDir = string.format("%s %.0f deg", a >= 0 and "left" or "right", math.abs(a))
      end
      add("ROUTE word %s in %.0f m, total %.0f, back %s, edge %s off %.1f m | turn at %s, pink points %s | %s",
          tostring(g.word), g.turnDist or -1, g.total or -1, tostring(g.back), tostring(g.edge), g.off or -1,
          g.turnAt and bearing(g.turnAt) or "-", turnDir, api.jobs.route.junctionText(g, 4))
    end
  end)
  log("PLAYINFO %s | %s", lines[#lines-1], lines[#lines])
  return lines
end

local function playReply(lines)
  local f = io.open("modtown_play_out.txt", "a")
  if f then
    for _, l in ipairs(lines) do f:write(l, "\n") end
    f:write(string.format("%d done\n", play.id))
    f:close()
  end
end

local function playFinish()
  ROOT.Paused = true
  log("SHOT p%d", play.id)
  local ok, lines = pcall(playState)
  if not ok then lines = { "state error: " .. tostring(lines) } end
  table.insert(lines, 1, string.format("%d result:", play.id))
  table.insert(lines, string.format("screenshot: modtown_shot_p%d.png", play.id))
  log("play %d finished", play.id)
  play.busy = nil
  play.replyAt = os.clock() + 0.6 -- after the screenshot is taken
  play.pendingReply = lines
end

local function playCommand(id, cmd)
  play.id, play.lastCommand = id, os.clock()
  log("play %d: %s", id, cmd)
  local words = {}
  for w in cmd:gmatch("%S+") do table.insert(words, w) end
  local verb = (words[1] or ""):lower()
  if verb == "step" then
    local secs = math.max(0.1, math.min(10, tonumber(words[2]) or 1))
    local keys = {}
    for k = 3, #words do keys[#keys + 1] = words[k]:upper() end
    ROOT.Paused = false
    for _, k in ipairs(keys) do log("KEYS down %s", k) end
    -- the runner polls the log every 250 ms; allow for it at both ends
    play.busy = { releaseAt = os.clock() + secs + 0.25, endAt = os.clock() + secs + 0.6 }
  elseif verb == "tap" then
    local secs = math.max(0.1, math.min(10, tonumber(words[3]) or 0.5))
    ROOT.Paused = false
    log("KEYS tap %s", (words[2] or ""):upper())
    play.busy = { releaseAt = os.clock() + secs + 0.25, endAt = os.clock() + secs + 0.6 }
  elseif verb == "look" then
    playFinish()
  elseif verb == "api" then
    local api = onfootApi()
    local fn = words[2] and api[words[2]]
    if type(fn) ~= "function" then
      play.pendingReply, play.replyAt = { "unknown api '" .. tostring(words[2]) .. "'" }, os.clock()
      return
    end
    ROOT.Paused = false
    local ok, res = pcall(fn, words[3])
    log("api %s -> %s %s", words[2], tostring(ok), tostring(res))
    play.busy = { releaseAt = os.clock() + 0.3, endAt = os.clock() + 0.5 }
  elseif verb == "garage" then
    -- play-test shortcut: the car put on the approach to a car-order garage
    -- (as the save_progress test does), to try the pay-off there
    local CJ = require("scripts/ModtownAutotest/carjobs").h
    local found
    for _, g in ipairs(onfootApi().jobs.garages() or {}) do
      if not found or (words[2] and tostring(g.name):lower() == words[2]:lower()) then found = g end
    end
    if found then
      local lane, dir = CJ.approachLine(found)
      pcall(CJ.placeCar, lane, dir)
      log("play: car put at the '%s' garage", tostring(found.name))
    end
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 0.5 }
  elseif verb == "near" then
    -- near <m>: the car put that far before the mission's next stop, on the road along its kerb
    local CJ = require("scripts/ModtownAutotest/carjobs").h
    local ms = onfootApi().jobs.missions.state(); local mm = ms and ms.m
    local s = mm and ((mm.phase == "meet" and mm.spot) or (mm.phase == "bank" and mm.job) or mm.dest or mm.spot)
    if s then
      local lane = CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
      pcall(CJ.placeCar, lane - s.fwd * (tonumber(words[2]) or 40), s.fwd)
    end
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 0.5 }
  elseif verb == "goto" then
    -- play-fixes-5 shortcut: goto <x> <z> [heading deg]: the car (or the
    -- ped, on foot) put on the ground there, facing (sin h, cos h)
    local x, z, h = tonumber(words[2]), tonumber(words[3]), math.rad(tonumber(words[4]) or 0)
    if x and z then
      -- (short rays only, crash A: 4 m steps down from 80 m)
      local y = 0
      for top = 80, -20, -4 do
        local hit = PHYS:Collide(Vector3(x, top, z), Vector3(x, top - 4, z))
        if hit then y = hit.Point.y; break end
      end
      local api = onfootApi()
      if api.isOnFoot() then
        pcall(api.placePed, Vector3(x, y, z), h)
      else
        local CJ = require("scripts/ModtownAutotest/carjobs").h
        pcall(CJ.placeCar, Vector3(x, y + 0.5, z), Vector3(math.sin(h), 0, math.cos(h)))
      end
      log("play: put at %.1f, %.1f, %.1f facing %.0f deg", x, y, z, math.deg(h))
    end
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 0.8 }
  elseif verb == "map" then
    -- the HUD map as the player's map key shows it: 0 off, 1 small, 2 big
    local mode = tonumber(words[2]) or 1
    pcall(function() Player.HUD.Map:SetMapMode(mode) end)
    -- (run a few frames: a paused game doesn't redraw, the shot would be stale)
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 0.3 }
  elseif verb == "near" then
    -- play-test 24 shortcut: the car put `m` m (default 120) before a job's
    -- pick-up or drop-off on its approach lane, to play the end of a job
    -- without driving the whole way: near <taxi|cargo|getaway> <pick|drop> [m]
    local CJ = require("scripts/ModtownAutotest/carjobs").h
    local jobs = onfootApi().jobs
    local which = (words[2] or "taxi"):lower()
    local st = (which == "cargo" and jobs.delivery.state()) or (which == "getaway" and jobs.getaway.state()) or jobs.taxi.state()
    local j = st and (st.fare or st.job)
    local s = j and (((words[3] or "drop"):lower() == "pick") and j.spot or j.dest)
    local back = tonumber(words[4]) or 120
    if s and s.kerb and s.fwd and s.walk then
      local lane, dir = CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
      play.nearAt = { lane - dir * back, dir }
      pcall(CJ.placeCar, play.nearAt[1], play.nearAt[2])
      log("play: car put %.0f m before the %s %s", back, which, words[3] or "drop")
    else
      log("play: near: no %s spot (%s)", which, st and tostring(st.phase) or "no job")
    end
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 1.2, again = os.clock() + 0.4 }
  elseif verb == "tip" then
    -- play-test 24: the car laid on its side where it stands (left side
    -- down; "right": right side down), not held: what E does then
    pcall(function()
      local m = Player.Car.Instance:GetMatrix()
      local p, f = m:GetRow(3), m:GetRow(2)
      local b = Vector3(f.x, 0, f.z)
      local l = math.sqrt(b.x * b.x + b.z * b.z)
      b = Vector3(b.x / l, 0, b.z / l)
      local side = Vector3(-b.z, 0, b.x)
      if (words[2] or ""):lower() == "right" then side = side * -1.0 end
      local up = side
      local r = Vector3(up.y * b.z - up.z * b.y, up.z * b.x - up.x * b.z, up.x * b.y - up.y * b.x)
      local ics = Player.Car:GetICS()
      ics:SetMatrix(Matrix34(r.x, r.y, r.z, up.x, up.y, up.z, b.x, b.y, b.z, p.x, p.y + 0.6, p.z))
      ics.Velocity = Vector3(0, 0, 0)
      ics.AngVelocity = Vector3(0, 0, 0)
    end)
    log("play: car tipped on its side")
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 1.0 }
  elseif verb == "cash" then
    -- play-test helper: set the career's cash (to try the shop and the pay-off)
    pcall(function() onfootApi().persist.data().cash = tonumber(words[2]) or 0 end)
    ROOT.Paused = false
    play.busy = { endAt = os.clock() + 0.3 }
  elseif verb == "quit" then
    play.pendingReply, play.replyAt = { "bye" }, os.clock()
    play.quitting = true
  else
    local co = require("scripts/ModtownAutotest/playmore").command(words)
    if co then
      ROOT.Paused = false
      play.busy = { co = co }
      return
    end
    play.pendingReply, play.replyAt = { "unknown command '" .. cmd .. "'" }, os.clock()
  end
end

-- runs every frame, paused or not
local function playTick(T)
  local now = os.clock()
  if play == nil then
    play = { lastRead = 0, seen = 0, lastCommand = now, nextBeat = now }
    os.remove("modtown_play_out.txt")
    ROOT.Paused = true
    log("play: ready (paused); waiting for commands in modtown_play_in.txt")
    play.id = 0
    log("SHOT p0")
    play.pendingReply, play.replyAt = playState(), now + 0.6
    table.insert(play.pendingReply, 1, "0 result:")
    table.insert(play.pendingReply, "screenshot: modtown_shot_p0.png")
  end
  if now >= play.nextBeat then play.nextBeat = now + 3; log("play heartbeat") end -- keeps the runner's stall check quiet
  if play.pendingReply and now >= play.replyAt then
    playReply(play.pendingReply)
    play.pendingReply = nil
    if play.quitting then ROOT.Paused = false; T.quit() end
    return
  end
  if play.busy then
    local more = require("scripts/ModtownAutotest/playmore")
    more.tick()
    if play.busy.co then
      if not more.resume(play.busy.co) then return end
      play.busy = { releaseAt = os.clock(), endAt = os.clock() + 0.35 }
    end
    if play.busy.again and now >= play.busy.again and play.nearAt then
      play.busy.again = nil
      pcall(require("scripts/ModtownAutotest/carjobs").h.placeCar, play.nearAt[1], play.nearAt[2])
    end
    if play.busy.releaseAt and now >= play.busy.releaseAt then log("KEYS release"); play.busy.releaseAt = nil end
    if now >= play.busy.endAt then playFinish() end
    return
  end
  if play.pendingReply then return end
  if now - play.lastRead >= 0.2 then
    play.lastRead = now
    local f = io.open("modtown_play_in.txt", "r")
    if f then
      for line in f:lines() do
        local id, cmd = line:match("^(%d+)%s+(.+)$")
        id = tonumber(id)
        if id and id > play.seen then
          play.seen = id
          f:close()
          playCommand(id, cmd)
          return
        end
      end
      f:close()
    end
  end
  if now - play.lastCommand > 600 then
    log("play: no command for 10 minutes, quitting")
    ROOT.Paused = false
    T.quit()
  end
end
T.playTick = playTick

-- play to=<words>: "here" keeps the spawn spot; "save" uses the test save
-- file (cfg.saveFileTest, modtown_save_test.txt in the test bed) so the
-- career lasts across play sessions, as the real save does for a player
local function playOpt(w) return ((os.getenv("MODTOWN_TEST_TO") or "") .. ","):find(w .. ",", 1, true) ~= nil end
scenarios.play = {
  { at = 30, run = function(T)
      if not playOpt("here") then placeOnOpenRoad(T) end
    end },
  { from = 60, to = 1e9, each = function(T) playTick(T) end },
  { at = 1e9, done = true },
}
scenarios.play.gameBegins = function(T)
  if playOpt("save") then
    local p = onfootApi().persist
    local d = p.useFile()
    T.log("play: test save '%s' picked: %s, cash %s", tostring(p.file()), tostring(p.stats().lastLoad), tostring(d and d.cash))
  end
  return false
end

-------------------------------------------------------------------------------
-- route_spawn_word (play-test 2026-12-10): sf's Cruise spawn (OPEN_ROAD) is
-- in the junction of the TOWER boulevard, facing -Z. An order to the
-- downtown garage (+Z, behind you) was announced "Left now" in the car,
-- "Right now" after E out and E back in, and following either word gave
-- "Turn round": the way starts behind you, and the side word flips with
-- where in the junction you stand. Part 1 (Lua placement, no time
-- passes between): the car put at 15 spots within 4 m of the spawn,
-- facing -Z; each spot's guide (route.guideNow): the word and where the
-- turn leads (turnOut) from the car's heading. RESULT FAIL when a side
-- word (Left / Right / Sharp / Slight / Keep) is given for a turn that
-- leads more than 135 degrees from your heading (the way is behind you),
-- or when both "left" and "right" words come up. Part 2 (real keys): back
-- at the spawn, the HUD line (rsw_car), E out (rsw_foot), E in
-- (rsw_back), then the word followed (UP + that side for 1.6 s, rsw_followed);
-- RESULT FAIL if the guidance then says "Turn round".
-------------------------------------------------------------------------------
local RSW
local function rswGuide()
  local api = onfootApi()
  local g = api.jobs.route.guideNow(RSW.target)
  local m = Player.Car.Instance:GetMatrix()
  local f = m:GetRow(2) * -1.0
  local a
  if g and g.turnOut then
    local o = g.turnOut
    -- + right (as route.lua's turnAngle)
    a = math.deg(math.atan(o.x * -f.z + o.z * f.x, f.x * o.x + f.z * o.z))
  end
  return g, a
end
local function rswPlace(x, z, headingDeg)
  local down = PHYS:Collide(Vector3(x, 100, z), Vector3(x, -50, z))
  local y = down and (down.Point.y + 0.6) or 20.5
  local r = math.rad(headingDeg)
  local c, s = math.cos(r), math.sin(r)
  Player.Car:GetICS():SetMatrix(Matrix34(c, 0, -s,  0, 1, 0,  s, 0, c,  x, y, z))
end
scenarios.route_spawn_word = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local c = modCfg
      c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
      c.carJobFirstDelay = 999
      local jobs = onfootApi().jobs
      local g
      for _, gg in ipairs(jobs.garages()) do if gg.name == "downtown" then g = gg end end
      if not g then T.log("RESULT FAIL no downtown garage (city %s)", tostring(MMSTATE.CityName)); return end
      g = jobs.setGarage(g.pos, g.name, false)
      jobs.postOrder(nil, { hot = false })
      RSW = { target = g.pos, samples = {}, phase = "samples", k = 0, spot = T.carPos() }
      T.log("route_spawn_word: garage %s at %s, spawn %s", g.name, vecStr(g.pos), vecStr(RSW.spot))
    end },
  { from = 40, to = 1e9, each = function(T, f)
      if not RSW then return end
      local now = os.clock()
      if RSW.phase == "samples" then
        -- one placement every 4 frames: place, then read on the next tick
        local spots = {}
        for _, dx in ipairs({ -4, -2, 0, 2, 4 }) do
          for _, dz in ipairs({ -3, 0, 3 }) do spots[#spots + 1] = { dx, dz } end
        end
        if RSW.pending then
          RSW.wait = (RSW.wait or 0) + 1
          if RSW.wait < 4 then return end
          local g, a = rswGuide()
          local sp = RSW.pending
          local word = g and g.word or "none"
          T.log("SAMPLE spawn%+d,%+d: word '%s' in %.0f m, turn leads %s, back %s, edge %s, total %.0f m, line '%s'",
                sp[1], sp[2], word, g and g.turnDist or -1, a and string.format("%+.0f deg (+ right)", a) or "-",
                tostring(g and g.back), tostring(g and g.edge), g and g.total or -1, tostring(onfootApi().jobs.state().line))
          RSW.samples[#RSW.samples + 1] = { word = word, a = a }
          RSW.pending, RSW.wait = nil, 0
          return
        end
        RSW.k = RSW.k + 1
        local sp = spots[RSW.k]
        if not sp then
          local behind, lefts, rights = 0, 0, 0
          for _, s in ipairs(RSW.samples) do
            local w = s.word:lower()
            local side = w:find("left") and "left" or (w:find("right") and "right") or nil
            if side == "left" then lefts = lefts + 1 elseif side == "right" then rights = rights + 1 end
            if side and s.a and math.abs(s.a) > 135 then behind = behind + 1 end
          end
          T.log("RESULT %s side words for a way behind you: %d of %d spots (a turn leading over 135 deg from the heading)",
                behind == 0 and "ok" or "FAIL", behind, #RSW.samples)
          T.log("RESULT %s left and right at the same junction, same heading: %d left, %d right of %d spots",
                (lefts == 0 or rights == 0) and "ok" or "FAIL", lefts, rights, #RSW.samples)
          rswPlace(RSW.spot.x, RSW.spot.z, 0)
          RSW.phase, RSW.at = "car", now
          return
        end
        rswPlace(RSW.spot.x + sp[1], RSW.spot.z + sp[2], 0)
        RSW.pending, RSW.wait = sp, 0
      elseif RSW.phase == "car" and now - RSW.at > 2.0 then
        local g = rswGuide()
        RSW.wordCar = g and g.word
        T.log("real keys: in the car at the spawn: line '%s'", tostring(onfootApi().jobs.state().line))
        T.log("SHOT rsw_car")
        RSW.phase, RSW.at = "out", now
      elseif RSW.phase == "out" and now - RSW.at > 0.8 then
        T.log("KEYS tap E")
        RSW.phase, RSW.at = "foot", now
      elseif RSW.phase == "foot" and now - RSW.at > 2.0 then
        T.log("real keys: on foot: %s, line '%s'", tostring(onfootApi().isOnFoot()), tostring(onfootApi().jobs.state().line))
        T.log("SHOT rsw_foot")
        RSW.phase, RSW.at = "in", now
      elseif RSW.phase == "in" and now - RSW.at > 0.8 then
        T.log("KEYS tap E")
        RSW.phase, RSW.at = "back", now
      elseif RSW.phase == "back" and now - RSW.at > 2.5 then
        local g = rswGuide()
        RSW.wordBack = g and g.word
        T.log("real keys: back in the car (%s): line '%s'", tostring(not onfootApi().isOnFoot()), tostring(onfootApi().jobs.state().line))
        T.log("SHOT rsw_back")
        local w = (RSW.wordBack or RSW.wordCar or ""):lower()
        RSW.side = w:find("left") and "LEFT" or (w:find("right") and "RIGHT") or nil
        if not RSW.side then
          T.log("RESULT ok the guidance at the spawn gave no side turn ('%s')", tostring(RSW.wordBack))
          RSW.phase, RSW.at = "end", now
          return
        end
        T.log("following '%s': UP + %s", tostring(RSW.wordBack), RSW.side)
        T.log("KEYS down UP"); T.log("KEYS down %s", RSW.side)
        RSW.phase, RSW.at = "follow", now
      elseif RSW.phase == "follow" and now - RSW.at > 1.6 then
        T.log("KEYS release")
        RSW.phase, RSW.at = "brake", now
        T.log("KEYS down DOWN")
      elseif RSW.phase == "brake" and now - RSW.at > 0.8 then
        T.log("KEYS release")
        RSW.phase, RSW.at = "read", now
      elseif RSW.phase == "read" and now - RSW.at > 1.0 then
        local g = rswGuide()
        T.log("after following: car at %s heading (%.2f, %.2f), word '%s', back %s, line '%s'", vecStr(T.carPos()),
              -Player.Car.Instance:GetMatrix():GetRow(2).x, -Player.Car.Instance:GetMatrix():GetRow(2).z,
              tostring(g and g.word), tostring(g and g.back), tostring(onfootApi().jobs.state().line))
        T.log("SHOT rsw_followed")
        T.log("RESULT %s followed '%s now' from the spawn: the guidance then says '%s'", (g and g.back) and "FAIL" or "ok",
              tostring(RSW.wordBack), tostring(g and g.word))
        RSW.phase, RSW.at = "end", now
      elseif RSW.phase == "end" and now - RSW.at > 1.0 then
        T.quit()
        RSW.phase = "done"
      end
    end },
  { at = 60 * 120, done = true },
}

-------------------------------------------------------------------------------
-- water_reset [to=bust] (play-test 2026-12-10, sf): driven off the
-- waterfront into the bay at (-586, -825) with 3 stars, after a BUSTED
-- respawn, the game's water reset put the car at the world origin
-- (0, 0.11, 0.15), on top of a stack of 4 traffic cars standing there
-- ("crash into traffic #0 ... damage +4363"), and the "WANTED ***--" line
-- stayed mid-screen, where the game's "Sleep with the fishes!" had moved
-- the HUD's lines. Cause: the game's reset puts the car at vehCarSim.
-- ResetPosition, which Player:ReInit (the respawn, any stolen or bought
-- car) sets to the origin (world.lua, "a car in deep water").
-- Here: to=bust first takes the mod's busted respawn and gets back in
-- (real E); 3 stars (busts off); the car is put above the bay (a HasWater
-- room checked: vehCar:Reset there, so the physics doesn't sweep it from
-- the road) and drops in. Checks: the reset isn't at the origin, it is at
-- the kerb spot the mod chose (when waterResetToRoad), within 150 m of
-- where the car went in, facing the way the mod set; the HUD fix ran.
-- Then 45 s parked with the stars (the play-test crashed ~40 s after).
-- Control: cfg=rebuiltResetSpot:false,waterResetToRoad:false,
-- waterHudFixDelay:9999 (the old code) must FAIL with to=bust.
-- Shots wr_wanted, wr_water (the game's message), wr_reset (HUD lines at
-- the bottom), wr_end.
-------------------------------------------------------------------------------
local WR
-- the car's reset spot (vehCarSim.ResetPosition / ResetRotation: where the game's own reset puts it)
local function wrResetStr()
  local ok, s = pcall(function()
    local sim = Player.Car.CarSim
    local back = Player.Car:GetICS():GetMatrix():GetRow(2)
    return string.format("ResetPosition %s ResetRotation %.3f (car facing %.2f, %.2f)", vecStr(sim.ResetPosition), sim.ResetRotation,
                         -back.x, -back.z)
  end)
  return ok and s or ("ResetPosition ? " .. tostring(s))
end
local function wrNearOrigin()
  local n, list = 0, {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local p = amb:GetMatrix():GetRow(3)
      if math.sqrt(p.x * p.x + p.z * p.z) < 10 then
        n = n + 1
        if #list < 6 then list[#list + 1] = string.format("#%d %s", i, vecStr(p)) end
      end
    end
  end
  return n, table.concat(list, "; ")
end
scenarios.water_reset = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      modCfg.bustTime = 999  -- (sitting in the bay with 3 stars must not end in a bust)
      WR = { phase = (os.getenv("MODTOWN_TEST_TO") or ""):find("bust") and "bust" or "wanted", at = os.clock() + 3, last = nil }
      T.log("water_reset (%s first); car at %s, %s", WR.phase, vecStr(T.carPos()), wrResetStr())
    end },
  { from = 40, to = 1e9, each = function(T, f)
      if not WR then return end
      local api = onfootApi()
      local now = os.clock()
      if now < WR.at then return end
      if WR.phase == "bust" then
        api.forceRespawn("busted")
        WR.phase, WR.at = "bustwait", now
      elseif WR.phase == "bustwait" and now - WR.at > 6 then
        T.log("after the busted respawn: on foot %s at %s, car at %s, %s", tostring(api.isOnFoot()), vecStr(api.getPosition()), vecStr(T.carPos()), wrResetStr())
        if api.isOnFoot() then T.log("KEYS tap E") end
        WR.phase, WR.at = "getin", now
      elseif WR.phase == "getin" and now - WR.at > 2.5 then
        if api.isOnFoot() then T.log("real E didn't get you in: api.enterCar"); api.enterCar() end
        WR.phase, WR.at = "wanted", now
      elseif WR.phase == "wanted" and now - WR.at > 1.0 then
        if api.isOnFoot() then T.log("RESULT FAIL still on foot, can't drive into the water"); WR.phase = "end"; return end
        api.raiseWanted("test"); api.raiseWanted("test"); api.raiseWanted("test")
        T.log("3 stars (wanted %d); %s", api.getWanted(), wrResetStr())
        WR.phase, WR.at = "drop", now
      elseif WR.phase == "drop" and now - WR.at > 1.5 then
        T.log("SHOT wr_wanted")
        local n0, l0 = wrNearOrigin()
        WR.n0 = n0
        T.log("ambient cars within 10 m of the origin before the drop: %d %s", n0, l0)
        local p = Vector3(-575, 1.0, -835)
        local room = Level:FindRoomId(p, -1)
        local info = room and room > 0 and Level:GetRoomInfo(room)
        local wet = info and (info.Flags & 4) ~= 0
        T.log("dropping the car into the bay at %s: room %s, HasWater %s, water level %s; car was at %s, %s", vecStr(p), tostring(room), tostring(wet),
              tostring(wet and Level:GetWaterLevel(room)), vecStr(T.carPos()), wrResetStr())
        WR.from = T.carPos()
        -- (a vehCar:Reset at the spot, the reset spot put back after: with SetMatrix alone the
        -- physics sweeps the car there from the road in one frame)
        local sim = Player.Car.CarSim
        local r = sim.ResetPosition
        local keep = Vector3(r.x, r.y, r.z)
        sim.ResetPosition = p
        Player.Car:Reset()
        sim.ResetPosition = keep
        Player.Car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y, p.z))
        T.log("dropped: %s", wrResetStr())
        WR.phase, WR.at, WR.last = "sink", now, T.carPos()
      elseif WR.phase == "sink" then
        local c = T.carPos()
        if now - WR.at > 1.5 and not WR.shotWater then
          WR.shotWater = true
          local st = api.carWaterStats and api.carWaterStats()
          T.log("car in the water at %s; %s; mod: entered %s, spots %s", vecStr(c), wrResetStr(), tostring(st and st.entered), tostring(st and st.spots))
          T.log("SHOT wr_water")
        end
        if WR.last and c:Dist(WR.last) > 30 then
          local d0 = math.sqrt(c.x * c.x + c.z * c.z)
          local back = Player.Car:GetICS():GetMatrix():GetRow(2)
          local fwd = Vector3(-back.x, 0, -back.z)
          T.log("the game reset the car after %.1f s: from %s to %s (%.1f m from the origin), facing %.2f, %.2f; %s", now - WR.at, vecStr(WR.last), vecStr(c), d0,
                fwd.x, fwd.z, wrResetStr())
          T.log("RESULT %s water reset puts the car at %s (%.1f m from the world origin)", d0 < 5 and "FAIL" or "ok", vecStr(c), d0)
          local st = api.carWaterStats and api.carWaterStats()
          if modCfg.waterResetToRoad and st then
            if not st.lastSpot then
              T.log("RESULT FAIL the mod set no reset spot (entered %d)", st.entered)
            else
              local ds = math.sqrt((c.x - st.lastSpot.x) ^ 2 + (c.z - st.lastSpot.z) ^ 2)
              local din = math.sqrt((c.x - st.lastFrom.x) ^ 2 + (c.z - st.lastFrom.z) ^ 2)
              local dot = fwd.x * st.lastFwd.x + fwd.z * st.lastFwd.z
              T.log("RESULT %s reset at the kerb spot the mod chose: %.1f m off it, %.0f m from where the car went in (%s)", (ds < 3 and din < 150) and "ok" or "FAIL",
                    ds, din, vecStr(st.lastFrom))
              T.log("RESULT %s reset facing the way the mod set: dot %.2f (wanted %.2f, %.2f)", dot > 0.9 and "ok" or "FAIL", dot, st.lastFwd.x, st.lastFwd.z)
            end
          end
          local n, l = wrNearOrigin()
          T.log("ambient cars within 10 m of the origin: before the drop %d, now %d %s", WR.n0 or -1, n, l)
          WR.phase, WR.at = "reset", now
          return
        end
        WR.last = c
        if now - WR.at > 15 then T.log("RESULT FAIL no reset within 15 s (car at %s)", vecStr(c)); WR.phase, WR.at = "reset", now end
      elseif WR.phase == "reset" and now - WR.at > (modCfg.waterHudFixDelay or 1) + 1.5 and now - WR.at > 2.5 then
        local st = api.carWaterStats and api.carWaterStats()
        T.log("RESULT %s HUD lines put back after the reset (fixes %s), wanted %d: see wr_reset (WANTED on the bottom line)",
              (st and st.hudFixed > 0) and "ok" or "FAIL", tostring(st and st.hudFixed), api.getWanted())
        T.log("SHOT wr_reset")
        T.log("parked for 45 s with the stars")
        WR.phase, WR.at, WR.beat = "parked", now, now
      elseif WR.phase == "parked" then
        if now - WR.beat > 5 then
          WR.beat = now
          local nc, chasing = 1e9, 0
          for i = 0, AIMAP.NumPolice - 1 do
            local cop = AIMAP:Police(i)
            if cop and cop.Car and cop.InPursuit then chasing = chasing + 1; nc = math.min(nc, cop.Car.Instance:GetMatrix():GetRow(3):Dist(T.carPos())) end
          end
          T.log("parked %.0f s: wanted %d, %d chasing, nearest %.0f m, car %s", now - WR.at, api.getWanted(), chasing, nc, vecStr(T.carPos()))
        end
        if now - WR.at > 45 then
          T.log("SHOT wr_end")
          T.log("RESULT ok still running 45 s after the reset with the stars")
          WR.phase, WR.at = "end", now
        end
      elseif WR.phase == "end" and now - WR.at > 1.0 then
        T.quit()
        WR.phase = "done"
      end
    end },
  { at = 60 * 150, done = true },
}

-------------------------------------------------------------------------------
-- Repros from the 2026-12-05 play-test (docs/playtest-2026-12-05.md)
-------------------------------------------------------------------------------

-- Signed horizontal distance from `pos` to a car body box (negative: that
-- deep inside), the box given like the mod's: half-sizes, front along -Z.
local function boxDistance(pos, m, front, back, side)
  local function flat(a) local l = math.sqrt(a.x * a.x + a.z * a.z); return a.x / l, a.z / l end
  local d = pos - m:GetRow(3)
  local ax, axz = flat(m:GetRow(0))
  local zx, zz = flat(m:GetRow(2))
  local lx, lz = d.x * ax + d.z * axz, d.x * zx + d.z * zz
  local ex = lx - math.max(-side, math.min(side, lx))
  local ez = lz - math.max(-front, math.min(back, lz))
  local out = math.sqrt(ex * ex + ez * ez)
  if out > 0 then return out, lx, lz end
  return -math.min(side - math.abs(lx), back - lz, front + lz), lx, lz
end

-- walk_into_car [to=own|slide|parked|traffic][_off]: walk with the real UP
-- key into a car and check the pedestrian is blocked by it, then get in
-- with the real E key from where it stopped.
--   own      the player's own car, head on from its side
--   slide    the same, 2 m out at 25 degrees: it should slide along the side
--   parked   a stand-in left behind (steal a traffic car, as onfoot_parked)
--   traffic  a traffic car stopped for you (stand in its lane, as traffic_yield)
--   _off     control run: cars not solid (the old bug: you walk through)
-- RESULT lines: never inside the box, stopped against it (or slid along it),
-- E got in. Shots: before_walk, mid_walk, against_car (side view from the
-- free camera), behind_ped (the on-foot camera), got_in.
local wic = nil
local function wicTarget()
  local t = wic.target
  if t.kind == "own" then
    local s = Player.Car.CarSim.Size
    return Player.Car.Instance:GetMatrix(), s.z / 2, s.z / 2, s.x / 2
  elseif t.kind == "parked" then
    local s = t.entry.car.CarSim.Size
    return t.entry.car:GetICS():GetMatrix(), s.z / 2, s.z / 2, s.x / 2
  else
    local amb = t.amb
    return amb:GetMatrix(), amb.FrontBumperDistance, amb.BackBumperDistance,
           math.max(amb.LSideDistance, amb.RSideDistance)
  end
end
local function wicDist(p)
  local m, front, back, side = wicTarget()
  return boxDistance(p, m, front, back, side)
end
-- a free camera to the side of the walk, looking down at the ped and car
local function wicCamera()
  local m = wicTarget()
  local c = m:GetRow(3)
  local d = wic.start - c
  local len = math.sqrt(d.x * d.x + d.z * d.z)
  local dir = Vector3(d.x / len, 0, d.z / len)
  local mid = c + dir * (len * 0.5)
  local perp = Vector3(dir.z, 0, -dir.x)
  aimFreecam(mid + perp * 7.0 + Vector3(0, 6, 0), mid)
end
local function wicAim(T, api)
  local m, front, back, side = wicTarget()
  local c = m:GetRow(3)
  local p
  if wic.target.kind == "traffic" then
    p = api.getPosition()  -- in its lane, where it stopped for us
  else
    p = c - m:GetRow(0) * (side + (wic.mode == "slide" and 2.0 or 3.0))  -- out from its left side
  end
  local h = math.atan(c.x - p.x, c.z - p.z)
  if wic.mode == "slide" then h = h + math.rad(25) end
  api.placePed(p, h)
  wic.start = p
  wic.carStart = c
  api.setCameraOverride(true)
  T.log("aim at %s car: ped %s, %.2f m from its body, heading %.0f deg (%s)", wic.target.kind, T.vecStr(p),
        (wicDist(p)), math.deg(h), wic.mode == "slide" and "25 deg off its centre" or "at its centre")
end

scenarios.walk_into_car = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local to = os.getenv("MODTOWN_TEST_TO") or "own"
      local mode, off = to:match("^(%a+)(_off)$")
      modCfg.jackAnim = false  -- (timed for the old pause)
      wic = { phase = "exit", t = os.clock(), taps = 1, mode = mode or to, minDist = math.huge, inside = 0, contact = 0, frames = 0 }
      modCfg.carsSolid = (off == nil)
      -- stealing raises the wanted level; keep the cops out of this test
      if wic.mode == "parked" then modCfg.maxWanted = 0 end
      T.log("walk_into_car: %s, cars solid %s", wic.mode, tostring(modCfg.carsSolid))
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { from = 61, to = 1e9, each = function(T, f)
      if not wic then return end
      local api, now = onfootApi(), os.clock()
      local dt = now - wic.t
      local function go(phase) wic.phase, wic.t = phase, now end
      if wic.phase == "exit" and dt > 2.0 then
        if api.isOnFoot() then
          T.log("E got the player out (tap %d)", wic.taps)
        elseif wic.taps < 2 then
          T.log("first E tap of the run was ignored (still driving); tapping again")
          wic.taps, wic.t = wic.taps + 1, now
          T.log("KEYS tap E")
          return
        else
          T.log("second E tap ignored too; exitCar via API: %s", tostring(api.exitCar()))
        end
        go("setup")
      elseif wic.phase == "setup" then
        if wic.mode == "own" or wic.mode == "slide" then
          wic.target = { kind = "own" }
          wic.expect = tostring(Player.Car.CarDamage.Name)
          go("aim")
        elseif wic.mode == "parked" then
          -- steal the nearest traffic car, move it 20 m up the road and get
          -- out: the old car is left parked as a stand-in
          local oldName = tostring(Player.Car.CarDamage.Name)
          local mo = Player.Car:GetICS():GetMatrix()
          local old = Matrix34(mo.m00, mo.m01, mo.m02, mo.m10, mo.m11, mo.m12, mo.m20, mo.m21, mo.m22, mo.m30, mo.m31, mo.m32)
          local t = nearestAmbient(api.getPosition())
          local m = t.amb:GetMatrix()
          api.placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
          T.log("steal '%s': %s", tostring(t.amb.Instance:GetName()), tostring(api.enterCar()))
          local p = old:GetRow(3) - old:GetRow(2) * 20.0
          Player.Car:GetICS():SetMatrix(Matrix34(old.m00, old.m01, old.m02, old.m10, old.m11, old.m12,
                                                 old.m20, old.m21, old.m22, p.x, p.y + 0.3, p.z))
          wic.expect = oldName
          go("park_exit")
        else
          -- stand 30 m ahead of a moving traffic car in its lane, facing it
          local best
          local carPos = T.carPos()
          for i = 0, AIMAP.NumAmbientVehicles - 1 do
            local amb = AIMAP:Vehicle(i)
            if amb and amb.Speed > 5 and amb.Instance.Flags ~= 0 then
              local m = amb:GetMatrix()
              local p = m:GetRow(3)
              local spot = p - m:GetRow(2) * 30.0
              local wall = PHYS:Collide(p + Vector3(0, 1.0, 0), spot + Vector3(0, 1.0, 0))
              local d = p:Dist(carPos)
              if not wall and d > 40 and spot:Dist(carPos) > 25 and (not best or d < best.d) then
                best = { amb = amb, i = i, d = d, spot = spot, back = m:GetRow(2) }
              end
            end
          end
          if best then
            api.placePed(best.spot, math.atan(best.back.x, best.back.z))
            wic.target = { kind = "traffic", amb = best.amb, i = best.i }
            wic.expect = tostring(best.amb.Instance:GetName()):gsub("_[Bb][Oo][Dd][Yy]$", ""):lower():gsub("^(vp.-)_amb$", "%1")
            T.log("standing 30 m ahead of traffic #%d '%s' doing %.1f m/s", best.i, wic.expect, best.amb.Speed)
            go("wait_stop")
          elseif dt > 20 then
            T.log("RESULT FAIL no suitable traffic car found")
            T.quit()
          end
        end
      elseif wic.phase == "park_exit" and dt > 0.5 then
        T.log("out of the stolen car: %s", tostring(api.exitCar()))
        local e = onfootApi().getParkedCars()[1]
        if not e then T.log("RESULT FAIL no stand-in was left"); T.quit(); return end
        wic.target = { kind = "parked", entry = e }
        T.log("stand-in '%s' at %s", e.basename, T.vecStr(e.car:GetICS():GetPosition()))
        go("aim")
      elseif wic.phase == "wait_stop" then
        local R = api.reactions
        local speed = R.speedOf(wic.target.i, wic.target.amb)
        -- other traffic close by (a junction) would block the walk itself
        local crowd = 0
        if R.isHeld(wic.target.i) and speed < 0.2 and dt > 1.0 then
          local p = api.getPosition()
          for i = 0, AIMAP.NumAmbientVehicles - 1 do
            local amb = AIMAP:Vehicle(i)
            if i ~= wic.target.i and amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(p) < 6 then
              crowd = crowd + 1
            end
          end
        end
        if R.isHeld(wic.target.i) and speed < 0.2 and dt > 1.0 and crowd == 0 then
          T.log("traffic #%d stopped for the ped, %.2f m from its body", wic.target.i, (wicDist(api.getPosition())))
          go("aim")
        elseif dt > 10 or crowd > 0 then
          -- (stopped by its AI, e.g. at lights, or turned off): try another
          wic.tries = (wic.tries or 0) + 1
          T.log("traffic #%d: no clear stop for the ped (held %s, speed %.1f, AI speed %.1f, %d other cars within 6 m); try %d",
                wic.target.i, tostring(R.isHeld(wic.target.i)), speed, wic.target.amb.Speed, crowd, wic.tries)
          if wic.tries >= 4 then T.log("RESULT FAIL no traffic car stopped for the ped"); T.quit(); return end
          go("setup")
        end
      elseif wic.phase == "aim" then
        wicAim(T, api)
        wicCamera()
        go("shot_before")
      elseif wic.phase == "shot_before" then
        wicCamera()
        if dt > 0.5 then
          T.log("SHOT before_walk")
          T.log("KEYS down UP")
          wic.trail = {}
          go("walk")
        end
      elseif wic.phase == "walk" then
        wicCamera()
        local p = api.getPosition()
        local d = wicDist(p)
        wic.frames = wic.frames + 1
        if d < wic.minDist then wic.minDist = d end
        if d < modCfg.pedRadius * 0.5 then wic.inside = wic.inside + 1 end
        if d < modCfg.pedRadius + 0.1 then wic.contact = wic.contact + 1 end
        table.insert(wic.trail, { t = dt, p = p, d = d })
        if not wic.midShot and (d < 0 or dt > 1.6) then
          wic.midShot = true
          T.log("SHOT mid_walk")
          T.log("mid walk: ped %.2f m from the car body", d)
        end
        if dt > 3.0 then
          T.log("KEYS release")
          go("check")
        end
      elseif wic.phase == "check" and dt > 0.5 then
        wicCamera()
        local p = api.getPosition()
        local d, lx, lz = wicDist(p)
        -- movement over the last 0.5 s of holding UP, and in all
        local last = wic.trail[#wic.trail]
        local before = last
        for k = #wic.trail, 1, -1 do
          if last.t - wic.trail[k].t <= 0.5 then before = wic.trail[k] end
        end
        local lateMove = last.p:Dist(before.p)
        local total = p:Dist(wic.start)
        local solid = modCfg.carsSolid
        local carMoved = (wicTarget()):GetRow(3):Dist(wic.carStart)
        T.log("after walking: ped %s, %.2f m from the car body (local %.2f, %.2f), walked %.2f m, moved %.2f m in the last 0.5 s; the car moved %.2f m since the aim",
              T.vecStr(p), d, lx, lz, total, lateMove, carMoved)
        d = last.d  -- judged where UP was last held (traffic sometimes shunts the parked car after)
        T.log("RESULT %s never inside the %s car: closest %.2f m from its body, %d of %d frames inside",
              (wic.minDist > 0.1) and "PASS" or "FAIL", wic.target.kind, wic.minDist, wic.inside, wic.frames)
        if wic.mode == "slide" then
          T.log("RESULT %s slid along it: touching it %d frames, walked %.2f m in all, still moving %.2f m / 0.5 s at the end",
                (wic.contact > 10 and total > 2.5) and "PASS" or "FAIL", wic.contact, total, lateMove)
        else
          T.log("RESULT %s stopped against it: %.2f m from its body with UP held, moved %.2f m in the last 0.5 s",
                (d > 0.1 and d < modCfg.pedRadius + 0.25 and lateMove < 0.15) and "PASS" or "FAIL", d, lateMove)
        end
        T.log("SHOT against_car")
        go("shot_behind")
      elseif wic.phase == "shot_behind" and dt > 0.6 then
        Player.CamView:SetCam(Player.XCam)  -- back to the on-foot camera (not read as a view switch)
        api.setCameraOverride(false)
        go("shot_behind2")
      elseif wic.phase == "shot_behind2" and dt > 0.6 then
        T.log("SHOT behind_ped")
        go("enter")
      elseif wic.phase == "enter" and dt > 0.6 then
        wic.enterFrom = wicDist(api.getPosition())
        T.log("KEYS tap E")
        go("entered")
      elseif wic.phase == "entered" and dt > 1.6 then  -- (a carjack takes carjackPause)
        local name = tostring(api.getCarName())
        local ok = not api.isOnFoot() and name == wic.expect
        T.log("RESULT %s E from %.2f m beside the car: on foot %s, driving '%s' (expected '%s')",
              ok and "PASS" or "FAIL", wic.enterFrom, tostring(api.isOnFoot()), name, wic.expect)
        T.log("SHOT got_in")
        go("end")
      elseif wic.phase == "end" and dt > 1.2 then
        T.quit()
      end
    end },
  { at = 1e9, done = true },
}

-- traffic_flow: is nearby traffic moving? Samples every traffic car within
-- 150 m once a second and counts the ones that moved more than 0.5 m, for
-- 15 s in each phase: in the parked car, on foot beside it (real E), back
-- in the car (real E). The play sessions saw traffic stand still for
-- minutes once the player was on foot in the road.
local flow = nil
local FLOW_PHASES = { "in car", "on foot", "back in car" }
scenarios.traffic_flow = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T)
      flow = { phase = 1, t0 = os.clock(), nextSample = os.clock() + 1, last = {}, stats = {} }
      for k = 1, #FLOW_PHASES do flow.stats[k] = { samples = 0, near = 0, moved = 0 } end
      T.log("phase 1: %s", FLOW_PHASES[1])
    end },
  { from = 61, to = 1e9, each = function(T)
      if not flow then return end
      local api, now = onfootApi(), os.clock()
      if now >= flow.nextSample then
        flow.nextSample = now + 1
        local here = api.isOnFoot() and api.getPosition() or T.carPos()
        local near, tracked, moved, fast = 0, 0, 0, 0
        local seen = {}
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb ~= nil and amb.Instance.Flags ~= 0 then
            local p = amb:GetMatrix():GetRow(3)
            if p:Dist(here) < 150 then
              near = near + 1
              if amb.Speed > 1 then fast = fast + 1 end
              if flow.last[i] then
                tracked = tracked + 1
                if flow.last[i]:Dist(p) > 0.5 then moved = moved + 1 end
              end
            end
            seen[i] = p
          end
        end
        flow.last = seen
        local s = flow.stats[flow.phase]
        if tracked > 0 then s.samples, s.near, s.moved = s.samples + 1, s.near + tracked, s.moved + moved end
        T.log("%s t=%.0f: %d traffic cars within 150 m, %d moved in the last second, %d report Speed > 1",
              FLOW_PHASES[flow.phase], now - flow.t0, near, moved, fast)
      end
      local dt = now - flow.t0
      if dt > 15 * flow.phase and not flow.switched then
        flow.switched = true
        T.log("SHOT flow%d", flow.phase)
        if flow.phase < #FLOW_PHASES then
          T.log("KEYS tap E")
        end
      end
      if flow.switched and dt > 15 * flow.phase + 1.0 then
        flow.switched = nil
        if flow.phase < #FLOW_PHASES then
          flow.phase = flow.phase + 1
          T.log("phase %d: %s (on foot %s)", flow.phase, FLOW_PHASES[flow.phase], tostring(api.isOnFoot()))
          flow.last = {}
        else
          for k, name in ipairs(FLOW_PHASES) do
            local st = flow.stats[k]
            T.log("RESULT %s: %.1f traffic cars near, %.0f%% of them moving (per-second average over %d samples)",
                  name, st.near / math.max(1, st.samples), 100 * st.moved / math.max(1, st.near), st.samples)
          end
          T.quit()
        end
      end
    end },
  { at = 1e9, done = true },
}

-- wanted_many: 3 stars, so more cops are in range than MaximumCopsLimit
-- allows (run in London, where the crash was seen). The mod must not crash.
-- to=unsafe is the control: it sounds the siren on a cop whose chase was
-- refused, as the mod used to (expected to crash in StartSiren).
scenarios.wanted_many = {
  { at = 30, run = function(T)
      local api = onfootApi()
      for _ = 1, 3 do api.raiseWanted("test") end
      T.log("wanted %d", api.getWanted())
    end },
  { from = 31, to = 299, each = function(T, f)
      if f % 30 ~= 1 then return end
      local here, parts = T.carPos(), {}
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car then
          local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
          if d < 800 then
            table.insert(parts, string.format("#%d %.0fm/%.0f st%d%s", i, d, cop.ChaseRange, cop.PoliceState, cop.InPursuit and " P" or ""))
          end
        end
      end
      local pf = AIMAP.PoliceForce
      local ws = onfootApi().wantedStats()
      T.log("passes %d tries %d accepted %d", ws.passes, ws.tries, ws.accepted)
      T.log("f%d wanted %d perps %d, chasers on player %s | %s", f, onfootApi().getWanted(), pf.NumPerps,
            tostring(pf:GetNumChasers(Player.Car)), table.concat(parts, "; "))
    end },
  { at = 300, run = function(T)
      local here = T.carPos()
      local chasing, inRange, refused = 0, 0, 0
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car then
          if cop.InPursuit then chasing = chasing + 1 end
          if cop.Car.Instance:GetMatrix():GetRow(3):Dist(here) < 800 then inRange = inRange + 1 end
        end
      end
      T.log("RESULT %d cops chasing, %d within 800 m, alive after 4.5 s", chasing, inRange)
      if os.getenv("MODTOWN_TEST_TO") == "unsafe" then
        for i = 0, AIMAP.NumPolice - 1 do
          local cop = AIMAP:Police(i)
          if cop and not cop.InPursuit and not cop:ChaseVehicle(Player.Car) then
            refused = refused + 1
            T.log("cop %d refused the chase; FollowedCar %s; sounding its siren anyway", i, tostring(cop.FollowedCar))
            cop:StartSiren()
            T.log("RESULT unsafe siren did not crash")
            break
          end
        end
        if refused == 0 then T.log("RESULT no cop refused (limit not reached)") end
      end
    end },
  { at = 360, done = true },
}

-- onfoot_jump: standing jump, then a running jump, with real keys. Logs the
-- highest point above the take-off spot and how far the run jump carried.
-- Needs the modtown mm2hook build (pedScriptedPed.SnapToGround).
local jump = {}
local function trackJump(T)
  local api = onfootApi()
  local p = api.getPosition()
  if api.isInAir() then
    if not jump.from then jump.from = p; jump.peak = 0; jump.frames = 0 end
    jump.peak = math.max(jump.peak, p.y - jump.from.y)
    jump.frames = jump.frames + 1
    jump.last = p
  elseif jump.from and not jump.reported then
    jump.reported = true
    local dx, dz = p.x - jump.from.x, p.z - jump.from.z
    T.log("RESULT %s jump: peak %.2f m, %d frames in the air, carried %.2f m, landed %.2f m from take-off height",
          jump.label, jump.peak, jump.frames, math.sqrt(dx * dx + dz * dz), p.y - jump.from.y)
  end
end
scenarios.onfoot_jump = {
  { at = 30, run = placeOnOpenRoad },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 100, run = function(T)
      footState(T, "after E")
      T.log("canJump %s", tostring(onfootApi().canJump()))
      jump = { label = "standing" }
    end },
  { at = 110, run = function(T) T.log("KEYS tap LSHIFT") end },
  { from = 105, to = 220, each = trackJump },
  { at = 130, run = function(T) footState(T, "mid standing jump"); T.log("SHOT jump_standing") end },
  { at = 230, run = function(T) T.log("KEYS down UP") end },
  { at = 231, run = function(T) T.log("KEYS down SPACE") end },
  { at = 290, run = function(T) jump = { label = "running" }; T.log("KEYS tap LSHIFT") end },
  { from = 285, to = 400, each = trackJump },
  { at = 308, run = function(T) footState(T, "mid running jump"); T.log("SHOT jump_running") end },
  { at = 340, run = function(T) T.log("KEYS release") end },
  { at = 420, run = function(T) footState(T, "end") end },
  { at = 440, done = true },
}

-- ped_variety: get out and back in a few times; each time should be a new
-- random pedestrian and outfit (newPedEachExit, the option: set here).
-- to=off: one person (the default), the control: must FAIL.
local varietySeen = {}
local function varietyOut(T, n)
  local api = onfootApi()
  local var, count = api.getPedVariant()
  T.log("RESULT exit %d: ped %s outfit %s of %s", n, tostring(api.getPedName()), tostring(var), tostring(count))
  T.log("SHOT ped_%d", n)
  varietySeen[tostring(api.getPedName()) .. ":" .. tostring(var)] = true
  if n == 4 then
    local k = 0
    for _ in pairs(varietySeen) do k = k + 1 end
    T.log("RESULT %s %d different people in 4 exits", k >= 3 and "ok" or "FAIL", k)
  end
end
-- (the camera shot over getting in and out takes a second: E during it only ends it)
scenarios.ped_variety = {
  { at = 30, run = function(T)
      modCfg.newPedEachExit = os.getenv("MODTOWN_TEST_TO") ~= "off"
      placeOnOpenRoad(T)
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 160, run = function(T) varietyOut(T, 1) end },
  { at = 200, run = function(T) T.log("KEYS tap E") end },
  { at = 320, run = function(T) T.log("KEYS tap E") end },
  { at = 420, run = function(T) varietyOut(T, 2) end },
  { at = 460, run = function(T) T.log("KEYS tap E") end },
  { at = 580, run = function(T) T.log("KEYS tap E") end },
  { at = 680, run = function(T) varietyOut(T, 3) end },
  { at = 720, run = function(T) T.log("KEYS tap E") end },
  { at = 840, run = function(T) T.log("KEYS tap E") end },
  { at = 940, run = function(T) varietyOut(T, 4) end },
  { at = 1000, done = true },
}

-- react_probe: can Lua hold a traffic car still? amb:GetMatrix() returns a
-- live reference (LuaIntf pushes Matrix34& by pointer); write a frozen copy
-- back each frame and see whether the game redraws it there or keeps
-- recomputing it from its rail.
local probe = {}
local function copyMatrix(m)
  return Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
end
scenarios.react_probe = {
  { at = 30, run = placeOnOpenRoad },
  { at = 90, run = function(T)
      local best
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Speed > 5 and amb.Instance.Flags ~= 0 then
          local d = amb:GetMatrix():GetRow(3):Dist(T.carPos())
          if d > 50 and (not best or d < best.d) then best = { amb = amb, i = i, d = d } end
        end
      end
      probe.t = best
      if not best then T.log("no moving traffic"); return end
      T.log("target #%d '%s' %.1f m away doing %.1f m/s", best.i, tostring(best.amb.Instance:GetName()), best.d, best.amb.Speed)
      T.log("peds: %d", AIMAP.NumPedestrians)
      for i = 0, math.min(AIMAP.NumPedestrians, 6) - 1 do
        local p = AIMAP:Pedestrian(i)
        if p then
          T.log("ped %d at %s anim state %s", i, T.vecStr(p.Instance:GetPosition()), tostring(p.Instance.AnimationInstance.State))
        end
      end
    end },
  { from = 91, to = 450, each = function(T, f)
      local t = probe.t
      if not t then return end
      local m = t.amb:GetMatrix()
      local p = m:GetRow(3)
      if f % 15 == 0 or (f >= 150 and f <= 153) or (f >= 298 and f <= 320) then
        T.log("f%d #%d read pos %s speed %.1f accident %s%s", f, t.i, T.vecStr(p), t.amb.Speed, tostring(t.amb.InAccident),
              probe.frozen and string.format(" | %.2f m from frozen", p:Dist(probe.frozen:GetRow(3))) or "")
      end
      if f == 150 then probe.frozen = copyMatrix(m) end
      if f >= 150 and f < 300 then m:Set(probe.frozen) end
    end },
  { at = 140, run = function(T) T.log("SHOT before") end },
  { at = 200, run = function(T) T.log("SHOT frozen1") end },
  { at = 290, run = function(T) T.log("SHOT frozen2") end },
  { at = 320, run = function(T) T.log("SHOT released") end },
  { at = 380, run = function(T) T.log("SHOT later") end },
  { at = 460, done = true },
}

-- traffic_yield: get out (real E), stand in the lane of a moving traffic car
-- well away from the parked car (traffic already stops for the player's
-- car), wait, then walk out of the way with real keys. The car should
-- brake, stop short, honk, and drive on once you're clear.
-- The ped stands on the car's own lane line (AI map) 30 m on, on a straight
-- stretch. The run FAILs unless the car is held and stops in your lane
-- within the stopping zone (front bumper at most yieldStopGap + 3 m from you)
-- before you walk off, without hitting you.
-- to=off turns the reaction off (control: the car drives through you; FAILs
-- if it was held). to=wrong_lane (deliberately broken): the ped stands 7 m
-- to the side, two lanes over, so the run must FAIL.
local yieldT = {}
local function yieldState(T, label)
  local t = yieldT.car
  local api = onfootApi()
  local R = api.reactions
  -- where it's shown (held cars) or where its AI has it
  local held = R.isHeld(t.i)
  local lag, waited, pos = 0, 0, t.amb:GetMatrix():GetRow(3)
  for _, h in ipairs(R.heldCars()) do
    if h.index == t.i then lag, waited, pos = h.lag, h.waited, h.pos or pos end
  end
  local d = pos:Dist(api.getPosition())
  yieldT.minDist = math.min(yieldT.minDist or math.huge, d)
  T.log("%s: car #%d %.1f m from ped, shown speed %.1f (AI %.1f), held %s, lag %.1f m, waited %.1f s | health %d, down %s, held cars %d",
        label, t.i, d, R.speedOf(t.i, t.amb), t.amb.Speed, tostring(held), lag, waited,
        math.floor(api.getHealth() + 0.5), tostring(api.isDown()), #R.heldCars())
  return d, held
end
-- The AI map's traffic lanes as polylines (aiPath lane vertices, see
-- docs/lua-api-notes.md), built once per run.
local laneLines
local function buildLaneLines()
  laneLines = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    if n >= 2 then
      for side = 0, 1 do
        local lanes = path:GetLaneCount(side)
        for lane = 0, lanes - 1 do
          local L = { path = i, side = side, lane = lane, lanes = lanes, pts = {},
                      x0 = math.huge, x1 = -math.huge, z0 = math.huge, z1 = -math.huge }
          for s = 0, n - 1 do
            local v = path:GetLaneVertex(s, lane, side)
            L.pts[#L.pts + 1] = v
            L.x0, L.x1 = math.min(L.x0, v.x), math.max(L.x1, v.x)
            L.z0, L.z1 = math.min(L.z0, v.z), math.max(L.z1, v.z)
          end
          laneLines[#laneLines + 1] = L
        end
      end
    end
  end
end

-- The lane a car at p heading along fwd (flat, unit) drives in: the lane
-- line within maxOff m of it that runs its way. { line, k (segment), along
-- (m into it), dir (+1 with the vertex order, -1 against), off }.
local function laneOf(p, fwd, maxOff)
  local best
  for _, L in ipairs(laneLines) do
    if p.x > L.x0 - maxOff and p.x < L.x1 + maxOff and p.z > L.z0 - maxOff and p.z < L.z1 + maxOff then
      local pts = L.pts
      for k = 1, #pts - 1 do
        local a, b = pts[k], pts[k + 1]
        local dx, dz = b.x - a.x, b.z - a.z
        local len = math.sqrt(dx * dx + dz * dz)
        if len > 0.5 then
          local ux, uz = dx / len, dz / len
          local along = (p.x - a.x) * ux + (p.z - a.z) * uz
          local off = math.abs((p.x - a.x) * uz - (p.z - a.z) * ux)
          local c = ux * fwd.x + uz * fwd.z
          if along >= 0 and along <= len and off < maxOff and math.abs(c) > 0.97
             and math.abs(p.y - a.y) < 4 and (not best or off < best.off) then
            best = { line = L, k = k, along = along, dir = c > 0 and 1 or -1, off = off }
          end
        end
      end
    end
  end
  return best
end

-- The point `dist` m on along the car's lane and the lane's direction there,
-- or nil unless the lane runs straight on (each piece within ~10 deg of fwd)
-- for `need` m without the path ending (junctions are at path ends).
local function aheadInLane(hit, fwd, dist, need)
  local pts, dir = hit.line.pts, hit.dir
  local a, b = pts[hit.k], pts[hit.k + 1]
  local k = hit.along / math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
  local pos = a + (b - a) * k
  local idx = (dir == 1) and hit.k + 1 or hit.k
  local travelled, spot, spotDir = 0, nil, nil
  while idx >= 1 and idx <= #pts do
    local nxt = pts[idx]
    local dx, dz = nxt.x - pos.x, nxt.z - pos.z
    local seg = math.sqrt(dx * dx + dz * dz)
    if seg > 0.5 and (dx * fwd.x + dz * fwd.z) / seg < 0.985 then return nil end
    if seg > 0 then
      if not spot and travelled + seg >= dist then
        spot = pos + (nxt - pos) * ((dist - travelled) / seg)
        spotDir = Vector3(dx / seg, 0, dz / seg)
      end
      if travelled + seg >= need then return spot, spotDir end
      travelled = travelled + seg
    end
    pos = nxt
    idx = idx + dir
  end
  return nil
end

-- A fast traffic car well away from the parked car, centred in its lane on
-- a straight stretch: the spot 30 m ahead of it in that lane.
local function findYieldCar(T)
  if not laneLines then
    buildLaneLines()
    T.log("AI map: %d traffic lane lines in %d paths", #laneLines, AIMAP.NumPaths)
  end
  local carPos = T.carPos()
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Speed > 6 and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local m = amb:GetMatrix()
      local p = m:GetRow(3)
      local d = p:Dist(carPos)
      local f = m:GetRow(2)
      local fl = math.sqrt(f.x * f.x + f.z * f.z)
      local fwd = Vector3(-f.x / fl, 0, -f.z / fl)  -- cars face -Z
      if d > 60 and (not best or d < best.d) then
        local hit = laneOf(p, fwd, 1.0)
        -- 30 m on, and the lane going straight on 40 m past that (AI cars
        -- change lanes ahead of the junction where they turn)
        local spot, dir
        if hit then spot, dir = aheadInLane(hit, fwd, 30.0, 70.0) end
        if spot then
          local down = PHYS:Collide(spot + Vector3(0, 3, 0), spot - Vector3(0, 5, 0))
          if down then spot = Vector3(spot.x, down.Point.y, spot.z) end
          local wall = PHYS:Collide(p + Vector3(0, 1.0, 0), spot + Vector3(0, 1.0, 0))
          if not wall and spot:Dist(carPos) > 30 then
            best = { amb = amb, i = i, d = d, spot = spot, dir = dir, back = m:GetRow(2), lane = hit }
          end
        end
      end
    end
  end
  return best
end

-- Horizontal distance from p to a lane line.
local function lineOffset(L, p)
  local best = math.huge
  for k = 1, #L.pts - 1 do
    local a, b = L.pts[k], L.pts[k + 1]
    local dx, dz = b.x - a.x, b.z - a.z
    local len2 = dx * dx + dz * dz
    local t = len2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / len2)) or 0
    local ex, ez = p.x - (a.x + dx * t), p.z - (a.z + dz * t)
    best = math.min(best, math.sqrt(ex * ex + ez * ez))
  end
  return best
end

-- Is the ped in the car's lane, ahead of it, and how far its front bumper
-- is from the ped (as the mod's gapAhead measures it).
local function laneGap(amb, m, pedPos)
  local d = pedPos - m:GetRow(3)
  local side, f = m:GetRow(0), m:GetRow(2)
  local lat = math.abs(d.x * side.x + d.y * side.y + d.z * side.z)
  local lz = -(d.x * f.x + d.y * f.y + d.z * f.z)
  local half = math.max(amb.LSideDistance, amb.RSideDistance)
  local inLane = lz > 0 and lat <= half + modCfg.yieldPedRadius + 0.3
  return inLane, lz - amb.FrontBumperDistance - modCfg.yieldPedRadius, lat
end
scenarios.traffic_yield = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local cfgTable = require("scripts/ModtownMadness/config")
      cfgTable.trafficYields = (os.getenv("MODTOWN_TEST_TO") ~= "off")
      T.log("trafficYields %s", tostring(cfgTable.trafficYields))
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { from = 100, to = 1700, each = function(T, f)
      local api = onfootApi()
      if not yieldT.car then
        -- the start car can still be rolling at the first E (London: 4 m/s,
        -- "too fast to get out", 2 runs of 6): press it again
        if not api.isOnFoot() and f % 60 == 0 and f <= 400 then T.log("KEYS tap E") end
        if f % 10 ~= 0 or not api.isOnFoot() then return end
        local best = findYieldCar(T)
        if not best then return end
        yieldT.car, yieldT.placedAt = best, f
        yieldT.mode = os.getenv("MODTOWN_TEST_TO")
        local spot = best.spot
        if yieldT.mode == "wrong_lane" then
          local r = best.amb:GetMatrix():GetRow(0)
          spot = spot + Vector3(r.x, 0, r.z) * 7.0
        end
        api.placePed(spot, math.atan(best.back.x, best.back.z))  -- facing the car
        api.setCameraOverride(true)  -- we watch with the free camera
        yieldT.stopped, yieldT.everHeld, yieldT.minGap = 0, false, math.huge
        local L = best.lane
        T.log("standing 30 m ahead of #%d '%s' doing %.1f m/s (%.0f m from the parked car), in its lane: path %d side %d lane %d of %d (car %.2f m off the lane line)%s",
              best.i, tostring(best.amb.Instance:GetName()), best.amb.Speed, best.spot:Dist(T.carPos()),
              L.line.path, L.line.side, L.line.lane, L.line.lanes, L.off,
              yieldT.mode == "wrong_lane" and " -- to=wrong_lane: moved 7 m to the side" or "")
        return
      end
      local since = f - yieldT.placedAt
      -- AI cars still change lanes now and then (London has 4 lanes a side):
      -- until the car is held (or close), keep the ped as far across the road
      -- as the car is, at the same spot along it
      if not yieldT.settled and yieldT.mode ~= "wrong_lane" then
        local t = yieldT.car
        local m = t.amb:GetMatrix()
        local _, gap = laneGap(t.amb, m, api.getPosition())
        local held = api.reactions.isHeld(t.i)
        if held or gap < 16 or since > 240 then
          yieldT.settled = true
          T.log("ped settles: car held %s, bumper gap %.1f m; ped moved across %.1f m to follow the car's lane",
                tostring(held), gap, yieldT.followed or 0)
        else
          local side = Vector3(-t.dir.z, 0, t.dir.x)
          local d = m:GetRow(3) - t.spot
          local lat = d.x * side.x + d.z * side.z
          local want = t.spot + side * lat
          local cur = api.getPosition()
          if math.sqrt((want.x - cur.x) ^ 2 + (want.z - cur.z) ^ 2) > 0.3 then
            api.placePed(Vector3(want.x, cur.y, want.z), math.atan(t.back.x, t.back.z))
            yieldT.followed = math.max(yieldT.followed or 0, math.abs(lat))
          end
        end
      end
      -- until you walk off: is it held, and stopped in your lane in the zone?
      if since >= 1 and since < 310 then
        local t = yieldT.car
        local held = api.reactions.isHeld(t.i)
        local inLane, gap = laneGap(t.amb, t.amb:GetMatrix(), api.getPosition())
        if held then yieldT.everHeld = true end
        if inLane then yieldT.minGap = math.min(yieldT.minGap, gap) end
        if held and inLane and gap <= modCfg.yieldStopGap + 3.0 and api.reactions.speedOf(t.i, t.amb) < 0.5 then
          yieldT.stopped = yieldT.stopped + 1
        end
        if api.getHealth() < 100 then yieldT.hit = true end
      end
      -- watch from above and to the side: the ped, and the road towards the car
      -- camera above the road between the ped and the car (where it's
      -- shown), looking down at both
      if since >= 320 and since <= 370 and api.reactions.isHeld(yieldT.car.i) then
        -- look where its AI is meanwhile (it shouldn't be drawn there)
        for _, h in ipairs(api.reactions.heldCars()) do
          if h.index == yieldT.car.i then aimFreecam(h.aiPos + Vector3(7, 12, 0), h.aiPos) end
        end
        if since == 340 then T.log("SHOT yield_where_ai_is") end
      elseif since <= 600 then
        local p = api.getPosition()
        local c = yieldT.car.amb:GetMatrix():GetRow(3)
        for _, h in ipairs(api.reactions.heldCars()) do
          if h.index == yieldT.car.i and h.pos then c = h.pos end
        end
        local d = c - p
        if d:Mag() > 14 then d = d * (14 / d:Mag()) end
        local mid = p + d * 0.5
        local b = yieldT.car.back
        aimFreecam(mid + Vector3(b.z, 0, -b.x) * 7.0 + Vector3(0, 12, 0), mid)
      end
      if since == 299 then
        for _, h in ipairs(api.reactions.heldCars()) do
          T.log("held #%d shown at %s, its AI at %s; ped at %s", h.index, T.vecStr(h.pos), T.vecStr(h.aiPos), T.vecStr(api.getPosition()))
        end
      end
      if since % 15 == 0 and since <= 600 then
        yieldState(T, string.format("+%.2fs", since / 60))
        local t = yieldT.car
        local m = t.amb:GetMatrix()
        local inLane, gap, lat = laneGap(t.amb, m, api.getPosition())
        T.log("   lane: ped %s, car %s, across %.2f m, in lane %s, gap %.1f; car %.2f m off the lane line; AI lane %s road %s",
              T.vecStr(api.getPosition()), T.vecStr(m:GetRow(3)), lat, tostring(inLane), gap,
              lineOffset(t.lane.line, m:GetRow(3)), tostring(t.amb.CurrentLane), tostring(t.amb.CurrentRoadId))
      end
      if since == 20 then T.log("SHOT yield_approach") end
      if since == 300 then
        local d, held = yieldState(T, "waiting")
        local hst = api.reactions.stats()
        T.log("RESULT waiting: car %.1f m from ped (bumper gap %.1f m), held %s, shown speed %.1f, honks %d, horn played %d, horn heard %d (HornState), mode %s",
              d, select(2, laneGap(yieldT.car.amb, yieldT.car.amb:GetMatrix(), api.getPosition())), tostring(held),
              api.reactions.speedOf(yieldT.car.i, yieldT.car.amb), hst.honks, hst.hornPlays or 0, hst.hornHeard or 0,
              tostring(api.reactions.mode()))
        local verdict = string.format("held %s, stopped in your lane within %.1f m for %d frames, closest bumper gap in your lane %.1f m, hit %s",
                                      tostring(yieldT.everHeld), modCfg.yieldStopGap + 3.0, yieldT.stopped,
                                      math.min(yieldT.minGap, 999), tostring(yieldT.hit or false))
        if yieldT.mode == "off" then
          if yieldT.everHeld then T.log("RESULT FAIL control (to=off): the car was held: %s", verdict)
          else T.log("RESULT ok control (to=off): not held: %s", verdict) end
        elseif not yieldT.everHeld or yieldT.stopped < 20 or yieldT.hit then
          T.log("RESULT FAIL car didn't yield in your lane: %s", verdict)
        else
          T.log("RESULT ok yielded: %s", verdict)
        end
      end
      if since == 280 then T.log("SHOT yield_stopped") end
      -- walk out of its way: turn right a quarter, then run
      if since == 310 then T.log("KEYS down RIGHT") end
      if since == 346 then T.log("KEYS up RIGHT"); T.log("KEYS down UP"); T.log("KEYS down SPACE") end
      if since == 420 then T.log("KEYS release") end
      if since == 450 then T.log("SHOT yield_clear") end
      if since == 520 then T.log("SHOT yield_drive_on") end
      if since == 600 then
        local st = api.reactions.stats()
        T.log("RESULT after: closest %.1f m, health %d, car still held %s, AI speed %.1f, started %d caught up %d let go far %d dropped %d honks %d (played %d, heard %d) max lag %.1f m",
              yieldT.minDist or -1, math.floor(api.getHealth() + 0.5), tostring(api.reactions.isHeld(yieldT.car.i)),
              yieldT.car.amb.Speed, st.started, st.released, st.far, st.dropped, st.honks, st.hornPlays or 0, st.hornHeard or 0, st.maxLag)
        T.log("RESULT held cars at the mod's update: still where shown %d frames, moved by the game %d frames; room moves %d",
              st.keptShown or 0, st.overwritten or 0, st.roomMoves or 0)
      end
      -- later it drives on as its AI drove and is let go once it's back
      -- with its AI or far away
      if since == 1100 then
        local st = api.reactions.stats()
        T.log("RESULT later: car still held %s, caught up %d, let go far %d, dropped %d, held cars %d",
              tostring(api.reactions.isHeld(yieldT.car.i)), st.released, st.far, st.dropped, #api.reactions.heldCars())
      end
      if since == 1140 then T.quit() end
    end },
  { at = 1700, run = function(T) T.log("RESULT FAIL no suitable traffic car found") end },
  { at = 1710, done = true },
}

-- hook-yield (yield.lua): car_size, siren_yield (uses the lane helpers above)
require("scripts/ModtownAutotest/yield").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
  laneOf = laneOf, aheadInLane = aheadInLane,
  ensureLanes = function() if not laneLines then buildLaneLines() end end,
})
-- ped-life (pedlife.lua): ped_run_probe
require("scripts/ModtownAutotest/pedlife").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- hook-cleanup (hookstate.lua): state_clear, traffic_bound, road_id_guard
require("scripts/ModtownAutotest/hookstate").register(scenarios, T, {})
-- save-progress (career.lua): save_progress (to=write, then to=read), save_corrupt
require("scripts/ModtownAutotest/career").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- garage-shop (shop.lua): garage_shop [to=off]
require("scripts/ModtownAutotest/shop").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-fixes (hudqueue.lua): hud_queue [to=off]
require("scripts/ModtownAutotest/hudqueue").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-fixes-2 (playfix.lua): route_dist, route_overshoot, stats_now, hud_map, shop_fixes, jack_honk
require("scripts/ModtownAutotest/playfix").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- crash-hunt (crashhunt.lua): break_eject, water_probe
require("scripts/ModtownAutotest/crashhunt").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, modCfg = modCfg,
})
-- crash-log (crashlog.lua): crashlog_probe
require("scripts/ModtownAutotest/crashlog").register(scenarios, T, { placeOnOpenRoad = placeOnOpenRoad })
-- play-test 23 (playtest23.lua): pt23_stale_hint, pt23_next_offer, pt23_garage_line
require("scripts/ModtownAutotest/playtest23").register(scenarios, T, {
  onfootApi = onfootApi, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 24 (playtest24.lua): pt24_e_choice, pt24_long_label
require("scripts/ModtownAutotest/playtest24").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
  aimFreecam = aimFreecam,
})
-- play-test 25 (playtest25.lua): pt25_foot_cam_wall
require("scripts/ModtownAutotest/playtest25").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
  aimFreecam = aimFreecam,
})
-- play-test 25 fixes (playfixes5.lua): pf5_wall, pf5_corner, pf5_cam, pf5_exit_water, pf5_water_hud
require("scripts/ModtownAutotest/playfixes5").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 26 (playtest26.lua): pt26_order_census
require("scripts/ModtownAutotest/playtest26").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- cam-polish (campolish.lua, after playfixes5: it borrows its wall finder): cp_back_wall, cp_trees, cp_pier_ledge
require("scripts/ModtownAutotest/campolish").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 26 fixes (chasefixes.lua): cf_water_grace, cf_wanted_line
require("scripts/ModtownAutotest/chasefixes").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- loose-ends (looseends.lua): le_cargo_line, le_drop_drive, le_zero_chase
require("scripts/ModtownAutotest/looseends").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
})
-- play-test 27 (playtest27.lua): pt27_foot_open, pt27_star_unseen, pt27_pick_dist
require("scripts/ModtownAutotest/playtest27").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 28 (playtest28.lua): pt28_probe, pt28_hide, pt28_foot_dodge
require("scripts/ModtownAutotest/playtest28").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- cop-unstick (copunstick.lua): cop_unstick [to=away|watch]
require("scripts/ModtownAutotest/copunstick").register(scenarios, T, {
  onfootApi = onfootApi, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 29 (playtest29.lua): pt29_ghost
require("scripts/ModtownAutotest/playtest29").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 30 (playtest30.lua): pt30_rechase, pt30_stand_off, pt30_open_blind
require("scripts/ModtownAutotest/playtest30").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- foot-chase-4 (footchase4.lua): fc4_ram_reverse
require("scripts/ModtownAutotest/footchase4").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam,
})
-- play-test 29 fixes (playfixes7.lua): pf7_drop_side, pf7_order_car, pf7_respray, pf7_water_short
require("scripts/ModtownAutotest/playfixes7").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
})
-- play-test 30 fixes (playfixes8.lua): pf8_payoff, pf8_wrong_car, pf8_bust_cam, pf8_shove
require("scripts/ModtownAutotest/playfixes8").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
  aimFreecam = aimFreecam,
})
-- more-cops (morecops.lua): mc_cops; cfg=copWatch:true logs a cop count in any scenario
require("scripts/ModtownAutotest/morecops").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam,
})
-- foot-cops (footcop.lua): fcop_*
require("scripts/ModtownAutotest/footcop").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- play-test 27 leftovers (playfixes6.lua): pf6_offer_line, pf6_contact, pf6_enter_hint, pf6_pier_e,
-- pf6_water_hud, pf6_pier_bust, pf6_wanted_label
require("scripts/ModtownAutotest/playfixes6").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- enter-camera (entrycam.lua): ecam_open, ecam_wall, ecam_stars, ecam_skip, ecam_hit, ecam_jack
require("scripts/ModtownAutotest/entrycam").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- foot-feel (footfeel.lua): ff_blend [to=move|wall], ff_turn, ff_corner
require("scripts/ModtownAutotest/footfeel").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
})
-- foot-polish (footpolish.lua): foot_route_word, offer_line, refusal_drop
require("scripts/ModtownAutotest/footpolish").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- player-traffic (ptraffic.lua): player_traffic [to=none]
require("scripts/ModtownAutotest/ptraffic").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam, laneOf = laneOf,
  ensureLanes = function() if not laneLines then buildLaneLines() end end,
})
-- missions (missions.lua): mission to=<mode>
require("scripts/ModtownAutotest/missions").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
  pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- play's commands for missions (playmore.lua)
require("scripts/ModtownAutotest/playmore").register(scenarios, T, {
  onfootApi = onfootApi, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
  pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- missions 6 to 10 (missions2.lua, missions3.lua): mission2 to=<mode>
require("scripts/ModtownAutotest/missions2").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
  pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- stunts (stunts.lua): stunts to=<mode>
require("scripts/ModtownAutotest/stunts").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- shooting from the car (gun.lua): gun to=<mode>
require("scripts/ModtownAutotest/gun").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
  pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- shooting on foot (footgun.lua): footgun to=<mode>, footgun_poses
require("scripts/ModtownAutotest/jackanim").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
})
require("scripts/ModtownAutotest/doors").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
})
-- the store (store.lua): store to=<mode>
require("scripts/ModtownAutotest/store").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, CJ = require("scripts/ModtownAutotest/carjobs").h,
})
require("scripts/ModtownAutotest/footgun").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- police work and the car that runs (police.lua): police car=vpcop to=<mode>
require("scripts/ModtownAutotest/police").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- hidden packages and first-aid kits (pickups.lua): pickups to=<mode>
require("scripts/ModtownAutotest/pickups").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- markers, home, the car you keep, who you are (gtahome.lua): gta_home to=<mode>
require("scripts/ModtownAutotest/gtahome").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- nextfix (nextfix.lua): the fixes after the 0.3.19+ play-test, nextfix to=<mode>
require("scripts/ModtownAutotest/nextfix").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- the city round you on foot (citylife.lua, gta-city): city_*
require("scripts/ModtownAutotest/citylife").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- the escape, changing cars, star tiers, roadblocks (heat.lua): heat to=<mode>
require("scripts/ModtownAutotest/heat").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam,
  CJ = require("scripts/ModtownAutotest/carjobs").h,
})
-- upgrades and perks (gtamoney.lua): gta_money to=<mode>
require("scripts/ModtownAutotest/gtamoney").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, pilot = require("scripts/ModtownAutotest/routes").pilot,
})
-- burning cars, shot panic, bailing out (boom.lua): boom to=<mode>
require("scripts/ModtownAutotest/boom").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad, CJ = require("scripts/ModtownAutotest/carjobs").h })
-- things that happen without you, names, news (streetlife.lua): street to=<mode>
require("scripts/ModtownAutotest/streetlife").register(scenarios, T, { onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam, CJ = require("scripts/ModtownAutotest/carjobs").h })
-- who the missions come from, passengers' words (contacts.lua): contacts to=<mode>
require("scripts/ModtownAutotest/contacts").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg,
  CJ = require("scripts/ModtownAutotest/carjobs").h, TJ = require("scripts/ModtownAutotest/taxijobs").h,
})
-- the seven gta branches together (gtanext.lua): gta_next to=<mode>
require("scripts/ModtownAutotest/gtanext").register(scenarios, T, { onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg, aimFreecam = aimFreecam, CJ = require("scripts/ModtownAutotest/carjobs").h, pilot = require("scripts/ModtownAutotest/routes").pilot })
-- what the play-test of the seven branches found (playtest31.lua): gta_next to=pt_<mode>
require("scripts/ModtownAutotest/playtest31").register(require("scripts/ModtownAutotest/gtanext"))
-- rampages (rampage.lua): rampage to=<mode>
require("scripts/ModtownAutotest/rampage").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad, CJ = require("scripts/ModtownAutotest/carjobs").h })
-- crash dents (dents.lua): dents to=<mode>+... car=<name> [cfg=dents:false]
require("scripts/ModtownAutotest/dents").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad, aimFreecam = aimFreecam })
-- the mouse camera and W A S D (mousecam.lua): mousecam to=<mode>+... car=<name> [cfg=mouseCam:false]
require("scripts/ModtownAutotest/mousecam").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- GTA-style driving (drivefeel.lua): drivefeel to=[soft+]<mode>+... car=<name>
require("scripts/ModtownAutotest/drivefeel").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- the mouse on foot (footmouse.lua): footmouse to=<mode>+... [cfg=footMouse:false]
require("scripts/ModtownAutotest/footmouse").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
require("scripts/ModtownAutotest/feelfix").register(scenarios, T, { onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad, modCfg = modCfg })  -- feelfix, raw_window
-- the driving pushed to its limits, and traces to compare with master (feelcheck.lua)
require("scripts/ModtownAutotest/feelcheck").register(scenarios, T, { modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- hitch (hitch.lua): hitch [to=nomod_nogc_foot_...]
require("scripts/ModtownAutotest/hitch").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- gta-hud (gtahud.lua): gta_hud to=<mode>
require("scripts/ModtownAutotest/gtahud").register(scenarios, T, { onfootApi = onfootApi, modCfg = modCfg, placeOnOpenRoad = placeOnOpenRoad })
-- all-traffic (alltraffic.lua): all_traffic [to=<model>,...|none]
require("scripts/ModtownAutotest/alltraffic").register(scenarios, T, {
  onfootApi = onfootApi, placeOnOpenRoad = placeOnOpenRoad,
})


-- horn_probe: which step of playing a wave through AudSoundBase crashes?
-- (traffic_yield froze right when the horn first played)
local hornSnd
scenarios.horn_probe = {
  { at = 60, run = function(T) hornSnd = AudSoundBase(); T.log("created %s", tostring(hornSnd)) end },
  { at = 70, run = function(T)
      local name = os.getenv("MODTOWN_TEST_TO") or "horns\\carhornamb1"
      T.log("loading '%s'", name)
      T.log("RESULT load '%s': %s", name, tostring(hornSnd:Load(name, 0)))
    end },
  { at = 90, run = function(T) T.log("PlayOnce(1, -1)"); hornSnd:PlayOnce(1.0, -1); T.log("RESULT played, IsPlaying %s", tostring(hornSnd.IsPlaying)) end },
  { at = 150, run = function(T) T.log("RESULT still alive 1 s later, IsPlaying %s", tostring(hornSnd.IsPlaying)) end },
  { at = 160, done = true },
}

-- hook_probe: the modtown hook's traffic and pedestrian bindings, watched
-- from the free camera. A moving traffic car is braked to a stop with
-- SetSpeedCap (its AI position must stop too, and cars behind queue), honks
-- with PlayAvoidanceHorn while stopped, then is let go. Then the nearest
-- pedestrian dives with StartSequence("WALK_LDIVE") and should get up and
-- walk on.
local hp = {}
local function hasMember(obj, name)
  local ok, v = pcall(function() return obj[name] end)
  return ok and v ~= nil
end
scenarios.hook_probe = {
  { at = 30, run = placeOnOpenRoad },
  { at = 90, run = function(T)
      local carPos = T.carPos()
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Speed > 6 and amb.Instance.Flags ~= 0 then
          local d = amb:GetMatrix():GetRow(3):Dist(carPos)
          if d > 40 and d < 200 and (not hp.car or d < hp.car.d) then hp.car = { amb = amb, i = i, d = d } end
        end
      end
      local a = hp.car and hp.car.amb
      local ped0 = AIMAP.NumPedestrians > 0 and AIMAP:Pedestrian(0)
      T.log("RESULT bindings: SetSpeedCap %s PlayAvoidanceHorn %s State %s ped Position %s StartSequence %s",
            tostring(a and hasMember(a, "SetSpeedCap")), tostring(a and hasMember(a, "PlayAvoidanceHorn")),
            tostring(a and hasMember(a, "State")), tostring(ped0 and hasMember(ped0, "Position")),
            tostring(ped0 and hasMember(ped0.Instance.AnimationInstance, "StartSequence")))
      if not a then T.log("RESULT no moving traffic car"); return end
      T.log("car #%d '%s' %.0f m away, speed %.1f, state %d, cap %.1f", hp.car.i, tostring(a.Instance:GetName()),
            hp.car.d, a.Speed, a.State, a.SpeedCap)
    end },
  -- brake from f150 (8 m/s^2), hold at 0 until f450, then let go
  { from = 91, to = 600, each = function(T, f)
      local c = hp.car
      if not c then return end
      local a = c.amb
      local m = a:GetMatrix()
      local p = m:GetRow(3)
      -- behind and above it, looking down the road ahead (cars face -Z)
      aimFreecam(p + m:GetRow(2) * 13.0 + Vector3(0, 6, 0), p - m:GetRow(2) * 6.0)
      if f == 150 then c.v0 = a.Speed end
      if f >= 150 and f < 450 then
        a:SetSpeedCap(math.max(0, c.v0 - 8.0 * (f - 150) / 60))
      end
      if f == 450 then a:ClearSpeedCap() end
      if f == 300 then c.stopPos = p end
      if f >= 300 and f < 450 then c.maxCreep = math.max(c.maxCreep or 0, p:Dist(c.stopPos)) end
      if f % 30 == 0 then
        -- nearest other traffic car behind it in its lane
        local behind
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = AIMAP:Vehicle(i)
          if o and i ~= c.i then
            local rel = o:GetMatrix():GetRow(3) - p
            local along = rel:Dot(m:GetRow(2))  -- +Z is behind (cars face -Z)
            if along > 2 and along < 40 and math.abs(rel:Dot(m:GetRow(0))) < 3 and (not behind or along < behind.d) then
              behind = { d = along, v = o.Speed }
            end
          end
        end
        T.log("f%d car speed %.2f (cur %.2f) cap %.2f state %d pos %s%s", f, a.Speed, a.CurSpeed, a.SpeedCap, a.State,
              T.vecStr(p), behind and string.format(" | car behind %.1f m doing %.1f", behind.d, behind.v) or "")
      end
      if f >= 320 and f <= 440 and f % 40 == 0 then
        local ok = a:PlayAvoidanceHorn()
        a:PlayAvoidanceReaction(1.0)
        c.honks = (c.honks or 0) + (ok and 1 or 0)
        T.log("f%d PlayAvoidanceHorn -> %s", f, tostring(ok))
      end
      if f == 160 then T.log("SHOT cap_braking") end
      if f == 330 then T.log("SHOT cap_stopped") end
      if f == 440 then
        T.log("RESULT cap: speed %.2f, crept %.2f m in 2.5 s capped at 0, horn plays %d/4",
              a.Speed, c.maxCreep or -1, c.honks or 0)
      end
      if f == 540 then T.log("SHOT cap_released") end
      if f == 590 then T.log("RESULT released: speed %.1f, cap %.1f", a.Speed, a.SpeedCap) end
    end },
  -- pedestrian dive
  { at = 610, run = function(T)
      local cam = Player.FreeCam:GetPosition()
      for i = 0, AIMAP.NumPedestrians - 1 do
        local ped = AIMAP:Pedestrian(i)
        if ped and ped.State == 0 then
          local d = ped.Position:Dist(cam)
          if not hp.ped or d < hp.ped.d then hp.ped = { ped = ped, i = i, d = d } end
        end
      end
      if not hp.ped then T.log("RESULT no pedestrian"); return end
      local ped = hp.ped.ped
      local anim = ped.Instance.AnimationInstance
      T.log("ped %d %.0f m from camera at %s heading %.2f state %d anim %d (WALK %d)", hp.ped.i, hp.ped.d,
            T.vecStr(ped.Position), ped.Heading, ped.State, anim.State, anim:LookupSequence("WALK"))
      T.log("lookup NOPE -> %d, StartSequence(999) -> %s", anim:LookupSequence("NOPE"), tostring(anim:StartSequence(999)))
    end },
  { from = 611, to = 1000, each = function(T, f)
      local h = hp.ped
      if not h then return end
      local ped, anim = h.ped, h.ped.Instance.AnimationInstance
      local p = ped.Position
      local fwd = Vector3(math.sin(ped.Heading), 0, math.cos(ped.Heading))
      local side = Vector3(fwd.z, 0, -fwd.x)
      if f < 640 or not h.camAt then h.camAt = p + side * 6.0 - fwd * 3.0 + Vector3(0, 3.5, 0) end
      aimFreecam(h.camAt, p + Vector3(0, 0.8, 0))
      if f == 640 then
        local name = (anim.State == anim:LookupSequence("WALK")) and "WALK_LDIVE" or "ANTIC_LDIVE"
        local idx = anim:LookupSequence(name)
        h.diveFrom = p
        T.log("start %s (%d) from anim %d: %s", name, idx, anim.State, tostring(anim:StartSequence(idx)))
        ped.Audio:PlayAvoidanceReaction(1.0)
      end
      if f % 10 == 0 then
        T.log("f%d ped state %d anim %d next %d frame %d pos %s heading %.2f", f, ped.State, anim.State, anim.NextState,
              anim.Frame, T.vecStr(p), ped.Heading)
      end
      if f == 630 then T.log("SHOT dive_0") end
      if f == 660 then T.log("SHOT dive_1") end
      if f == 690 then T.log("SHOT dive_2") end
      if f == 760 then T.log("SHOT dive_3") end
      if f == 950 then
        T.log("SHOT dive_after")
        T.log("RESULT dive: moved %.1f m since the dive, now state %d anim %d (WALK %d)", p:Dist(h.diveFrom or p),
              ped.State, anim.State, anim:LookupSequence("WALK"))
      end
    end },
  { at = 1010, done = true },
}

-------------------------------------------------------------------------------
-- Pedestrians getting out of the way (peddodge.lua)
-------------------------------------------------------------------------------
local PD_SEQS = { "STAND", "STAND2", "STAND_WALK", "WALK", "WALK_STAND", "RUN", "RUN_WALK", "BACKUP", "BACKUP_WALK",
  "STAND_ANTIC", "ANTIC", "ANTIC2", "ANTIC_WALK", "WALK_ANTIC", "WALK_LDIVE", "WALK_RDIVE", "ANTIC_LDIVE",
  "ANTIC_RDIVE", "LDIVE", "RDIVE", "LDIVE_GROUNDL", "RDIVE_GROUNDR", "GROUND_STANDL", "GROUND_STANDL2",
  "GROUND_STANDR", "GROUND_STANDR2" }
local PD_REACTING = { STAND_ANTIC = true, ANTIC = true, WALK_ANTIC = true, WALK_LDIVE = true, WALK_RDIVE = true,
  ANTIC_LDIVE = true, ANTIC_RDIVE = true, LDIVE = true, RDIVE = true, LDIVE_GROUNDL = true, RDIVE_GROUNDR = true,
  GROUND_STANDL = true, GROUND_STANDL2 = true, GROUND_STANDR = true, GROUND_STANDR2 = true }
local PD_UPRIGHT = { STAND = true, STAND2 = true, STAND_WALK = true, WALK = true, WALK_STAND = true, RUN = true,
  ANTIC_WALK = true, RUN_WALK = true }
local function pdSeqName(anim, state)
  for _, n in ipairs(PD_SEQS) do
    if anim:LookupSequence(n) == state then return n end
  end
  return "#" .. tostring(state)
end
local function pdGround(p)
  local hit = PHYS:Collide(p + Vector3(0, 3, 0), p - Vector3(0, 6, 0))
  return hit and hit.Point.y or nil
end
local function pdFlat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end

-- A walking (or, with `seqs`, e.g. standing) pedestrian with `ahead` m of
-- clear, level ground in front of it and `behind` m behind, away from the
-- player's car; nearest to `from`.
local function pdFindPed(from, ahead, behind, used, seqs)
  local carPos = Player.Car:GetICS():GetPosition()
  local up = Vector3(0, 1.0, 0)
  local best
  seqs = seqs or { WALK = true }
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and ped.State == 0 and not used[i] then
      local anim = ped.Instance.AnimationInstance
      if seqs[pdSeqName(anim, anim.State)] then
        local p = ped.Position
        local d = pdFlat(p, from)
        local fx, fz = math.sin(ped.Heading), math.cos(ped.Heading)
        local spot = Vector3(p.x + fx * ahead, p.y, p.z + fz * ahead)
        local beyond = Vector3(p.x - fx * behind, p.y, p.z - fz * behind)
        if d < 160 and (not best or d < best.d) and pdFlat(p, carPos) > 15 and pdFlat(spot, carPos) > 15 then
          local g = pdGround(spot)
          if g and math.abs(g - p.y) < 1.0 and not PHYS:Collide(spot + up, p + up)
             and not PHYS:Collide(p + up, beyond + up) then
            best = { i = i, ped = ped, d = d, p = p, fwd = Vector3(fx, 0, fz), spot = Vector3(spot.x, g, spot.z) }
          end
        end
      end
    end
  end
  return best
end

-- ped_dodge [to=off]: sprint at pedestrians with real keys (E to get out,
-- then UP + SPACE). Each of PD_TRIES tries puts the player 13 m in front of
-- a different walking ped, facing it, watched from the side by the free
-- camera; the player sprints 2.6 s, straight through where the ped was.
-- Checks per try: the ped reacted (brace/dive sequence), how far from the
-- player, that it got up and walked or stood again, the largest step it
-- made in one frame (a snap or teleport would show), the closest the
-- player got to it. Summary: frame times, the module's scan cost and its
-- stuck count. FAILs unless at least 4 of 6 peds reacted with nothing
-- stuck or snapping; to=off (feature off, the control) FAILs if any did.
-- Shots pd<n>_start, pd<n>_react, pd<n>_dive, pd<n>_down, pd<n>_after.
local PD_TRIES = 6
local PD_START = 13.0
local pd = nil
local function pdTry(T, api)
  local now = os.clock()
  local t = pd.cur
  local ped = t.ped
  local p = ped.Position
  local anim = ped.Instance.AnimationInstance
  local name = pdSeqName(anim, anim.State)
  local me = api.getPosition()
  -- a snap or teleport shows as a burst of speed (walk 1.5, dive 4-8 m/s,
  -- measured over >= 0.1 s, since single frames' clock times jitter
  if t.lastP and pdFlat(p, t.lastP) > 10 then t.recycled = true end
  if not t.lastT or now - t.lastT >= 0.1 then
    local stepSpeed = t.lastT and pdFlat(p, t.lastP) / (now - t.lastT) or 0
    t.lastP, t.lastT = p, now
    -- only while our reaction plays (a ped's own stock RUN can be fast)
    local reacting = t.reactedAt and (not t.upAt or now - t.upAt < 0.5)
    if reacting and not t.recycled and stepSpeed > t.maxStep then t.maxStep = stepSpeed end
  end
  local dist = pdFlat(p, me)
  if dist < t.closest then t.closest = dist end
  if name ~= t.lastName then
    T.log("try %d: ped #%d %s -> %s at %s, you %.1f m away (%s)", pd.n, t.i, t.lastName, name, T.vecStr(p), dist,
          api.isRunning() and "running" or "not running")
    t.lastName = name
  end
  if PD_REACTING[name] and not t.reactedAt then
    t.reactedAt, t.reactedName, t.reactDist, t.reactFrom = now, name, dist, p
    T.log("SHOT pd%d_react", pd.n)
  end
  if t.reactedAt then
    local since = now - t.reactedAt
    if since > 0.4 and not t.shotDive then t.shotDive = true; T.log("SHOT pd%d_dive", pd.n) end
    if since > 1.1 and not t.shotDown then t.shotDown = true; T.log("SHOT pd%d_down", pd.n) end
    if PD_UPRIGHT[name] and since > 0.3 and not t.upAt then
      t.upAt, t.upName = now, name
    end
  end
  local age = now - t.t0
  if t.phase == "run" and age > 2.6 then
    T.log("KEYS release")
    t.phase = "watch"
    t.runEnd = me
  end
  local doneWatching = t.phase == "watch" and ((t.upAt and now - t.upAt > 0.8) or age > 8.0 or t.recycled)
  if doneWatching then
    T.log("SHOT pd%d_after", pd.n)
    -- how far the ped ended up from the line you ran along
    local a, b = t.start, t.runEnd
    local dx, dz = b.x - a.x, b.z - a.z
    local len = math.max(0.01, math.sqrt(dx * dx + dz * dz))
    local off = math.abs((p.x - a.x) * dz - (p.z - a.z) * dx) / len
    local verdict
    if t.recycled then verdict = "recycled"
    elseif not t.reactedAt then verdict = "no reaction"
    elseif not t.upAt then verdict = "STUCK"
    else verdict = string.format("%s at %.1f m, up again (%s) after %.1f s", t.reactedName, t.reactDist, t.upName,
                                  t.upAt - t.reactedAt) end
    T.log("RESULT try %d: ped #%d %s; fastest it moved %.1f m/s; closest %.1f m; %.1f m off your line at the end; you ran %.1f m",
          pd.n, t.i, verdict, t.maxStep, t.closest, off, len)
    table.insert(pd.results, { reacted = t.reactedAt ~= nil, up = t.upAt ~= nil, recycled = t.recycled,
                               maxStep = t.maxStep, name = t.reactedName })
    pd.cur = nil
    pd.next = now + 0.6
  end
end

scenarios.ped_dodge = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local off = os.getenv("MODTOWN_TEST_TO") == "off"
      modCfg.pedDodge = not off
      pd = { phase = "exit", t = os.clock(), taps = 1, n = 0, results = {}, used = {}, off = off,
             stand = os.getenv("MODTOWN_TEST_TO") == "stand",
             frames = 0, dtSum = 0, dtMax = 0, slow = 0 }
      T.log("ped_dodge: feature %s, %d peds in the city now", off and "OFF (control)" or "on", AIMAP.NumPedestrians)
      onfootApi().peddodge.trace = function(fmt, ...) T.log("TRACE " .. fmt, ...) end
    end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { from = 61, to = 1e9, each = function(T, f)
      if not pd then return end
      local api, now = onfootApi(), os.clock()
      if pd.lastClock and pd.n > 0 then
        local dt = now - pd.lastClock
        pd.frames, pd.dtSum = pd.frames + 1, pd.dtSum + dt
        if dt > pd.dtMax then pd.dtMax = dt end
        if dt > 0.05 then pd.slow = pd.slow + 1 end
      end
      pd.lastClock = now
      if pd.phase == "exit" then
        if now - pd.t < 2.0 then return end
        if api.isOnFoot() then
          T.log("E got the player out (tap %d)", pd.taps)
        elseif pd.taps < 2 then
          pd.taps, pd.t = 2, now
          T.log("first E tap ignored (still driving); tapping again")
          T.log("KEYS tap E")
          return
        else
          T.log("second E tap ignored too; exitCar via API: %s", tostring(api.exitCar()))
        end
        T.log("dodge module supported: %s", tostring(api.peddodge.supported()))
        api.setCameraOverride(true)
        pd.phase, pd.next = "tries", now
        return
      end
      if pd.cur then pdTry(T, api); return end
      if now < pd.next then return end
      if pd.n >= (pd.limit or PD_TRIES) then
        local reacted, stuck, snapped, counted = 0, 0, 0, 0
        for _, r in ipairs(pd.results) do
          if not r.recycled then
            counted = counted + 1
            if r.reacted then reacted = reacted + 1 end
            if r.reacted and not r.up then stuck = stuck + 1 end
            if r.maxStep > 16 then snapped = snapped + 1 end
          end
        end
        local s = api.peddodge.stats()
        T.log("RESULT module: dives %d, braces %d (then dived %d, overridden %d), wall-saved %d, finished %d, stuck %d, recycled %d, longest %.1f s; %d scans of %.0f peds avg, %.2f ms avg, %.2f ms max (one reaction at most %.2f ms)",
              s.dives, s.braces, s.braceDives, s.overridden, s.walled, s.finished, s.stuck, s.recycled, s.longestDive, s.scans,
              s.scans > 0 and s.scanned / s.scans or 0, s.scans > 0 and s.scanTime / s.scans * 1000 or 0, s.maxScanTime * 1000, s.maxReactTime * 1000)
        T.log("RESULT frames: %d, avg %.1f ms, max %.1f ms, %d over 50 ms; %d peds in the city",
              pd.frames, pd.frames > 0 and pd.dtSum / pd.frames * 1000 or 0, pd.dtMax * 1000, pd.slow, AIMAP.NumPedestrians)
        T.log("RESULT %d of %d peds reacted (%d recycled mid-try), %d stuck, %d snapped", reacted, counted,
              #pd.results - counted, stuck, snapped)
        if pd.off then
          if reacted > 0 then T.log("RESULT FAIL control: %d peds reacted with the feature off", reacted)
          else T.log("RESULT ok control: no ped reacted with the feature off") end
        elseif counted < (pd.stand and 2 or 4) then T.log("RESULT FAIL only %d usable tries", counted)
        elseif reacted < math.min(counted, pd.stand and 2 or 4) then T.log("RESULT FAIL only %d of %d peds got out of the way", reacted, counted)
        elseif stuck > 0 or s.stuck > 0 then T.log("RESULT FAIL %d peds stuck mid-animation (module %d)", stuck, s.stuck)
        elseif snapped > 0 then T.log("RESULT FAIL %d peds moved faster than 16 m/s (snap or teleport)", snapped)
        else T.log("RESULT ok %d of %d peds dived or braced and got up again", reacted, counted) end
        pd = nil
        T.quit()
        return
      end
      -- the last two tries prefer a standing ped (it braces, then dives)
      -- (to=stand: only standing ones)
      local standing = { STAND = true, STAND2 = true, WALK_STAND = true }
      local t = (pd.stand or pd.n >= PD_TRIES - 2) and pdFindPed(api.getPosition(), PD_START, 8.0, pd.used, standing)
      if not pd.stand then t = t or pdFindPed(api.getPosition(), PD_START, 8.0, pd.used) end
      if not t then
        if pd.stand and pd.n >= 2 and now - pd.next > 20 then
          pd.limit = pd.n  -- no more standing peds about: sum up what we have
        elseif now - pd.next > (pd.stand and 40 or 15) then
          T.log("RESULT FAIL no %s pedestrian with a clear run found", pd.stand and "standing" or "walking"); T.quit()
        end
        return
      end
      pd.n = pd.n + 1
      pd.used[t.i] = true
      local h = math.atan(-t.fwd.x, -t.fwd.z)
      api.placePed(t.spot, h)
      local mid = t.p + t.fwd * 4.0
      local perp = Vector3(t.fwd.z, 0, -t.fwd.x)
      aimFreecam(mid + perp * 9.0 + Vector3(0, 4.0, 0), mid + Vector3(0, 0.8, 0))
      t.t0, t.phase, t.maxStep, t.closest, t.start = now, "run", 0, math.huge, t.spot
      t.lastName = pdSeqName(t.ped.Instance.AnimationInstance, t.ped.Instance.AnimationInstance.State)
      pd.cur = t
      T.log("try %d: ped #%d at %s (%.0f m away) walking %s; you at %s, sprinting at it", pd.n, t.i, T.vecStr(t.p),
            t.d, T.vecStr(t.fwd), T.vecStr(t.spot))
      T.log("SHOT pd%d_start", pd.n)
      T.log("KEYS down UP")
      T.log("KEYS down SPACE")
    end },
}

-- ped_dodge_cops [to=off]: 3 stars, sitting in the car, for 75 s (wanted
-- again after each bust): cops race in at up to 60-90 m/s. Peds in a
-- chasing cop's path should dive (pedDodgeCops; to=off is the control).
-- Measurements, no verdict beyond "nothing stuck": dives for cops, peds the
-- game marks hit (AI State 3), frame times. The first 4 cop dives are
-- filmed from the side: shots pdk<n>_react, _dive, _down.
local pdk = nil
local function forEachCopNear(pos, fn)
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      local ics = cop.Car:GetICS()
      local v = ics.Velocity
      fn(cop, pdFlat(ics:GetPosition(), pos), math.sqrt(v.x * v.x + v.z * v.z))
    end
  end
end
scenarios.ped_dodge_cops = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local off = os.getenv("MODTOWN_TEST_TO") == "off"
      modCfg.pedDodgeCops = not off
      modCfg.pedDodge = not off  -- control: the whole module off
      pdk = { t0 = os.clock(), seen = 0, hits = 0, wasState = {}, shots = 0, busts = 0, frames = 0, dtSum = 0, dtMax = 0 }
      T.log("ped_dodge_cops: dodging cops %s", off and "OFF (control)" or "on")
      onfootApi().peddodge.trace = function(fmt, ...) T.log("TRACE " .. fmt, ...) end
    end },
  { from = 31, to = 1e9, each = function(T, f)
      if not pdk then return end
      local api, now = onfootApi(), os.clock()
      if pdk.last then
        local dt = now - pdk.last
        pdk.frames, pdk.dtSum, pdk.dtMax = pdk.frames + 1, pdk.dtSum + dt, math.max(pdk.dtMax, dt)
      end
      pdk.last = now
      if api.getWanted() == 0 and not api.respawnPending() and now - (pdk.raised or 0) > 5 then
        if pdk.raised then pdk.busts = pdk.busts + 1 end
        for _ = 1, 3 do api.raiseWanted("test") end
        pdk.raised = now
      end
      if f % 3 == 0 then
        for i = 0, AIMAP.NumPedestrians - 1 do
          local ped = AIMAP:Pedestrian(i)
          if ped then
            local s = ped.State
            if s == 3 and pdk.wasState[i] ~= 3 then
              pdk.hits = pdk.hits + 1
              local near, nd, nv = nil, math.huge, 0
              forEachCopNear(ped.Position, function(cop, d, v) if d < nd then near, nd, nv = cop, d, v end end)
              T.log("ped #%d hit (AI state 3, was %s) at %s; nearest chasing cop %s; your car %.1f m doing %.1f m/s",
                    i, tostring(pdk.wasState[i]), T.vecStr(ped.Position),
                    near and string.format("%.1f m doing %.1f m/s", nd, nv) or "none", pdFlat(ped.Position, T.carPos()),
                    T.carSpeed())
            end
            pdk.wasState[i] = s
          end
        end
      end
      local s = api.peddodge.stats()
      local c = s.byKind.cop or 0
      if c > pdk.seen then
        pdk.seen = c
        local d = s.lastDive
        T.log("ped #%d %s %s for a cop at %s", d.index, d.phase == "dive" and "dives" or "braces",
              d.side == "L" and "left" or "right", T.vecStr(d.from))
        if pdk.shots < 4 and not pdk.follow then
          pdk.shots = pdk.shots + 1
          local h = d.from
          pdk.follow = { i = d.index, t = now, n = pdk.shots,
                         cam = h + Vector3(7, 5, 7), at = h + Vector3(0, 0.8, 0) }
        end
      end
      local fo = pdk.follow
      if fo then
        aimFreecam(fo.cam, fo.at)
        local age = now - fo.t
        if age > 0.05 and not fo.s1 then fo.s1 = true; T.log("SHOT pdk%d_react", fo.n) end
        if age > 0.5 and not fo.s2 then fo.s2 = true; T.log("SHOT pdk%d_dive", fo.n) end
        if age > 1.2 and not fo.s3 then fo.s3 = true; T.log("SHOT pdk%d_down", fo.n) end
        if age > 1.6 then pdk.follow = nil; Player.CamView:SetCam(Player.NearCam) end
      end
      if now - pdk.t0 > 75 then
        local by = {}
        for k, n in pairs(s.byKind) do by[#by + 1] = k .. " " .. n end
        T.log("RESULT cops: %d reactions to cops (%s), %d peds hit, %d busts in 75 s; module stuck %d, finished %d, taken over by the AI %d, in a path but busy with the stock AI %d, scans %d at %.2f ms avg / %.2f ms max",
              c, table.concat(by, ", "), pdk.hits, pdk.busts, s.stuck, s.finished, s.takenOver, s.busy, s.scans,
              s.scans > 0 and s.scanTime / s.scans * 1000 or 0, s.maxScanTime * 1000)
        T.log("RESULT frames: %d, avg %.1f ms, max %.1f ms", pdk.frames, pdk.frames > 0 and pdk.dtSum / pdk.frames * 1000 or 0,
              pdk.dtMax * 1000)
        if s.stuck > 0 then T.log("RESULT FAIL %d peds stuck mid-animation", s.stuck) end
        pdk = nil
        T.quit()
      end
    end },
}

-- render_crash [to=nocam|nocops|unsafe|nocops_unsafe]: the vglBegin+0x45
-- renderer crash. Sits in the car for 90 s with 3 stars (cops come, ram,
-- bust; wanted again after each bust) while the free camera is aimed
-- (aimFreecam, as the shot scenarios do) at a random spot within 60 m every
-- 1.5 s (seeded: same spots each run), then handed back to NearCam for
-- 0.5 s. to=nocam: no free camera; to=nocops: no wanted; unsafe: switch to
-- the free camera the old way (crashes in sf at the 6th aim).
local rc = nil
scenarios.render_crash = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local to = os.getenv("MODTOWN_TEST_TO") or ""
      rc = { t0 = os.clock(), cam = to ~= "nocam", cops = not to:find("nocops"), n = 0, next = os.clock() + 1.0, busts = 0 }
      freecamUnsafe = to:find("unsafe") ~= nil
      math.randomseed(12345)
      T.log("render_crash: free camera %s, cops %s, unsafe switch %s", tostring(rc.cam), tostring(rc.cops), tostring(freecamUnsafe))
    end },
  { from = 31, to = 1e9, each = function(T, f)
      if not rc then return end
      local api, now = onfootApi(), os.clock()
      if rc.cops and api.getWanted() == 0 and not api.respawnPending() and now - (rc.raised or 0) > 5 then
        if rc.raised then rc.busts = rc.busts + 1 end
        for _ = 1, 3 do api.raiseWanted("test") end
        rc.raised = now
      end
      if rc.cam then
        if now >= rc.next then
          if rc.aim then
            rc.aim = nil
            Player.CamView:SetCam(Player.NearCam)
            rc.next = now + 0.5
          else
            local c = T.carPos()
            local a = math.random() * 2 * math.pi
            local d = 5 + math.random() * 55
            local at = c + Vector3(math.cos(a) * d, 0, math.sin(a) * d)
            local b = math.random() * 2 * math.pi
            rc.aim = { cam = at + Vector3(math.cos(b) * 8, 3 + math.random() * 6, math.sin(b) * 8), at = at }
            rc.n = rc.n + 1
            T.log("aim %d: camera %s looking at %s", rc.n, T.vecStr(rc.aim.cam), T.vecStr(rc.aim.at))
            rc.next = now + 1.5
          end
        end
        if rc.aim then aimFreecam(rc.aim.cam, rc.aim.at) end
      end
      if now - rc.t0 > 90 then
        T.log("RESULT render_crash: %d free-camera aims, %d busts, no crash", rc.n, rc.busts)
        rc = nil
        T.quit()
      end
    end },
}

-- ped_dodge_car: does the stock game already make peds dodge the player's
-- car? Three times: the car is put 35 m in front of a walking ped, facing
-- it, and driven at it with the real UP key (pedDodgeCars is off, so this
-- is the stock AI). Logs the ped's AI State (1 anticipate, 2 avoid, 3 hit)
-- and its sequences; shots pdc<n>_*.
local pdc = nil
scenarios.ped_dodge_car = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      pdc = { n = 0, next = os.clock() + 1.0, used = {}, results = {},
              conflict = os.getenv("MODTOWN_TEST_TO") == "conflict" }
      T.log("ped_dodge_car: pedDodgeCars %s%s", tostring(modCfg.pedDodgeCars),
            pdc.conflict and ", forcing our dive just before the stock reaction" or "")
      onfootApi().peddodge.trace = function(fmt, ...) T.log("TRACE " .. fmt, ...) end
    end },
  { from = 31, to = 1e9, each = function(T, f)
      if not pdc then return end
      local now = os.clock()
      local t = pdc.cur
      if t then
        local ped = t.ped
        local p = ped.Position
        local anim = ped.Instance.AnimationInstance
        local name = pdSeqName(anim, anim.State)
        local carPos = T.carPos()
        local dist = pdFlat(p, carPos)
        local speed = T.carSpeed()
        local step = t.lastP and pdFlat(p, t.lastP) or 0
        t.lastP = p
        if step > 10 then t.recycled = true end
        if not t.recycled and step > t.maxStep then t.maxStep = step end
        if dist < t.closest then t.closest, t.closestSpeed = dist, speed end
        if ped.State > t.maxState then t.maxState = ped.State end
        -- to=conflict: our dive starts just before the stock AI notices the
        -- car (~21 m), so its avoid logic takes over a ped mid-dive
        if pdc.conflict and not t.forced and dist < 27 and ped.State == 0 then
          t.forced = true
          local d = Vector3(p.x - carPos.x, 0, p.z - carPos.z)
          local len = math.max(0.01, math.sqrt(d.x * d.x + d.z * d.z))
          T.log("car try %d: forcing our reaction on ped #%d at %.1f m: %s", pdc.n, t.i, dist,
                tostring(onfootApi().peddodge.forceReact(t.i, 0.3, d.x / len, d.z / len)))
        end
        if name ~= t.lastName or ped.State ~= t.lastState then
          T.log("car try %d: ped #%d state %d %s, car %.1f m away at %.1f m/s", pdc.n, t.i, ped.State, name, dist, speed)
          t.lastName, t.lastState = name, ped.State
          if PD_REACTING[name] then t.seqs[name] = true end
        end
        if ped.State > 0 and not t.reactedAt then
          t.reactedAt, t.reactDist, t.reactSpeed = now, dist, speed
          T.log("SHOT pdc%d_react", pdc.n)
        end
        if t.reactedAt and now - t.reactedAt > 0.5 and not t.shot2 then t.shot2 = true; T.log("SHOT pdc%d_dive", pdc.n) end
        local age = now - t.t0
        if age > 3.5 and not t.released then t.released = true; T.log("KEYS release") end
        if age > 7 or t.recycled then
          local seqs = {}
          for k in pairs(t.seqs) do seqs[#seqs + 1] = k end
          T.log("RESULT car try %d: ped #%d max AI state %d (%s), sequences %s; reacted %s; closest %.1f m at %.1f m/s; max step %.2f m%s",
                pdc.n, t.i, t.maxState, ({ [0] = "never reacted", "anticipate", "avoid", "hit" })[t.maxState] or "?",
                #seqs > 0 and table.concat(seqs, ",") or "none",
                t.reactedAt and string.format("at %.1f m, car %.1f m/s", t.reactDist, t.reactSpeed) or "never",
                t.closest, t.closestSpeed or 0, t.maxStep, t.recycled and " (recycled)" or "")
          table.insert(pdc.results, t.maxState)
          pdc.cur, pdc.next = nil, now + 0.5
        end
        return
      end
      if now < pdc.next then return end
      if pdc.n >= (pdc.conflict and 6 or 3) then
        local reacted = 0
        for _, s in ipairs(pdc.results) do if s > 0 then reacted = reacted + 1 end end
        T.log("RESULT stock: %d of %d peds reacted to the player's car by themselves", reacted, #pdc.results)
        T.quit()
        return
      end
      local t = pdFindPed(T.carPos(), 30.0, 6.0, pdc.used)
      if not t then
        if now - pdc.next > 15 then T.log("RESULT FAIL no walking pedestrian with a clear run found"); T.quit() end
        return
      end
      pdc.n = pdc.n + 1
      pdc.used[t.i] = true
      -- car faces -Z: forward = -row 2 = towards the ped
      local d = t.fwd * -1.0
      local s, c = -d.x, -d.z
      local y = t.spot.y + 0.6
      Player.Car:GetICS():SetMatrix(Matrix34(c, 0, -s, 0, 1, 0, s, 0, c, t.spot.x, y, t.spot.z))
      Player.Car:GetICS().Velocity = Vector3(0, 0, 0)
      local mid = t.p + t.fwd * 10.0
      local perp = Vector3(t.fwd.z, 0, -t.fwd.x)
      aimFreecam(mid + perp * 14.0 + Vector3(0, 6.0, 0), mid + Vector3(0, 0.8, 0))
      t.t0, t.maxStep, t.closest, t.maxState, t.seqs = now, 0, math.huge, 0, {}
      pdc.cur = t
      T.log("car try %d: ped #%d at %s walking %s; car at %s facing it", pdc.n, t.i, T.vecStr(t.p), T.vecStr(t.fwd),
            T.vecStr(t.spot))
      T.log("SHOT pdc%d_start", pdc.n)
      T.log("KEYS down UP")
    end },
}

-- with the audio-unregister fix
-- respawn_probe: city layout for picking respawn spots
-- respawn_spots: every respawn anchor of the city (and a few fallback
-- points) must give a spot with the car at the kerb, near the ped.
-- (A bad AI-map segment by sf's police anchor at -41.7, 25.4 once put the
-- car 62 m from the respawned ped.)
scenarios.respawn_spots = {
  { at = 60, run = function(T)
      local api = onfootApi()
      -- to=nogap: the control, without the lane-sidewalk gap limit
      if os.getenv("MODTOWN_TEST_TO") == "nogap" then modCfg.respawnMaxKerbGap = 1e9 end
      local spots = modCfg.respawnSpots[string.lower(Level.Name)] or {}
      local checks = {}
      for kind, list in pairs({ hospital = spots.hospital or {}, police = spots.police or {} }) do
        for _, a in ipairs(list) do
          table.insert(checks, { kind = kind == "police" and "busted" or "wasted", here = Vector3(a[1], 0, a[2]) })
        end
      end
      for _, p in ipairs({ { 0, 0 }, { -500, -500 }, { 200, 200 }, { -1000, 500 } }) do
        table.insert(checks, { kind = "busted", here = Vector3(p[1], 0, p[2]) })
      end
      local bad = 0
      for _, c in ipairs(checks) do
        local s = api.respawnSpotFor(c.kind, c.here)
        if s == nil then
          T.log("%s from %s: no spot", c.kind, T.vecStr(c.here))
        else
          local walk = s.walk + s.fwd * modCfg.respawnPedAhead
          local d = math.sqrt((walk.x - s.kerb.x) ^ 2 + (walk.z - s.kerb.z) ^ 2)
          T.log("%s from %s: walk %s, car-ped %.1f m, lane-sidewalk %.1f m", c.kind, T.vecStr(c.here),
                T.vecStr(s.walk), d, s.gap or -1)
          if d > 10 then bad = bad + 1; T.log("RESULT FAIL car %.1f m from the ped (%s from %s)", d, c.kind, T.vecStr(c.here)) end
        end
      end
      T.log("RESULT ok %d respawn spots checked, %d bad", #checks, bad)
    end },
  { at = 90, done = true },
}

scenarios.respawn_probe = {
  { at = 60, run = function(T)
      T.log("city '%s' vehicle '%s' car '%s'", tostring(MMSTATE.CityName), tostring(MMSTATE.VehicleName),
            tostring(Player.Car.CarDamage.Name))
      local n = AIMAP.NumIntersections
      local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
      local all = {}
      for i = 0, n - 1 do
        local c = AIMAP:Intersection(i).Center
        table.insert(all, c)
        x0, x1, z0, z1 = math.min(x0, c.x), math.max(x1, c.x), math.min(z0, c.z), math.max(z1, c.z)
      end
      T.log("%d intersections, %d paths; x %.0f..%.0f z %.0f..%.0f", n, AIMAP.NumPaths, x0, x1, z0, z1)
      for gx = 0, 3 do
        for gz = 0, 3 do
          local cx, cz = x0 + (gx + 0.5) * (x1 - x0) / 4, z0 + (gz + 0.5) * (z1 - z0) / 4
          local best, bd
          for _, c in ipairs(all) do
            local d = math.sqrt((c.x - cx) ^ 2 + (c.z - cz) ^ 2)
            if not bd or d < bd then best, bd = c, d end
          end
          T.log("cell %d,%d: intersection at %s (%.0f m from cell centre)", gx, gz, T.vecStr(best), bd)
        end
      end
      local withWalk, total = 0, 0
      for i = 0, AIMAP.NumPaths - 1 do
        local p = AIMAP:Path(i)
        total = total + 1
        if p:GetSidewalkCount(0) > 0 or p:GetSidewalkCount(1) > 0 then withWalk = withWalk + 1 end
        if i < 3 then
          T.log("path %d: verts %d lanes %d/%d walks %d/%d flags 0x%X c0 %s lane0 %s walk0 %s", i, p.NumVerts,
                p:GetLaneCount(0), p:GetLaneCount(1), p:GetSidewalkCount(0), p:GetSidewalkCount(1), p.Flags,
                T.vecStr(p:GetCenterVertex(0)), T.vecStr(p:GetLaneVertex(0, 0, 0)), T.vecStr(p:GetSidewalkVertex(0, 0, 0)))
        end
      end
      T.log("%d of %d paths have sidewalks", withWalk, total)
    end },
  { at = 90, done = true },
}

-- respawn_busted / respawn_wasted: get busted (sit in a stolen car) or
-- wasted (stand in front of traffic), then check the respawn: on foot on a
-- pavement, full health, no wanted level, own car parked at the kerb; then
-- walk to it, get in and drive off with real keys.
local rs
local function nearestTraffic(pos)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local d = amb:GetMatrix():GetRow(3):Dist(pos)
      if not best or d < best then best = d end
    end
  end
  return best
end
local function groundY(p)
  local hit = PHYS:Collide(p + Vector3(0, 3, 0), p - Vector3(0, 20, 0))
  return hit and hit.Point.y or nil
end
local function respawnTick(T, frame, kind)
  local api = onfootApi()
  local pending = api.respawnPending()
  if not rs.downAt and pending then
    rs.downAt, rs.downPos = frame, (api.isOnFoot() and api.getPosition() or T.carPos())
    T.log("%s at frame %d at %s; health %d, wanted %d, car '%s'", string.upper(pending), frame, T.vecStr(rs.downPos),
          math.floor(api.getHealth() + 0.5), api.getWanted(), tostring(api.getCarName()))
    if pending ~= kind then T.log("RESULT FAIL expected %s, got %s", kind, pending) end
  end
  if rs.downAt and frame == rs.downAt + 30 then T.log("SHOT %s", kind) end
  if rs.downAt and not rs.backAt and not pending then
    rs.backAt = frame
    rs.carRespawn = T.carPos()
    T.log("mod: %s", tostring(api.lastRespawn and api.lastRespawn()))
    local p, c = api.getPosition(), T.carPos()
    local pg, cg = groundY(p), groundY(c)
    T.log("RESULT respawned %.1f s after %s: on foot %s, health %d, wanted %d, car '%s' (was '%s')",
          (frame - rs.downAt) / 60, kind, tostring(api.isOnFoot()), math.floor(api.getHealth() + 0.5),
          api.getWanted(), tostring(api.getCarName()), tostring(rs.carBefore))
    T.log("RESULT moved %.0f m; ped %s (%.2f above ground), car %s (%.2f above ground), ped-car %.1f m, nearest traffic %s m",
          p:Dist(rs.downPos), T.vecStr(p), pg and p.y - pg or -99, T.vecStr(c), cg and c.y - cg or -99,
          p:Dist(c), tostring(nearestTraffic(p) and math.floor(nearestTraffic(p)) or "-"))
  end
  if not rs.backAt then return end
  local f = frame - rs.backAt
  if f == 30 then T.log("SHOT respawned") end
  if f == 60 then
    T.log("RESULT parked car moved %.2f m in its first second", rs.carRespawn:Dist(T.carPos()))
    T.log("KEYS down UP")  -- walk to the car (we face it)
    rs.walkFrom = api.getPosition()
  end
  if f > 60 and not rs.walked and (api.getPosition():Dist(T.carPos()) < 3.0 or f > 300) then  -- (cars are solid: from the nose the centre is ~2.75 m away)
    rs.walked = frame
    T.log("KEYS up UP")
    T.log("walked %.1f m; %.1f m from the car", api.getPosition():Dist(rs.walkFrom), api.getPosition():Dist(T.carPos()))
  end
  if rs.walked and frame == rs.walked + 30 then T.log("KEYS tap E") end
  if rs.walked and frame == rs.walked + 70 then
    T.log("RESULT got into own car: %s (on foot %s, car '%s')", tostring(not api.isOnFoot()), tostring(api.isOnFoot()),
          tostring(api.getCarName()))
    rs.driveFrom = T.carPos()
    T.log("KEYS down UP")
  end
  if rs.walked and frame == rs.walked + 190 then
    T.log("RESULT drove %.1f m after respawn", T.carPos():Dist(rs.driveFrom))
    T.log("SHOT driving")
  end
  if rs.walked and frame == rs.walked + 200 then T.log("KEYS release") end
  if rs.walked and frame == rs.walked + 260 then T.quit() end
end

scenarios.respawn_busted = {
  { at = 30, run = function(T) placeOnOpenRoad(T); stealAlwaysCounts(T); rs = { carBefore = Player.Car.CarDamage.Name } end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 110, run = function(T)
      T.log("on foot after E: %s", tostring(onfootApi().isOnFoot()))
      -- the nearest traffic car at least 10 m from our own parked car: next
      -- to it, enterCar took our own car instead (no theft, no wanted level)
      local own, here, t = T.carPos(), onfootApi().getPosition(), nil
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb ~= nil and amb.Instance.Flags ~= 0 then
          local p = amb:GetMatrix():GetRow(3)
          local d = p:Dist(here)
          if p:Dist(own) > 10 and (t == nil or d < t.dist) then t = { amb = amb, dist = d } end
        end
      end
      local m = t.amb:GetMatrix()
      onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      T.log("steal '%s': %s", tostring(t.amb.Instance:GetName()), tostring(onfootApi().enterCar()))
      rs.carBefore = Player.Car.CarDamage.Name
      wantedState(T, "after stealing")
      bustWatchStart(110)
    end },
  { from = 111, to = 4000, each = function(T, frame)
      bustWatch(T, frame)
      respawnTick(T, frame, "busted")
    end },
  -- (busted late, London ~58 s in: the run may reach the end mid-check)
  { at = 3999, run = function(T)
      if rs.downAt then T.log("respawn checks cut short by the end of the run (busted at frame %d)", rs.downAt)
      else T.log("RESULT FAIL never busted (wanted %d)", onfootApi().getWanted()) end
    end },
  { at = 4000, done = true },
}

local savedDamage
scenarios.respawn_wasted = {
  { at = 30, run = function(T) placeOnOpenRoad(T); rs = { carBefore = Player.Car.CarDamage.Name } end },
  { at = 60, run = function(T) T.log("KEYS tap E") end },
  { at = 100, run = function(T)
      T.log("on foot after E: %s", tostring(onfootApi().isOnFoot()))
      savedDamage = modCfg.hitDamagePerMps
      modCfg.hitDamagePerMps = 50  -- one hit is enough
      modCfg.trafficYields = false  -- traffic would stop for the ped (traffic_yield)
    end },
  { from = 101, to = 3000, each = function(T, frame)
      if not rs.downAt and (frame - 101) % 180 == 0 and onfootApi().isOnFoot() and not onfootApi().isDown() then
        local best
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb and amb.Speed > 6 and amb.Instance.Flags ~= 0 then
            local d = amb:GetMatrix():GetRow(3):Dist(onfootApi().getPosition())
            if not best or d < best.d then best = { amb = amb, d = d, i = i } end
          end
        end
        if best then
          local m = best.amb:GetMatrix()
          local back = m:GetRow(2)
          onfootApi().placePed(m:GetRow(3) - back * 10.0, math.atan(back.x, back.z))
          if onfootApi().getWanted() == 0 then onfootApi().raiseWanted("test crime") end
          T.log("in front of traffic #%d doing %.1f m/s (wanted %d)", best.i, best.amb.Speed, onfootApi().getWanted())
        end
      end
      if rs.downAt and modCfg.hitDamagePerMps ~= savedDamage then modCfg.hitDamagePerMps = savedDamage end
      respawnTick(T, frame, "wasted")
    end },
  { at = 2999, run = function(T) T.log("RESULT FAIL never wasted") end },
  { at = 3000, done = true },
}

-------------------------------------------------------------------------------
-- parked cars on hills
-------------------------------------------------------------------------------
-- The steepest straight road in the city (AI map lane segments, away from
-- junctions, slope below maxSlope): a kerb-side spot and the downhill
-- direction. { pos, fwd (downhill, flat), slope }.
local function findHill(T, maxSlope)
  local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
  local best
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      local lanes = n >= 2 and path:GetLaneCount(side) or 0
      if lanes > 0 then
        for s = 0, n - 2 do
          local a, b = path:GetLaneVertex(s, lanes - 1, side), path:GetLaneVertex(s + 1, lanes - 1, side)
          local len = flat(a, b)
          local mid = (a + b) * 0.5
          if len > 10 and flat(mid, path:GetCenterVertex(0)) > 25 and flat(mid, path:GetCenterVertex(n - 1)) > 25 then
            local slope = math.abs(b.y - a.y) / len
            if slope < maxSlope and (not best or slope > best.slope) then
              local hi, lo = a, b
              if a.y < b.y then hi, lo = b, a end
              local fwd = Vector3(lo.x - hi.x, 0, lo.z - hi.z) * (1 / len)
              -- towards the kerb when there's a sidewalk
              local pos, out = mid, nil
              if path:GetSidewalkCount(side) > 0 then
                local w = (path:GetSidewalkVertex(s, 0, side) + path:GetSidewalkVertex(s + 1, 0, side)) * 0.5
                pos = mid + (w - mid) * 0.5
                local d = flat(mid, w)
                if d > 0.1 then out = Vector3((mid.x - w.x) / d, 0, (mid.z - w.z) / d) end
              end
              -- out: from the kerb towards the middle of the road (camera side)
              out = out or Vector3(fwd.z, 0, -fwd.x)
              best = { pos = pos, fwd = fwd, out = out, slope = slope, path = i, seg = s, side = side }
            end
          end
        end
      end
    end
  end
  if best then
    T.log("hill: path %d seg %d side %d slope %.3f at %s, downhill %s", best.path, best.seg, best.side,
          best.slope, T.vecStr(best.pos), T.vecStr(best.fwd))
  end
  return best
end

-- Upright matrix at `pos` (ground from a ray + lift) facing `fwd`.
local function hillMatrix(pos, fwd, lift)
  local g = groundY(pos) or pos.y
  local back = fwd * -1.0
  local side = Vector3(back.z, 0, -back.x)  -- up x back
  return Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, pos.x, g + (lift or 0.6), pos.z)
end

local function stopCar(car)
  local ics = car:GetICS()
  ics.Velocity = Vector3(0, 0, 0)
  ics.AngVelocity = Vector3(0, 0, 0)
end

-- hill_probe: what holds a car still on a slope? Each method gets a fresh
-- start on the hill (placed, stopped), 1 s to settle, then 5 s measured.
-- Player-car methods first, then a Lua-built stand-in (like the mod's).
local hp = {}
local playerHold = {
  drv3      = { once = function(car) car:SetDrivable(false, 3) end },
  drv1      = { once = function(car) car:SetDrivable(false, 1) end },
  drv1_hb   = { once = function(car) car:SetDrivable(false, 1) end,
                each = function(car) car.CarSim.Handbrake = 1 end },
  drv3_hb   = { once = function(car) car:SetDrivable(false, 3) end,
                each = function(car) car.CarSim.Handbrake = 1 end },
  idle      = { once = function(car) car:SetDrivable(true, 3) end },
}
local standHold = {
  s_hb       = function(car) car.CarSim.Handbrake = 1 end,
  s_brake    = function(car) car.CarSim.Brake = 1 end,
  s_hb_brake = function(car) car.CarSim.Handbrake = 1; car.CarSim.Brake = 1 end,
  s_none     = function(car) end,
}
local function probeList()
  local to = os.getenv("MODTOWN_TEST_TO")
  local list = {}
  if to and to ~= "" then
    for name in to:gmatch("[^,]+") do list[#list + 1] = name end
  else
    list = { "drv3", "idle", "drv1", "drv1_hb", "drv3_hb", "s_none", "s_hb", "s_brake", "s_hb_brake" }
  end
  return list
end
local function simInputs(car)
  local s = car.CarSim
  return string.format("thr %.2f brake %.2f hb %.2f steer %.2f gear %s", s.Throttle, s.Brake, s.Handbrake,
                       s.Steering, tostring(s.Transmission.Gear))
end
local HP_SEG = 420  -- frames per method: 60 settle + 300 measured + spare
scenarios.hill_probe = {
  { at = 30, run = function(T)
      hp.hill = findHill(T, 0.35)
      hp.list = probeList()
      modCfg.trafficYields = false
      onfootApi().setCameraOverride(true)
    end },
  { from = 60, to = 60 + HP_SEG * 10, each = function(T, f)
      if not hp.hill then return end
      local k = math.floor((f - 60) / HP_SEG) + 1
      local name = hp.list[k]
      if not name then T.quit() return end
      local t = (f - 60) % HP_SEG
      -- "<method>[@<model>][+kick]": stand-in model, and a 3 m/s shove downhill
      -- once settled (a bump: does it stop again?)
      local base, model = name:match("^([%w_]+)@?([%w_]*)")
      local kick = name:find("+kick", 1, true) ~= nil
      if model == "" then model = tostring(Player.Car.CarDamage.Name) end
      local isStand = standHold[base] ~= nil
      local m = hillMatrix(hp.hill.pos, hp.hill.fwd)
      if t == 0 then
        if isStand then
          hp.stands = hp.stands or {}
          if hp.stand and hp.stands[model] ~= hp.stand then Level:MoveToRoom(hp.stand.Instance, 0) end
          if not hp.stands[model] then
            local car = vehCar()
            table.insert(keepAlive, car)
            car:Init(model, 0, 0, false, false)
            car.CarSim.ResetPosition = m:GetRow(3)
            car:Reset()
            hp.stands[model] = car
          end
          hp.stand = hp.stands[model]
          hp.stand:GetICS():SetMatrix(m)
          stopCar(hp.stand)
          hp.stand.CarSim.Brake, hp.stand.CarSim.Handbrake = 0, 0  -- no carry-over between methods
          Level:Reparent(hp.stand.Instance)
          -- the player car out of the way, 30 m downhill (it may roll on)
          local down = hp.hill.pos + hp.hill.fwd * 30
          Player.Car:SetDrivable(false, 3)
          Player.Car:GetICS():SetMatrix(hillMatrix(down, hp.hill.fwd))
          stopCar(Player.Car)
        else
          Player.Car:SetDrivable(true, 3)
          Player.Car:GetICS():SetMatrix(m)
          stopCar(Player.Car)
          if playerHold[base].once then playerHold[base].once(Player.Car) end
        end
        T.log("method %s: placed at %s", name, T.vecStr(m:GetRow(3)))
      end
      local car = isStand and hp.stand or Player.Car
      if isStand then
        standHold[base](car)
        PHYS:DeclareMover(car.Instance, 2, 0x1B)
      elseif playerHold[base].each then
        playerHold[base].each(car)
      end
      local p = car:GetICS():GetPosition()
      aimFreecam(p + hp.hill.out * 9 + Vector3(0, 4, 0), p + Vector3(0, 0.8, 0))
      if t == 60 then
        hp.start = p
        T.log("method %s: settled at %s (%.2f m from placed), %s", name, T.vecStr(p), p:Dist(m:GetRow(3)), simInputs(car))
        if kick then car:GetICS().Velocity = hp.hill.fwd * 3.0 end
      end
      if t > 60 and t <= 360 and (t - 60) % 60 == 0 then
        T.log("method %s: +%ds drift %.2f m vel %s %s", name, (t - 60) / 60, p:Dist(hp.start),
              T.vecStr(car:GetICS().Velocity), simInputs(car))
      end
      if t == 200 then T.log("SHOT hill_%s", name) end
      if t == 360 then
        T.log("RESULT hill_probe %s: drift %.2f m in 5 s (slope %.3f)", name, p:Dist(hp.start), hp.hill.slope)
      end
    end },
  { at = 60 + HP_SEG * 10 + 1, done = true },
}

-- parked_hill [to=off]: on the steepest road in the city, with real keys:
--  1. get out (E): the player car stays parked; drift over 10 s;
--  2. get back in (E) and drive off (UP);
--  3. back on the hill, get out, steal a traffic car (E): the old car is
--     left as a stand-in; its drift over 10 s;
--  4. drive the stolen car (UP) into the stand-in: it must still be pushed,
--     then come to rest again;
--  5. get out, walk up to the stand-in, get in (E), drive off (UP).
-- to=off turns the mod's parked-car hold off (control run).
local ph
local function phCam(T, p)
  aimFreecam(p + ph.hill.out * 10 + ph.hill.fwd * 3 + Vector3(0, 4, 0), p + Vector3(0, 0.8, 0))
end
local function phStand() local e = parkedList()[1]; return e and e.car end
local function phTrack(T, label, car, f0, f)
  -- per-second drift log while a parked car is measured
  local p = car:GetICS():GetPosition()
  local near = nearestTraffic(p) or 999
  if near < ph.nearest then ph.nearest = near end
  if (f - f0) % 60 == 0 then
    T.log("%s +%ds: drift %.2f m vel %s | %s | nearest traffic %.1f m", label, (f - f0) / 60, p:Dist(ph.p0),
          T.vecStr(car:GetICS().Velocity), simInputs(car), near)
  end
  phCam(T, p)
end
scenarios.parked_hill = {
  { at = 30, run = function(T)
      ph = { nearest = 999 }
      ph.hill = findHill(T, 0.35)
      if (os.getenv("MODTOWN_TEST_TO") or "") == "off" then modCfg.parkHold = false end
      T.log("parkHold %s", tostring(modCfg.parkHold))
      modCfg.trafficYields = false
      Player.Car:GetICS():SetMatrix(hillMatrix(ph.hill.pos, ph.hill.fwd))
      stopCar(Player.Car)
      ph.name = tostring(Player.Car.CarDamage.Name)
    end },
  { at = 90, run = function(T)
      T.carState("on the hill")
      ph.left = T.carPos()  -- where the car is left: drift counts from here
      T.log("KEYS tap E")
    end },
  -- 1. the player car, parked
  { at = 130, run = function(T)
      footState(T, "got out")
      onfootApi().setCameraOverride(true)
      ph.p0, ph.nearest = ph.left, 999
      T.log("SHOT hill_car_parked")
    end },
  { from = 131, to = 730, each = function(T, f)
      phTrack(T, "player car", Player.Car, 130, f)
      if f == 690 then T.log("SHOT hill_car_10s") end  -- (shots land up to 0.3 s late)
    end },
  { at = 730, run = function(T)
      T.log("RESULT parked_hill player car: drift %.2f m in 10 s after getting out (slope %.3f, nearest traffic %.1f m)",
            T.carPos():Dist(ph.p0), ph.hill.slope, ph.nearest)
      onfootApi().setCameraOverride(false)
    end },
  -- 2. back in, drive off
  { at = 745, run = function(T)
      T.log("before E: ped %s, %.2f m from the car centre", T.vecStr(onfootApi().getPosition()), onfootApi().getPosition():Dist(T.carPos()))
      T.log("KEYS tap E")
    end },
  -- what the game and the mod saw of that E
  { from = 745, to = 800, each = function(T, f)
      local s = onfootApi().inputStats()
      if f == 745 then ph.e = { key = 0, down = 0, presses0 = s.presses, maxDt = 0 } end
      local now = os.clock()
      if ph.e.last then ph.e.maxDt = math.max(ph.e.maxDt, now - ph.e.last) end
      ph.e.last = now
      if ioKeyboard.GetKey(DIK_E) then ph.e.key = ph.e.key + 1 end
      if ioKeyboard.GetKeyDown(DIK_E) then ph.e.down = ph.e.down + 1 end
      ph.e.presses = s.presses - ph.e.presses0
    end },
  { at = 800, run = function(T)
      T.log("E at the parked car: key held %d frames, GetKeyDown %d, mod counted %d press(es), max frame %.0f ms",
            ph.e.key, ph.e.down, ph.e.presses, ph.e.maxDt * 1000)
      T.log("RESULT parked_hill got back in: %s", tostring(not onfootApi().isOnFoot()))
      ph.d0 = T.carPos()
      T.log("KEYS down UP")
    end },
  { at = 860, run = function(T) T.log("SHOT hill_drive_off") end },
  { at = 890, run = function(T)
      T.log("RESULT parked_hill drove off %.1f m in 1.5 s (speed %.1f)", T.carPos():Dist(ph.d0), T.carSpeed())
      T.log("KEYS up UP"); T.log("KEYS down DOWN")
    end },
  { at = 950, run = function(T) T.log("KEYS release") end },
  -- 3. back on the hill (staged), out, steal a traffic car
  { at = 960, run = function(T)
      if onfootApi().isOnFoot() then T.log("still on foot: skip re-staging") return end
      Player.Car:GetICS():SetMatrix(hillMatrix(ph.hill.pos, ph.hill.fwd))
      stopCar(Player.Car)
      -- held until we get out: idle in the car (handbrake only) it can roll
      -- off this hill before the E lands (seen: 10.6 m/s, too fast to get out)
      Player.Car:SetDrivable(false, 3)
    end },
  -- E until we're out (it's refused while the car's Speed is over maxExitSpeed)
  { from = 961, to = 1065, each = function(T, f)
      if onfootApi().isOnFoot() then return end
      if f % 10 == 0 then
        T.log("staged: speed %.2f vel %s %s", T.carSpeed(), T.vecStr(Player.Car:GetICS().Velocity),
              simInputs(Player.Car))
      end
      if f >= 1020 and (f - 1020) % 30 == 0 then T.log("KEYS tap E") end
    end },
  { at = 1070, run = function(T)
      footState(T, "out again")
      local best
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        -- not one overlapping the parked car: the player car is rebuilt where
        -- the traffic car is, and would shove the stand-in aside (seen: 3.2 m)
        -- (within 120 m: the car left behind gets physics only within the mod's parkedSimRange)
        local dc = amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(T.carPos()) or 0
        if dc > 10 and dc < 120 then
          local p = amb:GetMatrix():GetRow(3)
          local d = p:Dist(onfootApi().getPosition())
          -- and one with no other traffic close by, which could take the E
          local other = math.huge
          for j = 0, AIMAP.NumAmbientVehicles - 1 do
            local o = AIMAP:Vehicle(j)
            if j ~= i and o ~= nil and o.Instance.Flags ~= 0 then other = math.min(other, o:GetMatrix():GetRow(3):Dist(p)) end
          end
          local alone = other >= 9
          if best == nil or (alone and not best.alone) or (alone == best.alone and d < best.d) then
            best = { amb = amb, d = d, alone = alone }
          end
        end
      end
      ph.taken = best and best.amb
      T.log("traffic car to steal: %s, %.1f m away", best and tostring(best.amb.Instance:GetName()) or "none", best and best.d or -1)
    end },
  -- (held still: only a stopped or slow car can be carjacked)
  { from = 1070, to = 1130, each = function(T)
      if ph.taken and not onfootApi().jackInProgress() then pcall(function() ph.taken:SetSpeedCap(0) end) end
      if ph.taken and onfootApi().isOnFoot() then
        local m = ph.taken:GetMatrix()
        onfootApi().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      end
    end },
  -- the stand-in is built at the player car's matrix: drift counts from here
  { at = 1075, run = function(T) ph.left = T.carPos(); T.log("KEYS tap E") end },
  { at = 1140, run = function(T)
      parkedState(T, "after stealing")
      local want = ph.taken and (tostring(ph.taken.Instance:GetName()):gsub("_[Bb][Oo][Dd][Yy]$", ""))
      if onfootApi().isOnFoot() or tostring(Player.Car.CarDamage.Name) ~= want then
        T.log("RESULT FAIL parked_hill: stealing got you '%s' (on foot %s), not the traffic car '%s'",
              tostring(Player.Car.CarDamage.Name), tostring(onfootApi().isOnFoot()), tostring(want))
      end
      local car = phStand()
      if not car then T.log("RESULT FAIL parked_hill: no stand-in left") return end
      ph.p0, ph.nearest = ph.left, 999
      local p = car:GetICS():GetPosition()
      T.log("stand-in %.2f m from where the car was left, about 1 s after", p:Dist(ph.p0))
      -- the stolen car 12 m downhill of the stand-in, facing up at it
      -- (held with its brakes until we drive it: an idle driven car, handbrake
      -- only, rolls away down a hill this steep: 141 m in 10 s for va_limo_f)
      Player.Car:GetICS():SetMatrix(hillMatrix(p + ph.hill.fwd * 12, ph.hill.fwd * -1))
      stopCar(Player.Car)
      Player.Car:SetDrivable(false, 3)
      T.log("SHOT hill_standin_parked")
    end },
  { from = 1141, to = 1740, each = function(T, f) local c = phStand(); if c then phTrack(T, "stand-in", c, 1140, f) end end },
  { at = 1740, run = function(T)
      local car = phStand()
      if not car then return end
      T.log("RESULT parked_hill stand-in: drift %.2f m in 11 s after it was left (slope %.3f, nearest traffic %.1f m)",
            car:GetICS():GetPosition():Dist(ph.p0), ph.hill.slope, ph.nearest)
      T.log("SHOT hill_standin_10s")
      ph.prePush = car:GetICS():GetPosition()
      T.log("stolen car %.1f m downhill of the stand-in, speed %.2f; KEYS down UP", T.carPos():Dist(ph.prePush),
            T.carSpeed())
      Player.Car:SetDrivable(true, 3)
      T.log("KEYS down UP")
    end },
  -- 4. drive into it (uphill)
  { from = 1741, to = 2240, each = function(T, f)
      local car = phStand()
      if not car then return end
      local p = car:GetICS():GetPosition()
      phCam(T, p)
      local moved = p:Dist(ph.prePush)
      ph.maxMoved = math.max(ph.maxMoved or 0, moved)
      if not ph.hit and (moved > 0.3 or f == 1920) then
        ph.hit, ph.hitSpeed = f, T.carSpeed()
        T.log("KEYS up UP"); T.log("KEYS down DOWN")
        T.log("stand-in moved %.2f m at +%.1f s, player speed %.1f", moved, (f - 1740) / 60, T.carSpeed())
        T.log("SHOT hill_push")
      end
      if ph.hit and f == ph.hit + 45 then
        T.log("KEYS release")
        Player.Car:SetDrivable(false, 3)  -- don't roll back down before we get out
      end
      if ph.hit and f == ph.hit + 90 then
        T.log("RESULT parked_hill push: stand-in moved %.2f m (max %.2f) when hit at %.1f", moved, ph.maxMoved,
              ph.hitSpeed or -1)
        ph.rest = p
      end
      if ph.hit and f == ph.hit + 270 then
        T.log("RESULT parked_hill after the push: stand-in drift %.2f m in the next 3 s", p:Dist(ph.rest))
      end
    end },
  -- 5. out, to the stand-in, in, drive off
  { at = 2250, run = function(T)
      Player.CamView:SetCam(Player.NearCam)
      T.log("stolen car speed %.2f before E", T.carSpeed())
      T.log("KEYS tap E")
    end },
  { at = 2300, run = function(T)
      footState(T, "out of the stolen car")
      ph.stolenName = tostring(Player.Car.CarDamage.Name)
    end },
  -- Stand next to the stand-in, on its kerb side and by its uphill (rear)
  -- half, away from the road and from the stolen car (which is against its
  -- front bumper), and tap E only once the stand-in is clearly the nearest
  -- car within reach: a traffic car passing within reach used to get the E
  -- instead (once a limo). The ped is re-placed every frame until the tap.
  -- to=wrong_car (broken on purpose): stand by the stolen car instead.
  { from = 2301, to = 2600, each = function(T, f)
      if ph.tapped or not onfootApi().isOnFoot() then return end
      local car = phStand()
      if not car then return end
      local m = car:GetICS():GetMatrix()
      local size = car.CarSim.Size
      local r0 = m:GetRow(0)
      local kerb = (r0.x * ph.hill.out.x + r0.z * ph.hill.out.z) > 0 and -1.0 or 1.0  -- out points to the road
      local spot = m:GetRow(3) + r0 * (kerb * (size.x / 2 + 0.9)) + m:GetRow(2) * (size.z / 4)
      if (os.getenv("MODTOWN_TEST_TO") or "") == "wrong_car" then
        local om = Player.Car.Instance:GetMatrix()
        spot = om:GetRow(3) + om:GetRow(0) * (Player.Car.CarSim.Size.x / 2 + 0.9)
      end
      onfootApi().placePed(spot)
      local pos = onfootApi().getPosition()
      local dStand = bodyDistance(pos, m, size.z / 2, size.z / 2, size.x / 2)
      local os_ = Player.Car.CarSim.Size
      local dOwn = bodyDistance(pos, Player.Car.Instance:GetMatrix(), os_.z / 2, os_.z / 2, os_.x / 2)
      local dTraffic = math.huge
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(pos) < 25 then
          dTraffic = math.min(dTraffic, bodyDistance(pos, amb:GetMatrix(), amb.FrontBumperDistance, amb.BackBumperDistance,
                                                     math.max(amb.LSideDistance, amb.RSideDistance)))
        end
      end
      -- traffic must stay out of reach for the ~0.3 s the tap takes to land:
      -- a margin of a few metres (a car at 15 m/s covers 4.5 m)
      local clear = dTraffic > modCfg.enterReach + 5 and dOwn > dStand + 0.5
      if f % 30 == 1 or clear then
        T.log("staging E at the stand-in: body %.2f m, stolen car %.2f m, nearest traffic %s%s", dStand, dOwn,
              dTraffic < 1e6 and string.format("%.2f m", dTraffic) or "none within 25 m", clear and " -> tap" or "")
      end
      if clear or f == 2600 then
        if not clear then T.log("traffic never cleared; tapping anyway") end
        ph.tapped, ph.standPos = f, m:GetRow(3)
        T.log("KEYS tap E")
      end
    end },
  { from = 2302, to = 2660, each = function(T, f)
      if not ph.tapped or f ~= ph.tapped + 50 then return end
      parkedState(T, "after E at the stand-in")
      local name = tostring(Player.Car.CarDamage.Name)
      local inOld = not onfootApi().isOnFoot() and name == ph.name and T.carPos():Dist(ph.standPos) < 3
      T.log("RESULT parked_hill back in the old car: %s (on foot %s, driving '%s' %.1f m from the stand-in, old car '%s', stolen '%s')",
            tostring(inOld), tostring(onfootApi().isOnFoot()), name, T.carPos():Dist(ph.standPos), ph.name,
            tostring(ph.stolenName))
      if not inOld then
        if onfootApi().isOnFoot() then
          T.log("RESULT FAIL parked_hill: E at the stand-in didn't get you in")
        else
          T.log("RESULT FAIL parked_hill: E at the stand-in put you in the wrong car ('%s', %.1f m from the stand-in)",
                name, T.carPos():Dist(ph.standPos))
        end
      end
      ph.d1 = T.carPos()
      -- reverse up the hill: the car we just left is usually right below,
      -- touching our front bumper (from the push), and holds against a push
      -- from a standing start
      T.log("KEYS down DOWN")
    end },
  { from = 2302, to = 2800, each = function(T, f)
      if not ph.tapped then return end
      if f == ph.tapped + 150 then T.log("SHOT hill_old_car_driving") end
      if f == ph.tapped + 170 then
        T.log("RESULT parked_hill drove the old car %.1f m in 2 s (reversing uphill)", T.carPos():Dist(ph.d1))
        T.log("KEYS release")
      end
    end },
  { at = 2830, done = true },
}

-- e_hammer [to=<taps>[_cam][_slow]]: tap the real E key many times (default
-- 30, 1.2 s apart) at the player's car, parked at the kerb out of traffic
-- (the ped is kept on its pavement side), which gets you out and back in:
-- every tap must toggle exactly once. Each frame it also reads the raw key
-- itself (ioKeyboard.GetKey / GetKeyDown), the frame time and how many E
-- presses the mod counted (api.inputStats), so a miss says whether the game
-- saw the key, whether the mod saw a press, and if so why it refused.
-- Then E is held for 2 s: exactly one toggle.
-- `_slow` makes every frame take 250 ms for 1.2 s from each tap request
-- (4 fps, or a long hitch), so the 80 ms tap often starts and ends between
-- two of the game's keyboard polls.
-- `_cam` does what parked_hill does before its E: a free camera for 0.6 s,
-- handed back to the mod 0.25 s before the tap (while on foot).
local eh
local function ehStats()
  local s = onfootApi().inputStats and onfootApi().inputStats()
  if not s then return 0, 0, "" end
  local parts = {}
  for why, n in pairs(s.ignored) do parts[#parts + 1] = string.format("%s x%d", why, n) end
  table.sort(parts)
  return s.presses, s.handled, table.concat(parts, ", ")
end
local function ehClose(T)
  local w = eh.w
  if not w then return end
  eh.w = nil
  local presses, handled, ignored = ehStats()
  w.modPresses, w.modHandled = presses - w.presses0, handled - w.handled0
  local missed = w.toggles ~= 1
  T.log("tap %d (%s): mod toggled %d | mod counted %d press(es), %d handled | game: key held %d frames, GetKeyDown %d, imgui pressed %d | %d frames, max frame %.0f ms%s",
        w.i, w.from, w.toggles, w.modPresses, w.modHandled, w.keyFrames, w.downs, w.imPresses, w.frames, w.maxDt * 1000,
        missed and "  <-- MISSED" or "")
  if w.keyFrames > 0 then eh.seen = eh.seen + 1 end
  if w.downs > 0 then eh.downSeen = eh.downSeen + 1 end
  if w.imPresses > 0 then eh.imSeen = eh.imSeen + 1 end
  if w.i <= 3 then
    local ok, fc = pcall(function() return imgui.GetFrameCount() end)
    T.log("  imgui frame count %s", tostring(ok and fc or fc))
  end
  if w.modPresses > 0 then eh.modSeen = eh.modSeen + 1 end
  if w.toggles >= 1 then eh.ok = eh.ok + 1 end
  if w.toggles > 1 then eh.extra = eh.extra + 1 end
  if missed then
    eh.missed[#eh.missed + 1] = w.i
    if w.keyFrames > 0 and w.modPresses == 0 then eh.silent[#eh.silent + 1] = w.i end
    -- the frames around the press: time since the tap, frame time, key state
    local parts = {}
    for _, s in ipairs(w.trace) do
      if s.key or s.im or s.dt > 0.05 or (s.t > 0.0 and s.t < 0.5) then
        parts[#parts + 1] = string.format("%.2f:%.0f%s%s%s", s.t, s.dt * 1000, s.key and "K" or "", s.down and "D" or "",
                                          s.im and "I" or "")
      end
    end
    T.log("  trace (s since tap: frame ms, K = E held, D = GetKeyDown, I = imgui.IsKeyPressed): %s", table.concat(parts, " "))
    T.log("  mod's E refusals so far: %s", ignored ~= "" and ignored or "none")
    if #eh.missed == 1 then T.log("SHOT e_hammer_missed") end
  end
end
local function ehSample(T, now, dt)
  local w = eh.w
  if not w then return end
  local key, down = ioKeyboard.GetKey(DIK_E), ioKeyboard.GetKeyDown(DIK_E)
  local imOk, im = pcall(function() return imgui.IsKeyPressed(ImGuiKey_E, false) end)
  if not imOk and not eh.imErr then eh.imErr = true; T.log("imgui.IsKeyPressed failed: %s", tostring(im)) end
  if not eh.imInfo then
    eh.imInfo = true
    local ok, io = pcall(function() return imgui.GetIO() end)
    T.log("imgui: %s, ImGuiKey_E %s, GetIO %s, WantCaptureKeyboard %s, frame %s", type(imgui), tostring(ImGuiKey_E), tostring(ok),
          ok and tostring(io.WantCaptureKeyboard) or "-", tostring(select(2, pcall(function() return imgui.GetFrameCount() end))))
  end
  im = imOk and im
  local foot = onfootApi().isOnFoot()
  w.frames = w.frames + 1
  if im then w.imPresses = w.imPresses + 1 end
  if key then w.keyFrames = w.keyFrames + 1 end
  if down then w.downs = w.downs + 1 end
  if foot ~= w.foot then w.toggles = w.toggles + 1; w.foot = foot end
  w.maxDt = math.max(w.maxDt, dt)
  if #w.trace < 400 then w.trace[#w.trace + 1] = { t = now - w.t0, dt = dt, key = key, down = down, im = im } end
end
local function ehOpen(now, label)
  local presses, handled = ehStats()
  eh.w = { i = eh.i, from = label, t0 = now, foot = onfootApi().isOnFoot(), toggles = 0, keyFrames = 0, downs = 0,
           frames = 0, maxDt = 0, trace = {}, presses0 = presses, handled0 = handled, imPresses = 0 }
end
-- on foot: stand beside the car's front door on the pavement side
local function ehPlacePed(T)
  local api = onfootApi()
  if not api.isOnFoot() or not eh.walk then return end
  -- not while a camera shot over getting in or out owns the ped (placing it drops the shot)
  if api.entryCam and api.entryCam().busy() then return end
  local m = Player.Car:GetICS():GetMatrix()
  local c, side = m:GetRow(3), m:GetRow(0)
  local half = Player.Car.CarSim.Size.x / 2 + 0.7
  local a, b = c + side * half, c - side * half
  local spot = (a:Dist(eh.walk) < b:Dist(eh.walk)) and a or b
  spot = spot - m:GetRow(2) * 0.6
  api.placePed(spot)
  if not eh.placedLogged then
    eh.placedLogged = true
    T.log("ped placed at %s (car %s, pavement point %s); ped now at %s", T.vecStr(spot), T.vecStr(c), T.vecStr(eh.walk),
          T.vecStr(api.getPosition()))
  end
end
scenarios.e_hammer = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      local to = os.getenv("MODTOWN_TEST_TO") or ""
      eh = { n = tonumber(to:match("^(%d+)")) or 30, cam = to:find("cam") ~= nil, i = 0, ok = 0, seen = 0,
             downSeen = 0, imSeen = 0, modSeen = 0, extra = 0, slow = to:find("slow") ~= nil, missed = {}, silent = {}, phase = "taps", gap = 1.2 }
      if eh.cam then eh.gap = 1.8 end
      if eh.slow then eh.gap = 1.8 end
      -- park at the kerb: out of the lanes, so traffic neither hits the car
      -- or the ped nor is the nearest car when E is pressed
      local kerb = kerbSpotNear(T.carPos(), 150)
      if kerb then
        local back = kerb.fwd * -1.0
        local ground = PHYS:Collide(kerb.pos + Vector3(0, 4, 0), kerb.pos - Vector3(0, 20, 0))
        local p = Vector3(kerb.pos.x, (ground and ground.Point.y or kerb.pos.y) + 0.6, kerb.pos.z)
        local side = Vector3(back.z, 0, -back.x)
        Player.Car:GetICS():SetMatrix(Matrix34(side.x, 0, side.z, 0, 1, 0, back.x, 0, back.z, p.x, p.y, p.z))
        Player.Car:GetICS().Velocity = Vector3(0, 0, 0)
        Player.Car:GetICS().AngVelocity = Vector3(0, 0, 0)
        -- the pavement side: a point beyond the car on the sidewalk side
        local lanePt = kerb.pos - kerb.toWalk * kerb.fromLane
        eh.walk = lanePt + kerb.toWalk * (kerb.gap + 3)
        T.log("car at the kerb %s (lane-sidewalk gap %.1f m)", T.vecStr(p), kerb.gap)
      else
        T.log("no kerb found: the car stays on the open road")
      end
      T.log("e_hammer: %d taps, %.1f s apart%s%s", eh.n, eh.gap, eh.cam and ", free camera before each tap on foot" or "",
            eh.slow and ", 4 fps for 1.2 s from each tap" or "")
    end },
  { at = 80, run = function(T) T.log("SHOT e_hammer_start") end },
  { from = 90, to = 100000, each = function(T, f)
      local now = os.clock()
      local dt = eh.last and (now - eh.last) or 0
      eh.last = now
      ehSample(T, now, dt)
      ehPlacePed(T)
      -- in the car between taps: brakes on (SetDrivable(false, 3), as the mod
      -- parks it), else it rolled or got shoved along at 4-8 m/s in London and
      -- E was refused as "too fast to get out"
      if not onfootApi().isOnFoot() then Player.Car:SetDrivable(false, 3) end
      -- _slow: a 4 fps patch from each tap request for 1.2 s, so a short press
      -- can start and end between two of the game's input polls
      if eh.slow and eh.w and eh.phase == "taps" and now - eh.w.t0 < 1.2 then
        local t = os.clock()
        while os.clock() - t < 0.25 do end
      end
      local api = onfootApi()
      if eh.phase == "taps" then
        if eh.next == nil then eh.next = now + 0.5 end
        -- _cam: free camera from 0.85 s before the tap until 0.25 s before
        if eh.cam and api.isOnFoot() and eh.i < eh.n then
          local lead = eh.next - now
          if lead <= 0.85 and lead > 0.25 then
            if not eh.camOn then eh.camOn = true; api.setCameraOverride(true) end
            -- from the road side, up and back (towards the buildings it
            -- once ended up inside a wall: crash in vglBegin)
            local p = api.getPosition()
            local away = eh.walk and (p - eh.walk) or Vector3(1, 0, 0)
            local l = math.max(0.01, math.sqrt(away.x * away.x + away.z * away.z))
            aimFreecam(p + Vector3(away.x / l * 7, 4, away.z / l * 7), p + Vector3(0, 0.8, 0))
          elseif lead <= 0.25 and eh.camOn then
            eh.camOn = false
            api.setCameraOverride(false)
          end
        end
        if now >= eh.next then
          ehClose(T)
          if eh.i == 1 then T.log("SHOT e_hammer_after_first") end
          if eh.i < eh.n then
            eh.i = eh.i + 1
            ehOpen(now, api.isOnFoot() and "on foot" or "in car")
            T.log("KEYS tap E")
            eh.next = now + eh.gap
          else
            -- hold E: one toggle, however long it is held
            eh.phase = "hold"
            eh.i = eh.i + 1
            ehOpen(now, (api.isOnFoot() and "on foot" or "in car") .. ", held 2 s")
            T.log("KEYS down E")
            eh.next = now + 2.0
          end
        end
      elseif eh.phase == "hold" then
        if now >= eh.next then
          T.log("KEYS up E")
          eh.phase = "after hold"
          eh.next = now + 1.2
        end
      elseif eh.phase == "after hold" and now >= eh.next then
        local w = eh.w
        eh.w = nil
        local presses = ehStats()
        T.log("held E: mod toggled %d, mod counted %d press(es), key held %d frames, GetKeyDown %d, %d frames",
              w.toggles, presses - w.presses0, w.keyFrames, w.downs, w.frames)
        T.log("SHOT e_hammer_end")
        local _, _, ignored = ehStats()
        T.log("RESULT e_hammer %d taps: toggled on %d (extra toggles %d); game saw the key (GetKey) on %d, GetKeyDown on %d, imgui.IsKeyPressed on %d; mod counted a press on %d; missed: %s (silent: %s); mod refusals: %s",
              eh.n, eh.ok, eh.extra, eh.seen, eh.downSeen, eh.imSeen, eh.modSeen,
              #eh.missed > 0 and table.concat(eh.missed, ",") or "none",
              #eh.silent > 0 and table.concat(eh.silent, ",") or "none", ignored ~= "" and ignored or "none")
        T.log("RESULT e_hammer held E 2 s: %d toggle(s)", w.toggles)
        if #eh.missed > 0 then
          T.log("RESULT FAIL e_hammer missed %d of %d taps (%d silently: key seen, no press counted)", #eh.missed, eh.n, #eh.silent)
        end
        if w.toggles ~= 1 then T.log("RESULT FAIL e_hammer holding E toggled %d times (want 1)", w.toggles) end
        eh.phase = "end"
        eh.next = now + 1.0
      elseif eh.phase == "end" and now >= eh.next then
        T.quit()
      end
    end },
  { at = 100001, done = true },
}

-------------------------------------------------------------------------------
-- carjack_light / carjack_cop / carjack_nocop / carjack_moving: taking a
-- traffic car on foot (the mod's "carjack", carjack.lua), real keys.
-------------------------------------------------------------------------------
local cj = nil
local function cjCity() return string.lower(tostring(MMSTATE.CityName)) end
local function cjSide()
  local s = modCfg.carjackDriverSide or {}
  return s[cjCity()] or s.default or -1
end
local function cjHalf(amb) return math.max(amb.LSideDistance, amb.RSideDistance) end
local function cjBody(p, amb)
  return bodyDistance(p, amb:GetMatrix(), amb.FrontBumperDistance, amb.BackBumperDistance, cjHalf(amb))
end
local function cjFlat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function cjNearestCop(p)
  local best, bi = math.huge, nil
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(p)
      if d < best then best, bi = d, i end
    end
  end
  return best, bi
end
local function cjTrafficNear(p, skip, r)
  local n = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if i ~= skip and amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(p) < r then n = n + 1 end
  end
  return n
end
local function cjGround(p)
  local g = PHYS:Collide(p + Vector3(0, 3, 0), p - Vector3(0, 6, 0))
  return g and g.Point.y
end
-- the driver's door of traffic car `amb` and a spot 3.5 m out from it to
-- walk in from, or nil if that way isn't clear (wall, step, other traffic)
local function cjApproach(amb, i)
  local m = amb:GetMatrix()
  local door, out = onfootApi().carjack.doorSpot(m, cjHalf(amb), cjSide())
  local start = door + out * 3.5
  if PHYS:Collide(start + Vector3(0, 1.0, 0), door + Vector3(0, 1.0, 0)) then return nil end
  local gs, gd = cjGround(start), cjGround(door)
  if not gs or not gd or math.abs(gs - gd) > 0.4 then return nil end
  if cjTrafficNear(door, i, 6) > 0 or cjTrafficNear(start, i, 5) > 0 then return nil end
  return { door = door, start = Vector3(start.x, gs, start.z), out = out }
end

-- carjack_light [to=fall|run|held|nodriver] (and _cop / _nocop, built on it):
-- get out (E), find a traffic car its own AI has stopped (lights, a jam) for
-- 1 s+ with a clear way to its driver's door (after 25 s, or with to=held:
-- hold a lone one with SetSpeedCap(0) from the test), stand 3.5 m out from
-- the door, walk to it (real UP), tap E. Verdicts: you end up driving THAT
-- car (where it stood); a driver ped appears within 1.5 m of the door
-- within 1 s of the carjack starting; it gets 5 m+ from the door within 8 s.
-- to=nodriver (carjackDriver off) is the control for the driver check: must
-- FAIL. Shots cj_before, cj_jack, cj_driver_out, cj_in_car, cj_after,
-- cj_after2, cj_drive.
local function cjLightScenario(kind)
  return {
    { at = 30, run = function(T)
        placeOnOpenRoad(T)
        local to = os.getenv("MODTOWN_TEST_TO") or ""
        cj = { kind = kind, to = to, phase = "exit", t = os.clock(), stopped = {}, tries = 0, taps = 0 }
        if to == "nodriver" then modCfg.carjackDriver = false end
        if to == "fall" then onfootApi().setJackFall(true) elseif to == "run" then onfootApi().setJackFall(false) end
        if kind == "flee" then
          -- several jacks in a row; the crime adds no heat (no busts in between)
          cj.reps = tonumber(to:match("(%d+)")) or 4
          cj.rep, cj.results = 1, {}
          if to:find("old") then modCfg.carjackFleeKerb = false end
          if to:find("nostartle") then modCfg.carjackStartle = false end
          -- cross: prefer the pavement across the road (to see it wait for traffic)
          if to:find("cross") then modCfg.carjackKerbCross = -50 end
          if to:find("fall") then onfootApi().setJackFall(true) elseif to:find("run") then onfootApi().setJackFall(false) end
          modCfg.streetLife = false  -- (a runaway rammed the car once: still rolling, so no E)
          modCfg.crimes.carjack = { heat = 0, witness = "cop", label = "Carjacking!" }
          require("scripts/ModtownAutotest/carjackflee").reset()
          -- each jack is watched 30 s (to=..short: 12 s, the old length)
          cj.watchEnd = to:find("short") and 12 or (to:find("long") and 75 or 30)
          T.log("carjack_flee: %d jacks, kerb flee %s, startle %s, driver stays %s, startled peds run %s, watched %d s",
                cj.reps, tostring(modCfg.carjackFleeKerb), tostring(modCfg.carjackStartle), tostring(modCfg.carjackDriverStay),
                tostring(modCfg.pedStartleRun), cj.watchEnd)
          -- which side traffic keeps to, over every traffic car on a two-way road
          local R = require("scripts/ModtownAutotest/carjackflee")
          local r, l = R.handedness()
          T.log("RESULT traffic keeps to the right %d, left %d (cars on two-way roads, %s)", r, l, tostring(MMSTATE.CityName))
        end
        -- the cop test parks a cop by the car; the others keep cops away from the old car
        T.log("carjack %s (to=%s): max speed %.1f m/s, pause %.1f s, driver %s, driver side %d, witness range %.0f m",
              kind, to, modCfg.carjackMaxSpeed, modCfg.carjackPause, tostring(modCfg.carjackDriver), cjSide(),
              modCfg.crimeWitnessRange)
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if not cj then return end
        local api, now = onfootApi(), os.clock()
        local dt = now - cj.t
        local function go(phase) cj.phase, cj.t = phase, now end
        local function shot(label) T.log("SHOT %s%s", label, cj.rep and ("_" .. cj.rep) or "") end
        -- the test's own holds: the car to jack (to=held or no stopped car
        -- found) until the carjack starts, the cop (carjack_cop) until the crime
        if cj.hold and not cj.jackAt then pcall(function() cj.hold.amb:SetSpeedCap(0) end) end
        if cj.copHold and not cj.inAt then pcall(function() cj.copHold:SetSpeedCap(0) end) end

        if cj.phase == "exit" then
          if api.isOnFoot() then T.log("got out (E)"); go("find")
          elseif T.carSpeed() < 1 and f >= (cj.nextTap or 60) then T.log("KEYS tap E"); cj.nextTap = f + 30
          elseif dt > 10 then T.log("RESULT FAIL never got out of your car (it does %.1f m/s)", T.carSpeed()); T.quit() end
        elseif cj.phase == "find" then
          -- every 0.25 s: who has its AI stopped, and for how long
          if not cj.scanAt or now - cj.scanAt >= 0.25 then
            local step = cj.scanAt and (now - cj.scanAt) or 0
            cj.scanAt = now
            local best
            for i = 0, AIMAP.NumAmbientVehicles - 1 do
              local amb = AIMAP:Vehicle(i)
              if amb and amb.Instance.Flags ~= 0 and not amb.InAccident and amb.Speed < 0.3
                 and not api.reactions.isHeld(i) then
                cj.stopped[i] = (cj.stopped[i] or 0) + step
              else
                cj.stopped[i] = nil
              end
              local s = cj.stopped[i]
              if s and s >= 1.0 and not (cj.bad and cj.bad[i]) and cj.to ~= "held" then
                local c = amb:GetMatrix():GetRow(3)
                local copD = cjNearestCop(c)
                local okCop = (kind ~= "cop" or copD < 50) and (kind ~= "nocop" or copD > 150)
                local ap = okCop and cjApproach(amb, i)
                if ap then
                  local d = c:Dist(api.getPosition())
                  if not best or d < best.d then best = { amb = amb, i = i, d = d, ap = ap, stoppedFor = s, copD = copD } end
                end
              end
            end
            local timeout = (kind == "light") and 25 or 6
            if best then
              cj.target = best
              T.log("target: traffic #%d '%s', stopped by its AI for %.1f s, %.0f m from the ped, nearest cop %.0f m",
                    best.i, tostring(best.amb.Instance:GetName()), best.stoppedFor, best.d, best.copD)
              go("place")
            elseif dt > timeout or cj.to == "held" then
              -- hold a lone car still from the test (a car "stopped at a light" on demand)
              local pick
              for i = 0, AIMAP.NumAmbientVehicles - 1 do
                local amb = AIMAP:Vehicle(i)
                if amb and amb.Instance.Flags ~= 0 and not amb.InAccident and not (cj.bad and cj.bad[i]) then
                  local c = amb:GetMatrix():GetRow(3)
                  local copD = cjNearestCop(c)
                  -- (carjack_cop after 20 s: any car; a cop is brought to it, see "place")
                  local okCop = (kind ~= "cop" or copD < 50 or dt > 20) and (kind ~= "nocop" or copD > 150)
                  if okCop and cjTrafficNear(c, i, 12) == 0 and cjApproach(amb, i) then
                    local d = c:Dist(api.getPosition())
                    if not pick or d < pick.d then pick = { amb = amb, i = i, d = d, copD = copD } end
                  end
                end
              end
              if pick then
                cj.hold = pick
                T.log("no AI-stopped car found (%.0f s): holding traffic #%d '%s' (%.1f m/s, nearest cop %.0f m) with SetSpeedCap(0)",
                      dt, pick.i, tostring(pick.amb.Instance:GetName()), pick.amb.Speed, pick.copD)
                go("hold_wait")
              elseif dt > 40 then
                local closest = math.huge
                for i = 0, AIMAP.NumAmbientVehicles - 1 do
                  local amb = AIMAP:Vehicle(i)
                  if amb and amb.Instance.Flags ~= 0 then closest = math.min(closest, (cjNearestCop(amb:GetMatrix():GetRow(3)))) end
                end
                T.log("RESULT FAIL no traffic car found for '%s' (closest traffic car to a cop: %.0f m, %d cops)", kind, closest,
                      AIMAP.NumPolice); T.quit()
              end
            end
          end
        elseif cj.phase == "hold_wait" then
          local amb = cj.hold.amb
          if amb.Speed < 0.1 and dt > 0.5 then
            local ap = cjApproach(amb, cj.hold.i)
            if ap then
              cj.target = { amb = amb, i = cj.hold.i, ap = ap, held = true, copD = cjNearestCop(amb:GetMatrix():GetRow(3)) }
              T.log("held traffic #%d stopped after %.1f s", cj.hold.i, dt)
              go("place")
            else
              T.log("held traffic #%d stopped where its door can't be reached; another", cj.hold.i)
              cj.bad = cj.bad or {}; cj.bad[cj.hold.i] = true; cj.hold = nil; go("find")
            end
          elseif dt > 6 then
            T.log("held traffic #%d never stopped (%.1f m/s, AI state %s); another", cj.hold.i, amb.Speed, tostring(amb.State))
            cj.bad = cj.bad or {}; cj.bad[cj.hold.i] = true; cj.hold = nil; go("find")
          end
        elseif cj.phase == "place" then
          local t = cj.target
          -- recompute (the car may have crept)
          t.ap = cjApproach(t.amb, t.i) or t.ap
          local h = math.atan(t.ap.door.x - t.ap.start.x, t.ap.door.z - t.ap.start.z)
          api.placePed(t.ap.start, h)
          if kind == "cop" then
            local m = t.amb:GetMatrix()
            local d, ci = cjNearestCop(m:GetRow(3))
            if ci and d >= 50 then
              -- no cop near any traffic (London): move the nearest one 15 m
              -- behind the car, in its lane, facing the same way
              local cop = AIMAP:Police(ci)
              local p = m:GetRow(3) + m:GetRow(2) * 15.0  -- (row 2 points backwards)
              local g = cjGround(p) or p.y
              local ics = cop.Car:GetICS()
              ics:SetMatrix(Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x, g + 0.6, p.z))
              ics.Velocity = Vector3(0, 0, 0)
              ics.AngVelocity = Vector3(0, 0, 0)
              T.log("cop #%d moved by the test from %.0f m to 15 m behind the car", ci, d)
              d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(m:GetRow(3))
            end
            if ci then cj.copHold, cj.copIndex = AIMAP:Police(ci), ci end
            T.log("cop #%s %.0f m from the car (held there by the test)", tostring(ci), d)
          end
          T.log("ped placed 3.5 m out from the driver's door of #%d, %.2f m from its body", t.i, cjBody(api.getPosition(), t.amb))
          go("walk_wait")
        elseif cj.phase == "walk_wait" and dt > 0.6 then
          T.log("KEYS down UP")
          go("walk")
        elseif cj.phase == "walk" then
          local t = cj.target
          local d = cjBody(api.getPosition(), t.amb)
          if d < 0.75 or dt > 3.5 then
            T.log("KEYS release")
            T.log("walked to the car: %.2f m from its body after %.1f s", d, dt)
            go("tap_wait")
          end
        elseif cj.phase == "tap_wait" and dt > 0.35 then
          local t = cj.target
          local d = cjBody(api.getPosition(), t.amb)
          local speed = api.reactions.speedOf(t.i, t.amb)
          if d > modCfg.enterReach or speed > 0.5 or t.amb.Instance.Flags == 0 then
            cj.tries = cj.tries + 1
            T.log("target #%d moved off before the E (%.2f m from its body, %.1f m/s); try %d", t.i, d, speed, cj.tries)
            cj.bad = cj.bad or {}; cj.bad[t.i] = true
            if cj.tries >= 4 then T.log("RESULT FAIL every target drove off before the E"); T.quit(); return end
            cj.target, cj.hold = nil, nil
            go("find")
            return
          end
          cj.want = tostring(t.amb.Instance:GetName()):gsub("_[Bb][Oo][Dd][Yy]$", ""):lower():gsub("^(vp.-)_amb$", "%1")
          cj.carAtTap = t.amb:GetMatrix():GetRow(3)
          cj.door = t.ap.door
          cj.speedAtTap = speed
          cj.started0 = api.jackStats().started
          shot("cj_before")
          if kind == "flee" then
            local R = require("scripts/ModtownAutotest/carjackflee")
            local towards, lc, ld, pi, twoWay = R.doorTowardsCentre(cj.carAtTap, t.ap.door)
            cj.doorSide = { towards = towards, keeps = R.keepsTo(t.amb), twoWay = twoWay }
            T.log("DOOR side %d: door %s the road's centre line (car %.1f m from it, door %.1f, path %s, %s); this car keeps to the %s",
                  cjSide(), towards and "towards" or "away from", lc or -1, ld or -1, tostring(pi), twoWay and "two-way" or "one-way",
                  cj.doorSide.keeps > 0 and "right" or (cj.doorSide.keeps < 0 and "left" or "?"))
            local ds = api.peddodge.stats()
            cj.startle0 = { startled = ds.startled or 0, dives = ds.startleDives or 0, braces = ds.startleBraces or 0,
                            runs = ds.startleRuns or 0, turns = ds.startleTurns or 0 }
          end
          T.log("tap E at '%s' (#%d, %.2f m/s, %s), ped %.2f m from its body", cj.want, t.i, speed,
                t.held and "held by the test" or "stopped by its AI", d)
          T.log("KEYS tap E")
          go("watch")
          cj.tapAt = now
        elseif cj.phase == "watch" then
          local js = api.jackStats()
          if not cj.jackAt and js.started > cj.started0 then
            cj.jackAt = now
            local list = api.carjack.drivers()
            cj.driver = list[#list]
            shot("cj_jack")
            T.log("carjack started %.2f s after the tap; driver %s", now - cj.tapAt,
                  cj.driver and string.format("'%s' %.2f m from the door (%s)", tostring(cj.driver.model),
                  cjFlat(cj.driver.pos, cj.door), cj.driver.fall and "falls" or "runs") or "none")
            if cj.driver then cj.firstDoor = cjFlat(cj.driver.pos, cj.door) end
          end
          if not cj.jackAt and now - cj.tapAt > 2.0 then
            local s = api.inputStats()
            local parts = {}
            for why, n in pairs(s.ignored) do parts[#parts + 1] = string.format("%s x%d", why, n) end
            T.log("RESULT FAIL carjack: E at the stopped car didn't start a carjack (on foot %s, presses %d, handled %d, ignored: %s; refused as too fast %d)",
                  tostring(api.isOnFoot()), s.presses, s.handled, table.concat(parts, ", "), js.refusedFast)
            T.quit()
            return
          end
          if not cj.jackAt then return end
          local since = now - cj.jackAt
          -- the driver, every frame
          if cj.driver then
            local dd = cjFlat(cj.driver.pos, cj.door)
            cj.maxAway = math.max(cj.maxAway or 0, dd)
            if dd > 5 and not cj.awayAt then
              cj.awayAt = since
              T.log("driver 5 m from the door %.1f s after the carjack (phase %s)", since, tostring(cj.driver.phase))
            end
            if since <= 1.0 then cj.minDoor1 = math.min(cj.minDoor1 or 1e9, dd) end
          end
          if not cj.driverShot and since > 0.4 then cj.driverShot = true; shot("cj_driver_out") end
          if not api.isOnFoot() and not cj.inAt then
            cj.inAt = now
            T.log("in the car %.2f s after the carjack started", since)
          end
          -- which car, just after (a cop near you busts you 2 s later: carjack_cop)
          if cj.inAt and not cj.inCheck and now - cj.inAt > 0.2 then
            local name = tostring(Player.Car.CarDamage.Name):lower()
            local moved = T.carPos():Dist(cj.carAtTap)
            cj.inCheck = { ok = not api.isOnFoot() and name == cj.want and moved < 3, name = name, moved = moved,
                           onFoot = api.isOnFoot() }
            local js = api.jackStats()
            T.log("in-car check: car at %s, %.1f m/s; it stood at %s at the tap, at %s when the carjack started",
                  T.vecStr(T.carPos()), T.carSpeed(), T.vecStr(cj.carAtTap), T.vecStr(js.last and js.last.carPos))
          end
          cj.maxWanted = math.max(cj.maxWanted or 0, api.getWanted())
          if api.respawnPending() and not cj.respawn then
            cj.respawn = api.respawnPending()
            T.log("%s %.1f s after the carjack", cj.respawn, since)
          end
          if cj.inAt and not cj.inShot and now - cj.inAt > 0.4 then cj.inShot = true; shot("cj_in_car") end
          if kind == "flee" then
            -- carjack_flee: where the driver runs, against the AI map's roads
            local R = require("scripts/ModtownAutotest/carjackflee")
            local PL = require("scripts/ModtownAutotest/pedlife")
            local d = cj.driver
            local fl = cj.fl
            if not fl then
              fl = { road = 0, watched = 0, lastOn = nil, maxFromCar = 0, minCar = 99, lastT = since, lineIn = 0, near = 0,
                     late = {}, peds = PL.pedsNear(cj.carAtTap, modCfg.carjackStartleRadius) }
              cj.fl = fl
              for i = 0, AIMAP.NumPedestrians - 1 do
                local pd = AIMAP:Pedestrian(i)
                if pd and cjFlat(pd.Position, cj.carAtTap) < modCfg.carjackStartleRadius
                   and math.abs(pd.Position.y - cj.carAtTap.y) < 3 then fl.near = fl.near + 1 end
              end
              local r = d and d.route
              T.log("FLEE %d: driver %s; route %s; %d peds within %.0f m of the car", cj.rep, d and (d.fall and "falls" or "runs") or "none",
                    r and string.format("%.1f m to the pavement%s%s (%s)", r.len, r.around and ", round the car" or "",
                    r.cross and ", across the centre line" or "", T.vecStr(r.at)) or "none (straight run)",
                    fl.near, modCfg.carjackStartleRadius)
            end
            local alive = false
            if d then for _, x in ipairs(api.carjack.drivers()) do if x == d then alive = true end end end
            -- (handed to the city's ped AI: followed by carjack.lua until the game recycles that ped)
            if d and not alive and d.ambient and not d.ambient.gone and api.carjack.handed then
              for _, x in ipairs(api.carjack.handed()) do if x == d then alive = true end end
            end
            -- the hand-off: a shot just before it (held back 0.5 s by the gate) and 0.6 s after, close up
            if api.carjack.handoffGate == nil or cj.hoGateFor ~= cj.rep then
              cj.hoGateFor = cj.rep
              api.carjack.handoffGate = function(dd)
                if dd ~= cj.driver then return true end
                if not cj.hoGateAt then
                  cj.hoGateAt = os.clock()
                  cj.hoCam = true
                  return false
                end
                if not cj.hoBefore then
                  if os.clock() - cj.hoGateAt > 0.25 then cj.hoBefore = true; shot("cjf_ho_before") end
                  return false
                end
                return os.clock() - cj.hoGateAt > 0.6
              end
            end
            if d and d.ambient and not cj.hoAt then
              cj.hoAt = now
              local a = d.ambient
              T.log("HANDOFF %d at %.1f s: city ped #%d (%s, was %.0f m from you), %.2f m from the driver, heading . its way %.2f",
                    cj.rep, since, a.i, a.free and "free" or "off another path", a.fromYou or -1, a.err, a.dot or 0)
            end
            if cj.hoAt and not cj.hoAfter and now - cj.hoAt > 0.6 then cj.hoAfter = true; shot("cjf_ho_after") end
            if cj.hoAt and cj.hoAfter and now - cj.hoAt > 1.2 then cj.hoCam = false end
            if d and d.ambient and alive then
              local ped = AIMAP:Pedestrian(d.ambient.i)
              if ped then
                fl.subs = fl.subs or {}
                fl.subs[ped.SubState] = (fl.subs[ped.SubState] or 0) + 1
              end
            end
            -- the peds near the car, for 8 s; the driver, at 5, 10, .. 30 s
            if since <= 8.5 then PL.trackPeds(fl.peds, since, cj.carAtTap) end
            for _, mark in ipairs({ 5, 10, 15, 20, 25, 30 }) do
              if since >= mark and mark <= cj.watchEnd and not fl.late[mark] then
                local L = { present = d ~= nil and alive }
                if L.present then
                  L.dist, L.door, L.phase = cjFlat(d.pos, cj.carAtTap), cjFlat(d.pos, cj.door), tostring(d.phase)
                  L.road = R.roadInfo(d.pos).onRoad
                  L.ambient = d.phase == "ambient"
                  if L.ambient then L.phase = string.format("ambient (city ped #%d, walk state %d)", d.ambient.i,
                                                            AIMAP:Pedestrian(d.ambient.i).SubState) end
                end
                fl.late[mark] = L
                T.log("LATER %d t=%d: driver %s", cj.rep, mark, L.present and string.format("there, %s, phase %s, %.1f m from the car (%.1f from the door), %s",
                      T.vecStr(d.pos), L.phase, L.dist, L.door, L.road and "ON the road" or "off the road")
                      or string.format("gone (put away at %s, %s)", fl.goneAt and string.format("%.1f s", fl.goneAt) or "?",
                      tostring(d and d.hiddenWhy)))
              end
            end
            local step = since - fl.lastT
            fl.lastT = since
            -- (from when you let go of him, jackanim.lua, until the hand-off: from then on the game walks it, crossings included)
            if d and alive and since >= modCfg.carjackDriverShock and since <= 12 and d.phase ~= "ambient" and d.phase ~= "pulled" then
              local info = R.roadInfo(d.pos)
              fl.watched = fl.watched + step
              if info.onRoad then
                fl.road = fl.road + step; fl.lastOn = since; fl.offFrom = nil
              else
                -- on the pavement (off the road for 1 s on end): reached it
                fl.offFrom = fl.offFrom or since
                if not fl.reachedAt and since - fl.offFrom >= 1.0 then fl.reachedAt = fl.offFrom end
              end
              fl.info = info
              fl.maxFromCar = math.max(fl.maxFromCar, cjFlat(d.pos, cj.carAtTap))
              for i = 0, AIMAP.NumAmbientVehicles - 1 do
                local amb = AIMAP:Vehicle(i)
                if amb and amb.Instance.Flags ~= 0 and amb.Speed > 2 then
                  -- to its body: its centre line +-2.3 m along its heading
                  local m = amb:GetMatrix()
                  local c, fr = m:GetRow(3), m:GetRow(2)
                  local fl2 = math.sqrt(fr.x * fr.x + fr.z * fr.z)
                  local hx, hz = fr.x / fl2 * 2.3, fr.z / fl2 * 2.3
                  local u = math.max(-1, math.min(1, ((d.pos.x - c.x) * hx + (d.pos.z - c.z) * hz) / (2.3 * 2.3)))
                  local g = math.sqrt((d.pos.x - c.x - hx * u) ^ 2 + (d.pos.z - c.z - hz * u) ^ 2)
                  if g < fl.minCar then
                    fl.minCar = g
                    fl.minCarAt = string.format("%.1f s, %s, %.1f m/s", since, tostring(d.phase), amb.Speed)
                  end
                end
              end
              fl.lineIn = fl.lineIn - step
              if fl.lineIn <= 0 then
                fl.lineIn = 1.0
                T.log("FLEE %d t=%.1f phase %s pos %s: %s, %.1f m from the centre line (kerb at %.1f), game %s, %.1f m from the car",
                      cj.rep, since, tostring(d.phase), T.vecStr(d.pos), info.onRoad and "ROAD" or "off road", math.abs(info.lat),
                      info.kerb, info.game, cjFlat(d.pos, cj.carAtTap))
              end
            elseif d and not alive and not fl.goneAt then
              fl.goneAt = since
              T.log("FLEE %d: driver put away at %.1f s (%s)", cj.rep, since, tostring(d.hiddenWhy or "far / old"))
            end
            if since > 1.6 and since < 12 and not api.isOnFoot() then
              local c = T.carPos()
              local dp = (d and alive) and d.pos or c
              local mid = Vector3((c.x + dp.x) / 2, math.max(c.y, dp.y), (c.z + dp.z) / 2)
              local spread = cjFlat(c, dp)
              local out = cj.target.ap.out
              aimFreecam(mid - out * (3 + spread * 0.15) + Vector3(0, 18 + spread * 0.7, 0), mid)
            end
            if since >= 12 and since < cj.watchEnd and not api.isOnFoot() then
              -- later: from above and behind the driver (the car side), else the car
              local c = T.carPos()
              if d and alive then
                local back = d.pos - c
                local bl = math.max(0.1, math.sqrt(back.x * back.x + back.z * back.z))
                aimFreecam(d.pos - Vector3(back.x / bl * 9, -13, back.z / bl * 9), d.pos)
              else
                aimFreecam(c + Vector3(4, 25, 4), c)
              end
            end
            if cj.hoCam and d and not api.isOnFoot() then
              -- close up on the driver for the hand-off shots: behind and above it, looking along its way
              local w = (d.line and d.idx and d.line.pts[d.idx] or d.pos) - d.pos
              local wl = math.sqrt(w.x * w.x + w.z * w.z)
              if wl < 0.1 then w, wl = Vector3(0, 0, 1), 1 end
              cj.hoDir = cj.hoDir or Vector3(w.x / wl, 0, w.z / wl)
              aimFreecam(d.pos - cj.hoDir * 6 + Vector3(0, 4, 0) + Vector3(-cj.hoDir.z, 0, cj.hoDir.x) * 2, d.pos + Vector3(0, 0.9, 0))
              if not cj.hoCamLogged then
                cj.hoCamLogged = true
                T.log("hand-off camera on the driver at %s (phase %s)", T.vecStr(d.pos), tostring(d.phase))
              end
            end
            -- to=..dodge: at 15 s get out (E) and sprint (UP + SPACE) at the
            -- walking driver from 10 m ahead of it on its pavement
            if cj.to:find("dodge") and d and cj.watchEnd >= 22 then
              if since > 15 and not cj.dgOut and alive then cj.dgOut = true; T.log("KEYS tap E") end
              if since > 17 and not cj.dgRun and alive and api.isOnFoot() and d.phase == "along" and d.line then
                cj.dgRun = now
                local tgt = d.line.pts[d.idx]
                local w = tgt - d.pos
                local wl = math.max(0.1, math.sqrt(w.x * w.x + w.z * w.z))
                local spot = d.pos + Vector3(w.x / wl * 10, 0, w.z / wl * 10)
                api.placePed(spot, math.atan(-w.x / wl, -w.z / wl))
                cj.dg0 = api.carjack.stats().dodges or 0
                -- (the side with no wall: the road's)
                cj.dgSide = Vector3(-w.z / wl, 0, w.x / wl)
                local eye = d.pos + Vector3(0, 1.5, 0)
                if PHYS:Collide(eye, eye + cj.dgSide * 9) then cj.dgSide = cj.dgSide * -1.0 end
                api.setCameraOverride(true)
                T.log("dodge test: you 10 m ahead of the driver on its pavement at %s, sprinting at it", T.vecStr(spot))
                T.log("KEYS down UP"); T.log("KEYS down SPACE")
              end
              if cj.dgRun and not cj.dgDone then
                local pp = api.getPosition()
                -- from the side, 9 m off the pavement's line, looking at the two
                local mid = Vector3((pp.x + d.pos.x) / 2, d.pos.y + 0.8, (pp.z + d.pos.z) / 2)
                aimFreecam(mid + cj.dgSide * 9 + Vector3(0, 4, 0), mid)
                if d.phase == "fall" and not cj.dgFall then cj.dgFall = now end
                if not cj.dgShot and ((cj.dgFall and now - cj.dgFall > 0.6) or now - cj.dgRun > 2.2) then cj.dgShot = true; shot("cjf_dodge") end
                if now - cj.dgRun > 2.5 then
                  cj.dgDone = true
                  api.setCameraOverride(false)
                  T.log("KEYS release")
                  T.log("RESULT dodge %d: the driver dived %d time(s) as you sprinted at it (phase now %s, %.1f m from you)", cj.rep,
                        (api.carjack.stats().dodges or 0) - cj.dg0, tostring(d.phase), cjFlat(d.pos, pp))
                end
              end
            end
            if not cj.fd and since > 20.0 and cj.watchEnd >= 20 then cj.fd = true; shot("cjf_d") end
            if not cj.fe and since > 29.0 and cj.watchEnd >= 29 then cj.fe = true; shot("cjf_e") end
            if not cj.fa and since > 2.0 then cj.fa = true; shot("cjf_a") end
            if not cj.fb and since > 5.0 then cj.fb = true; shot("cjf_b") end
            if not cj.fc and since > 9.0 then cj.fc = true; shot("cjf_c") end
            if since > 12 and not cj.judged then
              cj.judged = true
              if not api.isOnFoot() and cj.watchEnd <= 12 then Player.CamView:SetCam(Player.NearCam) end
              local c = cj.inCheck or { ok = false, name = "?", moved = -1, onFoot = api.isOnFoot() }
              if not c.ok then T.log("RESULT FAIL carjack %d: on foot %s, driving '%s' (want '%s')", cj.rep, tostring(c.onFoot), c.name, cj.want) end
              local ds = api.peddodge.stats()
              local s0 = cj.startle0 or { startled = 0, dives = 0, braces = 0 }
              local res = { road = fl.road, watched = fl.watched, lastOn = fl.lastOn or modCfg.carjackDriverShock,
                            info = fl.info, kerb = d and d.route ~= nil, startled = (ds.startled or 0) - s0.startled,
                            dives = (ds.startleDives or 0) - s0.dives, braces = (ds.startleBraces or 0) - s0.braces,
                            near = fl.near, minCar = fl.minCar, door = cj.doorSide,
                            waits = d and d.crossWaits or 0, waited = d and d.crossWait or 0 }
              res.hopsAcross = 0
              res.reachedAt = fl.reachedAt
              res.ok = d ~= nil and fl.reachedAt ~= nil and fl.reachedAt <= 5.0 and fl.road <= 3.5
                       and not (fl.info and fl.info.onRoad)
              cj.results[#cj.results + 1] = res
              T.log("RESULT flee %d: on the road %.1f s of %.1f s watched, off it from %s, last on it at %.1f s (junctions), at the end %s %.1f m from the centre line (kerb %.1f), furthest %.1f m from the car, route %s, waited for traffic %.1f s (%d), hops %d, %s; closest moving car body %.1f m (%s); %s",
                    cj.rep, fl.road, fl.watched, fl.reachedAt and string.format("%.1f s", fl.reachedAt) or "never", res.lastOn, fl.info and (fl.info.onRoad and "ON the road" or "off the road") or "?",
                    fl.info and math.abs(fl.info.lat) or -1, fl.info and fl.info.kerb or -1, fl.maxFromCar,
                    d and d.firstRoute and string.format("%.1f m%s%s", d.firstRoute.len, d.firstRoute.around and " round the car" or "",
                    d.firstRoute.cross and " across" or "") or "straight", d and d.crossWait or 0, d and d.crossWaits or 0,
                    d and d.hops or 0, fl.goneAt and string.format("put away at %.1f s (%s)", fl.goneAt, tostring(d and d.hiddenWhy or "far"))
                    or ("still there, phase " .. tostring(d and d.phase)), fl.minCar, fl.minCarAt or "-", res.ok and "ok: pavement by 5 s, under 3.5 s on the road" or "NOT ok (want: pavement by 5 s, under 3.5 s on the road, off it at the end)")
              T.log("RESULT startle %d: %d peds within %.0f m, %d reacted (%d dive, %d brace only, %d ran off, %d of them turned round first)", cj.rep, fl.near,
                    modCfg.carjackStartleRadius, res.startled, res.dives, res.braces,
                    (ds.startleRuns or 0) - (s0.runs or 0), (ds.startleTurns or 0) - (s0.turns or 0))
              res.runs = (ds.startleRuns or 0) - (s0.runs or 0)
              res.turns = (ds.startleTurns or 0) - (s0.turns or 0)
            end
            if cj.judged and since > cj.watchEnd and not cj.lateDone then
              cj.lateDone = true
              if not api.isOnFoot() then Player.CamView:SetCam(Player.NearCam) end
              local res = cj.results[#cj.results]
              local ps = PL.pedSummary(fl.peds)
              res.peds = ps
              T.log("RESULT peds %d: %s", cj.rep, ps.text)
              local parts = {}
              for _, mark in ipairs({ 5, 10, 15, 20, 25, 30 }) do
                local L = fl.late[mark]
                if L then
                  parts[#parts + 1] = string.format("%d s %s", mark, L.present and string.format("%.0f m%s", L.dist, L.road and " ROAD" or "") or "gone")
                end
              end
              T.log("RESULT later %d: driver %s; %s", cj.rep, fl.goneAt and string.format("put away at %.1f s (%s)", fl.goneAt,
                    tostring(d and d.hiddenWhy)) or string.format("still there at %d s (phase %s, dodges %d)", cj.watchEnd,
                    tostring(d and d.phase), d and d.dodges or 0), table.concat(parts, ", "))
              res.late, res.goneAt = fl.late, fl.goneAt
              local subs = {}
              for k, n in pairs(fl.subs or {}) do subs[#subs + 1] = string.format("%d: %d", k, n) end
              table.sort(subs)
              res.ho = d and d.ambient and { at = d.ambient.at, err = d.ambient.err, free = d.ambient.free, gone = d.ambient.gone,
                                             crossed = fl.subs and ((fl.subs[1] or 0) + (fl.subs[2] or 0) + (fl.subs[3] or 0)) or 0 }
              T.log("RESULT handoff %d: %s", cj.rep, res.ho and string.format("city ped #%d from %.1f s (%s), %.2f m from the driver; walk states seen (frames) %s%s",
                    d.ambient.i, d.ambient.at, d.ambient.free and "free" or "off another path", d.ambient.err, table.concat(subs, ", "),
                    d.ambient.gone and string.format("; recycled by the game at %.1f s", d.ambient.gone) or "")
                    or string.format("none (%s; tries %d)", tostring(d and d.handoffWhy or "-"), d and d.hoTries or 0))
              if cj.rep < cj.reps then
                cj = { kind = cj.kind, to = cj.to, reps = cj.reps, rep = cj.rep + 1, results = cj.results, bad = cj.bad,
                       stopped = {}, tries = 0, taps = 0, phase = "exit", t = now, nextTap = f + 60, watchEnd = cj.watchEnd }
                T.log("next carjack (%d of %d)", cj.rep, cj.reps)
              else
                local n, okN, road, watched, st, near, towards = #cj.results, 0, 0, 0, 0, 0, 0
                local keepsR, keepsL, waits, waited, minCar = 0, 0, 0, 0, 99
                for _, r in ipairs(cj.results) do
                  if r.ok then okN = okN + 1 end
                  road, watched, st, near = road + r.road, watched + r.watched, st + r.startled, near + r.near
                  if r.door and r.door.towards then towards = towards + 1 end
                  waits, waited, minCar = waits + r.waits, waited + r.waited, math.min(minCar, r.minCar)
                  if r.door and r.door.keeps > 0 then keepsR = keepsR + 1 elseif r.door and r.door.keeps < 0 then keepsL = keepsL + 1 end
                end
                local need = math.ceil(n * 0.75)
                local reachSum, reachN = 0, 0
                for _, r in ipairs(cj.results) do if r.reachedAt then reachSum, reachN = reachSum + r.reachedAt, reachN + 1 end end
                T.log("RESULT %sflee summary: %d of %d drivers on the pavement by 5 s and under 3.5 s on the road (want %d; reached it in %.1f s on average, %d never), on the road %.1f s of %.1f s watched (%.0f%%), %.1f s per jack (want 2.2 at most)",
                      (okN >= need and road / math.max(1, n) <= 2.2) and "" or "FAIL ", okN, n, need, reachN > 0 and reachSum / reachN or -1, n - reachN, road, watched,
                      watched > 0 and 100 * road / watched or 0, road / math.max(1, n))
                T.log("RESULT startle summary: %d peds reacted of %d near the cars (%d jacks)", st, near, n)
                local cs = api.carjack.stats()
                T.log("RESULT kerb flee stats: pavement found %d, none %d, round the car %d, across the centre line %d, hops %d (%d across a road), pavement ends %d, walled in %d, put away out of sight %d; traffic waits %d (%d of them mid-road), gave up %d, went on as a car came at it %d, falls skipped (traffic or road) %d; sidewalk grid %d segments in %.0f ms",
                      cs.kerb, cs.noKerb, cs.around, cs.crossCentre, cs.hops, cs.hopsAcross or 0, cs.lineEnds, cs.blocked,
                      cs.outOfSight, cs.crossWaits, cs.crossStops or 0, cs.crossGaveUp, cs.crossDodges or 0, cs.fallsSkipped or 0, cs.gridSegs, cs.gridMs)
                T.log("RESULT traffic summary: waited for traffic %d times, %.1f s in all; closest moving car body to a driver %.1f m",
                      waits, waited, minCar)
                T.log("RESULT door side %d: towards the centre line in %d of %d jacks; cars kept to the right %d, left %d",
                      cjSide(), towards, n, keepsR, keepsL)
                -- later: drivers still about, and how far off; the startled peds
                local lp = {}
                for _, mark in ipairs({ 5, 10, 15, 20, 25, 30 }) do
                  local there, sum, of = 0, 0, 0
                  for _, r in ipairs(cj.results) do
                    local L = r.late and r.late[mark]
                    if L then
                      of = of + 1
                      if L.present then there, sum = there + 1, sum + L.dist end
                    end
                  end
                  if of > 0 then lp[#lp + 1] = string.format("%d s %d of %d (%.0f m from the car)", mark, there, of, there > 0 and sum / there or -1) end
                end
                T.log("RESULT later summary: drivers still about %s; dodges %d, dead-end turn-backs %d, put away far off %d, recycled in sight %d",
                      table.concat(lp, ", "), cs.dodges or 0, cs.turnBacks or 0, cs.farHidden or 0, cs.recycledSeen or 0)
                local hn, hat, herr, hcross, tturn = 0, 0, 0, 0, 0
                for _, r in ipairs(cj.results) do
                  if r.ho then hn, hat, herr, hcross = hn + 1, hat + r.ho.at, herr + r.ho.err, hcross + ((r.ho.crossed or 0) > 0 and 1 or 0) end
                  tturn = tturn + (r.turns or 0)
                end
                T.log("RESULT handoff summary: %d of %d drivers handed to city peds (at %.1f s after the jack on average, %.2f m from the driver on average, %.2f max), %d of them seen at a crossing; donors free %d, off another path %d (in sight but far %d); tries with no ped to be had %d, refused %d; recycled by the game later %d; startled peds turned round %d",
                      hn, n, hn > 0 and hat / hn or -1, hn > 0 and herr / hn or -1, cs.handoffMaxErr or -1, hcross, cs.handoffFree or 0, cs.handoffFar or 0, cs.handoffFarSeen or 0,
                      cs.handoffNoDonor or 0, cs.handoffRefused or 0, cs.handoffGone or 0, tturn)
                local pn, pr, pd, pb, pa, m0, m6, mc = 0, 0, 0, 0, 0, 0, 0, 0
                for _, r in ipairs(cj.results) do
                  local ps = r.peds
                  if ps then
                    pn, pr, pd, pb, pa = pn + ps.n, pr + ps.ran, pd + ps.dived, pb + ps.braced, pa + ps.away5
                    if ps.mean[0] >= 0 and ps.mean[6] >= 0 then m0, m6, mc = m0 + ps.mean[0], m6 + ps.mean[6], mc + 1 end
                  end
                end
                T.log("RESULT peds summary: %d peds near the cars: %d ran, %d dived, %d braced only; %d got 5 m+ further from the car by 6 s; mean distance from the car %.1f m at the jack, %.1f m 6 s later (%d jacks)",
                      pn, pr, pd, pb, pa, mc > 0 and m0 / mc or -1, mc > 0 and m6 / mc or -1, mc)
                cj.quitAt = now + 1.5
              end
            end
            if cj.quitAt and now > cj.quitAt then T.quit() end
            return
          end
          -- from above: the car and the driver
          if since > 1.6 and since < 8 and not api.isOnFoot() then
            local c = T.carPos()
            local dp = cj.driver and cj.driver.pos or cj.door
            local mid = Vector3((c.x + dp.x) / 2, c.y, (c.z + dp.z) / 2)
            local out = cj.target.ap.out
            aimFreecam(mid - out * 9 + Vector3(0, 13, 0), mid)
          end
          if not cj.afterShot and since > 3.0 then cj.afterShot = true; shot("cj_after") end
          if not cj.after2Shot and since > 6.0 then cj.after2Shot = true; shot("cj_after2") end
          if since > 8 and not cj.judged then
            cj.judged = true
            if not api.isOnFoot() then Player.CamView:SetCam(Player.NearCam) end
            local c = cj.inCheck or { ok = false, name = tostring(Player.Car.CarDamage.Name):lower(), moved = -1, onFoot = api.isOnFoot() }
            T.log("RESULT %scarjack: on foot %s, driving '%s' (want '%s'), %.1f m from where it stood, in %.2f s after the carjack started",
                  c.ok and "" or "FAIL ", tostring(c.onFoot), c.name, cj.want, c.moved, cj.inAt and (cj.inAt - cj.jackAt) or -1)
            if not cj.driver then
              T.log("RESULT FAIL driver: nobody got out of the car")
            else
              local d = cj.driver
              local okDoor = (cj.minDoor1 or 99) <= 1.5
              T.log("RESULT %sdriver at the door: '%s' outfit %s, %.2f m from the door when it appeared, closest %.2f m in the first 1 s",
                    okDoor and "" or "FAIL ", tostring(d.model), tostring(d.variant), cj.firstDoor or -1, cj.minDoor1 or -1)
              T.log("RESULT %sdriver moved away: %s (furthest %.1f m from the door in 8 s; %s; phase now %s)",
                    cj.awayAt and "" or "FAIL ", cj.awayAt and string.format("5 m+ after %.1f s", cj.awayAt) or "never 5 m",
                    cj.maxAway or 0, d.fall and "fell first" or "ran at once", tostring(d.phase))
            end
            local w = cj.maxWanted or 0  -- (the highest since the carjack: a bust clears it)
            if cj.respawn then T.log("(%s by now; wanted below is the highest seen since the carjack)", cj.respawn) end
            local crimes = api.crimes()
            local last = crimes[#crimes]
            local crimeText = last and string.format("crime '%s' %s, nearest cop %.0f m", last.kind,
                              last.seen and "seen" or "unseen", last.copDist) or "no crime logged"
            if kind == "cop" then
              T.log("RESULT %swanted after a carjack near a cop: wanted %d (%s)", w > 0 and "" or "FAIL ", w, crimeText)
            elseif kind == "nocop" then
              T.log("RESULT %snot wanted after a carjack with no cop near: wanted %d (%s)", w == 0 and "" or "FAIL ", w, crimeText)
            else
              T.log("RESULT wanted %d (%s)", w, crimeText)
            end
            T.log("KEYS down UP")
            cj.driveFrom = T.carPos()
          end
          if cj.judged and since > 9.5 and not cj.drove then
            cj.drove = true
            T.log("SHOT cj_drive")
            T.log("KEYS release")
            T.log("RESULT drove the jacked car %.1f m in 1.5 s", T.carPos():Dist(cj.driveFrom))
          end
          if cj.drove and since > 10.5 then T.quit() end
        end
      end },
    { at = 1e9, done = true },
  }
end
scenarios.carjack_light = cjLightScenario("light")
scenarios.carjack_cop = cjLightScenario("cop")
scenarios.carjack_nocop = cjLightScenario("nocop")
scenarios.carjack_flee = cjLightScenario("flee")

-- carjack_moving [to=off]: real keys: get out (E), stand beside a traffic
-- car doing 8 m/s+ (re-placed every frame 1 m out from its side, inside
-- enterReach, clear of its body so it doesn't hit you), tap E: you must
-- NOT get it (or any car). FAILs if the E wasn't seen at all. to=off
-- (carjack off: the old takeover of any car) is the control: must FAIL.
local cjm = nil
scenarios.carjack_moving = {
  { at = 30, run = function(T)
      placeOnOpenRoad(T)
      cjm = { phase = "exit", t = os.clock(), to = os.getenv("MODTOWN_TEST_TO") or "" }
      if cjm.to == "off" then modCfg.carjack = false end
      T.log("carjack_moving: carjack %s, max speed %.1f m/s", tostring(modCfg.carjack), modCfg.carjackMaxSpeed)
    end },
  { from = 60, to = 1e9, each = function(T, f)
      if not cjm then return end
      local api, now = onfootApi(), os.clock()
      local dt = now - cjm.t
      local function go(phase) cjm.phase, cjm.t = phase, now end
      local function spotFor(c)
        local m = c.amb:GetMatrix()
        local right = m:GetRow(0)
        local r = Vector3(right.x, 0, right.z)
        return m:GetRow(3) + r * (c.side * (cjHalf(c.amb) + 1.0)), m
      end
      if cjm.phase == "exit" then
        if api.isOnFoot() then T.log("got out (E)"); go("find")
        elseif T.carSpeed() < 1 and f >= (cjm.nextTap or 60) then T.log("KEYS tap E"); cjm.nextTap = f + 30
        elseif dt > 10 then T.log("RESULT FAIL never got out of your car"); T.quit() end
      elseif cjm.phase == "find" then
        local best
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb and amb.Instance.Flags ~= 0 and not amb.InAccident and amb.Speed > 9 and cjTrafficNear(amb:GetMatrix():GetRow(3), i, 14) == 0 then
            for _, side in ipairs({ -1, 1 }) do
              local c = { amb = amb, i = i, side = side }
              local spot, m = spotFor(c)
              local o = m:GetRow(3) + Vector3(0, 1, 0)
              if not PHYS:Collide(o, spot + Vector3(0, 1, 0)) then
                local d = m:GetRow(3):Dist(api.getPosition())
                if not best or d < best.d then c.d = d; best = c end
              end
            end
          end
        end
        if best then
          cjm.c = best
          T.log("target: traffic #%d '%s' at %.1f m/s, ped beside its %s side", best.i, tostring(best.amb.Instance:GetName()),
                best.amb.Speed, best.side < 0 and "left" or "right")
          go("follow")
        elseif dt > 20 then T.log("RESULT FAIL no fast traffic car found"); T.quit() end
      elseif cjm.phase == "follow" or cjm.phase == "after" then
        local c = cjm.c
        if api.isOnFoot() then
          local spot, m = spotFor(c)
          local fwd = m:GetRow(2) * -1.0
          api.placePed(spot, math.atan(fwd.x, fwd.z))
        end
        if cjm.phase == "follow" then
          if dt > 0.25 then
            if c.amb.Speed < 9 or c.amb.Instance.Flags == 0 then
              T.log("target slowed (%.1f m/s) before the tap; another", c.amb.Speed)
              go("find")
              return
            end
            cjm.presses0, cjm.started0, cjm.refused0 = api.inputStats().presses, api.jackStats().started, api.jackStats().refusedFast
            cjm.speedAtTap = c.amb.Speed
            cjm.want = tostring(c.amb.Instance:GetName()):gsub("_[Bb][Oo][Dd][Yy]$", ""):lower()
            cjm.health0 = api.getHealth()
            T.log("tap E beside '%s' at %.1f m/s, ped %.2f m from its body", cjm.want, cjm.speedAtTap, cjBody(api.getPosition(), c.amb))
            T.log("KEYS tap E")
            T.log("SHOT cjm_tap")
            go("after")
          end
        elseif dt > 0.9 then
          local s, js = api.inputStats(), api.jackStats()
          local presses = s.presses - cjm.presses0
          local jacked = js.started > cjm.started0
          local name = tostring(Player.Car.CarDamage.Name):lower()
          T.log("SHOT cjm_after")
          T.log("after the E: %d press(es) seen, on foot %s, driving '%s', carjacks started %d, refused as too fast %d (last %.1f m/s), health %d -> %d, car now %.1f m/s",
                presses, tostring(api.isOnFoot()), name, js.started - cjm.started0, js.refusedFast - cjm.refused0,
                js.lastRefused and js.lastRefused.speed or -1, math.floor(cjm.health0), math.floor(api.getHealth()), c.amb.Speed)
          if presses < 1 then
            T.log("RESULT FAIL the E wasn't seen: no verdict")
          elseif jacked or not api.isOnFoot() then
            T.log("RESULT FAIL got a car moving at %.1f m/s: on foot %s, driving '%s', carjack started %s", cjm.speedAtTap,
                  tostring(api.isOnFoot()), name, tostring(jacked))
          else
            T.log("RESULT ok E refused at a car moving %.1f m/s (still on foot, refused %d)", cjm.speedAtTap, js.refusedFast - cjm.refused0)
          end
          go("end")
        end
      elseif cjm.phase == "end" and dt > 1.0 then
        T.quit()
      end
    end },
  { at = 1e9, done = true },
}

scenarios.fix_same       = swapScenario({ to = "same", fix = true })
scenarios.fix_other       = swapScenario({ to = OTHER_CAR, fix = true })
scenarios.fix_manual      = swapScenario({ to = OTHER_CAR, at = 3600, ped = true, hide = true, fix = true })

-------------------------------------------------------------------------------
-- game modes: race_mode (run-batch mode=blitz|checkpoint|circuit|crashcourse
-- [race=<n>]; mode=cruise is the control). Real keys: wait out the start,
-- drive 3 s (UP), brake to a stop (DOWN), E, G, drive again 1.5 s. Then the
-- race's checkpoints: the first is driven through (the car put 15 m short
-- of it, UP held), the rest by putting the car on each in turn until the
-- race stops counting them (finished). Verdicts: the mod must be loaded
-- only where config.lua modesEnabled has it on (only Cruise); E must get
-- you out in Cruise and leave you in a drivable car elsewhere; in a race
-- at least one checkpoint must count and the race timer must run. Shots
-- race_<mode>_start / _driving / _after_e / _after_g / _end / _late.
-- (State lives in GM: this file is near Lua's 200-local limit.)
-------------------------------------------------------------------------------
-- The mod's table (main.lua is required even where its context keeps it
-- unloaded) and what came of loading it.
function GM.modState()
  local m
  for k, v in pairs(package.loaded) do
    if type(k) == "string" and string.lower(k):find("modtownmadness[\\/]main$") and type(v) == "table" then m = v end
  end
  if not m then return { required = false, loaded = false, checked = 0 } end
  local info = (type(m.api) == "table" and m.api.modeInfo) and m.api.modeInfo() or {}
  return { required = true, loaded = m._modInternalName ~= nil and m.onUpdate ~= nil,
           context = table.concat(m.info and m.info.context or {}, ","), on = info.on, why = info.why,
           how = info.how, checked = info.checked or 0, api = m.api }
end

function GM.timers()
  local t, c = -1, -1
  pcall(function() t = Player.HUD.Timer.Time end)
  pcall(function() c = Player.HUD.CountdownTimer.Time end)
  return t, c
end

function GM.wps()
  local ok, w = pcall(function() return Game.Waypoints end)
  if ok and w ~= nil then return w end
end

function GM.wpStr()
  local w = GM.wps()
  if not w then return "no waypoints object" end
  local ok, s = pcall(function()
    return string.format("waypoints %d, cleared %d, goal %d, lap %d/%d, distance %.1f",
      w.NumWaypoints, w.NumCleared, w.CurrentGoal, w.CurrentLap, w.NumLaps, w:GetCurrentDistance())
  end)
  return ok and s or ("waypoints unreadable: " .. tostring(s))
end

-- The car `back` m short of `wp` on the line from where it is, facing it.
function GM.placeBefore(T, wp, back)
  local here = T.carPos()
  local dx, dz = wp.x - here.x, wp.z - here.z
  local len = math.sqrt(dx * dx + dz * dz)
  if len < 1 then dx, dz, len = 0, -1, 1 end
  dx, dz = dx / len, dz / len
  local x, z = wp.x - dx * back, wp.z - dz * back
  local down = PHYS:Collide(Vector3(x, wp.y + 6, z), Vector3(x, wp.y - 30, z))
  local y = down and (down.Point.y + 0.6) or (wp.y + 0.6)
  local a = math.atan(-dx, -dz)
  local c, s = math.cos(a), math.sin(a)
  Player.Car:GetICS():SetMatrix(Matrix34(c, 0, -s, 0, 1, 0, s, 0, c, x, y, z))
  pcall(function() Player.Car:GetICS().Velocity = Vector3(dx * 5, 0, dz * 5) end)
end

function GM.verdict(T, ok, fmt, ...)
  T.log("RESULT %s " .. fmt, ok and "ok" or "FAIL", ...)
end

function GM.tick(T, frame)
  local r = GM.r
  local m = GM.mode
  if r == nil then
    -- expected: on only in Cruise, unless run-batch modes=... says otherwise
    -- (fakemp:true: counts as multiplayer, off unless multiplayer:true)
    local want = { cruise = true }
    for k, val in string.gmatch(os.getenv("MODTOWN_TEST_MODES") or "", "([%w_]+):(%a+)") do want[k] = (val == "true") end
    r = { phase = "start", at = frame, fails = 0, steps = 0,
          expectOn = (want[m] == true) and not (want.fakemp and not want.multiplayer) }
    GM.r = r
    local s = GM.modState()
    local mp, single, state = "?", "?", "?"
    pcall(function() mp = tostring(NETMGR.InSession) end)
    pcall(function() single = tostring(type(Game.GetOpponentFinishPosition) == "function") end)
    pcall(function() state = tostring(Game.State) end)
    -- the modtown hook's exact game kind (hook-cleanup; nil on an older hook)
    local kind = require("scripts/ModtownMadness/modes").hookGameKind()
    T.log("MODE GameMode %s, RaceId %s, InCrashCourse %s, TimeLimit %s | NETMGR.InSession %s, single-player game object %s, GameKind %s, Game.State %s",
      tostring(MMSTATE.GameMode), tostring(MMSTATE.RaceId), tostring(MMSTATE.InCrashCourse), tostring(MMSTATE.TimeLimit),
      mp, single, tostring(kind), state)
    T.log("MODE mod: required %s, loaded %s, context {%s}, its mode check: on %s (%s; multiplayer check by %s), %d check(s)",
      tostring(s.required), tostring(s.loaded), tostring(s.context), tostring(s.on), tostring(s.why), tostring(s.how), s.checked)
    if kind ~= nil then GM.verdict(T, kind == "single", "GameKind %s in single-player %s", kind, m) end
    T.log("MODE %s; timer %.2f, countdown %.2f", GM.wpStr(), GM.timers())
    T.log("SHOT race_%s_start", m)
    -- Cruise spawns vary (sometimes against a wall): start on the open road
    if m == "cruise" then placeOnOpenRoad(T) end
    GM.verdict(T, s.loaded == r.expectOn, "mod loaded: %s in %s (expected %s)", tostring(s.loaded), m, tostring(r.expectOn))
    return
  end
  local dt = frame - r.at
  local function go(phase) r.phase, r.at = phase, frame end
  if r.phase == "start" then
    -- the race's start countdown (the car is held until it ends)
    if dt < 270 then return end
    T.carState("before driving")
    r.p0, r.t0, r.c0 = T.carPos(), GM.timers()
    T.log("KEYS down UP")
    go("drive")
  elseif r.phase == "drive" then
    if dt < 180 then return end
    T.log("drove %.1f m in 3 s, speed %.1f m/s; timer %.2f, countdown %.2f", T.carPos():Dist(r.p0), T.carSpeed(), GM.timers())
    T.log("SHOT race_%s_driving", m)
    T.log("KEYS up UP"); T.log("KEYS down DOWN")
    go("brake")
  elseif r.phase == "brake" then
    if T.carSpeed() > 0.7 and dt < 300 then return end
    T.log("KEYS release")
    T.carState("stopped")
    T.log("KEYS tap E")
    go("afterE")
  elseif r.phase == "afterE" then
    if dt < 60 then return end
    local s = GM.modState()
    local onFoot = s.loaded and s.api.isOnFoot() or false
    T.log("after E: on foot %s, car speed %.2f", tostring(onFoot), T.carSpeed())
    T.log("SHOT race_%s_after_e", m)
    GM.verdict(T, onFoot == r.expectOn, "E in %s: on foot %s (expected %s)", m, tostring(onFoot), tostring(r.expectOn))
    r.onFoot = onFoot
    T.log("KEYS tap G")
    go("afterG")
  elseif r.phase == "afterG" then
    if dt < 60 then return end
    local s = GM.modState()
    local siren = "mod not loaded"
    if s.loaded then
      pcall(function()
        local st = s.api.siren.state()
        siren = string.format("lights %s, active %s, toggles %s, refused %s",
          tostring(st.hasLights), tostring(st.active), tostring(st.toggles), tostring(st.refused))
      end)
    end
    T.log("after G: siren %s", siren)
    T.log("SHOT race_%s_after_g", m)
    if r.onFoot then
      T.log("KEYS tap E")  -- back in (Cruise)
      go("backIn")
    else
      r.p1 = T.carPos()
      T.log("KEYS down UP")
      go("drive2")
    end
  elseif r.phase == "backIn" then
    if dt < 60 then return end
    local s = GM.modState()
    T.log("back in: on foot %s", tostring(s.loaded and s.api.isOnFoot()))
    r.p1 = T.carPos()
    T.log("KEYS down UP")
    go("drive2")
  elseif r.phase == "drive2" then
    if dt < 90 then return end
    T.log("KEYS release")
    local moved = T.carPos():Dist(r.p1)
    GM.verdict(T, moved > 2.0, "car drivable after E and G: moved %.1f m in 1.5 s", moved)
    local w = GM.wps()
    local n = 0
    pcall(function() n = w.NumWaypoints end)
    T.log("MODE %s; timer %.2f, countdown %.2f", GM.wpStr(), GM.timers())
    if n > 0 then go("cp") else go("end") end
  elseif r.phase == "cp" then
    local w = GM.wps()
    r.cleared0 = w.NumCleared
    local goal = w.CurrentGoal
    local wp = w:GetWaypoint(goal)
    T.log("checkpoint %d at %s: placed 15 m short, driving through", goal, T.vecStr(wp))
    GM.placeBefore(T, wp, 15)
    T.log("KEYS down UP")
    go("cpDrive")
  elseif r.phase == "cpDrive" then
    local w = GM.wps()
    if w.NumCleared > r.cleared0 then
      T.log("KEYS release")
      GM.verdict(T, true, "checkpoint driven through: %s; timer %.2f, countdown %.2f", GM.wpStr(), GM.timers())
      r.drove = true
      go("next")
    elseif dt >= 300 then
      T.log("KEYS release")
      T.log("RESULT driving didn't clear the checkpoint in 5 s (%s); placing the car on it instead", GM.wpStr())
      go("next")
    end
  elseif r.phase == "next" then
    if dt < 10 then return end
    local w = GM.wps()
    r.cleared0, r.goal0 = w.NumCleared, w.CurrentGoal
    r.steps = r.steps + 1
    GM.placeBefore(T, w:GetWaypoint(w.CurrentGoal), 1)
    go("nextWait")
  elseif r.phase == "nextWait" then
    local w = GM.wps()
    if w.NumCleared ~= r.cleared0 or w.CurrentGoal ~= r.goal0 then
      T.log("progress: %s; timer %.2f, countdown %.2f", GM.wpStr(), GM.timers())
      r.fails = 0
      if r.steps >= 120 then go("end") else go("next") end
    elseif dt >= 120 then
      r.fails = r.fails + 1
      T.log("no progress in 2 s on goal %d (%s)", r.goal0, GM.wpStr())
      if r.fails >= 2 then go("end") else go("next") end
    end
  elseif r.phase == "end" then
    local state = "?"
    pcall(function() state = tostring(Game.State) end)
    local t, c = GM.timers()
    T.log("MODE end: %s; Game.State %s; timer %.2f, countdown %.2f", GM.wpStr(), state, t, c)
    T.log("SHOT race_%s_end", m)
    if m ~= "cruise" then
      local cleared = 0
      pcall(function() cleared = GM.wps().NumCleared end)
      GM.verdict(T, cleared >= 1, "race counted %d checkpoint(s)", cleared)
      GM.verdict(T, t ~= (r.t0 or -1) or c ~= (r.c0 or -1),
        "race timer ran: timer %.2f -> %.2f s, countdown %.2f -> %.2f s since the first drive", r.t0 or -1, t, r.c0 or -1, c)
    end
    go("late")
  elseif r.phase == "late" then
    if dt < 240 then return end
    T.log("MODE late: %s; timer %.2f, countdown %.2f", GM.wpStr(), GM.timers())
    T.log("SHOT race_%s_late", m)
    go("quit")
  elseif r.phase == "quit" then
    if dt >= 30 then T.quit() end
  end
end

-- (runs while the game is paused too: the end of a race may pause it)
scenarios.race_mode = {
  paused = true,
  { from = 1, to = 1000000, each = function(T, frame) if frame >= 30 then GM.tick(T, frame) end end },
}

-------------------------------------------------------------------------------
-- runner
-------------------------------------------------------------------------------
local frame = 0
local nextStep = 1
local started = false

-- crash-log: the hook (modtown crash-log build) calls every function in the
-- global ModtownCrashNotes when the game reports "CollideSegment: Primitive
-- too large" and logs what it returns, with the probe and its callers
ModtownCrashNotes = ModtownCrashNotes or {}
ModtownCrashNotes.autotest = function()
  local f = T.freecamNote
  local cam = "free camera not used"
  if f then
    cam = string.format("free camera last aimed %.2f s ago at (%.1f, %.1f, %.1f)%s", os.clock() - f.at, f.pos.x, f.pos.y, f.pos.z,
      f.switchedAt and string.format(", switched to %.2f s ago", os.clock() - f.switchedAt) or "")
  end
  return string.format("scenario %s, frame %d, %s", tostring(scenarioName), frame, cam)
end

local function quitGame()
  os.remove(GM.FLAG)
  log("scenario '%s' finished; quitting", tostring(scenarioName))
  if logFile then logFile:close(); logFile = nil end
  os.exit(0)
end
T.quit = quitGame  -- scenarios can end early

-- Logs what decides the level: the city list (nil until the game state
-- begins when the menu is skipped) and MMSTATE's two city fields.
local function cityDiag(phase)
  local parts = {}
  if CityList == nil then
    parts[#parts + 1] = "CityList nil"
  else
    local ok, err = pcall(function()
      parts[#parts + 1] = string.format("NumCities %s", tostring(CityList.NumCities))
      for i = 0, CityList.NumCities - 1 do
        local ci = CityList:GetCityInfoByIndex(i)
        parts[#parts + 1] = string.format("[%d]%s/%s", i, tostring(ci and ci.RaceDir), tostring(ci and ci.MapName))
      end
      parts[#parts + 1] = string.format("Exists(%s)=%s GetCityID=%s", CITY,
        tostring(CityList:Exists(CITY)), tostring(CityList:GetCityID(CITY)))
    end)
    if not ok then parts[#parts + 1] = "error " .. tostring(err) end
  end
  log("city (%s): %s, CityName %s, CityLocale %s", phase, table.concat(parts, " "),
      tostring(MMSTATE.CityName), tostring(MMSTATE.CityLocale))
end

local function applyGameSettings()
  MMSTATE.GameMode = GM.ids[GM.mode] or GAMEMODE_CRUISE
  if GM.mode ~= "cruise" then MMSTATE.RaceId = GM.race end
  -- (the menu sets a blitz's time limit; skipping it left 0: "Time's up!" at the finish)
  if GM.mode == "blitz" and (MMSTATE.TimeLimit or 0) <= 0 then MMSTATE.TimeLimit = GM.blitzTime end
  -- (and a circuit's laps: 0 never ended, "Lap 1/0")
  if GM.mode == "circuit" and (MMSTATE.NumLaps or 0) <= 0 then MMSTATE.NumLaps = GM.circuitLaps end
  MMSTATE.CityName = CITY
  -- The level to load comes from the city list's current city, not CityName.
  -- The list doesn't exist yet while we skip the menu (CityList is nil until
  -- the game state begins): mmGameManager's constructor creates it and sets
  -- its current city from MMSTATE.CityLocale (cityName2, 0x6B16A4). So that
  -- is the field that picks the level here.
  MMSTATE.CityLocale = CITY
  if CityList ~= nil and CityList:Exists(CITY) then CityList:SetCurrentCity(CITY) end
  MMSTATE.VehicleName = CAR
  -- MODTOWN_TEST_SKILL=1: the Professional skill level (play-test 23: Cruise
  -- traffic then comes from race/<city>/roam.aimap_p)
  if tonumber(os.getenv("MODTOWN_TEST_SKILL") or "") then MMSTATE.SkillLevel = tonumber(os.getenv("MODTOWN_TEST_SKILL")) end
  -- a scenario that needs an empty road: scenarios.<name>.noTraffic
  if scenarios[scenarioName] and scenarios[scenarioName].noTraffic then MMSTATE.TrafficDensity = 0; log("no traffic") end
  -- scenarios.<name>.timeOfDay (0 morning .. 3 night), .weather (0 clear .. 3 rain)
  local sc = scenarios[scenarioName]
  if sc and sc.timeOfDay then MMSTATE.TimeOfDay = sc.timeOfDay end
  if sc and sc.weather then MMSTATE.WeatherType = sc.weather end
  MMSTATE.NextState = STATE_GAME
end

local function onUpdateMenu()
  -- scenarios that pass through the menu can keep the log alive (state_clear)
  if scenarios[scenarioName] and scenarios[scenarioName].menuTick then
    pcall(scenarios[scenarioName].menuTick, T, frame)
  end
  if started then
    -- The menu copies its own selections into MMSTATE while it shuts down,
    -- which overrode CityName (every run loaded the saved city). Keep
    -- re-applying ours until the menu is gone.
    applyGameSettings()
    return
  end
  -- (raw_window: the menu stays up for a while)
  if frame >= 29 and scenarios[scenarioName] and scenarios[scenarioName].menuHold and scenarios[scenarioName].menuHold() then return end
  frame = frame + 1
  if frame < 30 or Interface == nil then return end
  started = true
  log("menu: starting %s (race %d; city %s, car %s) for scenario '%s'", GM.mode, GM.race, CITY, CAR, scenarioName)
  applyGameSettings()
  Interface:BeDone()
end

local function onUpdateGame()
  local steps = scenarios[scenarioName]
  if steps == nil then
    log("UNKNOWN SCENARIO '%s'", tostring(scenarioName))
    if logFile then logFile:close(); logFile = nil end
    os.exit(1)
    return
  end
  if Player == nil or Player.Car == nil then return end
  frame = frame + 1
  if frame % 60 == 0 then log("heartbeat frame %d", frame) end
  -- continuous steps: { from = f1, to = f2, each = function(T, frame) end }
  for i, step in ipairs(steps) do
    if step.each and frame >= step.from and frame <= step.to then
      local ok, err = pcall(step.each, T, frame)
      if not ok and not step.errLogged then
        step.errLogged = true
        log("continuous step %d Lua error: %s", i, tostring(err))
      end
    end
  end
  -- (more-cops) cfg=copWatch:true: COPWATCH lines (morecops.lua)
  if modCfg.copWatch and T.copWatch then pcall(T.copWatch, T, frame) end
  if testPed then
    local ok, err = pcall(testPed.Update, testPed)
    if not ok then log("ped update error: %s", tostring(err)) end
  end
  while nextStep <= #steps and (steps[nextStep].each or steps[nextStep].at <= frame) do
    local step = steps[nextStep]
    nextStep = nextStep + 1
    if step.each then goto continue end
    if step.done then
      quitGame()
      return
    end
    log("step %d (frame %d)", nextStep - 1, frame)
    local ok, err = pcall(step.run, T)
    if not ok then log("step %d Lua error: %s", nextStep - 1, tostring(err)) end
    ::continue::
  end
end

local function onModLoaded()
  if scenarioName == nil or scenarioName == "" then
    return false -- not a test run: stay unloaded
  end
  -- The menu picks the level from the current city when it builds its
  -- screens, so set it as early as possible (setting it at BeDone() time
  -- only took effect on the next launch).
  if Game == nil and scenarioName == "parked_menu" then
    local f = io.open(MENU_FLAG, "r")
    if f then
      f:close(); os.remove(MENU_FLAG)
      log("back in the menu after the game ended")
      quitGame()
    end
  end
  -- race_mode: a race that ends goes back to the menu, which would start it
  -- again; the flag (written when the game began, < 10 min old) says we've been
  if Game == nil and scenarios[scenarioName] and scenarios[scenarioName].paused then
    local f = io.open(GM.FLAG, "r")
    local t = f and tonumber(f:read("*l") or "")
    if f then f:close(); os.remove(GM.FLAG) end
    if t and os.time() - t < 600 then
      log("back in the menu after the race ended")
      quitGame()
    end
  end
  -- scenarios that go through the menu and on into another level (state_clear)
  if Game == nil and scenarios[scenarioName] and scenarios[scenarioName].menuLoaded then
    local ok, err = pcall(scenarios[scenarioName].menuLoaded, T)
    if not ok then log("menuLoaded error: %s", tostring(err)) end
  end
  if Game == nil and not (scenarios[scenarioName] and scenarios[scenarioName].menuStays and scenarios[scenarioName].menuStays()) then
    applyGameSettings()
    log("mod loaded in menu: set city %s, car %s early", CITY, CAR)
    cityDiag("mod loaded")
  end
  return true
end

-- The hook's modsystem ignores onModLoaded returning false (the result is
-- stored in a shadowing local), so every hook below must check for itself.
local function active() return scenarioName ~= nil and scenarioName ~= "" end

local function onStartup()
  if not active() then return end
  if scenarios[scenarioName] and scenarios[scenarioName].menuStays and scenarios[scenarioName].menuStays() then return end
  if Game == nil then applyGameSettings() end
end

local function onUpdate()
  if not active() then return end
  if Game == nil then onUpdateMenu() else onUpdateGame() end
end

-- While the game is paused only onUpdatePaused runs; the play scenario
-- keeps reading commands then.
local function onUpdatePaused()
  if not active() or Game == nil then return end
  -- scenarios marked `paused` (race_mode: a race's end can pause the game) go on
  local paused = scenarios[scenarioName] and scenarios[scenarioName].paused
  if type(paused) == "function" then paused(); return end
  if paused then onUpdateGame(); return end
  if scenarioName ~= "play" then return end
  local ok, err = pcall(T.playTick, T)
  if not ok then log("play (paused) error: %s", tostring(err)) end
end

local function onStateEnd()
  if not active() then return end
  if scenarios[scenarioName] and scenarios[scenarioName].stateEnd then
    local ok, err = pcall(scenarios[scenarioName].stateEnd, T)
    if not ok then log("stateEnd error: %s", tostring(err)) end
  end
  if Game == nil and started then
    applyGameSettings()
    log("menu ending: re-applied city %s, car %s", CITY, CAR)
  end
end

-- A luaNode of our own, added to the game after mm2hook's Lua node, so it
-- runs after every mod's onUpdate in a frame (the autotest's onUpdate runs
-- before the mod's: mods load in name order). Scenarios that set `node =
-- true` get it; they put what to run in T.nodeTick(T).
local testNode = nil
local function attachTestNode()
  if testNode == nil then
    testNode = luaNode("modtownAutotest")  -- kept for good, like the mod's own node
    testNode.Update = function()
      if T.nodeTick then
        local ok, err = pcall(T.nodeTick, T)
        if not ok then log("node tick error: %s", tostring(err)); T.nodeTick = nil end
      end
    end
  end
  Game:AddChild(testNode)
  log("test node attached")
end
T.attachTestNode = attachTestNode  -- (more-cops: copWatch times the mod's Lua)

local function onStateBegin()
  if not active() then return end
  cityDiag(Game ~= nil and "game state begins" or "menu state begins")
  -- a scenario's second level (state_clear) checks and quits here
  if Game ~= nil and scenarios[scenarioName] and scenarios[scenarioName].gameBegins then
    local ok, res = pcall(scenarios[scenarioName].gameBegins, T)
    if not ok then log("gameBegins error: %s", tostring(res)) end
  end
  if Game ~= nil then
    T.nodeTick = nil
    if scenarios[scenarioName] and scenarios[scenarioName].node then attachTestNode() end
    if scenarios[scenarioName] and scenarios[scenarioName].paused then
      local f = io.open(GM.FLAG, "w")
      if f then f:write(tostring(os.time()), "\n"); f:close() end
    end
    frame, nextStep, testPed = 0, 1, nil
    -- (run.ps1 starts its freeze watch at "Cruise started" / "Race started")
    log("======== %s started: scenario '%s', city %s, car %s, GameMode %s, RaceId %s",
        MMSTATE.GameMode == GAMEMODE_CRUISE and "Cruise" or "Race",
        tostring(scenarioName), tostring(MMSTATE.CityName), tostring(MMSTATE.VehicleName),
        tostring(MMSTATE.GameMode), tostring(MMSTATE.RaceId))
    pcall(function() log("skill level %s, police %s, ambient %s", tostring(MMSTATE.SkillLevel), tostring(AIMAP.NumPolice), tostring(AIMAP.NumAmbientVehicles)) end)
    -- (play-fixes-8) scenarios that measure the way to an order's garage
    -- driving a car that isn't the ordered one: line 2 now says "Need: a
    -- ..." there (carJobWrongCarText), so they keep the garage's way
    for _, n in ipairs({ "route_probe", "job_route", "route_start", "route_dist", "route_overshoot", "pt23_garage_line",
                         "pt24_route_flip", "pt24_long_label", "pf7_drop_side", "pf6_offer_line", "offer_line",
                         "foot_route_word" }) do
      if scenarioName == n then modCfg.carJobWrongCarText = false; log("carJobWrongCarText off (a route scenario)") end
    end
    -- (gta-contacts) M tells you about a mission before it starts one: the
    -- scenarios from before that press it once (cfg=contactAsk:true: as played)
    if scenarioName ~= "contacts" and scenarioName ~= "play" then modCfg.contactAsk = false; log("contactAsk off (M starts a mission at once)") end
    -- run-batch cfg=<key>:<value>[,<key>:<value>...]: mod config overrides
    -- for this run (A/B tests of a tunable without a scenario of its own)
    -- (the shot from the far side: what a car without doors gets)
    if scenarioName:find("^ecam_") or scenarioName == "ff_blend" then modCfg.doors = false end
    for k, val in string.gmatch(os.getenv("MODTOWN_TEST_CFG") or "", "([%w_]+):([^,]+)") do
      local parsed = val == "true" or (val ~= "false" and (tonumber(val) or val))
      -- (more-cops) a per-star table: cfg=starCops:3/3/4/5/6; it also
      -- replaces that key in every city's tuning (applied after this)
      if type(parsed) == "string" and parsed:find("^[%d%.%-]+/[%d%.%-/]+$") then
        parsed = {}
        for n in val:gmatch("[^/]+") do parsed[#parsed + 1] = tonumber(n) end
        for _, ct in pairs(modCfg.cityTuning or {}) do if ct[k] ~= nil then ct[k] = parsed end end
      end
      modCfg[k] = parsed
      log("config override: %s = %s", k, type(parsed) == "table" and val or tostring(parsed))
    end
    -- CityName agreeing proves nothing (it said london while sf loaded);
    -- run-batch checks the level mm2.log reports.
    if MMSTATE.CityName ~= CITY or MMSTATE.CityLocale ~= CITY then
      log("WARNING: wanted city %s but CityName is %s, CityLocale %s", CITY,
          tostring(MMSTATE.CityName), tostring(MMSTATE.CityLocale))
    end
  end
end

M.onModLoaded = onModLoaded
M.onStartup = onStartup
M.onUpdate = onUpdate
M.onUpdatePaused = onUpdatePaused
M.onStateBegin = onStateBegin
M.onStateEnd = onStateEnd

return M
