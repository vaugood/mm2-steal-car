-- Modtown Madness 2: tunable settings.
-- Everything here can be changed without touching the mod's logic.

return {
  -- game modes the mod runs in (modes.lua; PLAN.md "Game modes"). Only
  -- Cruise is tested: in races every feature would get in the way (getting
  -- out mid-race, cops raising and busting you, traffic held for the
  -- player, the car-theft order on the race HUD), so the whole mod stays
  -- unloaded there. Turning a race mode on runs everything as in Cruise,
  -- untested. Multiplayer is always off unless `multiplayer` is true: the
  -- mod can't sync its pedestrian, cops or cars to other players.
  -- (Read when the mod loads, at each level start: edit, then start a level.)
  modesEnabled = {
    cruise = true,
    blitz = false,
    checkpoint = false,
    circuit = false,
    crashcourse = false,
    cnr = false,           -- Cops 'n Robbers (multiplayer only)
    multiplayer = false,   -- any mode while in a network session
  },

  -- Lua's garbage (docs/lua-api-notes.md): left to Lua, up to ~180 MB piled
  -- up and froze the game for 0.1-0.45 s every few seconds.
  gcEvery = 512,            -- kB of new garbage between clean-ups, ~4 ms each (false = Lua's own way)
  gcEveryChase = 1024,      -- the same with gcChaseStars or more: few frames have 4 ms to spare then (false = gcEvery)
  gcChaseStars = 3,

  -- keys (DirectInput codes, see lua/dinput_keys.lua)
  enterExitKey = DIK_E,
  diveKey = DIK_LCONTROL, -- dive left, or right while steering right
  jumpKey = DIK_LSHIFT,

  -- who you are on foot
  newPedEachExit = false, -- true: a different random pedestrian every time you get out (gta-home: one person, home.lua)

  -- jumping (needs the modtown mm2hook build: pedScriptedPed.SnapToGround)
  jumpSpeed = 4.2,        -- m/s straight up at take-off (about 0.9 m high)
  gravity = 9.8,          -- m/s^2
  walkSpeed = 2.1,        -- m/s forward carried into a jump while walking
  runSpeed = 6.5,         -- m/s forward carried into a jump while running

  -- getting out / in
  maxExitSpeed = 3.0,     -- m/s (about 7 mph, a slow roll); can't get out of a car moving faster
  enterReach = 2.0,       -- m from the car's body; how close you must be to get in
  -- (play-fixes-6, play-test 27) E with a car's body a little beyond
  -- enterReach (up to this much more) says so on line 1 instead of nothing
  -- (E 2.1-2.6 m from the body, 3.7-5 m from the car's centre, did nothing).
  -- false: nothing, as before
  enterHint = 2.5,        -- m past enterReach
  enterHintText = "Get closer to the car",
  exitSideOffset = 2.2,   -- m; where you appear, to the car's left
  -- (play-test 23) the spot is checked: a ray from the car's centre to it at
  -- knee height must be clear and the ground there near the road's height;
  -- else the right side, then (a car on its side, a roof against a wall)
  -- the roof side, the underside, ahead, behind (world.exitSpot)
  exitSafeSpot = true,    -- false: always the car's left, even down through the road (a car on its side)
  respawnOneCar = true,     -- a bust or the hospital gives your own car back: it goes from where you left it
  exitToPavement = true,    -- at a garage you get out on the pavement's side; a car delivered puts you on it. false: the driver's door
  exitEndOffset = 3.2,    -- m from the car's centre ahead / behind
  exitCheckHeight = 0.8,  -- m above the road for the ray
  exitMaxStep = 1.0,      -- m the ground at the spot may differ from the road under the car
  -- (play-fixes-5, play-test 25) the spot must be dry: getting out at the
  -- end of sf's pier put the ped on the lip, 0.1 m under the bay's level,
  -- and it drowned. A spot whose ground (or the ground exitWaterProbe m
  -- round it) is under the water level of a water room there plus
  -- exitWaterMargin is refused like a wall; the other side and the rest
  -- are tried; none dry: you stay in ("No dry ground to get out on"). The
  -- exit shot's step ahead is checked the same way (world.wetSpot)
  exitDry = true,         -- false: water isn't checked (the old way: you could drown getting out)
  exitWaterMargin = 0.3,  -- m the ground must be above the water level
  exitWaterProbe = 0.6,   -- m round the spot also checked (out from the car, ahead, behind)
  -- (play-fixes-6, play-test 27) refused that way, then the car's origin
  -- dips: the game's "Sleep with the fishes!" replaced "No dry ground to
  -- get out on" (E did nothing, no message, at the sf pier's end). Said
  -- again once, exitWaterSayAfter s after the dip (within 3 s of the E).
  -- false: once only
  exitWaterSayAgain = true,
  exitWaterSayAfter = 0.3, -- s
  exitNoRoadDrop = 0.5,   -- m under the car's centre taken as the road when there's none under it (nose over an edge)
  -- (cam-polish) with no road under the car, a side's ray starts from the
  -- ground at its spot when that is a ledge over the road taken (a car
  -- slid a little off the sf pier's lip: its rays from the road taken hit
  -- the lip, "wall at 3.2 m", and every side was refused)
  exitLedge = true,       -- false: the rays start at the road taken, as in play-fixes-5
  exitLedgeRise = 0.6,    -- m over the car's centre a ledge may be (higher: a wall)
  -- which car E takes when several are within enterReach: the lowest
  -- "distance to its body + penalties - bonus" (main.lua nearestEnterableCar)
  enterOwnBonus = 1.0,    -- m; your own car and the cars you left count as this much nearer
  enterFacingPenalty = 0.6, -- m added for a car straight behind you (less the more you face it)
  enterMovingPenalty = 0.5, -- m added for a car that's still rolling (over 0.3 m/s)
  -- (play-test 24) your own car (or one you left) behind you, over
  -- enterOwnBehindCos off the way you face, gets no enterOwnBonus against a
  -- car within enterFaceAheadCos of the way you face: between the two, E
  -- takes the one you face when it's about as near. With your car beside or
  -- ahead of you, or the other car not ahead, the bonus counts as before.
  enterFaceOverride = true, -- false: the bonus always counts (E took your car behind you)
  enterOwnBehindCos = -0.25, -- cos of the angle: your car is "behind you" past ~105 degrees
  enterFaceAheadCos = 0.5,  -- ...and the other car "ahead" within 60 degrees
  enterMaxHeight = 3.0,   -- m between your feet and a car's centre, up or down; reach is
                          -- flat, so without this E took cars on the street above a Tube platform
  footRawPedals = true,   -- on foot read the pedals unswapped (a car left in reverse swaps
                          -- them: UP walked backwards); false = the old reading (tests)

  -- (enter-camera) a fixed camera shot over getting in and out, as MM2 has no
  -- door animations: the camera cuts to a low spot on the far side of the
  -- car so its body hides the door while the ped steps to it (in) or from it
  -- (out); then the swap and the usual camera (entrycam.lua). The far side
  -- is tried first, then its front and back corners; none clear: no shot.
  -- A carjack / police car steal has its own pause (carjackPause): the shot
  -- runs over it, no extra wait.
  enterCamShot = true,      -- false: no shot, in and out at once as before
  enterCamShotTime = 0.8,   -- s; getting into your own car or one you left
  exitCamShotTime = 0.8,    -- s; getting out
  enterCamShotWantedTime = 0, -- s at 1+ wanted stars (in or out); 0 = no shot then (chases stay quick)
  enterCamSkipKeys = true,  -- E or a fresh press of the accelerator ends a shot at once (in / out now)
  enterCamDistance = 3.5,   -- m out from the car's far side...
  enterCamAlong = 1.0,      -- m ...this far towards its front (a three-quarter view)...
  enterCamHeight = 1.1,     -- m ...and this high above the road (low: the car's body hides the door)
  enterCamLookHeight = 1.0, -- m above the road the camera aims at...
  enterCamLookSide = 0.5,   -- ...this far (x half the car's width) from its centre towards the door
  enterCamCornerOut = 2.5,  -- m out from the far side for the corner spots...
  enterCamCornerAlong = 1.5, -- m ...and this far past the front / back bumper
  enterCamClearance = 0.5,  -- m of open space needed behind the camera spot (not against a wall)...
  enterCamRoom = 0.8,       -- m ...and all round it (a building's corner next to it filled the view)
  enterCamHighCheck = 1.4,  -- m above the camera the car-to-spot ray is checked again (overhangs)
  enterCamMaxStep = 1.0,    -- m the ground under the camera may differ from the road under the car
  enterCamCarGap = 1.2,     -- m; no shot from a spot this close to another car's body (one 0.6 m
                            -- off filled half the screen, play-test)...
  enterCamCarLineGap = 0.2, -- m ...nor with another car's body this close to its line of sight
  enterCamDoorGap = 0.45,   -- m out from the car's side where the ped stands at the door...
  enterCamDoorForward = 0.3, -- m ...and this far ahead of the car's centre
  enterCamJackDoorGap = 1.0, -- m; a carjack on the driver's side: the ped stops this far out (the driver gets out there)
  enterCamMoveLimit = 0.4,  -- m the car may move during the shot; more: in at once if still in reach, else cancelled
  exitCamWalkDelay = 0.15,  -- s the ped stands at the door before it steps out
  exitCamStepAhead = 0.6,   -- m; it steps out to the exit spot this far ahead (if clear), out from behind the car
  -- (foot-feel) the exit shot's end eases into the on-foot camera instead of
  -- a cut: the camera glides from the shot's spot to behind the ped, over
  -- the car's roof when the car is in the straight way; you have control
  -- all the while. A wall or a car on the way: the cut, as before.
  exitCamBlend = true,      -- false: the hard cut from the shot to the on-foot camera
  exitCamBlendTime = 0.45,  -- s the glide takes
  exitCamBlendLift = 0.6,   -- m over the car's roof the curve's middle passes, at least...
  exitCamBlendMaxLift = 2.0, -- m ...and at most this much higher again; no clear curve: the cut
  exitCamBlendCarGap = 0.6, -- m the curve keeps from the car's body and other cars (0.3: it skimmed the roof, the car filled the view)

  -- carjacking traffic cars (main.lua "carjack", carjack.lua): only a
  -- stopped or crawling car can be taken; its driver gets out at the door,
  -- stands shocked, maybe falls, runs off and walks on. false = the old
  -- instant takeover of any traffic car within reach (always wanted).
  carjack = true,
  carjackMaxSpeed = 2.5,  -- m/s; traffic faster than this can't be jacked (E does nothing at it)
  carjackPause = 0.6,     -- s between E and being in the car (the car is held still meanwhile)
  -- (jackanim.lua) you run to the door, pull the driver out and climb in. At
  -- 1+ stars it all fits in carjackPause / copStealPause. false: as before
  doors = true,           -- doors open (only on cars with a shape in doors.lua); false: all stay shut
  doorEnterTime = 1.0,    -- s at the door of your own car or one you left, if it opens (after the run there)...
  doorExitTime = 1.0,     -- s ...and getting out of it; E or the accelerator ends either, 1+ stars: none of it
  jackAnim = true,
  jackAnimTime = 1.35,    -- s at the door without stars (after the run there); E or the accelerator: in at once
  jackAnimForward = -0.15, -- m ahead of the car's centre where the driver sits
  jackAnimTall = 2.1,     -- m; taller is a van, a bus or a lorry: the driver sits...
  jackAnimCab = 1.7,      -- m ...behind its front bumper
  jackAnimLong = 6.5,     -- m; longer but no taller is a limo: the driver sits...
  jackAnimLimo = 2.9,     -- m ...behind its front bumper
  jackAnimCamOut = 3.2,   -- m from the car's side to the camera over it...
  jackAnimCamHeight = 1.5, -- m ...and this high
  carjackPlayerAnim = "STAND_ANTIC", -- the player's pose meanwhile (a stock sequence; nil = stand)
  carjackDriver = true,   -- the driver gets out (false: nobody does)
  -- driver's door per city (level name): -1 left, 1 right (not checked against the models)
  carjackDriverSide = { default = -1, london = 1 },
  carjackDoorGap = 0.5,   -- m out from the car's side where the driver appears...
  carjackDoorForward = 0.3, -- m ...and this far ahead of the car's centre
  carjackDoorClear = 1.0, -- m; if you stand closer than this to the door, it gets out this far further forward
  carjackDriverShock = 0.6, -- s it stands at the door (braced) before it moves
  carjackDriverFallChance = 0.5, -- 0..1; it falls over (the stock dive) before running
  carjackFallDistance = 2.0, -- m the fall carries it
  carjackFleeFromPlayer = 0.7, -- how much "away from you" weighs against "away from the car's side"
  carjackFleeRun = 12.0,  -- m it runs...
  carjackFleeWalk = 30.0, -- m ...then walks, then stands
  carjackDriverForget = 80.0, -- m from you: put away (scripted peds can't be removed; pooled)
  carjackDriverLife = 60.0, -- s at most
  carjackDriverPool = 3,  -- scripted peds kept for drivers (more jacks recycle the oldest driver)
  -- where the driver runs (carjack.lua "kerb flee"): true = to the nearest
  -- pavement (the AI map's sidewalk line; round the car's front or back if
  -- that pavement is on the far side), waiting for a gap in traffic before
  -- it crosses lanes, then along the pavement away from you (on to the next
  -- pavement past a junction), and put away once out of your sight; false =
  -- the old straight run away from the car and you (turning only at walls)
  carjackFleeKerb = true,
  carjackKerbSearch = 25.0, -- m round the door to look for a pavement (none: the old straight run)
  carjackKerbHeight = 2.5,  -- m; a pavement further above or below the door doesn't count (Tube platforms)
  carjackKerbCross = 8.0,   -- m added to a route that crosses the road's centre line (oncoming traffic)
  carjackKerbAround = 1.0,  -- m ahead of the bumper (or behind) it goes round the car to the far pavement
  carjackKerbBackBias = 0.3, -- along the pavement: how much it prefers running the way the car came from
  carjackKerbRun = 25.0,    -- m it runs (to the pavement and along it), then walks on along the pavement
  carjackKerbHop = 22.0,    -- m; at a pavement's end, the next pavement within this (across the junction)
  carjackKerbMaxSeg = 60.0, -- m; longer sidewalk segments are bad map data (ends a pavement)
  carjackCrossGap = 1.9,    -- m; a car's body (centre line) predicted this close to it while it crosses
                            -- (checked as it sets off, then every 0.2 s): it waits, at the kerb / door,
                            -- or where it is if standing there is safe...
  carjackCrossLook = 4.0,   -- s ahead (at most) that prediction looks...
  carjackCrossStand = 2.0,  -- s ahead for "is it safe to stand here"
  carjackCarHalfLength = 2.3, -- m; a car's body for that prediction: its centre +- this along its heading
  carjackCrossMaxWait = 5.0, -- s ...and it waits at most this long, then goes anyway
  carjackFleeSpeed = 5.0,   -- m/s its run, for that prediction
  carjackKerbFallOnRoad = false, -- false: it only falls (carjackDriverFallChance) when the fall lands it
                                 -- at the pavement (its door on the kerb side), not to lie ~2.7 s in the road
  carjackDriverHideDist = 35.0, -- m from you and no line of sight from you: put away (kerb flee only)
  -- after the flee the driver stays about as a pedestrian (carjack.lua
  -- "stays about"; kerb flee only): it walks the pavements on and on
  -- (turning back at a dead end), dives out of the way of your car (or you
  -- sprinting at it), and is put away only out of your sight
  -- carjackDriverStayHide m off, or carjackDriverStayFar m off even in view
  -- (a few pixels tall by then). false: put away as above (the control).
  carjackDriverStay = true,
  carjackDriverStayHide = 60.0,  -- m from you and no line of sight from you: put away
  carjackDriverStayFar = 160.0,  -- m from you: put away even in sight
  carjackDriverStayLife = 900.0, -- s at most
  carjackWanderHop = 28.0,       -- m; walking on, the next pavement may be this far (across a junction)...
  carjackWanderSlope = 0.4,      -- ...and this much higher or lower per metre (hills)
  carjackDriverDodgeSpeed = 4.0, -- m/s; you (driving or sprinting) at least this fast...
  carjackDriverDodgeTime = 1.2,  -- s ...and reaching it within this...
  carjackDriverDodgeWidth = 1.8, -- m ...this close to your line: it dives aside
  -- hand-off to the city's own ped AI (modtown hook, ped-handoff: aiPedestrian
  -- :PlaceOnPath, ModelId): once the staying driver walks its pavement, a
  -- city ped of the same model (one off any path, else one far from you and
  -- out of your sight) is put on that pavement at its feet, walking its way,
  -- in its outfit, and the scripted driver is put away the same frame. From
  -- then on it's an ordinary pedestrian (crossings, lights, dodging your car,
  -- recycled by the game when you leave). No such ped (or the stock hook):
  -- it stays the scripted walker above and tries again every
  -- carjackHandoffRetry s.
  carjackHandoff = true,
  carjackHandoffDelay = 1.5,     -- s walking its pavement (after its run) before the hand-off
  carjackHandoffRetry = 1.0,     -- s between tries when no ped could be had
  carjackHandoffDonorDist = 70.0, -- m; a ped taken off another path is at least this far from you...
  carjackHandoffDonorSeen = false, -- ...and out of your sight (true: in sight is fine too)
  carjackHandoffDonorChecks = 6, -- far peds of that model looked at per try (at random; sight lines cost)
  carjackHandoffDonorFar = 150.0, -- m; none out of sight: the farthest one at least this far, in sight or not (a speck)
  carjackHandoffTries = 30,      -- tries at most, then it stays scripted
  -- nearby pedestrians react to a carjack (peddodge.lua's stock dives and braces)
  carjackStartle = true,
  carjackStartleRadius = 15.0, -- m from the car: walking ones dive away from it, standing ones brace...
  carjackStartleDive = 8.0,    -- m: ...the ones further than this only brace and walk on
  carjackStartleMax = 6,       -- at most this many
  carjackStartleDelay = 0.5,   -- s; each one reacts after a random delay up to this
  -- (peddodge.lua) a startled ped already walking away from the car runs
  -- off instead: its own RUN sequence (its AI keeps steering it along its
  -- way), then RUN_WALK back to walking. Peds walking towards the car or
  -- standing still dive / brace as above (pedStartleTurn: walking towards it, turned round).
  pedStartleRun = true,
  pedStartleRunAway = 0.2,     -- its heading . (away from the car) at least this (0 = side-on)
  pedStartleRunDist = 15.0,    -- m it runs...
  pedStartleRunTime = 4.0,     -- s ...at most
  -- (modtown hook, ped-handoff: aiPedestrian:TurnAround) a startled ped
  -- walking towards the car turns round (reverses its walk along its
  -- pavement; its AI turns it at its own rate) and runs off the same way
  pedStartleTurn = true,
  pedStartleTurnToward = 0.2,  -- its heading . (towards the car) at least this
  pedStartleTurnInstant = false, -- true: turned on the spot in one frame (a snap) instead

  -- stealing police cars (main.lua "stealing police cars"): E at a stopped
  -- or crawling police car takes it like a carjack; the cop is off duty
  -- for good (out of the chase, its own car out of the world) until you're
  -- busted / wasted; crime cop_car_steal
  copSteal = true,
  copStealMaxSpeed = 2.5, -- m/s; a police car faster than this can't be taken (nor a wrecked one)
  copStealPause = 0.6,    -- s between E and being in the car
  copStealOfficer = "stay", -- the officer gets out and "stay"s (backs off, then stands watching you),
                            -- "flee"s like a carjacked driver, or false: nobody gets out
  copStealOfficerBackOff = 4.0, -- m it walks back from the car before it stands
  copStealOfficerLife = 120.0,  -- s it stays (or until you're carjackDriverForget m off)
  copStealLift = 0.6,     -- m; a police car sunk into the ground is put with its centre this far above it
  copStealSunk = 0.05,    -- m; sunk: its centre is lower than this (standing on its wheels it is 0.11-0.14)
                          -- (a never-simulated cop can stand sunk into the ground at its spawn)
  copStealEjectDistance = 6.0, -- m; the stolen car thrown further than this from its spot...
  copStealEjectWatch = 1.0,    -- s ...this soon after you got in (a spot inside the city's collision) is put
                               --   at the kerb of the nearest road instead
  -- a car you take (police, traffic, your own back) is put in place with
  -- vehCar:Reset at its spot first, so the physics doesn't sweep it there
  -- from where the rebuild left it (that threw cars through walls)
  switchResetPhysics = true,
  copStealHideAt ={ 20000, 0, 20000 }, -- where the cop's own car is kept (far outside every city; + 40 m x per cop)
  copStealRestoreOnRespawn = true, -- after busted / wasted, stolen cops are back on duty at their spawn points

  -- the siren of a police car you drive (main.lua "siren"): sirenKey toggles
  -- its light bar and siren together. (The game's own horn key also toggles
  -- them in a police car, stock MM2; the hook's CoreMods use K / J for
  -- lights / sound alone. G is free in MM2, the hook and this mod.)
  sirenKey = DIK_G,

  -- shooting from the car (gun.lua)
  gun = true,             -- false: no gun
  gunKey = DIK_F,         -- draws it, then shoots (hold: keeps shooting)
  gunBackKey = DIK_LCONTROL, -- held: look back and aim at the police cars behind you (on foot it's the dive)
  gunBackCone = 40,       -- degrees either side of straight back
  gunPeds = true,         -- false: pedestrians aren't aimed at
  gunPedRange = 35,       -- m...
  gunPedCone = 12,        -- ...and degrees they're aimed at in
  gunPedLast = 0.25,      -- how much cars come first (0: whichever is nearer and nearer the middle)
  gunCopFirst = 0.3,      -- how much police cars come before the rest
  gunRate = 4,            -- shots a second
  gunRange = 70,          -- m
  gunCone = 25,           -- degrees either side of straight ahead the crosshair finds cars in
  gunSmokeHits = 3,       -- a traffic car smokes after this many hits...
  gunStopHits = 6,        -- ...and rolls to a stop after this many
  gunCopHits = 10,        -- a police car is wrecked after this many
  gunBrake = 6,           -- m/s2 a stopped car slows down at
  gunSound = "impacts\\phoneimpact", -- one of the game's own crash sounds (sharp and short); false: silent
  gunVolume = 0.9,
  gunPitch = 1.0,
  gunAway = 8,            -- s without a shot until the gun goes away
  -- ===== shooting on foot (footgun.lua, gun.lua; branch foot-gun) =====
  footGun = true,         -- false: F on foot does nothing (gun = false: neither here nor in the car)
  footGunRate = 3,        -- shots a second
  footGunRange = 60,      -- m
  footGunCone = 25,       -- degrees either side of the way you face the crosshair finds cars and cops in
  footGunPedRange = 30,   -- m...
  footGunPedCone = 14,    -- ...and degrees pedestrians are aimed at in
  footGunOfficerFirst = 0.5, -- how much an officer on foot comes before the rest (police cars: gunCopFirst)
  footGunOfficerDown = 1.2, -- s he stays down on top of the fall and getting up (2.6 s)
  footGunOfficerQuit = 3, -- hits after which he goes back to his car
  footGunHeight = 1.3,    -- m above your feet the shots leave from (the chest)...
  footGunAhead = 0.55,    -- ...and are seen to: ahead...
  footGunSide = 0.25,     -- ...and to the right (the hand)
  footGunEyeAhead = 1.2,  -- the same in first person, so that the shot is in the picture
  footGunEyeSide = 0.3,
  footGunEyeHeight = 1.4,
  footGunShoulder = 0.7,  -- m the third-person camera moves to the right with the gun out (0: not at all)
  gunMarkFirst = 3,       -- how much a mission's marked target (gun.lua, prefer) comes first; also in the car
  -- the arm held out and the pistol (aimarm.lua; looks only)
  aimArm = true,          -- false: no arm held out, no pistol to see
  aimArmUp = 0.16,        -- s the arm takes up...
  aimArmDown = 0.25,      -- ...and down
  aimArmKick = 0.45,      -- how far a shot throws it up (rad)
  aimArmRun = 1.0,        -- s after a shot the arm comes down while you run
  aimArmHeight = 1.5,     -- m above the feet it points from (the shoulder)
  aimCopStars = 2,        -- stars from which the officer on foot has his pistol out...
  aimCopRange = 14,       -- ...and m within which he points it at you (he never shoots)
  -- ===== end of shooting on foot =====
  -- cops shoot back (copguns.lua)
  copGuns = true,         -- false: they never shoot
  copGunStars = 4,        -- stars from which they do
  copGunRange = 45,       -- m
  copGunFirst = 3,        -- s at those stars before the first shot
  copGunEvery = 0.9,      -- s between shots, all cops together (about)
  copGunEach = 2.0,       -- s between one cop's shots (about)
  copGunCarAim = 0.7,     -- chance a shot hits your car close up and slow; less far off (x 0.4) and fast (x 0.5)
  copGunFootAim = 0.45,   -- the same on foot (running: x 0.5)
  copGunCarHit = 0.02,    -- of the car's damage per hit...
  copGunCarMax = 0.85,    -- ...but never past this: only a crash wrecks it
  copGunFootHit = 4,      -- health per hit (of maxHealth; 7: 5 stars in the open killed in about 45 s)
  healthByStars = 1.5,    -- on foot and hurt: your health after the stars on line 2 (this many s after a hit also in place of a job's target; false: line 1 only)
  -- police work (police.lua) and the car that runs (quarry.lua): begin
  policeWork = true,       -- false: no calls, nothing of it runs
  policePay = 250,         -- $ for the first suspect stopped...
  policePayStep = 75,      -- ...more for each one in a row...
  policePayMax = 1000,     -- ...but never more than this
  policeCallDelay = 1.5,   -- s from the siren on to the first call
  policeNextDelay = 6.0,   -- s from one call's end to the next
  policeFleeAt = 70,       -- m; the suspect runs once you're this near
  policeFootNear = 45,     -- m; out of the car this near the suspect...
  policeFootTime = 20,     -- ...the call goes on this many s: stop it on foot, or back in and the siren on (0: dropped at once)
  policeLineNear = 120,    -- m; line 2 says "Suspect: 85 m left" from here on, not the way there
  policeMapIconIndex = 2,  -- its map icon's colour
  quarryNear = 150,        -- m; a car is picked at least this far off...
  quarryFar = 400,         -- ...and at most this
  quarryNot = { va_bus_f = true, va_ddbus_l = true, vpcentury = true },  -- never these
  quarryNearDist = 80,     -- m; "near"
  quarrySpeed = 26,        -- m/s it runs at on a straight (traffic does about 10-15)
  quarryTiresAfter = 30,   -- s into the chase it starts to tire, over the next 30 s to...
  quarryTired = 6,         -- ...this much slower (m/s; still faster than traffic)
  quarryEaseFrom = 60,     -- m; with you further off than this it eases off, by 60 m more to...
  quarryEaseSpeed = 17,    -- ...this
  quarryCalmSpeed = 11,    -- m/s before it runs, once the game recycled its traffic car
  quarryPull = 8,          -- m/s2 it speeds up with
  quarryBrake = 10,        -- m/s2 it brakes with
  quarryGrip = 11,         -- m/s2 sideways in bends
  quarryLost = 350,        -- m; it got away once you're this far off for 2 s
  quarryRamMin = 3,        -- m/s; a hit slower than this doesn't count
  quarryRamStop = 22,      -- m/s of hits in all that stop it
  quarryHurtSlow = 0.35,   -- nearly stopped by hits or shots it does this share less
  quarryHurtLeft = 0.5,    -- damage (share of a wreck) a car shot or rammed to a stop has if you take it (0: none, as any car left behind)
  quarryStopHits = 10,     -- shots that stop it (gunStopHits, 6, was over in 1.5 s)
  quarryAimRange = 45,     -- m the gun reaches it from (gunRange, 70, is where it starts to run)
  quarryShotFree = 120,    -- m; with it this near a shot that hits nothing is no crime, and with it ahead of you nothing else is aimed at
  quarryShotAfter = 1.5,   -- s that goes on for once it's stopped (F still held)
  quarryBoxTime = 3,       -- s in all under 3 m/s with your car...
  quarryBoxNear = 5,       -- ...this near: boxed in, stopped
  quarryWedged = 7,        -- s stuck in one place with you within 60 m: crashed, stopped
  quarryClear = 150,       -- m; a stopped one is put away with you this far off
  quarryAimFirst = 0.8,    -- the gun prefers it to other targets by this
  quarryMarkRange = 400,   -- m the marker over it is drawn to
  quarryMarkSize = 0.032,  -- its size, m per m off (at least 0.55 m)
  -- police work: end

  -- stunts: cash for jumps and near misses (stunts.lua) ----------------------
  stunts = true,          -- false: none of it runs
  -- jumps
  stuntAirMin = 0.9,      -- s with all wheels off the ground (the steepest hills at 20 m/s: 0.5-0.8; at 35-40: 0.8-1.7)
  stuntJumpSpeed = 12,    -- m/s at take-off
  stuntJumpDist = 12,     -- m
  stuntJumpBase = 50,     -- $ for stuntAirMin s...
  stuntJumpPerSec = 150,  -- ...and for each second more...
  stuntJumpMax = 300,     -- ...up to this
  stuntFallMin = 15,      -- m/s2 it fell at in the air (free fall in this game: 19; tipped or hung up in a crash: 0-14)
  stuntLandTime = 0.7,    -- s after touching down it's checked...
  stuntLandSpeed = 5,     -- ...still going this fast (m/s), upright...
  stuntLandDamage = 0.2,  -- ...and with no more than this share of its damage from the landing
  stuntSpotRange = 40,    -- m: a take-off this near an earlier one is the same spot
  stuntSpotPay = { 1, 0.5, 0.25 }, -- its pay the 1st, 2nd, 3rd time, then nothing...
  stuntSpotForget = 600,  -- ...until this many s after the last
  -- near misses
  stuntNearGap = 0.8,     -- m between the two car bodies (the next lane: about 1.1 or more)
  stuntTouchGap = 0.03,   -- m: nearer than this they touched
  stuntNearSpeed = 15,    -- m/s you drive
  stuntNearClosing = 8,   -- m/s past the other car
  stuntNearMoving = 2,    -- m/s the other car drives
  stuntNearPay = { 10, 25 }, -- $: just near enough .. a hair's breadth
  stuntComboTime = 4,     -- s for the next one to add to the combo
  stuntComboPay = { 1, 1.5, 2, 2.5, 3 }, -- x the pay for the 1st, 2nd, .. (the last for the rest)
  stuntCarAgain = 30,     -- s until the same car pays again
  stuntBump = 2.0,        -- m/s of sudden change in speed that counts as a bump
  -- (end of stunts) ----------------------------------------------------------
  sirenOffOnExit = true,  -- getting out switches it off (else the parked car keeps flashing and wailing)
  -- traffic ahead of you pulls over while the siren is on (siren.lua; modtown
  -- hook: aiVehicleSpline SetSpeedCap + SetSideOffset): a car going your way
  -- in a strip ahead of you brakes, slides over towards its kerb (to where
  -- the mod parks cars at a kerb, at most sirenPullMax), stops there while
  -- you're behind it, and once you're past (or the siren is off / you're
  -- gone for sirenYieldHold s) slides back and drives on. false = the
  -- control (traffic ignores the siren)
  sirenYield = true,
  sirenYieldRange = 50.0, -- m ahead of your car's centre a traffic car yields
  sirenYieldWidth = 5.0,  -- m to either side of your line
  sirenYieldHeading = 0.7, -- cos of the angle between its heading and yours (going your way)
  sirenYieldSpeed = 3.0,  -- m/s while it pulls over; once over, it stops
  sirenYieldDecel = 6.0,  -- m/s^2 it brakes at
  sirenPullMax = 3.5,     -- m sideways at most (a car further from its kerb, or not in the kerb lane, only slows and stops)
  sirenPullClear = 0.3,   -- m kept between its side and a kerb face / wall (a level ray 8 cm over the road)
  sirenPullRate = 1.2,    -- m/s sideways
  -- the centre row and the pavements read beside the car (side 0's rows run
  -- backwards against them; cop-yield-fix: on a bend a side-0 car took the
  -- far pavement for its kerb and was pulled 3.5 m the wrong way, into the
  -- other lane). false = read at the car's lane section number (the control)
  sirenRowMatch = true,
  sirenPullKerb = 0.4,    -- where it stops between its outer lane line (0) and the pavement line (1) (as respawnCarKerb)
  sirenYieldHold = 1.5,   -- s it stays over after you're no longer behind it
  sirenYieldPassed = 4.0, -- m: you're past it once your centre is this far ahead of its centre
  sirenResumeSpeed = 4.0, -- m/s while it slides back into its lane
  -- a car in the lane next to the kerb lane stops in its lane, then moves
  -- over into the kerb lane once it's slow and the kerb lane beside it is
  -- clear (cop-siren-yield); kerb-lane traffic coming up behind it brakes
  -- (its rail, what cars behind queue on, stays in its own lane). false =
  -- inner-lane cars only stop
  sirenInnerShift = true,
  sirenInnerMax = 4.0,      -- m sideways at most (the hook's limit)
  sirenInnerMaxSpeed = 3.0, -- m/s: it moves over only this slow (a cop's yield: at once, if clear)
  sirenInnerSpeed = 1.5,    -- m/s while it moves over
  sirenInnerAhead = 6.0,    -- m clear in front of its front bumper in the kerb lane
  sirenInnerGap = 3.0,      -- m clear behind its back bumper
  sirenInnerBehind = 25.0,  -- m behind it: nothing coming up the kerb lane at over 2 m/s
  sirenInnerSideGap = 0.3,  -- m spare beside it
  sirenInnerGuardRange = 40.0, -- m behind it kerb-lane traffic is braked
  sirenInnerGuardGap = 3.0,    -- m that traffic stops behind it
  -- traffic also pulls over for police cars chasing with their siren
  -- (cop-siren-yield; same pull-over as above, needs the modtown hook's
  -- SetSideOffset). Only cars that can get copSirenMinPull m or more out of
  -- the way yield to a cop (an inner-lane car stopping in front of it would
  -- block it). false = the control
  copSirenYield = true,
  copSirenYieldStarsOnly = true, -- (play-test 24) only while you have stars (false: any cop in pursuit,
                                 -- the game's own 0-star chase too: traffic stayed pulled over for minutes)
  copSirenNear = 250.0,   -- m from you: only cops this close count (traffic farther off isn't simulated closely anyway)
  copSirenMaxCops = 12,   -- the nearest this many cops count (5 stars: 12 chasing; was 6, more-cops)
  copSirenScan = 0.2,
  sirenScanNear = true,   -- (more-cops) a scan skips cars beyond any yield strip's reach before reading their matrix
                          -- (false: every car in the city looked at for every siren; 12 cops: 10-40 ms a round)     -- s between scans for traffic ahead of the cops (cops x traffic distance checks; ~3 ms each)
  copSirenNoPullRecheck = 1.0, -- s before a car that couldn't pull over for a cop is checked again
  copSirenMinSpeed = 3.0, -- m/s: a slower cop starts no new yields (one boxing you in, standing)
  copSirenLead = 2.5,     -- s: a cop's strip reaches its speed x this ahead (at least sirenYieldRange)
  copSirenRangeMax = 80.0, -- m: ... and at most this far
  copSirenMinPull = 0.8,  -- m sideways a car must be able to pull over to yield to a cop
  -- ... but a car in the kerb lane whose kerb face is that near yields with
  -- what room it has, down to this (cop-yield-fix: a 2.3 m van in a one-lane
  -- sf street had 0.58 m, never yielded and was passed at 17 m/s in its
  -- lane); false = copSirenMinPull for all (the control)
  copSirenMinPullKerb = 0.4,
  -- a chasing cop about to pass a car that pulled over for a siren with too
  -- little room between them (a wide truck by a near kerb) is slid sideways
  -- round it, away from its kerb (siren.lua steerCops; the cop's AI keeps
  -- its line and rear-ended such a truck). false = the control
  copSirenSteer = true,
  copSirenSteerAhead = 35.0, -- m ahead of the cop a yielding car is looked at
  copSirenSteerHalf = 1.0,   -- m: half the cop car's width (vpcop 0.96)
  copSirenSteerGap = 0.8,    -- m wanted between the bodies as it passes (its AI steers back: 0.5 gave 0.31 m)
  copSirenSteerPredict = 0,  -- s: the cop's sideways drift towards the car counts this far ahead (cop-yield-fix, bends: 1.5 tried; off until a control fails: PLAN round 19); 0 = where it is now only
  copSirenSteerMax = 4.0,    -- m/s sideways at most
  copSirenSteerPassSpeed = 10.0, -- m/s faster than the car at most, while steered round it (its speed cap; nil: no cap)
  -- (cop-steer) how: "offset" = the modtown hook's aiPoliceOfficer
  -- SetSteerOffset (its AI steers a line beside its route: no crab), falling
  -- back to "slide" (the sideways velocity above) on an older hook
  copSirenSteerMode = "offset",
  copSirenSteerOffsetAhead = 50.0, -- m ahead a car is looked at when steering by offset (it takes ~1 s to get over)
  copSirenSteerOffsetMax = 3.5,    -- m beside its route at most
  copSirenSteerHookMax = false,   -- m: an offset past this the hook can't give (it clamps at 6 m): the cop follows the car instead (cop-yield-fix, bends: 5.8 tried; off until a control fails: PLAN round 19); false = off
  -- (bend-side1) the offset worked out at the car, on the hook's own line
  -- (cop:SteerLineAt the spot copSirenSteerGap beside it), in every line
  -- mode, and "hold, never pull in" compared there too: on a bend the
  -- line runs at a slant to the car's lane (towards a target past the
  -- bend), so a move measured at the cop, or holding where the cop is,
  -- drove it into the car. Limited to copSirenSteerAtCarMax m (the hook
  -- clamps at 6) instead of copSirenSteerOffsetMax. false = measured at
  -- the cop (mode 0) as before (the control)
  copSirenSteerAtCar = true,
  copSirenSteerAtCarMax = 5.8,
  -- (bend-side1, with copSirenSteerAtCar) a cop further out than that spot
  -- is held where it is only up to this many m past it, else drawn in to
  -- it: held 7 m out across a bend it ran into a car stopped at the other
  -- kerb (-152151, once in 10). Off: its control (false) never failed for
  -- that reason (PLAN, bend-side1); 1.0 tried. false = held wherever it is
  copSirenSteerHoldMax = false,
  -- (bend-side1, mode 0 with copSirenSteerAtCar) with the AI's target
  -- under 30 m off the hook aims straight at it moved sideways, not along
  -- its line: the offset is solved for that aim (the target worked out from
  -- SteerLineAt and its distance). false = held on the line (the control:
  -- it drifted in beside the car, 0.07-0.19 m apart)
  copSirenSteerNearAim = true,
  -- (bend-side1) a car is looked at while the cop is up to this many m
  -- further out than it needs (it's held there, never pulled in): a cop
  -- 4.5 m out, never looked at, drifted in across the bend and rear-ended
  -- the car. false = only once it's inside what it needs (the control)
  copSirenSteerWatch = 3.0,
  -- (bend-side1) while steering round one car (its side latched), the
  -- other cars it would pass count too: the offset is the furthest out any
  -- of them on that side needs (it steered round a car it had nearly passed
  -- and ran into the one pulled over ahead: cop-yield-fix -003650, and
  -- bend-side1 -155642 with this off, latched on a car beside it until
  -- 12 m short of the yielded one). false = the latched car only
  copSirenSteerLatchOthers = true,
  -- (bend-side0) oncoming cars stopped at their kerb for a siren count too
  -- (passed on the side away from their kerb), after any car going the
  -- cop's way: past a car it overtook on a bend the cop's AI cuts the
  -- inside of the bend, the oncoming side's kerb, where those cars stop
  -- (cop_yield to=curve_side0_at301: it hit one 25 m past the car).
  -- false = left out (the control)
  copSirenSteerOncoming = true,
  -- (bend-side0) an oncoming car stopped slanted across the cop's course (at
  -- a kink): counted as wide as it reaches across that course, with the cop's
  -- own length slanted too: the cop's half length, m (false = off)
  copSirenSteerOncomingSkew = 2.4,
  -- (bend-side0) steering round a car going its way with an oncoming car
  -- stopped at the other kerb ahead: a cop held further out than it needs
  -- comes back in as far as the oncoming car needs, but no nearer the car
  -- it passes than that car's own spot (false = off: held out). Off: on
  -- the side-1 bend it pulled the cop in towards cars it was passing while
  -- a van stood at the far kerb, and 3 of 6 runs failed (0 of 5 without
  -- copSirenSteerOncoming); see PLAN.md (bend-side0)
  copSirenSteerOncomingCorridor = false,
  copSirenSteerRate = 5.0,        -- m/s the offset eases in and out at (the hook moves it)
  copSirenSteerLook = { 0.5, 6.0, 15.0 }, -- the hook's pursuit point on the offset line: speed x s, min, max m (0.9 / 8-25 m: 1.3 m over in 2.5 s, too slow)
  -- the side it's steered to is probed first (copSirenSteerProbe; false =
  -- no probe): level rays at kerb height (a kerb face, walls) and at
  -- bonnet height against parked cars and street furniture (PHYS:CollideMask,
  -- banger instances), other traffic and cops in the strip it would drive;
  -- the offset stops copSirenSteerClear m short of the nearest
  copSirenSteerProbe = true,
  copSirenSteerProbeEvery = 0.2,   -- s between probes per cop
  -- (crash-log) m the side probe reaches at most past the cop's side. It
  -- got 115 m once (a cop asked to move ~110 m: water_probe -200712), and
  -- such long probes made the game write made-up vertices past the city's
  -- vertex array into its textures (the renderer crash at vglBegin+0x45;
  -- docs/lua-api-notes.md). The cop moves 6 m at most anyway.
  copSirenSteerProbeReachMax = 8.0,
  copSirenSteerClear = 0.4,        -- m kept from what the probe finds
  copSirenSteerBlockedSpeed = 4.0, -- m/s faster than the car at most when the probe leaves too little room to pass
  -- (cop-steer-2) the line the hook's offset is measured from
  -- (aiPoliceOfficer.SetSteerMode): 2 = the road's centre line (follows
  -- its curve), 1 = the AI's target line pursued at every distance, 0 =
  -- the cop-steer v2 line (re-anchored after 15 deg; a target under 30 m
  -- moved sideways: sharp steers). nil: the hook's default (0 from v4).
  -- 0 until mode 2 (v3/v4 hook) has proven itself in cop_yield to=curve /
  -- wide / parked against its controls (PLAN.md, cop steering follow-ups);
  -- cop_yield to=..._line2 runs mode 2
  copSirenSteerLine = 0,
  -- the side a cop passes a car on is picked once per car (false: worked
  -- out again each frame, as before: it flipped on one-lane streets);
  -- when the probe finds too little room there, the other side is probed
  -- and taken once if it's clear; with neither side clear the cop follows
  -- the car copSirenSteerFollowGap m back (at its speed) instead of
  -- squeezing past, for copSirenSteerFollowMax s at most (then it creeps
  -- past at copSirenSteerBlockedSpeed, as before: a car stopped for good
  -- would hold it for ever). false = squeeze as before (the control)
  copSirenSteerSideLatch = true,
  copSirenSteerProbeAlongCar = true, -- the probe's rays start beside the car, across its heading (false: straight ahead of the cop)
  copSirenSteerFollow = true,
  copSirenSteerFollowGap = 8.0,  -- m between the bumpers while following
  copSirenSteerFollowMax = 6.0,  -- s
  -- oncoming traffic yields to a siren too (yours or a chasing cop's;
  -- siren.lua, oncoming-yield): a car heading against the siren within
  -- sirenOncomingWidth of its line slows, moves over to its own kerb (at
  -- most sirenOncomingPullMax) and stops until the siren is past; one that
  -- can't pull over just stops. The strip ahead of the siren is the closing
  -- speed (siren + car) x sirenOncomingLead long. false = the control
  sirenOncoming = true,
  sirenOncomingHeading = 0.7,  -- cos: its heading within ~45 deg of straight against the siren's
  sirenOncomingWidth = 10.0,   -- m to either side of the siren's line (the lanes across the centre line)
  sirenOncomingLead = 3.5,     -- s of closing speed
  sirenOncomingRangeMax = 120.0, -- m ahead at most (and how far off a siren still holds it)
  sirenOncomingPullMax = 2.5,  -- m sideways at most
  sirenOncomingMinSpeed = 3.0, -- m/s: a slower siren (stopped, boxing you in) holds no oncoming traffic
  -- a traffic car the mod held (siren, on-foot yield, carjack) and let go
  -- short of a red light waits there for green (modtown hook, cop-siren-yield:
  -- aiVehicleSpline.SetRedLightHold); false = the game's own kick: it rolls
  -- up to the stop line
  trafficRedLightHold = true,
  trafficRedLightRange = 25.0, -- m from the stop line (the hook's range: the AI's own junction approach)

  -- cars you leave behind when you take another one
  leftCarAside = 60,      -- m; a car you left in a lane goes onto the pavement beside it once you're this
                          -- far off: traffic queued behind it, junction and all (leftcars.lua). false: it stays
  leftCarReach = 9,       -- m from the lane to the pavement's line, at most
  maxParkedCars = 3,      -- the oldest left car disappears past this many
  parkedSimRange = 150,   -- m; left cars this close to you get physics (can be pushed)
  parkHold = true,        -- parked cars hold on hills (brakes on all four wheels); false = old behaviour

  -- walking
  turnRate = 2.6,         -- radians per second at full steering (footTurnFeel false: always; else in the air)
  -- (foot-feel) taps turned the ped 6-8 degrees: hard to aim. A short ramp
  -- makes a tap a small turn; the top rate is a little over the old one so
  -- a held turn (a U-turn with a cop on you) is a little quicker than before
  -- (play-test 25: 1 s+ for a U-turn was already too slow). footturn.lua.
  footTurnFeel = true,    -- false: the old constant turnRate
  footTurnRate = 3.1,     -- rad/s at the top of the ramp, standing or walking...
  footTurnRunRate = 3.1,  -- ...and running (UP + run key)
  footTurnStart = 0.25,   -- share of the top rate a turn starts at...
  footTurnRamp = 0.25,    -- ...rising to all of it over this many s of steering one way
  footTurnRunRamp = 0.15, -- s, the same running
  footTurnBody = true,    -- standing and steering turns the body too (false: only the camera turns, as before)
  lookAhead = 2.0,        -- m; how far ahead the walk target is placed
  inputDeadzone = 0.15,   -- ignore throttle/brake/steering below this
  wallCheckDistance = 0.8, -- m; stop when a wall is closer than this (footWall off, jumps)
  wallCheckHeight = 1.0,  -- m above the feet to cast the wall ray
  -- (play-fixes-5, play-test 25) walls on foot: running along shop fronts
  -- at a shallow angle the ped went half into the wall and stopped dead
  -- (one ray straight ahead). Now a ring of short rays round the body finds
  -- the walls; a step into one the body touches slides along it, nearly
  -- head-on or into an inside corner it stops; after each step the body is
  -- pushed out of anything nearer than pedRadius (footwall.lua)
  footWall = true,        -- false: the old single ray ahead, no sliding
  footWallRays = 8,       -- rays in the ring (pedRadius + footWallReach long)
  footWallReach = 0.45,   -- m past the body the ring looks
  footWallContact = 0.15, -- m past the body a wall counts as touched (the step slides)
  footWallSlideMin = 0.3, -- slide unless less than this (0..1) of the step is left along the
                          -- wall: then stop, head on (0.3: within ~17 degrees of straight at it)
  -- true: the mod puts the feet on the ground itself (SnapToGround off);
  -- false: the hook's own snap. The hook's snap crashed the game in some
  -- places (sf's apron at (-427, 1120)) until the snapfix build (DLL MD5
  -- 213518b4...; docs/lua-api-notes.md "Ped ground snap"); on that and
  -- later builds both are the same on slopes, kerbs, stairs, jumps and
  -- respawns (A/B 2026-12-08, foot_ground etc.), so it's off. Turn it on
  -- for a modtown hook built before the snapfix.
  ownGroundSnap = false,
  groundSnapAbove = 5.0,  -- m; the ground probe starts this far above the feet...
  groundSnapBelow = 10.0, -- m; ...and ends this far below (the hook's numbers)

  -- cars are solid on foot (your own, the ones left behind, slow traffic
  -- and police; faster cars knock you down instead)
  carsSolid = true,
  pedRadius = 0.35,       -- m; how close to a car's body you can get
  carContactMargin = 0.1, -- m; within pedRadius + this you're touching it
  carSlideMin = 0.35,     -- walking into a car, slide along it unless this little
                          -- (0..1) of the step is left: then stop, head on
  carBlockScan = 10.0,    -- m between centres; only cars this close are checked
  carBlockHeight = 2.0,   -- m; ignore a car this far above or below you

  -- diving and getting hit by cars
  diveDistance = 4.4,     -- m sideways; the dive animations cover about this
  maxHealth = 100,
  -- deep water (rooms the level flags HasWater): the game resets a car that
  -- sinks below the water level; on foot you drown (WASTED, normal respawn)
  drown = true,
  drownDepth = 0.0,       -- m of water over your feet (sf bay: water level -1.9, sea bed -2.0;
                          -- the game resets a car whose origin is under the level)
  drownTime = 1.0,        -- s in deep water before you drown
  -- a car in deep water: the game puts it back at its reset spot
  -- (vehCarSim.ResetPosition), ~4 s after it stops. A rebuilt player car
  -- (stolen, bought, respawned) had that spot at the world origin. With
  -- this on, the spot is set to the kerb of the road nearest to where the
  -- car went in, as soon as it is in the water (world.lua, "a car in deep
  -- water"); off: the spot where the car was last rebuilt (or the game's
  -- own start spot).
  waterResetToRoad = true,
  rebuiltResetSpot = true, -- a rebuilt car's reset spot is where it was put (false: the
                           -- world origin Player:ReInit leaves, the old bug, for controls)
  waterCheckEvery = 0.25, -- s between water checks while driving
  waterResetJump = 40.0,  -- m in one frame, after the water: the game's reset
  -- (play-fixes-7, play-test 29) also a jump of over waterResetSpotJump m
  -- in one frame that lands within waterResetAtSpot m of the reset spot
  -- set (waterResetToRoad): the kerb was 26 m off (sf Embarcadero), the
  -- reset went unseen and line 2 stayed mid-screen 2-3 s. false: 40 m only
  waterResetAtSpot = 3.0, -- m
  waterResetSpotJump = 5.0, -- m
  waterHudFixDelay = 1.0, -- s after that reset: HUD lines back at the bottom (the
                          -- game's "Sleep with the fishes!" moves them mid-screen)
  -- (play-fixes-5, play-test 25) a car that only dips its origin under
  -- the level (nose over the pier's edge) gets the message but no reset:
  -- the lines stayed mid-screen for good. Each dip now also puts them back
  -- once the message is gone, reset or not, in the car or on foot
  waterHudWatch = true,   -- false: only after the game's reset, only in a car (the old way)
  -- (play-fixes-6, play-test 27) the water checks (and the waits above)
  -- also run during the camera shot over getting out: E as the game reset
  -- the car left line 2 mid-screen ~2 s (the wait stood still for the
  -- shot's 0.8 s). false: paused during the shot, as before
  waterHudInShot = true,
  waterHudMsgTime = 4.0,  -- s after a dip: the game's message is gone by then
  -- (play-fixes-5) ~4.9 s after a dip that ended dry the hook's
  -- EscapeDeepWater puts the car's camera back, on foot too; the mod took
  -- that for the change-view key and went first person. Within this long
  -- of a dip it just takes the on-foot camera back
  waterCamKeep = true,    -- false: the old way (flips to first person)
  waterCamKeepTime = 8.0, -- s after the car's dip
  hitMinSpeed = 3.0,      -- m/s; slower cars just nudge past
  hitPedRadius = 0.4,     -- m; added to the car's own size
  hitDamagePerMps = 4.0,  -- health lost per m/s of the car's speed
  knockPerMps = 0.25,     -- m thrown per m/s of the car's speed
  knockMax = 7.0,         -- m
  hitScanRadius = 12.0,   -- m; only cars this close are checked
  -- (play-fixes-7, play-test 29) traffic cars the game isn't running (its
  -- pool, filed under room 0: not drawn, frozen, a stale Speed of 3-4 m/s)
  -- are left out of everything that treats traffic as real: getting hit,
  -- solid cars, E (carjack), a carjack's crossing check, the order census,
  -- the shop's kerb spot (reactions.live). sf after a bust: knocked down
  -- by an undrawn car "at 4 m/s". false: every car with Flags set (the
  -- old way)
  trafficGhostSkip = true,

  -- wanted level: crimes add heat, heat gives 1-5 stars (main.lua "wanted
  -- level"). false = the old wanted level: stealing a car always gives a
  -- star (no witness needed), nothing else is a crime, at most 3 stars, the
  -- same rules at every star, at most MaximumCopsLimit (mm2hook.ini) cops.
  wantedStars = true,
  maxWanted = 5,
  starHeat = { 10, 30, 60, 100, 150 }, -- heat needed for 1, 2, 3, 4, 5 stars
  -- crimes (api.crime(kind, pos)): heat added, and who has to see it:
  --   "cop"    a cop within crimeWitnessRange with a clear line of sight
  --            (or within crimeWitnessAlways whatever is in the way)
  --   "always" counts unseen (serious crimes)
  -- An unknown kind counts as crimeDefaultHeat, witnessed by a cop.
  crimes = {
    car_steal   = { heat = 10, witness = "cop",    label = "Car stolen!" },
    carjack     = { heat = 20, witness = "cop",    label = "Carjacking!" },
    ped_hit     = { heat = 20, witness = "cop",    label = "Hit a pedestrian!" },
    traffic_hit = { heat = 6,  witness = "cop",    label = "Reckless driving!" },
    cop_ram     = { heat = 30, witness = "always", label = "Rammed a cop!" },
    cop_car_steal = { heat = 40, witness = "always", label = "Stole a police car!" }, -- 2 stars from nothing
    shooting    = { heat = 10, witness = "cop",    label = "Shots fired!" },
    cop_shot    = { heat = 20, witness = "always", label = "Shot at a cop!" },
    ped_shot    = { heat = 20, witness = "cop",    label = "Shot a pedestrian!" },
    holdup      = { heat = 10, witness = "always", label = "Held up a shop!" },   -- store.lua: left without the bag
    robbery     = { heat = 30, witness = "always", label = "Robbery!" },           -- 2 stars from nothing
    robbery_late = { heat = 60, witness = "always", label = "Robbery!" },          -- after the alarm: 3
  },
  crimeDefaultHeat = 10,
  crimeNeedsWitness = true, -- false: every crime counts, seen or not
  crimeWitnessRange = 80.0, -- m; a cop this close with a clear line sees a crime (lines probed in sightProbeStep pieces)
  crimeWitnessAlways = 15.0, -- m; this close it sees it whatever is in the way
  crimeRepeat = 2.0,      -- s; the same kind of crime counts once in this long (a crash lasts several frames)
  -- what counts as a crime in a car: a crash (the car jolted by crashJolt m/s
  -- in one frame, or took crashDamage damage) with a car's centre within
  -- crashReach m of your car's body, while you drove at it this fast:
  crashJolt = 3.0,        -- m/s change of velocity in one frame
  crashDamage = 5.0,      -- damage points in one frame
  crashReach = 3.5,       -- m from your car's body to the other car's centre
  crimeDrivenWithin = 1.0, -- s; ...and only while you drive (throttle / reverse this recently; not shoved by the cops)
  copRamSpeed = 4.0,      -- m/s towards a cop car: cop_ram
  -- (foot-chase-4, play-test 30) ...and only when your speed towards it is
  -- at least this share of the closing speed (yours plus the cop's towards
  -- you, its velocity the frame before): reversing at 8 m/s, a patrol car
  -- drove into the cab at 15 m/s and it counted as "Rammed a cop!" (2
  -- stars, busted 3 s later). nil: your speed alone (the old way)
  copRamShare = 0.5,
  trafficHitSpeed = 8.0,  -- m/s towards a traffic car: traffic_hit
  crashPushAway = 0.0,    -- a jolt must push your car away from the car it's blamed on by this much (cos; 0: any)
  -- ped_hit (needs the modtown hook: aiPedestrian.State): the game marks a
  -- ped hit (AI state 3) whoever hit it, cops included; it's yours when your
  -- car's body is the nearest car body to the ped, within pedHitBodyReach,
  -- and your car was doing pedHitMinSpeed
  pedHitMinSpeed = 3.0,   -- m/s
  pedHitBodyReach = 2.0,  -- m from your car's body to the ped (where it stood the frame before, or is now)
  pedHitWait = 0.8,      -- s; the game can mark a ped hit before a car touches it: wait this long for a car to reach it
  pedHitScan = 30.0,      -- m; peds this close to your car are watched every frame...
  pedHitScanEvery = 0.25, -- s ...the list is rebuilt this often
  pedHitRule = "body",    -- "radius": the old rule (tests): any ped hit within pedHitReach of your car's centre
  pedHitReach = 10.0,     -- m; (the old rule; also: hits this close that weren't yours are logged)
  -- the wanted level on the HUD: a second message line, "WANTED ***--"
  starsHud = true,
  starsHudRefresh = 0.5,  -- s; it's put back this often (the game clears it with every timed message)
  -- HUD line 1, shared by all the mod's messages (hudline.lua): events (what
  -- just happened) go over info (stats pages, health) and hints (the shop,
  -- the pay-off), which wait for a free line instead of overwriting
  hudQueue = true,        -- false: every message overwrites the line at once (the old way)
  hudEventMin = 1.5,      -- s a message stays up before another of its kind (other source) may replace it
  hudWait = { event = 10, info = 4, hint = 6 }, -- s a message may wait for the line; then it's dropped
  hudAskedNow = true,     -- a key's answer (P: the stats) goes up at once over anything (false: it queued, play-test 22)
  hudSameKeyDrop = true,  -- a newer message from the same source (key) drops the one it replaces, up or queued
                          -- (false: a cut hint came back over its newer one, the shop's old offer, play-test 23)
  hudRefuseDrop = true,   -- a refusal waiting for the line is dropped once its reason is gone ("Lose the cops first"
                          -- after the stars were cleared, garage_shop gs_offer4; false: it showed late, the old way)
  hudRefuseCut = true,    -- (play-fixes-7, play-test 29) such a refusal up when its reason goes gives the line up to a
                          -- message waiting ("Not with the cops this close" held "BUSTED!" back 1.3 s; false: its full time)
  -- the HUD map (play-test 22): the small map (mode 1, bottom right) covers
  -- the right end of both lines. The game centres a line with its trailing
  -- spaces, so a padded line sits left of the map; a longer line-1 message,
  -- and everything with the big map (mode 2, the lower half), goes mid-screen.
  hudMapAvoid = true,     -- false: the lines run under the map (0.3.1)
  hudMapLineMax = 30,     -- characters a line may have left of the small map (job lines are cut to it)
  hudMapClearChars = 23,  -- a centred line this long clears the map; longer ones get trailing spaces...
  hudMapSpaceRatio = 1.65, -- ...(length - hudMapClearChars) x this many (a space is ~11 px, a letter ~18 at 800 x 600)
  hudMapMidScreen = true, -- the big map, or a line-1 message over hudMapLineMax: both lines mid-screen
  -- per star (1..5): how hard it gets
  -- (was 250/450/800/1000/1200: at 4-5 stars fresh cops came from all round,
  --  ahead of you too, and kept the nearest cop within ~35 m: escape-tuning)
  alertRange = { 250, 400, 550, 700, 850 }, -- m; cops this close join the chase, per star
  -- (more-cops: was 3/3/4/5/6; sitting still the count stuck at 3-6, see
  --  copSkipOut, copRefusedGoOn, copReinforceRange, copBackupChain)
  starCops = { 3, 3, 5, 8, 12 }, -- cops chasing you at once, per star; past MaximumCopsLimit (3) the extra
                                -- ones are "backup" (copBackup), registered on a chasing cop's car and steered to you
  copBackup = true,
  copBackupChain = true,  -- (more-cops) no chasing cop's car with room left: a backup cop's car will do (false: only
                          -- the cops on your car, 3 x 3 backup at most, fewer once one of them drops out)
  copSkipOut = true,      -- (more-cops) a cop out of action but not wrecked (in the water: PoliceState 12) isn't
                          -- recruited (false: it was tried first every pass, refused, and ended the backup pass)
  copRefusedGoOn = true,  -- (more-cops) a cop refusing a backup chase doesn't end the recruiting pass (false: it did)
  -- (more-cops) m, per star: while the star's count isn't reached and a cop
  -- sees you (or cop sight is off), idle cops this far off are recruited
  -- too ("reinforcements"; at most alertRange, or nil: off). sf has 7 cops
  -- within 850 m of the open road, London 9, of 19 / 20
  copReinforceRange = { 0, 0, 800, 1200, 2000 },
  copRamFrom = 4,         -- stars; from here cops chasing your car don't brake, box in or block: they ram (the game's chase)
  copRamCap = 20.0,       -- m/s; ...but no faster than this within copRamCapWithin m of you (nil: uncapped)
  copRamCapWithin = 80.0,
  -- cops chasing your car while you drive away (not slow) go no faster than
  -- your speed plus this, per star (modtown hook; nil: the game's own chase,
  -- which rubber-bands: cops stayed 5-14 m behind you at any speed and rammed
  -- at up to 40 m/s, stars_run)
  -- (was 3/4/5/6/8 at any distance under copChaseFar: +6/+8 closed any gap
  -- in seconds and then sat 4-10 m behind you at 25+ m/s, stars_run). The
  -- cap goes with your speed, so while you keep driving the gap only
  -- changes by these margins; it's your mistakes (slowing, stopping,
  -- crashing: then the braking / ram rules apply) that let them catch up.
  -- Per star, by distance: within copChaseNear, up to copChaseFar, beyond.
  copChaseNear = 25.0,    -- m
  -- (first try at 4-5 stars, near -1/-0.5 and mid +0.5/+1: they settled
  --  ~24 m behind you and stayed, no escapes; then mid 0/+0.5: London 3-5
  --  stars held 31-48 m behind on its long straight roads, never out of sight)
  copChaseNearOver = { -3.0, -2.0, -1.5, -1.0, -1.0 },
  copChaseOver = { -1.5, -1.0, -0.5, -0.25, 0.0 },
  copChaseFar = 60.0,     -- m; cops farther off than this...
  -- m/s ...go no faster than you plus this, per star: negative, so a cop far
  -- behind slowly drops back while you keep your speed (was 0: held at
  -- exactly your speed, the gap never grew)
  copChaseFarOver = { -4.0, -3.0, -2.5, -2.0, -1.5 },
  copChaseMinCap = 4.0,   -- m/s; the far cops' cap never goes below this
  -- (was 1/1/0.85/0.75/0.6: 1.2 s at 5 stars ended a chase at any wall)
  bustTimeScale = { 1.0, 1.0, 0.9, 0.85, 0.8 }, -- times bustTime, per star
  -- in a car that's slow but you're pressing throttle or reverse (pinned,
  -- against a wall, turning round) the bust timer runs at this rate
  bustStruggleRate = 0.5,
  -- (chase-fixes, play-test 26) "still" in a car by where it has been, not
  -- by its wheels: wedged against a wall with the throttle held, the
  -- wheels spun at 3-5 m/s while the car crept 2 m in 20 s, and that
  -- counted as driving away (no bust with a cop 8-14 m off; the escape
  -- count ran). A car that has gone less than stillMoved m from every spot
  -- of the last stillWindow s is still: busts at the full rate (not
  -- bustStruggleRate), the escape count holds (chasefix.lua). false: by
  -- speed and throttle only (the old way)
  stillByDisplacement = true,
  stillWindow = 2.0,      -- s
  stillMoved = 1.0,       -- m
  stillSample = 0.1,      -- s between position samples
  -- (chase-fixes) in a car, sitting still within carSightStillAway m of
  -- where the cops last saw you holds the out-of-sight escape count too
  -- (it lost them "by sight" after 9 s with the car 0.0 m from where it
  -- was seen: the cop stopped 16-18 m off unseen and drove off to search).
  -- false: the old way (sitting still counted)
  carSightStillHold = true,
  carSightStillAway = 40.0, -- m
  -- (chase-fixes) in a car, a cop this close sees it whatever is in the
  -- way (the on-foot sightAlways is 12 m): the cop 16 m off lost sight of
  -- the car by a wall (the line blocked 1 m from its eye), "searched"
  -- at once (within sightSearchRadius) and drove off. nil: sightAlways
  carSightAlways = 20.0,  -- m
  -- (chase-fixes) a chasing cop between copCloseInFrom and copCloseInRange
  -- m from your stopped car (still by displacement; seen, or unseen while
  -- you're within carSightStillAway of where they saw you) is sent to a
  -- point copCloseInPast m beyond the car's centre, so it closes in to
  -- copStopDistance (the game's chase stopped 16-18 m off, outside
  -- bustDistance, then lost sight and drove off to search). sf wall, UP
  -- held: 3 m past / 40 m range busted 3 of 5 (the cop drove away round
  -- the block twice), 0 m / 80 m 5 of 5.
  -- false: the game's own chase (the old way)
  copCloseIn = true,
  copCloseInFrom = 12.0,  -- m
  copCloseInRange = 80.0, -- m
  copCloseInPast = 0.0,   -- m
  -- (chase-fixes) the game's water reset put the car back on the kerb
  -- next to the cops and you were busted ~2 s later (3 stars). For this
  -- many s after the game puts the car back (its water reset, or any jump
  -- of the car over bustResetJump m in a frame: the mod's own moves too)
  -- no bust can start. 0 / false: off
  bustResetGrace = 4.0,   -- s
  bustResetJump = 20.0,   -- m in one frame
  -- (play-fixes-6, play-test 27) nor while the car is in the water or
  -- tipped over it (its origin over a water room and its roof more than
  -- ~20 degrees off upright: hanging nose-down off the sf pier's end, the
  -- bust timer reached 1.62 of 1.8 s before the game's water reset). The
  -- timer is held at 0 as in the grace. false: busts run there
  bustWaterPause = true,
  bustWaterTiltCos = 0.94, -- the car's up vector's height under this: tipped
  bustWaterAbove = 1.0,   -- m: over a water room with its origin less than this over the level: afloat
                          -- (a car on a bridge is far higher; on the pier's lip it's not over a water room)
  escapeScale = { 1.0, 1.25, 1.5, 2.0, 2.5 }, -- times escapeTime and sightLoseTime, per star
  -- times escapeDistance, per star (was escapeScale: 240 / 300 m at 4 / 5 stars, never reached in
  -- stars_run; the far cops' cap below kept them ~90 m off at best)
  -- (then 1/1.1/1.25/1.4/1.6: 168 / 192 m at 4 / 5 stars, never reached by a
  --  play-tester; now 150 / 156 m)
  escapeDistanceScale = { 1.0, 1.1, 1.2, 1.25, 1.3 },
  -- the escape count while a chasing cop is back inside the escape distance:
  -- it runs down at this rate (s per s) instead of dropping to 0, and drops
  -- to 0 only when a cop gets within calmResetDistance (it used to reset
  -- the moment any cop was inside: London calm 1.9/4.0/5.7 of 20 s, reset at 162 m)
  calmDecay = 1.0,
  calmResetDistance = 40.0,
  -- in a car, cops have to see you too (copsight.lua, as on foot; needs the
  -- modtown hook): unseen, they drive to where they last saw you and search
  -- around it; out of sight for carSightLoseTime (times escapeScale) after
  -- the search started, with no chasing cop within carSightMinDistance, and
  -- you've lost them. The distance rule above still works as well.
  carSight = true,
  carSightRange = { 110, 120, 130, 140, 150 }, -- m, per star: a cop sees your car this far with a clear line
  carSightTargetHeight = 0.6, -- m above the car's centre the sight line ends (about its roof)
  carSightLoseTime = 6.0, -- s (6 / 7.5 / 9 / 12 / 15 s at 1-5 stars)
  carSightMinDistance = 40.0, -- m
  -- once the cops have lost sight of your car, a cop has to come this close
  -- to spot it again (per star; nil: carSightRange, as while they see you).
  -- Only London sets it (cityTuning below)
  carSpotRange = nil,
  chaseStarsMax = 3,      -- a long chase (starEvery) raises the wanted level up to this many stars
  dispatchRange = 1500,   -- m; nobody in alertRange chasing a player who sits still: send the nearest cop this close
  escapeDistance = 120,   -- m; no chasing cop this close...
  escapeTime = 10.0,      -- s ...for this long while you're on the move (sitting still doesn't count) and you've lost them
                          --   (in a car; on foot with copSight, below, they have to lose sight of you instead)
  bustDistance = 15.0,    -- m between car centres; a cop this close (cops on a stopped car settle ~12.5 m off)...
  bustSpeed = 2.0,        -- m/s (4.5 mph) ...while you're slower than this, or not driving (no throttle/reverse: being shoved
                          --       along by the cops doesn't count), or on foot...
  bustTime = 2.0,         -- s ...for this long: busted
  bustCoastSpeed = 12.0,  -- m/s; a car this fast isn't "still" even with no throttle/reverse (coasting)
  bustDistanceFoot = 10.0, -- m; on foot and standing, a cop this close instead (they stop ~6 m from you; 15 m caught you
                           --    while you ran through a gap a car can't follow)
  -- on foot while you walk or run: only a cop this close counts, and the
  -- timer runs at this rate (a cop pulling up 4 m beside a sprinting player
  -- busted them in ~1.7 s; now ~5.7 s at 1 star of keeping right on you)
  bustDistanceFootMoving = 7.0,
  bustFootMovingRate = 0.35,
  -- (foot-chase-3) ...and on foot, while a chasing cop that sees you is
  -- within bustFootDecayNear m, the timer runs down at this rate (not 1/s)
  -- when it isn't that close: a cop keeping pace beside a straight runner
  -- slipped out of the 7 m now and then and the timer was gone again (it
  -- reached 1.96 of 2.0, still wanted, pt27_foot_open). Out of its sight,
  -- or past bustFootDecayNear m, 1/s. nil / false: 1/s (the old way)
  bustFootDecay = 0.35,
  bustFootDecayNear = 15.0, -- m
  -- (foot-chase-3) ...and a close-in cop (copFootCloseIn: steered beside
  -- you at your speed) counts this far: it pulls up 3 m beside you and its
  -- centre sat 5-8 m off, in and out of bustDistanceFootMoving. nil: off
  bustDistanceFootAlong = 9.0, -- m
  bustFootAlongRate = 0.45,    -- ...and the timer runs at this rate then (nil: bustFootMovingRate)
  copStallTime = 6.0,     -- s a chasing cop may go without getting 10 m closer to a still player before it's re-sent
  copCooldown = 20.0,     -- s cops ignore you after you're busted or escape
  -- (play-test 24) at 0 stars the game's own police chase you for its own
  -- traffic offences (speeding, the wrong way, reversing, off the road in a
  -- cop's view): not crimes here, and nothing ended such a chase (a cop sat
  -- beside you with its siren on for 3+ minutes). After this long the cop
  -- is called off and cools down. nil or negative: never (the old way)
  stockChaseEnd = 6.0,    -- s
  -- s the cop then ignores you (copCooldown's 20 s: parked in its view it
  -- chased again every ~26 s, pt24_cop_chase)
  stockChaseCooldown = 60.0,
  starEvery = 40.0,       -- s of chase before the wanted level goes up a star
  -- (pt27-fixes, play-test 27) ...counted only while they're on to you: a
  -- cop sees you, or a chasing cop is within starChaseNear m (hidden and
  -- alone, "Still running" added a star 40 s in). false: every second
  -- counts, seen or not (the old way)
  starNeedsChase = true,
  starChaseNear = 60.0,   -- m
  -- (foot-chase-3) ...except on foot, unseen, sightDeepOffRoad m or more
  -- from a lane (hidden in the sf pool, a cop waiting 25 m off at the
  -- plaza's edge added a star). false: a cop near counts there too
  starHiddenDeep = true,
  -- how chasing cops drive near you (needs the modtown hook; on the stock
  -- hook: the game's own chase, which aims at your car and rams it)
  copsChaseOnFoot = true, -- on foot, cops drive to you, not to the car you left
  copsBrake = true,       -- cops brake as they close in on you on foot or in a slow car (box you in, don't ram)
  copBrakeBelow = 8.0,    -- m/s; your car slower than this counts as slow
  copBrakeDecel = 5.0,    -- m/s^2; the braking curve cops approach with
  copBrakeFrom = 40.0,    -- m/s; no cap while the curve allows more than this (far off)
  -- (play-fixes-8, play-test 30) on foot, a chasing cop with your car (or
  -- a car you left) in its way is sent past it on a side with room, or
  -- with none stops copShoveStop m short of it, instead of driving through:
  -- it shoved the empty car 24 m down an sf hill at up to 7 m/s
  -- (shoveguard.lua; false: the game's own, the car is pushed)
  copShoveGuard = true,
  copShoveParked = true,      -- the cars you left too, not only yours
  copShoveScan = 30.0,        -- m ahead of the cop looked at
  copShoveMargin = 0.3,       -- m across, on top of both half widths: "in its way"
  copShoveCopHalfWidth = 1.0, -- m (a police car)
  copShoveCopHalfLength = 2.5,
  copShovePass = true,        -- sent past on a side with room (false: it only stops short)
  copShovePassGap = 1.2,      -- m between the car and the passing line's cop, past "in its way"
  copShovePassSpeed = 5.0,    -- m/s while passing...
  copShovePassNear = 15.0,    -- m ...from this far behind the car
  copShovePassCarrot = 16.0,  -- m ahead along the passing line it is sent to (under ~12.5 m the AI stops)
  copShovePassMin = 2.0,      -- m/s; still in the car's way on its pass: the braking curve, but no less than this
  copShovePassScrape = 0.25,  -- m; at the stop line it still creeps on at copShovePassMin when no more than this short of clear
  copShovePassStuck = 3.0,    -- s not moving on its pass: stops short instead
  copShovePassSteer = true,   -- and the hook's steering offset onto that line (the target alone moved it over 1.8 m in 19 m)
  copShovePassSteerMax = 5.5, -- m (the hook clamps at 6)
  copShovePassSteerRate = 6.0, -- m/s the offset eases at
  copShoveStop = 1.0,         -- m short of the car it stops (no room to pass)
  copShoveDecel = 5.0,        -- m/s2, that braking curve
  copStopDistance = 10.0, -- m between car centres where a cop stops by your car (< bustDistance)
  copStopDistanceFoot = 6.0, -- m from you on foot (car centre; its bumper is ~2.4 m nearer)
  -- (pt27-fixes, play-test 27) on foot and moving, a chasing cop within
  -- copFootCloseInRange m that sees you is sent copFootCloseInLead m past
  -- you and held to your speed plus a braking curve to copFootCloseInStop
  -- m: it keeps right behind you (inside bustDistanceFootMoving) instead
  -- of shadowing a sprinting ped 12-14 m back for good (the game's route
  -- stops ~12.5 m short of its target). false: sent to you (the old way)
  copFootCloseIn = true,
  copFootCloseInRange = 40.0, -- m
  copFootCloseInLead = 15.0,  -- m
  copFootCloseInStop = 5.0,   -- m (car centre)
  -- ...at once only within copFootCloseInRoad m of a traffic lane; off
  -- the road network (parks, the places you hide in: closing in at once it
  -- drove in after you at speed and busted you there, foot_hide sf,
  -- foot_seen_lost London) only once it has shadowed you, within
  -- copFootShadowNear m and seeing you, for copFootShadowTime s.
  -- copFootCloseInRoad nil: at once everywhere
  copFootCloseInRoad = 15.0,  -- m
  copFootShadowNear = 20.0,   -- m
  copFootShadowTime = 5.0,    -- s
  -- (foot-chase-2, play-test 28) ...but cops shadowing you that way drove
  -- into the hiding places after you (the sf sculpture pool, London's park)
  -- and busted you there. Now, farther than copFootKeepToRoad m from a lane
  -- (copsight.roadDistance), a cop that sees you is sent to the road's edge
  -- nearest you (copFootRoadEdge m off the outer lane line) instead of to
  -- you; closing in needs you within copFootCloseInRoad m of a lane (the
  -- shadow gate above is off) and its carrot is kept within
  -- copFootKeepToRoad m of one. nil: they drive in after you (the old way)
  copFootKeepToRoad = 15.0,   -- m
  copFootRoadEdge = 4.0,      -- m
  -- (foot-chase-3) ...and a cop that is itself that far off the road goes
  -- back to it (the road point nearest a point this far beyond it, away
  -- from you) instead of holding where it is: one that had followed you up
  -- the sf pool's slope sat in the pool 11 m off, seeing you, for a
  -- minute. nil: it holds there (foot-chase-2)
  copFootOffRoadBack = 15.0,  -- m
  -- (foot-chase-4, play-test 30) ...except for a ped standing still within
  -- copFootStandOff m of a lane, seen by a chasing cop within
  -- copFootStandRange m whose way to him is flat open ground (the ground
  -- every 4 m within copFootStandFlat m of his height, a line 0.8 m up
  -- clear): that cop drives up to him (and busts him). Standing on the
  -- grass by Parliament 16 m from a lane, two cops watched from the road
  -- 21-24 m off for a minute, bust timer 0. The hiding places are farther
  -- in (sf pool 31-40 m, London park 40 m) or not flat. nil: off (the old way)
  copFootStandOff = 25.0,     -- m from a lane
  copFootStandRange = 40.0,   -- m from the cop
  copFootStandFlat = 1.5,     -- m
  -- (foot-chase-4, play-test 30) on foot, a chasing cop's ChaseRange (the
  -- hook drops a cop farther than that from where it's sent) is kept this
  -- far past where it's sent, and a cop is sent to you the moment it's
  -- recruited. Before its first chase target the hook measured the range
  -- to your parked car: 686 m off it, every cop recruited was dropped the
  -- next frame, and nobody ever came (pt30_rechase to=nobust_far). nil:
  -- the range set at recruiting only (the old way)
  copChaseRangeFoot = 100.0,  -- m
  -- (foot-chase-2) a close-in cop is aimed this far beside you (on the side
  -- of your running line it's already on), so it pulls up alongside you
  -- instead of driving through you: it ran sprinting peds over from behind
  -- (health -21..-38). 0: straight at you (the old way)
  copFootCloseInSide = 3.0,   -- m
  -- (foot-chase-2) ...and matches only your speed away from it, not your
  -- whole speed (turning across or back at it, it came on at your speed plus
  -- the braking curve and hit you). false: your whole speed (the old way)
  copFootCloseInAlong = true,
  -- (foot-chase-3) ...and brakes fully within copFootCloseInBrake m of you
  -- while you run at it (over copFootCloseInBrakeTowards m/s of your speed
  -- towards it): swerving into it, the braking curve still let it come on
  -- and it hit you (pt28_foot_dodge to=zig sf, -12). nil: off
  copFootCloseInBrake = 10.0,       -- m (car centre)
  copFootCloseInBrakeTowards = 1.5, -- m/s
  copFootCloseInBrakeNear = 4.0,    -- m (car centre): ...and this close whatever you do (a cop
                                    --    creeping at 3.3 m/s bumped you, -14). 0: off
  -- (foot-cops, 2026-12-22) an officer on foot: a chasing cop stopped within
  -- footCopRange m of you on foot, seeing you, for footCopStill s sends its
  -- officer after you (footcop.lua; one at a time). He runs where cars
  -- can't, and busts you like a cop car right on you. His car waits for
  -- him. false: nobody gets out (0.3.13)
  footCop = true,
  footCopFrom = 1,            -- stars
  footCopRange = 35.0,        -- m
  footCopStill = 0.7,         -- s
  footCopOutTime = 0.4,       -- s he stands at the door first
  -- his run per star, times your own top speed on foot. Your ped is a man
  -- or a woman at random, and the stock woman runs slower (footCopRuns, m/s,
  -- measured): at a fixed speed he always caught her
  footCopSpeed = { 0.85, 0.88, 0.92, 0.96, 1.0 },
  footCopRuns = { pedmodel_man = 7.1, pedmodel_woman = 5.6 },
  footCopBust = 2.5,          -- m; this close the bust timer runs (bustTime)...
  footCopBustRate = 0.6,      -- ...at this rate while you're moving (standing: 1)
  footCopStop = 1.2,          -- m he stops from you
  footCopLeash = 60.0,        -- m from his car he gives up
  footCopTime = 45.0,         -- s out he gives up
  footCopLook = 3.0,          -- s he looks round where you were last seen, then goes back
  footCopAgain = 6.0,         -- s after one is back before the next gets out
  footCopBackSpeed = 1.0,     -- times the stock run, back to his car
  footCopBackTime = 25.0,     -- s at most, then he's put away
  footCopHide = 25.0,         -- m from you and out of your sight on his way back: put away
  footCopForget = 90.0,       -- m from you: put away
  footCopStuck = 3.0,         -- s without getting 1 m on: gives up
  footCopFlat = 1.5,          -- m the ground may differ on a straight way; else he follows your trail
  footCopStepUp = 0.8,        -- m he climbs...
  footCopStepDown = 1.2,      -- m ...or drops at a step; more: he won't go there
  footCopModel = "pedmodel_man",
  footCopOutfit = 10,         -- 0-47: blue jacket, white shirt, dark tie, navy trousers (nearest to a uniform)
  -- on foot, cops have to see you (copsight.lua; needs the modtown hook):
  -- they drive to where they last saw you, search around it, and lose you
  -- after a while. Off: the in-car rule above (escapeDistance/escapeTime).
  copSight = true,
  sightRange = 90.0,      -- m; a cop sees you this far with a clear line to you...
  sightRangeOffRoad = 35.0, -- m ...or this far when you're off the road network (park, alley, plaza)
  sightOffRoadDistance = 15.0, -- m from the nearest traffic lane: "off the road network"
  sightAlways = 12.0,     -- m; this close they see you whatever is in the way
  sightInterval = 0.25,   -- s between one cop's sight checks
  sightProbeStep = 10.0,  -- m; the sight line is probed in pieces this long (long probes can
                          --    overflow the city collision, docs/lua-api-notes.md)
  sightEyeHeight = 1.3,   -- m above the cop car's centre the line starts
  sightTargetHeight = 1.4, -- m above your feet it ends
  sightSearchRadius = 25.0, -- m; a cop this close to the last known position is searching...
  sightSearchReach = 120.0, -- m ...or this close and not getting 5 m closer for
  sightSearchStall = 5.0,   -- s this long (the roads don't go nearer; only with sightReroute off:
                            --    with it on, that cop is re-routed and searches once it gets there)
  sightSearchSpread = 60.0, -- m; searching cops drive to points this far around it
  sightSearchOnRoads = true, -- ...snapped to the nearest traffic lane (within 40 m): they search the roads...
  sightSearchTries = 6,     -- ...preferring (of this many random ones) a point the last known position can be seen from
  sightSearchHop = 8.0,   -- s before a searching cop picks another point
  sightLoseTime = 10.0,   -- s unseen after the search started: you've lost them
  -- (foot-chase-3) on foot, also unseen this long in all (x escapeScale:
  -- 20 / 25 / 30 s at 1-3 stars, as the off-road count): arriving unseen at
  -- London's park the search had started on the way, and they were lost
  -- 3-5 s after you got there. nil / 0: no minimum (the old way)
  sightLoseMinUnseen = 20.0, -- s
  -- (pt27-fixes, play-test 27) on foot, unseen off the road network
  -- (farther than sightOffRoadDistance from a lane: where cars can't go)
  -- before any cop reached where they last saw you, the count runs anyway
  -- at this rate (hidden in the sf sculpture's pool it never started).
  -- false: only after the search started (the old way)
  sightLoseOffRoad = 0.5,
  -- (foot-chase-2, play-test 28) ...also once the search has started: a far
  -- cop that "gives up" on the last known position (no road point near it)
  -- counts as having searched, and hidden where they last saw you the
  -- count froze for good (London park 28-62 s). false: only before the
  -- search started (pt27-fixes)
  sightLoseOffRoadAlways = true,
  -- (foot-chase-2, play-test 28) on foot and unseen with every chasing cop
  -- farther than this from you, the count runs at the full rate, search or
  -- not (a close-in cop that overshot a turning ped was routed 300-470 m
  -- off and no search ever started: still wanted for good; a cop left
  -- 93-145 m off, unseen and re-routing, for 30 s in pt28_foot_dodge
  -- to=zig). Just past sightRange: none of them can see you from there.
  -- nil: off
  sightLoseFar = 100.0,   -- m
  -- (foot-chase-2) "from a lane" counts only lanes within this many m above
  -- or below you (copsight.roadDistance): sf's AI path 388 crosses the
  -- Ferry Building sculpture at y 18 over its pool (y 5), which read 0-14 m
  -- from a lane. nil: flat, any height (the old way)
  roadDistanceLevel = 6.0, -- m
  -- (foot-chase-3) deep in a place off the road network (this far from a
  -- lane or more) a cop sees you only within sightRangeDeep m: the sf
  -- sculpture pool is 31-32 m from the plaza's lane and a cop waiting at
  -- the road's edge watched you in it from 26-30 m for a minute (London's
  -- park, 40 m in, was already out of sightRangeOffRoad from its edge).
  -- nil: sightRangeOffRoad (the old way)
  sightRangeDeep = 20.0,  -- m (25: a cop at the plaza's edge saw the pool's west end from 24 m)
  sightDeepOffRoad = 28.0, -- m
  -- (foot-chase-4, play-test 30) ...only where you're in cover: of eight
  -- level lines sightCoverRange m long, sightCoverHeight m above your feet,
  -- at least sightDeepCover blocked (the pool's rim, its sculpture, walls).
  -- On the open Ferry Building apron (28 m from a lane, flat paving) a cop
  -- 24 m off with a clear view couldn't see you. nil: everywhere that far
  -- from a lane (foot-chase-3)
  sightDeepCover = 4,
  sightCoverRange = 20.0,  -- m
  sightCoverHeight = 1.5,  -- m
  -- (foot-chase-3) searching cops only search road points within
  -- roadDistanceLevel m of the height where they last saw you: sf's AI path
  -- 388 runs over the sculpture above the pool, and a cop sent there drove
  -- over the grass rim and rolled into the pool. false: any (the old way)
  sightSearchLevel = true,
  -- (foot-chase-3) ...and only points that snapped to a lane: with no lane
  -- within 40 m of the random point, the point itself was searched, and in
  -- London's park the cop drove across the grass past you to it. false: the
  -- point itself (the old way)
  sightSearchRoadOnly = true,
  -- (foot-chase-3) ...and not points the straight line to which, from the
  -- cop, crosses a place sightDeepOffRoad m or more from a lane: the route's
  -- last leg runs straight, and cops sent over the sf sculpture's grass rim
  -- dropped into the pool and were stuck there beside you (busted). false:
  -- any (the old way)
  sightSearchAvoidDeep = true,
  -- (foot-chase-3) road points (copsight.nearestRoad: re-routes, the road's
  -- edge by you, search points) are only taken within this many m above
  -- or below the point they're for: the road "nearest" the sf pool (y 5)
  -- was the raised road west of it (y 15), and cops sent there drove across
  -- the pool and were stuck in it, 13 m from you. nil: any height, a height
  -- difference counting 3 times (the old way)
  roadPointLevel = 8.0,   -- m
  -- re-routing (copsight.lua): a cop that makes no progress towards where
  -- it's sent (held up behind a building, on a ledge, in a pocket off the
  -- road) is sent to a point on the road network instead
  sightReroute = true,
  sightRerouteTime = 5.0,   -- s without getting sightRerouteGain m closer to its target while staying within
  sightRerouteMoved = 15.0, -- m of one spot: stuck (held up)...
  sightRerouteLong = 20.0,  -- s ...or this long no closer, wherever it drives (round in circles)
  sightRerouteGain = 5.0,   -- m
  sightRerouteMin = 18.0,   -- m; closer than this to its target it isn't stuck (a cop stops ~12.5 m short of a point)
  sightRerouteReach = 14.0, -- m; this close to its road point it's got there (it stays there, looking)
  sightRerouteSnap = 80.0,  -- m; first try: the road point nearest the target, if one is this close
  sightRerouteSpread = 50.0, -- m; next tries: a road point about this far around the target, away from where it got stuck
  sightRerouteAvoid = 20.0, -- m; ...and this far from road points it already got stuck on the way to
  sightRerouteKeep = 20.0,  -- m; the target may move this far (a seen player) before the cop drives straight at it again
  sightRerouteTries = 3,    -- re-routes per target; then it gives up on it (last known position: counts as searched)
  sightRerouteResends = 1,  -- a cop held up on the way to its road point is re-sent (a fresh chase) this many times,
                            --    then dropped from the chase (cool-down) so another one comes
  sightRouteNear = 60.0,    -- m; farther than this from its target a cop drives to the road point nearest it
                            --    (the route's last leg runs straight at the target, off the road too)
  -- (cop-unstick) a chasing cop stuck for good (copunstick.lua): one that
  -- dropped into the sf sculpture pool's basin never drove out, and sat
  -- there for the rest of the chase; re-sends and re-routes don't free a
  -- wedged cop. Trying to move (farther than copUnstickNear m from where
  -- it's sent, copUnstickOffRoad m+ off the road, or re-routed by copsight
  -- to a road point it hasn't reached) but within
  -- copUnstickMoved m of one spot for copUnstickTime s: stuck. Out of your
  -- view it's put on the nearest lane on its level that is out of view too
  -- and sent after you again; in view it's called off (copUnstickRelease)
  -- and moved once out of view. false / nil: off (the old way)
  copUnstick = true,
  copUnstickTime = 10.0,      -- s
  copUnstickMoved = 8.0,      -- m
  copUnstickNear = 16.0,      -- m (a cop stops ~12.5 m short of a point by itself)
  copUnstickOffRoad = 15.0,   -- m from a lane (copFootKeepToRoad: cops aren't meant to wait off the road); nil: off
  copUnstickViewRange = 150.0, -- m from the camera: farther is out of view
  copUnstickViewAngle = 70.0, -- deg off the camera's facing: out of view
  copUnstickViewNear = 25.0,  -- m from the camera, in that cone: in view whatever the sight lines say
  copUnstickMinPlayer = 30.0, -- m; never put closer than this to you
  copUnstickClear = 7.0,      -- m round the spot with no other car (and not your car)
  copUnstickSearch = 60.0,    -- m; lane points looked for this far round the stuck cop...
  copUnstickLevel = 4.0,      -- m ...no more than this above or below it (nil: roadPointLevel's 8 m; put on
                              --    the raised road 10 m above the sf pool, one drove straight back down into it)
  copUnstickLift = 0.5,       -- m above the ground the car is put
  copUnstickMax = 2,          -- times one cop is moved and sent again per chase; after that it's called off
  copUnstickRelease = true,   -- in view (or no spot): called off the chase until it can be moved. false: left chasing
  -- blocking (copblock.lua): in a slow car, one chasing cop drives round and
  -- stops in front of it, so you can't just drive straight off
  copsBlock = true,
  copBlockAhead = 9.0,    -- m from your car's centre to where the blocker stops, along your car's facing
  copBlockLead = 1.0,     -- s; plus your forward speed times this while you still roll
  copBlockClear = 4.0,    -- m of wall-free road needed past that spot, else nobody blocks
  copBlockPassOffset = 4.5, -- m to the side of your car a blocker coming from behind passes at
  copBlockPassUntil = -2.0, -- m ahead of your car's centre (negative: behind) where it stops passing and turns in
  copBlockPassSpeed = 6.0,  -- m/s; its top speed this close to your car...
  copBlockPassNear = 40.0,  -- m ...(also where it starts moving over to the passing line)
  copBlockCarrot = 20.0,  -- m; the point a blocker is sent to is kept at least this far ahead of it (the
                          -- AI slows to a stop within ~12.5 m of its target; the speed cap does the stopping)
  copBlockStop = 1.0,     -- m short of the spot its braking curve ends
  copBlockHoldRadius = 2.5, -- m; stopped this close to the spot, it holds there (brakes on)...
  copBlockHoldMin = 1.5,  -- m ...while that spot is still this far ahead of your car's centre (touching: ~4.8)...
  copBlockHoldSide = 6.0, -- m ...and no further than this to the side (you turned away: it blocks anew)
  copBlockHoldBelow = 15.0, -- m/s; a blocker holding its spot keeps holding while your car is slower than this
  copBlockPickMin = 30.0, -- m; a cop closer than this behind your car isn't picked to block (it'd have to pull out round you)
  copBlockInLine = 9.0,   -- m; a blocker this close behind you, in line with your car, is dropped (it'd push you)
  copBlockStuckTime = 6.0, -- s without getting 2 m closer to the spot: given up...
  copBlockBanTime = 20.0, -- s ...for this long (the normal box-in takes over)

  -- busted / wasted: respawn on foot, own car parked at the kerb beside you
  respawnDelay = { busted = 2.5, wasted = 2.0 }, -- s between the message and the cut
  respawnCarKerb = 0.4,   -- 0 = outer traffic lane, 1 = pedestrians' sidewalk line
  respawnPedAhead = 4.0,  -- m along the pavement from the parked car
  respawnMinSegment = 8.0, -- m; ignore sidewalk segments shorter than this (corners)
  respawnMaxSlope = 0.12, -- rise per metre; steeper pavements are skipped (a parked car holds
                          -- even on 0.35, parked_hill; this keeps the upright drop onto the kerb gentle)
  respawnMaxKerbGap = 15.0, -- m; lane-to-sidewalk gaps above this are bad map data (seen: 100 m)
  respawnJunctionClear = 20.0, -- m; keep this far from the junctions at a road's ends
  respawnFallbackDistance = 80, -- m; cities without spots: nearest pavement this far off
  -- a respawn spot must be out in the open on the city's top surface: London's
  -- AI map has pavements on Tube platforms and in the void under the streets
  -- (y -13). Checked with short downward probes from this high above the
  -- pavement (never one long probe: see docs/lua-api-notes.md, "Ped ground snap")
  respawnOpenAbove = 40.0, -- m of nothing solid above the pavement and the kerb
  respawnProbeStep = 20.0, -- m per probe of that check
  respawnGroundGap = 1.5, -- m; the ground under the spot must be this close to the sidewalk line
  respawnProbeTries = 60, -- nearest candidate spots checked with probes (the rest are farther)
  -- busted: away from the cops that arrested you
  respawnBustAway = 150.0, -- m; a busted respawn is at least this far from where you were busted
  respawnCopClear = 50.0, -- m; cops this close to the spot are sent back to their posts (Reset)
  respawnAnchorReach = 60.0, -- m; an anchor with no pavement this close that is respawnBustAway
                          -- from the bust is skipped for the next one
  -- per city (level name): anchors {x, z, label}; the nearest one of the
  -- right kind is used, snapped to the closest sidewalk. Picked from the
  -- AI map's intersections, not from real buildings.
  respawnSpots = {
    sf = {
      hospital = { { -745.8, 48.3, "hospital" }, { -1189.3, 1022.2, "hospital" }, { -1756.7, -791.9, "hospital" } },
      police   = { { -651.3, -737.6, "police" }, { -41.7, 25.4, "police" }, { -1312.0, 48.2, "police" } },
    },
    -- London (london-escape): pavements found by respawn_anchors to=probe
    -- (a 6 x 6 grid of intersections; all on the street level, open sky,
    -- no water), checked with real respawns and screenshots (respawn_anchors)
    london = {
      hospital = { { 78.6, -56.4, "hospital" }, { 561.0, -555.0, "hospital" }, { -781.7, 201.0, "hospital" } },
      police   = { { -369.8, -318.7, "police" }, { 990.6, 34.3, "police" }, { -1148.9, -444.0, "police" },
                   { 133.2, 546.0, "police" } },
    },
  },
  -- per city (level name): config values replaced while that city is
  -- loaded (citytune.lua; the others keep the values above)
  cityTuning = {
    -- sf (chase-balance): with the cops already 25-38 m behind (stars_run
    -- _close), the base values held them 20-45 m back at every star level:
    -- each bend the car slows for lets them close again, and round a corner
    -- the one following sees you again within a second (sight range 110 m+).
    -- 2 of 9 runs at 1-3 stars escaped, after 84-97 s. So in sf cops drop
    -- back faster while you drive, more so at 1-2 stars, and once they've
    -- lost sight of you they have to come within carSpotRange to spot you
    -- again (as in London)
    -- (low-star-balance) That made 1-2 stars too easy: the cops fell back
    -- to ~45 m in 6 s and the car was lost over the first crest every run
    -- (12-13 s, spot range 40/45 m). Now at 1-2 stars they drop back a
    -- little slower and spot you again within 55 m (as at 3 stars): the
    -- cop cresting the hill 41-46 m behind sees you again, and losing them
    -- takes 22-47 s (stars_run _close, PLAN "Low-star balance")
    sf = {
      carSpotRange = { 55, 55, 55, 65, 75 },
      copChaseNearOver = { -5.0, -4.5, -3.5, -2.0, -1.5 },
      copChaseOver = { -4.0, -3.5, -2.5, -1.0, -0.5 },
      copChaseFarOver = { -6.0, -5.5, -4.0, -3.0, -2.0 },
      carSightLoseTime = 5.0,
      -- (foot-chase-2, play-test 28) 1 star was the hardest to escape in
      -- a car: its 250 m alert range left the third chase slot free
      -- (MaximumCopsLimit 3), and the game's own pursuit put a cop you
      -- sped past into it, right on you (n2 -> n3 at 18 s, 9-23 m off;
      -- cops 35-54 m back against 57-72 m at 2-3 stars, one run not lost
      -- in 139 s). Not recruiting cops ahead of you didn't help (it's not
      -- our recruiting). With 400 m, as at 2 stars, a far cop behind
      -- fills the slot at the start
      alertRange = { 400, 400, 550, 700, 850 },
    },
    -- London's long straight roads kept a fleeing car in the cops' sight:
    -- with the straight-on autopilot 0 sight losses in 7 runs; turning at
    -- junctions broke the line 11 times in a run, but the cop that came
    -- round the corner after you saw you again 50-90 m down the next road
    -- every time (stars_run to=2_pin_turn). So round a corner they have to
    -- come within carSpotRange to spot you again (london-escape)
    london = {
      -- 10 at 5 stars, not 12: with 12 police cars in view London ran at
      -- ~30-37 fps against ~45 with 6 (the user's call, 2026-12-21)
      starCops = { 3, 3, 5, 8, 10 },
      -- (low-star-balance: 1-2 stars were 55 / 60 m, chase margins -3 /
      -- -2.5 near, -2 / -1.5 mid, -4 / -3.5 far: 2 stars took 56-109 s with
      -- the cop re-spotting you 39-50 m behind. Now 1-2 stars as sf's)
      carSpotRange = { 45, 50, 65, 70, 75 },
      -- and while you keep driving, cops in the middle band and far off drop
      -- back a little faster than in sf (gaps of 45 m+ to turn off in)
      copChaseNearOver = { -5.0, -4.5, -2.0, -1.5, -1.5 },
      copChaseOver = { -4.0, -3.5, -1.25, -1.0, -0.75 },
      copChaseFarOver = { -6.0, -5.5, -3.0, -2.5, -2.0 },
      -- out of sight after a search: lost after 5 s x escapeScale (sf 6 s;
      -- at 3 stars the autopilot's longest unseen spells were 9.1-9.4 s
      -- against 9 s needed after the search started)
      carSightLoseTime = 5.0,
    },
  },
  -- traffic reacting to you on foot (reactions.lua): cars brake for you in
  -- their lane, wait, honk, and drive on when you're out of the way
  trafficYields = true,
  yieldScanRadius = 70.0, -- m; traffic this close to you is checked
  yieldLookAhead = 55.0,  -- m ahead of a car's centre it looks for you
  yieldPedRadius = 0.6,   -- m; your width, added to the car's lane width
  yieldStopGap = 2.5,     -- m between its bumper and you when it stops
  yieldQueueGap = 2.0,    -- m between queued cars
  yieldDecel = 4.5,       -- m/s^2; how hard it plans to brake
  yieldMaxDecel = 9.0,    -- m/s^2; hardest it can brake (step out late: it hits you)
  yieldAccel = 3.0,       -- m/s^2; pulling away again
  -- afterwards it drives on as its AI drove, a little faster to catch up:
  yieldCatchUpBoost = 0.4, -- at most this much faster (0.4 = 40 %)...
  yieldCatchUpDist = 60.0, -- ...when this many m behind its AI (less when closer)
  yieldCatchUpMin = 0.7,  -- m/s extra, so the last metres close too
  yieldReleaseLag = 0.3,  -- m; this close to its AI it's let go
  yieldLetGoDistance = 120.0, -- m from you, driving: let go (jumps to its AI)
  yieldMaxLag = 300.0,    -- m; held back further than this it jumps ahead
  yieldJump = 15.0,       -- m in one frame: the game moved it (recycled)
  -- with the modtown hook: brake the AI itself (SetSpeedCap) and honk with
  -- the car's own horn; false (or the stock hook) = the lag replay above,
  -- with silent honks
  yieldUseHook = true,
  yieldHonkDelay = 1.0,   -- s stopped for you before it honks...
  yieldHonkRepeat = 3.5,  -- s ...and again every so often
  yieldHonkRetry = 1.0,   -- s a honk is retried for while its horn is busy or has no sound slot
  yieldIgnoreJacked = true, -- the car you're carjacking doesn't honk at you (false: it did, play-test 22)

  -- pedestrians dodging you (peddodge.lua; needs the modtown hook): sprint
  -- at a pedestrian and it dives aside with its stock dive, or braces first
  -- if it was standing. (They dodge your car by themselves: stock AI.)
  pedDodge = true,
  pedDodgeMinSpeed = 4.0,   -- m/s; you must be running at least this fast (walking is 1.5-2)
  pedDodgeWarnTime = 1.0,   -- s; a ped you'd reach within this reacts...
  pedDodgeWidth = 1.1,      -- m; ...if it's this close to your line
  pedDodgeScanInterval = 0.1, -- s between scans while you sprint
  pedDodgeCooldown = 6.0,   -- s before the same ped reacts again
  pedDodgeWallCheck = 3.0,  -- m; it won't dive into a wall this close (other side, or just brace)
  pedDodgeBraceTime = 1.5,  -- s a standing ped may brace before it dives
  pedDodgeStuckTime = 8.0,  -- s; still in a dive/brace sequence after this: stood up
  pedDodgeRecycleJump = 10.0, -- m in one frame: the game recycled that ped
  pedDodgeShout = true,     -- they shout (their own avoidance reaction)
  -- the same for your car, on top of the stock AI (off: the stock peds
  -- already run or back away from the player's car, 3 of 3 in ped_dodge_car)
  pedDodgeCars = false,
  -- cops chasing you: the stock peds don't watch them, so they dive for them
  pedDodgeCops = true,
  pedDodgeCopRange = 150.0, -- m from you; chasing cops farther off are ignored
  -- cars (yours with pedDodgeCars, chasing cops):
  pedDodgeCarMinSpeed = 8.0, -- m/s
  pedDodgeCarWarnTime = 1.0, -- s ahead
  pedDodgeCarWidth = 2.0,    -- m from the car's line

  -- the mission chain (missions.lua): the key starts the next mission
  missions = true,
  missionKey = DIK_M,       -- (twice: give it up)
  missionKeyName = "M",
  missionPay = { 1500, 3000, 4000, 5000, 10000, 5000, 6000, 8000, 7000, 20000 }, -- $ per mission; the car's (2) less up to half for damage
  missionReplayPay = 0.5,   -- all done: one played again pays this share
  missionRoadMax = 1.5,     -- a stop is at most this x its longest straight distance by road (best of 5 tries)
  missionPickTime = 3.0,    -- s without the key until the one shown starts
  missionHintDelay = 12.0,  -- s into a level: "M: mission 1, ..." (once)
  missionNextDelay = 8.0,   -- s after one is done: the next one's hint
  missionAgainDelay = 6.0,  -- s after a failure: "M: try the mission again"
  missionStopRadius = 20.0, -- m from the kerb spot, stopped (missionStopSpeed m/s for missionStopTime s)
  missionStopSlack = 8.0,   -- m further once you've been within that (rolled back a little)
  missionPickRadius = 14.0, -- (someone waiting: they walk to the car...
  missionBoardTime = 10.0,  -- ...and are in after this many s at most)
  missionWave = true,       -- they wave when you're within missionWaveDist m
  missionWaveDist = 70.0,
  missionWaveEvery = 2.0,
  missionWallMax = 24.0,    -- a stop has a building within this many m of the pavement (not a bridge or a park)...
  missionTallWall = 14.0,   -- ...the bank one this high
  missionStopTries = 40,
  missionStopSpeed = 0.8,
  missionStopTime = 0.6,
  missionMapIconIndex = 2,
  missionMeetMin = 150.0,   -- m from you to the passenger...
  missionMeetMax = 350.0,
  missionRideMin = 700.0,   -- ...and from there to the drop-off (straight lines)
  missionRideMax = 1300.0,
  missionRideSpeed = 13.0,  -- m/s along the roads the time is worked out with...
  missionRideGrace = 25.0,  -- ...plus this many s
  missionOutTime = 20.0,    -- s out of the car with them aboard
  missionCars = {           -- { model, name }: the first you can drive and aren't driving
    default = { { "vpauditt", "Audi TT" }, { "vpcoop2k", "Mini Cooper" } },
    london = { { "vpdb7", "Aston Martin" }, { "vpauditt", "Audi TT" } },
  },
  missionCarMin = 250.0,    -- m from you to the car...
  missionCarMax = 600.0,
  missionDropMin = 700.0,   -- ...and from there to the lock-up
  missionDropMax = 1300.0,
  missionCarDamage = 0.3,   -- damage (share of a wreck) after you take it that fails it
  missionHeadStart = 5.0,   -- 3 to 5: s no cop can bust you once the stars come (you're standing at a kerb)
  missionGetawayStars = 3,  -- 3, the getaway: stars once they're in...
  missionGetawayMin = 800.0, -- ...and m from there to the drop-off
  missionGetawayMax = 1400.0,
  missionCopStars = 4,      -- 4, the police car: stars once you have it (3: the autopilot lost them in 15-29 s)
  missionCopMax = 1500.0,   -- m from you to it at most...
  missionCopRoad = 25.0,    -- ...and from it to a kerb
  missionBigStars = { 4, 5 }, -- 5, the big one: stars as you leave the bank, and half way to the hideout
  -- buildings that look the part ({ x, z, y }; picked from shots, mission to=banks): the nearest one...
  missionBanks = {
    sf = { { -184, 141, 7 }, { -373, 237, 8 }, { -1003, -142, 52 }, { -200, 459, 13 }, { -1780, 916, 54 } },
    london = { { 879, -697, 5 }, { 446, -238, 0 }, { 493, -519, 5 }, { -598, 181, 0 }, { 346, -34, 0 }, { 324, -559, 5 },
               { -267, -578, 5 }, { 704, -847, 5 }, { -729, -754, 5 } },
  },
  missionBankMin = 350.0,   -- ...this many m off at least...
  missionBankFar = 1500.0,  -- ...and at most; none: a tall building up to missionBankMax m off
  missionBankMax = 700.0,
  missionBankTime = 10.0,   -- s they're inside
  missionHideoutMin = 1000.0, -- ...and from it to the hideout
  missionHideoutMax = 1700.0,
  missionHideoutSpeed = 6.0, -- m/s: slower than this there and you're in, cops or not
  -- ==== missions 6 to 8 (missions2.lua): begin ====
  -- 6, loose ends (how the car runs: quarry*)
  missionLooseNear = 130.0,  -- m from you to the thief's car at least...
  missionLooseFar = 450.0,   -- ...and at most
  missionLooseFlee = 60.0,   -- m; it runs once you're this near
  missionLooseLine = 120.0,  -- m; line 2 says "Thief: 85 m left" from here on, not the way there
  missionBagCar = 9.0,       -- m from the stopped car, stopped too: you have the bag...
  missionBagFoot = 6.5,      -- ...or this near on foot
  missionLooseStars = 2,     -- stars then
  missionLooseDropMin = 700.0, -- m from there to the drop-off
  missionLooseDropMax = 1300.0,
  -- 7, dead drops (where: missionspots.lua)
  missionDropsNear = 80.0,   -- m from you to the first case at least, and from one to the next...
  missionDropsLeg = 1100.0,  -- ...and at most (straight)...
  missionDropsAll = 2400.0,  -- ...all three ways together
  missionDropsRoad = 3000.0, -- m by road: a round longer than this is drawn again...
  missionDropsTries = 5,     -- ...so many times at most, the shortest taken
  missionDropsSpeed = 11.0,  -- m/s along the roads the time is worked out with...
  missionDropsRun = 5.5,     -- ...m/s on foot, there and back...
  missionDropsStop = 9.0,    -- ...s for each stop, out and in...
  missionDropsOut = 30.0,    -- m from where the way on foot starts: line 2 says get out
  missionDropsLevel = 2.5,   -- m higher or lower than you: the line on foot says "above" or "below"
  missionDropsGrace = 45.0,  -- ...plus this many s
  missionCaseRange = 150.0,  -- m a case is drawn within
  missionCaseSound = "waypoint",
  -- 8, make some noise
  missionNoiseCars = 3,      -- police cars to wreck
  missionNoiseNear = 300.0,  -- m; none this near at the start: missionNoiseStars stars, so that they come
  missionNoiseStars = 3,
  missionNoiseEnd = 2,       -- stars at least once the last one is wrecked (there's something to lose)
  missionNoiseKeep = 8,      -- fewer whole ones than this in the city: wrecks are put back on duty...
  missionNoiseClear = 150.0, -- ...one every 2 s, this far from you and out of your view
  missionNoiseReach = 7.0,   -- m between the cars' middles: a crash with you...
  missionNoiseRamMin = 5.0,  -- ...at this many m/s towards it: a ram
  missionNoiseRam = 60.0,    -- m/s of rams in all that wreck one (the game's own damage: 20 rams)
  -- ==== missions 6 to 8: end ====
  -- ==== missions 9 and 10 (missions2.lua): begin ====
  -- 9, stunt driver (what counts as a near miss or a jump: stunt*)
  missionFilmGoal = { default = 6, london = 4 }, -- points to get (the autopilot trying: 4-6 in 180 s in sf, 2-5 in London; a goal met ends the count)...
  missionFilmTime = { default = 180, london = 180 }, -- ...in this many s
  missionFilmCombo = 2,      -- a near miss is 1 point; from the second in a row (stuntComboTime): this many
  missionFilmJump = 2,       -- a jump...
  missionFilmLong = 25,      -- ...and one of this many m or more: one more
  missionFilmSpot = 40,      -- m; a take-off this near one they have on film counts for nothing
  missionFilmCrash = 4.0,    -- m/s of a jolt at which they complain...
  missionFilmGrumble = 6.0,  -- ...at most once in this many s
  missionFilmMin = 500.0,    -- m from where they get in to the studio
  missionFilmMax = 1000.0,
  missionFilmFar = 1200.0,   -- further off than this once it's all on film: another studio, as far from you as the first was
  -- 10, the last job (the chase as in 6: missionLooseFlee, missionLooseLine; the hideout as in 5)
  missionVaultNear = 130.0,  -- m from you to the courier's car at least...
  missionVaultFar = 450.0,   -- ...and at most
  missionVaultOut = 25.0,    -- m from the case: line 2 says get out
  missionVaultStars = { 4, 5 }, -- stars as you pick it up, and half way to the hideout
  -- ==== missions 9 and 10: end ====

  -- car-theft orders (jobs.lua, car-jobs branch): a garage posts an order
  -- for a car type that's in the city's traffic; steal one, drive it into
  -- the garage's zone and stop: paid (less its damage), you get out there,
  -- and the next order comes. Refused while you're wanted.
  carJobs = true,
  -- per city (level name): points {x, z, name}, each snapped to the
  -- nearest kerb (where a parked car goes); spots from job_spots (a clear
  -- straight lane before them, no cop near, on the top surface)
  carJobGarages = {
    sf = {
      { -167.3, -624.2, "docks" },     -- the waterfront boulevard
      { -357.9, 7.8, "downtown" },     -- the wide street by the towers
      { -180.0, 704.1, "north" },      -- the warehouse road
    },
    london = {
      { -13.3, 13.4, "Mall" },         -- by the park
      { 103.8, 261.8, "parkside" },    -- the road along the square
      { 343.9, -450.5, "backstreet" }, -- the narrow street
    },
  },
  carJobGarageChoices = 2,  -- each order comes from one of this many garages nearest to you (not the last one, if there's a choice)
  carJobSeed = nil,         -- a number fixes the order picks (tests); nil: seeded from the clock each level
  carJobRadius = 6.0,       -- m from the kerb spot (flat; within 4 m of its height)
  carJobHereFit = true,     -- line 2 at the garage in another car fits the line ("Hot box truck: you're here" with the
                            -- small map; false: "...: you're at the downtown" uncut, play-test 23)
  carJobStopSpeed = 0.6,    -- m/s; slower than this counts as stopped...
  carJobStopTime = 1.0,     -- s ...for this long in the zone
  carJobFirstDelay = 3.0,   -- s after the level starts before the first order
  carJobNextDelay = 4.0,    -- s after a delivery before the next order
  carJobDamageCut = 1.0,    -- payout lost per unit of damage (DamageAmount / MaxDamage): 1 = a wreck pays 0
  carJobRefuseRepeat = 4.0, -- s between "Lose the cops first" messages while you wait in the zone
  carJobRefuseText = "Lose the cops first",
  carJobMessageTime = 4.0,  -- s the order / delivery messages stay on the HUD
  carJobClearDistance = 40.0, -- m; the delivered car is put away once you're this far off in another car
  -- what the garage orders: traffic models (basename = what the order
  -- calls it); only models driving in the city at the time are ordered.
  -- The vp* lines are the stock player cars in Cruise traffic
  -- (tools/make-player-traffic.ps1; their traffic copies "vpbug_amb" count
  -- as "vpbug"), named as the car menu does. (play-fixes-7, play-test
  -- 29) va_sedans_s "US sedan" and va_euro_l "Euro saloon" (were "sedan"
  -- and "saloon": in London a sedan, which looks like one, was taken for
  -- the ordered saloon)
  carJobModels = {
    va_taxi_f = "taxi", va_bus_f = "city bus", va_limo_f = "limo", va_pickup_f = "pickup",
    va_eurovan_f = "van", va_wedelivertruck_f = "delivery truck",
    va_compact_s = "compact", va_sedans_s = "US sedan", va_largesuv_s = "big SUV", va_smallsuv_s = "small SUV",
    va_minivan_s = "minivan", va_diesels_s = "box truck", va_2siter_s = "two-seater",
    va_cab_l = "black cab", va_ddbus_l = "double-decker", va_cooper_l = "mini", va_euro_l = "Euro saloon",
    va_eurocargo_l = "lorry", va_ug_l = "hatchback", va_ultrasport_l = "sports car", va_2sitersport_l = "roadster",
    vpbug = "VW New Beetle", vpcoop = "Mini Cooper Classic", vpcab = "London Cab", vpmustang99 = "Ford Mustang GT",
    vpauditt = "Audi TT", vpdb7 = "Aston Martin DB7", vpbullet = "Ford Mustang Fastback", vpcaddie = "Cadillac Eldorado",
    -- (all-traffic: every player car in traffic, make-player-traffic.ps1 -Set all.
    -- vpbus and vpddbus are left out: next to the city bus and the
    -- double-decker of stock traffic an order for one would be a guess)
    vpcoop2k = "New Mini Cooper", vpdune = "VW New Beetle Dune", vpvwcup = "VW New Beetle RSi", vpford = "Ford F-350",
    vp4x4 = "Light Tactical Vehicle", vppanoz = "Panoz Roadster", vppanozgt = "Panoz GTR-1", vpcentury = "Freightliner Century",
  },
  -- (chase-fixes, play-test 26) the order's model weighted by its cars in
  -- traffic, among the models seen within carJobSeenRange m of you in the
  -- last carJobSeenWithin s (all of them while none was); scanned every
  -- carJobSeenEvery s. false: any model in traffic, the same chance each
  -- (the old way: in sf 6 of 18 never came within 120 m)
  carJobPickWeighted = true,
  carJobSeenRange = 200.0,  -- m
  carJobSeenWithin = 120.0, -- s
  carJobSeenEvery = 2.0,    -- s
  carJobPay = {
    default = 1000,
    va_limo_f = 2500, va_ultrasport_l = 2500, va_2sitersport_l = 2000, va_2siter_s = 1800,
    va_largesuv_s = 1500, va_cab_l = 1200, va_taxi_f = 1200,
    va_bus_f = 800, va_ddbus_l = 800, va_diesels_s = 700, va_eurocargo_l = 700, va_wedelivertruck_f = 700,
    vpdb7 = 3000, vpauditt = 2500, vpbullet = 2500, vpmustang99 = 2200, vpcaddie = 2000,
    vpbug = 1200, vpcoop = 1200, vpcab = 1200,
    vppanozgt = 3500, vppanoz = 2500, vpvwcup = 2200, vp4x4 = 2000, vpdune = 1600, vpcoop2k = 1500, vpford = 1500,
    vpcentury = 1200,
  },
  -- how the order is shown (besides the HUD messages)
  carJobHudLine = true,     -- the HUD's second line, while not wanted: "Taxi to garage: 420 m, ahead left"
  carJobLineRefresh = 0.5,  -- s between updates of that line
  carJobMapIcon = true,     -- the garage as a triangle on the HUD map (when the map is shown)
  carJobMapIconIndex = 3,   -- which of the map's icon colours (the hook's HudmapIconColors)
  carJobDirFromCar = true,  -- "ahead left" from the car's heading when you drive (false: from the camera, as on foot)
  carJobLineCycle = 4.0,    -- s; a getaway offer and the car order take turns on line 2 (only with carJobOfferLine false)
  -- (foot-polish) line 2 keeps the route of the job you're following (the
  -- car order): a getaway offer takes it for carJobOfferLine s when it's
  -- made, and again once you're within carJobOfferNear m of the contact;
  -- otherwise the offer is its map triangle. With no order the offer has
  -- the line. false: the old way, the two took turns every carJobLineCycle s
  carJobOfferLine = 6.0,
  carJobOfferNear = 40.0,
  -- (play-fixes-6, play-test 27) the offer also keeps the line while the
  -- contact is within carJobOfferKeep m and nearer than the order's garage
  -- (and you're not in the ordered car): parked 156 m from it you saw only
  -- "Compact: turn round - docks 720 m" for 34 s. Farther, or the garage
  -- nearer, the order has it as before. false: the 6 s / 40 m rule alone
  carJobOfferKeep = 200.0,
  -- (play-fixes-7, play-test 29) getting into a car with an order open,
  -- line 2 says for this many s whether it's the ordered model ("Not the
  -- Euro saloon they want" / "Right car: to the mall garage"). London: a
  -- sedan read "Saloon: turn round - mall 430 m" until "Wrong car" at the
  -- garage. false: no note
  carJobCarNote = 4.0,      -- s
  -- (play-fixes-8, play-test 30) after that note, in a car that isn't the
  -- ordered one, line 2 says what to find instead of the way to the garage
  -- ("Box truck: right in 60 m - mall 980 m" in the Mustang). %s: "a box
  -- truck". On foot too, unless you got out of the ordered car (play-test
  -- 31). false: the garage's way in any car (the old line)
  carJobWrongCarText = "Need: %s",
  -- while kept, the order still has the line carJobOfferKeepOrder s of every
  -- carJobOfferKeepCycle s (from the end of the first carJobOfferLine s)
  carJobOfferKeepCycle = 12.0,
  carJobOfferKeepOrder = 3.0,
  jobGarageClear = 30.0,    -- m; fares, cargo and getaway spots are kept this far from the garages
  jobDestSnapMax = 200.0,   -- m; a cargo / getaway drop-off is at most this far from the random point it was looked for at

  -- route guidance (route.lua, job-routes): HUD line 2 gives the next turn
  -- on the shortest legal way along the roads to every job destination,
  -- "Left in 80 m - drop-off 640 m"; false: the old "drop-off 640 m ahead
  -- right" (straight line)
  jobRoutes = true,
  roadOneWay = true,        -- one-way streets count, in routes and in the road distances jobs pay by (roads.lua)
  jobLineMax = 40,          -- characters line 2 holds before it wraps: longer texts drop their label
  jobRouteStraight = 30,    -- degrees: a smaller change of heading at a junction is straight on (not said)
  jobRouteSharp = 130,      -- degrees: a bigger one is "Sharp left / right"
  jobRouteNow = 25,         -- m: closer than this the turn is "Left now"
  jobRouteInJunction = 3,   -- m round a junction (past your road's end): the way on is said from the way you face (false: off)
  jobRouteBehind = 150,     -- degrees: in a junction, a way on turned more than this from your heading is "Turn round"
  jobRouteStopLine = true,  -- "in 80 m" to the junction's entry (where your road ends); false: to its centre
  jobRouteAcross = 45,      -- degrees off your road's way past which the line first says "Left/Right now" onto it (false: off)
  jobRouteHold = 2.0,       -- s a new instruction must last before it replaces the one shown (0: at once)
  jobRouteHoldMove = 8,     -- m: ...but at once once you've passed the junction it named and moved this far
  jobRouteHoldJump = 20,    -- m between two guides (0.25 s): a teleport / respawn, no hold
  jobLineKeepName = true,   -- (play-test 24) a route line too long drops the order's car, then the distance, before the
                            -- garage / drop-off name (false: "Turn round - 2040 m", neither car nor garage)
  jobLineKeepDist = true,   -- (chase-fixes, play-test 26) before that drops the distance, the turn word is cut ("Left -
                            -- drop-off 1640 m", "Right" for "Sharp right", "U-turn"); false: "Left 80 m - drop-off"
  jobLineKeepCargo = true,  -- (loose-ends) a cargo line too long keeps the condition as "75%: keep left 50 m - drop-off
                            -- 830 m" (false: "Fragile 75%: " dropped whole, "Keep left 50 m - drop-off 830 m")
  carJobWrongFit = true,    -- (play-test 24) "Wrong car: ..." shortened to fit line 1 (false: 44 characters wrapped)
  jobRouteHoldFlip = true,  -- (play-test 24) "Left/Right now" onto your road flipped to the other side: at once, no hold
                            -- (false: held 2 s, "Right now" while the way was 77 degrees to the left)
  jobRouteUturn = 60,       -- m added to a way that starts behind you (or the wrong way up a one-way street)
  jobRouteWrongWay = false, -- true: a way up a one-way street the wrong way competes with the legal one (0.3.1: "Turn round"
                            -- on a one-way street driven the legal way); false: only when there's no legal way (play-test 22)
  jobRouteLegalSnap = 8,    -- m: of the roads this much further than the nearest, one you may drive the way you face is
                            -- the one you're on (London's squares have each way's path up to ~13 m apart; on the
                            -- other one the guidance said "Turn round", job_route; 0: the nearest only)
  jobRoutePastCentre = 8,   -- m past a junction's centre (it's behind you): no longer "in" it (false: as before, play-test 22)
  jobRoutePassed = 12,      -- m behind you (over 110 degrees off your heading) a turn shown is passed: the line re-routes at
                            -- once instead of waiting jobRouteHold (false: off, the 0.3.1 "Right now" 40 m past the junction)
  jobRouteFootHeading = true, -- on foot "the way you face" is the ped's own heading (also the old "ahead left");
                            -- false: the camera's (it faces the same way within 0.02 s of stopping: foot-polish)
  jobRouteKeep = 4,         -- m: the road you're on is kept while it's within this of the nearest (no flicker at junctions)
  jobRouteOffRoad = 40,     -- m from the nearest road beyond which the old text is shown
  jobRouteRefresh = 0.25,   -- s a guide is reused for (the stars' line asks every frame)
  -- (pt27-fixes, play-test 27) the last stretch: within jobLineTrueNear m
  -- (straight) of the target, with no junction turn left, the line shows
  -- the straight distance, in 5 m steps under jobLineFineBelow m, and is
  -- redrawn every jobLineNearRefresh s. It showed the way along the road
  -- graph, which adds the car's and the kerb's offsets from the road's
  -- centre line (+10-25 m), rounded to 10 m and up to ~0.75 s old: a fare
  -- 35 m ahead read "50 m", 41 m driving in "70 m". false: the old way
  jobLineTrue = true,
  jobLineTrueNear = 60,     -- m
  jobLineFineBelow = 50,    -- m
  jobLineNearRefresh = 0.1, -- s
  -- (play-fixes-6, play-test 27) within jobLineNearBack m (straight) of the
  -- target with it in front of you (within jobLineNearBackAngle degrees of
  -- your heading), a "Turn round" / "U-turn" way isn't said: the line gives
  -- the straight distance and side ("Getaway job 25 m ahead left"). London
  -- (-53, 414): "Turn round - getaway job 280 m" with the contact 10-27 m
  -- ahead on your side (the road graph had the car on the other way's
  -- path). false: the way as planned
  jobLineNearBack = 40,     -- m
  jobLineNearBackAngle = 100, -- degrees
  -- (round 29) also any other turn whose way is more than this much longer
  -- than the straight distance (London: "Left now - getaway job 270 m" 35 m
  -- from the contact ahead). false: only turn-round ways
  jobLineNearDetour = 60,   -- m
  -- (play-fixes-7, play-test 29) within jobLineNearSide m (straight) the
  -- target's side doesn't matter: a taxi's drop-off 13-16 m beside / behind
  -- the car read "Turn round - drop-off 20 / 25 / 30 / 35 m" (sf); now
  -- "Drop-off 15 m left" / "behind left". false: only targets ahead
  jobLineNearSide = 40,     -- m
  -- (play-fixes-6) a line too long for the room after the wanted stars kept
  -- the turn and the distance and dropped the label: "WANTED **---  Keep
  -- right 260 m - 1570 m". Before the label goes, its short form (below,
  -- by the label in lower case) is tried: "Keep right - drop 1570 m".
  -- false: the old way
  jobLineShortLabel = true,
  jobLineShortLabels = { ["drop-off"] = "drop", ["getaway job"] = "contact", ["fare waiting"] = "fare",
                         ["cargo waiting"] = "cargo" },
  jobRouteCache = 6,        -- destinations whose ways are kept planned
  jobRouteLogEvery = 60,    -- s between cost lines in the log
  jobRouteMapIcon = true,   -- the next turn as a triangle on the HUD map, pointing the way to go
  jobRouteMapIconIndex = 9, -- its colour (pink: the player's own arrow is yellow; the hook's HudmapIconColors)

  -- hot orders (more-jobs): the cops are tipped off once you drive the
  -- ordered car; the garage takes it only after you've lost them
  carJobHot = true,
  carJobHotChance = 0.3,    -- share of orders that are hot
  carJobHotStars = { 1, 2 }, -- stars when you get in (random in this range)
  carJobHotBonus = 1.5,     -- pay x this
  carJobHotText = "Hot car! Lose the cops",

  -- taxi fares (taxi.lua, more-jobs; needs carJobs): driving a taxi, a
  -- pedestrian waits at a kerb ahead; stop beside them, drive them to the
  -- drop-off and stop there. Leaving the taxi or getting wanted cancels it.
  taxiFares = true,
  -- (London's traffic has no black cabs, va_cab_l: there, pick the London Cab, vpcab, in the car menu,
  -- or jack one: with the installer's player cars in traffic, vpcab drives in London's traffic.
  -- That feature is set at install time, not here: install.ps1 -NoPlayerTraffic / -PlayerTrafficShare,
  -- or tools\make-player-traffic.ps1 -Share / -Remove; the game reads its traffic list before Lua runs)
  taxiModels = { va_taxi_f = true, va_cab_l = true, vpcab = true },
  taxiFirstDelay = 3.0,     -- s in a taxi before the first offer
  taxiNextDelay = 5.0,      -- s after a fare ends before the next offer
  taxiOfferAhead = 120.0,   -- m ahead of the taxi the waiting spot is looked for
  taxiOfferMin = 40.0,      -- m from the taxi at least...
  taxiOfferMax = 250.0,     -- ...and at most
  taxiOfferTime = 120.0,    -- s they wait before giving up
  taxiOfferDrop = 400.0,    -- m; they give up once the taxi is this far off
  taxiPickupRadius = 10.0,  -- m from them the taxi must stop
  taxiDropRadius = 12.0,    -- m from the drop-off kerb
  taxiStopSpeed = 0.8,      -- m/s; slower than this counts as stopped...
  taxiStopTime = 0.6,       -- s ...for this long
  taxiBoardTime = 8.0,      -- s they take at most to walk to the car (then they're in)
  taxiDoorGap = 1.4,        -- m from the car's centre line to where they get in / out
  taxiOutSpeed = 3.0,       -- m/s; a cancelled passenger only gets out below this (else gone)
  taxiFareRoad = true,      -- pay by the distance along the roads (roads.lua; false: the straight line)
  taxiFareMin = 300.0,      -- m pick-up to drop-off (straight line)...
  taxiFareMax = 1200.0,     -- ...at most
  taxiDestTries = 8,
  taxiFareBase = 100,       -- $ per fare...
  taxiFarePerKm = 600,      -- ...plus this per km (along the roads, or the straight line: taxiFareRoad)
  taxiFareDamageCut = 2.0,  -- share of the fare lost per unit of damage done since the pick-up
  taxiRouteFactor = 1.5,    -- expected time: road distance / taxiFareSpeed + taxiFareGrace (straight line: x this)
  taxiFareSpeed = 10.0,     -- m/s
  taxiFareGrace = 20.0,     -- s
  taxiFareLatePerSec = 4,   -- $ lost per second over the expected time
  taxiFareMaxCut = 0.8,     -- the cuts take at most this share of the fare
  taxiWalkOffTime = 12.0,   -- s a dropped-off passenger walks before being put away...
  taxiWalkOffFar = 60.0,    -- ...or once this far from you
  taxiPedPool = 4,          -- scripted peds for fares per level
  taxiMapIconIndex = 2,     -- map icon colour for the fare / drop-off
  taxiOfferText = "Fare waiting: pick them up",

  -- fragile deliveries (delivery.lua, job-types; needs carJobs): in a
  -- delivery-type vehicle, cargo waits at a kerb ahead; stop there to load
  -- it, drive it to the drop-off and stop. The cargo's condition falls with
  -- the damage taken after loading (0 % at deliveryDamageLimit: smashed,
  -- failed); the pay falls with it. Leaving the vehicle loses it.
  deliveries = true,
  deliveryModels = { va_wedelivertruck_f = true, va_eurovan_f = true, va_diesels_s = true, va_eurocargo_l = true },
  deliveryFirstDelay = 3.0, -- s in such a vehicle before the first offer
  deliveryNextDelay = 5.0,  -- s after a job ends before the next offer
  deliveryOfferAhead = 120.0, -- m ahead the pick-up kerb is looked for...
  deliveryOfferMin = 40.0,  -- ...at least this far...
  deliveryOfferMax = 250.0, -- ...and at most this far
  deliveryOfferTime = 120.0, -- s the cargo waits
  deliveryOfferDrop = 400.0, -- m; withdrawn once you're this far off
  deliveryPickupRadius = 10.0, -- m from the pick-up kerb
  deliveryDropRadius = 12.0, -- m from the drop-off kerb
  deliveryStopSpeed = 0.8,  -- m/s; slower than this counts as stopped...
  deliveryStopTime = 0.6,   -- s ...for this long
  deliveryLoadTime = 2.5,   -- s stopped at the pick-up to load
  deliveryMin = 400.0,      -- m pick-up to drop-off (straight line)...
  deliveryMax = 1400.0,     -- ...at most
  deliveryDestTries = 8,
  deliveryRoad = true,      -- pay by the distance along the roads (false: the straight line)
  deliveryBase = 200,       -- $ per job...
  deliveryPerKm = 800,      -- ...plus this per km
  deliveryDamageLimit = 0.2, -- damage share (DamageAmount / MaxDamage) after loading that smashes the cargo; pay x (1 - damage / this)
  deliveryWarnStep = 0.1,   -- "Careful! Cargo 80%" each time the condition drops this much
  deliveryMapIconIndex = 6, -- map icon colour (orange)
  deliveryOfferText = "Fragile cargo to deliver: pick it up",
  deliveryLostText = "Delivery lost: you left the vehicle",
  deliverySmashedText = "Cargo smashed! Delivery failed",
  deliveryLoadingText = "Loading cargo...",

  -- getaway jobs (getaway.lua, job-types; needs carJobs): in any car, not
  -- wanted, on no other job, a contact waits at a kerb ahead; stop there:
  -- you get getawayStars at once and a drop-off. Paid only if you stop at
  -- the drop-off with no stars (lose them first; it refuses while you're
  -- wanted). Busted, wasted or over getawayTime: failed.
  getaways = true,
  getawayFirstDelay = 20.0, -- s in a car (not wanted, no other job) before the first offer
  getawayNextDelay = 45.0,  -- s after one ends before the next offer
  getawayOfferAhead = 150.0, -- m ahead the contact's kerb is looked for...
  getawayOfferMin = 60.0,   -- ...at least this far...
  getawayOfferMax = 250.0,  -- ...and at most this far
  getawayOfferTime = 90.0,  -- s the contact waits
  getawayOfferDrop = 400.0, -- m; withdrawn once you're this far off
  getawayPickupRadius = 10.0, -- m from the contact's kerb
  -- (play-fixes-6, play-test 27) stopped this close to the contact's kerb
  -- (and "Getaway job: stop here" from here): London, stopped in the lane
  -- 10-12 m from it, beside you, nothing happened. false: getawayPickupRadius
  getawayPickupReach = 13.0, -- m
  getawayDropRadius = 12.0, -- m from the drop-off kerb
  getawayStopSpeed = 0.8,   -- m/s; slower than this counts as stopped...
  getawayStopTime = 0.6,    -- s ...for this long
  getawayStars = { 2, 3 },  -- stars when it starts (random in this range)
  getawayMin = 600.0,       -- m start to drop-off (straight line)...
  getawayMax = 1500.0,      -- ...at most
  getawayDestTries = 8,
  getawayTime = 300.0,      -- s to get there clean
  getawayRoad = true,       -- pay by the distance along the roads (false: the straight line)
  getawayBase = 300,        -- $ per job...
  getawayPerKm = 500,       -- ...plus this per km...
  getawayPerStar = 250,     -- ...plus this per star it started with
  getawayMapIconIndex = 8,  -- map icon colour (cyan)
  getawayOfferText = "Getaway job: meet the contact",
  getawayStartText = "Getaway! Lose the cops, then the drop-off",
  getawayBustedText = "Getaway failed: busted",
  getawayWastedText = "Getaway failed: wasted",
  getawaySlowText = "Getaway failed: too slow",

  -- progress kept between game sessions (persist.lua; PLAN.md "Saved
  -- progress"): cash and career stats in a plain key=value file in the
  -- game folder, written at payouts, spends, busts / escapes and the
  -- level's end. false: nothing is read or written (the cash still lasts
  -- the game session). Test runs use memory only unless the scenario asks
  -- for saveFileTest.
  saveProgress = true,
  saveFile = "modtown_save.txt",       -- relative to the game folder (its working folder)
  saveFileTest = "modtown_save_test.txt",
  statsKey = DIK_P,           -- career stats ("progress"), five HUD pages (nil: no key; K and J are the hook's siren keys)
  statsHint = " (P: stats)",  -- after the start line
  statsPageTime = 2.5,        -- s per page
  statsPageWait = 8,          -- s the pages wait for other messages, then they're dropped
  careerStartLine = true,     -- "Cash $X, N jobs" on the first line at the level start (when there's anything saved)
  careerStartDelay = 0.5,     -- s after the start (the first car order comes at carJobFirstDelay)
  careerStartTime = 2.0,      -- s on screen
  careerLineNoRepeat = true,  -- line 2's "Cash $X (N jobs)" stays blank while line 1 says the cash (false: both, play-test 22)
  footStepMax = 3.0,          -- m; a bigger jump in one frame (teleport) isn't counted as walked

  -- spending it: pay the cops off at a car-order garage (payoff.lua)
  payoff = true,
  payoffKey = DIK_B,
  payoffHintText = "B: pay off the cops (%s)",
  payoffPerStar = 500,        -- $ per star you have
  payoffRadius = 15.0,        -- m from a garage's kerb spot
  payoffMaxSpeed = 2.0,       -- m/s; in a car, slower than this
  payoffCopRange = 40.0,      -- m; refused with a chasing cop this close
  payoffHintEvery = 8.0,      -- s; the price again while you wait there
  payoffHintFresh = true,     -- and at once when the stars change (false: a waiting hint kept its old price, play-test 22)
  payoffHintCheck = true,     -- (play-fixes-8, play-test 30) no "B: pay off" hint (nor the garage's combined "Lose the
                              -- cops or B: pay off") without the cash, as the respray hint (false: always, "$1000" with $0)
  payoffPoorEvery = 0.5,      -- s; without the cash, looked at again this often (the hint once you have it)
  -- at a garage that won't take your car order while you're wanted: one
  -- message with the offer (false: "Lose the cops first" and the hint above
  -- take turns, the old way)
  payoffRefuseText = "Lose the cops or B: pay off %s",

  -- more to spend it on at the same garages (shop.lua, garage-shop):
  -- U (shopKey) pays: in a damaged car a full repair, on foot the car on
  -- offer; N (shopNextKey) on foot shows the next car for sale, in a car
  -- while wanted a respray (-1 star, only once the cops haven't seen you
  -- for shopResprayUnseen s). Neither key is used by the game (T R A Z TAB
  -- F Q E C W H I D, arrows, space) or NuHook (K J L , . / ` F10).
  shop = true,                -- false: none of it (switch per part below)
  shopKey = DIK_U,
  shopNextKey = DIK_N,
  shopRadius = 15.0,          -- m from a garage's kerb spot (as payoffRadius)
  shopMaxSpeed = 2.0,         -- m/s; in a car, slower than this
  shopCopRange = 40.0,        -- m; repairs and resprays refused with a chasing cop this close
  shopHintDelay = 1.0,        -- s at the garage before the hint (the jobs' and pay-off's messages come first)
  shopReadTime = 0.3,        -- s an offer has to have been on the line before U buys it (before that U shows it)
  shopHintEvery = 8.0,        -- s; the hint again while you stay
  shopHintFresh = true,       -- a queued shop hint is dropped once it no longer holds: the stars gone (respray),
                              -- out / in, left the garage, busted (false: it showed late, play-test 23)
  shopRepair = true,
  -- a damage point is 1 % of the car's CarDamage.MaxDamage (the game's own
  -- units are huge: vpbullet's MaxDamage is 343750), so a wreck costs 100 x
  shopRepairPerPoint = 25,    -- $ per damage point, whole points rounded up: 90 % damaged $2250, 98.9 % $2475
  shopRepairWholePoints = true, -- false: the dollars rounded instead (0.3.1: 98.9 % $2472)
  shopRepairMin = 50,         -- $; the least a repair costs
  shopRepairFrom = 0.5,       -- damage points; less than this is "nothing to repair"
  shopBuy = true,
  shopKeepBought = true,      -- a bought car is your car from then on (this level): busted or
                              -- wasted, you get it back at the kerb (false: the car you started with)
  shopKeepPaint = true,       -- a respray of your own car lasts through respawns (false: back in the old paint, play-test 22)
  shopSkipOwned = true,       -- the car you drive and your own car aren't offered (false: they were, play-test 22)
  -- the cars for sale: stock player cars (their tuning, audio and paints are
  -- the game's own); price by class. label: what the HUD calls it.
  shopCars = {
    { "vpbug", "New Beetle", "compact" },
    { "vpcoop", "Mini Cooper", "compact" },
    { "vpcab", "London Cab", "cab" },
    { "vpmustang99", "Mustang GT", "sports" },
    { "vpauditt", "Audi TT", "sports" },
    { "vpdb7", "Aston DB7", "exotic" },
  },
  shopClassPrice = { compact = 2000, cab = 2500, sports = 4500, exotic = 8000, default = 3000 },
  shopKerbAhead = { 10, -10, 17, -17, 24 }, -- m along the kerb from the garage spot, tried in turn for a clear one
  shopKerbClear = 6.5,        -- m; no car (yours, a parked one, traffic, a cop) closer than this to the spot
  shopRespray = true,
  shopResprayPrice = 750,
  shopResprayHintCheck = true, -- (play-fixes-7, play-test 29) no "N: respray" hint without the cash, nor (yet) with a
                               -- chasing cop within shopCopRange: N would be refused ($0, a cop 8-10 m off; false: always)
  shopResprayUnseen = 6.0,    -- s since a cop last saw you (no chasing cop near, without the cop-sight hook)

  -- ==== pickups (pickups.lua): hidden packages and first-aid kits ====
  pickups = true,             -- false: none of it
  packagePay = 200,           -- $ for each hidden package (20 a city; pickupspots.lua)
  packageAllPay = 10000,      -- $ more for the last one of a city
  packageHints = 3,           -- how many times ever "A package is hidden near here" shows (0: never)
  packageHintDist = 60,       -- m from one for that
  packageHintEvery = 60,      -- s at least between two hints
  firstAidHeal = 50,          -- health a kit gives (of maxHealth)
  firstAidBack = 180,         -- s until a used kit is back
  pickupReach = 1.3,          -- m from you (flat), on foot
  pickupCarReach = 0.6,       -- m round your car's body
  pickupRange = 80,           -- m they're drawn within
  pickupHeight = 0.8,         -- m over the ground...
  pickupBob = 0.12,           -- ...and this much up and down
  pickupSpin = 1.8,           -- rad/s
  packageSound = "waypoint",  -- the game's own sounds (false: silent)
  packageAllSound = "lastwaypoint",
  firstAidSound = "messagenote",
  pickupVolume = 0.6,
  -- ==== end of pickups ====

  -- third-person camera
  camDistance = 4.5,      -- m behind the pedestrian
  camHeight = 2.0,        -- m above the feet
  camLookHeight = 1.2,    -- m above the feet the camera aims at
  -- (play-fixes-5, play-test 25) the camera behind a ped running along a
  -- wall sat 0.26 m from it and showed the city from inside the walls: its
  -- one pull-in ray ran along the face. Now three pull-in rays (to the
  -- camera and camSideProbe to either side of it), the camera camWallGap
  -- short of what they hit and pushed off walls nearer than that round it
  -- (footwall.lua)
  camWall = true,         -- false: the old single pull-in ray
  camWallGap = 0.4,       -- m the camera keeps from walls
  -- (play-fixes-8, play-test 30) BUSTED / WASTED on foot: during the beat
  -- before the respawn the camera's pull-in also stops at the cars round
  -- you (boxes: the cop car that busted you sat over the camera, which was
  -- inside its bodywork). false: walls and props only (the old camera)
  camCarBodies = true,
  camCarHeight = 1.7,     -- m; a car's box over the ground when its own height isn't known (traffic)
  camCarTopExtra = 0.3,   -- m over a car's own height (a cop's light bar)
  camSideProbe = 0.4,     -- m either side of the camera the extra pull-in rays aim
  camMinDistance = 0.6,   -- m; pulled in nearer the ped than this (its back to a wall)...
  camNearLift = 1.5,      -- ...the camera rises this much per m missing, looking down on it (camSwing false only)
  camGrowRate = 4.0,      -- m/s the camera eases back out after a pull-in (in: at once)
  camProps = true,        -- the pull-in rays also see props (lamp posts, signs: PHYS:CollideMask bangers)
  -- (cam-polish) with the ped's back to a wall the camera above had no
  -- room: it rose, looked ahead and the ped left the frame (a short
  -- first-person view). Now, with less than camSwingRoom behind, it swings
  -- round the ped to the nearest way with that much room (along the wall:
  -- over the shoulder), coming in, rising and looking ahead as it swings;
  -- with no such way (an alcove, a doorway) and nearer than camMinDistance
  -- it goes high and looks down at the ped. Both ease back walking off.
  camSwing = true,        -- false: play-fixes-5's camera (up and ahead, camNearLift)
  camSwingRoom = 1.5,     -- m of room behind (camera to ped) under which it swings
  camSwingBackRoom = 0.5, -- m more room wanted before a swung camera comes back behind
  camSwingStep = 15,      -- degrees between the ways tried...
  camSwingMax = 105,      -- ...up to this far round either way
  camSwingRate = 3.0,     -- rad/s the swing eases (90 degrees in ~0.5 s)...
  camSwingFast = 3.0,     -- ...this many times faster while the camera has no room where it is
  camSwingDist = 2.2,     -- m from the ped when swung 90 degrees (nearer: over the shoulder)
  camSwingLift = 0.3,     -- m higher when swung 90 degrees
  camSwingLook = 0.5,     -- m ahead of the ped it looks when swung 90 degrees
  camSwingTilt = 0.6,     -- share of the way down to its look point it pitches when swung 90 degrees (0: level)
  camKeepInFrame = 0.5,   -- the camera pitches down at least so the ped's chest is no lower in the picture than this share of its half height
  camHighFrom = 1.2,      -- m; nearer the ped than this (no way with room: an alcove) the camera starts going high...
  camHighLift = 1.5,      -- ...rising up to this much (at 0.2 m), pitched down at the ped
  camHighDrop = 0.8,      -- m the look point drops then (towards the ped's waist)

  -- first-person camera
  eyeHeight = 1.65,       -- m above the feet
  eyeForward = 0.25,      -- m in front of the body centre

  -- ==== gta-city: the city follows you on foot (citylife.lua) ====
  footCity = true,        -- traffic and pedestrians are kept up round you on foot; false: round the parked car
  footCityEvery = 0.25,   -- s between looks at which room you're in
  footCityRelease = true, -- the parked car's surroundings give theirs up meanwhile (one pool for both);
                          -- false: both kept (few people round you)
  footCityAhead = 110,    -- m; people are put on the roads you walk towards from this far off (false: the game's way, about 50)
  footCityBackFrames = 5, -- frames after getting in before the car takes over again
  footLostBack = true,    -- on foot and your position isn't a number any more: back where you were (false: a blank screen)
  -- ==== end of gta-city ====

  ---------------------------------------------------------------------------
  -- gta-hud: the standing HUD, BUSTED / WASTED, a fairer arrest on foot
  ---------------------------------------------------------------------------
  hudBar = true,          -- cash, stars, health and cop marks drawn (hudbar.lua); false: the stars on line 2, as before
  hudBarEvery = 0.2,      -- s between looks at the stars and the cops
  hudCashTime = 0.6,      -- s the cash takes to count to its new value...
  hudCashFlash = 2.5,     -- ...and what came or went stays beside it
  hudDashTop = 0.11,      -- the bar this much lower (of the window) in the dashboard view
  hudCopTicks = 4,        -- marks at the picture's edge for the nearest chasing cops, at most (0: none)...
  hudCopRange = 150,      -- m ...this near
  hudLostAfter = 3,       -- s unseen before the stars flash (without heat.lua)
  bustScene = true,       -- BUSTED / WASTED: the big word, dark, a black cut, fade in; false: the text line and a hard cut
  bustDark = 0.6,         -- how dark the picture goes behind the word (0..1)
  bustFadeIn = 0.8,       -- s
  bustFee = true,         -- bail: bustFeeStar a star + bustFeeShare of your cash (at most bustFeeShareMax); false: free
  bustFeeStar = 100, bustFeeShare = 0.10, bustFeeShareMax = 1000,
  wastedFee = true,       -- hospital: flat + a share, as above; drowning is free; false: free
  wastedFeeFlat = 100, wastedFeeShare = 0.05, wastedFeeShareMax = 500,
  billMission = 0.5,      -- times either bill when it ends a mission
  bustFair = true,        -- on foot with the gun out at bustFairStars+: only an officer or a car that reached you arrests you
  bustFairStars = 3,
  bustFairCar = 2.2,      -- m from you to a police car's body: right beside you
  bustFairGrace = 4.0,    -- s they are with you before the bust timer starts...
  bustFairForget = 2.0,   -- ...starting over once nobody has been for this long

  ---------------------------------------------------------------------------
  -- gta-heat: how the escape goes, changing cars, star tiers, roadblocks (heat.lua)
  ---------------------------------------------------------------------------
  heatLostAfter = 1.5,    -- s unseen before heat.lost() answers (the HUD's flashing stars)
  heatLostText = true,    -- "They lost you" once a search...
  heatLostSay = 3.0,      -- ...after this many s unseen
  heatSwap = true,        -- into another car unseen: less time left till they give up (easier); false: no
  heatSwapUnseen = 3.0,   -- s unseen before you get in
  heatSwapLeft = 0.5,     -- times the time left, once a chase, until a cop sees you again
  heatTiers = true,       -- each new star tier said once a chase
  heatTierText = { nil, "They mean it now", "Expect roadblocks", "Now they're shooting", "All of them. All at once." },
  heatTierNoBlocks = "They really mean it now",  -- 3 stars where there are no roadblocks
  roadBlocks = true,      -- two police cars across the road ahead (harder); false: none
  roadBlockCities = { sf = true },  -- the cities that have them (nil: all)
  roadBlockFrom = 3,      -- stars
  roadBlockFirst = 12,    -- s at those stars before the first
  roadBlockEvery = 60,    -- s between them, at least
  roadBlockMission = 20,  -- none this many s into a mission...
  roadBlockGoal = 150,    -- ...nor this near (m) a mission's or getaway's goal
  roadBlockNear = 250, roadBlockFar = 500,  -- m ahead along the road, out of your sight
  roadBlockWarn = 150,    -- m; "Roadblock! Gap on the right"
  roadBlockGap = 4.5,     -- m of road left free at one edge, at least
  roadBlockView = 90,     -- m of plain view of it on the way there
  roadBlockRun = 35,      -- m of road before it from the last junction, at least
  roadBlockSpeed = 10,    -- m/s; none put out while you're slower
  roadBlockSlope = 0.08,  -- the steepest road for one
  roadBlockAngle = 62,    -- degrees the cars stand across the road
  roadBlockCopFar = 120,  -- m; with every cop the city has after you, the farthest two this far off go home for it
  roadBlockLife = 60,     -- s; then it goes as soon as you don't see it

  -- ==== gta-money (upgrades.lua, perks.lua, shop.lua): begin ====
  -- Prices: a first time through the missions pays $69,500. All of this
  -- once is $25,400 and the six cars $23,500, so nearly a third of it is
  -- left for repairs, vests, pay-offs (and a home).
  shopShowCash = true,        -- the garage's offers show the price against your cash, or what you're short of
                              -- (false: "Mustang GT $4500: U buy, N next", whatever you have)
  upgrades = true,            -- false: none of the three below (bought ones do nothing, and stay in the save)
  upgradeOrder = { "nitro", "body", "vest" }, -- among the garage's offers, before the cars
  upgradeNitro = true,
  nitroKey = DIK_LSHIFT,      -- hold it, in a car (on foot it's the jump)
  nitroPrice = 10000,
  nitroLabel = "Nitro",
  nitroBoughtText = "Nitro fitted: hold Left Shift",
  nitroReadyText = "Nitro's full again",
  nitroTime = 3.0,            -- s of it in a full bottle...
  nitroFill = 30.0,           -- ...and s until an empty one is full
  nitroLeast = 0.5,           -- s left at least to light it
  nitroPush = 9.0,            -- m/s2, on top of the engine
  nitroTop = 60.0,            -- m/s; no push past this
  nitroCopLeast = 10.0,       -- m/s; as you light it the police take you for as fast as you are, at least this...
  nitroCopGain = 2.5,         -- ...and m/s more each second, until that's your speed again (their cap goes by it: copChaseOver)
  nitroCopLag = 5.0,          -- s after the last of it that this goes on at least, however slow you get
  nitroSound = "freightairblow", -- one of the game's own (false: silent)
  nitroVolume = 0.8,
  nitroGauge = { 0.42, 0.93, 0.16, 0.012 }, -- x, y, w, h (0..1 of the window), only with hudBar false (else it's under your health, top right)
  upgradeBody = true,
  bodyPrice = { 5000, 10000 },
  bodyLabel = { "Tough body", "Tank body" },
  bodyScale = { 0.6, 0.35 },  -- of what a crash or a cop's bullet does to the car (cargo and the missions' cars: all of it)
  upgradeVest = true,
  vestPrice = 400,
  vestLabel = "Vest",
  vestPoints = 50,            -- health it takes for you, then it's gone
  vestBoughtText = "Vest on. It hides the gravy",
  vestGoneText = "The vest has had it",
  perks = true,               -- false: none of them
  perkNeed = {                -- jobs until each (nil: no such perk)
    hop = 5,                  -- fares
    repair = 5,               -- car orders
    payoff = 5,               -- getaways
    vest = 5,                 -- suspects stopped
    copcar = 10,              -- suspects stopped
  },
  perkScale = { repair = 0, payoff = 0.7, copcar = 0.25 }, -- x the price, the price, the crime's heat (40: 2 stars, 10: 1)
  perkText = {                -- under the title, or the line after it
    hop = "Press X in a taxi. Boing!",
    repair = "Repairs are on the house",
    payoff = "Pay-offs cost 30% less",
    vest = "A vest each time you're back",
    copcar = "Police cars: 1 star, not 2",
  },
  perkVestText = "Free vest, from your fans",
  perkSayFor = 15.0,          -- s a "Next: ..." waits for a free line 1
  perkPages = 2,              -- "Next: ..." pages at P, the nearest ones
  perkSound = "lastwaypoint",
  perkVolume = 0.6,
  perkPackageEvery = 5,       -- hidden packages of a city (nil: no presents)...
  perkPackagePay = 500,       -- ...$ each time, and a vest
  hopKey = DIK_X,
  hopSpeed = 8.5,             -- m/s up (about 1.9 m)
  hopEvery = 4.0,             -- s
  -- ==== gta-money: end ====

  -- ===== branch gta-boom: burning cars, shot panic, jumping out (boom.lua) =====
  boom = true,                -- false: nothing of it
  boomPanic = true,           -- people run, dive or throw their arms up at a shot of yours; false: only at a hit
  boomPanicRadius = 30,       -- m
  boomPanicEvery = 1.5,       -- s at least between two
  boomPanicMax = 10,          -- people at a time
  boomPanicHorn = 25,         -- m; one car this near honks
  boomTraffic = true,         -- traffic and police cars you go on shooting burn; false: stopped is stopped
  boomHitsTraffic = 4,        -- hits on a traffic car already stopped...
  boomHitsCop = 4,            -- ...or a police car already wrecked, until it burns
  boomAimLast = 1.5,          -- how much such a car comes after the rest for the crosshair
  boomFuse = 4,               -- s from the fire to the bang
  boomOwn = true,             -- your own car burns at full damage; false: the game stops it and mends it in 3.5 s
  boomOwnFuse = 6,            -- s
  boomOwnCalm = 5,            -- s after a change of car or a reset with no fire
  boomRadius = 10,            -- m of a blast; people run from 2.5 times that
  boomHurt = 45,              -- health it costs on foot 2 m off, less further off; never the last 5...
  boomHurtClose = 70,         -- ...but this, and maybe the last, nearer than 2 m
  boomCarHurt = 0.25,         -- of your car's damage right beside it, less further off...
  boomCarMax = 0.9,           -- ...and never past this (no chains)
  boomPush = 6,               -- m/s the cars left behind and the police are thrown at
  boomThrow = 7,              -- m/s the car itself goes up at...
  boomSpin = 3.6,             -- ...rad/s it turns over at
  boomSmoke = 20,             -- s the wreck smokes
  boomShells = 2,             -- wrecks of traffic cars at a time
  boomFlameClear = 3,         -- m; no flames nearer the camera than this (smoke: gunSmokeClear)
  boomSound = "Sirens\\explosion", -- the game's own; false: silent
  boomVolume = 1.0,
  boomCrime = { heat = 20, witness = "cop", label = "Explosion!" },
  boomBail = true,            -- E in a car faster than maxExitSpeed: jump out; false: refused
  bailMax = 45,               -- m/s; faster than this: "Slow down first"
  bailHurtFrom = 5,           -- m/s from which it hurts...
  bailHurtPer = 1.5,          -- ...health per m/s over that...
  bailHurtMax = 50,           -- ...at most (never the last 5)
  bailSlide = 0.5,            -- m you slide per m/s (at least diveDistance)...
  bailSlideMax = 14,          -- ...at most
  bailAside = 2.5,            -- m of it to the side
  bailRoom = 2.5,             -- m there must be, else the other side, else no
  bailSafe = true,            -- false: walls, edges, water and cars aren't looked at (tests)
  bailDrag = 4,               -- m/s2 the car slows down at as it rolls on
  -- (bail-fly) you fly out of the door: the dive starts in mid-air
  bailFly = true,             -- false: as before, it starts with a crouch on the road
  bailFlyFrame = 14,          -- frame of the dive's 24 (30 a second) it starts at
  bailFlyUp = 0.7,            -- m above the road you come out at
  bailFlyOut = 0.6,           -- m from the car's side you come out at
  -- ===== end of gta-boom =====

  -- ==== gta-home (places.lua, home.lua): markers, home, your car, who you are ====
  -- (who you are on foot: newPedEachExit, near the top)
  places = true,            -- false: no floating markers, no triangles for them on the map
  placesMap = true,         -- the garages and home as triangles on the HUD map
  placesRange = 120,        -- m a marker is drawn within...
  placesRingRange = 70,     -- ...and its ring on the ground
  placesHeight = 3.4,       -- m from the ground to its middle
  placesGrow = 60,          -- m further off that make it once more its own size bigger
  placesSpin = 1.0,         -- rad/s
  placesRing = 3.0,         -- m: the ring's radius...
  placesRingWidth = 0.35,
  placesRingLift = 0.07,    -- ...and how far over the ground
  placesMissionClear = 40,  -- m; a garage's marker is hidden while a mission's stop is this near
  garageColour = "yellow",
  garageMapIconIndex = 0,   -- the map's black (yellow, 5, is your own car's arrow); the current order's garage stays green
  home = true,              -- false: no home (no healing, no kept car outside it, no new clothes)
  homeSpots = {             -- the kerb nearest to { x, y, z }: over 60 m from the garages
    sf = { -339.4, 68.9, -400.8, "the arched door below the tower" },
    london = { -25.9, 0, 516.6, "the brick terrace with the porches" },
  },
  homeColour = "purple",
  homeMapIconIndex = 7,     -- purple
  homeRadius = 12,          -- m from the pavement spot
  homeStopSpeed = 1.0,      -- m/s: slower than this in a car
  homeHintDelay = 25,       -- s into a level: "Home: purple arrow on the map" (once ever)
  homeKeepCar = true,       -- a car you buy, or keep with homeKey, is saved and stands outside (false: forgotten at the level's end)
  homeCarAhead = { -9, 9, -15, 15 }, -- m along the kerb from home, tried in turn for a clear place
  homeKey = DIK_U,          -- in a car: keep it; on foot: be someone else
  homeLookKey = DIK_N,      -- on foot: other clothes

  -----------------------------------------------------------------------------
  -- a store to walk into: store.lua
  -----------------------------------------------------------------------------
  -- One a city. E at its door, on foot and without stars; the counter is at
  -- the back. false: no store
  store = true,
  storeSpots = {            -- a point on the pavement before the shop's door
    sf = { -924.9, 39.9, -292.8, "the shop with the striped awning" },
    london = { -306.0, 0, 293.6, "the boutique with the open doors" },
  },
  storeColour = "blue",
  storeMapIconIndex = 1,
  storeRadius = 2.0,        -- m from the door E takes you in
  storeStep = 1.0,          -- m from the wall you stand when you come out
  storeDepth = 30,          -- m under the street the room is
  storeKey = DIK_U,         -- buy
  storeNextKey = DIK_N,     -- the next thing
  storeReach = 1.9,         -- m from the counter you can buy
  storeFadeOut = 0.35,      -- s to black
  storeFadeIn = 0.5,        -- s back
  storeSky = { { 0.80, 0.74, 0.66 }, { 0.62, 0.78, 0.86 }, { 0.80, 0.50, 0.34 }, { 0.07, 0.09, 0.17 } }, -- what the windows show: morning, noon, evening, night
  storeClerk = 3,           -- the clerk's clothes
  -- kind "heal": health back; "vest": the garages' vest at their price; "card": storeCard
  storeGoods = {
    { kind = "heal", label = "Snack", price = 25, heal = 25, said = "Tasty" },
    { kind = "heal", label = "First-aid box", price = 100, heal = 1000, said = "Good as new" },
    { kind = "vest", label = "Vest" },
    { kind = "card", label = "Scratch card", price = 20 },
  },
  -- robbing it: F, and the gun held on the clerk. false: the gun stays away in there
  storeRob = true,
  storeRobAim = 1.0,        -- s the gun is on the clerk until it's a robbery (a shot: at once)
  storeRobCone = 12,        -- degrees off the clerk that still count
  storeRobCash = { 500, 900 }, -- $ in the till
  storeRobFill = 10,        -- s until all of it is in the bag...
  storeRobHurry = 2,        -- ...so much faster...
  storeRobHurryFor = 2.5,   -- ...for so many s after a shot
  storeRobGrace = 0.8,      -- s the gun may be off them before they stop
  storeRobAlarm = 20,       -- s from the start: leave later and it's 3 stars, not 2
  storeRobShot = 3,         -- s a shot takes off that
  storeRobWalk = 1.5,       -- m/s the clerk goes to the till
  storeRobHeadStart = 3,    -- s from the door nobody busts you
  storeRobClosed = 300,     -- s the shop is shut to you afterwards
  storeCard = { { 0.01, 500 }, { 0.06, 60 }, { 0.25, 20 } }, -- how likely, $ won (on average $13.6 of the $20)

  -----------------------------------------------------------------------------
  -- gta-street: streetlife.lua and chatter.lua
  -----------------------------------------------------------------------------
  -- things that happen without you, one at a time, never with stars, on a
  -- mission or on duty. false: none
  streetLife = true,
  streetFirst = 90,          -- s into the level (quiet time only) to the first...
  streetGap = { 180, 360 },  -- ...and from the end of one to the next, at random
  streetNear = 40,           -- m; nothing on the HUD about it with you further off than this
  -- the kinds, and how often each comes up against the others (0: never)
  streetKinds = { snatch = 3, hotcar = 2, chase = 3 },
  -- a purse snatcher: run into them, dive into them, or shoot; pick the bag up on foot
  snatchFrom = { 30, 75 },   -- m from you it happens
  snatchTime = 45,           -- s before they've got away
  snatchSpeed = 0.9,         -- of the stock run (yours: 6.5 to 7 m/s)...
  snatchTired = 0.65,        -- ...and after snatchFresh s
  snatchFresh = 14,          -- s
  snatchReach = 1.1,         -- m; you this near and moving: caught
  snatchBag = { 60, 120 },   -- $ in the bag, yours if you don't bring it back within snatchReturn s
  snatchReward = { 150, 300 }, -- $ for bringing it back
  snatchReturn = 60,         -- s
  snatchChoice = 3,          -- s with the bag before its owner takes it back: time to walk off with it
  -- an exotic with its alarm going, at a kerb; to any garage within hotCarTime s
  hotCars = { "vppanozgt", "vpdb7", "vpauditt", "vppanoz", "vpbullet" },
  hotCarFrom = 70,           -- m off, at least
  hotCarWait = 150,          -- s it's there
  hotCarTime = 300,          -- s once you have it
  hotCarLeave = 10,          -- s in another car, or on foot hotCarAway m from it: the deal is off
  hotCarAway = 150,          -- m
  hotCarStars = 1,           -- when you take it
  hotCarPay = 1.0,           -- times carJobPay, less the damage
  hotCarSound = "horns\\carhornamb1",  -- the alarm (nil: none)
  hotCarVolume = 0.8,
  -- a runaway car with a police car after it, coming past you
  chaseFrom = { 170, 260 },  -- m of road away it starts
  chaseGap = 26,             -- m the police car is behind
  chaseTime = 75,            -- s before it's over without you
  chaseSpeed = 20,           -- m/s they start at
  chasePay = 400,            -- $ if you stop it
  chaseCars = { "vpmustang99", "vpbullet", "vpcaddie", "vpford" },
  chaseSiren = { sf = "Sirens\\police1fastsirenloop", london = "Sirens\\Siren_London" },
  chaseSirenVolume = 0.8,
  -- the officer whose car you take runs after it, then gives up (only for the look)
  officerRuns = true,
  officerRunFrom = 6,        -- m you are away when he starts
  officerRunLose = 70,       -- m; no use any more
  officerRunTime = 7,        -- s
  -- words on line 1, 30 characters at most, only when it's free
  chatter = true,            -- false: none of them
  districtNames = true,      -- the part of town, on the way in...
  districtAgain = 300,       -- s before the same one is named again
  news = true,               -- in a car, about something you did
  newsGap = { 300, 480 },    -- s between two
  newsDelay = 25,            -- s after the deed, at least
  newsStale = 900,           -- s; older than this isn't news
  remarks = true,            -- somebody on the pavement near you, about what you just did
  remarkGap = 60,            -- s between two
  remarkNear = 15,           -- m

  -----------------------------------------------------------------------------
  -- gta-rampage: rampage.lua (the places, goals and pay: rampagespots.lua)
  -----------------------------------------------------------------------------
  rampage = true,            -- skittles and demolition against a clock; false: none (nor with wantedStars = false)
  rampageKey = DIK_U,        -- at a marker: start; during a run, or just after one: from the top
  rampageKeyName = "U",
  rampageRadius = 7,         -- m from the marker's middle
  rampageMapIconIndex = 6,   -- orange
  rampageClear = 30,         -- m; fares, cargo and contacts keep this far off
  rampageHold = 3,           -- s at most the clock waits for you to get going
  rampageAgainFor = 15,      -- s after a run in which the key starts it again
  rampageRow = 2.5,          -- s for three hits: "STRIKE!"
  rampageWreck = 8,          -- m/s towards a car: wrecked
  rampageFling = true,       -- people you knock over in Skittles go flying; false: they tumble as usual
  rampageFlingUp = 8,        -- m/s up
  rampageFree = true,        -- during a run hitting people and traffic is no crime; false: it is, if a cop sees it
  rampageFreeAfter = 2,      -- s after the clock ran out it still isn't

  -- gta-contacts: contacts.lua, words only (line 1, as chatter's: free or dropped)
  contacts = true,           -- false: none of them
  contactOffers = true,      -- who it is and what the job is, after the hint for the next mission
  contactAsk = true,         -- M for a mission you haven't been told about yet tells you; M again takes it. false: M starts it
  contactLines = true,       -- during and after a mission
  contactFares = true,       -- a taxi's passenger...
  contactFareAt = { 7, 32, 70 }, -- s into the ride...
  contactFareBump = 4.0,     -- m/s of a jolt: about that...
  contactFareBumpGap = 15,   -- ...at most once in this many s

  -- dents: dents.lua and the hook (vehCarDents); your car only
  dents = true,              -- true: crashes dent your car's bodywork (looks only); false: as in the stock game
  dentMinHit = 3.5,          -- m/s; a weaker knock leaves nothing
  dentPer = 0.03,            -- m deep per m/s above that...
  dentMaxHit = 0.45,         -- ...one hit's at most
  dentMaxDepth = 0.60,       -- m; all hits together at most, front and rear...
  dentMaxSide = 0.32,        -- ...and sideways
  dentRadius = 0.55,         -- m; how wide a dent is...
  dentRadiusPer = 0.03,      -- ...and how much wider per m/s
  dentCrumple = 0.55,        -- 0: smooth dents; 1: very uneven ones
  dentPaint = 0.5,           -- scratched paint round it, a share of its width; 0: none
  dentMarks = 90,            -- scratches a hard hit leaves; they come over a few frames
  dentPiece = 0.24,          -- m; big panels (doors) are cut into pieces this size so they can bend; 0: not
  dentShade = 1.4,           -- how strongly dents show in the light; 1: as they would
  dentLog = false,           -- every hit in mm2.log

  -- feel: mousecam.lua and the hook (ioMouse.Hold, camOrbit, ioKeyboard.DriveKeys)
  mouseCam = true,           -- the mouse turns the outside cameras round the car; false: as in the stock game
  mouseCamSpeed = 0.12,      -- degrees per mouse step (at 800 dpi: a turn round the car in 10 cm)
  mouseCamInvertY = false,   -- true: mouse forward looks down
  mouseCamLow = -3,          -- degrees the camera is over the car's roof at least...
  mouseCamHigh = 65,         -- ...and at most
  mouseCamBack = 2.0,        -- s on the move without the mouse until it goes back behind the car...
  mouseCamBackFast = 1.0,    -- ...at mouseCamFast and over
  mouseCamFast = 30,         -- m/s
  mouseCamParked = 1.0,      -- m/s; slower is parked: it stays where it is
  mouseCamRate = 2.5,        -- how quickly it goes back (at mouseCamFast: twice that)
  mouseCamReverse = true,    -- driving backwards it looks backwards
  mouseCamRevSpeed = 1.5,    -- m/s backwards...
  mouseCamRevAfter = 0.4,    -- ...for this many s
  mouseCamGunYaw = 25,       -- degrees off straight ahead at most with the gun out (it shoots where the car points)
  mouseCamWalls = true,      -- in front of walls and hills, not behind them
  mouseClick = true,         -- left click shoots from the car, as F does
  wasd = true,               -- W A S D drive and walk, as the arrow keys (which stay); false: they do what they do in the stock game
  -- on foot: footcam.lua (the mouse's speed and invert Y are mouseCamSpeed, mouseCamInvertY)
  footMouse = true,          -- the mouse turns the camera round you, the keys are directions in the picture; false: as in 0.4.0
  footClick = true,          -- left click shoots on foot, as F does (not with the game steered by mouse: there it walks)
  footMouseAim = 0.7,        -- times mouseCamSpeed with the gun out
  footMouseLow = -35,        -- degrees the camera looks down at least (below 0: up)...
  footMouseHigh = 65,        -- ...and at most
  footMouseRest = 8,         -- ...and when you get out
  footMouseLook = 1.55,      -- m over your feet the point it turns round is
  footMouseNear = 1.3,       -- m; nearer to you than this it rises to look over your head
  footMouseBeside = 0.65,    -- m it keeps from a wall beside it
  footMouseCars = true,      -- it stays in front of cars too, not only of walls and props
  footMouseHidden = 0.35,    -- s a post or a car may be between the camera and you before it comes in front of it
  footTurnTo = 12,           -- rad/s at most you turn towards the way you push
  footFollow = 2.6,          -- as long as nobody has touched the mouse the camera comes round as you run to the
                             -- side (rad/s at most) and when you stop; false: it stays
  footMouseUsed = false,     -- true: as if the mouse had been touched already: the camera never comes round by itself
  footFollowWait = 0.6,      -- s standing before it does
  footAimSide = 0.75,        -- running with the gun out or in first person: sideways this share of the speed...
  footAimBack = 0.55,        -- ...and backwards this one
  footLegsStand = 50,        -- degrees you turn on the spot like that before the feet step round
  footMouseCone = 12,        -- degrees off the middle of the picture cars and cops are aimed at with the mouse (footGunCone without)...
  footMousePedCone = 7,      -- ...and people (footGunPedCone)
  footMouseDot = 0.005,      -- the dot in the middle while the crosshair is on a target beside it
  footCamGlide = 0.45,       -- s the picture glides from one camera to the next getting in and out; 0: a cut
  -- the driving: drivefeel.lua and the hook (driveFeel); your car only, worked out from its own values
  driveFeel = true,          -- GTA-style driving; false: all of it as in 0.4.0. Its parts:
  feelSteer = true,          -- steering that builds up and comes back (keyboard), less lock at speed
  feelSlide = true,          -- the handbrake swings the tail out, slides you hold and catch
  feelBrakes = true,         -- stronger brakes
  feelLand = true,           -- levels out in the air
  feelRoll = true,           -- up a wall on two wheels it comes back down
  feelSteerBuild = 0.28,     -- s from straight to full lock
  feelSteerBack = 0.12,      -- s from full lock to straight
  feelSteerFast = 0.45,      -- at feelFastSpeed the lock is this share of the car's own
  feelFastSpeed = 45,        -- m/s
  feelTurnGrip = 0.4,        -- in a slide the car follows its nose: extra pull that way, a share of the tyres' grip
  feelSpinRate = 2.8,        -- rad/s the handbrake swings a 4.6 m, 1.5 t car round; longer and heavier ones slower
  feelSpinGrip = 8,          -- how quickly it gets there, 1/s
  feelMinSpeed = 5,          -- m/s; slower there are no slides
  feelSlideAngle = 42,       -- degrees it hangs out with the arrow and the throttle held
  feelSlideGrip = 3,         -- 1/s; how quickly it goes there
  feelCatchGrip = 3.5,       -- 1/s; how quickly it comes straight with the arrow let go (half as quick again against it)
  feelCatchFrom = 14,        -- degrees; a slide you didn't start is caught from here on
  feelCounter = 0.7,         -- the front wheels turn into the slide by themselves by this share of its angle
  feelSlideKeep = 0.5,       -- share of the tyres' grip the throttle gives back in a slide (never faster than it began)
  feelSlideHold = 40,        -- 1/s2; how firmly it is kept at that angle
  feelSpinTyres = 0.5,       -- the rear tyres' grip with the handbrake pulled, a share of their own
  feelSlideTyres = 0.75,     -- ...and in a slide without it
  feelYawMost = 25,          -- rad/s2 at most
  feelBrakeExtra = 0.35,     -- on top of the car's brakes: this share of its tyres' grip
  feelLandHelp = 8,          -- 1/s2...
  feelLandPitch = 0.6,       -- ...and this share of it for the nose
  feelRollHelp = 30,         -- 1/s2; how hard it is turned back...
  feelRollFrom = 14,         -- ...from this many degrees over
  -- a key that does what W A S D did: wide angle, shift up, next checkpoint, dashboard
  wasdMoved = { { DIK_6, DIK_W }, { DIK_1, DIK_A }, { DIK_9, DIK_S }, { DIK_7, DIK_D } },
}
