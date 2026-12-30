-- Modtown Madness 2: the mouse camera in cars, and W A S D (feel branch).
--
-- The mouse turns the game's own outside cameras (near, far) round the car.
-- The angle stays where you put it and rides along with the car; after
-- mouseCamBack s without the mouse (less at speed) it eases back behind the
-- car. Parked it never does: only time on the move counts. Driving
-- backwards, "behind" is in front of the car, so it swings round.
--
--   * Dashboard and first person: untouched, the mouse doesn't turn them.
--   * Left click shoots from the car, as F does (mouseClick), in every view.
--   * The gun in the car still shoots the way the car points; with it out the
--     camera keeps within mouseCamGunYaw of that, so the crosshair is in view.
--   * Camera shots (in and out, busted, wasted), looking back with Left Ctrl:
--     other cameras; the angle starts from 0 after them.
--   * The mouse is held (kept inside the window, counted) while you drive,
--     whatever the view, so no click lands beside it: not when paused, in menus, on the full-screen map, with
--     the game steered by mouse, or with another window in front.
--
-- The work is in our hook (mm2hook/modtown.patch): ioMouse.Hold / TotalX /
-- TotalY, camOrbit (the turning, walls, the ground), ioKeyboard.DriveKeys.
-- Without them, or switched off, nothing here does anything.

local C = {}

local cfg, log, D = nil, function() end, {}
local S = nil
local moved = false  -- the keys standing in for W A S D's stock functions are set

local PI = math.pi
local function wrap(a) return (a + PI) % (2 * PI) - PI end
local function clamp(x, a, b) return x < a and a or x > b and b or x end

function C.available() return type(camOrbit) == "table" and type(ioMouse.Hold) == "function" end

function C.reset()
  -- idle: s on the move since the mouse last did something (at first: long ago)
  S = { modes = S and S.modes or {}, yaw = 0, pitch = 0, idle = 1e6, jitter = 0, ease = 0, clicked = false, firing = false, back = false, reverse = false, revFor = 0, returns = 0, inputs = 0 }
  if C.available() then camOrbit.Set(0, 0) end
end

-- deps: bigMap(), gunOut() (in the car, not looking back)
function C.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  S = nil  -- (a new level: its cameras are new too)
  C.reset()
  if C.available() then
    camOrbit.MinElevation, camOrbit.MaxElevation = math.rad(cfg.mouseCamLow or -3), math.rad(cfg.mouseCamHigh or 65)
    camOrbit.Walls = cfg.mouseCamWalls ~= false
  elseif cfg.mouseCam or cfg.wasd then log("mousecam: this hook has none") end
end

-- W A S D drive. What those keys do in the stock game (wide angle, shift
-- up, next checkpoint, dashboard) moves to cfg.wasdMoved's keys: only to one
-- the player's own settings leave free.
local function driveKeys()
  if type(ioKeyboard.DriveKeys) ~= "function" then return end
  local on = cfg.wasd == true
  ioKeyboard.DriveKeys(on)
  if on == moved then return end
  moved = on
  local used = {}
  for id = 0, 33 do used[ioKeyboard.GetBoundKey(id)] = true end
  for _, m in ipairs(cfg.wasdMoved or {}) do
    local free = not used[m[1]]
    ioKeyboard.Alias(m[1], on and free and m[2] or 0)
    if on and not free then log("wasd: key %d has a use of its own, key %d's isn't moved there", m[1], m[2]) end
  end
  log("wasd: %s", on and "on" or "off")
end

-- The game's outside cameras look backwards by themselves after 2 s in
-- reverse (ReverseMode 1). Under a camera you turn yourself that would swing
-- the view away from where you put it, so it is off while this one is on.
local function stockReverse(on)
  for _, n in ipairs({ "NearCam", "FarCam", "IndCam" }) do
    local c = Player[n]
    if on then
      if S.modes[n] then c.ReverseMode, S.modes[n] = S.modes[n], nil end
    elseif c.ReverseMode ~= 0 then S.modes[n] = c.ReverseMode; c.ReverseMode = 0 end
  end
end

-- every frame, whatever state you're in. driving: in the car, in control;
-- foot: the mouse is wanted on foot (footcam.lua)
function C.update(dt, driving, foot)
  if not S then return end
  S.clicked, S.firing = false, false
  driveKeys()
  if not C.available() then return end
  local mine = cfg.mouseCam == true and ioKeyboard.Device ~= 0
  stockReverse(not mine or cfg.mouseCamReverse == false)
  if not mine then S.yaw, S.pitch, S.x, S.n = 0, 0, nil, nil; camOrbit.Set(0, 0); ioMouse.Hold(foot == true); return end
  local up = camOrbit.Active
  local held = driving and not D.bigMap()
  local on = held and up
  ioMouse.Hold(held or foot == true)
  -- (held already when you got in: only a new press counts)
  if held and ioMouse.Held then
    local n = ioMouse.GetButtonPressCount(0)
    if S.n and n ~= S.n then S.clicked, S.press = C.clicks(), true end
    S.press = S.press and ioMouse.GetHeldButton(0)
    S.firing = S.press and C.clicks()
    S.n = n
  else
    S.n, S.press = nil, false
  end

  local dx, dy = 0, 0
  if on then
    local x, y = ioMouse.TotalX, ioMouse.TotalY
    if S.x then dx, dy = x - S.x, y - S.y end
    S.x, S.y = x, y
  else
    S.x = nil
  end

  if not up then
    -- another camera has the picture: from 0 when this one comes back
    if S.yaw ~= 0 or S.pitch ~= 0 then S.yaw, S.pitch = 0, 0 end
    S.idle, S.ease, S.back = 1e6, 0, false
    camOrbit.Set(0, 0)
    return
  end

  -- (a mouse on a desk that shakes counts one now and then: that turns the
  -- camera a hair, but doesn't keep it from going back)
  S.jitter = math.max(0, S.jitter - dt * 20) + math.abs(dx) + math.abs(dy)
  local speed, along = 0, 0
  local ics = Player.Car:GetICS()
  local vel, b = ics.Velocity, ics:GetMatrix():GetRow(2)
  speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
  along = -(vel.x * b.x + vel.z * b.z)  -- m/s forwards
  local moving = speed > (cfg.mouseCamParked or 1.0)

  -- backwards for a moment (not a slide or a bump): look that way
  local want = cfg.mouseCamReverse ~= false and along < -(cfg.mouseCamRevSpeed or 1.5)
  if want == S.reverse or (S.reverse and along < (cfg.mouseCamRevSpeed or 1.5)) then S.revFor = 0
  else
    S.revFor = S.revFor + dt
    if S.revFor > (cfg.mouseCamRevAfter or 0.4) then S.reverse, S.revFor = want, 0 end
  end
  local gun = driving and D.gunOut()
  local home = S.reverse and not gun and PI or 0

  if (dx ~= 0 or dy ~= 0) then
    local k = math.rad(cfg.mouseCamSpeed or 0.12)
    S.yaw = wrap(S.yaw + dx * k)
    S.pitch = S.pitch + dy * k * (cfg.mouseCamInvertY and -1 or 1)
    if S.jitter > 4 then S.idle, S.ease, S.back = 0, 0, false; S.inputs = S.inputs + 1 end
  elseif moving then S.idle = S.idle + dt end
  -- (not further than the camera really goes, or the way back starts late)
  local e = camOrbit.Elevation
  S.pitch = clamp(S.pitch, math.min(0, math.rad(cfg.mouseCamLow or -3) - e), math.max(0, math.rad(cfg.mouseCamHigh or 65) - e))

  local fast = clamp(speed / (cfg.mouseCamFast or 30), 0, 1)
  local slow, quick = cfg.mouseCamBack or 2.0, cfg.mouseCamBackFast or 1.0
  S.delay = slow + (quick - slow) * fast
  -- (stopped with it on its way: it ends behind or in front, whichever is
  -- nearer, and isn't left standing askew)
  local ending = S.back and not moving
  if ending and not gun then home = math.abs(S.yaw) > PI / 2 and PI or 0 end
  local off = wrap(S.yaw - home)
  local away = math.abs(off) > 0.002 or math.abs(S.pitch) > 0.002
  local go = moving and S.idle >= S.delay or not driving or ending
  if go and away then
    if not S.back then S.back, S.ease = true, 0; S.returns = S.returns + 1 end
    -- starts gently, slows down towards the end
    S.ease = math.min(1, S.ease + dt / 0.5)
    local rate = (cfg.mouseCamRate or 2.5) * (1 + fast) * S.ease * (driving and 1 or 2)
    local k = 1 - math.exp(-rate * dt)
    local least = 0.05 * dt  -- (so that it gets there)
    local function ease(x) local s = math.max(math.abs(x) * k, least); return math.abs(x) <= s and 0 or x - (x > 0 and s or -s) end
    S.yaw, S.pitch = wrap(home + ease(off)), ease(S.pitch)
  else
    S.back, S.ease = false, 0
  end

  -- the gun out: the way it shoots stays in the picture
  if gun then
    local most = math.rad(cfg.mouseCamGunYaw or 25)
    if math.abs(S.yaw) > most then
      local to = S.yaw > 0 and most or -most
      S.yaw = to + (S.yaw - to) * math.exp(-10 * dt)
    end
  end
  camOrbit.Set(S.yaw, S.pitch)
end

-- left click in the car: pressed just now, held (gun.lua takes them as F)
function C.clicks() return C.available() and cfg.mouseCam == true and cfg.mouseClick ~= false end
function C.clicked() return S ~= nil and S.clicked end
function C.firing() return S ~= nil and S.firing == true end

-- tests
function C.state() return S end

return C
