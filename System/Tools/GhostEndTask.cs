// GHOST End Task - force-closes the program in front when you press the hotkey (default Alt+4).
// Same as "End task" on the Windows 11 taskbar. Runs in the background, no window.
// Change the key: put it after the exe in the Startup shortcut, e.g.  GhostEndTask.exe ctrl+alt+q
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

static class GhostEndTask {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
    [DllImport("user32.dll")] static extern int GetMessage(out MSG msg, IntPtr hWnd, uint min, uint max);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
    [StructLayout(LayoutKind.Sequential)] struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam, lParam; public uint time; public int x, y; }

    const uint MOD_ALT = 1, MOD_CONTROL = 2, MOD_NOREPEAT = 0x4000, WM_HOTKEY = 0x312;

    // Never kill these - they are Windows itself
    static readonly string[] Protected = {
        "explorer", "dwm", "csrss", "winlogon", "wininit", "lsass", "services", "smss", "svchost", "system",
        "shellexperiencehost", "startmenuexperiencehost", "searchhost", "searchapp", "textinputhost",
        "lockapp", "logonui", "sihost", "fontdrvhost", "ctfmon", "taskmgr", "ghostendtask"
    };

    [STAThread]
    static int Main(string[] args) {
        bool created;
        var mutex = new Mutex(true, "GhostEndTask_SingleInstance", out created);
        if (!created) return 0; // already running

        // Hotkey spec like "alt+4" (default), "ctrl+alt+q", "ctrl+shift+k". Last part = letter or number key.
        string spec = args.Length > 0 ? args[0] : "alt+4";
        uint mods = 0; char key = '4';
        foreach (string part in spec.ToLowerInvariant().Split('+')) {
            string p = part.Trim();
            if (p == "alt") mods |= MOD_ALT;
            else if (p == "ctrl" || p == "control") mods |= MOD_CONTROL;
            else if (p == "shift") mods |= 4;
            else if (p.Length == 1 && char.IsLetterOrDigit(p[0])) key = char.ToUpperInvariant(p[0]);
        }
        if (mods == 0) mods = MOD_ALT;

        if (!RegisterHotKey(IntPtr.Zero, 1, mods | MOD_NOREPEAT, (uint)key)) return 2; // key taken by another app

        MSG msg;
        while (GetMessage(out msg, IntPtr.Zero, 0, 0) > 0) {
            if (msg.message != WM_HOTKEY) continue;
            try { KillForeground(); } catch { }
        }
        GC.KeepAlive(mutex);
        return 0;
    }

    static void KillForeground() {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero || h == GetShellWindow()) return; // desktop
        uint pid; GetWindowThreadProcessId(h, out pid);
        if (pid == 0 || pid == (uint)Process.GetCurrentProcess().Id) return;
        string name;
        try { name = Process.GetProcessById((int)pid).ProcessName.ToLowerInvariant(); } catch { return; }
        if (Array.IndexOf(Protected, name) >= 0) return;
        // Kill the whole program (all its child processes), like End task
        var psi = new ProcessStartInfo("taskkill.exe", "/PID " + pid + " /T /F") { CreateNoWindow = true, UseShellExecute = false, WindowStyle = ProcessWindowStyle.Hidden };
        using (var p = Process.Start(psi)) { p.WaitForExit(5000); }
    }
}
