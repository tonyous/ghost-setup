<#
    GHOST SPECTRE // SETUP MENU
    The only thing you need to open: GHOST SETUP.bat (one folder up).
#>
# Ask for admin once, up front, so everything runs in this one window
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

$Sys = $PSScriptRoot
$host.UI.RawUI.WindowTitle = 'GHOST SPECTRE // SETUP'
# The window wears the PowerShell look chosen in "Change app icons" (taskbar + title bar)
function Set-MenuIcon {
    try {
        $ico = Join-Path $Sys 'ghost.ico'   # default: the GHOST SETUP ghost
        $cf = 'C:\Tools\GhostIcons\choices.json'
        if (Test-Path $cf) {
            $look = (Get-Content $cf -Raw | ConvertFrom-Json).powershell
            if ($look -and $look -ne 'original' -and (Test-Path "C:\Tools\GhostIcons\powershell\$look.ico")) { $ico = "C:\Tools\GhostIcons\powershell\$look.ico" }
        }
        if (-not (Test-Path $ico)) { return }
        if (-not ('GhostWinIcon' -as [type])) { Add-Type @'
using System; using System.Runtime.InteropServices;
public static class GhostWinIcon {
    [DllImport("kernel32.dll")] static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr LoadImage(IntPtr h, string name, uint type, int cx, int cy, uint load);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    public static void Set(string ico) {
        IntPtr w = GetConsoleWindow(); if (w == IntPtr.Zero) return;
        IntPtr big = LoadImage(IntPtr.Zero, ico, 1, 32, 32, 0x10), small = LoadImage(IntPtr.Zero, ico, 1, 16, 16, 0x10);
        if (big != IntPtr.Zero) SendMessage(w, 0x80, (IntPtr)1, big); if (small != IntPtr.Zero) SendMessage(w, 0x80, IntPtr.Zero, small);
    }
}
'@ }
        [GhostWinIcon]::Set($ico)
    } catch {}
}
Set-MenuIcon

# Ghost icon: desktop shortcut to GHOST SETUP (made if missing, icon fixed if there) + the GHOST SETUP folder
try {
    $ghostIco = Join-Path $Sys 'ghost.ico'; $topDir = Split-Path $Sys; $bat = Join-Path $topDir 'GHOST SETUP.bat'
    if ((Test-Path $ghostIco) -and (Test-Path $bat)) {
        $sh = New-Object -ComObject WScript.Shell; $desk = [Environment]::GetFolderPath('Desktop')
        $links = @(Get-ChildItem $desk -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $sh.CreateShortcut($_.FullName).TargetPath -like '*\GHOST SETUP.bat' })
        if (-not $links -and (Split-Path $topDir) -ne $desk) {   # no shortcut yet (and the folder itself isn't on the desktop): make one
            $s = $sh.CreateShortcut((Join-Path $desk 'GHOST SETUP.lnk')); $s.TargetPath = $bat; $s.WorkingDirectory = $topDir; $s.IconLocation = "$ghostIco,0"; $s.Save()
        }
        foreach ($l in $links) { $s = $sh.CreateShortcut($l.FullName); if ($s.IconLocation -ne "$ghostIco,0") { $s.IconLocation = "$ghostIco,0"; $s.Save() } }
        # the folder shows the ghost too
        $ini = Join-Path $topDir 'desktop.ini'
        if (-not (Test-Path $ini) -or -not (Select-String $ini -Pattern 'ghost\.ico' -Quiet)) {
            if (Test-Path $ini) { (Get-Item $ini -Force).Attributes = 'Normal' }
            "[.ShellClassInfo]`r`nIconResource=System\ghost.ico,0`r`n" | Set-Content $ini -Encoding Unicode
            (Get-Item $ini -Force).Attributes = 'Hidden, System'
            (Get-Item $topDir -Force).Attributes = (Get-Item $topDir -Force).Attributes -bor [IO.FileAttributes]::ReadOnly
        }
    }
} catch {}
try { $host.UI.RawUI.BackgroundColor = 'Black'; Clear-Host } catch {}

function Get-BackupInfo([string]$Name) {
    $mf = Join-Path $Sys "$Name\manifest.json"
    if (-not (Test-Path $mf)) { return $null }
    try { $m = Get-Content $mf -Raw | ConvertFrom-Json } catch { return $null }
    $when = $m.Created
    try { $when = ([datetime]$m.Created).ToString('dddd d MMMM yyyy, h:mm tt') } catch {}
    [pscustomobject]@{ When = $when; Pc = $m.Computer; Gpu = $m.NvidiaGpu }
}

# ------------------------------------------------------------------ logo
# Glowing ghost + GHOST in a purple-to-pink gradient. The first time the menu opens a beam of light sweeps across it.
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$script:VT = $false
try {
    if (-not ('Ghost.Con' -as [type])) {
        Add-Type -Namespace Ghost -Name Con -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int h);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr h, out int m);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr h, int m);
'@
    }
    $hOut = [Ghost.Con]::GetStdHandle(-11); $mode = 0
    if ([Ghost.Con]::GetConsoleMode($hOut, [ref]$mode)) { $script:VT = [Ghost.Con]::SetConsoleMode($hOut, ($mode -bor 4)) }   # 4 = colour escape codes on
} catch {}

$script:Logo = @(
    '     ▄▄██████▄▄      ██████╗ ██╗  ██╗ ██████╗ ███████╗████████╗'
    '   ▄████████████▄   ██╔════╝ ██║  ██║██╔═══██╗██╔════╝╚══██╔══╝'
    '   ███  ████  ███   ██║  ███╗███████║██║   ██║███████╗   ██║   '
    '   ██████████████   ██║   ██║██╔══██║██║   ██║╚════██║   ██║   '
    '   ██████████████   ╚██████╔╝██║  ██║╚██████╔╝███████║   ██║   '
    '   █▀ ▀██▀▀██▀ ▀█    ╚═════╝ ╚═╝  ╚═╝ ╚═════╝ ╚══════╝   ╚═╝   '
)
$script:LogoSub = '                      S  P  E  C  T  R  E   //   S E T U P'
$script:Shone = $false

function Get-LogoLine([int]$row, [double]$beam) {
    $e = [char]27; $line = $script:Logo[$row]; $sb = New-Object Text.StringBuilder
    for ($x = 0; $x -lt $line.Length; $x++) {
        $ch = $line[$x]
        if ($ch -eq ' ') { [void]$sb.Append(' '); continue }
        if ($x -lt 19) {                       # the ghost: pale violet, brighter at the top
            $k = $row / 5.0; $r = 240 - 40 * $k; $g = 228 - 70 * $k; $b = 255
        } else {                               # GHOST: purple -> magenta -> pink
            $t = ($x - 20) / 42.0; if ($t -lt 0) { $t = 0 }; if ($t -gt 1) { $t = 1 }
            if ($t -lt 0.5) { $k = $t * 2; $r = 125 + 95 * $k; $g = 70 - 15 * $k; $b = 255 }
            else { $k = ($t - 0.5) * 2; $r = 220 + 35 * $k; $g = 55 + 50 * $k; $b = 255 - 55 * $k }
            if ('╔╗╚╝═║'.IndexOf($ch) -ge 0) { $r *= 0.30; $g *= 0.28; $b *= 0.42 }   # shadow edge, gives depth
        }
        if ($beam -gt -100) {                  # the sweep of light (slanted)
            $d = ($x - $row * 2) - $beam; $s = [math]::Exp(-($d * $d) / 26.0) * 0.95
            $r += (255 - $r) * $s; $g += (255 - $g) * $s; $b += (255 - $b) * $s
        }
        [void]$sb.Append("$e[38;2;$([int]$r);$([int]$g);$([int]$b)m$ch")
    }
    [void]$sb.Append("$e[40m$e[37m"); "$e[40m" + $sb.ToString()
}

# one sweep of light across the logo at row $top (the cursor is put back afterwards)
function Invoke-LogoShine([int]$top) {
    try { [Console]::CursorVisible = $false } catch {}
    for ($beam = -14; $beam -le 80; $beam += 5) {
        [Console]::SetCursorPosition(0, $top)
        for ($r = 0; $r -lt $script:Logo.Count; $r++) { [Console]::WriteLine((Get-LogoLine $r $beam)) }
        Start-Sleep -Milliseconds 16
    }
    [Console]::SetCursorPosition(0, $top)
    for ($r = 0; $r -lt $script:Logo.Count; $r++) { [Console]::WriteLine((Get-LogoLine $r -1000)) }
    try { [Console]::CursorVisible = $true } catch {}
}

function Show-Logo {
    $script:LogoTop = -1
    if (-not $script:VT) {   # old console without colour codes: plain version
        foreach ($l in $script:Logo) { Write-Host $l -ForegroundColor Magenta }
        Write-Host $script:LogoSub -ForegroundColor DarkGray; return
    }
    $top = [Console]::CursorTop; $script:LogoTop = $top
    if (-not $script:Shone) { $script:Shone = $true; Invoke-LogoShine $top; [Console]::SetCursorPosition(0, $top) }
    for ($r = 0; $r -lt $script:Logo.Count; $r++) { [Console]::WriteLine((Get-LogoLine $r -1000)) }
    $e = [char]27
    [Console]::WriteLine("$e[40m$e[38;2;150;120;200m$($script:LogoSub)$e[40m$e[37m")
}

# Like Read-Host, but the logo shines every 4 seconds while it waits for you to type
function Read-MenuChoice([string]$prompt) {
    Write-Host -NoNewline $prompt
    if (-not $script:VT -or $script:LogoTop -lt 0) { return (Read-Host) }
    $buf = ''; $next = (Get-Date).AddSeconds(4)
    while ($true) {
        while (-not [Console]::KeyAvailable) {
            Start-Sleep -Milliseconds 40
            if ((Get-Date) -ge $next) {
                if ($script:LogoTop -ge [Console]::WindowTop) {   # only when the logo is on screen (no jumping)
                    $cx = [Console]::CursorLeft; $cy = [Console]::CursorTop
                    Invoke-LogoShine $script:LogoTop
                    [Console]::SetCursorPosition($cx, $cy)
                }
                $next = (Get-Date).AddSeconds(4)
            }
        }
        $k = [Console]::ReadKey($true)
        if ($k.Key -eq 'Enter') { Write-Host ''; return $buf }
        if ($k.Key -eq 'Backspace') { if ($buf.Length) { $buf = $buf.Substring(0, $buf.Length - 1); Write-Host -NoNewline "`b `b" }; continue }
        if ($k.KeyChar -and -not [char]::IsControl($k.KeyChar)) { $buf += $k.KeyChar; Write-Host -NoNewline $k.KeyChar }
    }
}

function Show-Header {
    if ($script:VT) { [Console]::Write("$([char]27)[40m$([char]27)[37m") }   # black, never the default blue
    try { $host.UI.RawUI.BackgroundColor = 'Black' } catch {}
    Clear-Host
    Write-Host ''
    Show-Logo
    Write-Host ''
    $cur = Get-BackupInfo 'Backup'
    $old = Get-BackupInfo 'Backup_previous'
    Write-Host '  YOUR BACKUP' -ForegroundColor White
    if ($cur) {
        Write-Host "    Saved:     $($cur.When)" -ForegroundColor Green
        Write-Host "    From PC:   $($cur.Pc)  ($($cur.Gpu))" -ForegroundColor Gray
    } else {
        Write-Host '    None yet - that is fine. Press 2 and Enter to set up this PC.' -ForegroundColor Yellow
    }
    if ($old) { Write-Host "    Older one: $($old.When)" -ForegroundColor DarkGray }
    if ((Get-UpdateState) -eq 'available') { Write-Host '    A newer GHOST SETUP is on GitHub - press U to update.' -ForegroundColor Yellow }
    Write-Host ''
}

# Always the newest version: if GitHub has a newer GHOST SETUP, get it and reopen - by itself, no key press
if (-not $env:GHOST_UPDATED) {
    if ("$(@(& (Join-Path $Sys 'Update.ps1') -Check)[-1])" -eq 'available') {
        Write-Host '  Getting the newest GHOST SETUP...' -ForegroundColor Cyan
        if ("$(@(& (Join-Path $Sys 'Update.ps1'))[-1])" -eq 'updated') {
            $env:GHOST_UPDATED = '1'   # the reopened menu doesn't check again
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""; exit
        }
    }
}
$script:UpdState = 'current'
function Get-UpdateState { $script:UpdState }

function Wait-Menu { Write-Host ''; Read-Host '  Press Enter to go back to the menu' | Out-Null }

while ($true) {
    Show-Header
    Write-Host '  WHAT DO YOU WANT TO DO?' -ForegroundColor White
    Write-Host ''
    Write-Host '    1   Save a backup of this PC' -ForegroundColor Cyan
    Write-Host '          Saves your apps and settings, for the next fresh Windows install.' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '    2   Set up this PC  (new here? press this)' -ForegroundColor Cyan
    Write-Host '          Just press 2 and Enter. It does everything by itself, also after Windows restarts.' -ForegroundColor DarkGray
    Write-Host ''
    if ($script:ShowMore) {
        Write-Host '    3   Test restore (changes nothing)' -ForegroundColor Cyan
        Write-Host '          Shows what option 2 would do.' -ForegroundColor DarkGray
        Write-Host ''
        Write-Host '    4   Restore from the OLDER backup' -ForegroundColor Cyan
        Write-Host '          Only if the newest backup went wrong.' -ForegroundColor DarkGray
        Write-Host ''
        Write-Host '    5   Open the manual guide' -ForegroundColor Cyan
        Write-Host '    6   Open the logs folder' -ForegroundColor Cyan
        Write-Host '    7   Change app icons + Start button' -ForegroundColor Cyan
        Write-Host '    8   Put my backup on GitHub' -ForegroundColor Cyan
        Write-Host '    9   Get my backup from GitHub' -ForegroundColor Cyan
        Write-Host '    U   Update GHOST SETUP from GitHub' -ForegroundColor Cyan
        Write-Host '    M   Fewer options' -ForegroundColor DarkGray
    } else {
        Write-Host '    M   More options (icons, test run, online backup, update...)' -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host '    Q   Quit' -ForegroundColor DarkGray
    Write-Host ''
    $c = (Read-MenuChoice '  Type a number and press Enter: ').Trim().ToUpper()

    switch ($c) {
        '1' {
            & (Join-Path $Sys 'Ghost-Backup.ps1') -NoPause
            # saved on this drive; putting it online too is the user's choice (for the next fresh Ghost Spectre install)
            if (Get-BackupInfo 'Backup') {
                Write-Host ''
                Write-Host '    Your backup is saved on this drive.' -ForegroundColor Green
                Write-Host '    Also put it online (your own GitHub), so a fresh Windows install can get it back?' -ForegroundColor Cyan
                $up = Read-Host '    Y = yes, N = no  (just press Enter for N)'
                if ($up.Trim() -match '^(y|yes)$') { & (Join-Path $Sys 'Ghost-Cloud.ps1') -Upload -NoPause }
            }
            Wait-Menu
        }
        '2' {
            # Gets the backup from GitHub if this drive has none, then sets the PC up
            # no backup here: look on this PC / USB sticks first, then online
            if (-not (Get-BackupInfo 'Backup')) { & (Join-Path $Sys 'Ghost-Cloud.ps1') -Find -NoPause }
            if (-not (Get-BackupInfo 'Backup')) { & (Join-Path $Sys 'Ghost-Cloud.ps1') -Download -NoPause }
            if (Get-BackupInfo 'Backup') { & (Join-Path $Sys 'Ghost-Restore.ps1') -NoPause }   # asks: browser, VPN, Xbox Accessories (Enter = suggested)
            Wait-Menu
        }
        '3' { & (Join-Path $Sys 'Ghost-Restore.ps1') -DryRun -Yes -NoPause; Wait-Menu }
        '4' {
            if (-not (Get-BackupInfo 'Backup_previous')) { Write-Host '  There is no older backup.' -ForegroundColor Yellow; Wait-Menu; break }
            Write-Host ''
            Write-Host "  This restores the OLDER backup ($((Get-BackupInfo 'Backup_previous').When))." -ForegroundColor Yellow
            if ((Read-Host '  Type Y and press Enter to start').Trim().ToUpper() -eq 'Y') { & (Join-Path $Sys 'Ghost-Restore.ps1') -UsePrevious -NoPause }
            Wait-Menu
        }
        '5' {
            $guide = Join-Path $Sys 'MANUAL-SETUP-GUIDE.txt'
            try { Start-Process $guide -ErrorAction Stop }
            catch { Clear-Host; Get-Content $guide | Out-Host -Paging; Wait-Menu }   # no text editor installed: show it here
        }
        '6' { New-Item -ItemType Directory -Force (Join-Path $Sys 'Logs') | Out-Null; Start-Process explorer.exe (Join-Path $Sys 'Logs') }
        '7' {
            Write-Host ''
            Write-Host '  Please wait - the app icons window is loading (this can take a little while)...' -ForegroundColor Yellow
            & (Join-Path $Sys 'Tools\App-Icons.ps1') -Pick; Set-MenuIcon
            Write-Host ''
            Write-Host '  Please wait - the Start button window is loading...' -ForegroundColor Yellow
            & (Join-Path $Sys 'Tools\Start-Button.ps1') -Pick | Out-Null
            Wait-Menu
        }
        '8' { & (Join-Path $Sys 'Ghost-Cloud.ps1') -Upload -NoPause; Wait-Menu }
        '9' { & (Join-Path $Sys 'Ghost-Cloud.ps1') -Download -NoPause; Wait-Menu }
        'U' {
            $r = @(& (Join-Path $Sys 'Update.ps1'))[-1]
            if ($r -eq 'updated') {   # reopen the menu so the new version is the one running
                Write-Host '  Reopening the menu...' -ForegroundColor Cyan; Start-Sleep 2
                Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""; exit
            }
            $script:UpdState = 'current'; Wait-Menu
        }
        'M' { $script:ShowMore = -not $script:ShowMore }
        'Q' { exit }
    }
}
