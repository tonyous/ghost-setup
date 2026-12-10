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
try { $host.UI.RawUI.BackgroundColor = 'Black'; Clear-Host } catch {}

function Get-BackupInfo([string]$Name) {
    $mf = Join-Path $Sys "$Name\manifest.json"
    if (-not (Test-Path $mf)) { return $null }
    try { $m = Get-Content $mf -Raw | ConvertFrom-Json } catch { return $null }
    $when = $m.Created
    try { $when = ([datetime]$m.Created).ToString('dddd d MMMM yyyy, h:mm tt') } catch {}
    [pscustomobject]@{ When = $when; Pc = $m.Computer; Gpu = $m.NvidiaGpu }
}

function Show-Header {
    Clear-Host
    Write-Host ''
    Write-Host '     ______ __  __ ____  _____ ______' -ForegroundColor Magenta
    Write-Host '    / ____// / / // __ \/ ___//_  __/' -ForegroundColor Magenta
    Write-Host '   / / __ / /_/ // / / /\__ \  / /' -ForegroundColor Magenta
    Write-Host '  / /_/ // __  // /_/ /___/ / / /' -ForegroundColor Magenta
    Write-Host '  \____//_/ /_/ \____//____/ /_/' -ForegroundColor Magenta
    Write-Host '      S  P  E  C  T  R  E   //   S E T U P' -ForegroundColor DarkGray
    Write-Host ''
    $cur = Get-BackupInfo 'Backup'
    $old = Get-BackupInfo 'Backup_previous'
    Write-Host '  YOUR BACKUP' -ForegroundColor White
    if ($cur) {
        Write-Host "    Saved:     $($cur.When)" -ForegroundColor Green
        Write-Host "    From PC:   $($cur.Pc)  ($($cur.Gpu))" -ForegroundColor Gray
    } else {
        Write-Host '    None saved yet - choose 1 first.' -ForegroundColor Yellow
    }
    if ($old) { Write-Host "    Older one: $($old.When)" -ForegroundColor DarkGray }
    if ((Get-UpdateState) -eq 'available') { Write-Host '    A newer GHOST SETUP is on GitHub - press U to update.' -ForegroundColor Yellow }
    Write-Host ''
}

# Is a newer version on GitHub? (checked once, in the background, so the menu never waits on it)
$script:UpdJob = Start-Job -ArgumentList (Join-Path $Sys 'Update.ps1') { param($u) & $u -Check }
function Get-UpdateState {
    if ($script:UpdState) { return $script:UpdState }
    if ($script:UpdJob -and $script:UpdJob.State -ne 'Running') { $script:UpdState = "$(@(Receive-Job $script:UpdJob)[-1])"; Remove-Job $script:UpdJob -Force; $script:UpdJob = $null }
    $script:UpdState
}

function Wait-Menu { Write-Host ''; Read-Host '  Press Enter to go back to the menu' | Out-Null }

while ($true) {
    Show-Header
    Write-Host '  WHAT DO YOU WANT TO DO?' -ForegroundColor White
    Write-Host ''
    Write-Host '    1   Save a backup of this PC' -ForegroundColor Cyan
    Write-Host '          Saves all your settings. Your last backup is kept as the "older one".' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '    2   Restore this PC from the backup' -ForegroundColor Cyan
    Write-Host '          Use on a fresh Ghost Spectre install. Safe to run again after a reboot.' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '    3   Test restore (changes nothing)' -ForegroundColor Cyan
    Write-Host '          Shows what option 2 would do.' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '    4   Restore from the OLDER backup' -ForegroundColor Cyan
    Write-Host '          Only if the newest backup went wrong.' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '    5   Open the manual guide' -ForegroundColor Cyan
    Write-Host '    6   Open the logs folder' -ForegroundColor Cyan
    Write-Host '    7   Change app icons (Discord, Steam, Epic...)' -ForegroundColor Cyan
    Write-Host '    U   Update GHOST SETUP from GitHub' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '    Q   Quit' -ForegroundColor DarkGray
    Write-Host ''
    $c = (Read-Host '  Type a number and press Enter').Trim().ToUpper()

    switch ($c) {
        '1' { & (Join-Path $Sys 'Ghost-Backup.ps1') -NoPause; Wait-Menu }
        '2' {
            if (-not (Get-BackupInfo 'Backup')) { Write-Host '  No backup saved yet - choose 1 first.' -ForegroundColor Yellow; Wait-Menu; break }
            Write-Host ''
            Write-Host '  This changes settings and installs apps on THIS PC.' -ForegroundColor Yellow
            if ((Read-Host '  Type Y and press Enter to start').Trim().ToUpper() -eq 'Y') { & (Join-Path $Sys 'Ghost-Restore.ps1') -NoPause }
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
        '7' { & (Join-Path $Sys 'Tools\App-Icons.ps1') -Pick; Wait-Menu }
        'U' {
            $r = @(& (Join-Path $Sys 'Update.ps1'))[-1]
            if ($r -eq 'updated') {   # reopen the menu so the new version is the one running
                Write-Host '  Reopening the menu...' -ForegroundColor Cyan; Start-Sleep 2
                Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""; exit
            }
            $script:UpdState = 'current'; Wait-Menu
        }
        'Q' { exit }
    }
}
