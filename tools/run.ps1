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

  Test runs (-Test) use the test bed (tools\make-testbed.ps1), a separate
  copy of the game, with this checkout's mod scripts copied in; logs still
  land in this checkout's logs\. Every run takes the game lock
  (GameLock.ps1), so runs from several sessions take turns.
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
. (Join-Path $PSScriptRoot 'GameLock.ps1')
$root = Split-Path -Parent $PSScriptRoot   # this checkout: scripts and logs
# where the game runs: the test bed for tests, else this folder
$game = $root
if ($Test) {
  $game = Get-TestBedPath
  if (-not (Test-Path (Join-Path $game 'midtown2.exe'))) {
    throw "no test bed at $game; run tools\make-testbed.ps1 from the main game folder"
  }
}
$exe = Join-Path $game 'midtown2.exe'
if (-not (Test-Path $exe)) { throw "no midtown2.exe in $game (worktrees can only run tests: -Test)" }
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
  if (-not $Test -and (Get-Process midtown2 -ErrorAction SilentlyContinue)) {
    throw 'Midtown Madness 2 is already running. Close it first, or use -CaptureOnly after it exits.'
  }
  Enter-GameLock
  try {
  if ($Test) {
    Sync-ModScripts $root $game
    foreach ($f in 'modtown_probe.log', 'modtown_autotest.log', 'modtown_play_in.txt', 'modtown_play_out.txt', 'modtown_play_owner.txt') { Remove-Item (Join-Path $game $f) -ErrorAction SilentlyContinue }
    Remove-Item (Join-Path $game 'modtown_shot_*.png') -ErrorAction SilentlyContinue
    if ($Test -eq 'play') { Set-Content (Join-Path $game 'modtown_play_owner.txt') "$PID", (Resolve-Path $root).Path }  # (play.ps1 looks whose game it is)
    if ($game -ne $root) { Note "test bed $game, mod scripts from $root" }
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
  # which hook build this run used (another session may install a new one between runs)
  $hookDll = Join-Path $game 'dinput.dll'
  if (Test-Path $hookDll) { Note "hook dinput.dll md5 $((Get-FileHash $hookDll -Algorithm MD5).Hash.ToLower())" }
  Note "launching: midtown2.exe $($allArgs -join ' ')"
  $p = Start-Process $exe -ArgumentList $allArgs -WorkingDirectory $game -PassThru
  Remove-Item Env:MODTOWN_TEST, Env:MODTOWN_TEST_CITY, Env:MODTOWN_TEST_CAR -ErrorAction SilentlyContinue

  # Wait for exit, noting changes in the window's responsiveness. In
  # autotest runs nobody is watching, so kill the game on a hang or timeout.
  $wasResponding = $true
  $hungSince = $null
  $killed = $null
  $focusLostAt = $null
  $focusedAgainAt = $null
  # Autotest scenarios can ask for real key presses (see GameKeys.ps1), so
  # poll their log often: every 30 ms, reading only what was added since the
  # last poll (stars_run steers a car with these keys; the old 250 ms poll
  # that re-read the whole log put up to ~0.3 s between a KEYS line and the
  # key). The other checks below run every 250 ms.
  . (Join-Path $PSScriptRoot 'GameKeys.ps1')
  $autoLogPath = Join-Path $game 'modtown_autotest.log'
  $logRead = @{ Pos = 0L; Rest = '' }
  $cruiseSeen = $false
  $checkWatch = [Diagnostics.Stopwatch]::StartNew()
  $pollMs = if ($Test) { 30 } else { 2000 }
  while (-not $p.WaitForExit($pollMs)) {
    if ($Test) {
      foreach ($line in @(Read-NewLogLines $autoLogPath $logRead)) {
        if (-not $cruiseSeen -and $line -match '(Cruise|Race) started') { $cruiseSeen = $true }
        $r = Invoke-GameKeyLine $line $p $game
        if ($r) { Note $r }
      }
      if ($checkWatch.ElapsedMilliseconds -lt 250) { continue }
      $checkWatch.Restart()
    }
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
      $autoLog = Join-Path $game 'modtown_autotest.log'
      $stalled = $false
      if ($cruiseSeen -and (Test-Path $autoLog)) {
        $quiet = ((Get-Date) - (Get-Item $autoLog).LastWriteTime).TotalSeconds
        # MM2 stops updating while its window isn't in front, which looks
        # like a freeze (another window popping up did this). Bring it back,
        # and only count silence while it is in front.
        $hwnd = $p.MainWindowHandle
        if ($quiet -ge 2 -and $hwnd -ne [IntPtr]::Zero -and [ModtownKeys]::GetForegroundWindow() -ne $hwnd) {
          if (-not $focusLostAt) { $focusLostAt = Get-Date; Note 'game window lost focus (the game pauses); bringing it back' }
          [void][ModtownKeys]::Focus($hwnd)
          $focusedAgainAt = Get-Date
        } elseif ($focusLostAt -and [ModtownKeys]::GetForegroundWindow() -eq $hwnd) {
          Note ('game window in front again after {0:N0} s' -f ((Get-Date) - $focusLostAt).TotalSeconds)
          $focusLostAt = $null
        }
        $since = if ($focusedAgainAt) { [Math]::Min($quiet, ((Get-Date) - $focusedAgainAt).TotalSeconds) } else { $quiet }
        $stalled = $since -ge $StallSec
      }
      if ($hungSince -and ((Get-Date) - $hungSince).TotalSeconds -ge $HangSec) { $killed = "not responding for $HangSec s" }
      elseif ($stalled) { $killed = "autotest log silent for $StallSec s (game frozen?)" }
      elseif (((Get-Date) - $start).TotalSeconds -ge $TimeoutSec) { $killed = "timeout after $TimeoutSec s" }
      if ($killed) {
        # The game's front window at the kill: the hook's crash box ("Guru
        # Meditation", with the registers and stack) keeps the game
        # responding while it stands still, so a crash looks like a freeze.
        # Saved with the run's shots (only that window, not the desktop).
        try {
          $p.Refresh()
          Note "window title at the kill: '$($p.MainWindowTitle)'"
          if (-not ('ModtownKillWin' -as [type])) {
            Add-Type 'using System; using System.Runtime.InteropServices; public static class ModtownKillWin { [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; } [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r); }'
          }
          $wr = New-Object ModtownKillWin+RECT
          [void][ModtownKillWin]::GetWindowRect($p.MainWindowHandle, [ref]$wr)
          $bmp = New-Object Drawing.Bitmap ([Math]::Max(1, $wr.Right - $wr.Left)), ([Math]::Max(1, $wr.Bottom - $wr.Top))
          $g = [Drawing.Graphics]::FromImage($bmp)
          $g.CopyFromScreen($wr.Left, $wr.Top, 0, 0, $bmp.Size)
          $bmp.Save((Join-Path $game 'modtown_shot_at_kill.png'), [Drawing.Imaging.ImageFormat]::Png)
          $g.Dispose(); $bmp.Dispose()
        } catch { Note "screen capture at the kill failed: $($_.Exception.Message)" }
        Note "killing game: $killed"
        Stop-Process -Id $p.Id -Force
        [void]$p.WaitForExit(10000)
        break
      }
    }
  }
  Clear-GameKeys  # never leave a key or mouse button held down after the game is gone
  [ModtownKeys]::FreeCursor()  # nor the pointer shut in where its window was (a killed game)
  $end = Get-Date
  $exitCode = $p.ExitCode
  if ($hungSince) { Note 'game exited while not responding (likely killed or crashed while frozen)' }
  Note ('game exited with code {0} (0x{1:X8}) after {2:N0} s' -f $exitCode, ([int64]$exitCode -band 0xFFFFFFFFL), ($end - $start).TotalSeconds)
  } catch { Exit-GameLock; throw }
}

# Keep the lock until the game's files are out of the test bed: the next run
# (another session waiting for the lock) deletes them as it starts, which
# lost screenshots and broke the shot move ("Access to the path is denied").
try {
# Capture folder
$stamp = if ($CaptureOnly) { $end.ToString('yyyyMMdd-HHmmss') + '-capture' }
         elseif ($Test) { $start.ToString('yyyyMMdd-HHmmss') + "-$Test" + $(if ($env:MODTOWN_TEST_MODE -and $env:MODTOWN_TEST_MODE -ne 'cruise') { "-$($env:MODTOWN_TEST_MODE)" } else { '' }) + $(if ($allArgs -contains '-noaudio') { '-noaudio' } else { '' }) }
         else { $start.ToString('yyyyMMdd-HHmmss') }
$dest = Join-Path $root "logs\$stamp"
New-Item -ItemType Directory -Force $dest | Out-Null

foreach ($f in 'mm2.log', 'mm2hook.log', 'mm2hook.ini') {
  $src = Join-Path $game $f
  if (Test-Path $src) { Copy-Item $src $dest }
}
# Our logs are appended to across runs; move them so each capture has just its run.
foreach ($f in 'modtown_probe.log', 'modtown_autotest.log', 'modtown_play_out.txt') {
  $src = Join-Path $game $f
  if (-not (Test-Path $src)) { continue }
  # (a file still held open for a moment, by the exiting game or a reader in
  # another session, made the move throw and the run end as ERROR with its
  # logs left behind: retry, then copy it and leave the original)
  $moved = $false
  for ($try = 0; $try -lt 10 -and -not $moved; $try++) {
    try { Move-Item $src (Join-Path $dest $f) -ErrorAction Stop; $moved = $true } catch { Start-Sleep -Milliseconds 500 }
  }
  if (-not $moved) {
    Copy-Item $src (Join-Path $dest $f)
    Note "could not move $f out of the test bed (in use); copied it"
  }
}
Get-ChildItem (Join-Path $game 'modtown_shot_*.png') -ErrorAction SilentlyContinue | ForEach-Object {
  try { Move-Item $_.FullName -Destination $dest -ErrorAction Stop } catch { Copy-Item $_.FullName -Destination $dest -ErrorAction SilentlyContinue }
}
} finally {
  if ($Test) { Remove-Item (Join-Path $game 'modtown_play_owner.txt') -ErrorAction SilentlyContinue }
  Exit-GameLock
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
  "game:      $game"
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
