# Testing

## Mods in this repo

| Folder | What it is |
|---|---|
| `lua/scripts/ModtownMadness/` | The mod: on-foot free roam (prototype). Tunables in `config.lua`. |
| `lua/scripts/ModtownProbe/` | Manual test panel (F10 in Cruise). Logs to `modtown_probe.log`. |
| `lua/scripts/ModtownAutotest/` | Unattended test runner. Inactive unless `MODTOWN_TEST` is set. |

## Running the game

- `launch.cmd`: play/dev launch (`-nomovie -windowed`), no log capture.
- `tools\run.cmd [game options]`: launch, wait for exit, save that run's logs
  to `logs\<timestamp>\` (game logs, our logs, `mm2hook.ini`, Windows
  crash/hang events, `run-info.txt`). Notes when the window stops responding.
- `tools\run.cmd -CaptureOnly [-Minutes 30]`: save logs from a run started
  some other way.

## Unattended tests

```powershell
tools\run.cmd -Test onfoot
powershell -ExecutionPolicy Bypass -File tools\run-batch.ps1 -Runs 'onfoot','fix_same','swap_same -noaudio'
```

Test runs don't use this folder: they run in the **test bed**
(`..\mm2-testbed`, made by `tools\make-testbed.ps1`, a copy of the game
folder), with the mod scripts of whichever checkout started the run copied
in, and save logs to that checkout's `logs\`. So git worktrees can run tests
too, and your own folder is never touched. Refresh the test bed after
changing the hook DLL, `mm2hook.ini`, the hook's Lua or `mods\`.

Every run takes a machine-wide **game lock** (`tools\GameLock.ps1`) and
also waits while any `midtown2.exe` is running, because tests press real
keys into whichever game window is in front. Runs from several sessions
take turns. The lock is held until the run's logs and screenshots are out
of the test bed (the next run clears them as it starts; releasing it before
that lost screenshots).

The autotest mod skips the menu, starts Cruise, runs the named scenario
frame by frame, logs to `modtown_autotest.log` (flushed per line, with a
heartbeat every second) and quits. `run.ps1` kills the game if that log goes
quiet for 10 s (frozen, e.g. on a fatal error), if the window stops
responding for 15 s, or on timeout. `run-batch.ps1` prints PASS / CRASH /
KILLED / FAIL / ERROR and the level that actually loaded.

### PASS, FAIL and `RESULT FAIL`

PASS only means the scenario reached its end (`finished; quitting`), unless
the scenario says otherwise: a scenario that checks its outcome logs a line
starting `RESULT FAIL <why>` (or `RESULT BUG <what>`) when the check fails,
and `run-batch.ps1` then reports **FAIL** with that line as the detail
(the first such line wins). Successful checks log `RESULT ok ...`. Other
`RESULT` lines are measurements to read, not verdicts, so still read the
log. Scenarios with verdicts so far: `traffic_yield`, `onfoot_parked`,
`wanted_busted`, `wanted_escape`, `cops_box`, `cops_block`, `foot_bust`, `foot_escape`,
`foot_hide`, `foot_seen_lost`, `e_hammer`, `cam_gc`, `exit_speed`, `cop_hit`, `parked_hill`,
`respawn_*` (also `never busted` / `never wasted`), `walk_into_car`
(`RESULT BUG`), `ped_dodge`, `carjack_*`, `stars_climb`, `stars_unseen`,
`stars_escape`, `stars_cops`, `copsteal_*`, `ped_hit_cop`, `ped_hit_car`,
`traffic_hit`, `stars_run` (sanity only: flips, launches, teleports), `foot_alongside`,
`foot_ground`.

Stealing a traffic car: the real E key goes through the carjack (only a
stopped or slow car, a pause, the driver gets out; crime `carjack`).
`api.enterCar()` from a scenario is the old instant takeover (any car within
reach; crime `car_steal`). Both count only when a cop sees it (wanted
stars), so the cop scenarios that steal with no cop around (`wanted_busted`,
`cops_box`, `respawn_busted`) make `car_steal` count unseen
(`stealAlwaysCounts`). Scenarios that steal with the real E
(`onfoot_parked`, `parked_hill`) hold the target car with `SetSpeedCap(0)`
first.
Give a new check a deliberately broken mode (`to=...`) and show that it
FAILs. **ERROR** means the runner itself failed (e.g. a file in the test
bed was still in use when the run was saved); the batch goes on.

### Choosing the city

`city=<name>` (default `sf`) sets `MODTOWN_TEST_CITY`. The autotest skips
the menu, so the level is picked by `MMSTATE.CityLocale` when the game
creates its city list (see `docs/lua-api-notes.md`); the mod sets it and
`CityName` as soon as it loads, and logs `city (mod loaded)` and
`city (game state begins)` lines with the city list, `CityName` and
`CityLocale`. `run-batch.ps1` reads `Loading level '<name>'` from the run's
`mm2.log` and reports **FAIL** (`wrong city: asked for ...`) when it differs
from the requested city, or when a passing run has no such line. (Before
this check, every London run loaded San Francisco and still showed PASS.)

Scenarios that drive call `placeOnOpenRoad`, which moves the car to a fixed
open road for the current city (`OPEN_ROAD` in the autotest: sf and
london; in other cities it keeps the car where it spawned). To add a city,
run `road_probe city=<name>`: it logs `ROAD cand` lines (clear distance
ahead/behind/sideways at each traffic car). `open_road` places the car,
screenshots it and drives 2 s ahead.

Scenarios live in `lua/scripts/ModtownAutotest/main.lua`. Run
`tools\make-traffic-tuning.ps1` once first: the traffic-car scenarios need it
(`-GameDir ..\mm2-testbed` for the test bed; back up its `mods\` and hold
the game lock while regenerating, as other sessions may be running it).
Several take a parameter through `to=` in a batch run (e.g.
`'traffic_swap to=va_bus_f'`, `'park_keys to=drivable3'`). Any run can
also override the mod's `config.lua` for that run with
`cfg=<key>:<value>[,<key>:<value>...]` (true / false / numbers / strings;
logged as `config override:` when Cruise starts), e.g.
`'onfoot cfg=ownGroundSnap:true'`, for A/B tests of a tunable.

| Scenario | Checks |
|---|---|
| `smoke` | the runner itself |
| `open_road` | `placeOnOpenRoad` for the city: screenshots, then 2 s of real throttle |
| `road_probe` | lists open-road candidates near traffic cars (for adding a city to `OPEN_ROAD`) |
| `swap_*` | `Player:ReInit` without the audio fix (`swap_manual` mirrors the manual crash sequence) |
| `fix_*` | the same with the audio fix |
| `drive_then_park`, `drive_then_freeze` | old Lua input override / pinning experiments (Lua throttle has no effect; pinning hangs) |
| `raycast` | `PHYS:Collide` around the car |
| `traffic_swap [to=car\|none]` | rebuild as a traffic car, drive and brake with real keys |
| `park_keys to=method` | which way of parking holds the car against a real held throttle |
| `traffic_remove to=method` | hiding a traffic car (`flags0` works), with screenshots |
| `onfoot` | the on-foot mod via its API: exit, enter, walk, run into a wall, turn, camera toggle |
| `onfoot_keys` | the same loop with real keys: E, walk, car stays parked, back in, drive off |
| `onfoot_traffic` | get out, take over a passing traffic car, drive it |
| `onfoot_parked [to=near_own]` | real keys: steal a traffic car, the old car stays parked (screenshot of both; the stolen car is staged at the kerb ~20 m on, out of the traffic lanes), walk back, get in, drive it; the stolen car is left parked in turn. The car to steal is >= 12 m from yours and >= 9 m from other traffic, held still by the test (`SetSpeedCap(0)`: only a slow car can be carjacked), the ped stands beside it on the side away from your car. The kerb for the stolen car is looked for 4 m to the old car's left, facing so you get out towards the old car (in sf which kerb and which way used to be a coin toss: the wrong ones left the stolen car between you and the old one, or staged it at a NaN height). The old car stands in a junction where traffic queues behind it: the walk back is sometimes hit by a car, and queued traffic is about as near as the old car when you press E (both logged: `E at the old car`, then one `candidate` line per car in reach with its score: the mod prefers your own cars, `enterOwnBonus`; before that a queued car 0.64 m off beat the old car at 1.15 m in ~1 run of 3). If a car knocks the ped down or out of reach just as it arrives, it walks to the car again (up to 3 times, logged `walking to it again`) instead of pressing E from where it landed. FAILs if E put you in any other car, the old car wasn't left parked or you didn't get back into it. `to=near_own` (broken on purpose) stands at your own car: must FAIL |
| `e_hammer [to=<n>[_cam][_slow]]` | real keys: E tapped `n` times (default 30), 1.2 s apart, at your own car parked at the kerb (ped kept on the pavement side): every tap must get you out or in exactly once, then E held 2 s must toggle once. Per tap: the game's raw key (`GetKey`, `GetKeyDown`), `imgui.IsKeyPressed`, the presses the mod counted (`api.inputStats`) and why it refused; a trace of the frames on a miss. `_cam`: a free camera handed back just before each tap (as `parked_hill` does). `_slow`: 250 ms frames for 1.2 s from each tap: passes (20 of 20) with the modtown hook's key-press counter (`ioKeyboard.GetKeyPressCount`); on an older hook, without it, it FAILs (0-4 of 20 seen), see `docs/lua-api-notes.md`, "Input" |
| `parked_probe to=<method>` | spawning an extra car from Lua (`wrapper`, `vehcar`, `+_reset`, `+_mover`), then driving into it |
| `parked_hill [to=off\|wrong_car]` | on the steepest road in the city (from the AI map: sf path 181, slope 0.347; london path 262, 0.330, a ramp in the Underground), real keys: get out (E), the player car's drift over 10 s; back in (E), drive off (UP); out again, steal a traffic car (E; one within 120 m with no other traffic within 9 m), the stand-in's drift over 10 s; drive the stolen car (UP) into it: pushed, then at rest again; get out, back into the old car (E), reverse it up the hill (DOWN: the car just left is against its front bumper). The last E is staged: the ped stands on the stand-in's kerb side by its rear half and taps only when the stand-in is nearer than the stolen car and all traffic is over `enterReach` + 5 m away (once a passing limo took that E). FAILs if stealing got you any other car, or the last E didn't put you back in the old car (same model, where the stand-in was). `to=off` turns `parkHold` off (control); `to=wrong_car` (broken on purpose) stands by the stolen car: must FAIL. Shots `hill_*` |
| `hill_probe [to=m1,m2,..]` | what holds a car on that road: each method gets a fresh start, 1 s to settle, 5 s measured. Player car: `drv3`, `drv1`, `drv1_hb`, `drv3_hb`, `idle`; stand-in: `s_none`, `s_hb`, `s_brake`, `s_hb_brake`, each optionally `@<model>` and `+kick` (a 3 m/s shove downhill) |
| `parked_menu [to=none]` | leave a car parked, end the game to the menu, quit from there (level teardown with Lua-built cars) |
| `onfoot_hit` | get hit by a traffic car (health, knock-down), then dive with the real key |
| `onfoot_jump` | standing and running jumps with real keys: peak height, distance, landing (needs the modtown hook) |
| `traffic_yield [to=off\|wrong_lane]` | stand in a traffic car's lane (real E, real keys to walk off), watched from above: it brakes, stops short, honks, drives on (with the modtown hook: its AI is speed-capped and its own horn plays; else the lag replay). The ped goes on the car's own AI-map lane line 30 m ahead, on a lane that runs straight 70 m (London roads have 4 lanes a side), and follows the car across the road until it is held, because AI cars still change lanes. FAILs unless the car is held and stopped in your lane with its bumper within `yieldStopGap` + 3 m before you walk off. `to=off` is the control (it drives through you; FAILs if held); `to=wrong_lane` (broken on purpose) stands 7 m to the side: must FAIL |
| `car_size [to=<model>[+<model>..]]` | (`yield.lua`, hook-yield) `CarSim.Size` against the car's own bound (`Instance:GetBound(0)` Max - Min): the start car, then for each model (sf default va_bus_f+va_compact_s+va_taxi_f, London va_ddbus_l+va_compact_s+va_cab_l) real E out, stand beside a traffic car of that model held with `SetSpeedCap(0)` (clear of other cars), real E in. `SIZE` lines; FAILs if any is more than 0.05 m off or none was stolen. Models with no car around are skipped. Old DLL = control (FAILs: one car behind). Shots `size_<model>` |
| `siren_yield [to=off\|nokey\|nopull\|light]` | (`yield.lua`, hook-yield) stolen police car placed 28 m behind a kerb-lane traffic car on a straight road, following with real UP/DOWN; real G at 2 s, G off at 7 s. `YIELD` lines (speed, lane-line offset, `SideOffset`, mod phase/aim, gap, AI state, cap). FAILs unless it slowed and stopped, slid >= 0.4 m towards its own kerb (when the mod aimed), and drove on after G off. `to=off` (`sirenYield` false) and `to=nokey` (no G) are controls and must FAIL; `to=nopull` (`sirenPullMax` 0) slows and stops only. The target needs 140 m of straight lane ahead (90 m after 15 s of searching, London); `to=light` takes 90 m at once, which in sf picks a van that stops short of a red light: before the hook's `RestartAfterCap` (hook-yield) it never set off again. Shots `sy_before`, `sy_yield`, `sy_over` (from above), `sy_stopped`, `sy_resume` |
| `react_probe` | holding a traffic car by writing its live matrix (the AI rebuilds it every frame) |
| `horn_probe [to=wave]` | loading/playing a wave with `AudSoundBase` (the 22k horn froze the game) |
| `hook_probe` | modtown hook bindings: brake a traffic car to a stop with `SetSpeedCap` (no creep), `PlayAvoidanceHorn` while stopped, let go; then make the nearest ped dive (`StartSequence`) and get up; shots `cap_*`, `dive_*` |
| `ped_variety` | get out four times: a new random ped and outfit each time, with screenshots |
| `ped_dodge [to=off\|stand]` | real keys: get out (E), then six times: stand 13 m in front of a walking ped (the last two: a standing one if any), facing it, and sprint at it (UP + SPACE) for 2.6 s, filmed from the side. Per try: which sequence it reacted with and how far off, that it got up again, its fastest move over 0.1 s while reacting (a snap would show), closest approach. Module stats (scan cost, stuck), frame times. FAILs unless 4 of 6 reacted, none stuck, none faster than 16 m/s. `to=off` is the control (FAILs if any reacted); `to=stand` uses only standing peds (brace, then dive). Shots `pd<n>_start/_react/_dive/_down/_after` |
| `ped_dodge_car [to=conflict]` | stock behaviour: the car is put 30 m in front of a walking ped and driven at it (UP), three times; logs the ped's AI State and sequences (they run and back away by themselves). `to=conflict`: six times, and the mod forces a dive at 27 m (shows the stock avoid AI switching off during our dive) |
| `ped_dodge_cops [to=off]` | 3 stars for 75 s sitting in the car (wanted again after each bust): peds in a chasing cop's path dive (`pedDodgeCops`); counts reactions and peds the game marks hit, shots `pdk<n>_*`. FAILs only if a ped got stuck |
| `render_crash [to=nocam\|nocops\|unsafe\|nocops_unsafe]` | 90 s in the car with 3 stars (wanted again after each bust) while the free camera is aimed at a random spot within 60 m every 1.5 s (seeded, so the same spots each run), handed back to NearCam for 0.5 s in between. Must reach the end. `unsafe` aims the old way (the control) (`SetCam` with the camera still where it was) and crashes at `vglBegin+0x45` in sf: see `docs/lua-api-notes.md`, "Renderer crash". `to=nocam`: no free camera; `to=nocops`: no wanted |
| `ped_visible` | screenshots of the third- and first-person views |
| `cam_gc [to=unsafe]` | the on-foot camera never reads freed memory: real keys, get out (E), walk (UP) 8 s while the autotest's own `luaNode` (after every mod's `onUpdate`) runs two full `collectgarbage()` cycles each frame (a LuaIntf userdata is finalized in one cycle and freed in the next) and allocates 1024 matrices 40 m above the ped. FAILs if the camera gets over 12 m from the ped, or, back in (E), the orbit camera's own target wasn't put back. `to=unsafe`: the mod's old fresh-`Matrix34`-per-frame target (the control): must FAIL. Shots `cg_*` |
| `exit_speed` | real keys: drive (UP) 1, 2, 3 s, let go and brake (DOWN, released under 1 m/s: idle, the car rolls on down that road at ~4.4 m/s), tapping E every 0.4 s; logs each E with the car's speed in m/s and `CarSim.Speed` (mph). FAILs if you got out above `maxExitSpeed` or were refused below it (0.3 m/s slack). Shots `es_out_*` |
| `cam_height`, `cam_polar` | camera experiments (the free camera's 10 m floor; the orbit camera) |
| `police_chase` | `ChaseVehicle` on the nearest cop |
| `wanted_busted` | (like `cops_box` and `respawn_busted`, it makes the steal count unseen: `crimes.car_steal.witness = "always"`) steal a car, sit still: the cops come and bust you. `COPS` lines each second (per chasing cop: distance, speed, `PoliceState`, `ApprehendState`, vehicle `State`); `RESULT BUSTED ...` with times, or `RESULT FAIL ESCAPED` / `NOT BUSTED in 60 s` |
| `cops_box [to=off]` | get out (E), steal a car, sit still: cops brake along a braking curve and stop around the car (modtown hook). `COPS` lines show each cop's `cap` (speed cap) and `tgt` (chase target); shots `cop_arrived`, `cop_overhead`, `busted_moment`. FAILs unless the first cop within 10 m is under 8 m/s, the car is shoved under 3 m and you're busted. `to=off` (no braking, the game's own chase) is the control: must FAIL |
| `cops_block [to=off\|rev\|off_rev]` | in your own car on the open road (`rev`: turned round on it), wanted, sitting still: one cop drives round the car and stops in front of it (`copblock.lua`), the others close in from behind. The bust is held off (`bustTime` 60 s) while they settle. `BLOCK` lines each second: every chasing cop's offset from the car (`ahead`, `right`), speed, `CONE`, which one blocks and its phase (pass / block / hold). FAILs unless within 25 s of the first cop arriving a cop stands (under 1.5 m/s for 1 s) in the cone ahead (4-16 m ahead of the car's centre, within 20 degrees of its facing), and the cops didn't ram (first within 10 m under 8 m/s, car shoved under 3 m). Then real UP for 3 s: FAILs unless the car runs into a cop (damage while a chasing cop is within 7 m; `RESULT drive-off` also gives after how many metres and how far it got). Then `bustTime` is put back and it must end BUSTED (at once, usually: the bust timer kept counting while it was held off). `to=off` / `off_rev` (no blocking) is the control: it FAILs when no cop happens to arrive from ahead (sf; London turned round). Where the plain box-in brings a cop in from ahead it stops in the cone too and the control passes (London as placed, sf turned round): compare with the control for the same orientation, and read the `BLOCK` lines (a blocker that came from behind shows phase pass, then block, then hold). Shots `cop_arrived`, `block_view` (chase camera), `block_overhead`, `drive_mid`, `drive_end`, `busted_moment` |
| `foot_bust [to=off]` | get out (E), stand on a pavement 100 m+ from the car, wanted: cops drive to you (not the car), stop short and bust you; FAILs unless busted in 60 s. `to=off` (cops chase the car) must FAIL (NOT BUSTED) |
| `cop_hit` | get out (E), stand in the road, wanted, cops' braking and busts off, damage 1 per m/s; when a cop within 60 m drives over 8 m/s the ped steps into its path (chasing cops otherwise stop ~5 m short). Logs health lost against that cop's speed (m/s and `CarSim.Speed`) the frame before; FAILs if not hit in 60 s or off by over 30 %. 0.97-1.00 per m/s in 3 runs (sf, London); the old mph read would have been ~2.25. Shot `cop_hit` |
| `foot_escape` | the distance rule (in-car rule; on foot only with `copSight` off, which this sets): standing still doesn't lose them (escape distance 0), running (real UP + SPACE) does |
| `foot_hide [to=road\|off]` | escaping on foot (`copsight.lua`): a straight walk from a road into a place off the road network (per city, from `sight_probe to=barriers`: sf: a raised lot near (-527, 900), reached from (-517, 949) by stairs, where the chasing cop gets held up; London: the south-west park (-419, -909), through a gap beside a building). `to=alt1..5` (sf): the other candidates tried, kept for comparison (they fail: see `HIDE_ALT`). The car is staged on the road beside it, E (real key) gets out, wanted; once a cop is close (seen within 90 m, within 70 m, or within 160 m after 30 s) run along the route (real UP + SPACE, heading set by the test; real LSHIFT jumps when held up), then stand. FAIL `stuck` when the ped gets nowhere for 3 s. `HIDE` lines each second: wanted, sight state (`seen` / `unseen .. searched ..`), last known position, and per chasing cop: distance, distance from a lane, speed, vehicle state (`st2` is backing up), what copsight sends it to (`-> lkp` / `search N` / `seen`, `via <kind> (x, z)` when re-routed, `reached`), `noprog Ns/slow Ns` (s without getting closer / s within 15 m of one spot), `tries`, and its last sight check (`SEES`, `out of range`, or `blocked@Nm(dy .. ny ..)`: where the line hit, its height against the eye and the hit normal's y, 1 = ground). `RESULT re-route:` counts cops found stuck, re-routes, road points reached, give-ups, and whether sight was lost to a blocked line or to range. Suffix `_norr` (`to=road_norr`, `to=hide_norr`): re-routing off, for before/after. FAILs unless the wanted level ends as "lost them". `to=road` (the control) runs along the pavement in plain view instead (and stands where a lamp post or railing holds it up): FAILs if you lose them; STILL WANTED passes. `to=off`: copSight off (the old rule), no verdict. Shots `wanted`, `spotted`, `escaping` (from above, you and the nearest cop), `hiding`, `searching`, `lost_them` / `busted` |
| `foot_seen_lost [to=stand]` | seen first, then lose them by breaking the line of sight (`copsight.lua`): per city a passage from `sight_probe to=passages` (`SEEN_LOST`: sf place #11 under the elevated freeway, 90 m; London place #7, 95 m; place #9, 70 m, failed: the cop drove in after the ped). The car is staged 60 m+ along the road (a cop held up behind your parked car can't see round it), E (real key), the ped stands at the passage's road end, wanted, until a cop on its level (within 4 m of height) within 70 m has seen it for 0.5 s (`SEEN` line; FAIL `never seen` after 75 s), then runs in (real UP + SPACE). `OUT OF SIGHT` line with why (`line blocked N m from` the cop, or `out of range`). FAILs unless it ends LOST THEM after at least one sighting and a loss of sight. `to=stand` (the control): stays standing where it was seen; FAILs if it ends lost (BUSTED or STILL WANTED pass). Shots `spotted`, `out_of_sight`, `searching`, `lost_them` / `busted` (from above: under the sf freeway the ped itself is hidden in them) |
| `sight_probe [to=scan\|scan20\|lines\|barriers\|passages\|nocam\|noplace\|nofan]` | sight lines and places off the road: `FAN` lines (16 sight lines of 60 m from a spot), a scan of the city for open ground 25 m+ from any lane (`OFFROAD` places, biggest first) with overhead shots of the four biggest, and in sf 400 sight lines at the spot that crashed the free camera. `lines`: 6000 random sight lines from pavements; `barriers`: from every point of the 12 biggest places, a straight walk out to a road, logged (`BARRIER`) when a car couldn't follow; `passages`: every straight walk out of the 12 biggest places (600 points), kept when it's 40 m+ long, ends 25 m+ from a lane, has no step over 0.4 m and room 1.2 m to each side, its road end is seen from 3+ road points 35-75 m off and the point 15 m in (London: 25 m) is hidden from 70 % (London: 50 %) of those (`PASSAGE` lines, best first); `scan`/`scan20`: only the scan (ground probes of 4 / 20 m). The default and `nofan` put the ped on sf's apron at (-427, 1120), which crashed the game until the mod took over the ground snap (`foot_teleport`; `docs/lua-api-notes.md`, "Ped ground snap") |
| `foot_teleport [to=<mode>[_hooksnap][@x,z]]` | the ped ground-snap crash (`docs/lua-api-notes.md`, "Ped ground snap"): get out (E, retried while the car settles) on the open road, then get the ped to a spot (sf: the paved apron at (-427, 1120), London: the south-west park) and stay 10 s; shots `before`, `after_1s`, `after_10s`, `end`. Modes: `far` (default: `api.placePed`, ~1.8 km), `short` (10 m), `car` (the car is moved there, then E), `raw` (`ped:SetPosition` from the test), `raw_nosnap`, `probe` (a 1600 m vertical `PHYS:Collide` there, no ped move: crashes, on purpose), `probe_short` / `probe<n>` (an n m probe). `_hooksnap` is the control: `ownGroundSnap` off (now the default anyway), the hook's own snap (on a hook before the snap fix, DLL d834d9b6 and older, it crashes in sf for `far`, `car`, `raw`; it passes on the fixed hook). Must reach the end (`RESULT ok still running`) |
| `foot_ground [to=<max slope>]` | (`teleport.lua`) the on-foot ped's feet on slopes and kerbs, for A/B tests of the ground snap (the default is now the hook's own snap; `cfg=ownGroundSnap:true`: the mod's). The car is put at the kerb of the steepest lane under the max slope (default 0.36: sf path 181), facing downhill; real E, then real keys: walk downhill 3 s, turn to the kerb and walk 3 s (up onto the pavement), uphill 3 s, back to the road 2.5 s (down the kerb). Each frame the feet (`api.getPosition`) against the ground under them (a ray from 1.2 m above; `FEET` lines every 10 frames, with the body's height). RESULT: frames, max above / below the ground, frames over 0.25 m off, longest run over 0.5 m off; FAILs on 5+ frames in a row over 0.5 m off. Shots `fg_out`, `fg_slope`, `fg_kerb`, `fg_pavement`, `fg_back`, `fg_end` |
| `respawn_many [to=<n>[_hooksnap]]` | the real busted / wasted respawn path (`api.forceRespawn`) n times (default 6) in a row, alternately with the respawn anchors swapped for one by the `foot_teleport` spot and with the city's own; after each, checks on foot, on the ground (within 0.3 m), full health, then runs 2 s. Shots `respawn_<i>`. FAILs on a respawn that didn't happen or a ped off the ground; `_hooksnap`: the hook's own snap (passes on any hook: these respawn spots aren't in a bad room) |
| `respawn_level [city=..] [to=[off][@x,z]]` | (`respawnfix.lua`) the car on the street at a spot (London (-278, 292), sf (-60, 30)), busted respawn (`api.forceRespawn`); ped and car must be within 3 m of the topmost surface above them (chained 10 m probes). `to=off` (no top-surface check) is the control: London FAILs (Tube platform, y -13). Shots `rl_before`, `rl_after` |
| `bust_reverse [to=up\|none\|raw_off]` | (`respawnfix.lua`) real DOWN held (car backing up), busted respawn while held; then real UP 1.5 s on foot must walk forwards, then E and UP 1.5 s must drive the car forwards. `to=raw_off` (`footRawPedals` false) is the control: FAILs (walks backwards). Shots `br_bust`, `br_walk`, `br_drive` |
| `enter_level [city=london] [to=same\|off]` | (`respawnfix.lua`) the car on the street above the Tube platform at (-279, 285), the ped on the platform 13 m below beside it in plan, real E: must stay on foot. `to=same` (ped beside the car on the street) must get in; `to=off` (`enterMaxHeight` nil) is the control: FAILs. Shots `el_before`, `el_after` |
| `bust_away [city=..] [to=off\|near]` | (`respawnfix.lua`) wanted, sitting still by sf's police anchor (London (-278, 292)) until really busted; the respawn must be `respawnBustAway` from the bust, no cop within `respawnCopClear` at +1 s, none chasing at +6 s, and a new crime mustn't bust you again within 5 s. `to=near`: no distance rule, only the cop reset. `to=off` is the control: FAILs in sf. Shots `ba_bust`, `ba_after`, `ba_crime` |
| `drown [to=pier\|off]` | (`respawnfix.lua`) sf: the ped on the pier at (-665, -800) facing the bay, real UP held: must drown (WASTED) and come back on land. `to=pier` (no key) must stay dry 16 s; `to=off` (`drown` false) is the control: FAILs (walks on the sea bed). Shots `dr_pier`, `dr_water`, `dr_after`, `dr_water_end` |
| `wanted_escape` | sitting still doesn't lose the cops (even with no escape distance), driving away (real UP) does; then their cool-down |
| `respawn_busted` | get out (E), steal a car, sit still until busted; then the respawn (on foot, health, wanted 0, own car at the kerb), walk to the car, get in (E) and drive (UP); shots `busted`, `respawned`, `driving` |
| `respawn_wasted` | get out (E), stand in front of traffic with one-hit damage while wanted; same respawn checks and shots (`wasted`, ...) |
| `respawn_probe` | logs the AI map (intersections, paths, sidewalks) for picking respawn spots |
| `chaos [city=..] to=<minutes>` | soak test: random play with real keys (drive, get out, walk, jump, dive, steal, stand in traffic, wanted); logs `CHECK FAIL <rule>` when an always-true rule breaks; give run-batch a `-TimeoutSec` above the length |
| `walk_into_car [to=own\|slide\|parked\|traffic][_off]` | real keys: get out (E), walk (UP) into your own car (`slide`: at 25 degrees), a stand-in left behind, or a traffic car stopped for you; RESULT lines: never inside its box, stopped against it (or slid along), E gets in from there. `_off` is the control (cars not solid: you walk through). Shots `before_walk`, `mid_walk`, `against_car`, `behind_ped`, `got_in` |
| `carjack_light [to=fall\|run\|held\|nodriver]` | real keys: get out (E), find a traffic car its own AI has stopped for 1 s+ (lights, a jam) with a clear walk to its driver's door (after 25 s, or `to=held`: one held with `SetSpeedCap(0)` by the test), stand 3.5 m out from the door, walk to it (UP), tap E. FAILs unless you drive THAT car (where it stood), a driver ped is within 1.5 m of the door in the first 1 s of the carjack, and it gets 5 m+ from the door within 8 s. `fall`/`run` force the driver's fall. `to=nodriver` (`carjackDriver` off) is the control for the driver check: must FAIL. Then drives off 1.5 s (UP). Shots `cj_before`, `cj_jack`, `cj_driver_out`, `cj_in_car`, `cj_after`, `cj_after2` (from above), `cj_drive` |
| `carjack_cop` / `carjack_nocop` | the same with a car within 50 m of a cop (held there by the test with `SetSpeedCap(0)`; the car too after 6 s without an AI-stopped one) / with no cop within 150 m. FAIL unless wanted (the highest level seen after the carjack: the held cop busts you ~2 s later) / not wanted. They're each other's control. The crime check is the real `crime()` (a cop within `crimeWitnessRange` 80 m with a clear line, or within `crimeWitnessAlways` 15 m) |
| `carjack_flee [to=<n>][old][nostartle][fall\|run]` | (driver-flee branch) `n` carjacks in a row (default 4) with real keys, as `carjack_light` (the crime adds no heat, so no busts in between; after each one 12 s watched from above, then E out and on to the next stopped car). Per jack: `DOOR` line (is the door on the road's centre-line side; which side the car keeps to), `FLEE` lines each second (driver phase, `ROAD` / `off road` against the AI map: nearer the road's centre line than the kerb, the kerb taken halfway between the outer lane line and the sidewalk line; the game's own `IsPosOnRoad` as `game`), `RESULT flee <n>` (time on the road, when it last was on it, distance from the centre line at the end, the route, waits for traffic, hops to the next pavement, closest moving car, put away out of sight) and `RESULT startle <n>` (peds within `carjackStartleRadius` and how many reacted). FAILs unless 75 % of the drivers reached the pavement (off the road for 1 s on end) within 5 s of the carjack, were on the road under 3.5 s in all (a fall at the door takes ~2.7 s of that) and ended off the road, and unless the drivers were on the road 2.2 s per jack or less on average. `old` (`carjackFleeKerb` off: the straight run) is the control: FAILs on the average (new: 0.7-1.8 s per jack in 6 runs, control: 2.3-7.5 s in 6; its per-jack check alone passed 3 of 4 in two runs); `nostartle`: `carjackStartle` off. Give run-batch `-TimeoutSec 400`. Shots `cj_before_<n>`, `cj_jack_<n>`, `cj_driver_out_<n>`, `cjf_a_<n>` / `cjf_b_<n>` / `cjf_c_<n>` (from above at 2, 5, 9 s) |
| `carjack_moving [to=off]` | real keys: get out (E), stand 1 m beside a traffic car doing 9 m/s+ (re-placed every frame), tap E: FAILs if you got it (or any car), or if the E wasn't seen. `to=off` (`carjack` off: the old instant takeover) is the control: must FAIL |
| `copsteal_stopped [to=off\|flee\|norespawn]` (also `copsteal_london`, the same, for `city=london`) | real keys (`copsteal.lua`): get out (E), pick the nearest police car standing still and not chasing with a clear way to one of its doors (the ped is put there: cops in Cruise stand at their spawns, often hundreds of metres off), stand 3.5 m out, walk to it (UP), tap E. Since chase-balance the target also needs a clear run to drive off in (no city hit 30 m straight ahead or 20 m at 25 degrees to either side, at the car's slope, 1 m above its centre; no traffic 12 m ahead), so the drive check tests the mod, not the parking spot (sf cop #16 is parked facing a building: it drove 15.6 m into the wall and FAILed the turn); each rejected car is logged (`no clear run ahead`), and with none clear it takes the nearest anyway (logged). Verdicts: a police car steal starts; you drive the police model where it stood (or, if the physics throws the car off its spot, at the kerb the mod puts it at: London cop #19) and it stays there 4 s; the cop's own car is at its hide spot and the cop is never in pursuit, re-targeted, speed-capped or given chasers on its car while you drive it; crime `cop_car_steal` counted, 2+ stars; the officer appears at the driver's door (1.5 m), backs off and stands watching (`to=flee`: runs 5 m+); real UP 2 s (4 m+ forward), UP+LEFT 1.2 s (turns 10 degrees+), release (slows down); then a busted respawn (`api.forceRespawn`): the cop is back on duty at its spawn. Busts held off for the drive. `to=off` (`copSteal` false) is the control: must FAIL. `TRACE` lines: the player car's first 12 frames after the takeover. Shots `cs_before`, `cs_jack`, `cs_officer_out`, `cs_in_car`, `cs_overhead`, `cs_drive`, `cs_turn`, `cs_coast`, `cs_respawn` |
| `copsteal_stopped to=probe\|noreset\|cop<n>` (copcar-polish) | `cop<n>`: steal only cop #n (sf #1 and London #19 were the ones thrown off their spot). Since copcar-polish the car must be where the cop car stood (within 3 m): thrown off and put at a kerb FAILs. `noreset` (`switchResetPhysics` false: the rebuilt car placed with `SetMatrix` only) is the control: London #19 and sf #1 FAIL (thrown 50 m / ~35 m). `probe` (eject-to-kerb off, no verdict): where the car goes, rays around the spot (`PROBE` lines, every hit with its normal), then the car is put back on the spot and 3 / 10 m to each side and traced 4 frames each. `NODE` lines (a test node after the mod's update): the car right after the takeover, before physics |
| `copsteal_siren [to=nokey\|horn]` | (`siren.lua`) steal a police car as `copsteal_stopped`, then real G (`sirenKey`): light bar and siren on (`vehSiren.Active`, police audio `StartSiren`), G: off, G: on, E: off when you get out. `SIREN` lines: light bar, active, audio object type, what the sound was told, traffic slowed. `to=horn`: the game's own horn key (H) instead (stock MM2 toggles a police car's siren with it; measured). `to=nokey` (`sirenKey` nil) is the control: must FAIL. Shots `cs_siren_before`, `cs_siren_on` (from the side), `cs_siren_on_chase`, `cs_siren_off`, `cs_siren_exit` |
| `copsteal_chasing` | get out (E), 1 star, busts held off; the first chasing cop that sits still for 1 s within 45 m of you: ped put 1 m from its body, real E. FAILs unless you drive its model, that cop stays out of the chase for 15 s (as above), 2+ stars, and another cop chases you. `CHASE` / `AFTER` lines each second. Shots `cc_before`, `cc_in_car`, `cc_end` |
| `copsteal_moving [to=fast]` | real E beside a police car doing 6 m/s+ (the test sends the nearest cop after another cop's car with a chase target 400 m ahead; the ped is re-placed 1 m beside it every frame): must be refused. `to=fast` (`copStealMaxSpeed` 100) is the control: must FAIL |
| `play` | turn-based play driven by `tools\play.ps1` (below) |
| `stars_climb [to=off]` | wanted stars (`stars.lua`): crimes seen by a cop raise the stars. If no cop is within 120 m of the start (London), the car is first moved 30 m behind the nearest cop (also for `stars_unseen to=seen`). Get out (E), steal (`api.enterCar`, the mod's steal path) a traffic car 15-60 m from a cop with a clear line to it, then ram a chasing cop that has stopped 7-22 m ahead (real UP) or behind (real DOWN), back off (the other key, 1.5 s), again. Busts and the long-chase star held off. `STARS a -> b` lines with the crime behind each, `CLIMB` lines each second (cops ahead/right of the car, `B` = backup). FAILs unless 3 stars are reached in 110 s, each step with a seen crime. `to=off` (`wantedStars = false`, the old wanted level: only the steal counts) is the control: must FAIL. Shots `stars_1..3` (the HUD's WANTED line). Give run-batch `-TimeoutSec 260` |
| `stars_unseen [to=seen\|nowitness]` | steal a traffic car (`api.enterCar`) 100 m+ from every cop: logged as a crime nobody saw, no stars 3 s later (FAILs otherwise). Controls (must FAIL): `to=seen` steals one a cop can see; `to=nowitness` sets `crimeNeedsWitness = false`. Shots `stolen`, `after` |
| `stars_escape [to=flat]` | time to lose the cops at 1 star, then (after the cool-down, 4 s here) at 3 stars, driving to and fro (real UP / DOWN, 1.5 s each) with `escapeDistance` 0 (as `wanted_escape`) and no cops at all (alert and dispatch range 0, and the game's own pursuits of a speeding player cancelled every frame: with cops, 4 of them boxed the car in at 3 stars and it stopped moving, and a stock pursuit made the flat control take 31 s), busts held off. FAILs unless 3 stars took 3 s+ longer. `to=flat` (`escapeScale` all 1) is the control: must FAIL. This checks the per-star escape time in the running loop, not how hard escaping is on real roads |
| `stars_cops [to=nobackup]` | sit still 30 s at 1 star, then 30 s at 5 stars (busts held off): `COPS` lines each second (chasing cops, `B` = backup, police-force perps and chasers on your car); per phase the most chasing at once, backup cops, closest backup, car shoved, damage (cops ram from 4 stars). FAILs unless 5 stars had more cops than 1 star, more than `MaximumCopsLimit`, and a backup cop within 60 m at the end. `to=nobackup` (`copBackup = false`) is the control: must FAIL. Shots `cops_1`, `cops_5` (from above, with the HUD line) |
| `ped_hit_cop [to=old]` | (`crimes.lua`) a cop runs a pedestrian over next to your moving car: no crime. A walking ped with clear ground along its path and to one side is picked; your car goes 6 m to that side and 8 m back and drives on (real UP); 0.3 s later the nearest cop (not chasing, 0 stars) is put 20 m behind the ped and moved along its path at 14 m/s (matrix and velocity set every frame from the test's node, after the mod), through the ped. Up to 6 peds, until the mod records a ped hit within `pedHitReach` (10 m) of your car's centre, with another car's body nearer to it than yours, while you drive at 3 m/s+ (in London that was once a traffic truck shoved onto the pavement, not the cop: the RESULT names the car). FAILs if a `ped_hit` crime came of it (or nothing was hit). `to=old` (`pedHitRule = "radius"`, the rule before 2026-12-07) is the control: must FAIL. Shots `phc_before`, `phc_hit`, `phc_after` (from above) |
| `ped_hit_car [to=nokeys]` | your car is put 12 m behind a walking ped on its path with real UP held and 11 m/s (set once): FAILs unless a ped is hit and a `ped_hit` crime comes of it (counted committed, seen or not). `to=nokeys` (no key: not driving) is the control: must FAIL. Shots `phk_before`, `phk_hit` |
| `traffic_hit [to=slow\|pushed]` | real UP from 30 m behind a traffic car the test holds still (`SetSpeedCap(0)`): FAILs unless that car (a crash into another one is logged, not counted) was hit and a `traffic_hit` crime counted in that try. Controls (must FAIL): `to=slow` starts 14 m back and keeps to ~6 m/s with UP (hits it slower than `trafficHitSpeed`), `to=pushed` shoves the car along at 14 m/s (velocity set each frame until 9 m off) with no key held. Shots `th_before`, `th_hit` |
| `foot_alongside [to=stand\|old]` | (`busts.lua`) fair busts on foot: get out (E) on the open road, stand (1 star; the nearest cop is dispatched), and once a cop chases, sprint (real UP + SPACE); 1 s in, the nearest chasing cop is held 4 m beside you at your speed (matrix and velocity set from the test's node) for 3.5 s: FAILs if busted then. Then the keys are let go with the cop still there: FAILs unless busted within 4 s. `BUST` lines every 0.5 s (bust timer, rate, nearest cop, running). Controls (must FAIL): `to=stand` (never runs: busted in 2 s), `to=old` (the rule before escape-tuning: 10 m at the full rate while you run: busted in 2 s). Shots `fa_start`, `fa_alongside`, `fa_stopped`, `fa_busted` |
| `stars_run [to=<stars>[_noram\|_nocap\|_old\|_nosight][_pin][_turn][_nospot][_close][_start<n>][_noprobe][_seed<n>][_trace][_kick\|_warp]]` | (`chase.lua`) a real chase: 4 stars (`to=1`..`5` for others), and once the first chasing cop is within 120 m (or after 40 s) an autopilot drives off with real keys (UP/DOWN/LEFT/RIGHT) like a person escaping: a route along the AI map's road graph (intersections and the paths between them), picked two legs ahead at each intersection (away from chasing cops, no U-turns, dead ends or winding narrow paths, roads not driven lately; turning off only with a cop within 60 m, else straight on), across an intersection by its centre when the paths' ends are far apart; pure-pursuit steering by key pulses (keyboard steering is all or nothing); full speed (36 m/s) braking early for the bends ahead; round traffic and cops in the way; stuck: backs out steering the nose round, three times in one spot: a route the other way; off the route: a new one. Up to 150 s, normal bust and escape rules. `CHASE` lines each second (stars, escape count, sight, bust timer, nearest cop, speed and target speed, steering), `LEG` per leg picked, `CONTACT` per cop contact, `BUMP` per other knock (traffic or wall), `WARP` per jump in position. RESULT lines: how it ended and when, time beyond the escape distance, contacts, damage; `autopilot:` legs, stuck / backed out, new routes, walls and traffic hit, stars at the start and at most, key lag (ioKeyboard.GetKey), seed; sanity. FAILs only on a flip (roof below the horizon 1 s+), a launch (8 m/s+ upwards off the car's own heading, or 2 m+ higher in the air than its take-off speed explains) or a teleport (a jump no speed explains; the game's own reset of a car stuck in the water is counted, not failed); cresting sf's hills is none of these. Controls, must FAIL: `_kick` (12 m/s upwards 10 s in), `_warp` (40 m ahead 10 s in). `_pin`: the stars stay at the starting level (`maxWanted`; without it the autopilot's own crashes and the long-chase star push a 2-star run to 4-5 stars): measure escapes with it. `_turn`: turn off the road at junctions while the nearest chasing cop is 45 m+ behind, straight on when closer (the default is the other way round: turn off only with a cop within 60 m). `_nospot`: London's `carSpotRange` off. `_close` (chase-balance): a chase already under way, to measure the chase itself (the default start gives sf a ~100 m lead with no cop in sight): the car is put on its road (slid along it so 50 m of it is behind), facing the longer way along it, and once two cops chase (or after 8 s), the two nearest are put 25 and 38 m behind it on that road (back through junctions along the most nearly straight path, on past traffic), facing it; car and cops start at 15 m/s. Shot `close_start` (from above, at the start). `_start<n>` (low-star-balance, with `_close`): start from another spot, so a city isn't judged on one road (sf 1: the flat waterfront road north of (-41.7, 25.4); London 1: (78.6, -56.4); 2-3: respawn anchors, sf 2 gave a poor start: one cop, put 9 m behind). On a road with a median (37 of sf's 428 paths) the autopilot drives the inner lane on the traffic's side instead of the centre line (sf's path 259 has posts or trees down its median: the old autopilot hit them at 22-30 m/s and wedged in most 3-5 star close runs), remembers fixed objects it hit hard (`BUMP` wall/object, jolt 6 m/s+) and steers round them like stopped cars, avoids short single-lane links, and casts rays along its route for walls (they don't see sf's median posts). `_noprobe`: no rays, median lanes or remembered objects (the old driver but for the single-lane rule), for comparison. ("Median": both inner lanes 3.2 m+ and at most 0.35 of the half width off the centre line; London has none by that rule: its wide roads put the inner lanes 6-10 m off the centre with no median, and driving them hit kerbside walls.) A `SHOT stars_<a>_to_<b>` (with the `HUD at the change` line) at each change of the stars (first 4). Combine them, e.g. `to=3_pin_turn`. `_seed<n>` repeats a run's choices (default seed: the clock), `_trace` logs a `TRACE` line a frame (steering, keys, keys seen). `_noram`: `copRamFrom` off; `_nocap`: `copChaseOver` off; `_old`: the chase tuning before escape-tuning; `_nosight`: `carSight` off. Give run-batch `-TimeoutSec 260`. Shots `run_start`, `run_<n>` (every 20 s), `run_end` |
| `respawn_anchors [city=..] [to=probe\|<n>]` | (`anchors.lua`) every police / hospital anchor of the city (`respawnSpots`) in turn: the table cut down to that anchor, the real respawn (`api.forceRespawn`: busted for police, wasted for hospital, or wasted when the last spot is within `respawnBustAway` + 50 m). FAILs per anchor unless the respawn names the anchor (not the fallback), the ped is on foot, on the ground (0.3 m), within `respawnAnchorReach` + `respawnPedAhead` of it, nothing within 40 m above ped or car (not a Tube platform, not under a bridge), not in a water room, car within 10 m. `to=<n>`: only anchor n (police first). `to=probe`: no respawns, `CAND` lines for a 6 x 6 grid of intersections (the spot an anchor there would give, its height, top surface, water), for picking anchors. Shots `anchor_<n>` (on-foot camera), `anchor_<n>_top` (25 m up) |
| `kerb_hit [to=<car>[+<car>..][@<speeds>:<angles>]]` | (`kerb.lua`, traffic-feel) driving into a kerb: a straight kerb with open pavement behind it near the open road (sf: (-567, -654), 0.15 m), then for each car (default `vpbullet+va_taxi_f+va_compact_s+va_bus_f`; `vpbullet` is the stock control, the rest are rebuilt with `Player:ReInit` as a stolen car is) and speed (10, 20, 30 m/s): a control along the road, then one try per angle (15, 30, 45 degrees to the kerb line). Each: real UP held, velocity set along the road for 1 s, turned to the kerb, released 0.1 s before the front corner reaches it. `KERB` lines: speed 0.35 / 0.6 s after release as a % of the control's, biggest 0.1 s drop, how far past the kerb line at 0.9 s (`climbed` / `BLOCKED (wall)` / `did not climb`); `KERB summary` per car. No verdict; compare cars, and the old bounds (`tools\make-traffic-tuning.ps1 -KeepBounds`) as the control. Give run-batch `-TimeoutSec 700` for 6 cars. Shots `kerb_<car>_<v>_<a>` |
| `cam_view [to=<car>[+<car>..]]` | (`camview.lua`, traffic-feel) per car (default `vpbullet+va_compact_s+va_bus_f+va_wedelivertruck_f+va_eurovan_f`) on the open road: real UP 1.5 s, DOWN to stop, then real C (change view) until the cameras come round (NearCam -> PovCam -> FarCam). `CAM` lines: which camera, its offset, where it sits from the car. No verdict: look at the shots `cv_<car>_<n>_<camera>` |
| `wanted_many city=london [to=unsafe]` | 3 stars with more cops in range than the limit: nearest cops recruited, no churn, no crash (`to=unsafe` reproduces the `StartSiren` crash) |

Steps are `{ at = frame, run = fn }`, `{ from = f1, to = f2, each = fn }`
(every frame, also given the frame number) and a final
`{ at = frame, done = true }`; `T.quit()` ends a run early. Steps run in
the autotest's `onUpdate`, which comes before the mod's (mods update in
name order). A scenario with `node = true` also gets a `luaNode` added to
the game after mm2hook's Lua node: whatever it puts in `T.nodeTick` runs
there, after every mod's `onUpdate` (`cam_gc`). Car speeds: use
`T.carSpeed([car])` (m/s); `vehCarSim.Speed` is mph.

### Real keys and screenshots

Lua can't drive the car (the game rewrites its inputs every frame), so a
scenario asks `run.ps1` for real input by logging a line:

- `KEYS down UP`, `KEYS up UP`, `KEYS tap E`, `KEYS release` (names in
  `tools/GameKeys.ps1`): sent as scan codes to the game window, which is
  brought to the front first. Presses are skipped if the game isn't in
  front, so they never land in another window.
- `SHOT <label>`: saves the game window as `modtown_shot_<label>.png` in the
  run's log folder.

Both arrive 30-100 ms late (`run.ps1` reads what was added to the log
every 30 ms; until 2026-12-08 it re-read the whole log every 250 ms, up to
~0.3 s late), so leave
about a second between the last `SHOT` and the end of the scenario.

Mod `log()` lines (`Display`) don't reliably reach the saved `mm2.log`
(the game is ended with `os.exit`); expose what a test needs through the
mod's `api` and log it from the scenario.

Limits: test windows take focus while keys are sent. Only one game can run
at a time (the game lock enforces it). Someone using the desktop during a
run steals focus again and again: each time the game pauses and held keys
are lost for a moment, so a driving run crawls (a `stars_run` sf 1-star run
with 11 "lost focus" lines averaged 5.4 m/s and was busted) and a real-E
step can miss (`respawn_many` "not on foot"). Count the `lost focus` lines
in `run-info.txt` before reading a run. `run-info.txt` also names the hook
build the run used (`hook dinput.dll md5 ...`): another session may install
a new one between runs. A log file still held open when the run is saved
(seen 2026-12-09: "The process cannot access the file", the run ended as
ERROR with its logs left in the test bed) is retried for 5 s, then copied.

MM2 stops updating while its window isn't in front, which looks like a
freeze (this was the "London load freeze": another window popped up). The
runner brings the game back to the front when its log goes quiet, and only
counts silence while it's in front.

## Turn-based play (`tools\play.ps1`)

For exploratory testing by an agent (`.claude/agents/mm2-tester.md`) or by
hand. The `play` scenario keeps the game paused (`ROOT.Paused`) between
commands; each command runs the game briefly with real keys, pauses it
again, and prints the situation plus a screenshot path:

```powershell
tools\play.ps1 -Start -City london
tools\play.ps1 step 2 UP          # hold UP for 2 s
tools\play.ps1 tap E              # get out
tools\play.ps1 look               # describe + screenshot, no time passes
tools\play.ps1 quit
```

Commands go through `modtown_play_in.txt` / `modtown_play_out.txt` in the
test bed. The game quits by itself after 10 minutes without a command.