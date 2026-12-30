-- Modtown Madness 2: GTA-style driving (feel branch).
--
-- The work is in our hook (mm2hook/modtown.patch, vehDriveFeel; Lua:
-- driveFeel), round each step of the game's own car physics:
--   * steering that builds up and comes back, less lock at speed, and front
--     wheels that turn into a slide by themselves (feelSteer);
--   * the handbrake swings the tail round, the arrows hold the slide or let
--     it go, the throttle keeps its speed, a spin is caught (feelSlide);
--   * stronger brakes (feelBrakes); in the air it levels out (feelLand); one
--     side up a wall it comes back down on its wheels (feelRoll).
-- All of it is worked out from the car's own values, and those are put back
-- after every step: nothing to undo here, whoever changes the car next
-- (upgrades, damage, another car) finds and changes the stock ones.
--
-- This only hands over config.lua's feel* values and says, every frame, for
-- which car: yours, and only while you drive it. Not asked for half a second
-- (a script error, the level's end), it is the stock car again. With
-- driveFeel = false, or a hook without it, the driving is 0.4.0's.
-- With a wheel, joystick, gamepad or the mouse as control the steering isn't
-- smoothed (it is already), the rest works.

local F = {}

local cfg, log = nil, function() end

local VALUES = {
  { "Steer", "feelSteer" }, { "Slide", "feelSlide" }, { "Brakes", "feelBrakes" }, { "Land", "feelLand" }, { "Roll", "feelRoll" },
  { "SteerBuild", "feelSteerBuild" }, { "SteerBack", "feelSteerBack" }, { "SteerFast", "feelSteerFast" }, { "FastSpeed", "feelFastSpeed" }, { "TurnGrip", "feelTurnGrip" },
  { "SpinRate", "feelSpinRate" }, { "SpinGrip", "feelSpinGrip" }, { "MinSpeed", "feelMinSpeed" },
  { "SlideAngle", "feelSlideAngle" }, { "SlideGrip", "feelSlideGrip" }, { "CatchGrip", "feelCatchGrip" }, { "CatchFrom", "feelCatchFrom" },
  { "Counter", "feelCounter" }, { "SlideKeep", "feelSlideKeep" }, { "YawMost", "feelYawMost" },
  { "SlideHold", "feelSlideHold" }, { "SpinTyres", "feelSpinTyres" }, { "SlideTyres", "feelSlideTyres" },
  { "BrakeExtra", "feelBrakeExtra" }, { "LandHelp", "feelLandHelp" }, { "LandPitch", "feelLandPitch" }, { "RollHelp", "feelRollHelp" }, { "RollFrom", "feelRollFrom" },
}

function F.available() return type(driveFeel) == "table" and type(driveFeel.Drive) == "function" end
function F.on() return F.available() and cfg ~= nil and cfg.driveFeel == true end

-- config.lua's values to the hook (again after changing them: tests)
function F.apply()
  if not F.available() then return end
  for _, k in ipairs(VALUES) do
    if cfg[k[2]] ~= nil then driveFeel[k[1]] = cfg[k[2]] end
  end
end

function F.init(config, logger)
  cfg, log = config, logger or log
  F.apply()
  if F.available() then log("drivefeel: %s", cfg.driveFeel and "on" or "off")
  elseif cfg.driveFeel then log("drivefeel: this hook has none") end
end

-- every frame, whatever state you're in. driving: in the car, in control
function F.update(driving)
  if not F.available() then return end
  driveFeel.Drive(Player.Car, cfg.driveFeel == true and driving == true)
end

return F
