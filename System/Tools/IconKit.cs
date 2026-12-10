// IconKit - GHOST SETUP app icon looks. Takes an app's own icon, lifts the logo out of it and
// redraws it in a set of looks (Ghost Spectre neon, recoloured, galaxy...). C# 5 (Windows PowerShell 5.1 Add-Type).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class IconKit
{
    public const int S = 256;
    const double CX = 127.5, CY = 127.5, DISC = 124.0;

    // ------------------------------------------------------------ icon source
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern uint PrivateExtractIcons(string f, int i, int cx, int cy, IntPtr[] h, int[] id, uint n, uint fl);
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);

    // 256px icon from an .exe/.dll/.ico (largest frame Windows can give)
    public static Bitmap Extract(string file) { return Extract(file, 0); }
    public static Bitmap Extract(string file, int index)
    {
        if (file.EndsWith(".png", StringComparison.OrdinalIgnoreCase))
        {
            Bitmap p = new Bitmap(S, S, PixelFormat.Format32bppArgb);
            using (Bitmap raw = new Bitmap(file)) using (Graphics g = Graphics.FromImage(p)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(raw, 0, 0, S, S); }
            return p;
        }
        if (file.EndsWith(".ico", StringComparison.OrdinalIgnoreCase))
        {
            Bitmap fromIco = ReadIco256(file);
            if (fromIco != null) return fromIco;
        }
        IntPtr[] h = new IntPtr[1]; int[] id = new int[1];
        uint n = PrivateExtractIcons(file, index, S, S, h, id, 1, 0);
        if (n == 0 || h[0] == IntPtr.Zero) return null;
        Bitmap bm = new Bitmap(S, S, PixelFormat.Format32bppArgb);
        using (Icon ic = Icon.FromHandle(h[0])) using (Graphics g = Graphics.FromImage(bm)) g.DrawIcon(ic, new Rectangle(0, 0, S, S));
        DestroyIcon(h[0]);
        return bm;
    }

    // reads the biggest frame of an .ico (PNG or 32-bit BMP)
    static Bitmap ReadIco256(string path)
    {
        byte[] b = File.ReadAllBytes(path);
        int n = BitConverter.ToUInt16(b, 4); int best = -1, bestW = 0, off = 0, size = 0;
        for (int i = 0; i < n; i++) { int o = 6 + 16 * i; int w = b[o] == 0 ? 256 : b[o]; if (w > bestW) { bestW = w; best = i; off = (int)BitConverter.ToUInt32(b, o + 12); size = (int)BitConverter.ToUInt32(b, o + 8); } }
        if (best < 0) return null;
        Bitmap src;
        if (b[off] == 0x89) { src = new Bitmap(new MemoryStream(b, off, size)); }
        else
        {
            int hs = (int)BitConverter.ToUInt32(b, off); int w = BitConverter.ToInt32(b, off + 4); int bpp = BitConverter.ToUInt16(b, off + 14);
            if (bpp != 32) return null;
            src = new Bitmap(w, w, PixelFormat.Format32bppArgb);
            BitmapData bd = src.LockBits(new Rectangle(0, 0, w, w), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            byte[] px = new byte[w * w * 4];
            for (int y = 0; y < w; y++) Array.Copy(b, off + hs + (w - 1 - y) * w * 4, px, y * w * 4, w * 4);
            Marshal.Copy(px, 0, bd.Scan0, px.Length); src.UnlockBits(bd);
        }
        if (src.Width == S) return src;
        Bitmap o2 = new Bitmap(S, S, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(o2)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.DrawImage(src, 0, 0, S, S); }
        return o2;
    }

    // ------------------------------------------------------------ masks
    static double Cl(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
    static double Ss(double a, double b, double x) { double t = Cl((x - a) / (b - a)); return t * t * (3 - 2 * t); }

    static double[] ReadArgb(Bitmap bm, out double[] r, out double[] g, out double[] bl)
    {
        BitmapData bd = bm.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] px = new byte[S * S * 4]; Marshal.Copy(bd.Scan0, px, 0, px.Length); bm.UnlockBits(bd);
        double[] a = new double[S * S]; r = new double[S * S]; g = new double[S * S]; bl = new double[S * S];
        for (int i = 0; i < S * S; i++) { bl[i] = px[i * 4] / 255.0; g[i] = px[i * 4 + 1] / 255.0; r[i] = px[i * 4 + 2] / 255.0; a[i] = px[i * 4 + 3] / 255.0; }
        return a;
    }

    // Logo = the light (or, on a light icon, the dark) part of the icon, centred and sized like Discord's logo
    public static double[] LogoMask(Bitmap src) { return LogoMask(src, "light"); }
    // light: the light part of the icon is the logo (Discord, Steam, Epic, NVIDIA, Xbox...)
    // alpha: the whole coloured shape is the logo (AMP text, ShareX swirl, OpenCode cube)
    // shape: the coloured shape, with its contrasting details cut out (Brave's lion face)
    public static double[] LogoMask(Bitmap src, string mode)
    {
        double[] r, g, b; double[] a = ReadArgb(src, out r, out g, out b);
        if (mode == "alpha" || mode == "shape")
        {
            double[] m0 = new double[S * S]; List<double> ls = new List<double>(); double[] lm = new double[S * S];
            for (int i = 0; i < S * S; i++) { lm[i] = 0.30 * r[i] + 0.59 * g[i] + 0.11 * b[i]; if (a[i] > 0.6) ls.Add(lm[i]); }
            ls.Sort(); double med = ls.Count > 0 ? ls[ls.Count / 2] : 0.5;
            for (int i = 0; i < S * S; i++) { double cut = mode == "shape" ? Ss(0.22, 0.38, Math.Abs(lm[i] - med)) : 0; m0[i] = Cl(a[i] * 1.03) * (1 - cut); }
            return Normalize(m0, 156.0);
        }
        List<double> lums = new List<double>();
        double[] lum = new double[S * S];
        for (int i = 0; i < S * S; i++) { lum[i] = 0.30 * r[i] + 0.59 * g[i] + 0.11 * b[i]; if (a[i] > 0.6) lums.Add(lum[i]); }
        if (lums.Count < 50) return new double[S * S];
        lums.Sort();
        double bg = lums[lums.Count / 2], hi = lums[(int)(lums.Count * 0.98)], lo = lums[(int)(lums.Count * 0.02)];
        bool invert = (hi - bg) < (bg - lo);            // light icon with a dark logo
        double[] m = new double[S * S];
        for (int i = 0; i < S * S; i++)
        {
            double t = invert ? Ss(bg - 0.35 * (bg - lo), bg - 0.75 * (bg - lo), lum[i]) : Ss(bg + 0.35 * (hi - bg), bg + 0.75 * (hi - bg), lum[i]);
            m[i] = t * Cl(a[i] * 1.05);
        }
        return Normalize(m, 156.0);
    }

    // centre the mask and scale its bounding box to 'size' px
    static double[] Normalize(double[] m, double size)
    {
        int x0 = S, y0 = S, x1 = -1, y1 = -1;
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) if (m[y * S + x] > 0.3) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
        if (x1 < 0) return m;
        double bw = x1 - x0 + 1, bh = y1 - y0 + 1; if (bw / bh > 2.2) size *= 1.22; double k = size / Math.Max(bw, bh);
        Bitmap src = MaskToBmp(m, Color.White), dst = new Bitmap(S, S, PixelFormat.Format32bppArgb);
        using (Graphics gr = Graphics.FromImage(dst))
        {
            gr.InterpolationMode = InterpolationMode.HighQualityBicubic; gr.PixelOffsetMode = PixelOffsetMode.HighQuality;
            float dw = (float)(bw * k), dh = (float)(bh * k);
            gr.DrawImage(src, new RectangleF((float)(CX + 0.5 - dw / 2), (float)(CY + 0.5 - dh / 2), dw, dh), new RectangleF(x0, y0, (float)bw, (float)bh), GraphicsUnit.Pixel);
        }
        double[] r, g, b; return ReadArgb(dst, out r, out g, out b);
    }

    public static Bitmap MaskToBmp(double[] m, Color c)
    {
        Bitmap bm = new Bitmap(S, S, PixelFormat.Format32bppArgb);
        BitmapData bd = bm.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        byte[] px = new byte[S * S * 4];
        for (int i = 0; i < S * S; i++) { px[i * 4] = c.B; px[i * 4 + 1] = c.G; px[i * 4 + 2] = c.R; px[i * 4 + 3] = (byte)(255 * Cl(m[i])); }
        Marshal.Copy(px, 0, bd.Scan0, px.Length); bm.UnlockBits(bd); return bm;
    }

    static double[] Disc(double radius, double soft)
    {
        double[] m = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double d = Math.Sqrt((x - CX) * (x - CX) + (y - CY) * (y - CY)); m[y * S + x] = Cl((radius - d) / soft + 0.5); }
        return m;
    }
    static double[] RingMask(double radius, double width)
    {
        double[] m = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double d = Math.Sqrt((x - CX) * (x - CX) + (y - CY) * (y - CY)); m[y * S + x] = Cl(width / 2 - Math.Abs(d - radius) + 0.5); }
        return m;
    }
    // enclosed gaps inside the logo (Discord's eyes, Steam's hub...)
    static double[] Holes(double[] logo)
    {
        bool[] outside = new bool[S * S]; Queue<int> q = new Queue<int>();
        for (int i = 0; i < S; i++) foreach (int p in new int[] { i, (S - 1) * S + i, i * S, i * S + S - 1 }) if (!outside[p] && logo[p] < 0.5) { outside[p] = true; q.Enqueue(p); }
        while (q.Count > 0)
        {
            int p = q.Dequeue(), x = p % S, y = p / S;
            int[] nb = { x > 0 ? p - 1 : -1, x < S - 1 ? p + 1 : -1, y > 0 ? p - S : -1, y < S - 1 ? p + S : -1 };
            foreach (int n in nb) if (n >= 0 && !outside[n] && logo[n] < 0.5) { outside[n] = true; q.Enqueue(n); }
        }
        double[] h = new double[S * S];
        // keep only small enclosed gaps (eyes, letter holes) - big ones would turn into a glowing blob
        int[] comp = new int[S * S]; int cid = 0;
        for (int i0 = 0; i0 < S * S; i0++)
        {
            if (outside[i0] || logo[i0] >= 0.5 || comp[i0] != 0) continue;
            cid++; List<int> cells = new List<int>(); comp[i0] = cid; q.Enqueue(i0);
            while (q.Count > 0)
            {
                int p = q.Dequeue(), x = p % S, y = p / S; cells.Add(p);
                int[] nb = { x > 0 ? p - 1 : -1, x < S - 1 ? p + 1 : -1, y > 0 ? p - S : -1, y < S - 1 ? p + S : -1 };
                foreach (int n in nb) if (n >= 0 && !outside[n] && logo[n] < 0.5 && comp[n] == 0) { comp[n] = cid; q.Enqueue(n); }
            }
            int bx0 = S, by0 = S, bx1 = 0, by1 = 0; foreach (int p in cells) { int px = p % S, py = p / S; if (px < bx0) bx0 = px; if (px > bx1) bx1 = px; if (py < by0) by0 = py; if (py > by1) by1 = py; }
            double bw = bx1 - bx0 + 1, bh = by1 - by0 + 1, fill = cells.Count / (bw * bh), aspect = Math.Max(bw, bh) / Math.Min(bw, bh);
            // only round "eyes" (Discord eyes, Steam hub) - not letter gaps like the inside of Epic's P
            if (cells.Count <= 900 && cells.Count >= 20 && aspect < 1.5 && fill > 0.68) foreach (int p in cells) h[p] = 1.0;
        }
        // soft edge
        for (int y = 1; y < S - 1; y++) for (int x = 1; x < S - 1; x++) { int i = y * S + x; if (h[i] == 0 && logo[i] < 0.99 && (h[i - 1] == 1 || h[i + 1] == 1 || h[i - S] == 1 || h[i + S] == 1)) h[i] = 1 - logo[i]; }
        return h;
    }
    // separable box blur x3 (close to gaussian)
    public static double[] Blur(double[] m, int r)
    {
        double[] a = (double[])m.Clone(), t = new double[S * S];
        for (int pass = 0; pass < 3; pass++)
        {
            for (int y = 0; y < S; y++) { double s = 0; for (int x = -r; x <= r; x++) s += a[y * S + Math.Min(S - 1, Math.Max(0, x))]; for (int x = 0; x < S; x++) { t[y * S + x] = s / (2 * r + 1); s += a[y * S + Math.Min(S - 1, x + r + 1)] - a[y * S + Math.Max(0, x - r)]; } }
            for (int x = 0; x < S; x++) { double s = 0; for (int y = -r; y <= r; y++) s += t[Math.Min(S - 1, Math.Max(0, y)) * S + x]; for (int y = 0; y < S; y++) { a[y * S + x] = s / (2 * r + 1); s += t[Math.Min(S - 1, y + r + 1) * S + x] - t[Math.Max(0, y - r) * S + x]; } }
        }
        return a;
    }

    // ------------------------------------------------------------ canvas (straight alpha, float)
    class Canvas
    {
        public double[] R = new double[S * S], G = new double[S * S], B = new double[S * S], A = new double[S * S];
        public void Over(Color c, double[] m, double k)
        {
            double cr = c.R / 255.0, cg = c.G / 255.0, cb = c.B / 255.0;
            for (int i = 0; i < S * S; i++) { double a = Cl(m[i] * k); if (a <= 0) continue; double na = a + A[i] * (1 - a); R[i] = (cr * a + R[i] * A[i] * (1 - a)) / na; G[i] = (cg * a + G[i] * A[i] * (1 - a)) / na; B[i] = (cb * a + B[i] * A[i] * (1 - a)) / na; A[i] = na; }
        }
        public void OverRgb(double[] r, double[] g, double[] b, double[] m)
        {
            for (int i = 0; i < S * S; i++) { double a = Cl(m[i]); if (a <= 0) continue; double na = a + A[i] * (1 - a); R[i] = (r[i] * a + R[i] * A[i] * (1 - a)) / na; G[i] = (g[i] * a + G[i] * A[i] * (1 - a)) / na; B[i] = (b[i] * a + B[i] * A[i] * (1 - a)) / na; A[i] = na; }
        }
        public Bitmap ToBitmap()
        {
            Bitmap bm = new Bitmap(S, S, PixelFormat.Format32bppArgb);
            BitmapData bd = bm.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            byte[] px = new byte[S * S * 4];
            for (int i = 0; i < S * S; i++) { px[i * 4] = (byte)(255 * Cl(B[i])); px[i * 4 + 1] = (byte)(255 * Cl(G[i])); px[i * 4 + 2] = (byte)(255 * Cl(R[i])); px[i * 4 + 3] = (byte)(255 * Cl(A[i])); }
            Marshal.Copy(px, 0, bd.Scan0, px.Length); bm.UnlockBits(bd); return bm;
        }
    }
    static double[] Scale(double[] a, double k) { double[] o = new double[S * S]; for (int i = 0; i < S * S; i++) o[i] = a[i] * k; return o; }
    static double[] TopLight() { double[] o = new double[S * S]; for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) o[y * S + x] = Cl(1 - y / (S * 0.55)); return o; }
    // AMP's colours, measured from its icon: pink FCA0E4 -> lavender C8A0F0 -> teal 68D4C0, left to right, a little slanted
    static void AmpGradient(out double[] R, out double[] G, out double[] B)
    {
        R = new double[S * S]; G = new double[S * S]; B = new double[S * S];
        double[,] st = { { 252, 160, 228 }, { 200, 160, 240 }, { 104, 212, 192 } };
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++)
        {
            double t = Cl(((x - 52) * 0.82 + (y - 52) * 0.30) / 162.0); int k = t < 0.5 ? 0 : 1; double u = t < 0.5 ? t * 2 : (t - 0.5) * 2;
            double dk = 1 - 0.12 * (y / (double)S);
            int i = y * S + x;
            R[i] = (st[k, 0] + (st[k + 1, 0] - st[k, 0]) * u) / 255.0 * dk; G[i] = (st[k, 1] + (st[k + 1, 1] - st[k, 1]) * u) / 255.0 * dk; B[i] = (st[k, 2] + (st[k + 1, 2] - st[k, 2]) * u) / 255.0 * dk;
        }
    }
    static double[] Mul(double[] a, double[] b) { double[] o = new double[S * S]; for (int i = 0; i < S * S; i++) o[i] = a[i] * b[i]; return o; }
    static Color Hex(string h) { return Color.FromArgb(Convert.ToInt32(h.Substring(0, 2), 16), Convert.ToInt32(h.Substring(2, 2), 16), Convert.ToInt32(h.Substring(4, 2), 16)); }
    static Color Mix(Color a, Color b, double t) { return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t)); }

    // gradient disc: linear (top-left -> bottom-right) or radial (light spot upper-left)
    static void GradientDisc(Canvas c, Color c1, Color c2, bool radial)
    {
        double[] disc = Disc(DISC, 1.0);
        double[] r = new double[S * S], g = new double[S * S], b = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++)
        {
            double t = radial ? Cl(Math.Sqrt((x - 105.0) * (x - 105.0) + (y - 80.0) * (y - 80.0)) / 210.0) : Cl((x + y) / (2.0 * S));
            int i = y * S + x; r[i] = (c1.R + (c2.R - c1.R) * t) / 255.0; g[i] = (c1.G + (c2.G - c1.G) * t) / 255.0; b[i] = (c1.B + (c2.B - c1.B) * t) / 255.0;
        }
        c.OverRgb(r, g, b, disc);
    }

    // ------------------------------------------------------------ looks
    public static readonly string[] Styles = { "ghost-neon-purple", "ghost-neon-red", "ghost-neon-violet", "ghost-phantom", "ghost-minimal", "galaxy", "gradient", "gradient-solid", "black", "red", "purple", "white", "blurple-pink", "midnight" };

    public static Bitmap Render(double[] logo, string style)
    {
        Canvas c = new Canvas(); double[] disc = Disc(DISC, 1.0);
        switch (style)
        {
            case "ghost-neon-purple": Neon(c, logo, Hex("B44CFF"), Hex("24123A"), Hex("07040D")); break;
            case "ghost-neon-red": Neon(c, logo, Hex("FF2E4D"), Hex("3A1016"), Hex("0C0405")); break;
            case "ghost-neon-violet": Neon(c, logo, Hex("8F5BFF"), Hex("1D1640"), Hex("06050F")); break;
            case "ghost-phantom":   // black logo cut out of the dark, lit by a neon edge
                {
                    Color neon = Hex("B05CFF");
                    GradientDisc(c, Hex("1C1824"), Hex("050407"), true);
                    double[] holes = Holes(logo);
                    double[] inner = Blur(logo, 1); for (int i = 0; i < S * S; i++) inner[i] = Ss(0.80, 0.97, inner[i]) * logo[i];
                    double[] edge = new double[S * S]; for (int i = 0; i < S * S; i++) edge[i] = Cl(logo[i] - inner[i] * 0.9);
                    c.Over(neon, Mul(Blur(logo, 6), disc), 0.75);
                    c.Over(neon, Mul(Blur(logo, 2), disc), 0.9);
                    c.Over(Hex("0B0A0E"), logo, 1.0);
                    c.Over(Mix(neon, Color.White, 0.35), edge, 1.0);
                    c.Over(neon, Blur(holes, 2), 1.0);
                    c.Over(Mix(neon, Color.White, 0.6), holes, 1.0);
                    break;
                }
            case "ghost-minimal":   // Ghost Spectre minimal: crisp white on black, faint rim
                GradientDisc(c, Hex("17171B"), Hex("020203"), true);
                c.Over(Color.FromArgb(255, 255, 255), RingMask(DISC - 2.5, 1.4), 0.16);
                c.Over(Color.White, logo, 1.0);
                break;
            case "galaxy":
                {
                    double[] r, g, b; Nebula(4242, out r, out g, out b);
                    c.OverRgb(r, g, b, disc);
                    c.Over(Hex("05030C"), Mul(Blur(logo, 7), disc), 0.6);    // dark halo so the logo reads over the stars
                    c.Over(Hex("B79CFF"), Mul(Blur(logo, 4), disc), 0.45);
                    c.Over(Hex("E9DDFF"), Blur(logo, 1), 0.6);
                    c.Over(Hex("FBF8FF"), logo, 1.0);
                    break;
                }
            case "black": Flat(c, logo, Hex("2B2D31"), Hex("0E0F11"), Color.White); break;
            case "red": Flat(c, logo, Hex("FF4D5E"), Hex("C21F30"), Color.White); break;
            case "purple": Flat(c, logo, Hex("A55BFF"), Hex("6A1FD6"), Color.White); break;
            case "white": Flat(c, logo, Hex("FFFFFF"), Hex("E6E8F0"), Hex("5865F2")); break;
            case "blurple-pink": Flat(c, logo, Hex("5865F2"), Hex("EB459E"), Color.White); break;
            case "gradient":   // AMP style: dark disc, logo filled with the pink -> lavender -> teal gradient and glowing in it
                {
                    double[] r, g, b; AmpGradient(out r, out g, out b);
                    double[] ring = RingMask(DISC - 4.5, 2.2);
                    GradientDisc(c, Hex("15131C"), Hex("050407"), true);
                    c.OverRgb(r, g, b, Scale(Mul(Blur(logo, 9), disc), 0.55));
                    c.OverRgb(r, g, b, Scale(Mul(Blur(ring, 3), disc), 0.6));
                    c.OverRgb(r, g, b, ring);
                    c.OverRgb(r, g, b, logo);
                    c.Over(Color.White, Mul(logo, TopLight()), 0.28);   // glossy top
                    break;
                }
            case "gradient-solid":   // AMP gradient disc, dark logo
                {
                    double[] r, g, b; AmpGradient(out r, out g, out b);
                    c.OverRgb(r, g, b, disc);
                    c.Over(Color.White, Mul(disc, TopLight()), 0.22);
                    c.Over(Hex("2A1838"), Mul(Blur(logo, 3), disc), 0.35);
                    c.Over(Hex("16101F"), logo, 1.0);
                    break;
                }
            case "midnight": Flat(c, logo, Hex("1E2040"), Hex("090A14"), Hex("7983FF")); break;
            default: throw new ArgumentException("unknown look: " + style);
        }
        return c.ToBitmap();
    }
    static void Flat(Canvas c, double[] logo, Color bg1, Color bg2, Color fg) { GradientDisc(c, bg1, bg2, false); c.Over(fg, logo, 1.0); }
    static void Neon(Canvas c, double[] logo, Color neon, Color d1, Color d2)
    {
        double[] disc = Disc(DISC, 1.0), ring = RingMask(DISC - 6.5, 3.2);
        GradientDisc(c, d1, d2, true);
        c.Over(neon, Mul(Blur(logo, 8), disc), 0.6);      // soft bloom, kept off the logo edge so it stays sharp when small
        c.Over(neon, Mul(Blur(logo, 3), disc), 0.75);
        c.Over(neon, Mul(Blur(ring, 4), disc), 0.8);
        c.Over(neon, ring, 1.0);
        c.Over(Color.FromArgb(255, 250, 255), logo, 1.0);
    }

    // ------------------------------------------------------------ folders (Windows folder icon, same looks)
    static double[] RoundRect(float x, float y, float w, float h, float rad)
    {
        using (Bitmap bm = new Bitmap(S, S, PixelFormat.Format32bppArgb)) using (Graphics g = Graphics.FromImage(bm))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            using (GraphicsPath p = new GraphicsPath())
            {
                float d = rad * 2; p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90); p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90); p.CloseFigure();
                g.FillPath(Brushes.White, p);
            }
            double[] r, gg, b; return ReadArgb(bm, out r, out gg, out b);
        }
    }
    static double[] Max(double[] a, double[] b) { double[] o = new double[S * S]; for (int i = 0; i < S * S; i++) o[i] = Math.Max(a[i], b[i]); return o; }
    static double[] Edge(double[] m, int w) { double[] e = Blur(m, w); double[] o = new double[S * S]; for (int i = 0; i < S * S; i++) o[i] = Cl(m[i] - Ss(0.82, 0.98, e[i]) * m[i]) ; return o; }

    public static Bitmap RenderFolder(string style)
    {
        double[] back = Max(RoundRect(22, 50, 212, 160, 16), RoundRect(22, 36, 92, 44, 13));
        double[] front = RoundRect(22, 84, 212, 134, 16);
        double[] all = Max(back, front), top = TopLight();
        double[] frontEdge = Edge(front, 2), allEdge = Edge(all, 2);
        Canvas c = new Canvas();
        switch (style)
        {
            case "ghost-neon-purple": NeonFolder(c, back, front, all, frontEdge, allEdge, Hex("B44CFF")); break;
            case "ghost-neon-red": NeonFolder(c, back, front, all, frontEdge, allEdge, Hex("FF2E4D")); break;
            case "ghost-neon-violet": NeonFolder(c, back, front, all, frontEdge, allEdge, Hex("8F5BFF")); break;
            case "ghost-phantom":
                c.Over(Hex("B05CFF"), Blur(all, 6), 0.55); c.Over(Hex("08070B"), back, 1.0); c.Over(Hex("0E0C13"), front, 1.0);
                c.Over(Hex("C88CFF"), Max(allEdge, frontEdge), 1.0); break;
            case "ghost-minimal":
                c.Over(Hex("141417"), back, 1.0); c.Over(Hex("1E1E23"), front, 1.0); c.Over(Color.White, Max(allEdge, frontEdge), 1.0); break;
            case "galaxy":
                { double[] r, g, b; Nebula(4242, out r, out g, out b);
                  c.OverRgb(r, g, b, back); c.Over(Color.Black, back, 0.35); c.OverRgb(r, g, b, front); c.Over(Hex("E9DDFF"), frontEdge, 0.7); break; }
            case "gradient":   // dark folder, AMP-gradient edges and glow
                { double[] r, g, b; AmpGradientFull(out r, out g, out b);
                  c.OverRgb(r, g, b, Scale(Blur(all, 7), 0.45)); c.Over(Hex("0C0B10"), back, 1.0); c.Over(Hex("15131C"), front, 1.0);
                  c.OverRgb(r, g, b, Max(allEdge, frontEdge)); break; }
            case "gradient-solid":   // AMP gradient folder
                { double[] r, g, b; AmpGradientFull(out r, out g, out b);
                  c.OverRgb(r, g, b, back); c.Over(Hex("1A1024"), back, 0.30); c.OverRgb(r, g, b, front); c.Over(Color.White, Mul(front, top), 0.25); break; }
            case "black": FlatFolder(c, back, front, top, Hex("34363C"), Hex("111214")); break;
            case "red": FlatFolder(c, back, front, top, Hex("FF5A69"), Hex("C21F30")); break;
            case "purple": FlatFolder(c, back, front, top, Hex("AE6BFF"), Hex("6A1FD6")); break;
            case "white": FlatFolder(c, back, front, top, Hex("FFFFFF"), Hex("D9DCE6")); break;
            case "blurple-pink": FlatFolder(c, back, front, top, Hex("5865F2"), Hex("EB459E")); break;
            case "midnight": FlatFolder(c, back, front, top, Hex("2A2D5A"), Hex("0E0F1F")); c.Over(Hex("7983FF"), frontEdge, 0.8); break;
            default: throw new ArgumentException("unknown look: " + style);
        }
        return c.ToBitmap();
    }
    static void FlatFolder(Canvas c, double[] back, double[] front, double[] top, Color c1, Color c2)
    {
        double[] r = new double[S * S], g = new double[S * S], b = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double t = Cl((x + y - 60) / 360.0); int i = y * S + x; r[i] = (c1.R + (c2.R - c1.R) * t) / 255.0; g[i] = (c1.G + (c2.G - c1.G) * t) / 255.0; b[i] = (c1.B + (c2.B - c1.B) * t) / 255.0; }
        c.OverRgb(r, g, b, back); c.Over(Color.Black, back, 0.28); c.OverRgb(r, g, b, front); c.Over(Color.White, Mul(front, top), 0.18);
    }
    static void NeonFolder(Canvas c, double[] back, double[] front, double[] all, double[] fe, double[] ae, Color neon)
    {
        c.Over(neon, Blur(all, 7), 0.5); c.Over(Hex("0B0910"), back, 1.0); c.Over(Hex("15111D"), front, 1.0);
        c.Over(neon, Blur(Max(fe, ae), 2), 0.8); c.Over(Mix(neon, Color.White, 0.45), Max(fe, ae), 1.0);
    }
    static void AmpGradientFull(out double[] R, out double[] G, out double[] B)
    {
        R = new double[S * S]; G = new double[S * S]; B = new double[S * S]; double[,] st = { { 252, 160, 228 }, { 200, 160, 240 }, { 104, 212, 192 } };
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double t = Cl((x * 0.82 + y * 0.30 - 30) / 250.0); int k = t < 0.5 ? 0 : 1; double u = t < 0.5 ? t * 2 : (t - 0.5) * 2; int i = y * S + x;
            R[i] = (st[k, 0] + (st[k + 1, 0] - st[k, 0]) * u) / 255.0; G[i] = (st[k, 1] + (st[k + 1, 1] - st[k, 1]) * u) / 255.0; B[i] = (st[k, 2] + (st[k + 1, 2] - st[k, 2]) * u) / 255.0; }
    }
    public static int BuildFolders(string dir)
    {
        Directory.CreateDirectory(dir); int n = 0;
        Bitmap win = Extract(Environment.ExpandEnvironmentVariables(@"%SystemRoot%\System32\imageres.dll"), -3);
        if (win != null) { foreach (string st in Styles) { using (Bitmap bm = Recolor(win, st)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } } win.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png); return n; }
        foreach (string st in Styles) { using (Bitmap bm = RenderFolder(st)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } }
        using (Bitmap y = RenderFolderWindows()) y.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png);
        return n;
    }
    static Bitmap RenderFolderWindows() { Canvas c = new Canvas(); double[] back = Max(RoundRect(22, 50, 212, 160, 16), RoundRect(22, 36, 92, 44, 13)), front = RoundRect(22, 84, 212, 134, 16); FlatFolder(c, back, front, TopLight(), Hex("FFD35C"), Hex("F0A92A")); return c.ToBitmap(); }

    // ------------------------------------------------------------ This PC (monitor; the screen takes the look)
    public static Bitmap RenderPC(string style)
    {
        double[] bezel = RoundRect(18, 30, 220, 156, 14), screen = RoundRect(28, 40, 200, 134, 7);
        double[] stand = Max(RoundRect(114, 184, 28, 24, 3), RoundRect(74, 202, 108, 16, 8));
        double[] body = Max(bezel, stand), top = TopLight(), scrEdge = Edge(screen, 2), bodyEdge = Edge(body, 2);
        Canvas c = new Canvas();
        Color frame = Hex("1C1C22"), frame2 = Hex("2A2A33");
        bool light = style == "white";
        if (light) { frame = Hex("E6E8EF"); frame2 = Hex("C9CCD6"); }
        // glow behind for the neon-ish looks
        if (style.StartsWith("ghost-neon")) c.Over(NeonOf(style), Blur(body, 8), 0.5);
        if (style == "ghost-phantom") c.Over(Hex("B05CFF"), Blur(body, 6), 0.5);
        if (style == "gradient") { double[] r0, g0, b0; AmpGradientFull(out r0, out g0, out b0); c.OverRgb(r0, g0, b0, Scale(Blur(body, 8), 0.45)); }
        c.Over(frame2, stand, 1.0); c.Over(frame, bezel, 1.0);
        switch (style)
        {
            case "ghost-neon-purple": case "ghost-neon-red": case "ghost-neon-violet":
                { Color n = NeonOf(style); c.Over(Hex("0B0910"), screen, 1.0); c.Over(n, Mul(Blur(screen, 10), screen), 0.35); c.Over(Mix(n, Color.White, 0.45), Max(scrEdge, bodyEdge), 1.0); break; }
            case "ghost-phantom": c.Over(Hex("09080C"), screen, 1.0); c.Over(Hex("C88CFF"), Max(scrEdge, bodyEdge), 1.0); break;
            case "ghost-minimal": c.Over(Hex("0A0A0C"), screen, 1.0); c.Over(Color.White, Max(scrEdge, bodyEdge), 1.0); break;
            case "galaxy": { double[] r, g, b; Nebula(4242, out r, out g, out b); c.OverRgb(r, g, b, screen); c.Over(Hex("E9DDFF"), scrEdge, 0.5); break; }
            case "gradient": case "gradient-solid":
                { double[] r, g, b; AmpGradientFull(out r, out g, out b); c.OverRgb(r, g, b, screen); c.Over(Color.White, Mul(screen, top), 0.22);
                  if (style == "gradient") c.OverRgb(r, g, b, bodyEdge); break; }
            case "black": ScreenFill(c, screen, top, Hex("34363C"), Hex("111214")); break;
            case "red": ScreenFill(c, screen, top, Hex("FF5A69"), Hex("C21F30")); break;
            case "purple": ScreenFill(c, screen, top, Hex("AE6BFF"), Hex("6A1FD6")); break;
            case "white": ScreenFill(c, screen, top, Hex("8E98FF"), Hex("5865F2")); break;
            case "blurple-pink": ScreenFill(c, screen, top, Hex("5865F2"), Hex("EB459E")); break;
            case "midnight": ScreenFill(c, screen, top, Hex("2A2D5A"), Hex("0E0F1F")); c.Over(Hex("7983FF"), scrEdge, 0.8); break;
            default: throw new ArgumentException("unknown look: " + style);
        }
        c.Over(Color.White, Mul(Mul(screen, top), Glare()), light ? 0.10 : 0.07);   // faint glass shine
        return c.ToBitmap();
    }
    static Color NeonOf(string st) { return st == "ghost-neon-red" ? Hex("FF2E4D") : (st == "ghost-neon-violet" ? Hex("8F5BFF") : Hex("B44CFF")); }
    static double[] Glare() { double[] o = new double[S * S]; for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) o[y * S + x] = (x + y * 1.4 < 200) ? 1 : 0; return Blur(o, 2); }
    static void ScreenFill(Canvas c, double[] scr, double[] top, Color c1, Color c2)
    {
        double[] r = new double[S * S], g = new double[S * S], b = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double t = Cl((x + y - 60) / 340.0); int i = y * S + x; r[i] = (c1.R + (c2.R - c1.R) * t) / 255.0; g[i] = (c1.G + (c2.G - c1.G) * t) / 255.0; b[i] = (c1.B + (c2.B - c1.B) * t) / 255.0; }
        c.OverRgb(r, g, b, scr); c.Over(Color.White, Mul(scr, top), 0.12);
    }
    public static int BuildBin(string dir)
    {
        Directory.CreateDirectory(dir); int n = 0; string res = Environment.ExpandEnvironmentVariables(@"%SystemRoot%\System32\imageres.dll");
        Bitmap empty = Extract(res, -55), full = Extract(res, -54); if (empty == null || full == null) return 0;
        foreach (string st in Styles)
        {
            using (Bitmap bm = Recolor(empty, st, true, true)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); }
            using (Bitmap bm = Recolor(full, st, true, true)) { SaveIco(bm, Path.Combine(dir, st + "-full.ico")); }
            n++;
        }
        empty.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png); return n;
    }
    public static int BuildPC(string dir)
    {
        Directory.CreateDirectory(dir); int n = 0;
        Bitmap win = Extract(Environment.ExpandEnvironmentVariables(@"%SystemRoot%\System32\imageres.dll"), -109);
        if (win != null) { foreach (string st in Styles) { using (Bitmap bm = Recolor(win, st, true)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } } win.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png); return n; }
        foreach (string st in Styles) { using (Bitmap bm = RenderPC(st)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } }
        Canvas c = new Canvas(); double[] bezel = RoundRect(18, 30, 220, 156, 14), screen = RoundRect(28, 40, 200, 134, 7), stand = Max(RoundRect(114, 184, 28, 24, 3), RoundRect(74, 202, 108, 16, 8));
        c.Over(Hex("3A3F4A"), stand, 1); c.Over(Hex("2B2F38"), bezel, 1); ScreenFill(c, screen, TopLight(), Hex("4FC3F7"), Hex("1E88E5"));
        using (Bitmap y = c.ToBitmap()) y.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png);
        return n;
    }

    // ------------------------------------------------------------ recolour: the ORIGINAL icon, only its colours change
    // Each pixel keeps its shading (how much lighter/darker it is than the icon's main colour), its alpha and its details.
    // "Body" = the icon's colour (Discord's blurple, Steam's blue, the folder's yellow, the PC's screen...);
    // on a black/grey icon (Epic) the body is its dark part. White/neutral details (logos, text) stay as they are,
    // except in the dark looks where they take the accent colour.
    static void ToHsl(double r, double g, double b, out double h, out double s, out double l)
    {
        double mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b)); l = (mx + mn) / 2; double d = mx - mn;
        if (d < 1e-6) { h = 0; s = 0; return; }
        s = d / (1 - Math.Abs(2 * l - 1) + 1e-9);
        if (mx == r) h = ((g - b) / d + 6) % 6; else if (mx == g) h = (b - r) / d + 2; else h = (r - g) / d + 4; h /= 6;
    }
    static double Lum(double r, double g, double b) { return 0.30 * r + 0.59 * g + 0.11 * b; }

    public static Bitmap Recolor(Bitmap src, string style) { return Recolor(src, style, false); }
    public static Bitmap Recolor(Bitmap src, string style, bool screenOnly) { return Recolor(src, style, screenOnly, false); }
    // keepDetails: everything except the blue part stays exactly as it was (Recycle Bin: only the recycle arrows change)
    public static Bitmap Recolor(Bitmap src, string style, bool screenOnly, bool keepDetails)
    {
        double[] R, G, B; double[] A = ReadArgb(src, out R, out G, out B);
        int n = S * S; double[] sat = new double[n], L = new double[n], hue = new double[n];
        for (int i = 0; i < n; i++) { double h, s, l; ToHsl(R[i], G[i], B[i], out h, out s, out l); hue[i] = h; sat[i] = s * Ss(0.04, 0.15, Math.Min(l, 1 - l) * 2); L[i] = Lum(R[i], G[i], B[i]); }
        // colourful icon or black/grey icon?
        double sw = 0, ss = 0; for (int i = 0; i < n; i++) if (A[i] > 0.5) { sw += 1; ss += sat[i]; }
        bool neutral = sw > 0 && ss / sw < 0.12;
        double[] body = new double[n];
        for (int i = 0; i < n; i++)
        {
            double w = neutral ? 1 - Ss(0.30, 0.55, L[i]) : Ss(0.14, 0.38, sat[i]);
            if (screenOnly) { double hd = Math.Abs(hue[i] - 0.57); hd = Math.Min(hd, 1 - hd); w *= 1 - Ss(0.07, 0.13, hd); }   // This PC: only the blue screen
            body[i] = w;
        }
        // reference brightness of the body, so its own light/dark shading carries over
        List<double> bl = new List<double>(); for (int i = 0; i < n; i++) if (A[i] > 0.5 && body[i] > 0.6) bl.Add(L[i]);
        bl.Sort(); double Lref = bl.Count > 0 ? bl[bl.Count / 2] : 0.5; if (Lref < 0.05) Lref = 0.05;
        bool additive = Lref < 0.2;   // near-black body (Epic): shade by adding, not by ratio
        // Is the coloured part the logo itself (Xbox sphere, NVIDIA eye, AMP text, folder) or a background behind a light logo (Discord, Steam)?
        double det = 0; for (int i = 0; i < n; i++) if (A[i] > 0.5 && body[i] < 0.3 && L[i] > 0.6) det += 1;
        bool logoBody = screenOnly || det / Math.Max(1, sw) < 0.06;
        // bounding box for gradients
        int x0 = S, y0 = S, x1 = 0, y1 = 0; for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) if (A[y * S + x] > 0.3) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
        double bw = Math.Max(1, x1 - x0), bh = Math.Max(1, y1 - y0);
        double[] nr = null, ng = null, nb = null; if (style == "galaxy") Nebula(4242, out nr, out ng, out nb);
        double[] edge = null; Color neon = Color.Empty;
        if (style.StartsWith("ghost-neon")) { neon = NeonOf(style); double[] am = new double[n]; for (int i = 0; i < n; i++) am[i] = A[i]; edge = Edge(am, 2); }

        double[] oR = new double[n], oG = new double[n], oB = new double[n];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++)
        {
            int i = y * S + x; double w = body[i];
            double tx = (x - x0) / bw, ty = (y - y0) / bh;
            double cr, cg, cb;                 // body colour for this pixel (before shading)
            double dr = R[i], dg = G[i], db = B[i];   // detail colour (default: unchanged)
            bool dark = false; double dk1 = 0, dk2 = 0, dk3 = 0;
            switch (style)
            {
                case "red": Grad2(Hex("FF5A69"), Hex("C21F30"), tx, ty, out cr, out cg, out cb); break;
                case "purple": Grad2(Hex("B06CFF"), Hex("6A1FD6"), tx, ty, out cr, out cg, out cb); break;
                case "blurple-pink": Grad2(Hex("5865F2"), Hex("EB459E"), tx, ty, out cr, out cg, out cb); break;
                case "midnight": Grad2(Hex("2C3070"), Hex("10122A"), tx, ty, out cr, out cg, out cb); if (!neutral) Tint(ref dr, ref dg, ref db, Hex("9AA2FF"), 0.55); break;
                case "black": Grad2(Hex("2E3035"), Hex("111214"), tx, ty, out cr, out cg, out cb); break;
                case "white": Grad2(Hex("FFFFFF"), Hex("E3E6EE"), tx, ty, out cr, out cg, out cb); { double ld = Lum(dr, dg, db); if (ld > 0.6) { dr = 0.17; dg = 0.18; db = 0.21; } } break;
                case "gradient-solid": AmpAt(tx, ty, out cr, out cg, out cb); break;
                case "gradient": dark = true; dk1 = 0.09; dk2 = 0.075; dk3 = 0.12; AmpAt(tx, ty, out cr, out cg, out cb); { double ld = Lum(dr, dg, db); if (ld > 0.45) { double t2 = Ss(0.45, 0.8, ld); dr = dr * (1 - t2) + cr * t2; dg = dg * (1 - t2) + cg * t2; db = db * (1 - t2) + cb * t2; } } break;
                case "ghost-neon-purple": case "ghost-neon-red": case "ghost-neon-violet":
                    dark = true; dk1 = neon.R / 255.0 * 0.12 + 0.03; dk2 = neon.G / 255.0 * 0.12 + 0.025; dk3 = neon.B / 255.0 * 0.12 + 0.04; cr = cg = cb = 0;
                    Tint(ref dr, ref dg, ref db, Mix(neon, Color.White, 0.55), 0.75); break;
                case "ghost-phantom": dark = true; dk1 = 0.055; dk2 = 0.045; dk3 = 0.07; cr = cg = cb = 0; Tint(ref dr, ref dg, ref db, Hex("B884FF"), 0.9); break;
                case "ghost-minimal": dark = true; dk1 = 0.07; dk2 = 0.07; dk3 = 0.08; cr = cg = cb = 0; { double ld = Lum(dr, dg, db); dr = dg = db = ld > 0.5 ? 1.0 : ld; } break;
                case "galaxy": cr = nr[i] * 1.15; cg = ng[i] * 1.15; cb = nb[i] * 1.15; break;
                default: throw new ArgumentException("unknown look: " + style);
            }
            if (dark && logoBody)
            {
                dark = false;
                switch (style)
                {
                    case "gradient": break;   // cr/cg/cb already hold the AMP gradient
                    case "ghost-phantom": { Color a2 = Hex("A86CFF"); cr = a2.R / 255.0; cg = a2.G / 255.0; cb = a2.B / 255.0; break; }
                    case "ghost-minimal": cr = cg = cb = 0.93; break;
                    default: { Color a2 = Mix(neon, Color.White, 0.12); cr = a2.R / 255.0; cg = a2.G / 255.0; cb = a2.B / 255.0; break; }
                }
            }
            if (style == "black" && logoBody) { cr = 0.30; cg = 0.31; cb = 0.34; }
            if (keepDetails)
            {
                dr = R[i]; dg = G[i]; db = B[i];
                if (style == "ghost-minimal") { cr = cg = cb = 0.22; }                                        // light glass: dark arrows
                if (style == "white") Grad2(Hex("8E98FF"), Hex("5865F2"), tx, ty, out cr, out cg, out cb);   // same as This PC's screen
            }
            if (style == "midnight" && logoBody) Grad2(Hex("8C95FF"), Hex("4E57C8"), tx, ty, out cr, out cg, out cb);
            if (style == "galaxy" && logoBody) { cr = Cl(0.25 + cr * 1.5); cg = Cl(0.18 + cg * 1.5); cb = Cl(0.35 + cb * 1.4); }
            double f = L[i] / Lref; double br, bg2, bb;
            if (additive && !dark) f = 1 + (L[i] - Lref) * 1.6;
            if (dark) { double k = Math.Min(2.5, Math.Max(0.35, f)); br = dk1 * k; bg2 = dk2 * k; bb = dk3 * k; }
            else if (f >= 1) { double u = Cl((f - 1) * 0.9); br = cr + (1 - cr) * u; bg2 = cg + (1 - cg) * u; bb = cb + (1 - cb) * u; }
            else { double k = Math.Max(0.25, f); br = cr * k; bg2 = cg * k; bb = cb * k; }
            oR[i] = br * w + dr * (1 - w); oG[i] = bg2 * w + dg * (1 - w); oB[i] = bb * w + db * (1 - w);
            if (edge != null) { double e = edge[i] * 0.9; oR[i] += (neon.R / 255.0 - oR[i]) * e; oG[i] += (neon.G / 255.0 - oG[i]) * e; oB[i] += (neon.B / 255.0 - oB[i]) * e; }
        }
        Canvas c = new Canvas(); c.OverRgb(oR, oG, oB, A); return c.ToBitmap();
    }
    static void Grad2(Color a, Color b, double tx, double ty, out double r, out double g, out double bl) { double t = Cl(tx * 0.6 + ty * 0.4); r = (a.R + (b.R - a.R) * t) / 255.0; g = (a.G + (b.G - a.G) * t) / 255.0; bl = (a.B + (b.B - a.B) * t) / 255.0; }
    static void AmpAt(double tx, double ty, out double r, out double g, out double b)
    {
        double[,] st = { { 252, 160, 228 }, { 200, 160, 240 }, { 104, 212, 192 } }; double t = Cl(tx * 0.75 + ty * 0.25); int k = t < 0.5 ? 0 : 1; double u = t < 0.5 ? t * 2 : (t - 0.5) * 2;
        r = (st[k, 0] + (st[k + 1, 0] - st[k, 0]) * u) / 255.0; g = (st[k, 1] + (st[k + 1, 1] - st[k, 1]) * u) / 255.0; b = (st[k, 2] + (st[k + 1, 2] - st[k, 2]) * u) / 255.0;
    }
    static void Tint(ref double r, ref double g, ref double b, Color c, double k) { double l = Lum(r, g, b); if (l < 0.45) return; double t = k * Ss(0.45, 0.85, l); r += (c.R / 255.0 * l * 1.1 - r) * t; g += (c.G / 255.0 * l * 1.1 - g) * t; b += (c.B / 255.0 * l * 1.1 - b) * t; r = Cl(r); g = Cl(g); b = Cl(b); }

    // ------------------------------------------------------------ nebula (domain-warped fBm + stars)
    static int[] perm = new int[512];
    static void Seed(int s) { Random rnd = new Random(s); int[] a = new int[256]; for (int i = 0; i < 256; i++) a[i] = i; for (int i = 255; i > 0; i--) { int j = rnd.Next(i + 1); int t = a[i]; a[i] = a[j]; a[j] = t; } for (int i = 0; i < 512; i++) perm[i] = a[i & 255]; }
    static double Fade(double t) { return t * t * t * (t * (t * 6 - 15) + 10); }
    static double Grad(int h, double x, double y) { switch (h & 7) { case 0: return x + y; case 1: return -x + y; case 2: return x - y; case 3: return -x - y; case 4: return x; case 5: return -x; case 6: return y; default: return -y; } }
    static double Lerp(double t, double a, double b) { return a + t * (b - a); }
    static double Noise(double x, double y) { int X = (int)Math.Floor(x) & 255, Y = (int)Math.Floor(y) & 255; x -= Math.Floor(x); y -= Math.Floor(y); double u = Fade(x), v = Fade(y); int a = perm[X] + Y, b = perm[X + 1] + Y; return Lerp(v, Lerp(u, Grad(perm[a], x, y), Grad(perm[b], x - 1, y)), Lerp(u, Grad(perm[a + 1], x, y - 1), Grad(perm[b + 1], x - 1, y - 1))); }
    static double Fbm(double x, double y, int oct) { double s = 0, amp = 0.5, f = 1; for (int i = 0; i < oct; i++) { s += amp * Noise(x * f, y * f); f *= 2.03; amp *= 0.5; } return s; }
    static void Nebula(int seed, out double[] R, out double[] G, out double[] B)
    {
        Seed(seed); R = new double[S * S]; G = new double[S * S]; B = new double[S * S];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++)
        {
            double u = x / (double)S * 3.2, v = y / (double)S * 3.2;
            double wx = Fbm(u + 1.7, v + 9.2, 4), wy = Fbm(u + 8.3, v + 2.8, 4);
            double n = Fbm(u + 2.2 * wx, v + 2.2 * wy, 6) * 0.5 + 0.5, m = Fbm(u * 1.6 + 5.1, v * 1.6 + 1.3, 5) * 0.5 + 0.5, dust = Fbm(u * 3.1 + 11, v * 3.1 + 4, 4) * 0.5 + 0.5;
            double c = Ss(0.36, 0.74, n), core = Ss(0.62, 0.86, n * (0.7 + 0.6 * m)), dark = Ss(0.55, 0.75, dust) * 0.55;
            double r = 0.04 + 0.50 * c + 0.70 * core, g = 0.04 + 0.16 * c + 0.45 * core * core, b = 0.16 + 0.80 * c + 0.30 * core;
            r *= 0.45 + 0.95 * m; b *= 1.25 - 0.35 * m; g += 0.14 * (1 - m) * c;
            r *= 1 - dark; g *= 1 - dark; b *= 1 - dark * 0.8;
            double dx = (x - S / 2.0) / (S / 2.0), dy = (y - S / 2.0) / (S / 2.0), vig = 1 - 0.35 * (dx * dx + dy * dy);
            int i = y * S + x; R[i] = Cl(r * vig); G[i] = Cl(g * vig); B[i] = Cl(b * vig);
        }
        Random rs = new Random(seed * 7 + 3);
        for (int k = 0; k < 170; k++)
        {
            double sx = rs.NextDouble() * S, sy = rs.NextDouble() * S, t = rs.NextDouble(), rad = 0.45 + 0.85 * t * t * t, a = (90 + 165 * t) / 255.0;
            double tint = rs.NextDouble(); double sr = tint < 0.25 ? 0.80 : 1.0, sg = tint < 0.25 ? 0.85 : (tint < 0.45 ? 0.88 : 1.0), sb = 1.0;
            for (int y = (int)(sy - 2); y <= (int)(sy + 2); y++) for (int x = (int)(sx - 2); x <= (int)(sx + 2); x++)
            {
                if (x < 0 || y < 0 || x >= S || y >= S) continue;
                double d = Math.Sqrt((x + 0.5 - sx) * (x + 0.5 - sx) + (y + 0.5 - sy) * (y + 0.5 - sy)); double w = Cl(rad + 0.5 - d) * a; int i = y * S + x;
                R[i] = R[i] * (1 - w) + sr * w; G[i] = G[i] * (1 - w) + sg * w; B[i] = B[i] * (1 - w) + sb * w;
            }
        }
        for (int k = 0; k < 5; k++)
        {
            double sx = rs.NextDouble() * S, sy = rs.NextDouble() * S, L = 5 + rs.NextDouble() * 9;
            for (int y = (int)(sy - L); y <= (int)(sy + L); y++) for (int x = (int)(sx - L); x <= (int)(sx + L); x++)
            {
                if (x < 0 || y < 0 || x >= S || y >= S) continue;
                double ax = Math.Abs(x + 0.5 - sx), ay = Math.Abs(y + 0.5 - sy), d = Math.Sqrt(ax * ax + ay * ay);
                double flare = (Cl(0.9 - ay) * Cl(1 - ax / L) + Cl(0.9 - ax) * Cl(1 - ay / L)) * 0.6, glow = Cl(1 - d / 9) * 0.25, core = Cl(1.6 - d);
                double w = Cl(flare + glow + core); int i = y * S + x;
                R[i] = R[i] * (1 - w) + 0.93 * w; G[i] = G[i] * (1 - w) + 0.90 * w; B[i] = B[i] * (1 - w) + 1.0 * w;
            }
        }
    }

    // ------------------------------------------------------------ output
    public static void SaveIco(Bitmap bm, string path)
    {
        int[] sizes = { 256, 128, 64, 48, 40, 32, 24, 20, 16 }; List<byte[]> pngs = new List<byte[]>();
        foreach (int z in sizes)
        {
            using (Bitmap t = new Bitmap(z, z, PixelFormat.Format32bppArgb))
            {
                using (Graphics g = Graphics.FromImage(t)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.CompositingQuality = CompositingQuality.HighQuality; g.DrawImage(bm, 0, 0, z, z); }
                using (MemoryStream ms = new MemoryStream()) { t.Save(ms, ImageFormat.Png); pngs.Add(ms.ToArray()); }
            }
        }
        using (BinaryWriter w = new BinaryWriter(File.Create(path)))
        {
            w.Write((ushort)0); w.Write((ushort)1); w.Write((ushort)sizes.Length); int offset = 6 + 16 * sizes.Length;
            for (int i = 0; i < sizes.Length; i++) { byte zb = (byte)(sizes[i] >= 256 ? 0 : sizes[i]); w.Write(zb); w.Write(zb); w.Write((byte)0); w.Write((byte)0); w.Write((ushort)1); w.Write((ushort)32); w.Write((uint)pngs[i].Length); w.Write((uint)offset); offset += pngs[i].Length; }
            foreach (byte[] p in pngs) w.Write(p);
        }
    }

    // build every look for one app into dir\<style>.ico/.png; returns number made
    public static int BuildAll(string iconSource, string dir) { return BuildAll(iconSource, dir, "light"); }
    public static int BuildAll(string iconSource, string dir, string mode)
    {
        Bitmap src = Extract(iconSource); if (src == null) return 0;
        Directory.CreateDirectory(dir); int n = 0;
        src.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png);
        foreach (string st in Styles) { using (Bitmap bm = Recolor(src, st)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } }
        return n;
    }
}
