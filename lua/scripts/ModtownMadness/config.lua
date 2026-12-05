-- Modtown Madness 2: tunable settings.
-- Everything here can be changed without touching the mod's logic.

return {
  -- keys (DirectInput codes, see lua/dinput_keys.lua)
  enterExitKey = DIK_E,

  -- getting out / in
  maxExitSpeed = 3.0,     -- m/s; can't get out of a car moving faster
  enterDistance = 4.0,    -- m; how close to the car you must be to get in
  exitSideOffset = 2.2,   -- m; where you appear, to the car's left

  -- walking
  turnRate = 2.6,         -- radians per second at full steering
  lookAhead = 2.0,        -- m; how far ahead the walk target is placed
  inputDeadzone = 0.15,   -- ignore throttle/brake/steering below this
  wallCheckDistance = 0.8, -- m; stop when a wall is closer than this
  wallCheckHeight = 1.0,  -- m above the feet to cast the wall ray

  -- third-person camera
  camDistance = 4.5,      -- m behind the pedestrian
  camHeight = 2.0,        -- m above the feet
  camLookHeight = 1.2,    -- m above the feet the camera aims at

  -- first-person camera
  eyeHeight = 1.65,       -- m above the feet
  eyeForward = 0.25,      -- m in front of the body centre
}
