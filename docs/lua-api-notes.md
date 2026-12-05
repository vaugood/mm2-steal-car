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
  `circuit`, `blitz`, `cnr`, `crash`/`crashcourse`.
- Hooks: `onModLoaded`, `onStartup`, `onShutdown`, `onStateBegin`,
  `onStateEnd`, `onReset`, `onUpdate`, `onUpdatePaused`, `onCull`,
  `onRenderUi`, `onRenderPersistentUi`, `drawMenuBar`, `onChatMessage`,
  `onPlayerMovedRoom`, `onCameraMovedRoom`, plus multiplayer hooks.
- Large mods can split into submodules with
  `modsystem.registerSubmodule(M, require("scripts/<Mod>/<file>"), "<name>")`.
  This fits the plan's "every feature is an open loop" principle: one
  submodule per feature (on-foot movement, camera, vehicle entry, ...).
- F10 in game toggles mm2hook's ImGui menu bar, useful for debug panels.
- Lua is always disabled in multiplayer.

## Useful globals

`Player` (mmPlayer), `AIMAP` (aiMap), `Level`, `PHYS` (dgPhysManager),
`Input` (mmInput), `VehicleList` (mmVehList), `MMSTATE`, `Game`, `ROOT`,
`NETMGR`. `ioKeyboard.GetKey/GetKeyDown/GetKeyUp(DIK_*)` reads raw keys.

## Player car and car swapping

- `Player.Car` is a `vehCar`; `Player.Car.Instance` is its `vehCarModel`.
- `vehCarModel.Visible` can hide the player's car model.
- `vehCar:SetDrivable(drivable, mode)` may let us park/freeze a car.
- `mmPlayer:ReInit(basename)` rebuilds the player's car as another model.
  Candidate for "enter a car": ReInit to the traffic car's model, move to its
  position, then remove or hide the traffic car.
- `Player.Car:GetICS():SetPosition(pos)` teleports the player's car (used by
  the freecam CoreMod).
- Traffic: `AIMAP.NumAmbientVehicles` and `AIMAP:Vehicle(n)` give
  `aiVehicleAmbient` objects; `:GetMatrix()` for position; `.Instance`
  (`aiVehicleInstance`) has `:GetName()`, `:GetData()` and `Variant`
  (colour). Mapping a traffic car to a basename usable by `ReInit` is still
  to be confirmed.

## On-foot player: `pedScriptedPed`

The best match for the on-foot player. It reuses stock pedestrian models and
animations, as the plan wants.

- `local ped = pedScriptedPed(); ped:Init(pedName)`
- Random stock pedestrian: `AIMAP.CityData.NumPedTypes` and
  `AIMAP.CityData:GetGoodWeatherPedName(i)` / `GetBadWeatherPedName(i)`.
- Must call `ped:Update()` every frame. It draws itself in the world and moves
  between level rooms automatically.
- `ped:TravelTo(target, run)` walks or runs toward a point at the speed of the
  stock WALK/RUN animations. Player control idea: each frame, set the target a
  short way ahead in the input direction.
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
- **There is no jump animation.** Jumping will need a substitute (e.g. part
  of a dive or ground sequence) or new animation data.
- The city data lists only 2 pedestrian types (`pedmodel_man`,
  `pedmodel_woman`); the variety of looks comes from variants
  (`pedAnimationInstance:SetVariant`), which `pedScriptedPed` doesn't expose
  to Lua yet.
- `ped:SetPosition/GetPosition/SetMatrix/GetMatrix`.

Limits found in the C++ source:

- **Always snaps to the ground** (a downward raycast from 5 m above to 10 m
  below). A jump would be pulled straight back down. Jumping needs a C++
  change (e.g. exposing the snap flag or a vertical offset) or another
  approach.
- **No wall collision.** It walks through buildings. We need our own check,
  e.g. raycasting ahead with `PHYS:Collide(start, end)` (returns a
  `LuaRaycastResult` with `Point`, `Normal`, `NormalizedDistance`).
- `PlayAnimation` never switches the internal state to "general animation",
  so the code that moves the ped during an animation doesn't run; animations
  play in place. Fine for now, worth knowing.
- No way to remove it from the level from Lua beyond letting it be garbage
  collected; cleanup on exit/reset needs testing.

## Camera

- `Player.CamView` (camViewCS): `:SetCam(cam)`, `:IsCurrentCamera(cam)`,
  `.CurrentCamera`.
- Stock player cameras: `NearCam`, `FarCam`, `IndCam` (camTrackCS),
  `DashCam`, `PovCam` (camPovCS), `FreeCam` (camAICS), and others.
- `Player.FreeCam` can be placed anywhere with `:SetMatrix()` /
  `:SetPosition()`. Candidate for the on-foot third-person camera (placed
  behind the ped each frame) and first-person camera (at head height).
- The change-view control isn't exposed as a binding. Idea that respects the
  player's own binding: while on foot, watch for the game switching
  `Player.CamView.CurrentCamera` (which happens when the player presses
  change view) and treat that as "toggle first/third person".

## Input

- `Input` (mmInput) reads the player's configured controls:
  `GetThrottle()`, `GetBrakes()`, `GetSteering()`, `GetHandBrake()`,
  `GetCamPan()`. Reusing these for on-foot movement respects the player's
  existing bindings (throttle = forward, brake = back, steering = turn,
  handbrake could be sprint or jump).
- New controls (enter/exit car) would use `ioKeyboard` with a configurable
  `DIK_*` key.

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

  With the fix: **13/13 runs passed** (both cities, sound on/off, same and
  different car, and the full manual sequence: ped + hidden car + swap 1 min
  in). Not yet checked by ear: whether the new car's engine sound plays.
  `-noaudio` does not avoid the bug (the 3D manager exists regardless).
- `vehCarModel.Visible` is reset by the game every frame: setting it to
  false once doesn't stick (the next read was true again). Hiding the car
  while on foot means setting it every frame.
- Traffic car instance names look like `va_compact_s_BODY` and are not in the
  player car list (`VehicleList:Exists` is false). Mapping a traffic car to a
  drivable car is still open.
- `vehCar:SetDrivable(false, 3)` runs without errors but **does not stop
  the player driving**: the car still responded to controls.
- **Parking works by writing the car's inputs every frame:**
  `Player.Car.CarSim.Throttle/Brake/Handbrake/Steering` are writable and
  Lua's per-frame writes take effect (full throttle from Lua drove the car to
  18 m/s; holding Brake=1, Handbrake=1 stopped it and kept it stopped).
  Not yet verified against a human pressing keys at the same time.
- **Don't pin the car with `ICS:SetMatrix` + `ICS:Zero()` every frame:** the
  game stopped responding.
- **Raycasts work:** `PHYS:Collide(from, to)` returns `nil` or a hit with
  `Point`, `Normal` and `NormalizedDistance` (0..1 along the segment); a ray
  down finds the ground. Cars face **-Z** in their own matrix (row 2 points
  backwards).
- **Choosing the city for automated runs is unreliable.** Setting
  `MMSTATE.CityName` / `CityList:SetCurrentCity` from the menu didn't control
  which level loaded; the batch report reads the level actually loaded from
  `mm2.log`. Setting `MMSTATE.NextState = STATE_GAME` when the mod loads in
  the menu skips the menu entirely (useful for tests).

## Open questions to test in game

1. ~~Can `mmPlayer:ReInit` swap cars mid-game?~~ Not from Lua: it crashes
   (see above). Still open: how to get a drivable basename for a traffic car.
2. Does hiding `Player.Car.Instance.Visible` plus `SetDrivable(false, ...)`
   give a clean "parked" car while on foot?
3. Does a `pedScriptedPed` appear and animate correctly in Cruise mode?
4. Does the game's change-view key still switch cameras when the player's car
   isn't being driven, so we can detect it?
