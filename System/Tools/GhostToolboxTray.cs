// GHOST Toolbox Tray - when you minimize Ghost Toolbox, it goes to the tray (bottom-right, by the clock)
// instead of staying on the taskbar. Click the tray icon to bring it back. Runs in the background, no window.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static class GhostToolboxTray {
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ChangeWindowMessageFilter(uint msg, uint flag);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
    delegate bool EnumProc(IntPtr h, IntPtr l);
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint thread, uint flags);
    static WinEventProc onMinimize;   // kept alive for the hook
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);

    const int SW_HIDE = 0, SW_RESTORE = 9;
    const string Proc = "GHOST-TOOLBOX.X64", Title = "Ghost Toolbox";
    static NotifyIcon tray;
    static IntPtr hidden = IntPtr.Zero;   // the Ghost Toolbox window we put in the tray

    // the main window: visible, belongs to Ghost Toolbox, title exactly "Ghost Toolbox" (not the taskbar monitor)
    static IntPtr FindMain(bool wantVisible) {
        var pids = new System.Collections.Generic.HashSet<uint>();
        foreach (var p in Process.GetProcessesByName(Proc)) pids.Add((uint)p.Id);
        if (pids.Count == 0) return IntPtr.Zero;
        IntPtr found = IntPtr.Zero;
        EnumWindows((h, l) => {
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (!pids.Contains(pid) || (wantVisible && !IsWindowVisible(h))) return true;
            var sb = new StringBuilder(128); GetWindowText(h, sb, 128);
            if (sb.ToString() == Title) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    static Icon PickIcon() {
        // the Ghost Toolbox look chosen in GHOST SETUP > Change app icons, else the program's own icon
        try {
            string cf = @"C:\Tools\GhostIcons\choices.json";
            if (File.Exists(cf)) {
                var m = System.Text.RegularExpressions.Regex.Match(File.ReadAllText(cf), "\"ghosttoolbox\"\\s*:\\s*\"([^\"]+)\"");
                if (m.Success && m.Groups[1].Value != "original") {
                    string ico = Path.Combine(@"C:\Tools\GhostIcons\ghosttoolbox", m.Groups[1].Value + ".ico");
                    if (File.Exists(ico)) return new Icon(ico, SystemInformation.SmallIconSize);
                }
            }
        } catch { }
        try { foreach (var p in Process.GetProcessesByName(Proc)) return Icon.ExtractAssociatedIcon(p.MainModule.FileName); } catch { }
        try { return Icon.ExtractAssociatedIcon(@"C:\Ghost Toolbox\GHOST-TOOLBOX.X64.EXE"); } catch { }
        return SystemIcons.Application;
    }

    static void Restore() {
        if (hidden != IntPtr.Zero && IsWindow(hidden)) { ShowWindow(hidden, SW_RESTORE); SetForegroundWindow(hidden); }
        hidden = IntPtr.Zero; tray.Visible = false;
    }

    // keep our icon out of the ^ overflow so it sits next to the clock
    static void Promote() {
        try {
            string me = Application.ExecutablePath;
            using (var root = Registry.CurrentUser.OpenSubKey(@"Control Panel\NotifyIconSettings")) {
                if (root == null) return;
                foreach (string id in root.GetSubKeyNames())
                    using (var k = Registry.CurrentUser.OpenSubKey(@"Control Panel\NotifyIconSettings\" + id, true)) {
                        var path = k == null ? null : k.GetValue("ExecutablePath") as string;
                        if (path != null && string.Equals(path, me, StringComparison.OrdinalIgnoreCase) && !(k.GetValue("IsPromoted") is int && (int)k.GetValue("IsPromoted") == 1))
                            k.SetValue("IsPromoted", 1, RegistryValueKind.DWord);
                    }
            }
        } catch { }
    }

    [STAThread]
    static void Main() {
        bool created; var mutex = new Mutex(true, "GhostToolboxTray_SingleInstance", out created);
        if (!created) return;
        // runs as admin (Ghost Toolbox does too): let the tray, which is not admin, send us clicks
        ChangeWindowMessageFilter(0x0800, 1);                                          // NotifyIcon click message (WM_USER + 1024)
        ChangeWindowMessageFilter(RegisterWindowMessage("TaskbarCreated"), 1);        // Explorer restarted: put the icon back
        Application.EnableVisualStyles();
        tray = new NotifyIcon { Text = "Ghost Toolbox - click to open", Visible = false };
        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Ghost Toolbox", null, (s, e) => Restore());
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) Restore(); };

        int promoteTicks = 0;
        Action<IntPtr> toTray = h => {
            if (IsWindowVisible(h)) ShowWindow(h, SW_HIDE); hidden = h;
            tray.Icon = PickIcon(); tray.Visible = true; promoteTicks = 2;
        };
        // react the moment any window minimizes (no constant checking); only Ghost Toolbox's main window is touched
        onMinimize = (hook, ev, h, obj, child, thread, time) => {
            if (obj != 0 || hidden != IntPtr.Zero) return;
            IntPtr main = FindMain(true);
            if (main != IntPtr.Zero && main == h) toTray(h);
        };
        SetWinEventHook(0x0016, 0x0016, IntPtr.Zero, onMinimize, 0, 0, 0x0002 | 0x0001);   // EVENT_SYSTEM_MINIMIZESTART, out of context, skip own
        // slow check: closed / brought back while in the tray, and a window already in the tray when this starts
        var timer = new System.Windows.Forms.Timer { Interval = 2000 };
        timer.Tick += (s, e) => {
            if (hidden != IntPtr.Zero) {
                if (!IsWindow(hidden) || (IsWindowVisible(hidden) && !IsIconic(hidden))) { hidden = IntPtr.Zero; tray.Visible = false; }
                else if (promoteTicks > 0 && --promoteTicks == 0) Promote();
                return;
            }
            IntPtr m = FindMain(false);
            if (m != IntPtr.Zero && IsIconic(m)) toTray(m);   // minimized before the hook saw it (e.g. Ghost Toolbox starts minimized)
        };
        timer.Start();
        Application.Run();
        GC.KeepAlive(mutex);
    }
}
