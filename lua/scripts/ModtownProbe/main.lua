-- Modtown Madness 2: API probe
--
-- A throwaway test mod that answers the open questions in
-- docs/lua-api-notes.md by trying each API in game. Open it with F10, then
-- the "Modtown" menu > "Probe panel". Every result is shown in the panel,
-- written to mm2.log with a "[probe]" prefix, and appended to
-- modtown_probe.log in the game folder. That file is flushed after every
-- line, so it still shows the last action if the game crashes or freezes
-- (mm2.log is only fully written when the game exits cleanly).

local M = {}

M.info = {
  name = "Modtown Madness 2 : API probe",
  author = "Modtown Madness 2",
  context = {"cruise"},
}

-- panel state
local winOpen = true
local drawWindow

-- crash-safe log file, flushed after every line
local LOG_PATH = "modtown_probe.log"
local logFile = nil
local function writeLogFile(msg)
  if logFile == nil then
    logFile = io.open(LOG_PATH, "a")
    if logFile == nil then return end
  end
  logFile:write(os.date("%H:%M:%S "), string.format("%8.3f ", os.clock()), msg, "\n")
  logFile:flush()
end

-- results log shown in the panel
local lines = {}
local function log(fmt, ...)
  local msg = string.format(fmt, ...)
  table.insert(lines, msg)
  if #lines > 40 then table.remove(lines, 1) end
  Display("[probe] " .. msg)
  writeLogFile(msg)
end

-- run a test step without letting an error break the mod
local function try(label, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if not ok then
    log("%s FAILED: %s", label, tostring(a))
    return false
  end
  return true, a, b
end

local function vecStr(v)
  if v == nil then return "nil" end
  return string.format("(%.1f, %.1f, %.1f)", v.x, v.y, v.z)
end

local function carMatrix()
  return Player.Car.Instance:GetMatrix()
end

-------------------------------------------------------------------------------
-- Test 1: scripted pedestrian
-------------------------------------------------------------------------------
-- The ped is created once and never released: its level instance isn't
-- removed from the world when Lua frees it, so letting it be garbage
-- collected could crash the game. Moving it is enough for testing.
local keepAlive = {}
local ped = nil
local pedName = nil

local function randomPedName()
  local city = AIMAP.CityData
  local count = city.NumPedTypes
  if count == nil or count < 1 then return nil, 0 end
  return city:GetGoodWeatherPedName(math.random(0, count - 1)), count
end

local function spawnPed()
  local name, count = randomPedName()
  log("city has %s pedestrian types; picked '%s'", tostring(count), tostring(name))
  if not name then return end

  local mtx = carMatrix()
  local p = pedScriptedPed()
  p:Init(name)
  p:SetMatrix(mtx)
  p:SetPosition(mtx:GetRow(3) + mtx:GetRow(0) * 3.0)
  ped, pedName = p, name
  table.insert(keepAlive, p)
  log("ped spawned at %s", vecStr(p:GetPosition()))
end

local function movePedToCarSide()
  local mtx = carMatrix()
  ped:SetMatrix(mtx)
  ped:SetPosition(mtx:GetRow(3) + mtx:GetRow(0) * 3.0)
  log("ped moved next to car at %s", vecStr(ped:GetPosition()))
end

local function pedTravel(run)
  -- walk/run 15 m out to the car's side, so the direction is unambiguous
  local mtx = carMatrix()
  local target = mtx:GetRow(3) + mtx:GetRow(0) * 15.0
  ped:TravelTo(target, run)
  log("ped %s to %s", run and "running" or "walking", vecStr(target))
end

local function pedTravelToCar(run)
  ped:TravelTo(carMatrix():GetRow(3), run)
  log("ped %s back to the car", run and "running" or "walking")
end

-- Every sequence in anim/pedmodel_man.csv and pedmodel_woman.csv (both have
-- the same names). mm2hook's DiveLeft/DiveRight ask for "LDIVE"/"RDIVE",
-- which don't exist, so the dives have to be played by their real names.
--
-- Only ever pass names from this list: an unknown name makes the game stop
-- with "Sequence -1 out of range", which Lua's pcall can't catch.
local pedAnims = {
  "STAND", "STAND2", "STAND_WALK", "WALK", "WALK_STAND", "RUN", "RUN_WALK",
  "BACKUP", "BACKUP_WALK", "STAND_ANTIC", "ANTIC", "ANTIC2", "ANTIC_WALK",
  "WALK_ANTIC", "WALK_LDIVE", "WALK_RDIVE", "ANTIC_LDIVE", "ANTIC_RDIVE",
  "LDIVE_GROUNDL", "RDIVE_GROUNDR", "GROUND_STANDL", "GROUND_STANDL2",
  "GROUND_STANDR", "GROUND_STANDR2",
}
local animLoop = false

local function playAnim(name)
  ped:PlayAnimation(name, animLoop)
  log("ped PlayAnimation('%s', loop=%s)", name, tostring(animLoop))
end

-------------------------------------------------------------------------------
-- Test 2: hide and park the player's car
-------------------------------------------------------------------------------
local function toggleCarVisible()
  local inst = Player.Car.Instance
  inst.Visible = not inst.Visible
  log("car Visible = %s", tostring(inst.Visible))
end

local carDrivable = true
local function toggleCarDrivable()
  carDrivable = not carDrivable
  Player.Car:SetDrivable(carDrivable, 3)
  log("car SetDrivable(%s, 3) called", tostring(carDrivable))
end

-------------------------------------------------------------------------------
-- Test 3: traffic cars and swapping
-------------------------------------------------------------------------------
local nearest = nil -- { index, name, variant, matrix, dist, exists }
local swapArmed = false

local function findNearestTraffic()
  local carPos = carMatrix():GetRow(3)
  local best = nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil then
      local mtx = amb:GetMatrix()
      local d = mtx:GetRow(3):Dist(carPos)
      if best == nil or d < best.dist then
        best = { index = i, amb = amb, matrix = mtx, dist = d }
      end
    end
  end
  if best == nil then
    log("no traffic cars found (NumAmbientVehicles = %d)", AIMAP.NumAmbientVehicles)
    nearest = nil
    return
  end
  local inst = best.amb.Instance
  best.name = inst:GetName()
  best.variant = inst.Variant
  best.exists = VehicleList:Exists(best.name)
  nearest = best
  log("nearest traffic car #%d '%s' (variant %s) %.1f m away; in player car list: %s",
      best.index, tostring(best.name), tostring(best.variant), best.dist, tostring(best.exists))
end

-- After a swap, onUpdate logs a line for each of the next few frames, so the
-- probe log shows how far the game got before any crash.
local framesToTrace = 0
local traceFrame = 0

local function reinitPlayer(basename, matrix)
  local before = Player.Car.CarDamage.Name
  -- Audio fix (docs/research-swap-crash.md): unregister the car's audio from
  -- the 3D sound manager first, or ReInit leaves it pointing at freed memory.
  local active = Player.Car.Audio and Player.Car.Audio:GetActiveAudio()
  if active then
    active:Set3D(true)
    active:Reset()
    log("swap step 0: car audio unregistered")
  end
  log("swap step 1: calling Player:ReInit('%s') (was '%s') at %s",
      tostring(basename), tostring(before), vecStr(carMatrix():GetRow(3)))
  Player:ReInit(basename)
  log("swap step 2: ReInit returned; car now '%s'; ICS at %s, model at %s",
      tostring(Player.Car.CarDamage.Name),
      vecStr(Player.Car:GetICS():GetPosition()), vecStr(carMatrix():GetRow(3)))
  if matrix then
    Player.Car:GetICS():SetMatrix(matrix)
    log("swap step 3: restored matrix; ICS at %s, model at %s",
        vecStr(Player.Car:GetICS():GetPosition()), vecStr(carMatrix():GetRow(3)))
  end
  framesToTrace, traceFrame = 10, 0
end

local function swapToRandomPlayerCar()
  local count = VehicleList.NumVehicles
  local info = VehicleList:GetVehicleInfoByIndex(math.random(0, count - 1))
  log("trying ReInit to player car '%s' (1 of %d)", tostring(info.Basename), count)
  reinitPlayer(info.Basename, carMatrix())
end

local function swapToNearestTraffic()
  if not nearest then log("find a traffic car first") return end
  log("trying ReInit to traffic car '%s'", tostring(nearest.name))
  reinitPlayer(nearest.name, nearest.matrix)
end

-------------------------------------------------------------------------------
-- Test 4: camera change detection
-------------------------------------------------------------------------------
local camNames = {
  "NearCam", "FarCam", "IndCam", "DashCam", "PovCam", "FreeCam",
  "PointCam", "PreCam", "PostCam", "ThrillCam", "XCam", "MPPostCam",
}
local lastCam = nil

local function currentCamName()
  local view = Player.CamView
  for _, n in ipairs(camNames) do
    local cam = Player[n]
    if cam ~= nil and view:IsCurrentCamera(cam) then return n end
  end
  return "other"
end

local function watchCamera()
  local name = currentCamName()
  if name ~= lastCam then
    log("camera changed: %s -> %s (car visible: %s)",
        tostring(lastCam), name, tostring(Player.Car.Instance.Visible))
    lastCam = name
  end
end

-------------------------------------------------------------------------------
-- Test 5: raycast (for on-foot wall collision)
-------------------------------------------------------------------------------
local function raycastAhead()
  local mtx = carMatrix()
  local from = mtx:GetRow(3) + Vector3(0, 1.0, 0)
  -- cast both ways along the car's length; which way is "forward" is part
  -- of what we're checking
  for _, dir in ipairs({ { "+Z", 1.0 }, { "-Z", -1.0 } }) do
    local to = from + mtx:GetRow(2) * (30.0 * dir[2])
    local hit = PHYS:Collide(from, to)
    if hit then
      log("raycast %s: hit at %s, %.1f m away, normal %s",
          dir[1], vecStr(hit.Point), hit.NormalizedDistance * 30.0, vecStr(hit.Normal))
    else
      log("raycast %s: no hit within 30 m", dir[1])
    end
  end
end

-------------------------------------------------------------------------------
-- hooks
-------------------------------------------------------------------------------
local function inGame()
  return Player ~= nil and Player.Car ~= nil and AIMAP ~= nil
end

local function onUpdate()
  if not inGame() then return end
  if framesToTrace > 0 then
    framesToTrace = framesToTrace - 1
    traceFrame = traceFrame + 1
    log("frame %d after swap: update reached; car at %s",
        traceFrame, vecStr(Player.Car:GetICS():GetPosition()))
  end
  if ped then try("ped:Update", ped.Update, ped) end
  try("camera watch", watchCamera)
end

local function onStateBegin()
  lines = {}
  ped, pedName, nearest, lastCam = nil, nil, nil, nil
  carDrivable, swapArmed, framesToTrace = true, false, 0
  writeLogFile("======== Cruise session start " .. os.date("%Y-%m-%d %H:%M:%S") ..
               " city=" .. tostring(MMSTATE.CityName) ..
               " car=" .. tostring(Player and Player.Car and Player.Car.CarDamage.Name))
  log("probe loaded; mm2hook Lua is running in Cruise")
end

local function onStateEnd()
  -- drop our handle; the object stays in keepAlive (see test 1)
  ped = nil
end

local function button(label, fn, enabled)
  if enabled == false then imgui.BeginDisabled(true) end
  if imgui.Button(label) then
    -- logged (and flushed) before running, so a crash still shows the action
    writeLogFile("> clicked: " .. label)
    try(label, fn)
  end
  if enabled == false then imgui.EndDisabled() end
end

local function onRenderUi()
  if not winOpen or not inGame() then return end
  drawWindow, winOpen = imgui.Begin("Modtown probe", true, ImGuiWindowFlags_AlwaysAutoResize)
  if drawWindow then
    imgui.Text("1. Pedestrian" .. (pedName and (": " .. pedName) or ""))
    button("Spawn ped by car", spawnPed, ped == nil)
    imgui.SameLine(); button("Move ped to car", movePedToCarSide, ped ~= nil)
    button("Walk out", function() pedTravel(false) end, ped ~= nil)
    imgui.SameLine(); button("Run out", function() pedTravel(true) end, ped ~= nil)
    imgui.SameLine(); button("Walk to car", function() pedTravelToCar(false) end, ped ~= nil)
    imgui.SameLine(); button("Run to car", function() pedTravelToCar(true) end, ped ~= nil)
    button("Stop", function() ped:Stop() end, ped ~= nil)
    -- No buttons for ped:DiveLeft()/DiveRight(): they request sequences that
    -- don't exist and crash the game with "Sequence -1 out of range".
    imgui.Text("   Play animation (dives: WALK_LDIVE/RDIVE, ANTIC_LDIVE/RDIVE):")
    if imgui.Button(animLoop and "Loop: on" or "Loop: off") then animLoop = not animLoop end
    for i, name in ipairs(pedAnims) do
      if (i - 1) % 6 ~= 0 then imgui.SameLine() end
      button(name, function() playAnim(name) end, ped ~= nil)
    end
    imgui.Separator()

    imgui.Text("2. Player car")
    button("Toggle car visible", toggleCarVisible)
    imgui.SameLine(); button("Toggle car drivable", toggleCarDrivable)
    imgui.Separator()

    imgui.Text("3. Car swap")
    button("Find nearest traffic car", findNearestTraffic)
    -- Swaps now apply the audio fix (see reinitPlayer). Still behind a
    -- switch: the fix passed every automated run, but listen for the new
    -- car's engine sound and report anything odd.
    swapArmed = imgui.Checkbox("Arm swap tests (audio fix applied)", swapArmed)
    button("Swap to random player car", swapToRandomPlayerCar, swapArmed)
    imgui.SameLine(); button("Swap into nearest traffic car", swapToNearestTraffic, swapArmed and nearest ~= nil)
    imgui.Separator()

    imgui.Text("4. Camera: press your change-view key; changes are logged")
    imgui.Text("   current: " .. tostring(lastCam))
    imgui.Separator()

    imgui.Text("5. Collision")
    button("Raycast along car", raycastAhead)
    imgui.Separator()

    imgui.Text("Results (also in mm2.log and modtown_probe.log):")
    for _, l in ipairs(lines) do imgui.Text(l) end
    -- matches the bundled CoreMods: End() only when the window was drawn
    imgui.End()
  end
end

local function drawMenuBar()
  if imgui.BeginMenu("Modtown") then
    if imgui.MenuItem("Probe panel", nil, winOpen) then
      winOpen = not winOpen
    end
    imgui.EndMenu()
  end
end

M.onUpdate = onUpdate
M.onStateBegin = onStateBegin
M.onStateEnd = onStateEnd
M.onRenderUi = onRenderUi
M.drawMenuBar = drawMenuBar

return M
