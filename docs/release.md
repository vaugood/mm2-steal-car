# Releasing

How to build the player package and test it on a clean install (PLAN.md,
"Rules for every release").

## What a player gets

`tools\make-release.ps1` builds `dist\modtown-madness-<version>.zip`
(`dist\` is git-ignored; the version is in `release\VERSION`):

| In the zip | From |
| --- | --- |
| `README.md`, `THIRD-PARTY-NOTICES.txt`, `install.*`, `uninstall.*` | `release\` |
| `game\dinput.dll` | the main game folder's modtown hook build (MD5 in `build-info.txt`) |
| `game\lua\scripts\ModtownMadness\*.lua` | this checkout (never the test mods) |
| `tools\make-traffic-tuning.ps1` | this checkout; the installer runs it |
| `source\modtown.patch` | `mm2hook\modtown.patch` (the hook's changed source) |

Not shipped, on purpose:

- **Game files and anything made from them.** The traffic-car tuning under
  `mods\` is derived from the game's archives, so `install.ps1` generates it
  on the player's machine (`make-traffic-tuning.ps1 -OutDir` into a staging
  folder, then copied in with backups like every other file; ~230 files,
  ~190 KB, a few seconds). Without it the mod still runs but won't take
  traffic cars ("can't drive ... yet" in the log).
- **NuHook's own files** (`discord_game_sdk.dll`, `mm2hook.ar`,
  `mm2hook.ini`, `lua\*.lua`, `lua\scripts\CoreMods\`). The package is an
  mm2hook add-on: the player installs NuHook Gold 2026-08-29 first, and
  `install.ps1` refuses to run without it (`-Force` overrides). Our
  `dinput.dll` replaces NuHook's (backed up). The patch's one Lua change
  (`modsystem.lua`, honouring `onModLoaded` returning false) only matters to
  the autotest mod, so the release doesn't need a patched loader. Neither
  mm2hook repository has a licence, and the Discord SDK DLL is Discord's;
  shipping only our build of the DLL keeps the redistribution to the
  minimum the mod needs.
- `midtown2.map`, `MM2Hook.pdb`, `dinput.stock.dll`, `vendor\`, logs.
- Saved progress (`modtown_save.txt*`, `persist.lua`): the mod writes it in
  the player's game folder; the package never holds one (the scripts come
  from `lua\scripts\ModtownMadness\*.lua` only, and `make-release.ps1`
  refuses a `modtown_save*` file in the package).

`-OutDir <folder>` puts the staging folder and zip elsewhere (relative to
the checkout), e.g. `-AllowDirty -OutDir dist\scratch` for a trial package
from a feature branch; delete it afterwards.

`make-release.ps1` refuses a DLL without the modtown bindings (NuHook's own
build), refuses uncommitted changes in shipped files (`-AllowDirty` for a
test build), and fails if any game-type file (`.ar`, `.pkg`, `.bnd`,
`.veh*`, `.cam*`, ...) ends up in the package.

## Versions

`release\VERSION` holds the version the next package gets. 0.1.0
(release-package branch) was the first; 0.2.0 (polish-release, 2026-12-10)
adds the jobs, route guidance, saved progress and the pay-off (README "New
in 0.2.0"). Its zip is built by the main session after the branches of
that round are merged, from the main folder's hook DLL of that time
(`build-info.txt` records its MD5): the README's controls and known issues
were checked against the mod, not against that DLL.

## Install and uninstall

`install.ps1 -GameDir <mm2>` (or `install.cmd`, which asks) backs up every
file it would overwrite into `<mm2>\modtown-madness.install\backup\`, writes
`manifest.txt` (file, MD5, backed up or not, folders it created) and a copy
of `uninstall.ps1` there. `uninstall.ps1` deletes exactly the manifest's
files, restores the backups, removes the folders it created if empty, then
the state folder. Installing over an install uninstalls it first.

The player's saved progress (`modtown_save.txt` and its `.bak` in the game
folder) is written by the mod, not the installer, so it is in no manifest:
uninstalling (and so updating) keeps it and says so;
`uninstall.ps1 -RemoveSave` deletes it too. Test runs never write it (the
career stays in memory unless a scenario picks `modtown_save_test.txt`),
so step 5 below still compares clean. (Checked on a stand-in folder with a
manifest and a save: kept without the switch, deleted with it.)

## Testing a release on a clean install

1. `& ..\modtown-madness-2\tools\make-testbed.ps1 -Path C:\Users\home\source\mm2-cleaninstall`
   (it must run from the main folder's copy of the script).
2. Strip it to stock: keep only files whose hash matches the stock install
   (`C:\Program Files (x86)\Microsoft Games\Midtown Madness 2`) plus
   `players\`; delete everything else.
3. Add NuHook Gold as a player would: `dinput.stock.dll` (as `dinput.dll`),
   `discord_game_sdk.dll`, `mm2hook.ar`, `mm2hook.ini`, `lua\*.lua` and
   `lua\scripts\CoreMods\` from the main folder, with `lua\modsystem.lua`
   from the unpatched hook source (`git show HEAD:lua/modsystem.lua` in
   `..\mm2hook-src\Dummiesman`). Snapshot it (paths + MD5).
4. `install.ps1 -GameDir <clean>`, then in your own PowerShell set
   `$env:MODTOWN_TESTBED = '<clean>'` and
   `& .\tools\run-batch.ps1 -Runs 'smoke', 'onfoot'` (run.ps1 brings the
   autotest mod in as usual). Look at the screenshots.
5. Remove `ModtownAutotest`/`ModtownProbe` and the game's run files
   (`mm2.log`, `mm2hook.log`, `imgui.ini`, `MM2.lock`), `uninstall.ps1`,
   and compare with the snapshot: it must match exactly.
6. Delete the clean install (~490 MB).
