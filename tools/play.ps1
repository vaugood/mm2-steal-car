<#
  Turn-based play for an agent (or you), using the autotest 'play' scenario.
  The game waits paused between commands; each command returns a text
  description of the situation and a screenshot path to look at.

    tools\play.ps1 -Start [-City london]   launch (waits for the game lock),
                                           prints the first state
    tools\play.ps1 step 2 UP               hold UP for 2 s
    tools\play.ps1 step 1.5 UP SPACE LEFT  run and turn left
    tools\play.ps1 tap E                   get out / get in
    tools\play.ps1 tap LSHIFT 1            jump, then watch 1 s
    tools\play.ps1 mouse 750 0 [500]       move the mouse: 750 steps right (over 500 ms)
    tools\play.ps1 click left [1]          press a mouse button (held for 1 s)
    tools\play.ps1 'do +W 1 m:400,0,300 1 -W'  keys and mouse at once (playmore.lua)
    tools\play.ps1 look                    describe + screenshot, no time passes
    tools\play.ps1 api raiseWanted
    tools\play.ps1 goto -406 -652 90       put the car (or the ped) there, heading in degrees
    tools\play.ps1 near 40                 the car 40 m before the mission's next stop
    tools\play.ps1 quit                    end the game; logs go to logs\

  Keys: UP DOWN LEFT RIGHT SPACE(run/handbrake) LSHIFT(jump) LCTRL(dive)
  E(in/out) C(camera). Steps are capped at 10 s.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
  [switch]$Start,
  [string]$City = 'sf',
  [string]$Car = 'vpbullet',
  [int]$TimeoutSec = 60,
  [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$Command
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GameLock.ps1')
$bed = Get-TestBedPath
$inFile = Join-Path $bed 'modtown_play_in.txt'
$outFile = Join-Path $bed 'modtown_play_out.txt'

function Wait-Reply([int]$Id, [int]$Seconds) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $deadline) {
    if (Test-Path $outFile) {
      $lines = @(Get-Content $outFile -ErrorAction SilentlyContinue)
      $end = [array]::IndexOf($lines, "$Id done")
      if ($end -ge 0) {
        $startIdx = [array]::LastIndexOf($lines[0..$end], "$Id result:")
        if ($startIdx -lt 0) { $startIdx = [Math]::Max(0, $end - 1) }
        $block = $lines[$startIdx..($end - 1)]
        $block | ForEach-Object { Write-Host ($_ -replace 'screenshot: (modtown_shot_\w+\.png)', ('screenshot: ' + (Join-Path $bed '$1'))) }
        return $true
      }
    }
    if (-not (Get-Process midtown2 -ErrorAction SilentlyContinue) -and (Get-Date) -gt $deadline.AddSeconds(-$Seconds + 20)) {
      Write-Host "the game is not running (crashed or quit); see the newest folder in logs\"
      return $false
    }
    Start-Sleep -Milliseconds 200
  }
  Write-Host "no reply within $Seconds s"
  $false
}

# The game that runs now may be another session's: run.ps1 writes who has it
# (its process id and checkout) once it holds the game lock, and deletes the
# files of the run before then. So nothing is deleted here, and no command
# goes to somebody else's game.
$ownerFile = Join-Path $bed 'modtown_play_owner.txt'
$root = (Resolve-Path (Split-Path -Parent $PSScriptRoot)).Path
function Get-Owner { Get-Content $ownerFile -ErrorAction SilentlyContinue }

if ($Start) {
  $run = Join-Path $PSScriptRoot 'run.ps1'
  $runner = Start-Process powershell -PassThru -WindowStyle Minimized -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $run,
    '-Test', 'play', '-City', $City, '-Car', $Car, '-TimeoutSec', '7200', '-StallSec', '30')
  "starting the game in $bed (waits its turn if another run holds the game)..."
  $deadline = (Get-Date).AddMinutes(180)
  while (@(Get-Owner)[0] -ne "$($runner.Id)") {
    if ($runner.HasExited) { "the run ended before the game started (exit code $($runner.ExitCode))"; return }
    if ((Get-Date) -gt $deadline) { 'gave up waiting for the game'; return }
    Start-Sleep -Milliseconds 500
  }
  [void](Wait-Reply 0 600)
  return
}

if (-not $Command) { Get-Help $MyInvocation.MyCommand.Path; return }
if (@(Get-Owner)[1] -ne $root) { "no play game of this checkout is running (start one with -Start)"; return }
$id = 1
if (Test-Path $inFile) {
  $last = Get-Content $inFile | Where-Object { $_ -match '^\d+ ' } | Select-Object -Last 1
  if ($last) { $id = [int]($last -split ' ')[0] + 1 }
}
# (the game may be reading it just now)
for ($try = 0; ; $try++) {
  try { Add-Content $inFile "$id $($Command -join ' ')" -ErrorAction Stop; break } catch { if ($try -ge 10) { throw }; Start-Sleep -Milliseconds 50 }
}
[void](Wait-Reply $id $TimeoutSec)
