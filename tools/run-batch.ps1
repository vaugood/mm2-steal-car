<#
.SYNOPSIS
  Run several autotest scenarios one after another and print a one-line
  result for each.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-batch.ps1 -Runs 'swap_same', 'swap_same city=london', 'swap_other -noaudio'

  Each run is "<scenario> [city=<name>] [car=<name>] [to=<mode>]
  [mode=<game mode>] [race=<n>] [cfg=<key>:<value>[,...]] [game options...]".
  cfg= overrides the mod's config.lua for that run (true/false/numbers/
  strings), e.g. 'onfoot cfg=ownGroundSnap:true'. mode= starts another game
  mode instead of Cruise (blitz, checkpoint, circuit, crashcourse) and
  race= picks the race in it (default 0), e.g. 'race_mode mode=blitz race=2'.
#>
param(
  [Parameter(Mandatory = $true)][string[]]$Runs,
  [int]$TimeoutSec = 150,
  [int]$HangSec = 15  # kill a game not responding this long (raise it while the machine is busy, e.g. a hook build: loads then hang 15 s+)
)

$root = Split-Path -Parent $PSScriptRoot
$results = @()
foreach ($run in $Runs) {
  $parts = @($run -split '\s+' | Where-Object { $_ })
  $scenario = $parts[0]
  $city = 'sf'; $car = 'vpbullet'; $gameArgs = @()
  Remove-Item Env:MODTOWN_TEST_TO, Env:MODTOWN_TEST_CFG, Env:MODTOWN_TEST_MODE, Env:MODTOWN_TEST_RACE, Env:MODTOWN_TEST_MODES -ErrorAction SilentlyContinue
  $cfgOverrides = @()
  foreach ($p in $parts | Select-Object -Skip 1) {
    if ($p -like 'city=*') { $city = $p.Substring(5) }
    elseif ($p -like 'mode=*') { $env:MODTOWN_TEST_MODE = $p.Substring(5) }  # game mode (default cruise)
    elseif ($p -like 'race=*') { $env:MODTOWN_TEST_RACE = $p.Substring(5) }  # race number in that mode
    elseif ($p -like 'modes=*') { $env:MODTOWN_TEST_MODES = $p.Substring(6) }  # mod's modesEnabled: <mode>:<bool>,... (fakemp:true)
    elseif ($p -like 'car=*') { $car = $p.Substring(4) }
    elseif ($p -like 'to=*') { $env:MODTOWN_TEST_TO = $p.Substring(3) }  # scenario-specific target car
    elseif ($p -like 'cfg=*') { $cfgOverrides += $p.Substring(4) }  # mod config: cfg=<key>:<value>[,...]
    else { $gameArgs += $p }
  }
  if ($cfgOverrides) { $env:MODTOWN_TEST_CFG = $cfgOverrides -join ',' }
  Write-Host "=== $run"
  $before = @(Get-ChildItem (Join-Path $root 'logs') -Directory -ErrorAction SilentlyContinue | ForEach-Object Name)
  # Pass game options by name: splatting an array would bind them to
  # run.ps1's positional parameters instead.
  # A runner error (e.g. a log file still in use when it's saved) ends this
  # run as ERROR, not the whole batch.
  $runError = $null
  try {
    & (Join-Path $PSScriptRoot 'run.ps1') -Test $scenario -City $city -Car $car -TimeoutSec $TimeoutSec -HangSec $HangSec -GameArgs $gameArgs *> $null
  } catch { $runError = "run.ps1 failed: $($_.Exception.Message)" }
  $dir = Get-ChildItem (Join-Path $root 'logs') -Directory | Where-Object { $before -notcontains $_.Name } | Sort-Object Name | Select-Object -Last 1
  if ($runError -or -not $dir -or -not (Test-Path (Join-Path $dir.FullName 'run-info.txt'))) {
    $detail = if ($runError) { $runError } else { 'no run-info.txt saved' }
    $results += [pscustomobject]@{ Run = $run; Level = '?'; Result = 'ERROR'; Folder = $(if ($dir) { $dir.Name } else { '-' }); Detail = $detail }
    Write-Host "    ERROR  $detail"
    continue
  }

  $auto = Join-Path $dir.FullName 'modtown_autotest.log'
  $info = Get-Content (Join-Path $dir.FullName 'run-info.txt')
  $finished = (Test-Path $auto) -and (Select-String $auto -Pattern 'finished; quitting' -Quiet)
  $lastStep = if (Test-Path $auto) { (Get-Content $auto -Tail 1) -replace '^\S+\s+\S+\s+', '' } else { '(no autotest log)' }
  $fatal = ($info | Select-String 'Exception [0-9a-f]{8} at' | Select-Object -First 1)
  $killed = ($info | Select-String 'killing game' | Select-Object -First 1)
  $unknown = (Test-Path $auto) -and (Select-String $auto -Pattern 'UNKNOWN SCENARIO' -Quiet)
  $outcome = if ($unknown) { 'FAIL' } elseif ($finished) { 'PASS' } elseif ($fatal) { 'CRASH' } elseif ($killed) { 'KILLED' } else { 'FAIL' }
  $detail = if ($fatal) { $fatal.Line.Trim() } elseif ($killed) { ($killed.Line -replace '^\S+\s+', '') } else { $lastStep }
  # A scenario that checks its outcome logs 'RESULT FAIL ...' (or 'RESULT BUG ...')
  # when the check fails: reaching the end is then not a PASS.
  $failHit = if (Test-Path $auto) { Select-String $auto -Pattern 'RESULT (FAIL|BUG)\b' | Select-Object -First 1 }
  if ($failHit -and $outcome -eq 'PASS') {
    $outcome = 'FAIL'
    $detail = $failHit.Line -replace '^\S+\s+\S+\s+', ''
  }
  # The level actually loaded. A run in the wrong city is a FAIL whatever
  # the scenario did (London runs once loaded sf unnoticed for a day).
  $levelHit = Select-String (Join-Path $dir.FullName 'mm2.log') -Pattern "Loading level '(\w+)'" -ErrorAction SilentlyContinue | Select-Object -First 1
  $level = if ($levelHit) { $levelHit.Matches[0].Groups[1].Value } else { '?' }
  if ($levelHit -and $level -ne $city) {
    $detail = "wrong city: asked for '$city' but mm2.log says Loading level '$level' (scenario: $outcome, $detail)"
    $outcome = 'FAIL'
  } elseif (-not $levelHit -and $outcome -eq 'PASS') {
    $detail = "no Loading level line in mm2.log (asked for '$city')"
    $outcome = 'FAIL'
  }
  $results += [pscustomobject]@{ Run = $run; Level = $level; Result = $outcome; Folder = $dir.Name; Detail = $detail }
  Write-Host "    $outcome  (level $level)  $detail"
}
Remove-Item Env:MODTOWN_TEST_TO, Env:MODTOWN_TEST_CFG, Env:MODTOWN_TEST_MODE, Env:MODTOWN_TEST_RACE, Env:MODTOWN_TEST_MODES -ErrorAction SilentlyContinue
Write-Host ''
$results | Format-Table -AutoSize -Wrap
