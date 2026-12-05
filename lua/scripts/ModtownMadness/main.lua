-- Modtown Madness 2: on-foot free roam (first prototype)
--
-- Get out of your car, walk around as a random stock pedestrian, and get
-- back in. Movement uses your existing driving controls; your change-view
-- control toggles third/first person. Tunables live in config.lua.
--
-- Built on what the probe/autotest runs confirmed (docs/lua-api-notes.md):
--   * pedScriptedPed walks/runs with stock animations and follows the ground
--   * Lua writes to Player.Car.CarSim inputs each frame override driving,
--     so holding the brakes parks the car (freezing its physics hangs)
--   * PHYS:Collide raycasts report walls
--   * camera switches can be detected with CamView:IsCurrentCamera

local M = {}

M.info = {
  name = "Modtown Madness 2",
  author = "Modtown Madness 2",
  context = {"cruise"},
}

local cfg = require("scripts/ModtownMadness/config")

-------------------------------------------------------------------------------
-- state
-------------------------------------------------------------------------------
local onFoot = false
local ped = nil            -- the player's pedestrian (one per session)
local pedName = nil
local keepAlive = {}       -- peds are never released: their level instance
                           -- isn't removed when Lua frees them
local heading = 0.0        -- radians; direction the player walks
local pedPos = nil         -- our own copy of the feet position
local moving = nil         -- nil / "walk" / "run" (current movement state)
local firstPerson = false
local savedFreecam = nil
local lastClock = nil

-- Optional virtual input for automated tests: when set, it replaces the
-- player's controls. Fields: throttle, brake, steering (0..1 / -1..1),
-- run (bool). Set through M.api.setVirtualInput.
local virtualInput = nil

local function log(fmt, ...)
  Display("[modtown] " .. string.format(fmt, ...))
end

-------------------------------------------------------------------------------
-- small vector helpers (built by hand to avoid in-place Vector3 methods)
-------------------------------------------------------------------------------
local function v(x, y, z) return Vector3(x, y, z) end

local function forwardFromHeading(h)
  return v(math.sin(h), 0, math.cos(h))
end

local function headingFromVector(d)
  return math.atan(d.x, d.z)
end

local function normalize(a)
  local len = math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
  if len < 1e-6 then return v(0, 0, 1) end
  return v(a.x / len, a.y / len, a.z / len)
end

local function cross(a, b)
  return v(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
end

-- Camera matrix at `pos` looking at `target`. AGE cameras look down -Z, so
-- row 2 points from the target back to the camera.
local function lookAtMatrix(pos, target)
  local back = normalize(pos - target)
  local side = normalize(cross(v(0, 1, 0), back))
  local up = cross(back, side)
  return Matrix34(side.x, side.y, side.z,
                  up.x, up.y, up.z,
                  back.x, back.y, back.z,
                  pos.x, pos.y, pos.z)
end

-------------------------------------------------------------------------------
-- input
-------------------------------------------------------------------------------
local function readInput()
  if virtualInput then return virtualInput end
  return {
    throttle = Input:GetThrottle(),
    brake = Input:GetBrakes(),
    steering = Input:GetSteering(),
    run = Input:GetHandBrake() > 0.5,
  }
end

-------------------------------------------------------------------------------
-- car parking
-------------------------------------------------------------------------------
local function holdCarParked()
  local sim = Player.Car.CarSim
  sim.Throttle, sim.Brake, sim.Handbrake, sim.Steering = 0.0, 1.0, 1.0, 0.0
end

-------------------------------------------------------------------------------
-- camera
-------------------------------------------------------------------------------
local function useFreecam()
  local cam = Player.FreeCam
  if savedFreecam == nil then
    savedFreecam = { speed = cam.Speed, rot = cam.RotationSpeed }
  end
  -- stop the freecam's own fly controls; we place it every frame
  cam.Speed, cam.RotationSpeed = 0, 0
  Player.CamView:SetCam(cam)
end

local function restoreCamera()
  local cam = Player.FreeCam
  if savedFreecam then
    cam.Speed, cam.RotationSpeed = savedFreecam.speed, savedFreecam.rot
  end
  Player.CamView:SetCam(Player.NearCam)
end

local function updateCamera()
  -- The change-view control makes the game switch away from our camera:
  -- treat that as "toggle first/third person" and take the camera back.
  -- (Skipped while the view is blending, so a blend isn't read as a switch.)
  local view = Player.CamView
  if not view.IsTransitioning and not view:IsCurrentCamera(Player.FreeCam) then
    firstPerson = not firstPerson
    log("camera: %s person", firstPerson and "first" or "third")
    useFreecam()
  end

  local fwd = forwardFromHeading(heading)
  local mtx
  if firstPerson then
    local eye = pedPos + v(0, cfg.eyeHeight, 0) + fwd * cfg.eyeForward
    mtx = lookAtMatrix(eye, eye + fwd)
  else
    local target = pedPos + v(0, cfg.camLookHeight, 0)
    local pos = pedPos + v(0, cfg.camHeight, 0) - fwd * cfg.camDistance
    -- pull the camera in if a wall is between it and the pedestrian
    local hit = PHYS:Collide(target, pos)
    if hit then
      pos = target + (pos - target) * math.max(0.1, hit.NormalizedDistance - 0.05)
    end
    mtx = lookAtMatrix(pos, target)
  end
  Player.FreeCam:SetMatrix(mtx)
end

-------------------------------------------------------------------------------
-- pedestrian
-------------------------------------------------------------------------------
local function randomPedName()
  local city = AIMAP.CityData
  local count = city.NumPedTypes
  return city:GetGoodWeatherPedName(math.random(0, count - 1))
end

local function placePed(pos, h)
  heading = h
  pedPos = pos
  ped:SetPosition(pos)
  ped:Stop()
  moving = nil
end

local function blockedByWall(from, dir)
  local origin = from + v(0, cfg.wallCheckHeight, 0)
  local hit = PHYS:Collide(origin, origin + dir * cfg.wallCheckDistance)
  return hit ~= nil
end

local function updateWalking(dt)
  local inp = readInput()
  local steer = inp.steering or 0
  if math.abs(steer) > cfg.inputDeadzone then
    heading = heading - steer * cfg.turnRate * dt
  end

  local fwd = forwardFromHeading(heading)
  local dir = nil
  if (inp.throttle or 0) > cfg.inputDeadzone then
    dir = fwd
  elseif (inp.brake or 0) > cfg.inputDeadzone then
    dir = fwd * -1.0
  end

  if dir and blockedByWall(pedPos, dir) then dir = nil end

  if dir then
    local want = inp.run and "run" or "walk"
    ped:TravelTo(pedPos + dir * cfg.lookAhead, want == "run")
    moving = want
  elseif moving then
    ped:Stop()
    moving = nil
  end

  ped:Update()
  -- GetPosition is the unsnapped position; keep our copy for the camera
  -- and use the matrix (snapped to the ground) for height
  local m = ped:GetMatrix()
  pedPos = m:GetRow(3)
end

-------------------------------------------------------------------------------
-- getting out and in
-------------------------------------------------------------------------------
local function exitCar()
  if onFoot then return false end
  if Player.Car.CarSim.Speed > cfg.maxExitSpeed then
    log("car moving too fast to get out (%.1f m/s)", Player.Car.CarSim.Speed)
    return false
  end
  local mtx = Player.Car.Instance:GetMatrix()
  local carFwd = mtx:GetRow(2) * -1.0 -- cars face -Z
  local spot = mtx:GetRow(3) - mtx:GetRow(0) * cfg.exitSideOffset

  if ped == nil then
    pedName = randomPedName()
    ped = pedScriptedPed()
    ped:Init(pedName)
    table.insert(keepAlive, ped)
    log("on-foot player is a '%s'", pedName)
  end
  ped:SetMatrix(mtx)
  placePed(spot, headingFromVector(carFwd))

  onFoot = true
  firstPerson = false
  useFreecam()
  log("got out at %.1f, %.1f, %.1f", spot.x, spot.y, spot.z)
  return true
end

local function enterCar()
  if not onFoot then return false end
  local carPos = Player.Car.Instance:GetMatrix():GetRow(3)
  local dist = carPos:Dist(pedPos)
  if dist > cfg.enterDistance then
    log("too far from the car to get in (%.1f m)", dist)
    return false
  end
  -- No way to remove a scripted ped from the world yet: move it far
  -- outside the city so it isn't seen. (Progressive: replace with a proper
  -- hide/despawn once mm2hook exposes one.)
  ped:Stop()
  ped:SetPosition(v(9000, -200, 9000))
  ped:Update()
  moving = nil

  onFoot = false
  restoreCamera()
  log("got back in")
  return true
end

-------------------------------------------------------------------------------
-- hooks
-------------------------------------------------------------------------------
local function onUpdate()
  if Player == nil or Player.Car == nil then return end

  local now = os.clock()
  local dt = lastClock and math.min(now - lastClock, 0.1) or (1 / 60)
  lastClock = now

  if ioKeyboard.GetKeyDown(cfg.enterExitKey) then
    if onFoot then enterCar() else exitCar() end
  end

  if onFoot then
    holdCarParked()
    updateWalking(dt)
    updateCamera()
  end
end

local function onStateBegin()
  onFoot, ped, pedName, moving, savedFreecam, lastClock = false, nil, nil, nil, nil, nil
  virtualInput = nil
end

local function onReset()
  if onFoot then
    onFoot = false
    restoreCamera()
  end
end

-------------------------------------------------------------------------------
-- API for other mods and automated tests
-------------------------------------------------------------------------------
M.api = {
  exitCar = exitCar,
  enterCar = enterCar,
  isOnFoot = function() return onFoot end,
  isFirstPerson = function() return firstPerson end,
  getPosition = function() return pedPos end,
  getHeading = function() return heading end,
  getPedName = function() return pedName end,
  setVirtualInput = function(inp) virtualInput = inp end,
}

M.onUpdate = onUpdate
M.onStateBegin = onStateBegin
M.onReset = onReset

return M
