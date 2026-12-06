<#
  One game at a time. Autotest runs press real keys into whatever game
  window is in front, so two runs at once (or a run while you're playing)
  would type into each other's game. Every runner calls Enter-GameLock
  first: it waits for the lock and for no midtown2.exe to be running.

  Automated runs use a separate copy of the game (the test bed, see
  New-TestBed / tools\make-testbed.ps1), so your own folder is never
  touched. Sync-ModScripts copies the mod scripts of whichever checkout
  started the run (this folder or a git worktree) into the test bed.
#>

$script:GameMutex = $null
$script:GameLockDepth = 0
# Tracked mod content a checkout brings to the test bed. The hook's own Lua
# files, the hook DLL and generated tuning come with the test bed itself.
$script:ModDirs = @('lua\scripts\ModtownMadness', 'lua\scripts\ModtownAutotest', 'lua\scripts\ModtownProbe')

function Get-TestBedPath {
  if ($env:MODTOWN_TESTBED) { return $env:MODTOWN_TESTBED }
  $repo = Split-Path -Parent $PSScriptRoot
  # worktrees live elsewhere; the test bed sits next to the main checkout
  $main = (git -C $repo rev-parse --path-format=absolute --git-common-dir 2>$null)
  $base = if ($main) { Split-Path -Parent (Split-Path -Parent $main) } else { Split-Path -Parent $repo }
  Join-Path $base 'mm2-testbed'
}

function Enter-GameLock([int]$WaitMinutes = 180) {
  if ($script:GameLockDepth -gt 0) { $script:GameLockDepth++; return }
  $script:GameMutex = New-Object System.Threading.Mutex($false, 'Local\ModtownMadnessGame')
  $deadline = (Get-Date).AddMinutes($WaitMinutes)
  $said = $false
  while ($true) {
    $got = $false
    try { $got = $script:GameMutex.WaitOne(5000) } catch [System.Threading.AbandonedMutexException] { $got = $true }
    if ($got) {
      # someone may be playing (started outside the runners)
      if (-not (Get-Process midtown2 -ErrorAction SilentlyContinue)) { break }
      $script:GameMutex.ReleaseMutex()
      Start-Sleep -Seconds 5
    }
    if (-not $said) { Write-Host "$(Get-Date -Format HH:mm:ss) waiting for the game (another run, or someone playing)..."; $said = $true }
    if ((Get-Date) -gt $deadline) { throw "gave up waiting $WaitMinutes min for the game" }
  }
  $script:GameLockDepth = 1
}

function Exit-GameLock {
  if ($script:GameLockDepth -le 0) { return }
  $script:GameLockDepth--
  if ($script:GameLockDepth -eq 0) {
    $script:GameMutex.ReleaseMutex()
    $script:GameMutex.Dispose()
    $script:GameMutex = $null
  }
}

# Mirror a checkout's mod scripts into the game folder (lock must be held).
function Sync-ModScripts([string]$From, [string]$To) {
  if ((Resolve-Path $From).Path.TrimEnd('\') -eq (Resolve-Path $To).Path.TrimEnd('\')) { return }
  foreach ($d in $script:ModDirs) {
    $src = Join-Path $From $d
    $dst = Join-Path $To $d
    if (Test-Path $src) {
      robocopy $src $dst /MIR /NJH /NJS /NFL /NDL /NP | Out-Null
      if ($LASTEXITCODE -ge 8) { throw "copying $src failed (robocopy $LASTEXITCODE)" }
    } elseif (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
  }
  $global:LASTEXITCODE = 0
}
