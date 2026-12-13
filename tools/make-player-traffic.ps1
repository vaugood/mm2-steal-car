<#
.SYNOPSIS
  Generate the files that put the stock player cars into ambient traffic.

.DESCRIPTION
  The game picks every ambient car's model once, when the level loads
  (aiMap::Init): for each car it draws a random number and walks the city's
  "[Ambient Types/Density]" table (cumulative chances) of the race's own
  aimap, race/<city>/<race>.aimap, if it has one, else city/<city>.aimap's
  (no stock Blitz / Circuit / Checkpoint / Crash Course aimap has one, so
  races use the city's; Cruise reads race/<city>/roam.aimap, roam.aimap_p
  for the Professional setting), then builds the car (aiVehicleAmbient::Init) from
  tune/vehicle/<model>.aiVehicleData (size, mass, springs;
  aiVehicleManager::AddVehicleDataEntry), geometry/<model>_WHL0-5.mtx (the
  wheel positions) and geometry/<model>.pkg, whose parts it reads in a fixed
  order (aiVehicleInstance: BODY SHADOW HLIGHT TLIGHT SLIGHT0-1, then WHL0-3
  required, break0-3, headlight0-1, WHL4-5; the hook adds blight, plighton,
  plightoff, tslight0-1 at the end). A player car's package has RLIGHT
  (reverse light) and often BLIGHT (brake light) between TLIGHT and WHL0, so
  as traffic it stops the game ("vpmustang99_WHL0: Required object totally
  missing"), and player cars have no AI data.

  So each player car gets a traffic copy named <car>_amb (the player's own
  car keeps its stock files), written under mods\ (mm2hook's UseModsFolder
  reads mods\<path> ahead of the archives):
    geometry\<car>_amb.pkg             the car's package without RLIGHT, its
                                       BLIGHT moved to the end (the hook's
                                       brake light); same shaders, so the
                                       same paints and textures, less the
                                       reward paints at the end (-SkipPaints)
    geometry\<car>_amb_<part>.mtx      its wheel, headlight and breakable
                                       part positions (copies)
    tune\banger\<car>_amb_BREAK<n>.dgBangerData  the banger data of its
                                       breakable parts break0-3 (copies of
                                       tune/banger/<car>_BREAK<n>): without
                                       them the game's banger data entry for
                                       "<car>_amb_break<n>" fails (index -1),
                                       and a part knocked off in a crash
                                       becomes a prop of type 0xFFF that
                                       crashes the game when drawn
                                       (dgBangerInstance::Draw+0x4E; London's
                                       vpcoop / vpcab copies; crash-hunt)
    bound\<car>_amb_BOUND.bnd          its collision bound (a copy; the game
                                       stops without one: "Object
                                       vpmustang99_amb needs a bound called
                                       vpmustang99_amb_bound")
    tune\vehicle\<car>_amb.aiVehicleData  size and centre from its collision
                                       bound; mass, damage and springs from a
                                       stock traffic car scaled by footprint
    race\<city>\roam.aimap[_p]         Cruise's aimaps with the copies added
                                       to the density table, the stock
                                       entries scaled to (1 - Share); a roam
                                       without a table (sf) gets the city's,
                                       so city\<city>.aimap, which the races
                                       read, stays stock
  The mod maps "<car>_amb" back to "<car>" when you steal one, so you drive
  the real player car (its own tuning, sounds, cameras), in the same paint.

  The files are derived from the game's own data, so they are generated on
  each machine and never committed (see .gitignore). Lua can't change the
  table: the models are chosen while the level loads, before the mod's Lua
  runs, so the share and the off switch live here.

.EXAMPLE
  tools\make-player-traffic.ps1                    # 1 in 5 traffic cars
  tools\make-player-traffic.ps1 -Share 0.35        # more
  tools\make-player-traffic.ps1 -Remove            # off: delete what it made
  tools\make-player-traffic.ps1 -GameDir ..\mm2-testbed
  tools\make-player-traffic.ps1 -GameDir <mm2> -OutDir <dir>   # the release installer
#>
param(
  # Share of the city's traffic that is player cars (0-0.9; 0 = off, the
  # same as -Remove).
  [double]$Share = 0.2,
  # Player cars per city (in the archives' city/<city>.aimap names). Others
  # get the default list.
  [hashtable]$Cars = @{
    sf      = @('vpbug', 'vpcoop', 'vpmustang99', 'vpauditt', 'vpdb7', 'vpbullet', 'vpcaddie')
    london  = @('vpbug', 'vpcoop', 'vpcab', 'vpmustang99', 'vpauditt', 'vpdb7', 'vpbullet')
    default = @('vpbug', 'vpmustang99', 'vpauditt', 'vpbullet')
  },
  # Stock traffic car whose AI dynamics (springs, damage, friction) are
  # scaled to each player car.
  [string]$Reference = 'va_sedans_s',
  # Paints (tune/<car>.info "Colors" names) kept out of traffic: the reward
  # paints (textures *_rwd_*, *_tiger_*, *shiny*), each the last of its
  # car's list. A copy keeps the paints before the first one skipped, so a
  # stolen car's paint index is the same in the player car.
  [string[]]$SkipPaints = @('Spoon!', 'Bathtub Floral', 'Big Kitty', 'Scorcher', 'Classic Chrome'),
  # Game folder to read the archives from and write mods\ into (default:
  # this checkout, which for the main checkout is the game folder).
  [string]$GameDir,
  # Where to write (default <GameDir>\mods).
  [string]$OutDir,
  [switch]$Remove,
  # Write the breakable parts' banger data (tune\banger). $false leaves it
  # out: the old output, whose knocked-off parts crash the game (a control
  # for break_eject; crash-hunt).
  [bool]$BangerData = $true
)

$ErrorActionPreference = 'Stop'
$root = if ($GameDir) { (Resolve-Path $GameDir).Path } else { Split-Path -Parent $PSScriptRoot }
$outRoot = if ($OutDir) { $OutDir } else { Join-Path $root 'mods' }
$inv = [Globalization.CultureInfo]::InvariantCulture
$suffix = '_amb'   # (lua/scripts/ModtownMadness/main.lua trafficBasename strips it)
if ($Share -lt 0 -or $Share -gt 0.9) { throw "-Share must be 0-0.9" }

# Reads every entry of the game's "DAVE" .ar archives into a name -> bytes
# table (only names matching $Pattern). Same reader as make-traffic-tuning.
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

$allCars = @($Cars.Values | ForEach-Object { $_ } | ForEach-Object { $_.ToLower() } | Sort-Object -Unique)

# Everything this script writes, for -Remove (and before writing anew).
function Remove-Generated {
  foreach ($car in $allCars) {
    $t = "$car$suffix"
    Remove-Item (Join-Path $outRoot "tune\vehicle\$t.aiVehicleData") -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $outRoot "geometry\$t.pkg") -ErrorAction SilentlyContinue
    Get-ChildItem (Join-Path $outRoot 'geometry') -Filter "$($t)_*.mtx" -ErrorAction SilentlyContinue | Remove-Item
    Remove-Item (Join-Path $outRoot "bound\$($t)_BOUND.bnd") -ErrorAction SilentlyContinue
    Get-ChildItem (Join-Path $outRoot 'tune\banger') -Filter "$($t)_*.dgBangerData" -ErrorAction SilentlyContinue | Remove-Item
  }
  Get-ChildItem (Join-Path $outRoot 'city') -Filter *.aimap -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'race') -Recurse -File -Filter *.aimap* -ErrorAction SilentlyContinue | Remove-Item
  foreach ($d in (Get-ChildItem (Join-Path $outRoot 'race') -Directory -ErrorAction SilentlyContinue)) { if (-not (Get-ChildItem $d.FullName)) { Remove-Item $d.FullName } }
  foreach ($d in 'race', 'city', 'geometry', 'tune\banger') {
    $p = Join-Path $outRoot $d
    if ((Test-Path $p) -and -not (Get-ChildItem $p)) { Remove-Item $p }
  }
}

Remove-Generated
if ($Remove -or $Share -le 0) {
  Write-Host "Removed the player-car traffic files (stock traffic again)."
  return
}

$carRx = ($allCars | ForEach-Object { [regex]::Escape($_) }) -join '|'
$files = Read-Archives "(?i)^(city/[^/]*\.aimap|race/[^/]*/roam\.aimap(_p)?|tune/($carRx)\.info|tune/vehicle/$([regex]::Escape($Reference))\.aivehicledata|bound/($carRx)_bound\.bnd|tune/banger/($carRx)_break\d\.dgbangerdata|geometry/($carRx)(\.pkg|_(whl\d|headlight\d|break\d+)\.mtx))$"

function Get-Text([string]$key) { if ($files.ContainsKey($key)) { [Text.Encoding]::ASCII.GetString($files[$key]) } }
function Format-Num([double]$x) { $x.ToString('F6', $inv) }

$ref = Get-Text "tune/vehicle/$($Reference.ToLower()).aivehicledata"
if (-not $ref) { throw "reference traffic car '$Reference' not found in the archives" }
function Get-Field([string]$text, [string]$field) {
  if ($text -match "(?m)^\s*$field\s+([-\d.]+)(?:\s+([-\d.]+)\s+([-\d.]+))?") {
    @($Matches[1..3] | Where-Object { $_ } | ForEach-Object { [double]::Parse($_, $inv) })
  }
}
$refSize = Get-Field $ref 'Size'

# A car's collision bound as a box (car space: x right, y up from about the
# ground, the car faces -Z).
function Get-BoundBox([string]$car) {
  $t = Get-Text "bound/$($car)_bound.bnd"
  if (-not $t) { return $null }
  $xs = New-Object System.Collections.Generic.List[double]; $ys = New-Object System.Collections.Generic.List[double]; $zs = New-Object System.Collections.Generic.List[double]
  foreach ($l in ($t -split "`n")) {
    if ($l -match '^v\s+([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)') {
      $xs.Add([double]::Parse($Matches[1], $inv)); $ys.Add([double]::Parse($Matches[2], $inv)); $zs.Add([double]::Parse($Matches[3], $inv))
    }
  }
  $m = { param($l) $s = $l | Measure-Object -Minimum -Maximum; @($s.Minimum, $s.Maximum) }
  [pscustomobject]@{ X = (& $m $xs); Y = (& $m $ys); Z = (& $m $zs) }
}

# AI data for one player car. The stock traffic cars' Size is about their
# body (a little wider than the collision bound: mirrors) and their CG about
# the bound's middle height; the box the game builds from Size is what
# other traffic, the player and the mod's yield / siren code see.
function New-AiData([string]$car) {
  $box = Get-BoundBox $car
  if (-not $box) { return $null }
  $w = ($box.X[1] - $box.X[0]) + 0.15
  $h = ($box.Y[1] - $box.Y[0])
  $l = ($box.Z[1] - $box.Z[0])
  $cg = @(0.0, (($box.Y[0] + $box.Y[1]) / 2), (($box.Z[0] + $box.Z[1]) / 2))
  $k = [Math]::Min(3.0, [Math]::Max(0.7, ($w * $l) / ($refSize[0] * $refSize[2])))
  $t = $ref
  $set = {
    param($text, $field, [double[]]$values)
    $pattern = "(?m)^(\s*$field\s+)[-\d.]+" + ('\s+[-\d.]+' * ($values.Count - 1))
    $text -replace $pattern, ('${1}' + (($values | ForEach-Object { Format-Num $_ }) -join "`t"))
  }
  $t = & $set $t 'Size' @($w, $h, $l)
  $t = & $set $t 'CG' $cg
  foreach ($f in 'Mass', 'MaxDamage', 'PtxThresh', 'Spring', 'Damping', 'RubberSpring', 'RubberDamp') {
    $v = Get-Field $ref $f
    if ($v) { $t = & $set $t $f @($v[0] * $k) }
  }
  Write-Host ('{0,-12} size {1:N2} x {2:N2} x {3:N2} m, mass x{4:N2}' -f $car, $w, $h, $l, $k)
  $t
}

# The traffic copy of a "PKG3" package: "PKG3", then entries "FILE", a
# name length byte (with the NUL), the name, a uint32 size, the data. Drops
# RLIGHT_*, moves BLIGHT_* to just before "shaders", and keeps only the first
# $KeepPaints paint jobs (0: all) of "shaders": a uint32 paint count (+128
# when the colours are bytes), a uint32 shaders per paint, then the paints'
# shaders in order, each a name (length byte with the NUL, the name), then
# 16 bytes of colours and shininess (68 with float colours).
function Limit-Paints([byte[]]$b, [int]$start, [int]$size, [int]$KeepPaints) {
  $raw = [BitConverter]::ToUInt32($b, $start); $per = [BitConverter]::ToUInt32($b, $start + 4)
  $bytes = $raw -ge 128
  $paints = if ($bytes) { $raw - 128 } else { $raw }
  $tail = if ($bytes) { 16 } else { 68 }
  $q = $start + 8; $cut = $null
  for ($i = 0; $i -lt $paints * $per; $i++) {
    if ($i -eq $KeepPaints * $per) { $cut = $q }
    $q += 1 + $b[$q] + $tail
  }
  if ($q -ne $start + $size) { Write-Warning "a shaders block this script can't read: all paints kept"; return $null }
  if ($KeepPaints -le 0 -or $KeepPaints -ge $paints) { return $null }
  $d = New-Object byte[] ($cut - $start)
  [Array]::Copy($b, $start, $d, 0, $d.Length)
  [BitConverter]::GetBytes([uint32]($KeepPaints + $(if ($bytes) { 128 } else { 0 }))).CopyTo($d, 0)
  , $d
}

function Convert-Package([byte[]]$b, [int]$KeepPaints = 0) {
  if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'PKG3') { return $null }
  $keep = New-Object System.Collections.Generic.List[object]
  $late = New-Object System.Collections.Generic.List[object]
  $pos = 4
  while ($pos -lt $b.Length) {
    if ([Text.Encoding]::ASCII.GetString($b, $pos, 4) -ne 'FILE') { return $null }
    $n = $b[$pos + 4]
    $name = [Text.Encoding]::ASCII.GetString($b, $pos + 5, $n).TrimEnd([char]0)
    $size = [BitConverter]::ToUInt32($b, $pos + 5 + $n)
    $len = 4 + 1 + $n + 4 + $size
    $e = [pscustomobject]@{ Name = $name; Start = $pos; Len = $len; Head = 9 + $n; Data = $null }
    if ($name -eq 'shaders' -and $KeepPaints -gt 0) { $e.Data = Limit-Paints $b ($pos + 9 + $n) $size $KeepPaints }
    if ($name -match '^RLIGHT_') { }
    elseif ($name -match '^BLIGHT_') { $late.Add($e) }
    elseif ($name -eq 'shaders') { foreach ($x in $late) { $keep.Add($x) }; $late.Clear(); $keep.Add($e) }
    else { $keep.Add($e) }
    $pos += $len
  }
  if ($pos -ne $b.Length) { return $null }
  $ms = New-Object IO.MemoryStream
  $ms.Write($b, 0, 4)
  foreach ($e in $keep) {
    if ($e.Data) {
      $ms.Write($b, $e.Start, $e.Head - 4)  # (FILE, the name)
      $ms.Write([BitConverter]::GetBytes([uint32]$e.Data.Length), 0, 4)
      $ms.Write($e.Data, 0, $e.Data.Length)
    } else { $ms.Write($b, $e.Start, $e.Len) }
  }
  , $ms.ToArray()
}

function Write-Out([string]$rel, [byte[]]$data) {
  $dest = Join-Path $outRoot $rel
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  [IO.File]::WriteAllBytes($dest, $data)
  $script:made++
}

$made = 0
$usable = @{}
foreach ($car in $allCars) {
  $t = "$car$suffix"
  $pkg = $files["geometry/$car.pkg"]
  if (-not $pkg -or -not $files.ContainsKey("geometry/$($car)_whl0.mtx")) {
    Write-Warning "$car has no model or wheels in the archives; skipped"; continue
  }
  # paints: the info file's "Colors" (in the package's order) up to the
  # first one in -SkipPaints
  $keepPaints = 0
  if ((Get-Text "tune/$car.info") -match '(?m)^Colors=([^\r\n]*)') {
    $colors = $Matches[1].Trim() -split '\|'
    $first = [Array]::FindIndex($colors, [Predicate[string]] { param($c) $SkipPaints -contains $c.Trim() })
    if ($first -ge 0) {
      $keepPaints = $first
      Write-Host ('{0,-12} paints in traffic: {1} (not {2})' -f $car, ($colors[0..($first - 1)] -join ', '), ($colors[$first..($colors.Count - 1)] -join ', '))
    }
  }
  $copy = Convert-Package $pkg $keepPaints
  if (-not $copy) { Write-Warning "$car's package isn't a PKG3 file this script can read; skipped"; continue }
  $ai = New-AiData $car
  if (-not $ai) { Write-Warning "$car has no collision bound; skipped"; continue }
  Write-Out "geometry\$t.pkg" $copy
  foreach ($k in ($files.Keys | Where-Object { $_ -match "^geometry/$([regex]::Escape($car))_(\w+)\.mtx$" })) {
    $part = ([regex]::Match($k, "^geometry/$([regex]::Escape($car))_(\w+)\.mtx$")).Groups[1].Value.ToUpper()
    Write-Out "geometry\$($t)_$part.mtx" $files[$k]
  }
  Write-Out "bound\$($t)_BOUND.bnd" $files["bound/$($car)_bound.bnd"]
  # the breakable parts' banger data (aiVehicleInstance::InitBreakable asks
  # for "<model>_break0".."_break3" in tune/banger; a missing file gives the
  # part banger type -1 and drawing it once knocked off crashes the game)
  if ($BangerData) {
    foreach ($k in ($files.Keys | Where-Object { $_ -match "^tune/banger/$([regex]::Escape($car))_(break\d)\.dgbangerdata$" })) {
      $part = ([regex]::Match($k, "_(break\d)\.dgbangerdata$")).Groups[1].Value.ToUpper()
      Write-Out "tune\banger\$($t)_$part.dgBangerData" $files[$k]
    }
  }
  Write-Out "tune\vehicle\$t.aiVehicleData" ([Text.Encoding]::ASCII.GetBytes($ai))
  $usable[$car] = $true
}

# The ambient table: "[Ambient Types/Density]", a count, then
# "<model> <cumulative chance> <flag>" lines ending at 1.0. A race's own
# aimap with a table wins over city/<city>.aimap's (aiMap::Init; aiRaceData
# reads its file line by line, so a section can go anywhere). Only Cruise
# (race/<city>/roam.aimap, and roam.aimap_p for Professional) gets the
# player cars: London's roam has its own table (no black cabs in it), sf's
# has none, so it gets the city's, patched, and the races keep reading the
# stock city table.
function Get-Table([string[]]$lines) {
  $h = [Array]::FindIndex($lines, [Predicate[string]] { param($l) $l -match '^\s*\[Ambient Types/Density\]' })
  if ($h -lt 0) { return $null }
  $n = [int]$lines[$h + 1].Trim()
  $entries = @()
  foreach ($l in $lines[($h + 2)..($h + 1 + $n)]) {
    $p = $l.Trim() -split '\s+'
    $entries += , @($p[0], [double]::Parse($p[1], $inv), $(if ($p.Count -gt 2) { $p[2] } else { '0' }))
  }
  [pscustomobject]@{ Header = $h; Count = $n; Entries = $entries }
}
foreach ($key in ($files.Keys | Where-Object { $_ -match '^race/[^/]*/roam\.aimap(_p)?$' } | Sort-Object)) {
  $city = ($key -split '/')[1]
  $list = if ($Cars.ContainsKey($city)) { $Cars[$city] } else { $Cars['default'] }
  $list = @($list | ForEach-Object { $_.ToLower() } | Where-Object { $usable[$_] })
  if (-not $list) { continue }
  $lines = @((Get-Text $key) -split "`r?`n")
  $tab = Get-Table $lines
  $from = $key
  if (-not $tab) {
    $from = "city/$city.aimap"
    $cityText = Get-Text $from
    if ($cityText) { $tab = Get-Table @($cityText -split "`r?`n") }
    if (-not $tab) { Write-Warning "neither $key nor $from has an ambient table; skipped"; continue }
  }
  $entries = $tab.Entries
  $top = $entries[-1][1]
  $new = @()
  foreach ($e in $entries) { $new += ('{0} {1} {2}' -f $e[0], (Format-Num ($e[1] / $top * (1 - $Share))), $e[2]) }
  for ($i = 0; $i -lt $list.Count; $i++) {
    $c = if ($i -eq $list.Count - 1) { 1.0 } else { (1 - $Share) + $Share * ($i + 1) / $list.Count }
    $new += ('{0}{1} {2} 0' -f $list[$i], $suffix, (Format-Num $c))
  }
  $table = @('[Ambient Types/Density]', "$($entries.Count + $list.Count)") + $new
  if ($from -eq $key) {
    $h = $tab.Header
    $out = @($lines[0..($h - 1)]) + $table + @($lines[($h + 2 + $tab.Count)..($lines.Count - 1)])
  } else {
    $out = $lines + @('', "# Ambient types: $from's, with the player cars (make-player-traffic.ps1)") + $table + @('')
  }
  Write-Out ($key -replace '/', '\') ([Text.Encoding]::ASCII.GetBytes($out -join "`r`n"))
  Write-Host ('{0,-24} {1} stock types (from {2}) + {3} player cars at {4:P0}: {5}' -f $key, $entries.Count, $from, $list.Count, $Share, ($list -join ' '))
}
Write-Host "Wrote $made files (player cars in traffic, share $Share)."
