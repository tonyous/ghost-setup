# Ghost Spectre x Claude, terminal (CLI) pixel-art style: blocky terracotta ghost with angry pixel eyes and horns.
# Normal = angry eyes. Hover = eyes closed + warm glow. Pressed = grey.
param([string]$Out = "$env:LOCALAPPDATA\StartAllBack\Orbs\ghost-claude-pixel.png")
Add-Type -AssemblyName System.Drawing
$SZ = 128; $CELL = 6; $X0 = 19; $Y0 = 16
$PF = [Drawing.Imaging.PixelFormat]::Format32bppArgb
function C($hex, $a = 255) { $h = $hex.TrimStart('#'); [Drawing.Color]::FromArgb($a, [Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16)) }
function NewG($b) { $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'; $g.CompositingQuality = 'HighQuality'; $g.InterpolationMode = 'HighQualityBicubic'; $g }
function Resize($b, $w, $h) { $d = New-Object Drawing.Bitmap $w, $h, $PF; $g = NewG $d; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetWrapMode('TileFlipXY'); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $w, $h), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Blur($b, $f) { $c = New-Object Drawing.Bitmap $b; $w = $b.Width; $n = [int][math]::Log($f, 2); for ($i = 0; $i -lt $n; $i++) { $w = [int]($w / 2); $t = Resize $c $w $w; $c.Dispose(); $c = $t }; for ($i = 0; $i -lt $n; $i++) { $w *= 2; $t = Resize $c $w $w; $c.Dispose(); $c = $t }; $c }
function Tint($b, [Drawing.Color]$c, [double]$a) { $d = New-Object Drawing.Bitmap $b.Width, $b.Height, $PF; $g = NewG $d; $cm = New-Object Drawing.Imaging.ColorMatrix; $cm.Matrix00 = 0; $cm.Matrix11 = 0; $cm.Matrix22 = 0; $cm.Matrix33 = $a; $cm.Matrix40 = $c.R / 255; $cm.Matrix41 = $c.G / 255; $cm.Matrix42 = $c.B / 255; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix($cm); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $b.Width, $b.Height), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }
function Matrix($b, [single[][]]$m) { $d = New-Object Drawing.Bitmap $b.Width, $b.Height, $PF; $g = NewG $d; $ia = New-Object Drawing.Imaging.ImageAttributes; $ia.SetColorMatrix((New-Object Drawing.Imaging.ColorMatrix (, $m))); $g.DrawImage($b, [Drawing.Rectangle]::new(0, 0, $b.Width, $b.Height), 0, 0, $b.Width, $b.Height, 'Pixel', $ia); $g.Dispose(); $d }

# 15 x 16 grid.  H horn  T horn tip  O body  L light body  D shaded body  K ink
$angry = @(
  'T.............T',
  'HH...........HH',
  '.HH.LLLLLLL.HH.',
  '..HLLLLLLLLLH..',
  '..OOOOOOOOOOO..',
  '.OOOOOOOOOOOOO.',
  '.OKKOOOOOOOKKO.',
  '.OOKKOOOOOKKOO.',
  '.OOKKOOOOOKKOO.',
  '.OOOOOOOOOOOOO.',
  'OOOOKOKOKOKOOOO',
  'OOOOOKKKKKOOOOO',
  '.OOOOOOOOOOOOO.',
  '.DDDDDDDDDDDDD.',
  '.DD.DDD.DDD.DD.',
  '.D...D...D...D.')
$closed = $angry.Clone()
$closed[6] = '.OOOOOOOOOOOOO.'
$closed[7] = '.OKKKOOOOOKKKO.'
$closed[8] = '.OOOOOOOOOOOOO.'
$pal = @{ 'O' = (C 'D97757'); 'L' = (C 'E58A68'); 'D' = (C 'BF5F3D'); 'K' = (C '1C1110'); 'H' = (C '7A2318'); 'T' = (C '3E100B') }

function Render($grid) {
  $b = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'None'; $g.PixelOffsetMode = 'Half'
  for ($r = 0; $r -lt $grid.Count; $r++) { for ($c = 0; $c -lt $grid[$r].Length; $c++) { $ch = [string]$grid[$r][$c]; if ($ch -eq '.') { continue }
      $g.FillRectangle((New-Object Drawing.SolidBrush $pal[$ch]), $X0 + $c * $CELL, $Y0 + $r * $CELL, $CELL, $CELL) } }
  $g.Dispose(); $b }
function Shadow($b) { $s = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = NewG $s; $g.DrawImage((Tint $b (C '000000') 0.45), 0, 3); $g.Dispose(); $o = Blur $s 4; $s.Dispose(); $o }

$n = Render $angry; $h = Render $closed
$normal = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = NewG $normal; $g.DrawImage((Shadow $n), 0, 0); $g.DrawImage($n, 0, 0); $g.Dispose()
$hover = New-Object Drawing.Bitmap $SZ, $SZ, $PF; $g = NewG $hover
$g.DrawImage((Tint (Blur $h 16) (C 'FF8A5C') 0.7), 0, 0); $g.DrawImage((Tint (Blur $h 8) (C 'FF8A5C') 0.9), 0, 0); $g.DrawImage((Tint (Blur $h 4) (C 'FFA27E') 0.6), 0, 0)
$g.DrawImage((Matrix $h ([single[][]]@(@(1.07, 0, 0, 0, 0), @(0, 1.07, 0, 0, 0), @(0, 0, 1.07, 0, 0), @(0, 0, 0, 1, 0), @(0.02, 0.02, 0.02, 0, 1)))), 0, 0); $g.Dispose()
$pressed = Matrix $normal ([single[][]]@(@(0.27, 0.27, 0.27, 0, 0), @(0.53, 0.53, 0.53, 0, 0), @(0.10, 0.10, 0.10, 0, 0), @(0, 0, 0, 0.9, 0), @(0, 0, 0, 0, 1)))

$o = New-Object Drawing.Bitmap $SZ, ($SZ * 3), $PF; $g = [Drawing.Graphics]::FromImage($o)
$g.DrawImage($normal, 0, 0); $g.DrawImage($hover, 0, $SZ); $g.DrawImage($pressed, 0, 2 * $SZ); $g.Dispose()
$o.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $o.Dispose()
"saved $Out"
