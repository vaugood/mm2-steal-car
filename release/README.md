# Modtown Madness 2

A gameplay mod for Midtown Madness 2: a "watered-down GTA". Get out of your
car anywhere, walk and run around San Francisco or London as a stock
pedestrian, take other cars, and get chased by the police.

Version and build details are in `build-info.txt`.

## What it does

Everything happens in single-player **Cruise**. In Blitz, Checkpoint,
Circuit and Crash Course the mod switches itself off, so races play as in
the stock game (E does nothing, no wanted stars, no car-theft orders on the
race HUD). It is also off in multiplayer, in every mode, because it can't
share what it does with the other players. (`modesEnabled` in the config
can turn a race mode on: everything then runs as in Cruise, untested, and
the car-theft line covers the race's lap timer.)

- **Get out of your car** (E) when it is stopped or rolling slowly. You are
  a random stock pedestrian, a different one each time.
- **Walk, run, jump and dive** with your driving controls. Cars are solid;
  fast traffic and police knock you down and hurt you. At zero health you
  are WASTED and start again on foot nearby.
- **Third and first person** on foot, with the game's change-view key.
- **Get back into your car**, or into the car you left before (up to 3 stay
  parked where you left them).
- **Carjack traffic cars**: E next to a stopped or crawling traffic car. The
  driver gets out, stumbles and runs off to the pavement; nearby pedestrians
  dive away.
- **Steal police cars** the same way. The officer steps out. In a police car,
  G switches the light bar and siren on and off, and traffic ahead pulls
  over for you.
- **Wanted stars** (1 to 5, shown as "WANTED" on the HUD): crimes a cop sees
  (stealing or jacking a car, hitting pedestrians, crashing into traffic,
  ramming cops; stealing a police car counts even unseen) bring more and
  tougher cops. Lose them by getting out of sight for long enough, on wheels
  or on foot. If they stop you, you are BUSTED.
- Traffic gets out of the way of cops chasing you with their sirens on.
- **Car-theft orders**: one of three garages in each city (one of the two
  nearest to you) wants a certain kind of car, shown on the HUD ("New
  order: a taxi") with the garage's name, distance and direction
  underneath ("ahead left" is from your car's heading when you drive,
  from the camera on foot), and as a yellow triangle on the game's map
  when the map is on. Steal one, drive it to the garage and stop there:
  you are paid (less for a damaged car), get out, and the next order
  comes. Not while you are wanted ("Lose the cops first"). Off with
  `carJobs = false` in the config.
- **Hot orders** (about one order in three, "Hot order: ..."): the cops
  are tipped off as soon as you drive the ordered car (1-2 stars). Lose
  them, then deliver it for half as much again. Off with
  `carJobHot = false`.
- **Taxi fares**: drive a taxi (San Francisco's yellow cab, London's black
  cab) and a fare waits at the kerb ahead ("Fare waiting 120 m ahead
  left"; a blue triangle on the map). Stop beside them: they walk over and
  get in. Drive to the drop-off ("Drop-off 640 m right", 300-1200 m away)
  and stop there: they get out and walk off, and you are paid by the
  distance, less for damage and for taking too long. Getting out of the
  taxi or getting wanted cancels the fare. Off with `taxiFares = false`.
- **Your cash and career are saved** between game sessions: in
  `modtown_save.txt` in the game folder (plain text), written whenever
  you're paid or spend, when you're busted or lose the cops, and when you
  leave a Cruise game. The cash shows on the HUD between orders ("Cash
  $12400 (14 jobs)") and when a Cruise game starts; P shows your stats
  (jobs of each kind, cars stolen, best escape time, busts, distance on
  foot). Delete the file to start over; off with `saveProgress = false`.
- **Pay the cops off**: wanted, at one of the car-order garages (stopped,
  or on foot), press B and the garage squares it with the police for $500
  a star: all your stars go. Not with a chasing cop within about 40 m. Off
  with `payoff = false`.

## Controls

Keys are the defaults; the driving controls are whatever you set in the
game's options.

| Action | On foot | In a car |
| --- | --- | --- |
| Get out / get in (nearest car) | E | E (when slow, about 7 mph or less) |
| Walk forward / back | Accelerate / Brake (Up / Down) | |
| Turn | Steer (Left / Right) | |
| Run | hold Handbrake (Space) | |
| Jump | Left Shift | |
| Dive (left; steer right for right) | Left Ctrl | |
| First / third person | Change view (C) | |
| Siren and lights (police car) | | G (the game's horn key does it too) |
| Your stats (saved progress) | P | P |
| Pay the cops off (at a garage, wanted) | B | B (stopped) |

Keys, speeds and nearly everything else can be changed in
`lua\scripts\ModtownMadness\config.lua` (in your game folder, after
installing). Key names are DirectInput codes such as `DIK_E`.

## Requirements

- Midtown Madness 2 (PC), installed and working.
- **mm2hook "NuHook Gold"** (2026-08-29 release) installed in the game
  folder: download `NuHook_Gold_2026_08_29.zip` from
  <https://github.com/Dummiesman/mm2hook/releases> and extract all of it
  into the game folder (it adds `dinput.dll`, `discord_game_sdk.dll`,
  `mm2hook.ar`, `mm2hook.ini` and a `lua` folder). Start the game once to
  check it works. NuHook needs the Microsoft Visual C++ 2015-2022
  Redistributable (x86).
- In `mm2hook.ini`, `EnableLua=1` and `UseModsFolder=1` (the defaults).
- Windows PowerShell (part of Windows 10 and 11) for the installer.

## Install

1. Install NuHook Gold (above) and close the game.
2. Extract this zip anywhere and run `install.cmd`. It asks for the game
   folder (the one with `midtown2.exe`); press Enter to accept the folder it
   suggests. If the game is under `Program Files`, right-click
   `install.cmd` and choose "Run as administrator".

The installer:

- replaces NuHook's `dinput.dll` with the Modtown build of mm2hook (NuHook
  plus our patch: it adds what the mod needs, such as jumping, outfit
  variety and traffic pulling over). NuHook's own file is kept as a backup;
- adds the mod in `lua\scripts\ModtownMadness\`;
- generates tuning files for driving traffic cars in `mods\` (about 230
  small files). They are computed from your own copy of the game, so they
  aren't in this zip. Without them (`install.ps1 -SkipTuning`, or if
  generating fails) everything works except taking over traffic cars;
- keeps a list of what it did, and every file it replaced, in
  `modtown-madness.install\` in the game folder.

Running it again over an existing install updates it (uninstall, then
install).

## Uninstall

Run `uninstall.cmd` from this zip, or
`modtown-madness.install\uninstall.ps1` in the game folder. It deletes
exactly the files the installer added and puts NuHook's `dinput.dll` (and
anything else it replaced) back. NuHook itself stays installed. Your saves
and settings in `players\` are never touched, and neither is the mod's
own `modtown_save.txt` (so a reinstall or an update carries on with your
cash): delete it yourself, or uninstall with
`modtown-madness.install\uninstall.ps1 -RemoveSave`.

## Known issues

This is a first release, tested by automated runs more than by people.

- There is no jump animation (the jump uses a "brace" pose); you can't
  stand on or climb cars.
- Getting busted or wasted cuts straight to the respawn; no fade, and no
  money is lost.
- Cars you leave don't keep their damage.
- Police on foot: cops search where they last saw you and can still drive
  over grass and kerbs after you; standing still where they lost you never
  shakes them, keep moving.
- Stolen police cars stay out of service until you're busted or wasted, so
  stealing many leaves the city short of cops.
- Traffic pulls over only in lanes going your way; a car that can only pull
  over a little can still be clipped.
- Carjacked drivers cross roads on their own judgement, not at lights, and
  cars drive through them.
- Escaping 4-5 stars and London chases haven't been balanced by real
  players yet.
- Tall vehicles (buses, trucks) have a cramped close camera.
- Cruise only. Races were checked with the mod installed (it stays off and
  they finish normally); multiplayer hasn't been tried for real: the mod
  is meant to switch itself off as soon as you are in a network game.
- The mod's traffic tuning files (installed in `mods\`) give traffic cars
  a slightly higher collision bottom in every mode, races included.

## Credits and licences

- **mm2hook** by Fireboyd78 and contributors
  (<https://github.com/Fireboyd78/mm2hook>), and **NuHook** ("Project
  NuHook - Gold Edition") by Dummiesman
  (<https://github.com/Dummiesman/mm2hook>). The `dinput.dll` in this
  package is NuHook built from commit
  `dc081c682c3cc157b2f9d62d4905ae2a6839a439` with our changes applied. Our
  changes are in `source\modtown.patch` in this zip (apply with `git apply`
  to that commit and build `MM2Hook.vcxproj`, Release, Win32). Neither
  mm2hook repository states a licence; all rights to mm2hook/NuHook stay
  with their authors.
- mm2hook includes Lua, Dear ImGui, ImPlot, ImGuizmo, imgui-node-editor,
  LuaIntf and LuaFileSystem. Their copyright and licence notices are in
  `THIRD-PARTY-NOTICES.txt`.
- Midtown Madness 2 is (c) Microsoft Corporation, developed by Angel Studios.
  This package contains no game files: the mod uses the pedestrians, cars,
  animations and sounds of your own copy.
- Modtown Madness 2 mod: the Lua scripts, installer and patch are by the
  Modtown Madness 2 authors.
