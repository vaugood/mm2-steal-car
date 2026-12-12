<#
.SYNOPSIS
  Builds the player package dist\modtown-madness-<version>.zip.

.DESCRIPTION
  The package holds only our own files (PLAN.md, "Rules for every release"):

    README.md, THIRD-PARTY-NOTICES.txt, build-info.txt
    install.cmd / install.ps1, uninstall.cmd / uninstall.ps1  (release\)
    game\dinput.dll                      the modtown mm2hook build
    game\lua\scripts\ModtownMadness\     the mod (not the test mods)
    tools\make-traffic-tuning.ps1        run by install.ps1 on the player's
                                         machine: its output is derived from
                                         the game's data, so it's never shipped
    tools\make-player-traffic.ps1        the same, for the player cars in traffic
    source\modtown.patch                 our mm2hook changes (the hook's
                                         source must be findable)

  NuHook's own files (discord_game_sdk.dll, mm2hook.ar, mm2hook.ini, the
  Lua loader and CoreMods) are not shipped: the player installs NuHook Gold
  first (README.md), the installer checks for it.

  The hook DLL is taken from the main game folder (another session may
  have installed a newer one: build-info.txt records its MD5). The mod's
  scripts come from this checkout.

.EXAMPLE
  tools\make-release.ps1                     # version from release\VERSION
  tools\make-release.ps1 -Version 0.1.1-test
  tools\make-release.ps1 -AllowDirty -OutDir dist\scratch   # a trial package
#>
param(
  [string]$Version,
  # Folder with the modtown dinput.dll (default: the main game folder).
  [string]$HookDir,
  # Build even with uncommitted changes in this checkout.
  [switch]$AllowDirty,
  # Where the staging folder and zip go (default dist\; relative to the checkout).
  [string]$OutDir
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if (-not $Version) { $Version = (Get-Content (Join-Path $repo 'release\VERSION') -TotalCount 1).Trim() }
if (-not $HookDir) {
  $common = (git -C $repo rev-parse --path-format=absolute --git-common-dir 2>$null)
  $HookDir = if ($common) { Split-Path -Parent $common } else { $repo }
}

$dirty = git -C $repo status --porcelain -- lua/scripts/ModtownMadness release tools/make-traffic-tuning.ps1 tools/make-player-traffic.ps1 mm2hook
if ($dirty -and -not $AllowDirty) { throw "uncommitted changes in the shipped files (use -AllowDirty for a test build):`n$($dirty -join "`n")" }
$commit = (git -C $repo rev-parse --short HEAD).Trim()

# the hook: must be the modtown build, not NuHook's own
$dll = Join-Path $HookDir 'dinput.dll'
if (-not (Test-Path $dll)) { throw "no dinput.dll in $HookDir" }
$dllText = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($dll))
foreach ($marker in 'SnapToGround', 'GetKeyPressCount', 'SetSpeedCap') {
  if (-not $dllText.Contains($marker)) { throw "$dll isn't the modtown mm2hook build (no '$marker'); build it with tools\build-mm2hook.ps1 -Install" }
}
$dllMd5 = (Get-FileHash $dll -Algorithm MD5).Hash.ToLower()
$hookCommit = if ((Get-Content (Join-Path $PSScriptRoot 'build-mm2hook.ps1') -Raw) -match "\`$Commit = '([0-9a-f]{40})'") { $Matches[1] } else { throw 'hook commit not found in build-mm2hook.ps1' }

$name = "modtown-madness-$Version"
$dist = if ($OutDir) { if ([IO.Path]::IsPathRooted($OutDir)) { $OutDir } else { Join-Path $repo $OutDir } } else { Join-Path $repo 'dist' }
$stage = Join-Path $dist $name
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $stage | Out-Null

function Add-File([string]$from, [string]$to) {
  $dest = Join-Path $stage $to
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  Copy-Item $from $dest
}
foreach ($f in 'README.md', 'THIRD-PARTY-NOTICES.txt', 'install.cmd', 'install.ps1', 'uninstall.cmd', 'uninstall.ps1') {
  Add-File (Join-Path $repo "release\$f") $f
}
Add-File $dll 'game\dinput.dll'
$mod = Join-Path $repo 'lua\scripts\ModtownMadness'
Get-ChildItem $mod -File -Filter *.lua | ForEach-Object { Add-File $_.FullName "game\lua\scripts\ModtownMadness\$($_.Name)" }
Add-File (Join-Path $PSScriptRoot 'make-traffic-tuning.ps1') 'tools\make-traffic-tuning.ps1'
Add-File (Join-Path $PSScriptRoot 'make-player-traffic.ps1') 'tools\make-player-traffic.ps1'
Add-File (Join-Path $repo 'mm2hook\modtown.patch') 'source\modtown.patch'

@(
  "Modtown Madness 2 $Version"
  "built:          $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
  "mod commit:     $commit$(if ($dirty) { ' (with uncommitted changes)' })"
  "hook dinput.dll md5 $dllMd5"
  "hook source:    https://github.com/Dummiesman/mm2hook commit $hookCommit + source\modtown.patch"
  "needs:          NuHook Gold 2026-08-29 installed in the game folder"
) | Set-Content -Encoding utf8 (Join-Path $stage 'build-info.txt')

# Guard: nothing from the game may be in the package.
$gameExt = '\.(ar|exe|icd|pkg|bnd|tex|veh\w*|cam\w*|asnode|csv|mtx|avi|hlp|map|pdb)$'
$bad = Get-ChildItem $stage -Recurse -File | Where-Object { $_.Name -match $gameExt }
if ($bad) { throw "game-type files in the package: $($bad.FullName -join ', ')" }
# ...nor anyone's saved progress (persist.lua writes modtown_save*.txt in the game folder)
$saves = Get-ChildItem $stage -Recurse -File | Where-Object { $_.Name -like 'modtown_save*' }
if ($saves) { throw "saved progress in the package: $($saves.FullName -join ', ')" }

$zip = Join-Path $dist "$name.zip"
Remove-Item $zip -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [IO.Compression.CompressionLevel]::Optimal, $true)

Get-ChildItem $stage -Recurse -File | ForEach-Object {
  '{0,9:N0}  {1}' -f $_.Length, $_.FullName.Substring($stage.Length + 1)
}
"hook dinput.dll md5 $dllMd5 (from $HookDir)"
"package: $zip ($('{0:N0}' -f (Get-Item $zip).Length) bytes)"
