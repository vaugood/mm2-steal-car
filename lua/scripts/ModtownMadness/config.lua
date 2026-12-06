-- Modtown Madness 2: tunable settings.
-- Everything here can be changed without touching the mod's logic.

return {
  -- keys (DirectInput codes, see lua/dinput_keys.lua)
  enterExitKey = DIK_E,
  diveKey = DIK_LCONTROL, -- dive left, or right while steering right
  jumpKey = DIK_LSHIFT,

  -- who you are on foot
  newPedEachExit = true,  -- a different random pedestrian every time you get out

  -- jumping (needs the modtown mm2hook build: pedScriptedPed.SnapToGround)
  jumpSpeed = 4.2,        -- m/s straight up at take-off (about 0.9 m high)
  gravity = 9.8,          -- m/s^2
  walkSpeed = 2.1,        -- m/s forward carried into a jump while walking
  runSpeed = 6.5,         -- m/s forward carried into a jump while running

  -- getting out / in
  maxExitSpeed = 3.0,     -- m/s; can't get out of a car moving faster
  enterReach = 2.0,       -- m from the car's body; how close you must be to get in
  exitSideOffset = 2.2,   -- m; where you appear, to the car's left

  -- cars you leave behind when you take another one
  maxParkedCars = 3,      -- the oldest left car disappears past this many
  parkedSimRange = 150,   -- m; left cars this close to you get physics (can be pushed)

  -- walking
  turnRate = 2.6,         -- radians per second at full steering
  lookAhead = 2.0,        -- m; how far ahead the walk target is placed
  inputDeadzone = 0.15,   -- ignore throttle/brake/steering below this
  wallCheckDistance = 0.8, -- m; stop when a wall is closer than this
  wallCheckHeight = 1.0,  -- m above the feet to cast the wall ray

  -- diving and getting hit by cars
  diveDistance = 4.4,     -- m sideways; the dive animations cover about this
  maxHealth = 100,
  hitMinSpeed = 3.0,      -- m/s; slower cars just nudge past
  hitPedRadius = 0.4,     -- m; added to the car's own size
  hitDamagePerMps = 4.0,  -- health lost per m/s of the car's speed
  knockPerMps = 0.25,     -- m thrown per m/s of the car's speed
  knockMax = 7.0,         -- m
  hitScanRadius = 12.0,   -- m; only cars this close are checked

  -- wanted level
  maxWanted = 3,
  alertRange = { 250, 450, 800 }, -- m; cops this close join the chase, per star
  escapeDistance = 120,   -- m; no chasing cop this close...
  escapeTime = 10.0,      -- s ...for this long and you've lost them
  bustDistance = 10.0,    -- m between car centres; a cop this close...
  bustSpeed = 2.0,        -- m/s ...while you're slower than this (or on foot)...
  bustTime = 2.0,         -- s ...for this long: busted
  copCooldown = 20.0,     -- s cops ignore you after you're busted or escape
  starEvery = 40.0,       -- s of chase before the wanted level goes up a star

  -- busted / wasted: respawn on foot, own car parked at the kerb beside you
  respawnDelay = { busted = 2.5, wasted = 2.0 }, -- s between the message and the cut
  respawnCarKerb = 0.4,   -- 0 = outer traffic lane, 1 = pedestrians' sidewalk line
  respawnPedAhead = 4.0,  -- m along the pavement from the parked car
  respawnMinSegment = 8.0, -- m; ignore sidewalk segments shorter than this (corners)
  respawnMaxSlope = 0.03, -- rise per metre; steeper pavements are skipped (the car would roll)
  respawnJunctionClear = 20.0, -- m; keep this far from the junctions at a road's ends
  respawnFallbackDistance = 80, -- m; cities without spots: nearest pavement this far off
  -- per city (level name): anchors {x, z, label}; the nearest one of the
  -- right kind is used, snapped to the closest sidewalk. Picked from the
  -- AI map's intersections, not from real buildings.
  respawnSpots = {
    sf = {
      hospital = { { -745.8, 48.3, "hospital" }, { -1189.3, 1022.2, "hospital" }, { -1756.7, -791.9, "hospital" } },
      police   = { { -651.3, -737.6, "police" }, { -41.7, 25.4, "police" }, { -1312.0, 48.2, "police" } },
    },
  },

  -- third-person camera
  camDistance = 4.5,      -- m behind the pedestrian
  camHeight = 2.0,        -- m above the feet
  camLookHeight = 1.2,    -- m above the feet the camera aims at

  -- first-person camera
  eyeHeight = 1.65,       -- m above the feet
  eyeForward = 0.25,      -- m in front of the body centre
}
