<#
    GHOST SPECTRE // SETUP RESTORE
    Puts your whole setup back on a fresh Ghost Spectre install, using the
    "Backup" + "Installers" folders next to this script.

    Every step: CHECK what is there -> DO the change -> VERIFY it worked ->
    FALLBACK if it did not. Safe to run more than once: finished steps are
    detected and skipped.

    Options (add after the .bat or .ps1):
      -DryRun        Show what would happen, change nothing
      -ForceNvidia   Apply NVIDIA settings even if the driver version differs
      -SkipApps      Do not install apps (settings only)
      -Yes           Do not stop to ask questions
      -NoPause       Do not wait for Enter at the end
      -Browser X     Web browser(s) to install without asking: Brave, Chrome, Firefox, OperaGX, Edge
                     or None (several: "Brave,Chrome"). Without it you get a menu (or, with -Yes,
                     the browsers that were on the backed-up PC)
      -Vpn Y|N       Install Proton VPN (free VPN) without asking. Without it you are asked
                     (or, with -Yes, it is installed only if the backed-up PC had it)
#>
param(
    [switch]$DryRun,
    [switch]$ForceNvidia,
    [switch]$SkipApps,
    [switch]$Yes,
    [switch]$NoPause,
    [switch]$UsePrevious,
    [string]$Browser,
    [string]$Vpn,          # Y / N: install Proton VPN without asking (default: what the backed-up PC had)
    [string]$Xbox,         # Y / N: install Xbox Accessories without asking (default: asked, Enter = Y)
    [string]$GameApps,     # numbers / names of extra game apps (Epic, EA...) or None - default: asked, Enter = none
    [string]$Store,        # Y / N: install the Microsoft Store if it is missing (default: asked, Enter = N)
    [string]$OpenCode,     # Y / N: install OpenCode (free AI helper, free DeepSeek model) without asking (default: asked, Enter = N)
    [string]$SkipSteps,    # e.g. "3,5" - steps to skip without asking (used after the restart)
    [switch]$Resumed,      # set by the after-restart task (internal)
    [switch]$NoRestart     # never restart the PC by itself
)

# ======================================================================
#  Self-elevate
# ======================================================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    foreach ($sw in 'DryRun', 'ForceNvidia', 'SkipApps', 'Yes', 'NoPause', 'UsePrevious', 'Resumed', 'NoRestart') { if ((Get-Variable $sw -ValueOnly)) { $argLine += " -$sw" } }
    if ($Browser) { $argLine += " -Browser `"$Browser`"" }
    if ($Vpn) { $argLine += " -Vpn $Vpn" }
if ($Xbox) { $argLine += " -Xbox $Xbox" }

    if ($SkipSteps) { $argLine += " -SkipSteps `"$SkipSteps`"" }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine
    exit
}

$ErrorActionPreference = 'Continue'
$Root       = $PSScriptRoot
$BackupDir  = Join-Path $Root $(if ($UsePrevious) { 'Backup_previous' } else { 'Backup' })
$Installers = Join-Path $env:TEMP 'GhostSetup-Downloads'   # downloads go here, deleted at the end
$LogDir     = Join-Path $Root 'Logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogFile = Join-Path $LogDir ('restore-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
try { Start-Transcript -Path $LogFile -Force | Out-Null } catch {}
$ResumeTask = 'GHOST SETUP - finish restore'
if ($Resumed) {
    # Started by the one-time task after the restart: remove it, give Windows a moment to connect to the internet
    Unregister-ScheduledTask -TaskName $ResumeTask -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host '    Finishing GHOST SETUP after the restart - waiting for the internet...' -ForegroundColor Cyan
    $t0 = Get-Date
    while (-not (Test-Connection 1.1.1.1 -Count 1 -Quiet -ErrorAction SilentlyContinue) -and ((Get-Date) - $t0).TotalSeconds -lt 120) { Start-Sleep -Seconds 5 }
    Start-Sleep -Seconds 15
}

# ======================================================================
#  GHOST UI + helpers
# ======================================================================
$script:Results     = New-Object System.Collections.Generic.List[object]
$script:ManualTodo  = New-Object System.Collections.Generic.List[string]
$script:NeedsReboot = $false
$TotalSteps = 15

function Write-GhostBanner([string]$Mode) {
    try { $Host.UI.RawUI.WindowTitle = "GHOST SPECTRE // $Mode" } catch {}
    Clear-Host
    $art = @(
        '   ______ __  __ ____  _____ ______',
        '  / ____// / / // __ \/ ___//_  __/',
        ' / / __ / /_/ // / / /\__ \  / /   ',
        '/ /_/ // __  // /_/ /___/ / / /    ',
        '\____//_/ /_/ \____//____/ /_/     '
    )
    Write-Host ''
    foreach ($line in $art) { Write-Host ('    ' + $line) -ForegroundColor Red }
    Write-Host '    S  P  E  C  T  R  E   ' -NoNewline -ForegroundColor White
    Write-Host ('//  ' + $Mode) -ForegroundColor Red
    Write-Host ('    ' + ('=' * 62)) -ForegroundColor DarkGray
    Write-Host ('    {0}   |   {1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd HH:mm')) -ForegroundColor DarkGray
    if ($DryRun) { Write-Host '    DRY RUN - nothing will be changed' -ForegroundColor Cyan }
}
function Write-GhostStep([int]$Num, [string]$Title) {
    Write-Host ''
    if (-not $script:GhostStart) { $script:GhostStart = Get-Date }
    Write-Host ('  [ {0:D2} / {1:D2} ] ' -f $Num, $TotalSteps) -NoNewline -ForegroundColor Red
    Write-Host ('>> ' + $Title.ToUpper()) -NoNewline -ForegroundColor White
    $mins = [int]((Get-Date) - $script:GhostStart).TotalMinutes
    Write-Host ("   (step $Num of $TotalSteps" + $(if ($mins -gt 0) { " - running $mins min" } else { '' }) + ')') -ForegroundColor DarkGray
    Write-Host ('  ' + ('-' * 64)) -ForegroundColor DarkGray
}
function Add-Result([string]$Status, [string]$Area, [string]$Detail) {
    $script:Results.Add([pscustomobject]@{ Status = $Status; Area = $Area; Detail = $Detail })
    $colors = @{ OK = 'Green'; WARN = 'Yellow'; SKIP = 'DarkYellow'; FAIL = 'Red'; INFO = 'Gray'; MANUAL = 'Magenta'; DRY = 'Cyan' }
    Write-Host ('    [{0,-6}] ' -f $Status) -NoNewline -ForegroundColor $colors[$Status]
    Write-Host $Detail -ForegroundColor Gray
}
function Add-Manual([string]$Area, [string]$Text) {
    $script:ManualTodo.Add("[$Area] $Text")
    Add-Result 'MANUAL' $Area $Text
}
# Returns $true if the change should really happen; in dry run it just reports it.
function Test-Live([string]$Area, [string]$What) {
    if ($DryRun) { Add-Result 'DRY' $Area "Would: $What"; return $false }
    return $true
}
function Copy-Verified([string]$Source, [string]$Dest, [string]$Area, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Source)) { Add-Result 'SKIP' $Area "$Label - not in backup"; return $false }
    if (-not (Test-Live $Area "copy $Label -> $Dest")) { return $true }
    $item = Get-Item -LiteralPath $Source -Force
    if ($item.PSIsContainer) {
        # desktop.ini is Windows' own folder file (often locked) - Windows makes it again by itself
        $files = @(Get-ChildItem -LiteralPath $Source -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })
        $base = $item.FullName.TrimEnd('\')
    } else {
        $files = @($item)
        $base = $item.DirectoryName.TrimEnd('\')
    }
    $good = 0; $bad = New-Object System.Collections.Generic.List[string]
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($base.Length + 1)
        $target = Join-Path $Dest $rel
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) -ErrorAction Stop | Out-Null
            if (Test-Path -LiteralPath $target) { (Get-Item -LiteralPath $target -Force).IsReadOnly = $false }
            Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
            if ((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash) { $good++ }
            else { $bad.Add("$rel (hash mismatch)") }
        } catch { $bad.Add("$rel ($($_.Exception.Message))") }
    }
    if ($bad.Count -eq 0) { Add-Result 'OK' $Area "$Label - $good file(s) restored + verified"; return $true }
    Add-Result 'FAIL' $Area "$Label - $($bad.Count) file(s) failed: $($bad -join '; ')"
    return $false
}
function Import-RegVerified([string]$File, [string]$Area, [string]$Label) {
    if (-not (Test-Path $File)) { Add-Result 'SKIP' $Area "$Label - not in backup"; return $false }
    if (-not (Test-Live $Area "import $Label")) { return $true }
    # run reg.exe on its own (it prints "completed successfully" as an error, which looks scary in the log)
    $rp = Start-Process reg.exe -ArgumentList 'import', "`"$File`"" -WindowStyle Hidden -Wait -PassThru
    if ($rp.ExitCode -eq 0) { Add-Result 'OK' $Area "$Label - imported"; return $true }
    Add-Result 'FAIL' $Area "$Label - reg import failed (code $($rp.ExitCode))"; return $false
}
function Get-InstalledApp([string]$Pattern) {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match $Pattern } | Select-Object -First 1
}
# Start a program as the normal (non-admin) user: Explorer opens a temp shortcut for us
function Start-AsUser([string]$Exe, [string]$Arguments) {
    $lnk = Join-Path $env:TEMP ('ghost-start-' + [IO.Path]::GetFileNameWithoutExtension($Exe) + '.lnk')
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = $Exe; $sc.Arguments = $Arguments; $sc.WorkingDirectory = Split-Path $Exe -Parent
    $sc.Save()
    Start-Process explorer.exe -ArgumentList "`"$lnk`""
}
# Run a short script as SYSTEM (for places even admins cannot write, e.g. account pictures). Returns its output.
function Invoke-AsSystem([string]$ScriptText, [int]$TimeoutSec = 60) {
    $id = 'GhostSys-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    $ps1 = Join-Path $env:ProgramData "$id.ps1"; $out = Join-Path $env:ProgramData "$id.log"
    Set-Content -Path $ps1 -Value $ScriptText -Encoding UTF8
    try {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ps1`" *> `"$out`""
        Register-ScheduledTask -TaskName $id -Action $act -User 'NT AUTHORITY\SYSTEM' -RunLevel Highest -Force | Out-Null
        Start-ScheduledTask -TaskName $id
        $t0 = Get-Date
        do { Start-Sleep -Milliseconds 500 } while ((Get-ScheduledTask -TaskName $id).State -eq 'Running' -and ((Get-Date) - $t0).TotalSeconds -lt $TimeoutSec)
        Start-Sleep -Milliseconds 300
        if (Test-Path $out) { Get-Content $out -Raw }
    } finally {
        Unregister-ScheduledTask -TaskName $id -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item $ps1, $out -Force -ErrorAction SilentlyContinue
    }
}
function Get-AfterburnerDir {
    $candidates = @()
    $task = Get-ScheduledTask -TaskName 'MSIAfterburner' -ErrorAction SilentlyContinue
    if ($task) { $candidates += (Split-Path ($task.Actions[0].Execute.Trim('"')) -Parent) }
    $candidates += "${env:ProgramFiles(x86)}\MSI Afterburner", "$env:ProgramFiles\MSI Afterburner"
    foreach ($c in $candidates) { if ($c -and (Test-Path (Join-Path $c 'MSIAfterburner.exe'))) { return $c } }
    return $null
}
function Get-NvidiaDriverWmi {
    (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like '*NVIDIA*' } | Select-Object -First 1).DriverVersion
}
function Confirm-Ghost([string]$Question) {
    if ($Yes) { return $true }
    $a = Read-Host "    $Question (Y/N)"
    return ($a -match '^(y|yes)$')
}

# 32.0.16.2147 -> 621.47
function ConvertTo-NvVersion([string]$Wmi) {
    if (-not $Wmi) { return $null }
    $p = $Wmi.Split('.'); if ($p.Count -lt 4) { return $null }
    $d = ($p[2] + $p[3].PadLeft(4, '0')); $d = $d.Substring($d.Length - 5)
    return [decimal]($d.Substring(0, 3) + '.' + $d.Substring(3))
}

# Download a file into the temp downloads folder; returns its path, or $null if it failed
function Get-Download([string]$Url, [string]$Name, [int]$MinMB, [switch]$AllowUnsigned) {
    New-Item -ItemType Directory -Force -Path $Installers | Out-Null
    $out = Join-Path $Installers $Name
    if ((Test-Path $out) -and (Get-Item $out).Length -ge $MinMB * 1MB) { return $out }
    Write-Host "             downloading $Name... (can take a few minutes - not frozen)" -ForegroundColor DarkGray
    # 3 routes, one after the other: curl -> PowerShell web download -> Windows background download (BITS)
    $ok = { (Test-Path $out) -and (Get-Item $out).Length -ge [Math]::Max(1, $MinMB) * 1MB * 0.5 }
    & curl.exe -L --fail --retry 3 --retry-delay 3 --connect-timeout 30 -s -A 'Mozilla/5.0' -o $out $Url
    if ($LASTEXITCODE -ne 0 -or -not (& $ok)) {
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        Write-Host '             first download route failed - trying another way...' -ForegroundColor DarkGray
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
              Invoke-WebRequest -Uri $Url -OutFile $out -UseBasicParsing -UserAgent 'Mozilla/5.0' -TimeoutSec 900; $ProgressPreference = $pp } catch {}
    }
    if (-not (& $ok)) {
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        try { Start-BitsTransfer -Source $Url -Destination $out -ErrorAction Stop } catch {}
    }
    if (-not (& $ok) -or (Get-Item $out).Length -lt $MinMB * 1MB) {
        Remove-Item $out -Force -ErrorAction SilentlyContinue
        Add-Result 'WARN' 'Download' "$Name - download failed (tried 3 ways)"
        return $null
    }
    # only run what the maker really signed (a broken or swapped file is thrown away)
    if ($out -match '\.(exe|msi)$') {
        $sig = Get-AuthenticodeSignature $out
        if ($sig.Status -ne 'Valid' -and -not ($AllowUnsigned -and $sig.Status -eq 'NotSigned')) { Remove-Item $out -Force -ErrorAction SilentlyContinue; Add-Result 'WARN' 'Download' "$Name - downloaded file is not properly signed ($($sig.Status)) - not used"; return $null }
    }
    return $out
}

# Asks before each step: Enter or Y = yes, N = skip this step, A = yes to all remaining steps.
# -Yes (or answering A once) runs everything without asking.
$script:YesAll = [bool]$Yes
$script:SkippedSteps = New-Object 'System.Collections.Generic.HashSet[int]'
foreach ($s in ("$SkipSteps" -split '[,; ]+' | Where-Object { $_ -match '^\d+$' })) { [void]$script:SkippedSteps.Add([int]$s) }
function Enter-GhostStep([int]$Num, [string]$Title) {
    Write-GhostStep $Num $Title
    if ($script:SkippedSteps.Contains($Num)) { Add-Result 'SKIP' 'Step' "Step $Num ($Title) skipped (you said No)"; return $false }
    if ($script:YesAll) { return $true }
    while ($true) {
        Write-Host '    Run this step? ' -NoNewline -ForegroundColor White
        Write-Host '[Y]es  [N]o  [A] yes to all' -NoNewline -ForegroundColor Cyan
        Write-Host '  (Enter = Yes): ' -NoNewline -ForegroundColor DarkGray
        $a = (Read-Host).Trim()
        if ($a -eq '' -or $a -match '^(y|yes)$') { return $true }
        if ($a -match '^(a|all)$') { $script:YesAll = $true; Write-Host '    Yes to all - running every remaining step' -ForegroundColor Green; return $true }
        if ($a -match '^(n|no)$') {
            [void]$script:SkippedSteps.Add($Num)
            Add-Result 'SKIP' 'Step' "Step $Num ($Title) skipped by you"
            return $false
        }
        Write-Host '    Type Y, N or A (or just press Enter for Yes)' -ForegroundColor Yellow
    }
}
function Test-StepRan([int]$Num) { return -not $script:SkippedSteps.Contains($Num) }


# ======================================================================
Write-GhostBanner 'SETUP RESTORE'

# ---------------------------------------------------------------- 01
Write-GhostStep 1 'Preflight checks'
Add-Result 'OK' 'Preflight' 'Running as administrator'
# Make sure HKCU settings land on the account you are logged in with
$explorerOwner = $null; $explorerDomain = $null
try {
    $own = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Select-Object -First 1 | Invoke-CimMethod -MethodName GetOwner
    $explorerOwner = $own.User; $explorerDomain = $own.Domain
} catch {}
$adminGroup = (New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
if ($explorerOwner -and $explorerOwner -ne $env:USERNAME) {
    # A standard account ran this with someone else's admin password: make the signed-in user an administrator,
    # then they sign out/in and run it again so every setting lands on THEIR account.
    $who = if ($explorerDomain) { "$explorerDomain\$explorerOwner" } else { $explorerOwner }
    $isAdm = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $who -or $_.Name -like "*\$explorerOwner" }).Count -gt 0
    if (-not $isAdm -and -not $DryRun) {
        try {
            Add-LocalGroupMember -SID 'S-1-5-32-544' -Member $who -ErrorAction Stop
            Add-Result 'OK' 'Preflight' "'$explorerOwner' is now an administrator on this PC"
        } catch { Add-Result 'FAIL' 'Preflight' "Could not make '$explorerOwner' an administrator: $($_.Exception.Message)" }
    } elseif (-not $isAdm) { Add-Result 'DRY' 'Preflight' "Would: make '$explorerOwner' an administrator" }
    Add-Result 'FAIL' 'Preflight' "Elevated as '$env:USERNAME' but signed in as '$explorerOwner'. Sign out, sign back in as '$explorerOwner', and run GHOST SETUP > Restore again (it is an administrator now)."
    try { Stop-Transcript | Out-Null } catch {}
    if (-not $NoPause) { Read-Host '    Press Enter to close' | Out-Null }
    exit 1
}
# Signed-in user must be a full administrator (Control Panel > User accounts shows "Administrator")
$meAdmin = ([Security.Principal.WindowsIdentity]::GetCurrent().Groups | Where-Object { $_.Value -eq 'S-1-5-32-544' }) -ne $null
if ($meAdmin) { Add-Result 'OK' 'Preflight' "User account: $env:USERNAME (Administrator)" }
else {
    try { Add-LocalGroupMember -SID 'S-1-5-32-544' -Member $env:USERNAME -ErrorAction Stop; Add-Result 'OK' 'Preflight' "$env:USERNAME added to $adminGroup" }
    catch { Add-Result 'WARN' 'Preflight' "$env:USERNAME is not in $adminGroup and could not be added: $($_.Exception.Message)" }
}

if (-not (Test-Path (Join-Path $BackupDir 'manifest.json'))) {
    $prev = Join-Path $Root 'Backup_previous'
    if (Test-Path (Join-Path $prev 'manifest.json')) {
        $BackupDir = $prev
        Add-Result 'WARN' 'Preflight' 'Main backup missing - FALLING BACK to Backup_previous'
    } else {
        Add-Result 'FAIL' 'Preflight' "No backup found in $Root\Backup. Open GHOST SETUP and choose Save a backup first."
        try { Stop-Transcript | Out-Null } catch {}
        if (-not $NoPause) { Read-Host '    Press Enter to close' | Out-Null }
        exit 1
    }
}
$Mf = Get-Content (Join-Path $BackupDir 'manifest.json') -Raw | ConvertFrom-Json
Add-Result 'OK' 'Preflight' "Backup from $($Mf.Created) ($($Mf.Computer))"

# Integrity: every backed-up file must match its fingerprint
$hashFile = Join-Path $BackupDir 'files.json'
if (Test-Path $hashFile) {
    $expected = Get-Content $hashFile -Raw | ConvertFrom-Json
    $broken = New-Object System.Collections.Generic.List[string]
    $total = 0
    foreach ($prop in $expected.PSObject.Properties) {
        $total++
        $fp = Join-Path $BackupDir $prop.Name
        if (-not (Test-Path -LiteralPath $fp)) { $broken.Add("$($prop.Name) (missing)"); continue }
        if ((Get-FileHash -LiteralPath $fp -Algorithm SHA256).Hash -ne $prop.Value) { $broken.Add("$($prop.Name) (changed/corrupt)") }
    }
    if ($broken.Count -eq 0) { Add-Result 'OK' 'Preflight' "Backup integrity verified ($total files)" }
    else {
        Add-Result 'WARN' 'Preflight' "$($broken.Count) backup file(s) failed the check: $($broken -join '; ')"
        if (-not (Confirm-Ghost 'Continue anyway?')) {
            try { Stop-Transcript | Out-Null } catch {}
            exit 1
        }
    }
} else { Add-Result 'WARN' 'Preflight' 'No files.json - cannot verify backup integrity' }

$online = $false
try { $online = Test-Connection -ComputerName 1.1.1.1 -Count 1 -Quiet -ErrorAction Stop } catch {}
if (-not $online) { try { $online = [bool]([System.Net.Dns]::GetHostAddresses('www.microsoft.com')) } catch {} }
if ($online) { Add-Result 'OK' 'Preflight' 'Internet connection OK' }
else { Add-Result 'WARN' 'Preflight' 'No internet - app installs will fall back to the offline installers only' }

$Winget = $null
$wg = Get-Command winget -ErrorAction SilentlyContinue
if ($wg) { $Winget = $wg.Source }
elseif (Test-Path "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe") { $Winget = "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe" }
if ($Winget) { Add-Result 'OK' 'Preflight' "winget found" }
# no winget (some Windows builds strip it): install it straight from Microsoft's GitHub, then carry on
if (-not $Winget -and $online -and -not $DryRun) {
    Write-Host '    winget is missing - installing it from Microsoft...' -ForegroundColor DarkGray
    try {
        $rel = Invoke-RestMethod 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -UseBasicParsing -TimeoutSec 60
        $bUrl = ($rel.assets | Where-Object name -like '*.msixbundle' | Select-Object -First 1).browser_download_url
        $dUrl = ($rel.assets | Where-Object name -eq 'DesktopAppInstaller_Dependencies.zip' | Select-Object -First 1).browser_download_url
        $bundle = Get-Download $bUrl 'winget.msixbundle' 1
        $depZip = Get-Download $dUrl 'winget-deps.zip' 1
        if ($bundle -and $depZip) {
            $depDir = Join-Path $Installers 'winget-deps'; Expand-Archive $depZip $depDir -Force
            $deps = @(Get-ChildItem $depDir -Recurse -Include *.appx, *.msix | Where-Object { $_.FullName -match '\\x64\\' } | ForEach-Object FullName)
            Add-AppxPackage -Path $bundle -DependencyPath $deps -ForceApplicationShutdown -ErrorAction Stop
            Start-Sleep -Seconds 3
            if (Test-Path "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe") { $Winget = "$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe" }
            elseif ($wg = Get-Command winget -ErrorAction SilentlyContinue) { $Winget = $wg.Source }
        }
    } catch { Add-Result 'INFO' 'Preflight' "Could not add winget: $($_.Exception.Message)" }
    if ($Winget) { Add-Result 'OK' 'Preflight' 'winget was missing - installed it from Microsoft' }
}
if (-not $Winget) { Add-Result 'WARN' 'Preflight' 'winget not found - using the makers own installers / manual links instead' }

$nvHardware = @(Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\VEN_10DE*' -and $_.PNPClass -eq 'Display' })
if ($nvHardware.Count -gt 0) { Add-Result 'OK' 'Preflight' 'NVIDIA graphics card detected' }
else { Add-Result 'WARN' 'Preflight' 'No NVIDIA graphics card detected' }

# Different PC? Report what differs - everything is still applied (latest driver, best refresh rate, same settings)
$thisGpu = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*NVIDIA*' } | Select-Object -First 1).Name
$diff = @()
if ($Mf.Computer -and $Mf.Computer -ne $env:COMPUTERNAME) { $diff += "PC name $env:COMPUTERNAME (backup: $($Mf.Computer))" }
if ($Mf.NvidiaGpu -and $thisGpu -and $thisGpu -ne $Mf.NvidiaGpu) { $diff += "GPU $thisGpu (backup: $($Mf.NvidiaGpu))" }
if ($diff.Count) {
    Add-Result 'INFO' 'Preflight' "Different PC: $($diff -join '; ')"
    Add-Result 'INFO' 'Preflight' 'Will install the newest NVIDIA driver for THIS card, set the monitor to its best refresh rate, and apply the same settings'
} else { Add-Result 'OK' 'Preflight' 'Same PC as the backup' }

# Running again on a PC that is already set up (a re-check): keep the icons + Start button already picked here
$keepLooks = $false
try { $cj = 'C:\Tools\GhostIcons\choices.json'; if (Test-Path $cj) { $keepLooks = [bool]((Get-Content $cj -Raw | ConvertFrom-Json).PSObject.Properties | Where-Object { $_.Name -notlike '_*' -and $_.Value -ne 'original' }) } } catch {}
$orbHere = (Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap
if ($orbHere -and (Test-Path -LiteralPath $orbHere) -and $orbHere -notlike '*\Backup*') { $keepLooks = $true }
if ($keepLooks -and -not $DryRun) { Add-Result 'OK' 'Preflight' 'Already set up here: your app icons + Start button are kept (change them with GHOST SETUP > 7)' }

# Web browser: the user picks which one(s) to install
$BrowserList = [ordered]@{
    'Brave'   = @{ Id = 'Brave.Brave';     Name = 'Brave';          Match = '^Brave$';           Url = 'https://brave.com/download/';         Sync = 'Turn on Brave Sync to get your bookmarks/passwords back' }
    'Chrome'  = @{ Id = 'Google.Chrome';   Name = 'Google Chrome';  Match = '^Google Chrome$';   Url = 'https://www.google.com/chrome/';      Sync = 'Sign in to Chrome to get your bookmarks/passwords back';  Direct = 'https://dl.google.com/chrome/install/latest/chrome_installer.exe'; DirectFile = 'ChromeSetup.exe'; DirectArgs = '/silent /install' }
    'Firefox' = @{ Id = 'Mozilla.Firefox'; Name = 'Firefox';        Match = '^Mozilla Firefox';  Url = 'https://www.mozilla.org/firefox/';    Sync = 'Sign in to your Firefox account to get your bookmarks/passwords back'; Direct = 'https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US'; DirectFile = 'FirefoxSetup.exe'; DirectArgs = '/S' }
    'OperaGX' = @{ Id = 'Opera.OperaGX';   Name = 'Opera GX';       Match = '^Opera GX';         Url = 'https://www.opera.com/gx';            Sync = 'Sign in to Opera GX to get your bookmarks/passwords back' }
    'Edge'    = @{ Id = 'Microsoft.Edge';  Name = 'Microsoft Edge'; Match = '^Microsoft Edge$';  Url = 'https://www.microsoft.com/edge';      Sync = 'Sign in to Edge to get your bookmarks/passwords back' }
}
$fromBackup = @('Edge')   # default: Edge - comes with Windows, nothing extra installed (the backup PC's browser is personal)
function Resolve-Browsers([string]$Text) {
    if ($Text -match '^\s*(none|0)\s*$') { return ,@() }
    $whole = @($BrowserList.Keys) | Where-Object { $_ -ieq ($Text -replace '[\s-]', '') -or $BrowserList[$_].Name -ieq $Text.Trim() }
    if ($whole) { return ,@($whole) }
    $out = @()
    foreach ($w in ($Text -split '[,; ]+' | Where-Object { $_ })) {
        $k = @($BrowserList.Keys) | Where-Object { $_ -ieq ($w -replace '[\s-]', '') -or $BrowserList[$_].Name -ieq $w }
        if (-not $k) { return $null }
        if ($out -notcontains $k) { $out += $k }
    }
    return ,$out
}
$ChosenBrowsers = $null
if ($Browser) {
    $ChosenBrowsers = Resolve-Browsers $Browser
    if ($null -eq $ChosenBrowsers) { Add-Result 'WARN' 'Browser' "Unknown browser '$Browser' - using $($fromBackup -join ', ')"; $ChosenBrowsers = $fromBackup }
} elseif ($Yes) {
    $ChosenBrowsers = $fromBackup
} else {
    $keys = @($BrowserList.Keys)
    Write-Host ''
    Write-Host '    Which web browser do you want?' -ForegroundColor Cyan
    for ($i = 0; $i -lt $keys.Count; $i++) {
        $b = $BrowserList[$keys[$i]]
        $tag = @()
        if ($keys[$i] -eq 'Edge') { $tag += 'comes with Windows' }
        if (Get-InstalledApp $b.Match) { $tag += 'already installed' }
        $tagText = if ($tag.Count) { "   ($($tag -join ', '))" } else { '' }
        Write-Host ("      [{0}] {1}{2}" -f ($i + 1), $b.Name, $tagText)
    }
    Write-Host '      [0] None - I will sort out a browser myself'
    $defNums = ($fromBackup | ForEach-Object { [array]::IndexOf($keys, $_) + 1 }) -join ','
    while ($null -eq $ChosenBrowsers) {
        $a = Read-Host "    Type a number, or several like 1,2  (just press Enter for $defNums)"
        if (-not $a.Trim()) { $ChosenBrowsers = $fromBackup; break }
        if ($a.Trim() -eq '0') { $ChosenBrowsers = @(); break }
        $nums = @($a -split '[,; ]+' | Where-Object { $_ })
        if (@($nums | Where-Object { $_ -notmatch '^\d+$' -or [int]$_ -lt 1 -or [int]$_ -gt $keys.Count }).Count) { Write-Host '    Not one of the numbers above - try again' -ForegroundColor Yellow; continue }
        $ChosenBrowsers = @($nums | ForEach-Object { $keys[[int]$_ - 1] } | Select-Object -Unique)
    }
}
$ChosenBrowsers = @($ChosenBrowsers)
if ($ChosenBrowsers.Count) { Add-Result 'OK' 'Browser' "Browser: $(($ChosenBrowsers | ForEach-Object { $BrowserList[$_].Name }) -join ', ')" }
else { Add-Result 'INFO' 'Browser' 'No browser chosen - none will be installed' }

# Proton VPN (free, no data limit) - optional: asked here so the restore does not stop for it later
$VpnApp = @{ Id = 'Proton.ProtonVPN'; Name = 'Proton VPN (free VPN)'; Match = '^Proton VPN'; Url = 'https://protonvpn.com/download' }
$vpnBackup = [bool]$Mf.ProtonVpn
if ($Vpn) { $WantVpn = $Vpn -match '^(y|yes|1|true)$' }
elseif ($Yes) { $WantVpn = $vpnBackup }
else {
    $vpnHave = Get-InstalledApp $VpnApp.Match
    Write-Host ''
    Write-Host '    Install Proton VPN? Free VPN, no data limit, made by Proton (Switzerland).' -ForegroundColor Cyan
    Write-Host "      You sign in or make a free account in the app yourself.$(if ($vpnHave) { '  (already installed)' } elseif ($vpnBackup) { '  (on your backed-up PC)' })" -ForegroundColor DarkGray
    $def = if ($vpnBackup) { 'Y' } else { 'N' }
    $a = Read-Host "    Y = install, N = skip  (just press Enter for $def)"
    if (-not $a.Trim()) { $a = $def }
    $WantVpn = $a.Trim() -match '^(y|yes)$'
}
if ($WantVpn) { Add-Result 'OK' 'VPN' 'Proton VPN will be installed' } else { Add-Result 'INFO' 'VPN' 'Proton VPN not chosen - skipped' }

# Xbox Accessories (set up Xbox controllers / headsets) - always asked, Enter = Yes
if ($Xbox) { $WantXboxAcc = $Xbox -match '^(y|yes|1|true)$' }
elseif ($DryRun) { $WantXboxAcc = $true }
else {
    Write-Host ''
    Write-Host '    Install the Xbox Accessories app? (for Xbox controllers and headsets)' -ForegroundColor Cyan
    $a = Read-Host '    Y = yes, N = no  (just press Enter for Y)'
    $WantXboxAcc = -not ($a.Trim() -match '^(n|no)$')
}
if ($WantXboxAcc) { Add-Result 'OK' 'Apps' 'Xbox Accessories will be installed' } else { Add-Result 'INFO' 'Apps' 'Xbox Accessories not chosen - skipped' }

# Other game apps (Steam, Battle.net and Xbox always come) - pick any, Enter = none
$GameList = [ordered]@{
    Epic     = @{ Id = 'EpicGames.EpicGamesLauncher'; Name = 'Epic Games Launcher';     Match = '^Epic Games Launcher$';     Url = 'https://store.epicgames.com/download'; Direct = 'https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncherInstaller.msi'; DirectFile = 'EpicGamesLauncherInstaller.msi'; DirectArgs = '/qn /norestart' }
    EA       = @{ Id = 'ElectronicArts.EADesktop';    Name = 'EA app';                  Match = '^EA app$';                  Url = 'https://www.ea.com/ea-app'; Direct = 'https://origin-a.akamaihd.net/EA-Desktop-Client-Download/installer-releases/EAappInstaller.exe'; DirectFile = 'EAappInstaller.exe'; DirectArgs = '/quiet /norestart' }
    Ubisoft  = @{ Id = 'Ubisoft.Connect';             Name = 'Ubisoft Connect';         Match = '^Ubisoft Connect';          Url = 'https://ubisoftconnect.com/'; Direct = 'https://static3.cdn.ubi.com/orbit/launcher_installer/UbisoftConnectInstaller.exe'; DirectFile = 'UbisoftConnectInstaller.exe'; DirectArgs = '/S' }
    Rockstar = @{ Id = 'RockstarGames.Launcher';      Name = 'Rockstar Games Launcher'; Match = '^Rockstar Games Launcher';  Url = 'https://www.rockstargames.com/downloads'; Direct = 'https://gamedownloads.rockstargames.com/public/installer/Rockstar-Games-Launcher.exe'; DirectFile = 'Rockstar-Games-Launcher.exe'; DirectArgs = '/s' }
}
$gKeys = @($GameList.Keys)
$ChosenGames = $null
if ($GameApps) {
    if ($GameApps -match '^(none|n|0)$') { $ChosenGames = @() }
    else { $ChosenGames = @($GameApps -split '[,; ]+' | ForEach-Object { if ($_ -match '^\d+$' -and [int]$_ -ge 1 -and [int]$_ -le $gKeys.Count) { $gKeys[[int]$_ - 1] } elseif ($GameList.Contains($_)) { $_ } } | Select-Object -Unique) }
} elseif ($DryRun) { $ChosenGames = $gKeys }
elseif ($Yes) { $ChosenGames = @($gKeys | Where-Object { Get-InstalledApp $GameList[$_].Match }) }
else {
    Write-Host ''
    Write-Host '    Any other game apps? (Steam, Battle.net and the Xbox app are always installed)' -ForegroundColor Cyan
    for ($i = 0; $i -lt $gKeys.Count; $i++) {
        $g = $GameList[$gKeys[$i]]
        Write-Host ("      [{0}] {1}{2}" -f ($i + 1), $g.Name, $(if (Get-InstalledApp $g.Match) { '   (already installed)' } else { '' }))
    }
    while ($null -eq $ChosenGames) {
        $a = Read-Host '    Type a number, or several like 1,2  (just press Enter for none)'
        if (-not $a.Trim() -or $a.Trim() -eq '0') { $ChosenGames = @(); break }
        $nums = @($a -split '[,; ]+' | Where-Object { $_ })
        if (@($nums | Where-Object { $_ -notmatch '^\d+$' -or [int]$_ -lt 1 -or [int]$_ -gt $gKeys.Count }).Count) { Write-Host '    Not one of the numbers above - try again' -ForegroundColor Yellow; continue }
        $ChosenGames = @($nums | ForEach-Object { $gKeys[[int]$_ - 1] } | Select-Object -Unique)
    }
}
$ChosenGames = @($ChosenGames)
if ($ChosenGames.Count) { Add-Result 'OK' 'Apps' "Game apps: $(($ChosenGames | ForEach-Object { $GameList[$_].Name }) -join ', ')" }
else { Add-Result 'INFO' 'Apps' 'No extra game apps chosen (Steam, Battle.net, Xbox only)' }

# OpenCode (free AI coding helper) with the free DeepSeek model at max effort - always asked, Enter = No
if ($OpenCode) { $WantOpenCode = $OpenCode -match '^(y|yes|1|true)$' }
elseif ($DryRun) { $WantOpenCode = $true }
else {
    Write-Host ''
    Write-Host '    Install OpenCode? (free AI helper - uses the free DeepSeek model, no account needed)' -ForegroundColor Cyan
    $a = Read-Host '    Y = yes, N = no  (just press Enter for N)'
    $WantOpenCode = $a.Trim() -match '^(y|yes)$'
}
if ($WantOpenCode) { Add-Result 'OK' 'Apps' 'OpenCode will be installed (free DeepSeek, max effort)' } else { Add-Result 'INFO' 'Apps' 'OpenCode not chosen - skipped' }

# Microsoft Store - some Ghost Spectre editions leave it out; asked only if it is missing, Enter = No
$haveStore = [bool](Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue)
if ($haveStore) { $WantStore = $false; Add-Result 'OK' 'Apps' 'Microsoft Store - already on this PC' }
else {
    if ($Store) { $WantStore = $Store -match '^(y|yes|1|true)$' }
    elseif ($DryRun) { $WantStore = $true }
    elseif ($Yes) { $WantStore = $false }
    else {
        Write-Host ''
        Write-Host '    Install the Microsoft Store? (this Windows has none - only needed for Store apps)' -ForegroundColor Cyan
        $a = Read-Host '    Y = yes, N = no  (just press Enter for N)'
        $WantStore = $a.Trim() -match '^(y|yes)$'
    }
    if ($WantStore) { Add-Result 'OK' 'Apps' 'Microsoft Store will be installed' } else { Add-Result 'INFO' 'Apps' 'Microsoft Store not chosen - skipped' }
}

# One question instead of one per step: Enter = do everything by itself
if (-not $script:YesAll -and -not $DryRun) {
    Write-Host ''
    Write-Host '    READY. GHOST SETUP now sets up this PC by itself (about 20-40 minutes).' -ForegroundColor Green
    Write-Host '      Downloads can sit still for a few minutes - that is normal, it is not frozen.' -ForegroundColor DarkGray
    Write-Host '      Press Enter to do everything (best), or N to choose each step yourself.' -ForegroundColor DarkGray
    $a = Read-Host '    Enter = do everything, N = choose each step'
    if (-not ($a.Trim() -match '^(n|no)$')) { $script:YesAll = $true; Write-Host '    Doing everything - you can leave the PC now.' -ForegroundColor Green }
    else { Write-Host '    OK - before each step: Enter = do it, N = skip it, A = do the rest without asking.' -ForegroundColor Cyan }
}

# ---------------------------------------------------------------- 02
if (Enter-GhostStep 2 'Apps (winget -> offline installer -> manual link)') {
$apps = @(
    @{ Id = 'Microsoft.VCRedist.2015+.x64';       Name = 'Visual C++ runtime (x64)'; Match = 'Visual C\+\+ (v14|2015-20\d\d) Redistributable \(x64\)'; Url = 'https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist'; Direct = 'https://aka.ms/vs/17/release/vc_redist.x64.exe'; DirectFile = 'vc_redist.x64.exe'; DirectArgs = '/install /quiet /norestart' },
    @{ Id = 'Microsoft.VCRedist.2015+.x86';       Name = 'Visual C++ runtime (x86)'; Match = 'Visual C\+\+ (v14|2015-20\d\d) Redistributable \(x86\)'; Url = 'https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist'; Direct = 'https://aka.ms/vs/17/release/vc_redist.x86.exe'; DirectFile = 'vc_redist.x86.exe'; DirectArgs = '/install /quiet /norestart' },
    @{ Id = 'Microsoft.DotNet.DesktopRuntime.9';  Name = '.NET Desktop Runtime 9';   Match = 'Windows Desktop Runtime - 9\.';                         Url = 'https://dotnet.microsoft.com/download/dotnet/9.0'; Direct = 'https://aka.ms/dotnet/9.0/windowsdesktop-runtime-win-x64.exe'; DirectFile = 'windowsdesktop-runtime-win-x64.exe'; DirectArgs = '/install /quiet /norestart' },
    @{ Id = '7zip.7zip';                          Name = '7-Zip';                    Match = '^7-Zip';                                                Url = 'https://www.7-zip.org/' },
    @{ Id = 'Microsoft.EdgeWebView2Runtime';      Name = 'WebView2 runtime (Xbox app sign-in)'; Match = '^Microsoft Edge WebView2 Runtime';                  Url = 'https://developer.microsoft.com/microsoft-edge/webview2/'; Direct = 'https://go.microsoft.com/fwlink/p/?LinkId=2124703'; DirectFile = 'MicrosoftEdgeWebview2Setup.exe'; DirectArgs = '/silent /install' },
    @{ Id = 'Valve.Steam';                        Name = 'Steam';                    Match = '^Steam$';                                               Url = 'https://store.steampowered.com/about/'; Direct = 'https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe'; DirectFile = 'SteamSetup.exe'; DirectArgs = '/S' },
    @{ Id = 'Blizzard.BattleNet';                 Name = 'Battle.net';               Match = '^Battle\.net$';                                         Url = 'https://download.battle.net/'; Direct = 'https://downloader.battle.net/download/getInstallerForGame?os=win&gameProgram=BATTLENET_APP&version=Live'; DirectFile = 'Battle.net-Setup.exe'; DirectArgs = '--lang=enUS --installpath="C:\Program Files (x86)\Battle.net"' },
    @{ Id = 'Discord.Discord';                    Name = 'Discord';                  Match = '^Discord$';                                             Url = 'https://discord.com/download'; Direct = 'https://discord.com/api/downloads/distributions/app/installers/latest?channel=stable&platform=win&arch=x64'; DirectFile = 'DiscordSetup.exe'; DirectArgs = '-s' },
    @{ Id = 'ShareX.ShareX';                      Name = 'ShareX';                   Match = '^ShareX';                                               Url = 'https://getsharex.com/' },
    @{ Id = 'CPUID.CPU-Z';                        Name = 'CPU-Z';                    Match = '^CPUID CPU-Z';                                          Url = 'https://www.cpuid.com/softwares/cpu-z.html' },
    @{ Id = 'Guru3D.Afterburner';                 Name = 'MSI Afterburner';          Match = '^MSI Afterburner';                                      Url = 'https://www.msi.com/Landing/afterburner/graphics-cards' },
    @{ Id = 'StartIsBack.StartAllBack';           Name = 'StartAllBack';             Match = '^StartAllBack$';                                        Url = 'https://www.startallback.com/' },
    @{ Id = 'Nvidia.PhysX';                       Name = 'NVIDIA PhysX';             Match = '^NVIDIA PhysX';                                         Url = 'https://www.nvidia.com/drivers/' }
)
foreach ($k in $ChosenBrowsers) { $apps += $BrowserList[$k] }   # the browser(s) picked in step 1
foreach ($k in $ChosenGames) { $apps += $GameList[$k] }      # extra game apps picked at the start
if ($WantVpn) { $apps += $VpnApp }                               # Proton VPN, if picked in step 1
if ($SkipApps) { Add-Result 'SKIP' 'Apps' 'Skipped (-SkipApps)' }
else {
    foreach ($app in $apps) {
        $have = Get-InstalledApp $app.Match
        if ($have) { Add-Result 'OK' 'Apps' "$($app.Name) - already installed ($($have.DisplayVersion))"; continue }
        if (-not (Test-Live 'Apps' "install $($app.Name)")) { continue }
        $done = $false
        # Attempt 1: winget
        if ($Winget -and $online) {
            Write-Host "             installing $($app.Name) with winget..." -ForegroundColor DarkGray
            & $Winget install --id $app.Id --exact --silent --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
            $wgCode = $LASTEXITCODE
            # Some installers (Discord, launchers) keep finishing in the background after winget returns: wait for them
            $t0 = Get-Date
            while (-not (Get-InstalledApp $app.Match) -and ((Get-Date) - $t0).TotalSeconds -lt 120) { Start-Sleep -Seconds 5 }
            if (Get-InstalledApp $app.Match) { $done = $true; Add-Result 'OK' 'Apps' "$($app.Name) - installed with winget + verified" }
            else { Add-Result 'INFO' 'Apps' "$($app.Name) - winget did not finish (code $wgCode), trying the maker's installer" }
        }
        # Attempt 2: download straight from the maker
        if (-not $done -and $app.Direct -and $online) {
            $inst = Get-Download $app.Direct $app.DirectFile 1
            if ($inst) {
                try {
                    # never install on top of a copy that is still starting up (Discord breaks if you do)
                    $exeName = [IO.Path]::GetFileNameWithoutExtension($app.DirectFile) -replace 'Setup$', ''
                    Get-Process -Name $exeName, 'Update' -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "*\$exeName\*" -or $_.ProcessName -eq $exeName } | Stop-Process -Force -ErrorAction SilentlyContinue
                    # wait for the installer itself only (not the app it opens afterwards), max 10 min
                    $ip = if ($inst -match '\.msi$') { Start-Process msiexec.exe -ArgumentList "/i `"$inst`" $($app.DirectArgs)" -PassThru } else { Start-Process -FilePath $inst -ArgumentList $app.DirectArgs -PassThru }
                    [void]$ip.WaitForExit(600000)
                    $t0 = Get-Date
                    while (-not (Get-InstalledApp $app.Match) -and ((Get-Date) - $t0).TotalSeconds -lt 120) { Start-Sleep -Seconds 5 }
                    if (Get-InstalledApp $app.Match) { $done = $true; Add-Result 'OK' 'Apps' "$($app.Name) - downloaded from the maker + installed + verified" }
                } catch { Add-Result 'WARN' 'Apps' "$($app.Name) - installer failed: $($_.Exception.Message)" }
            }
        }
        # Attempt 3: winget's own copy of the maker's installer (a different route than winget install), run by us
        if (-not $done -and $Winget -and $online) {
            $wd = Join-Path $Installers ('wg-' + ($app.Id -replace '[^\w.]', '_'))
            Write-Host "             trying another way for $($app.Name)..." -ForegroundColor DarkGray
            & $Winget download --id $app.Id --exact --source winget -d $wd --skip-dependencies --accept-package-agreements --accept-source-agreements --disable-interactivity 2>$null | Out-Null
            $wInst = Get-ChildItem $wd -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(exe|msi)$' } | Select-Object -First 1
            $wYaml = Get-ChildItem $wd -Filter *.yaml -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($wInst -and (Get-AuthenticodeSignature $wInst.FullName).Status -eq 'Valid') {
                $y = if ($wYaml) { Get-Content $wYaml.FullName -Raw } else { '' }
                $type = [regex]::Match($y, 'InstallerType:\s*(\S+)').Groups[1].Value
                $sw = [regex]::Match($y, '(?m)^\s*Silent:\s*(.+)$').Groups[1].Value.Trim().Trim("'").Trim('"')
                if (-not $sw) { $sw = switch -Regex ($type) { 'nullsoft' { '/S' } 'inno' { '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-' } 'burn' { '/quiet /norestart' } 'msi|wix' { '/qn /norestart' } default { '/S' } } }
                try {
                    $ip = if ($wInst.Extension -eq '.msi') { Start-Process msiexec.exe -ArgumentList "/i `"$($wInst.FullName)`" $sw" -PassThru } else { Start-Process $wInst.FullName -ArgumentList $sw -PassThru }
                    [void]$ip.WaitForExit(600000)
                    $t0 = Get-Date
                    while (-not (Get-InstalledApp $app.Match) -and ((Get-Date) - $t0).TotalSeconds -lt 120) { Start-Sleep -Seconds 5 }
                    if (Get-InstalledApp $app.Match) { $done = $true; Add-Result 'OK' 'Apps' "$($app.Name) - installed another way (maker's installer via winget) + verified" }
                } catch {}
            }
        }
        # Attempt 4: one more go with winget after a short wait (internet blips, a busy installer)
        if (-not $done -and $Winget -and $online) {
            Start-Sleep -Seconds 15
            & $Winget install --id $app.Id --exact --silent --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity --force | Out-Null
            $t0 = Get-Date
            while (-not (Get-InstalledApp $app.Match) -and ((Get-Date) - $t0).TotalSeconds -lt 90) { Start-Sleep -Seconds 5 }
            if (Get-InstalledApp $app.Match) { $done = $true; Add-Result 'OK' 'Apps' "$($app.Name) - installed on the second try + verified" }
        }
        # Last: manual (the to-do list has the official link)
        if (-not $done) {
            Add-Result 'FAIL' 'Apps' "$($app.Name) - could not install automatically"
            Add-Manual 'Apps' "Install $($app.Name) from $($app.Url) then run GHOST SETUP > Restore again"
        }
    }

    # Microsoft Store (if picked): Windows' own Store installer first, then winget, then the to-do list
    if ($WantStore -and -not (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue) -and (Test-Live 'Apps' 'install the Microsoft Store')) {
        Write-Host '             installing the Microsoft Store (can take a few minutes)...' -ForegroundColor DarkGray
        try { Start-Process wsreset.exe -ArgumentList '-i' -WindowStyle Hidden } catch {}
        $t0 = Get-Date
        while (-not (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue) -and ((Get-Date) - $t0).TotalSeconds -lt 300) { Start-Sleep -Seconds 10 }
        if (-not (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue) -and $Winget -and $online) {
            Write-Host '             trying another way for the Microsoft Store...' -ForegroundColor DarkGray
            & $Winget install --id 9WZDNCRFJBMP --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
        }
        if (Get-AppxPackage -Name 'Microsoft.WindowsStore' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Microsoft Store - installed + verified' }
        else { Add-Result 'WARN' 'Apps' 'Microsoft Store - not installed yet (Windows may still be adding it in the background)'; Add-Manual 'Apps' 'Microsoft Store: restart the PC, then run GHOST SETUP > 2 again and press Y at the Microsoft Store question' }
    }
    # Xbox app (for Call of Duty) - Microsoft Store package through winget
    if (Get-AppxPackage -Name 'Microsoft.GamingApp' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Xbox app - already installed' }
    elseif (Test-Live 'Apps' 'install the Xbox app') {
        if ($Winget -and $online) {
            Write-Host '             installing the Xbox app...' -ForegroundColor DarkGray
            & $Winget install --id 9MV0B5HZVK9Z --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
        }
        if (Get-AppxPackage -Name 'Microsoft.GamingApp' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Xbox app - installed + verified' }
        else { Add-Result 'FAIL' 'Apps' 'Xbox app - could not install automatically'; Add-Manual 'Apps' 'Install the Xbox app from https://www.xbox.com/apps/xbox-app-for-pc' }
    }
    # Gaming Services: the Xbox app needs it to install and run PC Game Pass / Call of Duty
    if (Get-AppxPackage -Name 'Microsoft.GamingServices' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Gaming Services (for Xbox games) - already installed' }
    elseif (Test-Live 'Apps' 'install Gaming Services') {
        if ($Winget -and $online) {
            Write-Host '             installing Gaming Services...' -ForegroundColor DarkGray
            & $Winget install --id 9MWPM2CQNLHN --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
        }
        if (Get-AppxPackage -Name 'Microsoft.GamingServices' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Gaming Services - installed + verified' }
        else { Add-Result 'FAIL' 'Apps' 'Gaming Services - could not install automatically'; Add-Manual 'Apps' 'Open the Xbox app > Settings > General > fix Gaming Services, or run the Xbox Fix shortcut' }
    }
    # OCCT (stability / stress test, free Personal edition): official download, signed by OCBASE,
    # one program file - goes in C:\Program Files\OCCT with a desktop + Start menu shortcut
    $occtDir = Join-Path $env:ProgramFiles 'OCCT'; $occtExe = Join-Path $occtDir 'OCCT.exe'
    if (Test-Path $occtExe) { Add-Result 'OK' 'Apps' 'OCCT - already there' }
    elseif (Test-Live 'Apps' 'download OCCT (stress test) + desktop shortcut') {
        $dl = if ($online) { Get-Download 'https://www.ocbase.com/download/edition:Personal/os:Windows' 'OCCT.exe' 50 } else { $null }
        $sig = if ($dl) { Get-AuthenticodeSignature $dl } else { $null }
        if ($sig -and $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'OCBASE') {
            New-Item -ItemType Directory -Force $occtDir | Out-Null
            Copy-Item $dl $occtExe -Force
            Add-Result 'OK' 'Apps' 'OCCT - downloaded (signed by OCBASE) + verified'
        } else {
            Add-Result 'FAIL' 'Apps' 'OCCT - could not download it'
            Add-Manual 'Apps' 'Download OCCT from https://www.ocbase.com/download'
        }
    }
    if ((Test-Path $occtExe) -and (Test-Live 'Apps' 'OCCT desktop + Start menu shortcut')) {
        $sh = New-Object -ComObject WScript.Shell
        foreach ($lnkPath in "$env:PUBLIC\Desktop\OCCT.lnk", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\OCCT.lnk") {
            $lnk = $sh.CreateShortcut($lnkPath); $lnk.TargetPath = $occtExe; $lnk.WorkingDirectory = $occtDir; $lnk.Description = 'OCCT - stability test'; $lnk.Save()
        }
        if (Test-Path "$env:PUBLIC\Desktop\OCCT.lnk") { Add-Result 'OK' 'Apps' 'OCCT shortcut on the desktop' }
    }
    # OpenCode (only if picked at the start): official installer from opencode.ai (signed by Anomaly Innovations),
    # then its settings: the free DeepSeek model (no account, no key) at max effort
    if ($WantOpenCode) {
        $ocExe = @("$env:LOCALAPPDATA\Programs\ai.opencode.desktop\OpenCode.exe", "$env:ProgramFiles\OpenCode\OpenCode.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($ocExe) { Add-Result 'OK' 'Apps' 'OpenCode - already installed' }
        elseif (Test-Live 'Apps' 'download + install OpenCode') {
            $dl = if ($online) { Get-Download 'https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-win-x64.exe' 'OpenCode-Setup.exe' 50 } else { $null }
            $sig = if ($dl) { Get-AuthenticodeSignature $dl } else { $null }
            if ($sig -and $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'Anomaly Innovations') {
                Write-Host '             installing OpenCode...' -ForegroundColor DarkGray
                Start-Process -FilePath $dl -ArgumentList '/S' -Wait
                $ocExe = @("$env:LOCALAPPDATA\Programs\ai.opencode.desktop\OpenCode.exe", "$env:ProgramFiles\OpenCode\OpenCode.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
            }
            if ($ocExe) { Add-Result 'OK' 'Apps' 'OpenCode - installed + verified' }
            else { Add-Result 'FAIL' 'Apps' 'OpenCode - could not install automatically'; Add-Manual 'Apps' 'Download OpenCode from https://opencode.ai/download' }
        }
        if (Test-Live 'Apps' 'OpenCode settings: free DeepSeek V4.1 Flash, max effort') {
            $ocDir = Join-Path $env:USERPROFILE '.config\opencode'; $ocCfg = Join-Path $ocDir 'opencode.json'
            $cfgHas = (Test-Path $ocCfg) -and ((Get-Content $ocCfg -Raw) -match '"model"\s*:')
            if ($cfgHas -and (Get-Content $ocCfg -Raw) -notmatch 'deepseek-v4\.1-flash-free') { Add-Result 'OK' 'Apps' 'OpenCode settings - you already picked your own model, left as is' }
            else {
                New-Item -ItemType Directory -Force $ocDir | Out-Null
                $json = '{' + "`n" + '  "$schema": "https://opencode.ai/config.json",' + "`n" + '  "model": { "providerID": "opencode", "model": "deepseek-v4.1-flash-free", "variant": "max" }' + "`n" + '}' + "`n"
                [IO.File]::WriteAllText($ocCfg, $json, (New-Object Text.UTF8Encoding $false))
                Add-Result 'OK' 'Apps' 'OpenCode set to the free DeepSeek V4.1 Flash model, max effort'
            }
        }
        # the copy-paste PC tune-up prompt for OpenCode, on the desktop
        $tuneSrc = Join-Path $PSScriptRoot 'Extras\PC Tune-Up prompt for OpenCode.txt'
        if ((Test-Path $tuneSrc) -and (Test-Live 'Apps' 'desktop file: PC Tune-Up prompt for OpenCode')) {
            Copy-Item $tuneSrc (Join-Path ([Environment]::GetFolderPath('Desktop')) 'PC Tune-Up prompt for OpenCode.txt') -Force
            Add-Result 'OK' 'Apps' 'Desktop: "PC Tune-Up prompt for OpenCode.txt" (copy it into OpenCode)'
        }
    }
    # Xbox Accessories (only if picked at the start)
    if ($WantXboxAcc) {
        if (Get-AppxPackage -Name 'Microsoft.XboxDevices' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Xbox Accessories - already installed' }
        elseif (Test-Live 'Apps' 'install Xbox Accessories') {
            if ($Winget -and $online) {
                Write-Host '             installing Xbox Accessories...' -ForegroundColor DarkGray
                & $Winget install --id 9NBLGGH30XJ3 --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
            }
            if (Get-AppxPackage -Name 'Microsoft.XboxDevices' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Apps' 'Xbox Accessories - installed + verified' }
            else { Add-Result 'FAIL' 'Apps' 'Xbox Accessories - could not install automatically'; Add-Manual 'Apps' 'Install "Xbox Accessories" from the Microsoft Store' }
        }
    }

    # Vencord: newest installer from Vencord's GitHub, patched straight into Discord (no clicking)
    $discordRoot = Join-Path $env:LOCALAPPDATA 'Discord'
    function Test-Vencord { [bool](Get-ChildItem $discordRoot -Directory -Filter 'app-*' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1 | Where-Object { Test-Path (Join-Path $_.FullName 'resources\_app.asar') }) }
    if (-not (Get-InstalledApp '^Discord$')) { Add-Result 'SKIP' 'Vencord' 'Discord not installed - Vencord not added' }
    elseif (Test-Vencord) { Add-Result 'OK' 'Vencord' 'Vencord already installed in Discord' }
    elseif ($online -and (Test-Live 'Vencord' 'install Vencord into Discord')) {
        $vcCli = Get-Download 'https://github.com/Vencord/Installer/releases/latest/download/VencordInstallerCli.exe' 'VencordInstallerCli.exe' 3 -AllowUnsigned
        if ($vcCli) {
            Get-Process Discord -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 3
            $vcLog = Join-Path $Installers 'vencord.log'
            $p = Start-Process -FilePath $vcCli -ArgumentList '-install', '-branch', 'stable' -NoNewWindow -PassThru -RedirectStandardOutput $vcLog -RedirectStandardError "$vcLog.err"
            if (-not $p.WaitForExit(180000)) { $p | Stop-Process -Force -ErrorAction SilentlyContinue }
            if (Test-Vencord) { Add-Result 'OK' 'Vencord' 'Vencord installed into Discord + verified (open Discord > Settings > Vencord)' }
            else {
                $why = ((Get-Content $vcLog, "$vcLog.err" -ErrorAction SilentlyContinue) | Select-Object -Last 3) -join ' '
                Add-Result 'FAIL' 'Vencord' "Vencord did not install: $why"
                Add-Manual 'Vencord' 'Download VencordInstaller.exe from https://vencord.dev/download, run it, click Install'
            }
        }
    }
}
} # end step 2

# ---------------------------------------------------------------- 03
if (Enter-GhostStep 3 'NVIDIA driver (latest for this card)') {
# Asks NVIDIA for the newest Game Ready (WHQL, DCH) driver for the card in THIS PC
function Get-LatestNvidiaDriver([string]$GpuName) {
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $want = ($GpuName -replace '^NVIDIA\s+', '').Trim()
    $x = [xml](Invoke-WebRequest 'https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=3' -UseBasicParsing -TimeoutSec 30).Content
    $prod = $x.LookupValueSearch.LookupValues.LookupValue | Where-Object { ($_.Name -replace '^NVIDIA\s+', '').Trim() -eq $want } | Select-Object -First 1
    if (-not $prod) { throw "NVIDIA has no driver listing named '$want'" }
    $u = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=$($prod.ParentID)&pfid=$($prod.Value)&osID=57&languageCode=1033&isWHQL=1&dch=1&upCRD=0&sort1=0&numberOfResults=1"
    $r = Invoke-RestMethod $u -TimeoutSec 30
    if ($r.Success -ne 1 -or -not $r.IDS) { throw 'NVIDIA driver lookup returned nothing' }
    $d = $r.IDS[0].downloadInfo
    return [pscustomobject]@{ Version = [decimal]$d.Version; Url = $d.DownloadURL; Date = $d.ReleaseDateTime }
}
function Install-NvidiaDriver([string]$Exe, [decimal]$Version) {
    $sig = Get-AuthenticodeSignature $Exe
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'NVIDIA Corporation') {
        Add-Result 'FAIL' 'NVIDIA' "Driver installer signature is $($sig.Status) - not running it"; return $false
    }
    Add-Result 'OK' 'NVIDIA' 'Driver installer signature valid (NVIDIA Corporation)'
    # Attempt 1: silent install (extract with 7-Zip, run setup -s)
    $sevenZip = "$env:ProgramFiles\7-Zip\7z.exe"
    if (Test-Path $sevenZip) {
        $nvTmp = Join-Path $env:TEMP 'ghost-nvdriver'
        if (Test-Path $nvTmp) { Remove-Item $nvTmp -Recurse -Force }
        Write-Host '             extracting driver (1-2 min)...' -ForegroundColor DarkGray
        & $sevenZip x $Exe "-o$nvTmp" -y | Out-Null
        $setupExe = Join-Path $nvTmp 'setup.exe'
        if (Test-Path $setupExe) {
            Write-Host '             installing driver silently - screen may flicker (2-5 min)...' -ForegroundColor DarkGray
            $sp = Start-Process -FilePath $setupExe -ArgumentList '-s', '-noreboot', '-noeula', '-nofinish' -PassThru
            if (-not $sp.WaitForExit(1200000)) { Add-Result 'WARN' 'NVIDIA' 'Driver setup still busy after 20 min - stopped waiting'; $sp | Stop-Process -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Seconds 5
        }
    }
    # The driver can take a little while to show its new version after setup returns
    $t0 = Get-Date
    while ((ConvertTo-NvVersion (Get-NvidiaDriverWmi)) -ne $Version -and ((Get-Date) - $t0).TotalSeconds -lt 60) { Start-Sleep -Seconds 5 }
    # (no installer windows: GHOST SETUP never stops to wait for clicks - a failure goes on the to-do list instead)
    return ((ConvertTo-NvVersion (Get-NvidiaDriverWmi)) -eq $Version)
}

if ($nvHardware.Count -eq 0) { Add-Result 'SKIP' 'NVIDIA' 'No NVIDIA card - skipping driver' }
else {
    $gpuName = (Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like '*NVIDIA*' } | Select-Object -First 1).Name
    if (-not $gpuName -or $gpuName -like '*Basic Display*') { $gpuName = ($nvHardware | Select-Object -First 1).Name }
    $haveVer = ConvertTo-NvVersion (Get-NvidiaDriverWmi)
    Add-Result 'INFO' 'NVIDIA' ("Card: {0}   installed driver: {1}" -f $gpuName, $(if ($haveVer) { $haveVer } else { 'none' }))
    # 1) newest driver from NVIDIA   2) manual link
    $latest = $null
    if ($online) {
        try { $latest = Get-LatestNvidiaDriver $gpuName; Add-Result 'OK' 'NVIDIA' "Latest driver for $gpuName is $($latest.Version) ($($latest.Date))" }
        catch { Add-Result 'WARN' 'NVIDIA' "Could not get the latest driver from NVIDIA: $($_.Exception.Message)" }
    }
    $target = if ($latest) { $latest.Version } else { $null }
    if (-not $target) {
        Add-Result 'FAIL' 'NVIDIA' 'Could not look up the latest driver (no internet?)'
        Add-Manual 'NVIDIA' "Install the latest driver for $gpuName from https://www.nvidia.com/drivers/, reboot, run GHOST SETUP > Restore again"
    } elseif ($haveVer -and $haveVer -ge $target) {
        Add-Result 'OK' 'NVIDIA' "Driver $haveVer is already the latest"
    } elseif (Test-Live 'NVIDIA' "install driver $target") {
        Write-Host "             driver $target is about 1 GB - this takes a few minutes" -ForegroundColor DarkGray
        $exe = Get-Download $latest.Url (Split-Path $latest.Url -Leaf) 100
        if ($exe) { Add-Result 'OK' 'NVIDIA' "Downloaded $(Split-Path $exe -Leaf)" }
        if ($exe -and (Install-NvidiaDriver $exe $target)) {
            Add-Result 'OK' 'NVIDIA' "Driver $target installed + verified"; $script:NeedsReboot = $true
        } else {
            Add-Result 'FAIL' 'NVIDIA' "Driver $target not installed"
            Add-Manual 'NVIDIA' "Install the latest driver for $gpuName from https://www.nvidia.com/drivers/ (or the NVIDIA App > Drivers), reboot, run GHOST SETUP > Restore again"
        }
    }
}
} # end step 3

# ---------------------------------------------------------------- 04
if (Enter-GhostStep 4 'NVIDIA App') {
if ($nvHardware.Count -eq 0) { Add-Result 'SKIP' 'NVIDIA App' 'No NVIDIA card' }
elseif (Get-InstalledApp '^NVIDIA App') { Add-Result 'OK' 'NVIDIA App' "Already installed ($((Get-InstalledApp '^NVIDIA App').DisplayVersion))" }
else {
    # Newest NVIDIA App: read the download link from NVIDIA's own page
    $appUrl = $null
    if ($online) {
        $page = (curl.exe -sL --max-time 30 -A 'Mozilla/5.0' 'https://www.nvidia.com/en-us/software/nvidia-app/') -join "`n"
        $appUrl = [regex]::Matches($page, 'https://[^"''\s]*download\.nvidia\.com/nvapp/client/[^"''\s]*/x64/NVIDIA_app_v[^"''\s]*_x64\.exe') | ForEach-Object Value | Select-Object -First 1
    }
    $appInst = $null
    if ($appUrl -and -not $DryRun) {
        $appInst = Get-Download $appUrl (Split-Path $appUrl -Leaf) 20
        if ($appInst) {
            $sig = Get-AuthenticodeSignature $appInst
            if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'NVIDIA') { Add-Result 'FAIL' 'NVIDIA App' "Installer signature is $($sig.Status) - not running it"; $appInst = $null }
        }
    }
    if (-not $appUrl) { Add-Result 'FAIL' 'NVIDIA App' 'Could not find the download link'; Add-Manual 'NVIDIA App' 'Install from https://www.nvidia.com/software/nvidia-app/' }
    elseif ((Test-Live 'NVIDIA App' "install NVIDIA App ($(Split-Path $appUrl -Leaf))") -and $appInst) {
        Write-Host '             installing NVIDIA App silently (1-3 min)...' -ForegroundColor DarkGray
        $np = Start-Process -FilePath $appInst -ArgumentList '-s', '-noreboot', '-noeula', '-nofinish' -PassThru
        if (-not $np.WaitForExit(900000)) { $np | Stop-Process -Force -ErrorAction SilentlyContinue }
        $t0 = Get-Date
        while (-not (Get-InstalledApp '^NVIDIA App') -and ((Get-Date) - $t0).TotalSeconds -lt 60) { Start-Sleep -Seconds 5 }
        if (Get-InstalledApp '^NVIDIA App') { Add-Result 'OK' 'NVIDIA App' 'Installed + verified' }
        else { Add-Result 'FAIL' 'NVIDIA App' 'Not installed'; Add-Manual 'NVIDIA App' 'Install from https://www.nvidia.com/software/nvidia-app/ then run GHOST SETUP > Restore again' }
    }
}
# NVIDIA Control Panel (a Microsoft Store app with today's drivers - normally comes with the driver)
if ($nvHardware.Count -gt 0 -and (Get-NvidiaDriverWmi)) {
    if (Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'NVIDIA' 'NVIDIA Control Panel installed' }
    elseif (Test-Live 'NVIDIA' 'install NVIDIA Control Panel') {
        if ($Winget -and $online) {
            Write-Host '             installing NVIDIA Control Panel...' -ForegroundColor DarkGray
            & $Winget install --id 9NF8H0H7WMLT --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null
        }
        if (Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue) { Add-Result 'OK' 'NVIDIA' 'NVIDIA Control Panel - installed + verified' }
        else { Add-Result 'FAIL' 'NVIDIA' 'NVIDIA Control Panel - could not install'; Add-Manual 'NVIDIA' 'Install "NVIDIA Control Panel" from the Microsoft Store' }
    }
}
} # end step 4

# ---------------------------------------------------------------- 05
if (Enter-GhostStep 5 'NVIDIA settings (control panel + overlay)') {
# (general purpose: the driver's card-specific settings file is not copied - your 3D settings + vibrance are applied through the driver below, on any NVIDIA card)
$haveWmi = Get-NvidiaDriverWmi
# Apply 3D settings + digital vibrance straight through the driver (works on any driver version), then read back to verify
if ($haveWmi -and ($Mf.NvidiaUserSettings -or $Mf.NvidiaVibrance)) {
    try {
        Add-Type -Path (Join-Path $PSScriptRoot 'Tools\NvTool.cs') -ErrorAction Stop
        # Every number setting you changed, in every profile (global + per-game). Text settings (OpenGL GPU id) are hardware-specific and come from the DRS file.
        $want = @($Mf.NvidiaUserSettings | Where-Object { $_ -and $_.Type -eq 0 })
        if ($want.Count -gt 0) {
            $readLive = { $h = @{}; foreach ($l in [NvTool]::GetAllUserSettings()) { $p = $l -split '\|', 5; $h["$($p[0])|$($p[1])"] = $p[4] }; $h }
            $live = & $readLive
            $todo = @($want | Where-Object { $live["$($_.Profile)|$($_.Id)"] -ne "$($_.Value)" })
            if ($todo.Count -eq 0) { Add-Result 'OK' 'NVIDIA' "All $($want.Count) changed 3D/program settings already match (Power: Prefer max performance etc.)" }
            elseif (Test-Live 'NVIDIA' "apply $($todo.Count) 3D/program settings through the driver") {
                foreach ($grp in ($todo | Group-Object Profile)) {
                    $ids = [uint32[]]@($grp.Group | ForEach-Object { [Convert]::ToUInt32($_.Id, 16) })
                    $vals = [uint32[]]@($grp.Group | ForEach-Object { [uint32]$_.Value })
                    try { [NvTool]::SetProfile3D($grp.Name, $ids, $vals) } catch { Add-Result 'WARN' 'NVIDIA' "$($grp.Name): $($_.Exception.Message)" }
                }
                $live = & $readLive
                foreach ($t in $want) {
                    if ($live["$($t.Profile)|$($t.Id)"] -eq "$($t.Value)") { Add-Result 'OK' 'NVIDIA' "$($t.Profile) > $($t.Name) = $($t.Value) verified" }
                    else { Add-Result 'FAIL' 'NVIDIA' "$($t.Profile) > $($t.Name) did not stick"; Add-Manual 'NVIDIA' "NVIDIA Control Panel > Manage 3D settings > $($t.Profile) > $($t.Name)" }
                }
            }
        }
        foreach ($v in @($Mf.NvidiaVibrance | Where-Object { $_ })) {
            $allVib = @([NvTool]::GetVibrance())
            $cur = ($allVib | Where-Object { ($_ -split '\|')[0] -eq "$($v.Index)" } | Select-Object -First 1)
            # Different PC / monitor order: use the first screen on the NVIDIA card instead
            if (-not $cur -and $allVib.Count) { $cur = $allVib[0]; $v = [pscustomobject]@{ Index = [int](($cur -split '\|')[0]); Level = $v.Level } }
            if (-not $cur) { Add-Result 'INFO' 'NVIDIA' 'No monitor is plugged into the NVIDIA card - digital vibrance not set'; Add-Manual 'NVIDIA' "Plug the monitor into the graphics card (not the motherboard), then run GHOST SETUP > Restore again for digital vibrance $($v.Level)%"; continue }
            if ([int]($cur -split '\|')[2] -eq $v.Level) { Add-Result 'OK' 'NVIDIA' "Digital vibrance already $($v.Level)%"; continue }
            if (Test-Live 'NVIDIA' "set digital vibrance to $($v.Level)%") {
                [NvTool]::SetVibrance($v.Index, $v.Level)
                $cur = ([NvTool]::GetVibrance() | Where-Object { ($_ -split '\|')[0] -eq "$($v.Index)" } | Select-Object -First 1)
                if ([int]($cur -split '\|')[2] -eq $v.Level) { Add-Result 'OK' 'NVIDIA' "Digital vibrance = $($v.Level)% verified" }
                else { Add-Result 'FAIL' 'NVIDIA' 'Digital vibrance did not stick'; Add-Manual 'NVIDIA' "NVIDIA Control Panel > Adjust desktop colour settings > Digital vibrance $($v.Level)%" }
            }
        }
    } catch {
        Add-Result 'FAIL' 'NVIDIA' "Driver settings tool failed: $($_.Exception.Message)"
        Add-Manual 'NVIDIA' 'Set NVIDIA Control Panel by hand - see MANUAL-SETUP-GUIDE section NVIDIA'
    }
}
# Windows display mode: whatever monitor this is, use its native resolution at the HIGHEST refresh rate it offers
try {
    Add-Type -Path (Join-Path $PSScriptRoot 'Tools\DisplayMode.cs') -ErrorAction Stop
    $best = [DisplayMode]::Best() -split '\|'
    $w = [int]$best[0]; $h = [int]$best[1]; $hz = [int]$best[2]
    $cur = [DisplayMode]::Get() -split '\|'
    if ($w -eq 0) { Add-Result 'WARN' 'Display' 'Could not read the monitor modes' }
    elseif ([int]$cur[0] -eq $w -and [int]$cur[1] -eq $h -and [int]$cur[2] -eq $hz) { Add-Result 'OK' 'Display' "Already at the monitor's best: ${w}x${h} @ $hz Hz" }
    elseif (Test-Live 'Display' "set display to ${w}x${h} @ $hz Hz (monitor's highest)") {
        $r = [DisplayMode]::Set($w, $h, $hz)
        $cur = [DisplayMode]::Get() -split '\|'
        if ($r -eq 0 -and [int]$cur[2] -eq $hz) { Add-Result 'OK' 'Display' "Display set to ${w}x${h} @ $hz Hz (highest) + verified" }
        else { Add-Result 'FAIL' 'Display' "Display mode change failed (code $r)"; Add-Manual 'Display' "Settings > Display > Advanced display > choose the highest refresh rate ($hz Hz)" }
    }
    if ($Mf.DisplayMode -and $hz -gt 0 -and $hz -lt [int]$Mf.DisplayMode.Hz -and $w -eq [int]$Mf.DisplayMode.Width) {
        Add-Result 'WARN' 'Display' "Monitor only offers $hz Hz now (backup PC ran $($Mf.DisplayMode.Hz) Hz) - check the cable is DisplayPort and the NVIDIA driver is installed, then run again"
    }
} catch { Add-Result 'FAIL' 'Display' "Display mode: $($_.Exception.Message)"; Add-Manual 'Display' 'Settings > Display > Advanced display > choose the highest refresh rate' }
[void](Import-RegVerified (Join-Path $BackupDir 'NVIDIA\ShadowPlay.reg') 'NVIDIA' 'Overlay / ShadowPlay settings')
if (Test-Path "$env:LOCALAPPDATA\NVIDIA Corporation\NVIDIA App") {
    [void](Copy-Verified (Join-Path $BackupDir 'NVIDIA\App') "$env:LOCALAPPDATA\NVIDIA Corporation\NVIDIA App" 'NVIDIA' 'NVIDIA App preferences')
}
} # end step 5

# ---------------------------------------------------------------- 06
if (Enter-GhostStep 6 'MSI Afterburner') {
# General purpose: no overclock / fan profiles are copied (they only fit one exact card) - every card runs at its own stock settings
if (Get-AfterburnerDir) { Add-Result 'OK' 'Afterburner' 'MSI Afterburner installed - set your own overclock / fan curve in it if you want one' }
else { Add-Result 'SKIP' 'Afterburner' 'MSI Afterburner not installed' }
} # end step 6

# ---------------------------------------------------------------- 07
if (Enter-GhostStep 7 'StartAllBack (taskbar + start button)') {
if (-not (Get-InstalledApp '^StartAllBack$')) {
    Add-Result 'FAIL' 'StartAllBack' 'StartAllBack not installed - settings not applied'
    Add-Manual 'StartAllBack' 'Install StartAllBack from https://www.startallback.com/ then run GHOST SETUP > Restore again'
} else {
    if (-not $DryRun) { Get-Process StartAllBackCfg -ErrorAction SilentlyContinue | Stop-Process -Force }
    # read BEFORE the settings import below (it holds the backup PC's path) - tells us if a restart is really needed
    $orbBefore = (Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap
    if (Test-Path (Join-Path $BackupDir 'StartAllBack\Orbs')) {
        [void](Copy-Verified (Join-Path $BackupDir 'StartAllBack\Orbs') "$env:LOCALAPPDATA\StartAllBack\Orbs" 'StartAllBack' 'StartAllBack orb folder')
    }
    [void](Import-RegVerified (Join-Path $BackupDir 'StartAllBack\StartAllBack.reg') 'StartAllBack' 'StartAllBack settings')
    # Start button: the normal Windows one for now - you pick your own at the end of the setup (step 13).
    # (the imported settings hold the backup PC's image path, which doesn't exist here)
    if (-not $Resumed -and -not $keepLooks -and (Test-Live 'StartAllBack' 'Start button back to the normal Windows one (you pick yours at the end)')) {
        Remove-ItemProperty 'HKCU:\Software\StartIsBack' -Name OrbBitmap -ErrorAction SilentlyContinue
        Add-Result 'OK' 'StartAllBack' 'Start button: normal Windows one for now - you pick yours at the end'
    }
}
} # end step 7

# ---------------------------------------------------------------- 08
if (Enter-GhostStep 8 'Call of Duty settings (MurkTweaks graphics)') {
$codBackup = Join-Path $BackupDir 'CallOfDuty\players'
# Only the game-wide graphics file(s) (s.*.txt) are used. Not the backup PC's per-account files (binds,
# sensitivity - personal), and this PC's own monitor, refresh rate, resolution and sound devices are kept.
$codGlobal = @(Get-ChildItem $codBackup -File -Filter 's.*.txt' -ErrorAction SilentlyContinue)
$codMachine = '^(Monitor|RefreshRate|Resolution|SoundOutputDevice|SoundInputDevice|VoiceOutputDevice)@'
# Where is Call of Duty installed? Xbox app, Steam or Battle.net
$codWhere = New-Object System.Collections.Generic.List[string]
if ((Get-AppxPackage -Name '38985CA0.COREBase' -ErrorAction SilentlyContinue) -or (@(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.Root 'XboxGames\Call of Duty' }) | Where-Object { Test-Path $_ })) { $codWhere.Add('Xbox app') }
foreach ($u in Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'Call of Duty*' }) {
    $how = "$($u.UninstallString) $($u.Publisher)"
    $w = if ($how -match 'steam') { 'Steam' } elseif ($how -match 'Battle\.net|Blizzard') { 'Battle.net' } else { 'PC' }
    if (-not $codWhere.Contains($w)) { $codWhere.Add($w) }
}
# The game makes its settings folder the first time it starts (which folder depends on the launcher)
$codDirs = @("$env:LOCALAPPDATA\Activision\Call of Duty\players", (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Call of Duty\players')) | Where-Object { Test-Path $_ }
$script:CodApplied = @()
if (-not $codGlobal) { Add-Result 'SKIP' 'Call of Duty' 'No Call of Duty settings in backup' }
elseif ($codWhere.Count -eq 0 -and -not $codDirs) {
    Add-Result 'INFO' 'Call of Duty' 'Call of Duty is not installed - its settings are applied once it is'
    Add-Manual 'Call of Duty' 'Install Call of Duty (Xbox app, Steam or Battle.net), start it once and close it, then run GHOST SETUP > 2 again'
}
elseif (-not $codDirs) {
    Add-Result 'INFO' 'Call of Duty' "Call of Duty installed ($($codWhere -join ', ')) but never started - settings not applied yet"
    Add-Manual 'Call of Duty' 'Start Call of Duty once and close it, then run GHOST SETUP > 2 again'
}
elseif (@(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'cod*' -or $_.Path -like '*\Call of Duty\*' }).Count -gt 0) {
    Add-Result 'FAIL' 'Call of Duty' 'Call of Duty is running - close the game and run GHOST SETUP > 2 again'
}
else {
    if ($codWhere.Count) { Add-Result 'OK' 'Call of Duty' "Call of Duty installed ($($codWhere -join ', '))" }
    foreach ($dir in $codDirs) {
        foreach ($g in $codGlobal) {
            $dst = Join-Path $dir $g.Name
            if (-not (Test-Live 'Call of Duty' "apply MurkTweaks graphics to $dst (keeps this PC's monitor + sound devices)")) { continue }
            try {
                $mine = @{}   # this PC's own monitor / sound lines, if the game already wrote them
                if (Test-Path $dst) {
                    foreach ($l in [IO.File]::ReadAllLines($dst)) { if ($l -match $codMachine) { $mine[$l.Split('@')[0]] = $l } }
                    if (-not (Test-Path "$dst.before-ghost")) { Copy-Item $dst "$dst.before-ghost" -Force }
                    (Get-Item $dst).IsReadOnly = $false
                }
                $out = foreach ($l in [IO.File]::ReadAllLines($g.FullName)) {
                    if ($l -match $codMachine) { $k = $l.Split('@')[0]; if ($mine.ContainsKey($k)) { $mine[$k] } }   # backup PC's value dropped
                    else { $l }
                }
                [IO.File]::WriteAllText($dst, (($out -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
                if (@($Mf.CodReadOnlyFiles) -contains $g.Name) { (Get-Item $dst).IsReadOnly = $true }
                $script:CodApplied += $dst
                Add-Result 'OK' 'Call of Duty' "MurkTweaks graphics applied: $dst"
            } catch { Add-Result 'FAIL' 'Call of Duty' "Could not write $dst ($($_.Exception.Message))" }
        }
    }
}
} # end step 8

# ---------------------------------------------------------------- 09
if (Enter-GhostStep 9 'Power plan') {
if (-not $Mf.PowerPlanGuid) { Add-Result 'SKIP' 'Power plan' 'Not in backup' }
else {
    $planGuid = $Mf.PowerPlanGuid
    if ((powercfg /getactivescheme | Out-String) -match $planGuid) { Add-Result 'OK' 'Power plan' "$($Mf.PowerPlanName) already active" }
    elseif (Test-Live 'Power plan' "activate $($Mf.PowerPlanName)") {
        if (-not ((powercfg /list | Out-String) -match $planGuid)) {
            $pow = Join-Path $BackupDir 'Power\ActivePlan.pow'
            if (Test-Path $pow) { powercfg /import $pow $planGuid | Out-Null }
        }
        powercfg /setactive $planGuid | Out-Null
        if ((powercfg /getactivescheme | Out-String) -match $planGuid) { Add-Result 'OK' 'Power plan' "$($Mf.PowerPlanName) active + verified" }
        else {
            Add-Result 'WARN' 'Power plan' 'FALLBACK: switching to built-in High performance'
            powercfg /setactive SCHEME_MIN | Out-Null
            if ((powercfg /getactivescheme | Out-String) -match '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') { Add-Result 'OK' 'Power plan' 'High performance active' }
            else { Add-Manual 'Power plan' 'Control Panel > Power Options > pick High performance' }
        }
    }
}
} # end step 9

# ---------------------------------------------------------------- 10
if (Enter-GhostStep 10 'Theme + wallpaper') {
$persKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
if ($Mf.Theme) {
    foreach ($name in 'AppsUseLightTheme', 'SystemUsesLightTheme', 'EnableTransparency') {
        $want = $Mf.Theme.$name
        if ($null -eq $want) { continue }
        $cur = (Get-ItemProperty $persKey -Name $name -ErrorAction SilentlyContinue).$name
        if ($cur -eq $want) { Add-Result 'OK' 'Theme' "$name already $want"; continue }
        if (Test-Live 'Theme' "set $name = $want") {
            if (-not (Test-Path $persKey)) { New-Item $persKey -Force | Out-Null }
            Set-ItemProperty $persKey -Name $name -Value ([int]$want) -Type DWord
            if ((Get-ItemProperty $persKey -Name $name).$name -eq $want) { Add-Result 'OK' 'Theme' "$name = $want verified" } else { Add-Result 'FAIL' 'Theme' "$name did not stick" }
        }
    }
}
if ($Mf.WallpaperFile) {
    $wpSrc = Join-Path $BackupDir ('Theme\' + $Mf.WallpaperFile)
    $wpDir = Join-Path $env:USERPROFILE 'Pictures\GHOST Wallpapers'
    $wpDst = Join-Path $wpDir $Mf.WallpaperFile
    if ((Copy-Verified $wpSrc $wpDir 'Theme' 'Wallpaper file') -and (Test-Live 'Theme' 'apply wallpaper')) {
        Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class GhostWallpaper {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
}
'@ -ErrorAction SilentlyContinue
        [void][GhostWallpaper]::SystemParametersInfo(20, 0, $wpDst, 3)
        if ((Get-ItemProperty 'HKCU:\Control Panel\Desktop').WallPaper -eq $wpDst) { Add-Result 'OK' 'Theme' 'Wallpaper applied + verified' }
        else { Add-Result 'FAIL' 'Theme' 'Wallpaper did not apply'; Add-Manual 'Theme' "Right-click $wpDst > Set as desktop background" }
    }
}

# Ghost Spectre account picture on whatever account is signed in (any user name - found by SID)
$apSrc = Join-Path $BackupDir 'AccountPicture'
if ($false) {   # account picture is personal: not copied - everyone keeps / picks their own
    $mySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $apDst = "C:\Users\Public\AccountPictures\$mySid"
    $apReg = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AccountPicture\Users\$mySid"
    if (Test-Live 'Theme' "set the Ghost account picture for $env:USERNAME") {
        # Windows only lets SYSTEM write these, so the copy + registry part runs as SYSTEM
        $guid = '{' + [guid]::NewGuid().ToString().ToUpper() + '}'
        $sysScript = @"
`$ErrorActionPreference = 'Stop'
`$dst = '$apDst'; `$reg = '$($apReg -replace '^HKLM:', 'HKLM:')'; `$src = '$apSrc'; `$guid = '$guid'
New-Item -ItemType Directory -Force -Path `$dst | Out-Null
if (-not (Test-Path `$reg)) { New-Item `$reg -Force | Out-Null }
foreach (`$f in Get-ChildItem `$src -Filter 'Image*.png') {
    `$t = Join-Path `$dst "`$guid-`$(`$f.Name)"
    Copy-Item `$f.FullName `$t -Force
    Set-ItemProperty `$reg -Name `$f.BaseName -Value `$t -Type String
}
Get-ChildItem `$dst -File -Force | Where-Object { `$_.Name -notlike "`$guid-*" } | Remove-Item -Force
'GHOST-OK'
"@
        $res = Invoke-AsSystem $sysScript
        $apOk = 0
        foreach ($f in $Mf.AccountPicture) {
            $name = [IO.Path]::GetFileNameWithoutExtension($f)
            $set = (Get-ItemProperty $apReg -Name $name -ErrorAction SilentlyContinue).$name
            $src = Join-Path $apSrc $f
            if ($set -and (Test-Path $set) -and (Test-Path $src) -and (Get-FileHash $src).Hash -eq (Get-FileHash $set).Hash) { $apOk++ }
        }
        if ($apOk -eq @($Mf.AccountPicture).Count) { Add-Result 'OK' 'Theme' "Ghost account picture set for $env:USERNAME ($apOk sizes, verified) - fully shows after sign-out" }
        else {
            Add-Result 'FAIL' 'Theme' "Account picture: $apOk of $(@($Mf.AccountPicture).Count) sizes set ($(($res -replace '\s+', ' ').Trim()))"
            Add-Manual 'Theme' "Settings > Accounts > Your info > Browse files > $apSrc\Image1080.png"
        }
    }
} else { Add-Result 'OK' 'Theme' 'Account picture: left as is (personal - pick your own in Settings > Accounts)' }

# All GHOST wallpapers -> Pictures\GHOST Wallpapers (Settings > Background > Browse photos)
$wpPack = Join-Path $BackupDir 'Ghost\Desktop-GHOST\GHOST WALLPAPERS'
if (Test-Path $wpPack) {
    $wpCount = @(Get-ChildItem $wpPack -File).Count
    [void](Copy-Verified $wpPack (Join-Path $env:USERPROFILE 'Pictures\GHOST Wallpapers') 'Theme' "GHOST wallpaper pack ($wpCount wallpapers)")
} else { Add-Result 'SKIP' 'Theme' 'GHOST wallpaper pack not in backup' }

# Wallpaper slideshow (through Windows' own IDesktopWallpaper API)
$ss = $Mf.Slideshow
$ssFolder = Join-Path $env:USERPROFILE 'Pictures\GHOST Wallpapers'
if (-not $ss -or -not $ss.Enabled) { Add-Result 'SKIP' 'Theme' 'Wallpaper slideshow was off in the backup' }
elseif (-not (Test-Path $ssFolder) -or @(Get-ChildItem $ssFolder -File -ErrorAction SilentlyContinue).Count -eq 0) {
    if ($DryRun) { Add-Result 'DRY' 'Theme' "Would: start slideshow from $ssFolder every $([int]($ss.IntervalMs / 60000)) min" }
    else { Add-Result 'FAIL' 'Theme' 'Slideshow folder is empty - wallpapers did not copy'; Add-Manual 'Theme' 'Settings > Personalisation > Background > Slideshow > Browse > Pictures\GHOST Wallpapers, change every 30 minutes' }
}
elseif (Test-Live 'Theme' "start slideshow from $ssFolder every $([int]($ss.IntervalMs / 60000)) min") {
    try {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct GhostRect { public int Left, Top, Right, Bottom; }
[ComImport, Guid("B92B56A9-8B55-4E14-9A89-0199BBB6F93B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IGhostDesktopWallpaper {
    void SetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID, [MarshalAs(UnmanagedType.LPWStr)] string wallpaper);
    [return: MarshalAs(UnmanagedType.LPWStr)] string GetWallpaper([MarshalAs(UnmanagedType.LPWStr)] string monitorID);
    [return: MarshalAs(UnmanagedType.LPWStr)] string GetMonitorDevicePathAt(uint monitorIndex);
    uint GetMonitorDevicePathCount();
    void GetMonitorRECT([MarshalAs(UnmanagedType.LPWStr)] string monitorID, out GhostRect displayRect);
    void SetBackgroundColor(uint color);
    uint GetBackgroundColor();
    void SetPosition(int position);
    int GetPosition();
    void SetSlideshow(IntPtr items);
    IntPtr GetSlideshow();
    void SetSlideshowOptions(int options, uint slideshowTick);
    void GetSlideshowOptions(out int options, out uint slideshowTick);
    void AdvanceSlideshow([MarshalAs(UnmanagedType.LPWStr)] string monitorID, int direction);
    int GetStatus();
    void Enable([MarshalAs(UnmanagedType.Bool)] bool enable);
}
public static class GhostSlideshow {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    static extern void SHCreateItemFromParsingName(string path, IntPtr pbc, ref Guid riid, out IntPtr ppv);
    [DllImport("shell32.dll", PreserveSig = false)]
    static extern void SHCreateShellItemArrayFromShellItem(IntPtr psi, ref Guid riid, out IntPtr ppv);
    public static void Apply(string folder, uint ms, bool shuffle) {
        Type t = Type.GetTypeFromCLSID(new Guid("C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD"));
        IGhostDesktopWallpaper dw = (IGhostDesktopWallpaper)Activator.CreateInstance(t);
        Guid iidItem = new Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe");
        Guid iidArray = new Guid("b63ea76d-1f85-456f-a19c-48159efa858b");
        IntPtr item, arr;
        SHCreateItemFromParsingName(folder, IntPtr.Zero, ref iidItem, out item);
        SHCreateShellItemArrayFromShellItem(item, ref iidArray, out arr);
        dw.SetSlideshow(arr);
        dw.SetSlideshowOptions(shuffle ? 1 : 0, ms);
        Marshal.Release(arr); Marshal.Release(item);
    }
    // 2 = DSS_SLIDESHOW (a slideshow is running)
    public static int Status() {
        Type t = Type.GetTypeFromCLSID(new Guid("C2CF3110-460E-4fc1-B9D0-8A1C0C9CC4BD"));
        return ((IGhostDesktopWallpaper)Activator.CreateInstance(t)).GetStatus();
    }
}
'@ -ErrorAction SilentlyContinue
        [GhostSlideshow]::Apply($ssFolder, [uint32]$ss.IntervalMs, [bool]$ss.Shuffle)
        Start-Sleep -Seconds 2
        # Settings > Background reads this to show "Slideshow" (Windows does not always write it itself)
        $wpKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers'
        if (-not (Test-Path $wpKey)) { New-Item $wpKey -Force | Out-Null }
        Set-ItemProperty $wpKey -Name BackgroundType -Value 2 -Type DWord
        $stNow = [GhostSlideshow]::Status()
        $ivNow = (Get-ItemProperty 'HKCU:\Control Panel\Personalization\Desktop Slideshow' -ErrorAction SilentlyContinue).Interval
        if (($stNow -band 2) -and [int64]$ivNow -eq [int64]$ss.IntervalMs) { Add-Result 'OK' 'Theme' "Wallpaper slideshow ON every $([int]($ss.IntervalMs / 60000)) min + verified" }
        else { throw "slideshow check failed (status $stNow, interval $ivNow)" }
    } catch {
        Add-Result 'FAIL' 'Theme' "Slideshow: $($_.Exception.Message)"
        Add-Manual 'Theme' 'Settings > Personalisation > Background > Slideshow > Browse > Pictures\GHOST Wallpapers, change every 30 minutes'
    }
}
} # end step 10

# ---------------------------------------------------------------- 11
if (Enter-GhostStep 11 'Gaming + system settings (Game DVR, GPU scheduling, driver updates)') {
if (-not $Mf.GamingTweaks) { Add-Result 'SKIP' 'Gaming' 'Nothing saved' }
foreach ($t in @($Mf.GamingTweaks)) {
    if (-not $t) { continue }
    $cur = (Get-ItemProperty -Path $t.Path -Name $t.Name -ErrorAction SilentlyContinue).($t.Name)
    if ($cur -eq $t.Value) { Add-Result 'OK' 'Gaming' "$($t.Label) already $($t.Value)"; continue }
    if (Test-Live 'Gaming' "set $($t.Label) = $($t.Value)") {
        if (-not (Test-Path $t.Path)) { New-Item -Path $t.Path -Force | Out-Null }
        Set-ItemProperty -Path $t.Path -Name $t.Name -Value ([int]$t.Value) -Type DWord
        if ((Get-ItemProperty -Path $t.Path -Name $t.Name).($t.Name) -eq $t.Value) { Add-Result 'OK' 'Gaming' "$($t.Label) = $($t.Value) verified" }
        else { Add-Result 'FAIL' 'Gaming' "$($t.Label) did not stick" }
        if ($t.Path -like 'HKLM:*') { $script:NeedsReboot = $true }
    }
}

# System fixes (same on every PC, not hardware-specific)
# 1. Windows Update must not replace graphics/chipset drivers
$wuFixes = @(
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate';            Name = 'ExcludeWUDriversInQualityUpdate';  Value = 1; Label = 'Windows Update driver block' },
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching';    Name = 'SearchOrderConfig';                Value = 0; Label = 'Automatic driver download off' },
    @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Device Metadata';          Name = 'PreventDeviceMetadataFromNetwork'; Value = 1; Label = 'Device metadata download off' },
    # Admin rights without the Yes/No box (UAC stays on, so Store/Xbox games still work)
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';    Name = 'ConsentPromptBehaviorAdmin';       Value = 0; Label = 'Admin without Yes/No prompt' },
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';    Name = 'PromptOnSecureDesktop';            Value = 0; Label = 'No dimmed prompt screen' }
)
foreach ($t in $wuFixes) {
    $cur = (Get-ItemProperty -Path $t.Path -Name $t.Name -ErrorAction SilentlyContinue).($t.Name)
    if ($cur -eq $t.Value) { Add-Result 'OK' 'System' "$($t.Label) already set"; continue }
    if (Test-Live 'System' "set $($t.Label)") {
        try {
            if (-not (Test-Path $t.Path)) { New-Item -Path $t.Path -Force | Out-Null }
            Set-ItemProperty -Path $t.Path -Name $t.Name -Value $t.Value -Type DWord -ErrorAction Stop
            Add-Result 'OK' 'System' "$($t.Label) set"
        } catch { Add-Result 'FAIL' 'System' "$($t.Label): $($_.Exception.Message)" }
    }
}
# 2. Intel Platform License Manager: times out (45 s) at every boot on Ghost Spectre -> Manual
$plm = Get-CimInstance Win32_Service -Filter "Name='Intel(R) Platform License Manager Service'" -ErrorAction SilentlyContinue
if (-not $plm) { Add-Result 'SKIP' 'System' 'Intel Platform License Manager not installed' }
elseif ($plm.StartMode -ne 'Auto') { Add-Result 'OK' 'System' "Intel Platform License Manager already $($plm.StartMode)" }
elseif (Test-Live 'System' 'set Intel Platform License Manager to Manual (stops 45 s boot wait)') {
    sc.exe config "Intel(R) Platform License Manager Service" start= demand | Out-Null
    $mode = (Get-CimInstance Win32_Service -Filter "Name='Intel(R) Platform License Manager Service'").StartMode
    if ($mode -eq 'Manual') { Add-Result 'OK' 'System' 'Intel Platform License Manager set to Manual' } else { Add-Result 'WARN' 'System' "Intel Platform License Manager still $mode" }
}
} # end step 11

# ---------------------------------------------------------------- 12
if (Enter-GhostStep 12 'Taskbar pinned apps') {
[void](Copy-Verified (Join-Path $BackupDir 'Taskbar\Pinned') "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar" 'Taskbar' 'Pinned app shortcuts')
if (-not $DryRun) { $sh = New-Object -ComObject WScript.Shell; foreach ($p in Get-ChildItem "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar" -Filter *.lnk -ErrorAction SilentlyContinue) { $tp = $sh.CreateShortcut($p.FullName).TargetPath; if ($tp -and -not (Test-Path $tp)) { Remove-Item $p.FullName -Force; Add-Result 'INFO' 'Taskbar' "Pin left out: $($p.BaseName) (not installed on this PC)" } } }
[void](Import-RegVerified (Join-Path $BackupDir 'Taskbar\Taskband.reg') 'Taskbar' 'Pinned app order')
} # end step 12

# ---------------------------------------------------------------- 13
if (Enter-GhostStep 13 'Ghost Toolbox + desktop extras + ShareX + app icons') {
# Ghost Toolbox V2: put the backed-up V2 back if this install has an older (or no) toolbox
$tbExe = 'C:\Ghost Toolbox\GHOST-TOOLBOX.X64.EXE'
$tbBackup = Join-Path $BackupDir 'Ghost\Toolbox'
if (-not (Test-Path $tbBackup)) { $tbBackup = Join-Path $Root 'Backup\Ghost\Toolbox' }   # the older backup shares the newest backup's copy
if (Test-Path $tbBackup) {
    $haveVer = if (Test-Path $tbExe) { [version]((Get-Item $tbExe).VersionInfo.FileVersion) } else { $null }
    $wantVer = [version]$Mf.GhostToolboxVersion
    if ($haveVer -and $haveVer -ge $wantVer) { Add-Result 'OK' 'Ghost' "Ghost Toolbox $haveVer already installed" }
    else {
        if (-not $DryRun) { Get-Process | Where-Object { $_.Path -like 'C:\Ghost Toolbox\*' } | Stop-Process -Force -ErrorAction SilentlyContinue }
        if (Copy-Verified $tbBackup 'C:\Ghost Toolbox' 'Ghost' "Ghost Toolbox V2 ($wantVer)") { Add-Result 'OK' 'Ghost' "Ghost Toolbox V2 $wantVer installed" }
    }
    if (Test-Live 'Ghost' 'desktop shortcut Ghost Toolbox V2') {
        $sh = New-Object -ComObject WScript.Shell
        $lnk = $sh.CreateShortcut("$env:PUBLIC\Desktop\Ghost Toolbox V2.lnk"); $lnk.TargetPath = $tbExe; $lnk.WorkingDirectory = 'C:\Ghost Toolbox'; $lnk.Save()
        if (Test-Path "$env:PUBLIC\Desktop\Ghost Toolbox V2.lnk") { Add-Result 'OK' 'Ghost' 'Ghost Toolbox V2 desktop shortcut' }
    }
}
# The toolbox downloader's free tools are not kept in the backup (~450 MB): download them fresh from their official pages
$tbDl = 'C:\Ghost Toolbox\Bin\Downloader'
if (Test-Path 'C:\Ghost Toolbox\Bin') {
    $need = @('ffmpeg.exe', 'ffprobe.exe', 'deno.exe', 'yt-dlp.exe') | Where-Object { -not (Test-Path (Join-Path $tbDl $_)) }
    if (-not $need) { Add-Result 'OK' 'Ghost' 'Ghost Toolbox downloader tools (ffmpeg, deno, yt-dlp) already there' }
    elseif (Test-Live 'Ghost' "download Ghost Toolbox downloader tools: $($need -join ', ')") {
        New-Item -ItemType Directory -Force $tbDl | Out-Null
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $oldProg = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
        $tmpDl = Join-Path $env:TEMP 'ghost-tb-tools'; New-Item -ItemType Directory -Force $tmpDl | Out-Null
        try {
            if ($need -contains 'yt-dlp.exe') {
                Invoke-WebRequest 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe' -OutFile (Join-Path $tbDl 'yt-dlp.exe') -UseBasicParsing -TimeoutSec 600
            }
            if ($need -contains 'deno.exe') {
                $z = Join-Path $tmpDl 'deno.zip'
                Invoke-WebRequest 'https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip' -OutFile $z -UseBasicParsing -TimeoutSec 600
                Expand-Archive $z (Join-Path $tmpDl 'deno') -Force
                Copy-Item (Join-Path $tmpDl 'deno\deno.exe') $tbDl -Force
            }
            if ($need -contains 'ffmpeg.exe' -or $need -contains 'ffprobe.exe') {
                $z = Join-Path $tmpDl 'ffmpeg.zip'
                Invoke-WebRequest 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip' -OutFile $z -UseBasicParsing -TimeoutSec 1200
                Expand-Archive $z (Join-Path $tmpDl 'ffmpeg') -Force
                Get-ChildItem (Join-Path $tmpDl 'ffmpeg') -Recurse -Include ffmpeg.exe, ffprobe.exe | Copy-Item -Destination $tbDl -Force
            }
        } catch { Add-Result 'WARN' 'Ghost' "Downloader tools download stopped: $($_.Exception.Message)" }
        $ProgressPreference = $oldProg
        Remove-Item $tmpDl -Recurse -Force -ErrorAction SilentlyContinue
        $still = @($need | Where-Object { -not (Test-Path (Join-Path $tbDl $_)) })
        if ($still.Count -eq 0) { Add-Result 'OK' 'Ghost' "Ghost Toolbox downloader tools downloaded ($($need -join ', '))" }
        else { Add-Result 'WARN' 'Ghost' "Could not download: $($still -join ', ') - run the restore again when online (the toolbox video downloader needs them)" }
    }
}
if (Test-Path 'C:\Ghost Toolbox') {
    [void](Copy-Verified (Join-Path $BackupDir 'Ghost\GHOST-TOOLBOX.X64.config') 'C:\Ghost Toolbox' 'Ghost' 'Ghost Toolbox config')
} else { Add-Result 'SKIP' 'Ghost' 'Ghost Toolbox not found (comes with Ghost Spectre)' }

# Ghost Toolbox settings: taskbar monitor (CPU/GPU/network + visualizer), widgets, tray
$tbSetSrc = Join-Path $BackupDir 'Ghost\ToolboxSettings\settings.json'
$tbSetDst = Join-Path $env:LOCALAPPDATA 'GhostToolbox'
if ((Test-Path $tbSetSrc) -and (Test-Path $tbExe)) {
    if (-not $DryRun) { Get-Process | Where-Object { $_.Path -like 'C:\Ghost Toolbox\*' } | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1 }
    [void](Copy-Verified $tbSetSrc $tbSetDst 'Ghost' 'Ghost Toolbox settings (taskbar monitor, visualizer, widgets)')
}
# Start with Windows: recreate Ghost Toolbox's sign-in task for THIS account (no UAC prompt at sign-in)
$tbXml = Join-Path $BackupDir 'Ghost\ToolboxStartup.xml'
if ($Mf.GhostToolboxStartupTask -and (Test-Path $tbXml) -and (Test-Path $tbExe)) {
    $have = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.Actions | Where-Object { $_.Execute -like '*GHOST-TOOLBOX*' } } | Select-Object -First 1
    if ($have) { Add-Result 'OK' 'Ghost' "Ghost Toolbox already starts with Windows ($($have.TaskName))" }
    elseif (Test-Live 'Ghost' 'make Ghost Toolbox start with Windows') {
        $mySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $x = Get-Content $tbXml -Raw
        $x = $x -replace '<UserId>[^<]*</UserId>', "<UserId>$mySid</UserId>" -replace '<Author>[^<]*</Author>', "<Author>$env:USERNAME</Author>"
        try {
            Register-ScheduledTask -TaskName $Mf.GhostToolboxStartupTask -Xml $x -Force -ErrorAction Stop | Out-Null
            if (Get-ScheduledTask -TaskName $Mf.GhostToolboxStartupTask -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Ghost' 'Ghost Toolbox starts with Windows (verified)' }
        } catch {
            Add-Result 'FAIL' 'Ghost' "Could not create the Ghost Toolbox startup task: $($_.Exception.Message)"
            Add-Manual 'Ghost' 'Ghost Toolbox > Settings > turn on "Start with Windows" (keeps the taskbar monitor after restarts)'
        }
    }
} elseif (Test-Path $tbExe) {
    # Backup has no startup task: make the same one Ghost Toolbox's own "Start with Windows" switch makes
    $have = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.Actions | Where-Object { $_.Execute -like '*GHOST-TOOLBOX*' } } | Select-Object -First 1
    if ($have) { Add-Result 'OK' 'Ghost' "Ghost Toolbox already starts with Windows ($($have.TaskName))" }
    elseif (Test-Live 'Ghost' 'make Ghost Toolbox start with Windows') {
        try {
            $a = New-ScheduledTaskAction -Execute $tbExe -Argument '-Minimized' -WorkingDirectory 'C:\Ghost Toolbox'
            $tr = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
            $pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
            $st = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
            Register-ScheduledTask -TaskName 'Ghost Toolbox' -Action $a -Trigger $tr -Principal $pr -Settings $st -Force -ErrorAction Stop | Out-Null
            $Mf | Add-Member -NotePropertyName GhostToolboxStartupTask -NotePropertyValue 'Ghost Toolbox' -Force
            Add-Result 'OK' 'Ghost' 'Ghost Toolbox starts with Windows (minimized, taskbar monitor on) - verified'
        } catch {
            Add-Result 'FAIL' 'Ghost' "Could not create the Ghost Toolbox startup task: $($_.Exception.Message)"
            Add-Manual 'Ghost' 'Ghost Toolbox > Settings > turn on "Start with Windows" (keeps the taskbar monitor after restarts)'
        }
    }
}
# Start it now so the taskbar monitor shows straight away
if ((Test-Path $tbExe) -and -not (Get-Process | Where-Object { $_.Path -like 'C:\Ghost Toolbox\*' }) -and (Test-Live 'Ghost' 'start Ghost Toolbox (taskbar monitor)')) {
    $t = if ($Mf.GhostToolboxStartupTask) { Get-ScheduledTask -TaskName $Mf.GhostToolboxStartupTask -ErrorAction SilentlyContinue } else { $null }
    if ($t) { Start-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath } else { Start-Process $tbExe -WorkingDirectory 'C:\Ghost Toolbox' }
    Start-Sleep -Seconds 8
    if (Get-Process | Where-Object { $_.Path -like 'C:\Ghost Toolbox\*' }) { Add-Result 'OK' 'Ghost' 'Ghost Toolbox running - taskbar monitor on' }
    else { Add-Result 'WARN' 'Ghost' 'Ghost Toolbox did not start - open it from the desktop shortcut' }
}
# Xbox fix: Microsoft Gaming Repair Tool -> C:\GHOST Tools + desktop shortcut
$grtB = Join-Path $BackupDir 'Tools\GamingRepairTool.exe'
if (Test-Path $grtB) {
    if (Copy-Verified $grtB 'C:\GHOST Tools' 'Xbox Fix' 'Xbox fix - Gaming Repair Tool') {
        if (Test-Live 'Xbox Fix' 'desktop shortcut Xbox Fix') {
            $sh = New-Object -ComObject WScript.Shell
            $lp = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Xbox Fix (Gaming Repair Tool).lnk'
            [void](Copy-Verified (Join-Path $BackupDir 'Tools\xbox.ico') 'C:\GHOST Tools' 'Xbox Fix' 'Xbox logo icon')
            $lnk = $sh.CreateShortcut($lp); $lnk.TargetPath = 'C:\GHOST Tools\GamingRepairTool.exe'; $lnk.WorkingDirectory = 'C:\GHOST Tools'
            if (Test-Path 'C:\GHOST Tools\xbox.ico') { $lnk.IconLocation = 'C:\GHOST Tools\xbox.ico,0' }
            $lnk.Save()
            if (Test-Path $lp) { Add-Result 'OK' 'Xbox Fix' 'Desktop shortcut "Xbox Fix (Gaming Repair Tool)" created' }
        }
    }
} else { Add-Result 'SKIP' 'Xbox Fix' 'Not in backup' }
# GHOST End Task hotkey: build GhostEndTask.exe from source, start it with Windows, start it now (as you, not admin)
if ($Mf.EndTaskHotkey) {
    $etExe = 'C:\GHOST Tools\GhostEndTask.exe'
    $etLnk = Join-Path ([Environment]::GetFolderPath('Startup')) "GHOST End Task ($($Mf.EndTaskHotkey -replace 'alt','Alt' -replace 'ctrl','Ctrl' -replace 'shift','Shift')).lnk"
    if (Test-Live 'End Task' "build + install End Task hotkey ($($Mf.EndTaskHotkey))") {
        New-Item -ItemType Directory -Force 'C:\GHOST Tools' | Out-Null
        Get-Process GhostEndTask -ErrorAction SilentlyContinue | Stop-Process -Force
        $csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
        & $csc /nologo /target:winexe /optimize+ /out:$etExe (Join-Path $PSScriptRoot 'Tools\GhostEndTask.cs') | Out-Null
        if (Test-Path $etExe) {
            $sh = New-Object -ComObject WScript.Shell; $l = $sh.CreateShortcut($etLnk)
            $l.TargetPath = $etExe; $l.Arguments = $Mf.EndTaskHotkey; $l.WorkingDirectory = 'C:\GHOST Tools'; $l.Description = 'Force-closes the program in front (End task)'; $l.Save()
            Start-AsUser $etExe $Mf.EndTaskHotkey
            Start-Sleep -Seconds 3
            if (Get-Process GhostEndTask -ErrorAction SilentlyContinue) { Add-Result 'OK' 'End Task' "$($Mf.EndTaskHotkey) force-closes the program in front - running + starts with Windows" }
            else { Add-Result 'WARN' 'End Task' 'Installed but not running yet - it starts at next sign-in' }
        } else { Add-Result 'FAIL' 'End Task' 'Could not build GhostEndTask.exe'; Add-Manual 'End Task' 'Right-click Task Manager > End task until fixed' }
    }
}
# Ghost Toolbox tray: minimizing Ghost Toolbox sends it to the tray by the clock (click the icon to bring it back)
if (Test-Path 'C:\Ghost Toolbox\GHOST-TOOLBOX.X64.EXE') {
    $ttExe = 'C:\GHOST Tools\GhostToolboxTray.exe'
    if (Test-Live 'Toolbox Tray' 'minimize Ghost Toolbox to the tray') {
        New-Item -ItemType Directory -Force 'C:\GHOST Tools' | Out-Null
        Stop-ScheduledTask 'GHOST Toolbox Tray' -ErrorAction SilentlyContinue; Get-Process GhostToolboxTray -ErrorAction SilentlyContinue | Stop-Process -Force
        $csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
        $wpf = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\WPF"; Remove-Item $ttExe -Force -ErrorAction SilentlyContinue
        & $csc /nologo /target:winexe /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll "/r:$wpf\UIAutomationClient.dll" "/r:$wpf\UIAutomationTypes.dll" "/r:$wpf\WindowsBase.dll" /out:$ttExe (Join-Path $PSScriptRoot 'Tools\GhostToolboxTray.cs') | Out-Null
        if (Test-Path $ttExe) {
            # as admin, like Ghost Toolbox itself (a normal program can't hide an admin window)
            $act = New-ScheduledTaskAction -Execute $ttExe -WorkingDirectory 'C:\GHOST Tools'
            $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
            $pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
            $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
            Register-ScheduledTask -TaskName 'GHOST Toolbox Tray' -Action $act -Trigger $trg -Principal $pr -Settings $set -Description 'Minimizing Ghost Toolbox sends it to the tray' -Force | Out-Null
            Start-ScheduledTask 'GHOST Toolbox Tray'; Start-Sleep -Seconds 2
            if (Get-Process GhostToolboxTray -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Toolbox Tray' 'Minimizing Ghost Toolbox now sends it to the tray (X still closes it) - running + starts with Windows' }
            else { Add-Result 'WARN' 'Toolbox Tray' 'Installed but not running yet - it starts at next sign-in' }
        } else { Add-Result 'FAIL' 'Toolbox Tray' 'Could not build GhostToolboxTray.exe' }
    }
}
[void](Copy-Verified (Join-Path $BackupDir 'Ghost\Desktop-GHOST') "$env:USERPROFILE\Desktop\GHOST" 'Ghost' 'GHOST desktop folder')
if (Test-Path (Join-Path $BackupDir 'Desktop\enable-loudness-equalisation-main')) {
    [void](Copy-Verified (Join-Path $BackupDir 'Desktop\enable-loudness-equalisation-main') "$env:USERPROFILE\Desktop\enable-loudness-equalisation-main" 'Desktop' 'Loudness equalisation tool')
}
# (game shortcuts like ARC Raiders are not put back - GHOST SETUP sets up Windows, not games)
# Loudness equalisation: switched on automatically (no need to run the desktop tool)
$lFlag = '{fc52a749-4be9-4510-896e-966ba6525980},3'; $lRel = '{9c00eeed-edce-4cd8-ae08-cb05e8ef57a0},3'
$renderRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render'
function Get-AudioOutputs {
    foreach ($k in Get-ChildItem $renderRoot -ErrorAction SilentlyContinue) {
        $p = Get-ItemProperty (Join-Path $k.PSPath 'Properties') -ErrorAction SilentlyContinue
        $fx = Get-ItemProperty (Join-Path $k.PSPath 'FxProperties') -ErrorAction SilentlyContinue
        [pscustomobject]@{
            Id = $k.PSChildName; Active = ((Get-ItemProperty $k.PSPath).DeviceState -eq 1)
            Name = "$($p.'{a45c254e-df1c-4efd-8020-67d146a850e0},2') ($($p.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6'))"
            On = [bool]($fx -and $fx.$lFlag -and $fx.$lFlag[8] -eq 255)
            Release = $(if ($fx -and $fx.$lRel) { [int]$fx.$lRel[8] } else { 0 })
        }
    }
}
$loudSaved = @($Mf.Loudness | Where-Object { $_ })
$loudOldBackup = $false
if (-not $loudSaved.Count -and $null -eq $Mf.Loudness -and (Test-Path (Join-Path $BackupDir 'Ghost\Desktop-GHOST\enable-loudness-equalisation-main'))) {
    # older backup (made before GHOST SETUP noted the speaker): the loudness tool was in use, so switch it on for what is plugged in
    $loudSaved = @([pscustomobject]@{ Name = '(speakers plugged in now)'; Release = 4 }); $loudOldBackup = $true
}
if (-not $loudSaved.Count) { Add-Result 'SKIP' 'Loudness' 'Loudness equalisation was not on in the backup' }
else {
    $outs = @(Get-AudioOutputs)
    $targets = @()
    foreach ($s in $loudSaved) {
        $m = @($outs | Where-Object { $_.Name -eq $s.Name })
        if ($m.Count) { foreach ($o in $m) { $targets += [pscustomobject]@{ Out = $o; Release = [int]$s.Release } } }
    }
    if (-not $targets.Count) {
        # Different headphones/speakers on this PC: turn it on for what is plugged in now
        $rel = [int]$loudSaved[0].Release
        foreach ($o in @($outs | Where-Object Active)) { $targets += [pscustomobject]@{ Out = $o; Release = $rel } }
        # Other people have other speakers/headphones: use whatever is plugged in, same loudness setting - no to-do
        Add-Result 'INFO' 'Loudness' 'Using the speakers/headphones plugged into this PC'
    }
    $todo = @($targets | Where-Object { -not ($_.Out.On -and $_.Out.Release -eq $_.Release) })
    foreach ($t in @($targets | Where-Object { $_.Out.On -and $_.Out.Release -eq $_.Release })) { Add-Result 'OK' 'Loudness' "$($t.Out.Name) - already on" }
    if ($todo.Count -and (Test-Live 'Loudness' "switch on loudness equalisation for $(($todo | ForEach-Object { $_.Out.Name }) -join ', ')")) {
        # Windows only lets administrators SET values on this key (no full write access),
        # so open it with exactly that right - like regedit does in the original tool
        $fxStrings = [ordered]@{
            '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},1' = '{62dc1a93-ae24-464c-a43e-452f824c4250}'   # effects on
            '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},2' = '{637c490d-eee3-4c0a-973f-371958802da2}'
            '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},3' = '{5860E1C5-F95C-4a7a-8EC8-8AEF24F379A1}'   # Enhancements tab
            '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},5' = '{62dc1a93-ae24-464c-a43e-452f824c4250}'
            '{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},6' = '{637c490d-eee3-4c0a-973f-371958802da2}'
        }
        foreach ($t in $todo) {
            $t.Release = [Math]::Min(7, [Math]::Max(2, $t.Release))
            $path = "SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\$($t.Out.Id)\FxProperties"
            $rights = [Security.AccessControl.RegistryRights]::SetValue -bor [Security.AccessControl.RegistryRights]::QueryValues
            $key = $null
            try { $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($path, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, $rights) } catch {}
            if (-not $key) { continue }   # no FxProperties = the driver has no sound effects -> reported below
            try {
                foreach ($n in $fxStrings.Keys) { $key.SetValue($n, $fxStrings[$n], [Microsoft.Win32.RegistryValueKind]::String) }
                $key.SetValue($lFlag, [byte[]](0x0b, 0, 0, 0, 1, 0, 0, 0, 0xff, 0xff, 0, 0), [Microsoft.Win32.RegistryValueKind]::Binary)
                $key.SetValue($lRel, [byte[]](3, 0, 0, 0, 1, 0, 0, 0, [byte]$t.Release, 0, 0, 0), [Microsoft.Win32.RegistryValueKind]::Binary)
            } catch { Add-Result 'WARN' 'Loudness' "$($t.Out.Name) - $($_.Exception.Message)" }
            finally { $key.Close() }
        }
        Restart-Service audiosrv -Force -ErrorAction SilentlyContinue
        $after = @(Get-AudioOutputs)
        foreach ($t in $todo) {
            $now = $after | Where-Object Id -eq $t.Out.Id
            if ($now.On -and $now.Release -eq $t.Release) { Add-Result 'OK' 'Loudness' "$($t.Out.Name) - loudness equalisation ON (release time $($now.Release)) + verified" }
            else { Add-Result 'FAIL' 'Loudness' "$($t.Out.Name) - could not switch it on (driver may not support sound effects)"; Add-Manual 'Loudness' "Run Desktop\GHOST\enable-loudness-equalisation-main for $($t.Out.Name), or Sound settings > device > Enhancements > Loudness Equalization" }
        }
    }
}
# ShareX settings + hotkeys
$sxBackup = Join-Path $BackupDir 'ShareX'
$sxLive = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'ShareX'
$sxExe = 'C:\Program Files\ShareX\ShareX.exe'
if (-not (Test-Path $sxBackup)) { Add-Result 'SKIP' 'ShareX' 'No ShareX settings in backup' }
elseif (-not (Test-Path $sxExe)) { Add-Result 'SKIP' 'ShareX' 'ShareX not installed - settings not applied (run restore again after installing it)' }
else {
    if (-not $DryRun) { Get-Process ShareX -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Seconds 2 }
    if (Copy-Verified $sxBackup $sxLive 'ShareX' 'ShareX settings + hotkeys') {
        if (Test-Live 'ShareX' 'start ShareX in the tray') {
            Start-AsUser $sxExe '-silent'
            Start-Sleep -Seconds 8
            if (Get-Process ShareX -ErrorAction SilentlyContinue) { Add-Result 'OK' 'ShareX' 'ShareX running with your hotkeys (PrintScreen = capture region)' }
            else { Add-Result 'WARN' 'ShareX' 'ShareX did not start - open it from the Start menu' }
        }
    }
    # PrintScreen: Windows must not grab it (also set in step 11 from the backup)
    if ((Get-ItemProperty 'HKCU:\Control Panel\Keyboard' -ErrorAction SilentlyContinue).PrintScreenKeyForSnippingEnabled -ne 0 -and (Test-Live 'ShareX' 'give PrintScreen to ShareX')) {
        Set-ItemProperty 'HKCU:\Control Panel\Keyboard' -Name PrintScreenKeyForSnippingEnabled -Value 0 -Type DWord
        Add-Result 'OK' 'ShareX' 'PrintScreen goes to ShareX (Windows snipping shortcut off) - applies after sign-out'
    }
    # Start with Windows, exactly like the backup PC (ShareX's own Startup shortcut, silent = tray only)
    $sxStartLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'ShareX.lnk'
    if ($Mf.ShareXStartup -and -not (Test-Path $sxStartLnk) -and (Test-Live 'ShareX' 'start ShareX with Windows')) {
        $l = (New-Object -ComObject WScript.Shell).CreateShortcut($sxStartLnk)
        $l.TargetPath = $sxExe; $l.Arguments = '-silent'; $l.WorkingDirectory = Split-Path $sxExe -Parent; $l.Save()
        if (Test-Path $sxStartLnk) { Add-Result 'OK' 'ShareX' 'ShareX starts with Windows (tray)' }
    } elseif ($Mf.ShareXStartup) { Add-Result 'OK' 'ShareX' 'ShareX already starts with Windows' }
}

# App icons (Discord + game launchers): window with every look, same look for all or one per app.
# Kept after app updates by a small logon task. Icons are built from each app's own icon.
$aiTool = Join-Path $Root 'Tools\App-Icons.ps1'
$aiWas = @{}; if ($Mf.AppIcons) { $Mf.AppIcons.PSObject.Properties | ForEach-Object { $aiWas[$_.Name] = $_.Value } } elseif ($Mf.DiscordIcon) { $aiWas['discord'] = $Mf.DiscordIcon }
# backups made before AMP's gradient took the name 'gradient' meant the blurple->pink look
if (-not $aiWas.ContainsKey('_v')) { foreach ($k in @($aiWas.Keys)) { if ($aiWas[$k] -eq 'gradient') { $aiWas[$k] = 'blurple-pink' } } }
$aiWas.Remove('_v')
$aiDesc = if ($aiWas.Count) { ($aiWas.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ', ' } else { 'none' }
$sbTool = Join-Path $Root 'Tools\Start-Button.ps1'
if (-not (Test-Path $aiTool)) { Add-Result 'WARN' 'Icons' 'Tools\App-Icons.ps1 missing' }
elseif ($DryRun -and -not $keepLooks) { Add-Result 'DRY' 'Icons' 'Would: put every shortcut back to its original icon, then let you pick app icons + the Start button' }
elseif ($Resumed) { Add-Result 'OK' 'Icons' 'App icons + Start button: kept what you picked before the restart' }
elseif ($keepLooks) { if (-not $DryRun) { [void](@(& $aiTool -Repair -Quiet)) }; Add-Result 'OK' 'Icons' 'App icons + Start button: kept what you picked (checked and fixed; change them with GHOST SETUP > 7)' }

else {
    # 1) every shortcut gets the app's own original icon (also fixes pinned shortcuts from the backup PC)
    [void](@(& $aiTool -All original -Quiet))
    Add-Result 'OK' 'Icons' 'Shortcuts have their original icons'
    # 2) you pick the look of each app (close the window = keep the originals) - always asked
    Write-Host ''
    Write-Host '    PICK YOUR LOOK: please wait, the app icons window is loading (this can take a little while)...' -ForegroundColor Cyan
    Write-Host '      Click a look you like - or just close the window to keep the normal icons.' -ForegroundColor DarkGray
    $aiRes = @(& $aiTool -Pick -Quiet)[-1]
    if (-not $aiRes -or $aiRes -eq 'skip') { Add-Result 'OK' 'Icons' 'App icons: originals kept' }
    else { Add-Result 'OK' 'Icons' "App icons: $aiRes (kept after app updates)" }
    # 3) you pick the taskbar Start button (close the window = normal Windows one)
    if ((Test-Path $sbTool) -and (Get-InstalledApp '^StartAllBack$')) {
        Write-Host '    PICK YOUR LOOK: please wait, the Start button window is loading...' -ForegroundColor Cyan
        Write-Host '      Click one you like - or just close the window to keep the normal Start button.' -ForegroundColor DarkGray
        $orbBefore = (Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap
        $sbRes = @(& $sbTool -Pick -Quiet)[-1]
        if (-not $sbRes -or $sbRes -eq 'skip') { Add-Result 'OK' 'StartAllBack' 'Start button: normal Windows one' }
        else {
            Add-Result 'OK' 'StartAllBack' "Start button: $sbRes"
            if ((Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap -ne $orbBefore) { $script:NeedsReboot = $true; Add-Result 'INFO' 'StartAllBack' 'The new Start button shows after the restart at the end' }
        }
    }
}} # end step 13

# ---------------------------------------------------------------- 14
if (Enter-GhostStep 14 'Restart Explorer (loads taskbar + start button)') {
if (Test-Live 'Explorer' 'restart Explorer') {
    Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 3
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe; Start-Sleep -Seconds 3 }
    if (Get-Process explorer -ErrorAction SilentlyContinue) { Add-Result 'OK' 'Explorer' 'Explorer running again' }
    else { Add-Result 'FAIL' 'Explorer' 'Explorer did not come back - press Ctrl+Shift+Esc > Run new task > explorer' }
}
} # end step 14

# ---------------------------------------------------------------- 15
Write-GhostStep 15 'Final verification'
foreach ($app in $(if (Test-StepRan 2) { $apps })) {
    if (Get-InstalledApp $app.Match) { Add-Result 'OK' 'Verify' "$($app.Name) installed" }
    elseif ($DryRun) { Add-Result 'DRY' 'Verify' "$($app.Name) would be installed" }
    else { Add-Result 'FAIL' 'Verify' "$($app.Name) missing" }
}
if ($nvHardware.Count -gt 0 -and (Test-StepRan 3)) {
    $nowVer = ConvertTo-NvVersion (Get-NvidiaDriverWmi)
    if (-not $nowVer) { Add-Result 'FAIL' 'Verify' 'NVIDIA driver not installed' }
    elseif ($latest -and $nowVer -lt $latest.Version) { Add-Result 'FAIL' 'Verify' "NVIDIA driver $nowVer - latest is $($latest.Version)" }
    else { Add-Result 'OK' 'Verify' "NVIDIA driver $nowVer$(if ($latest) { ' (latest)' })" }
}
if (Test-StepRan 7) {
    $orbNow = (Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap
    if ($orbNow -and (Test-Path $orbNow)) { Add-Result 'OK' 'Verify' "Start button: $(Split-Path $orbNow -Leaf)" }
    elseif ($orbNow) { Add-Result 'WARN' 'Verify' 'Start button image missing - pick one again: GHOST SETUP > 7' }
    else { Add-Result 'OK' 'Verify' 'Start button: normal Windows one' }
}
if ((Test-StepRan 8) -and $script:CodApplied) {
    $codBad = @($script:CodApplied | Where-Object { -not (Test-Path $_) }).Count
    if ($codBad -eq 0) { Add-Result 'OK' 'Verify' "Call of Duty MurkTweaks graphics in place ($(@($script:CodApplied).Count) file(s))" } else { Add-Result 'FAIL' 'Verify' "$codBad Call of Duty settings file(s) missing" }
}
if ($Mf.PowerPlanGuid -and (Test-StepRan 9)) {
    if ((powercfg /getactivescheme | Out-String) -match $Mf.PowerPlanGuid) { Add-Result 'OK' 'Verify' "Power plan $($Mf.PowerPlanName)" } else { Add-Result 'WARN' 'Verify' 'Power plan is not the backed-up one' }
}

# Things that can never be automated
$board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
$cpuMaker = if ((Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).Manufacturer -match 'AMD') { 'AMD chipset' } else { 'Intel chipset + Intel ME' }
if ($board -and $board.Product) {
    Add-Manual 'Drivers' "Motherboard drivers: go to the $($board.Manufacturer) website > Support > $($board.Product) and install the $cpuMaker, audio, LAN and WiFi drivers"
} else { Add-Manual 'Drivers' "Install your motherboard's $cpuMaker, audio, LAN and WiFi drivers from its maker's website" }
Add-Manual 'Sign in' 'Sign in to Discord, Steam, Battle.net, any other game apps you picked and the Xbox app (games are not installed by GHOST SETUP)'
foreach ($k in $ChosenBrowsers) { Add-Manual $BrowserList[$k].Name "$($BrowserList[$k].Sync) (not backed up on purpose)" }
# (the default browser is never changed - that stays the person's own choice)

# ======================================================================
#  SUMMARY
# ======================================================================
Write-Host ''
Write-Host ('    ' + ('=' * 62)) -ForegroundColor DarkGray
$counts = $script:Results | Group-Object Status | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Count }
Write-Host ('    RESULT  ' + ($counts -join '   ')) -ForegroundColor White
$failCount = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
if ($DryRun) { Write-Host '    DRY RUN finished - nothing was changed.' -ForegroundColor Cyan }
elseif ($failCount -eq 0) { Write-Host '    RESTORE COMPLETE - everything verified.' -ForegroundColor Green }
else { Write-Host "    $failCount item(s) FAILED - see red lines + the to-do list. Fix them, then run GHOST SETUP > Restore again." -ForegroundColor Red }
Write-Host ''
Write-Host '    YOUR TO-DO LIST' -ForegroundColor Magenta
foreach ($m in $script:ManualTodo) { Write-Host "     - $m" -ForegroundColor Gray }
# Clean up: installers were only needed for this run
foreach ($tmpDir in $Installers, (Join-Path $env:TEMP 'ghost-nvdriver')) {
    if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
}
$todoFile = Join-Path $env:USERPROFILE 'Desktop\GHOST-RESTORE-TODO.txt'
if (-not $DryRun) {
    @("GHOST SPECTRE // RESTORE TO-DO  ($(Get-Date -Format 'yyyy-MM-dd HH:mm'))", '') + ($script:ManualTodo | ForEach-Object { "- $_" }) + @('', "Full log: $LogFile", 'Manual steps for everything: GHOST SETUP > Open the manual guide') |
        Set-Content $todoFile -Encoding UTF8
    Write-Host "    (saved to your Desktop: GHOST-RESTORE-TODO.txt)" -ForegroundColor DarkGray
}
Write-Host "    Log: $LogFile" -ForegroundColor DarkGray
Write-Host ('    ' + ('=' * 62)) -ForegroundColor DarkGray

# Restart + finish by itself: a new driver / Start button needs a restart, and anything that failed gets a
# second go. After the restart this runs once more on its own (same choices) and checks everything again.
$restartNow = $false
if (-not $DryRun -and -not $Resumed -and -not $NoRestart -and ($script:NeedsReboot -or $failCount -gt 0)) {
    Write-Host ''
    Write-Host '    A restart is needed to finish (driver / Start button / settings).' -ForegroundColor Yellow
    if (Confirm-Ghost 'Restart now? GHOST SETUP carries on by itself after you sign back in') {
        $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Resumed -Yes"
        if ($script:SkippedSteps.Count) { $argLine += ' -SkipSteps ' + (($script:SkippedSteps | Sort-Object) -join ',') }   # steps you said No to stay skipped
        # (no -NoPause: after the restart the window stays open so the person sees the final result)
        foreach ($sw in 'SkipApps', 'UsePrevious', 'ForceNvidia') { if ((Get-Variable $sw -ValueOnly)) { $argLine += " -$sw" } }
        $argLine += " -Browser `"$(if ($ChosenBrowsers.Count) { $ChosenBrowsers -join ',' } else { 'None' })`""
        $argLine += " -Vpn $(if ($WantVpn) { 'Y' } else { 'N' })"   # the after-restart part does not ask again
$argLine += " -Xbox $(if ($WantXboxAcc) { 'Y' } else { 'N' })"
$argLine += " -OpenCode $(if ($WantOpenCode) { 'Y' } else { 'N' })"
$argLine += " -Store $(if ($WantStore) { 'Y' } else { 'N' })"
$argLine += " -GameApps $(if ($ChosenGames.Count) { $ChosenGames -join ',' } else { 'None' })"
        try {
            $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argLine
            $tr = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
            $pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
            Register-ScheduledTask -TaskName $ResumeTask -Action $a -Trigger $tr -Principal $pr -Force -ErrorAction Stop | Out-Null
            $restartNow = $true
        } catch { Write-Host "    Could not set up the after-restart step: $($_.Exception.Message)" -ForegroundColor Red }
    }
    if (-not $restartNow) { Write-Host '    Restart the PC, then run GHOST SETUP > Restore again - everything should then be green.' -ForegroundColor Yellow }
} elseif ($Resumed -and $failCount -eq 0) {
    Write-Host '    ALL DONE - restarted, finished and checked again. Everything is green.' -ForegroundColor Green
}
try { Stop-Transcript | Out-Null } catch {}
if ($restartNow) {
    for ($s = 15; $s -gt 0; $s--) { Write-Host "`r    Restarting in $s s...  " -NoNewline -ForegroundColor Yellow; Start-Sleep -Seconds 1 }
    Restart-Computer -Force
    exit 0
}
# the few things left for the person: open the list by itself so it can't be missed
if (-not $DryRun -and $script:ManualTodo.Count -and (Test-Path $todoFile)) { try { Start-Process notepad.exe -ArgumentList "`"$todoFile`"" } catch {} }
if (-not $NoPause) { Read-Host '    Press Enter to close' | Out-Null }
