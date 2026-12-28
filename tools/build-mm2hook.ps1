<#
  Builds the modtown mm2hook: NuHook (github.com/Dummiesman/mm2hook) with
  mm2hook/modtown.patch applied, which adds Lua properties the mod needs
  (pedScriptedPed SnapToGround / Variant / VariantCount / Frame; traffic
  speed cap and horn, pedestrian position and animation sequences: see
  docs/lua-api-notes.md, "Modtown hook bindings").

  The source defaults to ..\mm2hook-src\Dummiesman next to the main
  checkout (also when run from a git worktree).

    tools\build-mm2hook.ps1            clone if needed, patch, build
    tools\build-mm2hook.ps1 -Install   ...then copy dinput.dll into the game
                                       (the stock one is kept as
                                       dinput.stock.dll)
    tools\build-mm2hook.ps1 -Restore   put the stock dinput.dll back

  Needs Visual Studio 2022 Build Tools with the C++ workload and a Windows
  10/11 SDK.
#>
param(
  [string]$Src = '',
  [string]$Commit = 'dc081c682c3cc157b2f9d62d4905ae2a6839a439',
  [string]$Configuration = 'Release',
  [switch]$Install,
  [switch]$Restore
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Src) {
  # next to the main checkout, not next to a worktree
  $common = (git -C $root rev-parse --path-format=absolute --git-common-dir 2>$null)
  $main = if ($common) { Split-Path -Parent $common } else { $root }
  $Src = Join-Path (Split-Path -Parent $main) 'mm2hook-src\Dummiesman'
}
$patch = Join-Path $root 'mm2hook\modtown.patch'
$gameDll = Join-Path $root 'dinput.dll'
$stockDll = Join-Path $root 'dinput.stock.dll'

if ($Restore) {
  if (-not (Test-Path $stockDll)) { throw "no dinput.stock.dll to restore" }
  Copy-Item $stockDll $gameDll -Force
  Copy-Item (Join-Path $root 'MM2Hook.stock.pdb') (Join-Path $root 'MM2Hook.pdb') -Force -ErrorAction SilentlyContinue
  "restored the stock mm2hook"
  return
}

# source
if (-not (Test-Path $Src)) {
  git clone https://github.com/Dummiesman/mm2hook $Src
  if ($LASTEXITCODE) { throw "git clone failed" }
}
Push-Location $Src
try {
  git cat-file -e "$Commit^{commit}" 2>$null
  if ($LASTEXITCODE) { git fetch origin; if ($LASTEXITCODE) { throw "git fetch failed" } }
  # --ignore-whitespace: a tree with CRLF line endings still counts as patched
  # (Windows PowerShell turns a redirected stderr line into a stop under
  # 'Stop': git's "patch failed" is an answer here, not an error)
  $ErrorActionPreference = 'Continue'
  git apply --check --reverse --ignore-whitespace $patch 2>$null
  $unpatched = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  if ($unpatched) {
    # not applied yet: start from the pinned commit. Never throw away
    # uncommitted source edits: stash them first (git stash list / pop).
    if (git status --porcelain) {
      git stash push -q -u -m "build-mm2hook.ps1 $(Get-Date -Format s): edits before reset"
      if ($LASTEXITCODE) { throw "could not stash the uncommitted edits in $Src; not resetting it" }
      "stashed uncommitted edits in $Src (git stash list)"
    }
    git checkout -q $Commit -- .
    git apply --whitespace=nowarn --ignore-whitespace $patch
    if ($LASTEXITCODE) { throw "patch did not apply" }
    "patched $Src"
  } else { "patch already applied" }
} finally { Pop-Location }

# build
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$msbuild = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
if (-not $msbuild) { throw "MSBuild not found; install VS2022 Build Tools with the C++ workload" }
# the project pins an old SDK; 10.0 means the newest one installed
& $msbuild (Join-Path $Src 'MM2Hook.vcxproj') /m /nologo /v:minimal `
  "/p:Configuration=$Configuration" /p:Platform=Win32 /p:WindowsTargetPlatformVersion=10.0
if ($LASTEXITCODE) { throw "build failed" }
$built = Join-Path $Src "bin\$Configuration\out\dinput.dll"
if (-not (Test-Path $built)) { $built = Join-Path $Src "bin\$Configuration\MM2Hook.dll" }
"built $built"

if ($Install) {
  if (-not (Test-Path $stockDll)) {
    Copy-Item $gameDll $stockDll
    Copy-Item (Join-Path $root 'MM2Hook.pdb') (Join-Path $root 'MM2Hook.stock.pdb') -ErrorAction SilentlyContinue
  }
  Copy-Item $built $gameDll -Force
  $pdb = Join-Path (Split-Path $built) 'MM2Hook.pdb'
  if (-not (Test-Path $pdb)) { $pdb = Join-Path $Src "bin\$Configuration\MM2Hook.pdb" }
  if (Test-Path $pdb) { Copy-Item $pdb (Join-Path $root 'MM2Hook.pdb') -Force }
  "installed into $gameDll (stock copy: $stockDll)"
}
