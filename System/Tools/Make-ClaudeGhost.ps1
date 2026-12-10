# Ghost Spectre x Claude: the original angry mascot, recoloured Claude terracotta, with devil horns.
# Normal = angry eyes (original art). Hover = eyes closed (from ghost-mascot-blink.png) + warm glow. Pressed = grey.
param([string]$Src = "$env:LOCALAPPDATA\StartAllBack\Orbs\ghost-mascot-blink.png",
      [string]$Out = "$env:LOCALAPPDATA\StartAllBack\Orbs\ghost-claude.png")
Add-Type -AssemblyName System.Drawing
$K = 4; $SZ = 128; $BG = $SZ * $K
$PF = [Drawing.Imaging.PixelFormat]::Format32bppArgb
function C($hex, $a = 255) { $h = $hex.TrimStart('#'); [Drawing.Color]::FromArgb($a, [Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16)) }
function P($x, $y) { [Drawing.PointF]::new([single]($x * $K), [single]($y * $K)) }
function NewG($b) { $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'; $g.InterpolationMode = 'HighQualityBicubic'; $g }
function Resize($b, $w, $h) { $d = New-Object Drawing.Bitmap $w, $h, $PF; $g = NewG $d; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetWrapMode('TileFlipXY'); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $w, $h), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Blur($b, $f) { $c = New-Object Drawing.Bitmap $b; $w = $b.Width; $n = [int][math]::Log($f, 2); for ($i = 0; $i -lt $n; $i++) { $w = [int]($w / 2); $t = Resize $c $w $w; $c.Dispose(); $c = $t }; for ($i = 0; $i -lt $n; $i++) { $w *= 2; $t = Resize $c $w $w; $c.Dispose(); $c = $t }; $c }
function Tint($b, [Drawing.Color]$c, [double]$a) { $d = New-Object Drawing.Bitmap $b.Width, $b.Height, $PF; $g = NewG $d; $cm = New-Object Drawing.Imaging.ColorMatrix; $cm.Matrix00 = 0; $cm.Matrix11 = 0; $cm.Matrix22 = 0; $cm.Matrix33 = $a; $cm.Matrix40 = $c.R / 255; $cm.Matrix41 = $c.G / 255; $cm.Matrix42 = $c.B / 255; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix($cm); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $b.Width, $b.Height), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Matrix($b, [single[][]]$m) { $d = New-Object Drawing.Bitmap $b.Width, $b.Height, $PF; $g = NewG $d; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix((New-Object Drawing.Imaging.ColorMatrix (, $m))); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $b.Width, $b.Height), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Frame($bm, $i) { $f = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = [Drawing.Graphics]::FromImage($f); $g.DrawImage($bm, [Drawing.Rectangle]::new(0, 0, $SZ, $SZ), [Drawing.Rectangle]::new(0, $i * $SZ, $SZ, $SZ), 'Pixel'); $g.Dispose(); $f }

# Claude terracotta, light at the top of the head, deeper at the bottom
$top = C 'E9926E'; $bot = C 'C4593A'; $glowC = C 'FF8A5C'; $cheek = C 'A8322A'

# Recolour the original white mascot: white body -> terracotta (keeps its soft shading), purple glow -> warm glow,
# orange cheeks -> deep red. Navy eyes/mouth and the red tongue are left exactly as drawn.
function Recolour($f) {
  $o = New-Object Drawing.Bitmap $f
  for ($y = 0; $y -lt $SZ; $y++) {
    $t = [math]::Min([double]1.0, [math]::Max([double]0.0, [double](($y - 24) / 84.0)))
    $base = [Drawing.Color]::FromArgb(255, [int]($top.R + ($bot.R - $top.R) * $t), [int]($top.G + ($bot.G - $top.G) * $t), [int]($top.B + ($bot.B - $top.B) * $t))
    for ($x = 0; $x -lt $SZ; $x++) {
      $p = $f.GetPixel($x, $y); if ($p.A -eq 0) { continue }
      $mx = [math]::Max($p.R, [math]::Max($p.G, $p.B)); $mn = [math]::Min($p.R, [math]::Min($p.G, $p.B)); $sat = $mx - $mn; $lum = ($p.R + $p.G + $p.B) / 3
      if ($sat -lt 45 -and $lum -gt 120) {                        # white / light-grey body
        # keep the original's white details (eye highlights, fangs): white pixels boxed in by dark ink on 3+ sides
        $dirs = 0
        foreach ($d in @(@(0, -1), @(0, 1), @(-1, 0), @(1, 0))) { for ($s = 1; $s -le 6; $s++) { $xx = $x + $d[0] * $s; $yy = $y + $d[1] * $s
            if ($xx -lt 0 -or $yy -lt 0 -or $xx -ge $SZ -or $yy -ge $SZ) { break }; $q = $f.GetPixel($xx, $yy); if ($q.A -gt 200 -and ($q.R + $q.G + $q.B) / 3 -lt 90) { $dirs++; break } } }
        if ($dirs -ge 3) { continue }
        $k = if ($lum -ge 200) { 1.0 } else { $lum / 250.0 }
        $o.SetPixel($x, $y, [Drawing.Color]::FromArgb($p.A, [int]($base.R * $k), [int]($base.G * $k), [int]($base.B * $k)))
      } elseif ($p.B -gt $p.R + 25 -and $p.B -gt $p.G + 40 -and $lum -gt 70) {   # purple hover glow / purple edge
        $k = $mx / 255.0
        $o.SetPixel($x, $y, [Drawing.Color]::FromArgb($p.A, [int]($glowC.R * $k), [int]($glowC.G * $k), [int]($glowC.B * $k)))
      } elseif ($p.R -gt 200 -and $p.G -gt 100 -and $p.G -lt 200 -and $p.B -lt 150) {  # orange cheeks
        $o.SetPixel($x, $y, [Drawing.Color]::FromArgb($p.A, $cheek.R, $cheek.G, $cheek.B))
      } } }
  $o }

# Devil horns (drawn behind the head), curved, dark crimson with a lighter edge
function Horns-Layer {
  $L = New-Object Drawing.Bitmap $BG, $BG, $PF; $g = NewG $L
  foreach ($s in -1, 1) {
    function X($x) { if ($s -lt 0) { $x } else { 128 - $x } }
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $p.AddBezier((P (X 41) 42), (P (X 34) 34), (P (X 31) 24), (P (X 35) 13))      # outer edge up to the tip
    $p.AddBezier((P (X 35) 13), (P (X 39) 22), (P (X 46) 29), (P (X 55) 33))      # inner edge back down
    $p.CloseFigure()
    $r = $p.GetBounds()
    $lg = New-Object Drawing.Drawing2D.LinearGradientBrush ([Drawing.RectangleF]::new($r.X, $r.Y, $r.Width, $r.Height + 1)), (C '2B0D0A'), (C '8C2A1E'), 90
    $g.FillPath($lg, $p)
    $pen = New-Object Drawing.Pen (C '1A0705'), ([single](1.6 * $K)); $pen.LineJoin = 'Round'; $g.DrawPath($pen, $p)
    # highlight along the outer curve
    $hp = New-Object Drawing.Pen (C 'FF9F7A' 140), ([single](1.1 * $K)); $hp.StartCap = 'Round'; $hp.EndCap = 'Round'
    $g.DrawBezier($hp, (P (X 39.5) 37), (P (X 34.5) 31), (P (X 33.2) 24), (P (X 35.5) 17))
  }
  $g.Dispose(); $s = Resize $L $SZ $SZ; $L.Dispose(); $s }

$img = [Drawing.Bitmap]::FromFile($Src)
$n0 = Recolour (Frame $img 0); $h0 = Recolour (Frame $img 1); $img.Dispose()
$horns = Horns-Layer

# normal: horns behind the head
$normal = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = NewG $normal; $g.DrawImage($horns, 0, 0); $g.DrawImage($n0, 0, 0); $g.Dispose()
# hover: warm glow around the horns too, then horns, then the glowing ghost
$hover = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = NewG $hover
$g.DrawImage((Tint (Blur $horns 8) $glowC 0.8), 0, 0); $g.DrawImage((Tint (Blur $horns 4) $glowC 0.7), 0, 0)
$g.DrawImage($horns, 0, 0); $g.DrawImage($h0, 0, 0); $g.Dispose()
# pressed: grey + dim, like the other orbs
$pressed = Matrix $normal ([single[][]]@(@(0.27, 0.27, 0.27, 0, 0), @(0.53, 0.53, 0.53, 0, 0), @(0.10, 0.10, 0.10, 0, 0), @(0, 0, 0, 0.9, 0), @(0, 0, 0, 0, 1)))

$o = New-Object Drawing.Bitmap $SZ, ($SZ * 3), $PF; $g = [Drawing.Graphics]::FromImage($o)
$g.DrawImage($normal, 0, 0); $g.DrawImage($hover, 0, $SZ); $g.DrawImage($pressed, 0, 2 * $SZ); $g.Dispose()
$o.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $o.Dispose()
"saved $Out"
