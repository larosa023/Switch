# Small Win32 helpers for the benchmark and preview scripts (keyboard input,
# finding Switch's windows). Dot-source this file.
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class W {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit, Size = 40)] struct INPUT { [FieldOffset(0)] public uint type; [FieldOffset(8)] public KEYBDINPUT ki; }
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint b, string c, uint d);
    [DllImport("user32.dll")] public static extern bool SetSysColors(int n, int[] el, int[] rgb);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("kernel32.dll")] public static extern bool QueryProcessCycleTime(IntPtr h, out ulong cycles);
    public static double Mcycles(IntPtr h) { ulong c; QueryProcessCycleTime(h, out c); return c / 1e6; }
    // Focus a window the way Switch itself does: an Alt tap (with a dummy key
    // so no menu bar opens) unlocks SetForegroundWindow.
    public static void Focus(IntPtr h) {
        Key(0x12, false); Key(0xE8, false); Key(0xE8, true); Key(0x12, true);
        SetForegroundWindow(h);
    }
    public static void Key(ushort vk, bool up) {
        var i = new INPUT[1];
        i[0].type = 1;
        i[0].ki.wVk = vk;
        i[0].ki.dwFlags = up ? 2u : 0u;
        SendInput(1, i, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void Tap(ushort vk) { Key(vk, false); Key(vk, true); }
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    // Visible top-level windows with a title, as "hwnd|class|title".
    public static string[] Windows() {
        var list = new System.Collections.Generic.List<string>();
        EnumWindows((h, l) => {
            if (!IsWindowVisible(h)) return true;
            var t = new System.Text.StringBuilder(512); GetWindowText(h, t, 512);
            if (t.Length == 0) return true;
            var c = new System.Text.StringBuilder(256); GetClassName(h, c, 256);
            list.Add(h.ToInt64() + "|" + c + "|" + t);
            return true;
        }, IntPtr.Zero);
        return list.ToArray();
    }
}
"@

$VK_TAB = 0x09; $VK_CTRL = 0x11; $VK_ALT = 0x12; $VK_ESC = 0x1B
$VK_LEFT = 0x25; $VK_RIGHT = 0x27; $VK_BACK = 0x08

# Ctrl+Alt+Tab: opens Switch and keeps it open (sticky).
function Open-Sticky {
    [W]::Key($VK_CTRL, $false); [W]::Key($VK_ALT, $false)
    [W]::Tap($VK_TAB)
    [W]::Key($VK_ALT, $true); [W]::Key($VK_CTRL, $true)
}

# (PowerShell turns $null into "" for string arguments, so pass the real title.)
function Overlay { [W]::FindWindow("Switch.Overlay", "Switch") }

# Waits until the overlay is visible; returns milliseconds waited, or -1.
function Wait-Visible([double]$timeoutMs = 3000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $h = Overlay
    while ($sw.Elapsed.TotalMilliseconds -lt $timeoutMs) {
        if ($h -eq [IntPtr]::Zero) { $h = Overlay }
        elseif ([W]::IsWindowVisible($h)) { return $sw.Elapsed.TotalMilliseconds }
        [Threading.Thread]::Sleep(0)
    }
    return -1
}

function Wait-Hidden([double]$timeoutMs = 3000) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalMilliseconds -lt $timeoutMs) {
        if (-not [W]::IsWindowVisible((Overlay))) { return }
        Start-Sleep -Milliseconds 5
    }
}

function Type-Text([string]$s) {
    foreach ($ch in $s.ToUpper().ToCharArray()) { [W]::Tap([uint16][char]$ch); Start-Sleep -Milliseconds 140 }
}
