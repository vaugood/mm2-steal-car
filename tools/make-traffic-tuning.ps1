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
  and inertia from each traffic car's size, and the cameras from its body
  (Convert-Camera below). It also writes each traffic car's collision bound
  with its bottom lifted to the template's clearance (Convert-Bound below).

  Without these files a rebuilt traffic car silently keeps the previous
  car's tuning.

  The files are derived from the game's own data, so they are generated on
  each machine and never committed (see .gitignore).

.EXAMPLE
  tools\make-traffic-tuning.ps1             # all traffic cars
  tools\make-traffic-tuning.ps1 -Remove     # delete what it made
  tools\make-traffic-tuning.ps1 -GameDir ..\mm2-testbed -KeepBounds   # the old bounds (control)
  tools\make-traffic-tuning.ps1 -GameDir <mm2> -OutDir <dir>   # write elsewhere (the release installer)
#>
param(
  # Stock player car whose files are used as the template.
  [string]$Template = 'vpbullet',
  # Lowest point of each traffic car's collision bound above its wheels'
  # contact patch, in m (-1: the template's own, 0.37 for vpbullet). Traffic
  # bounds sit lower (a taxi's touches the road), so on the player car's
  # suspension their flat bottom hit kerbs like a wall.
  [double]$MinClearance = -1,
  # Leave the traffic cars' collision bounds as they are (the old way).
  [switch]$KeepBounds,
  # Game folder to read the archives from and write mods\ into (default:
  # this checkout, which for the main checkout is the game folder; the
  # test bed is ..\mm2-testbed).
  [string]$GameDir,
  # Power-to-weight compared to the template (traffic cars are slower).
  [double]$PowerRatio = 0.6,
  # Where to write (default <GameDir>\mods). The release installer writes
  # into a staging folder first, so it can back up anything it replaces.
  [string]$OutDir,
  [switch]$Remove
)

$ErrorActionPreference = 'Stop'
$root = if ($GameDir) { (Resolve-Path $GameDir).Path } else { Split-Path -Parent $PSScriptRoot }
$outRoot = if ($OutDir) { $OutDir } else { Join-Path $root 'mods' }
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

$files = Read-Archives "(?i)^(geometry/va_[^/]*\.pkg|tune/vehicle/va_[^/]*\.aiVehicleData|bound/(va_[^/]*|$Template)_bound\.bnd|geometry/(va_[^/]*|$Template)_whl[0-3]\.mtx|tune/$Template\.asNode|tune/vehicle/$Template\.veh\w+|tune/camera/$Template(_far|_near|_dash)?\.cam\w+|aud/cardata/player/$Template\.csv)$"

$cars = $files.Keys | Where-Object { $_ -match '^geometry/(va_[^/]*)\.pkg$' } | ForEach-Object { $Matches[1] } |
  Where-Object { $skip -notcontains $_ } | Sort-Object

# Template file name -> destination pattern ({0} = car name).
$templateFiles = $files.Keys | Where-Object { $_ -notmatch '^geometry/|^bound/|\.aivehicledata$' }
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

$inv = [Globalization.CultureInfo]::InvariantCulture
function Format-Num([double]$x) { $x.ToString('F6', $inv) }
# Replaces a field's value(s): "Offset 0 1.5 5.39" -> the given numbers.
function Set-Field([string]$text, [string]$field, [double[]]$values) {
  $pattern = "(?m)^(\s*$field\s+)[-\d.]+" + ('\s+[-\d.]+' * ($values.Count - 1))
  $text -replace $pattern, ('${1}' + (($values | ForEach-Object { Format-Num $_ }) -join "`t"))
}

# A car's collision bound as a box (bound/<car>_BOUND.bnd, car space: the
# car faces -Z, y is up from about the ground).
function Get-BoundBox([string]$car) {
  $key = "bound/$($car.ToLower())_bound.bnd"
  if (-not $files.ContainsKey($key)) { return $null }
  $ys = @(); $zs = @()
  foreach ($l in ([Text.Encoding]::ASCII.GetString($files[$key]) -split "`n")) {
    if ($l -match '^v\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)') {
      $ys += [double]::Parse($Matches[2], $inv); $zs += [double]::Parse($Matches[3], $inv)
    }
  }
  [pscustomobject]@{
    Top = ($ys | Measure-Object -Maximum).Maximum
    Bottom = ($ys | Measure-Object -Minimum).Minimum
    Front = ($zs | Measure-Object -Minimum).Minimum
    Rear = ($zs | Measure-Object -Maximum).Maximum
  }
}

# Cameras: the template's are placed for a 1.5 m tall, 5 m long car, so in
# a bus the chase cameras sat inside the body. Each camera is moved to the
# same place relative to this car's body, and further out and up for a
# taller one, by about what the stock bus and double-decker cameras (vpbus,
# vpddbus) do compared to small cars:
#   $sH          the car's height / the template's (0.85-3)
#   chase (camTrackCS): the gap behind the rear bumper x (1 + 0.35 (sH-1)),
#                height x (1 + 0.9 (sH-1)), the point it looks at
#                (TrackTo) x (1 + 0.75 (sH-1)); MinDist / MaxDist (how far
#                it trails) with the distance
#   in-car / bumper (camPovCS): the eye as far behind the front bumper x
#                sqrt(sH) (x the length ratio for a shorter car), height
#                x (1 + 0.9 (sH-1)); the rear view
#                (ReverseOffset) scaled with the car's length and height
$camHeightScale = @{ Gap = 0.35; Height = 0.9; Target = 0.75 }
function Convert-Camera([string]$text, [string]$kind, $box, $tplBox) {
  $sH = [Math]::Min(3.0, [Math]::Max(0.85, $box.Top / $tplBox.Top))
  $k = { param($a) 1 + $a * ($sH - 1) }
  $off = Get-Field $text 'Offset'
  $tt = Get-Field $text 'TrackTo'
  if ($tt) { $text = Set-Field $text 'TrackTo' @($tt[0], ($tt[1] * (& $k $camHeightScale.Target)), $tt[2]) }
  if ($kind -eq 'camtrackcs') {
    $z = $box.Rear + ($off[2] - $tplBox.Rear) * (& $k $camHeightScale.Gap)
    $text = Set-Field $text 'Offset' @($off[0], ($off[1] * (& $k $camHeightScale.Height)), $z)
    $ratio = $z / $off[2]
    foreach ($f in 'MaxDist', 'MinDist') {
      $d = Get-Field $text $f
      if ($d) { $text = Set-Field $text $f @($d[0] * $ratio) }
    }
  } else {
    # (a shorter car: nearer its front)
    $len = ($box.Rear - $box.Front) / ($tplBox.Rear - $tplBox.Front)
    $z = $box.Front + ($off[2] - $tplBox.Front) * [Math]::Min(1.0, $len) * [Math]::Sqrt([Math]::Max(1.0, $sH))
    $text = Set-Field $text 'Offset' @($off[0], ($off[1] * (& $k $camHeightScale.Height)), $z)
    $rev = Get-Field $text 'ReverseOffset'
    if ($rev) {
      $text = Set-Field $text 'ReverseOffset' @($rev[0], ($rev[1] * (& $k $camHeightScale.Height)), ($rev[2] * $len))
    }
  }
  $text
}
$tplBox = Get-BoundBox $Template
if (-not $tplBox) { throw "template car '$Template' has no bound in the archives" }

# Wheels: the mean height of the bottom of the 4 wheels (geometry/<car>_WHLn.mtx:
# 12 floats, the wheel's min and max corner, then two points at its centre).
function Get-WheelBottom([string]$car) {
  $sum = 0.0; $n = 0
  foreach ($i in 0..3) {
    $key = "geometry/$($car.ToLower())_whl$i.mtx"
    if (-not $files.ContainsKey($key)) { continue }
    $b = $files[$key]
    $f = 0..11 | ForEach-Object { [BitConverter]::ToSingle($b, 4 * $_) }
    $sum += $f[10] - ($f[4] - $f[1]) / 2; $n++
  }
  if ($n) { $sum / $n }
}

# Collision bound: lifts every vertex below the clearance floor onto it
# (quads are split into triangles, which stay flat, and triangles flattened
# to nothing are dropped). The same file is the traffic car's own bound;
# ambient cars ride on their AI data's springs, not on the bound's bottom.
function Convert-Bound([string]$text, [double]$floor) {
  $lines = $text -split "`r?`n"
  $verts = New-Object System.Collections.Generic.List[double[]]
  $moved = 0
  $out = New-Object System.Collections.Generic.List[string]
  $polys = New-Object System.Collections.Generic.List[string]
  foreach ($l in $lines) {
    if ($l -match '^v\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)') {
      $x = [double]::Parse($Matches[1], $inv); $y = [double]::Parse($Matches[2], $inv); $z = [double]::Parse($Matches[3], $inv)
      if ($y -lt $floor) { $y = $floor; $moved++ }
      $verts.Add(@($x, $y, $z))
      $out.Add("v`t$(Format-Num $x)`t$(Format-Num $y)`t$(Format-Num $z) ")
    } elseif ($l -match '^(quad|tri)\s+(.*)$') {
      $nums = @($Matches[2].Trim() -split '\s+' | ForEach-Object { [int]$_ })
      if ($Matches[1] -eq 'quad') { $tris = @(@($nums[0], $nums[1], $nums[2]), @($nums[0], $nums[2], $nums[3])); $mtl = $nums[4] }
      else { $tris = @(, @($nums[0], $nums[1], $nums[2])); $mtl = $nums[3] }
      foreach ($t in $tris) {
        $a = $verts[$t[0]]; $b = $verts[$t[1]]; $c = $verts[$t[2]]
        $u = @(($b[0] - $a[0]), ($b[1] - $a[1]), ($b[2] - $a[2])); $w = @(($c[0] - $a[0]), ($c[1] - $a[1]), ($c[2] - $a[2]))
        $cx = $u[1] * $w[2] - $u[2] * $w[1]; $cy = $u[2] * $w[0] - $u[0] * $w[2]; $cz = $u[0] * $w[1] - $u[1] * $w[0]
        if ([Math]::Sqrt($cx * $cx + $cy * $cy + $cz * $cz) -gt 1e-5) { $polys.Add("tri $($t[0])  $($t[1])  $($t[2])  $mtl ") }
      }
    } elseif ($l -match '^polys:') {
      $out.Add('@@POLYS@@')
    } else {
      $out.Add($l)
    }
  }
  if ($moved -eq 0) { return $null }
  $text = (($out | Where-Object { $_ -ne '' -or $true }) -join "`r`n").TrimEnd() + "`r`n" + ($polys -join "`r`n") + "`r`n"
  $text.Replace('@@POLYS@@', "polys: $($polys.Count) ")
}
$tplWheelBottom = Get-WheelBottom $Template
$clearance = if ($MinClearance -ge 0) { $MinClearance } else { (Get-BoundBox $Template).Bottom - $tplWheelBottom }

$made = 0
foreach ($car in $cars) {
  foreach ($t in $templateFiles) {
    $dest = Join-Path $outRoot (($t -replace [regex]::Escape($Template), $car) -replace '/', '\')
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
    if ($t -match '\.(camtrackcs|campovcs)$') {
      $kind = $Matches[1]
      $box = Get-BoundBox $car
      if ($box) {
        $data = [Text.Encoding]::ASCII.GetBytes((Convert-Camera ([Text.Encoding]::ASCII.GetString($data)) $kind $box $tplBox))
      }
    }
    New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
    [IO.File]::WriteAllBytes($dest, $data)
    $made++
  }
  # its collision bound, lifted clear of kerbs
  $boundKey = "bound/$($car)_bound.bnd"
  $boundDest = Join-Path $outRoot "bound\$($car)_BOUND.bnd"
  if ($Remove -or $KeepBounds) { Remove-Item $boundDest -ErrorAction SilentlyContinue; continue }
  $wheelBottom = Get-WheelBottom $car
  if (-not $files.ContainsKey($boundKey) -or $null -eq $wheelBottom) { continue }
  $box = Get-BoundBox $car
  $floor = $wheelBottom + $clearance
  $bound = Convert-Bound ([Text.Encoding]::ASCII.GetString($files[$boundKey])) $floor
  if ($bound) {
    New-Item -ItemType Directory -Force (Split-Path $boundDest) | Out-Null
    [IO.File]::WriteAllBytes($boundDest, [Text.Encoding]::ASCII.GetBytes($bound))
    $made++
    Write-Host ('{0,-22} bound bottom {1:N2} -> {2:N2} m above the wheels' -f $car, ($box.Bottom - $wheelBottom), $clearance)
  } else { Remove-Item $boundDest -ErrorAction SilentlyContinue }
}
if ($Remove) { Write-Host "Removed generated files for $($cars.Count) traffic cars." }
else { Write-Host "Wrote $made files for $($cars.Count) traffic cars (template $Template)." }
