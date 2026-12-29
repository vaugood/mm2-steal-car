<#
  Real keyboard input for autotest runs. Lua can't drive the car itself (the
  game resets the car's inputs every frame), so a scenario asks for key
  presses by writing lines like these to modtown_autotest.log:

    KEYS down UP        hold a key
    KEYS up UP          release it
    KEYS tap E          press and release
    KEYS release        release everything held (mouse buttons too)
    MOUSE move 400 -50 [500]   move the mouse, in steps spread over that many ms
                        (at most 3000; no key or shot is done meanwhile)
    MOUSE down LEFT     hold a mouse button (LEFT, RIGHT, MIDDLE)
    MOUSE up LEFT       release it
    MOUSE click LEFT    press and release
    MOUSE state         report whether the pointer is kept inside the window
    MOUSE away 1500 [up]  put the desktop in front for that many ms, then the
                        game again; reports the pointer's freedom meanwhile.
                        up: everything held is let go while the desktop is in front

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
  [DllImport("user32.dll")] static extern bool ClipCursor(IntPtr none);
  public static void FreeCursor() { ClipCursor(IntPtr.Zero); }
  [StructLayout(LayoutKind.Sequential)] struct CLIP { public int l, t, r, b; }
  [DllImport("user32.dll")] static extern bool GetClipCursor(out CLIP c);
  [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
  public static string CursorState() { CLIP c; GetClipCursor(out c); return "pointer may move in " + (c.r - c.l) + " x " + (c.b - c.t); }
  public static bool FocusDesktop() { return SetForegroundWindow(GetShellWindow()); }
  [StructLayout(LayoutKind.Sequential)] public struct SPOT { public int x, y; }
  [DllImport("user32.dll")] static extern bool GetCursorPos(out SPOT p);
  [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr hWnd, ref SPOT p);
  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr hWnd, out CLIP c);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(SPOT p);
  // is the pointer on the game's picture (not on its frame, nor on anything else)?
  public static bool PointerOnGame(IntPtr hWnd) {
    SPOT p; CLIP c;
    if (!GetCursorPos(out p) || WindowFromPoint(p) != hWnd) return false;
    if (!ScreenToClient(hWnd, ref p) || !GetClientRect(hWnd, out c)) return false;
    return p.x >= 0 && p.y >= 0 && p.x < c.r && p.y < c.b;
  }
  // relative mouse movement and buttons (MOUSEEVENTF_*: 1 move, 2/4 left
  // down/up, 8/16 right, 32/64 middle)
  public static uint Mouse(int dx, int dy, uint flags) {
    var i = new INPUT[1];
    i[0].type = 0;
    i[0].u.mi.dx = dx; i[0].u.mi.dy = dy; i[0].u.mi.dwFlags = flags;
    return SendInput(1, i, Marshal.SizeOf(typeof(INPUT)));
  }
  // the whole way in steps of 1 ms, as a gaming mouse; stops when the game isn't in front
  public static string MouseMove(IntPtr hWnd, int dx, int dy, int ms) {
    int n = Math.Max(1, ms), sx = 0, sy = 0;
    var w = System.Diagnostics.Stopwatch.StartNew();
    for (int k = 1; k <= n; k++) {
      if (GetForegroundWindow() != hWnd) return "STOPPED at " + sx + " " + sy + " (game window not in front)";
      int tx = (int)((long)dx * k / n), ty = (int)((long)dy * k / n);
      if (tx != sx || ty != sy) { Mouse(tx - sx, ty - sy, 1); sx = tx; sy = ty; }
      while (w.ElapsedMilliseconds < k && k < n) System.Threading.Thread.SpinWait(200);
    }
    return "sent " + sx + " " + sy + " in " + w.ElapsedMilliseconds + " ms";
  }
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
  '1' = 0x02, $false; '6' = 0x07, $false; '7' = 0x08, $false; '9' = 0x0A, $false; Z = 0x2C, $false; T = 0x14, $false
  ESC = 0x01, $false; P = 0x19, $false; B = 0x30, $false; U = 0x16, $false; N = 0x31, $false; M = 0x32, $false
}
$script:GameKeysHeld = New-Object System.Collections.Generic.HashSet[string]
$script:GameButtons = @{ LEFT = 2, 4; RIGHT = 8, 16; MIDDLE = 32, 64 }  # down, up
$script:GameButtonsHeld = New-Object System.Collections.Generic.HashSet[string]

function Send-GameButton([string]$Name, [bool]$Up) {
  $flags = $script:GameButtons[$Name.ToUpper()]
  if (-not $flags) { return "unknown button '$Name'" }
  if ($Up) {
    # (only one we pressed: the person's own may be down)
    if ($script:GameButtonsHeld.Remove($Name.ToUpper())) { [void][ModtownKeys]::Mouse(0, 0, $flags[1]) }
  } else {
    [void][ModtownKeys]::Mouse(0, 0, $flags[0])
    [void]$script:GameButtonsHeld.Add($Name.ToUpper())
  }
  $null
}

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
  if ($Line -match 'MOUSE state') { return "mouse: $([ModtownKeys]::CursorState())" }
  if ($Line -match 'MOUSE away (\d+)( up)?') {
    $letGo = [bool]$Matches[2]
    $ms = [Math]::Min(5000, [int]$Matches[1])
    [void][ModtownKeys]::Focus($Process.MainWindowHandle)  # (only the window in front may hand it on)
    $ok = [ModtownKeys]::FocusDesktop()
    Start-Sleep -Milliseconds ([int]($ms / 2))
    if ($letGo -and $ok) { Clear-GameKeys }
    Start-Sleep -Milliseconds ([int]($ms / 2))
    $front = [ModtownKeys]::GetForegroundWindow() -eq $Process.MainWindowHandle
    $state = [ModtownKeys]::CursorState()
    [void][ModtownKeys]::Focus($Process.MainWindowHandle)
    return "mouse: away $ms ms (desktop in front $ok, game in front $front): $state"
  }
  if ($Line -match 'MOUSE (move|down|up|click) (\S+)(?: (-?\d+))?(?: (\d+))?') { return Invoke-GameMouse $Matches[1] $Matches[2] $Matches[3] $Matches[4] $Process }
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
    'release' { Clear-GameKeys }
  }
  "keys: $action $key (focus $focused)$(if ($err) { " - $err" })"
}

# the mouse: like keys, only while the game's window is in front
function Invoke-GameMouse([string]$Action, [string]$What, [string]$Dy, [string]$Ms, [System.Diagnostics.Process]$Process) {
  if ($Action -eq 'up') { return "mouse: up $What $(Send-GameButton $What $true)" }
  $hwnd = $Process.MainWindowHandle
  [void][ModtownKeys]::Focus($hwnd)
  if ([ModtownKeys]::GetForegroundWindow() -ne $hwnd) {
    Start-Sleep -Milliseconds 150
    if ([ModtownKeys]::GetForegroundWindow() -ne $hwnd) { return "mouse: $Action $What SKIPPED (game window not in front)" }
  }
  if ($Action -eq 'move') {
    if ($What -notmatch '^-?\d+$') { return "mouse: bad move '$What'" }
    $time = if ($Ms) { [Math]::Min(3000, [int]$Ms) } else { 0 }
    return "mouse: move $What $Dy - $([ModtownKeys]::MouseMove($hwnd, [int]$What, [int]('0' + $Dy -replace '^0-', '-'), $time))"
  }
  # a press goes to whatever is under the pointer: never outside the game
  # (the game lets go of the pointer in menus and in some views)
  if (-not [ModtownKeys]::PointerOnGame($hwnd)) { return "mouse: $Action $What SKIPPED (pointer not on the game's picture)" }
  $err = Send-GameButton $What $false
  if ($Action -eq 'click') { Start-Sleep -Milliseconds 60; [void](Send-GameButton $What $true) }
  "mouse: $Action $What$(if ($err) { " - $err" })"
}

function Clear-GameKeys {
  foreach ($k in @($script:GameKeysHeld)) { [void](Send-GameKey $k $true) }
  foreach ($b in @($script:GameButtonsHeld)) { [void](Send-GameButton $b $true) }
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
