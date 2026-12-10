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
    public static Bitmap Extract(string file)
    {
        if (file.EndsWith(".ico", StringComparison.OrdinalIgnoreCase))
        {
            Bitmap fromIco = ReadIco256(file);
            if (fromIco != null) return fromIco;
        }
        IntPtr[] h = new IntPtr[1]; int[] id = new int[1];
        uint n = PrivateExtractIcons(file, 0, S, S, h, id, 1, 0);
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
    public static double[] LogoMask(Bitmap src)
    {
        double[] r, g, b; double[] a = ReadArgb(src, out r, out g, out b);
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
        double bw = x1 - x0 + 1, bh = y1 - y0 + 1, k = size / Math.Max(bw, bh);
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
    public static readonly string[] Styles = { "ghost-neon-purple", "ghost-neon-red", "ghost-neon-violet", "ghost-phantom", "ghost-minimal", "galaxy", "black", "red", "purple", "white", "gradient", "midnight" };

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
            case "gradient": Flat(c, logo, Hex("5865F2"), Hex("EB459E"), Color.White); break;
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
    public static int BuildAll(string iconSource, string dir)
    {
        Bitmap src = Extract(iconSource); if (src == null) return 0;
        double[] logo = LogoMask(src); Directory.CreateDirectory(dir); int n = 0;
        src.Save(Path.Combine(dir, "_source.png"), ImageFormat.Png);
        foreach (string st in Styles) { using (Bitmap bm = Render(logo, st)) { SaveIco(bm, Path.Combine(dir, st + ".ico")); bm.Save(Path.Combine(dir, st + ".png"), ImageFormat.Png); n++; } }
        return n;
    }
}
