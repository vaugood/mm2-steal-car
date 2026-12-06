<#
  Creates (or refreshes) the test bed: a copy of this game folder that
  automated runs use, so tests never touch the folder you play from.
  Copies everything except logs, git data and the mod scripts (each run
  brings its own). Run it again after changing the hook DLL, mm2hook.ini,
  the hook's Lua files or the generated tuning under mods\.

    tools\make-testbed.ps1            -> ..\mm2-testbed (or $env:MODTOWN_TESTBED)
#>
param([string]$Path)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GameLock.ps1')
$root = Split-Path -Parent $PSScriptRoot
if (-not $Path) { $Path = Get-TestBedPath }
if (-not (Test-Path (Join-Path $root 'midtown2.exe'))) { throw "run this from the main game folder (no midtown2.exe in $root)" }

Enter-GameLock
try {
  robocopy $root $Path /MIR /NJH /NJS /NFL /NDL /NP /XD (Join-Path $root '.git') (Join-Path $root 'logs') (Join-Path $root '.claude') /XF 'modtown_*.log' 'modtown_shot_*.png' | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
  $global:LASTEXITCODE = 0
  "test bed ready: $Path"
} finally { Exit-GameLock }
