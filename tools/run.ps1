<#
.SYNOPSIS
  Launch Midtown Madness 2 from this project, wait for it to close, and save
  everything from that run into logs\<timestamp>\.

.DESCRIPTION
  The game overwrites mm2.log and mm2hook.log on every launch, and only writes
  them out fully when it exits. This script keeps a copy of each run, together
  with the probe mod's crash-safe log, the Windows crash/hang events, and the
  launch options, so runs can be compared afterwards.

  While the game runs, the script also notes when its window stops
  responding, which Windows doesn't always record.

.EXAMPLE
  tools\run.cmd                 # -nomovie -windowed
  tools\run.cmd -noaudio        # extra options are added to the defaults
  tools\run.cmd -CaptureOnly    # just capture logs from a run started elsewhere
  tools\run.cmd -Test smoke     # unattended: autotest mod starts Cruise, runs
                                # the scenario and quits (see
                                # lua/scripts/ModtownAutotest/main.lua)
#>
param(
  [switch]$CaptureOnly,
  # Autotest scenario to run unattended (sets MODTOWN_TEST for the game).
  [string]$Test,
  [string]$City = 'sf',
  [string]$Car = 'vpbullet',
  # Autotest only: kill the game if it runs longer than this, or stays
  # unresponsive for $HangSec.
  [int]$TimeoutSec = 180,
  [int]$HangSec = 15,
  # Autotest only: kill the game if modtown_autotest.log has had no new line
  # for this long once Cruise has started (the mod writes a heartbeat every
  # second, so silence means the game is frozen, e.g. on a fatal error).
  [int]$StallSec = 10,
  # With -CaptureOnly: how far back to look for Windows crash/hang events.
  [int]$Minutes = 30,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$GameArgs
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'midtown2.exe'
$defaultArgs = @('-nomovie', '-windowed')
$allArgs = @($defaultArgs + @($GameArgs | Where-Object { $_ })) | Select-Object -Unique

$notes = New-Object System.Collections.Generic.List[string]
function Note([string]$msg) {
  $line = '{0:HH:mm:ss} {1}' -f (Get-Date), $msg
  $notes.Add($line)
  Write-Host $line
}

if ($CaptureOnly) {
  # The game's real start time isn't known here (log files keep their
  # original creation time when overwritten), so look back a fixed window.
  if (Get-Process midtown2 -ErrorAction SilentlyContinue) {
    throw 'Midtown Madness 2 is still running. Close it first so its logs are complete.'
  }
  $end = Get-Date
  $start = $end.AddMinutes(-$Minutes)
  $exitCode = 'unknown (capture only)'
  Note "capture only; looking back $Minutes minutes for Windows events"
} else {
  if (Get-Process midtown2 -ErrorAction SilentlyContinue) {
    throw 'Midtown Madness 2 is already running. Close it first, or use -CaptureOnly after it exits.'
  }
  $start = Get-Date
  if ($Test) {
    $env:MODTOWN_TEST = $Test
    $env:MODTOWN_TEST_CITY = $City
    $env:MODTOWN_TEST_CAR = $Car
    Note "autotest scenario '$Test' (city $City, car $Car, timeout $TimeoutSec s)"
  } else {
    Remove-Item Env:MODTOWN_TEST -ErrorAction SilentlyContinue
  }
  Note "launching: midtown2.exe $($allArgs -join ' ')"
  $p = Start-Process $exe -ArgumentList $allArgs -WorkingDirectory $root -PassThru
  Remove-Item Env:MODTOWN_TEST, Env:MODTOWN_TEST_CITY, Env:MODTOWN_TEST_CAR -ErrorAction SilentlyContinue

  # Wait for exit, noting changes in the window's responsiveness. In
  # autotest runs nobody is watching, so kill the game on a hang or timeout.
  $wasResponding = $true
  $hungSince = $null
  $killed = $null
  while (-not $p.WaitForExit(2000)) {
    try { $p.Refresh(); $responding = $p.Responding } catch { $responding = $true }
    if ($wasResponding -and -not $responding) {
      $hungSince = Get-Date
      Note 'game window stopped responding'
    } elseif (-not $wasResponding -and $responding) {
      Note ('game window responding again after {0:N0} s' -f ((Get-Date) - $hungSince).TotalSeconds)
      $hungSince = $null
    }
    $wasResponding = $responding
    if ($Test) {
      $autoLog = Join-Path $root 'modtown_autotest.log'
      $stalled = $false
      if ((Test-Path $autoLog) -and (Select-String $autoLog -Pattern 'Cruise started' -Quiet)) {
        $stalled = ((Get-Date) - (Get-Item $autoLog).LastWriteTime).TotalSeconds -ge $StallSec
      }
      if ($hungSince -and ((Get-Date) - $hungSince).TotalSeconds -ge $HangSec) { $killed = "not responding for $HangSec s" }
      elseif ($stalled) { $killed = "autotest log silent for $StallSec s (game frozen?)" }
      elseif (((Get-Date) - $start).TotalSeconds -ge $TimeoutSec) { $killed = "timeout after $TimeoutSec s" }
      if ($killed) {
        Note "killing game: $killed"
        Stop-Process -Id $p.Id -Force
        [void]$p.WaitForExit(10000)
        break
      }
    }
  }
  $end = Get-Date
  $exitCode = $p.ExitCode
  if ($hungSince) { Note 'game exited while not responding (likely killed or crashed while frozen)' }
  Note ('game exited with code {0} (0x{1:X8}) after {2:N0} s' -f $exitCode, ([int64]$exitCode -band 0xFFFFFFFFL), ($end - $start).TotalSeconds)
}

# Capture folder
$stamp = if ($CaptureOnly) { $end.ToString('yyyyMMdd-HHmmss') + '-capture' }
         elseif ($Test) { $start.ToString('yyyyMMdd-HHmmss') + "-$Test" + $(if ($allArgs -contains '-noaudio') { '-noaudio' } else { '' }) }
         else { $start.ToString('yyyyMMdd-HHmmss') }
$dest = Join-Path $root "logs\$stamp"
New-Item -ItemType Directory -Force $dest | Out-Null

foreach ($f in 'mm2.log', 'mm2hook.log', 'mm2hook.ini') {
  $src = Join-Path $root $f
  if (Test-Path $src) { Copy-Item $src $dest }
}
# Our logs are appended to across runs; move them so each capture has just its run.
foreach ($f in 'modtown_probe.log', 'modtown_autotest.log') {
  $src = Join-Path $root $f
  if (Test-Path $src) { Move-Item $src (Join-Path $dest $f) }
}

# Windows crash (1000), hang (1002) and error-report (1001) events for the game.
$events = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = $start.AddSeconds(-5) } -ErrorAction SilentlyContinue |
  Where-Object { $_.Id -in 1000, 1001, 1002 -and $_.Message -match '(?i)midtown2' } |
  Sort-Object TimeCreated
$events | ForEach-Object { "==== {0:yyyy-MM-dd HH:mm:ss} event {1} ({2})`r`n{3}`r`n" -f $_.TimeCreated, $_.Id, $_.ProviderName, $_.Message } |
  Set-Content -Encoding utf8 (Join-Path $dest 'windows-events.txt')

# Fatal errors and exception traces from the game's own log.
$mm2log = Join-Path $dest 'mm2.log'
$fatal = @()
if (Test-Path $mm2log) {
  $fatal = Select-String $mm2log -Pattern 'Fatal Error|Exception [0-9a-f]{8} at|ExceptMain' | ForEach-Object { $_.Line.Trim() }
}

@(
  "start:     $start"
  "end:       $end"
  "arguments: $($allArgs -join ' ')"
  "exit code: $exitCode"
  "exe sha1:  $((Get-FileHash $exe -Algorithm SHA1).Hash)"
  "windows events: $(@($events).Count) ($((@($events) | ForEach-Object { $_.Id }) -join ', '))"
  ''
  'script notes:'
  $notes
  ''
  'fatal lines from mm2.log:'
  $fatal
) | Set-Content -Encoding utf8 (Join-Path $dest 'run-info.txt')

Write-Host ''
Write-Host "Saved this run to logs\$stamp"
if ($fatal) { Write-Host 'Game reported:'; $fatal | ForEach-Object { Write-Host "  $_" } }
if ($events) { Write-Host "Windows recorded $(@($events).Count) crash/hang event(s)." }
foreach ($f in 'modtown_probe.log', 'modtown_autotest.log') {
  $copy = Join-Path $dest $f
  if (Test-Path $copy) {
    Write-Host "Last $f lines:"
    Get-Content $copy -Tail 12 | ForEach-Object { Write-Host "  $_" }
  }
}
