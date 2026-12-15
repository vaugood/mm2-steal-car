<#
  Runs a batch in the test bed with another hook DLL, then puts the test
  bed's own one back, all under one hold of the game lock (so no other
  session's run sees the other DLL).

    & .\tools\run-with-hook.ps1 -Dll <path to dinput.dll> -Runs 'smoke', 'onfoot' [-TimeoutSec 360] [-HangSec 45]

  The test bed's dinput.dll (and MM2Hook.pdb, replaced by the one next to
  -Dll if there is one) are copied aside first and restored afterwards,
  also when the batch fails; the restored DLL's MD5 is checked against the
  copy. Keep batches short: other sessions wait for the lock meanwhile.
#>
param(
  [Parameter(Mandatory = $true)][string]$Dll,
  [Parameter(Mandatory = $true)][string[]]$Runs,
  [int]$TimeoutSec = 360,
  [int]$HangSec = 45
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GameLock.ps1')
$bed = Get-TestBedPath
$bedDll = Join-Path $bed 'dinput.dll'
$bedPdb = Join-Path $bed 'MM2Hook.pdb'
$pdb = Join-Path (Split-Path $Dll) 'MM2Hook.pdb'
$stash = Join-Path $env:TEMP "modtown-hook-swap-$PID"

Enter-GameLock
try {
  New-Item -ItemType Directory -Force $stash | Out-Null
  Copy-Item $bedDll (Join-Path $stash 'dinput.dll') -Force
  if (Test-Path $bedPdb) { Copy-Item $bedPdb (Join-Path $stash 'MM2Hook.pdb') -Force }
  $orig = (Get-FileHash (Join-Path $stash 'dinput.dll') -Algorithm MD5).Hash.ToLower()
  "test bed hook md5 $orig (kept aside)"
  try {
    Copy-Item $Dll $bedDll -Force
    if (Test-Path $pdb) { Copy-Item $pdb $bedPdb -Force }
    "installed $Dll (md5 $((Get-FileHash $bedDll -Algorithm MD5).Hash.ToLower()))"
    & (Join-Path $PSScriptRoot 'run-batch.ps1') -Runs $Runs -TimeoutSec $TimeoutSec -HangSec $HangSec
  } finally {
    Copy-Item (Join-Path $stash 'dinput.dll') $bedDll -Force
    if (Test-Path (Join-Path $stash 'MM2Hook.pdb')) { Copy-Item (Join-Path $stash 'MM2Hook.pdb') $bedPdb -Force }
    $back = (Get-FileHash $bedDll -Algorithm MD5).Hash.ToLower()
    if ($back -ne $orig) { Write-Warning "test bed hook NOT restored: md5 $back, wanted $orig" }
    else { "test bed hook restored (md5 $back)" }
  }
} finally {
  Exit-GameLock
}
