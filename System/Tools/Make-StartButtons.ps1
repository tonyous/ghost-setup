Add-Type -AssemblyName System.Drawing
$dir = 'C:\Users\ADMIN\AppData\Local\StartAllBack\Orbs'
$sp  = 'C:\Users\ADMIN\AppData\Local\Temp\claude\s\219826575239\scratchpad'
$S = 4; $SZ = 128; $BIG = $SZ * $S
$PF = [Drawing.Imaging.PixelFormat]::Format32bppArgb

function New-Bmp($w, $h) { New-Object Drawing.Bitmap $w, $h, $PF }
function Get-G($b) { $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'; $g.InterpolationMode = 'HighQualityBicubic'; $g }
function Resize($b, $w, $h) { $d = New-Bmp $w $h; $g = Get-G $d; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetWrapMode('TileFlipXY'); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $w, $h), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Blur($b, $f) { $c = New-Object Drawing.Bitmap $b; $w=$b.Width; $steps=[int][math]::Log($f,2); $sizes=@(); for($i=0;$i -lt $steps;$i++){ $w=[int]($w/2); $n2 = Resize $c $w $w; $c.Dispose(); $c=$n2 }; for($i=0;$i -lt $steps;$i++){ $w=$w*2; $n2 = Resize $c $w $w; $c.Dispose(); $c=$n2 }; $c }
# recolour: keep alpha (times $a), set rgb
function Tint($b, [Drawing.Color]$c, [double]$a) {
  $d = New-Bmp $b.Width $b.Height; $g = Get-G $d
  $cm = New-Object Drawing.Imaging.ColorMatrix
  $cm.Matrix00 = 0; $cm.Matrix11 = 0; $cm.Matrix22 = 0; $cm.Matrix33 = $a
  $cm.Matrix40 = $c.R / 255; $cm.Matrix41 = $c.G / 255; $cm.Matrix42 = $c.B / 255
  $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix($cm)
  $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $b.Width, $b.Height), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Frame($src, $i) { $f = New-Bmp $SZ $SZ; $g = [Drawing.Graphics]::FromImage($f); $g.DrawImage($src, [Drawing.Rectangle]::new(0, 0, $SZ, $SZ), [Drawing.Rectangle]::new(0, $i * $SZ, $SZ, $SZ), 'Pixel'); $g.Dispose(); $f }
function Lerp([Drawing.Color]$a, [Drawing.Color]$b, $t) { [Drawing.Color]::FromArgb(255, [int]($a.R + ($b.R - $a.R) * $t), [int]($a.G + ($b.G - $a.G) * $t), [int]($a.B + ($b.B - $a.B) * $t)) }

function Eye-Path([double]$cx, [double]$cy, [double]$w, [double]$h, [double]$side, [double]$tilt) {
  # side -1 = left eye, +1 = right eye. Outer corner high, inner corner low (angry), rounded bottom.
  $k = $S; $p = New-Object Drawing.Drawing2D.GraphicsPath
  $xo = ($cx + $side * $w / 2) * $k; $xi = ($cx - $side * $w / 2) * $k
  $yo = ($cy - $h / 2) * $k; $yi = ($cy - $h / 2 + $tilt) * $k; $yb = ($cy + $h / 2) * $k
  $p.AddLine([single]$xo, [single]$yo, [single]$xi, [single]$yi)
  $p.AddBezier([single]$xi, [single]$yi, [single]($xi), [single]($yb + 0.05 * $k * $h), [single]($xo), [single]($yb + 0.30 * $k * $h), [single]$xo, [single]$yo)
  $p.CloseFigure(); $p }

function Save-Orb($frames, $name) {
  $o = New-Bmp $SZ ($SZ * 3); $g = [Drawing.Graphics]::FromImage($o)
  for ($i = 0; $i -lt 3; $i++) { $g.DrawImage($frames[$i], 0, $i * $SZ, $SZ, $SZ) }
  $g.Dispose(); $o.Save("$dir\$name-blink.png", [Drawing.Imaging.ImageFormat]::Png); $o.Dispose() }

# ---------- neon outline ghosts: original hover art, eyes painted out smoothly, angry neon eyes drawn in ----------
foreach ($nm in 'ghost-neon-purple', 'ghost-neon-red', 'ghost-neon-violet', 'ghost-minimal') {
  $src = [Drawing.Bitmap]::FromFile("$dir\$nm.png")
  $f0 = Frame $src 0; $f1 = Frame $src 1; $f2 = Frame $src 2
  $sat = @(); for ($y = 0; $y -lt $SZ; $y++) { for ($x = 0; $x -lt $SZ; $x++) { $p = $f1.GetPixel($x, $y); if ($p.A -lt 150) { continue }
      $mx = [math]::Max($p.R, [math]::Max($p.G, $p.B)); $mn = [math]::Min($p.R, [math]::Min($p.G, $p.B)); if ($mx - $mn -gt 90) { $sat += $p } } }
  $neon = [Drawing.Color]::FromArgb(255, [int](($sat | % R | Measure -Average).Average), [int](($sat | % G | Measure -Average).Average), [int](($sat | % B | Measure -Average).Average))
  $hits = @(); for ($y = 40; $y -le 56; $y++) { for ($x = 50; $x -le 76; $x++) { $p = $f1.GetPixel($x, $y); if ($p.A -gt 200 -and ($p.R + $p.G + $p.B) / 3 -gt 215) { $hits += , @($x, $y) } } }
  $eyes = foreach ($q in ($hits | ? { $_[0] -lt 62 }), ($hits | ? { $_[0] -ge 62 })) { , @((($q | % { $_[0] }) | Measure -Average).Average, (($q | % { $_[1] }) | Measure -Average).Average) }
  # one region covering both eyes and their halo; fill it by 2-D interpolation (horizontal + vertical) from the border
  $cx = ($eyes[0][0] + $eyes[1][0]) / 2; $cy = ($eyes[0][1] + $eyes[1][1]) / 2; $rx = 15.0; $ry = 9.5
  $in = { param($x, $y) [math]::Pow(($x - $cx) / $rx, 2) + [math]::Pow(($y - $cy) / $ry, 2) -le 1 }
  $h1 = New-Object Drawing.Bitmap $f1
  $W = @{}
  for ($y = [int]($cy - $ry) - 1; $y -le [int]($cy + $ry) + 1; $y++) { for ($x = [int]($cx - $rx) - 1; $x -le [int]($cx + $rx) + 1; $x++) {
      if (-not (& $in $x $y)) { continue }
      $xa = $x; while (& $in $xa $y) { $xa-- }; $xb = $x; while (& $in $xb $y) { $xb++ }
      $ya = $y; while (& $in $x $ya) { $ya-- }; $yb = $y; while (& $in $x $yb) { $yb++ }
      $A = $f1.GetPixel($xa, $y); $B = $f1.GetPixel($xb, $y); $C = $f1.GetPixel($x, $ya); $D = $f1.GetPixel($x, $yb)
      $th = ($x - $xa) / ($xb - $xa); $tv = ($y - $ya) / ($yb - $ya)
      $wh = 1.0 / [math]::Min($x - $xa, $xb - $x); $wv = 1.0 / [math]::Min($y - $ya, $yb - $y); $sw = $wh + $wv
      $c = foreach ($ch in 'A', 'R', 'G', 'B') { (($A.$ch + ($B.$ch - $A.$ch) * $th) * $wh + ($C.$ch + ($D.$ch - $C.$ch) * $tv) * $wv) / $sw }
      $h1.SetPixel($x, $y, [Drawing.Color]::FromArgb([int]$c[0], [int]$c[1], [int]$c[2], [int]$c[3])) } }
  # smooth the filled area once (3x3 box) so no seams remain
  $h2 = New-Object Drawing.Bitmap $h1
  for ($y = [int]($cy - $ry); $y -le [int]($cy + $ry); $y++) { for ($x = [int]($cx - $rx); $x -le [int]($cx + $rx); $x++) {
      if (-not (& $in $x $y)) { continue }; $acc = @(0, 0, 0, 0)
      for ($dy = -1; $dy -le 1; $dy++) { for ($dx = -1; $dx -le 1; $dx++) { $p = $h1.GetPixel($x + $dx, $y + $dy); $acc[0] += $p.A; $acc[1] += $p.R; $acc[2] += $p.G; $acc[3] += $p.B } }
      $h2.SetPixel($x, $y, [Drawing.Color]::FromArgb([int]($acc[0] / 9), [int]($acc[1] / 9), [int]($acc[2] / 9), [int]($acc[3] / 9))) } }
  $h1.Dispose()
  # angry eyes mask at 4x
  $lay = New-Bmp $BIG $BIG; $g = Get-G $lay; $g.Clear([Drawing.Color]::FromArgb(0, 255, 255, 255)); $br = New-Object Drawing.SolidBrush ([Drawing.Color]::White)
  $g.FillPath($br, (Eye-Path ($eyes[0][0] - 0.6) ($eyes[0][1] + 0.4) 10.6 9.0 -1 4.0)); $g.FillPath($br, (Eye-Path ($eyes[1][0] + 0.6) ($eyes[1][1] + 0.4) 10.6 9.0 1 4.0)); $g.Dispose()
  $em = Resize $lay $SZ $SZ; $lay.Dispose()
  $g = Get-G $h2
  $g.DrawImage((Tint (Blur $em 8) $neon 0.95), 0, 0)
  $g.DrawImage((Tint (Blur $em 4) $neon 1.0), 0, 0)
  $g.DrawImage((Tint (Blur $em 2) (Lerp $neon ([Drawing.Color]::White) 0.5) 0.85), 0, 0)
  $g.DrawImage((Tint $em ([Drawing.Color]::FromArgb(255, 255, 252, 255)) 1.0), 0, 0)
  $g.Dispose()
  Save-Orb @($f0, $h2, $f2) $nm
  "$nm neon=$($neon.R),$($neon.G),$($neon.B) eyes=" + (($eyes | % { '{0:N1},{1:N1}' -f $_[0], $_[1] }) -join ' / ')
  $src.Dispose()
}
# ---------- illustrated ghosts (already angry): eyes close on hover ----------
# covers: list of @(cx, cy, rx, ry) ellipses painted in $fill (feathered); lines: list of @(x0,y0, x1,y1, sag) closed-eye curves
function Closed-Eyes($f, $covers, [Drawing.Color]$fill, $lines, [Drawing.Color]$lineC, [double]$lw, $glowC) {
  $k = $S
  $cov = New-Bmp $BIG $BIG; $g = Get-G $cov; $g.Clear([Drawing.Color]::FromArgb(0, $fill.R, $fill.G, $fill.B))
  foreach ($c in $covers) { $g.FillEllipse((New-Object Drawing.SolidBrush $fill), [single](($c[0] - $c[2]) * $k), [single](($c[1] - $c[3]) * $k), [single](2 * $c[2] * $k), [single](2 * $c[3] * $k)) }
  $g.Dispose(); $cs = Resize $cov $SZ $SZ; $cov.Dispose()
  $cs2 = Blur $cs 2; $g = Get-G $cs2; $g.DrawImage($cs, 0, 0); $g.Dispose()   # solid centre, soft 1px edge
  $cs2 = Tint $cs2 $fill 1.0
  $ln = New-Bmp $BIG $BIG; $g = Get-G $ln; $g.Clear([Drawing.Color]::FromArgb(0, 255, 255, 255))
  $pen = New-Object Drawing.Pen ([Drawing.Color]::White), ($lw * $k); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
  foreach ($l in $lines) { $mx = ($l[0] + $l[2]) / 2; $my = ($l[1] + $l[3]) / 2
    $g.DrawBezier($pen, [single]($l[0] * $k), [single]($l[1] * $k), [single](($l[0] * 0.6 + $mx * 0.4) * $k), [single](($l[1] + $l[4] * 1.3) * $k), [single](($l[2] * 0.6 + $mx * 0.4) * $k), [single](($l[3] + $l[4] * 1.3) * $k), [single]($l[2] * $k), [single]($l[3] * $k)) }
  $g.Dispose(); $lm = Resize $ln $SZ $SZ; $ln.Dispose()
  $o = New-Object Drawing.Bitmap $f; $g = Get-G $o
  $g.DrawImage($cs2, 0, 0)
  if ($glowC) { $g.DrawImage((Tint (Blur $lm 8) $glowC 0.9), 0, 0); $g.DrawImage((Tint (Blur $lm 4) $glowC 1.0), 0, 0); $g.DrawImage((Tint (Blur $lm 2) $glowC 0.9), 0, 0) }
  $g.DrawImage((Tint $lm $lineC 1.0), 0, 0)
  $g.Dispose(); $o }

# mascot: white face, navy closed eyes that follow the angry slant
$src = [Drawing.Bitmap]::FromFile("$dir\ghost-mascot.png"); $f0 = Frame $src 0; $f1 = Frame $src 1; $f2 = Frame $src 2
$face = [Drawing.Color]::FromArgb(255, 255, 255, 255); $navy = [Drawing.Color]::FromArgb(255, 22, 36, 72)
$m = Closed-Eyes $f1 @(@(50.5, 60.2, 11.0, 10.6), @(73.8, 60.2, 11.0, 10.6)) $face @(@(44.0, 58.0, 57.5, 61.5, 3.2), @(80.0, 58.0, 66.5, 61.5, 3.2)) $navy 2.7 $null
for ($y = 48; $y -le 71; $y++) { for ($x = 39; $x -le 86; $x++) { $p = $m.GetPixel($x, $y); if ($p.A -eq 255 -and $p.R -ge 232 -and $p.G -ge 232 -and $p.B -ge 232) { $m.SetPixel($x, $y, $face) } } }
Save-Orb @($f0, $m, $f2) 'ghost-mascot'; 'ghost-mascot done'; $src.Dispose()

# dark phantom: black body, glowing violet closed eyes
$src = [Drawing.Bitmap]::FromFile("$dir\ghost-dark-phantom.png"); $f0 = Frame $src 0; $f1 = Frame $src 1; $f2 = Frame $src 2
$body = $f1.GetPixel(56, 34)
$m = Closed-Eyes $f1 @(@(55.0, 42.6, 7.0, 7.2), @(71.4, 42.6, 7.0, 7.2)) $body @(@(50.0, 41.2, 60.2, 45.2, 2.2), @(76.4, 41.2, 66.2, 45.2, 2.2)) ([Drawing.Color]::FromArgb(255, 238, 215, 255)) 2.1 ([Drawing.Color]::FromArgb(255, 176, 92, 255))
Save-Orb @($f0, $m, $f2) 'ghost-dark-phantom'; 'ghost-dark-phantom done'; $src.Dispose()
# preview: normal row + hover row, 2x
$all = 'ghost-neon-purple', 'ghost-neon-red', 'ghost-neon-violet', 'ghost-minimal', 'ghost-mascot', 'ghost-dark-phantom'
$z = New-Bmp (6 * 192) 384; $g = Get-G $z; $g.Clear([Drawing.Color]::FromArgb(32, 32, 32))
$i = 0; foreach ($nm in $all) { $b = [Drawing.Bitmap]::FromFile("$dir\$nm-blink.png"); $g.DrawImage($b, [Drawing.Rectangle]::new($i * 192, 0, 192, 192), [Drawing.Rectangle]::new(16, 16, 96, 96), 'Pixel'); $g.DrawImage($b, [Drawing.Rectangle]::new($i * 192, 192, 192, 192), [Drawing.Rectangle]::new(16, 144, 96, 96), 'Pixel'); $b.Dispose(); $i++ }
$g.Dispose(); $z.Save("$sp\orbs-all5.png"); $z.Dispose()