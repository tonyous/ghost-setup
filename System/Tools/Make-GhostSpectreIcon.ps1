param(
    [string]$SrcIco = "$env:LOCALAPPDATA\Discord\app.ico",
    [string]$GhostOrb = "$env:LOCALAPPDATA\StartAllBack\Orbs\ghost-minimal.png",
    [string[]]$OutDirs = @('C:\Tools\GhostIcons\Discord', 'E:\GHOST-SETUP\System\Tools\DiscordIcons')
)
# Two extra Discord icons: 'galaxy' (logo on a nebula) and 'ghost-spectre' (the Ghost Spectre ghost, re-traced sharp)
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices;
public static class Neb {
    static double[] perm = new double[512]; static int[] p = new int[512];
    public static void Seed(int s) { var r = new Random(s); int[] a = new int[256]; for (int i = 0; i < 256; i++) a[i] = i; for (int i = 255; i > 0; i--) { int j = r.Next(i + 1); int t = a[i]; a[i] = a[j]; a[j] = t; } for (int i = 0; i < 512; i++) p[i] = a[i & 255]; }
    static double Fade(double t) { return t * t * t * (t * (t * 6 - 15) + 10); }
    static double Grad(int h, double x, double y) { switch (h & 7) { case 0: return x + y; case 1: return -x + y; case 2: return x - y; case 3: return -x - y; case 4: return x; case 5: return -x; case 6: return y; default: return -y; } }
    public static double Noise(double x, double y) { int X = (int)Math.Floor(x) & 255, Y = (int)Math.Floor(y) & 255; x -= Math.Floor(x); y -= Math.Floor(y); double u = Fade(x), v = Fade(y);
        int a = p[X] + Y, b = p[X + 1] + Y;
        double r = Lerp(v, Lerp(u, Grad(p[a], x, y), Grad(p[b], x - 1, y)), Lerp(u, Grad(p[a + 1], x, y - 1), Grad(p[b + 1], x - 1, y - 1))); return r; }
    static double Lerp(double t, double a, double b) { return a + t * (b - a); }
    public static double Fbm(double x, double y, int oct) { double s = 0, amp = 0.5, f = 1; for (int i = 0; i < oct; i++) { s += amp * Noise(x * f, y * f); f *= 2.03; amp *= 0.5; } return s; }
    static double Cl(double v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }
    static double Ss(double a, double b, double x) { double t = Cl((x - a) / (b - a)); return t * t * (3 - 2 * t); }
    // nebula: deep navy base, violet clouds, magenta/pink cores, blue rim, domain-warped
    public static Bitmap Nebula(int S, int seed) {
        Seed(seed); var bm = new Bitmap(S, S, PixelFormat.Format32bppArgb); var bd = bm.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.WriteOnly, bm.PixelFormat); byte[] px = new byte[S * S * 4];
        for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) {
            double u = x / (double)S * 3.2, v = y / (double)S * 3.2;
            double wx = Fbm(u + 1.7, v + 9.2, 4), wy = Fbm(u + 8.3, v + 2.8, 4);
            double n = Fbm(u + 2.2 * wx, v + 2.2 * wy, 6) * 0.5 + 0.5;          // main cloud
            double m = Fbm(u * 1.6 + 5.1, v * 1.6 + 1.3, 5) * 0.5 + 0.5;        // colour variation
            double dust = Fbm(u * 3.1 + 11, v * 3.1 + 4, 4) * 0.5 + 0.5;         // dark dust lanes
            double c = Ss(0.36, 0.74, n);
            double core = Ss(0.62, 0.86, n * (0.7 + 0.6 * m));
            double dark = Ss(0.55, 0.75, dust) * 0.55;
            // base navy -> violet -> magenta -> pink-white
            double r = 0.04 + 0.50 * c + 0.70 * core, g = 0.04 + 0.16 * c + 0.45 * core * core, b = 0.16 + 0.80 * c + 0.30 * core;
            // blue tint where m is low, magenta where high
            r *= 0.45 + 0.95 * m; b *= 1.25 - 0.35 * m; g += 0.14 * (1 - m) * c;
            r *= 1 - dark; g *= 1 - dark; b *= 1 - dark * 0.8;
            double dx = (x - S / 2.0) / (S / 2.0), dy = (y - S / 2.0) / (S / 2.0); double vig = 1 - 0.35 * (dx * dx + dy * dy);
            r *= vig; g *= vig; b *= vig;
            int i = (y * S + x) * 4; px[i] = (byte)(255 * Cl(b)); px[i + 1] = (byte)(255 * Cl(g)); px[i + 2] = (byte)(255 * Cl(r)); px[i + 3] = 255;
        }
        Marshal.Copy(px, 0, bd.Scan0, px.Length); bm.UnlockBits(bd);
        // stars: many faint, some medium, a few bright with soft glow and 4-point flare
        using (var gr = Graphics.FromImage(bm)) { gr.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias; var rnd = new Random(seed * 7 + 3);
            for (int k = 0; k < 170; k++) { float sx = (float)(rnd.NextDouble() * S), sy = (float)(rnd.NextDouble() * S); double t = rnd.NextDouble(); float rad = (float)(0.45 + 0.85 * t * t * t); int a = (int)(90 + 165 * t);
                Color col = rnd.NextDouble() < 0.25 ? Color.FromArgb(a, 200, 215, 255) : (rnd.NextDouble() < 0.2 ? Color.FromArgb(a, 255, 220, 240) : Color.FromArgb(a, 255, 255, 255));
                using (var br = new SolidBrush(col)) gr.FillEllipse(br, sx - rad, sy - rad, rad * 2, rad * 2); }
            for (int k = 0; k < 5; k++) { float sx = (float)(rnd.NextDouble() * S), sy = (float)(rnd.NextDouble() * S); float L = (float)(5 + rnd.NextDouble() * 9);
                for (int q = 6; q >= 1; q--) using (var br = new SolidBrush(Color.FromArgb(14, 210, 190, 255))) gr.FillEllipse(br, sx - q * 1.6f, sy - q * 1.6f, q * 3.2f, q * 3.2f);
                using (var pen = new Pen(Color.FromArgb(150, 235, 225, 255), 0.8f)) { gr.DrawLine(pen, sx - L, sy, sx + L, sy); gr.DrawLine(pen, sx, sy - L, sx, sy + L); }
                using (var br = new SolidBrush(Color.White)) gr.FillEllipse(br, sx - 1.3f, sy - 1.3f, 2.6f, 2.6f); }
        }
        return bm;
    }
    // smooth threshold of an upscaled mask -> crisp anti-aliased edge (re-tracing a low-res shape)
    // exact Euclidean distance (Felzenszwalb) from each inside pixel to the nearest outside pixel
    static void Edt1(double[] f, int n, double[] d, int[] v, double[] z) { int k = 0; v[0] = 0; z[0] = double.NegativeInfinity; z[1] = double.PositiveInfinity;
        for (int q = 1; q < n; q++) { double s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k]); while (s <= z[k]) { k--; s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k]); } k++; v[k] = q; z[k] = s; z[k + 1] = double.PositiveInfinity; }
        k = 0; for (int q = 0; q < n; q++) { while (z[k + 1] < q) k++; d[q] = (q - v[k]) * (q - v[k]) + f[v[k]]; } }
    public static double[,] DistInside(double[,] sil, int S) { const double INF = 1e12; var g = new double[S, S]; var f = new double[S]; var d = new double[S]; var v = new int[S]; var z = new double[S + 1];
        for (int x = 0; x < S; x++) { for (int y = 0; y < S; y++) f[y] = sil[x, y] >= 0.5 ? INF : 0; Edt1(f, S, d, v, z); for (int y = 0; y < S; y++) g[x, y] = d[y]; }
        for (int y = 0; y < S; y++) { for (int x = 0; x < S; x++) f[x] = g[x, y]; Edt1(f, S, d, v, z); for (int x = 0; x < S; x++) g[x, y] = Math.Sqrt(d[x]); }
        return g; }
    public static double[,] Ring(double[,] dist, double[,] sil, int S, double w) { var o = new double[S, S]; for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { double a = sil[x, y]; if (a <= 0) continue; double inner = Ss(w + 1.2, w - 1.2, dist[x, y]); o[x, y] = Math.Min(a, inner < 0 ? 0 : inner); } return o; }
    public static double[,] Retrace(double[,] m, int S, double lo, double hi) { var o = new double[S, S]; for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) o[x, y] = Ss(lo, hi, m[x, y]); return o; }
}
'@

$S = 256; $Big = 1024
function C([string]$hex, [int]$a = 255) { [Drawing.Color]::FromArgb($a, [Convert]::ToInt32($hex.Substring(0, 2), 16), [Convert]::ToInt32($hex.Substring(2, 2), 16), [Convert]::ToInt32($hex.Substring(4, 2), 16)) }
function New-Bmp([int]$w = $S) { New-Object Drawing.Bitmap $w, $w, ([Drawing.Imaging.PixelFormat]::Format32bppArgb) }
function Get-G($bm) { $g = [Drawing.Graphics]::FromImage($bm); $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'; $g }
function Read-Px($bm) { $r = New-Object Drawing.Rectangle 0, 0, $bm.Width, $bm.Height; $bd = $bm.LockBits($r, 'ReadOnly', ([Drawing.Imaging.PixelFormat]::Format32bppArgb)); $px = New-Object byte[] ($bm.Width * $bm.Height * 4); [Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $px, 0, $px.Length); $bm.UnlockBits($bd); , $px }
function Mask-Bmp($mask, [int]$w, $col) {
    $bm = New-Bmp $w; $r = New-Object Drawing.Rectangle 0, 0, $w, $w; $bd = $bm.LockBits($r, 'WriteOnly', $bm.PixelFormat); $px = New-Object byte[] ($w * $w * 4)
    for ($y = 0; $y -lt $w; $y++) { for ($x = 0; $x -lt $w; $x++) { $i = ($y * $w + $x) * 4; $px[$i] = $col.B; $px[$i + 1] = $col.G; $px[$i + 2] = $col.R; $px[$i + 3] = [byte]([int](255 * $mask[$x, $y])) } }
    [Runtime.InteropServices.Marshal]::Copy($px, 0, $bd.Scan0, $px.Length); $bm.UnlockBits($bd); $bm }
function Clip-Circle($bm, $alpha) {
    $px = Read-Px $bm; for ($y = 0; $y -lt $S; $y++) { for ($x = 0; $x -lt $S; $x++) { $i = ($y * $S + $x) * 4 + 3; $px[$i] = [byte]([int]($px[$i] * $alpha[$x, $y])) } }
    $r = New-Object Drawing.Rectangle 0, 0, $S, $S; $bd = $bm.LockBits($r, 'WriteOnly', $bm.PixelFormat); [Runtime.InteropServices.Marshal]::Copy($px, 0, $bd.Scan0, $px.Length); $bm.UnlockBits($bd) }
function Blur($bm, [int]$r) { $cur = $bm; $sz = $bm.Width; $steps = [int][math]::Max(1, [math]::Round([math]::Log($r, 2)))
    for ($i = 0; $i -lt $steps; $i++) { $sz = [int][math]::Max(4, $sz / 2); $t = New-Object Drawing.Bitmap $sz, $sz; $g = Get-G $t; $g.DrawImage($cur, 0, 0, $sz, $sz); $g.Dispose(); $cur = $t }
    $o = New-Bmp $bm.Width; $g = Get-G $o; $g.DrawImage($cur, (New-Object Drawing.Rectangle(-1, -1, ($bm.Width + 2), ($bm.Width + 2)))); $g.Dispose(); $o }
function Tint($src, $col, [double]$k) { $o = New-Bmp $src.Width; $g = Get-G $o; $cm = New-Object Drawing.Imaging.ColorMatrix
    $cm.Matrix00 = 0; $cm.Matrix11 = 0; $cm.Matrix22 = 0; $cm.Matrix33 = $k; $cm.Matrix40 = $col.R / 255; $cm.Matrix41 = $col.G / 255; $cm.Matrix42 = $col.B / 255; $cm.Matrix44 = 1
    $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix($cm); $g.DrawImage($src, (New-Object Drawing.Rectangle 0, 0, $src.Width, $src.Width), 0, 0, $src.Width, $src.Width, 'Pixel', $ia); $g.Dispose(); $o }

# ---------- Discord shape (circle alpha + logo) from app.ico ----------
$b = [IO.File]::ReadAllBytes($SrcIco); $n = [BitConverter]::ToUInt16($b, 4); $off = $null
for ($i = 0; $i -lt $n; $i++) { $o = 6 + 16 * $i; if ($b[$o] -eq 0) { $off = [BitConverter]::ToUInt32($b, $o + 12) } }
$hs = [BitConverter]::ToUInt32($b, $off); $alpha = New-Object 'double[,]' $S, $S; $logo = New-Object 'double[,]' $S, $S
for ($y = 0; $y -lt $S; $y++) { for ($x = 0; $x -lt $S; $x++) { $p = $off + $hs + ((255 - $y) * $S + $x) * 4; $cA = $b[$p + 3]; $cG = $b[$p + 1]
    $alpha[$x, $y] = $cA / 255.0; $t = ($cG - 98) / 157.0; if ($t -lt 0) { $t = 0 }; if ($t -gt 1) { $t = 1 }; $logo[$x, $y] = $t * $cA / 255.0 } }

# ---------- 1. galaxy ----------
$gal = [Neb]::Nebula($S, 4242)
$g = Get-G $gal
$lb = Mask-Bmp $logo $S ([Drawing.Color]::White)
$g.DrawImage((Tint (Blur $lb 10) (C 'B79CFF') 0.55), 0, 0)
$g.DrawImage((Tint (Blur $lb 3) (C 'E9DDFF') 0.6), 0, 0)
$g.DrawImage((Tint $lb (C 'FBF8FF') 1.0), 0, 0)
$g.Dispose(); Clip-Circle $gal $alpha

# ---------- 2. ghost-spectre: the real Ghost Spectre ghost (minimal orb), re-traced at 1024 for clean edges ----------
$orb = [Drawing.Bitmap]::FromFile($GhostOrb); $fr = New-Object Drawing.Bitmap 128, 128, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [Drawing.Graphics]::FromImage($fr); $g.DrawImage($orb, (New-Object Drawing.Rectangle 0, 0, 128, 128), 0, 0, 128, 128, 'Pixel'); $g.Dispose(); $orb.Dispose()
# white-ness (outline + eyes) on the 128 grid
$px = Read-Px $fr; $A = New-Object 'double[,]' 128, 128
for ($y = 0; $y -lt 128; $y++) { for ($x = 0; $x -lt 128; $x++) { $i = ($y * 128 + $x) * 4; $A[$x, $y] = ([math]::Min($px[$i + 2], [math]::Min($px[$i + 1], $px[$i]))) / 255.0 * ($px[$i + 3] / 255.0) } }
# label white components: biggest = outline, the rest = eyes
$lab = New-Object 'int[,]' 128, 128; $comps = @(); $id = 0
for ($y = 0; $y -lt 128; $y++) { for ($x = 0; $x -lt 128; $x++) { if ($A[$x, $y] -gt 0.4 -and $lab[$x, $y] -eq 0) {
    $id++; $q = New-Object 'System.Collections.Generic.Queue[int]'; $q.Enqueue($y * 128 + $x); $lab[$x, $y] = $id; $cnt = 0; $sx = 0.0; $sy = 0.0; $sw = 0.0; $x0 = 999; $x1 = -1; $y0 = 999; $y1 = -1
    while ($q.Count) { $v = $q.Dequeue(); $cx = $v % 128; $cy = [math]::Floor($v / 128); $cnt++; $wgt = $A[$cx, $cy]; $sx += ($cx + 0.5) * $wgt; $sy += ($cy + 0.5) * $wgt; $sw += $wgt
        if ($cx -lt $x0) { $x0 = $cx }; if ($cx -gt $x1) { $x1 = $cx }; if ($cy -lt $y0) { $y0 = $cy }; if ($cy -gt $y1) { $y1 = $cy }
        foreach ($d in @(@(1, 0), @(-1, 0), @(0, 1), @(0, -1))) { $nx = $cx + $d[0]; $ny = $cy + $d[1]; if ($nx -ge 0 -and $ny -ge 0 -and $nx -lt 128 -and $ny -lt 128 -and $lab[$nx, $ny] -eq 0 -and $A[$nx, $ny] -gt 0.4) { $lab[$nx, $ny] = $id; $q.Enqueue($ny * 128 + $nx) } } }
    $comps += , [pscustomobject]@{ Id = $id; Count = $cnt; Cx = $sx / $sw; Cy = $sy / $sw; W = $x1 - $x0 + 1; H = $y1 - $y0 + 1; Area = $sw } } } }
$outline = $comps | Sort-Object Count -Descending | Select-Object -First 1
$eyesC = @($comps | Where-Object { $_.Id -ne $outline.Id -and $_.Count -ge 4 })
# silhouette = everything not reachable from the border without crossing the outline
$outside = New-Object 'bool[,]' 128, 128; $q = New-Object 'System.Collections.Generic.Queue[int]'
for ($i = 0; $i -lt 128; $i++) { foreach ($pt in @(@($i, 0), @($i, 127), @(0, $i), @(127, $i))) { if (-not $outside[$pt[0], $pt[1]] -and $lab[$pt[0], $pt[1]] -ne $outline.Id) { $outside[$pt[0], $pt[1]] = $true; $q.Enqueue($pt[1] * 128 + $pt[0]) } } }
while ($q.Count) { $v = $q.Dequeue(); $cx = $v % 128; $cy = [math]::Floor($v / 128)
    foreach ($d in @(@(1, 0), @(-1, 0), @(0, 1), @(0, -1))) { $nx = $cx + $d[0]; $ny = $cy + $d[1]; if ($nx -ge 0 -and $ny -ge 0 -and $nx -lt 128 -and $ny -lt 128 -and -not $outside[$nx, $ny] -and $lab[$nx, $ny] -ne $outline.Id) { $outside[$nx, $ny] = $true; $q.Enqueue($ny * 128 + $nx) } } }
$silB = New-Bmp 128; $o2 = New-Object byte[] (128 * 128 * 4); $minX = 128; $minY = 128; $maxX = 0; $maxY = 0; $silN = 0; $edgeN = 0
for ($y = 0; $y -lt 128; $y++) { for ($x = 0; $x -lt 128; $x++) { $inS = -not $outside[$x, $y]
    $av = $A[$x, $y]; $isO = [int]($lab[$x, $y] -eq $outline.Id); $a = if ($inS) { 255 } else { [int](255 * [math]::Min(1.0, $av * $isO)) }   # soft outer edge from the art
    $i = ($y * 128 + $x) * 4; $o2[$i] = 255; $o2[$i + 1] = 255; $o2[$i + 2] = 255; $o2[$i + 3] = [byte]$a
    if ($inS) { $silN++; if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }; if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }
        if ($x -gt 0 -and $x -lt 127 -and $y -gt 0 -and $y -lt 127 -and ($outside[($x - 1), $y] -or $outside[($x + 1), $y] -or $outside[$x, ($y - 1)] -or $outside[$x, ($y + 1)])) { $edgeN++ } } } }
$r = New-Object Drawing.Rectangle 0, 0, 128, 128; $bd = $silB.LockBits($r, 'WriteOnly', $silB.PixelFormat); [Runtime.InteropServices.Marshal]::Copy($o2, 0, $bd.Scan0, $o2.Length); $silB.UnlockBits($bd)
$thick128 = $outline.Area / [math]::Max(1, $edgeN)          # average stroke width in the original art
$bw = $maxX - $minX + 1; $bh = $maxY - $minY + 1; $scale = (0.60 * $Big) / [math]::Max($bw, $bh)
$dw = $bw * $scale; $dh = $bh * $scale; $offX = ($Big - $dw) / 2; $offY = ($Big - $dh) / 2 + 0.015 * $Big
# smooth silhouette at 1024
$up = New-Bmp $Big; $g = Get-G $up
$g.DrawImage($silB, (New-Object Drawing.RectangleF $offX, $offY, $dw, $dh), (New-Object Drawing.RectangleF $minX, $minY, $bw, $bh), 'Pixel'); $g.Dispose()
$up = Blur $up 32
$upx = Read-Px $up; $m = New-Object 'double[,]' $Big, $Big
for ($y = 0; $y -lt $Big; $y++) { for ($x = 0; $x -lt $Big; $x++) { $m[$x, $y] = $upx[($y * $Big + $x) * 4 + 3] / 255.0 } }
$sil = [Neb]::Retrace($m, $Big, 0.46, 0.54)
# even-width outline from the exact distance to the edge
$dist = [Neb]::DistInside($sil, $Big)
$ring = [Neb]::Ring($dist, $sil, $Big, ($thick128 * $scale * 0.92))
$ghostBig = Mask-Bmp $ring $Big ([Drawing.Color]::White)
# eyes: clean ovals at the art's own eye positions and proportions
$g = Get-G $ghostBig; $wb = New-Object Drawing.SolidBrush ([Drawing.Color]::White)
foreach ($ey in $eyesC) { $ew = ($ey.W - 0.4) * $scale; $eh = ($ey.H - 0.2) * $scale; $ex = ($ey.Cx - $minX) * $scale + $offX; $eyy = ($ey.Cy - $minY) * $scale + $offY
    $g.FillEllipse($wb, ($ex - $ew / 2), ($eyy - $eh / 2), $ew, $eh) }
$g.Dispose()
$ghost = New-Bmp; $g = Get-G $ghost; $g.DrawImage($ghostBig, 0, 0, $S, $S); $g.Dispose()
"ghost: eyes=$($eyesC.Count) stroke128=$('{0:N2}' -f $thick128) bbox=${bw}x$bh"
# compose: black disc with faint inner rim, soft white bloom, crisp ghost
$gs = New-Bmp; $g = Get-G $gs; $g.Clear([Drawing.Color]::FromArgb(0, 0, 0, 0))
$path = New-Object Drawing.Drawing2D.GraphicsPath; $path.AddEllipse(-30, -40, 316, 316)
$pb = New-Object Drawing.Drawing2D.PathGradientBrush $path; $pb.CenterPoint = New-Object Drawing.PointF 128, 100; $pb.CenterColor = (C '17171B'); $pb.SurroundColors = @((C '020203'))
$g.FillRectangle($pb, 0, 0, $S, $S)
$g.DrawImage($ghost, 0, 0)
$pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(40, 255, 255, 255)), 1.5; $g.DrawEllipse($pen, 3.5, 3.5, 249, 249)
$g.Dispose(); Clip-Circle $gs $alpha

# ---------- save ----------
function Save-Ico($bm, [string]$path) {
    $sizes = 256, 128, 64, 48, 40, 32, 24, 20, 16; $pngs = @()
    foreach ($z in $sizes) { $t = New-Object Drawing.Bitmap $z, $z, ([Drawing.Imaging.PixelFormat]::Format32bppArgb); $g = Get-G $t; $g.DrawImage($bm, 0, 0, $z, $z); $g.Dispose()
        $ms = New-Object IO.MemoryStream; $t.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $pngs += , $ms.ToArray(); $t.Dispose() }
    $fs = [IO.File]::Create($path); $w = New-Object IO.BinaryWriter $fs
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count); $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) { $z = $sizes[$i]; $zb = $(if ($z -ge 256) { 0 } else { $z }); $w.Write([byte]$zb); $w.Write([byte]$zb); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset); $offset += $pngs[$i].Length }
    foreach ($p in $pngs) { $w.Write($p) }; $w.Close() }
foreach ($d in $OutDirs) { New-Item -ItemType Directory -Force $d | Out-Null
    Save-Ico $gal (Join-Path $d 'discord-galaxy.ico'); $gal.Save((Join-Path $d 'discord-galaxy.png'), [Drawing.Imaging.ImageFormat]::Png)
    Save-Ico $gs (Join-Path $d 'discord-ghost-spectre.ico'); $gs.Save((Join-Path $d 'discord-ghost-spectre.png'), [Drawing.Imaging.ImageFormat]::Png) }
# side-by-side check at 256 and 32
$chk = New-Object Drawing.Bitmap 700, 280; $g = Get-G $chk; $g.Clear((C '1E1F22'))
$g.DrawImage($gal, 10, 10, 256, 256); $g.DrawImage($gs, 290, 10, 256, 256); $g.DrawImage($gal, 580, 40, 48, 48); $g.DrawImage($gs, 580, 110, 48, 48); $g.DrawImage($gal, 640, 50, 32, 32); $g.DrawImage($gs, 640, 120, 32, 32)
$g.Dispose(); $chk.Save('C:\Users\ADMIN\AppData\Local\Temp\claude\s\219826575239\scratchpad\discord-icons\extra-check.png')
'done'
