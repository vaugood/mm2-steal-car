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

The autotest mod skips the menu, starts Cruise, runs the named scenario
frame by frame, logs to `modtown_autotest.log` (flushed per line, with a
heartbeat every second) and quits. `run.ps1` kills the game if that log goes
quiet for 10 s (frozen, e.g. on a fatal error), if the window stops
responding for 15 s, or on timeout. `run-batch.ps1` prints PASS / CRASH /
KILLED / FAIL and the level that actually loaded.

Scenarios live in `lua/scripts/ModtownAutotest/main.lua`:

| Scenario | Checks |
|---|---|
| `smoke` | the runner itself |
| `swap_*` | `Player:ReInit` without the audio fix (`swap_manual` mirrors the manual crash sequence) |
| `fix_*` | the same with the audio fix |
| `drive_then_park`, `drive_then_freeze` | parking by input override / by pinning (the latter hangs) |
| `raycast` | `PHYS:Collide` around the car |
| `onfoot` | the on-foot mod via its API: exit, enter, walk, run into a wall, turn, camera toggle |

Steps are `{ at = frame, run = fn }`, `{ from = f1, to = f2, each = fn }`
(every frame) and a final `{ at = frame, done = true }`.

Limits: tests can't press real keys, so anything about real player input
(e.g. the car ignoring the player's throttle while parked) still needs a
manual check. Only one game can run at a time.
