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

  Stock traffic models (va_*) in the list need no copy: they are only added
  to the table (all-traffic: va_pickup_f and va_minivan_s, which no stock
  table uses, and London's black cab, which its Cruise table leaves out).
  Any va_* model works in either city (one texture folder for both).

  At most 32 different models per table: aiVehicleManager has 32 vehicle
  data slots and AddVehicleDataEntry (0x553FA0) doesn't check, so a 33rd
  model would write past the array. The script refuses a table over
  -MaxTypes. That is why the other city's own traffic models are not in
  the default set: the stock models plus every usable player car already
  take 31 slots.

  The files are derived from the game's own data, so they are generated on
  each machine and never committed (see .gitignore). Lua can't change the
  table: the models are chosen while the level loads, before the mod's Lua
  runs, so the share and the off switch live here.

.EXAMPLE
  tools\make-player-traffic.ps1                    # every usable car, 2 in 5 traffic cars
  tools\make-player-traffic.ps1 -Set player        # the 7 first player cars, 1 in 5 (the 0.3.x default)
  tools\make-player-traffic.ps1 -Share 0.3         # fewer
  tools\make-player-traffic.ps1 -Remove            # off: delete what it made
  tools\make-player-traffic.ps1 -GameDir ..\mm2-testbed
  tools\make-player-traffic.ps1 -GameDir <mm2> -OutDir <dir>   # the release installer
#>
param(
  # Which cars: "all" (every player car that works as traffic, plus the
  # unused stock traffic models; see $sets below) or "player" (the 7
  # player cars of the first version). -Cars overrides either.
  [ValidateSet('all', 'player')][string]$Set = 'all',
  # Share of the city's traffic that is the added cars (0-0.9; 0 = off,
  # the same as -Remove). Default: 0.4 for -Set all, 0.2 for -Set player.
  [double]$Share = -1,
  # Cars per city (in the archives' city/<city>.aimap names). Others get
  # the default list. vp* cars get a traffic copy, va_* models are used
  # as they are.
  [hashtable]$Cars,
  # Relative chance of each added car within -Share (default 1): buses and
  # trucks less often.
  [hashtable]$Weights,
  # Stock traffic car whose AI dynamics (springs, damage, friction) are
  # scaled to each player car.
  [string]$Reference = 'va_sedans_s',
  # Per car, another reference (big vehicles: a bus's springs and mass
  # from the stock bus, not a sedan's scaled up).
  [hashtable]$References = @{
    vpbus = 'va_bus_f'; vpddbus = 'va_ddbus_l'; vpcentury = 'va_diesels_s'; vpford = 'va_pickup_f'; vp4x4 = 'va_largesuv_s'
  },
  # Paints (tune/<car>.info "Colors" names) kept out of traffic: the reward
  # paints (textures *_rwd_*, *_tiger_*, *shiny*, *_crazy_*, *_cheetah_*,
  # vppanozgtfan), each the last of its car's list. A copy keeps the
  # paints before the first one skipped, so a stolen car's paint index is
  # the same in the player car.
  [string[]]$SkipPaints = @('Spoon!', 'Bathtub Floral', 'Big Kitty', 'Scorcher', 'Classic Chrome',
                            'No Nukes!', 'Gumdrop', 'Groovy', 'Meow', 'Secret Shadow', 'Dalmatian'),
  # Most different models in one table (the game's limit is 32).
  [int]$MaxTypes = 32,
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

# The car sets. Left out of "all" (all-traffic, PLAN.md "All cars in
# traffic"): vpcop (a police car that never chases would confuse the
# wanted game), vpsemi (the fire engine: its tiller trailer can't be towed
# by traffic and its SIREN parts sit where the wheels must be),
# vpmoonrover / vpftruck / vplafrance / vpdb731 / vpvw_cup / vpvw_dune /
# vpvwdune (no tune/<car>.info: leftovers the car menu never offers),
# va_cablecar_f and va_ug_l (rail / not a car: no wheels), the other
# city's own va_* models (the 32-model limit), and vpbus in London (a US
# transit bus; the slot keeps London's table at 31).
$sets = @{
  player = @{
    sf      = @('vpbug', 'vpcoop', 'vpmustang99', 'vpauditt', 'vpdb7', 'vpbullet', 'vpcaddie')
    london  = @('vpbug', 'vpcoop', 'vpcab', 'vpmustang99', 'vpauditt', 'vpdb7', 'vpbullet')
    default = @('vpbug', 'vpmustang99', 'vpauditt', 'vpbullet')
  }
  all = @{
    sf      = @('vpbug', 'vpcoop', 'vpcoop2k', 'vpmustang99', 'vpbullet', 'vpauditt', 'vpdb7', 'vpcaddie', 'vpcab',
                'vpdune', 'vpvwcup', 'vpford', 'vp4x4', 'vppanoz', 'vppanozgt', 'vpbus', 'vpddbus', 'vpcentury',
                'va_pickup_f', 'va_minivan_s')
    london  = @('vpbug', 'vpcoop', 'vpcoop2k', 'vpmustang99', 'vpbullet', 'vpauditt', 'vpdb7', 'vpcaddie', 'vpcab',
                'vpdune', 'vpvwcup', 'vpford', 'vp4x4', 'vppanoz', 'vppanozgt', 'vpddbus', 'vpcentury',
                'va_pickup_f', 'va_minivan_s', 'va_cab_l')
    default = @('vpbug', 'vpcoop', 'vpcoop2k', 'vpmustang99', 'vpbullet', 'vpauditt', 'vpdb7', 'vpcaddie',
                'vpdune', 'vpford', 'va_pickup_f', 'va_minivan_s')
  }
}
if (-not $Cars) { $Cars = $sets[$Set] }
if ($Share -lt 0) { $Share = if ($Set -eq 'all') { 0.4 } else { 0.2 } }
if ($Share -gt 0.9) { throw "-Share must be 0-0.9" }
# Relative chances within -Share: the big ones and the oddballs rarer; the
# plain stock models (and London's missing black cab) a bit more common.
# (Not below 0.5: that is 3 or so cars of the 300, and the game places
# only part of its pool on the roads at a time, so 1-2 were seldom seen.)
$defaultWeights = @{
  vpbus = 0.5; vpddbus = 0.5; vpcentury = 0.5; vp4x4 = 0.5; vppanozgt = 0.5; vpvwcup = 0.7
  va_pickup_f = 1.5; va_minivan_s = 1.5; va_cab_l = 2.0
}
if ($Weights) { foreach ($k in $Weights.Keys) { $defaultWeights[$k.ToLower()] = [double]$Weights[$k] } }
function Get-Weight([string]$car) { if ($defaultWeights.ContainsKey($car)) { $defaultWeights[$car] } else { 1.0 } }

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
$copyCars = @($allCars | Where-Object { $_ -notmatch '^va_' })   # (va_* models are used as they are)
$stockCars = @($allCars | Where-Object { $_ -match '^va_' })

# Everything this script writes, for -Remove (and before writing anew):
# every "vp*_amb" copy, whichever set made it.
function Remove-Generated {
  Get-ChildItem (Join-Path $outRoot 'tune\vehicle') -Filter "vp*$suffix.aiVehicleData" -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'geometry') -Filter "vp*$suffix.pkg" -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'geometry') -Filter "vp*$($suffix)_*.mtx" -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'bound') -Filter "vp*$($suffix)_BOUND.bnd" -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'tune\banger') -Filter "vp*$($suffix)_*.dgBangerData" -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'city') -Filter *.aimap -ErrorAction SilentlyContinue | Remove-Item
  Get-ChildItem (Join-Path $outRoot 'race') -Recurse -File -Filter *.aimap* -ErrorAction SilentlyContinue | Remove-Item
  foreach ($d in (Get-ChildItem (Join-Path $outRoot 'race') -Directory -ErrorAction SilentlyContinue)) { if (-not (Get-ChildItem $d.FullName)) { Remove-Item $d.FullName } }
  foreach ($d in 'race', 'city', 'geometry', 'tune\banger') {
    $p = Join-Path $outRoot $d
    if ((Test-Path $p) -and -not (Get-ChildItem $p)) { Remove-Item $p }
  }
}

if ($Remove -or $Share -le 0) {
  Remove-Generated
  Write-Host "Removed the player-car traffic files (stock traffic again)."
  return
}

$carRx = ($allCars | ForEach-Object { [regex]::Escape($_) }) -join '|'
$refNames = @(@($Reference) + @($References.Values) + $stockCars | ForEach-Object { $_.ToLower() } | Sort-Object -Unique)
$refRx = ($refNames | ForEach-Object { [regex]::Escape($_) }) -join '|'
$files = Read-Archives "(?i)^(city/[^/]*\.aimap|race/[^/]*/roam\.aimap(_p)?|tune/($carRx)\.info|tune/vehicle/($refRx)\.aivehicledata|bound/($carRx)_bound\.bnd|tune/banger/($carRx)_(break|fndr)\d\.dgbangerdata|geometry/($carRx)(\.pkg|_(whl\d|headlight\d|break\d+|fndr\d)\.mtx))$"

function Get-Text([string]$key) { if ($files.ContainsKey($key)) { [Text.Encoding]::ASCII.GetString($files[$key]) } }
function Format-Num([double]$x) { $x.ToString('F6', $inv) }

function Get-Field([string]$text, [string]$field) {
  if ($text -match "(?m)^\s*$field\s+([-\d.]+)(?:\s+([-\d.]+)\s+([-\d.]+))?") {
    @($Matches[1..3] | Where-Object { $_ } | ForEach-Object { [double]::Parse($_, $inv) })
  }
}
# the reference AI data for a car: its own from -References, else -Reference
function Get-Reference([string]$car) {
  $name = if ($References.ContainsKey($car)) { $References[$car].ToLower() } else { $Reference.ToLower() }
  $text = Get-Text "tune/vehicle/$name.aivehicledata"
  if (-not $text) { throw "reference traffic car '$name' not found in the archives" }
  [pscustomobject]@{ Name = $name; Text = $text; Size = (Get-Field $text 'Size') }
}
$null = Get-Reference '' # (fails early on a bad -Reference)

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
  $r = Get-Reference $car
  $ref = $r.Text
  $k = [Math]::Min(3.0, [Math]::Max(0.7, ($w * $l) / ($r.Size[0] * $r.Size[2])))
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
  Write-Host ('{0,-12} size {1:N2} x {2:N2} x {3:N2} m, mass x{4:N2} of {5}' -f $car, $w, $h, $l, $k, $r.Name)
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

# Fenders (vppanoz FNDR0-1: the round front wings, a part of their own that
# turns with the wheel) have no ambient slot either: dropped at the end of
# the package, the traffic Panoz showed bare front wheels. They become the
# breakable parts BREAK<n> (drawn at their pivot like the breakables; the
# ambient reads break0-3 right after WHL3), with the pivot and banger data
# copied to match ($script:fenders: the indices moved, for the caller).
function Convert-Package([byte[]]$b, [int]$KeepPaints = 0) {
  if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'PKG3') { return $null }
  $keep = New-Object System.Collections.Generic.List[object]
  $late = New-Object System.Collections.Generic.List[object]
  $fndr = New-Object System.Collections.Generic.List[object]
  $script:fenders = @()
  $text = [Text.Encoding]::ASCII.GetString($b)
  $pos = 4
  while ($pos -lt $b.Length) {
    if ([Text.Encoding]::ASCII.GetString($b, $pos, 4) -ne 'FILE') { return $null }
    $n = $b[$pos + 4]
    $name = [Text.Encoding]::ASCII.GetString($b, $pos + 5, $n).TrimEnd([char]0)
    $size = [BitConverter]::ToUInt32($b, $pos + 5 + $n)
    $len = 4 + 1 + $n + 4 + $size
    $e = [pscustomobject]@{ Name = $name; Start = $pos; Len = $len; Head = 9 + $n; Data = $null; NewName = $null }
    if ($name -eq 'shaders' -and $KeepPaints -gt 0) { $e.Data = Limit-Paints $b ($pos + 9 + $n) $size $KeepPaints }
    # (RLIGHT: no ambient slot. SIREN / SRN / TRAILER_HITCH: parts of the
    # emergency vehicles and trucks the ambient reader has no slot for
    # either; a SIREN between TLIGHT and WHL0 would stop it at WHL0)
    if ($name -match '^(RLIGHT|SIREN\d|SRN\d|TRAILER_HITCH)_') { }
    elseif ($name -match '^FNDR([0-3])_(\w+)$' -and $text -notmatch "BREAK$($Matches[1])_") {
      $e.NewName = "BREAK$($Matches[1])_$($Matches[2])"
      if ($script:fenders -notcontains [int]$Matches[1]) { $script:fenders += [int]$Matches[1] }
      $fndr.Add($e)
    }
    elseif ($name -match '^BLIGHT_') { $late.Add($e) }
    elseif ($name -eq 'shaders') { foreach ($x in $late) { $keep.Add($x) }; $late.Clear(); $keep.Add($e) }
    else { $keep.Add($e) }
    $pos += $len
  }
  if ($pos -ne $b.Length) { return $null }
  if ($fndr.Count) {
    # in break order, just after the last WHL3 entry
    $at = 0
    for ($i = 0; $i -lt $keep.Count; $i++) { if ($keep[$i].Name -match '^WHL3_') { $at = $i + 1 } }
    $keep.InsertRange($at, [object[]]@($fndr | Sort-Object NewName))
  }
  $ms = New-Object IO.MemoryStream
  $ms.Write($b, 0, 4)
  foreach ($e in $keep) {
    if ($e.NewName) {
      $nb = [Text.Encoding]::ASCII.GetBytes($e.NewName + [char]0)
      $ms.Write($b, $e.Start, 4)  # (FILE)
      $ms.WriteByte([byte]$nb.Length)
      $ms.Write($nb, 0, $nb.Length)
      $ms.Write($b, $e.Start + $e.Head - 4, $e.Len - $e.Head + 4)  # (size, data)
    } elseif ($e.Data) {
      $ms.Write($b, $e.Start, $e.Head - 4)  # (FILE, the name)
      $ms.Write([BitConverter]::GetBytes([uint32]$e.Data.Length), 0, 4)
      $ms.Write($e.Data, 0, $e.Data.Length)
    } else { $ms.Write($b, $e.Start, $e.Len) }
  }
  , $ms.ToArray()
}

# Files are queued and written only once every table has passed the checks.
$pending = [ordered]@{}
function Write-Out([string]$rel, [byte[]]$data) { $pending[$rel] = $data }

$usable = @{}
foreach ($car in $stockCars) {
  # a stock traffic model: used as it is, if the game has all of it
  if ($files.ContainsKey("geometry/$car.pkg") -and $files.ContainsKey("geometry/$($car)_whl0.mtx") -and $files.ContainsKey("tune/vehicle/$car.aivehicledata")) {
    $usable[$car] = $true
  } else { Write-Warning "$car isn't a whole traffic model in the archives (model, wheels, AI data); skipped" }
}
foreach ($car in $copyCars) {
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
  foreach ($i in $fenders) {
    $m = $files["geometry/$($car)_fndr$i.mtx"]
    if ($m) { Write-Out "geometry\$($t)_BREAK$i.mtx" $m }
    $d = $files["tune/banger/$($car)_fndr$i.dgbangerdata"]
    if ($d -and $BangerData) { Write-Out "tune\banger\$($t)_BREAK$i.dgBangerData" $d }
    Write-Host ('{0,-12} fender FNDR{1} as the breakable BREAK{1}' -f $car, $i)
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
  $stockNames = @($entries | ForEach-Object { $_[0].ToLower() })
  $dup = @($list | Where-Object { $stockNames -contains $_ })
  if ($dup) { Write-Warning "$key already has $($dup -join ', '); not added again" }
  $list = @($list | Where-Object { $stockNames -notcontains $_ })
  if (-not $list) { continue }
  # the game's limit: 32 different models (aiVehicleManager's vehicle data)
  $types = @($stockNames + $list | Sort-Object -Unique).Count
  if ($types -gt [Math]::Min($MaxTypes, 32)) {
    throw "$key would have $types different traffic models; the game takes 32 at most (-MaxTypes $MaxTypes). Drop some cars from -Cars."
  }
  $top = $entries[-1][1]
  $new = @()
  foreach ($e in $entries) { $new += ('{0} {1} {2}' -f $e[0], (Format-Num ($e[1] / $top * (1 - $Share))), $e[2]) }
  $wsum = 0.0
  foreach ($car in $list) { $wsum += Get-Weight $car }
  $acc = 0.0
  for ($i = 0; $i -lt $list.Count; $i++) {
    $acc += Get-Weight $list[$i]
    $c = if ($i -eq $list.Count - 1) { 1.0 } else { (1 - $Share) + $Share * $acc / $wsum }
    $name = if ($list[$i] -match '^va_') { $list[$i] } else { "$($list[$i])$suffix" }
    $new += ('{0} {1} 0' -f $name, (Format-Num $c))
  }
  $table = @('[Ambient Types/Density]', "$($entries.Count + $list.Count)") + $new
  if ($from -eq $key) {
    $h = $tab.Header
    $out = @($lines[0..($h - 1)]) + $table + @($lines[($h + 2 + $tab.Count)..($lines.Count - 1)])
  } else {
    $out = $lines + @('', "# Ambient types: $from's, with the player cars (make-player-traffic.ps1)") + $table + @('')
  }
  Write-Out ($key -replace '/', '\') ([Text.Encoding]::ASCII.GetBytes($out -join "`r`n"))
  $shares = @($list | ForEach-Object { '{0} {1:N1}%' -f $_, (100 * $Share * (Get-Weight $_) / $wsum) })
  Write-Host ('{0,-24} {1} stock entries (from {2}) + {3} cars at {4:P0}, {5} models: {6}' -f $key, $entries.Count, $from, $list.Count, $Share, $types, ($shares -join ', '))
}
Remove-Generated   # (only now: a refused table leaves the old files in place)
foreach ($rel in $pending.Keys) {
  $dest = Join-Path $outRoot $rel
  New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
  [IO.File]::WriteAllBytes($dest, $pending[$rel])
}
Write-Host "Wrote $($pending.Count) files (set $($Set): $($allCars.Count) cars in traffic, share $Share)."
