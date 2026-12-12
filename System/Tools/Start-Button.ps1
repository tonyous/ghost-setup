<#
  Start-Button.ps1 - pick the taskbar Start button image (StartAllBack)  (GHOST SETUP)
    -Pick          window with every Start button: click one (or "Windows normal")
    -Set <name>    set one by file name (e.g. ghost-neon-purple.png), or 'windows' for the normal one
  Returns the chosen name, or 'skip' if the window was closed. Shows after a restart / sign-out.
#>
param([switch]$Pick, [string]$Set, [switch]$Quiet)

$Live = Join-Path $env:LOCALAPPDATA 'StartAllBack\Orbs'      # StartAllBack only loads from here
$Safe = Join-Path $env:USERPROFILE 'Pictures\GHOST Orbs'      # spare copy StartAllBack never cleans
$Key  = 'HKCU:\Software\StartIsBack'
function Say([string]$t, [string]$c = 'Gray') { if (-not $Quiet) { Write-Host "    $t" -ForegroundColor $c } }

# every Start button we have: StartAllBack's folder + the ones that come with GHOST SETUP's backup
function Get-Orbs {
    $dirs = @($Live, $Safe, (Join-Path (Split-Path $PSScriptRoot) 'Backup\StartAllBack\Orbs'), (Join-Path (Split-Path $PSScriptRoot) 'Backup_previous\StartAllBack\Orbs'))
    $seen = @{}
    foreach ($d in $dirs) {
        if (-not (Test-Path $d)) { continue }
        foreach ($f in Get-ChildItem $d -Filter *.png -File) { if (-not $seen.ContainsKey($f.Name)) { $seen[$f.Name] = $f.FullName } }
    }
    $seen.GetEnumerator() | Sort-Object Name | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.Value } }
}

function Set-Orb([string]$name) {
    if (-not (Test-Path $Key)) { New-Item $Key -Force | Out-Null }
    if ($name -eq 'windows') {
        Remove-ItemProperty $Key -Name OrbBitmap -ErrorAction SilentlyContinue
        Say 'Start button: Windows normal (shows after a restart)' Green
        return 'windows'
    }
    $orb = Get-Orbs | Where-Object { $_.Name -ieq $name } | Select-Object -First 1
    if (-not $orb) { Say "Start button $name not found" Yellow; return 'skip' }
    foreach ($d in $Live, $Safe) {
        New-Item -ItemType Directory -Force $d | Out-Null
        $dst = Join-Path $d $orb.Name
        if ($orb.Path -ne $dst) { Copy-Item $orb.Path $dst -Force }
    }
    Set-ItemProperty $Key -Name OrbBitmap -Value (Join-Path $Live $orb.Name)
    Say "Start button: $($orb.Name) (shows after a restart)" Green
    $orb.Name
}

function Show-Picker {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $orbs = @(Get-Orbs)
    $f = New-Object Windows.Forms.Form
    $f.Text = 'GHOST SETUP - pick your Start button'; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
    $f.BackColor = [Drawing.Color]::FromArgb(18, 16, 24); $f.ForeColor = [Drawing.Color]::White
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = New-Object Drawing.Font('Segoe UI', 10)
    $title = New-Object Windows.Forms.Label
    $title.Text = 'Click the Start button you want on the taskbar'; $title.AutoSize = $true; $title.Location = '16,12'
    $title.Font = New-Object Drawing.Font('Segoe UI', 13, [Drawing.FontStyle]::Bold)
    $f.Controls.Add($title)
    $flow = New-Object Windows.Forms.FlowLayoutPanel
    $flow.Location = '12,50'; $flow.Size = '760,440'; $flow.AutoScroll = $true
    $f.Controls.Add($flow)
    $script:pick = $null

    function Add-Tile([string]$label, [Drawing.Image]$img, [string]$value) {
        $b = New-Object Windows.Forms.Button
        $b.Size = '140,160'; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(90, 70, 140)
        $b.BackColor = [Drawing.Color]::FromArgb(32, 28, 44); $b.ForeColor = [Drawing.Color]::White
        $b.Text = $label; $b.TextAlign = 'BottomCenter'; $b.Font = New-Object Drawing.Font('Segoe UI', 8)
        if ($img) { $b.Image = $img; $b.ImageAlign = 'TopCenter' }
        $b.Tag = $value
        $b.Add_Click({ $script:pick = $this.Tag; $this.FindForm().Close() })
        $flow.Controls.Add($b)
    }
    # the normal Windows button first
    $win = New-Object Drawing.Bitmap 96, 96
    $g = [Drawing.Graphics]::FromImage($win); $g.SmoothingMode = 'AntiAlias'
    $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(0, 120, 215))
    foreach ($r in @(@(18, 18), @(50, 18), @(18, 50), @(50, 50))) { $g.FillRectangle($br, $r[0], $r[1], 28, 28) }
    $g.Dispose()
    Add-Tile 'Windows normal' $win 'windows'
    foreach ($o in $orbs) {
        try {
            # the file holds 3 pictures on top of each other (normal / hover / pressed): show the first
            $bytes = [IO.File]::ReadAllBytes($o.Path); $ms = New-Object IO.MemoryStream (, $bytes); $src = [Drawing.Image]::FromStream($ms)
            $s = [Math]::Min($src.Width, $src.Height)
            $thumb = New-Object Drawing.Bitmap 96, 96
            $g = [Drawing.Graphics]::FromImage($thumb); $g.InterpolationMode = 'HighQualityBicubic'
            $g.DrawImage($src, (New-Object Drawing.Rectangle 0, 0, 96, 96), (New-Object Drawing.Rectangle 0, 0, $s, $s), 'Pixel'); $g.Dispose(); $src.Dispose()
        } catch { $thumb = $null }
        $label = ($o.Name -replace '\.png$', '' -replace '^ghost-', '' -replace '-', ' ')
        Add-Tile $label $thumb $o.Name
    }
    $f.ClientSize = '784,500'
    [void]$f.ShowDialog()
    $script:pick
}

if ($Set) { return (Set-Orb $Set) }
if ($Pick) {
    $p = Show-Picker
    if (-not $p) { Say 'Start button: no change' DarkYellow; return 'skip' }
    return (Set-Orb $p)
}
Say 'Use -Pick or -Set <name>' Yellow
