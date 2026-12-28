# Modtown Madness 2

A Midtown Madness 2 gameplay mod ("watered-down GTA": get out of your car,
walk around as a stock pedestrian, steal cars, get chased). Lua on mm2hook
(NuHook), plus a small C++ patch to the hook. Read `PLAN.md` for goals and
status, `docs/lua-api-notes.md` for what the hook's Lua API really does, and
`docs/testing.md` for the test tools.

## Layout

- `lua/scripts/ModtownMadness/` the mod; tunables in `config.lua`.
- `lua/scripts/ModtownAutotest/` unattended test scenarios (inactive unless
  `MODTOWN_TEST` is set).
- `tools/` runners: `run-batch.ps1` (scenarios), `play.ps1` (turn-based
  play), `make-testbed.ps1`, `build-mm2hook.ps1`, `make-traffic-tuning.ps1`.
- `mm2hook/modtown.patch` our C++ changes to the hook.
- The game itself (midtown2.exe, `.ar` archives, hook DLL, generated
  `mods/`) is git-ignored: it exists only in the main folder and in the test
  bed (`..\mm2-testbed`). Never commit game files or anything derived from
  them.

## Testing rules (these matter more than anything else here)

- **Verify in the running game with real key presses and screenshots**, not
  only Lua-side logs. The game rewrites inputs every frame and several hook
  objects silently ignore writes, so values read back from Lua have lied
  before. Look at the screenshots you take.
- Run scenarios with `tools\run-batch.ps1 -Runs 'name', 'name city=london'`
  (PowerShell; call it with `&`, not `-File`, when passing several runs).
  Runs use the test bed and take a machine-wide game lock: if another
  session is testing, yours waits. Never start `midtown2.exe` yourself.
- Before calling a change done, run the regression set:
  `smoke, onfoot, onfoot_keys, onfoot_traffic, onfoot_hit, onfoot_jump,
  ped_variety, wanted_busted, wanted_escape, wanted_many city=london`.
- A "PASS" from run-batch only means the scenario reached its end (and
  logged no `RESULT FAIL` line). Read the RESULT lines in
  `logs\<run>\modtown_autotest.log`.
- When something crashes, find the root cause (the crash address is in
  `mm2.log`; `midtown2.map` names game functions; hook source is in
  `..\mm2hook-src\Dummiesman`). Reproduce it with a scenario and run a
  control case before claiming a fix.
- Correct `docs/lua-api-notes.md` when a finding turns out wrong.

## Working rules

- Mod scripts and tools are fair game in a worktree. The hook DLL, the test
  bed and the main folder's game files are shared: don't rebuild or install
  the hook, or refresh the test bed, from a feature session. Ask the main
  session (or the user) if a change needs C++.
- Keep tunables in `config.lua`, keep features small and separable (every
  feature is an open loop), reuse stock game assets.
- Commit only on your own branch, in small commits that each do one thing,
  and push that branch often (`git push origin <branch>`). Only the main
  session merges, and only it pushes `master`. Never force-push.
- The GitHub repo is public. No game files or anything made from them, no
  logs or saves, no keys, nothing personal about the player (name, e-mail,
  computer). `tools/pre-push` checks every push (installed as
  `.git/hooks/pre-push`): if it stops one, fix the commit, never skip it.
