# mm2hook Lua API notes

Findings from reading mm2hook (NuHook Gold, 2026-08-29 release): its Lua
loader (`lua/main.lua`, `lua/modsystem.lua`), the bundled CoreMods, the LuaLS
definitions in `vendor/mm2hook-docs/luals_defs/` (git-ignored, from the
release zip) and the C++ source on GitHub (Dummiesman/mm2hook).

These are notes from reading code, not yet tested in game unless marked.

## How a mod is loaded

- Each mod is a folder in `lua/scripts/<ModName>/` with a `main.lua`.
- `main.lua` returns a table with an `info` block and hook functions:

  ```lua
  local M = {}
  M.info = {
    name = "Modtown Madness 2",
    author = "...",
    context = {"cruise"},   -- game modes it runs in
  }
  function M.onUpdate() end -- every frame while not paused
  return M
  ```

- `context` values: `game`, `menu`, `roam`/`cruise`, `race`/`checkpoint`,
  `circuit`, `blitz`, `cnr`, `crash`/`crashcourse` (from `MMSTATE.GameMode`
  in modsystem.lua `getContexts`; see "Game modes" below).
- Hooks: `onModLoaded`, `onStartup`, `onShutdown`, `onStateBegin`,
  `onStateEnd`, `onReset`, `onUpdate`, `onUpdatePaused`, `onCull`,
  `onRenderUi`, `onRenderPersistentUi`, `drawMenuBar`, `onChatMessage`,
  `onPlayerMovedRoom`, `onCameraMovedRoom`, plus multiplayer hooks.
- Large mods can split into submodules with
  `modsystem.registerSubmodule(M, require("scripts/<Mod>/<file>"), "<name>")`.
  This fits the plan's "every feature is an open loop" principle: one
  submodule per feature (on-foot movement, camera, vehicle entry, ...).
- F10 in game toggles mm2hook's ImGui menu bar, useful for debug panels.
- ~~Lua is always disabled in multiplayer.~~ Wrong (2026-12-09, race-modes):
  modsystem.lua has `allowMp = true` in NuHook Gold 2026-08-29 and in the
  hook source, and nothing in the C++ turns Lua off in a network session,
  so a mod whose context matches loads in multiplayer too. See "Game modes".

## Useful globals

`Player` (mmPlayer), `AIMAP` (aiMap), `Level`, `PHYS` (dgPhysManager),
`Input` (mmInput), `VehicleList` (mmVehList), `MMSTATE`, `Game`, `ROOT`,
`NETMGR`. `ioKeyboard.GetKey/GetKeyDown/GetKeyUp(DIK_*)` reads raw keys.

## Player car and car swapping

- `Player.Car` is a `vehCar`; `Player.Car.Instance` is its `vehCarModel`.
- `vehCarModel.Visible` can hide the player's car model.
- `vehCar:SetDrivable(false, 3)` parks the player's car: it ignores the player's
  controls and sits in neutral; `SetDrivable(true, 3)` gives control back.
  (Mode 2 also works; modes 0 and 1 don't block input.)
- `mmPlayer:ReInit(basename)` rebuilds the player's car as another model.
  Candidate for "enter a car": ReInit to the traffic car's model, move to its
  position, then remove or hide the traffic car.
- `Player.Car:GetICS():SetPosition(pos)` teleports the player's car (used by
  the freecam CoreMod).
- Traffic: `AIMAP.NumAmbientVehicles` and `AIMAP:Vehicle(n)` give
  `aiVehicleAmbient` objects; `:GetMatrix()` for position; `.Instance`
  (`aiVehicleInstance`) has `:GetName()`, `:GetData()` and `Variant`
  (colour). The `ReInit` basename is the instance name without `_BODY`.
  Traffic speed: `amb.Speed` (`aiObstacle`); size:
  `FrontBumperDistance`, `BackBumperDistance`, `LSideDistance`,
  `RSideDistance`.
- **`vehCarSim.Size` was the previous car's after `Player:ReInit`; fixed
  in the modtown hook (hook-yield, DLL b72b84eb).** Root cause: `vehCar::Init`
  (0x42BE10) calls `vehCarSim::Init` (0x42BE75; the hook's override sets
  `Size` from `carModel:GetBound(0)`) *before* `vehCarModel::Init`
  (0x42BE86) and `vehCarModel::InitBound` (0x42BE96) load the new model's
  bound, so `GetBound(0)` still returned the old model's bound (or none on
  a fresh car: then `Size` kept the .sim default, vpbullet (2.50, 2.00,
  5.00) against its real bound (2.03, 1.17, 5.04)). `mmPlayer::ReInit`
  (0x4039B0) goes through `vehCar::Init`, so every rebuild lagged one car
  behind (traffic-feel `kerb_hit`; `car_size` on the old DLL: a stolen
  va_bus_f read vpbullet's (2.03, 1.17, 5.04) against its own (2.62, 3.22,
  13.82)). The fix hooks the `InitBound` call at 0x42BE96: after it,
  `Size` = the new bound's `Max - Min` (`vehCarModelFeatureHandler::InitBound`).
  `car_size` on the new DLL: start car, va_bus_f, va_taxi_f (sf),
  va_ddbus_l, va_compact_s (London) all 0.00 m off their bounds. Cops and
  every other `vehCar` go through the same path, so their `Size` is now
  their own bound too (before: the .sim default). Wheel positions
  (`CarSim:GetWheel(i):GetPosition()`, `.Radius`) were always right.

## On-foot player: `pedScriptedPed`

The best match for the on-foot player. It reuses stock pedestrian models and
animations, as the plan wants.

- `local ped = pedScriptedPed(); ped:Init(pedName)`
- Random stock pedestrian: `AIMAP.CityData.NumPedTypes` and
  `AIMAP.CityData:GetGoodWeatherPedName(i)` / `GetBadWeatherPedName(i)`.
  Both cities have the same two: `pedmodel_man`, `pedmodel_woman`, 48 outfits
  each (gta-home). Setting `Variant` on a ped in use changes its clothes at once.
- Must call `ped:Update()` every frame. It draws itself in the world and moves
  between level rooms automatically.
- `ped:TravelTo(target, run)` walks or runs toward a point at the speed of the
  stock WALK/RUN animations. Player control idea: each frame, set the target a
  short way ahead in the input direction.
- **No sidestep in the stock set** (24 sequences, below), and `TravelTo` faces
  its target at once. Our hook (feel) adds two things: `ped:Slide(dir, run,
  back, scale)`, called every frame, moves along flat unit `dir` without
  turning the body, at `scale` x the stock speed with the WALK / RUN steps in
  time with it, played backwards with `back`; a zero `dir` steps on the spot;
  `Stop()` ends it. `ped.Legs` (rad, + left) turns the hips and legs from the
  body, half at the pelvis and half at the hips, in whatever sequence plays.
  Up to 90 degrees looks right in pictures (`footmouse to=aim`).
- **An arm held out, a pistol** (our hook, aim-arm): `ped:Aim(dir, share,
  kick)` points the right arm along world `dir` over whatever sequence plays,
  `share` 0-1 of the way from the animation, the hand thrown up by `kick` rad;
  it stays until the next call. It stops at 50 degrees to the left and 97 to
  the right of the body. `ped.Gun = true` draws a pistol in the right hand
  (1040 triangles drawn directly, lit by the time of day); `ped.Muzzle` is the
  end of its barrel when it was last drawn. How: after `crSkeleton::Update`
  the placed bone matrices are at `crSkeleton+8` (model space, in .skel
  order) and `Attach` copies them, so the arm is bent in between. The models
  rest with their arms straight out: a right arm bone's length is its row 0,
  the thumb's side -row 2. Pictures: `aimarm_poses`, `footgun to=arm`,
  `to=armcop`. The ped is drawn in first person too, arm and pistol with it.
- **Any bone turned, a hand put on a point** (our hook, carjack-anim):
  `ped:Turn(name, x, y, z)` turns a bone (names in `anim/pedmodel_*.skel`)
  further than the animation has it, rad about its parent's axes: x + a leg
  swings forward and the back leans back, y + left, z + the top goes left;
  "root" turns the whole body about the hips (1.147 m up). `ped:Reach(left,
  point, share)` puts that hand on a world point, stretched at it when too
  far. Both stay until the next call; `ped:Straight()` ends them all. To sit
  the ped down, `SnapToGround = false` and a lower position. Pictures:
  `jackmoves to=film`.
- On foot the change-view key starts the game's blend to the car's camera
  (`IsTransitioning`, up to 1 s of the parked car). The mod takes the camera
  back in the next frame (`updateCamera`): nothing else starts a blend while
  you're on foot (`jackmoves to=cam`).
- `ped:Stop()` returns to the STAND animation.
- `ped:PlayAnimation(name, loop)`.
- **Never call `ped:DiveLeft()` / `ped:DiveRight()`.** They request sequences
  `LDIVE`/`RDIVE`, which don't exist; the game stops with a fatal
  "Sequence -1 out of range 0...23" (confirmed crash in game). Lua `pcall`
  can't catch it. Play the real dive sequences with `PlayAnimation` instead.
- **Only pass sequence names that exist**, for the same reason. Both stock
  models (`pedmodel_man`, `pedmodel_woman`, from `anim/*.csv` in
  `mm2core.ar`) have the same 24 sequences: STAND, STAND2, STAND_WALK, WALK,
  WALK_STAND, RUN, RUN_WALK, BACKUP, BACKUP_WALK, STAND_ANTIC, ANTIC, ANTIC2,
  ANTIC_WALK, WALK_ANTIC, WALK_LDIVE, WALK_RDIVE, ANTIC_LDIVE, ANTIC_RDIVE,
  LDIVE_GROUNDL, RDIVE_GROUNDR, GROUND_STANDL, GROUND_STANDL2, GROUND_STANDR,
  GROUND_STANDR2. Each CSV row also names a default next sequence, so a dive
  chains into getting up and standing.
- **There is no jump animation.** The mod's jump borrows STAND_ANTIC/ANTIC
  (the "brace" peds do when a car comes at them) from standing, and RUN for
  a running jump.
- The city data lists only 2 pedestrian types (`pedmodel_man`,
  `pedmodel_woman`); the variety of looks comes from variants (outfits).
  Each model has **48**; screenshots confirm they differ (hair, shirt, vest).
- `ped:SetPosition/GetPosition/SetMatrix/GetMatrix`.

Added by the modtown hook build (`mm2hook/modtown.patch`, built and
installed by `tools/build-mm2hook.ps1 -Install`; the stock hook lacks them,
so read them with `pcall`):

- `ped.SnapToGround` (bool, default true). Off: `SetPosition` places the
  body exactly, so Lua can move it through the air. Setting it re-applies
  the current position.
- `ped.Variant` (outfit, out-of-range values become 0), `ped.VariantCount`
  (read from `pedAnimation` + 0x68: `pedAnimationInstance::Load` passes that
  address to `modShader::LoadShaderSet` as its variant count).
- `ped.Frame` (current animation frame), `ped:GetSequenceFrameCount(name)`.

Limits found in the C++ source:

- On the stock hook it **always snaps to the ground** (a downward raycast
  from 5 m above to 10 m below); see `SnapToGround` above.
- **That ground snap could crash the game** (it was built wrong: an
  unbounded probe, see "Ped ground snap" under "Line of sight" below).
  Fixed in the modtown hook from the `hook-snapfix` build on (DLL MD5
  213518b494ef54ee4290bf122044a1d7); the stock hook and older modtown
  builds still have it. Since 2026-12-08 the mod leaves the snap to the
  hook (`ownGroundSnap = false`, A/B below); on an older modtown build
  set `ownGroundSnap = true` (the mod keeps `SnapToGround` off and snaps
  the feet itself): on those never set `SnapToGround = true` (it probes
  at once) and never `SetPosition` / `SetMatrix` a ped that still snaps
  where the city might be one of the bad spots.
- **No wall collision.** It walks through buildings. We need our own check,
  e.g. raycasting ahead with `PHYS:Collide(start, end)` (returns a
  `LuaRaycastResult` with `Point`, `Normal`, `NormalizedDistance`).
- `PlayAnimation` never switches the internal state to "general animation",
  so the code that moves the ped during an animation doesn't run; animations
  play in place. Fine for now, worth knowing.
- **A pose can be held by leaving `Update()` out** (`footgun_poses`): the
  ped is still drawn, its animation stands still, and it runs on at the next
  `Update()`. Held on the ground 34 frames into `WALK_LDIVE` for 2 s, then
  got up as usual (footcop.lua: an officer who was shot).
- **No stock sequence suits holding something out in front** (screenshots of
  STAND, STAND2, ANTIC, ANTIC2, WALK_ANTIC, STAND_ANTIC, BACKUP,
  BACKUP_WALK): the ANTIC ones spread the arms sideways or raise both.
- No way to remove it from the level from Lua beyond letting it be garbage
  collected; cleanup on exit/reset needs testing.

## Camera

- `Player.CamView` (camViewCS): `:SetCam(cam)`, `:IsCurrentCamera(cam)`,
  `.CurrentCamera`.
- **Turning the stock outside cameras (modtown hook, `camorbit.cpp`):**
  `camOrbit.Set(yaw, pitch)` every frame (rad; yaw: the view turns right,
  pitch: the camera goes up) turns the picture of `NearCam`, `FarCam`,
  `IndCam` round a point `camOrbit.Height` over the car, after the game's own
  camera has moved and in the same frame; 0, 0 is the game's to the bit. The
  elevation is taken from the road's slope, it stays in front of walls and the
  ground (`WallGap`, `Side`, `Walls`), keeps the usual distance while the car
  backs into it, and counts by its share in a change of cameras. Readable:
  `camOrbit.Active` (an outside camera is up), `Elevation`, `Reach` (1: as far
  off as the game's). `CurrentCamera:GetMatrix()` gives the turned one.
- `camOrbit.Ease(seconds)` (feel): call it with a change of cameras and the
  picture glides from the last one drawn to whatever camera is up, a cut when
  that is over 25 m or something is between. Works with `XCam` too.
- **An `XCam` near its target**: a flat distance under about 0.5 m isn't kept.
  For a camera of your own put `Target` 1.5 m ahead of the place you want,
  `Distance` 1.5, `Height` 0, `Incline` the pitch (`footcam.lua`).
- `midtown2.map` has the camera classes' vtables 0x308 too high: camViewCS is
  at 0x5B4F18, camTrackCS 0x5B4EC4, camTransitionCS 0x5B50EC (from the
  constructors and the functions in them).
- **The stock outside cameras look backwards by themselves in reverse**:
  `ReverseMode` 1, about 2 s after it got going, in front of the car after
  3.3 s, up to 36 degrees in one frame. `ReverseMode = 0` turns it off.
- **After getting in, `NearCam` shows its old place for a frame or two** (a
  jump of 8 m and back, with the mouse camera off just the same).
- Stock player cameras: `NearCam`, `FarCam`, `IndCam` (camTrackCS),
  `DashCam`, `PovCam` (camPovCS), `FreeCam` (camAICS), and others.
- **`Player.FreeCam` can't be the on-foot camera:** it honours x/z from
  `:SetMatrix()` but never goes lower than 10 m above the ground (its
  `Height` isn't readable or writable from Lua). The first on-foot camera
  looked at the street from 10 m up and never showed the pedestrian.
- **`Player.XCam` (camPolarCS, an orbit camera) works:** write `cam.Target`
  (a Matrix34) every frame to centre it on any point, and set `Azimuth`
  (world angle, radians; the camera sits at `(sin, cos)` of it from the
  target), `Distance`, `Height` and `Incline`. Position = target +
  Distance x (cos Incline along the azimuth, sin Incline up) + Height.
  First person: orbit a point just ahead of the eyes at a short distance.
- **`cam.Target` stores a pointer, so give it a matrix that stays alive.**
  `camAppCS::Target` is a `Matrix34*` bound with `addVariableRef`
  (`camera.h`); LuaIntf's setter stores the address of the Lua object
  (`CppBindClassVariableSetter`: `obj->*mp = LuaType<Matrix34*>::get`), and
  `Matrix34(...)` from Lua is a value living inside its userdata (the
  factory returns it by value). Once Lua collects that matrix the camera
  reads freed memory, which the allocator soon hands to something else.
  The mod used to write `cam.Target = Matrix34(...)` every frame; it now
  keeps one matrix for good and moves it in place (`m30..m32`), and puts the
  camera's own target back when you get in (reading `cam.Target` gives the
  pointer it held, which the setter accepts again; it was the car's
  `CarSim` world matrix). `cam_gc` shows it (`docs/testing.md`): after
  every frame's mod updates it runs two full `collectgarbage()` cycles and
  allocates 1024 matrices 40 m above the ped. The old way: the camera sat
  41 m from the ped in 281-480 of 481 frames (screenshots from above the
  roofs; which frames depends on which freed slot the allocator hands
  out); kept matrix: 4.9 m in every frame. **One collect a frame wasn't
  enough** (64 or 4096 spoilers, camera never moved): a userdata with a
  `__gc` metamethod (LuaIntf objects have one) is only finalized by the
  cycle that finds it dead, and its memory is freed by the next cycle. So
  in play the old target dangled only once two GC cycles had passed since
  the mod last wrote it: rare while it wrote every frame, more likely
  while paused (no `onUpdate`, other Lua still allocates) or over a long
  frame. The hook's own CoreMod does it right
  (`cam.Target = Player.Car.CarSim:GetWorldMatrixPtr()`, a game-owned
  matrix).
- The change-view control isn't exposed as a binding. Idea that respects the
  player's own binding: while on foot, watch for the game switching
  `Player.CamView.CurrentCamera` (which happens when the player presses
  change view) and treat that as "toggle first/third person".
- **(enter-camera, confirmed in game) `Player.XCam` makes a fixed shot too.**
  For a camera at point `C` looking at point `T`: `Target` = a kept matrix
  at `T`, `Azimuth = math.atan(C.x - T.x, C.z - T.z)`, `Distance` = the
  flat distance, `Height = C.y - T.y`, `Incline = 0`. It looks towards
  `T` (the car is centred in every shot; **correction (cam-polish): only
  in azimuth; the pitch is `Incline`, not the way to `T`**, see below) and
  sits exactly at `C`:
  `CurrentCamera:GetMatrix()` row 3 read 0.00 m from `C` mid-shot in every
  `ecam_*` run, sf and London. No easing anywhere: rewriting XCam's
  settings while it's up, `SetCam(XCam)` from NearCam (getting out) and
  `SetCam(NearCam)` back are hard cuts, `IsTransitioning` stays false
  (screenshots `*_mid` / `*_after` of the `ecam_*` runs). `PointCam`
  (`camPointCS`) wasn't needed; its `MakeActive` / `Update` weren't read.
- **(foot-feel, confirmed in game) XCam re-aimed every frame makes a smooth
  move too.** Writing the fixed-shot settings above each frame for a point
  moving along a curve gives a glide with no lag of its own:
  `CurrentCamera:GetMatrix()` row 3 read exactly the position written the
  frame before (`ff_blend`, "planned (last frame)" 0.00 m off), and handing
  back to the orbit settings (`Target` on the ped, `Azimuth = heading +
  pi`, ...) on the last frame is seamless when the curve ends where the
  orbit camera is. Camera steps per frame over the exit blend: 0.2-0.5 m,
  0.9 m on a frame the runner's screenshot stalled. The camera's near
  plane: a curve 0.3-0.4 m over the roof had the car fill half the screen
  (`ffb_open_mid` -214255); 0.6 m clear looks right. `ROOT.Paused`
  freezes the picture mid-move for a screenshot (the autotest's step runs
  while paused when the scenario has `paused = true`); a `SHOT` taken
  while the camera moves lands 0.1-0.3 s late.
- **A camera spot's clear rays don't promise a clear view.** A corner spot
  beside a building (sf, camera at (-489.8, 21.0, -647.7)) passed a ray
  from the car to 0.5 m past it, a ground probe and a sight ray to the
  door, yet a building face filled the screen (`ecam_wall` -085100,
  `ew_out_mid`). A ring of six 0.8 m rays round the spot rejects it
  (entrycam.lua `enterCamRoom`). The mod casts its spot rays both ways
  (a ray starting inside a building might not hit its walls; not tested
  either way).
- **(play-fixes-5) The orbit camera won't come nearer than ~0.5 m (flat)
  to its target.** Asked for `Distance` 0.14 m by a wall, XCam's real
  position (`CurrentCamera:GetMatrix()` row 3) sat 0.5 m from the target,
  i.e. inside the wall behind the ped. So the mod no longer shortens the
  distance below `camMinDistance` (0.6 m): it moves the look point ahead
  of the ped by what's missing and lifts the camera instead (footwall.lua
  `FW.camera`). With that, the real camera read within 0.03 m of the mod's
  spot in `pf5_cam` (sf inside corner, 390 frames).
- **(cam-polish, measured) XCam's pitch is its `Incline`; `Height` only
  lifts it level.** The drawn camera's axis (`CurrentCamera:GetMatrix()`
  row 2, the sign that points at the target) against the way to the
  ped's chest (`cp_back_wall`): the stock on-foot camera (Distance 4.5,
  Height 0.8, Incline 0) had the chest 10.1 degrees off its axis in every
  frame, exactly `atan(0.8 / 4.5)`: it looks level, not at its target.
  Play-fixes-5's back-to-a-wall camera (Height ~2.3 over a target ~0.6 m
  away) looked level over the ped's head: the chest 86-90 degrees off the
  axis, the "short first-person view" from play. To look down, give the
  pitch as `Incline` (position = target + Distance x (cos Incline along
  the azimuth, sin Incline up) + Height, so for a spot `C`: Distance =
  flat / cos(i), Height = C.y - T.y - Distance x sin(i)); footwall.lua
  returns an incline and main.lua converts it so. `camBaseCS.FOV` reads
  50 and is the vertical one: the chest's measured place in the picture
  (y -0.38 of the half height for the stock camera, `tan(10.1)/tan(25)`)
  matches a 4:3 picture with 50 degrees vertical.
- **(cam-polish) Trees are bangers.** sf and London's `sp_tree1_s`
  (flags 0x253, the same as cans, signs and awnings) are seen by
  `PHYS:CollideMask(.., 2, 8)` (and by 0x200 / 0x40 / 0xFFFF, which include
  their bits), never by `PHYS:Collide` or 0x400 / 0x100 (`cp_trees
  to=probe`). The instance's origin is ~3.7 m over the ground (the
  first probe's ray from it 3 m up to 3 m down ended above the ground), so
  measured from the ground (`cp_trees to=probe` -014346 sf, -015124
  London): the trunk is a post 0.3-0.4 m round up to 2 m, the canopy
  widens from ~2.5 m (0.7-1.1 m round) to 1.3-1.9 m at 3 m and 1.9-2.8 m
  at 4 m (8 ways in, rays from 3 m out). The bound is one-sided: rays that
  start inside it hit nothing. So the camera's pull-in, which already casts
  the banger mask from the look point outwards (`camProps`), stops at a
  trunk like a lamp post (`cp_trees`: fix -015326 / -015340 camera swung
  past the trunk, control `camProps:false` -015352 / -015406 the trunk
  between camera and ped). A ped standing under a canopy has its look
  point under it, and the camera (2.0-2.3 m) under it too: nothing to
  see there; the high view (back to a wall) checks the banger mask on its
  way up so it doesn't rise into leaves. `GetRadius()` reads 4.61 for
  every tree.
- **(play-fixes-5) A ring of rays round a body near a building's corner
  meets the side face at a glancing angle.** Taking that hit's face normal
  as an endless wall plane stops a ped walking past the corner (sf (-444,
  16, -710), `pf5_corner`: stopped 0.53 m short of the corner with no wall
  in front). The mod keeps a face's plane only when the ray met it within
  ~25 degrees of square, else a contact at the hit point pushing straight
  back along the ray.

## Input

- `Input` (mmInput) reads the player's configured controls:
  `GetThrottle()`, `GetBrakes()`, `GetSteering()`, `GetHandBrake()`,
  `GetCamPan()`. Reusing these for on-foot movement respects the player's
  existing bindings (throttle = forward, brake = back, steering = turn,
  handbrake could be sprint or jump).
- **`GetThrottle`/`GetBrakes` swap while the auto-reverse has the pedals
  swapped** (disassembly: `GetThrottle` 0x52D950 = `[this+0x1D4] ?
  GetBrakesVal : GetThrottleVal`, `GetBrakes` the other way round). The
  flag is set by `mmGame::UpdateSteeringBrakes` (0x414A00) when the car
  shifts into reverse and only cleared there, which runs only while the
  car is driven: a car parked (`SetDrivable(false, 3)`) or rebuilt
  (`ReInit`) while reversing leaves it set, so on foot UP read as brake
  (`bust_reverse`). `GetThrottleVal()` (0x52D970) is the raw throttle;
  the stock hook binds `GetBrakesVal` to 0x52DA0 (a typo for 0x52DA00):
  don't call it there (the mod doesn't). The modtown hook since hook-yield
  (DLL b72b84eb) calls 0x52DA00; the same patch fixes three more truncated
  addresses Lua never reached (those calls go through the game's vtables):
  `aiVehicleSpline::Speed` 0x551C70, `CurrentRoadId` 0x551BF0,
  `aiVehicleInstance::GetEntity` 0x552F50. The mod reads `GetThrottleVal` on foot and, when it differs
  from `GetThrottle`, takes `GetThrottle` as the brake (`footPedals`).
  The flag itself isn't writable from Lua.
- **How a key becomes steering** (feel branch, disassembly; the times with
  `drivefeel to=soft+tap`): `mmInput::GetSteering` 0x52DE90 ->
  `FilterDiscreteSteering` 0x52DAF0 (keyboard: a ramp of about 0.12 s, straight
  to 0 on letting go) -> `mmPlayer::FilterSteering` 0x404C90 (mouse, joystick
  and wheel; the keyboard is only clamped) -> `mmGame::UpdateSteeringBrakes`
  0x414A00, which writes `CarSim.Steering`, `Brake`, `Handbrake` and the
  throttle **every frame**: what Lua writes there is gone before the car sees
  it. Changing the steering needs C++.
- **Car numbers Lua can write but that do nothing**: a wheel's `BrakeCoef`,
  `HandbrakeCoef` and `TireDispLimit*` only count after
  `vehWheel::ComputeConstants` 0x4D23F0 (from `SetNormalLoad` 0x4D24C0); the
  write reads back all the same. `StaticFric` and `SlidingFric` are read live.
  `phInertialCS.AngVelocity = x` from Lua sets an angular momentum worked out
  with the mass, not the inertia: use it for 0 only.
- **`vehCar::Update` runs several times a frame** (`dgPhysManager::Update`
  0x4688B0 oversamples): inside it the time is `datTimeManager::Seconds`
  (0x5CE820), and forces added before the original call count in that same step.
- **The handbrake at full lock** only brakes one rear wheel
  (`vehCarSim::Update` weighs it by 1 - |steering|), and every car has a turning
  help for it (`vehGyro` `Spin180` / `Reverse180`), `Drift` and, in the air,
  `Pitch` / `Roll`.
- **`driveFeel`** (hook of the feel branch, `modules/vehicle/drivefeel.cpp`):
  `driveFeel.Drive(Player.Car, on)` every frame, or it stops after 30 physics
  steps. The parts `Steer Slide Brakes Land` and the values are static
  variables (config.lua `feel*`). Every number of the car it changes is put
  back after each physics step. Read only, also with `on = false`: `SlideNow`
  (degrees, the nose right of the way it goes is +), `YawNow` `PathNow`
  (rad/s, + right), `WheelNow` (degrees), `SteerNow`, `GripNow` (m/s2),
  `PushNow`, `Ground` (wheels), `Sliding`, `Steps`. `driveFeel.TestInput(steer,
  throttle, brake, handbrake)` replaces the player's controls for 12 steps:
  tests without a window in front; it doesn't show that a key works.
- New controls (enter/exit car) would use `ioKeyboard` with a configurable
  `DIK_*` key.
- **`ioKeyboard` is a once-a-frame snapshot, and short presses can vanish
  (tested, `e_hammer`).** `GetKey/GetKeyDown/GetKeyUp` read the game's
  `ioKeyboard::m_Keys` (0x6A3674: two 256-byte buffers, `m_Active` at
  0x6A387C). `ioKeyboard::Update` (0x4BABA0; from `ioInput::Update` <-
  `gfxPipeline::Manage` <- `GameLoop`, once per loop, after the window
  message pump) fills the other buffer with DirectInput `GetDeviceState`
  (vtable +0x24) and flips; `GetKeyDown` = differs between the two and set
  in the newest. The DirectInput state itself only moves on while the game
  thread pumps messages, so a press whose key-down and key-up both arrive
  during one frame is never seen by any of the three: with frames held at
  250 ms (`e_hammer to=20_slow`) **0 of 20** 80 ms taps showed up, even in
  `GetKey` (about a third would if the state were sampled asynchronously);
  at a normal frame rate 30 of 30. This was the "E silently ignored" bug:
  the `parked_hill` runs that lost their second E (3 of 7 on 2026-12-05)
  all had a ~130-150 ms stall in the frames where the tap landed (frames
  745-780 took 0.72 s instead of 0.58-0.60 s). A human tap is 50-150 ms, so
  hitches lose presses in play too.
- **Lua has no event-based key input to fall back on.** `ioEventQueue` and
  `ioKeyboard::GetBufferedInput` aren't bound; `mmInput` only gives the
  driving axes; the hook's Lua is plain 5.3 (no FFI). `imgui.IsKeyPressed`
  (window messages, would see every press) is always false in Cruise: ImGui
  never starts a frame there unless the F10 overlay runs it
  (`imgui.GetFrameCount()` stayed 0). The mod makes its own edge from
  `GetKey`, sampled every frame in every state (a held key never repeats;
  a frame the mod skips can't eat a press), and uses
  `ioKeyboard.GetKeyPressCount(dik)` when the hook has it.
- **`ioKeyboard.GetKeyPressCount(dik)`** (modtown hook): a monotonic count
  of presses of a key since the game started. The hook's window procedure
  (`gfxPipelineHandler::gfxWindowProc`) counts every `WM_KEYDOWN` /
  `WM_SYSKEYDOWN` without the auto-repeat bit (lParam bit 30), keyed by
  DIK code = scan code `(lParam >> 16) & 0xFF`, `| 0x80` when bit 24
  (extended) is set. The game window does get these messages alongside
  DirectInput. A press counts even when its key-up arrives in the same
  frame: `e_hammer to=20_slow` (250 ms frames) went from 4 of 20 taps
  (old hook; the GetKey edge) to 20 of 20, with `GetKey` itself seeing
  only 3 of them. The mod logs `key presses: hook press counter` when it
  uses it.

- **`ioMouse.dX` / `dY` are no good for a mouse camera** (`mousecam to=sum`,
  2026-12-28). The addresses in the hook are right (dX 0x6A38B0, dY 0x6A38F0,
  dZ 0x6A38E8; `midtown2.map` says 0x6A38CC for dX, which is the button bytes
  of the DirectInput state at 0x6A38C0). But Windows works the "relative"
  values out from where the pointer is: with the pointer kept in place on a
  scaled desktop every movement event came with a constant 96, 60 on top
  (1000 steps sent, 7244 counted). `ioMouse.x` / `y` come from window messages
  and stop at the window's edge.
- **The mouse for a mod** (modtown hook, `modtowninput.cpp`):
  `ioMouse.Hold(true)` every frame keeps the pointer in the middle of the
  window and counts Windows' raw input (`WM_INPUT`): `ioMouse.TotalX`,
  `TotalY`, `TotalZ` (steps since the game started; take the difference
  yourself, any number of readers), `ioMouse.GetButtonPressCount(0..2)` and
  `ioMouse.GetHeldButton(0..2)` (left, right, middle), `ioMouse.Held`. Exact:
  7000 steps in 1.5 s, far past the screen's edge, counted 7000. Nothing is
  counted and the pointer is free as soon as another window is in front, the
  F10 overlay wants the mouse, or nobody has called `Hold` for 3 frames (the
  game paused, the Esc menu, the full-screen map, a script error, the level's
  end): there is nothing to remember to undo. Raw input belongs to a window, so
  it is asked for again when the game makes a new one: Options > Graphics >
  Done does, and until that was handled the count stood still from then on
  (`raw_window`: 400 steps sent, 0 counted; now 400). `GetHeldButton` notes the button
  itself: `ioMouse.GetButton` says no to the first press of a game while it is
  still held (the overlay and the game both capture the mouse, and the game
  clears its buttons at `WM_CAPTURECHANGED`).
- **`onUpdate` stands still on the full-screen map** (Q), as in the Esc menu:
  a scenario that waits there is killed as frozen.
- **What the stock keys are bound to**: `ioKeyboard.GetBoundKey(id)` (modtown
  hook; keyboard settings only, -1: not a key), `ioKeyboard.Device` (0 mouse,
  1 keyboard, 2 joystick, 3 gamepad, 4 wheel). Defaults: 0 map toggle Tab, 1
  full-screen map Q, 2 map zoom E, 3 rotating map F, 4 HUD H, 6 / 7 steer, 8
  throttle, 9 brakes, 10 handbrake Space, 11 camera C, 12 thrill cam V, 13
  horn Enter, 14-17 look (numpad 4 6 2 8), **18 wide angle W, 19 dashboard D**,
  20 transmission T, **21 shift up A**, 22 shift down Z, 23 reverse R, **24
  next checkpoint S**, 25 previous checkpoint X, 26-29 CD 2 3 4 5, 30 mirror
  Backspace, 32 opponents I, 33 chat Y.
- **`ioKeyboard.DriveKeys(true)`** (modtown hook) every frame: W A S D add to
  throttle, left, brakes, right where `mmInput::Update` turns keys into
  controls, and their own functions above aren't done; the player's settings
  aren't changed. `ioKeyboard.Alias(from, to)`: key `from` does what `to` is
  bound to (0: itself again). Held controls too: with the handbrake set to A,
  key 1 (which stands in for A) works it. Keyboard device only. The state lasts through a
  pause: let go there, a W right after it set the wide angle.
- **Keyboard steering is all or nothing, fast** (`stars_run to=4_trace`,
  TRACE lines, 2026-12-08). `Player.Car.CarSim.Steering` (-1..1, + is
  right; RIGHT held gave 0.31 one frame in) goes from 0 to full lock in
  ~0.12 s while LEFT/RIGHT is held (about +0.15 a frame at 60 fps), drops
  to 0 within a frame or two of the key going up, and the opposite key
  snaps it through 0. With real keys from a test (30-100 ms late) a part
  value can't be held by watching `Steering` and correcting: that
  chattered LEFT/RIGHT every ~50 ms and threw the car into walls. What
  works is pulses: hold the key for a share of a short period (the
  autopilot: |wanted steering| of each 0.18 s, at least ~2 frames) and
  release, never the opposite key as a correction.
- **(foot-feel) On foot `Input:GetSteering()` ramps too** (the car is parked
  with `SetDrivable(false, 3)`): LEFT held, standing, read -0.05, -0.16,
  -0.27, -0.40, -0.54, -0.68, -0.83, -0.98, -1.00 frame by frame (~0.13 a
  frame at 60 fps, full in ~0.13 s), and after the key goes up it falls
  back over ~3 frames (-0.68, -0.41, ...). Running (SPACE held, the
  handbrake) the first frames were the same in one run and slower (-0.05,
  -0.12, -0.19, ...) in another. An 80 ms tap peaks at 0.54-0.83. So a
  keyboard turn already has a short ramp; the mod's own (`footturn.lua`)
  sits on top of it (`ff_turn` STEER lines).
- **When a key really reached the game**: `ioKeyboard.GetKey(DIK_UP /
  DIK_DOWN / DIK_LEFT / DIK_RIGHT)` (the `DIK_*` arrow constants exist)
  turns true / false the frame the game sees it. `stars_run` measures the
  lag from its `KEYS` line with it: median 33 ms with `run.ps1` polling
  the log every 30 ms (49 ms in the first version, which still re-read
  the whole log each poll), now and then 0.3-1.6 s while the runner was
  busy (a screenshot).

## Confirmed in game (probe mod, Cruise)

- A `pedScriptedPed` (`pedmodel_man`) spawns next to the car, stays on the
  ground, and walks/runs to targets with the stock animations.
- Camera detection works: pressing the change-view key cycles
  NearCam -> DashCam -> another camera -> NearCam, and polling
  `Player.CamView:IsCurrentCamera()` catches every switch. The game hides the
  car model itself in DashCam.
- `ped:DiveLeft()` crashes the game (see the pedestrian section).
- All 24 stock animations play via `PlayAnimation` on both `pedmodel_man`
  and `pedmodel_woman`, including the real dives and get-up sequences.
- **`Player:ReInit(basename)` mid-game crashes intermittently — fixed in
  Lua.** Root cause (game bug, see `docs/research-swap-crash.md`): ReInit
  frees the old car audio object without removing it from
  `Aud3DObjectManager`, whose next `Update` calls into freed memory. Whether
  that crashes depends on memory reuse: in London it froze **5/5** runs
  (sound on and `-noaudio`, same and different car); in San Francisco it
  passed 3/3 (but the user's first manual crash was in SF). **Fix**, applied
  immediately before ReInit in the same Lua call:

  ```lua
  local a = Player.Car.Audio and Player.Car.Audio:GetActiveAudio()
  if a then a:Set3D(true); a:Reset() end   -- unregisters it
  Player:ReInit(basename)
  Player.Car:GetICS():SetMatrix(savedMatrix) -- ReInit resets the car near the origin
  ```

  **`SetMatrix` alone isn't enough to place the rebuilt car** (copcar-polish,
  see "Stealing police cars" below): the physics collides the car with the
  city along the way it moved since its last update, so the first frame
  sweeps it from where ReInit left it to the new matrix and any wall on the
  way pushes it out. Put `CarSim.ResetPosition` at the spot, `Player.Car:
  Reset()`, then `SetMatrix` (main.lua `placeRebuiltCar`).

  With the fix: **13/13 runs passed** (both cities, sound on/off, same and
  different car, and the full manual sequence: ped + hidden car + swap 1 min
  in). Not yet checked by ear: whether the new car's engine sound plays.
  `-noaudio` does not avoid the bug (the 3D manager exists regardless).
- `vehCarModel.Visible` is reset by the game every frame: setting it to
  false once doesn't stick (the next read was true again). Hiding the car
  while on foot means setting it every frame.
- Traffic car instance names look like `va_compact_s_BODY` and are not in the
  player car list (`VehicleList:Exists` is false). They become drivable with
  generated tuning (below).
- `vehCar:SetDrivable(false, 3)` **does** park the car against real key
  presses (verified with `park_keys`: 0.01 m with the throttle held, and
  it drives normally after `SetDrivable(true, 3)`). An earlier manual test
  here said it didn't; that test was muddled.
- **Lua can't drive or reliably park the car through its inputs.**
  (Corrected; an earlier note here said it could.) The game rewrites
  `Player.Car.CarSim.Throttle/Brake/Handbrake/Steering` from the keyboard
  every frame, and physics runs before Lua's `onUpdate` writes land: on
  flat road, full Lua throttle didn't move the car at all. The earlier
  "18 m/s" run had spawned on a slope and rolled. With no key held the game
  itself sets `Handbrake = 1`, so an idle car stays put anyway. Expect a
  human pressing keys while on foot to drive the empty car.
- **Real key presses for tests:** a scenario logs `KEYS down UP`,
  `KEYS up UP`, `KEYS tap E` or `KEYS release`, and `tools/run.ps1` sends the
  keys to the game window as scan codes (`tools/GameKeys.ps1`). This drives
  the car normally.
- **The cruise spawn point varies between runs**, sometimes nose into a
  wall. Tests that drive should place the car first (`placeOnOpenRoad` in
  the autotest mod: a fixed open-road spot per city, a downward ray for the
  ground height, then `ICS:SetMatrix`; `ICS:Zero()` there hangs the game).
- **Traffic cars are drivable after `Player:ReInit` (with the audio fix)
  once player tuning exists for them.** `tools/make-traffic-tuning.ps1`
  generates it under `mods\` (mm2hook's `UseModsFolder` override folder;
  loose files in the game folder itself are ignored). Without it, ReInit
  silently keeps the previous car's tuning, with no error in the log.
  Tested: va_compact_s, va_cab_l and va_bus_f drive and brake under real
  key input.
- **Don't pin the car with `ICS:SetMatrix` + `ICS:Zero()` every frame:** the
  game stopped responding.
- **Raycasts work:** `PHYS:Collide(from, to)` returns `nil` or a hit with
  `Point`, `Normal` and `NormalizedDistance` (0..1 along the segment); a ray
  down finds the ground. Cars face **-Z** in their own matrix (row 2 points
  backwards).
- **The level comes from `MMSTATE.CityLocale`, not `CityName`, when the
  menu is skipped.** The level `mmGame::Init` loads is the city list's
  current city. The list is created in `mmGameManager`'s constructor, which
  calls `SetCurrentCity(MMSTATE.CityLocale)` (`cityName2`, 0x6B16A4). Before
  that the Lua `CityList` global is nil (globals are refreshed only when a
  state begins), so `CityList:SetCurrentCity` can't run early, and setting
  only `CityName` leaves the level to whatever `CityLocale` held (london
  runs loaded sf). Set both `CityName` and `CityLocale`. An unknown name
  makes `SetCurrentCity` fall back to sf and resets `CityLocale` to sf.
  `CityName` can say london while sf loads: trust `Loading level` in
  `mm2.log`. Setting `MMSTATE.NextState = STATE_GAME` when the mod loads in
  the menu skips the menu entirely (useful for tests).

- **Hiding a traffic car:** `amb.Instance.Flags = 0` (normally 0x2D8) makes
  it invisible and not collidable, and it stays that way (screenshots before
  and after). Its AI keeps driving it unseen until it's recycled.
  `Instance:Detach()` is undone the next frame; moving it with
  `Instance:SetPosition` far away froze the game.
- **Traffic the game isn't running is filed under room 0**
  (play-fixes-7, `pt29_ghost`): `amb.Instance.CurrentRoom == 0` with
  Flags as usual (0x2D8), `State` 0, `InAccident` false, a road and lane,
  and its last `Speed` / `CurSpeed` (3-4 m/s) kept, while it stands frozen
  and isn't drawn or collided (the player's car drove through one). In sf
  ~23 of the ambients were like that from the start (466-770 m from you)
  and stayed so for 100 s+, even with you beside them after a bust; every
  moving car's room was the one `Level:FindRoomId` gives at its spot. So
  `Flags ~= 0` alone doesn't mean "in the world": the mod's
  `reactions.live(amb)` also wants `CurrentRoom ~= 0` (the pedestrians'
  free list is filed under room 0 too, below).
- **Most of the 300 ambients wait at the origin** (all-traffic,
  `all_traffic`'s `AT stack` line): 10 s into Cruise, 259 of sf's 300 and
  281 of London's had their matrix at (0, 0, 0), room 0, Flags as usual;
  only some 40 were on roads. By the end of a 100 s run with long
  teleports sf had placed all but 8, London still had 222 stacked. So a
  model's share of the pool is not what you see on the road at once, and
  a search for "the nearest car of model X" must skip cars at the origin
  (their distance is just yours to (0, 0, 0)); of the placed ones, some
  far from you are still room 0 and frozen (above) until you go there.
- `PHYS:Collide` rays hit the world but not cars. The on-foot ped is kept
  out of cars with a Lua box check instead (`main.lua`, "cars are solid"):
  player car and stand-ins `CarSim.Size` (full width, height, length,
  centred on the matrix), traffic `Front/BackBumperDistance` and
  `L/RSideDistance`. Screenshots (`walk_into_car`) show the ped stopping
  right at the body with these boxes. `ped:SetPosition` after `ped:Update`
  moves a walking ped without stopping its walk.
- **Spawning an extra car from Lua works** (`parked_probe`,
  `onfoot_parked`): `local car = vehCar(); car:Init(basename, variant, 0,
  false, false)` builds a full car (model, wheels, physics; no audio), then
  `car.CarSim.ResetPosition = pos; car:Reset()` puts it in a room at that
  spot, `car:GetICS():SetMatrix(m)` sets the exact matrix and
  `Level:Reparent(car.Instance)` fixes its room. On its own it isn't
  updated: the model stays drawn at the origin and the player drives
  through it. **`PHYS:DeclareMover(car.Instance, 2, 0x1B)` every frame**
  (what the game's cops do) makes the physics manager simulate it: the
  model follows the ICS, it is solid and gets pushed when hit. Movers are
  re-declared each frame, and a declaration from Lua's `onUpdate` counts.
  `car.CarSim.Handbrake = 1` keeps it still on flat ground (the game
  doesn't rewrite a non-player car's inputs); add `Brake = 1` for hills
  (see "Holding a car still"). `aiVehiclePhysicsWrapper():Init(id, basename,
  false, 0)` gives the same (plus audio and AI) but no paint argument.
  Lua can't free these (the factory marks them for cleanup at shutdown):
  pool and reuse them. `Level:MoveToRoom(car.Instance, 0)` takes one out of
  the world (not drawn, not collided).
- **Ending a game (`Game:BeDone()`) reloads every Lua mod** on the way to
  the menu (`onModLoaded` runs again, Lua state is gone). Tearing the
  level down with a Lua-built car still in it didn't crash (`parked_menu`;
  an earlier version of it looped menu -> Cruise 13 times without a crash).
- **A breakable part needs a `tune/banger/<model>_BREAK<n>.dgBangerData`**
  (crash-hunt). `aiVehicleInstance::InitBreakable` (0x552010) adds a
  breakable per `break0-3` geometry of a traffic car and asks
  `dgBangerDataManager::AddBangerDataEntry` (0x440940) for `<model>_BREAKn`;
  with no such file that returns -1 and the breakable keeps type -1. When
  a hard hit knocks the part off (`vehBreakableMgr::Eject` 0x4D8940, from
  `aiVehicleActive::Impact`) it becomes a `dgHitBangerInstance` of type
  `-1 & 0xFFF` = 0xFFF; `dgBangerInstance::Draw` (0x4415E0) finds no data
  for it and faults at `[0+0x118]` (Draw+0x4E), or the hook's
  `dgBangerInstanceHandler::DrawGlow+0x59` (it calls `GetData` unchecked).
  `ECX=0x00000F02` in the box is `type & 0xF00` with CL overwritten by the
  flags byte, not a data index. The player-car traffic copies
  (`<car>_amb`) had the parts but not the files (vpcoop_amb break0/1,
  vpcab_amb break2): `tools\make-player-traffic.ps1` now copies the stock
  `<car>_BREAKn.dgBangerData` beside them. `dgBangerDataManager.Instance:
  AddBangerDataEntry(name, part)` from Lua returns the index (or -1): a
  cheap check that a model's parts have data (`break_eject` logs it).
- Parked cars placed by the level are bangers (`giz_pcarNN_l`, see the
  hook's `gizParkedCarMgrHandler`), with their own banger data: no use for
  a player car model.
- **HUD text:** `Player.HUD:SetMessage(text, seconds, 0)` shows a message in
  the game's own HUD style. ImGui windows (`onRenderUi`,
  `onRenderPersistentUi`) only draw while the F10 overlay is open.
  **The HUD has a second message line** (wanted-stars branch, from the
  disassembly): `SetMessage` (0x42E1F0) writes text node +0x808, stores the
  duration at +0xA18 and calls `SetMessage2` (0x42E240) with an empty
  string, so it blanks the second line (text node +0x85C); `mmHUD::Update`
  (0x42DBC0) counts +0xA18 down and, when it runs out, blanks both lines.
  `Player.HUD:SetMessage2(text)` sets the second line with no timer of its
  own: alone it stays up indefinitely; after any `SetMessage` it's gone.
  (Since play-test 31 `hudline.lua` puts it back in the same frame, after a
  message and when one runs out: up to 0.02 s blank, 1 s and more before.)
  The mod keeps the wanted stars there (`WANTED **---`, re-set after each
  message and every 0.5 s). Checked at the moment the stars change
  (low-star-balance: `stars_climb` 0->1->2->3, `stars_run` 1->2 in sf and
  London, shots taken 0-0.5 s after the change): the HUD showed the new
  level every time; no lag found. It draws centred below the first line, in the
  same yellow font (screenshots `stars_*`, `cops_*`); plain ASCII only
  (the text is ANSI, `*` and `-` render fine).
- **Police:** `AIMAP.NumPolice` (19 in San Francisco Cruise) and
  `AIMAP:Police(i)` (`aiPoliceOfficer`: `.Car`, `.InPursuit`,
  `.ChasePlayers`). `cop:ChaseVehicle(Player.Car)` + `cop:StartSiren()` sends
  a cop after the player (182 m away, it arrived in about 10 s).
  `cop:CancelPursuit()` alone doesn't stick: the game's own cruise police
  re-acquire a nearby player within 2 s, so also set `cop.ChasePlayers =
  false` for a while.
- **`StartSiren` crashes on a cop without a target.** `ChaseVehicle`
  returns false when the car already has `MaximumCopsLimit` chasers
  (mm2hook.ini, default 3; read it with `HookConfig.Get`) or the cop is
  wrecked, and leaves `cop.FollowedCar` nil. The game's
  `aiPoliceOfficer::StartSiren` reads the target car (offset 0x9774) and
  crashes on nil: seen in London, reproduced by `wanted_many to=unsafe`.
  Only call it after `ChaseVehicle` returned true. `StopSiren` is safe.
- **More cops than `MaximumCopsLimit` (wanted-stars branch).** The limit
  is `aiPoliceForce::s_MaxCops`, read from mm2hook.ini once at install
  (hook `bugfix_handlers.cpp`) and not reachable from Lua; the police force
  (`aiPoliceForce.cpp`, the hook's own) refuses a 4th cop *per perp car*
  but keeps up to 16 perps. A cop with a `SetChaseTarget` point drives to
  that point whatever car it follows (the hook's `Update` measures
  `FollowDistance` and `ChaseRange` against the point, forces FollowPerp).
  So a "backup" cop is registered on the car of a cop already chasing the
  player (`cop:ChaseVehicle(otherCop.Car)`, accepted: a new perp) and
  given the player's position every frame. `stars_cops` (sf): 6 chasing at
  5 stars (3 on the player's car, 3 backup on cop #0's car), `NumPerps` 2,
  `GetNumChasers(Player.Car)` 3; a backup cop drove 430 m in and stopped
  10 m off, braked like the others. If its target lapses it follows that
  cop's car (which chases you anyway). Not seen to matter to the game that
  the "perp" is a police car (`IsPerpBreakingTheLaw` only checks players
  and opponents).
  **More-cops (2026-12-21):** that gave at most 3 + 3 x 3 = 12, and in
  practice 5-6 at 5 stars: (1) a cop in the water is `PoliceState` 12
  (Incapacitated) without `IsDamagedOut`; `ChaseVehicle` refuses it every
  time (hook `aiPoliceOfficer::ChaseVehicle`), and as the nearest idle cop
  it was tried first each recruiting pass and ended the backup pass (sf
  cop #0 near the open road; on foot sf never got past 3). (2) Each perp
  car takes `MaximumCopsLimit` chasers whatever it is, so a backup cop's
  car can carry backup too (`copBackupChain`): 12 chasing seen with 4
  perps (your car + 3 cop cars). (3) sf has 7 cops within 850 m of the
  open road, London 9 (of `NumPolice` 19 / 20): `copReinforceRange`. 12
  police cars in view cost fps in the game itself (London, sitting in
  the car at 5 stars: 31.7 fps with 12 against 44.7 with 6, the mod's
  Lua only 2 ms of the 9 ms more a frame; PLAN "More cops").
- **Right after `Player:ReInit` the new car's `Instance:GetMatrix()` is
  still at the origin** (only the ICS was set): a crime position read from
  it came out as (0, 0). Use the matrix you placed it with, or the ICS.
- **Cops shove a car that isn't being driven**: the box-in braking applied
  only while the car was under `copBrakeBelow` (8 m/s); a car a cop
  pushes is faster than that without the player doing anything, so the cop
  was let off its cap and pushed the car at 25-35 m/s for 30 s
  (`stars_climb`, after a ram, keys released). The cap now also applies
  while the player presses neither throttle nor reverse (blocking still
  goes by the speed alone).
- **Cops give up beyond `cop.ChaseRange`** (250 m in the stock cities):
  a cop sent after a car farther away drops the chase the next frame.
  Widen `ChaseRange` while it chases you (restore it afterwards), and
  recruit nearest-first: far cops otherwise take the limited slots and
  keep the near ones out.
  **Correction (foot-chase-4): the distance checked is to the cop's chase
  target, not to you.** The hook's `Update` measures `FollowDistance` (and
  checks `ChaseRange` against it) from the `SetChaseTarget` point when one
  is set, else from the car it follows. On foot that car is your parked
  car: a cop recruited with `ChaseVehicle(Player.Car)`, its range widened
  for its distance to *you*, was dropped the next frame when the parked
  car was farther than that (686 m in `pt30_rechase to=nobust_far`: a new
  chaser isn't in that frame's chaser list, so it had no target yet);
  likewise a cop sent to a last known position or road point beyond its
  range. The mod now sets a target at once on foot and keeps the range
  past the target (`copChaseRangeFoot`).
- **A parked idle cop can be driven through** (foot-chase-4,
  `fc4_ram_reverse`): held with `SetMatrix` (or given a 1 m/s `Velocity`)
  where it stood, the player's car reversed straight through it at 15 m/s,
  no contact, no crash logged; given 15 m/s it collided normally. The
  hook's `aiPoliceOfficer::Update` declares the car a physics mover inside
  `if (InPersuit())`; the idle cop was apparently not simulated (not
  traced further). Scenarios that ram a cop should use one that moves or
  chases (`stars_climb` rams stopped chasing cops: counted).
- **What a chasing cop does near a stopped car** (game code, disassembled
  `aiPoliceOfficer::FollowPerpetrator` 0x53E410, plus the `COPS` lines of
  `wanted_busted`): while the perp is slower than 10 m/s (or in neutral)
  the cop is forced into FollowPerp (`PoliceState` 2), which every frame
  routes to the perp car's own position with target speed
  `perp speed + flat distance - 12.5` m/s, finish radius 5 m and **"avoid
  players" off**. So it charges in flat out (rubber-banding adds 3% speed
  a frame: cops logged at 60-90 m/s), can't brake in time, rams the car
  and keeps driving into it: a stopped car is shoved along at 5-25 m/s for
  as long as cops are on it (over 10 m/s the nearest cop may switch to
  Apprehend/Push, `ApprehendState` 4). The car's speed therefore says
  nothing about whether the player is trying to get away: read the
  player's input (`Input:GetThrottle()`/`GetBrakes()`). Cops end up 4-10 m
  from a stopped car (centre to centre). (The speeds above were read from
  `CarSim.Speed`, which is mph: 27-40 m/s; `cops_box to=off` measured the
  first cop within 10 m at 20.7 m/s, car shoved 11 m.) The modtown hook's
  `SetSpeedCap` / `SetChaseTarget` (below, "Modtown hook bindings") fix
  both the ramming and chasing the car instead of the on-foot player.
- **Chasing cops can head the wrong way or stall**: recruited 130-250 m
  off, a cop's route sometimes leads away first (130 -> 230 m), or it loops
  between Backup (`State` 1) and Shortcut (2) ~180 m off for 10 s+.
  `CancelPursuit()` then `ChaseVehicle()` routes it anew (`ChaseVehicle`
  on a cop already chasing that car returns true and changes nothing).
  `cop.IsDamagedOut` is read-only; a wrecked cop refuses `ChaseVehicle`.
  The game never repairs a wrecked police car: it stays a wreck for the rest
  of the level, so shooting them all leaves a city without police. Only
  `cop:Reset()` brings one back, whole, at `CarSim.ResetPosition` (its post);
  after that it takes `ChaseVehicle` again (`mission2 to=noisefew`: 7 put
  back, the one tried took it; 2026-12-26).
  Ramming one hardly hurts it: 14 rams at 19-43 m/s left it 26 % damaged
  (`dmg:AddDamage` by speed is what mission 8 adds).
- Frame counts aren't seconds: test runs often go below 60 fps. Time
  things with `os.clock()` (what the mod's `dt` uses).
- `AIMAP.PoliceForce` (`aiPoliceForce`): `.NumPerps`,
  `:GetNumChasers(car)` (takes the car, not an index).
- The modsystem (mm2hook's `lua/modsystem.lua`) ignored `onModLoaded`
  returning false (a shadowing `local`); fixed in `mm2hook/modtown.patch`,
  and mods should check for themselves anyway.
- The on-foot pedestrian faces -Z like cars (`ped:SetMatrix` with a
  look-at matrix turns it).
- **AI map roads and sidewalks** (used for respawn spots): `AIMAP.NumPaths`
  (428 in sf), `AIMAP:Path(i)` (`aiPath`: `NumVerts`,
  `GetLaneCount(side)`, `GetSidewalkCount(side)`, side 0/1). Per side the
  vertex rows are the traffic lanes from the centre out, then the
  sidewalks: `GetLaneVertex(section, lane, side)` and
  `GetSidewalkVertex(section, n, side)` (= lane row `lanes + n`). The
  sidewalk row is the line pedestrians walk, a safe spot off the road; the
  kerb is between it and the outermost lane (`lanes - 1`). Paths can have 0
  lanes on one side (one-way); 379 of 428 sf paths have sidewalks.
  **Side 0's rows run backwards** (job-routes `route_probe`):
  `GetLaneVertex(k, lane, 0)` lies beside `GetCenterVertex(n - 1 - k)`, not
  `GetCenterVertex(k)` (267 of 271 sf path sides with side-0 lanes, 280 of
  288 London; side 1's rows run with the centre line, 370 / 540 of 370 /
  540). The middle section matches either way, which is why the median
  check below and earlier mid-path probes never noticed. The sidewalk rows
  go with their side's lanes (side 0's backwards too), so for a car on side
  0 section k, the centre row and side 1's pavement are at section
  `n - 2 - k`. siren.lua's kerbOffset read them all at k until
  cop-yield-fix: on a straight road that is only further along and the side
  still came out right, but on a sf bend (path 301) the centre and
  pavements read 70 m off and a side-0 car was pulled 3.5 m the wrong way,
  into the oncoming lane (`sirenRowMatch`). 49 sf / 70 London
  path sides have lane vertices that are garbage (hundreds of metres off
  the road; e.g. sf paths 396-427, 5 m wide, no sidewalks).
  `AIMAP.NumIntersections` / `AIMAP:Intersection(i).Center` give the
  junctions (sf: x -2147..158, z -2380..1482).
- **Medians** (low-star-balance): a path's centre line (`GetCenterVertex`)
  is the middle of the whole road, so on a road with a median it runs down
  the median. sf's waterfront road (paths 258/259/304, half width
  17.5-22.5 m) has a grass median with palm trees every ~20 m on its centre
  line (screenshot `logs\20261209-104358-stars_run\modtown_shot_close_start.png`);
  its inner lanes (`GetLaneVertex(s, 0, side)`) are 5 m off the centre.
  Inner lanes 3.2 m+ off the centre and at most 0.35 of the half width
  pick out 37 of sf's 428 paths. London's wide roads put the inner lanes
  6-10 m off the centre (half width 12-16 m, 185 of 610 paths) with no
  median: driving those lanes ran the stars_run autopilot into kerbside
  walls. Undivided roads: inner lanes ~2 m off the centre.
- `PHYS:Collide` didn't report sf's median palm trees: rays at 0.7 m above
  the centre line, 15 m pieces along the route, never reported one ahead
  on the centre line while the car drove into them at 22 m/s
  (`logs\20261209-100022-stars_run`, one run; elsewhere the rays hit
  building walls). Props (trees, posts) seem invisible to rays.
  **Correction (play-fixes-5):** invisible to `PHYS:Collide`, but
  `PHYS:CollideMask(.., 2, 8)` (bangers) stops at lamp posts and signal
  poles: `pf5_props` found 18 such rays (6 m, at 1.5 m) on a 5 m grid round
  sf's start and 26 in London, and the on-foot camera's pull-in now uses
  it (`camProps`; shot `pfp_cam`: camera in front of a pole, control
  `camProps:false` behind it with the pole across the screen). Trees not
  checked separately. **(cam-polish)** Trees are bangers too, seen by the
  same mask (a trunk post and a canopy from ~2.5 m up): see "Trees are bangers"
  in the Camera section.
- **A car standing in a lane stops the junction before it** (play-test 31,
  `gta_next to=pt_queue_off`): traffic never goes round a car of yours, left
  or driven. What comes along queues behind it or runs into it (`State` 4, 6),
  and cars at the junction before it then stand at the line through every green
  light (`GetJunctionAhead()`: light 3, 0.4 m to the line, never cleared to
  enter): 5 cars in sf and 9 in London after 2 minutes, none with the car on
  the pavement beside the lane. So `leftcars.lua` puts it there once you're 60 m
  off. `ICS:SetMatrix` + `Level:Reparent` do for a move of a few metres;
  `vehCar:Reset` would also mend the car (damage 0.30 -> 0).
- **Traffic lanes** (`traffic_yield`): a traffic car drives on its path's
  lane vertex line (0.0-0.5 m off it); `amb.CurrentRoadId` is the
  `AIMAP:Path` index and `amb.CurrentLane` the lane index on its side
  (matched `GetLaneVertex(.., lane, side)` in London, 4 lanes a side on the
  wide roads, ~4 m apart). AI cars **change lanes mid-road** (seen: lane 2
  to 1 within 25 m, London path 84), so "30 m ahead along its heading" can
  end up a lane or two off. `AIMAP:Vehicle(i)` returns a new userdata each
  call: compare traffic cars by index, not with `==`.
- **Respawn = `ReInit` + `ICS:SetMatrix` + ped teleport, tested.** Busted
  in a stolen car and wasted on foot both respawn 170-700 m away without
  a crash (audio fix before `ReInit`); the rebuilt car is placed with the
  ground height from a downward ray + 0.6 m and drives off normally.
  (Corrected, chase-balance: `ICS:SetMatrix` alone isn't enough for a
  rebuilt car. The physics sweeps it from where `ReInit` left it to the
  new spot on the next frame, and a wall on the way pushes it out, as
  with stolen cars (`switchResetPhysics`, below): sf's police anchor
  (-1312, 48.2) put the car at (-1308.4, 105.7) instead of the kerb spot
  (-1324.0, 105.7), across the median, 18.9 m from the ped, from the
  first frame on. The respawn now places it with `vehCar:Reset` at the
  spot, then the matrix, like a car switch.)
  (Corrected: this note said a car parked with `SetDrivable(false, 3)`
  rolls down hills, "1 m in its first second". That metre was the car
  dropping the 0.6 m onto a sloped kerb and settling; parked, it holds
  even on SF's steepest road, see "Holding a car still" below.) Respawn
  spots still skip pavements steeper than `respawnMaxSlope` (now 0.12) so
  the upright drop stays gentle. `ped:SetPosition` across the map works
  (the ped follows the level rooms itself), but not with the hook's ground
  snap on in a few places: see "Ped ground snap".
- **Respawn spots must be checked against the city's surface.** London's
  AI map has sidewalk lines on Tube platforms and in tunnels 13 m under
  the streets (bust at (-278, 292): spot (-280.7, -13.2, 208.4)); the old
  nearest-pavement pick put the ped and the car down there. The mod now
  takes a candidate only with ground within 1.5 m of its AI-map height
  (4 m up / 20 m down probe) and no hit in 40 m above it (two 20 m
  probes), for the pavement and the kerb (`world.onTopSurface`,
  `respawn_level`).
- **Water** (`Level:FindRoomId(pos, hint)`, `Level:GetRoomInfo(room).Flags`,
  bit 4 = HasWater, 2 = Subterranean; `Level:GetWaterLevel(room)`): the
  sf bay at the pier (-680, -792) is room 397, water level -1.9, with a
  flat collision floor at -2.0 that a ped stands on (the rooms between the
  pier and it, 176 and 233, aren't flagged). The game resets a car whose
  origin is below the level of a water room (`EscapeDeepWater`, hook
  `mmSingleRoamHandler`); the mod drowns the on-foot player the same way
  (`drown`).
- **`aiPoliceOfficer:Reset()` near the respawn**: cops within 50 m of a
  busted respawn spot are reset to their posts (`bust_away to=near`: one
  cop 20 m off went back, nearest then 147 m).
- **`Level.Name` is the level actually loaded** (`sf` in a run where
  `MMSTATE.CityName` said `london`); use it, not CityName, to pick
  per-city data.
- `MMSTATE.CityName` is the *requested* city, not necessarily the loaded
  one (automated London runs load sf while CityName says london);
  `MMSTATE.VehicleName` is the starting car's basename (`vpbullet`).
## Holding a car still (parked-no-roll branch)

From the disassembly (`midtown2.map` names; section 1 offsets + 0x401000)
and `hill_probe` / `parked_hill` on SF's steepest road (AI path 181,
slope 0.347, about 19 degrees, at -1145, 68, 337):

- `vehCarSim` inputs: `Brake` (+0x154C), `Handbrake` (+0x1550), `Steering`
  (+0x1554), throttle in the engine (+0x2BC). `vehCarSim::Update` feeds the
  wheels with `vehWheel::SetInputs(steer, brake, handbrake)`: **`Brake` goes
  to all four wheels, `Handbrake` only to the rear two** (the fronts get
  it only when negative; the rears' brake is dropped when throttle is on
  below 1 mph, for reversing). A wheel's brake amount is
  `brake * BrakeCoef + handbrake * HandbrakeCoef` (loaded values).
- `vehCar::SetDrivable(false, mode)` clears flag 2 at `vehCar+0xE8` and
  stores the mode at `+0xEC`; then **`vehCar::PreUpdate` rewrites the inputs
  every frame**, before physics: mode 3 and 2: `Brake = 1`, throttle,
  steering and handbrake 0 (mode 3 also selected neutral once); mode 1:
  `Brake = 1` and neutral every frame, other inputs left alone. So Lua
  writes to a parked player car's inputs are overwritten in mode 2/3 (the
  hook's comment in `car.h` says the same).
- **What holds:** the foot brake. A parked player car (mode 3, brake on all
  wheels) moved 0.00-0.07 m in 10 s after getting out on that road. A
  Lua-built stand-in with only `Handbrake = 1` (rear wheels) also ends up
  holding there, but slides more on the way: dropped onto the road it
  moved 0.5-2.6 m before stopping (0.0-0.6 m with `Brake = 1`), and shoved
  downhill at 3 m/s it ran on 0.65-0.70 m (0.13-0.39 m with `Brake = 1`;
  vpbullet, va_limo_f, va_bus_f). With no input it rolls freely (38-49 m
  in 5 s). Nothing in the game rewrites a stand-in's inputs, so the mod
  sets both `Brake` and `Handbrake` on its stand-ins each frame
  (`parkHold` in `config.lua`). Braked cars still get pushed when hit.
- An idle **driven** car (player in it, no key held: the game sets only
  `Handbrake = 1`) does roll off a road this steep: a stolen va_limo_f ran
  141 m in 10 s, and vpbullet once reached 10 m/s. Stock behaviour, not
  touched by the mod.
- Zeroing velocity (`ICS.Velocity`, `AngVelocity`: plain field writes,
  setting momentum too) is safe as a one-off (the tests use it to stage
  cars); it wasn't needed to hold a car.

## Traffic and pedestrian reactions (world-reactions branch)

What the hook gives Lua for the world's own cars and people, read from the
C++ source and disassembly (`objdump -d` on `midtown2.exe`; names from
`midtown2.map`) and checked with `react_probe` / `traffic_yield`:

- **Traffic cars (`aiVehicleAmbient`)** expose only reads: `Speed`,
  `InAccident`, bumper/side distances, `CurrentLane`, `CurrentRoadId`,
  `Instance`. No speed, brake, stop or horn call: `aiVehicleSpline::SetSpeed`,
  `PlayHorn`, `Impact` and `SwitchState` exist in the hook's C++ but aren't
  bound in the stock hook (`aiVehicleSpline::PlayHorn` is an empty virtual,
  `ret 8`, anyway). The modtown hook adds a speed cap and the real horn:
  see "Modtown hook bindings" below. (Binding the hook's own
  `aiVehicleSpline::SetSpeed` wouldn't brake a car: it only writes the
  speed at +0xF4, which `aiGoalRandomDrive::SolveVelocity` recomputes from
  its own target every update before moving the car; the cap redoes the
  step after it.)
- **`amb:GetMatrix()` is a live reference** (LuaIntf pushes a returned
  `Matrix34&` by pointer), so `m:Set(other)` or writing `m.m30..m32` moves
  the drawn and collided car. The AI doesn't read it back: each frame it
  rebuilds the matrix from its position on its rail (probe: a frozen car's
  matrix, read at the next `onUpdate`, had moved on along the road at the
  AI's speed; nothing changed when we stopped writing). So a car held in
  place must be written every frame, and its AI keeps driving on unseen.
  (The height of a held car's AI matrix drifted a little while we wrote it;
  it was right again once we stopped.)
- **Timing:** mm2hook's Lua node joins the game before the AI map, so the AI
  rewrites the matrix after the mods' `onUpdate`. The mod adds its own
  `luaNode` with `Game:AddChild(node)` in `onStateBegin` (after the AI
  map), and writes from that node's `Update`: the matrix read there is the
  AI's fresh one, and what's written there survives until the next
  `onUpdate` (counted: 550/550 frames). Create the node once and keep it
  (mm2hook's own node is reused across games the same way).
- **File the moved car under the right room:** the level draws an instance
  only with the room it's filed under. A car shown 30 m from its AI
  vanished entirely (not drawn where we put it, nor where its AI was)
  until we called `Level:MoveToRoom(inst, Level:FindRoomId(pos,
  inst.CurrentRoom))` after moving it (`Level:Reparent(inst)` does the
  same from the instance's position). On letting go, file it back by its
  AI's position.
- A stopped AI doesn't rewrite its matrix, so the value read back is the
  one we wrote: compare with what was shown before treating it as the
  AI's position (else a held car creeps forward forever).
- **Don't call `SetMatrix`/`SetPosition` on a traffic car's `Instance`:**
  `aiVehicleInstance::SetMatrix` is `Quitf("Can't set the position of an
  aiCar through instance API!")`. That's the "froze the game" in
  `traffic_remove to=faraway`.
- Traffic already stops behind the **player's car** (even parked):
  `aiVehicleSpline::IsThePlayerInFrontOfMe` etc. read `aiMap` players,
  whose position is the player car's `vehCarSim` matrix. The on-foot
  pedestrian isn't an `aiVehicle`, so the AI can't see it.
- **What the mod does (`reactions.lua`):** for a car that should yield it
  records the matrices its AI drives through and shows it at a point that
  lags behind along that recorded path, slowing with a braking curve,
  stopping short of the pedestrian, then catching up faster than traffic
  until it's back with its AI (or 120 m from the player, where the jump to
  its AI isn't seen). Cars behind a held car should queue the same way
  (not yet seen in a test). The hit check uses the shown speed
  (`reactions.speedOf`). Verified by `traffic_yield` (stops 6.8 m from the
  ped, drives on after) against `traffic_yield to=off` (hit at 18 m/s).
- **Horn: no safe way yet.** Traffic cars' `PlayHorn` isn't bound.
  `AudSoundBase()` is fine, but `:Load("horns\\carhornamb1", 0)` (the 22k
  ambient horn, `aud\aud22\horns\carhornamb1.22k.wav`; Load builds
  `aud\<folder>\<name><ext>`) froze the game (`horn_probe`, and the first
  `traffic_yield` with sound on); `"carhornamb1"` just returns false. So
  with the stock hook the mod's honk is a logged/counted event only; the
  modtown hook plays the car's own horn (`PlayAvoidanceHorn`, below).
  Why the Lua wave froze is still not pinned down (hook-yield looked, didn't
  re-run it): `AudSoundBase::Load` (0x50DE90) builds the path, loads it
  with `audObject::CreateFromFile` and registers it with `audControl::Add`
  under the sound's handle; a missing file only gives a `Warningf` and
  `false` (that's the `"carhornamb1"` case), so the freeze came from a
  loaded wave being created/played from Lua mid-frame, not from the path.
  The safe way is the one the game uses: the traffic car's own horn,
  loaded with the car (`aiAmbientVehicleAudio::LoadHorn`) and played
  through its 3D slot (`PlayAvoidanceHorn`). Don't load waves mid-game.
  **At the level's start it works** (shooting, gun.lua): `AudSoundBase(
  AudSoundBase.Get2DFlags(), 4)` and `:Load("impacts\\phoneimpact", 0)` in
  `onStateBegin`, then `:PlayOnce(volume, pitch)` any time: no freeze in
  ~10 runs, sf and London, `IsPlaying` true (not checked by ear); with
  `-noaudio` it does no harm.
  (gta-street) The horn that froze the game mid-frame is fine there too:
  `horns\\carhornamb1`, `Sirens\\police1fastsirenloop` and
  `Sirens\\Siren_London` load in `onStateBegin`; `PlayLoop`, `SetVolume`
  every frame and `Stop` work. `IsPlaying` is a property, not a function;
  it was false 0.1 s after a `PlayOnce`, true while a loop ran.
- **A stand-in police car has its light bar** (gta-street, `street
  to=probe`): a `vehCar` built from Lua as `vpcop` has `car.Siren` with
  4 lights; `car.Siren.Active = true` and they turn and glow.
- **More than one car can be driven from Lua** (gta-street): two
  `quarry.lua` instances at once, each writing its own car's velocities,
  cost about 0.7 ms a frame together.
- **F is the game's "Rotating Map" key** (its default keys; `gun to=map`:
  a press in the car flipped `Player.HUD.Map:GetOrient()`; `SetOrient(old)`
  puts it back). Left Ctrl is on no action in the default key list.
- **Drawing in the world from Lua (shooting, gun.lua).** A `luaNode` with
  `AutoDeclareCullable = true` and a `Cull` function, added with
  `Game:AddChild`, draws every frame: `rglWorldIdentity()`,
  `vglUnbindTexture()`, `vglBegin(DRAWMODE_TRIANGLELIST, 0)`,
  `rglSetColor(Vector4)`, `vglVertex3f(Vector3)` in world coordinates,
  `vglEnd()`; `rglEnableDisable(RGL_DEPTH_TEST, false)` to draw over
  everything. Shots `gun_*`.
- **Drawing objects without garbage (pickups, pickups.lua).** In the same
  node: `rglWorldMatrix(Matrix34)` puts what follows at a place and a turn,
  and `vglVertex(x, y, z)` takes plain numbers, so a shape's vertices are
  made once and nothing is allocated per vertex (`vglVertex3f` needs a
  `Vector3` each). One matrix is enough: set its `m00`..`m32` per object;
  `rglWorldIdentity()` afterwards. The colours are unlit: as bright at
  night as by day. `rglEnableDisable(state, on)` returns the old value to
  put back. With the depth test on, walls hide them (shots `view_wall`).
  Twelve small objects take ~0.7 ms a frame to draw (`pickups to=cost`;
  frames are capped at 60 Hz, so the frame time itself hides it).
- **More of the game's sounds load at the level's start:** by plain name,
  without a folder: `waypoint`, `lastwaypoint`, `messagenote` (`Load`
  true; not checked by ear).
- **A level at night:** `MMSTATE.TimeOfDay = 3` before the level loads. The
  tests skip the menu, so set it in a scenario's `menuLoaded`; `menuTick`
  never ran and the level stayed in daylight (`pickups to=view_night`).
- **Short probes miss some of what stops the ped.** `PHYS:Collide` and the
  props mask, 0.9 m over the ground, found a way through Buckingham
  Palace's railings; the ped stood at them. A run-up probe also went
  through a pillar of Marble Arch and a corner of the Albert Hall. Try a
  place with the real keys before calling it reachable (`pickups to=way_`).
- **Smoke anywhere:** an own `asParticles()` (`Init(200, 2, 2)`,
  `SetTexture("fxpt8")`, `Update()` every frame, `Cull()` from the node's
  `Cull`) with an `asBirthRule()`. Needs `RGL_BLEND` on round the `Cull`
  (black boxes without). Blasting the player car's own
  `EngineSmokeParticles` shows nothing while that car is undamaged.
  `DAlpha` is taken off the 0-255 alpha per update; the engine smoke's -9
  is gone in half a second.
  The camera inside or close to big puffs fills the screen: leave them out
  within a few metres, or make them smaller (boom.lua's `fireball`).
- **Explosion sound:** `Sirens\explosion` loads into an `AudSoundBase` at
  the level's start in both cities, no freeze; a name that isn't there gives
  false. It plays on for more than 3 s and then stops by itself.
- **A player car at full damage** (`boom to=probe_wreck`, `probe_hold`): one
  frame at `MaxDamage` is enough. The game cuts the controls, the car stops
  within 2 s, and about 3 s after that frame the damage is 0 and it drives
  again, in place, no reset; the same with you on foot. Holding the damage
  under full afterwards doesn't stop the mending. Set to 98 % from Lua in
  the very frame it got full, the game never noticed: it drove on.
- **`vehCarDamage.EngineSmokeRule` is one for all cars and changes:** once a
  car near full damage has smoked, `TexFrameStart` / `TexFrameEnd` are 2
  (0 before; fxpt8's picture of black smoke), and life, radius, fade and
  gravity differ too. Particles made with a copy from then are black whatever
  their `Color` (`probe_copshot`): set the frames yourself.
- **A damaged vehCar's own smoke** is thick and black near full damage and
  hides what burns in it: `CarDamage.EngineSmokeParticles:Reset()` every
  frame keeps it away for that car only.
- **Throwing a stand-in** (`probe_shell`): `Velocity` up 7-9 m/s and
  `AngVelocity` on a parked `vehCar`'s ICS: it flies, turns over and lands.
  `EjectAll` / `EjectOneshot` run without an error but no part was seen to
  come off.
- **`Velocity` of a wedged car lies**: parked against a wall it shakes on the
  spot and reads 2 to 9 m/s for seconds, 0.0 to 0.3 m gone (`chaos`). Go by
  its place.
- **A parked player car rolls on** if its `Velocity` is written back up every
  frame (`probe_roll`: 57 m in 3.5 s from 20 m/s, against 6.5 m left alone).
- **Pedestrians (`aiPedestrian`)** expose `Instance`, `Audio` and
  `DrawDebug` only. Their matrix (`aiPedestrian` + 0x3C) isn't reachable:
  `aiPedestrianInstance::SetMatrix` is an empty function (`ret 4`) and the
  instance's `GetMatrix` binding returns a copy. `Instance.AnimationInstance.State`
  (read-only) is the index of the current sequence (3 = WALK). They avoid
  the player's car with their own logic
  (`aiPedestrian::DetectPlayerCollision`, `AvoidPlayer`), which reads the
  player car, so they don't react to the on-foot player (or to AI cop
  cars) by themselves (the modtown hook lets Lua start their dive
  sequences, below). (Corrected: this said their logic was ANTIC/dive; in
  `ped_dodge_car` the peds a car drove at ran and backed away, RUN then
  BACKUP, and never dived. See "Peds dodging" below.) `ped.Audio:PlayAvoidanceReaction(f)` / `PlayImpactReaction(f)` play
  their shouts (audio only).
- **C++ that would make this real**: now in the modtown hook, see below.

### Modtown hook bindings (hook-bindings branch)

Added by `mm2hook/modtown.patch` (all additive: the stock scripts don't
see a difference). Checked with `hook_probe` and `traffic_yield`.

- **`aiVehicleSpline:SetSpeedCap(maxSpeed)`**, `:ClearSpeedCap()`,
  `.SpeedCap` (-1 when none). Caps the AI's own speed: after
  `aiGoalRandomDrive::SolveVelocity` (hooked at its call in
  `aiGoalRandomDrive::Update`, 0x56CBF8) the hook redoes its last step
  with the capped speed (`speed` at +0xF4; rail distance +0x14/+0x1C of
  the `aiRailSet` advanced by `dt * speed`, `dt` =
  `datTimeManager::Seconds` 0x5CE820). So the car really brakes on its
  rail: its matrix, its `Speed`, what cars behind it see (they brake and
  queue by their own AI). A cap lasts 4 AI updates unless set again: set
  it every frame while it applies (a mod that stops calling lets go by
  itself; pausing doesn't count down). `hook_probe`: braked at 8 m/s² from
  14.5 to 0 in 1.8 s, then 0.00 m of creep in 2.5 s at cap 0; after
  `ClearSpeedCap` it pulled away at its own acceleration. Only cars driven
  by `aiGoalRandomDrive` (state 0, normal traffic) are capped; a car in
  another state (avoiding the player's car, crashed) ignores it.
  **A capped-to-a-stop car could stay stopped after the cap went** (before
  hook-yield): the AI integrates speed with its rail's accel
  (`aiRailSet` +0x44, normal accel +0x54, target speed +0x4C; at the target
  the accel goes to 0), and in the approach to a junction
  (`SolveVelocity` 0x56D186...) it brakes with -v²/2d, 0 at v = 0, and only
  kicks a stopped car on (speed 2, target `SpeedLimit` 0x56D6A0) once the
  car's react ticks (+0xF2) pass +0xF0. `siren_yield`: a van (sf) and a
  diesel saloon (London) stopped mid-block stood at 0 m/s, state 0, 10 s
  after the cap went, light green. Since hook-yield, on the first update after a
  cap is let go (expired or `ClearSpeedCap`), a car under 0.5 m/s gets
  target = `SpeedLimit`, accel = +0x54 and its ticks past +0xF0
  (`aiVehicleSpline::RestartAfterCap`); the AI's own car-ahead and junction
  branches then take over again.
- **`aiVehicleSpline:PlayAvoidanceHorn()`** → bool and
  **`:PlayAvoidanceReaction(f)`** (the driver's shout): the calls
  `aiGoalAvoidPlayer` makes (`aiAmbientVehicleAudio` at +0x100,
  `PlayAvoidanceHorn` 0x4CFAB0, `PlayAvoidanceReaction` 0x4D00B0). They
  play the car's own loaded horn, so no wave is loaded from Lua (the
  freeze above). Returns false when audio is off, the car has no 3D sound
  slot (only the nearest cars get one) or its last horn is still playing
  (`vehHornAudio::PlayAvoidance`), so calling it every second or so plays
  it about every other time: 1 of 4 calls 0.67 s apart played.
- `aiVehicleSpline.State` (+0xEC: 0 drive, 2 collision, 3 regain rail,
  4 avoid player, 6 crashed; `InAccident` is `State ~= 0`) and `.CurSpeed`
  (+0xF4).
- **`aiVehicleSpline:SetSideOffset(m)`**, `:ClearSideOffset()`,
  `.SideOffset` (hook-yield, DLL b72b84eb): shifts the car sideways along
  its own X row (`m:GetRow(0)`, its right) by `m` metres (clamped to ±4),
  for pulling over. `aiGoalRandomDrive::Update` solves the car's matrix
  (+0xD8) from its rail with `SolvePositionAndOrientation` (0x5686E0) every
  update while it moves (call 0x56CC90) and only once when it stops (call
  0x56CD99, guarded by the "solved stop orientation" flag +0xE8 and a
  player within range); the hook wraps both calls and adds the offset to
  the solved matrix, and clears +0xE8 when a stopped car's offset changed
  so it is solved (and shifted) again. Drawn, collided and what the
  player's car hits all follow the matrix; the AI's rail (and so how
  cars behind queue) doesn't move. Like the cap it lasts 4 AI updates
  unless set again, then goes back to 0 in one step (one more re-solve if
  it was shifted): ease it back to 0 from Lua before letting go, or the
  car jumps back into its lane. Only state-0 traffic. `.SideOffset` is
  what's shown. `siren_yield` London: a car slid 3.38 m off its lane line
  for an offset of 3.50 (the rest is the car's own drift on its rail).
- **Red lights after the cap** (cop-siren-yield, DLL 8481747f; the one before, b72b84eb, is `..\mm2hook-backup\dinput.modtown-pre-copsiren.dll`). How a
  stopped car leaves a junction approach (`aiGoalRandomDrive::SolveVelocity`
  0x56CDF0, disassembled): with `DistanceToIntersection` (0x56A2C0, the
  rail's distance to the end of its road, where cars stop 0.25 m short)
  under the approach distance (`aiRailSet` +0x5C, 25 m, set when the car
  enters a road; +0x34 == 1 skips this) and not yet cleared to enter
  (+0x10 == 0), it asks `OkayToEnterIntersection` (0x56D6F0). That reads
  the road's end (rail +0x3C path, +0x40 side: 1 = the path's +0x118 end,
  else +0x13C): path +0x160 set = always okay, +0x162 set = never; control
  type at path +0x11E / +0x142 (0 stop sign, 1 traffic light, 3 none), for
  a light its index at +0x11C / +0x140 into the end intersection's
  `aiTrafficLightSet` (+0x20; lights at +0x18, count +0x24), okay when that
  light's State (+0x3C) is 3. Light states (`aiTrafficLightSet::Update`
  0x53C4B0): 1 red, 2 amber (the green one near the end of its
  `CycleTime`), 3 green; one light of the set is green for `CycleTime` s
  (6 s in sf), then the next. Not okay, no car ahead: it brakes with
  -v²/2(d - 0.25); stopped (speed ≤ 2) more than 1 m short with its react
  ticks past +0xF0 it is **kicked**: speed 2, approach cut to 5 m, target
  `SpeedLimit`, normal accel. So a car stopped 5-25 m short of a red light
  rolls up, speeding up, until 5 m short, then brakes hard to the line.
  The kick also happens
  under a speed cap (`red_hold`: approach 5 m while the siren held the car,
  the cap kept it still). Since cop-siren-yield the hook holds a car that
  a cap let go of (`RestartAfterCap`) while it is under 0.5 m/s, within
  25 m of a light that isn't green and not cleared to enter: after
  `SolveVelocity` its speed is put back to 0 (the rail step undone) and the
  approach back to 25 m, every update, until the light is green (or 90 s),
  then it gets the restart. **`aiVehicleSpline.SetRedLightHold(bool)`** /
  `GetRedLightHold()` (static) switch it (mod: `trafficRedLightHold`,
  applied by siren.lua); `.HeldForLight` says a car is held now;
  **`:GetJunctionAhead()`** → control type (-1 no path, -2 never okay,
  4 always okay, else the path's type), light state (-1 unless a light),
  distance to the stop line, approach distance, cleared to enter.
  `AIMAP:Path(id):GetIntersection(n).TrafficLightSet.CycleTime` is
  writable (`red_hold` stretches it to keep a light red).
- **`aiVehicleSpline.HornState`** (hook-yield): -1 no horn loaded, 0 no
  3D sound slot (silent: only cars near the listener get one), 1 idle, 2
  playing (`aiAmbientVehicleAudio` +0x100 → `vehHornAudio*` at +0x74; slot
  at +0x04; `vehHornAudio::IsPlaying` 0x4DB1C0). `PlayAvoidance`
  (0x4DB1E0) plays only with a slot and with its timing stopped, which is
  why `PlayAvoidanceHorn` returns false so often; the mod retries for
  `yieldHonkRetry` s and counts horns heard by `HornState` turning 2.
- **`aiPedestrian.Position`** (Vector3 copy of +0x60), **`.Heading`**
  (+0x1C; forward = (sin h, 0, cos h)), **`.State`** (+0x10: 0 normal,
  1 anticipate, 2 avoid, 3 hit). Read-only: `aiPedestrian::Update`
  rebuilds the matrix (+0x3C) from these each frame. **State 3 doesn't say
  who hit it**: AI cop cars set it too (`ped_dodge_cops`: a dozen peds a
  minute hit by chasing cops, 1-5 m from the cop, the player's car 120 m+
  away; `ped_hit_cop`: a cop moved through a ped). The mod's `ped_hit`
  crime used to take any ped turning State 3 within 10 m of the player's
  car's centre (polled every 0.1 s) as the player's: a cop boxing you in
  next to a pavement made it yours (the 3rd star of a London
  `stars_climb`). It now blames the car whose body is nearest the ped the
  frame it turns 3 (ours within `pedHitBodyReach`). **It can turn 3
  before the car touches it**: `ped_hit_car` once saw State 3 with the
  player's car 7.5 m (body) off, closing at 15 m/s, and no other car
  within 10 m; so when no car is within reach the mod waits up to
  `pedHitWait` (0.8 s) for one.
- **`pedAnimationInstance:LookupSequence(name)`** → index or -1, and
  **`:StartSequence(index)`** → bool (false for a bad index; the game's
  `VerifySequence` would `Quitf`), plus `.Frame`. StartSequence is the
  game's own `pedAnimationInstance::Start` (0x57B550): frame 0, next
  sequence from the sequence table, so the game's chains run on. A
  walking ambient ped given `WALK_LDIVE` (or `WALK_RDIVE`; `ANTIC_LDIVE`
  from ANTIC) dives sideways (the sequence's own lateral speed moves it,
  ~2 m), lies down, stands (`STAND`) and walks on: `hook_probe` chain
  19 → 11 → 12 → 0 → 3 (WALK) in about 3.5 s, state stayed 0. Sequence
  names (from `aiPedestrian::Init`): STAND, STAND2, STAND_WALK, WALK,
  WALK_STAND, STAND_ANTIC, ANTIC, ANTIC_WALK, WALK_ANTIC, ANTIC_LDIVE,
  LDIVE, LDIVE_GROUNDL, GROUND_STANDL(2), GROUND_STANDR(2), ANTIC_RDIVE,
  RDIVE, RDIVE_GROUNDR, WALK_RDIVE, WALK_LDIVE, RUN, BACKUP, BACKUP_WALK,
  RUN_WALK. Their own avoid logic (state 1/2, reading the player's car)
  still doesn't see the on-foot player; the mod picks who dives.
- **State end (hook-cleanup).** The per-car state above (speed caps,
  released caps, red-light holds, side offsets) and the police chase
  target / cap live in static maps keyed by object pointer. The hook
  clears them all from a state-end callback (`GameEventDispatcher`
  `RegisterStateEndCallback`, run when the game loop of a level or the
  menu returns, just before Lua's `onStateEnd`), so a car of the next
  level allocated at a freed car's address starts clean.
  `aiVehicleSpline.GetModtownStateCounts()` (static) returns the five
  counts (caps, released, holds, offsets, police entries);
  `ClearModtownState()` clears them now; `SetModtownStateClear(false)`
  turns the state-end clear off (test control; a C++ static, so it
  outlives the Lua state). `state_clear`: 4 caps, 1 released, 4 offsets,
  19 police entries set in Cruise, 0 in Lua's `onStateEnd`, in the menu
  and at the next level's start; the control kept all 28 to the next
  level.
- **`aiPoliceOfficer:SetChaseTarget(pos)`**, `:ClearChaseTarget()`,
  `.HasChaseTarget`: a chasing cop drives to `pos` instead of to the car
  it follows (`FollowedCar` stays; the police force still counts it as
  that car's chaser). The hook's reimplemented `aiPoliceOfficer::Update`
  then measures its distance (`.FollowDistance`, flat; also what
  `ChaseRange` is checked against) to the point, forces FollowPerp (no
  ram/push/block manoeuvres, which steer at the car) and routes with its
  own copy of the game's `FollowPerpetrator` (0x53E410: `aiMap::CalcRoute`
  + `RegisterRoute`, target speed `perp speed + distance - 12.5`, finish
  radius 5 m, "avoid players" off) with the point as the end, facing from
  the cop to it, perp speed 0.
  **A target within ~12.5 m stops the cop**: the route's target speed is
  `distance - 12.5` m/s, so a cop sent to a point 7 m off sat still there
  with no cap holding it (`cops_block`, first version: the blocker stopped
  beside the car's front corner, 7 m short of its spot). To drive a cop to
  a point close by, send it to a point further along the same line
  (`copblock.lua` keeps it at least 20 m and `12.5 + cap + 2` m off, a
  "carrot") and stop it with `SetSpeedCap` (a braking curve to the real
  spot, then 0). The route also ignores the player's car on the way
  ("avoid players" off), so a cop sent past the car has to be steered round
  it (the blocker first aims along a line 4.5 m to the side).
  A cop held at cap 0 (full brake) still gets shoved when you drive into
  it: vpbullet from a standstill hit the blocker after 4.5 m and pushed it
  ~20 m in 3 s in sf; in London it stopped after 9.5 m.
- **`aiPoliceOfficer:SetSpeedCap(maxSpeed)`** (m/s), `:ClearSpeedCap()`,
  `.SpeedCap` (-1 when none): the route's target speed is capped, the
  rubber-banding boost is skipped above the cap, and after `DriveRoute` a
  cop faster than the cap gets throttle 0 and brake `(speed - cap) / 2`
  (0.25..1), or full brake at a cap below 0.5 (holds it still). Only
  while it drives forward (state Forward/Shortcut; backing up out of a jam
  is left alone). Without either override `Update` runs the stock path.
- Both last 4 officer updates unless set again (set them every frame;
  pausing doesn't count down); `Reset` drops them. Kept in a side table,
  not in the class (its size lays out the police array).
- **A chasing cop doesn't steer round traffic in its lane** (oncoming-yield,
  `cop_yield to=wide`): it kept its line 1.2-1.4 m off the centre of a
  truck stopped 0.9 m over at the kerb and rear-ended it at 26 m/s
  (London), and swiped a van driving a one-lane sf street at 17 m/s.
  **Setting the sideways part of its `GetICS().Velocity` every frame does
  move it over** (`siren.lua` steerCops): London 2.6-2.7 m between centres
  as it passed, no contact, 3 runs of 3; its AI steers back towards its
  line meanwhile (a 0.5 m target gap gave 0.31 m, so aim higher). It
  shows as a crab: heading vs travel up to 5.8 deg (avg 2.1) beside the
  truck (cop-steer, `cop_yield to=wide` London on the old DLL).
- **`aiPoliceOfficer:SetSteerOffset(offset, rate)`** (cop-steer),
  `:ClearSteerOffset()`, `.SteerOffset` (applied now), `.SteerLine`, static
  `aiPoliceOfficer.SetSteerLookahead(seconds, min, max)`: the cop's AI
  steers a line `offset` m beside its own (+ = along its X row), eased in
  and out at `rate` m/s; lasts 4 updates like the others. How (from the
  disassembly of `aiVehiclePhysics::Forward` 0x55AF50): the AI steers at
  its route target point (+0x9668, from `SolveRoadTargetPoint`) with
  `steer = clamp(atan2(d.X, -d.Z) * 1.428 * 1.33, -1, 1)` (constants at
  0x5B5AD4 / 0x5B5AD0), stored at +0x9698 and in `vehCarSim` steering
  (+0x1554). After `DriveRoute` the hook recomputes it for a point on the
  offset line. **A chasing cop's target point is usually its route's end,
  95-160 m ahead** (cop_yield London: 157 m), so moving that point sideways
  turned it by under a degree and did nothing (first build: the cop stayed
  1.3 m beside the truck for 4 s with 1.24 m asked, and hit it). So the
  line is the one through the target along the direction it had when the
  steering started (re-anchored after a 15 deg turn), `.SteerLine` is the
  cop's distance from it, and the hook pursues a point on the offset line
  `speed x 0.5` s (6-15 m) ahead; a target under 30 m off is moved sideways
  instead. Left alone outside the Forward state and when `Forward` took its
  braking branch (what it stored doesn't match the formula).
  `.SteerResult` / `.SteerDebug` (diagnostics: 1 applied, 2 not Forward, 3
  braking branch, 4 at the target, 5 measuring; (AI steer, ours, m to the
  target)). Measure the needed move across the yielding car's own heading,
  not the cop's: 40 m back a 2 deg heading error reads 1.4 m (the second
  build steered too little for that reason). **`.SteerLine` jumps when the
  AI's target does** (a near point to the far route end and back: 0.01,
  -7.25, +3.80 m in 0.5 s, cop_yield sf). The eased offset then lags metres
  behind the new line, and the cop yanked to full lock at 20 m/s and spun
  (crab 84 deg). siren.lua passes a rate of 1000 (snap) on such a jump, and
  never clamps the offset back past where the cop is. A target a metre ahead
  with an offset still gives a sharp steer (the aim moves sideways): fixed
  in cop-steer-2 (below; mode 0 keeps it, as the control). **On a bend
  the line can be further off than the hook's ±6 m clamp**: the AI's target
  swaps from a point a few metres ahead to one past the bend and the line
  through it, along the new direction, ran 14.3 m off the cop (cop_yield
  to=curve sf, path 301 side 1). An offset asked to hold the cop there is
  clamped to 6 m, so the cop is pulled 8 m sideways towards the line,
  across the car it is passing. `copSirenSteerHookMax` (cop-yield-fix,
  off by default: no failing control yet) makes siren.lua follow the car
  instead. **Correction (bend-side1):** the 14 m was SteerLine, the cop's
  distance from a line that runs at a slant to the car's lane; the
  offset that was needed was not 14 m. siren.lua asked for "line + the
  move measured at the cop", which on that slant is the wrong number. Ask
  instead for `SteerLineAt(the spot beside the car)`: in the same run
  shape that came out at 1-4 m, inside the clamp (`copSirenSteerAtCar`).
  **`SteerLineAt` works in mode 0 too** (through the last target, along
  the anchor), from the update after the steering starts (1e9 before:
  `SetSteerOffset(0)` only measures, result 5, and anchors it). Two limits
  in mode 0:
  - It is only good while the AI's target is 30 m+ off and further than
    the car (`SteerDebug.z` is that distance at the last apply). With a
    nearer target the anchor swings with it, and a spot beside the car
    read +5.8 m and then -2.3 m half a second later (bend-side1 `-153027`).
  - Under 30 m the hook does not follow the line at all. It aims straight
    at the target moved `offset` along the anchor's right. The target can
    be worked out in Lua: `SteerLineAt` is linear, `(pos - T) . r`, so
    `r` is its change over 1 m in x and in z. Then
    `T = cop - r * SteerLineAt(cop) + a * sqrt(z^2 - SteerLineAt(cop)^2)`,
    with `a = (r.z, -r.x)` and `z = SteerDebug.z`. The offset whose aim
    puts the cop's straight path through a point q is
    `-cross(T - cop, q - cop) / cross(r, q - cop)`
    (`copSirenSteerNearAim`).
- **Past a car it overtook on a bend, a chasing cop cuts the inside of the
  bend** (bend-side0, `cop_yield to=curve_side0_at301`): after the pass it
  is in the oncoming lane and its AI target (27-32 m on, past the kink)
  lies at the inner kerb, which is the oncoming side's kerb, where the
  oncoming cars that yielded to the siren stop (20-40 m past the car, 0.8-1.7
  m over). With them left out of the steering it hit one in 3 of the 4
  controls that had one there. Cars stopped right at the kink stand 12-23 deg across
  the cop's course, so their reach across that course is wider than their
  half width (`copSirenSteerOncomingSkew`). Asked for an offset the cop
  lags it by 0.4-0.8 m there (AI steering into the bend against it), and
  the side probe's straight line hits the outer kerb past the kink (it
  cut a wanted 4.90 m to 4.04 m in -022712). `look()` measures where the
  cop's heading takes it when abreast of such a car, not its distance
  across the car's heading now (past a kink those differ by metres).
- **"CollideSegment: Primitive too large" in `cop_yield to=..._at301`**
  (bend-side0, 2 runs of about 45, one of them a control): three of those
  lines in mm2.log, then no more frames (-012554, KILLED as frozen) or a
  Guru Meditation at `vglBegin+0x45` (-024148); -003610 crashed the same
  way without the lines. (Corrected, crash-hunt:) the old guess here,
  probeSide's level rays at 0.08 m by the waterfront, didn't hold up:
  `water_probe to=rays` cast its 14 025 rays (0.08 / 0.7 m, 8 ways, 9 m,
  every 2.5 m over x -335..-255, z -795..-735) with no such line. What the
  three runs share: a chasing cop shoved your car (waiting on path 301's
  pavement) into the bay, and the lines / the crash came 1-2 s after the
  splash. But putting the car into the bay there 56 times (`water_probe`
  drop, drop_cops, near: a chasing cop put at the kerb above, shove:
  driven off the pavement at 15 m/s) and 825 vertical 1505 m probes over
  the bay (`to=long`, the free camera's probe) gave no line and no crash.
  The trigger is still unknown. (Found, crash-log 2026-12-14: the mod's
  own cop steering, `siren.lua` `probeSide`, cast 115 m level rays when
  a cop was asked to move ~110 m sideways; any probe that long makes the
  game write made-up vertices past the city's vertex array into its
  textures. See "Renderer crash" below.) Also wrong before: the "garbled `Error:`
  line" taken as a sign of memory corruption. Every mm2.log has 3 stack
  bytes pasted into the same lines (99, 187, 256, ~332) in clean runs too:
  a logging quirk, not corruption.
- **`aiPoliceOfficer.SetSteerMode(mode)`** (static, cop-steer-2),
  `GetSteerMode()`, `.SteerPath`: which line `SetSteerOffset` is measured
  from. 0 = the cop-steer one above. 1 = the AI's target line, pursued
  along the line at every distance (no sideways-moved near target) and not
  re-anchored while the target is under 20 m off. **2 = the road's centre
  line** (the C++ default was 2 up to v3; from v4 it is 0, so a script that
  never calls `SetSteerMode` keeps the cop-steer line; the mod sets
  `copSirenSteerLine`): the `aiPath` the cop drives along (tried in turn:
  the one it used last, `CurrentRoadId()`, both out-parameters of
  `aiMap::MapComponent`; each only if the cop is within its half width + 3 m
  and heading within 40 deg of it), its centre vertices as a polyline
  (duplicates dropped), offset with mitred vertex normals (the two pieces'
  normals averaged, scaled 1/cos, at most 3x) and carried on straight past
  the ends (15 m at most, v3). Interpolating `GetSideDirection` between
  vertices instead (v1) let the line drift 2.6 m on a corner; the line is the centre line at the
  distance from it the cop had when the steering started, so it follows the
  road's bends; the pursuit point is the lookahead along the polyline from
  the cop's projection, shifted by that distance + the offset. `SteerLine`
  is the cop's distance from that line; on a new road it's kept (the lane
  distance is re-based), so it doesn't jump when the AI's target swaps.
  `.SteerPath` = that path's id (-1 none). `SteerResult` 6 = applied on the
  road line, 7 = left alone (heading 40 deg+ off its road: turning at a
  junction), 1 = applied on the target line (mode 1, or mode 2 off a road).
  The modes are static: one setting for every cop until changed (siren.lua
  sets `copSirenSteerLine` on its first steer).
- **`cop:SteerLineAt(pos)`** (cop-steer-2): where `pos` is across the cop's
  current steering line, in `SteerLine` units (+ = right of its travel):
  the offset that would drive through it. 1e9 when there is no line.
  siren.lua uses it for the move round a car, because the cop's right
  vector is wrong on a bend. **`.SteerRoad`** (v3, diagnostics): a Vector3
  of (m along the road, + with the vertex order times its travel way; the
  road's length; the lane's distance right of its centre line).
  v2 (1a9935e2) returned `Project`'s tangent with its sign flipped, which
  mirrored the road direction, so mode 2 steered to the wrong side. Fixed
  in v3.
- **`PHYS:CollideMask(from, to, instFlags, excludeFlags)`** (cop-steer):
  `PHYS:Collide` with the instance flags given (`Collide` passes 0x20,
  wheel collision). Parked cars (`giz_pcarNN_l`, flags 0x253 / 0x273) are
  bangers (`INST_BANGER` 2): `steer_probe` sf, 3 of 4 parked cars hit by
  `CollideMask(.., 2, 8)` rays from 6 m (2.9-5.0 m along), none by
  `Collide`; traffic cars (flags 0x2d8) are `INST_VEHICLE` (8). sf lists
  only 26 `pcar` instances in the rooms' `GetInstances` /
  `GetStaticInstances`. A level ray 0.08 m over the ground can hit the
  road itself on a rise (a "kerb" 0.00 m off, 30 m ahead): the probe only
  counts hits with `Normal.y < 0.7`.
- `vehCarSim.Speed` in Lua is **mph** (`GetSpeedMPH`, the `SpeedInMph`
  field), not m/s: the cops' "60-90 m/s" above were mph, 27-40 m/s. Use
  `car:GetICS().Velocity` for m/s. The mod and the autotest now read every
  car speed from the velocity (`carSpeed` / `carForwardSpeed` in the mod,
  `T.carSpeed` in the autotest); until then `maxExitSpeed`, `bustSpeed`
  and the speed of a police car hitting the on-foot player compared mph
  with m/s values: you could only get out below 1.3 m/s, and a cop hit
  you 2.24x as hard as its speed said (it also counted as "fast" from
  1.3 m/s). `exit_speed` checks the exit threshold with real keys.
  (`aiVehicle.Speed`, traffic, is m/s.)
- **Peds dodging (peddodge branch, `ped_dodge*` scenarios):**
  - Stock peds react to the player's car, but not with a dive: driven at
    from 30 m (`ped_dodge_car`, ~20 m/s when they noticed), 3 of 3 went to
    AI State 1 about 21 m out and played **RUN, then BACKUP** (then
    BACKUP_WALK, WALK); none was hit (closest 1.5-3.7 m at ~40 m/s).
  - `StartSequence` from the mod's `onUpdate` works on peds in State 0:
    `WALK_LDIVE`/`WALK_RDIVE` from WALK chain into `xDIVE_GROUNDx`,
    `GROUND_STANDx`, then STAND, about 2.4 s, and the ped walks on by
    itself afterwards. The dive carries it ~4 m (about 2 m sideways and
    2 m along its old heading). `STAND_ANTIC` from STAND reaches ANTIC
    within ~0.1 s; `ANTIC_xDIVE` from there dives the same way (2.2 s to
    STAND). No jumps: over 0.1 s windows a diving ped never went above
    8.7 m/s (`ped_dodge`, sf and London).
  - **A standing ped's AI can override a started sequence at once**: once
    in 5 tries, `StartSequence(STAND_ANTIC)` returned true and the ped
    stayed in STAND (then walked off). The mod retries with a direct dive.
  - The ped's left is `(cos h, 0, -sin h)` (forward `(sin h, 0, cos h)`,
    y up); LDIVE goes that way.
  - Sequence indices are not the CSV order listed in the `pedScriptedPed`
    section (LDIVE_GROUNDL is 11, GROUND_STANDL 12): use `LookupSequence`.
  - `AIMAP.NumPedestrians` was 100 in both sf and London Cruise; one scan
    of all of them (`AIMAP:Pedestrian(i).Position` plus a box test) costs
    about 0.4-0.8 ms.
  - **While one of our dive sequences plays, the stock AI stops watching
    the player's car**: `aiPedestrian::Update` skips its avoid detection
    for the dive/ground/stand-up sequences (not for STAND_ANTIC, ANTIC,
    WALK_ANTIC). `ped_dodge_car to=conflict` (force a dive at 27 m) got
    2 of 6 peds hit that the stock RUN/BACKUP would have saved, which is
    why `pedDodgeCars` is off by default.
  - Peds do get out of the way of chasing cops this way
    (`ped_dodge_cops`, 23 dives in one London run, 0-4 in sf); the stock
    AI ignores AI cop cars entirely.
- **Making a stock ped run (ped-life branch, `ped_run_probe`):**
  - `aiPedestrian::Update` (0x54B9C0) moves the ped every frame along its
    heading (+0x1C) by the current sequence's own speed (a float in the
    sequence table, `[anim+0x1C]+4`, entry `seq * 0x24 + 0xC`), times a
    factor its Avoid logic can change. So the sequence decides the speed
    and the AI (Wander, state 0) keeps steering the heading.
  - `StartSequence(RUN)` on a walking ped (State 0, WALK): it runs on
    along its own way at ~7 m/s (1.6-2.0 m per 0.25 s), round corners, and
    RUN loops until something else starts: 39-57 m in 8 s (sf 3, London 3
    peds). `RUN_WALK` ends it (chains to WALK). Its AI ends it by itself at
    a crossing (back to STAND / STAND2 / WALK while it waits) or when it
    starts avoiding your car. A standing ped given RUN went back to STAND
    within 0.5 s.
  - **`StartSequence(BACKUP)` from Lua stalls**: the ped stayed at frame 0,
    not moving, for the whole 8 s (2 of 2 in sf and London). The stock
    avoid logic must drive its frames itself. Don't use it.
  - So a startled ped can only run the way it already walks; one walking
    towards the danger couldn't be turned round from Lua (heading is
    read-only). Since ped-handoff the hook's `TurnAround` (below) does it
    (`pedStartleTurn`).
- **Handing a scripted ped to the stock ped AI** (ped-life found it
  impossible from Lua; the modtown hook adds it since ped-handoff, DLL
  e651eb2c4b63c127d6aa50e7834be6a6, backup `..\mm2hook-backup\dinput.modtown-pedhandoff-v1.dll`; the one before, 8481747f, is `dinput.modtown-copsiren-v2.dll`). What the game does: `aiMap::AdjustPedestrians`
  (0x539A20) takes the paths of the rooms you left, puts their peds on the
  free list (aiMap +0x88, linked by +0x98, filed in room 0: not drawn) and
  deals free peds onto newly entered paths with `aiPedestrian::Reset(aiPath*,
  side)` (0x54B5C0). Reset, disassembled: path +0xA0/+0xA4, side +0x4/+0x6,
  distance along the sidewalk +0x2C = `frand() * SidewalkSubSectionLength(0,
  n-1, side)` (0x544290), lateral offset +0x24 = `sin(2pi frand) * (half
  the sidewalk's width - 0.5)` (widths at path +0x4C/+0x50 + lane*8, right
  side +0xB0/+0xB4; lane = the side's lane count, path +0x38 / +0x9C),
  section +0xC = `aiPath::Index(dist, lane, side)` (0x547740), direction
  +0x0 (= +0x2) = +-1 at random, heading +0x1C = `aiPath::GetHeading(dist,
  lane, dir)` (0x5473A0), position +0x60 interpolated between
  `SidewalkVertice(sec-1)` and `(sec)` (0x544300), `CalcCurve(sec-1, sec,
  lat)` (0x5504A0; the curve is offset by -lat x the section's X row, path
  +0x108) and `SolvePosition` (0x550BA0, x/z only), a ground probe for y,
  `aiPath::AddPedestrian` (0x5498D0), matrix from the heading, WALK at a
  random frame, `MoveToRoom` to the path's room, `SolveTargetPoint(dir*6 +
  dist)` (0x550400), audio reset. It does not unlink the ped from the list
  it was in (AdjustPedestrians calls `aiMap::RemovePedestrian` 0x539D70
  first); `aiPath::RemovePedestrian` (0x549910) only prints "Can't ID
  Pedestrian" (Displayf) for a ped not in its list.
  - **`aiPedestrian:PlaceOnPath(path, side, pos, facing)`** -> bool: unlinks
    the ped from its path's list or the free list (refuses one in neither,
    a ragdoll, a path side with no sidewalk), calls the game's Reset, then
    overwrites distance (nearest point of that sidewalk to `pos`), lateral
    offset (towards `pos`, clamped as Reset's), direction (the one whose
    heading is nearest `facing`), section, heading, position (y = `pos.y`;
    `Update` re-probes the ground every frame), matrix and target point.
  - Readers: `.PathId` (-1 none), `.Side`, `.Direction`, `.Distance`,
    `.Section`, `.SubState` (+0x14 under State 0: 0 Wander, 1
    PreCrossStreet, 2 WaitCrossStreet, 3 CrossStreet; the jump table at
    0x54BF84), `.ListState` (1 in its path's list, 2 on the free list, 0
    neither).
  - **Model**: `aiPedestrian::Init(name)` loads `pedAnimationInstance::Init
    (name)` (0x57ADB0), which looks the name up in the pedAnimation hash
    table (0x6B4708) and loads it once: every ped of one model shares one
    `pedAnimation`. `pedAnimationInstance.ModelId` and
    `pedScriptedPed.ModelId` give that pointer as a number, so a scripted
    driver and a city ped of the same model compare equal. The outfit is
    `pedAnimationInstance.Variant` (writable since hook-bindings; a city
    ped's is `frand * (count - 1)` at Init). Init also sets the voice
    (woman/man, +0x1A) and the instance's GeomIndex (+0xA = the model's
    hash index) from the model, so the mod picks a ped of the same model
    rather than re-dressing one.
  - What the mod does with it: carjack.lua `carjackHandoff`, PLAN.md
    "Ambient hand-off".
- **Turning a city ped round**: in Wander (0x54CDB0) the ped's distance is
  re-read from its position every frame (`RoadDistance` 0x54EAE0, which
  steps the section +0xC up or down by +0x0), its target is
  `SolveTargetPoint(dir * 6 + dist)` and its heading turns towards it by at
  most 0.15 rad per update (0x5D8158); `SolveRoadSegment` (0x54F1D0) picks
  the next path past the end in its direction. Sections 0 and n are the
  junction connectors (they read the previous path +0xA4, +0x2, +0x6).
  **`aiPedestrian:TurnAround(instant)`** -> bool flips +0x0 / +0x2 and
  re-solves the target (instant: also the heading and matrix at once);
  only for State 0, sub-state 0 (wandering), on its path's list, a section
  1..n-1 and no ragdoll; else false and nothing changes. Its own turn rate
  then brings it round in about 20 updates.
- **Renderer crash that looks like a freeze: switching to
  `Player.FreeCam`** (not the mod's gameplay; our test scripts caused it):
  `c0000005` at `vglBegin+0x45` (0x4A5545) from
  `psdl_draw_buildings_thing` / `sdlPage16Handler::Draw`, reading
  `[edx*4+0x661ac4]` with EDX = the city texture's `BindIndex - 1`, and
  that "BindIndex" is an exact sf.psdl vertex coordinate (0xC4224CB8 =
  -649.2, the z of vertices near (-541, 17, -649); once 0xC3EEE3F5 =
  -477.8, an x). The hook's "Guru Meditation" box keeps the window
  responding, so the runner reported "game frozen?" (see
  `modtown_shot_at_kill.png`); the hook later aborts with "Heap
  OwOrrun".
  - Trigger: `camAICS::MakeActive` (0x520BA0, run by
    `CamView:SetCam(Player.FreeCam)`) probes a segment from y = 1500 down
    to y = -5 at the free camera's *current* x/z (still where it was last
    put). At some spots in sf (e.g. x -509, z -613, the downtown blocks
    39/41, ~880 attributes each) that probe hits `sdlPage16::CollideSegment`'s
    "CollideSegment: Primitive too large, raise maxPolys" case. (Corrected,
    crash-log 2026-12-14:) that error is a symptom of a long probe, not
    the corruption itself (crash A happened once without it, water_probe
    -194952). The texture lookup doesn't return vertex data: the
    `gfxTexture` object itself gets overwritten.
  - **Cause (pinned with debug-register watches, crash-log hook):**
    `sdlPoly::SetFlatTri` / `SetWall` / `SetQuad`... (0x447300..0x447E50),
    called from `sdlPage16::Collect`, append the vertices they make up (a
    wall cut at a height, a flat roof's corners) to the city's own vertex
    array (`sdlPoly::sm_Verts` 0x62B088) at `sdlPoly::sm_Count`
    (0x62B09C), counting `sm_Available` (0x62B080) down without ever
    checking it. `lvlSDL::LoadBinary` allocates the array with only 0x200
    vertices to spare (0x45C0F3, `3n + 0x600` dwords) and
    `lvlSDL::CollideProbe` / `CollidePolyToLevel` reset the count once per
    probe. A long probe gathers a sphere half its length across, so
    Collect runs over page after page, 256 polygons at a time (again
    after "Primitive too large"), and the made-up vertices run past the
    spare ones into the next heap blocks: in sf the city's `gfxTexture`
    objects (textures #300, #301, #309, #310, 458 in all). Their first
    dword, `BindIndex`, then holds a coordinate (-649.199, 38.59...);
    `vglBindTexture` keeps that as the slot and `vglBegin+0x45` (or
    `+0x6a`) faults on the next draw of that texture, often a second
    later when the camera turns to it. The watch caught
    `sdlPoly::SetFlatTri+0xcb/+0x148` and `SetWall+0x47` writing
    -649.199 / 38.59 / 45.59 into textures #300/#301/#309/#310 inside one
    Collect by `sdlPage16::CollideSegment` (run -203510).
  - Repro: `crashlog_probe to=side` (the six 115 m level probes siren.lua
    made at (-375, 65, -510) in water_probe -200712): on the stock v4 hook
    2 of 2 crashed (Guru Meditation at `vglBegin+0x45` from
    `psdl_draw_slivers_thing`, EDX = c4224cbb = -649.2); `to=none` never.
  - Fixed twice: the mod caps that probe (`copSirenSteerProbeReachMax`,
    8 m), and the crash-log hook gives 0x8000 spare vertices and starts
    the made-up ones over before a Collect when half are used
    (`modtownCrashLogHandler`, `mm2hook/modtown.patch`). The hook's Lua
    `sdlPolyCollection:BeginCollect` sets `sm_Count` to 0, i.e. made-up
    vertices would overwrite the city's first ones: don't use it.
  - `render_crash to=unsafe` / `to=nocops_unsafe` (the old way) crashed every
    time in sf (4 of 4 with cops, 2 of 2 without, 2 of 2 with the mod's
    `onUpdate` switched off), always on the switch after the camera had
    sat at that spot. Only switching (never moving the camera): no crash.
    Not writing `Speed`/`RotationSpeed`, or `SetMatrix` only once: still
    crashes. The free camera's per-frame probe (40 m down) is harmless.
    (crash-log:) Lua's `FreeCam:SetMatrix` is the hook's plain
    `camBaseCS::SetMatrix` (a field write), not `camAICS::SetMatrix`
    (0x520AE0): it probes nothing; only the switch (`MakeActive`) does.
  - Fix (autotest `aimFreecam`): park the free camera far outside the
    city (20000, 0, 20000) before `SetCam`, so MakeActive's probe hits
    nothing, then set the wanted matrix. Since then: see `render_crash`
    in `docs/testing.md`. The mod itself never uses FreeCam; if it ever
    does, do the same.
  - All earlier sightings (about 4 of 30 `ped_dodge_cops` runs, the
    lost-e-key `e_hammer _cam` run) came right after the autotest's
    `aimFreecam`; the cops only mattered because they moved the car
    (and so the shot spots) into the bad area.
### Crash dents (dents branch, 2026-12-28)

The mod's `dents.lua` hands the `dent*` values of `config.lua` to the hook's
`vehCarDents`; the hook does the rest (`cardents.cpp`).

- **`vehCarDents`** (statics): `Enabled` (false until the mod sets it),
  `MinStrength`, `DepthPer`, `MaxHit`, `MaxDepth`, `MaxSide`, `Radius`,
  `RadiusPer`, `Crumple`, `Paint`, `Debug` (every hit over 1 m/s in mm2.log);
  `GetHits()` (dents on the car now), `GetTotal()`, `GetStrength()`,
  `GetDepth()`, `GetHitMs()`, `GetMaxHitMs()`, `GetPaintMs()`, `GetBuildMs()`,
  `GetVertices()`, `GetCopies()`.
- `Marks` (scratches per hit), `Piece` (longest edge in the drawn copies, m; 0:
  as made) and `Shade` (how much the dents change the light) came with the
  dents-2 hook; `GetPaintMs()` is since then the longest a frame spent on scratches.
- A stock car's body has some 150 points (doors: none in the middle). The
  copies are cut finer; an edge is cut by its own length alone, so panels
  that share it stay together. Every body and lamp mesh seen was FVF 0x112.
- The car's speed for it is taken in `vehCar::Update`. (It was taken in
  `vehCarModel::Draw`: the dashboard and first-person cameras don't draw the
  car, so no crash seen from there left a dent.)
- **Many hits on one place** share the cap: a stretch is scaled down as a
  whole. Capped point by point, the step behind the crushed part got steeper
  with every hit until panels turned inside out: holes behind the front wheels
  after about 10 hits. With `Debug` every hit logs how many faces look the
  other way: after a chain of 25 crashes 28 of 298 before and 17 after on the
  Mustang.
- The stock hook's own `fxDamage3D` needs a hand-made damaged body. The stock
  cars tried (vpbullet, vpford, vpbug) have none, so `3DDamage=1` does
  nothing for them. Its two bugs (it read the damaged model's packets as the
  body's, and its vertex counter only moved inside the distance test) are
  mended in our patch by reading; no car here can show it.
- The body, decal and light meshes are drawn from copies in plain memory
  (`gfxPacket` with `StartVertex` -1), made at the car's first dent and thrown
  away with the car. The game's `Clone` would take room in the shared vertex
  buffers that only comes back at the end of the level.
- **`vehCarDamage::ApplyImpact`** (0x4CB140; from 0x4CAFE0 when a contact gets
  harder, 0x4CB12C for a new one) gets only the first contact point, a corner
  of the car's box. `Damage` is that contact's impulse, about 0.2 x speed x
  weight at a wall, but it varies three times over between equal crashes.
- **Driving into traffic hardly counts for the game**: 20 m/s into a traffic
  car (about 500 kg) took 5 m/s off and reported an impulse of 437 (a wall:
  4400), `DamageAmount` +0. The dents go by the two cars' speeds there.
- `vehCar::ClearDamage` (repair, `Reset`) takes dents off too. A car left
  behind is another car: it stands there undented.
- `Player.FreeCam` never comes nearer than about 10 m above the ground; close-ups
  need `Player.XCam` (`Target`, `Azimuth`, `Incline`, `Distance`).

### Line of sight and the road network (foot-escape branch)

What `copsight.lua` uses, checked with `sight_probe` and `foot_hide`:

- **`PHYS:Collide(a, b)` works as a sight line.** It hits buildings and
  the ground, not cars (or pedestrians). From the open road in sf
  (`sight_probe`, `FAN` lines) 16 lines of 60 m at head height stopped at
  the building fronts 17-46 m away, and only the ones along the street
  ran clear; 6000 random 20-90 m lines from pavements across sf: 68 %
  blocked, 0.036 ms per line on average (20 984 probes in 215 ms).
- **The `room` argument is only a hint.** `dgPhysManager::Collide`
  (0x468E40) looks the start and end rooms up itself
  (`FindRoomId(pos, hint)`, level vtable +0x1C) when the segment has no
  `SegmentInfo`, so Lua's room 0 is fine for any segment.
- **Keep probes short.** `sdlPage16::CollideSegment` (0x45AE90) gathers
  polygons into a 256-poly stack buffer through `sdlPage16::Collect`
  (0x455830, which itself has two 0xC00-byte stack buffers), and reports
  "Primitive too large, raise maxPolys" when one primitive doesn't fit.
  (Corrected, crash-log:) what corrupts memory is not that case but the
  made-up vertices a long probe adds past the city's vertex array (see
  "Renderer crash" above); the error just goes with long probes. The mod probes sight lines in pieces of at
  most `sightProbeStep` (10 m). No such error and no crash in: 6000 city-
  wide lines (`sight_probe to=lines`), 400 90-m lines at the spot that
  crashed the free camera (-509, -613), ~22 000 vertical 20 m ground
  probes over the whole city (`to=scan20`).
- **Ped ground snap** (`teleport-crash` branch; corrects the
  "teleporting the ped ~1.8 km crashes" note that was here). It isn't the
  distance: it's *where* the ped is snapped to the ground.
  `pedScriptedPed::SetPosition` (hook, `pedscripted.cpp`) builds its
  ground probe by hand: `lvlSegment segment; segment.IsVertical = true;
  StartPos = pos + 5 up; EndPos = pos - 10 down`, never calling
  `lvlSegment::Set` (0x469F90), so `InvLength` stays 0 (and the flag word
  at +0 is stack garbage). The game uses `InvLength` as the probe's size:
  `lvlSDL::CollideProbe` (0x45BBB0, reached through `dgPhysManager::Collide`
  0x468E40 and the level bound) gathers polygons inside a sphere around
  the segment's midpoint with radius `0.51 / InvLength` (constants at
  0x5B18F0, 0x5B0364), so the ped's 15 m probe becomes a sphere of
  **infinite radius**: `sdlPage16::CollideSegment` /
  `Collect` (0x45AE90 / 0x455830) collect every polygon of the start room,
  the end room and up to 10 flagged neighbours, 256 at a time. Where one
  city primitive has more polygons than that it overflows (the "Primitive
  too large, raise maxPolys" case of the free-camera crash above) and the
  renderer crashes a moment later: Guru Meditation at `vglBegin+0x45` or
  `+0x6a` from `psdl_draw_buildings_thing`. `lvlSegment::Set` would give
  `InvLength = 1 / 15` (radius 7.65 m). The hook's own
  `lvlInstance::ComputeShadowMatrix` and Lua's `PHYS:Collide` call `Set`
  and are fine. The ped's stale `m_CurrentRoom` is only a hint
  (`FindRoomId` checks it, its neighbours, then probes the whole city).
  - So the ped crashes the game whenever its snap runs in such a room,
    however it got there. Found in sf: the paved apron around (-427, 28.5,
    1120), north waterfront (the one `sight_probe` moved the ped to).
    `foot_teleport` (sf, the hook's snap, i.e. before the fix or
    `_hooksnap`): `placePed` there from the open road (`far`) crashed 4
    of 4 (and `sight_probe` 3 of 3 last round); moving the *car* there
    and getting out with E (`car`, no ped teleport) 3 of 3;
    `ped:SetPosition` straight from the test (`raw`) 1 of 1; placing the
    ped 40 m south of it, at the city's edge (z 1080), crashed too; 10 m
    along the open road (`short`) never. A single 1600 m vertical
    `PHYS:Collide` there (`probe`, no ped move) crashes the same way
    (1 of 1); 15, 24 and 32 m probes there (`probe_short`, `probe24`,
    `probe32`, the lengths the mod uses) don't. `raw_nosnap`
    (`SnapToGround = false`, then `SetPosition`): no crash, the ped
    stands on the apron (screenshot).
  - Fix (Lua, `main.lua` "Ground snap", config `ownGroundSnap`): with the
    modtown hook the mod turns `SnapToGround` off on every ped it uses
    (turning it *off* only places the body; turning it *on* re-applies the
    position, i.e. probes at once) and snaps the feet itself
    (`setPedPos`: `PHYS:Collide` from 5 m above to 10 m below, keep the
    height where there's no ground, as the hook did), after every walk
    step and wherever it placed the ped (getting out, respawn, dives,
    pushes out of cars, landing a jump). With it, at the apron: `far` 3
    of 3, `car` 3 of 3, `raw` 1 of 1 passed, the ped standing on the
    apron in the shots; `sight_probe` (default and `nofan`, which
    crashed) passes. Stairs and kerbs work as before (`foot_hide` sf
    climbs the stairs to the raised lot; `onfoot_jump` lands -0.07 m from
    take-off height, as before). On the
    stock hook (no `SnapToGround`) nothing can be done from Lua: the
    hook's walk calls the bad snap itself.
  - Fixed in the hook (`hook-snapfix` branch, `mm2hook/modtown.patch`,
    DLL MD5 213518b494ef54ee4290bf122044a1d7): `SetPosition` now calls
    `segment.Set(start, end, 0, nullptr)` (then `IsVertical = true` as
    before). It was the only place in the hook building an `lvlSegment`
    without `Set` (`ComputeShadowMatrix` and `PHYS:Collide` already call
    it). Control on the old DLL (d834d9b6...): `foot_teleport` sf
    `far_hooksnap`, `raw_hooksnap`, `car_hooksnap` crashed 3 of 3
    (Guru Meditation at `vglBegin+0x6a` from `psdl_draw_buildings_thing`).
    New DLL: the same three and `respawn_many to=6_hooksnap` pass
    (`RESULT ok still running`, `6 of 6 respawns good`), the ped standing
    on the apron in the shots, snapped by the hook alone.
  - **`ownGroundSnap` A/B on the snapfix DLL (2026-12-08): no
    difference, now off by default.** Same runs with the default (then
    on) and `cfg=ownGroundSnap:false`, sf and London: `foot_ground`
    (real keys: run up an sf 36% hill, path 106, walk down it, over the
    kerb onto the sloped pavement, up it and back down the kerb; London:
    a 33% tunnel ramp) feet 0.00 m off the ground under them in every
    frame (1710-1726 frames sf, 871-874 London) either way, and the shots
    show the feet on the road, the kerb and the pavement alike;
    `onfoot_jump` landed -0.06 / -0.07 m from take-off height either way;
    `onfoot`, `onfoot_traffic` pass either way; `respawn_busted` puts ped
    and car at the same spots ((-643.8, -776.6) sf, (129.3, 546.6)
    London, 0.00 m above the ground). So the workaround only matters on
    modtown builds before the snapfix: `ownGroundSnap = false` now, the
    code stays for those (`ownGroundSnap = true`).
  - Other bad rooms: unknown. They can't be searched for from Lua without
    crashing (every probe big enough to show it crashes). The respawn
    spots (sidewalks near the anchors) don't seem to be in one:
    `respawn_many to=6_hooksnap` (the old snap, respawns alternating next
    to the apron, at (-516, 1077), and at the city's anchors) passed.
    So this explains the `sight_probe` crash; whether it was also the
    "renderer crash mostly around a bust respawn" isn't shown.
- **Distance to the road network**: the outermost lane line of every
  `AIMAP` path side (`GetLaneVertex(s, lanes - 1, side)`, the centre line
  for a side without lanes) in a 40 m grid: 4132 segments in sf, built in
  40 ms the first time it's needed. `sight_probe` scans the city every
  20 m for open ground 25 m+ from any lane at road height: sf 2187
  points, London 1871; the biggest places are the waterfront aprons and
  plazas in sf (grey, paved) and parks (London's south-west park, sf's
  park at (-1287, 1000)).
- **Cops drive off the road after you.** A chasing cop given a target off
  the road network (`SetChaseTarget`) leaves the road and drives across
  grass and paving to it (London park, `foot_hide`: the cop was 10-12 m
  from any lane, 15 m behind the running ped). Parks and plazas don't
  stop them by themselves. In sf they also drove down a short flight of
  stairs (place #12, (-607, 660)) and onto the waterfront lots. A probe-
  based "a car can't follow" check (`sight_probe to=barriers`: a step up
  over 0.5 m, or sight lines 1.2 m to each side blocked at 0.6 m) is not
  reliable: 4 of its 5 sf "gaps narrower than a car" were a building wall
  the ped stopped at too (`foot_hide to=alt1..3`: `RESULT FAIL stuck`),
  while the cop drove round. What did hold a cop up in sf: the raised
  lot at (-527, 900) reached by stairs from (-517, 949); the chasing cop
  stopped ~40 m off the road, ~60 m short, and stayed there. (That was the
  cop being wedged off the road on its way to the ped, see "Why chasing
  cops get stuck" below, not the lot holding it up: it had never seen the
  ped. With re-routing on (foot-chase branch) the cop gets to the lot,
  sees the ped and busts it: the lot never hid you.)
- **Why chasing cops get stuck (foot-chase branch, per-cop `HIDE` lines
  with the vehicle state and where each sight line hit).** The route to a
  `SetChaseTarget` point follows the road network to somewhere near it and
  then runs straight at the point, so from far off it cuts across whatever
  is in between: in sf a cop sent to a point 5-7 m from a lane (by the
  stairs at (-517, 949), and at (-1269, 582)) left the road 130-160 m out,
  drove down off it and stayed wedged there for the rest of the run, 20-40
  m from any lane, backing up (vehicle state 2) and driving into the same
  wall. Re-sending such a cop (CancelPursuit + a fresh ChaseVehicle) did
  not free it (3 re-sends, same spot). What does work: while a cop is over
  `sightRouteNear` (60 m) from its target, send it to the road point
  nearest the target instead (counting a height difference 3x, so not the
  road on the level above or below); after that change the same sf spots
  had the cop on the road and seeing the ped within 2-30 s. A cop wedged
  even so is dropped from the chase after one re-send (cool-down), so
  another one is recruited.
- **A cop behind your parked car is stuck too.** The route ignores the
  player's car ("avoid players" off) and so does the stuck cop: in
  `foot_hide city=london` the car is staged on the outer lane ~29 m from
  the ped, and the first cop sat pressed against it ~50 m from the ped for
  10-40 s, round a bend, its sight line blocked 2-4 m from its eye by the
  building on the inside of the curve (hit normal horizontal). Earlier
  logs read that as a cop stuck "in a pocket".
- **Sight lines over a crest hit the ground**: in sf a cop 25-40 m away on
  the road above the ped's spot had its line end in the road surface 9-16
  m out (hit normal y = 1.0, 1.3-2.2 m below its eye). Correct by the
  probe; just worth knowing when a close cop "doesn't see" you.
- **Some places can't be reached by the cops' routes**: sf's park at
  (-1287, 1000) is entered from a road by the map's west edge (-1446,
  1033); cops sent there (`SetChaseTarget`) drove away, 349 -> 626 m, and
  none came within 230 m in 60 s.
- **AI paths aren't all at ground level, and cops drive the odd ones
  (foot-chase-2, play-test 28).** sf path 388 (one lane, 7 vertices over
  ~600 m) runs (-264, 14.9, 22) -> (-176.8, 18.2, -19.8) -> (-153.4, 9.8,
  -32.1): over the Ferry Building sculpture at y 18, above its pool (y 5).
  A flat distance to the nearest lane read 0-14 m in most of the pool;
  `copsight.roadDistance` now skips lanes more than `roadDistanceLevel`
  (6 m) above or below the point (pool 22-40 m, `pt28_probe`). Searching
  cops still follow path 388 along the pool's rim (y 8-10) and roll down
  into its edge.
  (foot-chase-3: correction.) Logged search points showed what put them in
  the pool: not path 388 itself but the straight last leg of a route to a
  point across it. `copsight.nearestRoad` weighted height x3 and still
  picked the raised road west of the pool (y 15, 21 m off) as the road
  "nearest" a ped in it (y 5); cops re-routed or sent to the road's edge
  there, or to a search point across the rim, drove over the grass and
  dropped into the basin. **An AI cop car in the pool basin can't get out**:
  it sat 11-13 m from the ped for 40-70 s, seeing him (pt28_hide
  to=2_pool / 3_pool). Fixed in the mod by `roadPointLevel`,
  `sightSearchAvoidDeep`, `copFootOffRoadBack` (PLAN.md, "Foot chase 3").
  (cop-unstick: correction.) "Can't get out" isn't the whole story: a cop
  put where one had sat ((-197.3, 6.7, -41.0), `cop_unstick`) rolled down
  into the water and drove across the pool and out at its east end, and
  then sat at the foot of the grass slope under path 388's end, around
  (-157, 5.5, -26), for the rest of the minute, 40-45 m from a ped on the
  plaza road, backing and turning within ~8 m (4 of 6 runs; in the other
  two it went round in the pool itself, at (-187, -42) and (-178, -27); the
  control `cfg=copUnstick:false` never came nearer than 40 m). There
  `copsight.roadDistance` reads 0-9 m (path 388's end, (-153.4, 9.8,
  -32.1), is 4 m above: within roadDistanceLevel), so the cop counts as "on
  the road", and copsight's re-routes send it to road points 19-90 m off
  that it never reaches (no wedge-drop either: it moves just enough). The
  plaza and the pool are on the same level; the slope and the sculpture
  hide that spot from most of the plaza. The mod now moves such a cop
  (copunstick.lua, below).
- **Moving a chasing cop to a spot of your choice: `aiPoliceOfficer:Reset`
  with its reset spot swapped** (cop-unstick). `cop.Car.CarSim.ResetPosition
  = spot; .ResetRotation = r` (r: turn about Y, 0 faces -Z, so
  `math.atan(-fx, -fz)` faces (fx, fz)), `cop:Reset()`, then put both back.
  The hook's `aiPoliceOfficer::Reset` unregisters it from the police force,
  stops the siren, sets Idle, resets the car (`aiVehiclePhysics::Reset`:
  physics and all, no sweep) and registers a route from `GetResetPos()`.
  The car stood 0.1 m from the spot every time (6 moves), and a fresh
  `ChaseVehicle` straight after put it back in the chase (InPursuit, siren,
  it drove to the ped). Putting the reset spot back afterwards keeps the
  respawn's `cop:Reset()` sending it to its post. The tests plant a cop
  the same way.
- **What the player sees**: `Player.CamView.CurrentCamera:GetMatrix()` is
  the camera in use on foot too (the mod's orbit camera): row 3 its
  position, -row 2 its facing (checked against the screenshots: a cop 169
  / 177 deg off it wasn't in the shot, one at 2 deg was). Sight lines from
  it (copsight.lineClear) to a car's middle and roof alone said "blocked"
  for a cop whose light bar showed between the sf sculpture's legs:
  copunstick probes nine points of the car and counts any car in the cone
  within 25 m as seen.
- **`mm2.log` can be cut short when the game quits** (pt28_foot_dodge runs,
  foot-chase-2): a run's last mod lines (here "hit by police ...", seen as
  "Health 79" in a screenshot) were missing; `modtown_autotest.log` is
  flushed per line. Count events from the autotest log (or the
  screenshots), not from a missing `mm2.log` line.

- Not done: making the on-foot ped an `aiMap` player (the ped and car AI
  read many fields of the player's `vehCar`/`vehCarSim`), and steering
  peds (their heading is recomputed from their sidewalk target each frame;
  `AvoidObstacle` also moves them between paths, too risky to call blind).

### Carjacking (carjack branch)

What `carjack.lua` and the mod's carjack use, checked with `carjack_*`:

- **Stopped traffic is easy to find and to keep stopped.** `amb.Speed`
  (m/s) is 0.00 for a car its AI stopped at a red light or in a queue
  (sf: 1 s+ stopped cars turned up within ~2 s of looking, every run).
  `reactions.speedOf(i, amb)` is the speed to judge by (a car held back by
  the lag replay is slower than its AI). **`SetSpeedCap(0)` stops a car
  at once**, not along a curve: the hook sets the AI's speed to the cap
  and takes back that frame's excess rail distance (`ApplySpeedCap`), so
  from 10+ m/s it stops dead in one frame (a visible jolt; the mod only
  caps cars that are already slow, the tests use it as "stopped on
  demand"). Set it every frame: it lasts 4 AI updates.
- **A second `pedScriptedPed` mid-game is fine** (the driver): `Init`,
  `SnapToGround = false` before it's ever placed, `Variant`, then
  `SetMatrix`/`SetPosition` + our own short ground probe, `Update` every
  frame. `PlayAnimation("STAND_ANTIC")` from STAND chains into ANTIC in
  place; a later `TravelTo` switches to RUN/WALK (it restarts the
  animation when the current sequence differs). With the hook's snap off,
  `TravelTo` keeps the ped at its height, so re-snap after each `Update`
  (as the player's walk does).
- **`aiPoliceOfficer:SetSpeedCap(0)` holds a patrolling cop too**
  (`carjack_cop`, sf: the cop stayed 12 m from the car for the ~4 s the
  test held it). The bust rule then applies as usual: a cop 12 m from you
  in a stopped car busts you ~2 s later.
- **There's no API for traffic drivers**: the AI cars have no driver
  object or seat; the "driver" is a fresh scripted ped. Door side is
  `carjackDriverSide`, not read from the model (checked against which
  side traffic keeps to: see "Where a carjacked driver runs" below).

### Where a carjacked driver runs (driver-flee branch)

What `carjack.lua`'s kerb flee and `carjack_flee` rely on:

- **The pavements are in the AI map.** `aiPath:GetSidewalkCount(side)` and
  `:GetSidewalkVertex(section, 0, side)` give the line the city's own peds
  walk on, one vertex per path section (the hook reads them from the lane
  vertex array, after the lanes). The mod grids sidewalk 0 of every path
  side in 20 m cells the first time a driver needs it: sf 3059 segments,
  London 4116, 36-43 ms (once per level, at the first carjack). A
  pavement ends at its path's ends (junctions); the next one is found from
  the grid (an end vertex of another line within 22 m).
- **`pedScriptedPed:TravelTo` steers a scripted ped anywhere**: aimed 2 m
  ahead along the wanted direction every frame (as the old flee did), it
  follows a polyline of waypoints at ~5.5 m/s running, ~1.6 m/s walking
  (from the `FLEE` lines). **Correction (foot-cops): the run depends on the
  model**: `pedmodel_man` 7.1 m/s, `pedmodel_woman` 5.6 m/s, the on-foot
  player included (it's one of the two at random). There is no speed
  setting: for another speed, let `Update()` move him, then put him at the
  old position plus a part of that step (`footcop.lua`, `step`); the
  animation keeps its pace. He turns in an arc, so the step isn't quite
  along the direction asked for: check it against walls itself.
  Stock `aiPedestrian`s still can't be steered.
- **Going through all traffic from Lua costs about 1 ms** (`AIMAP:Vehicle(i)`
  and `GetMatrix` for each): fine once a frame, not four times. A list of
  the near ones, refreshed a slice a frame, made it 0.3 ms in all
  (`footcop.lua`, `scanTraffic`).
- **`pedmodel_man` has 48 outfits, none a uniform** (`fcop_outfits`): 10 is a
  blue jacket, white shirt, dark tie and navy trousers.
- **`aiPath:IsPosOnRoad(pos, margin)`** returns two values: a code and a
  signed offset. Seen: 1 on the roadway, 2 on the pavement, 3 off the
  path (the offset matched our own lateral offset for codes 1 and 2). On
  sf path 60 (a one-way street) it returned 3 with an offset of about
  -105 m for points on its own pavement 4-7 m from the centre line, so
  `carjack_flee` judges "on the road" from the path geometry itself
  (`aiPath:GetSideDirection`, lane and sidewalk vertices) and logs the
  game's code only for comparison.
- **Which side traffic keeps to** (`carjack_flee`, every traffic car on a
  road with lanes both ways, its right side against the way to the centre
  line): sf 40 right / 0 left, London 0 right / 12 left. So the driver's
  seat is on the left in sf (US) and on the right in London (UK), the
  side facing the centre line on a two-way road: `carjackDriverSide`
  (sf -1, London 1) was right. Single jacks don't show it, since many of
  the stopped cars are on one-way streets (sf path 60, London 62/76/77),
  where either side can face the kerb. The stock traffic models have no
  visible driver or steering wheel to check in a screenshot.
- **Traffic prediction for a crossing**: `amb.Speed` along the car's
  facing (`-row 2`), cops' and the player's `GetICS().Velocity`, each car
  a segment +-2.3 m along its heading; straight-line extrapolation, so a
  car turning at a junction is predicted wrongly.
- Nearby peds react through `peddodge.startle` (the same `StartSequence`
  dives and braces); `peddodge.update` isn't called while you're at the
  door (main's carjack pause returns early), so `carjack.update` runs the
  startle queue itself.

### Stealing police cars (cop-steal branch)

What `main.lua` "stealing police cars" relies on, checked with
`copsteal_*` (sf and London, modtown hook, Lua only: no hook change was
needed):

- **The police model is a player car.** `cop.Car.CarDamage.Name` is
  `vpcop` in both sf and London (London's has its own paint), and the
  stock data has full player tuning for it (`tune/vehicle/vpcop.vehcarsim`,
  cameras, dash, in `mm2core.ar`), so `Player:ReInit("vpcop")` (with the
  audio fix) gives a drivable police car with the light bar. Real UP /
  LEFT / release drive, turn and coast it like any car (`cs_drive`,
  `cs_turn`). `datAssetManager.Exists("tune/vehicle", name, "vehcarsim")`
  sees files in the archives.
- **The cop's own car can't be handed over** (one player car), so the
  player car is rebuilt in its place and the cop's car is moved out of the
  world: `ICS:SetMatrix` to a spot far outside the city (20000, 0, 20000)
  plus `Level:MoveToRoom(inst, 0)`. With no player within 250 m the
  officer's `Update` never declares it to physics, so it stays exactly
  there (0.0 m drift in every run); its AI is Idle (`PoliceState` 0) after
  `CancelPursuit`.
- **Taking a cop off duty from Lua is enough**; nothing in the game fights
  it: `CancelPursuit()` (unregisters it from the police force, stops its
  siren, `PoliceState` Idle, vehicle state Stop), `ChasePlayers = false`
  and `ChaseOpponents = false` (else `DetectPerpetrator` may start a chase
  on its own), and skip it in every mod loop over the police. Watched every
  frame for 9-15 s while wanted with cops chasing: never `InPursuit`, no
  chasers registered on its car, no chase target, no speed cap. Backup
  cops registered on its car are called off (they follow that car).
- **`aiPoliceOfficer:Reset()` puts a hidden cop back** at its spawn
  (`CarSim.ResetPosition`), on duty, with its room right (`copsteal_stopped`
  after a busted respawn).
- **The game's own police don't chase a player in a police car** for
  traffic offences: `IsPerpBreakingTheLaw` is false for a perp whose
  `CarDamage.Name` is a police model (`IsPerpACop`), unless it already has
  chasers. The mod's wanted level sends cops with `ChaseVehicle` itself, so
  stars work the same in a stolen police car.
- **The game's own police chase at 0 stars** (play-fixes-4): with
  `ChasePlayers` on, `DetectPerpetrator` starts a chase (`ChaseVehicle`)
  on a player within 75 m in a cop's forward half who is off the road,
  speeding (limit + 5 m/s) or going the wrong way / reversing at 10 mph+
  (`IsPerpBreakingTheLaw`). Nothing in the game ends it while you stay
  within its `ChaseRange` (250 m): it rams, then sits beside you, siren on
  (`pt24_cop_chase` control: 40 s+, play-test 24: 3+ minutes). The mod
  calls such a chase off after `stockChaseEnd` at 0 stars; a `CancelPursuit`
  then leaves the cop standing where it was (`PoliceState` 0).
- **Cops that never had physics can stand inside the city.** A cop is
  only simulated while a player is within 250 m; before that it stands
  where its spawn data put it. London cop #19 (261, -0.1, -123) stands on
  a lawn by a building with its centre 0.1 m *below* the lawn (wheels out
  of sight, `cs_before`). A car put there was moved on the very next frame
  to (211, 0.6, -118), 50 m off, with no velocity, and fell through the
  map (lifting it 0.6 m above the lawn and filing it under the cop's room
  didn't help; no "out of the world" warning, so not the hook's
  `OutOfMapFix`): the collision pushing it out of something.
  **Root cause (copcar-polish):** not the sunk cop but the car switch.
  Physics collides a car with the city along the way it moved since its
  last physics update (swept). `ReInit` leaves the new car near where the
  old one was set up and `ICS:SetMatrix` only writes the matrix, so the
  first physics frame sweeps from there to the cop's spot; a one-sided city
  wall crossed on the way pushes the car out of its front face. Rays from
  London #19's spot found a wall 47 m off with normal (-0.99, 0, 0.11);
  the car landed just past it, pushed along that normal. Re-placing the car
  a few metres away only moved it when that path crossed a wall.
  Fix: before `SetMatrix`, set `CarSim.ResetPosition` to the target, call
  `vehCar:Reset()` (puts the car and its physics there, no sweep), restore
  `ResetPosition`, then `SetMatrix` for the heading (`placeRebuiltCar`,
  `switchResetPhysics`). With it London #19 stays 0.1 m from where it
  stood, sf #1 0.5 m; without it (`copsteal_stopped to=noreset`) they are
  thrown 50 m / 35 m as before. The eject-to-kerb fallback
  (`copStealEject*`) stays as a safety net.
- A speed check from Lua: `cop.Car:GetICS().Velocity` (m/s);
  `cop.Car.CarSim.Size` is the body box (full sizes) for "within reach".

### Car chases and escapes (escape-tuning branch)

- **A speed cap tied to your speed fixes the gap.** `SetSpeedCap(your
  speed + margin)` every frame: the chasing AI drives at the cap whenever
  the road lets it, and slows when you slow, so while you keep driving the
  gap only changes by the margin (times seconds). With +6/+8 m/s within
  60 m the nearest cop sat 4-10 m behind a car doing 25-28 m/s
  (`stars_run` 5 stars, CHASE lines); with 0 beyond 60 m it never fell
  back. Cops catch up only while the speed-relative cap is off: your car
  slow or not driven (braking curve / ram cap) and the moments after a
  crash.
- **"Not pressing throttle or reverse" isn't sitting still at speed.**
  The old bust rule counted a car coasting at 19-20 m/s with no key held as
  still, so the bust timer ran with a cop alongside (`stars_run`, the
  autopilot lets go of UP between corners). Now a car at `bustCoastSpeed`
  (12 m/s)+ is never still.
- **A car-chasing cop can be sent to a point too.** With `carSight` the
  cops that can't see your car get `SetChaseTarget(last known position /
  search point)` every frame (copsight.lua, as on foot) and drive there
  (`unseenTargeted` in `copSteerStats`); once one sees you again the target
  is no longer set and lapses after a few frames, and the game's own
  chase follows the car again. In sf a car below a crest is "unseen" from a
  cop 30 m away on the other side (the sight line ends in the road), as
  noted above for peds; the HUD said "The cops are searching" there in a
  play session.

- **The AI map as a road graph** (`chase.lua`, the `stars_run`
  autopilot). `AIMAP.NumIntersections` / `AIMAP:Intersection(i)` (`.ID`,
  `.Center`) and, per path, `path:GetIntersection(0)` / `(1)`: every one
  of sf's 428 paths has both (214 intersections). The centre line
  (`GetCenterVertex`) runs from the stop line at one end to the other;
  every path but one (sf 428 of 428, London 609 of 610: 328
  intersections) lists its vertices from `GetIntersection(1)`'s end to
  `GetIntersection(0)`'s (check by distance, don't assume). `path.Width`
  is the whole road (6-30 m seen; London has long 6 m ones). Ends of
  two paths at an intersection can be 2-80 m apart; a straight line
  between them can cut through a corner building, so the autopilot goes
  by the intersection's `Center` when they're over 12 m apart.
- **`vehCarSim:OnGround()`** (number, 0 in the air) tells a car in the air
  without a ground probe; `stars_run` uses it for the "rose more than its
  take-off speed explains" launch check.
  It is also 0 for a car sliding on its roof (London, 4.8 s "in the air"),
  so a jump needs a second check (stunts branch): **a car in the air falls
  at 19.2-19.3 m/s2, twice real gravity** (vertical `GetICS().Velocity` at
  take-off and just before touching down, 30-odd flights in both cities);
  on its roof the same sum gives 1.2, tipped or hung up in a crash 0-14. (`stars_run`'s RISE check still
  reckons with 9.81, so it allows too much, not too little.) Air times of
  the player's car off the steepest streets: 0.5-0.8 s at 20 m/s, 0.8-1.8 s
  at 35-40 m/s; a kerb or a junction's edge 0.05-0.3 s.
- **Damage given with `CarDamage:AddDamage` looks like a crash** to anything
  that watches `DamageAmount` for steps: a cop's shot (copguns.lua) is a step
  of 2 % of `MaxDamage` with no jolt (0.0-0.4 m/s that frame). stunts.lua
  takes `copguns.state().car` off its sum. wanted.lua's `checkCrash` does not:
  a shot that hits while you drive at a cop car within `crashReach` is logged
  as `crash into cop #0 .. jolt 0.1 m/s, damage +3438` and counts as "Rammed a
  cop!" (seen at 4 stars in `stunts to=shots`, with the shots made quick).
- **The game resets a stuck car in the water by itself**: driven into
  sf's bay off the waterfront apron at (-72, -330) (y -1.9), the player's
  car stood still ~4 s and then jumped 278-292 m to a road at (-343, 25,
  -290) in one frame, keeping its damage. `stars_run` counts that as the
  game's reset (stopped 1 s+ before the jump), not a teleport.
  **Correction (play-fixes):** that road is not "a road near the water"
  but the car's reset spot, `vehCarSim.ResetPosition` (+ `ResetRotation`,
  a turn about Y; 0 faces -Z): the game sets it once, where Cruise starts
  you (sf (-345.9, 26.9, -285.3), logged by `water_reset`). The water
  reset is mm2hook's `EscapeDeepWater` -> `mmPlayer::Reset` ->
  `vehCarSim::Reset` (0x4CBA70: matrix = rotate(Y, ResetRotation) at
  ResetPosition). **`Player:ReInit` sets ResetPosition to (0, 0, 0)**
  (read back right after the mod's busted respawn), so after any rebuild
  (respawn, stolen or bought car) the water put the car at the world
  origin, a gravel lot where idle traffic cars stand. The setter
  `SetResetPos` (0x4CC830) adds the centre of gravity, the getter
  subtracts it: write and read back the same value. The mod now sets the
  spot itself (world.lua, "a car in deep water").
- **The HUD's message lines have two positions.** `mmHUD:SetMessage(text,
  secs, position)` stores `position` at +0xA20; `mmHUD::Update`
  (0x42DBC0) puts both lines (+0x824 / +0x878 heights) mid-screen when it
  is non-zero, at the bottom when 0, every frame, and nothing else resets
  it. The game's water message ("Sleep with the fishes!") uses a non-zero
  position; the mod's lines use 0, but `SetMessage2` (line 2: the stars,
  the job line) doesn't touch +0xA20, so after the water the stars stayed
  mid-screen until the mod's next line-1 message. Any `SetMessage(.., 0)`
  (even `""` with 0 s: no timer, line 1 blank) puts them back.
  **(play-fixes-5) Timing and the pier:** "Sleep with the fishes!" shows
  from the dip to ~3 s after it (`pf5_water_hud` shots a second apart: up
  at +1, +2 and +3 s, gone at +4 s); the game resets the car ~4.9 s after
  the dip only if its origin is still under the level, so a car that
  rocks back onto the pier's lip is never reset and the old reset-only fix
  never ran (play-test 25 bug 2). The mod now times every dip of the car
  (in it or on foot beside it) and puts the lines back `waterHudMsgTime`
  (4 s) on. The position at +0xA20 still can't be read from Lua. The room
  under a point at the pier's end depends on the hint given to
  `FindRoomId` (the unflagged pier room or the bay, 397); the mod's exit
  check asks with hint -1 and takes the highest water level among the
  spot, the probes round it and the car.
- **(play-fixes-5) The hook's water handler takes the camera, on foot
  too.** When the dip ends dry, `mmSingleRoamHandler::EscapeDeepWater`
  (hook source, ~4.9 s after the dip) clears the splash state and calls
  `CamView:SetCam(player->GetCurrentCameraPtr())`: the car's camera, even
  while the mod's XCam is up for the ped. The mod read that as the
  change-view key and went first person (`pf5_water_hud to=foot`: the real
  camera 0.25 m from the ped at eye height, the ped gone from the shots).
  Within `waterCamKeepTime` of a dip it now just takes XCam back.
  `Player.CamView.CurrentCamera == Player.XCam` is false even while XCam
  is up (a fresh wrapper each read); use `CamView:IsCurrentCamera(cam)`.
- **Cars crest sf's hills without "launching"**: at 30-36 m/s the car
  leaves the road at crests, but it climbs no higher than the speed it
  left with explains (vy^2 / 2g); the old `stars_run` check, 2.5 m above
  the ground below, failed there because the ground falls away under the
  car. Upward speed off the car's own heading (a ram) or extra climb in
  the air is what a launch looks like.

### London chases and per-city tuning (london-escape branch)

- **"No escape above 1 star in London" was partly the test, not London.**
  `stars_run` raised the stars mid-run with the autopilot's own crimes
  (`ped_hit`, `cop_ram`, `traffic_hit`) and the long-chase star: a run
  started at 2 stars was at 4-5 stars by the end (3 of 3 runs). With the
  stars pinned (`_pin`, `maxWanted`) a straight-on 2-star London run lost
  the cops by sight in 68 s on master's tuning.
- **Round a corner, the cop that follows sees you again.** With the
  autopilot turning at junctions (`_turn`) the line of sight broke 11 times
  in a London 2-star run, but each time a cop saw the car again within
  0.2-2.3 s: the one that came round the corner 17-56 m behind (sight range
  120-130 m; `copsight: spotted by cop #9 at 56 m (unseen 1.5 s ...)` in
  `mm2.log`) looks straight down the next road. In sf the autopilot's car
  stayed unseen up to 13-20 s (hills, curves).
- **`carSpotRange`** (copsight, in a car, per star): once sight is lost
  (`everSeen` and not seen now) every cop has to come within this range to
  spot you again; while seen, `carSightRange` still holds. London only
  (60-70 m at 2-4 stars). A sighting in range at 76 m after a turn then
  stayed lost (London 4 stars, LOST THEM in 34 s).
- **Per-city config** (`citytune.lua`, `cityTuning[level]` in config.lua):
  the values are swapped in at every game state begin (main.lua
  `onStateBegin`, by `Level.Name`, falling back to `MMSTATE.CityName`) and
  the previous city's values put back first. Tests that change a config
  value after the level loaded keep it for that level.
- **Respawn anchors in London**: the AI map's intersections can be on Tube
  platforms (y -13: (-298, 271), (610, -900), (744, 319)); `sidewalkSpot`'s
  top-surface check moves the spot to the street above, so an anchor there
  still works, but the anchors in config.lua are the street-level pavement
  spots themselves. One candidate, (651, 102), resolved to the cobbled
  Thames embankment walk (an AI-map road with a lane there, beside the
  river railing): replaced.

### Driving traffic cars: kerbs and cameras (traffic-feel branch)

- **Traffic cars hit kerbs like a wall because their collision bound sits
  too low for the player car's suspension.** `bound/<car>_BOUND.bnd` is
  the player car's bound once it is rebuilt as that car (ambient traffic
  doesn't use it: see below).
  Measured from the archives (bound bottom above the wheels' contact
  patch, wheels from `geometry/<car>_WHLn.mtx`): vpbullet 0.37 m (the
  template whose suspension the generated tuning copies), taxi 0.04 m,
  ultrasport 0.16, compact / cooper 0.23, minivan / euro 0.24; stock cars
  with low bottoms (vpcop 0.19) have a raised front edge (0.39). On the
  template's suspension the body sags ~0.1 m (wheel centres sit 0.10-0.12 m
  higher in the body than the model's pivots), so the taxi drags its
  bound on the road and its flat bottom edge meets a 0.15 m sf kerb face.
  `kerb_hit` (sf, 0.15 m kerb, speeds 10/20/30 m/s at 15/30/45 degrees,
  each against a control along the road): with the stock bounds the taxi
  never got onto the pavement (0 of 9; kept 37 % of the control's speed at
  10 m/s 45 degrees, 14 % 0.6 s later; on average 73 %), compact and cooper
  missed 1 of 9 at 30 m/s; vpbullet 9 of 9. With every traffic bound's
  lower vertices lifted to the template's clearance (0.37 m above the
  wheels; `tools/make-traffic-tuning.ps1` writes `modsound\`): taxi,
  compact, cooper, sedan 9 of 9 at 98-101 % of the control, the bus 8 of 9
  (a glancing 10 m/s / 15 degree try ended 0.3 m past the line, as before).
- ~~`modsound\` overrides the bound for AI traffic too.~~ Wrong
  (hook-cleanup, `traffic_bound`): ambient traffic never reads
  `bound/<car>_BOUND.bnd`. `aiVehicleInstance::GetBound` (0x552F40)
  returns `aiVehicleData`+0xB8, a `phBoundBox` that
  `aiVehicleManager::AddVehicleDataEntry` (0x553FA0) builds from the AI
  data's own size; only `vehCarModel::InitBound` (0x4CDA20, a `vehCar`
  built from that basename: the player car after `ReInit`) loads the
  `.bnd` (through `phBoundGeometry::Load`, 0x4857AB, call at 0x4CDAD9).
  Measured: every traffic model's `Instance:GetBound(0)` differs from its
  lifted file by 0.09-0.23 m (e.g. sf taxi bottom 0.17 vs the file's
  0.33) and is the same in Cruise and Blitz; the player car rebuilt as
  va_sedans_s (sf) / va_compact_s (London) matches its file to 0.00 m.
  Ambient cars that get knocked about ride on their AI data's springs
  (`aiVehicleData` `Spring`, `Limit`, `WheelRadius`); checked with
  `traffic_hit` shots (below).
- **Cameras.** The change-view key (C) cycles NearCam -> PovCam -> FarCam
  in a car (DashCam isn't in the cycle; `cam_view`). Each loads
  `tune/camera/<car>_near.camTrackCS`, `<car>.camPovCS`,
  `<car>_far.camTrackCS` at `ReInit`; copied unchanged from vpbullet, the
  bus's NearCam sat 5.4 m behind its centre, inside a body that reaches
  7.35 m back (`cv_va_bus_f_0_NearCam`: only the wheels and the roof's edge
  showed). The generator now places them from each car's bound (see the
  script); the stock vpbus / vpddbus cameras were the yardstick.
  `camTrackCS.Offset` is (0, height, distance behind the car's origin);
  `TrackTo` the point looked at; `MinDist` / `MaxDist` how far it trails.

### Car jobs: showing a target on the HUD (car-jobs branch)

Tested with `job_probe` (sf) and `car_job`:

- **`mmHudMap:RegisterOpponents` freezes Cruise as soon as the map is
  shown.** The hook's own `mmHudMapFeatureHandler::DrawOpponents` (it
  replaces the game's) reads `AIMAP->Opponent(i)->GetCar()` for every
  registered icon in single player, and Cruise has no opponents: one icon
  registered (an `OppIconInfoContainer(1)`), `Map:SetMapMode(1)`, and the
  game hung (log silent, killed). Without the registration the same
  `SetMapMode(1)` / `(2)` works.
- **Draw your own map icons from `onRenderHudmap`.** The hook calls the
  Lua global `onRenderHudmap` (the modsystem forwards it to every mod's
  `M.onRenderHudmap`) from its `DrawPlayer`, i.e. while the map draws,
  after the player's icon; there `Player.HUD.Map:DrawIcon(colour, matrix)`
  draws a map triangle (the hook redirects `DrawIcon` to its outlined
  version: raised 15 m, scaled by `IconScale`, pointing along the
  matrix's -Z) in colour `HudmapIconColors[colour]` (the table at
  0x5C4740, below; 3 is green, not yellow as first noted). Called every drawn frame while the map is on, never
  while it's off.
- Map modes (`Map:GetCurrentMapMode()` / `SetMapMode`): 0 off (the test
  bed's profile starts with it off), 1 a small map in the bottom right
  corner, 2 the lower half of the screen. `Map.Size` reads (0, 0) and
  `Position` (1, 1) whatever the mode.
- `Player.HUD.Arrow:SetInterest(Vector3)` (the race HUD's 3D arrow) takes
  the point without an error in Cruise, but nothing is drawn.
- ImGui (`onRenderPersistentUi`, `onRenderUi`): a counter in the autotest
  mod stayed at 0 for both in Cruise (as noted under HUD text above: only
  with the F10 overlay open). No overlay text is possible without it.
- **HUD line 1 wraps.** A `SetMessage` text over ~42 characters (800 x 600)
  wraps onto a second row, over the HUD's second line ("Order: bring a
  double-decker to the probe ($800)" did). Keep line-1 and line-2 texts
  under ~40 characters.
- The camera's facing for "ahead / left" texts:
  `Player.CamView.CurrentCamera:GetMatrix()` works for the car cameras and
  the on-foot orbit camera (row 2 points backwards). Since more-jobs the
  texts use the car's own matrix (`Player.Car.Instance:GetMatrix()`) while
  you drive (`carJobDirFromCar`): with the camera looking back or a free
  camera the camera-based word was wrong (`job_probe` turns a free camera
  90 degrees right and checks the word stays "ahead"). On foot,
  `CurrentCamera:GetMatrix()` faces the ped's heading (the mod's
  `heading`; updateCamera sets `Azimuth` every frame) within 0.02 s of the
  ped stopping: measured 0 degrees off after in-place turns, a walk and a
  running turn (foot_route_word, foot-polish). So the play-fixes-3 guess
  that "the camera swings behind the ped for a second after a turn" and
  that this changed the route word standing still was wrong for what the
  code reads; the changes in play-test 23 p26 / p27 were the guidance's
  2 s hold catching up with a turn made before you stopped, and line 2
  taking turns between the getaway offer and the car order. Since
  foot-polish the route word and "ahead / left" on foot read the ped's
  heading directly anyway (`H.footFwd`, `jobRouteFootHeading`): no
  dependence on the camera (free camera, look-back). The ped's body
  didn't turn while you steer standing still (only `TravelTo` turns it;
  `ff_turn` with `footTurnBody` off: 158 degrees off the heading after a
  1 s turn); since foot-feel the mod sets its matrix to the heading each
  frame it turns standing (`ped:SetMatrix(lookAt)`, 0.0 degrees off), the
  STAND animation plays on.
- Writing `CarDamage.DamageAmount` sticks and counts for the game: 60 % set
  to 10 % reads 10 % a second later, and a car taken past `MaxDamage` and
  back below it in the same frame still drives (12.5 m/s after 2 s of UP; a
  real wreck 3.5) (`gta_money to=probe`).
- `Input:PrintIODev()` prints every key the game uses to `mm2.log`, one
  block per device (`CONFIG: mmiKEYBOARD`). Free in a car: Left Shift, O and
  others; X is "Prev. Checkpoint" (does nothing in Cruise), Y is chat, V the
  thrill camera.
- `Player.Car.Instance:GetMatrix()` has its origin on the ground, not in the
  car's middle: something drawn at y -0.2 is under the road.
- Damage: `Player.Car.CarDamage.DamageAmount` / `.MaxDamage`;
  `CarDamage:AddDamage(x)` adds damage the game's way (used by the test).
  **The units are huge**: vpbullet's `MaxDamage` is 343750, `MedDamage`
  (engine smoke from here) 287500 (garage_shop): use the fraction, never
  the raw amount, for prices.
- **Car damage and repair (garage-shop)**: the hook binds
  `vehCar:ClearDamage()` (game 0x42C450), `vehCarDamage:ClearDamage()`
  (0x4CAE80), `vehCarDamage:Reset()` (0x4CAE60) and
  `vehCarModel:ClearDamage()`; `DamageAmount`, `MedDamage`, `MaxDamage`,
  `Enabled`, `ImpactThreshold`, `RegenerateRate` are read/write variables.
  `vehCar::ClearDamage` resets the damage node and calls
  `vehCarModel::ClearDamage` (the hook's handler at its call site 0x42C464),
  which resets the breakables (lights, parts), the wheels, the texel
  (painted-on) damage, the 3D mesh damage and the MM1-style damage, and
  turns the electrics back on. So `Player.Car:ClearDamage()` is the whole
  repair: `DamageAmount` 0 at once and the engine smoke stops (shop.lua;
  shots `gs_repair_hint` / `gs_repaired`). The 3D dents are only made by
  real impacts (`ApplyImpact`), not by `AddDamage`, so the test shows the
  smoke, not dents.
- **Paint**: `vehCarModel.Variant` (or `Instance:SetVariant(n)`) repaints a
  car at once (garage_shop respray: teal -> blue -> red on vpbullet). The
  number of paints of a stock player car is `VehicleList:GetVehicleInfo(
  basename).Colors`, the paint names joined by `|` ("Yellow|Blue|Silver|Red"
  for vpbug; vpbullet has 5); traffic models aren't in that list (shop.lua
  only repaints when it knows the count: a variant past the model's shaders
  is likely to crash). `.Description` is the game's name ("Ford Mustang
  GT", "Aston Martin DB7 Vantage").
- **Keeping a value for the game session:** a mod's `M.serialize()` is
  called when its Lua is unloaded (every level end reloads all Lua) and
  `M.deserialize(data)` when it's loaded again; with the default
  `info.serializationMode` ("temporary") the hook keeps the JSON in memory
  (`PersistentDataStore`) for the game's lifetime. The job total uses it
  (from reading `modsystem.lua` / `modserializer.lua`). Checked across a
  level change in game since save-progress: `save_progress to=write` ends
  the level with `Game:BeDone()`, and the reloaded mod's `deserialize` got
  the career back (persist.lua prefers its file, the carried copy is the
  fallback).
- **Files from Lua (save-progress):** the hook's Lua state has the
  standard `io` and `os` libraries (`io.open`, `os.remove`, `os.rename`,
  `os.getenv`, `os.date`) and `lfs` (LuaFileSystem: `lfs.currentdir()`,
  `lfs.mkdir`, `lfs.attributes`, used by the hook's own
  `modserializer.lua`). Relative paths are the game's working folder, the
  folder of midtown2.exe when started from it (the autotest's log and the
  test flags already live there). `os.rename` won't replace an existing
  file on Windows: remove the target first. Opening a file in a folder
  that doesn't exist returns nil and an error string (no crash; the
  `save_corrupt` scenario). The hook can also write a mod's `serialize()`
  data to a file itself: `M.info.serializationMode = "file"`
  (`players\scriptdata\<mod>`) or `"playerfile"` (per player profile), as
  JSON, but only when the Lua unloads (a level end), so a payout before a
  crash or Alt-F4 would be lost, and it replaces the in-memory store the job
  totals use: persist.lua writes its own text file instead.
- **Long vertical `PHYS:Collide` probes crash sf again.** The first
  `jobs.lua` took each garage's height from a 300 m probe (y 200 to -100).
  One garage at level start was fine, but `job_spots` (about 60 of them,
  one per sampled intersection) crashed sf three runs in a row ("Guru
  Meditation", right after the scan; London was fine), whether a free
  camera or the car was moved afterwards. Without the probe (the kerb
  finder's AI-map points carry the height; a 9 m probe at the kerb) the
  same scan and all eight placements ran. Same family as the 100 m+ probe
  crash under "Ped ground snap": keep probes short.

### More jobs: random numbers, passengers, map colours (more-jobs branch)

- **`math.random` is seeded, but only with `os.time()`.** The hook's own
  `lua/main.lua` calls `math.randomseed(os.time())` in `init()`, i.e. at
  every Lua (re)load (each level). The hook's Lua is 5.3 with 64-bit
  integers and `math.random` on the C runtime's `rand()` (`lmathlib.c`,
  `l_rand` = `rand`): an LCG whose state the hook DLL's CRT shares with any
  other C code on that thread, and whose first outputs for seeds a few
  seconds apart are correlated. In practice the car-jobs runs' first
  orders did differ between sessions (sf: two-seater, sedan, compact,
  sedan, compact, van, taxi, taxi in 8 runs; two runs 61 s apart both
  started with a taxi), so picks did not repeat one fixed sequence, but
  `jobs.lua` now uses its own 64-bit LCG (Lua 5.3 integer arithmetic wraps)
  seeded per level from `os.time()`, `os.clock()` and a fresh table's
  address (`carJobSeed` fixes it for tests; the seed is logged and in
  `jobs.state().seed`). It doesn't touch the global generator, so test
  scenarios that seed `math.random` for repeatability are unaffected.
- **A passenger is a hidden `pedScriptedPed`.** There is no way to seat a
  ped in a car from Lua; `taxi.lua` walks a scripted ped (`TravelTo` 2 m
  ahead each frame, `Update`, the hook's ground snap) to a point
  `taxiDoorGap` beside the car, then moves it to a far-off spot under the
  map (as carjack.lua puts drivers away), and puts it back at the kerb-side
  door at the drop-off. A standing ped is `Stop()` + `Update()` each frame;
  `SetMatrix(faceMatrix(...))` turns it to the taxi.
- **Kerb spots from the AI map** (main.lua's respawn finder,
  `H.kerbSpot(anchor, avoid, minDist)`) serve as fare and drop-off spots:
  the nearest pavement segment to any point, on the top surface, away from
  junctions. One search is a few ms; the taxi does one per offer and up to
  `taxiDestTries` per drop-off.
- **Map icon colours** (`Map:DrawIcon(i, m)`, the hook's
  `HudmapIconColors`, ARGB words read from midtown2.exe at 0x5C4740):
  0 black, 1 red (the hook's police default), 2 blue (taxi), 3 green
  (garage; an earlier note said yellow: the job-types `dj_map` shot shows
  it green beside the orange cargo icon), 4 red, 5 yellow, 6 orange
  (cargo), 7 purple (the hook's opponent default), 8 cyan (getaway),
  9 pink. (Yellow is also the player's own arrow, which shows
  the car, not you on foot. gta-home: black the garages, purple home.)
- **Road graph distances** (job-types, `roads.lua`): the chase
  autopilot's graph (paths with two `GetIntersection` ends as edges, their
  `GetCenterVertex` polylines as lengths) with Dijkstra between the points
  projected onto their nearest paths. sf: 1886 m by road for 1416 m
  straight (x1.33), London 799 / 643 m (x1.24); one search scans every
  path segment to place the points, a few ms. One-way streets aren't told
  apart (corrected in job-routes: they are, see "One-way streets" below). A random point in the bay snaps to the nearest pavement,
  which in sf is often the Golden Gate bridge: drop-offs skip spots more
  than `jobDestSnapMax` from their point.
- **`jobs.update` doesn't run during a busted / wasted respawn** (main.lua
  returns early while `respawn` is set, and a bust clears the wanted level
  and starts the respawn in one go): a job that must see the bust gets it
  from `jobs.respawning(kind)`, called each frame of the respawn.
- **Test teleports far across the map**: `PHYS:Collide` finds no ground
  under a spot whose rooms aren't around yet, so a car put on the Golden
  Gate bridge from 1.4 km away dropped into the bay; placing it a second
  time 0.4 s later (`taxijobs.lua` driveTick) puts it on the deck.
- **HUD line length**: a hot order's line ("Hot big SUV: backstreet 1230 m
  behind right") can pass the ~40 characters where line 2 wraps; rare (long
  label + long name + two-word direction). (job-routes: every job line is
  cut to `jobLineMax`, dropping the label first.)

### Route guidance and one-way streets (job-routes branch)

- **One-way streets are in the AI map.** Traffic on a path's side 1 lanes
  drives along the centre line's vertex order (`GetCenterVertex(0)` to
  `(n - 1)`), traffic on side 0 against it: `route_probe` matched every
  traffic car it saw to its nearest lane line by geometry (within 1.5 m,
  heading within 30 degrees of it) in sf (83 cars, 44 of them on one-way
  paths) and London (51, 27 one-way), none the other way. Two-way paths'
  side 0 lies left of the vertex order in sf and right of it in London
  (driving on the right / left), so the rule is the same in both cities. A
  path with lanes on one side only is one-way: sf 166 of 428 paths (157
  side 1 only, 9 side 0 only), London 322 of 610 (all side 1). Many are
  the two carriageways of a divided road, each its own path (4 lanes from
  7.5 m off its centre line, 30 m wide), the rest one-lane streets (lane
  0 on the centre line). `roads.lua` routes and pays by this
  (`roadOneWay`).
- **`aiVehicle.CurrentRoadId` crashed the game on stock hooks and modtown
  hooks before cop-steer-2 v4**: every game `CurrentRoadId`
  (`aiVehicleSpline` 0x551BF0 = `mov eax,[ecx+4Ch]; movsx eax,word
  [eax+0Ah]`, `aiVehiclePlayer` 0x53F6F0 (+0x10), `aiCableCar` 0x541870
  (+0x84), `aiSubway` 0x543D30 (+0x98), `aiVehiclePhysics` 0x567C50 (one
  of 32 road pointers at +0x26C, index at +0x2EC)) reads the road's id
  through its road pointer with no NULL check, and the Lua binding's
  virtual call goes straight to it (game objects carry the game's
  vtables). With a NULL road it's an access violation pcall can't catch:
  `AIMAP:Vehicle(0)` one second into Cruise (a Guru Meditation, sf and
  London), and a 3-star chase in sf (`Exception c0000005 at EIP=0x00551bf3`,
  EAX 0, through siren.lua's kerbOffset). **From v4 the modtown hook
  returns -1** for a vehicle with no road (`aiVehicle::SafeRoadId`: it looks
  at the object's real vtable slot 18 and does the read itself for these
  code shapes; `aiVehicleSpline` / `aiVehiclePhysics::CurrentRoadId` in the
  hook's C++ are checked too). `CurrentLane` never dereferences (a field,
  or -1 for `aiVehiclePhysics`). Lua must treat -1 as "no road"
  (`AIMAP:Path(-1)` is nil: `aiMap::Path` checks its bounds). Test:
  `road_id_guard`.
- **A route needs one search per destination**: a backwards Dijkstra from
  the destination (binary heap, sf 214 / London 328 junctions) takes 1-3 ms
  and gives every junction's distance and next step, so any position is
  routed by placing it on its road (a 40 m grid of centre-line segments:
  0.2-0.3 ms) and following the steps: 0.4-0.5 ms per guide in `job_route`.
- **Turns from the AI map**: each path's direction leaving each end
  (its first ~12 m of centre line) gives the change of heading at a
  junction; intersections with two paths are bends of one road. Junction
  centres can be 15-80 m from the paths' ends (the crossing).
- The HUD map draws icons in colour 5 yellow like the player's own arrow:
  the next-turn icon uses 9 (pink).

### How the game picks traffic models (player-traffic branch)

From the disassembly (`midtown2.map` names) and runs of `player_traffic`:

- **The models are fixed when the level loads.** `aiMap::Init` (0x534FC0)
  makes the whole pool of ambient cars (300 in both cities in Cruise; the
  log line "AIMAP.Init: Read in the ambient vehicle names.") and, for each,
  draws `frand()` and walks a table of `aiAmbientTypeData` { Name[32],
  SpawnChance, flag }: the first entry with `r < SpawnChance` (the chances
  are cumulative, the last should be 1.0; an `r` past every entry makes no
  car) names the model, then `aiVehicleAmbient::Init(name, id)` (0x551380,
  call at 0x5356EC). The table is the race data's own (`aiMap`+0x1C,
  count at +0xA4, entries at +0xA8) when it has one, else the city's
  (`aiCityData` at `aiMap`+0x20: count +0x10, entries +0x14; Lua
  `AIMAP.CityData:GetAmbientType(i)` shows this one only). The files:
  `city/<city>.aimap`, section `[Ambient Types/Density]` (a count, then
  "<model> <cumulative chance> <flag>"), and `race/<city>/<race>.aimap`
  with the same section. **London's Cruise reads
  `race/london/roam.aimap`**, which has no `va_cab_l` (so London's
  traffic never has black cabs, as config.lua noted) and puts
  va_compact_s at 31 %; sf's `roam.aimap` has no table, so sf uses
  `city/sf.aimap`. The draw is the same every run (the census is
  identical run to run). **Which races use which table**
  (traffic-polish): of every `race/<city>/*.aimap` in the archives only
  London's `roam.aimap` / `roam.aimap_p` have a table, so every Blitz,
  Circuit, Checkpoint and Crash Course race in both cities, and sf's
  Cruise, use the city's (`player_traffic mode=blitz` logged
  `AIMAP.RaceData.NumAmbientTypes` 0). `aiRaceData::aiRaceData`
  (0x554C40) reads its file line by line and compares each line with
  every section header (`[AmbientLaneChanges]`, `[CopChaseDistance]`,
  `[Ambient Types/Density]`, `[GoodWeatherPedName / BadWeatherPedName]`,
  `[Exceptions]`, `[Police]`, `[Opponent]`, `[Hookmen]`), so a section can
  go anywhere and a missing one keeps its default: appending a table to
  sf's `roam.aimap` gives Cruise its own table and leaves the races on the
  stock city one. (`roam.aimap_p` is the same file with one more cop in
  London, an extra cop line in sf; the `_p` one is presumably the
  Professional setting; the generator patches both alike.) Lua runs only after the level has loaded
  (`BeginPhase` -> `MM2Lua::Initialize` after the game's own
  `BeginPhase`), so neither the table nor the choice can be changed from
  Lua; writing `SpawnChance` afterwards changes nothing.
- **Building a car** (`aiVehicleAmbient::Init` -> `aiVehicleSpline::Init`
  -> `aiVehicleInstance::aiVehicleInstance` 0x551D90):
  `aiVehicleManager::AddVehicleDataEntry(name)` (0x553FA0, 32 entries at
  most, **unchecked**: the slot array `vehicleDatas[32]` of 0xBC bytes is
  followed by the count at +0x1798, and the function writes slot `count`
  without comparing it with 32, so a 33rd model would overwrite the count
  and what follows; it is the only caller's (`aiVehicleInstance` ctor,
  i.e. ambient traffic) and the manager is rebuilt by every `aiMap::Init`,
  so the limit is 32 different ambient models per level; police and
  opponents are `vehCar`s and use none) loads `tune/vehicle/<name>.aiVehicleData` (missing: "No file for
  '%s' for vehicle data", remembered as failed) and the wheel pivots
  `geometry/<name>_WHL0`-`WHL5.mtx`, and builds the box everything else
  sees from its `Size` and `CG`. Then the instance reads
  `geometry/<name>.pkg` **in a fixed order** (`lvlInstance::AddGeom`):
  BODY, SHADOW, HLIGHT, TLIGHT, SLIGHT0, SLIGHT1 (optional), WHL0-WHL3
  (flag 4, required), break0-3, headlight0-1, WHL4-5, break0 (optional;
  breakables are drawn at their `_BREAK<n>.mtx` pivot, fixed to the body:
  the generator renames vppanoz's FNDR0-1 front fenders, which have no
  slot, to BREAK0-1 so the traffic Panoz doesn't show bare front wheels),
  then the hook adds blight, plighton, plightoff, tslight0-1. The package
  is read in sequence: an optional part that isn't next is skipped, but a
  required one that isn't next stops the game. And it needs a
  `bound/<name>_BOUND.bnd` file (dialog "Object vpmustang99_amb needs a
  bound called vpmustang99_amb_bound"; the box from the AI data is still
  what traffic collides with, see "Driving traffic cars" above).
- **Player cars as traffic.** A stock player car (`vp*`) has the geometry
  and wheel pivots but no AI data, and its package has RLIGHT (reverse
  light) and often BLIGHT (brake light) between TLIGHT and WHL0: used
  as-is, `vpmustang99_WHL0: Required object totally missing`
  (`lvlInstance::GetGeomSet` + 0x4C2, DebugBreak). The package format
  ("PKG3", then "FILE", a name-length byte, the name with its NUL, a
  uint32 size, the data) makes a fixed copy easy:
  `tools/make-player-traffic.ps1` writes `<car>_amb.pkg` without RLIGHT
  and with BLIGHT moved to the end (the hook's brake-light slot), copies
  of the `.mtx` pivots and the bound under the `_amb` name, an
  aiVehicleData from the bound (Size, CG) and a stock sedan's springs and
  mass scaled by footprint, and the aimaps with the copies added. Its own
  name keeps the player's car (`vpbug`) untouched. The copies take the
  package's paints (`Instance.Variant` random over all of them) and the
  same index is the player car's paint, so a stolen one keeps its colour.
  The package's `shaders` entry: uint32 paint count (+128 when colours
  are bytes, as in every vp car), uint32 shaders per paint, then the
  paints' shaders in order, each a length-prefixed name then 16 bytes
  (byte colours and a float shininess; 68 with float colours). The
  reward paints are each car's last (`tune/<car>.info` Colors: vpcoop
  Spoon! `vpcoop_rwd`, vpcab Bathtub Floral `vpcab_rwd`, vpdb7 Scorcher
  `vpdb7_rwd`, vpauditt Big Kitty `vpauditt_tiger`, vpbullet Classic Chrome
  `vpbulletshiny`), so the generator cuts the copy's `shaders` to the
  paints before them (count and size rewritten) and traffic draws only
  those: no data elsewhere limits the paints, `Variant` ranges over the
  package's count. Traffic has no reverse light at all: no stock `va_*`
  package has RLIGHT (or BLIGHT) and the ambient instance reads no such
  part, so the copies match stock traffic; a stolen copy becomes the
  player car with its RLIGHT. `Instance:GetName()` is `vpbug_amb_BODY`; the mod
  strips `_amb` to rebuild the player car as `vpbug`.
- Cost (`player_traffic` and its control, same spot): sf 57.6 fps either
  way; London 52.8 vs 53.7 fps; the game's heap before the game loop 29.3
  vs 28.8 MB (sf), the process's private memory at most 364 vs 316 MB
  (the on-runs also stole a car); level load 5.8 vs 5.0 s (sf), 5.1 vs
  5.2 s (London). No crash in either city with 7 extra models.
### HUD lines and the HUD map (play-fixes-2)

- **The game centres each HUD line with its trailing spaces.** A line
  padded with k spaces is drawn k/2 spaces further left (`hud_map
  to=probe`, 800 x 600: "Lose the cops, then drop-off" + 12 spaces spans
  x 88-578 instead of ~155-645). Both `SetMessage` and `SetMessage2`;
  Latin-1 non-breaking spaces (0xA0) are drawn as blanks the same way. A
  space is ~11 px wide at 800 x 600, a letter ~17.5 (`*` and capitals ~20).
- **The small HUD map (mode 1)** covers x ~622-780, y ~448-588 at 800 x 600:
  both message lines (y ~500 and ~548) run under it from about the 22nd
  character of a centred line. **Mode 2** fills the lower half of the
  screen, both lines on top of it. `Map:GetCurrentMapMode()` reads the
  mode the player picked with the game's key, any time.
- `SetMessage(text, secs, 1)` (position 1) puts both lines mid-screen (y
  ~140 and ~235), clear of either map; any later `SetMessage(.., 0)` puts
  them back (see "The HUD's message lines have two positions").
- hudline.lua uses this: with the small map a line of up to
  `hudMapLineMax` (30) characters gets (`length - hudMapClearChars`) x
  `hudMapSpaceRatio` (23, 1.65) trailing spaces; a longer line-1 message, and every message with the big
  map, goes mid-screen.
- **`SetMapMode` out of mode 2 leaves the lower half stale.** After
  `SetMapMode(2)`, `SetMapMode(1)` or `(0)` (`GetCurrentMapMode` reads the
  new mode) the 3D view stayed the upper half: the lower half kept the big
  map and every HUD line drawn since, the small map drawn over it
  (`hud_map` -022901, shot `hm_off_again`). Not seen with 0 -> 1 -> 2. The
  player's map key wasn't tried; tests should leave the big map last.
### Still, wedged cars and resets (chase-fixes branch, play-test 26)

- **Physics speed says nothing about a car wedged against a wall.** Nose
  against a wall with UP held, `GetICS().Velocity` read 3-5 m/s (the
  wheels spin, smoke) while the car crept ~2 m in 20 s (`pt26_wall_spin`,
  sf (65, 61) and London (184, 174)). Only the position over time tells
  that it goes nowhere: `chasefix.lua` samples it every 0.1 s and calls the
  car still when it is under 1 m from every spot of the last 2 s.
- **The game's own chase can sit 16-18 m from a stopped car.** With the
  car nose-in at the sf wall the chasing cop (FollowPerpetrator, braking
  cap to 10 m) stopped 15-16 m off and stayed there; its sight line to the
  car's roof was then cut ~1 m from its eye (`hitAt 1.1`), so copsight
  called it unseen and, within `sightSearchRadius` of the last known
  position, "searched" at once and drove off to a search point at up to
  38 m/s. `SetChaseTarget` to a point 3 m beyond the car brings a cop in
  to ~10-12 m in 2-7 s (the ~12.5 m stop short of a target, above).
- **The game's water reset is a jump of the car.** `world.lua` already
  counts it (`carWaterStats().resets`); the car appears on the reset spot
  in one frame (here 50 m), so a jump over 20 m in one frame is a usable
  sign of any reset the game makes (the mod's own teleports jump too).

- **A chasing cop drives through the player's parked car in its way**
  (play-fixes-8, `pf8_shove`): sent to the ped on foot (SetChaseTarget),
  a cop put 15 m behind the empty car in its line at 10 m/s pushed it
  23.9 m at up to 9.1 m/s, tyres smoking (sf start road, -183252). Put 40 m
  back it passed the car 2.2 m off without touching it (-181558): the AI
  moves over a little on its own, too little up close. The chase target
  alone (a point beside the car, as copblock.lua's pass) moved it over only
  1.8 m in 19 m; with the hook's `SetSteerOffset` onto the same line too it
  passed from 15 m (shoveguard.lua).
- **The on-foot camera's rays never see vehicles.** `PHYS:Collide` and
  `CollideMask(.., 2, 8)` (bangers, vehicles masked out) miss every car, so
  the orbit camera can sit in or behind a car body; on a hill with the car
  up-slope behind you the camera (2 m over your feet) is only ~0.9 m over
  the road there, at door height (`pf8_bust_cam`). footwall.lua boxes the
  cars itself during the busted / wasted beat (`camCarBodies`). The sf
  police car's `CarSim.Size` reads (1.92, 1.20, 4.77), its origin 0.49 m
  over the road.

### Traffic that flees (police-work branch)

- **Lua can't make a traffic car faster.** Its speed is the AI's
  `SpeedLimit` (0x56D6A0: the road's base limit plus an exceed limit),
  worked out again every AI update. Bound are only `SetSpeedCap` (a cap),
  `CurSpeed` / `State` / `Speed` (read-only) and `CityData.SpeedLimit`
  (read-only); the path's own limit isn't bound. Moving the car by
  its live matrix is undone at the next AI update. (From the hook's
  source.) Measured (`police to=speed`): moving traffic 14.5 m/s on average
  in sf, 14.1 in London (10.3 / 8.9 with the waiting ones), whole-second
  peaks of 23.4 in sf.
- **A `vehCar` of our own can be driven from Lua instead** (quarry.lua):
  `vehCar()` + `Init`, as for the cars left behind, put where the traffic
  car stood (that one hidden with `Instance.Flags = 0`), then every frame
  `PHYS:DeclareMover(car.Instance, 2, 0x1B)` and `ICS.Velocity` /
  `ICS.AngVelocity` written. Unlike a traffic car nothing rewrites it, and
  collisions with it stay the game's: it's knocked about when rammed. It
  works hundreds of metres from the player. The same measure: 21.3 m/s on
  average over 24 s in sf (512 m, corners included), 20.2 in London, 26 at
  most (the limit set). Notes:
  - The engine, gears and drag take speed off again between our writes:
    asking for 6 m/s2 gave about 2. quarry.lua measures the loss and adds
    it.
  - The tyres fight a turn asked for by `AngVelocity` alone at low speed;
    `CarSim.Steering` (+ is right) the same way helps.
  - The first `Init` of a model took 45-72 ms, a pooled or already loaded one
    6-20 ms.
- **Some paths count lanes that have no points**: `GetLaneCount` 1 or more,
  but every `GetLaneVertex` is 0, 0, 0 (362 such points in sf, in paths from
  379 on; 439 in London, from 540 on). A car sent along one heads for the
  world's origin: check a vertex before using the road.

### Traffic and people round a room (gta-city branch)

- `aiMap::Update` calls `AIMAP:AdjustAmbients(oldRoom, newRoom, slot)` and
  `AIMAP:AdjustPedestrians(...)` when the player's *car* changes room; both
  work from Lua, with room 0 for "none" and slots 0-3 (the game uses slot 0
  only in single player). Each room lists roads; a road is in use while any
  slot wants it. Roads of the old room only are cleared first (cars and
  people back to the free lists), then roads that nobody had in use are
  filled. A road already in use gets nobody, so register a room only when
  there are free people, or it stays empty. Repeated calls are skipped.
  Rooms are raw table indexes: pass only what `Level:FindRoomId` gives, > 0.
- Nothing is filled without a room change: stand still and traffic thins
  out. Traffic comes from a pool of 300 (never used up), people from 100.
- A room's traffic list reaches some 300 m, a junction's less. A road
  room's people list is that road and those that join it, no more. The
  Golden Gate Bridge's rooms (566 to 571) don't list the bridge itself.
- Waiting cars have `Instance.CurrentRoom == 0`, people on the map
  `ListState == 1`. A car just dealt gets its room on its next update.
- A game reset (`Game:Reset`) empties all slots and registers slot 0 at the
  car's reset position.
- This Lua gets "not a number" wrong: `nan < 5` and `nan <= 5` are true (`>`
  and `>=` false). `x ~= x` works as a test. So "nearer than" tests let such
  a position through. A traffic car *given* one freezes the game (tried);
  none turned up by itself in 15 minutes of walking. One pedestrian had one
  once, as its road went out of use (it only vanished).
- `AIMAP:MapComponentType(room)` returns kind, id: 0 none, 1 road (id: the
  path's), 2 shortcut, 3 junction. `Level:GetNeighbors(room)` starts with
  zeros (a hook bug): skip them.

## Car doors (car-doors, 2026-12-31; `vehCarDoors`, `doors.lua`)

- `vehCarDoors.Open(instance, shape, side, share)`: draws that instance's door
  `share` (0..1) open, side -1 left, 1 right. Works on the player's car, other
  vehCars and traffic instances. The pointer is only compared. One at a time.
- `shape` is text (the words are in cardoors.h): the door's outline seen from
  the side, the hinge, the angle and a cabin, in car space.
- `Shut()`, `Reset()` (also forgets the cuts: at the level's start and end),
  `GetOpen()`, `IsOn(instance)`, `GetCutMs()` (0.5-2.3 ms), `GetDrawn()`.
- Two Lua objects for the same instance are not equal: ask `IsOn`.
- Only at the highest detail; only bodies whose vertices are position, normal
  and one texture (0x112).
- `vehCar`'s `Instance:GetMatrix()` is where the body is drawn: its physics
  (`GetICS():GetMatrix()`) plus the turned `CarSim.CenterOfGravity`. A traffic
  car's matrix is where it is drawn.

## Lua's garbage collector and the freezes (hitch branch, 2026-12-23)

- **The game froze for 0.1-0.45 s every few seconds because of Lua's garbage
  collector** (the hook has Lua 5.3.2, stock settings 200 / 200). Every
  `Vector3` and `Matrix34` a script makes or reads is an object with a `__gc`,
  about 1 MB a second in a car and 2.5 on foot. The live data is ~7 MB, but
  objects with a `__gc` need two rounds to be freed, so with the stock pause
  the pile grew (136 MB after 30 s on foot, 187 after 60). At the end of a
  round Lua calls the finalizers in batches that double at each step
  (`gcfinnum * 2` in `lgc.c`): the last ones are tens of thousands of objects
  in one frame. Bigger pile, longer freeze.
- It isn't a leak: two full `collectgarbage()` got 136 MB down to 7 MB.
- `setpause` / `setstepmul` don't cure it: 110 / 400 gave no long freeze but
  two frames of ~50 ms a second, 120 / 200 and 150 / 300 frames of 84-101 ms.
- Fix (`M.collectGarbage` in `main.lua`, `gcEvery`): a full
  `collectgarbage()` each time 512 kB have piled up; with so little to free
  it takes 3-5 ms (3 of them for the live 7 MB), and Lua's own collector
  never gets to start. Measure with `hitch` (`docs/testing.md`).
- With 3 stars or more it's 1024 kB (`gcEveryChase`): frames there are close
  to 16.7 ms, so each one with a clean-up is late (vsync: 33 ms). sf, 5 stars:
  47.7-49.8 fps with 512, 53.2-53.8 with 1024 (3 runs each); on foot without
  stars 1024 is worse (57.7 -> 56.3: only the longer clean-ups miss).
- **Make less garbage too**: on foot, going through all ~300 traffic cars two
  or three times a frame for the few near you was 80 % of the mod's time and
  88 % of its garbage. A list kept between frames (`M.nearTraffic`) took it
  from 3.7 to 1.6 ms a frame; without that the clean-ups cost 2-9 fps in sf.
  `hitch to=foot_prof` finds such places.
- Objects die sooner now, so anything the game keeps a pointer to must be held
  by a Lua variable for as long (see `cam.Target`, "Camera").

## Game modes (race-modes branch)

- **Lua is rebuilt for every level.** The hook calls `MM2Lua::Initialize`
  at each `BeginPhase` (menu or game) and closes the state at `EndPhase`
  (`dispatcher.cpp`), so `main.lua`, modsystem and every mod are loaded
  afresh, and the mod's context is decided per level.
- **Contexts** (modsystem.lua `getContexts`): `game` when
  `MMSTATE.NextState == STATE_GAME` or `Game` exists, else `menu`; then
  from `MMSTATE.GameMode`: 0 `roam`+`cruise`, 1 `race`+`checkpoint`, 2
  `cnr`, 3 `circuit`, 4 `blitz`, 6 `crash`+`crashcourse`; 5 (`CROAM`) adds
  nothing. A mod whose `info.context` shares no entry is not processed
  ("not specified to run in this context"; its main.lua has still been
  `require`d). Confirmed in game for 0, 1, 3, 4, 6 (`race_mode`): GameMode
  0/4/1/3/6 logged, the mod unloaded in all but Cruise.
- **Multiplayer isn't a context.** `getContexts` returns nothing only when
  `NETMGR.InSession and not allowMp`, and `allowMp = true`. Signals left:
  `NETMGR.InSession` (false in every single-player run so far), and the
  `Game` global's class: `luaSetGlobals` sets it as `mmGameSingle` or
  `mmGameMulti`; only `mmGameSingle` binds `GetOpponentFinishPosition`,
  which was a function in all single-player modes tested. Neither is
  checked in a real network game (untested). `Game` can be nil when
  `onModLoaded` runs; it is set by `onStateBegin`.
- **`mmGameManager.GameKind()`** (static, modtown hook since hook-cleanup):
  `"single"` / `"multi"` from `mmGameManager::isCurrentGameSingleGame` /
  `isCurrentGameMultiGame` (the current game pointer compared with the
  manager's five single and five multi game objects: exact), `"other"`
  (a hook custom game), `"none"` (no manager or no game yet: in the menu
  and in `onModLoaded`). Also `mmGameManager.Instance().IsSingleGame` /
  `.IsMultiGame`. modes.lua uses it in `onStateBegin` and falls back to
  the checks above on an older hook. `race_mode`: "single" in Cruise,
  Blitz and Checkpoint; a real network game is still untested.
- **`onModLoaded` returning false**: NuHook's stock modsystem stores the
  result in a shadowing local and loads the mod anyway (our patch fixes
  that, but the release doesn't ship the loader). The hooks are cached
  from the mod table right after `onModLoaded`, so a mod that sets its
  hook functions to nil there is never called on either loader (modes.lua
  does).
- **Starting a race without the menu**: setting `MMSTATE.GameMode` and
  `MMSTATE.RaceId` with the city before `Interface:BeDone()` starts race
  `RaceId` of that mode (race 0 of each, sf and London). The menu also sets
  `MMSTATE.TimeLimit` (Blitz; 0 meant "Time's up!" at the finish) and
  `MMSTATE.NumLaps` (Circuit; 0 showed "Lap 1/0" and never ended); Crash
  Course came with its own `TimeLimit` (22 s for sf race 0).
- **Race state from Lua**: `Game.Waypoints` (`mmWaypoints`): `NumWaypoints`
  (includes the start), `NumCleared` (starts at 1), `CurrentGoal`,
  `CurrentLap` / `NumLaps`, `GetWaypoint(i)` (Vector3), `GetCurrentDistance()`.
  Cruise has no waypoints object (`Game.Waypoints` nil). Putting the car
  on the current goal with `ICS:SetMatrix` counts it within a few frames;
  the finish counts as cleared only in Blitz (Checkpoint and Crash Course
  end one short, e.g. 7 of 8). `Player.HUD.Timer.Time` is the race (or
  lap, in Circuit) time, `Player.HUD.CountdownTimer.Time` the Blitz /
  Crash Course time left; both 0 in Cruise. `Game.State` went 0/1 at the
  start to 5 (finished race) or 6 (Crash Course done).

## Drawing on the screen (gta-hud, 2026-12-27; `screen.lua`)

- **Quads in front of the camera**: `gfxPipeline.CurrentViewport` gives
  `.CameraMatrix`, `.ProjectionMatrix` and `.WindowRect` in a cullable
  node's `Cull`. A plane 5 m ahead, sized from the projection matrix, with
  the depth test off, fits the window exactly: a frame drawn round the edge
  sat on the edge in every car camera, looking back, on foot, in first
  person and with both HUD maps (sf and London, 800x600). With the big map
  the viewport is the upper half only: take the shape from `WindowRect`,
  not from `gfxPipeline.Width/Height`, or letters come out squashed.
- **At most 512 vertices between `vglBegin` and `vglEnd`.** The vertex
  buffer holds more, but `vglEnd` draws with a fixed table of 512 indices
  and reads past it: "Guru Meditation" in `vglEnd + 0x78`. Split it up.
- **`gfxPipeline.SetFade(Vector4(0, 0, 0, a))`** covers everything: the
  world, these quads and the HUD's text. `StartFade(colour, seconds)` runs
  in the engine. Calling both every frame, the second one towards clear,
  makes a black that goes away by itself if Lua stops.
- ~~The node isn't updated while the game is paused, so nothing is drawn
  then.~~ Wrong (store, `store to=paused`): its `Cull` runs on with the pause
  menu up (161 times in 2.5 s); only the mod's `onUpdate` stops.

## A room of our own (store, 2026-12-31)

- **A room that isn't in the city can be drawn and walked in**, with no change
  to the hook: a closed box of faces from a `luaNode`, 30 m under the street.
  `Level:FindRoomId` goes by x and z in an ordinary room, so 30 m down gives
  the street's room id, and you, another `pedScriptedPed` and the box are
  drawn there. Nothing of the city shows through (day, and night with rain).
  Not for rooms with flag 2, 4 or 0x40, nor across two rooms: `findFloor` in
  `store.lua` looks for a place where all corners are in one.
- The game has no floor or wall there. `ped.SnapToGround = false` first (on,
  a search without a hit keeps the old height), then `SetPosition` is exact;
  `footwall.room` gives the walk and the camera the room's own limits. Back
  out: to the door first, then the snap on again.
- **Stock textures work in `vglBegin` faces**: `gfxGetTexture(name, true)`,
  `vglBindTexture` before `vglBegin`, `vglTexCoord2f(Vector2)` before each
  corner. They repeat past 1, `rglSetColor` tints them, v = 0 is the bottom
  of the picture, both cities load each other's. The game darkens them at
  night; plain colours stay as they are.
- 723 faces cost 1.2 ms a frame.
- **Nodes are drawn in the order of `Game:AddChild`.** With the depth test off
  a node's faces leave no depth behind, so a node added later paints over
  them: the crosshair was gone in the room wherever a wall was behind it
  (gun.lua's node is added after store.lua's since).
- `camBaseCS.CameraNear` is 0.10 m on foot.

## A knocked-over person's ragdoll (gta-rampage, 2026-12-28)

While a person is down (`aiPedestrian.State` 3) and has one of the hook's 16
ragdolls, `ped.Instance:GetEntity()` is the ragdoll's body and
`:GetICS()` its physics: `Velocity` and `AngVelocity` can be written, and
the person goes flying (seen in shots; `rampage.lua`, `fling`). nil without a
ragdoll. rampage.lua looks for it for up to 0.5 s after the hit.

## Open questions to test in game

1. ~~Can `mmPlayer:ReInit` swap cars mid-game?~~ Yes, with the audio fix,
   including into traffic cars once their tuning is generated (see above).
2. Does hiding `Player.Car.Instance.Visible` plus `SetDrivable(false, ...)`
   give a clean "parked" car while on foot?
3. Does a `pedScriptedPed` appear and animate correctly in Cruise mode?
4. Does the game's change-view key still switch cameras when the player's car
   isn't being driven, so we can detect it?
