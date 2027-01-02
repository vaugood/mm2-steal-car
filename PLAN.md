# Modtown Madness 2 — Plan

A gameplay mod for Midtown Madness 2 that lets the player get out of their car,
free-roam on foot, and take other cars. Think "watered-down GTA" built on top of
MM2's existing cities, traffic and pedestrians.

This is a **progressive enhancement** project: ship something small that works,
then keep layering on. Nothing is ever "done".

## Guiding principles

1. **Reuse the game's own assets.** Prefer what MM2 already ships over new
   content. The on-foot player is a randomly chosen stock pedestrian, using the
   pedestrian models and animations the game already has. New assets are added
   only when nothing in the game can do the job.
2. **Every feature is an open loop.** No feature is treated as finished or
   closed off. Build each one so it can be extended later: keep behaviour behind
   small, separate pieces, put tunable values (speeds, jump height, camera
   offsets, key bindings) in config rather than hard-coding them, and avoid
   designs that would need a rewrite to add the next thing.
3. **Small, playable steps.** Each milestone should leave the game in a
   playable state, so it can be tested and released on its own.
4. **Respect the player's existing setup.** Reuse the game's own control
   bindings where an equivalent exists, and make every new control rebindable.
5. **Ship only our own files.** Never modify or redistribute the original game
   files. The mod loads on top of a stock install and uninstalls by deleting
   its files.

## Technical approach

MM2 has no concept of a player on foot, so this needs new game code, not just
edited data files. The base is [mm2hook](https://github.com/Fireboyd78/mm2hook),
a DLL that hooks the game's code and has a community fork with a Lua modding
API. The mod is built as an mm2hook add-on (Lua where the API allows it, C++ in
an mm2hook fork where it doesn't).

Starting points the game already provides:
- Ambient pedestrians with models and walk/run/dive animations.
- Traffic cars that are full vehicles which could, in principle, be driven.
- Existing camera modes and a change-view control.

## On-foot gameplay goals

- **Player model:** a random stock pedestrian, picked when you step out.
- **Movement:** walk, run/sprint, jump, and other common free-roam actions,
  with basic controls familiar from on-foot open-world games.
- **Camera:** third-person and first-person views. Switching between them uses
  the same control that changes the camera view while driving, so players don't
  learn a new key.
- **Vehicles:** get out of your car anywhere; walk up to any car (traffic,
  parked, or your old one) and get in.

## Milestones

Each milestone is a starting point for its area, not a final version.

1. **Foundation**
   - Get the game running on Windows 10 with mm2hook (works around the
     SafeDisc copy protection).
   - Build mm2hook from source; learn its Lua API and how it hooks the game.
   - Set up the repo: `src/` for mod code and data, a build script, and `dist/`
     for release builds (git-ignored).
2. **Car swap (smallest proof)**
   - A key that instantly moves the player into the nearest traffic car,
     leaving the old car behind.
   - Proves the game can hand player control from one vehicle to another. This
     tests the riskiest assumption first.
3. **On foot, first version**
   - Exiting the car puts the player in control of a random pedestrian.
   - Walking, a follow camera, collision with buildings and the ground.
   - Walk up to a car and enter it.
4. **On foot, core controls**
   - Running/sprinting and jumping.
   - First-person view, switched with the vehicle change-view control.
   - Reuse the stock pedestrian animations for each movement state.
5. **World reactions**
   - Getting hit by cars, traffic and pedestrians reacting to the player.
   - Cops reacting to the player on foot and to stolen cars.
   - Short get-in/get-out transitions.
6. **Release**
   - Package as an mm2hook add-on with a readme and install steps.
   - Test in Cruise first, then decide how it behaves in race modes.
   - Test alongside common community mods (car packs, other mm2hook add-ons).

   Status (release-package branch, 2026-12-09): first package, 0.1.0.
   `tools\make-release.ps1` builds `dist\modtown-madness-<version>.zip`:
   the modtown hook DLL (`dinput.dll`, MD5 in `build-info.txt`), the mod's
   Lua scripts, the tuning generator, the hook patch, README (controls,
   install, known issues, credits) and third-party notices; install.cmd /
   uninstall.cmd. It's an mm2hook add-on: the player installs NuHook Gold
   2026-08-29 first (its DLL is backed up and restored); NuHook's other
   files, game files and the derived traffic tuning are never shipped (the
   installer generates the tuning from the player's own archives). Tested on
   a clean install (stock files hash-identical to the Program Files copy,
   plus NuHook): install, `smoke`, `onfoot`, `onfoot_keys`,
   `carjack_light`, uninstall back to a matching snapshot. See
   `docs\release.md`. Open: neither mm2hook repository states a licence
   (we credit it and ship our patch, but redistributing a build of it needs
   the authors' blessing before a public release); not tested with other
   community mods; no person has installed it from the zip yet.

   Race modes (race-modes branch, 2026-12-09): the mod runs only in
   Cruise; Blitz, Checkpoint, Circuit, Crash Course and multiplayer are
   off (config.lua `modesEnabled`), checked with real keys in each mode
   in sf and London (`race_mode`): see "Game modes" below.

## MVP status (2026-12-05)

Lua prototype in `lua/scripts/ModtownMadness/`, tested unattended with real
key presses and screenshots (see `docs/testing.md`). Not yet play-tested by
a person.

Working:

- Get out anywhere with E once the car is below `maxExitSpeed` (3 m/s,
  about 7 mph; `exit_speed`: refused at 3.6 m/s and up, out at 1.1-2.8;
  until 2026-12-06 the check read mph, so it was really 1.3 m/s). The car
  is parked with `SetDrivable`; walk/run with the driving controls, stop at
  walls, as a random stock pedestrian. The on-foot camera orbits a matrix
  the mod keeps for good (it used to hand the camera a fresh Lua matrix
  every frame, which Lua could free under it: `cam_gc`).
- Cars are solid on foot: your own car, the cars you left, and traffic or
  police slower than 3 m/s block you (you stop against the body, or slide
  along it when walking in at an angle); jumps and dives stop at them too.
  It's a box check in Lua (`PHYS:Collide` doesn't see cars), so you can't
  stand on a car. Faster cars still knock you down.
- Third-person and first-person views, toggled by the change-view control.
- Get back in your car, or take over a traffic car within reach (stopped or
  slow: see carjacking below): the
  player car is rebuilt as that model in its place and paint, and the
  traffic original disappears. Needs `tools/make-traffic-tuning.ps1` run
  once (generates player tuning, cameras sized to each body and
  kerb-safe collision bounds for 21 traffic models under `mods\`; see
  "Driving traffic cars" below).
- Carjacking (carjack branch; `carjack.lua`, `carjack*` in `config.lua`,
  needs the modtown hook for the hold): E takes a traffic car only while
  it's stopped or crawling (`carjackMaxSpeed` 2.5 m/s, its shown speed);
  at a faster one E does nothing. You brace at the door for
  `carjackPause` (0.6 s) while the car is held with its AI's speed cap,
  and the driver gets out: a random stock ped and outfit at the driver's
  door (shifted 1 m forward when you stand in the doorway), braced for
  0.6 s, then either falls (the stock dive, half the time) or not, runs
  12 m away from the car and you, walks 30 m and stands; it's put away
  80 m from you. Then you're in the car, and it's a crime (`carjack`,
  through `crime()`: counts only when a cop sees it, see Wanted stars).
  `carjack_light` (sf: a car stopped at a red light by its AI): driving
  that car 0.65-0.7 s after the carjack started, driver within 1.0 m of
  the door, 5 m off after 1.4 s (ran) / 3.5 s (fell); control
  `to=nodriver` FAILs. `carjack_moving`: E beside a car at 11 m/s refused
  (control `to=off` took it). `carjack_cop` wanted / `carjack_nocop` not.
  `carjack = false` brings back the old instant takeover of any car.
  London too (driver side right): light, moving, cop, nocop pass. In
  London no cop was ever within 50 m of traffic, so `carjack_cop` moves
  one behind the car (it was 50 m off at the crime: weak, but seen).
  `carjack_light to=held` in sf holds a car on a steep hill; the rebuilt
  player car then shifts 2.4-4.3 m (up and forward) as the takeover drops
  it in, so that run's "where it stood" check (3 m) fails about half the
  time: the old takeover's placement, not the carjack, but not fixed.
- Where the carjacked driver runs (driver-flee branch; `carjack.lua`
  "kerb flee", `carjackFleeKerb`, `carjackKerb*`, `carjackCross*` in
  `config.lua`): to the nearest pavement, read from the AI map's sidewalk
  lines (round the car's front or back when it's on the far side; a
  pavement across the road's centre line costs 8 m extra), then along the
  pavement away from you, on to the next pavement past a junction (never
  doubling back, preferring its own side of the road), walking once it
  has run 25 m; put away once 35 m from you and out of your sight. Before
  each leg over the road, and every 0.2 s on it, it predicts the traffic
  (cars, cops, your car, as bodies +-2.3 m, moving on straight) and waits
  at the kerb / door, or stops where it is when standing is safe and
  running on isn't (5 s at most); a fall into a car's way becomes a run.
  `carjackFleeKerb = false` is the old straight run (the control).
  `carjack_flee` (5 jacks a run, real UP + E, watched 12 s from above,
  "on the road" judged from the AI map's centre, lane and sidewalk lines):
  - sf: new 0.7 s per jack on the road (6 % of the time), every driver on
    the pavement in 1.3 s on average, closest moving car body 3.9 m;
    control 2.3 s per jack (20 %), up to 6.4 s, one ran down the road for
    8 s after first reaching a kerb.
  - London: new 1.8 s per jack (16 %; the falls at the door take ~2.7 s
    of it), all on the pavement in 2.4 s on average, closest car 5.8 m;
    control 7.2 s per jack (64 %), one never left the road, a car passed
    0.6 m from one.
  - Over all runs: new 0.7-1.8 s per jack on the road (6 runs, 26 jacks),
    control 2.3-7.5 s (6 runs); the closest moving car to a new driver's
    body was 3.9 m (forced crossings: 1.4 m, during a fall, before falls
    in a car's way became runs), to a control driver 0.0-0.6 m in London.
  - Forced crossings (`to=5cross`, the far pavement preferred): sf 1.7 s,
    London 2.4 s per jack on the road; one wait for traffic seen (1.3 s
    at the door, sf).
- Nearby peds react to a carjack (`carjackStartle`, `peddodge.startle`):
  within 15 m of the car, walking ones within 8 m dive away from it
  (standing ones brace, then dive), the rest brace and walk on, each after
  up to 0.5 s; at most 6. `carjack_flee`: sf 13 of 13 peds near the cars
  reacted, London 8 of 8 (20 of 26 in a busier run; the rest were busy
  with their own AI or recycled). Screenshot: `cj_driver_out_2` (London,
  two peds diving in the junction).
  Since ped-life, ones walking away from the car run off instead
  (`pedStartleRun`; see "Pedestrian life after a carjack" below).
- Driver's door per city: checked against which side traffic keeps to
  (every traffic car on a two-way road): sf 40 right / 0 left, London 0 /
  12, so left-hand drive in sf (door -1) and right-hand drive in London
  (door 1), the side facing the centre line: `carjackDriverSide` was
  right. (Per jack it's mixed, 3 of 5 / 4 of 5 doors towards the centre
  line, because many stopped cars are on one-way streets. The stock
  models show no driver or wheel to check.)
- After the merge with master (london-escape), falls that would leave the
  driver lying in the road now become runs (`carjackKerbFallOnRoad`
  false): `carjack_flee` sf 0.9 s per jack on the road (8 %), London 1.5 s
  (13 %), on the pavement in 1.1 s on average; control (`to=old`) sf 4.4 s
  (38 %), London 5.1 s (45 %), a car's body 0.0 m from a London control
  driver (4.5-5.8 m for the new one). No traffic wait was needed in the
  default runs (the routes go round the car to the near kerb).
- driver-flee regression (2026-12-08, merged with master 6ab335d): smoke, onfoot, onfoot_keys,
  onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
  wanted_escape, wanted_many london PASS; carjack_light / _cop / _nocop in
  sf and London PASS (drivers 5 m off in 1.4-1.7 s, 4.4 s after a fall);
  copsteal_stopped to=flee PASS (the officer runs to the pavement, 21 m
  off, phase along); carjack_flee sf and London PASS, `to=old` FAILs.
- Which car E takes (cop-steal branch): of the cars within reach, the
  nearest body counts, but your own car and the cars you left count as
  `enterOwnBonus` (1 m) nearer, a car behind you up to
  `enterFacingPenalty` (0.6 m) farther and a rolling one
  `enterMovingPenalty` (0.5 m) farther. `onfoot_parked` lost ~1 run in 3
  to traffic queued by the old car (0.64 m off vs the old car's 1.15 m);
  see "Stealing police cars" below for the runs since.
- Stealing police cars (cop-steal branch; `copSteal*` in `config.lua`,
  main.lua "stealing police cars"; Lua only): E at a stopped or crawling
  police car (`copStealMaxSpeed` 2.5 m/s, not a wrecked one) takes it like
  a carjack: you brace at the door for `copStealPause` (0.6 s), the officer
  gets out at the driver's door (a stock ped), backs off 4 m and stands,
  turned to face you (`copStealOfficer = "stay"`; `"flee"` runs off like a
  driver), and you drive the police model (`vpcop`, from the stock player
  data) where it stood. The cop is off duty for good: pursuit cancelled
  (out of the police force), siren off, `ChasePlayers`/`ChaseOpponents`
  off, skipped by every cop loop in the mod (recruiting, steering, sight,
  blocking, backup, witnesses, busts, solid/hit checks), and its own car
  is kept far outside the city. After a busted/wasted respawn the stolen
  cops are back on duty at their spawns. Stealing one is the crime
  `cop_car_steal` (heat 40, counts unseen: 2 stars from nothing). Busts
  and escapes in a police car work as in any car (the game's own police
  ignore a police car's traffic offences, `IsPerpACop`, but the wanted
  level sends cops itself). Results below ("Stealing police cars").
- The car you leave stays parked where you left it (same model and paint,
  pushable, solid to other cars) and you can get back into it with E. Up to
  `maxParkedCars` (3) stay; past that the oldest goes. Damage isn't carried
  over to the parked copy or back. Parked cars (yours while you're on
  foot, and the ones you left) hold on hills with their brakes on all four
  wheels: on SF's steepest road (slope 0.35) they stay within a few cm for
  10 s and can still be shoved by a car (`parked_hill`).
- Getting hit by traffic or police cars: knocked down along the car's path,
  health lost by speed (4 per m/s), "WASTED" at zero. (Police hits read
  the cop's speed in mph until 2026-12-06: 2.24x too hard, and a cop
  counted as "fast" from 1.3 m/s.)
- Dive left/right (Left Ctrl, steer right for right) with the stock dives.
- Jump (Left Shift): about 0.8 m high; a running jump carries about 5 m.
  Uses the stock "brace" pose (there's no jump animation).
- A different random pedestrian and outfit (48 per model) every time you
  get out.
- Both need the modtown mm2hook build: `tools/build-mm2hook.ps1 -Install`
  (NuHook source plus `mm2hook/modtown.patch`; VS2022 Build Tools). On the
  stock hook they switch off and everything else still works.
- Wanted stars (wanted-stars branch; `wantedStars`, `crimes`, `starHeat`,
  `starCops`, `escapeScale`, `bustTimeScale`, `copRamFrom` in
  `config.lua`; `wantedStars = false` gives back the old level below).
  Crimes go through `crime(kind, pos)` / `api.crime`: stealing a car
  (`car_steal`, heat 10), `carjack` (20: E at a stopped car; `api.enterCar()` in tests is `car_steal`), hitting a
  pedestrian with your car (`ped_hit`, 20: a ped the game marks hit with
  your car's body the nearest to it), crashing into traffic at 8 m/s+ (`traffic_hit`, 6), ramming
  a cop car at 4 m/s+ (`cop_ram`, 30). They count only when a cop sees
  them (within 80 m with a clear sight line, or 15 m), except `cop_ram`
  (always); car crimes only while you drive (throttle/reverse within 1 s).
  Heat 10/30/60/100/150 gives 1-5 stars, shown on the HUD's second message
  line ("WANTED **---"). Stars don't go down while you're chased; losing
  the cops or a bust clears them; a long chase still adds a star every 40
  s, up to 3. Per star (1..5): cops chasing at once 3/3/4/5/6 (past the
  hook's 3 as "backup", see `docs/lua-api-notes.md`), alert range
  250/400/550/700/850 m, escape time and lose-time x1,
  1.25, 1.5, 2, 2.5 (10 s at 1 star), escape distance x1, 1.1, 1.2,
  1.25, 1.3 (120 m at 1 star), bust time x1, 1, 0.9, 0.85,
  0.8; from 4 stars cops chasing your car don't box in or block: they ram
  (capped at 20 m/s within 80 m of a slow car). While you drive away,
  chasing cops go no faster than your speed plus a per-star margin by
  distance (escape-tuning, below): within 25 m -3/-2/-1.5/-1/-1 m/s,
  25-60 m -1.5/-1/-0.5/-0.25/0, beyond 60 m -4/-3/-2.5/-2/-1.5 (never
  under 4 m/s; sf and London have their own values, `cityTuning`: see
  "Chase balance" and "London car escapes"). Lose them in a car by distance (no chasing cop within the
  escape distance for the escape time; the count runs down at 1 s/s while
  a cop is back inside it, and drops to 0 only within 40 m) or by sight
  (`carSight`: below). Results: see "Wanted stars" below.
- Wanted level (before stars): stealing a car gives a star; cops in range are sent after
  you with the game's police AI; more stars over a long chase. Lose them
  (no cop within 120 m for 10 s while you keep moving; sitting still
  doesn't lose them) or get busted (a cop within 15 m for 2 s while you're
  on foot, slow, or not pressing throttle/reverse: the cops' AI shoves a
  stopped car along, so its speed can't tell). Sitting still with nobody
  in range brings the nearest cop (up to 1.5 km); a chasing cop that stops
  getting closer is re-sent. `wanted_busted`/`respawn_busted`: busted in
  14/14 runs (sf + London), 2.0 s after the first cop arrives (was 10/14,
  10-22 s after arrival).
- E / jump / dive taps aren't lost in long frames: the modtown hook counts
  key-down window messages (`ioKeyboard.GetKeyPressCount`) and the mod
  uses that (`e_hammer to=20_slow`: 20 of 20 taps at 4 fps, was 0-4).
- Cops box you in instead of ramming, and chase you on foot (modtown hook:
  `aiPoliceOfficer` `SetSpeedCap` / `SetChaseTarget`, config `copsBrake`,
  `copsChaseOnFoot`, `copBrake*`, `copStop*`). While you're on foot or
  your car is under 8 m/s, chasing cops brake along a 5 m/s² curve and
  stop ~10 m (car) / ~6 m (on foot) off; on foot they drive to you, not
  to the car you left, and the usual bust rule applies. `cops_box`: first
  cop within 10 m at 1.4-4.7 m/s, car shoved 0-1.7 m, no damage (4 runs,
  sf + London; control: 20.7 m/s, shoved 11 m, damage +1955).
  `foot_bust` (100-110 m from the car): busted 6.6-14 s after the wanted
  level in 3/3 runs (sf + London); control: cops parked at the car, not
  busted in 60 s.
- Losing the cops on foot (`copsight.lua`, `copSight`/`sight*` in
  `config.lua`; needs the modtown hook): on foot, cops know where you are
  only while one of them can see you (within 90 m, 35 m when you're 15 m+
  off the road network, along a clear line of sight probed against the
  city in pieces of 10 m; always within 12 m). Unseen, they drive to your
  last known position and then to random points around it; 10 s unseen
  after the search started and you've lost them (HUD "Out of sight",
  "The cops are searching", "Spotted!", "You lost the cops"). Standing
  still where they search still gets you busted; on foot the bust
  distance is 10 m (15 m caught you mid-sprint through a gap). In a car
  nothing changed. `foot_bust` still busts you on the open road (7.3 s
  after the wanted level, spotted at 64 m).
  Cops get where they're sent (foot-chase branch, `sightRoute*` /
  `sightReroute*`): a cop more than 60 m from its target drives to the
  road point nearest it (the route's last leg runs straight at the point,
  and from far off that took cops off the road, where they wedged for the
  rest of the run); one that gets no closer for 5 s while staying within
  15 m of one spot (or for 20 s anyway) is re-routed to the road point
  nearest its target, then to road points around it, up to 3 times; one
  wedged even on the way to a road point is re-sent once and then dropped
  from the chase so another comes. A cop that sees you is left where it
  is. Searching cops drive to road points around the last known position,
  preferring ones that can see it. `foot_seen_lost` (seen first, then run
  into a passage): sf (under the elevated freeway, place #11): seen at
  53-70 m, out of sight 0.5-0.6 s into the run (the line blocked a few
  metres in front of the ped), lost them 17.5-21.1 s after the wanted
  level (4 of 4); the control (stand where you were seen) BUSTED. London:
  not yet (0 of 5): its open places are drivable, and the cop that saw
  you drives in after you and busts you (place #9), or follows until out
  of range and then finds you again where it lost you (place #7); the
  control BUSTED. `foot_hide` (the old runs, re-checked): sf now ends
  BUSTED (the cop that wedged short of the raised lot now gets there and
  sees you: the lot never hid you), its control BUSTED (was STILL WANTED);
  London still LOST THEM with no sighting, and its control still STILL
  WANTED: the control's ped stands on a lawn strip behind a building
  corner that can't be seen from the road (with re-routing off, a cop
  passed within 25 m without seeing it and the control even "lost" them),
  so it isn't a fair control.
- Cops block your way out (`copblock.lua`, config `copsBlock`,
  `copBlock*`; modtown hook, Lua only): while your car is slow, one
  chasing cop (the one nearest the spot, not one already close behind you)
  drives round your car, passing it on a line 4.5 m to the side at 6 m/s
  or less, and stops ~9 m in front of it on its line, then holds there
  with its brakes on (also while you drive into it, up to 15 m/s); the
  others close in from behind as before. No blocker where a wall is within
  13 m ahead; one that stops getting closer for 6 s is dropped for 20 s
  (cops routed away from the spot were replaced this way in most runs).
  `cops_block` (bust held off while they settle), sf, London and London
  turned round: the blocker stopped 8.3-9.8 m ahead, 0.1-0.4 m to the
  side, 2.1-5.0 s after the first cop arrived, no ramming (first cop within
  10 m at 2.6-6.6 m/s, car not shoved); driving off (UP) ran into it after
  3.0-7.4 m. Controls (`to=off`): sf and London turned round, no cop in
  the cone and the car drove off 35 m without touching one; but where a
  cop happens to arrive from ahead (London as placed, sf turned round) the
  plain box-in stops it in front too. With the normal 2 s bust timer a
  still player is usually busted before the blocker is in place; it
  matters when you're crawling away. A strong car still shoves the
  blocker along: in 3 s of full throttle vpbullet got 9.7-14 m in 5 of 9
  runs and 21-23 m in 4 (35 m with nobody in front).
- Busted / wasted: after a short beat (2.5 s / 2 s, the knock-down keeps
  playing) the game cuts to a respawn: WASTED near a "hospital", BUSTED
  near a "police station" (per-city anchors in `config.lua`, snapped to the
  nearest AI-map sidewalk line; cities without anchors use the nearest
  pavement 80 m+ away). You come back on foot, full health, no wanted level;
  the car you were in is gone and your own starting car is rebuilt
  (`ReInit`, with the audio fix) and parked at the kerb beside you. Why not
  respawn on foot with no car: MM2 always has a player car and Lua can't
  despawn it, so it has to be somewhere; parking a fresh copy of your own
  car next to you is the honest version of that.
- Respawn fixes (play-test round 8, `respawnfix.lua` scenarios):
  - Busted while reversing left on foot UP walking backwards, through any
    number of respawns: the game's auto-reverse swaps throttle and brake
    inside `mmInput` (flag at +0x1D4) and only un-swaps them while the car
    is driven, so a car parked or rebuilt in reverse leaves them swapped.
    On foot the mod now reads the raw throttle (`GetThrottleVal`) and
    unswaps (`footRawPedals`). `bust_reverse`: PASS (walked 2.64 m
    forwards, then the car drove 12.2 m forwards); control `to=raw_off`
    FAIL (walked -2.78 m), as the play-tester saw.
  - Respawn spots must be on the city's top surface: ground within 1.5 m of
    the AI map's pavement height and nothing solid for 40 m above it
    (chained 20 m probes), for the pavement and the car's kerb spot
    (`world.lua`, `respawnOpenAbove` etc.). London's AI map has pavements
    on Tube platforms (y -13). `respawn_level city=london` (bust at
    (-278, 292)) and `to=-354,309`: ped and car on the street; control
    `to=off`: ped and car on the Tube platform (y -13.2); sf passes.
  - E only takes a car within `enterMaxHeight` (3 m) of your height:
    `enter_level city=london` (ped on the platform under the car: no car),
    control `to=same` (beside it on the street: gets in).
  - Busted: the respawn is at least `respawnBustAway` (150 m) from the bust
    (the next police anchor, or the nearest pavement that far), and cops
    within `respawnCopClear` (50 m) of the spot are `Reset` to their posts.
    `bust_away` sf: 996 m off, nearest cop 129 m, not re-busted within 5 s
    of a new crime; London 152 m, cop 147 m; `to=near` (no distance rule):
    the one cop near the spot sent back, nearest 147 m; control `to=off`:
    back 21 m from the bust, a cop 23 m off (FAIL, the reported bug).
  - Deep water drowns you (WASTED, the normal wasted respawn), as the game
    resets a car under a water room's level (`EscapeDeepWater`). sf bay:
    water level -1.9 over a sea bed at -2.0, so you drown as soon as you
    step off onto the sea bed (`drownDepth` 0, `drownTime` 1 s). `drown`:
    drowned 7.3 s after leaving the pier, back on a pavement by the
    hospital (shot `dr_after`); `to=pier` stayed dry 16 s; control
    `to=off` walked 23 m out over the water (shot `dr_water_end`).
  - London has an anchor table now (london-escape, below). The swapped-pedal flag
    stays set in the game after such a bust (harmless now on foot, and
    the car drove forwards in `bust_reverse`). Drowning has no splash or
    animation. Only sf's bay was checked for water; London's river not.
- Traffic notices you on foot (`reactions.lua`): a car with you in its
  lane brakes, stops a few metres short, waits ("honks", silently, after a
  second), and drives on once you're out of the way; cars behind it queue
  (untested). Step out too late and it can't stop in time.
- Pedestrians get out of your way (`peddodge.lua`, `pedDodge` in
  `config.lua`; needs the modtown hook): sprint at one and it dives aside
  with its own stock dive and shouts, or braces first and then dives if
  it was standing; it gets up and walks on by itself. A ped about to dive
  into a wall dives the other way (or only braces). In `ped_dodge` 6 of 6
  walking peds dived (sf and London) and 6 of 6 standing ones braced and
  dived, all up again in 2.1-2.5 s with no snapping; none with the
  feature off. Scanning the 100 peds costs ~0.5 ms, 10 times a second,
  only while you sprint or a cop chases you. Peds also dive for cops
  chasing you (stock peds only watch the player's car). They already run
  and back away from your own car by themselves (stock, `ped_dodge_car`),
  so that isn't duplicated (`pedDodgeCars` turns it on anyway, but then
  the stock avoidance stops while our dive plays and some peds get hit).
- The on-foot ped no longer crashes the game in some places: the hook's
  ground snap (`pedScriptedPed::SetPosition`) probes with an unbounded
  radius (its segment's `InvLength` is left 0), which overflows the city
  collision in rooms with a very large primitive (sf: the paved apron at
  (-427, 1120)) and crashes the renderer (`vglBegin+0x45`) a moment
  later, whether the ped walked, got out of a car, respawned or was
  teleported there. The mod now keeps the hook's snap off and snaps the
  feet itself with a short `PHYS:Collide` (`ownGroundSnap`; needs the
  modtown hook). `foot_teleport` / `respawn_many`, see
  `docs/lua-api-notes.md`, "Ped ground snap". The hook itself is now
  fixed too (`modtown.patch`: `SetPosition` calls `lvlSegment::Set`, DLL
  MD5 213518b494ef54ee4290bf122044a1d7): with `ownGroundSnap` off
  (`_hooksnap`) the apron spot crashed 3 of 3 on the old DLL and passes
  on the new one. `ownGroundSnap` is now off by default (autopilot-fix,
  2026-12-08): on the fixed DLL the A/B (`foot_ground` sf hill + kerb and
  London ramp, `onfoot`, `onfoot_jump`, `onfoot_traffic`,
  `respawn_busted`, sf + London, default vs `cfg=ownGroundSnap:false`)
  showed no difference: feet 0.00 m off the ground in every frame, jumps
  landing -0.06/-0.07 m from take-off, respawns at the same spots; then
  `foot_teleport` far/car/raw and `respawn_many` sf + London pass with it
  off. The code stays for modtown builds before the snapfix
  (`ownGroundSnap = true`).
- Open: a renderer crash (`vglBegin+0x45`, see `docs/lua-api-notes.md`)
  that the runner used to report as a freeze; seen with and without
  peddodge, mostly around a bust respawn. The ped ground snap above is
  one cause of that crash; whether it was the one seen around respawns
  isn't shown (the respawn spots tried aren't in a bad room).

Not yet:

- A real jump pose (needs new animation data), landing on cars, climbing.
- Parked cars you left: damage isn't kept; not checked whether traffic AI
  steers around them; far from you (over 150 m) they get no physics.
- Busted/wasted: no fade or cut-scene (a hard cut), anchors are picked from
  the AI map, not real hospitals/police stations (London's since
  london-escape too).
  Getting busted doesn't cost money or anything else yet.
- Escaping on foot (`copsight.lua`): cops only chase where a cop last saw
  you; they still drive off the road after that point (grass, lots, a
  short flight of stairs), so most "off-road" places don't stop them and
  few spots in sf really hold a cop up. Spotted only by cops (not traffic
  or peds), no sound/noise, no search pattern beyond random points around
  the last known position; the HUD shows a short message, no radar or
  stars-flashing. A probe check for "a car can't follow" isn't reliable
  (see `docs/lua-api-notes.md`). Re-routing (above) keeps most cops on
  the roads, but a cop can still wedge itself (backing up into the same
  wall) and get dropped only after ~10-15 s; cops parked by your own car
  get stuck behind it (the route ignores the player's car). Only one
  passage per city in `foot_seen_lost`, and none that works in London
  yet; `foot_hide`'s sf place and London control need replacing (see
  above). Staying where they last saw you never loses them (by design),
  so a player has to keep moving after breaking sight; nothing tells the
  player that.
- Blocking: one blocker only, it stops in line (not turned across the
  lane: the hook's route ends facing from the cop to the point), and a
  strong car can still shove it aside. It isn't used on foot. Ideas: a
  second cop blocking a side street, turning the blocker across the lane
  (needs an end-orientation binding), blocking ahead of a moving car.
- Pedestrians react by diving or bracing (`peddodge.lua`), and a ped
  startled by a carjack while walking away from it runs off (its own RUN,
  ped-life). Lua can start their sequences but can't steer them, so one
  walking towards the danger can't turn and flee; that needs a C++ hook
  into `aiPedestrian`'s heading/target. Peds don't block or bump the
  on-foot player (you run through one that doesn't dodge). Ideas: shout
  when you bump them, startle peds near a crash, scatter while you're
  wanted.
- (Superseded with the modtown hook: traffic yields by capping its AI's
  speed, `yieldUseHook`, and honks with its own horn; see "Hook: car size,
  traffic yield and siren pull-over" below. Without the hook:) Traffic
  yields by replaying its AI's path with a lag (Lua can't brake
  it): after a long wait it drives on a little faster than traffic and
  jumps to its AI once 120 m from you. Its honk is silent (playing the horn
  wave from Lua froze the game). Hook bindings for
  `aiVehicleSpline::SetSpeed`/`PlayHorn` would make both real.
- Get-in/out is instant (no transitions), apart from the carjack's pause.
- Carjacking: the driver can't become a normal AI pedestrian (a scripted
  ped can't be handed to the stock ped AI; the C++ it would take is in
  docs/lua-api-notes.md): it stays about as a scripted ped walking the
  pavements (`carjackDriverStay`, ped-life) and is put away out of sight
  60 m off, or 160 m off in sight. It doesn't wait at crossings like the
  city's peds (it checks traffic and runs over), and a pool of 3 means a
  4th jack takes the one you can't see (or the farthest). Traffic
  prediction is straight-line, so a car turning at a junction can still
  run through it (cars don't hit scripted peds anyway: they pass through).
  It falls only when its door is on the kerb side (else it runs). Hops
  only to pavement ends (not a pavement starting mid-block at a T); with
  no next pavement it falls back to the straight run (staying about: it
  turns back). Startled peds walking towards the car only dive or brace. No door animation (the stock
  models have none). `aiPath:IsPosOnRoad` disagrees with the map on some
  paths (docs/lua-api-notes.md).
- Traffic car handling is a first pass (scaled from one sports car).

### Wanted stars

Results (2026-12-07, sf + London, test bed with the modtown hook):

- `stars_climb`: 0->1 `car_steal` (a cop 16-22 m off with a clear line),
  1->2 and 2->3 `cop_ram` (real UP into a stopped cop at 5.5-7.7 m/s,
  damage +2200-2750), 3 stars in 13-17 s. In London the test first moves
  the car 30 m behind the nearest cop (none near the start road); there
  the third star once came from a `ped_hit` (a ped within 3 m of a cop,
  while backing off): a cop's hit blamed on you, fixed (below). Control
  `to=off` (old wanted level) stays at 1 star.
- `stars_unseen`: stealing 300 m+ from every cop gives no star (sf,
  London); controls `to=seen` (sf, London) and `to=nowitness` get 1.
- `stars_escape`: the escape timer is 10 s at 1 star and 15 s at 3 (sf,
  London); control `to=flat` 10/10. Measured with no cop chasing, so it
  checks the per-star timer, not how hard escaping is.
- `stars_cops`: sitting in the car, most cops chasing at once 1-2 at 1 star,
  6 at 5 stars (3 of them backup, up to 3 within 60 m); `to=nobackup`
  stops at 3. Before the ram cap a cop hit the stopped car at 45 m/s
  (damage +15366, shoved 10.6 m); with it: damage +0, shoved 0-3 m.
- `carjack_cop`/`carjack_nocop` go through the real `crime()` now
  (seen at 12 m / unseen at 203 m); `carjack_light` sf was seen by a cop
  73 m off with a clear line (the old stub's 60 m would have missed it).

Crime attribution and chases (crime-verdicts branch, 2026-12-07):

- `ped_hit` was blamed on you for any ped the game marked hit (AI State
  3) within 10 m of your car's centre while you drove. The game sets
  State 3 for hits by any car: chasing cops run peds over all the time
  (`ped_dodge_cops`), and in London a traffic truck pushed onto the
  pavement did too. That was London `stars_climb`'s 3rd star. Now peds
  within 30 m are watched every frame, and the hit is yours only when
  your car's body is the car body nearest the ped that frame, within 2 m
  (`pedHitBodyReach`). The game can mark a ped hit before any car
  touches it (once with your car 7.5 m off at 15 m/s, about to hit it):
  then the first car to come within reach in the next 0.8 s
  (`pedHitWait`) gets it. `traffic_hit` / `cop_ram` also need the jolt to
  push your car away from the car blamed (`crashPushAway`).
  `ped_hit_cop` (a cop moved through a ped 6 m from your moving car): no
  crime (sf; in London the hit near you was the truck's); control
  `to=old` gave a `ped_hit` crime and a star (sf, London). `ped_hit_car`:
  your car hits a ped and a crime counts (sf, London); control
  `to=nokeys` doesn't. `traffic_hit`: real UP into a held traffic car at
  18-19 m/s counts (sf, London); controls `to=slow` and `to=pushed`
  (shoved, no key) don't.
- `stars_run`: a real-key autopilot chase (road centre lines, ~15 m/s
  average, 28-32 m/s top). With the game's own chase (before), cops sat
  5-14 m behind you (median) at every star level; even at 1 star the car
  was never 120 m clear for 10 s. At 4-5 stars cops rammed at up to
  40 m/s: 3 of 5 runs had the car on its roof (3.1 s) or launched (8-10
  m/s up), jolts up to 27 m/s, the car thrown 10 m sideways. Now
  `copChaseOver` caps chasing cops at your speed +3..+8 m/s (per star)
  while you drive away, and at your speed beyond 60 m (`copChaseFar`):
  0 of 10 capped runs flipped or launched (one 7.1 m/s hop when the
  autopilot drove into a stopped cop), cop-made jolts 3-15 m/s, damage
  per contact mostly under 9000. Escape distances at 4-5 stars are now
  168 / 192 m (`escapeDistanceScale`; was 240 / 300). Escaping at 4-5
  stars still didn't happen in 10 runs (busted after 26-80 s; once still
  wanted after 150 s with the nearest cop ~86 m off at the median); the
  autopilot hits walls and wedges a lot, so that says little about a
  human driver.

Escape tuning (escape-tuning branch, 2026-12-07). A play-tester never
escaped a 4-5 star car chase (nearest cop never over ~35 m; escape
distance 168/192 m) and found on-foot busts harsh (a cop pulling up 4 m
beside a sprinting player busted them in ~1.7 s). Causes and changes:

- `copChaseOver` +6/+8 m/s let cops close any gap under 60 m, and 0 beyond
  60 m held them at exactly your speed. The cap follows your speed, so
  while you keep driving the gap only moves by the margin: now per star
  and by distance (`copChaseNear`/`copChaseNearOver`, `copChaseOver`,
  `copChaseFarOver`, values above). Cops gain only while you're slow, not
  driving, or after a crash (the braking / ram rules).
- `calmFor` (the escape count) reset to 0 whenever any chaser was inside
  the escape distance; now it runs down (`calmDecay` 1 s/s) and resets
  only with a cop within `calmResetDistance` (40 m). Seen running down
  4.1 -> 1.4 -> 0.1 s in a play session.
- Car sight (`carSight`, copsight.lua shared with the on-foot escape):
  a cop sees your car within 110/120/130/140/150 m (per star) along a
  clear line to its roof. Unseen, the chasing cops drive to where they
  last saw you and search around it; once one has looked there, 6 s x
  `escapeScale` (6/7.5/9/12/15 s) more unseen with no chaser within 40 m
  and you've lost them. Only after a cop has seen you (never seen: the
  distance rule; `stars_escape` unchanged at 10 / 15 s). HUD "Out of
  sight", "The cops are searching", "Spotted!" as on foot.
- `alertRange` 1000/1200 m and `starCops` 5/6 brought fresh cops from all
  round: alert range now 700/850 m at 4/5 stars (cops recruited while
  you're out of sight go to where you were last seen, not to you).
  `escapeDistanceScale` 1.25/1.3 at 4/5 stars (150/156 m).
- Bust timer: 1.2-1.5 s at 4-5 stars ended the chase at any wall or pin;
  now `bustTimeScale` 1/1/0.9/0.85/0.8, and in a slow car while you press
  throttle or reverse it runs at `bustStruggleRate` 0.5. Coasting at 12
  m/s+ (`bustCoastSpeed`) no longer counts as "still" (the timer ran at
  19-20 m/s off the throttle with a cop alongside).
- On foot while you walk or run only a cop within `bustDistanceFootMoving`
  (7 m) counts, at `bustFootMovingRate` 0.35 (2 s -> ~5.7 s of a cop right
  on you); standing still: 10 m, full rate, as before.
- Still to do: `alertRange`'s fresh recruits can still come from ahead; at
  4-5 stars `starCops` is unchanged (5/6).

Measured with `stars_run` (real keys, autopilot; one run per cell; it
drives badly: wedges, wall hits, runs peds over, so its own crimes raise the
stars mid-run). Ending, time, nearest chasing cop (median):

| stars | sf before | sf after | London before | London after |
|---|---|---|---|---|
| 1 | BUSTED 45 s, 17 m | LOST 27 s (sight), 99 m; LOST 53 s (sight), 87 m | LOST 15 s, 231 m | LOST 13 s, 243 m (x2) |
| 3 | BUSTED 30 s, 11 m | LOST 104 s (sight), 42 m; LOST 104 s (sight), 43 m; after the master merge STILL WANTED 150 s, 11 m (wedged, backed out 7 times) | BUSTED 38 s, 67 m | STILL WANTED 150 s, 34-36 m (x2) |
| 4 | BUSTED 118 s, 10 m | LOST 123 s (distance), 34 m | BUSTED 87 s, 7 m | STILL WANTED 150 s, 33 m |
| 5 | BUSTED 29 s, 11 m | STILL WANTED 150 s, 5 m (wedged) | BUSTED 35 s, 7 m | STILL WANTED 150 s, 26 m |

(Before: master 43b163b, 0 escapes above 1 star in 7 runs. After: the
final tuning; where two runs are given, the first of the 1- and 3-star
pairs ran an earlier tuning (same 1-star margins; 3 stars mid 0 instead
of -0.5). Earlier tunings on this branch, logged in config.lua's
comments, had cops settle ~24 m behind at 4-5 stars and 0 escapes.) In
sf the car loses sight round corners and over crests (2-5 times a run)
and escapes at 1, 3 and 4 stars; in London the autopilot drives long
straight roads and was never out of sight (0 losses in 4 runs), so the
cops held 26-36 m behind for 150 s, not catching up but not losing it.
`stars_run` sanity FAILs in sf (3 of 7 runs after, 1 of 8 before in
London): "max height above ground" 2.8-3.4 m with no flip and under 5
m/s upwards, cresting sf's hills; not ramming.

Real-key checks: `stars_run` sf 3 stars ends on "You lost the cops"
(`logs\20261207-195259-stars_run\modtown_shot_run_end.png`); a play
session (sf, 4 stars) showed "The cops are searching" with a cop 30 m away
over a crest, then a bust while pinned against a wall by a cop (pressing
UP, 3.4 s with the struggle rate); at 2 stars the escape count ran down
instead of resetting. `foot_alongside` (new): a cop held 4 m beside a
sprinting player for 3.5 s: not busted (timer 1.2 of 2.0 s), then busted
0.8-0.9 s after stopping (sf, London); controls `to=stand` and `to=old`
BUSTED after 2.0 / 2.1 s (FAIL as they should). Shots `fa_alongside`
(cop beside the running ped), `fa_busted`.

Open:
- Escaping 4-5 stars is now possible by the numbers (sf 4 stars escaped
  once; cops no longer close in while you drive) but still unproven by a
  person. London's long straight roads keep you in sight: a skilled
  driver has to turn off them. If it's still too hard, lower
  `carSightRange` or make `copChaseOver` more negative at 4-5 stars.
- `stars_run`'s autopilot wedges and drives into cops, so its 4-5 star
  numbers say more about crashing than escaping; its "max height" sanity
  check fails on sf's crests.
- Stock speeding pursuits (the game's own cops chasing a fast car) aren't
  a crime; a long chase still adds stars (up to 3).
- Ramming at 4-5 stars is capped at 20 m/s near a slow car, and on the
  move by `copChaseOver` (above); whether that still feels aggressive
  needs a person to play it.
- Backup cops are steered to you from wherever they are and take odd
  routes from far away.
- The tests steal with `api.enterCar()` (instant takeover), not the
  carjack's real E.
- `onfoot_parked` used to FAIL about 1 run in 3: E took a queued traffic
  car nearer by body than your old car. Fixed on cop-steal (E scores your
  own cars `enterOwnBonus` nearer); the scenario now also re-walks when
  traffic knocks the ped down on arrival. 5 of 5 PASS.

London car escapes and respawn anchors (london-escape branch,
2026-12-08):

- Why London never escaped above 1 star: partly the test. `stars_run`'s
  autopilot commits crimes (`ped_hit`, `cop_ram`, `traffic_hit`) and the
  long-chase star adds more, so London runs started at 2/3/4 stars ended
  at 5/5/5 (STILL WANTED, STILL WANTED, BUSTED; 0 sight losses). Now
  `_pin` holds the stars (`maxWanted`). Pinned on master's tuning a
  straight-on 2-star London run escaped (68 s, by sight); 3 and 4 stars
  didn't (nearest cop 37-45 m at the median, never out of sight).
- The real London problem: turning off doesn't break sight for long. With
  an autopilot that turns at junctions (`_turn`) the line broke 11 times in
  a 2-star run and the cop that came round the corner 17-56 m behind saw
  the car again every time within 0.2-2.3 s, looking straight down the
  next road (sight range 120-130 m).
- Changes, London only (`cityTuning.london` in config.lua, applied per
  level by the new `citytune.lua`; sf's values are untouched):
  - `carSpotRange` 55/60/65/70/75 m (new, copsight.lua): once the cops
    have lost sight of your car, a cop has to come this close to spot it
    again (keeping you in sight still works out to `carSightRange`).
  - `copChaseNearOver` / `copChaseOver` / `copChaseFarOver` a bit more
    negative (3 stars: -2 / -1.25 / -3 m/s, sf -1.5 / -0.5 / -2.5): a car
    driven cleanly opens a gap to turn off in.
  - `carSightLoseTime` 5 s (sf 6): 7.5 / 10 s unseen after the search at
    3 / 4 stars (the 3-star turn runs' longest unseen spells were 9.1-9.4 s
    against 9 s needed).

  Measured with `stars_run` (`-TimeoutSec 260`, pinned stars, one run per
  line; `_turn` changed once mid-way to turn only with the nearest cop 45 m+
  behind, the "before" turn runs below use that version except where
  marked "old turn"). Ending, time:

  | city, driver | stars | before (master tuning) | after |
  |---|---|---|---|
  | London, turns (`_pin_turn`) | 2 | LOST 141 s; old turn: STILL WANTED (11 sight losses) | LOST 137 s, 136 s, 108 s; old turn: BUSTED (wedged) |
  | London, turns | 3 | STILL WANTED; old turn: STILL WANTED | 0 of 8: STILL WANTED x5 (cops 7-34 m median), BUSTED x3 (wedged) |
  | London, turns | 4 | STILL WANTED; old turn: STILL WANTED | LOST 34 s; STILL WANTED x3, BUSTED (1 of 5) |
  | London, straight on (`_pin`) | 2 | LOST 68 s | STILL WANTED (1 run) |
  | London, straight on | 3 | STILL WANTED | LOST 134 s (sight lost by range); STILL WANTED x2 |
  | London, straight on | 4 | STILL WANTED | LOST 23 s; STILL WANTED x2 |
  | sf, straight on (`_pin`, unchanged config) | 2 / 3 / 4 | LOST 27 s / LOST 125 s / STILL WANTED | STILL WANTED / LOST 84 s / STILL WANTED |
  | sf, turns (unchanged config) | 2 / 3 / 4 | - | LOST 21 s / LOST 74 s / BUSTED |

  ("after" mixes the three steps above: spot range alone, + chase margins,
  + lose time; every London escape at 3-4 stars came with the spot range
  on.) Before: 2 of 9 London runs escaped, none above 2 stars. After: 3
  of 19 at 3-4 stars (4 stars twice, 3 stars once), 3 of 5 at 2 stars.
  The first London escapes above 2 stars: 4 stars in 34 s with turns (`logs\20261208-211958-stars_run\modtown_shot_run_end.png`:
  "You lost the cops" in a side street) and in 23 s straight on. sf's
  config is unchanged, so sf isn't easier (its runs above: same code path,
  `carSpotRange` nil).
- Respawn anchors for London (`respawnSpots.london`): police (-369.8,
  -318.7) Hyde Park Corner, (990.6, 34.3) east, (-1148.9, -444.0)
  west, (133.2, 546.0) north; hospital (78.6, -56.4), (561.0, -555.0)
  (raised street, y 5), (-781.7, 201.0). Picked with `respawn_anchors
  to=probe` (6 x 6 grid of intersections, the pavement spot each would
  give), all street level, open sky, not water; checked with real
  busted / wasted respawns (`respawn_anchors city=london`: 7 of 7 good,
  shots `anchor_<n>`, `anchor_<n>_top`). (651, 102) was dropped: it put
  the car on the cobbled Thames embankment walk by the river railing.
  `bust_away city=london`: 481 m from the bust, nearest cop 77 m;
  `respawn_level city=london`: on the street; `respawn_spots
  city=london`: 11 of 11.

Open (london-escape):
- London at 3 stars: no escape in 8 turn runs and 1 in 3 straight-on;
  the autopilot crashes and wedges (cops 7-34 m at the median), so it
  never gets the 45 m+ gap a turn needs. Whether a person can is unproven;
  if not, lower London's `carSpotRange` at 3 stars or its
  `copChaseOver`. (Answered by the autopilot-fix driver below: 3 of 3
  pinned London 3-star runs escaped, by sight, 54-131 s.)
- sf's police anchor 3 (-1312.0, 48.2) puts the car 18.9 m from the ped,
  across the road's median (`respawn_anchors` sf FAILs on it; `respawn_spots`
  sf, which measures from the computed spot, doesn't): pre-existing, not
  changed here. (Fixed on chase-balance: the respawn's car placement, see
  "Chase balance".)
- `stars_run` sanity FAIL once in London (max height above ground 12.6 m,
  the car on its side against a wall after the autopilot hit it, no cop
  within 17 s): a ground-probe reading, not a launch.
- `_turn` is still a bad driver (wedges, hits walls, slows to 9 m/s for
  every turn); numbers per cell are single runs and vary a lot (sf 2 stars
  straight: LOST 27 s, then STILL WANTED with the same config).

`stars_run` autopilot (autopilot-fix branch, 2026-12-08/09):

- The autopilot now drives the AI map's road graph (intersections and the
  paths between them), two legs ahead, away from the chasing cops, no
  U-turns / dead ends / winding narrow paths, roads not driven lately;
  turns off only with a cop within 60 m (`_turn`: the other way round);
  crosses intersections by their centre; pure-pursuit steering by key
  pulses (the keyboard steers all or nothing), full speed braking early
  for bends; round traffic and cops; stuck: backs out steering round,
  three times in one spot: a route the other way. Keys are polled every
  30 ms (key lag median 33 ms). All real key presses.
- Before (the old centre-line autopilot, this and earlier branches): 7-14
  "stuck / backed out" in many runs, wall hits up to 13 a run, 11-16 m/s
  average. After: 6 stuck in 30 pinned runs (max 2 in a run), 0-4 wall
  hits, 19-25 m/s average, 28 of 30 runs escaped.
- Sanity check: FAILs only on a flip (roof under the horizon 1 s+), a
  launch (8 m/s+ upwards off the car's own heading, or 2 m+ higher in the
  air than its take-off speed explains) or a teleport (a jump no speed
  explains; the game's own reset of a car in the water is counted, not
  failed). "Max height above the ground" is logged only (sf crests and a
  car on its side against a London wall gave false FAILs). Controls
  `_kick` / `_warp` must FAIL.
- Escapes with stars pinned (`to=<n>_pin`, straight-on default driver,
  `-TimeoutSec 260`, 3 runs per cell; time to "You lost the cops", how):

  | stars | sf | London |
  |---|---|---|
  | 1 | 3/3: 16, 18, 17 s (distance) | 3/3: 11, 11, 11 s (distance) |
  | 2 | 3/3: 20, 19, 22 s (distance) | 2/3: 52 s (sight), 87 s (distance); STILL WANTED 150 s (stuck 2, 5 wall hits) |
  | 3 | 3/3: 40, 41, 23 s (distance) | 3/3: 105, 54, 131 s (all sight) |
  | 4 | 3/3: 48 s (distance), 73 s (sight), 28 s (distance) | 3/3: 39, 37, 29 s (sight) |
  | 5 | 3/3: 71 s (sight), 34, 33 s (distance) | 2/3: 53, 35 s (sight); STILL WANTED 150 s (cop median 55 m) |

  Logs `logs\20261209-000705-stars_run` .. `20261209-010953-stars_run`.
  London 3 stars does escape (3 of 3, 54-131 s, every time by breaking
  sight; cops 41-60 m behind at the median), where the old autopilot got
  0 of 8 turn runs and 1 of 3 straight-on. sf is easy for this driver: the
  chase starts with the nearest cop ~100 m off and not in sight, and at
  36 m/s on sf's long straight roads the capped cops fall back to 150-400
  m (median), so most sf escapes are by distance in 16-48 s even at 4-5
  stars. That says the chase caps (`copChaseOver` etc.) let a clean
  driver outrun cops in sf; whether that's too easy for a person is a
  tuning question (not tuned here).

Open (autopilot-fix):
- sf's start spot gives the autopilot a 100 m lead with no cop in sight;
  a start with cops close behind would measure the chase itself better.
  (Done on chase-balance: `_close`, see "Chase balance".)
- `_turn` still wedges sometimes: London 3 stars `_pin_turn` LOST 92 s
  once, then STILL WANTED 150 s with 24 stuck / 6 U-turns, the car off its
  route on Trafalgar Square's paved plaza, pinned against its wall by a
  cop (`logs\20261209-013016-stars_run\modtown_shot_run_6.png`). The
  route doesn't know paved plazas, and backing out next to a cop doesn't
  free it. (chase-balance: long single-lane paths such as the plaza's now
  score low; see "Chase balance".)
- Runs where the game window keeps losing focus (someone using the
  desktop) are worthless: the game pauses and the car crawls (run-info's
  "lost focus" lines). Check them before reading a run.

Chase balance (chase-balance branch, 2026-12-09):

- New start for `stars_run`: `_close`, a chase already under way. The car
  is put on its road (slid along it so 50 m of road is behind), and once
  two cops chase, the two nearest are put 25 and 38 m behind it on that
  road, facing it; car and cops start at 15 m/s (shot `close_start`). The
  old start measured the run-up more than the chase (sf: ~100 m lead, no
  cop in sight).
- With cops close behind, sf on master's tuning was far too hard: cops
  held 20-45 m back at every level (median), each bend the car slows for
  let them close again, and round a corner the following cop saw the car
  again within a second (sight range 110 m+, no spot range in sf). 1-2
  stars escaped 2 of 6 (84-97 s), 3 stars 0 of 3.
- sf tuning (`cityTuning.sf`, London untouched): `carSpotRange` 40 / 45 /
  55 / 65 / 75 m (once they've lost sight of you, a cop must come this
  close to spot you again, as in London), chase caps `copChaseNearOver`
  -6 / -5 / -3.5 / -2 / -1.5, `copChaseOver` -5 / -4 / -2.5 / -1 / -0.5,
  `copChaseFarOver` -7 / -6 / -4 / -3 / -2 m/s (were -3..-1, -1.5..0,
  -4..-1.5), `carSightLoseTime` 5 s (was 6).
- `stars_run to=<n>_pin_close`, 3 runs per cell, `-TimeoutSec 260`;
  ending, time:

  | stars | sf before (master tuning) | sf after | London (unchanged tuning) |
  |---|---|---|---|
  | 1 | LOST 97 s (distance); STILL WANTED x2 | LOST 12, 12, 12 s (sight) | LOST 39, 92 s (sight), 118 s (distance) |
  | 2 | LOST 84 s (sight); STILL WANTED; BUSTED 40 s | LOST 13, 13, 13 s (sight) | LOST 81, 111, 81 s (sight) |
  | 3 | BUSTED 66 s; STILL WANTED x2 (trial: BUSTED 55 s) | LOST 122, 128 s (sight); BUSTED 40 s | LOST 57, 103, 85 s (sight) |
  | 4 | LOST 128 s (sight); BUSTED 129, 106 s | LOST 140, 89 s (sight); STILL WANTED | LOST 60 s (sight); STILL WANTED x2 |
  | 5 | BUSTED 58 s; STILL WANTED x2 | LOST 90 s (sight); BUSTED 69, 108 s | LOST 63, 62 s (sight); STILL WANTED |

  Logs `logs\20261209-021458-stars_run` .. `025256` (before),
  `025623` .. `031907` (after). The first four "before" runs (1 star x3,
  2 stars x1) ran on hook DLL 213518b4, every other on 1ac826c1 (another
  session installed it at ~02:20; `run-info.txt` now names the DLL).
  Every after-run escape is by sight. At 1-2 stars the cops fall back to
  ~50 m in the first 6 s and the car drops out of sight over the first
  crest: lost at the same spot every run (the sf start is one road; the
  route afterwards is mostly the same). At 3-5 stars the autopilot hits
  the same object at (-110.6, -175.5) ~30 s in (jolt 25-27 m/s, 22 m/s,
  on its route) in most runs and wedges 3-21 times a run, so the cops
  catch up: these times say as much about the driver as the tuning.
  4 stars: one `before` run flipped the car (it rammed a stopped cop and
  went onto its nose, `run_tilt`), one 5-star run drove into the bay
  (sanity FAIL "flip" both times: the autopilot, not ramming cops).
- `_turn` on Trafalgar Square (London): legs along a long single-lane
  path (half width 3 m, 100 m+: path 592 round the plaza) now score -3, so
  the route keeps to the roads. `stars_run to=3_pin_turn_seed8623
  city=london` (the seed of the wedged run): LOST 105 s, 0 stuck, path 592
  not taken; a random-seed `_turn` run: LOST 147 s, path 592 not taken,
  stuck 4 times elsewhere (a 32 m single-lane link near (766, 338),
  which the -3 doesn't cover: it's under 100 m). One run each, so this
  shows the plaza is avoided, not that `_turn` never wedges.
- London close start on master's London tuning (unchanged here) is in
  the table's last column: 1-3 stars escape every run in 39-118 s, 4-5
  stars escape 1 run in 3 (60-63 s) and are still wanted after 150 s in
  the others, with cops 9-22 m behind (median). 3-5 stars match the aim;
  1-2 stars are slower than "under 40 s" (only one run of six was), but
  the brief was London only if clearly off and never harder at 2-3, so
  London's tuning stays (see Open).
  London runs to 03:41 used DLL 1ac826c1, from 03:43 b72b84eb
  (another session installed it at 03:42). Three London runs at 03:36-03:39
  froze while loading the city (window not responding, killed after 15 s,
  before any mod code ran a frame) while the other session was busy; they
  were re-run.
- sf police anchor (-1312, 48.2): the car wasn't misplaced by the anchor
  but by the respawn: `doRespawn` placed the rebuilt car with
  `ICS:SetMatrix` only, so the physics swept it from where `ReInit` left
  it and a wall on the way pushed it 15.5 m sideways, across the median
  (kerb spot (-1324.0, 105.7), car at (-1308.4, 105.7) from the first
  frame). The respawn now places it like a car switch (`vehCar:Reset` at
  the spot, then the matrix: `placeRebuiltCar`). `respawn_anchors` sf 6 of
  6 (anchor 3: car 5.0 m from the ped, at the kerb, shot `anchor_3_top`),
  London 7 of 7; control `to=3 cfg=switchResetPhysics:false` FAILs (18.9
  m, as before).
- `copsteal_stopped`'s target must have a clear run to drive off in (30 m
  ahead, 20 m at 25 degrees each side, no traffic 12 m ahead): sf now
  skips cop #16 (facing a building, "ahead blocked at 18.2 m") and 6 others
  and takes #1; sf PASS 4 of 4 runs that reached the game (20.1-20.9 m
  in 2 s, turned 54-90 degrees; a fifth lost its log to the runner's file
  lock, since fixed), London PASS.
- Regression set after the changes (DLL b72b84eb): smoke, onfoot,
  onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
  wanted_busted, wanted_escape, wanted_many london all PASS, no RESULT
  FAIL, no focus loss; respawn_anchors sf 6/6 again; one more sf 3-star
  close run BUSTED 96 s (16 wedges).

Open (chase-balance):
- At 1-2 stars sf is now easy in the sense of "lost at the first crest
  you clear at full speed"; whether a person finds 12 s too quick is a
  play-test question (raise sf `carSpotRange` at 1-2 stars to make it
  longer).
- The autopilot drives into a fixed object at sf (-110.6, -175.5) on the
  close-start route and wedges a lot at 3-5 stars; it has no probe for
  static obstacles on its route. (low-star-balance: palm trees on a
  median; it drives beside medians now, see below.)
- 3-star sf: 2 of 4 runs escape (122-128 s, just over the 40-120 s
  aim), 2 busted (40, 96 s), mostly after autopilot wedges.
- London 1-2 stars take 39-118 s with a close start (aim: under 40 s).
  Making them easier would mean a London `carSpotRange` / chase cap change
  at 1-2 stars; not done here. (Done on low-star-balance, below.)

Low-star balance (low-star-balance branch, 2026-12-09). Aim: 1-2 stars a
short but real chase, most runs lost in ~20-45 s.

- Why sf was 12 s: with sf's chase-balance margins (-6 / -5 / -7 m/s at 1
  star) the cops fell back to ~45 m in the first 6 s, and once out of sight
  a cop had to come within 40 / 45 m (`carSpotRange`) to see you again, so
  the first crest (at -312, -664) lost them for good: 5 s unseen after the
  search began (it begins within a second: the cop is ~25 m from the last
  known position). London 2 stars was slow because the cop following kept
  re-spotting the car 37-50 m behind (spot range 60 m) on its long streets.
- Changes (`cityTuning`, 3-5 stars untouched in both cities):
  - sf 1-2 stars: `carSpotRange` 55 / 55 (was 40 / 45; 3 stars is 55),
    `copChaseNearOver` -5 / -4.5, `copChaseOver` -4 / -3.5,
    `copChaseFarOver` -6 / -5.5 (were -6/-5, -5/-4, -7/-6): the cop
    cresting the hill 41-46 m behind sees you again; you lose it later.
  - London 1-2 stars: `carSpotRange` 45 / 50 (was 55 / 60), the chase
    margins as sf's 1-2 star ones (were -3/-2.5, -2/-1.5, -4/-3.5).
  - Tried and dropped: London `carSightRange` 100 / 105 at 1-2 stars (2
    stars 54, 80, 123 s: no better).
- `stars_run to=<n>_pin_close`, `-TimeoutSec 260`; time to "You lost the
  cops" (all by sight unless marked). `_start1`: the other start spot
  (sf: the waterfront road north of (-41.7, 25.4); London (78.6, -56.4)).
  "Before" is master's tuning; the start-spot "before" runs used this
  branch's autopilot (copied into a master checkout, `..\low-star-base`).

  | city, start | stars | before (master tuning) | after |
  |---|---|---|---|
  | sf | 1 | 11.9, 11.6, 11.5 | 44.9, 42.2, 46.5 |
  | sf | 2 | 12.6, 13.0, 12.6 | 33.8, 30.2, 33.4 |
  | sf `_start1` | 1 | 20.8 | 22.8 |
  | sf `_start1` | 2 | 24.0, 20.8 | 24.2, 22.0 |
  | London | 1 | 38.3, 38.3 (both by distance) | 23.7, 39.3, 37.8 |
  | London | 2 | 98.3, 108.9, 55.9 | 51.6, 43.2, 41.2 |
  | London `_start1` | 1 | 71.7 (distance), 32.4 | 90.9 |
  | London `_start1` | 2 | 75.0, 112.4 | 64.0 |

  Hook DLLs (`run-info.txt`; other sessions installed new ones during the
  round): the sf and London default-start "before" runs b72b84eb; sf 1
  star's first "after" run 928b748a; everything else 8481747f. sf's first
  1-star "after" run (44.9 s) had an earlier driver (a lane on every road
  12 m+ wide). Trial runs not in the table (`logs\20261209-1*`), all with
  the autopilot driving London's inner lanes (dropped, below): London 1
  star 34-99 s, 2 stars 43-123 s (spot 55 / 60 or 45 / 50, sight range 120
  or 105); a London 1-star "before" 38.8 s; sf start spots that were
  dropped (below). Unpinned 1-star runs (a crash raised
  them to 2): sf 42.5 s, London 39.3 s. sf's 1-star runs are longer than
  its 2-star ones by the route: at 1 star the cop re-spotted the car at
  the crest and followed to the next sight break at ~41 s; at 2 stars a cop
  fell out of sight range (120 m) at ~30 s.
- 3 stars after the change (tuning unchanged; the driver is new, see
  below), `to=3_pin_close`: sf LOST 49.1, 70.3, 48.3 s (chase-balance:
  122, 128 s, BUSTED 40 s, mostly wedges); the seed of a wedged run
  (`_seed14014`): 38.1 s, 0 stuck, where the old driver took 142.8 s with
  12 stuck. London LOST 90.9, 111.3, 57.2 s (chase-balance 57, 103, 85 s).
  `_turn` London 3 stars: STILL WANTED 150 s, LOST 129 s, 0 stuck in both.
  So 3 stars isn't easier by tuning; sf's shorter times are the autopilot
  no longer wedging (`_noprobe`, the old driver, same DLL: LOST 87.1 s with
  9 stuck, STILL WANTED 150 s with 12 stuck / 14 wall hits).
- Autopilot wedges (`chase.lua`): sf's waterfront road (paths 258/259/304)
  has a grass median with palm trees every ~20 m right on the AI map's
  centre line, which the autopilot drove (it hit (-110.6, -175.5),
  (-106, -155.6), (-101.3, -135.9), (-88.8, -95)...). Rays don't see the
  trees (lua-api-notes). Now on a road with a median (both inner lanes
  3.2 m+ and at most 0.35 of the half width off the centre: 37 sf paths,
  no London ones) it drives the inner lane on the traffic's side; it
  remembers fixed objects it hit hard and steers round them; short
  single-lane links (half width 3 m, under 100 m: London 250 / 252 near
  (766, 338), where `_turn` wedged) score -1.5; the close start puts car
  and cops beside a median, not on it. Stuck (backed out) per run, sf 3
  stars: 16, 8, 3 (chase-balance), 12, 9, 12 (old driver on this branch's
  DLL) -> 0, 2, 1, 0; sf 1-2 stars 0 before and after; London 1-3 stars 0-1
  before and after; London `_turn` 3 stars 4, 24 (chase-balance) -> 0, 0.
  Tries that didn't work: a lane on every road 12 m+ wide (hit something
  at the sf start road's crest); taking London's inner lanes as medians
  (kerbside walls: 3-star wall hits 0-2 -> 3-8 a run, 2 of 3 STILL WANTED).
- HUD stars: checked at the moment they change (`stars_climb` 0 -> 1 -> 2
  -> 3, `stars_run` unpinned 1 -> 2 in sf and London, shots 0-0.5 s after):
  the HUD showed the new level every time (`stars_run` now logs `SHOT
  stars_<a>_to_<b>` and the HUD text at each change). No lag found; where
  it was seen before isn't recorded.
- Regression set (DLL 8481747f): smoke, onfoot, onfoot_keys,
  onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
  wanted_escape, wanted_many london, copsteal_stopped, copsteal_london,
  stars_climb all PASS, no RESULT FAIL, no focus loss.
- Again after merging master 3fdd217 (ped-life), DLL 8481747f, no focus
  loss, all PASS with no RESULT FAIL: the regression set, copsteal_stopped,
  copsteal_london, stars_run 1/2_pin_close sf (44.1 s, 33.1 s) and London
  (40.1 s, 43.3 s), all lost by sight, 0 stuck.

Open (low-star-balance):
- sf 1 star on the default start (42-47 s) is at the top of the aim and
  hinges on the cop re-spotting the car at the first crest 41-46 m behind
  (spot range 55): at 40-45 m it was 12 s. A person who takes the crest
  differently gets either. Play-test it.
- London 2 stars from the default start is 41-52 s (was 56-109), but from
  start 1 London stays slow (1 star 32-91 s, 2 stars 64-112 s, before and
  after, one "after" run each): much of a London chase is the autopilot
  slowing to 8-11 m/s for bends with the cop 30-50 m behind and in sight.
  More runs per cell would tell whether London needs more (a shorter
  `carSightLoseTime` or spot range at 1-2 stars).
- One sanity FAIL: a first sf start spot (-745.8, 48.3) on one of sf's
  steep hills hopped the car over a crest ("launch" 9.5 m/s); replaced.
  sf start 2 (-651.3, -737.6) gave a poor close start (one cop chasing
  after 8 s, put 9 m behind); not used in the tables.

### Stealing police cars

Results (2026-12-07, cop-steal branch, test bed with the modtown hook):

- `copsteal_stopped` sf PASS 3 of 4 (the miss: a bus pinned the car
  during the LEFT check, now retried once), London PASS 2 of 2 after the
  eject-to-kerb fallback: real E takes the vpcop in 0.67-0.72 s, the
  officer gets out at the driver's door and stays watching 3-5 m off,
  real UP drives it 13-21 m in 2 s, LEFT turns it 56-88 degrees,
  `cop_car_steal` counted (2 stars), the stolen cop is never in pursuit,
  targeted or capped while you drive it (hidden ~28 km away), and comes
  back on duty after a busted respawn. Shots `cs_in_car`, `cs_turn`.
- `copsteal_chasing` PASS 2 of 3 (the miss: the only stopped chaser sat
  37 m off; now up to 45 m counts): the stolen chaser leaves the chase,
  others keep chasing, 2 stars.
- `copsteal_moving` PASS; controls `copsteal_stopped to=off` and
  `copsteal_moving to=fast` FAIL as they should.
- Regression set, carjack scenarios and `stars_cops` all PASS.
- `onfoot_parked` (own car preferred): E chose the old car in every run
  where it was in reach (19 of 19 across five batches), with a queued traffic
  car nearer by body (0.35-0.64 m vs 0.35-1.06 m) in most of them. The
  last batch of 5 PASSed 5 of 5; earlier misses were the walk back (the
  ped knocked down out of reach, or stuck against queued traffic), now
  handled by the scenario re-walking and sidestepping.

Results (2026-12-07, copcar-polish branch):
- Cars thrown off their spot after a takeover are fixed at the root (car
  switches swept the physics from the old spot; see lua-api-notes,
  `switchResetPhysics`): `copsteal_stopped` London (#19) 0.1 m from where
  it stood, sf `to=cop1` 0.5 m; controls `to=noreset` thrown 50 m / 35 m
  (FAIL as they should).
- `copsteal_siren` sf PASS: G turns light bar and siren on, off, on;
  getting out turns it off. Shots `cs_siren_on_chase` (bar lit),
  `cs_siren_off`. Not yet run: `to=nokey`, `to=horn`, London.
- Regression set cut short for a play session: smoke through
  wanted_escape PASS; `wanted_many` London, `onfoot_parked`,
  `carjack_light`, `copsteal_chasing`, `copsteal_moving` not rerun.

Open:
- The stolen cop is gone until you're busted or wasted: steal many and
  the city runs short of cops (sf has 19, London 20). Nothing brings one
  back while you play on.
- Siren: G (`sirenKey`) toggles light bar and siren sound in a stolen
  police car (stock MM2's horn key H does the same); it goes off when you
  get out, switch cars or respawn. `sirenYield` (on by default since
  hook-yield, needs the modtown hook) brakes kerb-lane traffic ahead
  within 50 m with the AI speed cap, eases it up to 3.5 m sideways
  towards its own kerb (`SetSideOffset`, room checked with a ray), stops
  it, and lets it ease back and drive on once you're past or the siren is
  off (`siren_yield`). A car in the lane next to the kerb lane stops in
  its lane, then moves over into the kerb lane once that's clear beside
  and behind it (`sirenInnerShift`, cop-siren-yield); kerb-lane cars coming
  up behind it brake. Lanes further in only slow and stop. The siren
  sound's on/off state can't be read from Lua (only what the mod asked
  for). No police radio; other cops don't treat you differently.
- The officer thrown out only stands and watches; it doesn't chase you on
  foot (one getting out of a chasing car does: "Cops on foot"),
  call it in or react to being run at. It's put away 80 m from you or
  after 120 s.
- Stealing a chasing cop's car works when it has stopped near you on
  foot, but the bust timer still runs (on foot, 10 m, 2 s): you have to
  get there fast.

### Driving traffic cars (traffic-feel branch, 2026-12-09)

A play-tester found two problems with stolen traffic cars: kerbs stopped
them like walls, and in a bus the chase camera sat inside the bus.

- **Kerbs.** Root cause: traffic cars' collision bounds sit much lower
  over the wheels than the stock car whose suspension the generated tuning
  copies (vpbullet 0.37 m; the taxi 0.04 m, ultrasport 0.16, compact /
  cooper 0.23), and they are flat-bottomed boxes. On the player car's
  suspension (the body sags ~0.1 m) the taxi drags its bound on the road
  and its bottom edge meets the kerb face. Fix: `make-traffic-tuning.ps1`
  also writes every traffic car's bound to `mods\bound\` with the
  vertices below the template's clearance lifted to it (quads split into
  triangles); `-KeepBounds` is the old way. The same file is the AI car's
  bound: knocked traffic still sits on the road (`traffic_hit` shot), as
  ambient cars ride on their AI data's springs.
- `kerb_hit` (new): 0.15 m kerbs, 10/20/30 m/s at 15/30/45 degrees, speed
  as a % of a run along the road at the same moment, and whether the car
  got onto the pavement:

  | city, car | old bounds | lifted bounds |
  |---|---|---|
  | sf vpbullet (stock control) | 9/9 climbed, 111 % | 9/9, 111 % |
  | sf va_taxi_f | 0/9, 73 % (37 % at 10 m/s 45 deg, 14 % 0.6 s on) | 9/9, 98 % |
  | sf va_compact_s / va_cooper_l | 8/9 each, 100 / 98 % | 9/9, 101 / 100 % |
  | sf va_sedans_s | 9/9, 100 % | 9/9, 100 % |
  | sf va_bus_f | 8/9, 97 % | 8/9, 97 % |
  | London vpbullet | 9/9, 109 % | 9/9, 99 % |
  | London va_taxi_f | 0/9, 72 % (7 % 0.6 s after 10 m/s 45 deg) | 9/9, 100 % |
  | London cooper / compact | 9/9, 98 / 101 % | cooper 9/9, 97 % |
  | London va_ddbus_l / va_cab_l | - | 9/9, 99 % each |

  (Over 100 %: the stock car speeds up onto the pavement's slope and the
  control slows a little in the junction ahead. The bus's miss is a
  glancing try that ended 0.3 m past the line, old and new.) The taxi was
  the wall; the others only lost the odd glancing high-speed try on these
  0.15 m kerbs, more on higher ones.
- **Cameras.** The change-view key cycles NearCam, PovCam (bumper) and
  FarCam; all three were vpbullet's, so in the bus NearCam was 5.4 m
  behind its centre, inside a body reaching 7.35 m back. The generator now
  places each camera from the car's bound: the chase cameras the same gap
  behind its rear (x 1 + 0.35 (h-1)), height x (1 + 0.9 (h-1)), look-at
  point x (1 + 0.75 (h-1)), trailing distances with them, where h is the
  car's height over vpbullet's (0.85-3); the bumper camera the same way
  back from its front bumper and up. The stock vpbus / vpddbus cameras
  were the yardstick (bus NearCam 11.3 m back, 3.3 m up; vpbus 10.3,
  3.25). `cam_view` (new) screenshots each camera with real C taps: bus,
  double-decker, delivery truck, Eurocargo, eurovan, compact, cooper and
  vpbullet in sf and London (`cv_<car>_<n>_<camera>`); small cars barely
  change (compact NearCam 4.5 m back instead of 5.4 m).

Open:
- ~~`CarSim.Size` after a steal is the previous car's~~ fixed in the
  modtown hook (hook-yield): `vehCar::Init` set it before the new model's
  bound was loaded; the hook now refreshes it after
  `vehCarModel::InitBound` (`car_size`, see lua-api-notes).
- Tall vehicles in NearCam still fill the lower third of the screen (as
  the stock buses do); the delivery truck's camera sits just under its
  roof line. Tune `$camHeightScale` if play-testers want more.
- Kerbs higher than 0.15 m weren't found near the test spots; a car's
  lifted bound still meets kerbs over ~0.27 m (as vpbullet does).
- DashCam isn't in the C cycle; its file is generated but unchecked.

### Hook: car size, traffic yield and siren pull-over (hook-yield branch, 2026-12-09)

C++ (in `mm2hook/modtown.patch`; DLL md5 b72b84eb2accc6e2831b6904d64663cc,
was 213518b494ef54ee4290bf122044a1d7, backup
`..\mm2hook-backup\dinput.modtown-pre-hookyield.dll`):
- `CarSim.Size` refreshed after `vehCarModel::InitBound` (it was set in
  `vehCarSim::Init`, before the new model's bound existed, so it lagged
  one car). `car_size`: old DLL a stolen va_bus_f read (2.03, 1.17, 5.04),
  8.78 m off its bound; new DLL start car, va_bus_f, va_taxi_f (sf),
  va_ddbus_l, va_compact_s (London) all 0.00 m off.
- `aiVehicleSpline:SetSideOffset/ClearSideOffset/.SideOffset` (shift a
  traffic car's solved matrix sideways, for pulling over) and `.HornState`.
- Truncated thunk addresses fixed: `GetBrakesVal` 0x52DA00, `Speed`
  0x551C70, `CurrentRoadId` 0x551BF0, `aiVehicleInstance::GetEntity` 0x552F50.
- A car the speed cap held at a stop now sets off again when the cap goes
  (`RestartAfterCap`). Before, a car stopped mid-block in a junction's
  approach stood there for good (its AI brakes with -v²/2d, 0 at v = 0):
  `siren_yield` sf van (path 152) and London diesel (path 344) still at
  0 m/s 10 s after G off with the light green, every run; with the fix the
  same cars drive on 0.9 s and 2.9 s after G off.

Mod:
- Siren pull-over (`sirenYield`, on): see "Stealing police cars".
  `siren_yield` with the siren vs the controls (same spot, same car):
  sf sedan 18.2 m/s before G, braking at once, stopped 3.1 s after G, slid
  1.51 m to the right kerb, drove on 1.5 s after G off; `to=off` 18.2 ->
  19.0 m/s, never stopped. London diesel 17.0 m/s, stopped 2.8 s after G,
  2.37 m to the left kerb (the ray keeps it 0.3 m off the kerb face),
  drove on 2.9 s after G off; London sedan (earlier spot) `to=nokey` held
  23 m/s until the junction (3.9 s), then braked for the light and the
  cop car ran into it. Before the London pull aimed at the kerb on its own
  side of the road it slid a car 3.5 m into the oncoming lane (the path's
  sidewalk rows don't follow its lane sides in London).
- On-foot yield (`yieldUseHook`, hook speed cap since hook-bindings) now
  retries a busy horn (`yieldHonkRetry`) and counts horns heard
  (`HornState`). `traffic_yield` sf / London: stops with its bumper 2.5 m
  from you, 1 honk, horn played 1, heard 1; `to=off`: drives through you
  (health 24).

Open:
- ~~The restart kick makes a car released short of a red light roll up to
  the line~~ held by the hook since cop-siren-yield (below).
- ~~Only kerb-lane cars pull over; no yielding for cops' sirens~~ see
  cop-siren-yield below. Still none in the oncoming lanes.
- Why loading the horn wave from Lua froze the game isn't pinned down
  (lua-api-notes); the mod uses the car's own horn instead.

### Pedestrian life after a carjack (ped-life branch, 2026-12-09)

Two changes. The jacked driver used to walk ~30 m and stop, or vanish.
Now it stays around as a pedestrian. Startled peds that are already
walking away from the car now run.

- **Can the driver be handed to the city's ped AI? Not from Lua.**
  `aiPedestrian` is read-only. `AIMAP:AdjustPedestrians` only deals
  free peds onto paths you've just come near, at random spots. The C++
  it would take is listed in docs/lua-api-notes.md: a "place this ambient
  ped on path/side/distance" binding and a model/outfit reader, so the
  driver could be swapped for a matching ambient ped at the kerb.
- **What it does instead** (`carjackDriverStay`, carjack.lua, kerb flee
  only). After the flee the scripted driver keeps walking the pavements:
  - It hops to the next pavement at junctions, with the traffic checks
    it already had.
  - Once past its run, "away from you" no longer counts. Hops may reach
    `carjackWanderHop` (28 m), turn a corner, and climb
    `carjackWanderSlope` (0.4 m per m), which sf's hills need.
  - At a dead end it turns back.
  - It dives aside (the stock dive, moved by us) when you drive or
    sprint at it (`carjackDriverDodge*`), then walks back to its
    pavement and on.
  - It is put away only out of your sight 60 m off
    (`carjackDriverStayHide`), or 160 m off even in view
    (`carjackDriverStayFar`), or after 900 s.
  - When the pool of 3 runs out, the driver you can't see (or the
    farthest) is the one reused.
  - The control (`carjackDriverStay = false`) is the old behaviour:
    put away out of sight 35 m off, at 80 m or after 60 s, and "walk
    30 m, then stand".
- **Startled peds run** (`pedStartleRun`, peddodge.lua). A ped startled
  by a carjack that is walking (WALK) with its heading pointing away
  from the car (dot >= 0.2) gets its own RUN sequence. Its AI keeps
  steering it along its way. After `pedStartleRunDist` (15 m) or 4 s
  it gets RUN_WALK. Its AI also ends the run by itself at a crossing.
  The rest dive or brace as before. BACKUP can't be used: from Lua it
  stalls at frame 0 (`ped_run_probe`).
- **`carjack_flee`, 4 jacks a run, each watched 30 s**, with the default
  config against the control (`cfg=carjackDriverStay:false,pedStartleRun:false`),
  on DLL 8481747f:

  | | Driver there at 10 s | At 20 s | At 30 s | Mean distance from the car at 30 s |
  |---|---|---|---|---|
  | sf, new (3 runs) | 11/11 | 11/11 | 11/11 | 34 m |
  | London, new (3 runs) | 12/12 | 12/12 | 11/12 | 60 m |
  | sf, control (3 runs) | 10/10 | 6/10 | 6/10 | 49 m |
  | London, control (3 runs) | 12/12 | 11/12 | 11/12 | 53 m |

  - Where the drivers were at 30 s:
    - New: 22 of 23 still walking (phase along / tokerb). One was put
      away out of sight at 21 s, 58 m off.
    - Control: 12 of 22 standing frozen ("stand"), 5 walking, 5 put
      away out of sight at 12.8-18 s.
  - Earlier runs on DLLs b72b84eb / 928b748a, before the hop relaxing:
    sf 16/16 and London 12/12 drivers still there at 30 s. Back then
    the sf drivers paced to and fro at dead ends (11-19 turn-backs a
    run). With the relaxed hop there were 0-2 a run.
  - Startled peds (stock peds within 15 m of the car, followed for 8 s):
    - New: sf 8 of 21 and London 22 of 51 ran. 37 of 72 got 5 m+
      further from the car by 6 s. Mean distance from the car went
      8.3 -> 16.1 m (sf) and 9.8 -> 19.0 m (London).
    - Control: 2 of 42 ran (their own AI). 17 of 42 got 5 m+ further.
      Mean distance went 9.4 -> 14.1 m (sf) and 11.6 -> 14.4 m (London).
  - `to=4dodge`: E out at 15 s and sprint (real UP + SPACE) at the
    walking driver from 10 m ahead. It dived in 3 of 4 tries in each of
    2 runs. Each miss was crossing a road at the time (no dodge then).
    Shot `cjf_dodge_3`: the driver lying on the pavement beside you.
  - Screenshots:
    - `cjf_e_1` (London, new): the driver walking the pavement 30 s on.
    - Control `cjf_e_1` (sf): the driver standing frozen.
    - `cjf_a_1` (London, new): startled peds running along the
      pavement.
  - FAILs seen:
    - Flee summary FAILs (2.4 and 3.2 s per jack on the road):
      - In one London jack the test's road classifier read the kerb as
        294 m off (map data), so a driver on the pavement (screenshot
        `cjf_c_4`) counted as on the road for 11 s.
      - In the dodge run, drivers crossing at junctions while walking on
        pushed the 12 s on-road average over 2.2 s.
    - Carjack FAILs in sf, new and control alike: the ped stopped 1.6-1.8 m
      short of a bus and E took another car, or nothing. That is the
      test's walk-up, not this branch.

- Regression (DLL 8481747f, no focus losses), all PASS: smoke, onfoot,
  onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
  wanted_busted, wanted_escape, wanted_many london, carjack_light (sf,
  London), carjack_cop, carjack_nocop, carjack_moving, ped_dodge (5 of 6),
  copsteal_stopped to=flee (the officer still walking at 23.6 m),
  carjack_flee to=4dodge.

Open:
- Lua can't turn a stock ped. Peds walking towards the car still only
  dive or brace, and the driver can't become a real city ped (C++ above).
- The staying driver crosses roads at junctions on its own traffic check,
  not at the lights.
- Cars pass through it, as before. When it is put away it isn't faded:
  that happens only out of sight or 160 m off.
- The "on the road" judgement in `carjack_flee` is unreliable on some
  London paths (kerb 294 m) and narrow sf streets.

### Traffic yields to chasing cops, red-light hold (cop-siren-yield branch, 2026-12-09)

C++ (in `mm2hook/modtown.patch`; DLL md5 8481747fdf3c9ed3d8a7c2d10c195cf5,
was b72b84eb2accc6e2831b6904d64663cc, backups
`..\mm2hook-backup\dinput.modtown-pre-copsiren.dll` (test bed) and
`dinput.modtown-pre-copsiren-main.dll` (main folder); the new DLL is
`dinput.modtown-copsiren-v2.dll`, installed in the test bed and the main
folder after the regression below):
- Red-light hold. A car the speed cap let go of short of a light that
  isn't green used to get the game's own kick (2 m/s, approach cut to
  5 m) and roll up to the line; now the hook holds it where it stopped
  until green (90 s at most), then restarts it (`RestartAfterCap`; how
  the AI decides, from the disassembly: lua-api-notes "Red lights after
  the cap"). `aiVehicleSpline.SetRedLightHold`, `.HeldForLight`,
  `:GetJunctionAhead()`. `red_hold` sf (bus 15 m short of a red light,
  light kept red 20 s after the siren went off): hold on, moved 0.53 m on
  red (fastest 0.0 m/s), drove on 0.3 s after green; `to=off` (old
  behaviour) rolled 15.1 m on red at up to 12.3 m/s, to 0.35 m from the
  line (didn't cross: the AI's own brake still stops it there).

Mod:
- Traffic pulls over for AI cops chasing you (`copSirenYield`, siren.lua):
  the 6 nearest pursuing cops within 250 m (not the one whose car you
  stole) each scan a strip ahead of them, 15-80 m long by their speed,
  every 0.2 s; cars ahead going their way pull over and stop as for your
  siren, and drive on once no siren is behind them. A cop's yield needs
  the car to get at least 0.8 m out of its lane (else it would only stop
  in the cop's way). `cop_yield` sf: sedan 15 m/s, yielded 0.07 s after
  the cop came within range, 0.0 m/s and 1.78 m over when the cop passed
  at 33 m/s, drove on 3.1 s later; `to=off`: never yielded (it stopped
  only because the cop was in its lane, 0.14 m off its line). London
  (Eurocargo truck, 6.8 m/s): 0.91 m over, stopped; the cop then clipped
  it as it passed and shoved it 3 m onto the pavement (see Open). Cost per
  scan round (all cops): sf 2.6 ms avg, 5 ms max (54 rounds); London
  2.6 ms avg, 26 ms max (83 rounds; the max is one round, probably a GC
  step). Every 0.2 s, so ~0.4 % of the frame time on average.
- Inner lane (`sirenInnerShift`): `siren_yield to=inner` sf: a car in
  the inner lane stopped, then moved 2.6-4.0 m over into the kerb lane
  (stopped mid-move when something came up beside it; 1 car behind it
  braked), drove back on 2.2-3.7 s after G off; London 1.7 m (stopped
  mid-move), drove on 0.9 s after; `to=inner_off`: stopped in its lane
  (0.05 m over). The kerb lane is now found by the nearest pavement:
  London numbers it 0 (sf: the last), and a London kerb-lane car taken
  for an inner one was moved 3.8 m out into the road (first try).
- `red_hold` London: stopped 6.7-7.5 m short, held 8 s on red (0.00 m
  along its heading), drove on 0.3 s after green; final sf `to=off`
  rolled 6.9 m on red to 0.3 m from the line.
- Stopped short of a red light, a yielding car slides back into its lane
  where it stands (no roll up) and the hook then holds it.

Regression on the final DLL after merging master (low-star-balance,
ped-life): smoke, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit,
onfoot_jump, ped_variety, wanted_busted, wanted_escape, wanted_many
London, siren_yield / traffic_yield / car_size / cop_yield / red_hold sf
and London, siren_yield to=inner sf and London, to=inner_off: all PASS
with their RESULT ok lines, no focus losses; the controls `cop_yield
to=off` (never yielded) and `red_hold to=off` (rolled 14.9 m on red)
FAIL as they should.

Open:
- Its rail stays in its own lane while a car is moved over into the kerb
  lane, so the mod brakes kerb-lane cars behind it (cap), but traffic
  that turns into the kerb lane ahead of it isn't checked.
- ~~Cops' yields only for traffic going the cop's way; none in oncoming
  lanes.~~ oncoming-yield (below).
- ~~A car that pulls over only a little (a wide truck by a near kerb, 0.9 m)
  can still be clipped by a cop driving its lane (`cop_yield` London);
  `copSirenMinPull` (0.8 m) could be raised, untested.~~ The cop is steered
  round it now (oncoming-yield, below); raising `copSirenMinPull` made it
  worse (rear-ended while driving). After a crash the
  hook's `SideOffset` read-back keeps its last value until the AI solves
  again (harmless so far).
- One London `siren_yield` run (11:30) had the car stand after the siren
  went off ("didn't drive on"); not seen again in 4 runs, cause unknown
  (logs then had no junction/hold state; YIELD lines now do).
- `onfoot_jump`'s running jump now reads peak 0.50 m / landed -0.32 m
  (was 0.80 / -0.07): bisected to the test module `yield.lua` alone (the
  mod scripts with master's tests give 0.80); the take-off lands just
  past a kerb edge, so it's key timing in the test, not the jump.

### Car-theft orders (car-jobs branch, 2026-12-09)

The first job loop, combat-free, stock assets only, Lua only (`jobs.lua`;
main.lua got one `require` plus calls in its existing hooks; tunables
`carJob*` in config.lua; `carJobs = false` turns it all off).

- A garage per city (sf: the waterfront boulevard, kerb (-167.3, -624.2);
  London: the Mall by the park, (-13.3, 13.4); picked with `job_spots`:
  60 m clear lane before it, no cop nearby) posts an order a few seconds
  after the level starts: a random labelled model that is in the city's
  traffic right now, not the last one ("New order: a taxi ($1200)", HUD
  line 1). Pay by model in `carJobPay` (700-2500).
- HUD line 2 (refreshed every 0.5 s while not wanted; the wanted stars
  use that line) reads "Taxi: garage 420 m ahead left" (8 directions from
  the camera), "Taxi: you're at the garage", or "Cash $X (N delivered)"
  between orders. The HUD map (when the player turns it on) shows the
  garage as a yellow triangle (`onRenderHudmap` + `Map:DrawIcon`).
  Tried and dropped: `RegisterOpponents` (froze the game once the map was
  shown), `mmArrow:SetInterest` (draws nothing in Cruise), an ImGui
  overlay (never rendered in Cruise): lua-api-notes "Car jobs".
- Delivery: steal the ordered model (the existing carjack / get-in), drive
  it within 6 m of the garage and stop (under 0.6 m/s for 1 s). Paid base
  minus base x damage fraction (`carJobDamageCut`), the player gets out
  (normal exit), the next order comes 4 s later. Wanted: refused, "Lose
  the cops first" (every 4 s while you wait there). Wrong model: "Wrong
  car: they want a ..."; a car already delivered: "Already delivered".
  The delivered car stays parked (it becomes the parked stand-in when the
  next car is taken) and is removed once you're 40 m away.
- Cash / delivered / refused persist for the session across Lua reloads
  (`serialize` / `deserialize`, untested across a level change).

Tests (`car_job`, real E / UP / DOWN; hook DLL md5 e651eb2c throughout,
no focus losses): sf 6 runs, 5 PASS; London 5 runs, all PASS. Each run:
order posted 2.1-2.5 s in, carjack with E, 30 % damage paid exactly
base - 30 % ($700 for $1000), refused while wanted (0.1-0.7 s after the
stop), delivered 0.3-1.8 s after the stop with the player on foot 2-6 m
from the garage, next order 3.9-4.4 s later, round 2 paid in full, the
first car put away (86-585 m off), map icon drawn (74-150 draws). The
one sf FAIL (14:35) was the test's drive controller hunting UP / DOWN at
the line until a cop busted it; fixed (no throttle within 5 m, a bust
ends the run with a clear FAIL), then 4 clean sf runs. Controls
`car_job to=off` sf and London: no order, no HUD line, a stolen car
stopped in the zone stays yours, nothing paid. In sf the ordered model
sometimes has no car with a clear door near you within 15 s; the test
then re-orders (`J.postOrder`), logged (3 of 12 sf orders).

Found on the way: long vertical `PHYS:Collide` probes (y 200 to -100) for
~60 candidate kerbs crashed sf three times; the garage height now comes
from the AI map (lua-api-notes).

Open / next:
- (done in more-jobs: three garages per city, taxi fares, hot orders,
  direction from the car's heading.)
- No time limit, no reward beyond the session total; no save between
  game sessions. (Saved since save-progress: "Saved progress and the
  pay-off".)
- The direction is relative to the camera, not the car (fine on foot and
  with the chase camera).
- Ideas for next job types: taxi fares (pick up a ped, drop them off),
  deliveries with the delivery truck (fragile: damage-limited),
  "lose the tail" jobs (start wanted, reach the garage), a getaway timer,
  police-car orders (needs the stolen-cop flow). (Taxi fares done in
  more-jobs; deliveries and getaways in job-types.)

### More jobs: garages, taxi fares, hot orders (more-jobs branch, 2026-12-09)

Lua only (`jobs.lua`, new `taxi.lua`; main.lua got one entry in the hooks
table it hands to `jobs.init`, `setWanted`, and no new top-level local).
Switches: `carJobs` (all of it), `carJobHot`, `taxiFares`; tunables
`carJob*` / `taxi*` in config.lua.

- **Three garages per city**, picked with `job_spots` (60 m of clear lane
  before each, no cop within ~200 m, on the top surface; checked again
  with `job_spots to=config`, shots `js_1..3`): sf docks (-167.3, -624.2),
  downtown (-357.9, 7.8), north (-180.0, 704.1); London Mall (-13.3, 13.4),
  parkside (103.8, 261.8), backstreet (343.9, -450.5). Each order comes
  from one of the `carJobGarageChoices` (2) nearest to you, not the one
  you last delivered to; HUD line 2 names it ("Taxi: downtown 420 m ahead
  left").
- **Direction from the car**: while you drive, "ahead left" is relative to
  the car's heading (`carJobDirFromCar`), on foot to the camera.
- **Random picks**: the hook seeds `math.random` with `os.time()` at each
  Lua load, so earlier sessions did vary (8 car-jobs runs, 7 different
  first orders); jobs.lua now has its own generator seeded from the
  clock and an address per level (`carJobSeed` fixes it; lua-api-notes).
- **Hot orders** (`carJobHot`, 30 % of orders): "Hot order: a limo
  ($3750)". Once you drive the ordered model you get 1-2 stars ("Hot car!
  Lose the cops"; again after each change of car, e.g. a bust); the
  garage refuses while you're wanted; pays x1.5. Line 2 reads "Hot limo:
  docks ..." (hidden while wanted: the stars use it; the map icon stays).
- **Taxi fares** (`taxiFares`, `taxi.lua`): in a taxi (`taxiModels`: sf's
  traffic taxi va_taxi_f, London's black cab va_cab_l, and the London Cab
  you can pick in the car menu, vpcab; London's traffic has no black cabs
  at all (`taxi_fare city=london` found none in 45 s twice; the models in
  its traffic are logged), so there you start in the vpcab), 3 s later a fare waits at a kerb 40-250 m
  ahead (a scripted stock ped on the pavement, turned to face the taxi;
  "Fare waiting 117 m ahead", blue map triangle). Stop within 10 m: they
  walk to the car (2-5 s; also when you stop at the kerb spot in front of
  them, as London's wide pavements keep them up to 9 m from the lane) and
  vanish into it ("Fare getting in...").
  Drop-off: a kerb 300-1200 m off (AI-map pavement, random direction);
  "Drop-off 586 m right". Stop within 12 m: paid $100 + $600/km (straight
  line), minus 2 x the damage share since the pick-up and $4 per second
  over (distance x 1.5 / 10 m/s + 20 s), at most 80 % off; they get out
  on the kerb side and walk off along the pavement. Leaving the taxi or
  getting wanted cancels (a passenger gets out if the taxi is slow); an
  offer is dropped after 120 s or 400 m. A car order isn't delivered
  while a fare is aboard ("Drop your fare off first"). The session total
  and "Cash $X (N jobs)" include fares.

Tests: see "Results" below and docs/testing.md (`taxi_fare`, `hot_order`,
`car_job`, `job_probe`, `job_spots to=config`).

Results (hook DLL md5 e651eb2c in every run, no focus losses; real E /
UP / DOWN, screenshots read):
- `taxi_fare` (offer, pick-up, drop-off paid, wanted cancel, E cancel):
  sf carjacking a va_taxi_f 5 PASS + 1 FAIL (the test's own bug: the mod
  counted the stop first; fixed), sf in a vpcab 1 PASS; London in a vpcab
  6 PASS + 1 FAIL (a wide pavement: the taxi stopped 6.5 m from the kerb
  spot, 10+ m from the ped: pick-up now also counts the kerb spot; and
  the test's stop margin). Fares paid $201-618 for 252-1120 m with 10 %
  damage ($52-154 cut); passengers aboard 1.9-4.8 s after the stop, out
  and 4.8-6.4 m along the pavement 3 s after the drop-off; cancels 0.07-
  0.32 s after getting wanted. Controls `to=off`: no fare in 12 s in a
  taxi (sf, London). The car's-heading direction word matched in every
  offer / drop-off line checked (6 per run).
- `hot_order`: sf 3 PASS, London 4 PASS: hot, 1-2 stars 0.07-0.08 s after
  getting in, refused, delivered at 1.5x ($1050-3000). Controls `to=off`
  (sf, London): not hot, no stars, base pay.
- `car_job` (now with 3 garages): sf 4 PASS, London 3 PASS + 1 FAIL (the
  delivered car never put away: a re-posted order went back to its
  garage; "not the last garage" now means the last one delivered to);
  every next order from the other of the two nearest garages. Control
  `to=off` PASS.
- Seen in a London `tf_boarding` shot: the fare happened to wait at the
  parkside garage's kerb and "Drop your fare off first" showed in the
  wrong car. Fixed: no garage messages in a car that isn't the ordered
  model while a fare is offered or aboard (re-run: London taxi_fare, sf
  car_job and hot_order PASS, the message gone from tf_boarding_1).
- `job_probe`: the free camera turned 90 degrees right, line 2 still says
  "garage 80 m ahead"; with `carJobDirFromCar:false` it says "left".
- `job_spots to=config` sf and London: all six garages 0.0 m from their
  kerb, 60 m clear lane before, nearest cop 199-307 m, top surface.
- Regression after merging master (smoke, onfoot, onfoot_keys,
  onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
  wanted_escape, wanted_many london, carjack_light): all PASS.

Open / next:
- Hot orders are "lost" by the test calling the cops off, not by a real
  escape (the escape itself is covered by the chase scenarios).
- (done in job-types: fares are paid by the distance along the road
  graph; job-routes: turn-by-turn guidance.) A long detour isn't
  penalised beyond the time cut.
- The passenger walks to a point beside the car and disappears; there's no
  door animation. Waiting peds are scripted peds: they don't dodge traffic
  or react to crimes while waiting.
- (done in job-routes: every job line is cut to fit.) Line 2 could wrap for the longest hot-order texts.

### More job types: deliveries, getaways, road distances (job-types branch, 2026-12-09)

Lua only (new `delivery.lua`, `getaway.lua`, `roads.lua`, `jobkit.lua`;
`jobs.lua` drives them like `taxi.lua`; main.lua: two lines, no new
local: `jobs.wantedText()` after the stars in `starsText`, and
`jobs.respawning(kind)` in the respawn branch, plus `lostBy` in the hooks
table). Each has its own switch under `carJobs`: `deliveries`,
`getaways`, `taxiFareRoad`; tunables `delivery*`, `getaway*`, `job*`.

How to play:
- **Fragile deliveries** (`deliveries`): get into a delivery-type vehicle
  (`deliveryModels`: sf's van va_eurovan_f and delivery truck
  va_wedelivertruck_f, the box truck va_diesels_s, London's lorry
  va_eurocargo_l; steal one from traffic). 3 s later "Fragile cargo to
  deliver", line 2 "Cargo waiting 120 m ahead left", an orange map
  triangle. Stop at that kerb: "Loading cargo..." for 2.5 s (drive off and
  it stops), then "Fragile! Drop-off 640 m" and line 2 "Fragile 100%:
  drop-off 640 m ahead right". The cargo's condition is 100 % less the
  damage taken after loading over `deliveryDamageLimit` (20 % of the
  vehicle's MaxDamage); every 10 points lost: "Careful! Cargo 70%". At 0 %
  it's smashed: "Cargo smashed! Delivery failed". Stop at the drop-off:
  paid (`deliveryBase` $200 + `deliveryPerKm` $800 x road km) x the
  condition. The drop-off refuses while you're wanted. Leaving the
  vehicle loses it.
- **Getaways ("lose the tail")** (`getaways`): in any car, not wanted and
  on no other job, 20 s in (then 45 s after each one) a contact waits at
  a kerb 60-250 m ahead: "Getaway job: meet the contact", line 2 "Getaway
  job 150 m ahead left" taking turns with the car order's line every 4 s,
  a cyan map triangle. Stop there: 2-3 stars at once ("Getaway! Lose the
  cops, then the drop-off") and a drop-off 600-1500 m off; line 2 reads
  "WANTED ***--  drop-off 640 m ahead" (the job's target after the stars).
  **Decision: you're paid only if you arrive with no stars**; lose them
  anywhere on the way or at the drop-off (it refuses while you're wanted,
  "Lose the cops first", and pays the moment you've lost them):
  `getawayBase` $300 + $500 x road km + $250 per starting star, "Clean
  getaway! $1848". Busted or wasted: "Getaway failed: busted"; over
  `getawayTime` (300 s): "too slow". Changing cars on the way is fine.
  (Chosen over "must escape before arriving" because the refusal at the
  drop-off is the same rule the garages already use for hot orders, and
  waiting it out at the drop-off is still a real escape.)
- **Road distance** (`taxiFareRoad`, `deliveryRoad`, `getawayRoad`):
  feasible, done in `roads.lua`: the chase autopilot's graph (AI-map paths
  with two intersections as edges, centre-line lengths), the points
  projected onto their nearest path, Dijkstra between them; built once per
  level (sf 428 paths in 16 ms, London 610 in 23 ms, none skipped). Fares
  are paid per road km and their expected time is road km / 10 m/s + 20 s
  (was straight x 1.5). Measured: x1.13-1.55 the straight line (sf fare
  849 / 547 m, London 750 / 601 m). One-way streets aren't told apart.
  Falls back to the straight line (logged) when there's no way.
- One job at a time besides the car order: a running fare, cargo or
  getaway blocks the others' offers. HUD line 2: the running job, else a
  taxi / cargo offer (made only in that vehicle), else a getaway offer
  taking turns with the order. While wanted, a hot order's garage also
  shows after the stars once you drive the ordered car (an open item of
  more-jobs: the line was hidden while wanted).
- Fixed on the way: fares, cargo and contacts were sometimes placed at a
  garage's kerb (a delivery smashed at the docks garage showed "Wrong car:
  they want a big SUV" over "Cargo smashed!"); now spots within
  `jobGarageClear` (30 m) of a garage are skipped, and offers also look
  35 degrees to either side (on London's Mall a long pavement segment is
  the garage's own spot, so every point straight ahead gave it: a London
  delivery_job got no second offer in 15 s). Random drop-off points in the
  bay snapped to the Golden Gate bridge (4 of 6 sf getaway drop-offs in
  the first runs): spots more than `jobDestSnapMax` (200 m) from their
  point are skipped (any spot if none is left). Taxi fares use the same
  spot pickers (`jobkit.lua`).
- Map icon colours: the garage's index 3 is green, not yellow
  (lua-api-notes corrected, the full table read from the exe).

Tests (`jobtypes.lua`: `delivery_job`, `getaway_job`, each with `to=off`;
`taxi_fare` now checks the road distance, `to=straight` the old way; see
docs/testing.md). Getaway escapes are stood in for by `api.clearWanted`
(as hot_order) and the bust by `api.forceRespawn("busted")` (the real
respawn path). Test driving: the car is put again 0.4 s after a long
teleport (from 1.4 km the bridge deck wasn't there yet and the car fell
into the bay), and onto the kerb spot's other side when it lands 3 m+
below it.

Results (hook DLL md5 db452c08 in every run but the first, the hook
owner's current build; no focus losses; real E / UP / DOWN; screenshots
read):
- `delivery_job` sf 5 PASS (va_eurovan_f each time: the van is the
  delivery model most often in sf traffic); London 8 runs (va_eurocargo_l),
  5 PASS after the fixes. Each: offer 3.0-3.1 s after getting in, loading
  0.0-0.3 s after the stop, loaded 2.6-3.3 s after it, the knock "Careful!
  Cargo 75%" and line "Fragile 75%: drop-off ..." (shot `dj_knock`),
  paid base x condition by road ($418-997 for 447-1411 m by road, x1.13-
  2.73 the straight line), smashed 0.02 s after 25 % damage, E lost it.
  London FAILs: no second offer at the Mall (fixed: side tries), a
  drive-in that crashed the lorry to 44 % (real damage: the check was
  too tight, now logged as `drive in added`), a single E tap not taken
  (the test now taps again after 1.5 s), a Thames-side kerb where the
  teleport put the lorry in the river (the test now waits for the next
  offer, up to twice). `to=off` sf and London: no offer in 12 s.
- `getaway_job` sf 5 PASS, London 3 PASS: offer 2.9-3.2 s after getting
  back in (none on foot in 5 s), line 2 alternating with the car order
  2.4-2.9 s apart, started 0.02-0.47 s after the stop with 2-3 stars,
  "WANTED ***--  drop-off 1360 m behind" on screen (`gj_started_1`),
  refused at the drop-off, "Clean getaway! $1099-1871" right after the
  cops were called off (597-1932 m by road, x1.07-1.42), "too slow"
  0.9-1.6 s after the time cut, "busted" 0.02-0.03 s after the bust.
  Cyan drop-off triangle on the map (`gj_map`). Controls `to=off` sf
  and London: no offer in 15 s.
- `taxi_fare` sf 2 PASS, London (vpcab) 2 PASS: paid by road, x1.12-
  1.55; `to=one,straight` PASS (paid by the straight line).
- `car_job`, `hot_order`, `race_mode` (Cruise) PASS after all changes.
- Regression (smoke, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit,
  onfoot_jump, ped_variety, wanted_busted, wanted_escape, wanted_many
  London): all PASS, no `RESULT FAIL`, and no getaway or cargo offered in
  any of them.

Open / next:
- Getaways are only tested with the escape stood in for; a real escape
  from 2-3 stars is covered by the chase scenarios (`stars_run`), not
  with a drop-off in play.
- (done in job-routes: route guidance on line 2 and the map; one-way
  streets counted in the road distance.)
- Cargo has no time limit and no visible cargo (the vehicle is the
  stock one); the contact is a kerb spot, not a ped (the taxi's scripted
  ped could stand there).
- A getaway offer in a taxi or delivery vehicle waits until their offer
  loop gives way (taxi / cargo offers block it while offered).
- The bust shot shows the stars still up for the respawn's beat
  (forceRespawn starts it before the stars are cleared; a real bust
  clears them first).

### Route guidance and one-way streets (job-routes branch, 2026-12-10)

Lua only (new `route.lua`; `roads.lua` reworked; `jobs.lua` builds every
job line with `place(target, pre, label)` and draws the next turn on the
map; taxi / delivery / getaway `lineText` call it instead of formatting
the direction themselves; no payout code touched beyond what `roads.lua`
returns; main.lua untouched). Switches in config.lua: `jobRoutes` (the
guidance; off: the old text), `roadOneWay` (one-way streets in routes and
in the road distances jobs pay by); tunables `jobRoute*`, `jobLineMax`.

How it looks in play: line 2 reads "Taxi: left in 80 m - downtown 640 m",
"Drop-off" jobs "Right in 120 m - drop-off 640 m", "Fragile 90%: keep left
in 60 m - 900 m", while wanted "WANTED ***--  Left 80 m - drop-off 640 m";
"Left now" under 25 m, "Turn round - ..." when the way starts behind you
(or up a one-way street the wrong way), and the old "Drop-off 80 m ahead
right" once no turn is left. The distance is along the legal way. The
next turn is a pink triangle on the HUD map pointing the way to go (the
player's own arrow is yellow). Words: "Left / Right", "Sharp" (over 130
degrees, or the most turned of several to that side when over 100),
"Slight" (the least turned of several, under 75), "Keep left / right"
(two roads nearly straight on), "U-turn" at a junction; a road that bends
through a junction of two paths is never announced.

Decisions:
- **One-way streets are in the AI map** (`route_probe`, traffic cars
  matched to lane lines by geometry): side 1's lanes run along the centre
  line's vertex order, side 0's against it, in sf (83 cars) and London (51)
  with no exception; a path with lanes on one side only is one-way (sf 166
  of 428, London 322 of 610: divided roads are two one-way paths). So
  routes and the fare / delivery / getaway pay distances count them
  (`roadOneWay`); with no legal way (never seen) the distance falls back to
  ignoring them, logged. Found on the way: side 0's lane vertices are
  stored backwards against the centre line, and `aiVehicle.CurrentRoadId`
  crashed the game read for every traffic car (lua-api-notes).
- **One search per destination, not per refresh**: a backwards Dijkstra
  from the destination gives every junction's next step, so leaving the
  route needs no new search: the next refresh routes from where you are
  (counted as a reroute when the way no longer goes through the junctions
  planned). Guides are cached 0.25 s (the stars' line asks every frame).
  Cost: a plan 1-3 ms once per destination; a guide 0.3-0.6 ms in sf, ~1-2
  ms in London (logged every 60 s and at level end: `route: cost ...`).
- **Line length**: every job line is cut to `jobLineMax` (40): "in" goes
  first ("Left 80 m"), then the label ("Box truck: keep left in 230 m -
  810 m"); this also fixes the old wrap of long hot-order lines.
- A turn shortly after a junction is said "now" from 25 m; junction
  centres are 15-80 m from the paths' ends, so "Left in 40 m" is measured
  to the junction's centre.

Tests (`routes.lua`; docs/testing.md `job_route`, `route_probe`): the
chase autopilot (real keys) drives to a garage 500-1300 m off by road,
choosing each junction's exit from the guidance's word there (not the
planned road); junction headings are measured; `to=detour` misses the
first turn; `to=off` is the control. The other job scenarios accept route
lines where they checked the direction word.

Results (2026-12-10, test bed, real keys):
- route_probe: one-way rule holds with 0 violations, sf 0 of 83 traffic
  cars, London 0 of 55 (side 1 runs along the centre-line order, side 0
  against); one-way paths: sf 166 of 428, London 322 of 610.
- job_route sf: arrived in 54 s (words 3/3, cost 0.27 ms average, 2 ms
  worst) and in 109 s (words 8/9: the autopilot drove the road beside it
  once, 1 allowed); detour run rerouted once and arrived in 78 s.
- job_route London (car=vpcab): arrived in 74 s, words 10/10, 0.58 ms
  average, 3 ms worst; detour rerouted once, words 4/4, arrived in 60 s.
  Earlier London runs (before the chooser used the edge's own end
  direction and before Sharp/Slight got their same-side rules) failed
  10/12 words or did not arrive; a 440 ms worst guide came from a
  full-scan locate, now skipped for refreshes.
- Controls `to=off`: sf 'Delivery truck: downtown 690 m behind', London
  'Lorry: backstreet 670 m behind right' (the old text).
- Screens checked: 'Saloon: right 50 m - backstreet 1030 m', 'Saloon: left
  now - backstreet 910 m' with the pink turn icon on the map next to the
  yellow player arrow; text fits on one line.
- Regression all PASS with no RESULT FAIL: smoke, onfoot, onfoot_keys,
  onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
  wanted_escape, wanted_many (London), car_job, hot_order, taxi_fare,
  delivery_job (London), getaway_job, race_mode. Fares are now paid by
  legal road distance (taxi_fare: 1404 m by road, 1103 m straight).

Open / next:
- London's junctions of up to 8 roads, some 30 m apart: the words are
  right by angle, but whether a driver can tell "Right" from "Sharp right"
  there needs a person to play it. The autopilot itself often takes the
  road beside the one it chose there, so London runs reroute a lot.
- ~~"Turn round" right at the start of a job flickers with "Left now" when
  you stand in a junction~~ (polish-release: in a junction the way on is
  said from your heading, plus a 2 s hold).
- ~~The route's distance is to the junction centre, not the stop line.~~
  (polish-release: to the junction's entry, the end of your road.)
- On foot the same (driving) route and one-way rules are used.
- No lane advice ("keep in the right lane") and no spoken / arrow HUD: the
  race HUD's 3D arrow draws nothing in Cruise (car-jobs).

### Jacked drivers become city peds, startled peds turn round (ped-handoff branch, 2026-12-09)

C++ (in `mm2hook/modtown.patch`; DLL md5 e651eb2c4b63c127d6aa50e7834be6a6,
built with msbuild directly, installed in the test bed and, after the
regression, the main folder; backup
`..\mm2hook-backup\dinput.modtown-pedhandoff-v1.dll`; the one before,
8481747f, is `dinput.modtown-copsiren-v2.dll`, and the main folder's copy
from before is `dinput.modtown-pre-pedhandoff-main.dll`):
- `aiPedestrian` readers `PathId`, `Side`, `Direction`, `Distance`,
  `Section`, `SubState`, `ListState` (0 nowhere, 1 on its path, 2 free).
- `aiPedestrian:PlaceOnPath(path, side, pos, facing)`: unlinks the ped
  (its path or the free list), `Reset(path, side)` (0x54B5C0), then puts it
  at the nearest point of that sidewalk to `pos`, walking the way nearer
  `facing`, lateral offset inside the walk band; returns false (and leaves
  the ped alone) if anything doesn't fit. `TurnAround(instant)`: a
  wandering ped on its path walks the other way (flips +0/+2; instant also
  sets heading and matrix).
- `pedAnimationInstance.ModelId` / `pedScripted.ModelId` (the shared
  pedAnimation pointer: same number, same model).

Mod (`carjack.lua`, `peddodge.lua`, config `carjackHandoff*`,
`pedStartleTurn*`):
- Once a jacked driver has walked the pavement `carjackHandoffDelay` s
  (past `carjackKerbRun`), a city ped of its model (a free one, or one off
  another path >= 70 m from you and out of sight; a speck >= 150 m in
  sight after 3 tries) is put on the driver's sidewalk where it stands,
  facing its way, in its outfit; the scripted ped is hidden. From then on
  it's an ordinary ambient ped (waits at lights, crosses, is recycled by
  the game far off). No ped to be had: the scripted walker carries on
  (retries every 1 s, 30 tries).
- A startled ped walking towards the car (dot <= -0.2) is turned round
  and runs away instead of diving / bracing.

Measured (`carjack_flee`, DLL e651eb2c, no focus losses; control
`cfg=carjackHandoff:false,pedStartleTurn:false`, 3 runs per city):
- Hand-off: sf 15 of 16 drivers (4 runs), London 15 of 16 (4 runs), at
  6.5-10 s after the jack, placed 0.00 m from the driver (two at 0.8 m),
  heading matching; the misses had no ped of that model out of sight (the
  random pick and far-speck fallback came after them). Before / after
  shots (`cjf_ho_before_<n>` / `cjf_ho_after_<n>`): same ped, same
  outfit, same spot.
- Presence: every driver still about at 30 s in both arms (handed peds
  counted while on their path). Distance from the car at 30 s: sf 55 m
  (control 30 m: the scripted walker turns back at dead ends), London 50 m
  (control 52 m). `to=long` (75 s): all 4 handed peds still walking at
  60 s+.
- Crossings: 7 of 34 handed peds seen at / on a crossing (walk sub-state
  1-3) within 30-75 s; London `to=long` ped #40 crossed (state 3, 5 s).
- Startled peds: sf 30 of 38 ran (control 8 of 19), 27 of 38 got 5 m+
  further from the car by 6 s (control 7 of 19), 15 turned round; London
  34 of 52 ran (control 19 of 50), 34 of 52 got 5 m+ further (control 17
  of 50), 12 turned round.

Regression on DLL e651eb2c after merging master (release-package), no
focus losses, all PASS with their RESULT lines read: smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump (standing 0.80 m,
running 0.76 m), ped_variety, wanted_busted, wanted_escape, wanted_many
London, carjack_flee sf (4 of 4 handed, 48 m at 30 s) and London (4 of 4,
52 m), carjack_light sf and London (London: driver handed, "phase now
ambient"), ped_dodge (5 of 6), siren_yield, cop_yield, red_hold, car_size
sf and London (0 stale).

Open:
- The close-up camera meant for the hand-off shots doesn't take (they're
  the usual high mid shot, still comparable).
- One sf run of 4 FAILed `flee summary` (2 of 4 on the pavement by 5 s),
  which is before any hand-off; the controls passed 3 of 3; spot noise
  in the scripted flee, not chased.
- ~~Oncoming-lane yield to sirens (task 3) not done~~ done in
  oncoming-yield (below).
- The test bed's `MM2Hook.pdb` was replaced by this build's pdb without a
  backup (it only matches this DLL anyway).

### Oncoming traffic yields, cops steer round tight cars (oncoming-yield branch, 2026-12-09)

Lua only (`siren.lua`, config `sirenOncoming*`, `copSirenSteer*`; hook DLL
e651eb2c unchanged).

- **Oncoming traffic yields to a siren** (yours on G, or a chasing cop's;
  `sirenOncoming`, false = the control). `scanAhead` now also takes cars
  heading against the siren (cos < -0.7) in a wider strip: 10 m either
  side of the siren's line (the lanes across the centre line), as long as
  the closing speed (siren + car) x 3.5 s, 50-120 m. Same pull-over
  machinery with its own limit (`sirenOncomingPullMax` 2.5 m, to its own
  kerb; inner-lane cars move over as before), stop once over, released once
  the siren is 4 m past (or slower than `sirenOncomingMinSpeed` 3 m/s for
  1.5 s: a stopped siren doesn't hold the other side of the road). An
  oncoming car isn't in the siren's lane, so it yields even when it can't
  pull over (stops in its lane; `copSirenMinPull` doesn't apply).
  The oncoming strip's height window grows with distance (6 m + 15 %):
  sf's hills put a limo 80 m ahead out of the flat 6 m.
- **Decision on the clip** (a car that can pull over only ~0.9 m): the cop
  is steered round it. Measured in `cop_yield to=wide` (new: a 2.15 m+
  wide car), London Eurocargo by a near kerb (aim 0.91 m):
  - control (`copSirenSteer` false): rear-ended at 26 m/s, 2.6 / 4.4 s
    in, body gap -0.91 / -1.25 m, truck shoved 3.8-6.6 m onto the pavement
    (shot `cy_pass` in 20261209-222902-cop_yield);
  - `copSirenMinPull` 1.3 (the truck doesn't yield, drives on): rear-ended
    at 4.2 s, gap -1.93 m (20261209-222754): worse, so 0.8 stays;
  - steering (the sideways part of the cop's ICS velocity set each frame,
    at most 4 m/s, aimed at 0.8 m between the bodies, away from the car's
    kerb, timed by the closing speed): no contact in 6 of 6 London runs,
    gap 0.31 m (first try, 0.5 m aim), then 0.55 / 0.57 / 0.52 / 0.60 /
    0.62 m, passing at 10-28 m/s (20261209-222726, -223602, -223732,
    -224732, -225327, -230445; shot `cy_pass` in -222726: the cop beside
    the stopped truck).
  - sf one-lane street, a van (2.3 m wide) that has no room to pull over
    and keeps driving at 17 m/s: the cop swiped it in both controls (3.6 /
    3.9 s). Cars skipped for no room are now steered round too (their kerb
    side remembered), and while still under 0.2 m apart the cop is capped
    to the car's speed + 10 m/s (`copSirenSteerPassSpeed`; a lower cap the
    mod's cop braking set stays). Steered without the cap: still swiped
    (2 runs, at 35 m/s); with it: passed at 28.8 m/s, 0.29 m apart, no
    contact (1 run, 20261209-230931; another two picks were recycled at
    once, a test problem).
  - Having the car stop fully: it already stops; that didn't help.
- `cop_yield` gets a `RESULT cop_yield pass` line (closest body gap,
  accident, shove, steering frames) and FAILs "clipped" on an accident; the
  cop's point moves on with a car that keeps driving (it used to reach its
  fixed point and stop in front of the van).

`oncoming_yield` (new; siren car put 110 m ahead, 80 m after 20 s, on the
nearest lane across the centre line, facing the car):

| | car | yielded | at the pass | over | drove on |
|---|---|---|---|---|---|
| sf, your siren | limo 17.5 m/s | 96 m ahead | 0.0 m/s | 0.53 m (aim 0.53, wide car by the kerb) | 2.3 s after |
| sf, `to=off` | limo | never | 21.0 m/s | 0 | - |
| London, your siren (2 runs) | sedan 15.0 m/s | 71 m ahead | 0.0 m/s | 2.50 m | 4.5 s after |
| London, `to=off` | sedan | never | 15.0 m/s | 0 | - |
| sf, cop at 35-36 m/s (2 runs) | sedan 15 m/s | 106-108 m ahead | 0.0 m/s | 1.78 m | 3.1 s after |
| London, cop at 34 m/s | 16.9 m/s | 109 m ahead | 0.0 m/s | 0.69 m | 2.4 s after |
| London, `to=cop_off` | 17.0 m/s | never | 17.0 m/s | 0 | - |

Run dirs: sf 20261209-223057, London -221958 / -224256, cops sf -222152 /
-224934, London -222352, controls -221410 / -223255 / -224107. Shots
`oy_pass` (from above): London -221958, the sedan stopped at its left
kerb with the siren passing on the right; sf -223057, the limo at its
kerb. The first sf try (-221922) didn't yield: the test's unsteered car
crossed the road on a hill crest, and the hill put the limo over the old
6 m height window; the test now steers with LEFT / RIGHT pulses.

Regression on DLL e651eb2c (logs 20261209-231232 .. -233115, no focus
losses), all PASS with their RESULT ok lines read: smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump (standing / running
0.79 m), ped_variety, wanted_busted, wanted_escape, wanted_many London,
siren_yield sf / London, cop_yield sf (gap 1.97 m, steered 3 frames) /
London (the Eurocargo again: gap 0.58 m, no contact), red_hold London
(moved 0.00 m on red), stars_run to=2_pin_close (lost them in 34 s, 0 cop
contacts), oncoming_yield sf, oncoming_yield to=cop London (shot `oy_pass`
in -232729: the truck at its kerb, the cop going by).

Tools: `run-batch.ps1 -HangSec` (default 15) passes the hang limit on;
while another session builds the hook, level loads took 15 s+ unresponsive
and every run was killed (raise it to 45 then).

Open:
- ~~The cop is slid, not steered: at 4 m/s sideways it shows as a slight
  crab. A C++ steering offset for `aiPoliceOfficer` (like the traffic
  cars' `SetSideOffset`, on its route target) would look better.~~
  cop-steer (below): steered by the hook, crab 0.4 deg (slide 5.8-8.0).
- ~~The moving-van case has one clean run; the narrowest gap was 0.29 m.~~
  cop-steer: sf eurovan in a one-lane street, 1.02 m, no contact.
- ~~Steering ignores what's on the side the cop is pushed to (oncoming cars
  stop for it now, but parked cars or a wall aren't checked).~~ cop-steer:
  probed (kerb / wall rays, parked cars, traffic, cops).
- `cop_yield to=wide` sf picks a van on path 152 every other run that is
  recycled the moment you're placed (FAIL "recycled"; rerun).

### Game modes (race-modes branch, 2026-12-09)

Until now everything was tested only in Cruise. Decision: **the mod runs
in single-player Cruise only**; every other mode is the stock game.

How the mode is known: the hook rebuilds Lua at every level start (and on
the way back to the menu), and its modsystem only loads a mod whose
`info.context` names the mode being started (`MMSTATE.GameMode`: 0 cruise,
1 checkpoint, 2 cnr, 3 circuit, 4 blitz, 6 crashcourse). main.lua's context
is now built from config.lua `modesEnabled` (`modes.lua`), so in a mode
that's off the mod is never loaded: none of our Lua runs, nothing is
changed. Multiplayer can't be told apart by context (a network Cruise is
"cruise" too, and NuHook's modsystem has `allowMp = true`: the old note
that the hook turns Lua off in multiplayer was wrong), so `onModLoaded`
checks `NETMGR.InSession` and `onStateBegin` checks again that `Game` is
an `mmGameSingle` (an `mmGameMulti` lacks `GetOpponentFinishPosition`).
When that says multiplayer, the mod's hooks are taken out of its table
before the modsystem caches them (works on NuHook's stock loader too,
which ignores `onModLoaded` returning false) and it logs
`[modtown] game mode cruise: off (multiplayer ...)`.

| Feature | Cruise | Blitz / Checkpoint / Circuit / Crash Course | Multiplayer (any mode) |
| --- | --- | --- | --- |
| Getting out, on foot, getting back in (E) | on | off: getting out mid-race strands the race car and the checkpoints count only the car | off: other players would see an empty parked car; the ped isn't synced |
| Carjacking / taking traffic and police cars | on | off: `Player:ReInit` mid-race swaps the race car | off: the car swap isn't synced |
| Wanted stars, crimes, busts, cop chase and blocking changes | on | off: Blitz / Checkpoint have their own cops; a bust respawn or chase would wreck the run | off: Cops 'n Robbers has its own rules |
| Stolen police car siren (G) and traffic pulling over | on | off | off |
| Traffic reactions (held for you on foot, horns) and red-light hold | on | off: changes the traffic race AI drives through | off: traffic is simulated per machine |
| Pedestrian dodging | on | off (harmless in itself, but it is driven by the mod's update loop, and stock peds already dodge) | off |
| Car-theft orders (HUD line, map icon) | on | off: its HUD line replaces the race's lap timer line (seen with the opt-in run) | off |
| Water (drowning) on foot, respawn rules | on | off (on foot only) | off |

Not switchable from Lua, so the same in every mode (all harmless to races
as far as tested): the modtown hook's C++ (traffic speed cap / side offset
/ red-light hold and the police chase target act only on cars the mod has
set, the `vehCarSim` size refresh after `InitBound` is a bug fix for every
car, the key-press counter only counts) and the generated `mods\` files
(player tuning, cameras and the lifted collision bounds for traffic models
are used only when the player car is rebuilt as one; ambient traffic
never reads the bound files, see "Hook cleanup" below).

`modesEnabled.blitz = true` (etc.) runs the whole mod in that mode,
untested beyond one run: in Blitz it loaded, E got out with the timer
running, and the car-job line covered the race's lap timer. Possible
later: a race subset (pedestrian dodging only), which would need the
update loop split per feature.

Tests (`race_mode`, new; `run-batch ... mode=<blitz|checkpoint|circuit|crashcourse>`;
the autotest now loads in every single-player mode, sets `MMSTATE.GameMode`
/ `RaceId`, and gives Blitz a 180 s limit and Circuit 2 laps, which the
menu normally sets). Real keys: 3 s of UP after the start, DOWN to a stop,
E, G, UP again; then the first checkpoint driven through (car put 15 m
short of it) and the rest by putting the car on each one until the race
ends; shots at each step. Hook DLL e651eb2c throughout, no focus losses.

| Mode (race 0) | City | Mod | E / G | Checkpoints counted | Race end (shot `race_<mode>_end`) |
| --- | --- | --- | --- | --- | --- |
| Blitz (180 s) | sf | not loaded | still in the car, drove 6.3 m after | 6 of 6 (1 driven through) | "You Won!", 2:49 left |
| Blitz | London | not loaded | in the car, 6.9 m | 5 of 5 | finished (Game.State 5), countdown 169.7 s |
| Checkpoint | sf | not loaded | in the car, 14.4 m | 7 of 8 (the finish ends it) | "You finished 1st!" |
| Checkpoint | London | not loaded | in the car, 6.9 m | 6 of 7 | "You finished 1st!" |
| Circuit (2 laps) | sf | not loaded | in the car, 7.4 m | 19 | "You finished 1st!", lap times listed |
| Circuit | London | not loaded | in the car, 7.0 m | 13 | finished (Game.State 5) |
| Crash Course | sf | not loaded | in the car, 6.7 m | 4 of 5 | "Good jumping!" (Game.State 6) |
| Crash Course | London | not loaded | in the car, 6.6 m | 4 of 5 | done (Game.State 6) |
| Cruise (control) | sf, London | loaded | E got out, back in, drove on | - | - |

Every race timer ran (race time, and the countdown in Blitz / Crash
Course), the race HUD (checkpoint count, place, lap, timers, arrow) was
untouched in the shots, and mm2.log had no `[modtown]` line in any race
and no Lua errors beyond the hook's own start-up tracebacks that every run
has (the mod's load line reads "not specified to run in this context"). Logs `logs\20261209-1527*` to `-1541*`.

Controls: `race_mode` in Cruise (mod on: E got out, G with no police car
did nothing, E back in, drove on); `race_mode modes=fakemp:true` (a test
switch in modes.lua making the game count as multiplayer: the mod logged
off and E did nothing); `race_mode mode=blitz modes=blitz:true` (opt-in:
the mod ran in Blitz, E got out, back in, the race still finished; the
car-job HUD line replaced the lap timer).

Regression after merging master (ped-handoff), DLL e651eb2c, no focus
losses, all PASS with RESULT lines read: smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump (0.79 / 0.73 m), ped_variety,
wanted_busted, wanted_escape, wanted_many London, carjack_light, car_job
(2 rounds), race_mode Cruise, Blitz sf, Checkpoint London.

Open:
- Real multiplayer is untested (needs a DirectPlay session and two
  machines); the `NETMGR.InSession` / `mmGameMulti` checks are read from
  the hook source.
- ~~C++: the modtown patch's static maps keyed by object pointer aren't
  cleared at a level end~~ cleared from a state-end callback since
  hook-cleanup (below). ~~A multiplayer binding would make the check
  exact~~ `mmGameManager.GameKind()` (hook-cleanup).
- ~~Lua can't stop the lifted traffic bounds from applying in races~~
  they never applied to ambient traffic (hook-cleanup, below): no hook
  option needed.

### Hook cleanup: state-end clear, game kind, traffic bounds (hook-cleanup branch, 2026-12-09)

C++ (in `mm2hook/modtown.patch`; DLL md5 db452c08e929eea0ff6738689cdd0bad,
was e651eb2c4b63c127d6aa50e7834be6a6; built with msbuild directly,
installed in the test bed and, after the regression below, the main
folder; backups in `..\mm2hook-backup\`: `dinput.modtown-pre-hookcleanup.dll`
(+ `.pdb`, test bed) and `dinput.modtown-pre-hookcleanup-main.dll` (+ `.pdb`,
main folder), the new DLL as `dinput.modtown-hookcleanup-v1.dll`):
- **State-end clear.** `aiVehicleAmbientHandler::Install` registers
  `aiVehicleSpline::ModtownStateEnd` with `GameEventDispatcher`
  `RegisterStateEndCallback` (runs when a level's or the menu's game
  loop returns, before Lua's `onStateEnd`). It clears `s_speedCaps`,
  `s_capReleased`, `s_lightHolds`, `s_sideOffsets` and (through
  `aiPoliceOfficer::ClearModtownState`) `s_modtownChase`: every
  pointer-keyed map the patch adds (the others are a flag and the
  key-press counts, not per object). Lua:
  `aiVehicleSpline.GetModtownStateCounts()`, `ClearModtownState()`,
  `SetModtownStateClear(bool)` (control switch). `state_clear` (sf): 4
  caps, 1 released, 4 side offsets, 19 police entries set in Cruise; 0 in
  Lua's `onStateEnd`, in the menu and when the next Cruise began. Control
  `to=noclear`: all 28 still there at the next level (FAIL, as it must).
  Decision: clear at state end only (no clear at state begin): nothing
  updates cars between the two.
- **Game kind.** `mmGameManager.GameKind()` ("single", "multi", "other",
  "none") and `mmGameManager.Instance().IsSingleGame` / `.IsMultiGame`:
  the hook's own exact test of which game object is current. modes.lua
  uses it in `onStateBegin` (in `onModLoaded` there is no game yet, so
  `NETMGR.InSession` stays the first gate) and falls back to the old
  checks on an older hook; `race_mode` logs it and FAILs unless
  "single": single in Cruise, Blitz sf, Checkpoint London.
- **Traffic bounds in races (task 3): no hook option, not needed.** From
  the disassembly, ambient traffic never loads `bound/<car>_BOUND.bnd`:
  `aiVehicleInstance::GetBound` returns a box built from the AI data
  (`aiVehicleData`+0xB8, made in `aiVehicleManager::AddVehicleDataEntry`);
  only `vehCarModel::InitBound` (a `vehCar` of that basename: the player
  car after `ReInit`) loads the file. `traffic_bound` (new) confirms it:
  sf Cruise, sf Blitz and London Cruise, 0 of 8 traffic models' ambient
  bounds match their lifted file (0.09-0.23 m off, the same numbers in
  Cruise and Blitz), while the player car rebuilt as va_sedans_s /
  va_compact_s matches its file to 0.00 m. Races don't rebuild the player
  as a traffic car, so the lifted bounds are Cruise-only in effect. (The
  old notes saying they apply to AI traffic were wrong; corrected in
  lua-api-notes.)

Regression on DLL db452c08 (test bed), all PASS, RESULT lines read, every
key step with focus (cop_yield / red_hold lost it only for the final key
release, after their verdicts): smoke, onfoot, onfoot_keys (car moved
0.01 m on foot, drove 9.1 m), onfoot_traffic, onfoot_hit, onfoot_jump
(0.80 / 0.80 m), ped_variety, wanted_busted, wanted_escape, wanted_many
London, race_mode Blitz sf / Checkpoint London / Cruise /
`modes=fakemp:true` (mod off, E did nothing), cop_yield sf (1.78 m over,
drove on 3.1 s after), red_hold London (held 8 s on red, 0.00 m), car_size
London (0 stale), carjack_light (driver handed off, "phase now ambient").
Logs `logs\20261209-2223*` to `-2308*` in the hook-cleanup worktree.

Open:
- Real multiplayer still untested; `GameKind` "multi" is read from the
  hook source (the manager's five multi game objects), not seen in game.
- A state-end clear also drops entries when the menu's state ends (empty
  then anyway) and on a level restart through the state machine; a
  restart that doesn't end the state (`Game:Reset`) keeps them, as
  before (they expire after 4 updates).

### Saved progress and the pay-off (save-progress branch, 2026-12-10)

Lua only (new `persist.lua`, `payoff.lua`; `jobs.lua`: one `require`, the
between-orders line from `persist.cashText()`, one `earn` call in
`deliver`; `taxi.lua`, `delivery.lua`, `getaway.lua`: one `earn` line each
after the session total; main.lua: no new top-level local, the two modules
are fields of `M` (`M.persist`, `M.payoff`), init / update / stop calls,
`count("carsStolen")` at the two thefts, and the career in serialize /
deserialize). Switches `saveProgress`, `payoff`; tunables in config.lua
under "progress kept between game sessions".

- **What the hook's Lua can do with files**: the standard `io` and `os`
  libraries and `lfs`; relative paths are the game's working folder (the
  folder of midtown2.exe; the autotest's log and flags already live
  there). The hook's own `serializationMode = "file"` writes a mod's
  `serialize()` JSON to `players\scriptdata\` but only when the Lua
  unloads (level end), and would replace the in-memory store the session
  total uses: not used (lua-api-notes "Files from Lua").
- **The save** (decision): `modtown_save.txt` in the game folder, plain
  `key=value` text with a `version=1` line: `cash` (what you have),
  `earned`, `spent`, `jobs_car` / `jobs_fare` / `jobs_delivery` /
  `jobs_getaway`, `cars_stolen` (carjacks, takeovers, police cars),
  `escapes`, `best_escape` (s from the first star to losing them),
  `busted`, `wasted`, `payoffs`, `foot_m`. Read once per Lua load (every
  level start). Written at each payout, each spend, a bust / wasted /
  escape, and the level's end (Cruise to the menu); never per frame
  (walking and theft counts ride along with the next of those). A write
  goes to `.tmp`, the old file becomes `.bak`, the new one takes the name.
  A missing file is a fresh career; a file without its version line is
  moved to `.corrupt` and the `.bak` is used (else fresh); bad values are
  skipped (0), negative ones clamp to 0, unknown keys are written back
  unchanged; a write that fails is logged (3 times at most) and play goes
  on in memory. Quitting with Alt-F4 or a crash loses only the walking /
  theft counts since the last event.
  The game folder, not `mods\` (the hook's override folder for game data)
  or `players\` (the game's own profiles): it is in no install manifest,
  so uninstall / update keeps it (`uninstall.ps1 -RemoveSave` deletes it;
  README, docs/release.md), and `make-release.ps1` refuses a
  `modtown_save*` file in the package. Git-ignored (`/modtown_save*.txt*`).
- **Cash**: the jobs' session total (`jobs.session().cash`, what the job
  tests read) is unchanged; the career's `cash` is the wallet the HUD
  shows and pay-offs spend. With `saveProgress = false` nothing is read
  or written and the wallet starts at 0 each game session (it still lasts
  across levels: serialize). Test runs (`MODTOWN_TEST`) are memory only
  unless a scenario calls `persist.useFile()` (`saveFileTest`), so no
  regression depends on what earlier runs earned.
- **On screen**: HUD line 2 between car orders (and before the first)
  reads "Cash $1545 (2 jobs)": the wallet and all jobs ever done (was the
  session total and session jobs). At a level start with anything saved:
  "Cash $1545, 2 jobs (P: stats)" on line 1 for 2 s (0.5 s in, before the
  first order at 3 s). **P** (`statsKey`; K and J are NuHook's siren
  keys, L / , / . / / its light keys, the game uses T R A Z TAB F Q E C W H
  I D) shows four pages, 2.5 s each (P again stops them): "Cash $1545, 2
  jobs done", "Orders 1  fares 1  cargo 0  getaways 0", "Cars stolen 0
  best escape 2.5 s", "Busted 1  wasted 0  on foot 0.0 km". The second
  page is about the widest the HUD line takes.
- **Something to spend it on (decision: pay the cops off at a garage)**:
  wanted, within `payoffRadius` (15 m) of any car-order garage's kerb,
  stopped (`payoffMaxSpeed` 2 m/s) or on foot, **B** (`payoffKey`) pays
  `payoffPerStar` ($500) x your stars and all the stars go, through
  main.lua's `clearWanted` (cops called off and cooling down as when you
  lose them), with `wantedStats.lostBy = "pay-off"` (not counted as an
  escape). Arriving shows "B: pay off the cops ($1000)" (again every 8 s
  there). Refused away from a garage ("Pay-offs only at a garage"), with a
  chasing cop within `payoffCopRange` (40 m, "Not with the cops this
  close"), without the cash ("Pay-off $10000: you have $1545"). Chosen over
  a bail fee on BUSTED: a bail fee is a penalty rather than a use, and it
  would make every bust scenario's outcome depend on the cash; the pay-off
  is the player's choice, reuses the garages already on the map and the
  wanted level's own "lost them" path, and is one key. A hot order or a
  getaway takes a pay-off as losing the cops (the garage takes the hot car
  once the stars are gone; a getaway pays at its drop-off when you arrive
  clean): paying $500-1500 for a hot order's 1.5x is a fair trade.

Tests (`career.lua`; docs/testing.md): `save_progress to=write` then
`to=read` in one batch (two game launches; `write` also ends its level
with `Game:BeDone()` and checks the reloaded mod reads the file back),
`to=read,nopay` the control, `save_corrupt` (file handling). Real P and B
keys (GameKeys.ps1 has P and B now).

Results (test bed, real P / B keys, screenshots read):
- `save_progress to=write` then `to=read`: sf 2 pairs, London 1 pair,
  all PASS, every RESULT ok. write: missing file -> fresh; file cash=1545
  right after the two payouts; escape counted and saved (2.5 s, lostBy
  distance); 5.2-7.3 m walked; a taxi / traffic car taken (cars stolen
  +1); bust saved at once; line 2 "Cash $1545 (2 jobs)" (`sp_line2`); the
  level restart (Game:BeDone -> menu -> Cruise) read all 14 values back
  from the file ("file: version 1, 14 value(s)"), equal to the state end.
  read (next launch): every value equal; "Cash $1545, 2 jobs (P: stats)"
  on screen with "Cash $1545 (2 jobs)" under it (`sp_start`); real P:
  page 1 "Cash $1545, 2 jobs done", page 2 "Orders 1  fares 1  cargo 0
  getaways 0" (`sp_stats1/2`); real B: refused away from a garage, "B:
  pay off the cops ($1000)" at the docks / Mall garage (`sp_hint`), "Pay-off
  $10000: you have $1545" (`sp_nocash`), "Paid off the cops: -$1000" with
  WANTED gone and "Cash $545 (2 jobs)" under it (`sp_paid`), file cash=545,
  payoffs=1, escapes unchanged, lostBy pay-off. Control `to=read,nopay`:
  FAIL as it must (no refusal, no price, still 2 stars). The first write
  run FAILed on the test's own timing (it read the escape count in the
  frame before the mod's update; now 3 frames later) and its exit (the
  car still rolling: now brakes until stopped).
- `save_corrupt` sf and London PASS: (a) backup used, `.corrupt` kept;
  (b) fresh; (c) good values in, `cash=abc` / `busted=-5` / `foot_m=1e400`
  -> 0, `future_key=xyz` written back; (d) a path in a missing folder:
  1 save error, cash kept in memory; (e) memory only writes nothing. The
  player's `modtown_save.txt` untouched in every run (the test bed has
  none).
- Real payouts reach the wallet (memory mode, mm2.log `career: +$`):
  car_job +$490 (car), hot_order +$1500, taxi_fare +$782 (fare),
  getaway_job +$1688, delivery_job +$1126 (delivery), each equal to the
  job's own RESULT pay. (mm2.log is cut short in most runs, the game
  buffers it, so not every line is there.)
- Regression (smoke, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit,
  onfoot_jump, ped_variety, wanted_busted, wanted_escape, wanted_many
  London, car_job, hot_order, taxi_fare, getaway_job, race_mode): all
  PASS, no `RESULT FAIL`. The hook owner installed four DLL builds in the
  test bed during the batch (b411cbb7, b1840c4b, 28d80e5c, 4b166987); on
  the first three, onfoot, onfoot_hit, onfoot_jump and wanted_escape were
  killed 10 s after "finished; quitting" (the game didn't exit). Rerun on
  4b166987 (with delivery_job): all PASS and exited normally, as did every
  run before (db452c08) and after on that DLL. `tools\make-release.ps1
  -Version 0.0.0-savetest` built a package with persist.lua and payoff.lua
  and no save; `uninstall.ps1` on a stand-in folder kept
  `modtown_save.txt` / `.bak` and deleted them with `-RemoveSave`.

Open / next:
- One save for everyone on the machine (not per game profile in
  `players\`); the hook's "playerfile" path is there if wanted.
- (garage-shop: repairs, cars for sale and resprays at the same garages;
  "The garage's shop" below.) Only one thing to spend on; ideas: a bail fee, buying a car at a garage
  (spawning one is the risky part), repairs.
- ~~The pay-off hint and the garage's "Lose the cops first" take turns on
  line 1 while you wait at a garage with an order.~~ (polish-release: one
  message, "Lose the cops or B: pay off $1000".)
- The level-end save needs the state to end (back to the menu); a
  crash or Alt-F4 loses the walking / theft counts since the last event
  (cash never: it's saved at once). Not checked: whether quitting from
  the pause menu straight to Windows ends the state first.
- The job payout calls into persist are checked by the job scenarios'
  `career: +$...` log lines, not by a RESULT line of their own.

### The garage's shop: repairs, cars for sale, resprays (garage-shop branch, 2026-12-10)

Lua only (new `shop.lua`; `persist.lua`: three career counters, a spend kind
per counter, a fifth stats page, a respray isn't an escape; main.lua: no new
top-level local, `M.shop` a field like `M.payoff`, init with its hooks,
update after the pay-off's, `api.shop`; payoff.lua / jobs.lua / route.lua
untouched). Switches and prices in config.lua under "more to spend it on"
(`shop`, `shopRepair`, `shopBuy`, `shopRespray`). All of it at the three
car-order garages per city, within `shopRadius` (15 m) of the kerb spot,
like the pay-off; paid from persist's wallet (`spend`, saved at once).

Keys (decision): **U** (`shopKey`, "use / pay") and **N** (`shopNextKey`,
"next / new paint"), by context. Neither is used by the game (T R A Z TAB F
Q E C W H I D, arrows, space) nor NuHook (K J for the siren, L , . / for
lights, ` console, F10); the mod already has E, Ctrl, Shift, G, P, B. B
(the pay-off) wasn't reused: while wanted it pays the cops, so "B to buy"
would pay them instead of refusing. GameKeys.ps1 has U and N now.

- **Repair**: stopped (under `shopMaxSpeed` 2 m/s) at a garage in a car
  with damage, the hint "U: repair $2250" (1 s after you stop, again every
  8 s), U pays `shopRepairPerPoint` ($25) per damage point, a point being
  1 % of the car's MaxDamage (the game's units are huge: vpbullet's
  MaxDamage is 343750; a wreck is $2500), at least $50. `Player.Car:
  ClearDamage()` is the whole repair: damage 0, the engine smoke stops,
  and the model's breakables, texel and 3D damage are reset (lua-api-notes
  "Car damage and repair"). Allowed while wanted unless a chasing cop is
  within `shopCopRange` (40 m). Refused: "Nothing to repair", "Stop at the
  garage first", "Repair $2250: you have $0".
- **Buying a car**: on foot at a garage and not wanted, the offer shows
  ("New Beetle $2000: U buy, N next"); N steps through `shopCars`, U buys
  the one shown. Six stock player cars (their own tuning, audio and paints:
  nothing to generate), priced by class (`shopClassPrice`): New Beetle and
  Mini Cooper (compact $2000), London Cab ($2500; a cab takes taxi fares),
  Mustang GT and Audi TT (sports $4500), Aston DB7 (exotic $8000); a random
  stock paint. The player car is rebuilt as it (main.lua's
  `switchPlayerCar`, the stealing path: audio fix, ReInit, physics reset at
  the spot, `eStats.switches`; the car you had is left parked where it
  stood, as when you steal one) at the first clear spot on the garage's
  kerb, 10 / -10 / 17 / -17 / 24 m along it (`shopKerbAhead`; no car within
  6.5 m, ground under it, on the top surface, not where you stand), facing
  the traffic on that side, parked (`SetDrivable(false)`) until you get in
  with E. Not a theft: no crime, no `cars_stolen`, no stars. Refused: "Lose
  the cops first", "Mustang GT $4500: you have $1000", "No room at the
  kerb: try again".
  Decision: a bought car is the player car like any other: a bust or a
  wasted respawn rebuilds your home car, and leaving it parked keeps it
  only while it's one of the `maxParkedCars` stand-ins. No garage storage
  across levels (the save would need a car slot and a spawn at level start).
- **Respray** (the optional part; cheap enough): wanted, stopped at a
  garage in a car, no chasing cop within 40 m, and unseen for
  `shopResprayUnseen` (6 s: copsight's unseen time while it runs, else the
  calm time with no chasing cop near), N pays `shopResprayPrice` ($750):
  the next stock paint (when the model's paint count is known from
  VehicleList: player cars; traffic models keep theirs) and one star less;
  the last star calls the cops off as losing them does (`lostBy`
  "respray", not counted as an escape). Hint "N: respray $750, one star
  less" 3.5 s after you stop (after the pay-off's own hint). Refused: "No
  heat on this car", "They saw you: wait 5 s", the cop range, the cash.
  Lowering stars is new: main.lua's hook sets the level and heat to the
  lower star's threshold and redraws the stars.
- **Career**: new save keys `repairs`, `cars_bought`, `resprays` (spend
  kinds "repair", "car", "respray"); older saves read them as 0. P shows a
  fifth page: "Repairs 1  cars bought 1  resprays 2".

Tests: `garage_shop` (autotest `shop.lua`, docs/testing.md) with real U /
N / E / UP / DOWN / SPACE / P; `to=off` is the control.

Results (test bed, hook DLL as installed, screenshots read):
- `garage_shop` sf (`-102851`) and London (`-103543`): PASS, all 19 RESULT
  lines ok in each. Repair: hint "U: repair $2250" at 90 % damage with the
  engine smoke on screen (`gs_repair_hint`), refused with $0, then damage
  90 % -> 0, $2250 paid, smoke gone (`gs_repaired`); "Nothing to repair";
  U at 2.5 m/s "Stop at the garage first". Respray: N 1.3-1.6 s after
  getting wanted "They saw you: wait 6 s"; after 9.6-12.1 s unseen 2 -> 1
  star, paint 0 -> 1 of 5 (teal -> blue on screen, `gs_respray`); again:
  0 stars, lostBy respray, escapes unchanged. Buying: offer "New Beetle
  $2000: U buy, N next" on foot (`gs_offer`), "Lose the cops first" while
  wanted, N x3 "Mustang GT $4500: U buy, N next", refused with $1000, then
  bought: the player car a vpmustang99 at the kerb 10 m on from the garage
  spot, 0.0 m from the spot found, still 1.3 s later, the old car parked,
  0 crimes, 0 cars stolen, cash 5500 (`gs_bought`: the green Mustang at the
  kerb ahead, the old car beside you; London `gs_bought_top` from above);
  E gets in (no crime), UP drives it 8.7-18.1 m in 1.5 s; P page 5
  "Repairs 1  cars bought 1  resprays 2" (`gs_stats5`). The game's names:
  "VW New Beetle", "Mini Cooper Classic", "London Cab", "Ford Mustang GT",
  "Audi TT", "Aston Martin DB7 Vantage" (4-5 paints each, the cab 2).
- Controls `garage_shop to=off` sf and London: FAIL as they must (16
  RESULT FAIL: no hint, no repair, no respray, no purchase).
- On the way: the first rounds priced a repair at $120313 (the raw
  DamageAmount); a damage point is now 1 % of MaxDamage. Twice the test's
  car was shoved out of the garage while waiting (sf docks: a kerb-lane car
  pushed it 27-69 m); the test now holds the handbrake (real SPACE) while
  it waits and puts the car back with a physics reset if it moves 4 m+.
- Regression (hook 4b166987): smoke, onfoot, onfoot_keys, onfoot_traffic,
  onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
  wanted_many London, carjack_light, car_job, hot_order, save_progress
  to=write then to=read (17 values read back now), save_corrupt,
  race_mode: all PASS, no `RESULT FAIL`. (Seven of them gave up waiting
  for the game lock in the first batch and were run again.)


Open:
- On screen the shop's hints share line 1 with the jobs' and the pay-off's
  messages; the shop waits 1 s (3.5 s while wanted) after you arrive so the
  others go first, but a job message can still overwrite a hint (the hint
  comes again 8 s later). The polish-release branch is changing how the
  pay-off and "Lose the cops first" alternate; the shop's timing may want
  the same treatment.
- No map icon or sign that the garages sell cars and repairs; the hint
  only shows when you're there.
- The repair test damages the car with `AddDamage` (smoke, no dents); the
  dent reset is from the hook source, not seen on screen.
- Bought cars aren't kept across a bust, a level or a game session.
- A respray in a traffic model changes no paint (its paint count isn't
  known from Lua).
- The bought car can be placed beside a stopped traffic car in the next
  lane (only the spot itself is checked, 6.5 m clear).

### Cop steering by hook offset (cop-steer branch, 2026-12-10)


Replaces siren.lua's velocity slide (`copSirenSteer`), which crabbed the cop
sideways and didn't look at what was on the side it pushed to.

Hook (C++, in `mm2hook/modtown.patch`):
- `aiPoliceOfficer:SetSteerOffset(offset, rate)` (clamped ±6 m, lasts 4
  updates, eased in and out at `rate` m/s), `:ClearSteerOffset()`,
  `.SteerOffset`, `.SteerLine`, static `SetSteerLookahead(s, min, max)`, plus
  `.SteerResult` / `.SteerDebug` for diagnostics. After `DriveRoute` (Forward
  state only, chasing only) the hook re-solves the steering for a point on a
  line beside the AI's own (see lua-api-notes).
- `PHYS:CollideMask(from, to, instFlags, excludeFlags)`. Parked cars are
  bangers (flag 2), which `Collide` (0x20) never hits.
- DLL: test bed and main folder were db452c08…, now
  **4B1669874E6F5C4DB398FCC5544A515E** (pdb FECCCA19…). Backups in
  `mm2hook-backup`:
  - `dinput/MM2Hook.modtown-pre-copsteer` (test bed, db452c08)
  - `.modtown-pre-copsteer-main` (main folder, db452c08)
  - `.modtown-copsteer-v1` (b411cbb7, the first build)
  - `.modtown-copsteer-v2` (the installed one)

Decisions:
- **Line-anchored pursuit, not a shifted target.** A chasing cop's target
  is its route end, 95–160 m ahead. Moving that point sideways did nothing
  (first build: the cop hit the truck). The line runs through the target
  along the anchored direction, and the cop pursues a point on it
  speed×0.5 s (6–15 m) ahead.
- **The lateral move is measured across the car's heading**, not the
  cop's. A 2 deg error 40 m back reads 1.4 m, which made the gap 0.18–0.33 m.
- **Probe the side it steers to**:
  - rays at 0.08 m and 0.7 m for kerbs and walls;
  - `CollideMask(.., 2, 8)` for parked cars;
  - the bodies of traffic, cops and the player.
  - Hits with `Normal.y ≥ 0.7` or under 0.3 m are ignored, because a rise
    reads as a kerb.
  - Room short of the gap: the cop is capped to the car's speed +
    `copSirenSteerBlockedSpeed`.
- **Hold, never pull in.** A kept car whose cop is already further out
  than needed gets move 0. Without this the cop was drawn from 2.0 m to
  0.76 m (sf).
- **Snap on a line jump.** When the AI target swaps, `SteerLine` jumps by
  metres. The eased offset lagged, and a regression run (`-012637`) spun
  the cop (crab 84 deg). Now the rate is 1000 on a jump of 1 m+, and the
  clamp never pulls back past where the cop is. Offset max in the RESULT
  line now reads up to 6 m (it holds the cop where it is).
- The slide stays as the fallback (older hook, or
  `copSirenSteerMode = "slide"`). Tunables are `copSirenSteer*` in
  config.lua. The diagnostics (`COPSTEER` lines) are kept in the autotest.

Numbers (cop_yield; gap = closest body gap; crab = cop heading vs velocity
within 25 m of the car, max / avg):

| case | slide | steer |
|---|---|---|
| London to=wide (Eurocargo; control without steering was rear-ended) | old DLL `-001706`: 0.63 m, crab 5.8 / 2.1; new DLL `-011526`: 0.60 m, 8.0 / 2.2 | `-011132`, `-013405` (to=wide), `-012700`, `-013347` (default, same truck): 0.78–0.79 m, crab ≤ 0.5 / 0.0, no contact |
| sf to=wide (one-lane, no room to pull over) | `-011616`: 0.60 m, 7.6 / 2.4; earlier rounds swiped twice | `-011435` (van): 1.02 m, 2.3 / 0.2; `-011228` (truck): 0.77 m; `-013424`: 1.10 m, 0.5 / 0.1; no contact |
| sf default | `-013108`: 2.02 m, 0.1 / 0.0 (4 frames steered) | `-013244`, `-013305`, `-013326`: 1.43–2.18 m, crab ≤ 0.3 / 0.1 |

Screenshots `modtown_shot_cy_pass.png`:
- `-011132` and `-013405`: the cop runs straight beside the stopped brown truck.
- `-011435`: the cop passes the blue van over the centre line.
- `-013244`: the cop is on the centre line past the pulled-over taxi.

Chases (on the new DLL):
- `stars_run to=2_pin_close`: lost them in 35.3 s (`-011743`) and 34.1 s
  (`-013751`), 0 cop contacts, 0 walls hit. The previous round was 34 s,
  0 contacts.
- `wanted_many` London: 4 cops chasing, alive after 4.5 s.

Regression on 4B166987 (test bed), all PASS, RESULT lines read (logs
`-012015` to `-012856`): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many London, siren_yield, cop_yield sf / London, oncoming_yield
London to=cop, red_hold London, state_clear, race_mode Blitz,
carjack_light. After the hold/snap fix, the siren and chase runs were run
again, all PASS (`-013244` to `-013751`). Logs are in the cop-steer worktree.

Open:
- sf to=wide still FAILs the test's own yield criteria ("never yielded" /
  "in the cop's way"): the one-lane car has nowhere to go. The cop now
  passes it on the centre line without contact.
- A target about a metre ahead with an offset still gives a sharp steer.
  Under 30 m the aim point is the target moved sideways; a fix (fade the
  offset or pursue along the line) needs C++.
- On one-lane streets the probe sees kerbs and walls on both sides, so the
  wanted offset's sign can flip between probes.
- No cop_yield run had a real parked car on the steer side; the probe was
  checked against parked cars only in `steer_probe`.
- Anchoring on curves is untested (re-anchors after 15 deg).
- Real multiplayer is untested.
- Follow-ups: see the cop-steer-2 section below (unfinished).

### Cop steering follow-ups (cop-steer-2 branch, 2026-12-10/11) - MERGED: hook v4 crash guards in; steer line mode 2 stays off

**Results (2026-12-11 evening, main session, v4 37048b39 in test bed and
main folder; old 4b166987 backed up as `-pre-copsteer2-v4` /
`-pre-copsteer2-main`).** WER's crash box is off (HKCU `DontShowUI` 1, the
user's OK), so a crash can't hold the game lock again.
- `road_id_guard` ok: 6300 CurrentRoadId reads, 5439 of them -1, no crash.
  `long_print` ok: the game ran on after a 20000-character Display().
- Steering, mode 2 vs its control: no gain. `cop_yield to=line2` and
  `to=legacy` ok; `curve_line2` and `curve_legacy` both clipped (sf);
  London found no curve car for either; `wide_line2` and
  `wide_line2_nolatch` both: the truck never yielded; `parked_line2` /
  `_noprobe` not staged (late), `parked_line2_nolatch` ok. Default
  `cop_yield` (mode 0) ok. So `copSirenSteerLine` stays 0. Open: the wide
  truck not yielding, and the curve clip, happen with the old line too.
- Regression on v4: 61 runs ok (the 10-run set, London, jobs, routes,
  saves, yields, carjack / copsteal, garage_shop, water_reset);
  `readme_keys car=vpcop` London 17/17, sf one jump check lost to a limo
  hitting the walker (Health 70 in `rk_run`).


**2026-12-11 round (hook owner): crash guards built, no game run possible.**
- Hook v4 (`dinput.modtown-copsteer2-v4.dll` / `.pdb` in
  `..\mm2hook-backup`, MD5 37048b39 97d6b944 e5d17676 cf94b058; also in
  `mm2hook-src\...\bin\Release\out`; modtown.patch regenerated, it
  reverse-applies). v3 + three changes:
  - `aiVehicle.CurrentRoadId` (Lua) is `aiVehicle::SafeRoadId`: -1 when the
    road pointer is NULL. The game's own read (0x551BF0: `mov eax,[ecx+4Ch];
    movsx eax,word [eax+0Ah]`) crashed a 3-star chase at 0x551BF3 (EAX 0),
    called from siren.lua's kerbOffset. Details in lua-api-notes.
  - The print handler truncates. A Lua `Display()` over 4096 characters
    went through `vsprintf_s`, whose overflow is a fast fail (c0000409,
    ucrtbase +0x9D132, parameter 5) that leaves Windows' error box up and
    blocks the game lock. This is the "second crash" (`water_reset
    to=bust`): its log line listing the cars at the origin. Seen in the
    minidump of play-fixes' 2026-12-11 15:46 water_reset run on 4b166987
    (stack: game `Displayf` -> hook print handler -> ucrtbase). The same
    offset killed car_job at level load on 2026-12-10.
  - `SetSteerMode` default 0 in C++ (master's Lua never calls it).
- Lua: kerbOffset treats -1 / nil as no road; config `copSirenSteerLine`
  0 (was 2) until mode 2 has numbers; `cop_yield to=..._line2` runs mode 2.
  New scenarios `road_id_guard` and `long_print` (hookstate.lua).
- **Not run (blocked)**: at 15:46 play-fixes' water_reset crashed on
  4b166987 with c0000409. WerFault 3840 and the dead midtown2 23664 (28 KB)
  were still up at 16:25, so `Enter-GameLock` waits. Neither process is
  this session's. Nothing was installed. Test bed and main folder are still
  4b166987.
- Next, once the box is dismissed:
  1. `road_id_guard` on 4b166987 (control: should crash with a Guru
     Meditation; the hook catches c0000005, so no WER box).
  2. Install v4 in the test bed (back up 4b166987 first), then
     `road_id_guard`, `long_print` and `water_reset to=bust`.
  3. The steering runs below with `_line2` against their controls.
  4. Full regression, then the main folder.

Status (2026-12-10): the work is not finished. It stopped because the game lock could not be
taken. A `midtown2.exe` (pid 11544, started 10:50:39 with no live parent,
28 KB working set) stayed up after a run. `Enter-GameLock` waits for no game
to be running, so no runs or DLL swaps were possible from then on. Ending
that process is the user's call. **The test bed has the v2 DLL. The main
folder still has 4b166987.** None of this is merged.

What changed (decisions):
- Hook, `aiPoliceOfficer` (in modtown.patch). `SetSteerMode(0..2)` /
  `GetSteerMode()` is a static setting that applies to every cop.
  - 0 = the cop-steer behaviour, kept as the control.
  - 1 = the AI's target line, pursued along the line at every distance. The
    near-target sideways aim is gone, and it re-anchors only past 20 m.
  - 2 = the road's centre polyline (`aiPath` centre vertices). It uses
    mitred offset vertices and pursues the lookahead along the arc, so the
    line follows bends instead of re-anchoring after 15 deg. It falls back
    to 1 when the cop is off any road. The cop is left alone (result 7)
    when it heads 40 deg+ off its road, which means turning at a junction.
  - Also new: `SteerPath`, `SteerLineAt(pos)` (where a point is across the
    steering line, so Lua measures "move" against the road line, not the
    cop's right) and `SteerRoad` (diagnostics). Notes are in lua-api-notes.
  - The C++ default is mode 2, so an installed DLL changes behaviour for
    master's Lua too (master never calls SetSteerMode). Set the default to
    0 before merging if mode 2 isn't proven.
- Lua, siren.lua (config.lua `copSirenSteerLine`, `...SideLatch`,
  `...ProbeAlongCar`, `...Follow`, `...FollowGap`, `...FollowMax`):
  - The side is picked once per episode (latch).
  - It switches to the other side only once, only if that side probes
    clear, and never across a known kerb.
  - The probe casts from points along the car, not only from the cop. The
    cop-point ray is skipped while the car is 15 m+ ahead: on a bend it hit
    the outside wall.
  - When neither side has room, the cop holds its line and follows at
    car speed + (gap - 8 m) * 0.8 for up to 6 s, then falls back to the
    old creep.
  - The parked stand-ins (vehCar list) count in the body check.
- Autotest, cop_yield modes:
  - `to=curve` finds a car before a bend: 20 deg+ between 12 and 60 m, the
    road going on 80 m. London uses 8-45 m and 55 m. No vertex may turn
    more than 30 deg, so 90 deg corners are rejected.
  - Controls: `legacy` (mode 0), `line1`, `nolatch`, `noprobe`.
  - `parked`, `parked_tight` and `parked_standin` stage a parked car on the
    steer side: a real giz_pcar moved there, or a vehCar stand-in.
  - The new `RESULT cop_yield steer2` line reports steer max, the biggest
    frame change, frames over 0.5, hook results, flips, switches, follows
    and the curve turn. `RESULT cop_yield parked` reports the parked car.

Numbers (sf, `logs\` of the cop-steer-2 worktree):

| run | mode | gap | contact | crab max | steer max | >0.5 frames | flips/switches |
|---|---|---|---|---|---|---|---|
| -101053 straight | 2 (v1 dll) | 1.98 m | none | 0.4 deg | 0.15 | 0 | 0 / 1 |
| -095733 curve -49 deg | 2 (v1) | -2.04 m | accident | 82.9 | 1.00 | 153 | 1 / 1 |
| -101540 curve -98 deg | 2 (v1) | -0.36 m | accident | 82.4 | 1.00 | 205 | 0 / 0 |
| -103202 curve -98 deg | **0 control** | -0.65 m | accident | 41.5 | 1.00 | 210 | 0 / 0 |
| -103813 curve -36 deg | 2 (v2 dll) | 5.44 m | none, never passed | 20.2 | 1.00 | 1118 | 8 / 0 |

- The -98 deg "curve" was a 90 deg street corner (path 299). The search now
  rejects corners, so those runs are not bend tests.
- -095733: the straight-ahead probe hit the bend's wall, and the cop
  switched to the car's kerb side. That led to the probe-along-car and
  no-switch-across-kerb rules.
- -101540: during the follow hold the v1 line drifted 2.6 m. The v1 line
  interpolated `GetSideDirection` between vertices; v2 uses mitres instead.
- -103813 (v2): the line went the wrong way. `Project` returned the
  piece's tangent with its sign flipped, so the road direction and lane
  distance came out mirrored (the line 6 m off, 8 flips). This is fixed in
  v3 (built, MD5 8611f405..., not installed or run). v3 also stops
  following a road more than 15 m past its ends and adds `SteerRoad`.
- London `to=curve`: no candidate found (-103032, -103703). The relaxed
  London window is untested.

DLLs (`..\mm2hook-backup`):
- `dinput.modtown-pre-copsteer2.dll` / `MM2Hook.modtown-pre-copsteer2.pdb`:
  4b166987, the test bed's DLL before this branch.
- `-copsteer2-v1`: 6489b98a.
- `-copsteer2-v2`: 1a9935e2, in the test bed now.
- v3, 8611f405: only in `mm2hook-src\...\bin\Release\out`, matching
  modtown.patch.

Open (next session):
1. Clear the stuck game. Restore 4b166987 in the test bed, or install v3
   (back it up as `-copsteer2-v3`).
2. With v3, run cop_yield, `to=curve` and `to=curve_legacy` (sf + London),
   `to=wide` and `to=wide_nolatch`, `to=parked` and `to=parked_nolatch` /
   `parked_noprobe`. Look at the cy_pass screenshots.
3. The near-target sharp steer (goal 1) has had no clean run with the fix:
   the only mode-2 pass (-101053) had steer max 0.15. Compare against
   `to=legacy` on a straight road.
4. The parked-car check in a real run (goal 4) has not run yet.
5. Full regression, then the main folder (back up its 4b166987 first as
   `-pre-copsteer2-main`).
6. The cop scan costs 4-5.7 ms avg in these runs. Compare it with master.

### Release polish and 0.2.0 docs (polish-release branch, 2026-12-10)

Lua and docs only (the hook DLL and siren.lua untouched; main.lua: no new
top-level local, `hudMessage` calls `M.hudWatch` and `api.watchHud` sets
it, for tests). Changes in `route.lua`, `payoff.lua`, `jobs.lua` (one
`require`, the refusal's text, `J.orderCarAt`), config.lua (`jobRoute*`,
`payoffRefuseText`); new autotest `controls.lua` (`readme_keys`),
`route_start` in `routes.lua`, a line-1 check in `car_job`;
`make-release.ps1 -OutDir`; release README, VERSION 0.2.0, docs.

**Route guidance at a job's start (route.lua).** The job-routes open item
("Turn round" taking turns with "Left now" standing in a junction) came
from the start spot itself: sf's open road start is right on junction
40's centre, 8 m past the end of path 37 (the hop from a path's end to
its junction's centre is 15-80 m). `roads.from` puts you on one of the
junction's roads and decides from your heading whether its way runs
ahead or behind: inside the junction both are guesses, and crawling or
turning there swung the answer. Measured in the job-routes worktree's
14 `job_route` logs (first 20 s of line 2): 6 flip-backs (an instruction
back to the one before within 4 s), e.g. "Left now > Turn round > Left
now > Turn round" in 10 s.

Decisions:
- **In a junction, say the way on from the way you face**
  (`jobRouteInJunction`, 3 m): when you're past your road's end and
  within its hop (+3 m) of the junction's centre, the route goes from
  that junction (no "which road am I on"), and its word is the angle
  between your heading and the road to take: "Left now", "Sharp right
  now", "Turn round" only past `jobRouteBehind` (150 degrees); roads
  behind you don't count as "other roads" for Sharp / Slight.
- **A hold** (`jobRouteHold`, 2 s): a new instruction ("side@junction":
  "Right" and "Sharp right" at one junction are the same one, and keep
  the word first given) replaces the one shown only after it has been the
  answer for 2 s; at once when you've passed the junction it named (not
  on the way any more and 8 m moved, `jobRouteHoldMove`) or jumped
  (`jobRouteHoldJump`, 20 m between two guides: a respawn or a test's
  teleport). 1 s was not enough in London (flip-backs of 1.5-2.1 s).
- **"in 80 m" runs to the junction's entry** (`jobRouteStopLine`): the
  end of the road you're on, not the junction's centre; "now" from 25 m
  before it, and 0 m inside it.
- The old behaviour for A/B: `cfg=jobRouteInJunction:false,jobRouteHold:0,jobRouteStopLine:false`.

**Line 1 at a garage while wanted (payoff.lua, jobs.lua).** With a car
order at a garage while wanted, "B: pay off the cops ($1000)" (the
pay-off's hint, every 8 s) and "Lose the cops first" (the garage's
refusal, every 4 s) took turns. Now both say one message,
`payoffRefuseText` "Lose the cops or B: pay off $1000": the hint uses it
when you're in the ordered car at its garage (`jobs.orderCarAt`), the
refusal asks `payoff.refuseText()` (which also restarts the hint's
timer). Away from an order, or on foot, the hint is unchanged; with the
pay-off off the refusal is the old text. `payoffRefuseText = false`: the
old two messages.

**Release 0.2.0 docs.** `release\VERSION` 0.2.0; README: a "New in
0.2.0" paragraph, the jobs (car orders with the combined refusal, hot
orders, taxi fares, fragile deliveries, getaways), route guidance, saved
progress (where the file lives, its `.bak`, when it's written, P's four
pages), the pay-off; known issues from this file's open items (route
guidance in London's big junctions, no lane advice, on foot the driving
route; cargo / contacts are kerb spots; one save per computer, Alt-F4
loses walking / theft counts; the pay-off the only spend). No new
third-party code, so THIRD-PARTY-NOTICES is unchanged. docs/release.md:
`make-release.ps1 -OutDir` (new: a trial package under `dist\scratch`
without touching `dist\`), a "Versions" note. Decision: the 0.2.0 zip is
built by the main session after this round's merges (the hook DLL changes
this round); `make-release.ps1 -OutDir dist\scratch` from this branch
packaged fine (README byte-identical to `release\README.md`, no test mod,
no save) and was deleted.

Tests (`route_start` in routes.lua, `readme_keys` in controls.lua, the
line-1 check in `car_job`; docs/testing.md). Results so far (test bed,
real keys; hook DLLs 4b166987, then 6489b98a and 1a9935e2 installed by
the hook owner during the batch):
- Before, standing still (`route_start to=still` equivalent, first
  version): sf car 12 spots, foot 12 spots: 0 changes but one; the flicker
  needs movement. Moving about (crawl in the car, a short turn on foot):
  old code sf car 0 of 13 spots flipped back, London car 3 of 13
  (`-100851`: "Left now > Sharp right 90 m > Left now", "Turn round >
  Left in 40 m > Turn round"); old behaviour by config London 1 of 13
  (`-104835`), sf on foot 0 of 13 (`-102705`). A first version that
  circled on foot non-stop flipped at 13 of 13 spots (spinning on the
  spot changes the answer for real: dropped as a test).
- After (in-junction + 1 s hold): sf car 0 of 13 (`-101123`, 14 holds),
  sf foot 0 of 13 (`-101359`, 22 holds), London car 2 of 13 (`-103924`:
  "Slight left now > Turn round 1.5 s > Slight left now", "Right now >
  Sharp right now > Right now"): hence the 2 s hold and the side-based
  instruction (not yet run in the game).
- Screens: `rs_1` (sf start, in the junction turning left): "Box truck:
  right now - docks 360 m" under "New order: a box truck ($700)".
- `make-release.ps1 -OutDir dist\scratch` packaged 0.2.0 from eb8bfe0
  (clean tree), deleted after.

Blocked: the batch's `car_job` run (10:50, DLL 1a9935e2) crashed during
level load before the autotest wrote a line (ucrtbase.dll 0xc0000409,
offset 0x9d132, a fast-fail / abort; WER report b3c26473). The Windows
"has stopped working" dialog (WerFault 17292) keeps the dead
midtown2.exe (11544) alive, so every runner's game lock waits on it; this
session may not close it (denied). Still to run once it's dismissed: the
route_start runs with the 2 s hold, car_job and its control
(`cfg=payoffRefuseText:false`), readme_keys car=vpcop, job_route sf /
London, and the regression set.

### Play-test fixes: water reset, line 1, bought cars (play-fixes branch, 2026-12-11)

Lua and docs only. **Status: merged and tested 2026-12-11 on hook v4.**
`water_reset` and `to=bust` ok (reset at the kerb spot 0.2 m off, 975 m
from the origin, facing as set; shot `wr_reset`: car at the kerb, WANTED on
the bottom line); the control (`rebuiltResetSpot`, `waterResetToRoad` off,
`waterHudFixDelay` 9999) FAILs at the origin. `garage_shop` sf / London ok
including `gs_bust_kept` (the bought Mustang after a bust). `hud_queue`
first lost the pay-off hint to the shop's respray hint the frame it came
back (a hint over a hint showed at once): fixed in hudline.lua (same kind,
other source waits `hudEventMin`) and the test now takes the first pay-off
hint after the refusal: ok sf / London (back 3.0 s after it, shot
`hq_hint_back`); `to=off` FAILs both checks.

**Water reset at the world origin (cause found).** The game's water reset
(mm2hook `EscapeDeepWater` -> `mmPlayer::Reset`) puts the car at
`vehCarSim.ResetPosition`. `water_reset to=bust` (`-154604`, DLL
4b166987) logged it: (-345.9, 26.9, -285.3) at the start (Cruise's start
spot: the "jump of 280-290 m" in the notes), **(0, 0, 0) after the
mod's busted respawn**: `Player:ReInit` zeroes it, and placeRebuiltCar
put that zero back after its physics reset. So every rebuilt car (respawn,
stolen, bought) went to the origin from the water. Fix:
- placeRebuiltCar leaves the reset spot where it puts the car, facing the
  same way (`rebuiltResetSpot`; false = the old bug, for the control).
- world.lua "a car in deep water": every `waterCheckEvery` s in a car,
  once the car is under a HasWater room's level, the reset spot becomes
  the kerb of the nearest road to where it went in (main.lua's
  sidewalkSpot), facing along it away from the water
  (`waterResetToRoad`).
- HUD: the game's message sets mmHUD +0xA20 (mid-screen lines) and
  SetMessage2 never clears it (lua-api-notes). `waterHudFixDelay` s after
  the reset jump, hudline.reposition() re-shows line 1 at position 0.

**Line 1 (hudline.lua, M.hudline).** Kinds event / info / hint, a queue,
same-source replacement, a cut hint or info shown again after the event
(`hudQueue`, `hudEventMin`, `hudWait`). Hints: shop (repair, respray, the
offer on arriving), pay-off; info: stats pages, start line, health,
cargo. Test `hud_queue [to=off]` (autotest hudqueue.lua).

**Bought car kept** (`shopKeepBought`): buying sets the respawn car
(homeCar) and its paint, so a bust or wasted respawn gives the bought car
back at the kerb. garage_shop has a new last step (busted, the car must
be the vpmustang99, shot `gs_bust_kept`). Not across levels or sessions.

Blocked: `water_reset to=bust` (first version, SetMatrix drop) crashed at
the drop (15:46:26, ucrtbase c0000409 offset 0x9d132, the same signature
as polish-release's car_job crash); its WerFault dialog (PID 3840) and a
midtown2 child (23664) stayed up and held the game lock for 40+ min; this
session was not allowed to close them. The scenario now drops the car
with a vehCar:Reset at the spot (no 90 m physics sweep); whether that was
the crash's cause is not known. Still to run: water_reset (to=bust and
the control `cfg=rebuiltResetSpot:false,waterResetToRoad:false,waterHudFixDelay:9999`),
hud_queue and `to=off`, garage_shop, and the whole regression set.

### Cop yield on bends and for wide cars (cop-yield-fix branch, 2026-12-12)

Lua, test and docs only; every run on hook v4 (dinput.dll md5
37048b3997d6b944e5d17676cf94b058), logs in the worktree's `logs\`.

**Wide car never yielded (fixed).** A van in a kerb lane has its kerb face
2.02 m from its centre, so the pull-over room was 2.02 - 1.14 half width -
0.3 `sirenPullClear` = 0.58 m, under `copSirenMinPull` (0.8): skipped as
"can't pull over" every time, so it held its lane and the cop had to get
round it at full width (now logged once: "traffic #269 can't pull over for
cop0 (45 m ahead, 17.0 m/s, lane 0, pull 0.58 m: to the kerb, 2.02 m to a
kerb face)"). Fix: a pull that ends at the kerb (not a lane shift) only
needs `copSirenMinPullKerb` (0.4 m). `cop_yield to=wide` / `wide_line2`:
ok 4/4 (0.58-0.76 m over, gap 0.88-3.04 m; shot `cy_pass` -233651: the
van at the kerb, the cop on the centre line). Control
`cfg=copSirenMinPullKerb:false`: FAIL 3/3 "never yielded, in the cop's
way" (-233614, -001204, -004718); before the fix `to=wide` FAILed the same
way (-232948).

**Bend, side 0: the car was pulled into the oncoming lane (fixed).**
siren.lua kerbOffset read the centre row and pavements at the car's lane
section k, but side 0's rows run backwards against the centre row (and
side 1): the centre point used was 70 m off on path 301's 36 deg bend
("seg 1/6 ... pos (-246.8,-712.4) ... centre (-307.2,-750.1)"), the far
pavement read as the kerb, and the car was pulled -3.25 m
(`sirenPullMax`) across the centre line. The cop then squeezed between it
and its own kerb (gaps 0.0-0.14 m, touches) or came back into its lane and
clipped it (the "returning cop" of the first reports). Fix
(`sirenRowMatch`): each row is read at section k and at n-2-k and the
point nearer the car's lane is used. `to=curve_side0` / `curve` side 0:
ok 12/13 (pull +1.1 to +1.7 m to its own kerb, gap 0.26-2.89 m; shot
`cy_pass` -004852); the one FAIL (-001413) was an accident 11 s on, after
the pass, cop0 far away (below). Control `cfg=sirenRowMatch:false`: the
car is pulled -3.24 to -3.26 m in 8/8 side-0 runs; with the current
checks FAIL 3/3: "pulled into the oncoming lane" (-001517, -004757, shot
`cy_pass`: the car across the yellow line) and "the cop touched it"
(-000818); before those checks existed 2 more touched (-0.09/-0.10) and
3 passed the old checks.

**Bend, side 1: still open.** 8 side-1 runs with the row fix: 4 ok (gaps
0.00, 0.01, 0.09, 2.66 m), 4 FAIL. Causes seen: (a) -002036: the cop 4.5 m out
(over `need`, never picked) drifts in across the bend towards its AI
target and rear-ends the car at 27 m/s; (b) -001127: mode 0's line jumps
to 14.3 m off when the AI target swaps past the bend; the offset is
clamped at 6 m and pulls the cop 8 m sideways into the car
(lua-api-notes); (c) -003650: the cop keeps steering round the car it
latched (#292, nearly passed) and only looks at the yielded car 0.05 s
after it has hit it (the latch looks at no other car while its car is
beside); (d) -003234: a car 1.44 m from the bend's kerb face can't pull
over at all (0.05 m) and the cop never got past it. Tried: `copSirenSteerPredict` (count the drift in, 1.5 s) and
`copSirenSteerHookMax` (5.8: follow instead of a clamped offset). With
both on 2/2 ok but gaps 0.00/0.01 m; controls: Predict off 1/1 ok,
HookMax off 1 FAIL (cause c, not b), 1 ok, 1 no-pull. No control failed
for its own reason, so **both are off by default** (0 / false), code kept
behind the tunables. A bend car on side 1 turns up about once in 2-4
minutes of search (`to=curve_side1` now looks 120 s).

**Test changes (yield.lua).** Overhead camera (rooftops hid the side view),
accident line with the cop's along/beside/speed/heading + shot `cy_hit`,
new FAILs "pulled into the oncoming lane" and "the cop touched it",
`_side0` / `_side1` modes. See testing.md.

**Regression (final defaults, -005021 to -005519):** smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
wanted_busted, wanted_escape, wanted_many London, cop_yield sf (gap 2.09)
and London (Eurocargo -0.91 m over, gap 0.78), siren_yield, traffic_yield,
red_hold, car_size: all finished, no RESULT FAIL, no crash.

Open: side-1 bend (above); a car that yielded "oncoming" to another cop on
the bend hit the inner kerb after driving on (-235807, -001413); London's
`to=curve` still finds no candidate (not looked at).

### Cop yield on side-1 bends (bend-side1 branch, 2026-12-12)

Goal: a chasing cop gets past a traffic car pulled over on a side-1 bend
without touching it. Staged with `cop_yield to=curve_side1_at301` (new
`_at<path>` mode: your car is parked on the pavement beside path 301, the
sf 36-degree side-1 bend, so the bend car turns up in seconds instead of
minutes). "Control" below = `copSirenSteerAtCar`, `copSirenSteerWatch`
and `copSirenSteerLatchOthers` all off (the cop-yield-fix behaviour).

**Controls on that bend: 5 FAIL of 7** (150621 touched -0.08, 151145
clipped, 152051 clipped, 152808 clipped -0.09, 155509 clipped -0.07;
151727 and 152251 ok). Shots looked at: cy_hit 151145 and cy_pass 150621
show the cop against the car.

Per cause (from cop-yield-fix):
- **(b) the offset measured at the cop.** On a bend mode 0's line runs at
  a slant to the car's lane (towards an AI target past the bend), so an
  offset worked out at the cop, or "hold where you are", drove the cop in
  at the car. Fix `copSirenSteerAtCar` (on): the offset is worked out at
  the car, on the hook's own line (`SteerLineAt` of the spots `need`
  beside it), limited to `copSirenSteerAtCarMax` 5.8 (hook clamps at 6)
  instead of `copSirenSteerOffsetMax`. `SteerLineAt` is only trusted with
  the AI target 30 m or more off and beyond the car (lua-api-notes); under
  that the hook aims straight at target + r*offset, so
  `copSirenSteerNearAim` (on) solves the offset for that aim instead.
  A line jump right after a change of car is now snapped too (st.line
  carried over). AtCar off alone: 151417 FAIL clipped, 154825 FAIL -0.51.
  NearAim on: 155003/155036/155107 ok, gaps 0.36/0.36/0.43 (cy_pass 155107
  looked at: clear gap); NearAim off: 155139 ok 0.16, earlier runs
  153730-153906 gaps 0.07-0.19 (it drifted in beside the car).
- **(a) a cop 4.5 m out never looked at.** Fix `copSirenSteerWatch` 3.0:
  a car is looked at while the cop is up to 3 m further out than it needs
  (held there, never pulled in). Watch off: 154618 FAIL -0.24, 155223 FAIL
  -0.19, both with the test car first looked at ~4.6 m behind (cause a);
  154722, 155400 ok.
- **(c) latched on an earlier car.** Fix `copSirenSteerLatchOthers` (on):
  while latched, the other cars it would pass on the same side count too
  (the furthest-out move wins; log "steering round traffic #a: traffic #b
  ... needs it further out", stats.copSteerAlso). Off: 151532, 154650,
  154754, 155256, 155437 ok but 155642 FAIL clipped -0.18: latched on #260
  until 12 m short of the yielded car, exactly cause (c).
- **(d) a car 1.44 m from the kerb face can't pull over:** a test artefact.
  In -003234 cop #0 had stopped chasing 0.27 s in (state 3, 145 m back);
  the 0.05 m pull was another car during the search. The test now re-picks
  a chasing cop (and waits if none chases). Not seen again.
- `copSirenSteerHoldMax` (pull a cop held far out in to `need`+N): 1.0
  tried after 152151 (held 7 m out, it hit oncoming #289 at the far kerb,
  once in 10); with it 3/3 FAIL before the 30 m gate (153027, 153121,
  152932), its control never failed for that reason, so **off** (false).

**Final defaults on the side-1 bend:** 160545 ok gap 0.39, 160745 ok
0.41, 161027 ok 0.37, plus 161451 (LatchOthers off) ok 0.62; earlier
155609, 155715 ok. Shot cy_pass 160545 looked at: the cop passes in the
other lane with a clear gap. Final defaults 3/3 ok (gaps 0.37-0.41),
against 5 FAIL of 7 for the control. Other FAILs with AtCar on were all
variants since dropped: 152151 (held 7 m out, hit oncoming #289), the
HoldMax 1.0 trio, 155642 (LatchOthers off).

**Mode 2 (road centre line)** was tried alongside: fix ok 0.56/0.81,
controls ok 0.70/0.35, line2 sf/London/wide ok; `curve_side0_line2_at301`
154153 hit an oncoming yielder past the bend with steering already off.
Not adopted; a candidate follow-up.

**Test changes (yield.lua):** `_at<path>` staging, cop re-pick, new FAIL
"the cop hit another car" (another traffic car in an accident within 8 m
of the cop, shot `cy_other`), COPNEAR lines (cars near the cop: along /
beside / heading / speed / yield state), COPSTEER shows the line, "at the
car" and "(further out for #)", RESULT steer shows AtCar, Watch,
LatchOthers (count) and NearAim (frames).

**Open: side 0, the cop hits another car past the bend** (found by the
new FAIL). `to=curve_side0_at301`: defaults 160617 FAIL (#256, oncoming,
stopped at its kerb 25 m past the test car; the cop hit it at 4.0 s with
the offset already 0), 161844 FAIL (#286 at 0.3 s, at the start), 160157
FAIL (#257), 162138 ok; **controls 162017 FAIL (#256) and 162304 FAIL
(#257)**, 161309 ok. So it isn't from this branch: after the pass the AI
swings out across the bend onto oncoming yielders at the far kerb
(`others()` leaves oncoming yielders out, and steering is off by then).
The cy_other shot (160617, 162017) shows the overhead camera's spot, not
the hit: the shot needs to follow the hit car. Also still open: London
`to=curve` (rejections mostly "curve: road ends": its paths are short),
the oncoming yielder hitting the kerb after driving on (not seen here).

**Regression (final defaults):** cop_yield sf (162425 ok, gap 1.53),
London (162447 ok, 0.82), to=wide (162506 ok, 0.82), siren_yield ok,
traffic_yield ok; smoke, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit,
onfoot_jump, ped_variety, wanted_busted, wanted_escape, wanted_many London
(4 cops chasing, alive after 4.5 s), red_hold, car_size (-162651 to
-163024): all finished, no RESULT FAIL, no crash.

### Player cars in traffic (player-traffic branch, 2026-12-12)

Goal: the stock player cars drive in ambient traffic (about 1 in 5, all
paints), jackable as the real car, with cops, yielding, parking and the
shop still working.

**How the game picks traffic** (details in lua-api-notes "How the game
picks traffic models"): `aiMap::Init` fixes every ambient car's model at
level load from the aimap's cumulative `[Ambient Types/Density]` table;
London's Cruise reads `race/london/roam.aimap`, sf `city/sf.aimap`. Lua
runs after that, so **the share and the off switch can't live in
config.lua**: they're the generator's and the installer's.

**Approach (data only, no C++):** `tools/make-player-traffic.ps1` (`-Share
0.2`, `-Cars`, `-OutDir`, `-Remove`; `-Share 0` = remove) writes into
`mods\` from the player's own archives: `<car>_amb.pkg` (RLIGHT dropped,
BLIGHT moved after the wheels: the ambient loader reads parts in order
and stopped on `vpmustang99_WHL0`), `_amb` copies of the `.mtx` pivots
and the bound (else a fatal "needs a bound" dialog), an aiVehicleData
from the bound, and every aimap with a table, stock chances scaled by
0.8 and the 7 cars added (sf: vpbug vpcoop vpmustang99 vpauditt vpdb7
vpbullet vpcaddie; London vpcab instead of vpcaddie). 89 files. The mod
maps `vpbug_amb` back to `vpbug` (main.lua and jobs.lua
`trafficBasename`), and `hasPlayerTuning` accepts stock vp cars. The
installer runs it (`-NoPlayerTraffic`, `-PlayerTrafficShare`); the
manifest-based uninstall removes it. Outputs ignored in .gitignore.

**Evidence** (hook v4 37048b39... in every run): `player_traffic` sf
-105907: 65/300 (21.7 %, 7 models), drive ok (lane 0.48 vs 0.42 m,
moving 39 vs 42 %, no flips), shot `pt_close` a teal Mustang Fastback
from the chase camera, stole a vpbug with real E (paint 1 kept, blue
Beetle in `pt_stolen`), drove 10.2 m. London -105816: 67/300 (22.3 %),
lane 0.34 vs 0.32, `pt_close` Mustang with a floral London Cab ahead,
stole a vpdb7 at 21 m/s (paint 2 kept), drove 16.6 m; earlier London
runs stole vpcab (Bathtub Floral). Controls (files removed) -110016 sf,
-110056 London: 0 player models.

**Cost:** fps sf 57.6 / 57.6 (on / off), London 52.8 / 53.7; game heap
before the game loop 29.3 / 28.8 MB (sf), 29.6 / 29.1 (London); process
private memory peak 364 / 316 MB (the on-runs also steal and drive); load
(menu to Cruise) sf 5.8 / 5.0 s, London 5.1 / 5.2 s. No crash.

**Regression (feature on, -110201 to -110931):** smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
wanted_busted, wanted_escape, wanted_many London, cop_yield sf and London,
traffic_yield, car_size, carjack_cop, garage_shop sf and London,
`readme_keys car=vpcop`: all finished, no RESULT FAIL, no crash.

Open: the free camera aimed at a traffic car from 7 m shows another place
(even with `OneShot`), so the scenario films from the chase camera; the
copies' sound wasn't checked; the drive check's height compare reads
0.00 for both classes (weak). (Races' traffic, the joke paints, car
orders and the reverse lights: done or explained in "Player-traffic
polish" below.)
After the first release, keep iterating on any area above, or add new ones
(combat-free interactions, more actions, mission ideas, multiplayer
considerations).

### Player-traffic polish (traffic-polish branch, 2026-12-12)

The open limits of the player cars in traffic.

- **Cruise only.** Of every `race/<city>/*.aimap` only London's
  `roam.aimap[_p]` has a `[Ambient Types/Density]` table, so every race
  (and sf's Cruise) used `city/<city>.aimap`'s, which the generator
  patched. `aiRaceData` reads its file line by line (any section order),
  so the generator now patches only `race/<city>/roam.aimap` and
  `roam.aimap_p`, appending the city's table (with the player cars) to
  sf's; `city/*.aimap` stay stock. `player_traffic mode=<race>` checks
  it (census only, 0 player models).
- **Reward paints out.** The silly paints are each car's last
  (`tune/<car>.info` Colors: Spoon!, Bathtub Floral, Big Kitty, Scorcher,
  Classic Chrome; textures `*_rwd_*`, `vpauditt_tiger`, `vpbulletshiny`).
  Nothing in the data limits the paints traffic draws from but the
  package, so the copies' `shaders` entry is cut to the paints before
  them (`-SkipPaints`; indices unchanged, so a stolen car keeps its
  paint). London's cab is black only now. Classic Chrome is a judgment
  call (not a joke, but a mirror car in traffic); drop it from
  `-SkipPaints` to keep it.
- **Car orders name player cars.** `carJobModels` has the 8 vp cars with
  the car menu's names ("VW New Beetle", "Audi TT", ...), `carJobPay`
  1200-3000; "a" / "an" from the label; an order no longer names the
  model you're driving if there's a choice (you start in a vp car).
  `car_job to=vp` checks it.
- **Reverse lights: nothing to fix.** No stock traffic package has RLIGHT
  (or BLIGHT) and the ambient instance reads no reverse-light part; a
  stolen copy becomes the real player car with its RLIGHT.

**Evidence** (hook v4): controls on the old generator's files (the test
bed as merged): `player_traffic mode=blitz` sf -150744 RESULT FAIL 65
player models (shot `pt_race`: a red Beetle beside the Blitz start),
London -150801 FAIL 67; `player_traffic` sf -150817 RESULT FAIL paints:
7 cars in a reward paint (vpdb7, vpcoop, vpbullet, vpauditt paint 4).
New files: sf -150922 census 65/300 (21.7 %), paints 0, drive ok, stole
a vpbug paint 1; London -151047 67/300, paints 0 (`pt_close`: a black
London Cab), stole a vpdb7 paint 2 (blue DB7 in `pt_stolen`); Blitz sf
-151225, Blitz London -151312, Circuit sf -151401: 0 player models in
300. `car_job to=vp` sf -151454: 7 vp models orderable, order "VW New
Beetle" $1200, carjacked `vpbug` with real E (blue Beetle in
`jo_jacked_1`), refused while wanted, delivered $840 (30 % damage);
London -151604: the game's own first order was "a London Cab ($1200)"
(`jo_order`), the Beetle delivered the same way.

**Regression (new files in the test bed, -151714 to -152736):** smoke,
onfoot, onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump,
ped_variety, wanted_busted, wanted_escape, wanted_many London, car_job
(its next order was "a Ford Mustang GT", the game's own pick), hot_order,
race_mode Blitz: all finished, no RESULT FAIL, no crash. `.gitignore`
now ignores `mods/race/` too (it named it in its comment only).

### Cop yield on side-0 bends (bend-side0 branch, 2026-12-13)

Goal: on `cop_yield to=curve_side0_at301` (sf path 301, the 36-degree
bend, the car on side 0) the cop got past the yielded car, then hit
another car past the bend (bend-side1's open item). Also: 161844 (a hit at
0.3 s), the cy_other shot, London `to=curve`.

**Cause.** The car the cop hits is an *oncoming* car that yielded to the
siren: stopped at its own kerb, 20-40 m past the test car, at or just
before the kink. After passing the test car the cop is in the oncoming
lane; its AI target (27-32 m on, past the kink) lies at the inner kerb, so
the AI cuts the inside of the bend: the oncoming side's kerb, exactly
where those cars stop. `others()` left oncoming yielders out of the
steering on purpose (cop-steer), so nothing kept the cop off them.
Evidence: cy_other shots of controls 003450 (cop against blue #255 at the
inner corner), 010301 (red #257), 020536 (cop up on the inner kerb beside
#256 it hit); COPNEAR shows the hit car "onc over 0.8-1.6" (pulled over,
oncoming) and the cop 4-6 m across from the test car, heading 3-12 deg
into the bend.

**Fix `copSirenSteerOncoming` (on).** Oncoming yielders count for the
steering after the cars going the cop's way:
- they're looked at only once pulled over to a known kerb and heading
  against the cop (dot <= -0.8: not the 45-degree ones in a junction);
- where the cop will be across such a car is taken where its heading
  takes it when it's abreast, not where it is now across the car's heading
  (past a kink a cop 20 m back read 5 m off, then the other side: v2's
  "never across" filter made it ignore #257 when it had cut onto that
  car's kerb side, 011143 FAIL);
- latched on an oncoming car, cars going its way that need steering come
  first; an oncoming episode gets no follow and no crawl (following a car
  coming the other way stopped the cop dead in the road, and the next cop
  ran into it, 004524);
- **corridor `copSirenSteerOncomingCorridor`, off by default** (needs
  `copSirenSteerLatchOthers`): a cop held further out than the car it
  steers round needs comes back in as far as an oncoming car stopped at
  the other kerb further on needs, no nearer that car than its own spot;
  log "keeps off oncoming traffic #", `stats.copSteerBetween`. Added in v4
  after 012249 (held 2.45 m off the car it passed, the cop went by an
  oncoming taxi 0.45 m off and clipped it). But on the side-1 bend
  (regression run 031301 touched the test car, -0.07 m) it pulled the cop
  in towards cars it was passing near the junction while a van (#289)
  stood at the far kerb: with it on, side-1 failed 4 of 7 (031301 touch;
  033127 and 034441 hit #289, 033608 and 034441 then followed the car
  26 s and rear-ended it; ok 033202 1.22, 034034 0.39, 034238 0.61);
  with it off 5 of 5 ok (034343 0.58, 034923 0.31, 034957 0.85,
  035157 0.17, 035355 0.41); without `copSirenSteerOncoming` 033439 ok
  0.42, 034312 ok 0.34. Half way between the two cars when there's no room
  (v4-v6) became "the car it passes keeps its spot" (v7), then only an
  oncoming car beyond the passed car's front counts (v8); neither was
  tried enough on side 1 to turn it back on.
- passing an oncoming car under `need` off its course counts as a tight
  pass (the pass speed cap): at 20-28 m/s the AI's cut into the bend beat
  the offset and clipped cars 0.5-1 m off (012249, 014706).

**`copSirenSteerOncomingSkew` 2.4 (the cop's half length; false = off).**
Cars that stop right at the kink stand 12-23 degrees across the cop's
course, 1.6 m over: the nearer of the cop's courses abreast of the car's
two ends is used, and the cop's slanted length is added to the car's
half width. Without it 020022 (#257 at 161 deg, cop held 3.35 m off its
line with 3.7 asked) and 020727 (#257 at 157 deg) touched, -0.40/-0.27 m.

**Runs** (`cop_yield to=curve_side0_at301`; "control" =
`cfg=copSirenSteerOncoming:false`; only runs where the car turned up):
- controls: 003450 FAIL hit oncoming #255 (cy_other: the cop against it at
  the inner corner), 010301 FAIL hit #257 (gap 0.51 m first), 020536 FAIL
  hit #256 (cy_other: the cop up on the inner kerb beside it), 010818 an
  oncoming car 1.33 m off but the test car "didn't drive on"; 011311 and
  012100 ok with no oncoming car there. So 3 hits in the 4 controls that
  had an oncoming yielder past the bend (bend-side1's 162017 and 162304
  were two more).
- v1-v4 (each change above came from one of these): 004011 ok (steered round #257 at 9-15 m/s),
  004524 ok but 0.15 m from #257 after a follow (dropped), 011143 FAIL
  ("never across" filter), 012249 FAIL clipped a taxi 0.45 m off (corridor
  added), 012421 touched -0.45, 013919 ok (no oncoming car alongside),
  014706 FAIL clipped #294 1.06 m off at 20 m/s (tight-pass cap added).
  005110 FAIL was a traffic car rear-ending the test van (cy_hit
  "Reckless driving"), the cop far off.
- v5 (no skew): 014859 ok, oncoming gap 1.68 m (cy_onc: clear gaps on
  both sides, the cop between the taxi and #255), 015106 ok 0.74 m (cy_onc
  looked at), 020022 touched #257 -0.40 m (cy_onc: the cop against a red
  car stopped slanted at the kink), 020727 touched #257 -0.27 m. Both
  touches: #257 1.6 m over at 157-161 deg, the cop held 0.4 m short of
  the offset asked.
- v6 (skew 2.4, the defaults): 020935 ok 0.58 m (#294; cy_onc: a gap),
  022712 ok 0.08 m (#257 1.58 m over at the kink, 163 deg: it asked 4.6
  m, got 3.7-4.0, then the probe cut 4.90 to 4.04; cy_onc: close but
  apart), 022033 FAIL "hit another car" #297: not an oncoming car but one
  going the test car's way, pulled over 22 m past it, that the cop clipped
  cutting back in at 13.6 deg after passing a limo caught at 23 m/s
  (cy_other: the cop and #297 touching at the next junction; the oncoming
  code wasn't steering it then: no "keeps off" for that car).
- v7 (corridor: the passed car keeps its spot): 032319 ok 0.76 m (#255;
  cy_onc: clear).
- final defaults (corridor off): 034804 ok 0.77 m (#294; cy_onc: a gap),
  040140 ok 1.58 m (#255; cy_onc: clear), 040844 and 041454 ok with no
  oncoming car alongside, 042034 ok (none alongside), 042331 ok 1.43 m
  (#256; cy_onc: clear).
- The no-car runs (about half: 002106, 003748, 004722, 005503, 005911,
  010447, 011340, 011711, 012731, 013121, 013505, 014307, 015248, 015635,
  020149, 021200, 021617, 022251, 023023, 023405, 023800, 024323, 024511,
  024858, 025248) and the crash runs (003610, 012554, 024148) aren't counted.

So with the oncoming steering on (v5 on) no oncoming car was hit in the
10 runs that had one past the bend: 2 touches (-0.40/-0.27 m, which the
test FAILs) before the skew, all others ok; with the skew (v6 on) 6 of 6 ok, gaps 0.08-1.58 m.
Without the fix 3 of 4 were hit. Few runs: the car turns up in about half
of them. The margin at a car stopped slanted at the kink is thin (0.08 m
in 022712): the cop doesn't reach the offset it's asked for there, and
the straight side probe hits the outer kerb past the kink.

**Final defaults** (`copSirenSteerOncoming` true, skew 2.4, corridor
off): side 0 6 of 6 ok (034804, 040140, 042331 with an oncoming car
past the bend, 0.77 / 1.58 / 1.43 m; 040844, 041454, 042034 without). Side 1
(`to=curve_side1_at301`, must stay ok): 7 of 8 ok, gaps 0.17-0.85
(034343 with the corridor set off, 034923, 034957, 035157, 035355,
035940, 040508 0.26); **041150 FAIL "clipped"**: a messy chase (three
stars, other cops about, the car picked at 21 m/s): no room by the probe
(cop #16 in the strip, then kerb/wall), the cop followed the car and
clipped it at 11.5 m/s (cy_hit: four cops round the green car). Its
start had an oncoming episode round #295 at 38 m with a 5.83 m move
(the cop's course read 2.88 m on that car's kerb side while it turned
out of the junction); whether that fed the mess isn't shown.

**Regression** (02:56-03:18, with v6/v7, corridor then on): smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
wanted_busted, wanted_escape, wanted_many London (cops chasing, alive),
cop_yield sf (gap 1.48), London (0.83), to=wide (1.67), siren_yield,
traffic_yield, red_hold, car_size: all finished, no RESULT FAIL, no
crash; `to=curve_side1_at301` 031301 FAIL (touch -0.07: the corridor, see
above). Again with the final defaults (03:46-04:25): cop_yield sf (1.83;
an oncoming car past it 0.68 m), London (0.86), to=wide (0.84),
wanted_busted, wanted_escape, wanted_many London, siren_yield, smoke: all
finished, no RESULT FAIL.

**161844 (bend-side1, hit at 0.3 s): a staging artefact.** The cop was
placed 5 m behind a taxi stopped in its lane at the car's speed + 6 m/s.
The test now rejects a car with a slower car going its way just ahead of
the cop's spot ("cop spot: a car ahead of it"). Not seen since.

**The cy_other shot** now follows the hit car (camera between it and the
cop, 34 m up, 1.5 s); new shot `cy_onc` when the cop goes by an oncoming
yielder; new RESULT `cop_yield oncoming` (closest body gap, the tunables,
counts) and FAIL "the cop touched oncoming traffic" (gap < 0 without an
accident).

**Test changes (yield.lua):** the `_at` search runs 200 s (scenario end at
240 s: use `-TimeoutSec 360`); rejections of the _at path/side's cars are
tagged "at: " ("not kerb lane" split from "straight"); `to=bendscan`
lists the bends `to=curve` would take on each path (BEND lines, RESULT
cop_yield bendscan).

**Open:**
- **The car is found in only about half the runs.** sf path 301's bend
  starts 12 m from the path's start (`to=bendscan`: "turns 36 deg 12-60 m
  past 0 m"), so a side-0 car passes both checks (15 m of straight lane
  within 10 deg, then the 20 deg+ bend 12-60 m on) only in its first few
  metres of the path: "at: straight" ~5 per 200 s. Picking it up on the
  path before (walking the lane across paths) would help.
- **"CollideSegment: Primitive too large" during the _at301 search**: 012554
  (frozen, KILLED; your car had been shoved into the bay) and 024148 (a
  control: Guru Meditation at vglBegin+0x45). Both times next to a side
  probe of cop #1 right at a kerb ("kept to 0.24 / 0.68 m (wanted 5.80):
  kerb/wall 4-5 m ahead"): probeSide's level rays at 0.08 m are the
  likely segment (lua-api-notes). Not reproduced; 003610 crashed the same
  way (vglBegin+0x45) without those lines.
- **Slanted car at the kink**: the cop lags the asked offset 0.4-0.8 m,
  and the side probe (straight rays) hits the outer kerb past the kink and
  cuts the offset (022712: 4.90 to 4.04, gap 0.08 m). Letting an oncoming
  episode ignore kerb hits beyond the kink is the next thing to try.
- **The cop cutting back in after a fast pass** (022033: limo caught at 23
  m/s, cop crabbing 13.6 deg back into the lane, clipped a car pulled over
  22 m further on): the same-way steering, not this branch's.
- **Oncoming cars far ahead while the cop turns**: the course read
  from the cop's heading can put it on the car's kerb side 30-40 m out
  (041150: #295, a 5.83 m move asked); a rule like "on its kerb side and
  more than 25 m off: not yet" is untested (v2's flat "never across"
  failed at the kink, 011143).
- **Release yank**: in bend-side1's 160617 the offset easing out during a
  line jump gave a full-lock steer (-1.0); not chased here.
- London `to=curve`: not a lack of bends. `to=bendscan` finds 87 of
  London's 610 paths with a bend `to=curve` would take (sf: 46 of 428);
  the random search just rarely meets a car in the few metres where both
  checks pass. With `_at<path>` it works: `cop_yield to=curve_at334
  city=london` (path 334, 52 deg) 032138 found a car at once, ok, gap 3.72
  m (cy_pass looked at: clear). Not added to the regression list yet.
- The oncoming yielder hitting the inner kerb after driving on: not seen
  in any run here.

### Play-test 22 fixes (play-fixes-2 branch, 2026-12-13)

Eight bugs from play-test 22 (sf and London), each with a scenario in
`playfix.lua` and a control (`cfg=` the old behaviour) that FAILs.

- **One-way route guidance.** `roads.from` kept the wrong-way candidate
  when it was 120 m+ shorter even with its u-turn penalty, so a one-way
  street driven the legal way said "Turn round" and a total that wasn't
  the pay distance. `R.from(.., legalOnly)`: with any legal candidate the
  wrong-way ones are out (`jobRouteWrongWay = false`). London also has
  one-way pairs drawn on one centre line: the pay distance (`roads.distance`)
  took the nearest of the two, the other way's (1219 m paid, 1094 m
  guided). `locate(.., fwd)`: of roads within 1 m of the nearest, the one
  you may drive the way you face; taxi, delivery and getaway pass
  `roads.carHeading()`. The guidance looks further (`jobRouteLegalSnap`,
  8 m): round Trafalgar Square each way's path runs up to ~13 m from the
  other, and on the other way's path the first version said "Turn round"
  just past node 197 (job_route London: the autopilot turned round 2-7
  times, bumped cops, and the game crashed 3 times, see Open).
- **"Right now" after the junction.** The junction counted as "in" up to
  ~20 m past its centre (a big junction's radius), then steady() held the
  passed turn's "Turn round" 2 s. A junction you're leaving (8 m past its
  centre, `jobRoutePastCentre`) no longer counts, and a shown turn 12 m+
  behind you (`jobRoutePassed`, over 110 degrees off your heading) is
  "passed": no hold.
- **P after a bust or during an event.** The stats page is "info", ranked
  under an event, so it queued (2.3 s after the bail, never during a 4 s
  event). A page asked for with the key (`hudline.post(.., now)`,
  `hudAskedNow`) shows at once; an event it cuts short comes back after.
  hud_queue still passes.
- **The lines under the HUD map.** The game centres a line with its
  trailing spaces (docs/lua-api-notes.md "HUD lines and the HUD map"), so
  with the small map hudline pads a line to sit left of it, line 1, line 2
  (jobs.lua) and the stars' line alike, job lines are cut to
  `hudMapLineMax` (30; "WANTED" dropped before the stars with a job, and
  the car's name dropped from the route line if it still doesn't fit), a
  longer line-1 message goes mid-screen (position 1), and so does
  everything with the big map; back at the bottom when it's gone or the
  map is off (checked every frame: the player's map key).
- **The pay-off hint's old price.** The hint queued at 1 star showed
  later at 2 stars with the 1-star price. Its price is kept with it; a
  changed price posts it again (`payoffHintFresh`), and a queued hint is
  dropped when the stars are gone or you leave the garage (it showed
  after a bust).
- **A bust undid the respray of a bought car.** `M.homePaint` (the
  respawn's paint) is set by a respray of your home car (`shopKeepPaint`).
- **The shop offered the car you'd just bought.** The offer moves on to
  the next car you don't own, after buying and when browsing
  (`shopSkipOwned`).
- **Minor.** London's start showed the cash on both lines: line 2 leaves
  out the cash while page 1 or the start line is up
  (`careerLineNoRepeat`). The repair price is a whole number of $25
  points (`math.ceil`, `shopRepairWholePoints`; $933 for 37.3 % was
  $950). The truck you carjack doesn't honk at you
  (`reactions.ignore`, `yieldIgnoreJacked`): you stood in front of it.


**Evidence** (fix run, control run; RESULT lines in each run's
`modtown_autotest.log`):
- route_dist sf -041442 ok (0 of 16 one-way "Turn round", 0 of 39
  totals off), London -041415 ok (0 / 0 of 40); control
  `jobRouteWrongWay:true` London -012541 FAIL (4 of 16 "Turn round", 6
  of 40 off). Before the heading tie-break London -012408 FAIL (RD 18:
  pay 1219, guidance 1094 m). No shots: the scenario teleports.
- route_overshoot -042015 ok (left line 2 at 20.8 m past; -012711 19.6
  m), control `jobRoutePastCentre:false,jobRoutePassed:false` -013102
  FAIL (50.2 m). Shots `ro_past20`: "turn round" (fix) against "City bus:
  right now - docks 370 m" (control).
- job_route London -040013, -040324, -040656: 8 of 8 words, 0 turned
  round; control `jobRouteLegalSnap:0` -041027: "turn round - 590 m" on
  path 591 just past node 197 (still arrived). Shot `jr_map`: "Left now -
  910 m" left of the small map.
- stats_now sf -013835, London -022938: start line with line 2 empty
  (`sn_start`), page 1 0.07 / 0.02 s after P after the bail (`sn_bail`),
  0.02 / 0.03 s during an event (`sn_event`); control
  `hudAskedNow:false,careerLineNoRepeat:false` -014223: line 2 "Cash
  $9000 (0 jobs)", P 2.26 s, P never (4 s).
- hud_map -022901: all ok (padded 28-char line 2, 41-char line 1
  mid-screen, 30-char stars' line ends ~x 598 left of the map at 622, big
  map mid-screen); control `hudMapAvoid:false` -014831 FAIL (38-char line
  2, position 0, 32-char stars' line). `to=probe` -012042 measured the
  centring. Shot `hm_off_again` is stale (SetMapMode out of mode 2,
  lua-api-notes).
- shop_fixes sf -020848, London -021103: all ok (repair $950, hint $1000
  at 2 stars, offers skip vpmustang99, paint kept through the bust, no
  hint after it); controls `shopRepairWholePoints:false,payoffHintFresh:false`
  -021531 ($933; hint "$500" at 2 stars; "B: pay off the cops ($1000)"
  after the bust), `shopSkipOwned:false,shopKeepPaint:false` -021947
  (vpmustang99 offered again; paint 3 after the bust, resprayed 0).
- jack_honk -022622 ok (0 honks during the carjack, 4 held back), control
  `yieldIgnoreJacked:false` -022834 FAIL (4 honks by the jacked #271).
  Shot `jh_jack`: the ped braced in front of the taxi, driver getting out.
- hud_queue sf -022216, London -022638: all ok.

**Regression** (-023354 to -031506, then the route ones again after
`jobRouteLegalSnap`, -040013 to -042737): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many London, garage_shop sf / London, car_job, hot_order,
taxi_fare, job_route sf, route_start, route_spawn_word, water_reset,
readme_keys car=vpcop: finished, no RESULT FAIL. route_start -030916
FAILed once (spot 9: the previous spot's line, then "right now", then
"turn round"); -032439 and -041827 ok, control -032948 ok: a flake.

**Open.** job_route London crashed the game 3 times (-030805, -031700,
-033511) before `jobRouteLegalSnap`: Guru Meditation, c0000005 at
`dgBangerInstance::Draw+0x4E` (0x44162E): the banger's data index
(`[esi+0x14] & 0xFFF` = 0xF02) is past the data table, so its entry
pointer is 0 and `[ebx+0x118]` faults. Each time at Trafalgar Square
(path 375 to node 115) after the autopilot had turned round, hit cop #19
and the siren yield was pulling traffic over (`traffic #239 stopped
-3.00 m over`). Putting the car there and driving each road (a probe
scenario, both configs) didn't crash, and no run since has. A game crash
from a bad prop instance; the route fix only took the autopilot out of
that chase. Not found in any earlier log.
(Found and fixed: see "Crash hunt" below.)

### Crash hunt (crash-hunt branch, 2026-12-13)

Two open game crashes: B, `dgBangerInstance::Draw+0x4E` in London
job_route (play-fixes-2 -030805, -031700, -033511), and A, "CollideSegment:
Primitive too large" then `vglBegin+0x45` in `cop_yield to=curve_side0_at301`
(bend-side0 -012554, -024148, -003610). New scenarios in `crashhunt.lua`:
`break_eject`, `water_probe` (docs/testing.md).

**B: found and fixed.** The player-car traffic copies
(`make-player-traffic.ps1`, `<car>_amb`) keep the stock cars' breakable
parts but had no `tune/banger/<car>_amb_BREAK<n>.dgBangerData`. Their
banger data entry fails (-1), so a part knocked off by a hard hit becomes a
hit banger of type 0xFFF, and drawing it reads entry 0 and faults
(`Draw+0x4E`; -033511's `DrawGlow+0x59` is the hook's glow pass on the same
banger). The "data index 0xF02" in the play-fixes-2 notes was ECX = `type &
0xF00` with its low byte overwritten, not an index (lua-api-notes,
"A breakable part needs..."). Affected: vpcoop_amb (break0, break1; both
cities) and vpcab_amb (break2; London), the London cab being common
traffic. Fix: the generator copies the stock `<car>_BREAKn.dgBangerData`
beside each copy (`-BangerData $false` = the old output, the control). The
installer picks the files up with the rest; released installs need a
reinstall (or rerunning the generator) to get them.
- `break_eject city=london` logs the entries (`BANGERDATA vpcoop_amb:
  break0 -1, break1 -1` / `vpcab_amb: ... break2 -1` without the files;
  82, 83 / 84 with them) and rams held vpcab_amb / vpcoop_amb cars at
  30 m/s.
- Control (test bed as it is, no `mods\tune\banger`): 5 of 5 crashed on
  the first ram, a vpcab_amb each time, Guru Meditation at
  `dgBangerInstance::Draw+0x4E` in the kill shots (-122600, -124349,
  -124426, -124500, -124535).
- Fix (the three generated files put into the test bed's
  `mods\tune\banger` under the game lock, taken out after): 0 of 5
  crashed, 12 rams each (50 on cabs, 10 on coops), `RESULT ok break_eject:
  6 cars rammed (12 hits at 20 m/s+), the game still running` (-123644,
  -123742, -123839, -123936, -124030); the shots show the rammed cars.
- Hook DLL unchanged (v4, 37048b39...) in every run. The test bed itself
  is still on the old player-traffic files: the main session should
  regenerate them (`make-player-traffic.ps1 -GameDir ..\mm2-testbed`
  under the lock).

**A: not found.** The old guess (probeSide's 0.08 m rays by the
waterfront) didn't hold up, and nothing tried reproduced it:
- In all three runs a chasing cop shoved your car (waiting on path 301's
  pavement) into the bay, and the error lines / crash came 1-2 s after
  the splash (camera NearCam -> transition -> PointCam).
- `water_probe`: car put into the bay 9 times (`drop`, -122621), 9 with
  1 star (`drop_cops`, -123516, -124220), 12 with a chasing cop put at
  the kerb above (`near`, -124740), 11 driven off the pavement at 15 m/s
  (`shove`, -125819; 0 of 12 at 7 m/s in the run before); `push` (wait
  for a cop to shove it) never got shoved, the cops stop 7 m off. No
  "Primitive too large", no crash, every splash reset by the game.
- `rays`: 14 025 probeSide-like rays over the waterfront (-124124), and
  `long`: 825 vertical 1505 m probes there (-130241, the free camera's
  `camAICS::SetMatrix` / `MakeActive` probe): no line.
- Corrected in lua-api-notes: the probeSide guess, and the "garbled
  `Error:` line" (every mm2.log, clean runs too, has 3 stack bytes pasted
  into the same few lines: a logging quirk).
- Known ways to that error, for the next look: any segment whose
  collection sphere gets unbounded (`InvLength` 0 or NaN: radius =
  0.51 / InvLength) or a very long probe over a page with one huge
  primitive. `aimFreecam` calls `camAICS::SetMatrix`, which probes
  1505 m down at the camera every call (not only `MakeActive`), so the
  cop_yield shots do one such probe per frame; -003610 crashed right
  after its free camera came on (but over the bay those probes are
  harmless, `long`).
- Next: a hook build that logs the segment and the caller on "Primitive
  too large" would name the probe in one crash; no mitigation without a
  repro (none added).

Regression (the fix's banger files in the test bed, DLL v4): smoke
-130426, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump,
ped_variety, wanted_busted, wanted_escape, wanted_many London (-130710):
finished, no RESULT FAIL; job_route London -131054: 7 RESULT lines, none
FAIL; `cop_yield to=curve_side0_at301` -130724: `RESULT FAIL ... no
traffic car on a straight lane found in 200 s`, the known slow search
(27 of 108 bend-side0 runs ended that way), no crash.

### Play-test 23 fixes (play-fixes-3 branch, 2026-12-13)

Four bugs from play-test 23 (logs `playtest-23\20261213-120824-play` sf,
`-122838-play` London), each with a scenario in `playtest23.lua` and a
control (`cfg=` the old behaviour) that FAILs.

- **The shop's old offer came back after N.** The "next" offer (an event,
  key "shop") cut the arrival offer (a hint, key "shop") short; hudline
  queued the cut hint to come back, and `canShow` let a same-key message
  straight back up the next frame: "New Beetle" over "Mini Cooper", and U
  bought the London Cab the screen never named. Now a message that is
  replaced by a newer one with the same key isn't queued again, and that
  key's older queued messages are dropped whenever a new one goes up
  (`hudSameKeyDrop`). The only keyed messages are the shop's, the
  pay-off's, the stats pages, health and cargo; only the shop's mixed
  kinds, so nothing else relied on the re-queue (hud_queue still passes).
- **Stale shop hints.** A queued "N: respray $750, one star less" showed
  after the respray had taken the last star, and on foot 280 m off after a
  bust (it had waited behind BUSTED and "Released on bail": play p94).
  shop.lua drops its queued hints (`hudline.drop("shop")`) after a
  respray, when the context changes (out / in, wanted / not), when you
  leave the garage, and while respawning (`shopHintFresh`).
- **Line 2 at the garage.** `orderText` returned "...: you're at the
  <garage>" uncut. Now the first that fits the line's room (lineMax:
  30 with the small map, else 40): "X: you're at the <g> garage", "X: at
  the <g> garage", "X: you're here", "X: here", "At the <g> garage", cut
  (`carJobHereFit`). With the small map: "Hot box truck: you're here",
  "Hot delivery truck: here".
- **Getting out of a car on its side put the ped inside the building.**
  The exit spot was always `exitSideOffset` along the car's -X; a car
  tipped past vertical with its underside on a wall (play p6) has -X
  pointing down into the wall, so the ped went through it (0.8 m under
  the road in play, p7). `world.exitSpot` tries left, right, roof side,
  underside, ahead, behind (sides that are mostly level), taking the
  first whose knee-height ray (`exitCheckHeight`) from the car's centre
  to 0.4 m past the spot hits nothing and whose ground is within
  `exitMaxStep` of the road under the car; an upright car with a clear
  left gets exactly the old spot (`exitSafeSpot`, `exitEndOffset`). The
  log line "got out at ..." names the side and the refused ones.

**Evidence** (run ids in `logs\`, RESULT lines in each
`modtown_autotest.log`):
- pt23_next_offer sf -132122, London -132628: 3 x ok ("Mini Cooper
  $2000", "London Cab $2500" on line 1 after each N; U bought the London
  Cab while line 1 showed it). Control `hudSameKeyDrop:false` -132401:
  3 x FAIL ("New Beetle" after both N). Shots `no_n1_b` / `no_n2_b`
  (fix): "Mini Cooper $2000: U buy, N next", "London Cab $2500: ...".
- pt23_stale_hint sf -133325, London -132543: all ok (the hint queued at
  the bust: true; resprayed; 0 stale hints; mm2.log "shop: dropped 1
  queued hint(s) (busted or busy)"). Control `shopHintFresh:false`
  -133105: FAIL "+7.1 s 'N: respray ...' (on foot)" after the bust, as in
  play, and "+3.5 s ... (in the car)" after the respray. Part 1 now cuts
  the hint 0.7 s before BUSTED (with the first version the hint expired
  in the queue and the control passed, -132417). -133001 FAILed part 2:
  the car rolled 14 m off the garage (pay-off log) and no hint came; the
  scenario now puts it back when it drifts 5 m+.
- pt23_garage_line sf -132223 ("Hot delivery truck: here", 24), to=box_truck
  -132238 / -132515 ("Hot box truck: you're here", 26), London -132529
  ("Hot delivery truck: here", 24): ok. Control `carJobHereFit:false`
  -132502: FAIL 37 characters. Shots `gl_line_a` / `_b`: line 2 "Hot box
  truck: you're here" (mid-screen with the 37-char "Wrong car" on line
  1); `gl_line` in -132238 caught the blank between "Wrong car" running
  out and line 2's 0.5 s refresh (new shot `gl_line_c` 0.75 s later).
- pt23_exit_side (new) sf -133242, London -133411: ok, feet +0.00 m off
  the road, 2.2 m out, ray clear, top surface (side "roof side"). Control
  `exitSafeSpot:false` sf -133304: FAIL, ray blocked, not top surface;
  shot `es_out` shows the ped inside the block (as play p7); London
  -133432: FAIL, feet +2.00 m (on the building's roof). Shot `es_out`
  (fix): ped on the street beside the car on its side, `es_walk` walked
  1.8 m. The car is held in the pose until E: let go, the 25-degrees-past
  pose rolled back onto its wheels (-132917 / -132940, both ok: not a
  test), and the 90-degree pose settled 26 degrees short of vertical,
  where the old spot is outside (-132059 ok, control -132338 also ok).
  `to=roof` -132705: "right" (left: wall at 2.4 m).
- Righting: sf, the car stayed on its side 10 s after E (up.y 0.30);
  London it rolled upright. The mod doesn't right cars, and the game
  didn't reset it within 10 s (play: 14 s+). Not changed.

**Regression** (-133514 to -134155): smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
wanted_escape, wanted_many London, hud_queue, hud_map, shop_fixes,
garage_shop, car_job, hot_order: finished, no RESULT FAIL. All 13 exits
in those runs took "left" (the old spot). Also garage_shop London
-134433, hud_queue London -134552: ok.

**Open.**
- garage_shop sf shot `gs_offer4` shows "Lose the cops first" (the U
  refusal while wanted waited 2.1 s in the queue and came up after the
  stars were cleared and two N presses; the Mustang offer 0.9 s later).
  The same with `hudSameKeyDrop:false` (-134326): older than this
  branch. A refusal that no longer holds could be dropped the same way
  (give it a key); the RESULT lines check the shop's state, not the
  screen.
- Route words on foot (sf p21-p28): no bug found in the guidance. On foot
  "the way you face" is the camera's (route.lua `heading`), which swings
  behind the ped for a second after a turn, so the word changes after you
  stop (`held 'round@173' over 'left@173'`, then "Left now"); and line 2
  takes turns between the getaway offer (220 m) and the car order
  (920 m), each with its own word. Standing 15 m off the road at a
  junction, Left / Turn round / U-turn are each right for some heading.
  Not changed; the ped's own heading on foot would steady it.
- The exit spot's fallback when no side is clear is the old spot.

### Crash logging (crash-log branch, 2026-12-14)

Goal: catch crash A (a freeze or Guru Meditation at `vglBegin+0x45`,
about 3 in 45 `cop_yield to=curve_side0_at301` runs, sometimes after
"CollideSegment: Primitive too large") with a passive log, then fix it.
**Found and fixed.** Details in `docs/lua-api-notes.md` ("Renderer crash").

- **Added (hook, `modtownCrashLogHandler`, `mm2hook/modtown.patch`):**
  - On "Primitive too large" (the `Errorf` call at 0x45AF97): the segment
    (start, end, length, rooms), the Collect state, the return addresses
    up the stack named from the map / MM2Hook.pdb, the camera (class,
    position), the car, the last 8 Lua probes (`PHYS:Collide` /
    `CollideMask`, ms ago), the Lua traceback and the mod's notes
    (`ModtownCrashNotes`: on foot or in a car, stars, cops near / in
    pursuit, camera; the autotest's scenario and free camera). First 6
    in full, then a count.
  - Every `vglBindTexture`: a texture whose BindIndex isn't 0..32 is
    reported once (page, room, texture number, the memory around it,
    the attribute words, the stack) and not bound: drawn untextured
    instead of crashing (safety net).
  - The city's texture count (at load).
  - Tools: `tools\run-with-hook.ps1` (a batch with another hook DLL under
    one lock hold, test bed DLL and PDB put back and checked);
    `crashlog_probe [to=lua|side|cam|none]`.
- **Hunt: about 52 runs** before the cause was named (26 cop_yield
  side0/side1 `_at301` and water_probe near/drop_cops/shove runs on the
  first logging DLL, 9 more with the texture guard, 8 crashlog_probe).
  `cop_yield to=curve_side0_at301` now fails to find its traffic car in
  200 s (2 of 2, -200341, -201238), so most of the hunt used water_probe.
  - -194952 `water_probe to=shove`: crash A (Guru at `vglBegin+0x45`,
    EDX a vertex coordinate) with **no** Primitive line: the error isn't
    the cause.
  - -200712 `water_probe to=shove` (guard DLL): six "Primitive too large"
    from **siren.lua `probeSide`**: 115 m level rays at y 65 by
    (-375, -510) (a cop asked to move ~110 m sideways); 100 ms later
    textures #300, #309, #310 had coordinates for BindIndex, bound about
    1000 times; the guard kept the game running.
  - `crashlog_probe to=side` (those six rays): 3 bad textures in every run
    (-202848, -202924); the 1505 m vertical probe (`to=lua`) 1 bad
    texture (-195745, -202942); `to=none` none (-202906).
  - Debug-register watches on those textures (-203510, -203530) caught the
    writer: `sdlPoly::SetFlatTri+0xcb/+0x148` and `SetWall+0x47`, inside
    `sdlPage16::Collect` by `CollideSegment`.
- **Cause:** `sdlPoly::SetFlatTri`/`SetWall`/`SetQuad`... append made-up
  vertices to the city's vertex array at `sdlPoly::sm_Count`, counting
  `sm_Available` (0x62B080) down without a check. The array has 512
  spare vertices; the six side rays need 728 (-204643), so the rest goes
  over the next heap blocks: the city's `gfxTexture` objects.
- **Fix (two):**
  - Mod: `copSirenSteerProbeReachMax` (8 m) caps probeSide's reach (the
    cop moves 6 m at most anyway).
  - Hook: 0x8000 spare vertices (patches at 0x45C0F6, 0x45B0BF,
    0x45BCAF, 0x45BE2C), and before each Collect (0x45AECC, 0x45AF81,
    0x45B124) the made-up vertices start over when half are used. Logs
    "a probe has made up N vertices" past 512 and any overrun.
  - Proof: `crashlog_probe to=side` on the stock v4 hook crashed 2 of 2
    (-203934, -204021: Guru at `vglBegin+0x45` from
    `psdl_draw_slivers_thing`, EDX c4224cbb = -649.2); on the fix DLL
    passed 3 of 3 with no bad texture and textured buildings in the shots
    (-204130, -204149, -204643), plus `to=lua`, `to=cam`, `to=none`,
    water_probe shove (-204205 .. -204254).
- **DLL (v5 candidate):** `hook-build\dinput.dll` (git-ignored), MD5
  44ac29710480175ab85f8c925c9f1067, source
  `..\mm2hook-src\crash-log`. Regression on it (all PASS, RESULT lines
  read, no bad texture, no made-up-vertex line): smoke, onfoot,
  onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety
  (-204701 .. -204838), wanted_busted, wanted_escape, wanted_many
  london, break_eject london, job_route london, water_probe shove
  (-205011 .. -205406). Recommended as v5.
- **Open:** the hook's Lua `sdlPolyCollection:BeginCollect` sets
  `sm_Count` to 0 (made-up vertices over the city's first ones; unused by
  the mod). `CollideSegment` copies the hit polygon into the segment's
  cache from the last batch, not the hit's (stale corners on multi-batch
  probes; harmless so far). cop_yield `_at301` can't find its car now.
  Other long probes in the game itself (camAICS::MakeActive's 1505 m,
  ped snap) are covered by the hook fix only.

### On-foot route and HUD polish (foot-polish branch, 2026-12-14)

Three items left open after play-test 23, each with a scenario in
`footpolish.lua` and a control (`cfg=` the old behaviour).

- **The route word on foot.** route.lua's "way you face" on foot (and
  jobs.lua's old "ahead left") is now the ped's own heading (main.lua's
  `heading`, handed in as `H.footFwd`) instead of the camera's matrix
  (`jobRouteFootHeading`). Finding: the cause play-fixes-3 named doesn't
  hold for what the code reads. `foot_route_word` logs the angle between
  `CurrentCamera:GetMatrix()` and the ped's heading once the ped stops:
  0 degrees within 0.02 s after every turn (in place 180 / 90 degrees, a
  0.6 s LEFT tap as in play p26, a 1.5 s running turn as in p23). So the
  control (`jobRouteFootHeading:false`) passes too: the change only takes
  the camera out of it (free camera, look-back). What changed the word in
  play while standing still was (a) the guidance's 2 s hold catching up
  with a turn made just before you stopped (`held 'round@173' over
  'left@173'`, then "Left now") and (b) line 2 taking turns between the
  getaway offer and the car order (item 2). Corrected in
  docs/lua-api-notes.md. Also seen: the ped's body doesn't turn while you
  steer standing still (only TravelTo turns it); the camera and the word do
  (shot `frw_1_a`: the camera already looks back along the road, the ped
  side-on).
- **Line 2 with two jobs.** Rule chosen: line 2 keeps the car order's
  route (the job you're on: an order is always running, a getaway is only
  offered); a getaway offer has line 2 for `carJobOfferLine` (6) s when
  it's made (with its line-1 news "Getaway job: meet the contact"), again
  once you're within `carJobOfferNear` (40) m of the contact (you're going
  for it; "stop here" included), and whenever there's no order. Its map
  triangle stays all along. Why: the simplest rule with one steady route
  line that still tells you about the offer; following the nearer target
  or "the last one you moved toward" would flip again as distances change.
  A running getaway, taxi fare or cargo still takes the line as before.
  `carJobOfferLine = false` is the old 4 s cycle.
- **Refusals after their reason is gone.** `hudline.when(key, holds)`: a
  refusal posted with that key is dropped from line 1's queue (L.drop) as
  soon as `holds()` is false (checked every frame while it waits; the one
  up stays). `hudRefuseDrop = false` is the old way. Keyed refusals:
  shop "Lose the cops first" (U / N on foot while wanted; holds while
  wanted), "No heat on this car" (holds while not wanted), "Stop at the
  garage first" (while moving), "Not with the cops this close" (while
  wanted and a chasing cop is near), "They saw you: wait N s" (while
  wanted and not yet unseen long enough), "Nothing to repair" (while in
  the car with no damage), "Only at a garage" (while not at one);
  pay-off "Stop at the garage first", "Not with the cops this close",
  "Pay-offs only at a garage" (all also need the stars); the car order's
  garage "Lose the cops first" / "Lose the cops or B: pay off $X", the
  getaway and cargo drop-offs' "Lose the cops first" (key `job-wanted`,
  while wanted), "Drop your fare / cargo off first" (while one is aboard).
  Not keyed (the reason doesn't go away by itself while it waits, or it's
  news): cash refusals, "No room at the kerb", "Wrong car", "Already
  delivered", "Wait for the loading / for them to get in".

**Evidence** (run ids in `logs\`, RESULT lines in each
`modtown_autotest.log`):
- foot_route_word -195628 (and -184515, 3 parts): 5 x `RESULT ok part N`
  (standing still 5 s the answer changed 0 times; line 2 changed at most
  once, the hold catching up after 1.2-2.1 s, 0 flip-backs; at the end
  line 2 is the answer for the ped's heading), 2 x `RESULT ok turning
  round changed the word` ("right@174" -> "round@174" and back). Control
  `jobRouteFootHeading:false` -191550: the same, all ok (camera 0 degrees
  off): no control fails, see above. Shots `frw_1_a` (0.3 s after turning
  round: the camera behind, line 2 still the old "slight right" for the
  hold), `frw_5_b` ("Box truck: turn round - docks 440 m" after the
  running turn).
- offer_line -185325: `RESULT ok` the offer on line 2 at +0.1 s, changed
  job 1 time in 16 s (offer, then the order at +6.3 s), the order steady
  for the last 8 s, 25 m before the contact the offer back after 0.1 s.
  Control `carJobOfferLine:false` -185617: FAIL, changed job 3 times
  (order, offer +4.2 s, order +8.3 s, offer +12.3 s). Shots `ol_offer`
  ("Getaway job: meet the contact" / "Right in 100 m - getaway job
  160 m"), `ol_late` (fix: "Cadillac Eldorado: right now - 360 m";
  control: the getaway line back at 15 s).
- refusal_drop -185405, -201923: all ok (part 1: the shop's refusal waited
  in the queue, 0 "Lose the cops" after the stars were cleared, the Mini
  Cooper offer up after N; part 2: the garage's refusal waited, 0 after
  the clear, delivered; 2 queued refusals dropped). Control
  `hudRefuseDrop:false` -185650: FAIL in both parts ("+1.5 s 'Lose the
  cops first' (0 stars)", "+4.2 s 'Lose the cops or B: pay off $500'
  (0 stars)"). Shots `rd_offer`: "Mini Cooper $2000: U buy, N next" (fix)
  against "Lose the cops first" with no stars (control, as gs_offer4).
- garage_shop -204532: shot `gs_offer4` now shows "Mustang GT $4500: U
  buy, N next"; mm2.log "dropped 1 queued 'shop-refusedWanted'".

**Regression** (-202016 to -210003): smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_escape,
wanted_many London, hud_queue, hud_map, shop_fixes, garage_shop, car_job,
hot_order, job_route, route_overshoot, pt23_next_offer, pt23_stale_hint:
finished, no RESULT FAIL. wanted_busted -203735 was KILLED: Guru Meditation at `vglBegin+0x45`
(psdl_draw_buildings_thing, drawing the city; shot `at_kill`) while the
car stood waiting for the cop, no "Primitive too large" line: the
crash-hunt's open crash A site, not in any code this branch touches;
-210102 and -210130 passed. taxi_fare -205714 FAILed its own check: with
the small HUD map line 2 drops the label ("Keep left in 200 m - 1340 m",
36 characters with it, play-fixes-2's cut), which the check didn't
accept; taxijobs.lua now accepts a route line within hudMapLineMax, and
-210200 passed (that line accepted as route guidance). Also London:
offer_line -210319, refusal_drop -210352 all ok.

**Open.**
- The 2 s hold still changes the word once after you stop from a turn
  (by design: no flicker in junctions). A rule to show a new word at once
  when your own heading changed a lot since the shown one would remove
  that, but needs route_start to=foot to show it doesn't bring the
  junction flicker back.
- ~~The ped doesn't turn its body while you steer standing still.~~ Fixed
  in foot-feel (`footTurnBody`).
- "Nothing to repair" is dropped from the queue if the car takes a knock
  while it waits (garage_shop: driving off at once); then U shows nothing.

### Play-test 24 fixes (play-fixes-4 branch, 2026-12-14)

Four bugs from play-test 24 (logs `logs\playtest-24\` of the main folder;
scenarios in `playtest24.lua`). Runs on the test bed; the hook changed from
v4 (37048b39...) to v5 (44ac2971...) between the first two runs: the first
`pt24_e_choice` (-210541) ran on v4, everything after on v5. Master
(foot-polish, 354da77) merged in after the first batch.

**1. E took your own car behind you over the car you face.** Standing
between your own car and a stopped traffic car, facing it, E put you in
your own car (`E: own 0.44 m (score -0.12), traffic#274 0.58 m (score
0.59)`): `enterOwnBonus` (1 m) beats the most `enterFacingPenalty` adds
(0.6 m). The bonus exists for `onfoot_parked` (cop-steal branch): walking
up to your parked car, queued traffic beside it 0.64 m off won over your
car 1.15 m off about 1 run in 3. Fix (`enterFaceOverride`): your own car
(or one you left) more than ~105 degrees off the way you face
(`enterOwnBehindCos` -0.25) gets no bonus against a car within 60 degrees
of it (`enterFaceAheadCos` 0.5) that scores no worse without the bonus.
Your car beside or ahead of you, or the other car not ahead: as before.
- `pt24_e_choice` -210541 (v4): `RESULT ok E facing a traffic car 0.73 m
  away took 'traffic' (your own car 0.69 m away, behind you)`; shot
  `ec_after`: driving the traffic van, your car ahead of it. Control
  `cfg=enterFaceOverride:false` -210602: `RESULT FAIL ... took 'own'`;
  shot: in your own car. Regression -212242: ok.
- `onfoot_parked` -212710 (`RESULT ok: stole 'va_eurovan_f', 'vpbullet'
  left parked`), `carjack_light` -212015, `onfoot_keys` -211746: pass.

**2. A stock cop chased at 0 stars for minutes.** At 0 stars the game's own
police AI (`aiPoliceOfficer::DetectPerpetrator`) still starts chases for
its own traffic offences: speeding, the wrong way or reversing at 10 mph+,
off the road, within 75 m in a cop's view. The mod's wanted level knows
nothing of such a chase: `updateWanted` returns at 0 stars, so no bust, no
escape, no long-chase star, and the cop never leaves its 250 m ChaseRange
of a player who stays near. Hence the 3+ minute chases, ramming, then
parking beside you with the siren on, and (copSirenYield reacts to any
cop `InPursuit`) traffic pulled over the whole time.
- Decision: **end it** rather than give stars. The stars are the mod's
  crime rules (PLAN "Wanted stars"): speeding, the wrong way and off-road
  driving were deliberately not crimes ("Stock speeding pursuits ...
  aren't a crime"), and a real ram (4 m/s+ at a cop) is already `cop_ram`
  (stars, seen or not). Giving stars for the game's offence checks would
  make a slow bump or a reverse a 1-star crime. So at 0 stars a cop chasing
  your car is called off after `stockChaseEnd` (6 s: lights for a moment)
  and ignores you for `stockChaseCooldown` (60 s; with `copCooldown`'s
  20 s a cop that sees you parked off the road chased again every ~26 s,
  -210620). Only chases of the player's car (its `FollowedCar` on your
  car), only at 0 stars; any star takes over as before.
- Traffic yields to chasing cops only while you have stars
  (`copSirenYieldStarsOnly`; siren.lua's `opts.wanted`).
- `pt24_cop_chase` (new): your car 25 m ahead of the nearest idle cop; in
  sf that's cop #0 on the waterfront pier, the play-test's spot. The chase
  began the frame the real DOWN went down, the car still standing (off the
  road in its view), not from the reverse itself. Fix -212732: `RESULT ok
  the game's own chase at 0 stars: cop #0 chased 4.0 s (stockChaseEnd
  6.0); stars max 0` (4.0 s of the scenario's watch; the mod's 6 s started
  at the chase), `RESULT ok traffic yielding ... 0 frames`. Shots
  (free camera above): `cc_chase` the cop by your car with red/blue lights
  on, `cc_after` (12 s) and `cc_late` lights off, the cop standing.
  Also -211211 (same). Controls: `cfg=stockChaseEnd:-1` -211303 `RESULT
  FAIL ... chased 40.0 s and still chases` (and `RESULT ok ... 0 frames`:
  40 s of a 0-star chase, never a siren source with the yield fix on);
  `cfg=copSirenYieldStarsOnly:false` -211355 `RESULT FAIL traffic yielding
  to cop #0 at 0 stars: 0 car(s), the cop a siren traffic yields to in 239
  frames` (a siren source for its 6 s; no traffic happened to be near on
  the pier); both off (the old mod) -210713: chased 40.0 s, FAIL.
  With the camera shots, both off -212905: `RESULT FAIL ... chased 40.0 s
  and still chases`, `RESULT FAIL ... a siren traffic yields to in 2305
  frames`; shot `cc_late`: the cop parked beside your car, lights still
  on at 40 s (the play-test's picture).

**3. The route word contradicted the map for ~2 s after reversing.**
`held 'right@road' over 'left@road'`: "Right now" onto your road (the
"across" word, `jobRouteAcross`) kept by the 2 s `jobRouteHold` after you
turned so the road's way was 77 degrees to the left. Fix
(`jobRouteHoldFlip`): a Left/Right onto your road on the other side
replaces the shown one at once (each is 45 degrees+ off your heading, so
it's a 90 degrees+ swing, not a flicker). Only the "@road" word: in a
junction the hold stays.
- `pt24_route_flip` (new): order to the farthest garage, the car turned 70
  degrees off its road (3 s), then 70 degrees the other way on the spot.
  Fix -211129: `RESULT ok line 2 0.75 s after turning to the other side:
  '... right now - north 2060 m' (right, right@road; was left ...)`, shown
  at +0.53 s (line 2 refreshes every 0.5 s); shot `rf_flip` "VW New
  Beetle: right now", the road to the car's right. Control
  `cfg=jobRouteHoldFlip:false` -211151: `RESULT FAIL ... 'City bus: left
  now ...'`, changed at +2.57 s; shot shows "left now". The first try at
  the spot was inside a junction (`left@40`), so the scenario moves 20 m
  along the road. Regression -212825: ok.

**4. Long order labels broke both HUD lines** (`pt24_long_label`).
- Line 1: "Wrong car: they want a Ford Mustang Fastback" (44) wrapped,
  "Fastback" over line 2. Now the longest of "...they want a X", "...they
  want X", "Wrong car: want X", "Wrong car: X", "Wrong car" that fits
  `jobLineMax` (40) (`carJobWrongFit`). Line 1 over `hudMapLineMax` goes
  mid-screen with the small map anyway (hudline.lua).
- Line 2: `Rt.place` fell back to "Turn round - 2040 m" (neither car nor
  garage). With `jobLineKeepName` the candidates keep the name: the pre
  ("Ford Mustang Fastback: ") goes first, then the total distance, and the
  bare way only if even "Left 80 m - docks" doesn't fit. Taxi / cargo
  lines too: `taxi_fare` -212553 now reads "Keep left 200 m - drop-off"
  under the small map (was "Keep left in 200 m - 1340 m").
- Fix: -211448 (no map), -211504 (`to=map1`, room 30), -211519 (`to=map2`):
  `RESULT ok line 2 on the way: 'Turn round - north 2040 m' (25
  characters...)`, `RESULT ok line 1 'Wrong car: want Ford Mustang
  Fastback': 37 characters`. London -212331: 'Turn round - backstreet
  1070 m'. Shots: `ll_wrong` no map: both lines clean at the bottom;
  small map: both lines mid-screen, clear of the map; big map: mid-screen
  above it; -212315 `ll_line2` (small map): "Turn round - north 2040 m"
  left of the map. Controls `cfg=jobLineKeepName:false,carJobWrongFit:false`
  -211534 and `to=map1` -211550: `RESULT FAIL line 2 on the way: 'Turn
  round - 2040 m' ... names neither`, `RESULT FAIL line 1 ... 44
  characters`; shot `ll_wrong`: "Fastback" drawn over line 2.
- The scenario now shoots line 2 before moving the car to the garage
  (the shot comes after the step), and takes `to=map1` / `to=map2`.

**Regression** (all hook v5 44ac29710480175ab85f8c925c9f1067, all PASS,
RESULT lines read, no RESULT FAIL): smoke -211710, onfoot -211722,
onfoot_keys -211746, onfoot_traffic -211807, onfoot_hit -211820,
onfoot_jump -211837 (peak 0.80 m), ped_variety -211853, wanted_busted
-211911, wanted_escape -211938, wanted_many London -212000, carjack_light
-212015, siren_yield -212039, cop_yield -212102 (`RESULT ok cop_yield:
pulled over for the cop`), job_route -212125, pt24_e_choice -212242,
pt24_long_label -212259 / map1 -212315 / London -212331, offer_line
-212347, refusal_drop -212419, foot_route_word -212452, taxi_fare -212553,
onfoot_parked -212710, pt24_cop_chase -212732, pt24_route_flip -212825.

**Open.**
- The stock chase in `pt24_cop_chase` starts from standing off the road
  in the cop's view, not from the reverse; a reverse on a road (WrongWay)
  or a slow bump wasn't reproduced separately. Any 0-star chase of your car
  ends the same way, whatever started it.
- At 0 stars a stock cop still lights up for 6 s and may ram you in that
  time (no stars, no crime). A shorter `stockChaseEnd`, or
  `ChasePlayers = false` at 0 stars (no stock chases at all), are options.
- The cop's 0-star yield of traffic is shown only as a siren source (no
  traffic on the pier); the yield itself at 0 stars wasn't watched.
- The route word's hold still applies to opposite words at one junction
  (in-junction words; turning there is a toss-up by design).
- "New order: a big SUV" in the `pt24_long_label` shots is the scenario's
  random order before it renames it, not a mod message.

## Enter/exit camera shot (enter-camera branch, 2026-12-16)

**Goal.** Hide the ped popping into and out of the car: on E the camera cuts
to a fixed low shot from the car's far side for ~0.8 s while the ped turns
and steps to the door (in) or from it (out), then the normal driving or
on-foot camera. A carjack's shot fills its existing pause, no second delay.

**Built** (`lua/scripts/ModtownMadness/entrycam.lua`, new module; main.lua
gains no top-level locals, everything goes through `M.entrycam` and a hook
table passed to `init`).
- The shot is `Player.XCam` used as a fixed camera (see the api notes):
  camera at C, a kept target matrix at the look point, re-aimed each frame.
  `SetCam` both ways is a hard cut, no blend.
- Spot search, all rays a few metres: far side (3.5 m out, 1.0 m along),
  then the far front and far back corners (2.5 m out, 1.5 m past the
  bumper). A spot is refused for a wall between the car and it (both ray
  directions, and again 1.4 m higher for overhangs), ground missing or more
  than 1 m off the road, anything within 0.8 m round it (ring of six rays:
  a building face once filled the view though the other rays were clear),
  no sight of the look point or either end of the car, another car body
  within 1.2 m, or another car on the line of sight. No spot: no shot,
  instant swap as before.
- Skipped at 1+ stars (`enterCamShotWantedTime` 0), for police cars, for
  exits other than left/right, and when `enterCamShot=false`. E or a fresh
  accelerator press ends a shot at once (it still finishes the swap). The
  car moving 0.4 m during an entry ends it: in if the door is still in
  reach, else cancelled on foot. Stars rising mid-shot end it. Respawn,
  level end, reset and a test `placePed` cancel it. While it runs the ped
  and driving are frozen (wanted, parked cars and reactions still update).
- Exit: the ped is put at the door facing the exit spot, walks there after
  0.15 s, then turns to the car's heading; the on-foot orbit camera takes
  over at the end.
- Tunables: the `enterCam*` / `exitCam*` block in config.lua.

**Scenarios** (`lua/scripts/ModtownAutotest/entrycam.lua`): `ecam_open`,
`ecam_wall [to=skip]`, `ecam_stars`, `ecam_skip [to=up]`, `ecam_hit
[to=far]`, `ecam_jack [to=gone|pass]`. Each does out then in with real E
taps, checks the camera's spot on the cut's second frame (0.00 m in every
run), shoots `<tag>_mid` and `<tag>_after`.

**Results** (hook v5 44ac29710480175ab85f8c925c9f1067, no crashlog lines,
no bad textures). sf: ecam_open -092104 (far side, 0.78/0.80 s), off
`cfg=enterCamShot:false` -092121 (swap 0.000 s), ecam_wall -092136 (far
front corner), to=skip -092153 (no clear spot, instant), ecam_stars -092208
(skipped: wanted), `cfg=enterCamShotWantedTime:0.3` -092515 (0.28 s shot),
ecam_skip -092237 (E, 0.40 s) / to=up -092253, ecam_hit -092308 (car moved
0.4 m, in, NearCam) / to=far -092324 (out of reach, on foot, walks after),
ecam_jack -092704 (in 0.58 s after E, pause 0.60) / to=gone -092721 (jack
aborted, on-foot camera) / to=pass -092738. London: ecam_open -092531,
ecam_wall -092547 (corner), to=skip -092604, ecam_stars -092618, ecam_skip
-092632, ecam_hit -092647, ecam_jack -092755.
Shots: `eo_out_mid` side view of the car with the ped at the door;
`ew_out_mid` corner view, building on one side, car clear; `ej_jack_mid`
the van hides the ped; `ej_jack_after` on-foot camera after the abort.

Screenshots looked at: `ecam_open` -092104 `eo_out_mid` (sf: side view,
ped at the far door), `ecam_wall` -092547 `ew_out_mid` (London: corner
view, wall on a quarter of the right edge, car and ped clear), `ecam_jack`
-092755 `ej_jack_mid` (London: ped and driver at the far door behind the
car).

**Regression** (all PASS, RESULT lines read, no RESULT FAIL): smoke
-092812, onfoot -092823, onfoot_keys -092847, onfoot_traffic -092903,
onfoot_hit -092916, onfoot_jump -092934, ped_variety -092950,
wanted_busted -093009, wanted_escape -093035, wanted_many London -093059,
pt24_e_choice -093113, pt23_exit_side -093130, onfoot_parked -093152,
exit_speed -093211, copsteal_stopped -093239, carjack_light -093308,
e_hammer -093501 (30/30, held: 1 toggle) and `to=30_cam` -093553,
parked_hill -093703, walk_into_car -093800, carjack_moving -093820,
parked_menu -093833, foot_bust -093845, cop_hit -093916, respawn_busted
-093932, copsteal_london -094010.

**ecam_wall fix (after the merge).** London `ecam_wall` -094839 (master)
and -095313 / -095330 failed with "camera spot 'far side' (a corner
wanted)". Cause: the car was shoved 3.03 m along the kerb at placing
(settled at (158.57, 262.54), planned at (158.58, 265.57)), by something
PHYS doesn't see; at the settled spot the mod's exit ray met no wall, the
ped got out on the wall side and the camera rightly took the open side.
The mod was right; the scenario's plan was for a spot the car wasn't at.
The scenario now (1) takes only spots where the mod's own
`world.exitSpot` gets out on the right, for the spot and for copies 0.25 m
off and turned 4 degrees, (2) logs the settled car's exit side and plan
before E, (3) if the car settled over 0.4 m off, finds another spot (up to
4 times; this path didn't come up in the reruns, the spot above is now
rejected by (1)). Reruns, all no RESULT FAIL: London -095601, -095617,
-095634, -095651, -095707, -095724; sf -095741, -095758, -095815;
`to=skip` sf -095832, London -095846.

**Test fixes.** `api.placePed` now drops a running shot, so scenarios that
place the ped every frame wait while `entryCam().busy()` (`e_hammer`), and
frame-counted checks wait out the shot (`onfoot_parked`, `exit_speed`).

**Play-test** (`play.ps1`, -084542 and -091830). The cut reads well and
is a short beat; 0.8 s is acceptable. A first exit shot sat 0.6 m from a
parked car that filled half the frame: hence the 1.2 m car gap and the
line-of-sight check. The exit's hand-over from the side view to the
behind-the-ped camera is a big jump (by design a cut, but noticeable).

**Open.**
- The "car hit" case is simulated (a 6 m/s shove for 6 frames, or a
  teleport); a real crash into the car mid-shot wasn't staged.
- No scenario for the camera beside another parked car (found in play).
- Whether PHYS faces are one-sided wasn't tested; spot rays go both ways.
- The mod's own log stops at a garbled "ped hits: watched" line in
  mm2.log (on master too), so scenarios read state through the api.

## Exit camera blend and on-foot turning (foot-feel branch, 2026-12-17)

**Goal.** Two feel fixes from play: (1) the exit shot ended with a hard
cut from the low side view to the camera behind the ped, the one jarring
moment of getting out; (2) turning on foot felt twitchy. Each has its own
switch.

**Exit blend** (`entrycam.lua`, `exitCamBlend*` in config.lua). When the
exit shot ends (on time, by a key or by stars), the camera glides from the
shot's spot to where the on-foot orbit camera is, over
`exitCamBlendTime` 0.45 s, smoothstep-eased: position along a quadratic
curve, aim from the shot's look point to the orbit camera's. The orbit
camera's spot comes from main.lua's `updateCamera` (it now leaves
`M.orbitAim = { target, cam }`); `EC.blendCamera(dt)` runs right after it
each frame and overrides XCam with the fixed-shot settings. The ped is the
player's all the while (main.lua isn't `busy()`); the curve's end follows
the orbit camera each frame, so walking or turning moves the end and
nothing fights. The shot looks across the car and the orbit camera is on
the ped's side, so the straight way crosses the car in every open-road
exit seen: the curve's middle is then lifted to the roof +
`exitCamBlendLift` 0.6 m (more in 0.5 m steps up to
`exitCamBlendMaxLift` 2.0), a short crane over the roof. Checked before it
starts: 16 points on the curve against the car's box (+ `exitCamBlendCarGap`
0.6 m; roof = the higher of body centre + half height and road + height)
and other cars, and the 16 short segments between them both ways against
the city (each well under a metre: no long rays, crash A). Any problem:
the old cut, reason logged and counted. Checked again each frame: the
step from the last frame's spot (a few dm) against the city and the car's
box: a cut at once. Also ended by: first person (change view), a new shot,
a carjack starting, `EC.cancel` (respawn, reset, test placePed), frames
missing for 1 s. With 0.3 m the curve skimmed 0.3-0.4 m over the roof and
the car filled half the screen (`ffb_open_mid1` -214255); 0.6 m clears it.
`exitCamBlend = false`: the cut as before.

**On-foot turning** (`footturn.lua`, new module `M.footturn`; `footTurn*`).
Measured first: `Input:GetSteering` on keys already ramps (~0.13 a frame,
full in ~0.13 s, ~3 frames back to 0 after release); with turnRate 2.6 an
80 ms tap turned 5-8 degrees and a 1 s hold ~145-150. The first version
lowered the top rate to 2.0 standing (hold 103 degrees); play-test 25 then
found the opposite problem (a U-turn already takes over a second with a
cop on you), so the top rate went *up* a little and the "less twitchy"
part comes only from a ramp: a turn starts at `footTurnStart` 0.25 of the
top rate and reaches `footTurnRate` 3.1 rad/s after `footTurnRamp` 0.25 s
of steering one way (`footTurnRunRamp` 0.15 s running, `footTurnRunRate`
3.1); letting go or reversing restarts it. Standing and steering now turns
the body (`footTurnBody`: `ped:SetMatrix` to the heading each frame it
turns; before, only `TravelTo` turned it and it stood 156-166 degrees off
after a 1 s turn). In the air the old `turnRate` still applies.
`footTurnFeel = false`: the old constant rate.

| ff_turn (real keys, sf) | old (feel off) | new |
|---|---|---|
| standing tap (80 ms) | 5.3-7.3 deg | 3.8-5.4 deg |
| standing 1 s hold | 143-151 deg | 163-172 deg |
| standing U-turn (180 deg) | 1.40 s | 1.25-1.27 s |
| running tap | 6.8-10.0 deg | 4.7-8.7 deg |
| running 1 s hold | 137-150 deg | 149-175 deg |
| body off heading after standing turn | 156-166 deg | 0.0 deg |
| ff_corner: 90 deg running | 0.60-0.73 s, 3.1-3.4 m on | 0.62-0.67 s, 2.4-3.1 m on |

**Scenarios** (`lua/scripts/ModtownAutotest/footfeel.lua`): `ff_blend
[to=move|wall|shots]`, `ff_turn`, `ff_corner` (docs/testing.md). The ecam_*
scenarios now log each exit's `hand-over` (blend / cut and why).

**Results** (hook 44ac29710480175ab85f8c925c9f1067 in every run, no
`[crashlog]` lines beyond the usual "city texture table" note, no bad
textures). ff_blend sf -223851 (over the roof, ended done, biggest
camera step 0.47 m, never inside the car), `to=shots` sf -214637, London
-223022 (0.46 m). Control `cfg=exitCamBlend:false` -221414: no blend,
one 8.31 m step (today's cut). Forced refusal
`cfg=exitCamBlendMaxLift:-1` -215556: "the car in the way, even over its
roof", 8.31 m cut. `to=move` -223148: blend done, ped walked 0.93 m and
turned 60 degrees during it. `to=wall` -221426: no spot within 120 m of
sf's open road where a wall refuses the blend (2902 car placements: 2800
blend, 97 no shot, 4 refused for passing traffic, 1 for a wall that didn't
hold under the 0.25 m / 4 degree check); London -220235 found only
passing-traffic refusals. Next to a wall: `ecam_wall` sf -215610 (far
front corner, blend over the roof), London -220217 (far back corner,
blend straight). In the wild: London `ecam_open` -220937 got "another car
in the way": cut. ff_turn sf -223050, London -223113, old -221851 /
London -222847; ff_corner -223134, old -221949, London -222946 / old
-222931.

Screenshots looked at: `ffb_open_mid1` -214255 (0.3 m gap: the car fills
the lower half), `ffb_open_mid1` / `_mid2` -214637 (0.6 m: over the
bonnet towards the ped, then nearly behind her), London -223022 (`mid1`
over the bonnet with the ped at the door, `mid2` behind the ped), 
`ffb_move_after` -214829, `fft_stand_hold` -214554 (ped seen from behind,
facing the heading), play -223207 `p1`, `p4`, `p8`.

**Regression** (final code, all PASS, RESULT lines read, no RESULT FAIL):
smoke -223321, onfoot -223333, onfoot_keys -223356, onfoot_traffic
-223412, onfoot_hit -223425, onfoot_jump -223443, ped_variety -223459,
wanted_busted -223518, wanted_escape -223544, wanted_many London -223607,
ecam_open -223622, ecam_wall -223638, ecam_jack -223655, pt24_e_choice
-223712, pt23_exit_side -223729, foot_route_word -223751. Earlier in the
branch (blend code final, turn rate 2.0-2.9): ecam_open London -220937,
ecam_wall `to=skip` -220952, ecam_stars -221008, ecam_skip -221022 /
`to=up` -221038, ecam_hit -221053 / `to=far` -221109, ecam_jack London
-221142 / `to=gone` -221200 / `to=pass` -221217, ecam_wall London
-220217.

**Play-test** (`play.ps1`, -223207). Getting out: the shot, then the
camera rises over the roof and settles behind the ped; no jump. Taps of
LEFT barely move the view (1.7 degrees, then less for a very short tap);
a 1.2 s hold swings round ~150 degrees with the body turning on the spot.
Running with UP SPACE LEFT for 0.7 s turned ~158 degrees. A traffic
Mustang knocked the ped down in the middle of it (not related).

**Open.**
- No natural spot was found where a wall refuses the blend; the cut path
  is covered by the forced refusal and by passing traffic.
- The play client can't see the 0.45 s blend itself (its screenshots land
  after it); the paused `to=shots` runs stand in for that.
- Walking into a wall at a shallow angle stops dead half inside it and the
  camera runs along the wall face (play-test 25): left to its own branch.

## Play-test 25 (playtest-25 branch, 2026-12-17)

0.3.5 (master 6e78dad), hook v5 44ac29710480175ab85f8c925c9f1067 (every
run). Five `play.ps1` sessions (logs `logs\20261217-212135-play` sf,
`-212701-play` London, `-213634-play` sf, `-215630-play` London,
`-220340-play` sf, in the playtest-25 worktree); scenarios in
`playtest25.lua`. No mod code changed.

**Bugs found (repeatable, with scenarios).**
1. **Getting out at the end of the sf waterfront pier drowns you**
   (`pt25_pier_hud to=0.5`, 3 of 3: `RESULT FAIL getting out at the
   pier's end: health 0 2.0 s after getting out`; mm2.log "got out at
   -648.0, -1.8, -824.7 (left)", "DROWNED at -647.9, -2.0, -825.2 (water
   level -1.90, 0.10 m deep)", shot `ph_foot` WASTED). The exit spot on
   the pier's lip is 0.1 m under the bay's level; `world.exitSpot` checks
   walls and ground height, not water. Same spot in play (session 3 p15,
   ped at y -2.00) survived: it depends on where the car stops.
2. **The water message leaves the HUD lines mid-screen** (`pt25_pier_hud
   to=0.8`, 2 of 2): driving to the pier's edge dips the car's origin
   under the water level, the game shows "Sleep with the fishes!" (shot
   `ph_water`, play p13) and moves both lines up, but the car climbs back
   and is never reset; `hudFix` runs only after the reset jump, so line 2
   stays mid-screen for good, on foot and driving (`ph_back`, play
   p15-p21). `carWaterStats` entered 1, resets 0, hudFixed 0.
3. **A ped running at a glancing angle along a wall ends up half inside it,
   stuck, with the camera in the building** (`pt25_foot_cam_wall`, 3 of 3;
   play sf p31-p33 and London p24, busted there twice). The walk stops only
   on one ray straight ahead (`blockedByWall`, 0.8 m): at 3 degrees off the
   shop fronts at (-406, 17, -650) the ray meets the wall only when the
   body is in it (centre 0.04 m from the wall, `pedRadius` 0.35), then a
   pillar stops it dead (12.9 m in 8 s of UP+SPACE; control
   `to=-406.28,-649.88,90` ran 45 m, both RESULTs ok). The on-foot camera
   behind sits 0.26 m from the wall (its one pull-in ray runs along the
   face) and half the frame shows the city from inside the walls (`fc_run_2`
   = play p31). There is no sliding along walls on foot: any wall contact
   at an angle is a dead stop.

**Seen once / not scripted.**
- A tree and a lamp post filled the on-foot camera (sf, session 3 p6): the
  pull-in ray doesn't see trees or poles (PHYS misses them).
- Near a getaway's pick-up (8-30 m ahead) line 2 said "Turn round -
  getaway job 740 m", and 22-60 m before the drop-off "turn round - drop-off
  530 m", yet driving straight on started / paid the job (London, session 4
  p32, p46). Both with the play tool's `near` placement (approach lane by
  `driverSide`, not one-way aware): may be the tool's lane, not the route.
- The parked car on the pier's edge reports 1-4 m/s for ~6 s while it
  rocks on the lip (moves 0.6 m).

**Enter/exit camera shot** (17 shots logged plus some lost to the garbled
log; sf open road, beside a stopped taxi, on the pavement by a wall,
carjacking a stopped taxi, at the police station kerb, at the pier's end;
London open road with a Cooper behind, by a tree and lamp post). Clean
cuts both ways; the car hid the ped at the door in most shots (a low car
shows the ped's head and shoulders above it, London p31). E and the
accelerator end it (logged "skipped by E / the accelerator"); at 1+ stars
none ("skipped: wanted", in and out). Nothing inside geometry; one exit
shot had our own parked car on a sixth of the frame (sf p15); the pier
exit used the far back corner (far side and far front: no ground) and the
enter shot there sat out over the water (fine to look at). The exit's
hard cut to the behind-the-ped camera still jars a little. Not staged:
traffic hitting the car mid-shot, night.

**Checklist.** Getaway played through in London (3 stars, lost by
distance in 25 s, "Clean getaway! $1613"; the drives to the pick-up and
the drop-off used the play tool's `near`). Escape on foot at 1 star: not
achieved in 3 tries (busted every time, twice against a wall: bug 3).
3-star escapes in London: twice in ~30 s just by driving away; cops never
came within 150 m (`raiseWanted`, so no witness nearby). Cops passing
pulled-over traffic: London p20-p21, the cop passed a stopped car on the
kerb side without touching it (at a red light: not conclusive). Car
order delivery: not done (orders were a hot city bus and a DB7 / Beetle; no
such car found in time). No ped in mid-air seen.

**Feel.** On-foot turning ~130-150 deg/s (0.9 s held turned 145 deg): a
U-turn takes over a second, slow when a cop is on you. Escapes in a car
are too easy (15 s beyond 144 m at 3 stars, cops far); on foot too hard
(wall stops, slow turns, cops arrive in ~10 s). Cars roll easily: a taxi
went onto two wheels on the kerb at 16 m/s and rode a building's wall.

## Play-test 25 fixes (play-fixes-5 branch, 2026-12-17)

Hook v5 44ac29710480175ab85f8c925c9f1067 (every run). Lua only; new
`footwall.lua` (walls on foot, the on-foot camera by walls), scenarios in
`playfixes5.lua` (`pf5_*`, docs/testing.md). main.lua still has 196
top-level locals. Every ray is short (6 m at most, most under 1 m).

**1. Drowning on exit at the pier** (`exitDry`, `exitWaterMargin` 0.3,
`exitWaterProbe` 0.6, `exitNoRoadDrop` 0.5). Root cause: `world.exitSpot`
checked walls and ground, never water; the pier's lip and the bay floor
beside it (-2.0) are under the bay's level (-1.9). Now every candidate
(left, right, ahead, behind, the last-resort left spot, also when there's
no road under the car) is checked by `world.wetSpot`: the ground at the
spot and 0.6 m round it must be 0.3 m+ over the highest water level found
there (rooms asked with hint -1, the car's too). No dry side: you stay in,
"No dry ground to get out on" (the refusal path, `exitInfo().water`). The
exit shot's step-ahead goal gets the same check (entrycam `exitPlan`; a
camera over water is fine). `pt25_pier_hud to=0.5` 3/3 alive (got out
behind, -233354/-233423/-233452); control `cfg=exitDry:false` 3/3 drowned
(-231240, -233732, -233800). `pf5_exit_water to=one` 3/3 out on the dry
side (shot `pfx_one`); `to=both` (forced: no real spot has no dry side)
refused with the message (`pfx_both`). **Open:** in 1 of 4 later
`pt25_pier_hud to=0.8` runs (-235130) the car sat ~0.3 m under the pier's
top and every side was refused (behind: "wall at 3.2 m", the pier's lip:
with no road under the car the side rays start from the car's height less
`exitNoRoadDrop`). Safe (you stay in, reverse off) but stricter than it
should be; the behind check could start its rays from the pier's top.

**2. HUD lines mid-screen after "Sleep with the fishes!"**
(`waterHudWatch`, `waterHudMsgTime` 4.0). Root cause: the fix ran only
after the game's reset, and a car that rocks back onto the lip is never
reset; on foot the car wasn't watched at all. Now each dip (checked every
frame over a water room, also for the car you left) puts the lines back 4
s later (the message shows ~3 s). `pt25_pier_hud to=0.8` 3/3 ok
(-233521/-233549/-233618); control `cfg=waterHudWatch:false` 3/3 FAIL.
`pf5_water_hud to=foot` ok, control FAIL; `to=car` mostly sinks deep
enough for the game's reset (the old path), so its control passes too.
**Found on the way:** ~4.9 s after a dip that ends dry, the hook's
`EscapeDeepWater` puts the car's camera back (`SetCam`) while you're on
foot; the mod took it for the change-view key and went first person (ped
gone from view, `pfh_end` before the fix). `waterCamKeep` (8 s,
`waterCamKeepTime`) takes the on-foot camera back instead; control FAILs
(camera 0.25 m from the ped).

**3. Ped half inside walls, camera in the building** (`footWall`,
`footWallRays` 8, `footWallReach` 0.45, `footWallContact` 0.15,
`footWallSlideMin` 0.3; `camWall`, `camWallGap` 0.4, `camSideProbe` 0.4,
`camMinDistance` 0.6, `camNearLift` 1.5, `camGrowRate` 4.0, `camProps`).
Root cause: one 0.8 m ray straight ahead (`blockedByWall`) was the only
wall check, so a glancing run met the wall only with the body in it and
any contact was a dead stop; the camera had one pull-in ray along the
face. Now a ring of 8 rays (at `wallCheckHeight`, `pedRadius` + 0.45 m)
finds walls; the walk direction is projected along any wall within
contact (stops only when under 0.3 of the speed is left, near head-on, or
in an inside corner), and after the move a sweep ray and the ring push
the body back to `pedRadius`. A ray meeting a face far off square (a
building's corner seen from beside it) counts as a point contact, not an
endless plane (it stopped the ped short of outside corners). Camera:
three pull-in rays (centre, ±0.4 m), both ways, plus `CollideMask` props
(lamp posts, signal poles); kept 0.4 m off walls; under 0.6 m it moves
the look point ahead and lifts instead (the orbit camera won't come
nearer than ~0.5 m, lua-api-notes). `pt25_foot_cam_wall` 3/3 ok (body 0.49-
0.50 m, camera never within 0.3 m; -233244/-233309/-233332), control
`cfg=footWall:false,camWall:false` 3/3 FAIL (0.04 m). `pf5_wall` 5, 20,
35, 60 degrees slide 10-14 m in 2 s, 80 stops at the wall, body 0.39-0.49
m (sf and London); control FAILs (0.07-0.26 m). `pf5_corner` outside
(sf, London) goes round it, inside slides in and stops 0.37-0.41 m from
both faces (sf; London has no inside corner within 90 m of its start:
unverified there). `pf5_cam` wall / corner: camera never within 0.33 m of
a plane, the ped always in sight; control 0.00-0.03 m. `pf5_props`: camera
stays in front of a pole (sf, London); control has the pole across the
screen. Trees weren't checked on their own.

**Regression** (all PASS, no RESULT FAIL, no `[crashlog]` beyond the city
texture table line): the CLAUDE.md set plus onfoot_parked, walk_into_car,
foot_route_word, ff_blend, ff_turn, ff_corner, ecam_open / wall / jack
in both cities, pt24_e_choice, pt23_exit_side (-231948 to -232726).

**Play** (`play.ps1`, new `goto x z [deg]` verb): sf shop fronts at 33
and 56 degrees into the wall: slides, no sticking, camera outside; a 1-star
escape on foot (ran 150 m along a building at ~32 degrees, sliding the
whole way, "You lost the cops" after ~30 s; the escape count stayed
0/10 while the search ran out); London's front at (182, 170) slid 15 m
along ornate arches. With the back to a wall the camera has no room
behind: it goes up and ahead and the ped leaves the frame (reads as a
short first-person view). Feel: much better than play-test 25; running
along fronts is smooth, turning in place by a wall is the weak spot.

## Play-test 26 (playtest-26 branch, 2026-12-19)

0.3.6 (master 7be4b38), hook v5 44ac29710480175ab85f8c925c9f1067 (every
run). `play.ps1` sessions in the playtest-26 worktree: `logs\20261219-004425-play`
sf, `-005934-play` London, `-011409-play` sf, `-012209-play` London (cab),
`-014358-play` London; scenarios in `playtest26.lua`. No mod code changed.

**Bugs found (repeatable, with scenarios).**
1. **Wedged against a wall in a car, the cops neither bust you nor stay**
   (`pt26_wall_spin`, sf (65, 0.1, 61) facing (-0.5, -0.87), 2 stars).
   Holding UP the wheels spin (physics 3-4 m/s, smoke, car creeps 2 m in
   20 s) so `playerStill()` says "moving": a chasing cop sat 8-14 m off
   for 16-20 s and never busted (`RESULT FAIL bust ... bust timer peaked
   at 1.5 s of 2.0, not busted`, 1 of 1 with the check; the 3 earlier runs
   show the same 16 s, cop 8-14 m). In play (`-011409-play` p31-p36) the
   nearby cop was wrecked and the distance count ran 0 -> 12.5 s while the
   car went nowhere: "You lost the cops". Control `to=coast` (no
   throttle): the cop stopped 16-18 m off (outside `bustDistance` 15),
   drove away and "You lost the cops" came by **sight (car)** after 8.9 /
   9.4 / 8.9 s, the car not having moved (3 of 3): the car-sight escape
   ignores "sitting still doesn't count".
2. **London inside corner: the on-foot camera stays in the wall after a
   turn** (`pt26_corner_cam`, 2 of 2 FAIL at to=0.85; to=0.5 ok). Ped at
   (-60, 0, 76) runs into the courtyard corner and turns right 120 deg:
   the camera settles 0.21 m from the ped horizontally, 2.6 m up, ped 84
   deg off the view, brick wall filling the frame for 1.5 s+ (play
   `-005934-play` p75-p76; walking 2 m fixes it).
3. **Car orders name models that are almost never near** (`pt26_order_census`):
   the pick is uniform over models in AIMAP's 300-car pool. sf: the
   ordered model is within 120 m 35% of the time (47% if weighted by
   count); 6 of 18 orderable models never came within 120 m of any garage
   approach or the start (va_limo_f, va_largesuv_s, vpdb7, vpcaddie, vpcoop,
   va_wedelivertruck_f). London: 57% (67% weighted), none never. Play: an
   sf delivery truck order not seen in ~6 min; a Cadillac order likewise.

**Play notes (not scripted).** First full delivery (London, sedan to the
Mall): ~2 min, $823 of $1000 (18% damage); stopping inside the 6 m zone
took ~9 s of coasting/reversing. Taxi fare London (pick-up 25 m, ride ~365
m): $238; getting out mid-ride cancels it ("Fare cancelled: they got
out"). Getaway London: 3 stars from the start, lost by sight ~60 s later
after ramming a cop; then the car rolled onto its side on a shop front
and the 1.6 km drop-off was not reached. Cars roll or ride walls at 9-15
m/s (6+ times). The ped wades across the London park lake (-660, -2, -360)
at full run speed (shallow water, no handling). After `map 2` the lower
half of the screen is not redrawn (`map 0`/`map 1` leave the stale map and
doubled HUD text; through the play tool's SetMapMode, not the real key).
On-foot turning: a ~0.3 s hold turns 40-47 deg, 0.5 s 73-80, 0.85 s 120.
## Camera polish (cam-polish branch, 2026-12-19)

Tidies what play-fixes-5 left open: back to a wall, the stray pier
refusal, trees, debug leftovers, plus play-test 26's London inside corner.

**Back to a wall.** Root cause: play-fixes-5 lifted the camera up and ahead
when there was no room behind, but XCam's pitch is its Incline only
(Height lifts the camera level), so the high camera looked level over the
head and the ped left the frame. Now (footwall.lua `FW.camera`, returns
cam, look, incline; main.lua turns the incline into the orbit): when the
room behind is short (`camSwingRoom`), the camera swings round the ped in
`camSwingStep` steps up to `camSwingMax` to the side with room (current
side first, the other only if a step nearer), checked with the full rays
at the swung shape; it pulls in to `camSwingDist`, rises `camSwingLift`,
looks `camSwingLook` ahead and tilts down (`camSwingTilt`, and never less
than keeps the chest within `camKeepInFrame` of the picture's half size,
using XCam's vertical FOV). It eases at `camSwingRate` (faster while
cramped) and back the same way when the ped walks off; hysteresis
`camSwingBackRoom`. Below `camHighFrom` m it still goes up
(`camHighLift`), but now looks down, and the lift is refused if it would
rise into a canopy. `camSwing = false` gives the old play-fixes-5 camera.

**Pier refusal.** Root cause: with no road under the car (car below the
pier lip at (-645.6, -824.7)), the side rays started at the car's height
and hit the lip face, refusing every side as "wall". Now each side probes
down from `exitLedgeRise` above the car to its spot; a flat ledge above
the road becomes the ray base (world.lua `W.exitSpot`, `exitLedge`).
maxStep is still checked against the road, so real walls still refuse.

**Trees.** `sp_tree1_s` is a banger (flags 0x253): `CollideMask` with 2
sees it, `Collide` does not; trunk post 0.3-0.4 m round to 2 m, canopy
from about 2.5 m, one-sided bound (see lua-api-notes). The camProps banger
rays already cover them; no new setting.

**Debug leftovers.** `stats.lastCam` and the `pf5_close` shot are gone.
pf5_cam now compares the drawn camera with the mod's orbit spot (new
`api.orbit()`): 0.00 m with the fix, 0.05 m with camWall off.

**Config** (config.lua): camSwing true, camSwingRoom 1.5, camSwingBackRoom
0.5, camSwingStep 15, camSwingMax 105, camSwingRate 3.0, camSwingFast 3.0,
camSwingDist 2.2, camSwingLift 0.3, camSwingLook 0.5, camSwingTilt 0.6,
camKeepInFrame 0.5, camHighFrom 1.2, camHighLift 1.5, camHighDrop 0.8,
exitLedge true, exitLedgeRise 0.6.

**New scenarios** (campolish.lua): `cp_back_wall` (stand, turn, walk,
away, along; chest and head on screen, camera off the wall, no jump),
`cp_trees` (ped 0.6 m outside a tree's bound facing away; `to=probe`
dumps the bound), `cp_pier_ledge` (scans car matrices round the pier
lip with exitLedge off and on). `pt26_corner_cam` copied from
playtest-26 (572c652).

**Runs** (cam-polish logs): cp_back_wall sf -013512, London -013612 ok
(chest within 0.66 of the half size, 0 frames off screen, head 1.31 m from
the camera, biggest jump 0.24 m); control camSwing:false -013915 FAIL both
cities (292 / 222 frames off screen). pt26_corner_cam London fix 3/3
(-015517, -015610, -015706, 0 hidden), control 2/2 FAIL (-015759,
-015851, cc_settled shows a brick wall). cp_trees ok sf -015326, London
-015340; control camProps:false -015352, -015406 (trunk hides the ped).
cp_pier_ledge -020020: 0-0.5 m band, 201 "behind: wall" refusals with
exitLedge off, 0 with it on, no way out through a face. pt25_pier_hud
to=0.8 8/8 no refusal, to=0.5 3/3 (these real runs had a road under the
car, so they did not hit the new path; the scan does).

**Regression** (-020129 to -023720): the CLAUDE.md set, pf5_wall both
cities, pf5_corner, pf5_cam, pf5_props both cities, pf5_exit_water
to=one, pf5_water_hud to=foot, pt25_foot_cam_wall, pt23_exit_side,
ff_blend, ff_turn, ecam_open / wall / jack both cities, cam_view,
onfoot_parked: all PASS, DLL MD5 44ac2971..., no `[crashlog]` beyond the
city texture table. pf5_props' criterion changed: the camera may now swing
past the pole if a banger ray from the chest to it is clear. ff_blend's
biggest step is 0.85-0.94 m (unchanged from play-fixes-5).

**Play** (`play.ps1`, -023810 sf, -024022 London): sf shop front with
the back to the glass: camera beside the ped along the wall, ped in view;
turning on the spot and walking along: smooth, over the shoulder. sf inside
corner at (-384, -705): camera swings to the open side, ped always in
view. London pt26 corner by hand (goto -60 76 -39, run, LEFT, run, RIGHT
0.85 s): ped in view by the wall (was a brick wall). London lake tree at
about (-639, -365): camera swung beside the trunk, no leaves in the
picture; walking off eased back behind. Feel: back to a wall is now fine,
the swing reads like a deliberate camera move rather than a glitch.

Open: London's lake trees only checked at one tree; a ped standing under
a low canopy is not tested; the pier ledge path is covered by the scan
only.

## Play-test 26 fixes (chase-fixes branch, 2026-12-19)

Hook v5 44ac29710480175ab85f8c925c9f1067 (every run). Lua only; new
`chasefix.lua` (still by displacement, the reset grace), scenarios in
`chasefixes.lua` (`cf_water_grace`, `cf_wanted_line`) and more logging in
`playtest26.lua`. main.lua still has 196 top-level locals; no new rays.

**1. Wedged against a wall: no bust, escape without moving.** Root
causes: (a) `playerStill()` judged a car by its physics speed and the
throttle, and a car nose-in at a wall with UP held spins its wheels at
3-5 m/s while creeping ~2 m in 20 s, so it counted as driving away (no
bust; with no cop near, the escape count ran); (b) the game's own chase
stopped 15-16 m off the wedged car (outside `bustDistance` 15), its sight
line to the roof was cut ~1 m from its eye, copsight called it unseen
and, being within `sightSearchRadius` of where it saw you, "searched" at
once and drove off to a search point (up to 38 m/s), after which the
out-of-sight count ran although the car never moved: "You lost the cops"
by sight (car) after ~9 s. Fixes: `stillByDisplacement` (`stillWindow`
2.0 s, `stillMoved` 1.0 m, `stillSample` 0.1 s): a car under 1 m from
every spot of the last 2 s is still, and is busted at the full rate (not
`bustStruggleRate`); `carSightStillHold` (`carSightStillAway` 40 m): in a
car, sitting still within 40 m of where they last saw you holds the
out-of-sight escape count (copsight `opts.holdLost`), as the distance rule
already did; `carSightAlways` 20 m: a cop this close sees your car
whatever is in the way; `copCloseIn` (`copCloseInFrom` 12, `copCloseInRange`
80, `copCloseInPast` 0): a chasing cop 12-80 m from your still car (seen,
or unseen while you're still where they saw you) gets `SetChaseTarget` at
the car, under the usual braking cap (stops ~10 m off). No chase,
heat or escape tunable changed. `pt26_wall_spin` sf, UP held: 5 of 5
busted 3.6-6.1 s in (-025637 to -025753), sitting still 2 of 3 busted
(3.6, 8.5 s), the third kept its stars with no escape (-025813/-025830/
-025853). An earlier setting (3 m past, 40 m range) busted 3 of 5 with UP
held: the cop drove off round the block. London (the shop front at (184,
174), pf5_wall's wall): UP and no throttle busted after 15-17 s, the cop
coming from ~300 m (-020943, -021027, -021344, -021428); the London control
busted too (-022512, -022600): the bug doesn't show there (the cops come
straight in). Control `cfg=stillByDisplacement:false,copCloseIn:false,
carSightStillHold:false,carSightAlways:12` sf: UP `RESULT FAIL bust ...
within 15 m for 20 s ... not busted` (-021520), no throttle `RESULT FAIL
... "You lost the cops" after 9.2 s (sight (car)), car moved 0.0 m`
(-021611); before any change -015944 / -020033 the same.

**2. Car orders named models that are almost never near.** Root cause:
`postOrder` picked uniformly among the models in AIMAP's pool. Now
(`carJobPickWeighted`, `carJobSeenRange` 200 m, `carJobSeenWithin` 120 s,
`carJobSeenEvery` 2 s) jobs.lua notes the models seen within 200 m of you
every 2 s and picks weighted by cars in traffic among those seen near in
the last 120 s (all of them while none was). Pay and rewards unchanged.
`pt26_order_census` now also logs the mod's own pick (`jobs.pickChances`).
sf: the ordered model within 120 m 56% / 57% of the time (uniform in the
same runs 31% / 34%), models that never came within 120 m: 1 of 14 that
could be named, 0.8% / 5.2% of picks (uniform: 5 of 18, 28%) (-020653,
-023105); control `cfg=carJobPickWeighted:false` 33%, 4 never-near
models, 22% of picks (-023321). London: 70% / 77% (uniform 56% / 63%),
none never near (-022644, -022850); control 59% (-023527).

**3. Busted ~2 s after the game's water reset.** The reset puts the car on
the kerb by the cops. `bustResetGrace` 4.0 s, `bustResetJump` 20 m: after
the game's water reset (world.lua's count) or any jump of the car over
20 m in one frame (the mod's own moves too), no bust can start for 4 s
(in the car). `cf_water_grace` (new): 3 of 3 ok, bust timer 0 for 4 s,
then busted 5.8 s after the reset with the cop parked 6.9 m off (-020524,
-021835, -021918); control `cfg=bustResetGrace:0` `RESULT FAIL ... BUSTED
1.8 s after the reset` (-022000). Shot `wg_reset`: the car on the kerb,
the cop just ahead, WANTED ***-- at the bottom.

**4. Stars line without the distance.** After "WANTED ***--  " 26
characters are left; "Left 80 m - drop-off 1640 m" didn't fit, so the
distance went. `jobLineKeepDist`: before dropping it the turn word is cut
("Left - drop-off 1640 m"), then "Sharp/Slight right" becomes "Right" and
"Turn round" "U-turn". `cf_wanted_line` (new; a hot order for your own
car, garage downtown / backstreet): sf 14-15 distinct lines all with the
distance (-021652, -025926: "WANTED *----  Right - downtown 1260 m",
"U-turn - downtown 870 m"; shots wl_3, wl_4 with the map on: "*----
Right - downtown 1260 m"); London 17 ok, 1 with no room even so (map on:
"U-turn now - backstreet") (-025512). Controls `cfg=jobLineKeepDist:false`
FAIL: sf "Right 300 m - downtown" (-021743, shot wl_3), London "Right 70 m
- backstreet" (-025546). The turn distance is what goes: "Right - downtown
1260 m" doesn't say the right is 340 m off.

**Tests changed.** taxijobs.lua's `isRouteLine` accepts the cut turn word
("Right - drop-off 1250 m"); `getaway_job` and `taxi_fare` failed on it
(-030948, -031101), pass now (-031835 getaway_job, -032028 taxi_fare
PASS). `delivery_job` failed on "Turn round - drop-off 1880 m" (-031022)
and "Keep left 50 m - drop-off 830 m": play-test 24's `jobLineKeepName`
drops "Fragile 100%: " / "Fragile 75%: " when the line with it is over
40 characters, which the test never allowed for (it hadn't run since
2026-12-10; the same candidates come first with or without this branch).
The test now accepts the dropped prefix and logs it; 2 of 2 pass
(-032639, -032800). Open: the cargo's condition is then not on screen.

**Regression** (all PASS, no RESULT FAIL, DLL 44ac2971 every run, the only
`[crashlog]` line the city texture table, no bad-texture lines): the
CLAUDE.md set, wanted_busted / wanted_escape in both cities, foot_bust,
respawn_busted, cop_hit, copsteal_stopped, carjack_light, pt24_cop_chase,
pt24_long_label, pt24_route_flip, foot_route_word, car_job, hot_order,
job_route, water_reset to=bust, stars_run (-030011 to -031457), getaway_job,
taxi_fare, delivery_job (above). `stars_climb` FAILed 1 of 3 with the
fixes (-031539: the cop sat 8.8 m behind the car, never ahead to ram) and
1 of 2 with every switch off (-032343): flaky, not this branch.

**Play** (`play.ps1`, sf, -032929-play): rammed a cop (2 stars), drove nose
up a shop front by the waterfront with UP held, wheels spinning, cop 9 m
off: BUSTED within ~2 s (p4). Then the first order was a hot two-seater,
and a two-seater was 65 m off when it was posted (p1) and parked 50 m off
after the respawn: carjacked it, 1 star, the stars line read "WANTED
*----  U-turn - downtown 1190 m" (p20), later "Left - downtown 1230 m"
(p22). Drove up a corner shop front with a cop 15 m off, UP held: the cop
pulled up 7 m off and busted me ~3 s later (p27, p28). Verdict: the wall
spin now ends the way sitting still does, and a little fast when the cop
is already beside you; the stars line keeps the distance; the order's car
was easy to find. Not checked in play: London's wall case (the cops there
came in anyway), the water-reset grace (scenario only).

## Loose ends (loose-ends branch, 2026-12-19)

Hook v5 44ac29710480175ab85f8c925c9f1067 (every run). Lua only; main.lua
untouched (199 top-level locals). Scenarios in `looseends.lua`.

**1. The cargo's condition cut from line 2.** Root cause: play-test 24's
`jobLineKeepName` drops the pre first when a route line is over the room,
and for cargo the pre "Fragile 75%: " is the condition. Now
(`jobLineKeepCargo`, route.lua `Rt.place`'s new `keep`): the cargo line
passes a short form "75%: " that is tried, in the same order as before,
before any line without the pre ("75%: right 200 m - drop-off 1470 m",
small map "75%: right - drop-off 1460 m", "75%: u-turn - drop-off 2050 m");
only if even "75%: u-turn - 830 m" doesn't fit do the old bare lines come.
`le_cargo_line` (new) -124942: `RESULT ok cargo line keeps the condition:
23 distinct drop-off lines with it, 0 without (72 samples)`; shots `lc_3`
("75%: right 200 m - drop-off 1470 m" at the bottom), `lc_3_map` ("75%:
right - drop-off 1460 m" left of the small map). Control
`cfg=jobLineKeepCargo:false` -125245: `RESULT FAIL ... 0 distinct drop-off
lines with it, 25 without` ("Right 200 m - drop-off 1460 m", shot `lc_3`).
`delivery_job` now accepts "100%: ..." / "75%: ..." and allows the dropped
prefix only with the switch off; taxijobs `isRouteLine` reads past a
"75%: " prefix. delivery_job -135729 PASS (`'100%: keep left 70 m -
drop-off 1010 m': 'Fragile ' cut, the condition kept (46 characters with
it)`); pt24_long_label -135912 PASS (`'Turn round - north 2040 m'`, `'Wrong
car: want Ford Mustang Fastback': 37 characters`).

**2. taxi_fare flake.** Not a split level: both failing drop-offs were on
hills. The test driver put the car 35 m back at the kerb's height; the
ground there was 4.6 m (-035403) / 6.1 m (-034423) off the kerb, so its
"fell off" check (> 3 m from the kerb) moved the car to "the lane on the
other side": the pavement / a grass bank, where it stuck. Fix (taxijobs.lua,
test only; switch `testTraceApproach`, not in config.lua): `traceBack`
follows the road from the kerb's lane in 1 m steps (2 m up/down each, up to
6 steps with no ground skipped: sf's (-301, -448) has a ~4 m hole in the
road's collision at its crest), the car goes on the traced road, and the
"fell off" check is against it. A failed drive then tries 35 m from the
other way, then 15 m each way ((-301, -448) by Coit Tower is a road end:
the approach from +z is a grass bank up to barriers). `le_drop_drive`
(new; the two kerbs via `jobs.setGarage`): fix -132854 `RESULT ok test
driver stopped at 2 of 2` (point 1 on the second way, 4.1 m; shot
`dd_1_stop` on the road by the tower); control
`cfg=testTraceApproach:false` -132202 / -125613 `RESULT FAIL ... 1 of 2:
missed point 1 (never stopped ... 32 m before it, 0.2 m/s)` (shot: on the
grass bank). taxi_fare 6 of 6 PASS in a row (-132959, -134038, -134307,
-134904, -135210, -135545; drop-off approaches traced 0.7-4.6 m off the
kerb's height, -132959 the 4.6 m-below hill that used to fail).

**3. "Inert" InPursuit cop at 0 stars.** Not reproduced as a bug. The
play-test 26 sightings (playtest-26 logs -004425 p4, -012209 p47/p57/
p81-p83, -014358 p12-p14) are all the game's own 0-star chase in
play-fixes-4's `stockChaseEnd` window: each ends with "cop #N: the game's
own chase at 0 stars called off after 6.0 s" in mm2.log (-014358: cop #10
at 7-16 m, the car standing, InPursuit until the call-off at p15; -012209
p47/p48 were `goto` teleports inside such a window). Every way to 0 stars
goes through `clearWanted`, which cancels every pursuit. Four tries, all
0.0 s of 0-star pursuit in 30 s parked: `le_zero_chase` (new) clear1
-130017 (2 chasing before), clear3 -130328 (4 chasing incl. backup), bust
-130622 (3 chasing; busted, respawned); plus pt24_cop_chase -130920 (stock
chase from standing, called off after 4.0 s of watch, `RESULT ok`). No
code change.

**Regression** (all PASS, RESULT lines read, no RESULT FAIL, DLL 44ac2971
every run, only `[crashlog]` line the city texture table): smoke -135945,
onfoot -140042, onfoot_keys -140210, onfoot_traffic -140320, onfoot_hit
-140517, onfoot_jump -140603 (peak 0.79 / 0.80 m), ped_variety -140732,
wanted_busted -140843, wanted_escape -140944, wanted_many London -141033,
getaway_job -141106, wanted_busted London -141323; delivery_job, taxi_fare
x6, pt24_long_label above. No chase, heat or escape tunable changed.

**Open.**
- The 0-star stock chase still lights a cop for up to `stockChaseEnd` (6 s)
  while you stand: it reads as "chasing" in that window. A shorter
  `stockChaseEnd`, or `ChasePlayers = false` at 0 stars, would remove it;
  both change how the stock police feel (chase difficulty), so not done.
- `le_cargo_line` runs in sf only, and wasn't played by hand.
- `le_drop_drive`'s shot `dd_1_stop` shows "U: repair $75": the test's
  `setGarage` makes the kerb a garage (shop offer); a test artefact.
- The driver's other-way approach drives the wrong side of the road; the
  jobs only ask for a stop within their radius, so the tests don't care.

## Play-test 27 (playtest-27 branch, 2026-12-19)

0.3.7 (master 5265b86). `play.ps1` sessions in the playtest-27 worktree:
`logs\20261219-123915-play` sf, `-131738-play` London (cab), `-132246-play`
London, `-133118-play` sf; scenarios in `playtest27.lua`. No mod code
changed. (Turn-based driving is clumsy: each step's keys arrive ~0.25 s
late and a 1 s steer over-turns, so many of my chases ended in a wall;
the autopilot numbers below are the fairer balance measure.)

**Escape balance** (`stars_run to=<n>_pin_close`, stars pinned, cops put
25 / 38 m behind; every run "lost by sight (car)", 0 lost focus):

| city | 1 star | 2 stars | 3 stars |
|---|---|---|---|
| sf | 104 s, 79 s, 57 s (-125025, -130748, -131015; cop median 44-54 m) | 35 s, 33 s (-125327, -131227; 58-62 m) | 39 s (-125508; 81 m) |
| London | 65 s (-125659; 67 m) | 64 s (-125901; 44 m) | 109 s (-130126; 40 m) |

In sf 1 star is the hardest level (cops stay 44-54 m back, 2 stars 58-62
m). And with the stars not pinned every one of those 1-star chases would
have been 2 stars at 40 s (bug 1). Play: 1 star with the cops starting
70-200 m off was lost in ~12-13 s (sf -123915 p13-p20, p40-p48); with
them 27-41 m behind I crashed and was busted (sf p31-p38, London
-132246 p40-p46). Getaways (2-3 stars): London busted ~35 s in (wedged by
a building, p15-p27), sf busted / not delivered (p63-p84).

**Bugs (repeatable, with scenarios).**
1. **"Still running" adds a star while you're hidden and alone**
   (`pt27_star_unseen`). main.lua adds a star after `starEvery` 40 s at a
   level whatever happens. Play: at a getaway's drop-off, no cop within
   300 m, unseen 15 s: third star (-133118 p84); hidden in the sculpture's
   pool on foot: 1 -> 2 (-123915 p68). Scenario (sf, 1 star, car put 1.1
   km off, every cop held where it was): `RESULT BUG ... a star added
   (1 -> 2) 40 s in while unseen 40.0 s` (-134757, 1 of 1); control
   `cfg=starEvery:1000` ok (-135328). (A first version let the cops move:
   one was sent to the still car and busted it 22 s in, -134233/-134424.)
   Any escape over 40 s ends a level up, with 25-50 % longer escape and
   lose times: this is likely why play-test 26 never lost 1 star.
2. **On foot in the open a cop shadows you at 12-14 m forever**
   (`pt27_foot_open`). sf Ferry Building plaza, 1 star, sprinting (real
   UP + SPACE, ~5.7 m/s) south-west: the chasing cop drove over the plaza
   and sat 12-14 m behind, seeing you: too far to bust a running ped
   (`bustDistanceFootMoving` 7 m), too close to lose. `RESULT BUG ...
   shadowed 18 s` / 10 s / 18 s (-131407, -131528, -134627, 3 of 3);
   the first version ran back the way it came and was busted at once by
   turning into the cop (-130444). Control `cfg=bustDistanceFootMoving:15`
   busted 26 s in, shadowed 6 s (-140429). Play: the same plaza, cop 11-14
   m behind for 20 s (-123915 p62-p66); the only way out was the sculpture.
3. **Job line distance over-states the last 50 m** (`pt27_pick_dist`).
   London taxi, parked on the fare's approach lane: 35 m "Fare waiting 50
   m ahead", 25 m "40 m", 15 m "30 m ahead left" (+15 m every spot);
   driving in, 41 m along the lane read "70 m ahead left" (-140333). sf
   getaway driving in at 20 m/s: 30 m read "Getaway job 50 m ahead", 23 m
   "40 m" (-140105); parked it is only rounded up (+5-10 m, -135705,
   -135848, -140226 London). Play: "Fare waiting 30 m ahead" at 10-15 m
   (-131738 p17-p19), "Getaway job 40 m ahead" at 10-11 m (-133118 p57,
   p60). You brake where it says 40 m and are already there or past.

**Found in play, not scripted.**
- Hiding on foot where the cop can't drive: unseen 30-45 s with the HUD
  "lose time 6.2 s", never lost: the search only starts once a cop reaches
  the last place it saw you, and when it did it saw and busted me (sf
  sculpture pool, -123915 p69-p76).
- London getaway contact (-132246 p7-p14, about (-53, 414)): "Turn round -
  getaway job 280-300 m" with the contact 10-27 m ahead on your own side;
  stopped 10 m from it in the lane nothing happened, it started at 7 m.
- The bust timer ran while the car hung nose-down off the sf pier end at
  3 stars (1.62 of 1.8 s) until the game's water reset (-133118 p28-p29);
  after it the 4 s grace held (busted ~6 s later with the cop at 8 m).
- E with the car nose-down over the water at the pier end: nothing, no
  message, until the game reset the car ~4 s later and E worked there
  (-133118 p3-p5, p8-p10). The ledge exit itself did not come up.
- A getaway offer's line shows 6 s, then the order's line until you're
  within 40 m (sf: offer 156 m off, 34 s parked with only "Compact: turn
  round - docks 720 m", -133118 p45-p54); in `pt27_pick_dist` sf the line
  went getaway (70 m) -> order (50 m) -> getaway (35 m).
- Stars line "WANTED **---  Keep right 260 m - 1570 m": the distance, no
  "drop-off" (-133118 p75).
- Line 2 mid-screen for ~3 s after a water reset and E (-133118 p10; p11
  fine).
- E does nothing 3.7-5 m from the car centre (worked at 3.6 m and nearer),
  no hint (-123915 p11, -133118 p16-p20).
- `play.ps1 -Start` printed "the game is not running (crashed or quit)"
  while the game was still loading (3 of 4 starts); the session then
  worked.

**Play notes.** Taxi London (-131738): fare paid $381 (-$38), "Fare paid"
and the next order's line fine; stopping inside the pick-up / drop-off
zones took 2-4 tries each. On-foot camera by walls (London -132246 p33) and
the sf sculpture kept the ped in view. Wedged busts work (sf shop front
-123915 p38, London grass lot -132246 p27, ~2-3 s). Cars still tip on
kerbs (not dug into). On foot with stars: in streets the cops sit 7-16 m
behind and any lamp post or parked car is a bust; it feels hopeless
unless a sculpture or stairs are at hand.

Not tested: delivery jobs; whether car orders now name cars nearby (sf
orders were small SUV and compact, London compact and sports car; not
followed up); London's lake trees; a full getaway or taxi ride driven by
hand from pick-up to drop-off (`near` was used for the ends).

## main.lua split (main-split branch, 2026-12-19)

main.lua had 199 of Lua's 200 top-level locals (a function, the main chunk
included, may have 200 active locals), so no feature could add one there.
Pure refactor, no behaviour or config change: the wanted level section
(stars and heat, crimes and witnesses, the in-car crime watch, recruiting,
backup, steering and braking the cops, losing them, busts) moved as it was
into a new `wanted.lua`. main.lua: 199 -> 145 top-level locals; wanted.lua
has 73. `python tools/count-locals.py [-v] [file.lua ...]` counts them
(comments and strings stripped, blocks tracked; `-v` lists the names; the
default is main.lua).

How it hangs together: main.lua requires it as `W` and calls `W.init` once
at load with its helpers (`hudMessage`, `v`, `dot`, `carSpeed`,
`readInput`, `carContact`, `forEachCarNear`, `forEachCop`,
`playerPosition`, `M`) and getters for its on-foot state (`onFoot()`,
`moving()`, `copStolen()`, `respawn()`, `setRespawn(r)`): those are the
moved code's only edits (`onFoot` -> `P.onFoot()` and so on).
`forEachCop` and `playerPosition` stayed in main.lua (they read its
state). main.lua calls `W.reset()` (onStateBegin's old reset lines),
`W.updateCrimeWatch` / `W.update` / `W.updateStarsHud` each frame,
`W.forgetCop` (retireCop's chase bookkeeping), `W.lowerStars` (the shop's
respray), `W.info()` (api.wantedInfo), and getters (`W.wanted()`,
`W.stats()`, `W.heat()`, ...) where it read the variables. New wanted,
crime or cop-chase code goes in wanted.lua.

Verified (hook as installed in the test bed): smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted (sf
and London, RESULT BUSTED with the same box numbers as master's runs),
wanted_escape, wanted_many city=london, foot_bust, foot_escape,
respawn_busted, bust_away, stars_climb, stars_escape, stars_run,
stars_cops, stars_unseen, cops_block, cops_box, ped_hit_car, ped_hit_cop,
cop_hit, carjack_cop, copsteal_chasing, cf_wanted_line, cf_water_grace,
pt26_wall_spin, garage_shop, shop_fixes, car_job, getaway_job, hot_order,
delivery_job, ecam_stars, ecam_open, water_reset, ped_dodge_cops: all
PASS, no Lua errors from the mod in any mm2.log. save_progress failed
once (the test's ped, knocked down by traffic just before, took its own
car rather than the taxi: no theft to count) and passed on the rerun.
traffic_hit failed 2 of 3 here and 2 of 3 with master's main.lua (same
test bed, minutes apart: "last crash none", the crash with the held car
#296 gives no jolt): a flake of its own, not this change.

## Play-test 27 fixes (pt27-fixes branch, 2026-12-19)

Play-test 27's three bugs, each behind a `config.lua` tunable (false: the
old way, the control). Hook as installed in the test bed (dinput.dll md5
44ac29710480175ab85f8c925c9f1067). `playtest27.lua`'s scenarios now say
`RESULT ok` / `RESULT FAIL` (was BUG), so run-batch fails the controls.

1. **"Still running" only while they're on to you** (`starNeedsChase`,
   `starChaseNear` 60 m; wanted.lua). The long-chase time (`starEvery` 40
   s) counts only while a cop sees you (copsight) or a chasing cop is
   within 60 m; otherwise it holds (not reset). `pt27_star_unseen`: ok,
   1 star after 55 s parked 1.1 km off, chase time 0 (-143246, -150738);
   control `cfg=starNeedsChase:false` FAIL, 1 -> 2 at 40 s unseen 40 s
   (-143544). New `pt27_star_unseen to=seen` (the car stays, the cops come
   and stay by it, busts held off; FAIL unless a star is added in 80 s):
   ok, 1 -> 2 at 66.2 s, the first cop took ~16 s to come and the count
   ran from there (-151353); control 1 -> 2 at 40.1 s (-151524).
   stars_climb PASS (-150844; its control FAILed at 1 star, -151027: the
   known flake, that test holds the long-chase star off anyway); stars_run
   1 / 2 / 4 stars lost by distance in 15.9 / 19.0 / 33.6 s (-145813,
   -151313, -151229); stars_escape, stars_unseen, wanted_escape PASS.
2. **On foot, a cop that sees you closes in** (`copFootCloseIn`,
   `copFootCloseInRange` 40 m, `copFootCloseInLead` 15 m,
   `copFootCloseInStop` 5 m, `copFootCloseInRoad` 15 m,
   `copFootShadowNear` 20 m, `copFootShadowTime` 5 s; wanted.lua
   steerCops). Why it shadowed: sent to you, the game's route drives at
   `distance - 12.5` m/s (docs/lua-api-notes.md, SetChaseTarget) and the
   braking curve to a standing ped (6 m) let it go only ~9 m behind a ped
   doing 5.7 m/s. Now, while you run and a cop sees you within 40 m, it is
   sent 15 m past you (a carrot, as copblock's) and capped at your own
   speed (smoothed from your position) plus a braking curve to 5 m: it
   keeps 4-6 m behind you, inside `bustDistanceFootMoving` 7 m, and the
   moving bust (rate 0.35: ~5.7 s right on you) gets you unless you turn,
   dodge round something or get where it can't drive. Within 15 m of a
   traffic lane at once; farther off the road network only after the cop
   has shadowed you (within 20 m, seeing you) for 5 s: closing in at once
   everywhere it drove after you at speed into the places you run to hide
   (foot_hide sf busted 3 of 5, foot_seen_lost London busted 2 of 2,
   -144039 ... -144744), and with the road gate alone it shadowed again
   on the plaza's far part (27 m off the road: 4 s at 12-14 m, -144845).
   `pt27_foot_open`: ok, BUSTED 18.8 s and 14.2 s into the run, cop median
   8.5 / 8.1 m, longest shadow 2 s (-145236, -145316); control
   `cfg=copFootCloseIn:false` FAIL, shadowed 11 s, still wanted after
   21.9 s, cop median 15.9 m (-143501).
   Hiding where cars can't go (`sightLoseOffRoad` 0.5; copsight.lua): on
   foot, unseen, farther than `sightOffRoadDistance` (15 m) from a lane,
   before any cop has reached where they last saw you, the lose count runs
   at half rate (it only ran once the search started, and in the sf
   sculpture's pool it never started). At 1 star: 20 s unseen there loses
   them (2 / 3 stars 25 / 30 s). Not checked by a scenario of its own
   (the pool needs play); foot_hide below runs through it.
3. **Job line: the true distance in the last stretch** (`jobLineTrue`,
   `jobLineTrueNear` 60 m, `jobLineFineBelow` 50 m, `jobLineNearRefresh`
   0.1 s; route.lua, jobs.lua, taxi.lua). Three causes: (a) the number was
   the way along the road graph, `roads.from` total = the car's offset
   from the path's centre line + along it + the target's offset from it
   (London's wide road: +10-15 m, the "35 m reads 50" case); (b) line 2 is
   redrawn every 0.5 s (10 m at 20 m/s; the "30 m reads 50 while driving"
   case, with (a)); (c) rounded to 10 m; and the taxi's line measured to
   the fare on the pavement, 2-5 m beyond the kerb where you stop. Now,
   within 60 m straight of the target with no junction turn left (or only
   "Right/Left now" onto your road), the line shows the straight distance
   (in 5 m steps under 50 m) and is redrawn every 0.1 s; the taxi offer's
   line measures to the kerb (as the getaway's). No lookahead was
   involved. `pt27_pick_dist` (FAIL when, within 50 m, the number is over
   8 m off the way along the lane): London taxi ok, off by at most 0.0 m
   placed / 5.6 m driving in at 22-25 m/s (-143816); sf getaway ok, 0.0 /
   2.9 m (-143851). Controls `cfg=jobLineTrue:false` FAIL: taxi 15 m
   placed ("Fare waiting 50 m ahead" at 35 m) / 27 m driving (-143650),
   getaway 10 m placed (-143725). (The first fix run still FAILed driving,
   -143352 / -143427: the faster redraw was decided from the previous
   line, so the first 0.5 s near the target stayed slow.)

**Difficulty.** Easier: a level no longer climbs while you're hidden and
alone (any escape over 40 s used to end a star up, with 25-50 % longer
escape and lose times); a hiding place off the road loses them in 20 s at
1 star even if no cop gets there. Harder: running from a cop in the open
near roads is now a bust in ~10-20 s (was: shadowed 10-18 s and on, never
resolved either way; pt27_foot_open shadowed 4 of 4 before (3 in play-test
27, -143501), busted 2 of 2 after);
you need to break its line of sight, turn sharply or get somewhere it
can't drive. Real car chases unchanged (stars_run times as before; a star
still added at 40 s of cops on you). Hiding places: foot_hide sf LOST THEM
1 of 5 with the fix and 1 of 5 with `copFootCloseIn:false` (the rest
busted at the spot standing, or still wanted: flaky in earlier branches
too); London 2 of 2 both ways. foot_seen_lost London: "lost them without
being seen first" with the fix (-145419) as with the control (-144638).

Regression (all with the fix): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london PASS (-151655 ... -151942); foot_bust, foot_escape, foot_alongside, respawn_busted, wanted_busted
city=london, taxi_fare, getaway_job, delivery_job, cf_wanted_line,
pt26_wall_spin PASS (-152011 ... -152656), none with a RESULT FAIL. No Lua
errors from the mod in any mm2.log (only the hook's own CoreMods
menuLabel.lua line, as before).

## Play-test 28 (playtest-28 branch, 2026-12-19)

0.3.8 (master 875af22): the chase changes nobody had played (off-road
hiding `sightLoseOffRoad`, on-foot close-in `copFootCloseIn`, no star while
hidden `starNeedsChase`). `play.ps1` sessions in the playtest-28 worktree:
`logs\20261219-235614-play` sf, `-000624-play` sf, `-004932-play` London;
scenarios in `playtest28.lua` (`pt28_probe`, `pt28_hide`,
`pt28_foot_dodge`). No mod code changed.

**Bugs (repeatable, with scenarios), most severe first.**
1. **Hiding off the road: the lose count freezes for good once any cop
   "gives up" on the last known position** (`pt28_hide`, copsight.lua).
   A far cop with no road point near the LKP (`cop #10 stuck 235 m from
   its target (lkp), no road point to send it to: gives up on it`) sets
   `searched`; the off-road count needs `not searched`, and the searched
   count needs a cop within 25 m of the LKP or you over 25 m from it. You
   hide where they last saw you, so nothing counts. London park (place #7,
   40 m off the road), 1 star: lose count stuck at 2.5 s for 35 s, then a
   cop came and busted you (-000053); `to=1_park_hold` / `to=3_park_hold`
   (busts off, cops held once you're out of sight): frozen 39 s / 62 s,
   still wanted (-001759, -001941). When no cop gave up it works as
   designed: lost 20.7 s after last seen, off-road count 20.0 s (-000310).
   Control `cfg=sightLoseOffRoad:false`: frozen 28 s (-001559). 3 of 4
   park runs that got in hit it.
2. **Cops drive into the hiding places and bust you there**
   (`pt28_hide to=<n>_pool`, play). The copFootCloseIn shadow gate (5 s
   within 20 m, seen) is met by any cop following a straight run, and then
   it drives in after you off the road. sf sculpture pool: play, 1 star, a
   cop flew off the grass rim into the pool, knocked the ped down (health
   62) and busted it (-000624 p17-p19); 2 / 3 stars BUSTED 1.9 / 2.5 s
   after reaching the pool, the cop in it at 5 m (-001234, -001334); 1
   star the cop sat in the pool 15 m off, lost sight behind a beam and you
   "lost them" with it parked there (-001009); the cop car stayed in the
   fountain afterwards (-000624 p23). London park: busted on the way in 3
   of 6 (1, 2, 3 stars, 14.7-15.3 s into a 95 m run, -000403, -001435,
   -001526). The pool was play-test 27's only escape on foot.
3. **The sf sculpture pool reads as "on the road"** (`pt28_probe`). AI
   path 388 runs over the sculpture at y 18 ((-264, 14.9, 22) ->
   (-176.8, 18.2, -19.8) -> (-153.4, 9.8, -32.1)) and path 422 across the
   plaza; `copsight.roadDistance` is flat, so most of the pool (y 5) is
   0-14 m "from a lane": `sightLoseOffRoad` and `sightRangeOffRoad` don't
   apply there (play-test 27's spot (-173.8, -30.5) reads 9 m; the west
   part 16-23 m) (-000016, -000258).
4. **sf 1 star is still the hardest level to escape in a car** (table
   below): 1 star not lost in 139 s once (killed at the 150 s run limit,
   3 cops chasing, median 35 m, -003203), and 39 / 43 / 83 s; 2 stars
   38 / 45 s; 3 stars 38 / 45 s. Cops sit 35-54 m back at 1 star, 61-62 m
   at 2, 57-72 m at 3.
5. **The close-in cop overshoots and drives off for good while you stay
   wanted** (`pt28_foot_dodge to=away`, -004422). The cop came to 5.6 m
   (close-in), the ped turned, the cop shot past to its carrot and was
   re-routed to a target 327 m away; it drove 300-470 m off; unseen 28 s,
   no search ever started, still wanted (the run ended in the bay).
6. **Close-in cops run you over**: play London 1 star, cop 11 m behind, 3
   s of sprinting: hit from behind, health 100 -> 79, knocked down,
   busted (-004932 p28-p30); sf pool health 62 (above); `pt28_foot_dodge
   to=zig` "hit by police #2 at 6.5 m/s; health 74" (-002838).

**Found in play, not scripted.**
- London: a chasing cop stood still 81 m off for 20 s, never came; then
  "The cops are searching" without it moving; standing there nothing
  counted, 40 m away lost in 9 s (-004932 p8-p17).
- `pt28_hide _hold` 1 star: a star added 24 s in while unseen 18 s,
  because a (held) chasing cop was 39 m off (starChaseNear 60 m)
  (-001759): a cop stuck at a park's edge would do the same.
- The man runs 7.0-7.2 m/s, the woman 5.7 m/s (`pt28_foot_dodge`, by
  outfit: -002838, -004422 vs -002649, -004524): 25 % easier chases.
- `play.ps1 goto -220 4` and `goto -264 22` (sf) put the car at z -63 (84
  m off), tipping by a building (-000624 p1-p2). Test tool only.
- On-foot camera behind a close-in cop sits in its light bar (-004932
  p29).

**Escape balance** (`stars_run to=<n>_pin_close`, cops put 25 / 44 m
behind, every escape "lost by sight (car)", 0 lost focus):

| city | 1 star | 2 stars | 3 stars |
|---|---|---|---|
| sf | not lost in 139 s (-003203, killed; 35 m), 39.1 s (-004212; 54 m), 42.9 s (-005350; 48 m), 82.9 s (-005503; 46 m) | 37.6 s (-003454; 61 m), 45.2 s (-004325; 62 m) | 37.5 s (-003603; 72 m), 45.2 s (-005652; 57 m) |
| London | 37.5 s (-003713; 47 m) | 56.3 s (-003827; 63 m) | 103.6 s (-003957; 37 m) |

Play-test 27: sf 1 star 57-104 s, 2 stars 33-35 s, 3 stars 39 s; London
65 / 64 / 109 s. The sf inversion persists (1 star median ~60 s with one
unresolved, 2-3 stars ~40 s); London rises with the stars as it should.

**On foot in the open** (`pt28_foot_dodge`, 1 star, up to 60 s):

| tactic | sf | London |
|---|---|---|
| away | still wanted 60 s (cop shadowed 15-19 m from the plaza above the pool 22 s, -002649); wasted in the bay 40 s (cop lost, -004422) | still wanted 60 s, close-in 33 s, min 4.3 m (-004524) |
| zig (+-70 deg / 2 s) | busted 28.4 s (hit, -002838) | busted 12.7 s (-004705) |
| juke (100 deg at 9 m) | busted 25.2 s at a wall (-002954) | still wanted 60 s, 6 jukes, bust timer max 1.91 (-004758) |
| stop (control) | busted 6.8 s (-003109) | - |

`pt27_foot_open` (fix): ok, shadowed 5 s at most, still wanted after 22 s,
median 15.8 m (-010121; pt27-fixes: busted 2 of 2). Stars:
`pt27_star_unseen` ok, no star 55 s unseen (-005807); `to=seen` ok, 1 -> 2
at 65.2 s with the cops on you (-005930); "Still running" came at 39-41 s
in all three 60 s foot chases (seen).

**Play notes.** On foot it is now a coin flip that mostly depends on where
you are: in streets a cop on you busts you in 3-15 s (usually by running
you over); a sharp turn sometimes sends it 300 m away, after which nothing
ends the chase. Hiding places either get driven into (pool, London park)
or freeze the lose count; the only reliable escape was sf place #11's lot
(lost before arriving, 1-3 stars). Getting out and standing is a bust in
~7 s, as before.

Not tested: 4-5 stars on foot; London squares other than place #7;
stairs and alleys by hand (`pt28_hide` has three places); jobs; cars
tipping on kerbs (not dug into).

## Play-test 27 leftovers (play-fixes-6 branch, 2026-12-19)

Seven items left from play-test 27, each behind a config.lua tunable, each
with a scenario in `ModtownAutotest/playfixes6.lua` (run names below are
`logs\20261220-<time>-<scenario>` in the play-fixes-6 worktree).

1. **Getaway offer kept on line 2** (`carJobOfferKeep` 200 m; jobs.lua
   offerKept; `carJobOfferKeepCycle` 12 s, `carJobOfferKeepOrder` 3 s).
   The nearby offer only held line 2 for 6 s / within 40 m, then the car
   order took it back. Now the offer keeps it while within 200 m, nearer
   than the order's garage and you're not in the ordered model, except 3 s
   of every 12 for the order (not buried; getaway_job's "line 2 takes
   turns" check FAILed with the offer alone, -010519); the order keeps line
   2 when its garage is the nearer. `pf6_offer_line`: ok, offer 35 of 43
   samples (81 %), the order in the rest; garage nearer: order 15 of 15
   (-012051, shot ol_offer "Getaway job 130 m ahead"); control
   `cfg=carJobOfferKeep:false` FAIL, offer 0 of 44 (-012308).
2. **"Turn round" near the contact, bigger start radius**
   (`jobLineNearBack` 40 m, `jobLineNearBackAngle` 100 deg,
   `getawayPickupReach` 13 m; route.lua nearAhead, getaway.lua
   pickupRadius). Within 40 m of a target that lies ahead (within 100 deg
   of your heading) a "Turn round" / "U-turn" guide is dropped and the
   line reads "Getaway job 25 m ahead"; the job starts stopped within 13 m
   of the contact's kerb (was 10). `pf6_contact city=london` (London
   contact -53,414): ok, 35/27/20/15 m: 'Getaway job 35/25/20/15 m ahead',
   started stopped at 11.5 m (-001308); control
   `cfg=jobLineNearBack:false,getawayPickupReach:false` FAIL, 'Turn round -
   getaway job 280-300 m' at all four, not started at 11.5 m (-002810;
   shot ct_27 shows the line).
3. **E just out of reach says so** (`enterHint` 2.5 m, `enterHintText`;
   main.lua enterCar). The reach was kept (`enterReach`); E within
   reach + 2.5 m of a car body with no car to enter shows "Get closer to
   the car". `pf6_enter_hint`: ok, far: the hint, near: in the car
   (-000938); control `cfg=enterHint:false` FAIL, far: nothing (-002122).
4. **E at the pier's end, nose in the water** (`exitWaterSayAgain`,
   `exitWaterSayAfter` 0.3 s; main.lua). The exit spots at the lip are wet
   (ground -1.63 under water level -1.90 + margin), so there's no dry
   ground to let you out on; the refusal "No dry ground to get out on" was
   posted, then covered by the game's "Sleep with the fishes!" that comes
   with the dip. Now it's posted again once if the car dips within 3 s of
   the refusal. `pf6_pier_e to=1.0,9`: the message on screen after the dip
   (shot pe_e1, -001720). **No discriminating control**: the play case
   needs E under 3 m/s as the nose tips (over 3 m/s E is refused for speed,
   silently, as anywhere); rolled at 2.5-5 m/s the tip comes at 3.3-3.5 m/s
   (-003434, -003543, -003937, -004152: fix and control alike, refused for
   speed), braked it stops short of the end (-004303, -004644, -004736).
5. **Short destination label on the stars line** (`jobLineShortLabel`,
   `jobLineShortLabels`; route.lua place). With 26 chars left, the
   candidates now try "Keep right - drop 1570 m" (drop, contact, fare,
   cargo) before dropping the label. `pf6_wanted_label`: ok, "WANTED
   **---  Keep right - drop 1570 m" (shot wl_line, -000955); control
   `cfg=jobLineShortLabel:false` FAIL, 'Keep right 260 m - 1570 m'
   (-002400).
6. **Line 2 put back during the exit shot** (`waterHudInShot`; main.lua).
   The water-HUD watch (world.updateCar) didn't run while the get-out
   camera shot played, so E at the water reset left line 2 mid-screen
   until the shot ended plus `waterHudFixDelay`. Now it runs in the shot
   too. `pf6_water_hud` (waterHudMsgTime 8 s in the scenario: in play the
   car dipped again and again, restarting that wait): ok, fix 1.00 s after
   the reset (-003043, shot wh_2 line at the bottom); control
   `cfg=waterHudInShot:false` FAIL, 1.90 s (-003138, shot wh_2 line
   mid-screen).
7. **No busts while the car hangs over the water** (`bustWaterPause`,
   `bustWaterTiltCos` 0.94, `bustWaterAbove` 1.0 m; wanted.lua,
   world.lua carOverWater). In the car, the bust timer is held at 0 while
   the car is in the water, or over a water room and either within 1 m of
   the water level or tipped more than ~20 deg; like the reset grace
   (0.3.7). Perched level on the lip (can drive back) busts still count.
   `pf6_pier_bust`: ok, the game's reset 4.8 s after the tip, bust timer
   0.00 (-003652, shot pb_hang); control `cfg=bustWaterPause:false` FAIL,
   BUSTED 2.0 s after the tip, timer 1.18 s (-003809).

**Difficulty.** Only item 7 touches the chase: a car hanging off a pier
can't be busted until the game resets it (~5 s here). It isn't capped: a
car that floats over water without the game resetting it would be a safe
spot; not seen (every over-water car here was reset within 5 s), worth
watching in play.

Regression (all with the fixes): smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
wanted_escape, wanted_many city=london, taxi_fare, delivery_job, car_job,
hot_order, water_reset, cf_water_grace, cp_pier_ledge, pf5_exit_water,
pf5_water_hud, cf_wanted_line, pt27_pick_dist, wanted_busted city=london
PASS with no RESULT FAIL (-004917 ... -011643); getaway_job FAILed there
(the offer alone on line 2, above) and PASSed after the 3-of-12 s share
(-011853), car_job again PASS (-012441). No mod Lua errors in any mm2.log
(only the hook's CoreMods menuLabel.lua line, as before). Hook dinput.dll
md5 44ac29710480175ab85f8c925c9f1067.

## Foot chase 2 (foot-chase-2 branch, 2026-12-20)

Play-test 28's chase bugs, each behind a `config.lua` tunable (false / nil /
0: the old way). Hook as installed in the test bed (dinput.dll md5
44ac29710480175ab85f8c925c9f1067). Logs in the foot-chase-2 worktree.
`pt28_foot_dodge` now counts hits from the ped's health (`HIT` lines,
`hits N` in its RESULT): `mm2.log` is cut short when the game quits and
its "hit by police" lines were missing (a screenshot showed Health 79 with
no such line; docs/lua-api-notes.md).

1. **The off-road lose count keeps running after the search started**
   (`sightLoseOffRoadAlways`; copsight.lua). It needed `not searched`, and
   a far cop "giving up" on the last known position set `searched`.
   `pt28_hide to=1_park_hold city=london`: lost 20.9 s after last seen
   (design 20 s), `searched` set at 20 s and the count went on (-011237);
   `3_park_hold` lost 9.5 s after arriving (-012538); longest freeze 0 s
   in every pt28_hide run. Before: frozen 39 / 62 s, still wanted
   (playtest-28 -001759, -001941). The controls
   `cfg=sightLoseOffRoadAlways:false` here (-014617, -020002, -020038)
   arrived unseen, so the normal search rule lost them (4-5 s after
   arriving): the frozen case needs a cop seeing you arrive and then
   giving up, which these runs didn't hit.
2. **Cops kept at the road's edge** (`copFootKeepToRoad` 15 m,
   `copFootRoadEdge` 4 m; wanted.lua `roadEdge`). Farther than 15 m from
   a lane, a cop that sees you (or is sent to where they last saw you) is
   sent to a point 4 m off the road nearest you on its own side (the road
   nearest you alone was across London's park: the cop drove through it,
   past you); closing in needs you within `copFootCloseInRoad` (15 m) of a
   lane (no more shadow gate), and its carrot is kept within 15 m of one.
   A cop that is itself off the road holds where it is (one that cut
   across the sf pool to a search point was sent to the far edge and
   passed 2.3 m from you). London park (place #7, 40 m in): 1-3 stars lost
   8 of 8, busted 0 (-011237, -012538 _hold; -012942, -013021, -013100,
   -014215, -014253, -020113;
   one earlier run with `nearestRoad` capped at 40 m had no road point and
   busted, -012359, fixed). Before: busted on the way in 3 of 6, in the
   park after 35 s once. sf pool: see 3.
3. **Height-aware road distance** (`roadDistanceLevel` 6 m;
   copsight.roadDistance). Lanes more than 6 m above or below don't count.
   `pt28_probe`: the pool (y 5) reads 22-40 m from a lane (was 0-14 m under
   path 388 at y 18, -011202; control `roadDistanceLevel:false` -014740).
   The sf pool is still not a sure hiding place: its rim is 7 m from the
   plaza's lane and cops park there and see the spot 24-30 m off, and
   searching cops drive path 388 along the rim (y 8-10) and roll down into
   the edge. Pool runs: 3 stars lost 2 of 2 (-012003, -014130), 2 stars
   seen from the rim for 60 s, not busted, 3 of 3 (-011716, -013138,
   -013955), 1 star seen 50 s not busted (-013310, -024100), busted once by
   a searching cop off path 388 (-013854). Before: 2 / 3 stars busted 1.9 /
   2.5 s after arriving, the cop in the pool.
4. **Every chasing cop far off: the count runs** (`sightLoseFar` 100 m,
   just past `sightRange`). On foot, unseen, with no chasing cop within
   100 m, the lose count runs at the full rate, search or not. sf `away`:
   LOST 29.8 s / 24.9 s (-012619, -020828), BUSTED 58.8 s (-023941), still
   wanted 60 s with the cop near (-014336); control `sightLoseFar:false`
   lost 45.3 s (-014750). Before: still wanted 60 s, and 40 s with the cop
   300-470 m off and no search (-004422). (150 m first: a cop left 93-145 m
   off for 30 s, still wanted, -011521.)
5. **Close-in cops pull up beside you** (`copFootCloseInSide` 3 m,
   `copFootCloseInAlong`). Aimed 3 m beside you (the side you're moving
   away from when you swerve across its line, else the side it's on) and
   capped at your speed away from it, not your whole speed. `zig` sf: lost
   36.4 s 0 hits (-020536), busted 58.1 s, 1 hit at 57 s (-12, -020633),
   busted 10.7 s (Health 79 in the screenshot; before the swerve-side
   rule, -014457); control `copFootCloseInSide:0,copFootCloseInAlong:false`
   busted 6.4 s with a hit (-22, -021122), still wanted 60 s 0 hits
   (-021149). `juke` sf busted 11.4 / 15.2 s, 0 hits (-013649, -020752).
   London `away` busted 11.9 / 33.0 s, 0 hits (-012709, -020913); control
   still wanted 60 s (-021311). Hits are rarer, not gone.
6. **sf 1 star no harder than 2 in a car** (cityTuning sf `alertRange` {400,
   400, 550, 700, 850}: 1 star was 250 m). Why: 3 chase slots
   (MaximumCopsLimit) but only 2 cops within 250 m, so the free slot went
   to a cop the game's own pursuit picked up as you sped past it, right on
   you (n2 -> n3 at 18 s, 3-23 m off; one head-on). At 2 stars a far cop
   behind fills it at the start. Not recruiting cops ahead of your car
   (tried, cones 60 / 100 / 180 deg) changed nothing: that cop isn't ours.
   London unchanged.

**Car escape** (`stars_run to=<n>_pin_close`, lost by sight every run):

| | before (playtest-28 + this branch without 6) | after |
|---|---|---|
| sf 1 star | 39, 43, 83, 139+ (killed); here 42, 43, 44, 44, 45, 45, 54, 60, 67, 68, 150+ (killed); cops 46-57 m | 30.8, 31.0, 31.5, 33.7 s; cops 55-59 m |
| sf 2 stars | 38, 45 | 28.8, 32.5, 34.8 s (57-60 m) |
| London 1 star | 37.5 | 37.4, 37.4, 37.6 s (47-48 m) |

**On foot, 1 star** (`pt28_foot_dodge`, up to 60 s; before = play-test 28):

| tactic | before | after |
|---|---|---|
| sf away | still wanted 60 s; wasted in the bay 40 s, cop 300-470 m off | lost 24.9, 29.8 s; busted 58.8 s; still wanted 60 s |
| sf zig | busted 28.4 s (hit, health 74) | lost 36.4 s; busted 58.1 s (1 hit, -12), 10.7 s (hit) |
| sf juke | busted 25.2 s | busted 11.4, 15.2 s (0 hits) |
| London away | still wanted 60 s | busted 11.9, 33.0 s (0 hits) |
| London zig | busted 12.7 s | lost 27.9 s; still wanted 60 s (0 hits) |
| pt27_foot_open | still wanted 22 s (pt27-fixes: busted 2 of 2) | busted 9.9 s; still wanted 22-28 s 5 of 6 (bust timer up to 1.96) |

**Hiding** (`pt28_hide`): London park 1-3 stars lost 8 of 8, 3-25 s after
arriving, none busted (before: 3 of 6 busted on the way in, frozen counts);
sf pool see 3.

**Difficulty.** Easier: hiding off the road (cops wait at the edge, the
count can't freeze, cops far off let you go after 10 s x escapeScale
unseen), sf 1 star in a car (~31 s, as 2 stars; was 39-150+ s). Harder or
the same: near roads in the open a cop still busts a ped who runs straight
or jukes in 10-35 s; zig-zagging got slightly better odds (no hit to end
it). sf on foot at 1 star gets a third far cop too (400 m alert range).
London car chases unchanged.

Regression (with the fixes): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london, foot_bust, foot_escape, foot_alongside,
respawn_busted, wanted_busted city=london, stars_run (4 stars lost 78.4
s), stars_unseen, pt27_star_unseen, pt27_foot_open, pt26_wall_spin,
cf_wanted_line PASS (-022020 ... -023232; foot_bust, foot_escape,
foot_alongside, wanted_busted, wanted_escape, stars_unseen,
pt27_star_unseen again after 6: -023647 ... -024238), no RESULT FAIL.
foot_hide (flaky) FAIL both ways: still wanted 100 s, the cop holding on
the waterfront lot and seeing you (-022433); control
`copFootKeepToRoad:false` busted 36.8 s after reaching it (-022626). No Lua
errors from the mod in any mm2.log.

Open: the sf pool (path 388 and the rim's view); hits when you swerve
into a close-in cop; foot_hide's lot is in view of a cop on the lot.

**Master regression after the merges (2026-12-20).** 35 runs on master
a1a0302, DLL 44ac2971 every run: all pass except `hot_order` (E got a parked
`vpbug` near the test car; 3 of 3 ok on rerun, a test flake) and `pf6_contact`
city=london, which failed 3 of 4 on master: 35 m from the contact ahead the
line read "Left now - getaway job 270 m", a turn word other than "Turn round".
Fix: `jobLineNearDetour` 60 m: near the target and ahead, any turn whose way
is more than 60 m longer than the straight line is dropped too. 4 of 4 ok
(logs\20261220-030852 to -031009); control `cfg=jobLineNearDetour:false` 1 of
2 FAIL (-031034). getaway_job, taxi_fare, pt27_pick_dist, car_job,
delivery_job, pf6_wanted_label PASS after it (-031125 to -031643).

## Play-test 29 (playtest-29 branch, 2026-12-20)

0.3.9 (master 3f89c5b), hook md5 44ac2971... as installed. Hand play with
`play.ps1` in the playtest-29 worktree: `logs\20261220-122317-play` sf
(getaway, taxi fare), `logs\20261220-130156-play` London (cargo, car order,
getaway). Scenario `pt29_ghost` in `playtest29.lua`. No mod code changed.

**Bugs, most severe first.**
1. **sf: invisible "ghost" traffic cars that knock the ped down.** Some
   AIMAP ambients stand still with `Instance.Flags ~= 0` and a stale
   `amb.Speed`; the game doesn't draw or move them, but `checkCarHits`
   (forEachCarNear + reactions.speedOf) counts them as a car doing that
   speed. Play (sf, -122317): on the Embarcadero near (-506, -774) a
   va_eurovan_f (#262) sat at 3.9 m/s from p47 to p100 with nothing drawn
   (p59, p61-p63); standing there, "hit by traffic #262 at 3.9 m/s" twice
   (health 85, then 69); my car reversed through the spot (p74) with no
   contact. `pt29_ghost to=100_bust25` (busted at 25 s, the ped then put
   4 m beside the nearest frozen car and walked into it with real UP):
   RESULT FAIL, knocked down by #298 'vpdb7_amb' that hadn't moved for
   100 s, nothing in the shot (-125626, g_stale / g_after). With the
   player's car parked 15 m behind it for 6 s first (`_car`): still frozen
   (moved 0.0 m), not drawn (g_car), still hits (FAIL, -131654). E beside
   it does nothing (`_jack`, ok, -131950). In sf 23 cars 466-770 m away
   were frozen from the first scan; London `city=london` had none in 100 s
   (ok, -132216); sf without a bust (250 m radius) none (ok, -125053).
   Running 60 s after a bust met none (ok, -125927). The siren-yield link
   (#262 had yielded to cop0 just before) is not shown: #298 never
   yielded. A fix probably needs a liveness test better than Flags (e.g.
   no hit from a car whose position hasn't changed while its Speed says
   it moves).
2. **Taxi drop-off: "Turn round - drop-off 20/25/30/35 m" with the spot
   13-16 m beside / behind the car**, then "Drop-off 15 m left" and "Left
   now - drop-off 15 m" (sf, -122317 p220-p235). The near-contact fix
   (jobLineNearDetour) covers targets ahead within 40 m only. The fare
   paid ($607, p240).
3. **Car order "saloon" vs traffic "sedan".** London ordered a saloon
   (va_euro_l); a va_sedans_s looks like one and the line read "Saloon:
   turn round - mall 430 m" while I drove it; nothing says it's the wrong
   car until "Wrong car" at the garage (-130156, line 373, p54-p57). A
   "(not this one)" on line 2 in a wrong car, or "sedan" renamed, would
   help.
4. **Respray hint shown when it can't work**: "N: respray $750, one star
   less" with $0 and a chasing cop 8-10 m away (sf p29; London p84, log
   "respray hint (unseen 0.0 s)"); N then "Not with the cops this close"
   (p85) and the bust's "BUSTED!" waited 1.3 s behind it. shop.lua `hint`
   checks neither cash nor cops.
5. Minor: line 2 drawn mid-screen 2-3 s after a water reset (sf p13-p14);
   the getaway offer and the car order alternate on line 2 even while
   driving the ordered model (London p54-p57; offerKept handles only the
   exact model); the game's own pursuit shows a cop "chasing" at 0 stars
   (sf p3, p181).

**Worked as intended.** Getaway offer keeps line 2 ("Getaway job 150 m
ahead"), contact distances right ("40 m ahead right" at 41 m, "stop here"
at 8 m), short stars label "***--  Keep left - drop 1670 m" (sf p23);
"Get closer to the car" at 5.3 m (p40); cargo pick-up, "Loading cargo...",
"100%" then "Fragile 57%", "Cargo smashed! Delivery failed" at 35 %
damage (London p23-p32, a crash into Parliament); getaway start with 3
stars, "Lose the cops, then the drop-off" (p74). `save_progress
to=write` / `to=read` and `garage_shop` all RESULT ok on 0.3.9
(-131159, -131335, -131454).

**Not tested by hand**: a delivery to its drop-off (smashed), an order
delivered (wrong car) or a hot order, the getaway drop-off (busted), the
pier hang no-bust, the shop by hand (scenario only), quit-and-relaunch by
hand (scenario only), 10 min free roam per city (about 25 min of mixed
play in sf, 12 in London). Cars tipping: a taxi on its side against a
building at (-839, 24, -470), carUp 0.35 (sf p159-p161), drove off.

## Play-test 29 fixes (play-fixes-7 branch, 2026-12-20)

The five play-test 29 bugs, each behind a config.lua tunable, each with a
scenario (`playfixes7.lua`, and `pt29_ghost` in `playtest29.lua`) that
FAILs with the tunable off. Hook md5 44ac2971... (unchanged). Run names are
`logs\20261220-<time>-<scenario>` in the play-fixes-7 worktree.

1. **Ghost traffic hits** (`trafficGhostSkip`; reactions.lua `R.live`).
   `pt29_ghost` now logs what the game knows of each frozen car: all 23
   (sf) were filed under **room 0** (`Instance.CurrentRoom == 0`), State
   0, not InAccident, with a road, a lane, Flags 0x2D8 and their last
   Speed / CurSpeed (3-4 m/s); every moving car was in the room
   `Level:FindRoomId` gives at its spot (-132936). Room 0 is the game's
   "not in the world" (the peds' free list is filed there too). Cars in
   room 0 are now left out of forEachCarNear (getting hit, solid cars,
   the cop-hit scan through it), the E/carjack candidates, the carjack's
   crossing check, the order census (modelsInTraffic, models seen near
   you) and the shop's kerb-spot check. `pt29_ghost to=100_bust25`: ok, 0
   hits walking into the frozen vpdb7_amb, nothing drawn (-134229,
   g_after); control `cfg=trafficGhostSkip:false` FAIL, knocked down "by"
   #298 (-135232). Controls kept: `_jack` ok (E beside it does nothing,
   -135521), `_run60` ok (0 hits in 60 s, -135804), London ok (no frozen
   car, -140044). Not changed: wanted.lua's crash-witness scan (the car
   that jolted yours) and siren.lua's yield loops still take every car
   with Flags set (wanted.lua is foot-chase-3's; a ghost there can only be
   blamed for a jolt within 12 m, or asked to pull over).
2. **Drop-off beside / behind** (`jobLineNearSide` 40 m; route.lua
   nearAhead). Within 40 m straight a "Turn round" / U-turn / long-detour
   way yields to the straight distance and side whatever the target's
   side (before: only within 100 deg of ahead). `pf7_drop_side` (the
   play's 7 car spots by the sf drop-off, the order's garage moved there
   for the real HUD line): ok, 'Drop-off 15 m left', '15 m behind left',
   '30 m behind left', '15 m ahead left' (-133730, ds_1 'Van: drop 15 m
   behind left'); control `cfg=jobLineNearSide:false` FAIL, 'Turn round -
   drop-off 15/25/40/20/25/30/30 m' at all 7, as in play (-134739).
3. **Is this the ordered car?** (`carJobCarNote` 4 s; jobs.lua carNote;
   labels va_sedans_s "US sedan", va_euro_l "Euro saloon", aLabel says
   "a Euro saloon" / "a US sedan"). Getting into a car with an order open
   (a new car, or the same one again: main.lua counts exits), line 2 says
   for 4 s "Not the Euro saloon they want" or "Right car: to the parkside
   garage"; the car you sit in when the order is posted gets no note.
   `pf7_order_car city=london` (order va_euro_l, a va_sedans_s carjacked
   with real keys, then the order re-posted for it, out and back in with
   real E): ok both (-134531, oc_wrong shows the note); control
   `cfg=carJobCarNote:false` FAIL (-134635).
4. **Respray hint / BUSTED behind the refusal** (`shopResprayHintCheck`,
   `hudRefuseCut`; shop.lua hint, hudline.lua cutStale). No "N: respray"
   hint without the cash or with a chasing cop within shopCopRange (both
   looked at again every 0.5 s, so it comes once they're not so; the
   "They saw you: wait" check is left to N, it's a wait). A refusal posted
   with `hudline.when` that is up when its reason goes gives the line to
   a message waiting. `pf7_respray` (sf docks, 2 stars, a chasing cop
   held 150 m or 9 m off): $0 no hint, cop near no hint, cash and cop far
   the hint, N with the cop near refused then busted: "BUSTED!" at 0.00 s
   (-134850, rs_bust); control
   `cfg=shopResprayHintCheck:false,hudRefuseCut:false` FAIL: hints at $0
   and with the cop near, BUSTED 1.11 s late (-135010).
5. **Line 2 mid-screen after a water reset** (`waterResetAtSpot` 3 m,
   `waterResetSpotJump` 5 m; world.lua updateCar). The remaining path: the
   mod's own reset spot (the kerb nearest where the car went in) can be
   closer than `waterResetJump` (40 m): on the sf Embarcadero it was 26 m
   (play mm2.log: dips at (-289, -776), then the car at the kerb
   (-283.7, -749.8) with no "game reset the car" line), so the fix after
   the reset never ran and only the dip's own 4 s wait put the lines
   back. A jump of 5 m+ in a frame onto the reset spot now counts as the
   reset. `pf7_water_short` (the car put in the shallows there): ok, the
   HUD fix 1.00 s after the reset (-134107); control
   `cfg=waterResetAtSpot:false` FAIL, no fix within 4 s (-135127). In
   both runs the game's message didn't move the lines this time (shots
   wr_1-5 show line 2 at the bottom), so the shots don't tell fix from
   control; the log does.

Chase difficulty: nothing here changes cops, busts or escapes. The ghost
fix removes undrawn cars from the hit and solid-car checks (fewer
phantom knock-downs on foot in sf after a bust: on-foot chases there get
slightly easier, as they should). The refusal cut only shortens messages.

Regression: all PASS, no RESULT FAIL (-140320 .. -143624): smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit (still knocked down, health
100 -> 36), onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london, traffic_hit, taxi_fare (22 ok), getaway_job (17
ok), delivery_job (22 ok), car_job (10 ok), hot_order (6 ok), garage_shop
(20 ok), shop_fixes (9 ok), water_reset (5 ok), pf6_water_hud (fix 1.00
s), pf6_contact city=london (x4, -143250, -143829,
-143930, -144045: line and stop ok each), pt27_pick_dist, wanted_busted
city=london.
## Foot chase 3 (foot-chase-3 branch, 2026-12-20)

The on-foot chase made to resolve: a cop that keeps pace busts you, hiding
places work at every star, hiding is never over in a few seconds, fewer
hits from close-in cops. Every change behind a `config.lua` tunable (false
/ nil / 0: the old way). Hook as installed in the test bed (dinput.dll md5
44ac29710480175ab85f8c925c9f1067). Logs in the foot-chase-3 worktree
(`logs\20261220-*`). Control runs: the new flags off in the same session.
`pt27_foot_open` now logs your speed, the cop's position and close-in frames;
`pt28_foot_dodge` HIT lines say who hit you (cop or traffic) and, for a cop,
its speed, cap and your speed towards it.

1. **A cop keeping pace beside you completes the bust** (wanted.lua).
   `bustFootDecay` 0.35: on foot, while a chasing cop that sees you is
   within `bustFootDecayNear` 15 m, the timer runs down at 0.35/s, not
   1/s (it reached 1.96 of 2.0 and was gone in 2 s when the cop slipped to
   8 m). `bustDistanceFootAlong` 9 m / `bustFootAlongRate` 0.45: a
   close-in cop (copFootCloseIn, steered beside you) counts out to 9 m, at
   0.45/s (its centre sits 5-8 m off; a sprinting man with it beside him
   6 s got to 1.25 of 2.0). foot_alongside still holds: 3.5 s with a cop 4
   m beside you while you sprint reaches 1.50 of 2.0, then busted 0.6 s
   after you stop (-154246). Breaking away (past 15 m, or out of sight)
   still clears the timer at 1/s.
2. **The sf sculpture pool hides you like London's park** (copsight.lua,
   wanted.lua). Five rules, all needed (each found by a run that failed
   without it):
   - `sightRangeDeep` 20 m when you're `sightDeepOffRoad` 28 m or more
     from a lane (the pool's west end reads 31-40 m): cops waiting at the
     plaza's edge saw you there from 24-30 m for a minute (25 m first: a cop
     at the edge 24 m off still saw it, -145254).
   - `sightSearchLevel`: no search points on lanes more than
     roadDistanceLevel (6 m) above or below the last known position (path
     388 over the sculpture). `sightSearchRoadOnly`: no search point that
     didn't snap to a lane (with no lane within 40 m the random point itself
     was searched: in London's park a cop drove across the grass to one 20 m
     from you, then another busted you, -143955). `sightSearchAvoidDeep`:
     no search point (nor road's-edge point, wanted.lua roadEdge) whose
     straight line from the cop crosses a place 28 m+ from a lane (the
     route's last leg runs straight; cops crossing the rim dropped into the
     pool, -150622).
   - `roadPointLevel` 8 m: `copsight.nearestRoad` (re-routes, the road's
     edge by you, search points) skips lane points more than 8 m above or
     below the point they're for. The height counted x3 already, but the
     raised road west of the pool (y 15, 21 m off) was still "nearest" a ped
     in it (y 5); cops sent there crossed the pool and got stuck in the basin
     11-13 m from you, seeing you for 40-70 s (-150917, -151307).
   - `copFootOffRoadBack` 15 m: a cop that is itself off the road (farther
     than copFootKeepToRoad) goes back to the road point nearest a point 15 m
     beyond it, away from you, instead of holding where it is (one that
     followed you up the slope sat in the pool 11 m off for a minute,
     -145254).
   - `starHiddenDeep`: unseen and 28 m+ from a lane, a cop parked within
     starChaseNear (60 m) doesn't count towards "Still running" (pool 2
     stars: a cop waiting 25 m off at the edge added a third star, -151745).
   An AI car that drops into the pool basin can't get out
   (docs/lua-api-notes.md, corrected).
3. **Arriving at a hiding place doesn't lose them at once**
   (`sightLoseMinUnseen` 20 s x escapeScale = 20 / 25 / 30 s at 1-3 stars;
   wanted.lua). On foot "lost" also needs that long unseen in all. London's
   park was lost 0.9 / 5.5 s after arriving (control
   `cfg=sightLoseMinUnseen:0`, -140332, -140432; foot-chase-2 3-5 s): you
   arrive ~10-12 s unseen and the search had started on the way.
4. **Close-in cops brake for you** (`copFootCloseInBrake` 10 m,
   `copFootCloseInBrakeTowards` 1.5 m/s, `copFootCloseInBrakeNear` 4 m;
   wanted.lua). Within 10 m of a ped running at it (over 1.5 m/s towards
   it), or within 4 m whatever he does, a close-in cop gets cap 0 (full
   brake). Control: a cop at 3.3 m/s, capped 2.5, bumped a ped moving away
   at 2.2 m/s, -14 (-133753). Cop hits after it: 0 in 15 `pt28_foot_dodge`
   runs (controls 1 in 9; foot-chase-2 2 in 9). Hits by traffic remain
   (running across the Embarcadero: -68, -74).

Tried and dropped: keeping a close-in cop on you out to 20 m from a lane
(its carrot too) once it had closed in: it followed peds up the pool's
slope and sat on the rim or in the pool, seeing you (-143854, -144154,
-144413).

**Difficulty** (1 star unless noted; times from the start of the run or
from reaching the hiding spot):

| | before (0.3.9, foot-chase-2 runs + controls here) | after |
|---|---|---|
| sf plaza straight run (`pt27_foot_open`) | busted 1 of 6 (9.9 s; others still wanted at 22-28 s, timer up to 1.96); controls here 2 of 8 (12.7, 12.7 s) | busted 3 of 9 (14.7, 15.7, 19.3 s); with a cop alongside (min < 7 m) 3 of 4 |
| sf zig | lost 36.4; busted 58.1 (hit -12), 10.7 (hit); controls here lost 28.2, busted 44.5 | still wanted 60 s; busted 11.8 s (0 cop hits); earlier variants busted 11.1, 40.6, 44.2, lost 32.3, 44.3 |
| sf juke | busted 11.4, 15.2; control here busted 25.5 (cop hit -14) | lost 30.0; busted 9.6; earlier lost 57.7, still wanted 60 x2 |
| sf away | lost 24.9, 29.8; busted 58.8; still wanted 60; control here lost 33.0 | lost 30.0, 58.9; earlier 37.2, 44.1, busted 28.8 |
| London zig | lost 27.9; still wanted 60; control here busted 9.2 | busted 23.3; earlier 12.2, 15.7, 7.4 (pinned on the bridge rail) |
| London juke | still wanted 60; control here lost 41.2 | lost 30.0, 30.1; earlier 30.0, busted 6.6 (pinned) |
| London away | busted 11.9, 33.0; control here lost 43.0, busted 20.4 | busted 22.6, 17.0; earlier 19.6, lost 44.5 |
| sf pool 1 star | seen from the edge 50 s x2 (still wanted), busted 4.0; control here still wanted 50 s (seen, 1 -> 2 stars) | lost 18.9, 48.3 (seen 4.8 s, lost 25.9 s after) s |
| sf pool 2 stars | seen 60 s x3, busted 4.1; control here 22.4 | lost 23.2, 23.3, 25.2, 25.2 s; still wanted 60 s once (a third star from a cop waiting at the edge: starHiddenDeep, added after) |
| sf pool 3 stars | lost 12.3, 13.7 | lost 28.5, 28.5, 29.1, 29.2 s |
| London park 1 / 2 / 3 stars | 3-5 / 8.5 / 8.9-9.5 s; controls here 0.9 / 5.5 s | 8.0-11.0 (6 runs) / 13.1-16.1 (3) / 18.1-21.0 (4) s |
| busted in a hiding place | pool 3 of 9 (foot-chase-2) | 0 of 16 with the final rules (pool 11, park 4, lot 1) |

Easier: the sf pool at every star (lost in about the design 20 / 25 / 30
s, never busted there). Harder: hiding is never over in under ~8 s (London
park 1 star 8-11 s after arriving, 2-3 stars 13-21 s); a cop that gets
alongside you in the open now busts you (3 of 4 on the plaza, London 17-23
s). Still noisy: on the sf plaza most runs end with no cop near you
(traffic, or the cop's route round the plaza): 6 of 9 still wanted, as in
the controls. The woman runs 5.7 m/s, the man 7.2 (unchanged).

Regression (final code): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london, foot_bust, foot_escape, foot_alongside,
respawn_busted, wanted_busted city=london, stars_run (4 stars lost 44.0
s), stars_unseen, pt27_star_unseen, pt26_wall_spin, cf_wanted_line,
pf6_pier_bust PASS, no RESULT FAIL (-154246, -154937 ... -155746). No Lua
errors from the mod in mm2.log (only the hook's own menuLabel.lua one and
the global-variable warnings every run has).

## Play-test 30 (playtest-30 branch, 2026-12-20)

0.3.10 (master 8fa0c19), hook md5 44ac29710480175ab85f8c925c9f1067 (as
installed in the test bed). Hand play with `play.ps1` in the playtest-30
worktree: `logs\20261220-171318-play` (sf, on foot and car chases),
`logs\20261220-173304-play` (London, car chase, park hide, stand-off),
`logs\20261220-174607-play` (sf, Ferry apron runs, respray hint),
`logs\20261220-175532-play` (sf, taxi fare in a cab). Scenarios
`pt30_rechase`, `pt30_stand_off`, `pt30_open_blind` in `playtest30.lua`.
No mod code changed.

**Bugs, most severe first.**
1. **On foot far from your parked car, cops never come and the stars
   never go (standing still).** sf p10-p27: 2 stars on the Ferry plaza
   with the car 890 m away: "0 chasing" for 60 s+ with cops 100-220 m
   off; back by the car 50 m away still none (the copsight target was
   600 m off); in the car a cop was recruited at once; then 3 stars on
   foot again none, and `cop #10 sent as backup ... 534 m off` every
   second. `copsight.lost` holds the count while you stand still with no
   chaser (it waits for the dispatch), so the stars stayed until I walked.
   `pt30_rechase to=nobust_far` (sf, ped put 686 m from the car, 1 star,
   still 40 s): RESULT FAIL, "a cop in pursuit 0.0 s in all, the nearest
   came to 269 m", while wantedStats accepted rose 1 a second (accepted,
   dropped the next frame); `_2` (2 stars) the same FAIL (-172802,
   -173000). Control `to=nobust_far_withcar_2` (the car moved 15 m from
   the ped, same cops): ok, cop #8 chased from 269 m and busted at 17.5 s
   (-173109). After a bust nothing stale: `to=bust` ok (cops came, bust
   18.6 s, -172501), `to=nobust` ok (-172605). London `to=nobust_far_2`
   (669 m from the car): ok, busted 18 s (-173145), but London
   `to=nobust_far` (1 star: ChaseRange widened only to max(250, 350,
   397)): FAIL, cop #4 "dispatched ... from 297 m" 36 times in 37 s,
   never in pursuit (-180034). The cop's widened ChaseRange vs the car
   decides. Likely cause: sendCop's ChaseVehicle registers the cop on
   `Player.Car`; a new chaser gets no SetChaseTarget until the next pass
   (it isn't in this frame's `chasers`), and the hook/game drops it when
   the car (or a far copsight target) is beyond its widened ChaseRange
   (max(250, alertRange+100, d+100)). Measures should be on the ped.
2. **Standing in plain view just off the road is never a bust**
   (London p44-p52). 3 stars on the grass by Parliament (421, 575), 16 m
   from a lane: two cops pulled up on the road 19 and 24 m off, "sight
   seen" for 52 s, bust timer 0.00, no cop came closer (copsight: cop
   "stuck 22 m from its target ... re-routed to the road nearby point").
   `pt30_stand_off city=london`: RESULT FAIL "seen with a chasing cop
   within 30 m for 52.2 s (nearest 21 m), never busted (bust timer max
   0.00), still 3 star(s)" (-174046); `to=1`: FAIL, 52.1 s, 1 -> 2 stars
   ("Still running") but no bust (-174417). Control `to=3_road` (on the
   pavement, 0 m from a lane): ok, busted 11.2 s (-174303). A stalemate
   the player can sit in for ever; GTA cops would get out and walk.
3. **The deep-off-road sight range blinds cops on open paving**
   (sf p40-p43). Running from a cop 7 m off east along the open apron
   north of the Ferry Building: "copsight: out of sight at -31, -70 (28 m
   off the road, sight range 20 m): cop #1 24 m off, out of range (20 m)"
   with flat paving between (p41 "Out of sight"); the cop searched
   elsewhere and stars went 20 s later without a corner. sightRangeDeep
   (foot-chase-3, made for the sculpture pool) applies to any ground 28 m+
   from a lane, and cars drive on that apron. `pt30_open_blind` (ped at
   (-31, -70), the chasing cop held 24 m off facing you): RESULT FAIL
   "line of sight clear 10 of 10 s, unseen 10 of 10 s" (-175402, ob_view
   shows the cop's lights straight ahead); control `to=16` ok, seen 9 of
   9 s (-175445).
4. **Reversing to a missed taxi fare, a patrol car drove into the back of
   the cab: 2 stars ("Rammed a cop!") and busted ~3 s later** (sf
   -175532 p5-p7): "crash into cop #0: 8.0 m/s towards it (closing 23.0)"
   at 0 stars; the cop was doing ~15 m/s into me. cop_ram counts your
   speed towards the cop only. Seen once, no scenario.
5. **A chasing cop shoves your parked car** (sf -171318 p5-p7): out of the
   car with cop #9 coming up behind, the car (vpbullet) moved 24 m down
   the hill at up to 7 m/s, tyres smoking ("siren: cop9 steering round
   traffic #261 ... your car 0.00 m off", "new damage" x5). Seen once.
6. Minor: pay-off hint "B: pay off the cops ($1000/$1500)" with $0 (sf
   p61, London p6; by design per payoff.lua, but the respray hint is now
   hidden without cash: inconsistent); line 2 gives garage directions for
   the order in a car that isn't it ("Box truck: right in 60 m - mall 980
   m" in the Mustang, London p26; "Van: downtown 30 m ahead" in the cab
   after a fare, sf -175532 p27) though the 4 s note on getting in says
   "Not the box truck they want" (London p25, works); BUSTED camera inside
   the cop car's bodywork (sf -171318 p7); a stopped ped once couldn't
   walk west for ~10 s (sf -171318 p39-p43, between two stopped cars,
   turning worked, then it walked off: not repeated).

**Worked as intended.** Bust alongside on foot (sf straight run from a cop
6 m behind: busted in ~3 s, p6-p7); London park hide 2 stars lost 25 s
after going unseen (p30-p41, "You lost the cops" with the order on line
2); sf 1 star behind the Ferry Building lost after 20 s unseen; car chase
2 stars London lost by distance, out and running, lost 30 s unseen; car
pinned against a wall at 3 stars busted (London p9-p10, fair); respray:
no hint at $0 ("no respray hint: $0"), hint with $2000 and cops 140 m off,
N with a cop 10 m off refused then "BUSTED!" with the refusal cut after
0.5 s (sf -174607 p61-p66); car-order note "Not the US sedan / box truck /
van they want" on getting in; taxi fare pick-up and drop-off, "Fare paid
$705" (sf -175532 p27). No Lua errors from the mod in any mm2.log.

**Difficulty.** sf on foot 1 star: standing still is a bust in 3-6 s;
running 10 s away past a building is a loss 20 s later (easy once the cop
is 20+ m off, item 3). sf 2-3 stars on foot: not finished by hand (item 1
and quick busts by cops waiting near the car after a bust). London car
chase 2-3 stars: cops start 120-290 m off; driving away at 25-34 m/s
loses them in 12-15 s (easy); stopping against a wall with a cop near is
an instant bust. London on foot 2 stars: park hide 25 s, fine; 3 stars
16 m off the road: never busted (item 2).

**Not tested by hand**: the sf sculpture pool (by hand; the plaza runs
ended in busts or the open-apron loss), alleys, zig-zag runs, 4 stars,
getaway, delivery, hot order, a car order delivered, water reset HUD (one
sf water reset at 3 stars: "Sleep with the fishes!", car put back, lines
fine, -171318 p32-p33), 10 min free roam per city.

Sanity after registering the scenarios: smoke, onfoot PASS (-175919,
-175955).
## Cop unstick (cop-unstick branch, 2026-12-20)

Problem: a chasing AI cop car that ends up where it can't drive on (the sf
Ferry Building sculpture pool, a ledge, nose to a wall) stayed there for the
rest of the chase. Reproduced with a new scenario, `cop_unstick`: the cop
put where one sat in foot-chase-3 (-150917) drove through the pool and then
sat at the foot of the grass slope under path 388's end, around (-157,
-26), for the rest of the minute, 40-45 m from you on the plaza (see
docs/lua-api-notes.md: copsight thinks it's "on the road" there).

Fix (new module `copunstick.lua`, hooked from wanted.lua; `copUnstick =
false` restores the old behaviour, every step below has a tunable):
- A chasing cop is "trying to move" when it isn't blocking and isn't next
  to you on foot, and it is more than `copUnstickNear` (16 m) from where
  it's sent, or `copUnstickOffRoad` (15 m)+ off the roads, or copsight has
  re-routed it to a point it hasn't reached. Trying but within
  `copUnstickMoved` (8 m) of one spot for `copUnstickTime` (10 s): stuck.
- Stuck and not in view: moved with the game's own reset (its CarSim reset
  spot swapped for the move, `aiPoliceOfficer:Reset()`, spot put back) to
  the nearest lane point (within `copUnstickSearch`, 60 m) on its own
  level (`copUnstickLevel`, 4 m), at least `copUnstickMinPlayer` (30 m)
  from you, clear of other cars (`copUnstickClear`, 7 m), on the ground,
  not in view itself, lifted `copUnstickLift` (0.5 m), facing you; then
  sent straight back into the chase. At most `copUnstickMax` (2) moves per
  cop per chase.
- Stuck in view (or out of moves): with `copUnstickRelease` called off the
  chase (siren off, a cool-down, not recruited) and moved as soon as it is
  out of view; then it may be recruited again (at once if it was a
  chasing cop the chase still wants). If it drives off 15 m by itself it
  is just let go. Cops copsight drops after a wedge get the same
  treatment.
- "In view": within `copUnstickViewRange` (150 m) of the camera, within
  `copUnstickViewAngle` (70 deg) of its facing, and either within
  `copUnstickViewNear` (25 m) or with a clear line from the camera to any of
  nine points on the car (two points alone missed a light bar showing
  between the sculpture's legs, -173219).

Runs (`cop_unstick [to=away|watch]`, sf):
- control `cfg=copUnstick:false`, away: "the cop stayed stuck", 37 s within
  8 m of (-157, -26), never nearer than 40 m in 60 s (-172643).
- fix, away: stuck 10 s out of view (169-177 deg off the camera), moved 40-57
  m from you onto the lane, at you 12 s later (t 22.7, -173934; t 24.0,
  -174328): "RESULT ok cop_unstick: the stuck cop was moved and got to you".
- fix, watch (you face the stuck cop from 44 m): called off in view at
  t 28 (the cop is in the shot, behind your head), moved 7 s after you
  turned away at t 35 (shot: no cop in sight) (-174203). The watch control
  (-174532) didn't get stuck: the cop drove through the pool to you.
- First fix run (-172859) moved it to the raised road 10 m above, and it
  drove back into the pool: hence `copUnstickLevel`.

Final code: `cop_unstick` moved it out of view (172 deg off) to a lane
30 m from you, at you 1 s later (-180421, shot: the cop beside you);
control stuck 21 s+, never within 25 m in 60 s (-180513, shot: no cop in
sight).

Regression (final code): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london, foot_bust, foot_alongside, pt28_hide to=1_pool,
pt28_hide city=london to=1_park, wanted_busted city=london all PASS, no
RESULT FAIL (-175238 ... -180352). No mod Lua errors in mm2.log. Chase
difficulty: copunstick acted once in those 15 runs (London park: a cop
237 m away stuck 14 m off the road, moved 13 m to a lane), and the
results match foot-chase-3's (wanted_busted 15.3 / 16.8 s, wanted_escape
lost after 2.1 s, foot_bust busted, foot_alongside not busted, pool hide
lost 18.3 s, park 8.1 s). It only acts on a cop that has been held in
one spot for 10 s, so it can only add a cop that was out of the chase in
practice; it never puts a cop nearer than 30 m to you.

## Play-test 30 fixes (play-fixes-8 branch, 2026-12-20)

The non-chase bugs of play-test 30 (bug 5 and the minor ones of 6), each
behind a config.lua tunable, each with a scenario in `playfixes8.lua` that
FAILs with the tunable off. wanted.lua and copsight.lua not touched (the
chase bugs 1-4 are another branch's). Hook md5 44ac2971... (unchanged).
Run names are `logs\20261220-<time>-<scenario>` in the play-fixes-8
worktree.

1. **Pay-off hint without the cash** (`payoffHintCheck`, `payoffPoorEvery`
   0.5 s; payoff.lua). As the respray hint since play-fixes-7: no "B: pay
   off the cops ($1000)" when you can't pay; looked at again every 0.5 s
   at the garage, so it shows once you have the cash. The garage's
   combined "Lose the cops or B: pay off $1000" falls back to "Lose the
   cops first" too. `pf8_payoff` (sf docks garage, 2 stars, stopped): ok,
   $0 no hint in 6 s (12 poor checks), $1500 the hint 1.5 s later
   (-181457, po_poor / po_rich); control `cfg=payoffHintCheck:false` FAIL,
   the hint at +3.0 s with $0 (-181816). `hud_queue` now gives itself
   $5000 for its pay-off hint (and keeps the respray hint out as before).
2. **Garage directions in the wrong car** (`carJobWrongCarText` "Need:
   %s"; jobs.lua orderText). After the 4 s "Not the van they want" note,
   line 2 in a car that isn't the ordered one says "Need: a van" instead of
   the garage's way; on foot and in the ordered car the way as before.
   `pf8_wrong_car` (sf, an order for a van while in the Mustang): ok, "Need:
   a van" 5-9 s, then re-posted for the Mustang "Right now - docks 360 m"
   (-181517, wc_wrong / wc_right); control `cfg=carJobWrongCarText:false`
   FAIL, "Van: turn round - downtown 840 m" (-181909). Scenarios that
   measure the garage's route from a car that isn't the ordered one
   (route_*, job_route, pt23_garage_line, pt24_route_flip / long_label,
   pf7_drop_side, pf6_offer_line, offer_line, foot_route_word) switch it
   off (autotest main.lua's list).
3. **BUSTED camera in the cop car** (`camCarBodies`, `camCarHeight` 1.7,
   `camCarTopExtra` 0.3; footwall.lua). It is the mod's on-foot orbit
   camera (XCam), not the game's: its pull-in rays see the city and the
   props, never vehicles. Busted on foot at the play's spot ((-499, -700),
   running south down the hill) with the cop car stopped crosswise up the
   hill behind you, the camera (2 m over your feet, 4.5 m back, so only
   ~0.9 m over the road behind) sat against the car's door, the ped hidden.
   During the busted / wasted beat the cars near you (cops, traffic, your
   car, the cars you left) are now boxes the pull-in and swing rays stop
   at. `pf8_bust_cam` (cop held 3 m behind): ok, 0 of 113 frames blocked,
   the camera 1.6 m behind the ped (-182112, bc_1 / bc_2: the ped, BUSTED!,
   the road); control `cfg=camCarBodies:false` FAIL, 119 of 119 (-182030,
   bc_1: the door's SFPD star fills the screen, as play p7). Only during
   the beat: elsewhere a car passing behind would jerk the camera in.
4. **A chasing cop shoved your parked car** (`copShoveGuard` and
   `copShove*`; new shoveguard.lua, after wanted.lua's caps in main.lua).
   The chase sends a cop to you on foot (SetChaseTarget on the ped); the
   AI's route ignores the player's car, so one in its way is driven
   through (play: the siren's steering round traffic #261 had already
   found "your car 0.00 m off" on its side, it only keeps the offset from
   growing that way). Now, on foot, a chasing cop with your car (or a car
   you left) in its way within 30 m is sent past it: its chase target on a
   line 1.2 m clear of the car on the side away from it (the other side if
   a wall or a prop is there), a 16 m carrot ahead, the hook's steering
   offset onto that line (the target alone moved it over 1.8 m in 19 m),
   5 m/s within 15 m, until it's past; then wanted.lua has it again. No
   room either side, or stuck 3 s: a braking curve stops it 1 m short. A
   first version only stopped it: the cop then sat behind the car 13 s
   while you ran 46 m off. `pf8_shove` (sf start road, the ped 14 m ahead
   of the car running on with real UP + SPACE, the chasing cop put 15 m
   behind the car in its line at 10 m/s; overhead free camera): ok, the
   car moved 0.0 m, the cop past it at 4.1 s and within 5.4 m of you
   (-183354, sh_1: the cop beside the Mustang; sh_2: the Mustang where it
   was); `to=25` ok, past at 4.9 s (-183025); control
   `cfg=copShoveGuard:false` FAIL, the car pushed 23.9 m at up to 9.1 m/s
   (-183252, sh_1: tyre smoke, the car pushed off screen). Limit: `to=10`
   (the cop appears 4 m short of the car at 10 m/s) the car is safe but the
   cop stops behind it and stays (-183117); a cop coming from 15 m+ passes.

Not done: the stopped ped that couldn't walk west for ~10 s (not repeated).

Regression set (-183507 to -190039), all PASS with every RESULT ok: smoke,
onfoot, onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
wanted_busted, wanted_escape, wanted_many London, garage_shop, shop_fixes,
car_job, hot_order, taxi_fare, pf7_order_car London, pf7_respray, and
hud_queue, refusal_drop, route_dist (the scenarios these changes touch).
## Foot chase 4 (foot-chase-4 branch, 2026-12-20)

Play-test 30's chase bugs 1-4, each behind a `config.lua` tunable (false /
nil: the old way). Hook as installed in the test bed (dinput.dll md5
44ac29710480175ab85f8c925c9f1067). Logs in the foot-chase-4 worktree
(`logs\20261220-18*`, `-19*`). Controls: the new tunable off in the same
session. New scenario `fc4_ram_reverse` (footchase4.lua).

1. **On foot far from your car no cop ever came** (`copChaseRangeFoot`
   100 m; wanted.lua). Root cause (hook source, aiPoliceOfficer::Update):
   `ChaseRange` is checked against the distance to the cop's chase target
   if one is set, else to the car it follows, and on foot that's your
   parked car. A cop recruited by `ChaseVehicle(Player.Car)` gets its first
   `SetChaseTarget` only the next pass (it isn't in that frame's chasers),
   so with the car 636 m from the cop and its range widened to 500 m (for
   its distance to *you*) it was dropped the next frame, every second:
   "cop #8 out of the chase 0.0 s after being sent (269 m from you, 636 m
   from your car, ChaseRange 500)". Now on foot `sendCop` sets the target
   (you) at once, and each frame a chasing cop's range is kept 100 m past
   where it's sent (a last known position or road point farther than its
   range, e.g. after walking off unseen, dropped it too). A new log line
   reports any cop that leaves the chase within 2 s of being sent.
   `pt30_rechase to=nobust_far` sf: busted 17.1 s, cop chasing from 269 m
   (-181836); `_2` busted 17.3 s (-183319);
   London: busted 28.1 s (-183421; one London run failed set-up, E didn't
   get out, -183143). Controls `cfg=copChaseRangeFoot:false`: FAIL, no cop
   in pursuit in 40 s, sf (-181934) and London (-183156).
2. **Standing in view just off the road was never a bust**
   (`copFootStandOff` 25 m, `copFootStandRange` 40 m, `copFootStandFlat`
   1.5 m; wanted.lua, copsight.flatWay). copFootKeepToRoad sent every cop
   to the road's edge 4 m off the lane, which stopped 21-24 m from a ped
   16 m in, and nothing ever came closer. Now a ped standing still within
   25 m of a lane, seen by a chasing cop within 40 m whose straight way to
   him is flat open ground (ground every 4 m within 1.5 m of his height,
   none missing; a line 0.8 m up clear), gets that cop driven up to him
   (braking curve to copStopDistanceFoot, so bustDistanceFoot is reached).
   copunstick doesn't count such a cop as stuck off the road. The hiding
   places are out of it: sf pool 31-40 m from a lane and in a basin,
   London park 40 m. `pt30_stand_off city=london` 3 stars: busted 11.7 s
   ("cop #9 drives up to you: you stand 16 m from a lane, 33 m from it
   (flat)", -182047); `to=1` busted 11.9 s (-185632); road control
   `to=3_road` 11.3 s (-185730). Control `cfg=copFootStandOff:false`: FAIL,
   seen close 52.2 s, bust timer 0.00 (-182129).
3. **Open paving blinded cops beyond 20 m** (`sightDeepCover` 4,
   `sightCoverRange` 20 m, `sightCoverHeight` 1.5 m; copsight.cover).
   sightRangeDeep (20 m) now needs you in cover: of eight level lines 20 m
   long, 1.5 m above your feet, at least 4 blocked. The pool's west end
   reads 5-6 of 8 (rim 2-5 m up, the sculpture), the open Ferry Building
   apron at (-31, -70) 1 of 8. `pt30_open_blind`: seen 10 of 10 s by the
   cop 24 m off (-181727, shot ob_view: the cop's lights ahead, "WANTED");
   control `cfg=sightDeepCover:false` unseen 10 of 10 (-181751). The "out of
   sight" log gives the cover count.
4. **cop_ram when a cop drives into you** (`copRamShare` 0.5;
   wanted.lua checkCrash). Your speed towards the cop must be at least half
   the closing speed (yours plus the cop's towards you, its velocity the
   frame before: the crash changes it). `fc4_ram_reverse` (cop 25 m behind
   your car, real DOWN, the cop driven at you at 15 m/s): "yours 9.7 m/s,
   closing 26.8": not a ram, 0 stars (-183006); control
   `cfg=copRamShare:false`: "Rammed a cop!", 2 stars, then busted, as in
   the play-test (-182726). A real ram still counts: `stars_climb` 0 -> 3
   by two cop_rams on stopped cops at 7.0 m/s (-183051). (An idle cop held
   still can't be used: the player's car went through it, lua-api-notes.)

**Difficulty** (same session; before = the four tunables off, after = on;
times from the start of the run or from reaching the hiding spot):

| | before | after |
|---|---|---|
| sf plaza straight run (`pt27_foot_open`) | still wanted 22 s | still wanted 28 s |
| sf away 1 star | busted 19.6 | busted 36.0 (a traffic hit) |
| sf zig 1 star | busted 14.9 | busted 10.4 |
| sf juke 1 star | busted 8.1 | busted 14.6 |
| sf away 2 stars | busted 45.3; still wanted 60 | lost 57.6, 36.1 |
| sf away 3 stars | busted 34.9 | busted 25.2 |
| London away 1 star | busted 14.7 | busted 18.2 |
| London zig 1 star | busted 7.1 | busted 15.6 |
| London away 2 stars | busted 9.0, 8.8 | lost 43.3; busted 8.1 |
| sf pool 1 star | lost 19.7 | lost 20.0, 18.2; still wanted 50 s once (a searching cop drove into the pool from the north and sat 10-14 m off) |
| sf pool 2 stars | lost 23.3 | lost 25.3 |
| sf pool 3 stars | busted 1.7 (seen arriving) | lost 52.7; busted 27.3 once (a cop in the pool) |
| London park 1 / 2 / 3 stars | lost 10.5 / 13.1 / 21.1 | lost 12.0, 12.1 / 16.2 / 22.5 |
| on foot 686 m from your car, still (`pt30_rechase`) | no cop in 40 s (sf, London) | busted 17.1 / 17.3 s (sf), 28.1 s (London) |
| standing 16 m off the road in view (`pt30_stand_off`) | never busted (60 s) | busted 11.7-11.9 s (as on the pavement, 11.3) |
| open apron, cop 24 m off (`pt30_open_blind`) | unseen | seen |
| a cop drives into your reversing car | 2 stars, busted | nothing |

Harder: on foot far from your car (cops come at all now), standing just off
the road in view, the open apron and other open ground 28 m+ from a lane
(sight 35 m, not 20). Easier: being driven into by a cop. The pool and park
hides and the running tactics are within run-to-run noise: the 2-star
"away" losses (3 after, 0 before) came from the close-in cop overshooting
and being routed 80-130 m off in both arms (the logs show no ChaseRange
change in them); single runs, not conclusive. The pool's
failures (a cop driving into it from the north) happen with the tunables
off too (3 stars busted 1.7 s, -190002): not from this branch.

Regression (final code): smoke, onfoot, onfoot_keys, onfoot_traffic,
onfoot_hit, onfoot_jump, ped_variety, wanted_busted, wanted_escape,
wanted_many city=london, foot_bust, foot_escape, foot_alongside, stars_run
(4 stars lost 68.0 s), cop_unstick, pt28_hide to=1_pool (lost 18.2 s),
pt28_hide city=london to=1_park (12.1 s), wanted_busted city=london,
pf6_pier_bust PASS, no RESULT FAIL (-191239 ... -192109). No mod Lua errors
in mm2.log (only the usual global-variable warning traceback).

Open: searching cops still sometimes enter the sf pool from its open north
side; traffic_hit has the same "who drove at whom" question as cop_ram
(not changed).

## All cars in traffic (all-traffic branch, 2026-12-21)

Request: "only playable cars are on the road. can the game put all cars on
the road?" Cruise traffic now draws from every usable stock vehicle model,
not just the city's stock traffic plus the 7 player cars.

**Inventory** (from the `.ar` archives; usable = model package, wheel
pivots, AI data or a collision bound to build it from):

| model | in traffic now | why / why not |
|---|---|---|
| va_* of the city's table (sf 11, London 12) | yes, as before | stock traffic |
| va_pickup_f, va_minivan_s | yes, both cities | whole traffic models in no table (textures are global, so they work in London too) |
| va_cab_l | yes, London | in London's city table but not its Cruise table |
| other city's va_* (sf in London and back) | no | the 32-model cap (below) |
| va_cablecar_f, va_ug_l | no | no wheels (rail vehicles) |
| vpbug vpcoop vpcoop2k vpmustang99 vpbullet vpauditt vpdb7 vpcaddie vpcab vpdune vpvwcup vpford vp4x4 vppanoz vppanozgt vpddbus vpcentury | yes, `_amb` copies | player cars (vpcentury drives as a bobtail tractor: no trailer) |
| vpbus | sf only | a lookalike of va_bus_f; in London the cap |
| vpcop | no | police car: cops stay cops |
| vpsemi | no | fire engine (sirens, trailer): an emergency vehicle |
| vpmoonrover, vpftruck, vplafrance, vpdb731, vpvw_cup, vpvw_dune, vpvwdune | no | leftovers without a `.info` (no paints, some PKG2) |

**Limit found**: `aiVehicleManager::AddVehicleDataEntry` has 32 slots and
does not check (lua-api-notes). The generator now refuses a table of more
than `-MaxTypes` (32) distinct models; both cities use 31.

**Generator** (`tools/make-player-traffic.ps1`): `-Set all|player`
(default all), `-Share` (default 0.4 for all, 0.2 for player), `-Cars`,
`-Weights` (defaults: vpbus/vpddbus/vpcentury/vp4x4/vppanozgt 0.5, vpvwcup
0.7, va_pickup_f/va_minivan_s 1.5, va_cab_l 2.0, others 1), `-References`
(AI data reference per big car), more reward paints in `-SkipPaints`.
SIREN/SRN/TRAILER_HITCH parts dropped from `_amb` packages; vppanoz's front
fenders (FNDR0-1, no ambient slot: the traffic Panoz had bare front wheels)
become BREAK0-1 with their pivots and banger data (shot: red wings over the
front wheels). All tables are checked before anything is written. 211
files. Installer: `-PlayerTrafficCars all|player`, `-PlayerTrafficShare`
(-1 = generator default).

Shares (of the 300 ambients): sf 40 % added (normal vp cars 2.2 % each,
vpvwcup 1.5, the 0.5 ones 1.1, pickup and minivan 3.3), London 40 %
(vp cars 2.0, 1.4, 1.0, 3.0, va_cab_l 4.1). Census: 31 models, 31 vehicle
data slots, ~41 % added cars, no reward paint, geometry table 2163/4096
(sf) and 2372/4096 (London).

**Found**: 10 s into Cruise only ~40 of the 300 ambients are on roads; the
rest sit stacked at the origin (`AT stack`), so a model with 1-3 cars in the
pool is seldom seen. Weights under 0.5 dropped for that reason.

**Tests** (`all_traffic`, new): census, shots of the new models held by
`SetSpeedCap(0)`, steals with real E. Stolen with real E, traffic paint
kept, driven with real UP: vpbus, vpcentury (no trailer, no crash),
vppanoz, vp4x4, vpford (sf); vpddbus, vpcoop2k, va_cab_l (London); vpvwcup
and vppanozgt in `player_traffic`. Shots looked at: Routemaster, coach,
bobtail Century, Humvee, F-350, Panoz front and back, VW RSi, pickup.
Perf (player_traffic, old 7-car files -> all cars): sf 55.9 -> 56.8 fps,
London 49.1 -> 51.0; heap before GameLoop 29.7 -> 30.5 MB (sf), 30.0 ->
30.7 (London); load 7.1-7.2 s both; peak private memory 370 -> ~410 MB.
Drive: no flips, lane offset sf 0.49 vs stock 0.39, London 0.32 vs 0.32.

Regression with the files installed (-111435 ... -115146): smoke, onfoot,
onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety,
wanted_busted, wanted_escape, wanted_many city=london, player_traffic sf
and London, traffic_yield, car_size, carjack_cop, garage_shop sf and
London, car_job, hot_order, pt29_ghost, pf8_shove, all_traffic sf and
London: all PASS, no RESULT FAIL (one RESULT SKIP each in all_traffic: a
model with 1-2 cars never placed). No crash; mm2.log only the usual
global-variable traceback.

Open: vp4x4 is not "a big SUV" for car orders (its label is "Light
Tactical Vehicle"); a model with one or two cars in the pool may not show
up in a whole session.
## More cops (more-cops branch, 2026-12-21)

Goal: many more cops chasing at 4-5 stars (up to 12 at 5), in a car and
on foot, sf and London. Every change behind a `config.lua` tunable (old
values in the comments). Hook as installed in the test bed (dinput.dll md5
44ac29710480175ab85f8c925c9f1067), no C++ change. Logs in the more-cops
worktree (`logs\20261221-*`). New scenario `mc_cops` (morecops.lua) and
`cfg=copWatch:true` (a cop count, fps and the mod's Lua time in any
scenario); run-batch `cfg=<key>:a/b/c` sets a per-star table.

**What capped the count** (`mc_cops`, sitting still, busts held off; on
master 3/3/4/5/6 gave most-at-once sf car 3/4/5/5, sf on foot 3/3/3/3,
London car 1/4/5/6, London on foot 1/4/5/6 at 1/3/4/5 stars):
1. `starCops` 6 at 5 stars.
2. A cop in the water is `PoliceState` 12 (Incapacitated) but not
   `IsDamagedOut`: `ChaseVehicle` refuses it every time. Near sf's open
   road (cop #0, ~100-230 m off) it was the nearest idle cop, tried first
   each recruiting pass, and a refused backup ended the pass: on foot in sf
   never more than 3 cops, in the car 5 of 6. Fixed by `copSkipOut`
   (not recruited) and `copRefusedGoOn` (a refused backup doesn't end the
   pass); either alone gets past it (controls -103533, -103859).
3. Backup cops only on the three cops on your car (MaximumCopsLimit 3
   per perp car): 3 + 3 x 3 = 12 at most, fewer once one of the three
   drops out. `copBackupChain`: a backup cop's car can carry backup too
   (12 seen with 4 perps: your car + 3 cop cars).
4. Cops within reach: sf has 7 cops within 850 m (5-star `alertRange`) of
   the open road, London 9, of `NumPolice` 19 / 20 (all of London's within
   1500 m, sf's within 2200 m). `copReinforceRange` 0/0/800/1200/2000 m:
   while the star's count isn't reached and a cop sees you (or cop sight
   is off), idle cops this far off are recruited too ("cop #4 sent from
   960 m (reinforcement, 12 chasing)"). Out of sight no reinforcements
   come, so losing them works as before.
5. `copSirenMaxCops` 6 -> 12 (traffic yields to all of them).
The police pool itself (aimap `NumPolice`) didn't need to grow: no data
change. More than ~12 would need more police in the aimap (owned by the
traffic generator) and is not proposed.

`starCops` is now 3/3/5/8/12 (1-2 stars unchanged).

**Cops chasing at once** (`mc_cops`, most at once at 1/3/4/5 stars,
current test bed traffic, -121254 ... -122035): sf car 3/5/8/10, sf on
foot 3/5/8/10, London car 1/5/8/12, London on foot 1/5/8/12. sf's 5-star
count is 10-11 (one cop wrecked, one stuck in the water; 19 cops in all).
While driving (`stars_run`) 5/8/8-12 at 3/4/5 stars. Control with the old
tunables (`cfg=starCops:3/3/4/5/6,copBackupChain:false,copSkipOut:false,
copRefusedGoOn:false,copReinforceRange:false,copSirenMaxCops:6,
sirenScanNear:false`): FAIL, 6 / 6 / 3 at 5 stars (London car, London on
foot, sf car). Shots `mc_5_top` / `mc_5_low` (-103223 sf car: ~11 police
cars round the car at the junction; -102816 London on foot: a solid ring
of police cars round the ped, traffic pulled over beside it; -121801 sf on
foot: 9 police cars round the ped).

**Performance.** 12 cops cost fps, mostly in the game, not the mod:
- sitting in the car, London 5 stars: 31.7 fps with 12 against 44.7 with
  6 (the mod's Lua 8.2 against 6.1 ms a frame: ~7 ms of the 9 ms is the
  game drawing / simulating 6 more police cars in view). London on foot
  28.1 / 29.3 (Lua 14.3 / 11.2 ms). sf car 52.1 with 10 cops.
- driving (`stars_run`, 5 stars): London 30.8 fps with 12 against 39.4
  with 6 (same seed: 28.6-34.4 against 42.3); sf 41.1 with 8 against 47.0
  with 6. 4 stars: sf 41.8 / 49.1, London 39.1 / 41.0. Worst seconds
  15-17 fps (London 5 stars).
- The mod's Lua while driving at 5 stars in London: 10-14 ms a frame with
  12 cops (6.8 with 6). `cfg=copProfile:true` put most of it in
  `siren.update`: the cop-siren scan read every traffic car in the city
  for every cop every 0.2 s (10-40 ms a scan round). `sirenScanNear`
  skips cars beyond any yield strip's reach: scans 3.7 -> 2.0 ms a frame
  (same seed, -115319 / -115528); behaviour unchanged (a pure filter).
- No crash in any run (sf, London, car, foot). The only Lua error in
  mm2.log is the stock CoreMods `menuLabel.lua` one.

**Pile-ups.** Cop-on-cop jolts (4 m/s+ with another cop within 7 m):
sitting still 0-2 per phase; driving, London 5 stars 33 in 110 s with 12
(before: 4 in 46 s with 6), mostly 4-6 m/s nudges, 3 of 15 logged over
10 m/s; one cop ended on its roof in that run. sf: 2-7 per run. Siren yield,
cop steering round traffic, copunstick (moved 1-3 cops per run) and the
shove guard all ran with 12 cops (counters in the RESULT stats lines);
`pf8_shove`, `cop_unstick`, `wanted_busted` and `foot_bust` pass.

**Difficulty** (one run per cell; before = the old tunables on this code,
after = the new; same test bed traffic; time, most chasing at once,
nearest chasing cop median). In a car: `stars_run to=<n>_pin`; on foot:
`pt28_foot_dodge to=away_<n>` (runs straight away from the nearest cop):

| | before | after |
|---|---|---|
| sf car 3 stars | LOST 64 s, 4, 119 m | LOST 59 s, 5, 124 m |
| sf car 4 stars | LOST 50 s, 5, 180 m | LOST 73 s, 8, 129 m |
| sf car 5 stars | LOST 49 s, 6, 175 m | LOST 51 s, 8, 213 m |
| London car 3 stars | LOST 123 s, 4, 39 m | STILL WANTED 150 s, 5, 45 m |
| London car 4 stars | LOST 65 s, 5, 43 m | LOST 65 s, 8, 54 m |
| London car 5 stars | LOST 38 s, 6, 114 m; seed 7: LOST 28 s, 6, 164 m | LOST 104 s, 12, 28 m; seed 7: LOST 100 s, LOST 105 s, STILL WANTED 150 s (12) |
| sf foot 3 stars | BUSTED 26.6 s, 4 | BUSTED 42.0 s, 5 |
| sf foot 4 stars | BUSTED 38.2 s, 5 | BUSTED 37.9 s, 8 |
| sf foot 5 stars | BUSTED 40.6 s, 6 | BUSTED 19.1 s, 12 |
| London foot 3 stars | BUSTED 9.4 s, 4 | BUSTED 14.4 s, 5 |
| London foot 4 stars | BUSTED 10.1 s, 5 | BUSTED 12.9 s, 8 |
| London foot 5 stars | BUSTED 8.9 s, 6 | BUSTED 9.2 s, 12 |
| `wanted_many` London (3 stars) | 4 chasing | 5 chasing |

Harder: London 5 stars in a car (escapes took 100 s+ or none, the nearest
cop at ~28 m against 114-164 m), sf on foot at 5 stars. Much the same:
sf in a car (the autopilot outran the reinforcements, which come from far
off, and lost them in ~50-70 s either way), on foot at 3-4 stars and in
London on foot (the close-in cop busts you within 15 s either way; the
backup cops don't close in). 1-2 stars unchanged. Single runs: noisy.

Regression (final code, -123121 ... -123919): smoke, onfoot, onfoot_keys,
onfoot_traffic, onfoot_hit, onfoot_jump, ped_variety, wanted_busted,
wanted_escape, wanted_many city=london, foot_bust, foot_alongside,
stars_run, cop_unstick, pf8_shove, pt28_hide to=1_pool, wanted_busted
city=london: all PASS, no RESULT FAIL.

Note: the test bed's traffic files changed at 11:03 (another session, more
car models in traffic); the first after-runs (10:47-11:16) used the old
traffic and are not in the table: all compared runs are from after it.

Open: the fps cost of 12 police cars in view in London (a per-city
`starCops` could cap London lower); backup cops don't take part in
on-foot close-in or the car block-in (as before), so on foot extra cops
mostly add sight and presence.

**London capped at 10** (2026-12-21, the user's call): `cityTuning.london.
starCops` = 3/3/5/8/10; sf keeps 12. `mc_cops city=london`, 5 stars, sitting
in the car: 10 chasing at 42.0 / 38.0 fps, against 12 at 35.0 / 37.7 / 36.6
the same day: about 3-4 fps. On foot no gain (31.0 against 30.8). Escape
times at 10 not measured.

## The mission chain (missions, missions-2 branches, 2026-12-24)

`missions.lua`, `mission*` in config.lua (`missions = false`: off). M starts
the next mission anywhere, M twice gives it up; each pays in full once, the number
done is in the save file (`missions=`). One hint line per level ("M: mission
1, Running late"). While one runs, fares / cargo / getaways aren't offered
and the car order waits. Busted or wasted fails it; M tries again.

1. **Running late** ($1500): a passenger 150-350 m off, stop, they get in,
   then a drop-off 700-1300 m off against the clock (road distance at 13 m/s
   + 25 s: ~1.6 x what the careful autopilot of `job_route` takes, 66 s for
   1200 m, 70 for 1070, 165 for 2540). Not in or out while you're wanted.
2. **One careful owner** ($3000, up to half off for damage): a parked Audi TT
   (London: Aston Martin) 250-600 m off; E, then to a lock-up without 30 %
   damage. You may get out on the way; it isn't cleared away.

3. **Getaway driver** ($4000): pick someone up, 3 stars once they're in; lose
   the cops, then the drop-off 800-1400 m off. No clock; they follow you into
   another car.
4. **Black and white** ($5000): the line leads to the nearest police car
   standing by a road (any other will do); E: 4 stars; lose them in that car.
5. **The big one** ($10000): pick up a partner, stop at the "bank" (a kerb),
   wait 10 s, then 4 stars, 5 half way to the hideout. You needn't lose them
   (at 5 stars in London the autopilot often can't): reach the hideout and
   slow below 6 m/s, and they're called off.

A new one is a table in `KIND` with start / update / line / target (and `hot`,
the text after the stars) and an entry in `LIST`.

Tests: `mission to=<mode>` (docs/testing.md).

**Polish (missions-3 branch, 2026-12-24)**, from playing 1 to 3 turn by turn
with `tools\play.ps1` (its `near <m>` puts the car before the next stop):

- Finished ones can be played again: with all five done M shows one after the
  other, and the one left up for 3 s starts, for half its pay.
- The "lock-up" was in the middle of the Golden Gate Bridge. Every stop now
  has a building within 24 m of the pavement (rays at 3.5 m), isn't on a road
  the AI map flags as a freeway or alley, and is at most 1.5 x its longest
  straight distance by road (a ride's was 2,071 m). sf's sunken freeway (path
  311) isn't flagged and its retaining wall passes for a building: an
  ordinary stop can still come out there.
- The bank is one of `missionBanks`, 5 in sf and 9 in London picked from
  shots (`to=banks`, `to=vaults`): the nearest 350-1500 m off.
- Picking a stop took up to 1.3 s in one frame that way. It's done while they
  walk to the car, a try per frame: 50-60 ms at worst, usually.
- Whoever waits puts both arms out when you're within 70 m (STAND_ANTIC); they
  couldn't be told from the crowd.
- Stopping 13 and 18 m short did nothing while the clock ran: 20 m now (14 m
  for a pick-up).
- With a cop parked near the kerb you were BUSTED 2.4 s after "Go, go, go!":
  5 s without a bust when a mission's stars come (`missionHeadStart`).
- The mission hint held the pay-off hint back while wanted (hud_queue).
- The finale by the autopilot, busts on: made it 3 of 6 with the picked banks,
  6 of 7 with random ones (one of those lost at the kerb, before the head
  start). The losses at the picked banks came with it stuck on corners.
- Lines: "go to its door, E" (it said "E to get in" from 12 m); "Get a car:"
  on foot; "Cash $1500" without "(0 jobs)"; a message about a mission given up
  or gone past doesn't come back.

Played by the autopilot with busts on, one or two runs each, none busted:
3: lost them after 26 s (sf) / 17 s (London), 3 stars, 5 cops. 4 at 3 stars
29 / 15 s, too easy, so 4 stars: 20, 29 / 53, 159 s, 8 cops. 5: bank to
hideout 76, 78 / 192 s, 10-12 cops.

## The freezes every few seconds (hitch branch, 2026-12-23)

Lua's garbage piled up to 136 MB in half a minute and was freed in huge
batches: 0.1-0.45 s freezes, worse on foot and the longer you played. Now a
short full clean-up every 512 kB (`gcEvery`), and traffic near you comes from
a list kept between frames instead of all ~300 cars several times a frame
(`nearTrafficList`). Why and how measured: `docs/lua-api-notes.md`, "Lua's
garbage collector and the freezes". 25 s of `hitch`, before / after:

| | freezes over 60 ms | worst | fps |
|---|---|---|---|
| sf on foot | 3 / 0 | 300 / 34 ms | 58.4 / 59.7 |
| sf driving, 3 stars | 7 / 0 and 4 | 150 / 34 and 67 ms | 58.2 / 59.8 and 58.0 |
| London on foot, 3 stars | 4 / 0 | 300 / 50 ms | 38.9 / 45.7 |

One run each, so fps within a few is scatter. The 4 frames of 67 ms are ours
but not garbage: finding the kerb to put a car back at when it falls in the
water (55-60 ms). Planning the way to a new job took 39 ms, in a 116 ms frame
(`route.lua`). Both once per event; left as they are.

## Cops on foot, prototype (foot-cops branch, 2026-12-22)

Merged into master for 0.3.14 (2026-12-23) at the user's request, to try by
hand; several officers and a uniform wait for their verdict.

One officer gets out of a chasing police car and runs after you
(`footcop.lua`, `footCop*` in `config.lua`; `footCop = false` turns it off).

**What happens.** You're on foot and wanted, a chasing cop has stood within
35 m for 0.7 s and sees you with a clear line: a man in outfit 10 appears at
the driver's door and runs at you. His car is held where it is
(`SetSpeedCap(0)`) and drives on when he's back. He's a second pair of eyes
for cop sight, and within 2.5 m of you he runs the same bust timer as a car
(full rate standing, 0.6 moving). He goes back when he loses you, you get
in a car, the chase ends, he's 60 m from his car or 45 s out; his car
stolen: he stands by it (no second officer thrown out). Out of your sight
he's put away at once. He runs straight at you where it's open, else along
your own trail, round cars over the corners of their bodies, never through
a wall; a car at 3 m/s+ knocks him down.

**Speed.** Your ped is a man or a woman at random, and the stock runs
differ: man 7.1 m/s, woman 5.6 m/s (from positions over half a second, real
UP + SPACE). At a fixed 0.88 of the man's run he always caught the woman, so
`footCopSpeed` is a part of *your* run: 0.85 / 0.88 / 0.92 / 0.96 / 1.0 per
star. In every `fcop to=run` (1-5 stars, sf and London) a straight sprint got
away in 14-19 s, by the 60 m leash; at 5 stars he keeps his distance.

**Looks.** No stock ped is a police officer. Of the man's 48 outfits
(`fcop_outfits`, -175951) 10 is nearest: blue jacket, white shirt, dark tie,
navy trousers. No cap, badge or belt, and red hair. Next to his car with the
lights on he reads as a cop; alone he's a man in a blue blazer. The officer
thrown out of a police car you steal wears it too.

**Scenario checks** (`fcop`, sf and London, final code): stand: busted 5-6 s
after he got out 20 m away (-185118, London -193554); your car: he's back in
his 3 s after getting out and it drives off (-185754, London -185735); his
car stolen: he stands by (-185701, London -185641); behind a wall: went round
or gave up, no wall crossed (-185218, London -185442); your car bumper to
bumper with his: he runs round (-185246). Control `cfg=footCop:false`:
nobody gets out, and with the cop held 20 m off you stand there 60 s
unbusted (-193614). Fixed on the way: he ran through one house corner
(-181728), through a bonnet (-180959), and stuck for 3 s between his car and
yours (-182510, -183450).

**Difficulty** (`pt28_foot_dodge`, sf, off = `cfg=footCop:false`):

| | on | off |
|---|---|---|
| standing, 3 stars | 8.8 8.9 6.3 8.6 s | 13.2 8.3 6.1 13.3 s |
| standing, 5 stars | 8.4 8.4 8.7 8.3 s | 12.7 13.6 13.8 13.1 s |
| sprinting away, 3 stars (8 runs each) | median 41 s, 1 of 8 not busted | median 43 s, 2 of 8 not busted |
| sprinting away, 5 stars (8 runs each) | median 22 s, 0 of 8 not busted | median 37 s, 2 of 8 not busted |

So it is harder: standing at 5 stars you're busted about 5 s sooner. The
sprinting runs scatter too widely (13-60 s) to call, but lean the same way.
(The first four sprinting runs with him were before the way round cars.)
In several runs nobody got out: at 3-5 stars cars often bust you first.
On open ground a car that can reach you is on you before he matters; he
counts where cars stop short.

Hiding (`pt28_hide to=1_pool`, sf, 1 star): with him lost them after 20.2 and
25.1 s, busted once at 21.0 s (he got out 18 m from the pool, -193126);
without: lost them 17.5 s, busted once, once still wanted at 50 s. Too mixed
to call. London `to=1_park`: lost them (10.7 s).

**Cost.** `footcop.lua` takes about 0.3 ms a frame while he's out (3.5 ms
at first: he went through every traffic car several times a frame; now a
sixteenth of them each frame). `fcop to=fps`: sf 2 stars 53.6 / 54.6 fps with
him, 56.6 / 56.5 without; London 3 stars 57.3 / 57.0. So 2-3 fps in sf,
nothing seen in London (measured with an eighth a frame). `mc_cops to=5_foot`
(sf, 10-11 chasing): 38.2 / 41.7 / 47.1 with, 46.1 / 42.7 / 42.5 without: no
difference beyond the scatter. Frames of 200-300 ms every 5-7 s showed up in
`fps` with him and without: not his, not looked into.

**Not done / open.** One officer at a time. He can't climb, swim or use
stairs higher than 0.8 m, and doesn't call others. He runs in the man's run
animation at a slower pace, so his feet slide a little behind a woman.
Whether he's fun needs playing by hand. More officers: the state in
`footcop.lua` is one table (`o`) and one ped (`entry`); it would need a list
of both, officers keeping apart from each other and a cap per star
(2 at 4 stars, 3 at 5, say), at about 0.3 ms of Lua a frame each, and less
if they share the car list. With the bust timer shared, more of them make
standing no quicker but cut off a sprint, so speeds would have to come down.

## Risks and open questions

- How much of the game's vehicle, pedestrian and camera code mm2hook already
  exposes, and how much has to be reverse-engineered.
- Whether vehicle-scale physics and collision behave well at walking speed.
- Whether ambient pedestrian code can drive a player-controlled character, or
  whether we need a separate controller that only borrows its model and
  animations.
- Which default key is MM2's change-view control, and how to read the player's
  current binding for it.
- ~~How the feature should behave in race modes and multiplayer.~~ Off
  outside single-player Cruise for now ("Game modes"); a race-friendly
  subset is possible later.

## Rules for every release

- Only our own files are shipped. The original game files are git-ignored.
- Mod files load on top of the stock game; uninstalling means deleting them.
- Every release is tested on a clean install with mm2hook.

## Shooting from the car (shooting branch, 2026-12-25): a small test

- F draws the gun (a crosshair), F again or held shoots, 4 a second. The
  crosshair finds cars up to 70 m off within 25 degrees of straight ahead.
  Traffic smokes after 3 hits and rolls to a stop after 6; a police car is
  wrecked after 10. `gun.lua`, config `gun*`, no C++.
- A shot a cop sees is a crime (10 heat), a shot at a cop always (20).
- The user tried it ("works ok") and asked for two more:
  - **Behind you:** Left Ctrl held looks back over the car; the gun then
    aims at police cars behind only (40 degrees either side, `gunBackCone`).
    Let go, the camera you had is back. The game itself has no key there.
  - **Pedestrians** up to 35 m off and 12 degrees from the middle, cars
    first (`gunPedLast`), police cars before all (`gunCopFirst`). One hit:
    the stock dive, then up again; those round it dive or cower. Crime
    `ped_shot` (20 heat, only if a cop sees it). `gunPeds = false`: never.
- F is also the game's "Rotating Map" key: the gun takes that turn back.
- Known: the sound is a stock crash sound.
- **Cops shoot back** (`copguns.lua`, config `copGun*`, no C++): from 4
  stars chasing police cars within 45 m with a clear line shoot, about one
  shot a second for all of them together, and many miss (further off,
  faster: more). In a car a hit is 2 % of its damage, never past 85 %: only
  a crash wrecks it. On foot 4 health, no knock-down; at 0 WASTED. Not in a
  mission's head start or a reset's grace, getting in or out, or respawning.
- Then: shooting on foot, missions that use it.

## Cops shoot back (shooting branch, 2026-12-25)

From 4 stars (`copGunStars`) cops within 45 m who see you shoot, in the car and on foot, after 3 s; in the car at most to 85 % damage, so only a crash wrecks it; on foot 4 health a hit. `copguns.lua`, the `copGun*` block in `config.lua`; `copGuns = false` turns it off. This makes 4 and 5 stars harder. Measured: on foot in the open at 5 stars about 75-80 s to WASTED.

## Shooting on foot (branch foot-gun, 2026-12-25)

F draws the gun and shoots on foot too (`footgun.lua`, handed to `gun.lua` every frame). Targets: an officer on foot, police cars, traffic, pedestrians, within 25 degrees of the way you face and 60 m; same effects and crimes as in the car. You can walk and run while shooting. In the air, diving, knocked down or drowning the gun stays out but doesn't fire; getting in, a carjack, busted or wasted puts it away. Left Ctrl stays the dive (no looking back). The third-person camera moves 0.7 m to the right while the gun is out, so you don't stand in front of the crosshair. An officer who is hit is down for about 4 s and comes on; after 3 hits he goes back to his car. No pose: the stock ones looked at with raised arms are all of fright. For missions: `gun.onHit(name, fn)` and `gun.prefer(kind, index)`. Tunables: the `footGun*` block in `config.lua`; `footGun = false` turns it off. Lua only. The wanted messages (crimes, BUSTED!) share one key on HUD line 1, so BUSTED! shows at once even when you shoot till the bust.

## Police work (police-work branch)

Done. In a police car with no stars, the siren (G) puts you on duty. A suspect is called in: a traffic car 150-400 m off, with an arrow over it, on the HUD map and on the route line. It runs at 70 m. Shoot it, ram it or box it in: $250, then $75 more for each one in a row (at most $1000). It gets away at 350 m: no pay, a new call. Siren off, out of the car, stars, busted, wasted or a mission end the row. Hitting the suspect is no crime; other offers stay quiet on duty. Suspects stopped are counted in the career (`jobs_police`).

- `quarry.lua`: the car that runs, for missions too (API at the top of the file). `police.lua`: the calls and the pay.
- Traffic can't be sped up from Lua, so the suspect becomes a car of our own, driven along the lanes. Measured: 20-21 m/s on average against 14 for moving traffic, in both cities.
- `policeWork = false` switches it off. Tunables: the "police work" block in `config.lua`.

With the suspect within 120 m on the side you face, the gun aims at nothing else, and shots that miss are no crime; that lasts 1.5 s after it stops (`quarryShotFree`, `quarryShotAfter`).

Open: no engine sound on the suspect; a driver who gets out and runs; boxing in is only shown with a suspect made to stand; balance: shooting from close behind takes about 3 s, ramming 36-55 s in the review's runs.

## Stunts (stunts branch)

Small cash for good driving, always on in Cruise. `stunts.lua`, config `stunts` (master switch) and `stunt*`, no C++.

- **Jumps:** all wheels off the ground for 0.9 s, taken off at 12 m/s or more, landed upright and still driving: $50 plus $150 per extra second, up to $300. The same take-off spot (40 m) pays full, half, a quarter, then nothing, until 10 minutes after the last go. Nothing when a police car was at your side or a moving car knocked you within 1 s before the take-off, after a teleport or reset, in the water, or when the car wasn't in free fall (on its roof, or hung up in a crash: it must fall at 15 m/s2 or more).
- **Near misses:** passing a moving traffic or police car with under 0.8 m between the bodies at 15 m/s or more, untouched: $10-25, up to x3 for several within 4 s of each other. A bump ends the combo, a cop's bullet doesn't; the same car pays again after 30 s.
- **Messages** use line 1 only when it is free (near misses) or as info (jumps). While wanted or on a mission or job only a finished combo of two or more is told, once line 1 is free.
- **Saved:** `best_jump`, `best_combo`, `stunt_cash`; one more P page once there is a record.
- Measured: the steepest streets at 20 m/s give 0.5-0.8 s in the air, at 35-42 m/s mostly 0.8-1.8 s in sf. Six 50 s autopilot drives with the final limits: no jumps, 0-2 near misses each.
- Known: London's hills hardly ever give a paying jump. Not tested: a carjack or car switch in mid-air, stunts during taxi, delivery and getaway jobs. A cop's bullet near a cop car can count as "Rammed a cop!" (wanted.lua).

## Hidden packages and first-aid kits (pickups branch, 2026-12-25): done

`pickups.lua`, spots in `pickupspots.lua`, one block in `config.lua` (`pickups = false` turns it all off).

- 20 hidden packages per city, taken on foot or by car: $200 each, $10000 more for a city's last one. Found ones are kept in the career file (`packages_sf`, `packages_london`, hexadecimal bit masks); older saves load. Counts are on the last P stats page. A hint within 60 m, three times ever, never while wanted.
- First-aid kits (7 in sf, 6 in London, some near the hospitals): 50 health, on foot only, back after 3 minutes, left alone at full health.
- Drawn with vgl from a luaNode, one world matrix per object, depth-tested; about 0.7 ms a frame for 12 in view.
- Every package was reached with the real keys: 39 by the `way_` test, London's 17 (the lake's shore) by hand, because the test's route sticks on the bridge's balustrade. Buckingham Palace's court was dropped: its railings stop you, though the probes found a way through.
- Never reorder `pickupspots.lua`; add only at a list's end.

Open: the sounds have not been heard by anyone; packages are not on the map; at 50 m the objects are only a few pixels.

## Missions 6 to 10 (next branch, 2026-12-26)

`missions2.lua` (the five kinds, added to `missions.lua`'s LIST and KIND), `missionspots.lua` (17 places per city), tunables in config.lua's blocks for missions 6 to 8 and 9 and 10. With five done, M offers number 6; with all ten done, M picks one to play again for half its pay.

- **6 Loose ends** ($5000): a thief's marked traffic car (`quarry.lua`) 130-450 m off runs within 60 m. Stop it (shots, rams, boxed in), stop beside it or walk up to it: the bag, 2 stars, a drop-off without cops. 350 m behind: failed.
- **7 Dead drops** ($6000): three orange cases (`pickups.show`), on foot only, before the time runs out: road distance at 11 m/s, the way on foot at 5.5 m/s, 9 s a stop, 45 s spare. The clock starts in a car or with the first case. Not parcels, not counted. A case more than 2.5 m above or below you says so on line 2 (`missionDropsLevel`).
- **8 Make some noise** ($8000): wreck 3 police cars, shot or rammed, then lose the cops. Each wreck counts once, and only if it's yours. Rams get extra damage (60 m/s in all wrecks one): the game's own is next to nothing. The game never repairs a wrecked police car, so with fewer than 8 whole ones wrecks far off and out of view are put back at their posts. None within 300 m at the start: 3 stars.
- **9 Stunt driver** ($7000): a film director waits at a kerb. Aboard, 180 s for 6 points (London 4: hardly any jumps there): a near miss 1, from the second in a row 2, a jump 2, from 25 m 3, each take-off once. Crashes only make them complain. Then the studio, no cops after you; another one if you're over 1200 m from it by then. Another car is fine; too long on foot or out of time fails it.
- **10 The last job** ($20000): a courier's car runs as the thief's in 6 does. Stopped, its case lies on the ground beside it, taken on foot only; moved if a car stands on it; no free ground: the car itself, on foot. 4 stars then, 5 half way; the hideout by mission 5's rule, on foot or in any car. Being shot at is part of it, busted or wasted fails it. Then "The end! M: replay any mission".

6 and 10 share the chase; `stunts.lua` tells listeners of near misses, jumps and bumps. All five also work with `policeWork`, `pickups`, `stunts` or `gun` off (what each one needs was tried).

By hand (turn-based, the autopilot driving between stops): 6 in sf, 7 and 10 in London from M to the pay. 7 took 156 s of its 277, so its clock is fair.

Unstaged autopilot with real cops, all runs so far: 6 paid 5 of 9; 7 paid 1 of 18 (it loses the time on wrong-way detours, not a sign of a tight clock); 8 paid 5 of 6; 9 sf 3 of 5, London 1 of 3 at a goal of 5 and 3 of 3 at 4; 10 sf 7 of 8, London 4 of 7. Every run that had 10's case reached the hideout.

Fixed in the review: "M again: give up" and other old messages came back after the mission was over; a reset in the middle of a jump or dive left E dead in the car; 7's line at the foot of a wall below its case.

Open: a person should play 8 and 9 at full speed; is the last leg of 10 too easy; should the runaway car start ahead of you; one case never reached in sf (045937, cause not found). A police car's route search can fail in the game (0x00446c31, `cityLevel::GetNeighborCount` from the hook's `ModtownFollowPerpetrator`): the game drops that cop and goes on; rare, seen before these missions, needs C++.

**Fixes after the play-test of the four features (same branch)**: on foot with the cops after you, health is shown after the stars once you're hurt (`healthByStars`). The cops' bullets don't count against the car in mission 2. WASTED shows at once. Out of the police car within 45 m of a suspect the call goes on for 20 s (`policeFootNear`, `policeFootTime`). A suspect's car you shot to a stop is damaged when you take it (`quarryHurtLeft`). The P pages fit beside the small map. E together with jump or dive no longer locks you in the car. Open: one freeze in 9 sf runs of `nextfix to=shotup`, cause unknown, not seen again.

## The city follows you on foot (gta-city branch, 2026-12-27)

`citylife.lua`, a block at the end of `config.lua`, no C++. The game keeps traffic and pedestrians round the player's *car*; on foot you walked into an empty city some 200 m from it.

- On foot the module tells the AI map which rooms *you* are in (player slots 1 and 2) and takes the parked car's (slot 0) out of use: there is one pool of 100 people, and the parked car kept them.
- Traffic: your room and the one before. People: the road you're on and one further along the way you walk, so they are put on the pavement about 110 m off, not on the next block.
- Back in a car, slot 0 gets the car's room first, then the others go.

Within 120 m, 12 s averages, moving cars / people: sf 200 m from the car 2.2-2.8 / 14-17 (off: 0.2 / 17), 400 m 5.2-7.4 / 41-45 (off: 0.2 / 0); London 200 m 2.0-5.4 / 19-26 (off: 1.4 / 28), 400 m 2.9-6.1 / 64-70 (off: 0 / 0). In clear view within 150 m nothing appeared or vanished on those walks; with `footCityAhead = false` 28-31 people did, the nearest at 46 m. 0.001-0.004 ms a frame, the one frame of getting back in up to 16 ms; London's road graph (50 to 140 ms) is built in the level's first frame.

**Difficulty changes** (switch: `footCity = false`): there is traffic to carjack wherever you walk, so getting away from the cops on foot is easier; and more people about means more witnesses.

Also: once, five minutes into a walk on the Golden Gate Bridge, your position became "not a number" and the screen stayed blank. Cause not found (not seen in four more long walks, three of them over the bridge); you're now put back where you last were and the log says `on foot: lost` (`footLostBack`).

Known: the game deals cars and people only on a change of room, so if you stay in one street the traffic thins out (as it does in a parked car): sf after a minute about 2 moving cars. A top-up from side streets was tried and cut, it made no difference. The Golden Gate Bridge has no people: its rooms don't list its own road. A few parks far from any road list no roads at all. After a respawn everything round you is new.

## The drawn HUD, BUSTED / WASTED, a fairer arrest (gta-hud branch, 2026-12-27)

Modules `screen.lua` (letters, boxes, titles, the black), `hudbar.lua`, `outcome.lua`; tunables in config.lua's last block; tests `gta_hud`.

- **The bar** (`hudBar`), top right: the cash, counting to its new value with what came or went beside it; the stars; health when hurt; armour if `upgrades.lua` has any. Nobody sees you: the stars flash, a thin bar fills until they give up. Up to 4 marks at the picture's edge for chasing cops out of view. The stars leave line 2, so the job's target stays readable; `W.info().hud` still holds the old text for the tests. It moves down in the dashboard view, whose roof lining covers the top of the window.
- **BUSTED / WASTED** (`bustScene`): the word, the sum, darkening, black at the cut, then 0.8 s of fading in; 3.4 s and 2.9 s in all. The engine clears the black by itself if the mod stops calling (tried: the update stopped in the black).
- **The bill**: bail $100 a star + 10% of the cash (that part at most $1000); hospital $100 + 5% (at most $500). Half in a mission, never more than you have, nothing for drowning or without stars. Line 1 says what for.
- **The stand-off** (`bustFair`): on foot, 3+ stars, the gun out: only the officer at your side or a police car within 2.2 m of you can arrest you, and not in the first 4 s. Without the gun, as before.
- **Fixed**: "The cops are searching" came up after BUSTED (it had waited for line 1); now it's dropped when the stars go.

Cost: 0.2-0.27 ms a frame drawing, about 0.4 at most with a title, 0.01-0.04 ms for the rest. In a London 5-star chase the frame rate was no lower with the bar on than off.

**Difficulty changes**

| change | easier or harder | switch |
| --- | --- | --- |
| bail when busted | harder | `bustFee` |
| hospital bill when wasted | harder | `wastedFee` |
| no arrest from across the road in a stand-off, 4 s grace | easier | `bustFair` |
| marks for the cops, stars that flash unseen | easier | `hudBar` |

Open: not seen in a really wide window (the game ignored `-width`/`-height`; the half-height view with the big map, 8:3, is right); no way to skip the scene; a cop's mark straight behind you can lie over your legs on foot; without a job line 2's idle "Cash $..." says the same as the bar.

## The heat (gta-heat branch, 2026-12-27)

`heat.lua`, tunables in config.lua's gta-heat block. Each part has its own switch.

- **How the escape goes**: `heat.lost()` is nil, or 0 to 1 while no cop has seen you for 1.5 s, from the timers the chase already had (`W.escape()`), for the HUD's stars. "They lost you. Keep going!" ("Stay hidden!" on foot) after 3 s unseen, once a search and 15 s apart at least (`heatLostText`). The older "Out of sight" still comes the moment they lose you.
- **Another car** (`heatSwap`): into a car they don't know (another model or paint, no police car) with no cop having seen you for 3 s: half of the time left goes, once a chase. A cop seeing you in it ends that, and being seen taking it counts as seen.
- **Star tiers** (`heatTiers`): one line for 2, 3, 4 and 5 stars, once a chase, when the line is free.
- **Roadblocks** (`roadBlocks`) from 3 stars: two police cars of the mod's own, lights on, angled over the road you're on, 250 to 500 m ahead and out of sight, one outer lane (4.5 m or more) always free. "Roadblock! Gap on the right" at 150 m. At most one a minute, the first after 12 s; none on foot, in a mission's first 20 s or within 150 m of its goal. Gone once you're past it and look away, after a respawn, or after you turn off. Traffic is stopped before it. Its cars are police cars: hitting one is "Rammed a cop!", E steals one.
  - They fit where a road has three lanes or more, no median, a slope under 8 % and a straight run up to them: about 1 place in 8 in sf, so many chases have none. A turn off the road avoids them.
  - They count inside the city's cop cap: recruiting stops two short, and at 5 stars the two farthest cops (120 m or more off) are sent home for them.
  - Traffic too near to stop: no block there yet. The road graph and the two cars are made ready 1 s after the level starts (about 45 ms, once), so putting one out takes 2 to 3 ms.
  - Off in London (`roadBlockCities`): see the numbers below.

**Difficulty changes**

| Change | Easier or harder | Switch |
|---|---|---|
| Into another car unseen: half of the time left till they give up | easier | `heatSwap = false` |
| Roadblocks at 3 stars and more | harder | `roadBlocks = false` |
| At 5 stars the two farthest cops go home while a roadblock stands | easier | `roadBlocks = false` |

No timer, sight range or cop count was changed.

**Measured**

- Escapes, `stars_run` in sf, stars held at 3 to 5, two cops on your tail at the start: with roadblocks (13 of the 17 runs with one every 20 s, far more often than in the game) lost them in 10, busted in 4, still wanted after 150 s in 3; without, 13 runs: 6, 3 and 4. No difference to be seen: only 11 blocks came up in those 17 runs, 3 were near enough to be announced and none was driven through, for this autopilot turns off when a cop is close.
- Avoidable: sent straight at one the mod put out itself (`heat to=plan`), the autopilot got by each time it reached one: 10 of 10 in sf, two of them with a scrape, 3 of 3 in London (2 more turned off). A straight drive in sf that ignored the message pushed its cars 3 to 7 m; in London it rammed them.
- The swap: 5 s into a 45 s escape, the rest took 20 s instead of 40.
- 2 minutes stopped 60 m before one (sf bridge, sf city, London): traffic queues behind it, up to 9 cars held; the cops come through the gap or round it, none got stuck. In the city the queue grew to 39 cars, behind you and the five cops round you more than behind the block.
- 5 stars, frames a second with and without: sf 38.6 and 36.9, London 46.7 and 50.3 (an earlier run 47.9 and 50.3). So London stays off.
- The module takes 0.02 to 0.05 ms a frame in a chase, 0.1 to 0.25 ms while a block stands; 4 to 7 ms in the worst single frame.

Open: a chasing cop that hits one of its cars can shove it a long way (71 m once, in London; 5 to 8 m otherwise); the gap stayed 4.7 m or more wide in every run but those where your own car was driven into it. Nobody has played it by hand yet.

## Money to spend: upgrades and perks (gta-money branch, 2026-12-27)

`upgrades.lua`, `perks.lua`, sold and shown by `shop.lua`; tunables in config.lua's gta-money block. Kept in the career file as `up_nitro`, `up_body`, `up_vest`; perks are worked out from the counters already saved.

- **Prices against your cash** (`shopShowCash`): "U: Mustang GT $4500 of $12400", or "Mustang GT $4500: $3375 short"; U without the cash: "Not enough: $3375 short". The same for repairs and the respray. "N: next offer (1 of 9)" follows the first offer of a visit.
- **Nitro** ($10000, every car you drive): hold Left Shift, 3 s, full again in 30 s (`nitro*`). From 15 m/s, 3 s of UP: 28 m/s and 54 m without, 50 m/s and 117 m with it. Only with wheels on the ground. The cops' cap goes by the speed you had before it, plus 2.5 m/s each second, until 5 s after the last of it at least (`U.chaseSpeed`, used in wanted.lua; `nitroCopGain`, `nitroCopLag`). Measured 5 s after the key, at 3 stars, 4 autopilot chases with and 4 without: 82 m more between you and the cop against 12 m in sf, 38 m against 10 m in London (short streets: 16 to 91 m, most when there's a straight). With the cap going by your real speed: 19 m against 13 m. The game's own table of keys (`Input:PrintIODev()`) has nothing on Left Shift.
- **Tough body** ($5000), then **tank body** ($10000): the car takes 0.6 / 0.35 of every knock and of the cops' bullets. What a knock adds is given back in the same frame. `U.spared()` keeps count of what was given back, and `jobkit.carDamage` adds it: cargo and the missions' "one piece" rules feel all of every knock, as before.
- **Vest** ($400, 50 points, on foot): bullets and cars go through it first (`U.absorb`), "Health 100+38" by the stars. Gone when used up, busted or wasted.
- **Perks**: taxi hop (5 fares, X in a taxi, every 4 s, never a paid jump), free repairs (5 orders), pay-offs 30 % off (5 getaways), a free vest after a bust or the hospital (5 suspects), a stolen police car 1 star instead of 2 (10 suspects). Every 5th package of a city: $500 and a vest. "New perk: ..." (or `screen.title`, if screen.lua is there), "Next: taxi hop in 2 fares" after a job, two "Next" lines on P. An old save has its perks at once, without a word; the packages found before don't pay again.
- Prices: nitro and both bodies $25,000 (a vest $400 each time), all cars $23,500, together $48,500 of the missions' $69,500.
- Cut: an engine tune (nitro does that job; no 0-60 was timed).

**Difficulty changes** (switch in brackets)

- Easier: getting away, and anything on a clock (timed jobs, missions), with nitro (`upgradeNitro`); bullets and crashes on your car, so also car orders, taxi fares and repair bills (`upgradeBody`); being shot at or run over on foot (`upgradeVest`); pay-offs, police cars, repairs, the vest after a respawn, $500 per 5 packages (`perks`).
- Not easier: delivery cargo and the missions' cars with a tougher body.
- Harder: nothing.
- `upgrades`, `perks` and `shopShowCash` false: 0.3.20.

Open: crashes do little damage in this game (28 m/s into a police car: 1-2 % of a wreck), so the body is worth its price mostly against bullets from 4 stars on. Nobody has heard the sounds. The nitro gauge and the title need screen.lua (another branch); here they were tried with a stand-in only. Nobody has played with nitro in a real chase: with the police held back 5 s after it, it may be too good. In first person the flames can't be seen. `offer_line` FAILs here as it does without this branch.

## Burning cars, shot panic, jumping out (branch gta-boom, 2026-12-27)

`boom.lua`, one block at the end of `config.lua` (`boom = false` turns it all off), scenario `boom to=<mode>`. No C++.

- **Shot panic** (`boomPanic`): each shot of yours, at most every 1.5 s, makes up to 10 people within 30 m run, dive or throw up their arms (`peddodge.startle` with a `vary` function), and one car within 25 m honks, if the game has given one of them a voice just then. On foot and from the car.
- **Traffic and police cars** (`boomTraffic`): one you have shot to a stop can still be aimed at, after everything else. 4 more hits and it burns: the driver runs out, 4 s later it explodes. A traffic car leaves a wreck of the mod's own (2 at most, never at the cost of a car you left), a police car stays the game's wreck. "This one is toast" at E.
- **The blast:** people dive and run; on foot 45 health at 2 m, less further off, nothing from 10 m, never the last 5 unless you're nearer than 2 m (70). Your car takes up to a quarter of its damage, never past 90 %, so nothing sets off anything else. Cars you left and police cars are pushed; traffic runs on rails and isn't.
- **Your own car** (`boomOwn`): full damage no longer stops and mends it. It burns, still drives, and line 1 counts 6 s down; in it you're WASTED, out of it and clear you aren't. A paid repair, a bust, a reset or a job puts the fire out. On a mission, a delivery, a taxi or getaway job or a police chase the game's own stop-and-mend stays. Being upside down never starts a fire.
- **E in a moving car** (`boomBail`): above `maxExitSpeed` and up to 45 m/s you jump out with the stock dive, along with the car and 2.5 m aside. It costs 1.5 health per m/s over 5, at most 50, never the last 5. The car rolls on until it hits something. Walls, edges, water and cars are looked at on both sides; no room, in the air or upside down: E says why. Up to `maxExitSpeed` nothing has changed.
- **Flying out of the door** (0.4.1, branch bail-fly, `bailFly`, `bailFlyFrame`, `bailFlyUp`, `bailFlyOut`): the dive starts at frame 14, already stretched out, 0.7 m up at the door, and follows the road down. The slide is about 40 % shorter (2.8 to 8.2 m at 4 to 40 m/s, was 4.4 to 14.0); same health. You end up nearer the car: a little harder to get away. A reset in mid-air puts the ground snap back. Tested: `boom to=bailfly`, `bailreset`, `bailmany` (49 jumps in both cities, none bad), real keys, the regression set. Open: one drop of 1.5 m beside a truck and one overlap with the own car in early runs, guarded against, causes never caught.
- **For other modules:** `boom.blast(pos, { what, byPlayer, radius })`, `boom.listen(name, fn)`, `boom.burning()`. Blast damage on foot goes through `getShot`.

**Difficulty changes** (each with its switch):

- A shot-up traffic or police car can blow up beside you; an explosion a cop sees is a crime of 20 heat (`boomTraffic`, `boomCrime`).
- Full damage outside a job can now cost you the car and your life; before, it cost 3.5 s (`boomOwn`).
- You can leave a car at any speed up to 45 m/s, for health; before, E was refused (`boomBail`). Easier to get away on foot, dearer than stopping.
- People clear off when you shoot, so fewer stand in the line of fire (`boomPanic`).

**Tested in the game with real keys; screenshots of the main cases looked at.** Both cities: panic, traffic and police cars burning, your own car, getting out of it, jumps all over the city (sf 24 of 25, London 25 of 25, none into a wall, water or the car), the sound at the level's start. Only sf: the pier (10 of 10 dry; 5 of 10 with `bailSafe = false`), the car's cameras with the small map, a blast in first person, bust while burning, a job beginning, the game's own mending, a second level, the switches. Each part's switch off makes its scenario FAIL, and with `boom = false` none of it happens. Cost a frame: 0.02 ms idle, 0.06 ms with your car on fire, 0.15 ms with a blast's fire, 0.2 ms in the second after a panic (os.clock, 1 ms steps); a blast or a panic once 1 to 2 ms.

**Found on the way:** the fire next to a shot police car was black: the game's engine smoke rule changes its picture once a badly damaged car has smoked (docs/lua-api-notes.md).

**Open:** the honk is judged by the game's own answer that it plays, nobody has listened. Traffic isn't pushed (rails). No parts fly off. With other traffic in front it can take 10 to 17 s of firing before a police car burns: stopped cars come last for the crosshair. Upside down you can't jump out. At 40 m/s the jump is still the stock dive, at walking height. In first person the blast you're thrown by isn't seen. How often the player's own car burns in ordinary play, and whether 6 s is fair, a person should judge. `exit_speed` asserts the old refusal: run it with `cfg=boomBail:false`.

## Markers, home, your car, one person (gta-home branch, 2026-12-27)

`places.lua` (markers, map triangles), `home.lua` (the rest), the `gta-home` block at the end of `config.lua`. Lua only.

- **Markers.** A yellow spanner turns over each of the three garages' kerbs, a purple house over home, each with a ring on the ground that is bright once you're inside; seen from 120 m, the ring from 70. On the map home is a purple triangle, the garages black ones (yellow is your own car's arrow; the garage of the current order stays green on top). A garage's marker goes while a mission's stop is within 40 m of it. `places.add` takes more kinds; one it doesn't know is a diamond. `places` and `placesMap` switch them off.
- **Home.** One a city, free: an arched door below Coit Tower, a brick terrace by the Thames in London, 281 and 289 m from the nearest garage. On foot, or stopped in a car, without stars: full health. With stars: "Not with cops on your tail". Fares, cargo and getaways keep 30 m away. `home`.
- **Your car.** A bought or resprayed car, or the one you stop in at home and keep with U, is saved per city (`car_sf=va_eurovan_f:3`) and stands at the kerb outside when Cruise starts. One slot: the old one goes. A bust or a hospital gives it back, and then it isn't outside too. A model without tuning is left out (the save keeps it). Not in a mission or on police duty. It doesn't count against `maxParkedCars`. `homeKeepCar`.
- **You.** The first pedestrian you are is kept (`you=pedmodel_man:12`), in both cities, over restarts. At home on foot N changes the clothes, U switches between the game's two people (man, woman; 48 outfits each). Free. `newPedEachExit = true` brings the random ones back.
- The shop's N and U say nothing at home; `persist.pressed(key, who)` lets two modules read one key.
- Cost: about 0.17 ms a frame next to a marker, 0.02 ms elsewhere.

**Difficulty changes.** Easier: free healing at home (`home`); the car a bust gives back can be a stolen one, and it stays from one session to the next (`homeKeepCar`). The kept car can be sold on a car order, given back by a bust and sold again: money for a bail (`homeKeepCar`; left so, taking the kept car away on a sale would cost a player their car). Nothing is harder.

Open: damage to the kept car isn't saved; the kept car can be a police car, so police work can start without stealing one; no sound or owner's line on arrival.

## Street life and chatter (gta-street branch, 2026-12-27)

Things that happen without you (`streetlife.lua`), and words on line 1 that
are only there for fun (`chatter.lua`, `districts.lua`). Config: the last
block of `config.lua`. Tests: `street to=<mode>` (docs/testing.md).

**Events**: one at a time, the first after 90 s, then 3 to 6 minutes from
the end of one to the next (quiet time only), never the same kind twice
running. None with stars, on a mission, on duty or on another job; a
mission, police work, a bust, WASTED or the level's end stops the one that
runs. Nothing on the HUD until you're within 40 m. Ignoring one costs nothing.

- *snatch*: somebody runs along the pavement with a handbag, the owner after
  them. Running into them, your car, or a shot: they fall, get up and run
  off without it. The bag is picked up on foot: $60-120 if you keep it for a
  minute, $150-300 if you take it back (arrow over the owner).
- *hotcar*: an exotic at a kerb, horn going, indicators flashing. Taking it:
  1 star and 5 minutes to any garage (line 2 has the clock and the way), paid
  as a car order of that model, less the damage. The car order's own zone
  waits meanwhile.
- *chase*: a runaway and a police car with its lights and siren come past
  you. Stop the runaway (ram, shoot, box in): $400.

**Two cars driven at once** was the open question. It works: `quarry.lua`
now makes more of itself (`Q.new()`), each instance with its own car, so
police work and missions 6 to 10 keep theirs. New there: `Q.approach` (a way
that ends by you), `Q.spawn` (a car at once, without taking a traffic car),
`lead` (follow another instance's car along the way it took). The police car
isn't one of the game's: ramming it is reported as `cop_ram` by the mod.
`leaveParkedCar` has a `guest` flag: these cars don't push out the ones you left.

**The officer** whose car you take runs after it for up to 7 s, then stands
and looks (`carjack.lua`, `C.runAfter`). He can't catch you and changes no
star. His one line, "Oi! That's my car!", is the only decorative text shown
with stars (taking a police car always gives 2), and only if line 1 is free.

**Words** never wait for line 1: free or dropped, and one cut short doesn't
come back. Ten districts per city, each looked at in the game, not named
again for 5 minutes; news in the car about something you did (5 to 8 minutes
apart); a remark from a real pedestrian within 15 m (at most one a minute).

**Cost** (Lua, a frame): chase 0.65-0.8 ms while it lasts (two driven cars;
over the 0.5 ms target, under the 1 ms limit; since gta-next 0.54 ms, was 0.69
on the same day, and its cars are built while the level loads: 62-93 ms there
instead of 19-28 ms in one frame of the game), snatcher 0.05-0.1, hot car 0.03, nothing on 0.01.

**Known limits**: the snatcher is not a stock pedestrian, so traffic doesn't
swerve for them; a stopped runaway stays while you can see it; the news and
remark pools are small (5 to 8 minutes apart hides it). The sounds were not
judged by ear.

### Difficulty changes

- More ways to earn: bag up to $300, runaway $400, hot car up to $3500 x
  (1 - damage), at most one of them every 3 minutes. Off: `streetLife = false`,
  or one kind: `streetKinds`.
- Taking the hot car gives 1 star at once, seen or not (`hotCarStars`).
- Shooting the snatcher or near the runaway is a crime as any shot is.
- Nothing else: ignoring an event, the officer and the words change nothing.

## The GTA branches together (gta-next branch, 2026-12-27)

gta-city, gta-hud, gta-heat, gta-money, gta-boom, gta-home and gta-street,
merged in this order. What only showed once they were in one mod:

- **Roadblock and street cars** in the list of parked cars don't push out the
  ones you left (`leaveParkedCar`'s 4th argument, `M.leftCars`), nor take a
  burnt-out wreck's place.
- **Ramming** the police car of a street chase isn't a hit on a roadblock.
- **A burning car with a tough body**, mended by the game in the middle: the
  body gave the fire's damage back. It stays out of it now (`boom
  to=ownbody`, control `ownbody_x`).
- **The hot car** is a job for the others too: it doesn't burn, can't be kept
  at home, and no roadblock stands by its garage.
- **A blast** has its own hospital line ("mind the bang"), an explosion its
  bail line ("loud car repairs").
- **The drawn HUD** lies over the floating markers. A perk earned under
  BUSTED / WASTED is said on line 1.
- With the drawn gauge the line "Nitro's full again" isn't shown (as
  upgrades.lua meant it).

**Difficulty changes** by the merging itself: a hot car wrecked on the way is
stopped and mended by the game instead of burning (easier than `boomOwn`
alone); with a tough body a burning car goes off as without one (`boomOwn`).
The branches' own changes are in their sections above.

**Frame time at 5 stars** (`hitch to=five`, `five_drive`; 25 s, two runs each,
this branch / master's Lua): in the car, standing, sf 47, 48 / 52, 51 frames a
second with 5.1, 4.8 / 3.8, 3.9 ms of Lua a frame; London 40, 37 / 40, 41 with
5.5, 5.2 / 5.6, 5.1 ms. UP held, sf 55, 55 / 54, 60 with 3.1, 3.1 / 3.2, 2.3 ms;
London 46, 47 / 49, 49 with 5.9, 5.3 / 4.7, 4.9 ms. So up to about 1 ms and 2 to 5
frames a second dearer. Median 17 ms, 95 % 33-34 ms on both (one London run
here: median 33).

**After the review** (`gta_next to=<mode>` reproduces each; docs/testing.md):

- A hidden stand-in car used again gets a **new entry** in the list of parked
  cars. The old table was used again too, so a roadblock, a wreck's list or a
  street event that still held it took the car you had left for theirs.
- **The garage**: U buys only what has been on line 1 for `shopReadTime`
  (0.3 s); before that U shows it. A second U right after a purchase bought the
  next upgrade unseen.
- A tough body: cargo feels knocks past a whole wreck's worth; the share it
  spared doesn't follow you into the next car for a frame.
- Blown-up cars: a traffic car without a wreck of ours is an ordinary one again
  200 m away; your own wreck still looks like one when you leave it.
- The hot car says "Get it to a garage" when you have a star already too.
- The bag picked up at once doesn't cut the thief's fall short.
- Home's hint looks for the car's files only when line 1 is free.

| Change after the review | Easier or harder | Switch |
| --- | --- | --- |
| Leaving the hot car (10 s in another car, or on foot 150 m off) ends its job; it ran on for 5 minutes and held up the others | harder | `hotCarLeave = 1e9` |
| A street chase's police car, crashed or not, is a stolen police car: 2 stars | harder | none (`streetKinds.chase = 0`: no such car) |
| With a tough body cargo and missions' cars take damage past a wreck's worth of knocks | harder | `upgradeBody` |

Fixed since: putting out a hot car took one frame of 60-80 ms, 50 of them the
search for a kerb through the whole city; the kerbs are now looked up once
(about 40 ms at the first need) and the car takes 4 ms (`gta_next to=hotparts`).
sf at 5 stars was slower than before these features: no single one pays for it
(turned off in groups, two runs each: 46-50 fps, the runs' own spread), it's
mostly the garbage clean-up going through a bigger live heap (10.6 MB, 8.6
before). Now 53-54 fps, the old version 49.5-52.2: fewer clean-ups with 3
stars or more (`gcEveryChase`), sirens read the traffic once a frame.

Open: nobody has played it all together by hand; London only had a few of the
scenarios on the merged branch.

## Rampages (gta-rampage branch, 2026-12-28)

`rampage.lua`, places in `rampagespots.lua`; switch `rampage`. Four markers a
city (a skittle, a bomb; orange on the map), U in your car starts one:

- **Skittles**: knock 8 to 12 people over in 45 s. They go flying (their
  ragdoll is thrown, `rampageFling`), no blood, and get up again.
- **Demolition**: wreck 5 or 6 cars in 60 s, run into at 8 m/s or blown up;
  each counts once.

Line 2 has the clock and the score. The clock runs on after the goal, for the
best score (career file, `ramp_<id>`). U during a run, or up to 15 s after it:
back at the start, with the damage the car had when you first began. None
starts with stars, during a mission, police work or a job, and none of those
starts during one. A bust, WASTED, the reset and the level's end stop it; on
foot the clock runs on.

Nothing new looks for people or cars: `wanted.lua` tells of each person and car
yours hits, `boom.listen` of explosions. So with `wantedStars = false` there
are no rampages.

| Change | Easier or harder | Switch |
| --- | --- | --- |
| New cash, once each: $500 Skittles, $750 Demolition; $2500 a city | easier | `rampage`; `pay` in rampagespots.lua |
| During a run, and 2 s after its clock, hitting people and traffic is no crime, in both kinds. Ramming cops, shots and explosions are | easier | `rampageFree`, `rampageFreeAfter` |
| Your own car doesn't catch fire during a run (as on other jobs) | easier | none (`rampage`) |
| U again takes off the damage done since the first start | easier | none (`rampage`) |

Measured: well under 0.1 ms a frame in rampage.lua, all the markers' drawing
0.1 to 0.16 ms at one, about nothing in a run. (The clock used counts whole
ms, so these are averages over some 450 frames.)

The goals come from a driver with real keys who heads for the nearest one: 7 to
17 in Skittles and 5 to 11 in Demolition in sf, 11 to 12 and 7 to 9 in London.
Nobody has played them by hand yet, so goals and times are a first guess.

## Character in the missions (gta-contacts branch, 2026-12-28)

`contacts.lua`: words on line 1, nothing else. Switch: `contacts` in
`config.lua` (its last block has one for each part). Tests: `contacts
to=<mode>` (docs/testing.md).

- **Who**: Robin (1), Nigel (2, 6), Mags (3, 5, 10), Keith (4, 8), Vera (7),
  Milo (9). Someone who gets in is any stock pedestrian, so no line says he
  or she, or anything about looks.
- **Before**: the hint "M: mission 1, Running late" is followed by the contact
  ("Robin: I'm late. Drive me?") and the job ("Lift, on a clock (M: take
  it)"). M for a mission you haven't been told about on this level shows the
  job instead of starting it; M again takes it. So M starts a mission with one
  press or two; `contactAsk = false`: always one, as before.
- **During**: one to three lines, some seconds into a part of the mission,
  each once a level. None with stars, so 3, 4, 5, 8 and 10 say little; none
  during a rampage either (`rampage to=contacts`).
- **After**: a line when it's done, failed or given up; none after BUSTED /
  WASTED. It comes 7 to 11 s later: the pay, "they've lost you" and the car
  order that comes back hold line 1 until then. The hint for the next mission
  waits for it (about 3 s later than before).
- **Fares**: a passenger's remark 7, 32 and 70 s into the ride and after a
  knock of 4 m/s (at most every 15 s); none is used twice before all were.

**Line rules**: 30 characters at most; a line whose moment finds line 1 taken
is dropped, never queued. They are hints, the lowest kind: a mission's message
goes over one at once and it doesn't come back. Line 2 (the way, the clock) is
put back at once. The job after the first M answers a key, so it shows at once.

**Difficulty changes**: none. No rule, clock or pay is touched. The first M
only tells, so a mission's clock can start one key press later.

**Cost**: under 0.01 ms a frame (looked at 4 times a second).

**Known limits**: many lines are dropped in a busy city, on purpose; the
replay picker (all missions done) gives no job text; the autotest turns
`contactAsk` off for every scenario but `contacts` and `play`.

## Play-test 31 fixes (gta-next branch, 2026-12-28)

Two testers, San Francisco and London. Each bug was seen again first, in the game
or in the testers' pictures; the check for it is `gta_next to=pt_<mode>`
(docs/testing.md).

- **Old hints** came back on line 1 after they stopped being so (`pt_hints`). A
  message cut short comes back once at most, and not once its key is dropped.
- **Line 2 went blank** under and after a line-1 message: the game blanks it.
  `hudline.lua` puts it back in the same frame, for everyone (`pt_line2`).
- **On foot with a car order** line 2 names the car, not the way to the garage
  (`pt_order`).
- **A mission's stop**: once you've been in it, 8 m further still counts
  (`missionStopSlack`); with stars line 2 says "Here: lose the cops first", and
  line 1 only once (`pt_stop`). Line 2 begins with a capital with stars too.
- **At a garage** you get out on the pavement's side, and a car delivered puts
  you on the pavement (`exitToPavement`, `pt_exit`).
- **The corner of the HUD**: the cops' marks stay below health and vest; the
  nitro is there too, no longer on the car's bumper (`pt_corner`).
- **Words**: the news tells only how the last chase ended; "Stop! Thief!" isn't
  covered by a garage's offer (`pt_words`). Buying a car says "It replaces your
  ..."; at home U all the way round gives you your own clothes back (`pt_kept`).
- **After a bust** your own car no longer also stands where you left it
  (`respawnOneCar`, `pt_onecar`).
- **Queues through green lights** (`pt_queue`): a car you leave in a lane, and
  every garage's ring is in one, stops the traffic behind it, and then the
  junction before it. After 2 minutes 5 cars (sf) and 9 (London) stood there;
  none now. `leftcars.lua` puts such a car on the pavement beside it once
  you're 60 m off (`leftCarAside`). Closer than that it still blocks its lane.
- **play.ps1 -Start** no longer deletes the files of another session's game,
  and commands go only to a game this checkout started.

Not fixed: yellow text on a yellow or white car (the game draws lines 1 and 2,
and Lua can't set their colour); the box truck's camera shows mostly roof.

**Long runs** (`chaos to=11`, 11 minutes of random keys, each city): no freeze
(never more than about a second between two marks of 60 frames), 50 to 55 fps
from start to end. The game's memory grows by 35 to 55 MB in that time, and by
43 to 51 MB with 0.3.20's Lua, so that isn't new. One of two runs in London
logged the known `cityLevel::GetNeighborCount` exception (a cop's route search
in the hook, needs C++); the game went on. "parked car moving" comes up with
0.3.20's Lua too, more often.

## Crash dents (dents branch, 2026-12-28): a prototype

Your car's bodywork gives way where it is hit, builds up over several hits and is
whole again after a repair or a reset (`dents = false` turns it off; needs the
hook of this branch). Checked with `dents` on the Mustang, the Ford truck and the
Beetle.

- Good: three or more hits on the nose look like a crashed car; no cracks between
  panels, glass and lamps go along, no wheel through the metal.
- After 10 to 25 hits some corners are torn into spikes and the wheel arches gape.
- Weak: one hit, even at 30 m/s, is a bent grille or bumper; a hit on the side
  or a corner hardly shows (the doors have almost no points to move). The front corners stay
  out like wings, because the tyres are behind them.
- A dent takes 0.05 ms, the scratched paint with it 5 to 25 ms in that one frame
  (`dentPaint = 0` saves it). No change in the frame rate.
- Open: bumpers and mirrors that can break off don't move with the body; a car
  you leave behind stands there undented; cops' and traffic cars have none.

### Second round (dents-2 branch, 2026-12-30): sides, tail, no hitch

On since 0.6.0 (`dents = true`, the player's yes). Needs 0.6.0's hook.

- **The drawn copies' big panels are cut up** (`dentPiece`, 0.24 m; more on
  long cars): the Mustang's body goes from 297 to 2944 vertices, so doors cave
  in instead of not moving. Neighbouring points move alike (smooth noise), so
  corners no longer tear into spikes. A flat hit takes the whole end or side in.
- Stronger: `dentPer` 0.03, `dentMaxHit` 0.45, `dentMaxDepth` 0.60,
  `dentMaxSide` 0.32, `dentMinHit` 3.5.
- **Scratches come over several frames**, about 1 ms each at most (was 5 to 12 ms
  in one frame). A dent takes under 1 ms (one of about 100 took 14 ms, not
  explained), the car's first one 3 to 4 ms more. 60 fps dented and repaired.
- Checked: Mustang (all angles, 25 hits), Beetle, F-350, police car, bus;
  repair, reset, swapping cars, four cameras, traffic, both cities, `dents =
  false`; the regression set with dents on, 10 of 10.
- The old "side" test never hit the wall: a parked car was in the way, and
  the angled hits were photographed from the wrong side. Both mended.
- Open: now and then (1 of 4 `swap` runs; the first round had it too) a crash
  that wedges the car against a parked one is reported as a light scrape and
  leaves nothing. Bumpers and mirrors that can break off still don't bend; other cars don't dent.

## Mouse camera in cars, W A S D (feel branch, 2026-12-28)

Needs the hook of this branch (without it both are off). Dents are off here
(`dents = false`): not decided yet.

- **The mouse turns the camera round the car** (`mousecam.lua`, `mouseCam*` in
  config.lua): sensitivity, invert Y, elevation -3 to 65 degrees. Without the
  mouse it goes back behind the car: starts after 1.8 s at 8 m/s, 1.4 s at
  21 m/s; never while parked. Driving backwards it looks backwards (there after
  1.6 s; the game's own look-back took 3.3 s and is off meanwhile). It stays in
  front of walls and the ground.
- Near, far and wide cameras. The dashboard and first person stay the game's:
  the mouse doesn't turn them. It is held in every view while you drive
  (since the driving round), so a click can't land beside the window.
- With the gun out the camera goes 25 degrees to the side at most
  (`mouseCamGunYaw`): the car still shoots where it points, and the crosshair
  stays in view. The left button shoots from the car as F does (`mouseClick`).
- While busted and wasted, in the
  pause menu, on the full-screen map and with another window in front the mouse
  is let go.
- **W A S D** drive and walk next to the arrow keys (`wasd`). What the game had
  on them moved (`wasdMoved`): wide angle W to 6, shift up A to 1, next
  checkpoint S to 9, dashboard D to 7. No key of the mod is on W A S D.
- Checked with real keys and mouse (`mousecam`), sf, some of it in London in a
  bus. 60 frames a second with and without (the game's limit); the Lua part
  takes 0.007 ms a frame, the five rays while turned 0.05 ms.
- Not tried: full screen, a person's own mouse, races, wheels and joysticks,
  mouse steering, 9 for the next checkpoint.

Easier or harder: how the car drives, aims and shoots is the same. A little
easier: you can look round for police while driving, and you see behind you
sooner in reverse. A little harder: with the gun out you can't look behind with
the mouse (Left Ctrl still does). `mouseCam = false` puts it back.

## Mouse camera, running and aiming on foot (feel branch, 2026-12-28)

`footcam.lua`, `foot*` at the end of config.lua; `footMouse = false` is 0.4.0.
Needs the hook of this branch, without it it is off.

- **Camera**: the mouse turns it round you, -35 to 65 degrees, and it stays
  there. It stays in front of walls and the ground; a post, a tree or a car
  between it and you counts after 0.35 s (`footMouseHidden`), so what only
  passes doesn't yank it. It keeps 0.65 m from a wall beside it, and goes over
  the left shoulder when the wall is on the right. With a wall or a car right
  behind you it is over your head and you don't see yourself.
- **Running**: W A S D and the arrows are directions in the picture, eight of
  them. You turn that way (180 degrees in 0.3 s) and go. Jumps go the way you
  went, dives to the picture's left, or right with a right key held.
- **Gun out, and in first person**: you face the middle of the picture, step
  sideways and backwards. The stock people have no sidestep: shown is the walk
  or run with the hips and legs turned the way you go, played backwards when
  that is behind you. Standing, the feet follow after 50 degrees.
- **Shooting**: left click or F: the first one draws, held it repeats. With the
  mouse the shots go to the middle of the picture (white cross); a target
  within 12 degrees of it (people 7), or with any part of it in the middle of
  the picture, is taken by itself (red cross, a dot stays in the middle). Before, and still without the mouse: 25 and 14 degrees off
  the way you face, level. Range, rate and damage are the same.
- **Nobody touches the mouse**: the same directions, but the camera comes round
  as you run to the side and behind you 0.6 s after you stop. DOWN runs at the
  camera. LEFT alone runs a circle; before, it turned you on the spot. With the
  gun out LEFT / RIGHT turn you as before. The first real mouse movement ends
  this until the level is left (`footMouseUsed = true`: from the start;
  `footFollow = false`: it never comes round by itself).
- **In and out**: the shot across the car is as before; without it (stars,
  jumping out) and getting in, the picture glides over 0.45 s.
- Cost: the camera 0.55 ms a frame (before: 0.13), a frame 19.6 ms against
  19.2 walking, 20.0 with the gun out.
- Not tried: a person's own mouse, full screen, joysticks, buses and lorries
  behind you, races.

| Change | Easier or harder | Switch |
| --- | --- | --- |
| Turning to a target: hit after 0.4 s against 0.8 (a car), 0.6 against 1.7 (a person), by a test that knows where it is; as many hits (10 of 16, 11 of 16) | easier | `footMouse = false` |
| The narrower cone: you must follow somebody who walks across (aimed once and shot 0.7 s later: 2 of 5 missed, with 14 degrees 0 of 4) | harder | `footMouseCone = 25`, `footMousePedCone = 14` |
| Anything of a car or person in the middle of the picture counts, however far off its centre is: six shots at a car 5 m off all missed before | easier | `footMouse = false` |
| Shooting while you go sideways, looking round without turning | easier | `footMouse = false` |
| Gun out, running backwards at 0.55 and sideways at 0.75 of the speed; backwards was full speed, turned round | harder | `footAimBack = 1`, `footAimSide = 1` |
| Turning round takes 0.3 s; before about 1.2 s going by `footTurnRate`, not measured | easier | `footMouse = false` |

## Aiming arm and pistol (aim-arm branch, 2026-12-30)

`aimarm.lua` and the hook's `Aim`, `Gun` and `Muzzle` (C++); in since 0.7.0,
`aimArm = false` turns it off. Needs 0.7.0's hook.

- **You**: gun out on foot, the right arm is bent after the walk is posed, so
  the pistol points at what you aim at; it kicks with a shot, and the flash
  comes from the muzzle. The arm hangs when you run without shooting, jump or
  dive. Seen in first person too.
- **The officer on foot**: has his pistol out from 2 stars and points it at you
  within 14 m while the police see you. He never shoots.
- Looks only: range, rate, damage and aim are the same. Frame rate 52.7 with
  the gun away, 51.8 with it out.
- Open: C on foot can show the parked car for up to a second before the view
  changes (older than this).

## The carjack (carjack-anim branch, 2026-12-31)

`jackanim.lua` and the hook's `Turn`, `Reach` and `Straight` (C++). Needs
0.8.0's hook; `jackAnim = false` turns it off.

- You run to the door, reach in, pull the driver out through the window and
  climb in: 1.35 s and the run there. With stars the moves are squeezed into
  the old pause (0.6 s) and can't be skipped; without, E or a fresh press of
  the accelerator puts you in at once.
- Vans, buses and lorries (taller than `jackAnimTall`) are entered at the
  cab, a limo (longer than `jackAnimLong`) at its front door.
- A reset in the middle lets the driver go, puts your feet back on the ground
  and a police car back on duty.
- Changing the view on foot: the game's blend to the car's camera is cut off
  in the next frame.
- Known: the doors stay shut (next round), and arms and legs can poke through
  the body for a moment.
- Tests: `jackmoves`. `carjack_flee` counts a driver's time on the road from
  when you let go, and runs without street events: a runaway rammed the
  test's car once.

## Opening doors (car-doors branch, 2026-12-31): one car first

MM2's cars have no doors: the hook (`vehCarDoors`, cardoors.cpp) cuts one out
of the body along an outline from `doors.lua`, when it is first opened, and
draws it turned on its hinge with a dark cabin behind it. The Mustang Fastback
(`vpbullet`) and its traffic copy have an outline. `doors = false` turns it off.

- Your own car, one you left, a carjack: you stop just behind the door's swing,
  pull it open, (drag the driver out past it,) climb in, and it shuts behind
  you. Getting out is the same backwards. Jumping out throws it open.
- With stars your own car is entered and left at once, without the door, as
  before; a carjack's moves still fit in the old pause.
- A car on its side or roof, no room beside it, or a car without an outline:
  as before.
- A dented car's door opens with its dents.
- Taking a traffic car put its physics where its body was drawn, so it jumped
  by its centre of gravity (0.17 m for the Mustang, now 0.015 m).
- Known: one door at a time (from the passenger's side the driver still leaves
  through his shut door); the cabin is plain dark boxes; the window is painted
  on, so it stays dark; the shadow shows no open door.
- Another car needs its outline, hinge and cabin in `doors.lua`, no new hook.
- Twelve more (more-doors branch, 0.10.0), about half of the traffic in both
  cities with the Fastback: taxi, US sedan, compact, both SUVs (plain
  bodies: no door is painted on, theirs is a front door where one would be),
  the police car, Mustang GT, New Beetle and its Cup car, both Minis, the
  Cadillac. Each has its own seat (`seat`, `sit`), 0.93 m under its roof.
- Not the Audi TT and the DB7: a second wall behind their skin (`carbottom`,
  0.42-0.52 m out) is cut along with the door and swings out with it. The hook
  would have to leave faces that far behind the skin in the body.
- A police car you stole was lifted to 0.60 m and dropped (0.62 m measured,
  now 0.03): the lift is for cars sunk into the ground, `copStealSunk`.
- Known, the Fastback too: the tallest pedestrians' hair shows through a low
  roof, and the feet show under the sill for a moment on the way out.
- Tests: `cardoors`, `cardoors_calm`; the old far-side shot's tests (`ecam_*`,
  `ff_blend`) run with `doors = false`.

## GTA-style driving (feel branch, 2026-12-28, tuned with real keys 2026-12-30)

`drivefeel.lua` and the hook's `driveFeel` (C++); `driveFeel = false` is
0.4.0's driving, every part has its own switch. Your car only: police, traffic
and opponents never get it. Needs the hook of this branch.

Driven with real keys by the test tools (`drivefeel` without `soft`, the chase
autopilot, short drives by hand with `play.ps1` in both cities). No person has
played it yet: how it feels is still open.

- **Steering** (`feelSteer`, keyboard only): 0.28 s to full lock and 0.12 s
  back; stock measures about 0.25 and 0.12 s. Less lock only near top speed
  (0.45 of the car's own at 45 m/s, but still 0.9 of it at 20).
- **Slides** (`feelSlide`): Space and an arrow swing the tail round. With the
  arrow and the gas held it hangs at about 42 degrees, without the arrow it
  comes straight, against it sooner, and it doesn't swing out the other way.
  In a slide the car is pulled round towards its nose (`feelTurnGrip`).
  Slides you didn't start are caught.
- **Brakes** (`feelBrakes`): 0.35 of the tyres' grip on top.
- **Landing** (`feelLand`): levels out in the air.
- **Roll help** (`feelRoll`, `feelRollHelp`, `feelRollFrom`): was taken out
  because a car put on two wheels came down without it, and is back because of
  house fronts: driven into a wall at 12 to 45 degrees the Mustang climbed it
  past 70 degrees in 17 of 45 tries and stayed on its side in 10 (stock: 15
  and 6). With it: none, 59 degrees at most (`feelcheck to=wall`).
- All worked out from the car's own grip, wheelbase, length, mass and lock. The
  car's numbers are changed for one physics step and put back after it, so
  getting out, another car, upgrades and damage find the stock ones (28 of them
  compared before and after). While Space swings it or it slides, the stock
  game's own turning help is off.
- With a trailer everything turns half as fast and the throttle gives nothing
  back. Not tried: no car with a trailer was driven.

What real keys changed: at 20 m/s it had turned only two thirds as far on the
arrows alone as stock (now the same); a swerve ended 3 to 4 m wider than
stock, because the steering came back slowly (0.35 / 0.2 s then).

Off / on, sf, real keys:

| | Mustang (`vpbullet`) | Mini Cooper Classic | F-350 | city bus | police car |
| --- | --- | --- | --- | --- | --- |
| 0-100 km/h, s | 4.40 / 4.40 | 9.70 / 9.65 | 6.88 / 6.90 | 14.36 / 14.36 | 5.61 / 5.61 |
| most in 24 s, m/s | 59.6 / 59.6 | 43.0 / 43.1 | 45.7 / 45.7 | 34.4 / 34.4 | 60.1 / 60.1 |
| 30 m/s to 0, m | 36.0 / 22.6 | 32.8 / 25.3 | 41.7 / 24.3 | 53.9 / 35.9 | 30.3 / 20.6 |
| arrow held 1.5 s at 20 m/s, turned, degrees | 111 / 108 | 150 / 144 | 128 / 124 | 61 / 69 | 152 / 152 |
| handbrake, 150 degrees, s | 1.30 / 0.92 | 1.05 / 0.97 | 2.43 / 1.20 | 1.60 / 2.05 | 0.77 / 0.83 |
| ...turned on after letting go, degrees | -2 / 28 | 8 / 30 | 0 / 7 | 5 / 2 | 5 / 20 |
| slide held for 2 s, degrees | 3 / 42 | 6 / 37 | 22 / 30 | 15 / 41 | 8 / 35 |
| ...straight after letting go, s | - / 0.78 | - / 0.70 | 0.15 / 0.70 | 0.40 / 0.87 | 0.28 / 0.70 |
| full lock near 40 m/s, most slide | 29 / 1 | 10 / 4 | 74 / 8 | 2 / 1 | 32 / 3 |
| swerve at 25 m/s, most to the side, m | 5.1 / 5.8 | 5.7 / 6.5 | 6.7 / 5.9 | 3.7 / 4.7 | 6.5 / 5.9 |
| lands leaning (28 degrees before), degrees | 28 / 12 | 28 / 7 | 28 / 9 | 28 / 6 | 27 / 13 |

(The Mustang column of 2026-12-28 was another car, `vpmustang99`.)

**Corners with a flick of the handbrake** (`drivefeel to=corner`): 90-degree
turns into side streets 14 to 21 m wide, Space for up to 0.45 s, six corners
or more a run. Made = in the street, nothing hit at 6 m/s or more.

| | off | on |
| --- | --- | --- |
| 14 to 19 m/s, Mustang (sf, London), Mini, F-350, bus | 31 of 35 | 36 of 36 |
| 24 m/s, Mustang, turning in 19 m before the middle | 11 of 12 | 11 of 12 |
| ...24 m before | 10 of 12 | 9 of 12 |
| ...28 m before | 6 of 12 | 9 of 12 |
| arrows alone, 20 m/s, Mustang | 4 of 6 | 6 of 6 |

So with good timing stock makes nearly all of them too. What the new driving
forgives is turning in too early. The time through the corner is the same
(within 0.1 s, the bus 0.3 s slower). At 24 m/s (86 km/h) it is not "nearly
always". A flick slides only 8 to 22 degrees; the big slides come from holding
Space and the arrow.

The camera in a slide: about 30 degrees behind the way the car goes, on one
side, and it comes across smoothly when the slide changes sides; stock's does
the same. The new street is in view before the car is straight.

**Chases** (`stars_run`, 3 stars, same seeds, the time to lose them): no
easier or harder that can be measured. **At 5 stars** (`_close_pin_hard`, seeds 1
to 6 in both cities) the pilot got away 12 times of 12 within 150 s with
`driveFeel`, 9 of 12 without. The times of those that got away are alike (82 and
89 s on average), so it may be easier; twelve runs don't prove it.

| | off | on |
| --- | --- | --- |
| sf, `_hard` pilot, 5 runs, s | 35.2 | 36.7 |
| London, `_hard`, 4 runs, s | 52.4 | 65.4 |
| ...walls hit in the 4 | 6 | 5 |
| ...average speed, m/s | 22.8 | 24.4 |
| sf, careful pilot, 3 runs, s | 40.8 | 40.2 |

All were got away from. The times hang on the route taken, which differs from
run to run, so four or five runs don't separate them. The autopilot had to
learn the new steering first: tapping the arrows in stock's short pulses it
hit 16 walls in London instead of 6. A player used to stock may do the same at
first. A person who uses the brakes and slides may well find chases easier.

**Timed drives** (`job_route`, sf, off / on, one run each): to the downtown garage
77 / 78 s, to the docks 40 / 35 s. The same autopilot: no difference to speak of.

- Frame time as before (16.7 ms, the game's limit).

| Change | Easier or harder | Switch |
| --- | --- | --- |
| Stops in 0.6 to 0.8 of the distance | easier | `feelBrakes = false` |
| Full lock at speed doesn't spin the car | easier | `feelSteer = false` |
| Turning into a side street too early with the handbrake still works out | easier | `feelSlide = false` |
| Steering builds up a little slower: a swerve at 25 m/s and more ends up to 3 m wider in the Mustang | harder | `feelSteerBuild = 0.05`, `feelSteerBack = 0.05` |
| Slides are held and caught by themselves, also when a police car knocks you round | easier | `feelSlide = false` |
| A half turn with the handbrake runs on 20 to 30 degrees after you let go (truck and bus 2 to 18); stock mostly stops within 10 | harder until you know it | `feelSlide = false` |
| The bus takes 2.0 instead of 1.6 s for a half turn, the truck 1.2 instead of 2.4 | harder, easier | `feelSlide = false` |
| Slides cost hardly any speed: after 1.6 s from 22 m/s 21 m/s are left, stock 11 | easier | `feelSlide = false` |
| Cars no longer climb walls and lie on their side there | easier | `feelRoll = false` |
| Getting away at 5 stars: 12 of 12 instead of 9 of 12 | maybe easier | `driveFeel = false` |
| Jumps land flatter | easier | `feelLand = false` |
| Left click in the car fires | neither | `mouseClick = false` |

Nothing in chases or clocks was changed to make up for it.

## Review of the feel branch (2026-12-30)

Five faults, each seen with real input before and gone after (`feelfix`,
`raw_window`):

- After Options > Graphics > Done the mouse no longer turned the camera (hook:
  raw input is now asked for again in the new window).
- E, an arrest or a carjack while sidestepping left the hips turned (up to 90
  degrees) through the whole shot.
- With the mouse as the game's control device its left button walked and shot.
  Now it only walks; F shoots.
- E at a car while running with the gun out: you slid up to 4 m through the
  car while reaching for the door. Now you stay where you are.
- A handbrake put on W, A, S or D did nothing while held (hook): the key that
  stands in for it (A: 1) works it now.

"Parked car moving" in the random runs isn't from this branch: with master's
scripts, 9 minutes in each city, it comes too. The car is wedged against
something and shakes on the spot: `Velocity` says 2 to 9 m/s for up to 13 s,
its place changes by 0.0 to 0.3 m (once, in London, it then came free and went
7 m). `chaos` fails now only when it has gone more than 3 m.

None of it changes the difficulty. Left as it is: getting out with the camera
shot is a cut, with one frame from the wrong place in it (updating the camera
at once didn't help); with a wall right behind you the camera is over your
head.

## Easier or harder: everything on gta-next against 0.3.20

The whole list, with the switch that puts each one back. Where the branches'
sections above say less, this table counts.

| Change | Easier or harder | Switch |
| --- | --- | --- |
| **On foot** | | |
| Traffic and people round you however far from your car: always a car to take | easier | `footCity = false` |
| ...and more witnesses | harder | `footCity = false` |
| Out on the pavement's side at a garage, not into the lane | easier | `exitToPavement = false` |
| Gun out at 3 stars or more: only an officer or a car beside you arrests you, after 4 s | easier | `bustFair = false` |
| **Being caught** | | |
| Bail: $100 a star and 10 % of your cash (that part $1000 at most), half in a mission | harder | `bustFee = false` |
| Hospital: $100 and 5 % (that part $500 at most), half in a mission, free after drowning | harder | `wastedFee = false` |
| The car given back can be one you stole and kept, and lasts between games. Sold on an order, a bust gives it back again | easier | `homeKeepCar = false` |
| Your own car isn't also left where it stood: one car less to use or sell | harder, a little | `respawnOneCar = false` |
| **Chases** | | |
| Marks for the cops, stars that flash while nobody sees you | easier | `hudBar = false` (`hudCopTicks = 0`: only the marks) |
| Into another car unseen: half of the time left, once a chase | easier | `heatSwap = false` |
| Roadblocks from 3 stars, sf only | harder | `roadBlocks = false` |
| At 5 stars the two farthest cops go home while one stands | easier | `roadBlocks = false` |
| E jumps out of a car at up to 45 m/s, for up to 50 health; it was refused | easier | `boomBail = false` |
| **Shooting and fire** | | |
| Traffic and police cars you go on shooting explode: up to 70 health beside one | harder | `boomTraffic = false` |
| An explosion a cop sees is a crime (20 heat) | harder | `boomCrime = false` |
| Your own car at full damage, outside a job, burns and explodes after 6 s; the game mended it in 3.5 s | harder | `boomOwn = false` |
| People run from your shots, so fewer stand in the way | easier | `boomPanic = false` |
| **Money and things to buy** | | |
| Nitro, $10000: getting away and anything on a clock | easier | `upgradeNitro = false` |
| Tough and tank body, $5000 and $10000: 0.6 and 0.35 of the damage, not for cargo and missions' cars | easier | `upgradeBody = false` |
| ...with one, cargo and missions' cars go on taking damage past a wreck's worth of knocks | harder | `upgradeBody = false` |
| Vest, $400: 50 points on foot | easier | `upgradeVest = false` |
| Perks: taxi hop, free repairs, pay-offs 30 % off, a vest after a respawn, a police car for 1 star, $500 per 5 packages | easier | `perks = false` |
| Free healing at home | easier | `home = false` |
| **Street life** | | |
| New money, one event every 3 to 6 minutes: a bag up to $300, a runaway $400, a hot car up to $3500 less its damage | easier | `streetLife = false` |
| Taking the hot car is 1 star, seen or not | harder | `hotCarStars = 0` |
| Leaving it ends its job | harder | `hotCarLeave = 1e9` |
| It doesn't burn on the way: the game stops and mends it | easier | none (`streetLife`) |
| The street chase's police car is a stolen police car: 2 stars | harder | `streetKinds.chase = 0` |
| **Rampages** | | |
| New money, once each: $500 or $750, $2500 a city | easier | `rampage = false` |
| No crime for hitting people and traffic in a run and 2 s after | easier | `rampageFree = false` |
| Your car doesn't burn in a run; U again takes off its damage | easier | none (`rampage`) |
| **Missions** | | |
| The first M only tells you what it is | neither | `contactAsk = false` |
| A stop counts up to 8 m further out once you've been in it | easier | `missionStopSlack = 0` |

Untouched: the stars' thresholds and timers, how far cops see, how many come,
their speed and guns, the missions' pay, clocks and rules, the jobs' pay.

The testers also asked for changes to the difficulty and the pace (what comes
first, mission 1's pay, health, the hospital's price, shots on foot, hiding
in a courtyard). None was made: two people's word isn't a measurement.

## A store to walk into (store branch, 0.11.0)

- One a city (`storeSpots`), at a shop front picked from the homes' survey:
  E at the door, black, a room with shelves, coolers, a counter and a clerk
  (`store.lua`). Snack, first-aid box, vest, scratch card ($13.6 back of $20 on
  average); no clothes (home's) and no ammunition (there is none to run out of).
- The room is under the street before the shop and drawn by the mod; how, and
  why that works: docs/lua-api-notes.md, "A room of our own".
- Kept out of it: stars, an officer after you, a mission or one about to start,
  a job, a hot car, a rampage; the mod's mouse camera is needed (`footMouse`).
  Inside, the jobs' clocks stand still and the city stays round the door.
- Known: a car you set on fire that blows up while you're in there can still
  give you a star, and no cop comes in after you.
- Could follow: more shops (a spot each).

## Robbing the store (robbery branch, 0.12.0)

- F in the shop draws the gun (a click never does, and the key has to come up
  before it fires), `storeRobAim` s on the clerk or a shot starts it. Clerk:
  hands up, to the till, fills the bag while the gun is on them. Settings:
  `storeRob*` in config.lua; off with `storeRob = false`, and off without
  stars (`wantedStars = false`: it would be free money).
- The crime is told at the door, as no cop comes in: `holdup` (no bag, 1 star),
  `robbery` (2), `robbery_late` (after the alarm, 3). Paid once the stars are
  gone, lost when busted, wasted or the level starts again.
- Found in the game, not by reading the code: a step from the clerk the camera
  over your shoulder looks past them, so facing them counts as aiming; the
  crosshair was under the shop's walls; the head start at the door did nothing
  on foot (chasefix.lua's grace was for cars only; it is now for both here,
  nowhere else).
- Harder or easier elsewhere: nothing.

