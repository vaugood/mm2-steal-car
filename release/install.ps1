<#
.SYNOPSIS
  Installs Modtown Madness 2 into a Midtown Madness 2 folder that already
  has mm2hook (NuHook Gold) installed.

.DESCRIPTION
  - copies the modtown hook build (dinput.dll) and the mod's Lua scripts
    into the game folder;
  - generates the traffic-car tuning under mods\ from the game's own data
    (tools\make-traffic-tuning.ps1; nothing from the game is shipped);
  - generates the traffic copies of the stock player cars and the cities'
    Cruise traffic tables with them in (tools\make-player-traffic.ps1:
    every player car that works as traffic, plus the stock traffic models
    the game leaves unused, about 2 in 5 traffic cars; -PlayerTrafficCars
    player: only the 7 cars of 0.3.x, about 1 in 5; -NoPlayerTraffic
    leaves traffic stock);
  - moves every file it would overwrite (e.g. NuHook's dinput.dll) into
    <game>\modtown-madness.install\backup\ first;
  - writes <game>\modtown-madness.install\manifest.txt and a copy of
    uninstall.ps1 there, so uninstalling removes exactly what was added and
    puts the backups back.

  Installing over an earlier Modtown Madness install uninstalls that first.

.EXAMPLE
  install.cmd
  powershell -ExecutionPolicy Bypass -File install.ps1 -GameDir "D:\Games\Midtown Madness 2"
  install.ps1 -GameDir <mm2> -SkipTuning    # no generated tuning (traffic cars can't be taken)
  install.ps1 -GameDir <mm2> -NoPlayerTraffic          # no player cars in traffic
  install.ps1 -GameDir <mm2> -PlayerTrafficShare 0.25  # fewer of them
  install.ps1 -GameDir <mm2> -PlayerTrafficCars player # only the 7 cars of 0.3.x
#>
param(
  [string]$GameDir,
  # Don't generate the traffic-car tuning (the mod then refuses to take
  # traffic cars; everything else works).
  [switch]$SkipTuning,
  # Leave the cities' traffic stock (no player cars driving in it).
  [switch]$NoPlayerTraffic,
  # Which cars join traffic: "all" (every player car that works as traffic,
  # and the unused stock traffic models) or "player" (the 7 of 0.3.x).
  [ValidateSet('all', 'player')][string]$PlayerTrafficCars = 'all',
  # Share of traffic that is the added cars (0-0.9; default 0.4 for "all",
  # 0.2 for "player").
  [double]$PlayerTrafficShare = -1,
  # Install even if mm2hook's own files look missing.
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$pkg = $PSScriptRoot
$stateName = 'modtown-madness.install'

function Find-GameDir {
  $guesses = @(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Games\Midtown Madness 2'),
    (Join-Path $env:ProgramFiles 'Microsoft Games\Midtown Madness 2')
  )
  foreach ($g in $guesses) { if ($g -and (Test-Path (Join-Path $g 'midtown2.exe'))) { return $g } }
  $null
}

if (-not $GameDir) {
  $guess = Find-GameDir
  $prompt = 'Midtown Madness 2 folder (the one with midtown2.exe)'
  if ($guess) { $prompt += " [$guess]" }
  $GameDir = Read-Host $prompt
  if (-not $GameDir) { $GameDir = $guess }
}
if (-not $GameDir) { throw 'no game folder given' }
$GameDir = $GameDir.Trim('"').TrimEnd('\')
if (-not (Test-Path (Join-Path $GameDir 'midtown2.exe'))) { throw "no midtown2.exe in '$GameDir'" }
$GameDir = (Resolve-Path $GameDir).Path
if (Get-Process midtown2 -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($GameDir + '\', 'OrdinalIgnoreCase') }) {
  throw 'Midtown Madness 2 is running from this folder; close it first.'
}

Write-Host "Installing Modtown Madness 2 into $GameDir"

# mm2hook (NuHook Gold) must already be there: our dinput.dll is a build of
# it and needs its other files (discord_game_sdk.dll, mm2hook.ar, the Lua
# loader in lua\).
$hookFiles = 'discord_game_sdk.dll', 'mm2hook.ar', 'mm2hook.ini', 'lua\main.lua', 'lua\modsystem.lua'
$missing = @($hookFiles | Where-Object { -not (Test-Path (Join-Path $GameDir $_)) })
if ($missing) {
  $msg = "mm2hook (NuHook Gold) doesn't seem to be installed: missing $($missing -join ', '). Install it first (see README.md), then run this again."
  if ($Force) { Write-Warning $msg } else { throw $msg }
}
$ini = Join-Path $GameDir 'mm2hook.ini'
if (Test-Path $ini) {
  foreach ($opt in 'EnableLua', 'UseModsFolder') {
    $line = Select-String $ini -Pattern "^\s*$opt\s*=\s*(\d)" | Select-Object -First 1
    if ($line -and $line.Matches[0].Groups[1].Value -ne '1') {
      Write-Warning "mm2hook.ini has $opt off; Modtown Madness needs $opt=1 (edit mm2hook.ini)."
    }
  }
}

$state = Join-Path $GameDir $stateName
if (Test-Path (Join-Path $state 'manifest.txt')) {
  Write-Host 'An earlier Modtown Madness install is there; uninstalling it first.'
  & (Join-Path $state 'uninstall.ps1') -GameDir $GameDir
}
# can we write here? (Program Files needs an elevated prompt)
try {
  New-Item -ItemType Directory -Force $state | Out-Null
  [IO.File]::WriteAllText((Join-Path $state 'write-test'), 'x')
  Remove-Item (Join-Path $state 'write-test')
} catch {
  throw "can't write to '$GameDir' ($($_.Exception.Message)). If the game is under Program Files, run install.cmd as administrator."
}

# Everything to put in place: relative path -> source file.
$files = [ordered]@{}
$payload = Join-Path $pkg 'game'
Get-ChildItem $payload -Recurse -File | ForEach-Object { $files[$_.FullName.Substring($payload.Length + 1)] = $_.FullName }

$staging = Join-Path $state 'staging'
if (-not $SkipTuning) {
  Write-Host 'Generating traffic-car tuning from the game data (a few seconds)...'
  Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
  try {
    & (Join-Path $pkg 'tools\make-traffic-tuning.ps1') -GameDir $GameDir -OutDir $staging 6>$null | Out-Null
    $gen = @(Get-ChildItem $staging -Recurse -File)
    foreach ($f in $gen) { $files['mods\' + $f.FullName.Substring($staging.Length + 1)] = $f.FullName }
    Write-Host "  $($gen.Count) files for mods\"
  } catch {
    Write-Warning "generating the tuning failed ($($_.Exception.Message)); installing without it. Traffic cars can't be taken over until you reinstall."
  }
}
if (-not $NoPlayerTraffic -and $PlayerTrafficShare -ne 0) {
  Write-Host 'Generating the player cars'' traffic copies from the game data...'
  $pstage = Join-Path $state 'staging-traffic'
  Remove-Item $pstage -Recurse -Force -ErrorAction SilentlyContinue
  try {
    & (Join-Path $pkg 'tools\make-player-traffic.ps1') -GameDir $GameDir -OutDir $pstage -Set $PlayerTrafficCars -Share $PlayerTrafficShare 6>$null | Out-Null
    $gen = @(Get-ChildItem $pstage -Recurse -File)
    foreach ($f in $gen) { $files['mods\' + $f.FullName.Substring($pstage.Length + 1)] = $f.FullName }
    Write-Host "  $($gen.Count) files for mods\"
  } catch {
    Write-Warning "generating the player cars' traffic copies failed ($($_.Exception.Message)); traffic stays stock."
  }
}

$backup = Join-Path $state 'backup'
$manifest = New-Object System.Collections.Generic.List[string]
$manifest.Add('# Modtown Madness 2 install manifest: <file> <md5> <backed-up 0/1>, then created folders')
$createdDirs = New-Object System.Collections.Generic.List[string]
function New-DirTracked([string]$dir) {
  if (Test-Path $dir) { return }
  New-DirTracked (Split-Path $dir)
  New-Item -ItemType Directory $dir | Out-Null
  $createdDirs.Add($dir.Substring($GameDir.Length + 1))
}
$replaced = 0
try {
  foreach ($rel in $files.Keys) {
    $dest = Join-Path $GameDir $rel
    $saved = 0
    if (Test-Path $dest) {
      $b = Join-Path $backup $rel
      New-Item -ItemType Directory -Force (Split-Path $b) | Out-Null
      Move-Item $dest $b
      $saved = 1; $replaced++
    }
    New-DirTracked (Split-Path $dest)
    Copy-Item $files[$rel] $dest
    $md5 = (Get-FileHash $dest -Algorithm MD5).Hash.ToLower()
    $manifest.Add("file`t$rel`t$md5`t$saved")
  }
} finally {
  # write what was done so far, so a failed install can still be undone
  foreach ($d in $createdDirs) { $manifest.Add("dir`t$d") }
  $manifest | Set-Content -Encoding utf8 (Join-Path $state 'manifest.txt')
  Copy-Item (Join-Path $pkg 'uninstall.ps1') (Join-Path $state 'uninstall.ps1') -Force
  Copy-Item (Join-Path $pkg 'build-info.txt') (Join-Path $state 'build-info.txt') -Force -ErrorAction SilentlyContinue
  Remove-Item $staging -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $state 'staging-traffic') -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Installed $($files.Count) files ($replaced existing ones backed up in $stateName\backup)."
Write-Host "Start the game, pick Cruise, and press E to get out of your car. To uninstall: run uninstall.cmd, or $stateName\uninstall.ps1."
