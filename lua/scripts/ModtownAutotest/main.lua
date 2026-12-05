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

local M = {}

M.info = {
  name = "Modtown Madness 2 : autotest",
  author = "Modtown Madness 2",
  context = {"menu", "cruise"},
}

local scenarioName = os.getenv("MODTOWN_TEST")
local CITY = os.getenv("MODTOWN_TEST_CITY") or "sf"
local CAR = os.getenv("MODTOWN_TEST_CAR") or "vpbullet"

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
        label, sim.Speed, sim.Throttle, sim.Brake, sim.Handbrake, T.vecStr(T.carPos()))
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
        T.vecStr(T.carPos()), Player.Car.CarSim.Speed)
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

-- with the audio-unregister fix
scenarios.fix_same        = swapScenario({ to = "same", fix = true })
scenarios.fix_other       = swapScenario({ to = OTHER_CAR, fix = true })
scenarios.fix_manual      = swapScenario({ to = OTHER_CAR, at = 3600, ped = true, hide = true, fix = true })

-------------------------------------------------------------------------------
-- runner
-------------------------------------------------------------------------------
local frame = 0
local nextStep = 1
local started = false

local function quitGame()
  log("scenario '%s' finished; quitting", tostring(scenarioName))
  if logFile then logFile:close(); logFile = nil end
  os.exit(0)
end

local function applyGameSettings()
  MMSTATE.GameMode = GAMEMODE_CRUISE
  MMSTATE.CityName = CITY
  -- the level to load comes from the city list's current city, not CityName
  if CityList ~= nil and CityList:Exists(CITY) then CityList:SetCurrentCity(CITY) end
  MMSTATE.VehicleName = CAR
  MMSTATE.NextState = STATE_GAME
end

local function onUpdateMenu()
  if started then
    -- The menu copies its own selections into MMSTATE while it shuts down,
    -- which overrode CityName (every run loaded the saved city). Keep
    -- re-applying ours until the menu is gone.
    applyGameSettings()
    return
  end
  frame = frame + 1
  if frame < 30 or Interface == nil then return end
  started = true
  log("menu: starting Cruise (city %s, car %s) for scenario '%s'", CITY, CAR, scenarioName)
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
  if Game == nil then
    applyGameSettings()
    log("mod loaded in menu: set city %s, car %s early", CITY, CAR)
  end
  return true
end

local function onStartup()
  if Game == nil then applyGameSettings() end
end

local function onUpdate()
  if Game == nil then onUpdateMenu() else onUpdateGame() end
end

local function onStateEnd()
  if Game == nil and started then
    applyGameSettings()
    log("menu ending: re-applied city %s, car %s", CITY, CAR)
  end
end

local function onStateBegin()
  if Game ~= nil then
    frame, nextStep, testPed = 0, 1, nil
    log("======== Cruise started: scenario '%s', city %s, car %s",
        tostring(scenarioName), tostring(MMSTATE.CityName), tostring(MMSTATE.VehicleName))
    if MMSTATE.CityName ~= CITY then
      log("WARNING: wanted city %s but MMSTATE.CityName is %s", CITY, tostring(MMSTATE.CityName))
    end
  end
end

M.onModLoaded = onModLoaded
M.onStartup = onStartup
M.onUpdate = onUpdate
M.onStateBegin = onStateBegin
M.onStateEnd = onStateEnd

return M
