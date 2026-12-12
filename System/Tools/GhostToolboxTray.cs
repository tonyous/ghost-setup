// GHOST Toolbox Tray - Ghost Toolbox's minimize AND close (X) buttons send it to the tray (bottom-right, by the clock)
// instead of the taskbar / closing it. Click the tray icon to bring it back. Right-click the icon > Exit really closes it.
// Runs in the background, no window. The mouse watch is ONLY switched on while the Ghost Toolbox window is the
// active window (never while you play a game).
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using System.Windows.Automation;
using Microsoft.Win32;

static class GhostToolboxTray {
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ChangeWindowMessageFilter(uint msg, uint flag);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterWindowMessage(string s);
    [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int id, LowLevelMouseProc fn, IntPtr mod, uint thread);
    [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string name);
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct MSLL { public int X, Y; public uint data, flags, time; public IntPtr extra; }
    delegate bool EnumProc(IntPtr h, IntPtr l);
    delegate void WinEventProc(IntPtr hook, uint ev, IntPtr h, int obj, int child, uint thread, uint time);
    delegate IntPtr LowLevelMouseProc(int code, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint thread, uint flags);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    static WinEventProc onMinimize, onForeground;   // kept alive for the hooks
    static LowLevelMouseProc mouseProc;
    static IntPtr mouseHook = IntPtr.Zero;

    const int SW_HIDE = 0, SW_RESTORE = 9;
    const string Proc = "GHOST-TOOLBOX.X64";
    static NotifyIcon tray;
    static IntPtr hidden = IntPtr.Zero;   // the Ghost Toolbox window we put in the tray
    static IntPtr watched = IntPtr.Zero;  // main window the mouse watch is on
    static Rectangle closeBtn = Rectangle.Empty, minBtn = Rectangle.Empty;   // screen rects of its own buttons
    static bool swallowUp;
    static Control ui;                    // to run work on the UI thread from the hooks

    // the MAIN window: belongs to Ghost Toolbox, has a title, not a tool window / helper window
    // (works whatever the title is - "Ghost Toolbox", "Ghost Toolbox V2", ...)
    static bool IsMain(IntPtr h) {
        var sb = new StringBuilder(256); GetWindowText(h, sb, 256); string t = sb.ToString();
        if (t.Length == 0 || t == "Hidden Window" || t.IndexOf("Taskbar Monitor", StringComparison.OrdinalIgnoreCase) >= 0 || t.StartsWith("GDI+") || t.StartsWith(".NET-") || t == "Default IME" || t.EndsWith("NotificationWindow") || t.EndsWith("NotifyWindow")) return false;
        int ex = GetWindowLong(h, -20), st = GetWindowLong(h, -16);
        if ((ex & 0x80) != 0) return false;                        // WS_EX_TOOLWINDOW
        if (GetWindow(h, 4) != IntPtr.Zero && (ex & 0x40000) == 0) return false;   // owned popup (not WS_EX_APPWINDOW)
        RECT r; GetWindowRect(h, out r); if (!IsIconic(h) && (r.R - r.L < 300 || r.B - r.T < 200)) return false;   // small popups / tooltips
        return (st & 0x00C00000) != 0 || (st & 0x00080000) != 0 || (ex & 0x40000) != 0 || t.IndexOf("Ghost", StringComparison.OrdinalIgnoreCase) >= 0;
    }
    static bool Mine(IntPtr h) {
        uint pid; GetWindowThreadProcessId(h, out pid);
        try { return Process.GetProcessById((int)pid).ProcessName.Equals(Proc, StringComparison.OrdinalIgnoreCase); } catch { return false; }
    }
    static IntPtr FindMain(bool wantVisible) {
        var pids = new System.Collections.Generic.HashSet<uint>();
        foreach (var p in Process.GetProcessesByName(Proc)) pids.Add((uint)p.Id);
        if (pids.Count == 0) return IntPtr.Zero;
        IntPtr found = IntPtr.Zero;
        EnumWindows((h, l) => {
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (!pids.Contains(pid) || (wantVisible && !IsWindowVisible(h)) || !IsMain(h)) return true;
            found = h; return false;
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

    static int promoteTicks = 0;
    static void ToTray(IntPtr h) {
        StopWatch();
        if (IsWindowVisible(h)) ShowWindow(h, SW_HIDE); hidden = h;
        tray.Icon = PickIcon(); tray.Visible = true; promoteTicks = 2;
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

    // ---- the window's own minimize / close buttons (found once each time it becomes the active window)
    static void FindButtons(IntPtr h) {
        closeBtn = Rectangle.Empty; minBtn = Rectangle.Empty;
        RECT r; if (!GetWindowRect(h, out r)) return;
        try {
            var el = AutomationElement.FromHandle(h);
            var btns = el.FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Button));
            foreach (AutomationElement b in btns) {
                var br = b.Current.BoundingRectangle; if (br.IsEmpty || br.Y > r.T + 90 || br.X < r.R - 400) continue;   // title-bar area, right side
                string n = (b.Current.Name ?? "").Trim().ToLowerInvariant(), id = (b.Current.AutomationId ?? "").ToLowerInvariant();
                var rc = new Rectangle((int)br.X, (int)br.Y, (int)br.Width, (int)br.Height);
                if (n == "close" || n == "x" || n == "\u2715" || n == "\u00d7" || n == "\u2716" || n == "exit" || n == "\ue8bb" || id.Contains("close") || id.Contains("exit")) closeBtn = rc;
                else if (n == "minimize" || n == "minimise" || n == "_" || n == "\u2014" || n == "\u2013" || n == "-" || n == "\ue921" || id.Contains("minim") || id == "min" || id.Contains("btnmin")) minBtn = rc;
            }
        } catch { }
    }
    // standard Windows title bar: ask the window what is under the mouse
    static int HitTest(IntPtr h, int x, int y) {
        IntPtr res; IntPtr lp = (IntPtr)((y << 16) | (x & 0xFFFF));
        if (SendMessageTimeout(h, 0x0084, IntPtr.Zero, lp, 0x0002, 50, out res) == IntPtr.Zero) return 0;   // WM_NCHITTEST, abort if hung
        return res.ToInt32();
    }
    static IntPtr MouseHook(int code, IntPtr w, IntPtr l) {
        if (code >= 0 && watched != IntPtr.Zero) {
            int msg = w.ToInt32();
            if (msg == 0x0201) {   // left button down
                var m = (MSLL)Marshal.PtrToStructure(l, typeof(MSLL)); var pt = new Point(m.X, m.Y);
                bool hit = closeBtn.Contains(pt) || minBtn.Contains(pt);
                if (!hit && closeBtn.IsEmpty) { int ht = HitTest(watched, m.X, m.Y); hit = ht == 20 || ht == 8; }   // HTCLOSE / HTMINBUTTON
                if (hit) { swallowUp = true; IntPtr h = watched; ui.BeginInvoke((Action)(() => ToTray(h))); return (IntPtr)1; }
            } else if (msg == 0x0202 && swallowUp) { swallowUp = false; return (IntPtr)1; }   // its button-up too
        }
        return CallNextHookEx(mouseHook, code, w, l);
    }
    static void StartWatch(IntPtr h) {
        watched = h; FindButtons(h);
        if (mouseHook == IntPtr.Zero) mouseHook = SetWindowsHookEx(14, mouseProc, GetModuleHandle(null), 0);   // WH_MOUSE_LL
    }
    static void StopWatch() {
        watched = IntPtr.Zero; swallowUp = false;
        if (mouseHook != IntPtr.Zero) { UnhookWindowsHookEx(mouseHook); mouseHook = IntPtr.Zero; }
    }

    [STAThread]
    static void Main() {
        bool created; var mutex = new Mutex(true, "GhostToolboxTray_SingleInstance", out created);
        if (!created) return;
        // runs as admin (Ghost Toolbox does too): let the tray, which is not admin, send us clicks
        ChangeWindowMessageFilter(0x0800, 1);                                          // NotifyIcon click message (WM_USER + 1024)
        ChangeWindowMessageFilter(RegisterWindowMessage("TaskbarCreated"), 1);        // Explorer restarted: put the icon back
        Application.EnableVisualStyles();
        ui = new Control(); ui.CreateControl(); var force = ui.Handle;
        mouseProc = MouseHook;
        tray = new NotifyIcon { Text = "Ghost Toolbox - click to open", Visible = false };
        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Ghost Toolbox", null, (s, e) => Restore());
        menu.Items.Add("Exit Ghost Toolbox", null, (s, e) => {   // the real close, from the tray
            tray.Visible = false; hidden = IntPtr.Zero;
            foreach (var p in Process.GetProcessesByName(Proc)) { try { p.CloseMainWindow(); if (!p.WaitForExit(3000)) p.Kill(); } catch { } }
        });
        tray.ContextMenuStrip = menu;
        tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) Restore(); };

        // minimize (any way: button, Win+Down, taskbar click) -> tray
        onMinimize = (hook, ev, h, obj, child, thread, time) => {
            if (obj != 0 || hidden != IntPtr.Zero) return;
            if (Mine(h) && IsMain(h)) ToTray(h);
        };
        SetWinEventHook(0x0016, 0x0016, IntPtr.Zero, onMinimize, 0, 0, 0x0002 | 0x0001);   // EVENT_SYSTEM_MINIMIZESTART
        // mouse watch on only while Ghost Toolbox's main window is the active window
        onForeground = (hook, ev, h, obj, child, thread, time) => {
            if (h != IntPtr.Zero && Mine(h) && IsMain(h)) StartWatch(h); else StopWatch();
        };
        SetWinEventHook(0x0003, 0x0003, IntPtr.Zero, onForeground, 0, 0, 0x0002 | 0x0001);   // EVENT_SYSTEM_FOREGROUND
        // slow check: closed / brought back while in the tray, a window already minimized, the button spots after a move
        var timer = new System.Windows.Forms.Timer { Interval = 2000 };
        timer.Tick += (s, e) => {
            if (watched != IntPtr.Zero) { if (!IsWindow(watched) || GetForegroundWindow() != watched) StopWatch(); else FindButtons(watched); }
            if (hidden != IntPtr.Zero) {
                if (!IsWindow(hidden) || (IsWindowVisible(hidden) && !IsIconic(hidden))) { hidden = IntPtr.Zero; tray.Visible = false; }
                else if (promoteTicks > 0 && --promoteTicks == 0) Promote();
                return;
            }
            IntPtr m = FindMain(false);
            if (m != IntPtr.Zero && IsIconic(m)) ToTray(m);   // minimized before the hook saw it (e.g. Ghost Toolbox starts minimized)
            IntPtr fg = GetForegroundWindow();
            if (watched == IntPtr.Zero && fg != IntPtr.Zero && Mine(fg) && IsMain(fg)) StartWatch(fg);
        };
        timer.Start();
        Application.Run();
        StopWatch();
        GC.KeepAlive(mutex);
    }
}
