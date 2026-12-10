// CoD Route - a tiny portable program that sends your games through your own free US relay server
// (a WireGuard tunnel to e.g. an Oracle "Always Free" server in San Jose), so Optus only carries
// the traffic as far as the tunnel and the rest goes over US data-centre networks.
// Its settings live in a "data" folder next to the exe. Needs WireGuard (free) - it offers to install it.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net.NetworkInformation;
using System.Reflection;
using System.ServiceProcess;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class CodRoute {
    static readonly string Dir = Path.GetDirectoryName(Application.ExecutablePath);
    static readonly string Data = Path.Combine(Dir, "data");
    static readonly string Conf = Path.Combine(Data, "codroute.conf");
    static readonly string Wg = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"WireGuard\wireguard.exe");
    const string Tunnel = "codroute", RelayIp = "10.66.0.1";

    static readonly Color Bg = Color.FromArgb(14, 12, 20), Panel = Color.FromArgb(28, 24, 40), Purple = Color.FromArgb(160, 90, 255),
                          Pink = Color.FromArgb(255, 105, 200), Dim = Color.FromArgb(150, 140, 170), Good = Color.FromArgb(90, 230, 150), Bad = Color.FromArgb(255, 90, 105);
    static Form form; static Label status, ping, hint; static Button main, setup;
    static System.Windows.Forms.Timer timer; static bool busy;

    static bool IsOn() {
        try { using (var s = new ServiceController("WireGuardTunnel$" + Tunnel)) return s.Status == ServiceControllerStatus.Running || s.Status == ServiceControllerStatus.StartPending; }
        catch { return false; }
    }

    static int Run(string exe, string args, string stdin, out string output) {
        var p = new Process { StartInfo = new ProcessStartInfo(exe, args) { UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = stdin != null } };
        var sb = new StringBuilder();
        p.OutputDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
        p.ErrorDataReceived += (s, e) => { if (e.Data != null) lock (sb) sb.AppendLine(e.Data); };
        p.Start(); p.BeginOutputReadLine(); p.BeginErrorReadLine();
        if (stdin != null) { p.StandardInput.Write(stdin); p.StandardInput.Close(); }
        if (!p.WaitForExit(600000)) { try { p.Kill(); } catch { } }
        p.WaitForExit(); output = sb.ToString(); return p.ExitCode;
    }

    static void Refresh() {
        bool haveConf = File.Exists(Conf), on = IsOn();
        main.Enabled = haveConf && !busy; setup.Enabled = !busy;
        if (!haveConf) { status.Text = "NOT SET UP"; status.ForeColor = Dim; main.Text = "TURN ON"; ping.Text = ""; hint.Text = "Click \"Set up server\" first."; }
        else if (on) { status.Text = "ON"; status.ForeColor = Good; main.Text = "TURN OFF"; hint.Text = "Games now go through your US relay."; }
        else { status.Text = "OFF"; status.ForeColor = Pink; main.Text = "TURN ON"; ping.Text = ""; hint.Text = "Normal internet. Turn on before you queue."; }
        main.BackColor = on ? Panel : Purple;
    }

    static void Ping() {
        if (!IsOn()) return;
        ThreadPool.QueueUserWorkItem(_ => {
            string t;
            try { var r = new Ping().Send(RelayIp, 1500); t = r.Status == IPStatus.Success ? r.RoundtripTime + " ms to the US relay" : "relay not answering"; }
            catch { t = "relay not answering"; }
            try { form.BeginInvoke((Action)(() => { ping.Text = t; ping.ForeColor = t.StartsWith("relay") ? Bad : Color.White; })); } catch { }
        });
    }

    static void Work(string busyText, Action job) {
        busy = true; hint.Text = busyText; Refresh(); hint.Text = busyText;
        var th = new Thread(() => {
            string err = null;
            try { job(); } catch (Exception ex) { err = ex.Message; }
            form.BeginInvoke((Action)(() => { busy = false; Refresh(); if (err != null) MessageBox.Show(form, err, "CoD Route", MessageBoxButtons.OK, MessageBoxIcon.Warning); }));
        }) { IsBackground = true };
        th.Start();
    }

    static bool EnsureWireGuard() {
        if (File.Exists(Wg)) return true;
        if (MessageBox.Show(form, "CoD Route uses WireGuard (free, official) for the tunnel.\n\nInstall it now?", "CoD Route", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return false;
        string o; Run("winget", "install --id WireGuard.WireGuard --exact --silent --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity", null, out o);
        foreach (var p in Process.GetProcessesByName("wireguard")) { try { if (p.MainWindowHandle != IntPtr.Zero) p.CloseMainWindow(); } catch { } }   // its own window pops up after install
        if (!File.Exists(Wg)) throw new Exception("WireGuard did not install. Get it from wireguard.com/install and try again.");
        return true;
    }

    static void Toggle() {
        bool on = IsOn();
        if (!on && !EnsureWireGuard()) return;
        Work(on ? "Turning off..." : "Connecting...", () => {
            string o;
            if (on) Run(Wg, "/uninstalltunnelservice " + Tunnel, null, out o);
            else {
                if (Run(Wg, "/installtunnelservice \"" + Conf + "\"", null, out o) != 0) throw new Exception("Could not start the tunnel:\n" + o.Trim());
                for (int i = 0; i < 20 && !IsOn(); i++) Thread.Sleep(250);
            }
        });
    }

    static string Ask(string title, string text, string value) {
        using (var f = new Form { Text = title, FormBorderStyle = FormBorderStyle.FixedDialog, StartPosition = FormStartPosition.CenterParent, ClientSize = new Size(360, 120),
                                  MaximizeBox = false, MinimizeBox = false, BackColor = Bg, ForeColor = Color.White, Font = form.Font }) {
            var l = new Label { Text = text, Left = 14, Top = 12, Width = 332, Height = 36, ForeColor = Dim };
            var t = new TextBox { Text = value, Left = 14, Top = 50, Width = 332, BackColor = Panel, ForeColor = Color.White, BorderStyle = BorderStyle.FixedSingle };
            var ok = new Button { Text = "OK", Left = 266, Top = 82, Width = 80, DialogResult = DialogResult.OK, FlatStyle = FlatStyle.Flat, BackColor = Purple };
            ok.FlatAppearance.BorderSize = 0; f.Controls.AddRange(new Control[] { l, t, ok }); f.AcceptButton = ok;
            return f.ShowDialog(form) == DialogResult.OK ? t.Text.Trim() : null;
        }
    }

    static void SaveCode(string code) {
        int i = code.IndexOf("CODROUTE:"); if (i < 0) throw new Exception("No setup code found.");
        string b64 = code.Substring(i + 9).Trim().Split(new[] { ' ', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)[0];
        string conf = Encoding.UTF8.GetString(Convert.FromBase64String(b64));
        if (!conf.Contains("[Peer]") || !conf.Contains("Endpoint")) throw new Exception("That setup code is not valid.");
        Directory.CreateDirectory(Data); File.WriteAllText(Conf, conf.Replace("\n", "\r\n"));
    }

    static void Setup() {
        var menu = new ContextMenuStrip { BackColor = Panel, ForeColor = Color.White, ShowImageMargin = false };
        menu.Items.Add("Set up my server (needs its IP + SSH key file)", null, (s, e) => SetupViaSsh());
        menu.Items.Add("Paste a setup code (CODROUTE:...)", null, (s, e) => {
            try { SaveCode(Clipboard.GetText()); if (IsOn()) Toggle(); Refresh(); hint.Text = "Saved. Click TURN ON."; }
            catch (Exception ex) { MessageBox.Show(form, ex.Message + "\n\nCopy the whole CODROUTE: line first.", "CoD Route"); }
        });
        menu.Items.Add("Show how to get a free server", null, (s, e) => MessageBox.Show(form,
            "1. Make a free Oracle Cloud account (cloud.oracle.com) - Home region: US West (San Jose).\n" +
            "2. Create a Compute instance: image Ubuntu, shape that says \"Always Free\". Download the SSH private key.\n" +
            "3. In its subnet's Security List, add an Ingress rule: source 0.0.0.0/0, UDP, port 51820.\n" +
            "4. Copy the instance's Public IP, then here: Set up server > Set up my server.",
            "Free server - 4 steps", MessageBoxButtons.OK, MessageBoxIcon.Information));
        menu.Show(setup, new Point(0, setup.Height));
    }

    static void SetupViaSsh() {
        string host = Ask("Your server", "Server public IP (or user@IP). Oracle Ubuntu user is \"ubuntu\".", "");
        if (string.IsNullOrEmpty(host)) return;
        if (!host.Contains("@")) host = "ubuntu@" + host;
        string key;
        using (var d = new OpenFileDialog { Title = "Pick the SSH private key you downloaded for the server", Filter = "SSH key|*.key;*.pem;*.ppk;*|All files|*.*" }) {
            if (d.ShowDialog(form) != DialogResult.OK) return; key = d.FileName;
        }
        Work("Setting up your server (1-3 min)...", () => {
            Directory.CreateDirectory(Data);
            string k = Path.Combine(Data, "server-ssh.key"); File.Copy(key, k, true);
            string o; Run("icacls", "\"" + k + "\" /inheritance:r /grant:r \"" + Environment.UserName + ":R\" /grant:r SYSTEM:F /grant:r Administrators:F", null, out o);   // ssh refuses keys others can read
            string script;
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("setup.sh")) using (var r = new StreamReader(s)) script = r.ReadToEnd().Replace("\r\n", "\n");
            string ssh = Path.Combine(Environment.SystemDirectory, @"OpenSSH\ssh.exe"); if (!File.Exists(ssh)) ssh = "ssh";
            Run(ssh, "-i \"" + k + "\" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 -o BatchMode=yes " + host + " \"sudo bash -s\"", script, out o);
            if (!o.Contains("CODROUTE:")) throw new Exception("Server setup did not finish.\n\n" + (o.Length > 900 ? o.Substring(o.Length - 900) : o).Trim());
            SaveCode(o); bool wasOn = IsOn(); if (wasOn) { string x; Run(Wg, "/uninstalltunnelservice " + Tunnel, null, out x); }
        });
    }

    [STAThread]
    static void Main() {
        bool created; var mutex = new Mutex(true, "CodRoute_SingleInstance", out created); if (!created) return;
        Application.EnableVisualStyles();
        form = new Form { Text = "CoD Route", ClientSize = new Size(340, 206), FormBorderStyle = FormBorderStyle.FixedSingle, MaximizeBox = false,
                          StartPosition = FormStartPosition.CenterScreen, BackColor = Bg, ForeColor = Color.White, Font = new Font("Segoe UI", 9.5f) };
        try { form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        var title = new Label { Text = "CoD ROUTE", Left = 18, Top = 14, AutoSize = true, Font = new Font("Segoe UI Black", 16f), ForeColor = Purple };
        var sub = new Label { Text = "your free US relay", Left = 20, Top = 46, AutoSize = true, ForeColor = Dim };
        status = new Label { Left = 200, Top = 18, Width = 122, TextAlign = ContentAlignment.MiddleRight, Font = new Font("Segoe UI Black", 14f) };
        ping = new Label { Left = 20, Top = 74, Width = 300, Height = 22, Font = new Font("Segoe UI Semibold", 11f) };
        main = new Button { Left = 18, Top = 104, Width = 304, Height = 46, FlatStyle = FlatStyle.Flat, Font = new Font("Segoe UI Black", 12f), ForeColor = Color.White, Cursor = Cursors.Hand };
        main.FlatAppearance.BorderColor = Purple; main.Click += (s, e) => Toggle();
        setup = new Button { Text = "Set up server ▾", Left = 18, Top = 160, Width = 130, Height = 28, FlatStyle = FlatStyle.Flat, BackColor = Panel, ForeColor = Color.White, Cursor = Cursors.Hand };
        setup.FlatAppearance.BorderSize = 0; setup.Click += (s, e) => Setup();
        hint = new Label { Left = 156, Top = 160, Width = 170, Height = 30, ForeColor = Dim, Font = new Font("Segoe UI", 8f) };
        form.Controls.AddRange(new Control[] { title, sub, status, ping, main, setup, hint });
        form.FormClosing += (s, e) => {   // closing puts your normal internet back
            if (IsOn() && File.Exists(Wg)) { string o; Run(Wg, "/uninstalltunnelservice " + Tunnel, null, out o); }
        };
        timer = new System.Windows.Forms.Timer { Interval = 2000 }; timer.Tick += (s, e) => { if (!busy) Refresh(); Ping(); }; timer.Start();
        Refresh(); Ping();
        Application.Run(form);
        GC.KeepAlive(mutex);
    }
}
