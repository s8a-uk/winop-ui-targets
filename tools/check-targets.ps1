<#
.SYNOPSIS
Launches built targets one by one, checks them against PROTOCOL.md and saves a screenshot of each window.

.DESCRIPTION
For each <Targets>\<name>\target.json (a packaged app, with "aumid", is skipped: it must be installed first):
  - usage error: started with only its target.json args (no --state, --x, --y), it exits with code 2 within 10 s and
    shows no window (a "special" target gets only this check)
  - starts it with --state <temp file> --x <X> --y <Y> and waits for "ready" in the state file
  - window: outer top left at X,Y; client area 420x560 scaled to the window's DPI; not TopMost; the foreground window is
    the one before the start (the check first gives the target the right to take the foreground, as a launcher the user
    works in would; so a check on a desktop someone is using can fail on their clicks; skip "targets-foreground": a note)
  - state file: UTF-8 without BOM, protocol 1, "target" is the manifest's name, "pid" owns "hwnd" (a launcher such as
    jpackage's or Electron's may differ from the process started), "hwnd" is a top-level window, "seq" is a positive
    integer that does not go backwards between two reads 300 ms apart, the state keys, "focused" is "" while the target
    is not the active window, rects for every part (differences from PROTOCOL.md's layout table are notes)
  - UI Automation (unless skip has "uia"): each standard part found by AutomationId (target.json "ids" maps the names),
    through the native UIA COM API (CUIAutomation) as WinOp uses it
  - screenshot of the target's own window (PrintWindow), <Out>\<name>.png
  - WM_CLOSE ends the process within 3 s, with exit code 0
Window position and size differences up to -Tolerance px (at 96 DPI) count as fine; layout differences beyond it are
listed as notes. Writes <Out>\report.json, prints a summary and exits with 1 when a target failed.

.PARAMETER Only
Comma-separated output names (folders under -Targets) to check; a name without a target.json there fails.

.PARAMETER AllowMissingIds
Comma-separated output names whose missing AutomationIds are a known, tracked gap: reported as a note instead of a
failure. For CI only, so the rest stays enforced; it does not change target.json (whose "skip" says a check cannot hold).

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tools\check-targets.ps1 -Targets out -Out out\check
#>
param([Parameter(Mandatory)][string]$Targets, [string]$Out, [string[]]$Only, [string[]]$AllowMissingIds = @(),
      [int]$X = 100, [int]$Y = 100, [int]$Tolerance = 6)
$ErrorActionPreference = 'Stop'
$Targets = (Resolve-Path $Targets).Path
if (-not $Out) { $Out = Join-Path $Targets '_check' }
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
# -File passes "a,b" as one string, so split here
function Split-List($list) { @($list -split ',' | ForEach-Object Trim | Where-Object { $_ }) }
$AllowMissingIds = Split-List $AllowMissingIds

Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;

// The native UI Automation COM API (UIA3), as WinOp uses it. The managed System.Windows.Automation client of .NET
// Framework is not used: it does not see every provider (Flutter's IAccessibleEx tree, for one).
// Only the vtable slots up to the methods called here are declared; the stubs keep the slot order of UIAutomationClient.h
[ComImport, Guid("30cbe57d-d9d0-452a-ab13-7ac5ac4825ee"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IUIAutomation {
    void CompareElements(); void CompareRuntimeIds(); void GetRootElement();
    [PreserveSig] int ElementFromHandle(IntPtr hwnd, out IUIAutomationElement element);
    void ElementFromPoint(); void GetFocusedElement(); void GetRootElementBuildCache(); void ElementFromHandleBuildCache();
    void ElementFromPointBuildCache(); void GetFocusedElementBuildCache(); void CreateTreeWalker(); void get_ControlViewWalker();
    void get_ContentViewWalker(); void get_RawViewWalker(); void get_RawViewCondition(); void get_ControlViewCondition();
    void get_ContentViewCondition(); void CreateCacheRequest(); void CreateTrueCondition(); void CreateFalseCondition();
    [PreserveSig] int CreatePropertyCondition(int propertyId, [MarshalAs(UnmanagedType.Struct)] object value, out IntPtr condition);
}
[ComImport, Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IUIAutomationElement {
    void SetFocus(); void GetRuntimeId();
    [PreserveSig] int FindFirst(int scope, IntPtr condition, out IUIAutomationElement found);
}
public static class CheckUia {
    static IUIAutomation uia;
    // true when an element with this AutomationId is a descendant of the window
    public static bool HasAutomationId(IntPtr hwnd, string id) {
        if (uia == null) uia = (IUIAutomation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("ff48dba4-60ef-4201-aa87-54103eef594e")));
        IUIAutomationElement root, found;
        if (uia.ElementFromHandle(hwnd, out root) != 0 || root == null) return false;
        IntPtr cond;
        if (uia.CreatePropertyCondition(30011 /* UIA_AutomationIdPropertyId */, id, out cond) != 0) return false;
        try { return root.FindFirst(4 /* TreeScope_Descendants */, cond, out found) == 0 && found != null; }
        finally { Marshal.Release(cond); }
    }
}

public static class CheckWin32 {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
    public static uint WindowPid(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    // Puts this process in the position of a launcher the user is working in, so that a target started now may take the
    // foreground if it tries (otherwise Windows' foreground lock refuses it, and a target that would steal the
    // foreground from a real launcher passes): a Shift tap makes this the process that received the last input, which
    // may set the foreground and pass that right on to any process (ASFW_ANY)
    public static void GrantForeground() {
        keybd_event(0x10, 0, 0, UIntPtr.Zero); keybd_event(0x10, 0, 2 /* KEYEVENTF_KEYUP */, UIntPtr.Zero);
        AllowSetForegroundWindow(-1);
    }
    // true when the process has a visible top-level window (a dialog included)
    public static bool HasVisibleWindow(uint pid) {
        bool found = false;
        EnumWindows((h, l) => { if (WindowPid(h) == pid && IsWindowVisible(h)) { found = true; return false; } return true; }, IntPtr.Zero);
        return found;
    }
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
    // The window as drawn (PrintWindow), cropped to the visible frame: DWM's extended frame bounds leave out the invisible
    // resize borders that GetWindowRect includes
    public static bool Shot(IntPtr h, string path) {
        RECT r; GetWindowRect(h, out r);
        int w = r.Right - r.Left, hh = r.Bottom - r.Top; if (w <= 0 || hh <= 0) return false;
        RECT f; if (DwmGetWindowAttribute(h, 9, out f, Marshal.SizeOf(typeof(RECT))) != 0) f = r;
        using (var bmp = new Bitmap(w, hh, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(bmp)) { var dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
            var crop = Rectangle.Intersect(new Rectangle(f.Left - r.Left, f.Top - r.Top, f.Right - f.Left, f.Bottom - f.Top), new Rectangle(0, 0, w, hh));
            using (var c = bmp.Clone(crop, bmp.PixelFormat)) c.Save(path, ImageFormat.Png);
        }
        return true;
    }
}
'@
# Physical px everywhere (this process must not be DPI-virtualised): PER_MONITOR_AWARE_V2
[void][CheckWin32]::SetProcessDpiAwarenessContext([IntPtr](-4))

# PROTOCOL.md "Layout": 96-DPI px in the client area
$layout = [ordered]@{
    singleLine = 10, 30, 400, 24; multiLine = 10, 84, 400, 72; incrementButton = 10, 166, 120, 30
    counterLabel = 10, 206, 200, 20; itemList = 10, 256, 400, 140; slider = 10, 426, 400, 45
}
$stateKeys = 'singleLine', 'multiLine', 'counter', 'listTop', 'slider', 'focused'

# The state file as { bom, json }, or $null while it does not exist or cannot be read. A read can meet the rename of
# <path>.tmp over <path>: retry a few times
function Read-State($path) {
    for ($i = 0; $i -lt 10; $i++) {
        if (-not (Test-Path -LiteralPath $path)) { return $null }
        try { $b = [IO.File]::ReadAllBytes($path) } catch { Start-Sleep -Milliseconds 30; continue }
        $bom = $b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF
        $text = [Text.Encoding]::UTF8.GetString($b, $(if ($bom) { 3 } else { 0 }), $b.Length - $(if ($bom) { 3 } else { 0 }))
        try { return [pscustomobject]@{ bom = $bom; json = ($text | ConvertFrom-Json) } } catch { Start-Sleep -Milliseconds 30 }
    }
    $null
}
function Test-PositiveInt($v) { ($v -is [int] -or $v -is [long]) -and $v -gt 0 }
# Ends a process and everything it started (a launcher's JVM or Electron's helpers)
# taskkill writes to stderr when the process is already gone; with $ErrorActionPreference = 'Stop', Windows PowerShell
# would turn that into a terminating error, so it runs with errors ignored
function Stop-Tree($id) {
    if (-not $id) { return }
    $ErrorActionPreference = 'SilentlyContinue'
    try { & taskkill.exe /T /F /PID $id 2>&1 | Out-Null } catch { }
}
# Start-Process with an empty -ArgumentList fails: pass it only when there is one
function Start-Target($exe, $argList, $extra) {
    $sp = @{ FilePath = $exe; WorkingDirectory = (Split-Path $exe); PassThru = $true } + $extra
    $argList = @($argList | Where-Object { $null -ne $_ })   # a manifest without "args" gives one $null
    if ($argList.Count) { $sp.ArgumentList = $argList }
    $p = Start-Process @sp
    [void]$p.Handle   # keeps ExitCode readable after the process has ended
    $p
}

$dirs = @(Get-ChildItem $Targets -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'target.json') })
$report = @()
if ($Only) {
    $names = Split-List $Only
    foreach ($n in $names | Where-Object { $_ -notin $dirs.Name }) {
        $report += [pscustomobject]@{ name = $n; ok = $false; problems = @("no $n\target.json under $Targets"); notes = @() }
    }
    $dirs = @($dirs | Where-Object Name -in $names)
}
foreach ($d in $dirs) {
    $m = Get-Content (Join-Path $d.FullName 'target.json') -Raw | ConvertFrom-Json
    $r = [ordered]@{ name = $m.name; ok = $true; problems = @(); notes = @() }
    function Add-Problem($text) { $r.ok = $false; $r.problems += $text }
    if ($m.aumid) { $r.notes += 'packaged app: not launched'; $r.ok = $null; $report += [pscustomobject]$r; Write-Host "--- $($m.name): skipped (packaged)"; continue }
    Write-Host "--- $($m.name)"
    if ($m.name -ne $d.Name) { Add-Problem "manifest name '$($m.name)' is not its folder's name '$($d.Name)'" }
    $exe = Join-Path $d.FullName $m.command
    if (-not (Test-Path -LiteralPath $exe)) { Add-Problem "command $($m.command) not found"; $report += [pscustomobject]$r; continue }

    # Usage error: no --state, --x, --y -> exit code 2 within 10 s, no window (PROTOCOL.md "Launch")
    $err = Join-Path ([IO.Path]::GetTempPath()) "winop-check-usage-$PID"
    $q = Start-Target $exe @($m.args) @{ RedirectStandardError = "$err.err"; RedirectStandardOutput = "$err.out" }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $shown = $false
    while (-not $q.HasExited -and $sw.ElapsedMilliseconds -lt 10000) {
        if ([CheckWin32]::HasVisibleWindow([uint32]$q.Id)) { $shown = $true }
        Start-Sleep -Milliseconds 50
    }
    if (-not $q.HasExited) { Add-Problem 'usage error: still running 10 s after a start without --state, --x, --y'; Stop-Tree $q.Id }
    elseif ($q.ExitCode -ne 2) { Add-Problem "usage error: exit code $($q.ExitCode), not 2, without --state, --x, --y" }
    if ($shown) { Add-Problem 'usage error: showed a window' }
    $usage = (Get-Content "$err.err" -Raw -ErrorAction SilentlyContinue)
    if ($usage) { $r.usage = $usage.Trim() }
    Remove-Item "$err.err", "$err.out" -ErrorAction SilentlyContinue

    if ($m.kind -ne 'standard') {
        $r.notes += "kind $($m.kind): not the standard screen"
        if ($r.ok) { $r.ok = $null }
        $report += [pscustomobject]$r; continue
    }

    $state = Join-Path ([IO.Path]::GetTempPath()) "winop-check-$($m.name)-$PID.json"
    Remove-Item $state, "$state.tmp" -ErrorAction SilentlyContinue
    $argList = @($m.args) + @('--state', "`"$state`"", '--x', $X, '--y', $Y)
    [CheckWin32]::GrantForeground()
    Start-Sleep -Milliseconds 100
    $fgBefore = [CheckWin32]::GetForegroundWindow()
    $p = Start-Target $exe $argList @{}
    [CheckWin32]::GrantForeground()   # again: the right is passed on to whichever process asks first
    $timeout = if ($m.startupTimeoutMs) { [int]$m.startupTimeoutMs } else { 15000 }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $s = $null
    while ($sw.ElapsedMilliseconds -lt $timeout -and -not $p.HasExited) {
        Start-Sleep -Milliseconds 200
        $s = Read-State $state
        if ($s -and $s.json.ready) { break }
    }
    if ($p.HasExited) { Add-Problem "exited early (code $($p.ExitCode))"; $report += [pscustomobject]$r; continue }
    if (-not $s -or -not $s.json.ready) { Add-Problem "no ready state file within $timeout ms"; Stop-Tree $p.Id; $report += [pscustomobject]$r; continue }
    $r.startupMs = $sw.ElapsedMilliseconds
    # Let the first paint settle, then two reads 300 ms apart (seq must not go backwards); the checks use the second
    Start-Sleep -Milliseconds 700
    $s1 = Read-State $state
    Start-Sleep -Milliseconds 300
    $s2 = Read-State $state
    if (-not $s1 -or -not $s2) { Add-Problem 'state file vanished or unreadable after ready'; Stop-Tree $p.Id; $report += [pscustomobject]$r; continue }
    $s = $s2.json
    $h = [IntPtr][long]$s.hwnd
    if (-not $h -or -not [CheckWin32]::IsWindow($h)) { Add-Problem "hwnd $($s.hwnd) is not a window"; Stop-Tree $p.Id; $report += [pscustomobject]$r; continue }
    $owner = [CheckWin32]::WindowPid($h)

    # State file
    if ($s1.bom -or $s2.bom) { Add-Problem 'state file starts with a UTF-8 BOM' }
    if ($s.protocol -ne 1) { Add-Problem "protocol $($s.protocol)" }
    if ($s.target -ne $m.name) { Add-Problem "state target '$($s.target)', not '$($m.name)'" }
    if (-not (Test-PositiveInt $s.pid)) { Add-Problem "pid '$($s.pid)' is not a positive integer" }
    elseif ($s.pid -ne $owner) { Add-Problem "pid $($s.pid) does not own hwnd $($s.hwnd) (process $owner does)" }
    if ([CheckWin32]::GetAncestor($h, 2) -ne $h) { Add-Problem "hwnd $($s.hwnd) is not a top-level window" }   # GA_ROOT
    if (-not (Test-PositiveInt $s1.json.seq) -or -not (Test-PositiveInt $s.seq)) { Add-Problem "seq '$($s1.json.seq)', '$($s.seq)' is not a positive integer" }
    elseif ($s.seq -lt $s1.json.seq) { Add-Problem "seq went back from $($s1.json.seq) to $($s.seq)" }
    $missing = @($stateKeys | Where-Object { $_ -notin $s.state.PSObject.Properties.Name })
    if ($missing.Count) { Add-Problem "state lacks $($missing -join ', ')" }
    if ('focused' -notin $missing -and $s.state.focused -ne '' -and [CheckWin32]::GetForegroundWindow() -ne $h) { Add-Problem "focused '$($s.state.focused)' while the window is not the active one" }

    # Window
    $dpi = [CheckWin32]::GetDpiForWindow($h); $scale = $dpi / 96.0; $tol = [math]::Ceiling($Tolerance * $scale)
    $wr = New-Object CheckWin32+RECT; [void][CheckWin32]::GetWindowRect($h, [ref]$wr)
    $cr = New-Object CheckWin32+RECT; [void][CheckWin32]::GetClientRect($h, [ref]$cr)
    $r.dpi = $dpi; $r.window = @($wr.Left, $wr.Top, ($wr.Right - $wr.Left), ($wr.Bottom - $wr.Top)); $r.client = @($cr.Right, $cr.Bottom)
    if ([math]::Abs($wr.Left - $X) -gt $tol -or [math]::Abs($wr.Top - $Y) -gt $tol) { Add-Problem "window at $($wr.Left),$($wr.Top), not $X,$Y" }
    $cw = [math]::Round(420 * $scale); $ch = [math]::Round(560 * $scale)
    if ([math]::Abs($cr.Right - $cw) -gt $tol -or [math]::Abs($cr.Bottom - $ch) -gt $tol) { Add-Problem "client $($cr.Right)x$($cr.Bottom), not ${cw}x$ch" }
    if (([long][CheckWin32]::GetWindowLongPtr($h, -20) -band 0x8) -ne 0) { Add-Problem 'TopMost' }
    # The foreground window must be the same one as before the start (handles, as winop-mcp's tests compare them): a target
    # that activates itself, or only deactivates the window that was active, changes it. target.json skip "targets-foreground"
    # says the framework cannot help it: a note then
    $fgAfter = [CheckWin32]::GetForegroundWindow()
    $fgSkip = $m.skip -and $m.skip.PSObject.Properties.Name -contains 'targets-foreground'
    if ($fgAfter -ne $fgBefore) {
        $what = if ($fgAfter -eq $h) { 'took the foreground' } else { "changed the foreground window from 0x{0:X} to 0x{1:X}" -f [long]$fgBefore, [long]$fgAfter }
        if ($fgSkip) { $r.notes += "$what (skip targets-foreground)" } else { Add-Problem $what }
    }

    # Rects
    if ($null -eq $s.rects) { $r.notes += 'rects: null' } else {
        $o = New-Object CheckWin32+POINT; [void][CheckWin32]::ClientToScreen($h, [ref]$o)
        $r.rects = [ordered]@{}
        foreach ($n in $layout.Keys) {
            $got = $s.rects.$n
            if (-not $got) { Add-Problem "no rect for $n"; continue }
            # Back to 96-DPI client coordinates, rounded, for an easy comparison with the table
            $c = @([math]::Round(($got[0] - $o.X) / $scale), [math]::Round(($got[1] - $o.Y) / $scale), [math]::Round($got[2] / $scale), [math]::Round($got[3] / $scale))
            $r.rects[$n] = $c
            $e = $layout[$n]; $off = @(0..3 | Where-Object { [math]::Abs($c[$_] - $e[$_]) -gt $Tolerance })
            # The layout table is a target, not a rule (PROTOCOL.md): a difference is a note
            if ($off.Count) { $r.notes += "layout: $n at $($c -join ','), table $($e -join ',')" }
        }
        if (-not $s.rects.sliderThumb) { $r.notes += 'no sliderThumb' }
    }

    # UI Automation
    $skip = @($m.skip.PSObject.Properties.Name)
    if ('uia' -in $skip) { $r.notes += 'uia skipped' } else {
        $missingUia = @()
        foreach ($n in $layout.Keys) {
            $id = if ($m.ids.$n) { $m.ids.$n } else { $n }
            if (-not [CheckUia]::HasAutomationId($h, $id)) { $missingUia += $n }
        }
        $allowed = $m.name -in $AllowMissingIds
        if ($missingUia.Count -and $allowed) { $r.notes += "UIA: no AutomationId for $($missingUia -join ', ') (allowed by -AllowMissingIds)" }
        elseif ($missingUia.Count) { Add-Problem "UIA: no AutomationId for $($missingUia -join ', ')" }
        elseif ($allowed) { $r.notes += 'every AutomationId found: -AllowMissingIds no longer needs this target' }
    }

    # Screenshot, then WM_CLOSE: the window's process (and the launcher, if another) must end within 3 s
    if ([CheckWin32]::Shot($h, (Join-Path $Out "$($m.name).png"))) { $r.screenshot = "$($m.name).png" }
    [void][CheckWin32]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
    $ownerProc = Get-Process -Id $owner -ErrorAction SilentlyContinue
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $ended = $p.WaitForExit(3000) -and (-not $ownerProc -or $ownerProc.WaitForExit([math]::Max(0, 3000 - $sw.ElapsedMilliseconds)))
    if (-not $ended) { Add-Problem 'still running 3 s after WM_CLOSE'; Stop-Tree $p.Id; Stop-Tree $owner }
    # A crash while closing (an access violation in a timer that outlives the window, say) still ends the process
    elseif ($p.ExitCode -ne 0) { Add-Problem ('exit code 0x{0:X8} after WM_CLOSE, not 0' -f $p.ExitCode) }
    Remove-Item $state, "$state.tmp" -ErrorAction SilentlyContinue
    $report += [pscustomobject]$r
}

$report | ConvertTo-Json -Depth 6 | Set-Content -Encoding utf8 (Join-Path $Out 'report.json')
Write-Host ''
foreach ($r in $report) {
    $mark = if ($null -eq $r.ok) { 'SKIP' } elseif ($r.ok) { 'ok  ' } else { 'FAIL' }
    Write-Host ("{0} {1,-18} {2}" -f $mark, $r.name, (@($r.problems) + @($r.notes | ForEach-Object { "($_)" }) -join '; '))
}
Write-Host "screenshots and report.json in $Out"
$failed = @($report | Where-Object { $_.ok -eq $false })
if ($failed.Count) { Write-Host "FAIL: $(@($failed.name) -join ', ')"; exit 1 }
exit 0   # explicit: a native command's exit code (taskkill's, say) must not become the script's
