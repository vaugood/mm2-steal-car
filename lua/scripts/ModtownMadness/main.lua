-- Modtown Madness 2: on-foot free roam (first prototype)
--
-- Get out of your car, walk around as a random stock pedestrian, and get
-- back in, or take over a traffic car. Movement uses your existing driving
-- controls; your change-view control toggles third/first person. Cars can
-- knock you down; dive out of the way with Left Ctrl, jump with Left Shift.
-- Stealing a car makes you wanted by the police. Tunables live in
-- config.lua. Jumping and outfit variety need the modtown mm2hook build
-- (vendor patch in mm2hook/); on a stock hook they switch themselves off.
--
-- Built on what the probe/autotest runs confirmed (docs/lua-api-notes.md):
--   * pedScriptedPed walks/runs with stock animations and follows the ground
--   * Car:SetDrivable(false, 3) parks the car against real key presses
--   * PHYS:Collide raycasts report walls (not cars: those are checked
--     against their body boxes, see "cars are solid")
--   * camera switches can be detected with CamView:IsCurrentCamera
--   * Player:ReInit can rebuild the player car as a traffic model, given the
--     audio fix and tuning from tools/make-traffic-tuning.ps1; clearing a
--     traffic car's instance Flags hides it and turns off its collisions

local M = {}
local cfg = require("scripts/ModtownMadness/config")

-- The modes it runs in come from config.lua modesEnabled (modes.lua: only
-- Cruise by default; never multiplayer)
M.info = {
  name = "Modtown Madness 2",
  author = "Modtown Madness 2",
  context = require("scripts/ModtownMadness/modes").contexts(cfg),
}

local reactions = require("scripts/ModtownMadness/reactions")
local peddodge = require("scripts/ModtownMadness/peddodge")
local copsight = require("scripts/ModtownMadness/copsight")
local copblock = require("scripts/ModtownMadness/copblock")
local carjack = require("scripts/ModtownMadness/carjack")
local siren = require("scripts/ModtownMadness/siren")
local world = require("scripts/ModtownMadness/world")
local jobs = require("scripts/ModtownMadness/jobs") -- car-theft orders (car-jobs)
local W = require("scripts/ModtownMadness/wanted") -- the wanted level, crimes, the cops' chase (main-split)
-- progress kept between game sessions, and paying the cops off with it
-- (save-progress; fields of M, not locals: main.lua was at Lua's 200-local limit)
M.persist = require("scripts/ModtownMadness/persist")
M.payoff = require("scripts/ModtownMadness/payoff")
M.shop = require("scripts/ModtownMadness/shop") -- repairs, cars for sale, resprays at the garages (garage-shop)
M.hudline = require("scripts/ModtownMadness/hudline") -- HUD line 1 shared out: kinds, a queue (play-fixes)
-- the fixed camera shot over getting in and out (enter-camera; a field of M:
-- this file was at Lua's 200-local limit)
M.entrycam = require("scripts/ModtownMadness/entrycam")
M.footturn = require("scripts/ModtownMadness/footturn") -- turning on foot: ramp and rates (foot-feel)
M.shoveguard = require("scripts/ModtownMadness/shoveguard") -- chasing cops stop short of the car you left (play-fixes-8)
M.footwall = require("scripts/ModtownMadness/footwall") -- walls on foot: sliding, the camera off walls (play-fixes-5)
M.footcop = require("scripts/ModtownMadness/footcop") -- an officer gets out and runs after you (foot-cops)
M.gun = require("scripts/ModtownMadness/gun") -- shooting from the car (shooting)
M.mousecam = require("scripts/ModtownMadness/mousecam") -- the mouse turns the camera in the car; W A S D (feel)
M.drivefeel = require("scripts/ModtownMadness/drivefeel") -- GTA-style driving (feel)
M.footcam = require("scripts/ModtownMadness/footcam") -- the mouse on foot: the camera, running by it, aiming (feel)
M.footgun = require("scripts/ModtownMadness/footgun") -- shooting on foot, with gun.lua (foot-gun)
M.jackanim = require("scripts/ModtownMadness/jackanim") -- the moves of a carjack (carjack-anim)
M.doors = require("scripts/ModtownMadness/doors") -- car doors that open (car-doors)
M.aimarm = require("scripts/ModtownMadness/aimarm") -- the arm held out and the pistol (aim-arm)
M.copguns = require("scripts/ModtownMadness/copguns") -- cops shoot back at high stars (shooting)
M.quarry = require("scripts/ModtownMadness/quarry") -- a car that runs from you (police-work)
M.stunts = require("scripts/ModtownMadness/stunts") -- cash for jumps and near misses (stunts)
M.pickups = require("scripts/ModtownMadness/pickups") -- hidden packages, first-aid kits (pickups)
M.upgrades = require("scripts/ModtownMadness/upgrades") -- nitro, a tougher body, a vest (gta-money)
M.perks = require("scripts/ModtownMadness/perks") -- what finished jobs leave you with (gta-money)
M.boom = require("scripts/ModtownMadness/boom") -- burning cars, shot panic, bailing out (gta-boom)
M.places = require("scripts/ModtownMadness/places") -- floating markers, map triangles (gta-home)
M.home = require("scripts/ModtownMadness/home") -- home, the car you keep, who you are (gta-home)
M.store = require("scripts/ModtownMadness/store") -- a shop you walk into (store)
M.streetlife = require("scripts/ModtownMadness/streetlife") -- things that happen without you (gta-street)
M.rampage = require("scripts/ModtownMadness/rampage") -- skittles and demolition against a clock (gta-rampage)
M.chatter = require("scripts/ModtownMadness/chatter") -- district names, news, remarks (gta-street)
M.contacts = require("scripts/ModtownMadness/contacts") -- who the missions come from, passengers' words (gta-contacts)
M.leftcars = require("scripts/ModtownMadness/leftcars")  -- cars you left go off the lane (play-test 31)
M.chasefix = require("scripts/ModtownMadness/chasefix") -- still by displacement, bust grace after a reset (chase-fixes)
M.citylife = require("scripts/ModtownMadness/citylife") -- traffic and people round you on foot, not round the car (gta-city)
M.screen = require("scripts/ModtownMadness/screen") -- drawing on the screen: block letters, boxes (gta-hud)
M.hudbar = require("scripts/ModtownMadness/hudbar") -- cash, stars, health, where the cops are (gta-hud)
M.outcome = require("scripts/ModtownMadness/outcome") -- BUSTED / WASTED: the scene, the bill, a fairer arrest (gta-hud)
M.heat = require("scripts/ModtownMadness/heat") -- how the escape goes, changing cars, star tiers, roadblocks (gta-heat)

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
local savedCamera = nil     -- the orbit camera's own settings
local lastClock = nil
local action = nil         -- a dive or knock-down in progress (see startDive)
local air = nil            -- a jump in progress (see startJump)
local health = cfg.maxHealth
local wasted = false
local parked = {}          -- cars left behind, oldest first (see "cars left behind")
local parkedPool = {}      -- hidden ones waiting for reuse
local playerBasename = nil -- model the player car was last rebuilt as
local respawn = nil        -- busted / wasted, waiting to respawn (see startRespawn)
local homeCar = nil        -- the car basename the game started with
local lastRespawn = nil    -- description of the last respawn (for tests)
local jack = nil           -- a carjack in progress (see startJack)
local copStolen = {}       -- cop index -> record: police cars you took (see "stealing police cars");
                           -- out of the chase and out of the world for good (until a respawn)

-- Optional virtual input for automated tests: when set, it replaces the
-- player's controls. Fields: throttle, brake, steering (0..1 / -1..1),
-- run (bool). Set through M.api.setVirtualInput.
local virtualInput = nil
local cameraOverride = false -- tests: leave the camera alone
-- E presses the mod saw, and what came of them (tests: api.inputStats)
local eStats = { presses = 0, handled = 0, ignored = {} }
local lastEnterChoice = nil -- tests: the last E on foot: { target, cands, refused, ownDist }

local function log(fmt, ...)
  Display("[modtown] " .. string.format(fmt, ...))
end

-- A message on the game's own HUD, like its race messages. (It blanks the
-- HUD's second line, where the wanted stars are: put them back.)
-- Every message of the mod goes through hudline.lua, which shares line 1
-- out (`kind` "event" / "info" / "hint", `key` its source: see there);
-- M.showLine1 is what puts one up.
local function hudMessage(text, seconds, kind, key, now)
  if M.hudline.post(text, seconds, kind, key, now) then return end
  M.showLine1(text, seconds)
end
-- line 2 put back at once: the stars, or without them the jobs' line (it
-- waited up to carJobLineRefresh s: play-test 31)
M.line2Back = function()
  W.refreshStarsHud()
  if W.wanted() == 0 and not M.outcome.scene() then jobs.putLine() end
end
M.showLine1 = function(text, seconds, pos)
  local hud = Player and Player.HUD
  if hud then hud:SetMessage(M.outcome.covers(text) and "" or text, seconds or 2.0, pos or 0) end
  M.line2Back()
  -- (tests: api.watchHud; without hudline's padding for the HUD map)
  if M.hudWatch and text ~= "" then pcall(M.hudWatch, (text:gsub("%s+$", "")), seconds) end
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
-- The pedals as pressed. mmInput::GetThrottle / GetBrakes swap the two while
-- the game's auto-reverse has the pedals swapped (mmInput+0x1D4, set by
-- mmGame::UpdateSteeringBrakes when the car shifts into reverse). That
-- update only runs while the car is driven, so a car parked in reverse (got
-- out, or busted, while backing up) leaves them swapped: on foot UP walked
-- backwards, through any number of respawns, until you drove forwards
-- again (bust_reverse). GetThrottleVal is the unswapped throttle (GetThrottle
-- = swapped ? GetBrakesVal : GetThrottleVal; the hook binds GetBrakesVal to a
-- wrong address, 0x52DA0, so it can't be called): when it differs from
-- GetThrottle the pedals are swapped and GetThrottle is the real brake.
-- (When they're equal, both pedals read the same either way.)
local function readInput()
  if virtualInput then return virtualInput end
  local throttle, brake = Input:GetThrottle(), Input:GetBrakes()
  if onFoot and cfg.footRawPedals ~= false then  -- (see above)
    local ok, raw = pcall(function() return Input:GetThrottleVal() end)
    if ok and type(raw) == "number" and raw ~= throttle then throttle, brake = raw, throttle end
  end
  return {
    throttle = throttle,
    brake = brake,
    steering = Input:GetSteering(),
    run = Input:GetHandBrake() > 0.5,
  }
end

-- Key presses (E, jump, dive). The game polls the keyboard once a frame
-- with DirectInput's GetDeviceState (ioKeyboard::Update), a snapshot of
-- which keys are down, and that state only moves on while the game thread
-- pumps its window messages, between frames. So a press whose key-down and
-- key-up both arrive during one long frame (a hitch, or a low frame rate)
-- never shows up in GetKey or GetKeyDown: e_hammer to=20_slow, 0 of 20 taps
-- seen at 4 fps. Lua has no event-based key input to fall back on
-- (docs/lua-api-notes.md, "Input"). What the mod can do:
--   * with a hook that counts key-down messages (ioKeyboard.GetKeyPressCount,
--     in the modtown hook), use that: it sees every press;
--   * otherwise make its own edge from GetKey, sampled every frame whatever
--     state we're in (respawning, in the air, knocked down), so a held key
--     never repeats and a press isn't lost to a frame the mod skipped.
local KEYS = { "enterExitKey", "jumpKey", "diveKey", "sirenKey", "gunKey", "gunBackKey", "nitroKey", "hopKey" }
local keyHeld, keyCount, keyPress = {}, {}, {}
local pressCount = nil      -- ioKeyboard.GetKeyPressCount if the hook has it
local function sampleKeys()
  local done = {}  -- (one key for two things, Left Ctrl: read twice, its press was lost)
  for _, name in ipairs(KEYS) do
    local k = cfg[name]
    if k ~= nil and not done[k] then  -- (a key set to nil in config.lua: off)
      done[k] = true
      local down = ioKeyboard.GetKey(k)
      local pressed = down and not keyHeld[k]
      if pressCount then
        local ok, n = pcall(pressCount, k)
        if ok and type(n) == "number" then
          pressed = keyCount[k] ~= nil and n ~= keyCount[k]
          keyCount[k] = n
        end
      end
      keyPress[k] = pressed and keyHeld[k] ~= nil  -- nothing on the first frame
      keyHeld[k] = down
    end
  end
end
local function keyPressed(name) return cfg[name] ~= nil and keyPress[cfg[name]] == true end

-------------------------------------------------------------------------------
-- car parking
-------------------------------------------------------------------------------
-- The game feeds the keyboard to the player car every frame, even while
-- we're on foot (writing its inputs from Lua is too late: physics has
-- already run). SetDrivable(false, 3) cuts the car off from the controls
-- and puts it in neutral; tested with real key presses, the car stays put
-- and drives normally again after SetDrivable(true, 3). In that mode the
-- game's vehCar::PreUpdate sets Brake = 1 (all four wheels) every frame,
-- which holds it even on SF's steepest hills (parked_hill).
local function parkCar(parked)
  Player.Car:SetDrivable(not parked, 3)
end

-------------------------------------------------------------------------------
-- camera
-------------------------------------------------------------------------------
-- The on-foot camera is the game's orbit camera (XCam, a camPolarCS): it
-- circles its Target at Distance, raised by Height and Incline, at a world
-- Azimuth. Writing Target each frame centres it on the pedestrian. (The free
-- camera can't be used: it never goes lower than 10 m above the ground.)
local CAM_SETTINGS = { "Height", "Distance", "Incline", "Azimuth", "AzimuthLock" }

-- The camera keeps a *pointer* to its target (camAppCS::Target is a
-- Matrix34*, bound with addVariableRef): `cam.Target = Matrix34(...)` points
-- it into that Lua userdata, which is freed once Lua collects it, and the
-- camera reads freed memory from then on. So the camera gets one matrix the
-- mod owns for good (camTarget, never released), moved in place.
local camTarget = nil
local savedTarget = nil     -- the orbit camera's own target, put back on exit
local unsafeCamTarget = false -- tests only: the old way, a fresh matrix each frame

local function aimCamera(cam, pos)
  if unsafeCamTarget then
    cam.Target = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, pos.x, pos.y, pos.z)
    return
  end
  if camTarget == nil then
    camTarget = Matrix34()  -- identity
    table.insert(keepAlive, camTarget)
  end
  camTarget.m30, camTarget.m31, camTarget.m32 = pos.x, pos.y, pos.z
  cam.Target = camTarget  -- the same pointer every frame (cheap; survives a reset)
end

local function useOnFootCamera()
  if M.gun then M.gun.stopLooking() end
  local cam = Player.XCam
  if savedCamera == nil then
    savedCamera = {}
    for _, k in ipairs(CAM_SETTINGS) do savedCamera[k] = cam[k] end
  end
  if savedTarget == nil then
    local ok, t = pcall(function() return cam.Target end)
    savedTarget = (ok and t) or false
  end
  cam.AzimuthLock = true
  Player.CamView:SetCam(cam)
end

local function restoreCamera()
  local cam = Player.XCam
  if savedCamera then
    for _, k in ipairs(CAM_SETTINGS) do cam[k] = savedCamera[k] end
  end
  if savedTarget then pcall(function() cam.Target = savedTarget end) end
  Player.CamView:SetCam(Player.NearCam)
end

local function updateCamera()
  -- The change-view control makes the game switch away from our camera:
  -- treat that as "toggle first/third person" and take the camera back.
  -- At once: the game's blend goes to the car's camera, up to 1 s of your
  -- parked car (carjack-anim). Nothing else blends while you're on foot.
  local view = Player.CamView
  local cam = Player.XCam
  if not view:IsCurrentCamera(cam) then
    -- (not the change-view key: the hook's water handler put the car's
    -- camera back a few seconds after the car you left dipped, play-fixes-5)
    local dip = cfg.waterCamKeep ~= false and world.sinceDip()
    if dip and dip < (cfg.waterCamKeepTime or 8.0) then
      log("camera: taken back from the game's water handler (%.1f s after the car's dip)", dip)
    else
      firstPerson = not firstPerson
      log("camera: %s person", firstPerson and "first" or "third")
    end
    useOnFootCamera()
  end

  if M.footcam.on() then  -- (feel: the mouse's camera)
    local eye, look, yaw, down = M.footcam.camera(pedPos, M.footDt or 0)
    -- (given by a point ahead of it: the orbit camera won't come nearer to its target than 0.5 m)
    local lead = 1.5
    local cd = math.cos(down)
    aimCamera(cam, eye + v(math.sin(yaw) * cd * lead, -math.sin(down) * lead, math.cos(yaw) * cd * lead))
    cam.Azimuth, cam.Distance, cam.Height, cam.Incline = yaw + math.pi, lead, 0, down
    M.orbitAim = { target = look, cam = eye, down = down }
    return
  end

  local fwd = forwardFromHeading(heading)
  local target, dist, height, incline
  local az = heading + math.pi  -- behind us
  if firstPerson then
    -- orbit a point just ahead of the eyes from behind, so the camera sits
    -- at the eyes looking forward
    local lead = 1.0
    target = pedPos + v(0, cfg.eyeHeight, 0) + fwd * (cfg.eyeForward + lead)
    dist, height, incline = lead, 0.0, 0.0
  else
    target = pedPos + v(0, cfg.camLookHeight, 0)
    local aside = M.footgun.shoulder(target, M.footDt or 0)  -- (the gun out: you're not in front of the crosshair)
    if aside then target = target + aside end
    dist, height, incline = cfg.camDistance, cfg.camHeight - cfg.camLookHeight, 0.0
    if M.footwall.camOn() then
      -- (play-fixes-5) three pull-in rays, kept off walls: footwall.lua
      local c, look, inc = M.footwall.camera(target, fwd, dist, height, M.footDt)
      target = look
      local dx, dz = c.x - target.x, c.z - target.z
      dist, height = math.sqrt(dx * dx + dz * dz), c.y - target.y
      if dist > 0.05 then az = math.atan(dx, dz) end
      if inc and inc > 0 then
        -- (cam-polish) looking down: the same spot, pitched by the incline
        incline = inc
        local flatDist = dist
        dist = flatDist / math.cos(inc)
        height = height - dist * math.sin(inc)
      end
    else
      -- pull the camera in if a wall is between it and the pedestrian
      local hit = PHYS:Collide(target, target + v(0, height, 0) - fwd * dist)
      if hit then dist = dist * math.max(0.1, hit.NormalizedDistance - 0.05) end
    end
  end
  aimCamera(cam, target)
  cam.Azimuth = az
  cam.Distance, cam.Height, cam.Incline = dist, height, incline
  -- where it is (the exit shot's blend eases to it: entrycam.lua)
  local o = M.orbitAim or {}
  M.orbitAim = o
  local flatDist = dist * math.cos(incline)
  o.down = nil
  o.target, o.cam = target, target + v(math.sin(az) * flatDist, height + dist * math.sin(incline), math.cos(az) * flatDist)
end
-------------------------------------------------------------------------------
-- pedestrian
-------------------------------------------------------------------------------
local function randomPedName()
  local city = AIMAP.CityData
  local count = city.NumPedTypes
  return city:GetGoodWeatherPedName(math.random(0, count - 1))
end

-- Properties added by the modtown mm2hook build; nil on a stock hook, so
-- features that need them switch themselves off.
local function pedProp(p, name)
  local ok, val = pcall(function() return p[name] end)
  if ok then return val end
  return nil
end

local function canJump()
  return ped ~= nil and pedProp(ped, "SnapToGround") ~= nil
end

local hiddenSpot = v(9000, -200, 9000)

-- Ground snap. The hook's pedScriptedPed::SetPosition snaps the body to the
-- ground with a probe it builds by hand (lvlSegment without Set(): its
-- InvLength stays 0), and the city collision turns that into a probe of
-- infinite radius: it gathers every polygon of the rooms around the ped.
-- Where one city primitive is bigger than its 256-polygon buffer (sf: the
-- paved apron around (-427, 1120)) that overflows ("Primitive too large")
-- and corrupts memory; the renderer crashes a moment later at vglBegin
-- (docs/lua-api-notes.md, "Ped ground snap"). It doesn't matter how the ped
-- gets there: walking, getting out of a car, a respawn or a teleport. The
-- modtown hook's snapfix build (DLL MD5 213518b4...) fixes the probe, so by
-- default (cfg.ownGroundSnap false) the hook snaps. With ownGroundSnap on
-- (for modtown builds before the fix) the hook's snap stays off and the mod
-- snaps the feet itself with an ordinary short PHYS:Collide (the same 5 m
-- up / 10 m down the hook used). On the stock hook there's no way to turn
-- it off.
local function ownSnap()
  return cfg.ownGroundSnap and ped ~= nil and pedProp(ped, "SnapToGround") ~= nil
end

-- the hook's own snap: only used when we don't snap ourselves (turning it
-- on runs the bad probe at once, so never do that while we snap)
local function hookSnap(on)
  if M.footwall.room then on = false end  -- (in the store: no ground to find there)
  if ped == nil or ownSnap() or pedProp(ped, "SnapToGround") == nil then return end
  if ped.SnapToGround ~= on then ped.SnapToGround = on end
end

-- puts the ped's feet at `pos`, on the ground below it (or keeps its
-- current height where there's none, as the hook did)
local function setPedPos(pos)
  if not ownSnap() or M.footwall.room then ped:SetPosition(pos); return end
  local hit = PHYS:Collide(pos + v(0, cfg.groundSnapAbove, 0), pos - v(0, cfg.groundSnapBelow, 0))
  local y = hit and hit.Point.y or ped:GetMatrix():GetRow(3).y
  ped:SetPosition(v(pos.x, y, pos.z))
end

-- A stock pedestrian: `name` in outfit (variant) `variant`, else who you are
-- (home.lua; with newPedEachExit nobody in particular), else a random one.
-- Peds are cached by name: their level instance can't be removed, so
-- unused ones wait out of sight.
local pedCache = {}
local function pickPed(name, variant)
  if not name and not cfg.newPedEachExit then name, variant = M.home.look() end
  name = name or randomPedName()
  local p = pedCache[name]
  if p == nil then
    p = pedScriptedPed()
    p:Init(name)
    pedCache[name] = p
    table.insert(keepAlive, p)
  end
  if ped ~= nil and ped ~= p then ped:SetPosition(hiddenSpot) end
  ped, pedName = p, name
  -- a new ped starts with the hook's snap on; switching it off is safe
  -- (it only places the body), switching it on probes at once
  if ownSnap() and p.SnapToGround then p.SnapToGround = false end
  local count = pedProp(p, "VariantCount")
  if count and count > 1 then p.Variant = variant and variant < count and variant or math.random(0, count - 1) end
  if not cfg.newPedEachExit then M.home.keepLook(name, pedProp(p, "Variant")) end
  log("on-foot player is a '%s' (outfit %s of %s)", name,
      tostring(pedProp(p, "Variant")), tostring(count or "?"))
end

local function placePed(pos, h, keepCamera)
  heading = h
  M.bodyTo = nil
  if not keepCamera then M.footcam.place(h) end
  pedPos = pos
  setPedPos(pos)
  -- (feel: facing it at once; the first step would turn the body in one frame)
  if M.footcam.on() and not keepCamera then ped:SetMatrix(lookAtMatrix(pos, pos + forwardFromHeading(h))) end
  ped:Stop()
  moving = nil
  M.footwall.reset()  -- (the camera doesn't ease out from where it was)
end

local function blockedByWall(from, dir)
  local origin = from + v(0, cfg.wallCheckHeight, 0)
  local hit = PHYS:Collide(origin, origin + dir * cfg.wallCheckDistance)
  return hit ~= nil
end

-------------------------------------------------------------------------------
-- cars are solid
-------------------------------------------------------------------------------
-- The wall ray (PHYS:Collide) doesn't see cars, so the pedestrian checks
-- itself against each nearby car's body box: a walk into a car is turned
-- along its side (or stops, head on), and anything that still ends up
-- inside a box (a jump, a dive, a slow car rolling into us) is pushed back
-- out through the nearest side. Cars faster than hitMinSpeed aren't solid
-- here: they knock you down instead (checkCarHits).

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- A vehCar's speed in m/s, from its physics velocity. (vehCarSim.Speed in
-- Lua is mph: the hook binds GetSpeedMPH.)
local function carSpeed(car)
  local vel = car:GetICS().Velocity
  return math.sqrt(dot(vel, vel))
end

-- The same along the car's facing (-Z in its matrix `m`), m/s; negative
-- while it backs up.
local function carForwardSpeed(car, m)
  return -dot(car:GetICS().Velocity, m:GetRow(2))
end

-- The traffic within 70 m of `pos`, as indices: a list kept from frame to
-- frame with an eighth of all traffic checked again each frame (going through
-- all ~300 cars took 1 ms and 40 kB of garbage, two or three times a frame).
-- 70 m: the 25 m asked for at most, plus what a fast car and you move in
-- those 8 frames. All traffic again when `pos` isn't where the list was
-- looked up last, or it wasn't in the last frame. nil: not for this radius.
function M.nearTraffic(pos, radius)
  if radius > 25 or cfg.nearTrafficList == false then return nil end
  local frame, n, L = M.frameN or 0, AIMAP.NumAmbientVehicles, M.nearList
  local same = L and L.n == n and math.abs(L.x - pos.x) < 3 and math.abs(L.z - pos.z) < 3
  if same and L.frame == frame then return L end
  local first, last, keep = 0, n - 1, {}
  if same and L.frame == frame - 1 then
    first = L.next < n and L.next or 0
    last = math.min(n - 1, first + math.floor(n / 8))
    for _, i in ipairs(L) do if i < first or i > last then keep[#keep + 1] = i end end
  end
  for i = first, last do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb:GetMatrix():GetRow(3):Dist(pos) < 70 then keep[#keep + 1] = i end
  end
  keep.n, keep.frame, keep.next, keep.x, keep.z = n, frame, last + 1, pos.x, pos.z
  M.nearList = keep
  return keep
end

-- Calls fn(key, matrix, speed, front, back, side) for each car near `pos`
-- (traffic and police). speed is m/s along the car's facing (-Z);
-- front/back/side are the car's half-sizes.
-- `only`: just these traffic indices (footcop.lua keeps a list: going
-- through them all costs about 1 ms).
local function forEachCarNear(pos, radius, fn, only)
  only = only or M.nearTraffic(pos, radius)
  for k = 0, (only and #only or AIMAP.NumAmbientVehicles) - 1 do
    local i = only and only[k + 1] or k
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then  -- skip hidden ones
      local m = amb:GetMatrix()
      -- (play-fixes-7) and the game's parked pool (room 0: not drawn, frozen)
      if m:GetRow(3):Dist(pos) < radius and reactions.live(amb) then
        fn("traffic #" .. i, m, reactions.speedOf(i, amb), amb.FrontBumperDistance, amb.BackBumperDistance,
           math.max(amb.LSideDistance, amb.RSideDistance))
      end
    end
  end
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    local car = cop and cop.Car
    if car ~= nil and not copStolen[i] then  -- (a stolen one is out of the world)
      local m = car.Instance:GetMatrix()
      if m:GetRow(3):Dist(pos) < radius then fn("police #" .. i, m, carForwardSpeed(car, m), 2.4, 2.4, 1.0) end
    end
  end
  for n = 0, 2 do
    local q  -- (the car that runs from you: police-work; a runaway and the police car after it: gta-street)
    if n == 0 then q = M.quarry.car() else q = M.streetlife.car(n) end
    if q then
      local m, s = q.Instance:GetMatrix(), q.CarSim.Size
      if m:GetRow(3):Dist(pos) < radius then fn(n == 0 and "quarry" or "street #" .. n, m, carForwardSpeed(q, m), s.z / 2, s.z / 2, s.x / 2) end
    end
  end
end

-- Calls fn(matrix, front, back, side) for each car the pedestrian bumps
-- into near `pos`: the player's own (parked) car, the cars left behind, and
-- slow traffic and police.
local function forEachSolidCar(pos, fn)
  if not cfg.carsSolid then return end
  local function sized(m, size)  -- full width, height, length
    if m:GetRow(3):Dist(pos) < cfg.carBlockScan then fn(m, size.z / 2, size.z / 2, size.x / 2) end
  end
  sized(Player.Car.Instance:GetMatrix(), Player.Car.CarSim.Size)
  for _, e in ipairs(parked) do sized(e.car:GetICS():GetMatrix(), e.car.CarSim.Size) end
  forEachCarNear(pos, cfg.carBlockScan, function(_, m, speed, front, back, side)
    if math.abs(speed) < cfg.hitMinSpeed then fn(m, front, back, side) end
  end)
end

local function flatUnit(a)
  local len = math.sqrt(a.x * a.x + a.z * a.z)
  if len < 1e-6 then return v(0, 0, 1) end
  return v(a.x / len, 0, a.z / len)
end

-- Horizontal distance from `pos` to a car's body box (negative: that deep
-- inside) and the outward direction there. nil when `pos` is far above or
-- below the car. Cars face -Z: the box reaches `front` along -Z.
local function carContact(pos, m, front, back, side)
  local d = pos - m:GetRow(3)
  if math.abs(d.y) > cfg.carBlockHeight then return nil end
  local ax, az = flatUnit(m:GetRow(0)), flatUnit(m:GetRow(2))
  local lx, lz = d.x * ax.x + d.z * ax.z, d.x * az.x + d.z * az.z
  local ex = lx - math.max(-side, math.min(side, lx))
  local ez = lz - math.max(-front, math.min(back, lz))
  local dist = math.sqrt(ex * ex + ez * ez)
  if dist > 1e-4 then return dist, (ax * ex + az * ez) * (1 / dist) end
  -- inside: out through the nearest side
  local depth, n = side - lx, ax
  if side + lx < depth then depth, n = side + lx, ax * -1.0 end
  if back - lz < depth then depth, n = back - lz, az end
  if front + lz < depth then depth, n = front + lz, az * -1.0 end
  return -depth, n
end

-- A walking direction (horizontal, unit) with the part that pushes into a
-- car we're touching taken out, so we slide along its side. Head on, too
-- little is left and we stop (nil).
local function slideAlongCars(pos, dir)
  local touch = cfg.pedRadius + cfg.carContactMargin
  forEachSolidCar(pos, function(m, front, back, side)
    local dist, n = carContact(pos, m, front, back, side)
    if dist and dist < touch then
      local into = dot(dir, n)
      if into < 0 then dir = dir - n * into end
    end
  end)
  local len = math.sqrt(dir.x * dir.x + dir.z * dir.z)
  if len < cfg.carSlideMin then return nil end
  return v(dir.x / len, 0, dir.z / len)
end

-- `pos` moved out of any car body it got into; also whether it moved.
local function pushOutOfCars(pos)
  local pushed = false
  forEachSolidCar(pos, function(m, front, back, side)
    local dist, n = carContact(pos, m, front, back, side)
    if dist and dist < cfg.pedRadius then
      pos = pos + n * (cfg.pedRadius - dist)
      pushed = true
    end
  end)
  return pos, pushed
end

M.pushOutOfCars = pushOutOfCars  -- (flyMove)

-- How far (up to `dist`) the ped can go from `from` along `dir` before it
-- runs into a car body (for dives and knock-downs).
local function clearOfCars(from, dir, dist)
  local step, done = 0.2, 0
  while done < dist do
    local nextDone = math.min(dist, done + step)
    local p = from + dir * nextDone
    local blocked = false
    forEachSolidCar(p, function(m, front, back, side)
      local d = carContact(p, m, front, back, side)
      if d and d < cfg.pedRadius then blocked = true end
    end)
    if blocked then return done end
    done = nextDone
  end
  return dist
end

local function updateWalking(dt)
  local inp = readInput()
  -- (foot-feel: a ramp and a lower rate unless running; footturn.lua)
  local mouse, turned, way, share, running = M.footcam.on(), 0, nil, 1, inp.run
  if mouse then  -- (feel: the way pushed, by the camera)
    local h
    h, way, share, running = M.footcam.steer(dt, inp, heading, moving, function(s, t, r) return M.footturn.turn(cfg, s, t, r) end)
    turned, heading = h - heading, h
  else
    turned = M.footturn.turn(cfg, inp.steering or 0, dt, inp.run and (inp.throttle or 0) > cfg.inputDeadzone)
    heading = heading + turned
  end

  local fwd = forwardFromHeading(heading)
  local dir = nil
  if mouse then dir = way and forwardFromHeading(way)
  elseif (inp.throttle or 0) > cfg.inputDeadzone then
    dir = fwd
  elseif (inp.brake or 0) > cfg.inputDeadzone then
    dir = fwd * -1.0
  end

  local room = M.footwall.room  -- (in the store: kept off its walls after the step)
  if dir and not room then dir = slideAlongCars(pedPos, dir) end
  -- (play-fixes-5) slide along walls, stop head-on: footwall.lua
  local wallsOn = not room and M.footwall.walkOn()
  if room then
  elseif dir and wallsOn then dir = M.footwall.walkDir(pedPos, dir)
  elseif dir and blockedByWall(pedPos, dir) then dir = nil end
  local before = pedPos

  local legs, back, step
  if mouse then
    legs, back, step = M.footcam.legs(dt, heading, dir and headingFromVector(dir))
    M.footWay, M.footShare = dir, share  -- (a jump goes that way)
  end
  if mouse and M.footcam.aiming() then
    -- facing one way, going another
    ped:SetMatrix(lookAtMatrix(pedPos, pedPos + fwd))
    if dir then
      moving = running and "run" or "walk"
      ped:Slide(dir, running, back, share)
    else
      if step then ped:Slide(v(0, 0, 0), false, legs < 0, 0.8) elseif moving or M.footStep then ped:Stop() end
      moving = nil
    end
    M.footStep = step
    turned = 0  -- (done)
  elseif dir then
    local want = inp.run and "run" or "walk"
    ped:TravelTo(pedPos + dir * cfg.lookAhead, want == "run")
    moving = want
  elseif moving or M.footStep then
    ped:Stop()
    moving = nil
  end
  -- (feel) the body turns to the way it goes, never in one frame: slid along
  -- a car or a wall that way jumps about, and the body did with it
  local face = nil
  if mouse and not M.footcam.aiming() then
    if dir then face, M.bodyTo = headingFromVector(dir), nil
    else
      if turned ~= 0 or way then M.bodyTo = heading end
      face = M.bodyTo
    end
    turned = 0  -- (done below)
    if face then
      local b = headingFromVector(ped:GetMatrix():GetRow(2) * -1.0)
      local d, most = (face - b + math.pi) % (2 * math.pi) - math.pi, (cfg.footTurnTo or 12) * 1.25 * dt
      if math.abs(d) <= most then M.bodyTo = nil else face = b + (d > 0 and most or -most) end
    end
  end
  if not (mouse and M.footcam.aiming()) then M.footStep = nil end
  -- standing and steering: the body turns with the heading (only TravelTo
  -- turns it otherwise, so it stood still while the camera swung round)
  if not dir and turned ~= 0 and cfg.footTurnBody ~= false then
    ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
    setPedPos(pedPos)
  end

  ped:Update()
  if face then
    local at = ped:GetMatrix():GetRow(3)
    ped:SetMatrix(lookAtMatrix(at, at + forwardFromHeading(face)))
    if not dir then setPedPos(at) end
  end
  -- the walk moved the body; put its feet on the ground
  if moving and ownSnap() then setPedPos(ped:GetMatrix():GetRow(3)) end
  -- GetPosition is the unsnapped position; keep our copy for the camera
  -- and use the matrix (snapped to the ground) for height
  local m = ped:GetMatrix()
  pedPos = m:GetRow(3)
  if room then
    pedPos = room.clamp(pedPos)
    ped:SetPosition(pedPos)
    return
  end
  -- never into a wall: back out of anything nearer than pedRadius
  if wallsOn then
    local out = M.footwall.keepOut(before, pedPos)
    if out then
      setPedPos(out)
      pedPos = ped:GetMatrix():GetRow(3)
    end
  end
  -- a step that still got into a car (or a slow car moved into us)
  local out, pushed = pushOutOfCars(pedPos)
  if pushed then
    setPedPos(out)
    pedPos = ped:GetMatrix():GetRow(3)
  end
end

-------------------------------------------------------------------------------
-- diving and getting hit by cars
-------------------------------------------------------------------------------
-- The stock dive sequences (anim/pedmodel_*.csv, 30 fps): WALK_xDIVE (24
-- frames) and xDIVE_GROUNDx (10) carry the body ~4.4 m sideways, then
-- GROUND_STANDx (44) gets up. Animations play in place, so we move the ped.
local DIVE_MOVE_TIME = 34 / 30
local DIVE_TOTAL_TIME = (24 + 10 + 44) / 30

local function leftOf(h)
  local f = forwardFromHeading(h)
  return v(f.z, 0, -f.x)
end

-- Dive (or get thrown) `dist` metres along `dir` (horizontal, unit length),
-- stopping short of walls. The body turns so `dir` is its left or right,
-- whichever is closer to where it faces; the camera keeps its heading. The
-- sequence chains into getting up by itself. (Progressive: lying on the
-- ground longer needs a held pose, which the stock sequences don't have.)
local function startDive(dir, dist)
  if air or (action and action.fly) then -- knocked out of a jump
    air = nil
    hookSnap(true)
  end
  local origin = pedPos + v(0, cfg.wallCheckHeight, 0)
  local hit = PHYS:Collide(origin, origin + dir * (dist + 0.5))
  if hit then dist = math.max(0, hit.NormalizedDistance * (dist + 0.5) - 0.5) end
  dist = clearOfCars(pedPos, dir, dist)
  local side = (dir.x * leftOf(heading).x + dir.z * leftOf(heading).z) >= 0 and 1 or -1
  -- body forward with `dir` on its left (side 1) or right (side -1);
  -- peds face -Z like cars (getting out of a car showed this)
  local bodyFwd = v(-dir.z * side, 0, dir.x * side)
  ped:Stop()
  ped:SetMatrix(lookAtMatrix(pedPos, pedPos + bodyFwd))
  ped:PlayAnimation(side > 0 and "WALK_LDIVE" or "WALK_RDIVE", false)
  action = { t = 0, from = pedPos, dir = dir, dist = dist }
  moving = nil
end

-- (bail-fly) out of a moving car the dive starts in the middle: its first
-- frames, the crouch before the leap, are run through before you're drawn, and
-- the body flies from the door (`door`, bailFlyUp high) to the road. The game
-- steps animations in whole 30 fps frames, so in some of our frames Update()
-- doesn't move them: out of sight until the next one.
-- true: in flight (or landed); false: not yet
function M.flyReady()
  local f = action.fly
  if f.t0 then return true end
  local want = math.min(cfg.bailFlyFrame or 14, 20)
  for _ = 1, 40 do
    if ped.Frame >= want then break end
    ped:Update()
  end
  f.waits = f.waits + 1
  f.since = f.since or os.clock()
  if ped.Frame < want and os.clock() - f.since < 0.15 then
    ped:SetPosition(hiddenSpot)
    return false
  end
  f.frame = ped.Frame
  f.t0 = math.min(f.frame, 20) / 30
  action.t = f.t0
  -- (less time than the whole dive: less far, or you'd shoot ahead of the car)
  action.dist = action.dist * (DIVE_MOVE_TIME - f.t0) / DIVE_MOVE_TIME
  return true
end

function M.flyStart(door)
  if cfg.bailFly == false or not door or ownSnap() or pedProp(ped, "Frame") == nil then return end
  hookSnap(false)
  action.fly = { door = door, waits = 0, top = 0 }
  M.lastFly = action.fly  -- (tests)
end

-- the body on its way: `pos` along the road, on to it from the door
function M.flyMove(pos)
  local f = action.fly
  local all = 24 / 30 - f.t0  -- s; the frame the dive's body meets the ground
  local t = math.min(action.t - f.t0, all)
  local left = 1 - t / all
  pos = v(pos.x + (f.door.x - action.from.x) * left, pos.y, pos.z + (f.door.z - action.from.z) * left)
  -- (the car goes on beside you, and off a wall it can come your way)
  local clear, pushed = M.pushOutOfCars(pos)
  if pushed then
    action.from = action.from + v(clear.x - pos.x, 0, clear.z - pos.z)
    f.door = f.door + v(clear.x - pos.x, 0, clear.z - pos.z)
    pos = v(clear.x, pos.y, clear.z)
    f.pushed = (f.pushed or 0) + 1
  end
  -- (from the ground of the frame before: up and down hills, never on to a car's roof)
  local y = f.y or action.from.y
  local hit = PHYS:Collide(v(pos.x, y + 0.8, pos.z), v(pos.x, y - 2, pos.z))
  local ground = v(pos.x, hit and hit.Point.y or y, pos.z)
  f.y = ground.y
  local up, g = cfg.bailFlyUp or 0.7, cfg.gravity or 9.8
  local h = math.max(0, up + (g * all / 2 - up / all) * t - g * t * t / 2)
  f.h, f.top = h, math.max(f.top, h)
  if left <= 0 then
    action.from = action.from + v(0, ground.y - action.from.y, 0)
    action.fly = nil
    hookSnap(true)
    setPedPos(ground)
  else
    ped:SetPosition(ground + v(0, h, 0))
  end
  ped:Update()
  pedPos = ground  -- (the camera stays level)
end

local function updateAction(dt)
  if action.fly and not M.flyReady() then return end
  action.t = action.t + dt
  local t0 = action.t0 or (action.fly and action.fly.t0) or 0
  action.t0 = t0
  local k = math.min(1, (action.t - t0) / (DIVE_MOVE_TIME - t0))
  local eased = 1 - (1 - k) * (1 - k)
  local pos = action.from + action.dir * (action.dist * eased)
  if action.fly then
    M.flyMove(pos)
  else
    setPedPos(pos)
    ped:Update()
    pedPos = ped:GetMatrix():GetRow(3)
  end
  if action.t >= DIVE_TOTAL_TIME then
    action = nil
    -- (feel: you face the way you lie; the next step turns you from there)
    if M.footcam.on() then heading, M.bodyTo = headingFromVector(ped:GetMatrix():GetRow(2) * -1.0), nil end
    ped:Stop()  -- (wasted: the respawn refills health)
  end
end

M.updateAction = updateAction  -- (bailOut)

-------------------------------------------------------------------------------
-- jumping
-------------------------------------------------------------------------------
-- The stock peds have no jump animation, so a jump borrows one: the
-- "brace" (STAND_ANTIC -> ANTIC, what peds do when a car comes at them) from
-- standing, or keeps running in the air. The body follows a ballistic arc
-- with the hook's ground snap off. (Progressive: a real jump pose needs new
-- animation data.)

local function groundBelow(pos, above)
  local top = pos + v(0, above or 1.5, 0)
  local hit = PHYS:Collide(top, pos - v(0, 30, 0))
  return hit and hit.Point.y or nil
end

local function startJump()
  local inp = readInput()
  local fwd = forwardFromHeading(heading)
  local speed = 0
  if moving == "run" then speed = cfg.runSpeed elseif moving == "walk" then speed = cfg.walkSpeed end
  if (inp.brake or 0) > cfg.inputDeadzone and (inp.throttle or 0) <= cfg.inputDeadzone then
    speed = -speed -- backing up
  end
  if M.footcam.on() then  -- (feel: the way you were going, which needn't be the way you face)
    speed = math.abs(speed) * (M.footShare or 1)
    if moving and M.footWay then fwd = M.footWay end
  end
  ped:Stop()
  hookSnap(false)
  ped:SetPosition(pedPos)
  if moving == "run" then
    ped:PlayAnimation("RUN", true)
  else
    ped:PlayAnimation("STAND_ANTIC", false) -- chains into ANTIC
  end
  air = { vel = fwd * speed, vy = cfg.jumpSpeed, t = 0 }
  moving = nil
  log("jump (%.1f m/s forward)", speed)
end

local function land(y)
  pedPos = v(pedPos.x, y, pedPos.z)
  hookSnap(true)
  setPedPos(pedPos)
  ped:Stop()
  ped:Update()
  pedPos = ped:GetMatrix():GetRow(3)
  log("landed after %.2f s", air.t)
  air = nil
end

local function updateAir(dt)
  air.t = air.t + dt
  -- a little steering in the air
  local steer = readInput().steering or 0
  if M.footcam.on() then
    steer = 0
    M.footcam.keepLegs()
    if M.footcam.aiming() then heading = headingFromVector(M.footcam.fwd()) end
  end
  if math.abs(steer) > cfg.inputDeadzone then
    heading = heading - steer * cfg.turnRate * dt
  end
  local hv = air.vel
  local hlen = math.sqrt(hv.x * hv.x + hv.z * hv.z)
  if hlen > 0.01 then
    local dir = v(hv.x / hlen, 0, hv.z / hlen)
    if blockedByWall(pedPos, dir) then air.vel = v(0, 0, 0) end
  end
  air.vy = air.vy - cfg.gravity * dt
  local nextPos = pedPos + air.vel * dt + v(0, air.vy * dt, 0)
  local outOfCar, pushed = pushOutOfCars(nextPos)
  if pushed then  -- jumped against a car: drop down beside it
    nextPos = outOfCar
    air.vel = v(0, 0, 0)
  end
  local ground = groundBelow(nextPos, math.max(1.5, -air.vy * dt + 0.5))
  if ground and nextPos.y <= ground then
    if air.vy <= 0 or ground - nextPos.y > 0.6 then
      pedPos = nextPos
      land(ground)
      return
    end
    nextPos = v(nextPos.x, ground, nextPos.z) -- clipped a kerb going up
  end
  pedPos = nextPos
  -- also faces where we're heading (the body faces -Z, as in startDive)
  ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
  ped:Update()
  if air.t > 5 then land(ground or pedPos.y) end -- fell out of the world
end

-- "82", with an armour vest on "82, vest 38"
function M.healthText(sep)
  local n = M.upgrades.armourPoints()
  return string.format(n > 0 and "%d%s%d" or "%d", math.floor(health + 0.5), sep, math.ceil(n))
end

-- your health on line 1, unless it's after the stars already (wanted.lua)
function M.sayHealth()
  M.hurtAt = os.clock()
  if cfg.healthByStars and W.wanted() > 0 and W.info().hud then return end
  hudMessage("Health " .. M.healthText(", vest "), 2.0, "info", "health")
end

-- (at once, over the last crime's message: it's the wanted messages' key, as BUSTED! has)
function M.sayWasted() hudMessage("WASTED", 3.0, "event", "wanted", true) end

-- Knocked down by a car moving at `vel` (m/s).
local function getHit(vel, who)
  local speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
  health = math.max(0, health - M.upgrades.absorb(speed * cfg.hitDamagePerMps, "car"))
  -- thrown the way the car was going
  local push = normalize(v(vel.x, 0, vel.z))
  if health <= 0 then
    wasted = true
    respawn = { kind = "wasted", t = 0, by = "car" }
    log("WASTED")
    M.sayWasted()
  else
    M.sayHealth()
  end
  log("hit by %s at %.1f m/s; health %d", who, speed, math.floor(health + 0.5))
  startDive(push, math.min(cfg.knockMax, 1.0 + speed * cfg.knockPerMps))
end

-- Shot by a cop (copguns.lua): health only, no knock-down until it's gone.
local function getShot(amount, who)
  if respawn or wasted then return end
  local by = who == "blast" and "blast" or "shot"  -- (boom.lua hurts you through here too)
  health = math.max(0, health - M.upgrades.absorb(amount, by))
  log(by == "blast" and "hurt by a %s; health %d" or "shot by cop #%s; health %d", tostring(who), math.floor(health + 0.5))
  if health > 0 then return M.sayHealth() end
  wasted = true
  respawn = { kind = "wasted", t = 0, by = by }
  log("WASTED")
  M.sayWasted()
  if not action and not air then startDive(leftOf(heading), cfg.diveDistance) end
end

-- Checks every nearby car against the ped; a car moving fast enough whose
-- body (plus our radius) contains us knocks us down.
local function checkCarHits()
  local hitBy = nil
  forEachCarNear(pedPos, cfg.hitScanRadius, function(key, m, speed, front, back, side)
    if hitBy or math.abs(speed) < cfg.hitMinSpeed then return end
    local p = m:GetRow(3)
    local vel = m:GetRow(2) * -speed  -- cars face -Z
    local d = pedPos - p
    if math.abs(d.y) > 2.5 then return end
    local r = cfg.hitPedRadius
    local lx, lz = dot(d, m:GetRow(0)), dot(d, m:GetRow(2))  -- cars face -Z
    if math.abs(lx) <= side + r and lz >= -(front + r) and lz <= back + r then
      hitBy = { vel = vel, who = key }
    end
  end)
  if hitBy then getHit(hitBy.vel, hitBy.who) end
end

-------------------------------------------------------------------------------
-- wanted level
-------------------------------------------------------------------------------
-- The wanted level (stars), crimes and the cops' chase are in wanted.lua
-- (W; main-split: this file was at Lua's 200-local limit). What it needs of
-- the on-foot state here goes in through W.init.

-- Every cop on duty. A cop whose car you stole (copStolen) isn't one: it's
-- skipped everywhere (recruiting, steering, sight, blocking, backup, crime
-- witnesses, busts), so nothing in the mod sends it after you again.
local function forEachCop(fn)
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop ~= nil and cop.Car ~= nil and not copStolen[i] then fn(i, cop) end
  end
end

local function playerPosition()
  if onFoot then return pedPos end
  return Player.Car.Instance:GetMatrix():GetRow(3)
end

W.init(cfg, log, {
  M = M, hudMessage = hudMessage, v = v, dot = dot, carSpeed = carSpeed, readInput = readInput,
  carContact = carContact, forEachCarNear = forEachCarNear, forEachCop = forEachCop, playerPosition = playerPosition,
  onFoot = function() return onFoot end, moving = function() return moving end,
  copStolen = function() return copStolen end,
  respawn = function() return respawn end, setRespawn = function(r) respawn = r end,
  -- on foot and hurt: your health, and how long ago the last hit was (s)
  hurt = function()
    if not onFoot or health >= cfg.maxHealth and (M.upgrades.armour() or 1) >= 1 then return nil end
    return M.healthText("+"), os.clock() - (M.hurtAt or -99)
  end,
})

-------------------------------------------------------------------------------
-- getting out and in
-------------------------------------------------------------------------------
-- at a garage: its pavement (its ring lies on the kerb lane, and the
-- driver's door is on the traffic's side, play-test 31)
function M.garagePavement(p)
  if cfg.exitToPavement == false or not cfg.carJobs then return nil end
  for _, g in ipairs(jobs.garages()) do
    if g.walk and math.sqrt((p.x - g.pos.x) ^ 2 + (p.z - g.pos.z) ^ 2) < (cfg.shopRadius or 15) then return g.walk end
  end
end

-- at: a pavement spot to be put on (a car delivered), not beside the car
local function exitCar(shot, at)
  if onFoot then return false end
  local speed = carSpeed(Player.Car)
  if speed > cfg.maxExitSpeed then
    if shot then  -- (gta-boom: E in a moving car: jump out)
      local plan, say = M.boom.bailPlan(speed)
      if plan then return M.bailOut(plan) end
      if say then hudMessage(say, 1.5, "event", "exit") end
    end
    log("car moving too fast to get out (%.1f m/s)", speed)
    eStats.tooFast = speed  -- tests: the last refusal's speed
    return false
  end
  local mtx = Player.Car.Instance:GetMatrix()
  local carFwd = mtx:GetRow(2) * -1.0 -- cars face -Z
  -- (play-test 23: a spot on the open side, at road height, not inside a wall)
  local spot, side, refused = world.exitSpot(mtx, M.garagePavement(mtx:GetRow(3)))
  if at and cfg.exitToPavement ~= false and spot then
    local y = world.groundAt(at)
    if y and math.abs(y - spot.y) < 2 then spot, side = v(at.x, y + 0.05, at.z), "on the pavement" end
  end
  eStats.exitSide, eStats.exitRefused = side, refused  -- (tests)
  if spot == nil then
    -- (play-fixes-5) water all round (the end of sf's pier): stay in
    eStats.exitWater = (eStats.exitWater or 0) + 1
    log("can't get out here: no dry spot (%s)", refused)
    hudMessage("No dry ground to get out on", 2.0, "event", "exit")
    eStats.exitWaterAt = os.clock()  -- (play-fixes-6: said again after the game's water message)
    return false
  end

  if cfg.sirenOffOnExit then siren.off("got out", "offOnExit") end
  if ped == nil or cfg.newPedEachExit then pickPed() end
  ped:SetMatrix(mtx)
  placePed(spot, headingFromVector(side == "on the pavement" and mtx:GetRow(3) - spot or carFwd))

  onFoot = true
  eStats.exits = (eStats.exits or 0) + 1  -- (jobs.lua: a car got into again is "entered" again, carJobCarNote)
  firstPerson = false
  parkCar(true)
  useOnFootCamera()
  -- (the real E: the camera shot from the far side, the ped steps out from the door: entrycam.lua)
  if not (shot and (M.stepOut(spot, side) or M.entrycam.startExit(mtx, Player.Car.CarSim.Size, spot, side))) then M.glide() end
  log("got out at %.1f, %.1f, %.1f (%s%s)", spot.x, spot.y, spot.z, side, (refused ~= "" and ("; refused " .. refused)) or "")
  return true
end

-- a car (not yours) within `gap` m of p
function M.carNear(p, gap)
  local found = false
  local function test(m, front, back, side) local d = carContact(p, m, front, back, side); if d and d < gap then found = true end end
  forEachCarNear(p, 12, function(_, m, _, front, back, side) test(m, front, back, side) end)
  for _, e in ipairs(parked) do local z = e.car.CarSim.Size; test(e.car:GetICS():GetMatrix(), z.z / 2, z.z / 2, z.x / 2) end
  return found
end

-- (car-doors) the shape of a car's door; nil: it has none, or the car lies on its side or roof
function M.doorShape(inst)
  local shape = M.doors.shape(inst)
  return shape and inst:GetMatrix():GetRow(1).y >= 0.7 and shape or nil
end

-- (car-doors) out of a car whose door opens: you climb out of it (jackanim.lua)
-- false: it has none, or no room for it
function M.stepOut(spot, sideName)
  local side = (sideName == "left" and -1) or (sideName == "right" and 1) or nil
  local shape = M.doorShape(Player.Car.Instance)
  if not side or not shape or not cfg.jackAnim or not cfg.enterCamShot or cameraOverride or W.wanted() > 0
     or not M.jackanim.can(ped) then return false end
  local s = Player.Car.CarSim.Size
  local function check(from, to)
    local k = v(0, cfg.exitCheckHeight or 0.8, 0)
    if math.abs(from.y - to.y) > 0.5 or PHYS:Collide(from + k, to + k) then return false end
    return not world.wetSpot(to, {}, nil) and not M.carNear(to, 0.35)
  end
  local anim = M.jackanim.startOut({ ped = ped, pos = spot, inst = Player.Car.Instance, door = shape, side = side,
    matrix = function() return Player.Car.Instance:GetMatrix() end,
    front = s.z / 2, back = s.z / 2, half = s.x / 2, high = s.y, camera = true, check = check })
  if not anim then M.doors.shut(); return false end
  hookSnap(false)
  jack = { target = { kind = "out" }, t = 0, pause = 1e9, anim = anim, throttle = true,
           check = check, carAt = Player.Car.Instance:GetMatrix():GetRow(3) + v(0, 0, 0) }
  return true
end

-- out of it: on your feet beside the car, the door shuts
function M.steppedOut()
  local j = jack
  M.jackMovesOver()
  jack = nil
  -- (the car was shoved, or put back on the road, with you halfway out: is there room now?)
  local m = Player.Car.Instance:GetMatrix()
  if m:GetRow(3):Dist(j.carAt) > 0.4 then
    local spot, side = world.exitSpot(m)
    if spot and not j.check(spot, pedPos) then
      log("the car moved as you got out: to the %s of it", tostring(side))
      eStats.movedOut = (eStats.movedOut or 0) + 1
      pedPos = spot
    end
  end
  placePed(pedPos, headingFromVector(Player.Car.Instance:GetMatrix():GetRow(2) * -1.0))
  ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
  setPedPos(pedPos)
  M.doors.close(0.35, 0.1)
  M.glide()
end

-- (feel) the picture glides from one camera to the next instead of a cut
function M.glide()
  if M.footcam.on() and not cameraOverride and (cfg.footCamGlide or 0) > 0 then camOrbit.Ease(cfg.footCamGlide) end
end

-- (gta-boom) jumping out of a moving car: `plan` is boom.lua's bailPlan
function M.bailOut(plan)
  if cfg.sirenOffOnExit then siren.off("got out", "offOnExit") end
  if ped == nil or cfg.newPedEachExit then pickPed() end
  ped:SetMatrix(Player.Car.Instance:GetMatrix())
  placePed(plan.spot, plan.heading)
  onFoot, firstPerson = true, false
  eStats.exits = (eStats.exits or 0) + 1
  parkCar(true)
  useOnFootCamera()
  M.glide()
  startDive(plan.dir, plan.dist)
  action.dist = plan.dist  -- (checked along the ground: startDive's level ray stops at a hill)
  M.flyStart(plan.door)
  if action.fly then M.updateAction(0) end  -- (in the air before the first picture)
  M.boom.bailed(plan)
  -- (car-doors: thrown open, it falls shut again as the car rolls on)
  if M.doors.to(Player.Car.Instance, plan.side == "left" and -1 or 1, 1, 0.06) then M.doors.swing(0.9) end
  if plan.hurt > 0 then
    health = math.min(health, math.max(5, health - plan.hurt))
    M.sayHealth()
  end
  return true
end

-- Traffic car basename from its instance name ("va_sedans_s_BODY"). A
-- stock player car in traffic is its traffic copy "vpbug_amb"
-- (tools/make-player-traffic.ps1): the player car itself is "vpbug".
local function trafficBasename(amb)
  local name = amb.Instance:GetName()
  return name and (name:gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))
end

-- Player tuning for traffic cars comes from tools/make-traffic-tuning.ps1.
-- Without it ReInit silently keeps the previous car's handling. Stock
-- player cars in traffic (tools/make-player-traffic.ps1) have their own.
local function hasPlayerTuning(basename)
  local f = io.open("mods/tune/vehicle/" .. basename .. ".vehcarsim", "r")
  if f then f:close() return true end
  if not basename:lower():match("^vp") then return false end
  local ok, yes = pcall(function() return datAssetManager.Exists("tune/vehicle", basename, "vehcarsim") end)
  return ok and yes == true
end

-- Horizontal distance from `pos` to a car's body: a box `side` wide each
-- way, reaching `front` ahead (cars face -Z) and `back` behind.
local function distanceToCar(pos, m, front, back, side)
  local d = pos - m:GetRow(3)
  local lx, lz = dot(d, m:GetRow(0)), dot(d, m:GetRow(2))
  local ex = math.max(0, math.abs(lx) - side)
  local ez = math.max(0, lz - back, -front - lz)
  return math.sqrt(ex * ex + ez * ez)
end

-- Which car E takes: of the cars within enterReach of the pedestrian, the
-- one with the lowest score, which is the distance to its body plus
--   * enterOwnBonus off for your own car and the cars you left (passing or
--     queued traffic next to your parked car must not win by a few cm:
--     onfoot_parked lost ~1 run in 3 to a queued car 0.64 m off while the
--     old car was 1.15 m off),
--   * up to enterFacingPenalty for a car behind you (none straight ahead),
--   * enterMovingPenalty for a car that's still rolling.
-- Returns { kind = "own" }, { kind = "traffic", amb = aiVehicleAmbient,
-- basename = ... }, { kind = "parked", parked = <car left behind> },
-- { kind = "police", cop = aiPoliceOfficer, index = ..., basename = ... }
-- (copSteal) or nil; then the chosen car's distance, your own car's
-- distance, and, with `jackable` (carjack rules: traffic faster than
-- carjackMaxSpeed, police faster than copStealMaxSpeed or wrecked don't
-- count), the nearest refused car within reach ({ speed, dist, basename,
-- why }) so a refusal can say why. Also the candidates considered (tests).
local function nearestEnterableCar(jackable)
  local reach = cfg.enterReach
  local fwd = forwardFromHeading(heading)
  local cands = {}
  local tooFast = nil
  -- reach is measured flat: a car on the street above (or below) you
  -- isn't in reach (from a Tube platform 13 m under London's street, E took
  -- a cop car up there)
  local function level(m)
    return math.abs(m:GetRow(3).y - pedPos.y) <= (cfg.enterMaxHeight or math.huge)
  end
  local miss = nil  -- (play-fixes-6) the nearest body of a car at your level, in reach or not
  local function consider(c, d, m)
    if level(m) and (not miss or d < miss) then miss = d end
    if d > reach or not level(m) then return end
    local score = d
    if c.kind == "own" or c.kind == "parked" then score = score - (cfg.enterOwnBonus or 0) end
    local to = m:GetRow(3) - pedPos
    local len = math.sqrt(to.x * to.x + to.z * to.z)
    if len > 0.01 then
      local cosA = (to.x * fwd.x + to.z * fwd.z) / len
      score = score + (cfg.enterFacingPenalty or 0) * (1 - cosA) / 2
      c.cosA = cosA
    end
    if (c.speed or 0) > 0.3 then score = score + (cfg.enterMovingPenalty or 0) end
    c.dist, c.score = d, score
    cands[#cands + 1] = c
  end
  local function refuse(r)
    if r.dist <= reach and (tooFast == nil or r.dist < tooFast.dist) then tooFast = r end
  end
  local size = Player.Car.CarSim.Size  -- full width, height, length
  local ownM = Player.Car.Instance:GetMatrix()
  local own = distanceToCar(pedPos, ownM, size.z / 2, size.z / 2, size.x / 2)
  if not M.boom.hot("own") then consider({ kind = "own" }, own, ownM) end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    -- skip ones we've already hidden (Flags cleared), and the game's pool (room 0)
    if amb ~= nil and reactions.live(amb) and not M.boom.hot("traffic", i) then
      local m = amb:GetMatrix()
      local d = m:GetRow(3):Dist(pedPos) < 15 and distanceToCar(pedPos, m, amb.FrontBumperDistance,
                  amb.BackBumperDistance, math.max(amb.LSideDistance, amb.RSideDistance)) or math.huge
      if d < math.huge and level(m) and (not miss or d < miss) then miss = d end
      if d <= reach and level(m) then
        -- (the shown speed: a car held back by reactions.lua is slower than its AI)
        local speed = math.abs(reactions.speedOf(i, amb))
        if jackable and speed > cfg.carjackMaxSpeed then
          refuse({ speed = speed, dist = d, basename = trafficBasename(amb), why = "too fast" })
        else
          consider({ kind = "traffic", amb = amb, index = i, basename = trafficBasename(amb), speed = speed }, d, m)
        end
      end
    end
  end
  for _, e in ipairs(parked) do
    local s = e.car.CarSim.Size
    local m = e.car:GetICS():GetMatrix()
    if not e.driver and not e.burnt then consider({ kind = "parked", parked = e }, distanceToCar(pedPos, m, s.z / 2, s.z / 2, s.x / 2), m) end
  end
  if cfg.copSteal then
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      local car = cop and cop.Car
      if car ~= nil and not copStolen[i] then
        local m = car.Instance:GetMatrix()
        if m:GetRow(3):Dist(pedPos) < 15 and level(m) then
          local s = car.CarSim.Size
          local d = distanceToCar(pedPos, m, s.z / 2, s.z / 2, s.x / 2)
          local speed = carSpeed(car)
          local name = tostring(car.CarDamage.Name)
          if cop.IsDamagedOut then
            refuse({ speed = speed, dist = d, basename = name, why = "wrecked", police = i })
          elseif jackable and speed > cfg.copStealMaxSpeed then
            refuse({ speed = speed, dist = d, basename = name, why = "too fast", police = i })
          else
            consider({ kind = "police", cop = cop, index = i, basename = name, speed = speed }, d, m)
          end
        end
      end
    end
  end
  table.sort(cands, function(a, b) return a.score < b.score end)
  local best = cands[1]
  -- (play-test 24) your own car behind you doesn't get its bonus against a
  -- car you face: standing between the two, facing the other one, E took
  -- your own car behind you (own 0.44 m, score -0.12; traffic 0.58 m, 0.59)
  if best and cfg.enterFaceOverride and (best.kind == "own" or best.kind == "parked")
     and (best.cosA or 1) < (cfg.enterOwnBehindCos or -0.25) then
    local without = best.score + (cfg.enterOwnBonus or 0)
    for n = 2, #cands do
      local c = cands[n]
      if c.kind ~= "own" and c.kind ~= "parked" and (c.cosA or -1) >= (cfg.enterFaceAheadCos or 0.5) and c.score <= without then
        c.faced = true
        best = c
        break
      end
    end
  end
  return best, best and best.dist, own, tooFast, cands, miss
end

-- mmPlayer::ReInit frees the old car's audio without unregistering it from
-- the 3D sound manager, which then crashes (docs/research-swap-crash.md).
local function unregisterCarAudio()
  local container = Player.Car.Audio
  local active = container and container:GetActiveAudio()
  if active then active:Set3D(true); active:Reset() end
end

-------------------------------------------------------------------------------
-- cars left behind
-------------------------------------------------------------------------------
-- There is only one player car, so taking another car rebuilds it
-- (Player:ReInit). The car you leave is replaced by a stand-in: a bare
-- vehCar of the same model and paint, built from Lua, put where you left it
-- and declared to the physics manager every frame while you're near (like
-- the game's own AI cars), so it is drawn in place, is solid and can be
-- pushed. Walk up to it and press E to drive it again (the player car is
-- rebuilt as that model and the stand-in goes away). Stand-ins can't be
-- freed from Lua, so they are pooled per model and reused; damage isn't
-- carried over. (`parked` and `parkedPool` are declared with the state.)

local function currentBasename()
  return playerBasename or tostring(Player.Car.CarDamage.Name)
end

local function copyMatrix(m)
  return Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12,
                  m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
end

-- Out of the world: no room means not drawn and not collided with.
local function hideStandIn(entry)
  Level:MoveToRoom(entry.car.Instance, 0)
  table.insert(parkedPool, entry)
end

local function removeParked(entry)
  for i, e in ipairs(parked) do
    if e == entry then table.remove(parked, i); hideStandIn(entry) return end
  end
  -- (not one of them any more: its car may stand for another by now)
end

-- how many of the parked cars are ones you left: not a roadblock's, not
-- streetlife.lua's, not the one outside home
function M.leftCars()
  local n = 0
  for _, e in ipairs(parked) do if not e.block and not e.guest and not e.home then n = n + 1 end end
  return n
end

-- Leaves a stand-in of `basename` in paint `variant` at matrix `mtx`.
-- extra: a car not counted among those you left: "block", one of a roadblock's
-- (heat.lua), or "guest", one of streetlife.lua's.
local function leaveParkedCar(basename, variant, mtx, extra)
  local entry = nil
  for i, e in ipairs(parkedPool) do
    -- (a new entry each time: whoever still holds the old one, a roadblock,
    -- a wreck's list, a runaway, would take this car for theirs)
    if e.basename == basename then table.remove(parkedPool, i); entry = { car = e.car, basename = basename, burnt = e.burnt } break end
  end
  if entry == nil then
    local car = vehCar()
    car:Init(basename, variant, 0, false, false)
    entry = { car = car, basename = basename }
    table.insert(keepAlive, entry)
  end
  if entry.burnt then entry.burnt = nil; entry.car:ClearDamage() end  -- (gta-boom: it was a wreck)
  entry.variant = variant
  entry.block, entry.guest = extra == "block" or nil, extra == "guest" or nil
  pcall(function() entry.car.Instance:SetVariant(variant) end)
  -- Reset puts the model and physics at the reset position (in a room);
  -- then the exact matrix
  entry.car.CarSim.ResetPosition = mtx:GetRow(3)
  entry.car:Reset()
  entry.car:GetICS():SetMatrix(mtx)
  Level:Reparent(entry.car.Instance)
  table.insert(parked, entry)
  if not extra and M.leftCars() > cfg.maxParkedCars then
    for _, e in ipairs(parked) do
      if not e.keep and not e.block and not e.guest and e ~= entry then removeParked(e) break end  -- (keep: a mission's car)
    end
  end
  log("left '%s' parked at %.1f, %.1f, %.1f", basename, mtx.m30, mtx.m31, mtx.m32)
  return entry
end

-- Each frame: stand-ins near the player get physics, with the brakes on.
-- (Far ones stay drawn where they were last updated.) The handbrake alone
-- only holds the rear wheels: on a steep hill a stand-in that's dropped or
-- bumped slid 0.5-2.6 m before it stopped; with the foot brake too (all four
-- wheels) it stops within 0.1-0.4 m, and it still gets pushed when hit. Nothing in the game rewrites a stand-in's inputs.
local function updateParkedCars(here)
  for _, e in ipairs(parked) do
    local car = e.car
    if not e.driver and car:GetICS():GetPosition():Dist(here) < cfg.parkedSimRange then  -- (driver: quarry.lua drives it)
      car.CarSim.Handbrake = 1
      if cfg.parkHold then car.CarSim.Brake = 1 end
      PHYS:DeclareMover(car.Instance, 2, 0x1B)
    end
  end
end

-- Puts the player car, just rebuilt by Player:ReInit, at `mtx`. ReInit
-- leaves the car near the origin, and the physics collides a car with the
-- city along the way it moved since its last physics update: ICS:SetMatrix
-- alone moves only the current matrix, so on the next frame the car "moved"
-- from where ReInit left it to `mtx`, and every city wall it passed on the
-- way pushed it out through the wall's face (walls are one-sided). On an
-- open road that's nothing or a few metres; next to a building it threw a
-- stolen police car 35-50 m off its spot, out the far side of the building
-- (London cop #19, sf cop #1: copsteal_stopped to=probe). vehCar:Reset at
-- the spot puts the physics there for good (what a stand-in does), then the
-- exact matrix. (switchResetPhysics = false: the old way, for comparison.)
-- The car's reset spot (where the game puts it back after the water) is
-- left there, facing the same way: ReInit set it to the world origin, and
-- putting that back sent every rebuilt car to the origin from the bay
-- (world.lua, "a car in deep water"; water_reset).
-- (rebuiltResetSpot = false: the old way, the origin put back, for the control.)
-- (drawn: `mtx` is where a traffic car's body was; a player car's is drawn its
-- centre of gravity away from its physics, 0.2 m for the Mustang: it jumped)
local function placeRebuiltCar(mtx, drawn)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = Vector3(r.x, r.y, r.z)
  if drawn then
    local g = sim.CenterOfGravity
    local p = mtx:GetRow(3) - (mtx:GetRow(0) * g.x + mtx:GetRow(1) * g.y + mtx:GetRow(2) * g.z)
    mtx.m30, mtx.m31, mtx.m32 = p.x, p.y, p.z
  end
  if cfg.switchResetPhysics then
    sim.ResetPosition = mtx:GetRow(3)
    Player.Car:Reset()
  end
  Player.Car:GetICS():SetMatrix(mtx)
  if cfg.rebuiltResetSpot then
    local back = mtx:GetRow(2)
    world.setResetSpot(Player.Car, mtx:GetRow(3), v(-back.x, 0, -back.z))
  else
    sim.ResetPosition = keep
  end
end

-- Rebuilds the player car as `basename` at `mtx` in paint `variant`, and
-- leaves the car it was parked where it stood.
-- (M.ownCar: the car you're in is your own, not a stolen one; the stand-in
-- it leaves remembers it, for doRespawn.)
local function switchPlayerCar(basename, variant, mtx, drawn)
  local oldName = currentBasename()
  local oldVariant = Player.Car.Instance.Variant
  local oldMtx = copyMatrix(Player.Car:GetICS():GetMatrix())
  siren.off("car switched", "offOnSwitch")  -- (ReInit frees the old car's audio)
  unregisterCarAudio()
  Player:ReInit(basename)
  placeRebuiltCar(mtx, drawn)
  pcall(function() Player.Car.Instance:SetVariant(variant) end)  -- keep its paint
  playerBasename = basename
  eStats.switches = (eStats.switches or 0) + 1  -- (jobs.lua: a delivered car is spent until you change cars)
  local left = leaveParkedCar(oldName, oldVariant, oldMtx)
  left.own, M.ownCar = M.ownCar ~= false, false
  M.boom.left(left)
end

-- Your own car is given back at the respawn: the one you left standing goes,
-- or there'd be two of it (play-test 31).
function M.takeOwnCarBack()
  if cfg.respawnOneCar == false then return end
  for i = #parked, 1, -1 do
    local e = parked[i]
    if e and e.own and string.lower(e.basename) == string.lower(tostring(homeCar)) then
      log("respawn: your '%s' left %.0f m off is the one you get back", e.basename, e.car:GetICS():GetPosition():Dist(playerPosition()))
      e.keep = nil
      removeParked(e)
    end
  end
end

-- Rebuild the player car as the traffic car and take its place. The traffic
-- car itself is hidden and stops colliding (its AI keeps running unseen; it
-- gets recycled like any other traffic car). The player's previous car
-- stays parked where it was left.
local function takeOverTrafficCar(target, jacked)
  if not target.basename or not hasPlayerTuning(target.basename) then
    log("can't drive '%s' yet: run tools/make-traffic-tuning.ps1", tostring(target.basename))
    return false
  end
  local amb = target.amb
  local variant = amb.Instance.Variant
  local where = copyMatrix(amb:GetMatrix())
  switchPlayerCar(target.basename, variant, where, true)
  amb.Instance.Flags = 0
  log("took over traffic car '%s' (paint %s)", target.basename, tostring(variant))
  -- (where the car was: the rebuilt car's instance matrix isn't updated yet)
  W.crime(jacked and "carjack" or "car_steal", where:GetRow(3))
  M.persist.count("carsStolen")
  return true
end

-------------------------------------------------------------------------------
-- carjacking
-------------------------------------------------------------------------------
-- E at a stopped or crawling traffic car (carjackMaxSpeed): you reach for
-- the door (carjackPlayerAnim) while the car is held still with its AI's
-- speed cap (modtown hook), the driver gets out at the door (carjack.lua),
-- and after carjackPause you're in the car: the takeover above, and it's a
-- crime (seen only if a cop is near: crime() above).
local jackStats = { started = 0, done = 0, aborted = 0, refusedFast = 0 }
local jackFall = nil  -- tests: true / false forces the driver's fall; nil = carjackDriverFallChance

local function cityName()
  local ok, name = pcall(function() return Level.Name end)
  if ok and name and name ~= "" then return string.lower(name) end
  return string.lower(tostring(MMSTATE.CityName))
end

local function holdCar(amb)
  pcall(function() amb:SetSpeedCap(0) end)  -- lasts a few AI updates: every frame
end

local function driverSide()
  local s = cfg.carjackDriverSide or {}
  return s[cityName()] or s.default or -1
end

local retireCop, unretireCop  -- (stealing police cars, below)
local copPlaced = nil         -- a stolen police car just placed: { pos, fwd, t, room } (updateStolenPlacement)
local copStealStats = { started = 0, done = 0, aborted = 0, refused = 0, rehidden = 0, restored = 0 }

-- The car being jacked: its matrix, half width, and body box (front, back, side).
local function jackCarBox(target)
  if target.kind == "police" then
    local car = target.cop.Car
    local s = car.CarSim.Size
    return car.Instance:GetMatrix(), s.x / 2, s.z / 2, s.z / 2, s.x / 2
  end
  if target.kind ~= "traffic" then  -- (your own, or one you left: car-doors)
    local car = target.parked and target.parked.car or Player.Car
    local s = car.CarSim.Size
    return car.Instance:GetMatrix(), s.x / 2, s.z / 2, s.z / 2, s.x / 2, s.y
  end
  local amb = target.amb
  local half = math.max(amb.LSideDistance, amb.RSideDistance)
  local ok, size = pcall(function() return amb.Instance:GetData().Size end)
  return amb:GetMatrix(), half, amb.FrontBumperDistance, amb.BackBumperDistance, half, ok and size and size.y or nil
end

-- what the door of `target` is: its instance, and its shape if it opens
function M.doorOf(target)
  local car = target.kind == "police" and target.cop.Car or target.parked and target.parked.car or target.kind == "own" and Player.Car
  local inst = car and car.Instance or target.amb.Instance
  return inst, M.doorShape(inst)
end

-- (car-doors) into your own car, or one you left, by its door: `swap` is what
-- getting in does. false: its doors don't open, or stars: as before
function M.stepIn(target, swap)
  local inst, shape = M.doorOf(target)
  if not shape or not cfg.jackAnim or not cfg.enterCamShot or cameraOverride or W.wanted() > 0
     or not M.jackanim.can(ped) then return false end
  local _, half, front, back, _, high = jackCarBox(target)
  ped:Stop()
  moving = nil
  hookSnap(false)
  jack = { target = target, t = 0, pause = 1e9, swap = swap, throttle = (readInput().throttle or 0) > cfg.inputDeadzone }
  jack.anim = M.jackanim.start({ ped = ped, pos = pedPos, matrix = function() return (jackCarBox(target)) end,
    front = front, back = back, half = half, high = high, driverSide = driverSide(), inst = inst, door = shape,
    len = cfg.doorEnterTime, camera = true })
  return true
end

local function startJack(target)
  local police = target.kind == "police"
  local m, half, front, back, _, high = jackCarBox(target)
  if police then
    -- off duty at once: it mustn't chase, bust or witness you while you take it
    retireCop(target.index, target.cop)
  else
    holdCar(target.amb)
  end
  local c = m:GetRow(3)
  heading = headingFromVector(v(c.x - pedPos.x, 0, c.z - pedPos.z))
  ped:Stop()
  moving = nil
  ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
  setPedPos(pedPos)
  local moves = cfg.jackAnim and M.jackanim.can(ped)
  local along = moves and M.jackanim.along(front, back, high, select(2, M.doorOf(target))) or nil
  if cfg.carjackPlayerAnim and not moves then ped:PlayAnimation(cfg.carjackPlayerAnim, false) end
  local driver = nil
  if police then
    -- the officer gets out: stays by the car watching you, or flees like a driver
    -- (its officer out on foot after you: nobody left inside)
    if cfg.copStealOfficer and not M.footcop.isOut(target.index) then
      local stay = cfg.copStealOfficer == "stay"
      driver = carjack.eject(m, half, driverSide(), pedPos, false,
                             { stay = stay, backOff = cfg.copStealOfficerBackOff, life = cfg.copStealOfficerLife,
                               officer = true, front = front, back = back, pulled = moves, along = along })
    end
  elseif cfg.carjackDriver then
    driver = carjack.eject(m, half, driverSide(), pedPos, jackFall, { front = front, back = back, pulled = moves, along = along })
  end
  jack = { target = target, t = 0, carPos = c, driver = driver,
           pause = police and (cfg.copStealPause or cfg.carjackPause) or cfg.carjackPause }
  if moves then
    local stars = W.wanted() > 0
    local inst, shape = M.doorOf(target)
    hookSnap(false)
    jack.anim = M.jackanim.start({ ped = ped, pos = pedPos, matrix = function() return (jackCarBox(target)) end,
      front = front, back = back, half = half, high = high, driverSide = driverSide(), driver = driver,
      inst = inst, door = shape,
      limit = stars and jack.pause or nil, camera = not stars and cfg.enterCamShot and not cameraOverride })
    jack.pause = 1e9  -- (until the moves are done)
    jack.throttle = (readInput().throttle or 0) > cfg.inputDeadzone
  end
  -- the camera shot over the pause (entrycam.lua)
  if not moves then M.entrycam.startJack({ what = police and "police car" or "carjack", front = front, back = back, half = half,
                         matrix = function() return (jackCarBox(target)) end, driverSide = driverSide(), pause = jack.pause }) end
  local stats = police and copStealStats or jackStats
  stats.started = stats.started + 1
  stats.last = { basename = target.basename, speed = target.speed, index = target.index, carPos = c,
                 driver = driver, clock = os.clock() }
  log("%s: '%s' (%s #%d, %.1f m/s)", police and "police car steal" or "carjack", tostring(target.basename),
      police and "police" or "traffic", target.index or -1, target.speed or -1)
  return true
end

-- the end of getting in (any car): the ped goes, the car is yours
local function finishEnter(kind, dist)
  -- No way to remove a scripted ped from the world yet: move it far
  -- outside the city so it isn't seen. (Progressive: replace with a proper
  -- hide/despawn once mm2hook exposes one.)
  ped:Stop()
  ped:SetPosition(hiddenSpot)
  ped:Update()
  moving = nil
  -- (a jump or a dive still going would last for good in the car: E was refused, no way out)
  if air or (action and action.fly) then air = nil; hookSnap(true) end
  action = nil

  onFoot = false
  parkCar(false)
  -- (car-doors: the door you got in by is on this car now; it shuts behind you)
  if M.doors.moveTo(Player.Car.Instance) then M.doors.close(0.3) end
  M.entrycam.jackEnded("in")
  M.glide()
  restoreCamera()
  log("got in (%s, %.1f m)", kind, dist or 0)
end

local takeOverPoliceCar -- (stealing police cars, below)

-- a carjack's moves are over (jackanim.lua)
function M.jackMovesOver()
  local at = M.jackanim.stop()
  if at and onFoot then setPedPos(at); pedPos = ped:GetMatrix():GetRow(3) end
  if ped then hookSnap(true) end
end

local function updateJack(dt)
  jack.t = jack.t + dt
  if jack.target.kind == "out" then
    local over = M.jackanim.update(dt) or jack.t >= jack.pause or W.wanted() > 0
      or Player.Car.Instance:GetMatrix():GetRow(1).y < 0.7  -- (it tips over)
    pedPos = M.jackanim.standing() or pedPos
    if over then M.steppedOut() end
    return
  end
  local target = jack.target
  if jack.swap and W.wanted() > 0 then jack.pause = 0 end  -- (a chase: in at once)
  local police = target.kind == "police"
  local stats = police and copStealStats or jack.swap and {} or jackStats
  local why = nil
  if target.kind == "traffic" and target.amb.Instance.Flags == 0 then why = "car gone" end
  if not why then
    -- (a car the cap doesn't hold, e.g. one queued behind your own car in
    -- the AI's "avoid player" state, may creep: fine while it's in reach)
    local m, _, front, back, side = jackCarBox(target)
    local d = distanceToCar(pedPos, m, front, back, side)
    if d > cfg.enterReach + 1.0 then why = string.format("car drove off (%.1f m)", d) end
  end
  if why then
    if jack.anim then M.jackMovesOver() end
    jack = nil
    M.doors.close(0.3)
    stats.aborted = (stats.aborted or 0) + 1
    stats.lastAbort = why
    if police then unretireCop(target.index) end
    ped:Stop()
    M.entrycam.jackEnded("jack aborted")
    log("%s aborted: %s", police and "police car steal" or "carjack", why)
    return
  end
  if target.kind == "traffic" then holdCar(target.amb) end
  if jack.anim then
    if M.jackanim.update(dt) then jack.pause = 0 end
    pedPos = M.jackanim.standing() or pedPos
  elseif not M.entrycam.ownsPed() then ped:Update() end  -- (the camera shot steps the ped to the door)
  if jack.t >= jack.pause then
    local t = jack.target
    if jack.anim then M.jackMovesOver() end
    local swap = jack.swap
    jack = nil
    if swap then
      if not swap() then M.doors.close(0.3) end
      return
    end
    local ok
    if police then ok = takeOverPoliceCar(t) else ok = takeOverTrafficCar(t, true) end
    if ok then
      stats.done = stats.done + 1
      stats.last.doneClock = os.clock()
      finishEnter(police and "police car" or "carjack", 0)
    else
      stats.aborted = stats.aborted + 1
      if police then unretireCop(t.index) end
      ped:Stop()
      M.doors.close(0.3)
      M.entrycam.jackEnded("takeover failed")
    end
  end
end

-- Back into a car you left: no crime, it's yours.
local function takeParkedCar(target)
  local e = target.parked
  local mtx = copyMatrix(e.car:GetICS():GetMatrix())
  if e.block or e.police then W.crime("cop_car_steal") end  -- (a roadblock's, heat.lua, or a street chase's: not yours)
  removeParked(e)  -- first, so the car we leave behind can reuse it
  local hurt, own = e.hurt, e.own or e.home
  switchPlayerCar(e.basename, e.variant, mtx)
  M.ownCar = own and true or false
  if hurt then pcall(function() local d = Player.Car.CarDamage; d:AddDamage(d.MaxDamage * hurt) end) end  -- (quarry.lua's)
  log("back in your '%s'", e.basename)
  return true
end

-------------------------------------------------------------------------------
-- stealing police cars
-------------------------------------------------------------------------------
-- E at a stopped or crawling police car (copStealMaxSpeed) takes it, the
-- way a carjack does: the cop is taken off duty at once (retireCop: its
-- pursuit cancelled, which also unregisters it from the police force, its
-- siren off, ChasePlayers / ChaseOpponents off so the game's own police AI
-- never picks a chase back up, and skipped by every cop loop in this file:
-- forEachCop, the solid / hit checks), the officer gets out (carjack.lua;
-- copStealOfficer: stays by the car watching you, or flees), and after
-- copStealPause the player car is rebuilt as the police model in its place.
-- The cop's own car can't be handed to the player (one player car,
-- Player:ReInit), so it's moved out of the world (copStealHideAt, far
-- outside the city: no player within 250 m, so the AI never declares it to
-- physics) and kept there. Stealing it is the crime cop_car_steal (counts
-- unseen, enough heat for 2 stars).
-- After a busted / wasted respawn the stolen cops are put back on duty at
-- their own spawn points (aiPoliceOfficer:Reset), so the city doesn't run
-- out of cops (copStealRestoreOnRespawn).
-- Busts and escapes in a police car work as in any car. (The game's own
-- police ignore a player in a police car breaking traffic laws, their
-- IsPerpACop check; the wanted level here doesn't care what you drive.)

-- Can the player car be rebuilt as `basename`? (Police models are player
-- cars in the stock data: tune/vehicle/vpcop.vehcarsim.)
local function canDriveModel(basename)
  if hasPlayerTuning(basename) then return true end
  local ok, yes = pcall(function() return datAssetManager.Exists("tune/vehicle", basename, "vehcarsim") end)
  if ok and type(yes) == "boolean" then return yes end
  return true -- can't tell: try
end

function retireCop(i, cop)
  local r = copStolen[i] or { i = i, at = os.clock() }
  copStolen[i] = r
  pcall(function() cop:ClearChaseTarget(); cop:ClearSpeedCap() end)
  r.wasChasing = cop.InPursuit
  if cop.InPursuit then cop:CancelPursuit() end
  pcall(function() cop:StopSiren() end)
  cop.ChasePlayers, cop.ChaseOpponents = false, false
  W.forgetCop(i, cop)
  log("cop #%d off duty (its car is being stolen; was chasing: %s)", i, tostring(r.wasChasing))
end

-- a steal that didn't happen: the cop goes back on duty where it is
function unretireCop(i)
  local cop = AIMAP:Police(i)
  copStolen[i] = nil
  if cop then cop.ChasePlayers, cop.ChaseOpponents = true, true end
end

local function copHideSpot(i)
  local h = cfg.copStealHideAt
  return v(h[1] + 40 * i, h[2], h[3])
end

local function hideCopCar(i, cop)
  local ics = cop.Car:GetICS()
  local p = copHideSpot(i)
  ics:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y, p.z))
  ics.Velocity = v(0, 0, 0)
  ics.AngVelocity = v(0, 0, 0)
  pcall(function() Level:MoveToRoom(cop.Car.Instance, 0) end)  -- not drawn, not collided
end

function takeOverPoliceCar(target)
  local cop, i = target.cop, target.index
  if not canDriveModel(target.basename) then
    log("can't drive police model '%s' (no player tuning)", tostring(target.basename))
    return false
  end
  local car = cop.Car
  local variant = car.Instance.Variant
  local where = copyMatrix(car:GetICS():GetMatrix())
  -- A cop that has never had physics (no player within 250 m since the
  -- level started) still stands where its spawn data put it, which can be
  -- with its centre below the ground (London: on a lawn, wheels sunk out of
  -- sight). The player car put there fell through the ground and slid off
  -- 50 m. Lift it to copStealLift above the ground under it. (Only such a
  -- one: lifted, the rest dropped 0.5 m as you took them, the door still open.)
  local p = where:GetRow(3)
  local hit = PHYS:Collide(p + v(0, 2.0, 0), p - v(0, 3.0, 0))
  local above = hit and (p.y - hit.Point.y)
  local sunk = hit ~= nil and above < cfg.copStealSunk
  if sunk then where.m31 = hit.Point.y + cfg.copStealLift end
  copStealStats.lastLift = { above = above, lifted = sunk }
  log("police car centre %s above the ground%s", above and string.format("%.2f m", above) or "(no ground found)",
      copStealStats.lastLift.lifted and string.format(": lifted to %.2f m", cfg.copStealLift) or "")
  -- anything in the car's box (a post the never-simulated cop car stands in)?
  local size = car.CarSim.Size
  local ground = hit and hit.Point.y or (p.y - cfg.copStealLift)
  local ax, az = where:GetRow(0), where:GetRow(2)
  local hx, hz = size.x / 2, size.z / 2
  local hits = {}
  for _, h in ipairs({ 0.4, 0.9 }) do
    local function at(sx, sz) return v(p.x + ax.x * sx + az.x * sz, ground + h, p.z + ax.z * sx + az.z * sz) end
    local corners = { at(-hx, -hz), at(hx, -hz), at(hx, hz), at(-hx, hz) }
    for k = 1, 4 do
      local a, b = corners[k], corners[k % 4 + 1]
      if PHYS:Collide(a, b) then hits[#hits + 1] = string.format("edge %d at %.1f m", k, h) end
    end
    if PHYS:Collide(corners[1], corners[3]) then hits[#hits + 1] = string.format("diagonal at %.1f m", h) end
  end
  copStealStats.lastBox = hits
  log("police car box: %s", #hits > 0 and table.concat(hits, ", ") or "clear")
  local copRoom = car.Instance.CurrentRoom
  switchPlayerCar(target.basename, variant, where)
  -- File the rebuilt car under the cop's room at once. Its instance keeps
  -- the room ReInit left it in (by the origin) until something moves it,
  -- and the hook's out-of-map fix (mmPlayerHandler::Update: player in room
  -- 0 -> "Zoink", reset to the nearest intersection) fired on the first
  -- frame in London: the car came out 50 m off, at a junction, and fell.
  local room = copRoom
  pcall(function()
    local r = Level:FindRoomId(where:GetRow(3), copRoom)
    if r and r > 0 then room = r end
  end)
  local roomBefore = Player.Car.Instance.CurrentRoom
  pcall(function() Level:MoveToRoom(Player.Car.Instance, room) end)
  copStealStats.lastRoom = { before = roomBefore, after = Player.Car.Instance.CurrentRoom, cop = copRoom,
                             where = where:GetRow(3), placed = Player.Car:GetICS():GetPosition() }
  -- watched for a moment: a spot inside the city's collision throws the car out (updateStolenPlacement)
  copPlaced = { pos = where:GetRow(3), fwd = where:GetRow(2) * -1.0, t = 0, room = room }
  hideCopCar(i, cop)
  copStolen[i].hidden = true
  copStolen[i].basename = target.basename
  log("took police car #%d '%s' (paint %s)", i, tostring(target.basename), tostring(variant))
  W.crime("cop_car_steal", where:GetRow(3))
  M.persist.count("carsStolen")
  return true
end

-- Each frame: stolen cops stay off duty and out of the world (should the
-- game have moved one or started a chase, it's put back: counted).
local function updateStolenCops()
  for i, r in pairs(copStolen) do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      if cop.InPursuit then cop:CancelPursuit(); pcall(function() cop:StopSiren() end); r.recancelled = (r.recancelled or 0) + 1 end
      if cop.ChasePlayers or cop.ChaseOpponents then cop.ChasePlayers, cop.ChaseOpponents = false, false end
      if r.hidden and cop.Car:GetICS():GetPosition():Dist(copHideSpot(i)) > 5 then
        hideCopCar(i, cop)
        copStealStats.rehidden = copStealStats.rehidden + 1
        log("stolen cop #%d's car had moved: hidden again", i)
      end
    end
  end
end

-- after a respawn: the stolen cops back on duty at their spawn points
local function restoreStolenCops()
  for i, r in pairs(copStolen) do
    local cop = AIMAP:Police(i)
    if cop then
      if r.hidden then
        local ok, err = pcall(function() cop:Reset() end)
        copStealStats.restored = copStealStats.restored + 1
        log("cop #%d back on duty at its spawn (%s)", i, ok and "reset" or tostring(err))
      end
      cop.ChasePlayers, cop.ChaseOpponents = true, true
    end
  end
  copStolen = {}
end

-- E on foot. A traffic car is carjacked (carjack on): only a slow one, and
-- you're in after carjackPause; a police car the same way (copSteal, above).
-- `instant` (tests' api.enterCar): the old takeover, any traffic car at
-- once, always wanted.
local function enterCar(instant)
  if not onFoot or jack then return false end
  local jackRules = cfg.carjack and not instant
  local target, dist, ownDist, tooFast, cands, miss = nearestEnterableCar(jackRules)
  lastEnterChoice = { target = target, cands = cands, refused = tooFast, ownDist = ownDist }
  if not target then
    if tooFast then
      if tooFast.police then
        copStealStats.refused = copStealStats.refused + 1
        copStealStats.lastRefused = tooFast
      else
        jackStats.refusedFast = jackStats.refusedFast + 1
        jackStats.lastRefused = tooFast
      end
      log("'%s' can't be taken: %s (%.1f m/s)", tostring(tooFast.basename), tooFast.why or "too fast", tooFast.speed)
    else
      log("no car within reach (own car %.1f m away)", ownDist)
      -- (play-fixes-6, play-test 27) a car a little too far: say so (E
      -- 2.1-2.6 m from the body did nothing, with no hint)
      local hint = tonumber(cfg.enterHint)
      local toast = M.boom.toast(pedPos)
      if toast then hudMessage(toast, 1.5, "event", "enter")
      elseif hint and miss and miss <= cfg.enterReach + hint then
        eStats.hinted = (eStats.hinted or 0) + 1
        hudMessage(cfg.enterHintText or "Get closer to the car", 1.5, "event", "enter")
      end
    end
    return false
  end
  if #cands > 1 then
    local parts = {}
    for k = 1, math.min(#cands, 4) do
      local c = cands[k]
      parts[#parts + 1] = string.format("%s%s %.2f m (score %.2f)", c.kind, c.index and ("#" .. c.index) or "", c.dist, c.score)
    end
    log("E: %s%s", table.concat(parts, ", "), target.faced and string.format("; took %s, the car you face (your car behind you)", target.kind) or "")
  end
  if target.kind == "police" then
    if jackRules then return startJack(target) end
    retireCop(target.index, target.cop)
    if not takeOverPoliceCar(target) then unretireCop(target.index); return false end
    copStealStats.done = copStealStats.done + 1
  end
  if target.kind == "traffic" and jackRules then return startJack(target) end
  local function swap()
    if target.kind == "traffic" and not takeOverTrafficCar(target, false) then return false end
    if target.kind == "parked" then takeParkedCar(target) end
    finishEnter(target.kind, dist)
    return true
  end
  -- the real E: a camera shot first while the ped steps to the door, then
  -- the swap (entrycam.lua; no shot: at once, as before)
  if not instant and target.kind ~= "police" then
    local e = target.parked
    local car = (target.kind == "own" and Player.Car) or (e and e.car) or nil
    local o = { what = target.kind, finish = swap }
    if car then
      local s = car.CarSim.Size
      o.front, o.back, o.half = s.z / 2, s.z / 2, s.x / 2
      o.matrix = function() return (target.kind == "own") and Player.Car.Instance:GetMatrix() or car:GetICS():GetMatrix() end
      o.reach = function() return distanceToCar(pedPos, o.matrix(), o.front, o.back, o.half) <= cfg.enterReach + 0.5 end
    else  -- traffic, carjack off: the old takeover after the shot, the car held meanwhile
      local amb = target.amb
      o.front, o.back, o.half = amb.FrontBumperDistance, amb.BackBumperDistance, math.max(amb.LSideDistance, amb.RSideDistance)
      o.matrix = function() return amb:GetMatrix() end
      o.hold = function() holdCar(amb) end
      o.gone = function() return amb.Instance.Flags == 0 end
      o.reach = function() return distanceToCar(pedPos, amb:GetMatrix(), o.front, o.back, o.half) <= cfg.enterReach + 0.5 end
    end
    if car and M.stepIn(target, swap) then return true end
    if M.entrycam.startEnter(o) then return true end
  end
  return swap()
end

-------------------------------------------------------------------------------
-- busted / wasted: respawn
-------------------------------------------------------------------------------
-- After a short beat (the knock-down plays, or you sit there busted), cut to
-- a respawn: WASTED near a hospital, BUSTED near a police station (per-city
-- anchors in config.lua; elsewhere the nearest pavement some way off). You
-- come back on foot with full health and no wanted level; the car you were
-- in is gone and your own car (the one the game started with) waits at the
-- kerb next to you. (The player always has a car in MM2, Player.Car can't be
-- despawned, so rebuilding it as the original model is how the stolen or
-- wrecked car is "lost".) Spots are snapped to the AI map's sidewalk lines:
-- pedestrians' paths, clear of traffic lanes.

local function flatDist(a, b)
  local dx, dz = a.x - b.x, a.z - b.z
  return math.sqrt(dx * dx + dz * dz)
end

local function lerp(a, b, k) return a + (b - a) * k end

-- Every sidewalk segment of the city a car can be put beside, looked up once
-- (50 ms in sf; each search did it again, a frame of 60-80 ms). Kept as plain
-- numbers in one list, KERB of them a segment (walk x y z, kerb x y z, fwd
-- x z, gap): thousands of vectors would make every garbage clean-up slower.
local KERB = 9
function M.kerbList()
  local key = table.concat({ cfg.respawnMinSegment, cfg.respawnMaxKerbGap, cfg.respawnMaxSlope, cfg.respawnJunctionClear, cfg.respawnCarKerb }, " ")
  if M.kerbs and M.kerbs.key == key then return M.kerbs end
  local t0, l, n = os.clock(), { key = key }, 0
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local verts = path and path.NumVerts or 0
    for side = 0, verts >= 2 and 1 or -1 do
      local lanes = path:GetLaneCount(side)
      if lanes > 0 and path:GetSidewalkCount(side) > 0 then
        local first, last = path:GetCenterVertex(0), path:GetCenterVertex(verts - 1)
        for s = 0, verts - 2 do
          local a, b = path:GetSidewalkVertex(s, 0, side), path:GetSidewalkVertex(s + 1, 0, side)
          local long = flatDist(a, b)
          -- not too steep: the car is placed upright and drops onto the kerb
          -- (once down, its brakes hold it even on SF's steepest hills)
          if long > cfg.respawnMinSegment and math.abs(b.y - a.y) / long < cfg.respawnMaxSlope then
            local walk = lerp(a, b, 0.5)
            local lane = lerp(path:GetLaneVertex(s, lanes - 1, side), path:GetLaneVertex(s + 1, lanes - 1, side), 0.5)
            local gap = flatDist(lane, walk)
            -- a sane gap between the lane and the sidewalk line (one AI-map
            -- segment in sf has 100 m: the car ended up 62 m from you), and
            -- not at a junction (they're at the path's ends)
            if gap < cfg.respawnMaxKerbGap and flatDist(walk, first) > cfg.respawnJunctionClear and flatDist(walk, last) > cfg.respawnJunctionClear then
              local kerb, fwd = lerp(lane, walk, cfg.respawnCarKerb), normalize(v(b.x - a.x, 0, b.z - a.z))
              l[n + 1], l[n + 2], l[n + 3], l[n + 4], l[n + 5], l[n + 6], l[n + 7], l[n + 8], l[n + 9] =
                walk.x, walk.y, walk.z, kerb.x, kerb.y, kerb.z, fwd.x, fwd.z, gap
              n = n + KERB
            end
          end
        end
      end
    end
  end
  M.kerbs = l
  log("kerbs: %d places in %.0f ms", n // KERB, (os.clock() - t0) * 1000)
  return l
end

-- The middle of the sidewalk segment nearest `anchor` (and at least `minDist`
-- from `avoid`, if given): { walk, kerb, fwd }. kerb is between the outer
-- traffic lane and the sidewalk line, where a parked car goes. Only spots on
-- the city's top surface (pavement and kerb: onTopSurface): the nearest
-- respawnProbeTries candidates are checked, nearest first.
local function sidewalkSpot(anchor, avoid, minDist)
  local l = M.kerbList()
  local ax, az, bx, bz = anchor.x, anchor.z, avoid and avoid.x, avoid and avoid.z
  local far = avoid and minDist * minDist
  local rejected, lastD, lastI = 0, -1, 0
  for _ = 1, cfg.respawnProbeTries or 60 do
    -- the next nearest (the first one nearly always does)
    local best, at = math.huge, nil
    for i = 1, #l, KERB do
      local x, z = l[i], l[i + 2]
      local d = (x - ax) ^ 2 + (z - az) ^ 2
      if d < best and (d > lastD or d == lastD and i > lastI) and not (far and (x - bx) ^ 2 + (z - bz) ^ 2 < far) then best, at = d, i end
    end
    if not at then break end
    lastD, lastI = best, at
    local walk, kerb = v(l[at], l[at + 1], l[at + 2]), v(l[at + 3], l[at + 4], l[at + 5])
    if world.onTopSurface(walk) and world.onTopSurface(kerb) then
      if rejected > 0 then log("respawn spot: skipped %d pavement(s) not on the top surface", rejected) end
      return { d = math.sqrt(best), walk = walk, kerb = kerb, fwd = v(l[at + 6], 0, l[at + 7]), gap = l[at + 8], rejected = rejected }
    end
    rejected = rejected + 1
  end
  if rejected > 0 then log("respawn spot: none of %d pavement(s) is on the top surface", rejected) end
  return nil
end

-- Where to respawn after `kind` ("wasted" / "busted") at `here`. Busted:
-- at least respawnBustAway from `here`, i.e. from the cops that arrested
-- you (sf: busted next to a police anchor put you back among them).
local function pickRespawnSpot(kind, here)
  local spots = cfg.respawnSpots[cityName()]
  local list = spots and spots[kind == "busted" and "police" or "hospital"]
  local away = kind == "busted" and (cfg.respawnBustAway or 0) or 0
  local anchors = {}
  for _, s in ipairs(list or {}) do
    anchors[#anchors + 1] = { p = v(s[1], here.y, s[2]), name = s[3] }
  end
  table.sort(anchors, function(a, b) return flatDist(a.p, here) < flatDist(b.p, here) end)
  for _, a in ipairs(anchors) do
    -- (the spot is the pavement nearest the anchor, but not near `here`)
    local spot = sidewalkSpot(a.p, away > 0 and here or nil, away)
    if spot and flatDist(spot.walk, a.p) < cfg.respawnAnchorReach then
      spot.name = a.name
      return spot
    end
  end
  -- no table for this city: the nearest pavement a safe way off
  return sidewalkSpot(here, here, math.max(cfg.respawnFallbackDistance, away))
end

-- rebuilt: the car was just rebuilt by Player:ReInit (respawn), so its
-- physics is put there too (placeRebuiltCar). With SetMatrix alone the
-- physics swept it from where it was before to the kerb and a wall on the
-- way pushed it out: sf's police anchor (-1312, 48.2) left the car 15.5 m
-- off the kerb spot, across the road's median, 18.9 m from you
-- (respawn_anchors, chase-balance).
local function placeCar(pos, fwd, rebuilt)
  -- cars face -Z: row 2 points backwards; row 0 = up x row 2
  local back = fwd * -1.0
  local side = cross(v(0, 1, 0), back)
  local m = Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, pos.x, pos.y, pos.z)
  if rebuilt then placeRebuiltCar(m) else Player.Car:GetICS():SetMatrix(m) end
  -- (ICS:Zero() would hang the game; the rebuilt car is at rest anyway)
end

-- A stolen police car that the physics throws out on its first frames (the
-- cop stood where no car can: London cop #19 sits sunk into a lawn by a
-- building, never simulated; the car put there came out 50 m away, off the
-- map, on the very next frame, with no velocity, and fell) is put at the
-- kerb of the nearest road instead (the respawn code's sidewalk spots).
local function updateStolenPlacement(dt)
  if not copPlaced then return end
  copPlaced.t = copPlaced.t + dt
  if onFoot or copPlaced.t > cfg.copStealEjectWatch then copPlaced = nil return end
  local p = Player.Car:GetICS():GetPosition()
  if flatDist(p, copPlaced.pos) <= cfg.copStealEjectDistance then return end
  local spot = sidewalkSpot(copPlaced.pos)
  local placed = copPlaced
  copPlaced = nil
  copStealStats.ejected = (copStealStats.ejected or 0) + 1
  if not spot then
    log("stolen police car thrown %.0f m off its spot; no kerb found to put it on", flatDist(p, placed.pos))
    return
  end
  local kerb = v(spot.kerb.x, (world.groundAt(spot.kerb) or spot.kerb.y) + 0.6, spot.kerb.z)
  -- facing along the road, the way nearer the cop car's own facing
  local fwd = spot.fwd
  if dot(fwd, placed.fwd) < 0 then fwd = fwd * -1.0 end
  placeCar(kerb, fwd)
  local ics = Player.Car:GetICS()
  ics.Velocity = v(0, 0, 0)
  ics.AngVelocity = v(0, 0, 0)
  pcall(function()
    local r = Level:FindRoomId(kerb, placed.room or 0)
    if r and r > 0 then Level:MoveToRoom(Player.Car.Instance, r) end
  end)
  copStealStats.lastEject = { from = placed.pos, thrownTo = p, kerb = kerb }
  log("stolen police car thrown %.0f m off its spot: put at the kerb %.0f m from it", flatDist(p, placed.pos), flatDist(kerb, placed.pos))
end

local function doRespawn(kind)
  local here = playerPosition()
  local spot = pickRespawnSpot(kind, here)
  if spot == nil then
    log("respawn: no sidewalk found; staying at %.0f, %.0f", here.x, here.z)
    spot = { walk = here, kerb = here + v(3, 0, 0), fwd = v(0, 0, 1) }
  end
  local kerb = spot.kerb
  -- stand a little way along the pavement from the car, not against its door
  local walk = spot.walk + spot.fwd * cfg.respawnPedAhead
  walk = v(walk.x, world.groundAt(walk) or walk.y, walk.z)
  kerb = v(kerb.x, (world.groundAt(kerb) or kerb.y) + 0.6, kerb.z)

  if W.wanted() > 0 then W.clearWanted(kind == "busted" and "BUSTED!" or "WASTED") end
  if cfg.copStealRestoreOnRespawn then restoreStolenCops() end
  -- cops within respawnCopClear of the spot go back to their posts
  -- (aiPoliceOfficer:Reset: its spawn, on duty, room right): the ones that
  -- just arrested you mustn't be standing there (bust_away)
  local clearR, sent, left = cfg.respawnCopClear or 0, 0, 0
  if clearR > 0 then
    forEachCop(function(i, cop)
      if cop.Car:GetICS():GetPosition():Dist(walk) < clearR then
        if pcall(function() cop:Reset() end) then sent = sent + 1 end
        if cop.Car:GetICS():GetPosition():Dist(walk) < clearR then left = left + 1 end
      end
    end)
    if sent > 0 then log("respawn: %d cop(s) within %.0f m sent back to their posts (%d posted that close)", sent, clearR, left) end
  end
  W.stats().respawnCops = { reset = sent, left = left }

  -- the car you were in is gone; your own car is parked at the kerb
  siren.off("respawn")
  unregisterCarAudio()
  M.takeOwnCarBack()
  M.ownCar = true
  Player:ReInit(homeCar)
  if M.homePaint then pcall(function() Player.Car.Instance:SetVariant(M.homePaint) end) end  -- (a bought car's paint)
  playerBasename = homeCar  -- the parked-car code must know the model
  eStats.switches = (eStats.switches or 0) + 1
  placeCar(kerb, spot.fwd, true)
  parkCar(true)

  -- you, on the pavement, facing your car
  if air or (action and action.fly) then air = nil; hookSnap(true) end
  action = nil
  if ped == nil or (not onFoot and cfg.newPedEachExit) then pickPed() end
  ped:SetMatrix(lookAtMatrix(walk, walk + normalize(v(kerb.x - walk.x, 0, kerb.z - walk.z))))
  placePed(walk, headingFromVector(kerb - walk))
  ped:Update()
  pedPos = ped:GetMatrix():GetRow(3)
  if not onFoot then
    onFoot = true
    firstPerson = false
    useOnFootCamera()
  end
  health, wasted = cfg.maxHealth, false
  local msg = M.outcome.released(kind) or (kind == "busted" and "Released on bail" or "Discharged from hospital")
  lastRespawn = string.format("respawn (%s, city '%s'): from %.0f, %.0f to %.1f, %.1f, %.1f (%s); car '%s' at kerb (lane-sidewalk %.1f m)",
      kind, cityName(), here.x, here.z, walk.x, walk.y, walk.z, tostring(spot.name or "nearest pavement"),
      tostring(homeCar), spot.gap or -1)
  log("%s", lastRespawn)
  hudMessage(msg, 3.0)
  M.perks.respawned()
end

-- The beat before the cut: no control, the knock-down keeps playing.
local function updateRespawn(dt)
  if respawn.t == 0 then
    log("%s: respawning in %.1f s", respawn.kind, cfg.respawnDelay[respawn.kind])
    M.outcome.begin(respawn.kind, respawn.by, cfg.respawnDelay[respawn.kind])
    if onFoot then
      if not action and not air then ped:Stop(); moving = nil end
    else
      parkCar(true)  -- busted in a car: it stops where it is
    end
  end
  respawn.t = respawn.t + dt
  if onFoot then
    if action then updateAction(dt)
    elseif air then updateAir(dt)
    else ped:Update() end
  end
  if respawn.t >= cfg.respawnDelay[respawn.kind] then
    local kind = respawn.kind
    respawn = nil
    doRespawn(kind)
  end
end

-------------------------------------------------------------------------------
-- hooks
-------------------------------------------------------------------------------
-- Lua's garbage: a full collection each time cfg.gcEvery kB have piled up
-- (3-4 ms). Left alone, Lua frees 100 MB of old vectors and matrices in a few
-- huge batches: 0.1-0.45 s freezes (docs/lua-api-notes.md, `hitch`).
function M.collectGarbage()
  local every = cfg.gcEvery
  if not every then return end
  -- in a chase frames are near 16.7 ms: any with a clean-up in it is late,
  -- so half as many. Not always: on foot without stars only the longer ones are
  if cfg.gcEveryChase and W.wanted() >= cfg.gcChaseStars then every = cfg.gcEveryChase end
  if not M.gcBase or collectgarbage("count") > M.gcBase + every then
    collectgarbage("collect")
    M.gcBase = collectgarbage("count")
  end
end

local function onUpdate()
  M.collectGarbage()
  M.frameN = (M.frameN or 0) + 1
  if Player == nil or Player.Car == nil then return end

  local now = os.clock()
  local dt = lastClock and math.min(now - lastClock, 0.1) or (1 / 60)
  lastClock = now
  M.footDt = dt  -- (the on-foot camera's ease: footwall.lua)

  if homeCar == nil then M.ownCar = true; homeCar = MMSTATE.VehicleName or Player.Car.CarDamage.Name end
  M.hudline.update(dt)  -- (messages waiting for line 1)
  M.citylife.update(dt, onFoot, M.store.street() or pedPos)  -- (in every state: a respawn or a carjack moves you too)
  M.outcome.update(dt)
  M.hudbar.update(dt)
  sampleKeys()
  local ePressed = keyPressed("enterExitKey")
  if ePressed then eStats.presses = eStats.presses + 1 end
  local function eIgnored(why)
    eStats.ignored[why] = (eStats.ignored[why] or 0) + 1
    log("E ignored: %s", why)
  end
  -- (store) in and out of the shop, the counter; an E for it isn't one for a car
  if M.store.update(dt, ePressed) and ePressed then ePressed = false; eStats.handled = eStats.handled + 1 end
  local inStore = M.store.inside()
  M.streetlife.hold = inStore
  -- drivers you threw out of their cars (carjack.lua)
  carjack.update(dt, playerPosition())
  M.jackanim.after(dt)
  M.doors.update(dt)
  M.footcop.update(dt, playerPosition())  -- (a cop out on foot after you)
  updateStolenCops()
  M.driving = not onFoot and not respawn and not wasted and not jack and not M.entrycam.busy()
  -- (feel) the mouse: the car's camera, or yours on foot (held through the shots in between)
  M.mousecam.update(dt, M.driving, M.footcam.on() and (onFoot or M.entrycam.busy()) and not respawn and not wasted)
  M.drivefeel.update(M.driving)
  M.footcam.update(dt, onFoot and not respawn and not wasted and not M.entrycam.busy(), ioMouse.Held == true)
  M.footgun.room = inStore and M.store or nil
  local click = (not inStore or M.gun.state().out) and (M.footcam.state().clicked or M.mousecam.clicked())  -- (in the store F draws it, never a click)
  M.footgun.update(dt, onFoot and (not inStore or M.store.armed()) and not respawn and not wasted and not jack and not M.entrycam.busy(),
                   action ~= nil or air ~= nil or world.waterStats().inFor > 0)
  M.gun.update(dt, not onFoot and not respawn and not jack and not M.entrycam.busy(), keyPressed("gunKey") or click,
               cfg.gunKey ~= nil and keyHeld[cfg.gunKey] == true or M.footcam.state().firing or M.mousecam.firing(), cfg.gunBackKey ~= nil and keyHeld[cfg.gunBackKey] == true, M.footgun)
  M.aimarm.update(dt)
  -- (before anything reads the car's damage: part of it is given back)
  M.upgrades.update(dt, M.driving, respawn and respawn.kind, keyPressed("nitroKey"), cfg.nitroKey ~= nil and keyHeld[cfg.nitroKey] == true)
  M.perks.update(dt, M.driving, keyPressed("hopKey"))
  M.quarry.update(dt)  -- (in every state: it's a car on the road)
  M.copguns.update(dt, not respawn and not wasted and not jack and not M.entrycam.busy() and M.chasefix.graceLeft() <= 0,
                   playerPosition(), onFoot, onFoot and (moving == "run" and 6 or moving and 2 or 0) or carSpeed(Player.Car), W.wanted())
  M.heat.update(dt)  -- (in every state, a respawn too: a roadblock goes away)
  M.boom.update(dt)
  M.stunts.update(dt, not onFoot and not respawn and not jack and not M.entrycam.busy())
  -- career stats and the stats key; paying the cops off at a garage (persist.lua, payoff.lua)
  M.persist.update(dt)
  M.pickups.update(dt, not inStore and not respawn and not wasted and not jack and not M.entrycam.busy(), playerPosition(), onFoot)
  M.payoff.update(dt)
  M.shop.update(dt)
  M.places.update(dt)
  M.home.update(dt)
  M.rampage.update(dt, M.driving, respawn and respawn.kind or wasted and "wasted")
  M.streetlife.update(dt, respawn and respawn.kind or wasted and "wasted")
  M.chatter.update(dt, not inStore and not respawn and not wasted and not jack and not M.entrycam.busy())
  M.contacts.update(dt, not inStore and not respawn and not wasted and not jack and not M.entrycam.busy())
  if respawn then
    jobs.respawning(respawn.kind)  -- (a getaway fails: jobs.update doesn't run until the respawn is done)
    if jack then
      M.doors.close(0.3)
      if jack.target.kind == "police" then
        unretireCop(jack.target.index)
        copStealStats.aborted = copStealStats.aborted + 1
      elseif jack.target.kind == "traffic" then
        jackStats.aborted = jackStats.aborted + 1
      end
      if jack.anim then M.jackMovesOver() end
      jack = nil
    end
    M.entrycam.cancel("respawn")
    if ePressed then eIgnored("respawning") end
    updateRespawn(dt)
    M.footcam.done(ped)  -- (the hips straight again: they stay as they were otherwise; so in the shots below)
    -- (play-fixes-8) the camera kept out of the car bodies round you: the
    -- cop car that busted you (footwall.lua's carBodies; camCarBodies)
    if onFoot and not cameraOverride then
      M.footwall.carBodies(cfg.camCarBodies ~= false and respawn ~= nil)
      updateCamera()
      M.footwall.carBodies(false)
    end
    return
  end

  if jack then
    -- reaching for the door: no control, can't be hit
    M.entrycam.dropBlend("carjack")
    if M.entrycam.busy() then
      -- the camera shot over it: E (or the accelerator) gets you in now
      if M.entrycam.update(dt, ePressed) then jack.t = jack.pause end
      if ePressed then eStats.handled = eStats.handled + 1 end
    elseif jack.anim then
      -- (E or a fresh press of the accelerator: in at once. Not with stars: that pause always ran)
      local gas = (readInput().throttle or 0) > cfg.inputDeadzone
      local skip = cfg.enterCamSkipKeys ~= false and not jack.anim.o.limit
      if skip and (ePressed or (gas and not jack.throttle)) then jack.pause = 0 end
      jack.throttle = gas
      if ePressed then
        if skip then eStats.handled = eStats.handled + 1 else eIgnored("busy (carjack)") end
      end
    elseif ePressed then eIgnored("busy (carjack)") end
    -- (car-doors: the water watch goes on here as in the shots below)
    if (jack.swap or jack.target.kind == "out") and cfg.waterHudInShot ~= false and M.carWaterHooks then
      world.updateCar(dt, Player.Car, M.carWaterHooks)
    end
    if jack then updateJack(dt) end
    M.footcam.done(ped)
    W.update(dt)
    if #parked > 0 then updateParkedCars(playerPosition()) end
    reactions.setPlayer(onFoot and pedPos or nil)
    if onFoot and not cameraOverride and not M.entrycam.busy() then
      local s = M.jackanim.state
      if s and s.cam then M.entrycam.aim(s.cam) else updateCamera() end
    end
    return
  end

  if M.entrycam.busy() then
    -- the camera shot over getting in or out (entrycam.lua): no control,
    -- can't be hit; E (or the accelerator) ends it
    if ePressed then eStats.handled = eStats.handled + 1 end
    M.entrycam.update(dt, ePressed)
    M.footcam.done(ped)
    -- (play-fixes-6) the water checks and the HUD fix's wait don't stop for the shot
    if cfg.waterHudInShot ~= false and M.carWaterHooks then world.updateCar(dt, Player.Car, M.carWaterHooks) end
    W.update(dt)
    if #parked > 0 then updateParkedCars(playerPosition()) end
    reactions.setPlayer(onFoot and pedPos or nil)
    return
  end

  if ePressed then
    if action or air then
      eIgnored(action and ("busy (" .. tostring(action.kind or "action") .. ")") or "in the air")
    else
      local ok
      if onFoot then ok = enterCar() else ok = exitCar(true) end
      if ok then eStats.handled = eStats.handled + 1 else eIgnored(onFoot and "can't get in" or "can't get out") end
    end
  end

  -- car-theft orders: delivering a car gets you out at the garage (jobs.lua)
  -- (not in the store: the clocks stand still, and an M in there isn't kept for later)
  if not inStore then jobs.update(dt) else M.persist.pressed(cfg.missionKey) end

  -- the siren of a police car you drive (siren.lua)
  if not onFoot and keyPressed("sirenKey") then siren.toggle("siren key") end
  siren.update(onFoot)
  M.heat.traffic()  -- (traffic stops before a roadblock, whatever the sirens want of it)

  updateStolenPlacement(dt)
  -- a car in deep water: its reset spot on the nearest road, the HUD after the reset (world.lua)
  -- (play-fixes-5: on foot too, the car you left dipping its nose in: waterHudWatch)
  if (not onFoot or cfg.waterHudWatch ~= false or cfg.waterCamKeep ~= false) and M.carWaterHooks then world.updateCar(dt, Player.Car, M.carWaterHooks) end
  -- (play-fixes-6, play-test 27) "No dry ground to get out on" and then the
  -- car's dip: the game's "Sleep with the fishes!" covered it (E did
  -- nothing, no message): said again once, after the game's message
  if eStats.exitWaterAt and cfg.exitWaterSayAgain ~= false then
    local ago, dip = now - eStats.exitWaterAt, world.sinceDip()
    if onFoot or ago > 3 then eStats.exitWaterAt = nil
    elseif dip and dip < ago and dip >= (cfg.exitWaterSayAfter or 0.3) then
      eStats.exitWaterAt = nil
      eStats.exitWaterAgain = (eStats.exitWaterAgain or 0) + 1
      hudMessage("No dry ground to get out on", 2.0, "event", "exit")
    end
  end
  W.updateCrimeWatch(dt)
  W.update(dt)
  M.leftcars.update(dt, M.store.street() or playerPosition())
  M.shoveguard.update(dt, onFoot)  -- (after the chase's caps: cops don't shove the car you left, play-fixes-8)
  W.updateStarsHud(dt)
  if #parked > 0 then updateParkedCars(M.store.street() or playerPosition()) end
  -- traffic yields to the pedestrian (moves the cars from its own node)
  reactions.setPlayer(onFoot and not inStore and pedPos or nil)

  if inStore and onFoot then
    -- (store) walking and the camera only: no cars, no jump, no ground to look for
    if M.store.control() then updateWalking(dt) else ped:Stop(); moving = nil; ped:Update() end
    M.store.step(dt)
    M.footcam.done(ped)
    if not cameraOverride then updateCamera() end
  elseif onFoot then
    if action then
      updateAction(dt)  -- diving / knocked down: no control, can't be hit
    elseif air then
      updateAir(dt)
      if air then checkCarHits() end
    elseif ePressed and (jack or M.entrycam.busy()) then
      -- getting in or out since this frame's E: no jump, dive or knock-down with it
      -- (feel: nor a step at a carjack: ped:Slide has no end, you slid on through the car)
      if jack and M.footcam.on() then ped:Update() else updateWalking(dt) end
    elseif keyPressed("jumpKey") and canJump() then
      startJump()
      updateAir(dt)
    else
      if keyPressed("diveKey") then
        -- dive left, or right while steering right
        local side = readInput().steering > cfg.inputDeadzone and -1 or 1
        -- (feel: left and right in the picture)
        startDive(leftOf(M.footcam.on() and headingFromVector(M.footcam.fwd()) or heading) * side, cfg.diveDistance)
        updateAction(dt)
      else
        updateWalking(dt)
        checkCarHits()
      end
    end
    -- (gta-city) A place that isn't a number: seen once, on the Golden Gate
    -- Bridge, cause not found; a blank screen for good. Back where you were.
    local at = pedPos
    if at.x == at.x and at.y == at.y and at.z == at.z and heading == heading then
      M.lastFoot, M.lastHeading = at, heading
    elseif M.lastFoot and cfg.footLostBack ~= false then
      log("on foot: lost (%s, %s, %s; heading %s; %s%s%s, dt %.4f): back to %.1f, %.1f, %.1f", tostring(at.x), tostring(at.y), tostring(at.z), tostring(heading),
          action and "down " or "", air and "in the air " or "", tostring(moving), dt, M.lastFoot.x, M.lastFoot.y, M.lastFoot.z)
      M.footLost = (M.footLost or 0) + 1
      if air or (action and action.fly) then air = nil; hookSnap(true) end
      action = nil
      ped:SetMatrix(lookAtMatrix(M.lastFoot, M.lastFoot + forwardFromHeading(M.lastHeading)))
      placePed(M.lastFoot, M.lastHeading)
    end
    M.footcam.done(ped)
    -- deep water: drowned (world.lua)
    if world.updateWater(dt, pedPos, air ~= nil or respawn ~= nil) then
      health, wasted, action = 0, true, nil
      respawn = { kind = "wasted", t = 0, by = "water" }
      M.sayWasted()
    end
    if not cameraOverride then
      updateCamera()
      M.entrycam.blendCamera(dt)  -- (the exit shot's hand-over, if one runs)
    end
  end
  -- pedestrians dive out of the way of a sprinting player, and of cops
  -- chasing you (peddodge.lua)
  local cops = nil
  if W.wanted() > 0 and cfg.pedDodge and cfg.pedDodgeCops then
    local here = playerPosition()
    forEachCop(function(i, cop)
      if cop.InPursuit then
        local ics = cop.Car:GetICS()
        local p = ics:GetPosition()
        if p:Dist(here) < cfg.pedDodgeCopRange then
          cops = cops or {}
          cops[#cops + 1] = { pos = p, vel = ics.Velocity }
        end
      end
    end)
  end
  if onFoot then
    peddodge.update(dt, M.store.street() or pedPos, (moving == "run" and not action and not air) and "sprint" or nil, cops)
  else
    peddodge.update(dt, Player.Car.Instance:GetMatrix():GetRow(3), "car", cops)
  end
end

local function onStateBegin()
  M.gcBase, M.nearList, M.lastFoot = nil, nil, nil
  onFoot, ped, pedName, moving, savedCamera, savedTarget, lastClock = false, nil, nil, nil, nil, nil, nil
  pedCache, air = {}, nil
  virtualInput = nil
  keyHeld, keyCount, keyPress = {}, {}, {}
  local okKeys, f = pcall(function() return ioKeyboard.GetKeyPressCount end)
  pressCount = okKeys and type(f) == "function" and f or nil
  log("key presses: %s", pressCount and "hook press counter" or "GetKey edge (a press inside one long frame is lost)")
  action, health, wasted, respawn, homeCar = nil, cfg.maxHealth, false, nil, nil
  M.homePaint = nil
  W.reset()
  -- stand-ins of the previous level are gone with it (kept alive, unused)
  parked, parkedPool, playerBasename = {}, {}, nil
  reactions.init(cfg, log)
  reactions.reset()
  reactions.attach()
  -- (no honks from the traffic car you're carjacking: play-test 22)
  reactions.ignore = function(i) return jack ~= nil and jack.target.kind == "traffic" and jack.target.index == i end
  peddodge.init(cfg, log)
  peddodge.reset()
  -- (gta-hud) only while you're wanted: "The cops are searching" waited in the queue and came up after BUSTED
  M.sayCops = function(text)
    hudMessage(text, 2.0, "event", M.hudline.when("copsight", function() return W.wanted() > 0 end))
  end
  copsight.init(cfg, log, M.sayCops, W.resendCop)
  copsight.reset()
  copblock.init(cfg, log)
  copblock.reset()
  carjack.init(cfg, log)
  carjack.reset()
  M.footcop.init(cfg, log, {
    onFoot = function() return onFoot end, wanted = function() return W.wanted() end, respawn = function() return respawn end,
    stolen = function() return copStolen end, side = driverSide, you = function() return pedName end, parked = function() return parked end,
    forEachCarNear = forEachCarNear, carContact = carContact,
  })
  M.footcop.reset()
  siren.init(cfg, log, { copOnDuty = function(i) return not copStolen[i] end, playerPos = playerPosition,
                         parkedCars = function() return parked end, wanted = function() return W.wanted() end,
                         ignore = M.quarry.isTraffic })
  siren.reset()
  jack = nil
  M.entrycam.reset()
  M.footwall.init(cfg, log)
  M.shoveguard.init(cfg, log, { parked = function() return parked end, stolen = function() return copStolen end })
  M.leftcars.init(cfg, log, {
    pavement = carjack.pavementNear, groundAt = world.groundAt, topSurface = world.onTopSurface,
    -- every car of yours that stands somewhere: ref, p, m, name; mine: it may be moved
    cars = function()
      local l = {}
      for _, e in ipairs(parked) do
        local m = e.car:GetICS():GetMatrix()
        l[#l + 1] = { ref = e, p = m:GetRow(3), m = m, name = e.basename,
          mine = not (e.keep or e.home or e.block or e.guest or e.police or e.driver),
          move = function(to) e.car:GetICS():SetMatrix(to); Level:Reparent(e.car.Instance) end }
      end
      local m = Player.Car:GetICS():GetMatrix()
      l[#l + 1] = { ref = "player", p = m:GetRow(3), m = m, name = currentBasename(), mine = onFoot and not respawn,
        -- (no vehCar:Reset, which mends it)
        move = function(to) Player.Car:GetICS():SetMatrix(to); Level:Reparent(Player.Car.Instance); parkCar(true) end }
      return l
    end,
  })
  M.footwall.parked = function() return parked end  -- (the cars you left: boxes for the bust camera, play-fixes-8)
  M.footwall.nearTraffic = function(p) return M.nearTraffic(p, 25) end
  -- (what you aim at: in the store its own walls)
  function M.lineClear(a, b) if M.store.inside() then return M.store.line(a, b) end return copsight.lineClear(a, b) end
  M.footcam.init(cfg, log, {
    out = function() local s = M.gun.state(); return onFoot and s ~= nil and s.out and s.foot ~= nil end, firstPerson = function() return firstPerson end,
    lineClear = M.lineClear, footwall = M.footwall,
  })
  M.chasefix.init(cfg, log)
  M.citylife.init(cfg, log)
  M.gun.init(cfg, log, {
    hud = hudMessage, live = reactions.live, lineClear = M.lineClear, playerPos = playerPosition,
    click = M.footcam.clicks, carClick = M.mousecam.clicks,
    stolen = function() return copStolen end, crime = function(kind, pos) return W.crime(kind, pos) end,
    pedsOk = peddodge.ready, pedDown = peddodge.isActive,
    -- a pedestrian shot: down it goes; those near it dive or cower
    knockPed = function(i, p, from)
      local down = peddodge.knock(i, p.x - from.x, p.z - from.z)
      peddodge.startle(p, 12, 7, 6, 0.5)
      return down
    end,
    quarry = M.streetlife.target(M.quarry), shot = M.boom.shot, more = M.boom.more, moreHit = M.boom.moreHit,
  })
  M.footgun.init(cfg, log, {
    pos = playerPosition, fwd = function() return forwardFromHeading(heading) end, firstPerson = function() return firstPerson end,
    out = function() return M.gun.state().out end, moving = function() return moving end,
    mouse = function(from) if M.footcam.mouseAim() then return M.footcam.aim(from, M.footDt or 0, cfg.footGunRange) end end,
    -- (as turning on the spot does: updateWalking)
    face = function()
      ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
      setPedPos(pedPos)
    end,
    officer = M.footcop.target, shootOfficer = M.footcop.shot, muzzle = M.aimarm.muzzle,
  })
  M.aimarm.init(cfg, log, {
    ped = function() return onFoot and ped or nil end, pos = playerPosition, onFoot = function() return onFoot end,
    running = function() return moving == "run" end, gun = M.gun.state, hold = function() return M.footgun.hold end,
    stars = function() return W.wanted() end,
    officer = M.footcop.state, officerPed = M.footcop.ped,
    sees = function() local s = copsight.state(); return not s.active or s.seen end,
  })
  M.copguns.init(cfg, log, {
    hud = hudMessage, lineClear = copsight.lineClear, stolen = function() return copStolen end,
    officerOut = function(i) return M.footcop.isOut(i) end, tracer = M.gun.theirShot, hurt = getShot, carScale = M.upgrades.carDamageScale,
  })
  M.stunts.init(cfg, log, {
    hud = hudMessage, live = reactions.live, nearTraffic = M.nearTraffic, stolen = function() return copStolen end,
    wanted = function() return W.wanted() end, switches = function() return eStats.switches or 0 end,
    waterEntries = function() return world.carWaterStats().entered end,
    shotDamage = function() return M.copguns.state().car end,
  })
  -- burning cars, shot panic, jumping out (boom.lua, gta-boom)
  M.boom.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, live = reactions.live, playerPos = playerPosition, nearTraffic = M.nearTraffic, startle = peddodge.startle,
    lineBusy = function() local s = M.hudline.state(); return s and s.cur and s.cur.up end,
    onFoot = function() return onFoot end, busted = function() return respawn ~= nil end, health = function() return health end,
    switches = function() return eStats.switches or 0 end, stolen = function() return copStolen end, eachCop = forEachCop,
    crime = function(kind, pos) return W.crime(kind, pos) end,
    parked = function() return parked end, parkCar = leaveParkedCar, removeParked = removeParked, copyMatrix = copyMatrix,
    leftCars = M.leftCars,  -- (a roadblock's cars and the one outside home take no wreck's place)
    isParked = function(e) for _, q in ipairs(parked) do if q == e then return true end end return false end,
    modelOf = trafficBasename, canDrive = hasPlayerTuning, driverSide = driverSide, clearOfCars = clearOfCars,
    wet = function(p) return world.wetSpot(p) ~= nil end,
    carAt = M.carNear,
    repairs = function() return M.shop.stats().repairs end,  -- (paid for at a garage: the fire is out)
    -- your own car doesn't burn on a mission, a job or a chase
    exempt = function()
      return jobs.missions.active() or jobs.delivery.busy() or jobs.taxi.busy() or jobs.getaway.busy()
             or M.streetlife.busy() or M.quarry.state() ~= "none" or M.rampage.busy()
    end,
    -- the driver (officer) of a car on fire gets out and runs
    driverOut = function(kind, i, m)
      local police = kind == "cop"
      if police and M.footcop.isOut(i) then return end
      local _, half, front, back = jackCarBox(police and { kind = "police", cop = AIMAP:Police(i) } or { amb = AIMAP:Vehicle(i) })
      carjack.eject(m, half, driverSide(), playerPosition(), false, { officer = police, front = front, back = back })
    end,
    -- a blast near you on foot, and one in your own car with you in it
    blastFoot = function(hurt, dir, dist)
      if respawn or wasted or action or jack or M.entrycam.busy() then return end
      getShot(hurt, "blast")
      if not action then startDive(dir, dist) end
    end,
    waste = function()
      if respawn or wasted then return end
      health, wasted, respawn = 0, true, { kind = "wasted", t = 0, by = "blast" }
      log("WASTED")
      M.sayWasted()
    end,
  })
  M.boom.attach()
  M.quarry.init(cfg, log, {
    live = reactions.live, playerPos = playerPosition, canDrive = hasPlayerTuning, parkCar = leaveParkedCar,
    parked = function() return parked end, removeParked = removeParked, smoke = M.gun.smoke,
    label = function(model) return cfg.carJobModels and cfg.carJobModels[model] end,
  })
  M.quarry.attach()
  copStolen, lastEnterChoice, copPlaced = {}, nil, nil
  world.init(cfg, log)
  world.reset()
  world.resetCar()
  M.hudline.init(cfg, log, M.showLine1, M.line2Back)
  M.carWaterHooks = {
    findSpot = function(p) return sidewalkSpot(p) end,
    -- the game's water message left the HUD's lines mid-screen: line 1
    -- again at the bottom position (blank, no timer, if nothing is up),
    -- then the stars
    hudFix = function() M.hudline.reposition() end,
  }
  jobs.init(cfg, log, {
    hud = hudMessage, exitCar = exitCar, onFoot = function() return onFoot end, wanted = function() return W.wanted() end,
    carModel = currentBasename, carSpeed = function() return carSpeed(Player.Car) end, playerPos = playerPosition,
    parked = function() return parked end, removeParked = removeParked, canDrive = hasPlayerTuning, kerbSpot = sidewalkSpot,
    switches = function() return eStats.switches or 0 end, exits = function() return eStats.exits or 0 end,
    setWanted = function(n, why, label) W.setStars(math.min(n, W.maxStars()), why, label) end,
    lostBy = function() return W.stats().lostBy end,
    headStart = function(s) M.chasefix.headStart("a mission's getaway", s) end,
    city = cityName, parkCar = leaveParkedCar, switchCar = switchPlayerCar,
    -- (missions.lua) the police cars on duty you could take where they stand; how many you've taken; the cops called off
    copCars = function()
      local list = {}
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car and not copStolen[i] and not cop.InPursuit and not cop.IsDamagedOut and carSpeed(cop.Car) < 0.5 then
          local name = string.lower(tostring(cop.Car.CarDamage.Name))
          if canDriveModel(name) then list[#list + 1] = { i = i, pos = cop.Car:GetICS():GetPosition(), model = name } end
        end
      end
      return list
    end,
    copsTaken = function() return copStealStats.done end,
    shotDamage = function() return M.copguns.state().car end,  -- what the cops' shots did to your car so far (missions.lua)
    stolen = function() return copStolen end,
    callOff = function(message) if W.wanted() > 0 then W.stats().lostBy = "mission"; W.clearWanted(message) end end,
    -- no car standing within 7 m of a kerb spot (missions.lua)
    kerbClear = function(p)
      local clear = true
      forEachCarNear(p, 7, function() clear = false end)
      for _, e in ipairs(parked) do if e.car:GetICS():GetPosition():Dist(p) < 7 then clear = false end end
      return clear and Player.Car:GetICS():GetPosition():Dist(p) > 7
    end,
    stunts = M.stunts, carsNear = forEachCarNear,  -- (missions2.lua)
    store = function() return M.store.pos() end, loot = function() return M.store.loot() end,
    home = function() return cfg.home ~= false and M.home.pos() or nil end,  -- (offers keep clear of it)
    -- the ped's own heading on foot (route words, foot-polish), flat unit
    -- (feel: the camera's way, left and right are the picture's)
    footFwd = function() return M.footcam.on() and M.footcam.fwd() or forwardFromHeading(heading) end,
  })
  -- saved progress and the pay-off (persist.lua, payoff.lua)
  M.persist.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, lostBy = function() return W.stats().lostBy end,
    respawnKind = function() return respawn and respawn.kind or nil end, onFoot = function() return onFoot end,
    playerPos = playerPosition, packages = M.pickups.statsLine, perks = M.perks.pages,
  })
  -- upgrades and perks (upgrades.lua, perks.lua; after persist's init: they read the career)
  M.upgrades.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, switches = function() return eStats.switches or 0 end,
    shotDamage = function() return M.copguns.state().car end, burning = function() return M.boom.hot("own") end,
  })
  M.upgrades.attach()
  M.perks.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, screen = M.upgrades.screen, owned = M.upgrades.owned,
    giveVest = M.upgrades.giveVest, isTaxi = function() return cfg.taxiModels[string.lower(tostring(currentBasename()))] == true end,
    -- (as a jump another car shoved you into: stunts.lua)
    noStunt = function() local s = M.stunts.state(); s.touchAt = s.t end,
  })
  -- hidden packages and first-aid kits (pickups.lua)
  M.pickups.init(cfg, log, {
    hud = hudMessage, city = cityName, persist = M.persist, wanted = function() return W.wanted() end,
    health = function() return health end, present = M.perks.package,
    heal = function(n) health = math.min(cfg.maxHealth, health + n); return health end,
  })
  M.pickups.attach()
  -- things that happen without you; district names, news, remarks (gta-street)
  M.chatter.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, playerPos = playerPosition, city = cityName,
    onFoot = function() return onFoot end, carSpeed = function() return carSpeed(Player.Car) end, crimes = W.crimeStats,
    water = function() return world.carWaterStats().entered end,
  })
  M.contacts.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end,
  })
  M.streetlife.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, playerPos = playerPosition, city = cityName, onFoot = function() return onFoot end,
    moving = function() return moving or action ~= nil end, carSpeed = function() return carSpeed(Player.Car) end, carModel = currentBasename,
    parkCar = function(b, n, m) return leaveParkedCar(b, n, m, "guest") end, parked = function() return parked end, removeParked = removeParked,
    live = reactions.live, canDrive = hasPlayerTuning, smoke = M.gun.smoke, kerbSpot = sidewalkSpot, carContact = carContact,
    kerbClear = jobs.kerbClear, deliverCar = jobs.deliverCar, garages = jobs.garages, direction = jobs.direction,
    crime = function(kind, pos) return W.crime(kind, pos) end,
    setWanted = function(n, why, label) W.setStars(math.min(n, W.maxStars()), why, label) end,
  })
  M.streetlife.attach()
  M.payoff.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, respawning = function() return respawn ~= nil end,
    onFoot = function() return onFoot end, playerPos = playerPosition, carSpeed = function() return carSpeed(Player.Car) end,
    payOff = function(message) if W.wanted() > 0 then W.stats().lostBy = "pay-off"; W.clearWanted(message) end end,
  })
  -- the garage's shop (shop.lua): repairs, cars for sale, resprays
  M.carLabel = function(model)
    for _, c in ipairs(cfg.shopCars or {}) do if c[1] == model then return c[2] end end
    return cfg.carJobModels and cfg.carJobModels[model]
  end
  M.shop.init(cfg, log, {
    hud = hudMessage, wanted = function() return W.wanted() end, respawning = function() return respawn ~= nil end,
    busy = function() return jack ~= nil or action ~= nil or air ~= nil or M.rampage.busy() end,
    onFoot = function() return onFoot end, playerPos = playerPosition, carSpeed = function() return carSpeed(Player.Car) end,
    carModel = currentBasename, canDrive = canDriveModel, parked = function() return parked end, city = cityName,
    -- a bought car: the player car rebuilt as it at the kerb (the takeover
    -- path; the car you had is left parked), parked while you're on foot.
    -- Not a theft: no crime, no cars_stolen.
    buyCar = function(basename, variant, mtx)
      switchPlayerCar(basename, variant, mtx)
      -- yours now: a bust or a wasted respawn gives it back at the kerb
      -- (in its paint) instead of the car you started with
      if cfg.shopKeepBought then
        homeCar, M.homePaint, M.ownCar = basename, variant, true
        log("shop: the %s is your car now (respawns give it back)", basename)
        M.home.bought(basename, variant)
      end
      local ics = Player.Car:GetICS()
      ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
      if onFoot then parkCar(true) end
    end,
    -- your own car (the respawn car) and a respray of it: respawns keep
    -- the paint (play-test 22: a bust gave the bought car back in its old paint)
    homeCar = function() return homeCar end,
    keptCar = function() return cfg.shopKeepBought and M.home.kept() or nil end, carLabel = M.carLabel,
    repainted = function(basename, variant)
      if cfg.shopKeepPaint ~= false and homeCar and string.lower(tostring(basename)) == string.lower(tostring(homeCar)) then
        M.homePaint = variant
        M.home.repainted(basename, variant)
        log("shop: your %s's paint is %d now (respawns keep it)", tostring(homeCar), variant)
      end
    end,
    -- s since a cop last saw you (cop sight), else with no chasing cop near
    unseenFor = function()
      if copsight.isActive() then return copsight.state().unseenFor or 0 end
      return W.calmFor()
    end,
    -- one star less (a respray); the last one calls the cops off as losing them does
    lowerStars = function(message) return W.lowerStars(message) end,
    atHome = function() return M.home.here() or M.rampage.here() or M.store.near() end,  -- (U and N are theirs there)
  })
  -- the standing HUD, the BUSTED / WASTED scene (hudbar.lua, outcome.lua), drawn by screen.lua
  M.screen.init(cfg, log)
  M.outcome.init(cfg, log, {
    wanted = function() return W.wanted() end, respawn = function() return respawn end, crimes = function() return (W.crimeStats()) end,
    inMission = jobs.missions.active, cash = M.persist.cash, spend = M.persist.spend,
    onFoot = function() return onFoot end, gunOut = function() return M.gun.state().out end,
  })
  M.hudbar.init(cfg, log, {
    wanted = function() return W.wanted() end, maxStars = W.maxStars, info = W.info, cash = M.persist.cash,
    health = function() return health end, onFoot = function() return onFoot end, playerPos = playerPosition,
    forEachCop = forEachCop, scene = M.outcome.scene, bigMap = function() return M.hudline.mapMode() == 2 end,
  })
  -- the escape for the HUD, changing cars, star tiers, roadblocks (heat.lua)
  M.heat.init(cfg, log, {
    hud = hudMessage, when = M.hudline.when, wanted = function() return W.wanted() end, onFoot = function() return onFoot end,
    respawning = function() return respawn ~= nil end, playerPos = playerPosition, speed = function() return carSpeed(Player.Car) end,
    switches = function() return eStats.switches or 0 end, city = cityName, escape = W.escape,
    model = function() return string.format("%s:%s", string.lower(currentBasename()), tostring(Player.Car.Instance.Variant)) end,
    lastCrime = function() return W.crimeStats().last end, live = reactions.live, carsNear = forEachCarNear,
    parkCar = function(name, variant, mtx) return leaveParkedCar(name, variant, mtx, "block") end,
    removeParked = removeParked, parked = function() return parked end,
    chasing = function() local n = 0; forEachCop(function(_, cop) if cop.InPursuit then n = n + 1 end end); return n end,
    policeModel = function() return string.lower(tostring(AIMAP:Police(0).Car.CarDamage.Name)) end,
    callOffFar = W.callOffFar, offer = M.payoff.offering, mission = function() return jobs.missions.active() end,
    goals = function() return { jobs.missions.mapTarget(), jobs.getaway.mapTarget(), M.streetlife.mapTarget() } end,
  })
  -- markers, home, the car you keep, who you are (places.lua, home.lua)
  M.places.init(cfg, log, { playerPos = playerPosition })
  -- a garage's marker, hidden while a mission uses that kerb
  for _, g in ipairs(cfg.carJobs and cfg.places ~= false and jobs.garages() or {}) do
    M.places.add({ id = "garage:" .. g.name, kind = "garage", pos = g.pos, colour = cfg.garageColour or "yellow",
                   radius = cfg.shopRadius or 15, map = cfg.garageMapIconIndex or 0, visible = function()
      local t = jobs.missions.active() and jobs.missions.mapTarget()
      return not t or flatDist(t, g.pos) > (cfg.placesMissionClear or 40)
    end })
  end
  M.home.init(cfg, log, {
    hud = hudMessage, city = cityName, wanted = function() return W.wanted() end, kerbSpot = sidewalkSpot,
    playerPos = playerPosition, onFoot = function() return onFoot end, carSpeed = function() return carSpeed(Player.Car) end,
    respawning = function() return respawn ~= nil end, driverSide = driverSide,
    busy = function() return wasted or jack ~= nil or action ~= nil or air ~= nil or M.entrycam.busy() end,
    working = function() return jobs.missions.active() or require("scripts/ModtownMadness/police").active() or M.streetlife.busy() end,
    health = function() return health end, heal = function(n) health = math.min(cfg.maxHealth, health + n) end,
    ped = function() return pedName, ped and pedProp(ped, "Variant"), ped and pedProp(ped, "VariantCount") end,
    -- another person or other clothes, where you stand
    wear = function(name, variant)
      local mtx = copyMatrix(ped:GetMatrix())
      pickPed(name, variant)
      ped:SetMatrix(mtx)
      placePed(pedPos, heading)
    end,
    carModel = currentBasename, canDrive = canDriveModel, changedCar = function() return string.lower(currentBasename()) ~= string.lower(tostring(homeCar)) end,
    carPaint = function() return Player.Car.Instance.Variant end,
    label = M.carLabel,
    -- what a bust or a hospital gives back
    setCar = function(model, paint)
      homeCar, M.homePaint = model, paint
      if string.lower(currentBasename()) == string.lower(tostring(model)) then M.ownCar = true end
    end,
    parked = function() return parked end, removeParked = removeParked, parkCar = leaveParkedCar,
    clear = function(p)
      local clear = world.onTopSurface(p)
      forEachCarNear(p, 6, function() clear = false end)
      for _, e in ipairs(parked) do if e.car:GetICS():GetPosition():Dist(p) < 6 then clear = false end end
      return clear and Player.Car:GetICS():GetPosition():Dist(p) > 6
    end,
  })
  -- skittles and demolition (rampage.lua): after boom's and places' init
  M.rampage.init(cfg, log, {
    hud = hudMessage, city = cityName, wanted = function() return W.wanted() end, playerPos = playerPosition,
    onFoot = function() return onFoot end, carSpeed = function() return carSpeed(Player.Car) end,
    working = function() return M.streetlife.busy() end, makeRoom = jobs.makeRoom,
    -- U belongs to a garage or home here
    taken = function(p)
      for _, g in ipairs(jobs.garages()) do if flatDist(g.pos, p) < 30 then return true end end
      return M.home.here() or M.store.near()
    end,
    -- no other car within `gap` m
    clear = function(p, gap)
      local clear = true
      forEachCarNear(p, gap, function() clear = false end)
      for _, e in ipairs(parked) do if e.car:GetICS():GetPosition():Dist(p) < gap then clear = false end end
      return clear
    end,
    placeCar = function(p, fwd)
      placeCar(p, fwd)
      local ics = Player.Car:GetICS()
      ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    end,
  })
  -- the store (store.lua): after home's and the jobs' init
  M.store.init(cfg, log, {
    hud = hudMessage, city = cityName, kerbSpot = sidewalkSpot, playerPos = playerPosition, hidden = hiddenSpot,
    onFoot = function() return onFoot end, respawning = function() return respawn ~= nil or wasted end, camera = M.footcam.on,
    carNear = function(p)
      if M.carNear(p, cfg.enterReach) then return true end
      local s = Player.Car.CarSim.Size  -- (yours)
      local d = carContact(p, Player.Car.Instance:GetMatrix(), s.z / 2, s.z / 2, s.x / 2)
      return d ~= nil and d < cfg.enterReach
    end,
    gun = M.gun.state, wanted = function() return W.wanted() end, crime = function(kind, pos) return W.crime(kind, pos) end,
    headStart = function(s) M.chasefix.headStart("a robbery", s, true) end,
    timeOfDay = function() return tonumber(MMSTATE.TimeOfDay) or 1 end, people = M.home.people, pedName = function() return pedName end,
    health = function() return health end, heal = function(n) health = math.min(cfg.maxHealth, health + n) end,
    -- (nothing going on that a fade or the room would break; the mouse's camera is the only one the room knows)
    free = function() return onFoot and ped ~= nil and not (respawn or wasted or jack or action or air or M.entrycam.busy() or cameraOverride) and M.footcam.on() end,
    refuse = function()
      local o = M.footcop.state()
      if W.wanted() > 0 or o and o.phase ~= "back" and o.phase ~= "stand" then return "Not with cops on your tail" end
      if jobs.missions.active() or jobs.missions.picking() or jobs.delivery.busy() or jobs.taxi.busy() or jobs.getaway.busy() or M.streetlife.busy() or M.quarry.state() ~= "none"
         or M.rampage.busy() or require("scripts/ModtownMadness/police").active() then return "Not in the middle of a job" end
    end,
    -- into the room and out of it again. Out: the search for the ground goes
    -- on once you stand at the door (on at once it would look from the room)
    enter = function(p, h)
      M.footwall.room = M.store
      hookSnap(false)
      placePed(p, h)
    end,
    leave = function(p, h)
      M.footwall.room = nil
      placePed(p, h)
      hookSnap(true)
      placePed(p, h)
    end,
  })
  M.store.attach()
  M.gun.attach()  -- (after the store: its walls were painted over the crosshair)
  M.places.attach()
  M.screen.attach()  -- (after everything that draws in the world: over it)
  -- per-city config values (cfg.cityTuning; no new local here: main.lua was
  -- at Lua's 200-local limit)
  require("scripts/ModtownMadness/citytune").apply(cfg, cityName(), log)
  require("scripts/ModtownMadness/dents").apply(cfg, log)
  M.doors.reset()
  M.drivefeel.init(cfg, log)
  M.mousecam.init(cfg, log, {
    bigMap = function() return M.hudline.mapMode() == 2 end,
    gunOut = function() local g = M.gun.state(); return g ~= nil and g.out and not g.foot and not g.looking end,
  })
end

-- Take the cars left behind out of the level's rooms before it is torn down,
-- so the level doesn't hold instances that Lua owns.
local function onStateEnd()
  M.aimarm.reset()
  M.jackanim.reset()
  M.doors.reset()
  M.entrycam.cancel("level end")
  M.citylife.stop()
  M.store.drop("level end")
  M.footwall.room = nil
  M.outcome.stop()  -- (no black left behind)
  jobs.stop()
  M.heat.stop()
  M.streetlife.stop("level end", true)
  M.rampage.stop("level end")  -- (before the career is saved)
  M.persist.stop()  -- (saves)
  for _, e in ipairs(parked) do pcall(hideStandIn, e) end
  parked = {}
end

local function onReset()
  if M.store.drop("reset") then M.footwall.room = nil; hookSnap(true) end
  if M.gun then M.gun.stopLooking() end
  M.mousecam.reset()
  M.footcop.putAway("reset")
  M.boom.onReset()
  M.streetlife.stop("reset", true)
  M.rampage.stop("reset")
  respawn = nil
  M.aimarm.reset()
  if jack then  -- (carjack-anim: the driver let go, your feet on the ground, the cop back on duty)
    if jack.anim then M.jackMovesOver() end
    if jack.target.kind == "police" then unretireCop(jack.target.index) end
  end
  M.jackanim.reset()
  M.doors.shut()
  jack = nil
  -- (reset in the middle of a jump, a dive or WASTED: left on, E did
  -- nothing from then on, "in the air" in the car)
  -- (nor did your feet follow the ground, and the body hung where it was)
  if air or (action and action.fly) then hookSnap(true) end
  action, air = nil, nil
  if onFoot and ped then ped:Stop(); ped:SetPosition(hiddenSpot); ped:Update() end
  if wasted then health, wasted = cfg.maxHealth, false end
  M.entrycam.cancel("reset")
  if onFoot then
    onFoot = false
    parkCar(false)
    restoreCamera()
  end
end

-- the camera shot over getting in and out (entrycam.lua): what it needs of
-- the on-foot state here (closures, no new locals: it was at the 200-local limit)
M.doors.init(cfg, log)
M.jackanim.init(cfg, log, {
  doorSide = M.entrycam.doorSide, release = carjack.release, doors = M.doors,
  camera = function(m, front, back, half, side, along, open) return (M.entrycam.plan(m, front, back, half, side, along, open)) end,
})
M.entrycam.init(cfg, log, {
  cameraOverride = function() return cameraOverride end,
  wanted = function() return W.wanted() end,
  readInput = function() return readInput() end,
  driverSide = function() return driverSide() end,
  ped = function() return ped end,
  pedPos = function() return pedPos end,
  moving = function() return moving end,
  setMoving = function(m) moving = m end,
  -- (at the door on the way in: the camera stays where you had it)
  placePed = function(pos, h) local s = M.entrycam.state(); placePed(pos, h, s ~= nil and s.kind ~= "exit") end,
  -- the body turned to the heading (placePed only moves it)
  orient = function()
    ped:SetMatrix(lookAtMatrix(pedPos, pedPos + forwardFromHeading(heading)))
    setPedPos(pedPos)
  end,
  -- after a step: the feet on the ground, our copy of the position
  syncPed = function()
    if moving and ownSnap() then setPedPos(ped:GetMatrix():GetRow(3)) end
    pedPos = ped:GetMatrix():GetRow(3)
  end,
  -- a car body (any: yours, one you left, traffic, police) within `gap` of
  -- `p`, but not the one centred within 1 m of `skip`
  carAt = function(p, gap, skip)
    local found = false
    local function test(m, front, back, side)
      if skip then
        local c = m:GetRow(3)
        if (c.x - skip.x) ^ 2 + (c.z - skip.z) ^ 2 < 1.0 then return end
      end
      local d = carContact(p, m, front, back, side)
      if d and d < gap then found = true end
    end
    local s = Player.Car.CarSim.Size
    test(Player.Car.Instance:GetMatrix(), s.z / 2, s.z / 2, s.x / 2)
    for _, e in ipairs(parked) do
      local z = e.car.CarSim.Size
      test(e.car:GetICS():GetMatrix(), z.z / 2, z.z / 2, z.x / 2)
    end
    forEachCarNear(p, 12, function(_, m, _, front, back, side) test(m, front, back, side) end)
    return found
  end,
  -- the on-foot camera back at once (a shot ended on foot)
  cameraBack = function() if onFoot and not cameraOverride then updateCamera() end end,
  -- (foot-feel) where updateCamera put the orbit camera last ({ target, cam }); first person?
  orbit = function() return M.orbitAim end,
  firstPerson = function() return firstPerson end,
})

-------------------------------------------------------------------------------
-- API for other mods and automated tests
-------------------------------------------------------------------------------
M.api = {
  exitCar = exitCar,
  -- tests: the old instant takeover (any traffic car within reach, no
  -- carjack, always wanted); the real E key goes through the carjack
  enterCar = function() return enterCar(true) end,
  -- carjacking (tests): the module (drivers(), stats()), counters, the one in progress
  carjack = carjack,
  jackStats = function() return jackStats end,
  jackInProgress = function() return jack ~= nil end,
  setJackFall = function(f) jackFall = f end,
  -- stealing police cars (tests): counters { started, done, aborted, refused,
  -- rehidden, restored, last, lastRefused, lastAbort }; the stolen cops
  -- { [index] = { hidden, basename, recancelled, ... } }; where one's car is kept
  copStealStats = function() return copStealStats end,
  -- the siren module (tests: state(), stats(), capped(), toggle(), set())
  siren = siren,
  stolenCops = function() return copStolen end,
  copHideSpot = function(i) return copHideSpot(i) end,
  -- tests: what the last E on foot chose from ({ target, cands = { kind, index, dist, score }, refused })
  lastEnterChoice = function() return lastEnterChoice end,
  crimes = function() return W.crimes() end,  -- every crime: { kind, seen, copDist }
  isOnFoot = function() return onFoot end,
  isFirstPerson = function() return firstPerson end,
  getPosition = function() return pedPos end,
  getHeading = function() return heading end,
  getPedName = function() return pedName end,
  setVirtualInput = function(inp) virtualInput = inp end,
  -- tests: put the on-foot player somewhere
  -- (a camera shot over getting in or out is dropped first: the ped is somewhere else now)
  placePed = function(pos, h)
    if not onFoot then return end
    if M.entrycam.busy() then M.entrycam.cancel("ped placed") end
    placePed(pos, h or heading)
  end,
  -- tests: the pedScriptedPed itself (teleport-crash checks)
  getPed = function() return ped end,
  ownGroundSnap = function() return ownSnap() end,
  -- tests: start the busted / wasted respawn now (the real respawn path)
  copguns = function() return M.copguns end,
  heat = M.heat,  -- (heat.lua: state(), lost(), place(), clearBlock(), spotAt(), ahead())
  forceRespawn = function(kind) if not respawn then respawn = { kind = kind or "wasted", t = 0 } end end,
  -- tests: stop the mod driving the camera
  setCameraOverride = function(on) cameraOverride = on end,
  getHealth = function() return health end,
  getWanted = function() return W.wanted() end,
  raiseWanted = function(reason) W.raiseWanted(reason or "test") end,
  -- a crime at pos (default: where you are): counts only when a cop sees it
  -- (or it's serious); kinds in config.lua `crimes` ("car_steal", "carjack",
  -- "ped_hit", "traffic_hit", "cop_ram", "cop_car_steal"; others count crimeDefaultHeat).
  -- Returns true when it counted.
  crime = function(kind, pos) return W.crime(kind, pos) end,
  getHeat = function() return W.heat() end,
  crimeStats = function() return W.crimeStats() end,
  -- the wanted level's rules right now (for tests and other mods)
  wantedInfo = function() return W.info() end,
  isDown = function() return action ~= nil end,
  lastFly = function() return M.lastFly end,  -- the last jump out: frame, waits, h, top (bail-fly)
  respawnPending = function() return respawn and respawn.kind or nil end,
  lastRespawn = function() return lastRespawn end,
  leftCars = function() return M.leftcars end,
  parkCar = leaveParkedCar, removeParked = removeParked, parkedCars = function() return parked end,
  getCarName = function() return Player.Car.CarDamage.Name end,
  isInAir = function() return air ~= nil end,
  wantedStats = function() return W.stats() end,
  copSteerStats = function() return W.copSteerStats() end,
  canJump = function() return canJump() end,
  reactions = reactions, -- tests: heldCars(), stats(), isHeld(i)
  peddodge = peddodge,   -- tests: stats(), activeList(), isActive(i), supported()
  copsight = copsight,   -- tests: state(), stats(), status(), roadDistance(p), lineClear(a, b)
  copblock = copblock,   -- tests: stats() -> counters, current blocker
  isRunning = function() return moving == "run" end,
  getPedVariant = function() return ped and pedProp(ped, "Variant"), ped and pedProp(ped, "VariantCount") end,
  -- cars left behind: list of { car = vehCar, basename = ..., variant = ... }
  getParkedCars = function() return parked end,
  -- tests: turn the on-foot player to face a world heading (radians)
  setHeading = function(h) heading = h; M.footcam.place(h) end,
  -- tests: where a respawn of `kind` from `here` would go (no side effects)
  respawnSpotFor = function(kind, here) return pickRespawnSpot(kind, here) end,
  -- tests: cops sent back at the last respawn { reset, left }; deep water { room, level, depth, inFor, drowned }
  respawnStats = function() return W.stats().respawnCops or { reset = 0, left = 0 } end,
  waterStats = function() return world.waterStats() end,
  -- a car in the water: { entered, spots, resets, origin, hudFixed, lastSpot, lastReset }
  carWaterStats = function() return world.carWaterStats() end,
  -- tests: is this spot on the city's top surface (respawn spot rule)?
  onTopSurface = function(p) return world.onTopSurface(p) end,
  -- tests: E presses seen { presses, handled, ignored = { [why] = n } }
  inputStats = function() return eStats end,
  -- tests: the matrix the on-foot camera orbits, and the camera's own
  -- target saved for when you get back in
  cameraTargets = function() return camTarget, savedTarget end,
  -- tests: the old way (a fresh Lua matrix every frame), to show the bug
  setUnsafeCameraTarget = function(on) unsafeCamTarget = on end,
  -- car-theft orders (jobs.lua; tests: order(), state(), session(), postOrder(model), setGarage(pos))
  jobs = jobs,
  -- saved progress (persist.lua; tests: data(), useFile(path), stats(), state(), cashText(), statsPages())
  -- and the pay-off at a garage (payoff.lua; tests: stats(), state(), price(stars))
  persist = M.persist,
  payoff = M.payoff,
  -- tests: every line-1 message from now on goes to fn(text, seconds) (nil: stop)
  watchHud = function(fn) M.hudWatch = fn end,
  -- HUD line 1 (hudline.lua): its state { cur, queue, stats }, and a message posted as the mod does
  hudLine = function() return M.hudline.state() end,
  hudMessage = function(text, seconds, kind, key, now) hudMessage(text, seconds, kind, key, now) end,
  -- the garage's shop (shop.lua; tests: stats(), state(), offer(i), repairPrice(dmg), paints(name), kerbSpot(g, here))
  shop = M.shop,

  -- tests: call the cops off as losing them does
  clearWanted = function(message) if W.wanted() > 0 then W.clearWanted(message or "test") end end,
  -- tests: cars you changed into (takeovers and respawns)
  carSwitches = function() return eStats.switches or 0 end,
  -- the camera shot over getting in and out (entrycam.lua): busy(), state(), stats(), plan()
  -- (busy: getting in or out by a door that opens too, jackanim.lua)
  entryCam = function()
    return setmetatable({ busy = function() return M.entrycam.busy() or jack ~= nil and (jack.swap ~= nil or jack.target.kind == "out") end },
                        { __index = M.entrycam })
  end,
  -- walls on foot (footwall.lua): stats(), walls(), walkDir(feet, dir), camera(...)
  footWall = function() return M.footwall end,
  shoveGuard = function() return M.shoveguard end,
  -- (hitch) the list of near traffic round the ped, and where that is
  nearTraffic = function() return onFoot and pedPos and M.nearTraffic(pedPos, 12), pedPos end,
  -- shooting (gun.lua; on foot with footgun.lua): state(); for missions
  -- onHit(name, fn(hit)) and prefer(kind, index): see there
  gun = function() return M.gun end,
  -- the standing HUD, titles, the BUSTED / WASTED scene (gta-hud)
  screen = M.screen, hudBar = M.hudbar, outcome = M.outcome,
  copgunHurt = getShot, carHurt = function() getHit(v(6, 0, 0), "a test") end,  -- (tests)
  quarry = function() return M.quarry end,
  boom = function() return M.boom end,  -- burning cars, shot panic, jumping out (boom.lua): state()
  -- jumps and near misses (stunts.lua): state(), trace
  stunts = function() return M.stunts end,
  -- hidden packages and first-aid kits (pickups.lua): state(), found(city), spots(city)
  pickups = function() return M.pickups end,
  cityLife = function() return M.citylife end,  -- (citylife.lua): state()
  footLost = function() return M.footLost or 0 end,  -- (tests: times put back from nowhere)
  -- upgrades and perks (upgrades.lua, perks.lua): state()
  upgrades = function() return M.upgrades end,
  perks = function() return M.perks end,
  -- floating markers (places.lua), home (home.lua)
  places = function() return M.places end,
  home = function() return M.home end,
  -- (gta-street) things that happen without you: state(), force(kind); names, news and remarks: state()
  streetlife = function() return M.streetlife end,
  chatter = function() return M.chatter end,
  rampage = function() return M.rampage end,  -- (gta-rampage): state(), record(id)
  contacts = function() return M.contacts end,
  setHealth = function(h) health = tonumber(h) or health end,  -- (tests; play.ps1 passes text)
  -- a cop on foot (footcop.lua): state(), stats()
  footCop = function() return M.footcop end,
  aimArm = function() return M.aimarm end,
  -- (cam-polish) where updateCamera put the on-foot orbit camera last: { target, cam }
  orbit = function() return M.orbitAim end,
  -- (play-fixes-5) the last getting-out spot check: { side, refused, water }
  mouseCam = function() return M.mousecam end,
  driveFeel = function() return M.drivefeel end,
  footCam = function() return M.footcam end,  -- (footcam.lua): state()
  exitInfo = function() return { side = eStats.exitSide, refused = eStats.exitRefused, water = eStats.exitWater } end,
}

M.onUpdate = onUpdate
M.onStateBegin = onStateBegin
M.onStateEnd = onStateEnd
M.onReset = onReset
-- car-theft orders (jobs.lua): the garage on the HUD map while it draws,
-- and the session's total across the Lua reload at each level end (the
-- hook keeps it in memory for the game's lifetime)
M.onRenderHudmap = function() M.places.renderMap(); jobs.renderMap() end
-- (and the career: persist.lua reads its file again, this is the fallback)
M.serialize = function()
  local d = jobs.saveSession()
  d.career = M.persist.snapshot()
  return d
end
M.deserialize = function(data)
  jobs.loadSession(data)
  if type(data) == "table" then M.persist.restore(data.career) end
end

-- crash-log: the hook (modtown crash-log build) calls every function in the
-- global ModtownCrashNotes when the game reports "CollideSegment: Primitive
-- too large" and logs what it returns: where you are and who is around
ModtownCrashNotes = ModtownCrashNotes or {}
ModtownCrashNotes.mod = function()
  local pos = playerPosition()
  local near, chasing = 0, 0
  forEachCop(function(_, cop)
    if cop.Car.Instance:GetMatrix():GetRow(3):Dist(pos) < 60 then near = near + 1 end
    if (cop.PoliceState or 0) ~= 0 then chasing = chasing + 1 end
  end)
  local cam = "other"
  for _, name in ipairs({ "NearCam", "FarCam", "IndCam", "DashCam", "PovCam", "XCam", "FreeCam", "PointCam" }) do
    local ok, yes = pcall(function() return Player.CamView:IsCurrentCamera(Player[name]) end)
    if ok and yes then cam = name; break end
  end
  local carPos = Player.Car.Instance:GetMatrix():GetRow(3)
  return string.format("%s at (%.1f, %.1f, %.1f), car at (%.1f, %.1f, %.1f), stars %d, cops %d (%d within 60 m, %d with PoliceState ~= 0), camera %s%s%s%s",
    onFoot and "on foot" or "in a car", pos.x, pos.y, pos.z, carPos.x, carPos.y, carPos.z, W.wanted(), AIMAP.NumPolice, near, chasing,
    cam, Player.CamView.IsTransitioning and " (in transition)" or "", cameraOverride and ", left to the test" or "",
    respawn and (", respawn pending: " .. tostring(respawn.kind)) or "")
end

-- game modes (modes.lua): off in multiplayer and in the modes config.lua
-- turns off; wraps the hooks above and adds onModLoaded and api.modeInfo
require("scripts/ModtownMadness/modes").guard(M, cfg, log)

return M
