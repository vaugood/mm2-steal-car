<#
.SYNOPSIS
  Removes Modtown Madness 2 from a Midtown Madness 2 folder: deletes exactly
  the files the installer added (listed in
  <game>\modtown-madness.install\manifest.txt), puts back the files it had
  backed up (e.g. NuHook's own dinput.dll), removes the folders it created
  if they're empty, then removes modtown-madness.install itself.

.EXAMPLE
  uninstall.cmd
  powershell -ExecutionPolicy Bypass -File uninstall.ps1 -GameDir "D:\Games\Midtown Madness 2"
  <game>\modtown-madness.install\uninstall.ps1      # (finds the game folder itself)
#>
param([string]$GameDir)

$ErrorActionPreference = 'Stop'
$stateName = 'modtown-madness.install'
if (-not $GameDir -and (Split-Path -Leaf $PSScriptRoot) -eq $stateName) { $GameDir = Split-Path -Parent $PSScriptRoot }
if (-not $GameDir) {
  foreach ($g in (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Games\Midtown Madness 2'), (Join-Path $env:ProgramFiles 'Microsoft Games\Midtown Madness 2')) {
    if ($g -and (Test-Path (Join-Path $g "$stateName\manifest.txt"))) { $GameDir = $g; break }
  }
}
if (-not $GameDir) { $GameDir = Read-Host 'Midtown Madness 2 folder to uninstall from' }
$GameDir = (Resolve-Path $GameDir.Trim('"')).Path.TrimEnd('\')
$state = Join-Path $GameDir $stateName
$manifestPath = Join-Path $state 'manifest.txt'
if (-not (Test-Path $manifestPath)) { throw "Modtown Madness isn't installed in '$GameDir' (no $stateName\manifest.txt)" }
if (Get-Process midtown2 -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($GameDir + '\', 'OrdinalIgnoreCase') }) {
  throw 'Midtown Madness 2 is running from this folder; close it first.'
}

Write-Host "Uninstalling Modtown Madness 2 from $GameDir"
$removed = 0; $restored = 0; $changed = @()
$dirs = @()
foreach ($line in Get-Content $manifestPath) {
  $f = $line -split "`t"
  if ($f[0] -eq 'dir') { $dirs += $f[1]; continue }
  if ($f[0] -ne 'file') { continue }
  $rel = $f[1]
  $dest = Join-Path $GameDir $rel
  if (Test-Path $dest) {
    if ((Get-FileHash $dest -Algorithm MD5).Hash.ToLower() -ne $f[2]) { $changed += $rel }
    Remove-Item $dest -Force
    $removed++
  }
  if ($f[3] -eq '1') {
    $b = Join-Path $state "backup\$rel"
    if (Test-Path $b) { Move-Item $b $dest; $restored++ }
    else { Write-Warning "backup of $rel is missing; not restored" }
  }
}
# folders the installer made, deepest first, if nothing else is in them now
$kept = @()
foreach ($d in ($dirs | Sort-Object { $_.Length } -Descending)) {
  $p = Join-Path $GameDir $d
  if (-not (Test-Path $p)) { continue }
  if (Get-ChildItem $p -Force) { $kept += $d } else { Remove-Item $p }
}
Remove-Item $state -Recurse -Force

Write-Host "Removed $removed files, restored $restored backed-up files."
if ($changed) { Write-Host "(changed since install, removed anyway: $($changed -join ', '))" }
if ($kept) { Write-Host "Left these folders, they hold files that aren't ours: $($kept -join ', ')" }
