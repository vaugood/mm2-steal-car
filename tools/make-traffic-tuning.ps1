<#
.SYNOPSIS
  Generate the files that let the player drive traffic cars.

.DESCRIPTION
  Traffic cars ship with only a model, bounds and AI data. Rebuilding the
  player car as one (Player:ReInit) also needs player tuning, cameras and an
  engine sound table. This script makes those as loose files under mods\
  (mm2hook's UseModsFolder option makes the game read mods\<path> ahead of
  the same path in its .ar archives; loose files in the game folder itself
  are ignored), copying a stock player car's files and scaling mass, power
  and inertia from each traffic car's size.

  Without these files a rebuilt traffic car silently keeps the previous
  car's tuning.

  The files are derived from the game's own data, so they are generated on
  each machine and never committed (see .gitignore).

.EXAMPLE
  tools\make-traffic-tuning.ps1             # all traffic cars
  tools\make-traffic-tuning.ps1 -Remove     # delete what it made
#>
param(
  # Stock player car whose files are used as the template.
  [string]$Template = 'vpbullet',
  # Power-to-weight compared to the template (traffic cars are slower).
  [double]$PowerRatio = 0.6,
  [switch]$Remove
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# Not drivable: rail vehicles.
$skip = @('va_cablecar_f')
# The template's mass belongs with this traffic car's AI mass; others scale
# from it.
$referenceCar = 'va_compact_s'

# Reads every entry of the game's "DAVE" .ar archives into a name -> bytes
# table (only names matching $Pattern).
function Read-Archives([string]$Pattern) {
  $out = @{}
  foreach ($ar in Get-ChildItem (Join-Path $root '*.ar')) {
    $b = [IO.File]::ReadAllBytes($ar.FullName)
    if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'DAVE') { continue }
    $count = [BitConverter]::ToUInt32($b, 4)
    $nameStart = 2048 + [BitConverter]::ToUInt32($b, 8)
    for ($i = 0; $i -lt $count; $i++) {
      $e = 2048 + 16 * $i
      $n = $nameStart + [BitConverter]::ToUInt32($b, $e); $end = $n
      while ($b[$end] -ne 0) { $end++ }
      $name = [Text.Encoding]::ASCII.GetString($b, $n, $end - $n)
      if ($name -notmatch $Pattern) { continue }
      $dataOff = [BitConverter]::ToUInt32($b, $e + 4)
      $size = [BitConverter]::ToUInt32($b, $e + 8)
      $packed = [BitConverter]::ToUInt32($b, $e + 12)
      $data = New-Object byte[] $size
      if ($packed -ne $size) {
        $ds = New-Object IO.Compression.DeflateStream((New-Object IO.MemoryStream($b, $dataOff, $packed)), [IO.Compression.CompressionMode]::Decompress)
        $read = 0
        while ($read -lt $size) { $r = $ds.Read($data, $read, $size - $read); if ($r -le 0) { break }; $read += $r }
      } else { [Array]::Copy($b, $dataOff, $data, 0, $size) }
      $out[$name.ToLower()] = $data
    }
  }
  $out
}

$files = Read-Archives "(?i)^(geometry/va_[^/]*\.pkg|tune/vehicle/va_[^/]*\.aiVehicleData|tune/$Template\.asNode|tune/vehicle/$Template\.veh\w+|tune/camera/$Template(_far|_near)?\.cam\w+|aud/cardata/player/$Template\.csv)$"

$cars = $files.Keys | Where-Object { $_ -match '^geometry/(va_[^/]*)\.pkg$' } | ForEach-Object { $Matches[1] } |
  Where-Object { $skip -notcontains $_ } | Sort-Object

# Template file name -> destination pattern ({0} = car name).
$templateFiles = $files.Keys | Where-Object { $_ -notmatch '^geometry/|\.aivehicledata$' }
if (-not ($templateFiles | Where-Object { $_ -match '\.vehcarsim$' })) { throw "template car '$Template' not found in the archives" }

function Get-Field([string]$text, [string]$field) {
  if ($text -match "(?m)^\s*$field\s+([-\d.]+)(?:\s+([-\d.]+)\s+([-\d.]+))?") {
    @($Matches[1..3] | Where-Object { $_ } | ForEach-Object { [double]$_ })
  }
}
function Get-AiData([string]$car) {
  $key = $files.Keys | Where-Object { $_ -match "^tune/vehicle/$car\.aivehicledata$" } | Select-Object -First 1
  if ($key) { [Text.Encoding]::ASCII.GetString($files[$key]) }
}

$refAi = Get-AiData $referenceCar

$refSize = Get-Field $refAi 'Size'
$tplSim = [Text.Encoding]::ASCII.GetString($files[($templateFiles | Where-Object { $_ -match '\.vehcarsim$' })])
$tplMass = (Get-Field $tplSim 'Mass')[0]
$tplHp = (Get-Field $tplSim 'MaxHorsePower')[0]
$tplInertia = Get-Field $tplSim 'InertiaBox'

$made = 0
foreach ($car in $cars) {
  foreach ($t in $templateFiles) {
    $dest = Join-Path $root ('mods\' + ($t -replace [regex]::Escape($Template), $car) -replace '/', '\')
    if ($Remove) { Remove-Item $dest -ErrorAction SilentlyContinue; continue }
    $data = $files[$t]
    if ($t -match '\.vehcarsim$') {
      # Scale mass, power and inertia from the AI data, relative to the
      # reference traffic car (which gets the template's own values).
      $ai = Get-AiData $car
      # (The AI data's own Mass values aren't consistent between cars, e.g.
      # the minivan outweighs the double-decker bus, so use the footprint.)
      $size = if ($ai) { Get-Field $ai 'Size' } else { $refSize }
      $massScale = [Math]::Min(5.0, [Math]::Max(0.7, ($size[0] * $size[2]) / ($refSize[0] * $refSize[2])))
      $mass = $tplMass * $massScale
      $hp = $tplHp * $massScale * $PowerRatio
      $inertia = 0..2 | ForEach-Object { $tplInertia[$_] * $size[$_] / $refSize[$_] }
      $text = [Text.Encoding]::ASCII.GetString($data)
      $text = $text -replace '(?m)^(\s*Mass\s+)[-\d.]+', ('${1}' + $mass.ToString('F6', [Globalization.CultureInfo]::InvariantCulture))
      $text = $text -replace '(?m)^(\s*MaxHorsePower\s+)[-\d.]+', ('${1}' + $hp.ToString('F6', [Globalization.CultureInfo]::InvariantCulture))
      $text = $text -replace '(?m)^(\s*InertiaBox\s+)[-\d.]+\s+[-\d.]+\s+[-\d.]+', ('${1}' + (($inertia | ForEach-Object { $_.ToString('F6', [Globalization.CultureInfo]::InvariantCulture) }) -join "`t"))
      $data = [Text.Encoding]::ASCII.GetBytes($text)
      Write-Host ('{0,-22} mass {1,6:N0}  hp {2,4:N0}' -f $car, $mass, $hp)
    }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    [IO.File]::WriteAllBytes($dest, $data)
    $made++
  }
}
if ($Remove) { Write-Host "Removed generated files for $($cars.Count) traffic cars." }
else { Write-Host "Wrote $made files for $($cars.Count) traffic cars (template $Template)." }
