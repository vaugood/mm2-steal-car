<#
  Real keyboard input for autotest runs. Lua can't drive the car itself (the
  game resets the car's inputs every frame), so a scenario asks for key
  presses by writing lines like these to modtown_autotest.log:

    KEYS down UP        hold a key
    KEYS up UP          release it
    KEYS tap E          press and release
    KEYS release        release everything held

  run.ps1 dot-sources this file and calls Invoke-GameKeyLine for each new
  log line. Keys are sent as hardware scan codes (DirectInput ignores
  virtual-key-only input) to the game window, which is brought to the front
  first: the game only reads the keyboard while it has focus.
#>

if (-not ('ModtownKeys' -as [type])) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class ModtownKeys {
  [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit)] struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public INPUTUNION u; }
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int cmd);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  const uint KEYEVENTF_EXTENDEDKEY = 1, KEYEVENTF_KEYUP = 2, KEYEVENTF_SCANCODE = 8;
  public static uint Send(ushort scan, bool extended, bool up) {
    var i = new INPUT[1];
    i[0].type = 1;
    i[0].u.ki.wScan = scan;
    i[0].u.ki.dwFlags = KEYEVENTF_SCANCODE | (extended ? KEYEVENTF_EXTENDEDKEY : 0) | (up ? KEYEVENTF_KEYUP : 0);
    return SendInput(1, i, Marshal.SizeOf(typeof(INPUT)));
  }
  // Windows only lets the foreground app hand focus over; a synthetic Alt
  // press counts as user input and lifts that restriction.
  public static bool Focus(IntPtr hWnd) {
    if (GetForegroundWindow() == hWnd) return true;
    keybd_event(0x12, 0, 0, UIntPtr.Zero);
    keybd_event(0x12, 0, 2, UIntPtr.Zero);
    ShowWindow(hWnd, 9);
    return SetForegroundWindow(hWnd);
  }
}
'@
}

# DirectInput scan codes; $true marks extended (E0-prefixed) keys.
$script:GameKeyCodes = @{
  UP = 0x48, $true; DOWN = 0x50, $true; LEFT = 0x4B, $true; RIGHT = 0x4D, $true
  SPACE = 0x39, $false; LSHIFT = 0x2A, $false; LCTRL = 0x1D, $false; ENTER = 0x1C, $false
  E = 0x12, $false; F = 0x21, $false; C = 0x2E, $false; W = 0x11, $false; A = 0x1E, $false
  S = 0x1F, $false; D = 0x20, $false; Q = 0x10, $false; R = 0x13, $false; H = 0x23, $false; G = 0x22, $false
  X = 0x2D, $false; V = 0x2F, $false; Y = 0x15, $false; O = 0x18, $false
  P = 0x19, $false; B = 0x30, $false; U = 0x16, $false; N = 0x31, $false; M = 0x32, $false
}
$script:GameKeysHeld = New-Object System.Collections.Generic.HashSet[string]

function Send-GameKey([string]$Name, [bool]$Up) {
  $code = $script:GameKeyCodes[$Name.ToUpper()]
  if (-not $code) { return "unknown key '$Name'" }
  [void][ModtownKeys]::Send([uint16]$code[0], $code[1], $Up)
  if ($Up) { [void]$script:GameKeysHeld.Remove($Name.ToUpper()) } else { [void]$script:GameKeysHeld.Add($Name.ToUpper()) }
  $null
}

Add-Type -AssemblyName System.Drawing
if (-not ('ModtownWin' -as [type])) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class ModtownWin {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref RECT p);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
}

# "SHOT <label>" in the autotest log: save the game window's picture as
# modtown_shot_<label>.png in the game folder (run.ps1 moves it into the
# run's log folder).
function Save-GameShot([string]$Label, [System.Diagnostics.Process]$Process, [string]$Dir) {
  $hwnd = $Process.MainWindowHandle
  [void][ModtownWin]::SetProcessDPIAware()  # real pixels, not scaled ones
  [void][ModtownKeys]::Focus($hwnd)
  Start-Sleep -Milliseconds 100
  $r = New-Object ModtownWin+RECT
  [void][ModtownWin]::GetClientRect($hwnd, [ref]$r)
  $tl = New-Object ModtownWin+RECT
  [void][ModtownWin]::ClientToScreen($hwnd, [ref]$tl)  # Left/Top used as a POINT
  $bmp = New-Object Drawing.Bitmap ([Math]::Max(1, $r.Right)), ([Math]::Max(1, $r.Bottom))
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($tl.Left, $tl.Top, 0, 0, $bmp.Size)
  $path = Join-Path $Dir "modtown_shot_$Label.png"
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "shot: $path"
}

function Invoke-GameKeyLine([string]$Line, [System.Diagnostics.Process]$Process, [string]$GameDir = (Split-Path -Parent $PSScriptRoot)) {
  if ($Line -match 'SHOT (\w+)') { return Save-GameShot $Matches[1] $Process $GameDir }
  if ($Line -notmatch 'KEYS (down|up|tap|release)\s*(\w*)') { return $null }
  $action, $key = $Matches[1], $Matches[2]
  $hwnd = $Process.MainWindowHandle
  $focused = [ModtownKeys]::Focus($hwnd)
  # Key-ups are always safe; presses only go out if the game really is in
  # front, so they never land in someone else's window.
  if ($action -in 'down', 'tap' -and [ModtownKeys]::GetForegroundWindow() -ne $hwnd) {
    Start-Sleep -Milliseconds 150
    if ([ModtownKeys]::GetForegroundWindow() -ne $hwnd) { return "keys: $action $key SKIPPED (game window not in front)" }
  }
  $err = switch ($action) {
    'down'    { Send-GameKey $key $false }
    'up'      { Send-GameKey $key $true }
    'tap'     { Send-GameKey $key $false; Start-Sleep -Milliseconds 80; Send-GameKey $key $true }
    'release' { foreach ($k in @($script:GameKeysHeld)) { Send-GameKey $k $true } }
  }
  "keys: $action $key (focus $focused)$(if ($err) { " - $err" })"
}

function Clear-GameKeys {
  foreach ($k in @($script:GameKeysHeld)) { [void](Send-GameKey $k $true) }
}

# The complete lines added to a log since the last call. $State is a
# hashtable @{ Pos = 0L; Rest = '' } kept by the caller (the byte offset
# read up to and an unfinished last line). Opened with full sharing, so the
# game keeps appending while we read.
function Read-NewLogLines([string]$Path, [hashtable]$State) {
  $fs = $null
  try {
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete')
  } catch { return }
  try {
    if ($fs.Length -lt $State.Pos) { $State.Pos = 0L; $State.Rest = '' }  # a new file
    $count = [int]($fs.Length - $State.Pos)
    if ($count -le 0) { return }
    [void]$fs.Seek($State.Pos, [IO.SeekOrigin]::Begin)
    $buf = New-Object byte[] $count
    $n = $fs.Read($buf, 0, $count)
    $State.Pos += $n
  } finally { $fs.Dispose() }
  $parts = ($State.Rest + [Text.Encoding]::UTF8.GetString($buf, 0, $n)) -split "`n"
  $State.Rest = $parts[-1]
  if ($parts.Count -le 1) { return }
  return @($parts[0..($parts.Count - 2)] | ForEach-Object { $_.TrimEnd("`r") })
}
