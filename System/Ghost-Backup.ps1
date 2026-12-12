<#
    GHOST SPECTRE // SETUP BACKUP
    Saves your PC setup into the "Backup" folder next to this script, then
    verifies every file it copied (SHA256). Run it again any time you change
    something so the backup stays current.

    Keep the whole GHOST-SETUP folder on a drive that survives a Windows
    reinstall (your E: external drive or D:), NOT on C:.
#>
param([switch]$NoPause)

# ======================================================================
#  Self-elevate (NVIDIA settings and some folders need admin to read)
# ======================================================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($NoPause) { $argLine += ' -NoPause' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine
    exit
}

$ErrorActionPreference = 'Continue'
$Root      = $PSScriptRoot
$Stage     = Join-Path $Root 'Backup_new'
$Final     = Join-Path $Root 'Backup'
$Previous  = Join-Path $Root 'Backup_previous'
$LogDir    = Join-Path $Root 'Logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$LogFile = Join-Path $LogDir ('backup-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
try { Start-Transcript -Path $LogFile -Force | Out-Null } catch {}

# ======================================================================
#  GHOST UI
# ======================================================================
$script:Results = New-Object System.Collections.Generic.List[object]
$TotalSteps = 13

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
}
function Write-GhostStep([int]$Num, [string]$Title) {
    Write-Host ''
    Write-Host ('  [ {0:D2} / {1:D2} ] ' -f $Num, $TotalSteps) -NoNewline -ForegroundColor Red
    Write-Host ('>> ' + $Title.ToUpper()) -ForegroundColor White
    Write-Host ('  ' + ('-' * 64)) -ForegroundColor DarkGray
}
function Add-Result([string]$Status, [string]$Area, [string]$Detail) {
    $script:Results.Add([pscustomobject]@{ Status = $Status; Area = $Area; Detail = $Detail })
    $colors = @{ OK = 'Green'; WARN = 'Yellow'; SKIP = 'DarkYellow'; FAIL = 'Red'; INFO = 'Gray'; MANUAL = 'Magenta' }
    Write-Host ('    [{0,-6}] ' -f $Status) -NoNewline -ForegroundColor $colors[$Status]
    Write-Host $Detail -ForegroundColor Gray
}

# Copies a file or folder and checks each copied file against the original (SHA256).
function Copy-Verified([string]$Source, [string]$Dest, [string]$Area, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Source)) { Add-Result 'SKIP' $Area "$Label - not found ($Source)"; return $false }
    $item = Get-Item -LiteralPath $Source -Force
    if ($item.PSIsContainer) {
        $files = @(Get-ChildItem -LiteralPath $Source -Recurse -File -Force -ErrorAction SilentlyContinue)
        if ($script:CopySkip) { $files = @($files | Where-Object { $_.FullName -notmatch $script:CopySkip }) }
        $base = $item.FullName.TrimEnd('\')
    } else {
        $files = @($item)
        $base = $item.DirectoryName.TrimEnd('\')
    }
    if ($files.Count -eq 0) { Add-Result 'WARN' $Area "$Label - folder is empty"; return $true }
    $good = 0; $bad = New-Object System.Collections.Generic.List[string]
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($base.Length + 1)
        $target = Join-Path $Dest $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
        try {
            Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
            $h1 = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
            $h2 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash
            if ($h1 -eq $h2) { $good++ } else { $bad.Add("$rel (hash mismatch)") }
        } catch { $bad.Add("$rel ($($_.Exception.Message))") }
    }
    if ($bad.Count -eq 0) { Add-Result 'OK' $Area "$Label - $good file(s) copied + verified"; return $true }
    Add-Result 'FAIL' $Area "$Label - $($bad.Count) file(s) failed: $($bad -join '; ')"
    return $false
}
function Export-RegVerified([string]$Key, [string]$OutFile, [string]$Area, [string]$Label) {
    $psPath = 'Registry::' + $Key
    if (-not (Test-Path $psPath)) { Add-Result 'SKIP' $Area "$Label - registry key not found"; return $false }
    New-Item -ItemType Directory -Force -Path (Split-Path $OutFile -Parent) | Out-Null
    & reg.exe export $Key $OutFile /y 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0 -and (Test-Path $OutFile) -and (Get-Item $OutFile).Length -gt 0) {
        Add-Result 'OK' $Area "$Label - registry exported + verified"; return $true
    }
    Add-Result 'FAIL' $Area "$Label - registry export failed"; return $false
}
# Start a program as the normal (non-admin) user: Explorer opens a temp shortcut for us
function Start-AsUser([string]$Exe, [string]$Arguments) {
    $lnk = Join-Path $env:TEMP ('ghost-start-' + [IO.Path]::GetFileNameWithoutExtension($Exe) + '.lnk')
    $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
    $sc.TargetPath = $Exe; $sc.Arguments = $Arguments; $sc.WorkingDirectory = Split-Path $Exe -Parent
    $sc.Save()
    Start-Process explorer.exe -ArgumentList "`"$lnk`""
}
function Get-AfterburnerDir {
    $candidates = @()
    $task = Get-ScheduledTask -TaskName 'MSIAfterburner' -ErrorAction SilentlyContinue
    if ($task) { $candidates += (Split-Path ($task.Actions[0].Execute.Trim('"')) -Parent) }
    $candidates += "${env:ProgramFiles(x86)}\MSI Afterburner", "$env:ProgramFiles\MSI Afterburner"
    foreach ($c in $candidates) { if ($c -and (Test-Path (Join-Path $c 'MSIAfterburner.exe'))) { return $c } }
    return $null
}

# ======================================================================
Write-GhostBanner 'SETUP BACKUP'
$manifest = [ordered]@{
    Version     = 1
    Created     = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Computer    = $env:COMPUTERNAME
    UserName    = $env:USERNAME
}
# Proton VPN (free VPN): the restore asks whether to install it, defaulting to what this PC has
$manifest.ProtonVpn = [bool](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match '^Proton VPN' })# Which web browsers this PC has (the restore offers these as the default choice)
$uninst = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object DisplayName
$manifest.Browsers = @(foreach ($b in @(@('Brave', '^Brave$'), @('Chrome', '^Google Chrome$'), @('Firefox', '^Mozilla Firefox'), @('OperaGX', '^Opera GX'))) {
    if ($uninst | Where-Object { $_.DisplayName -match $b[1] }) { $b[0] }
})

# ---------------------------------------------------------------- 01
Write-GhostStep 1 'Preflight checks'
Add-Result 'OK' 'Preflight' 'Running as administrator'
$drive = (Split-Path $Root -Qualifier).TrimEnd(':')
if ($drive -eq 'C') {
    Add-Result 'WARN' 'Preflight' 'This folder is on C: - a Windows reinstall will WIPE it. Move GHOST-SETUP to E: or D:'
} else {
    Add-Result 'OK' 'Preflight' "Backup drive is ${drive}: (survives a Windows reinstall)"
}
$vol = Get-Volume -DriveLetter $drive -ErrorAction SilentlyContinue
if ($vol) {
    $freeGb = [math]::Round($vol.SizeRemaining / 1GB, 1)
    if ($freeGb -lt 3) { Add-Result 'FAIL' 'Preflight' "Only $freeGb GB free on ${drive}: - need at least 3 GB" }
    else { Add-Result 'OK' 'Preflight' "$freeGb GB free on ${drive}:" }
}
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Stage | Out-Null

# ---------------------------------------------------------------- 02
Write-GhostStep 2 'StartAllBack (taskbar + start button)'
$sabDir = Join-Path $Stage 'StartAllBack'
[void](Export-RegVerified 'HKCU\Software\StartIsBack' (Join-Path $sabDir 'StartAllBack.reg') 'StartAllBack' 'StartAllBack settings')
$orbFolder = "$env:LOCALAPPDATA\StartAllBack\Orbs"
if (@(Get-ChildItem $orbFolder -File -ErrorAction SilentlyContinue).Count -gt 0) {
    $script:CopySkip = '(?i)claude|opencode'   # personal start buttons stay off the backup
    [void](Copy-Verified $orbFolder (Join-Path $sabDir 'Orbs') 'StartAllBack' 'StartAllBack orb folder')
    $script:CopySkip = $null
}
# The ACTIVE start button image, wherever it lives (StartAllBack can clear its own Orbs folder)
$orb = (Get-ItemProperty 'HKCU:\Software\StartIsBack' -ErrorAction SilentlyContinue).OrbBitmap
$manifest.OrbFileName = ''
if ($orb) {
    if ($orb -match '(?i)claude|opencode') { Add-Result 'INFO' 'StartAllBack' 'Start button image is a personal one - not saved' }
    elseif (Test-Path -LiteralPath $orb) {
        if (Copy-Verified $orb (Join-Path $sabDir 'ActiveOrb') 'StartAllBack' "Active start button image ($(Split-Path $orb -Leaf))") { $manifest.OrbFileName = Split-Path $orb -Leaf }
    } else {
        Add-Result 'FAIL' 'StartAllBack' "Start button image is MISSING on disk ($orb) - it will vanish after a reboot. Re-select it in StartAllBack, then run backup again."
    }
} else { Add-Result 'INFO' 'StartAllBack' 'Default start button (no custom image)' }

# ---------------------------------------------------------------- 03
Write-GhostStep 3 'NVIDIA (driver info + control panel settings)'
$nvDir = Join-Path $Stage 'NVIDIA'
New-Item -ItemType Directory -Force -Path $nvDir | Out-Null
$gpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like '*NVIDIA*' } | Select-Object -First 1
if ($gpu) {
    $manifest.NvidiaGpu = $gpu.Name
    $manifest.NvidiaDriverWmi = $gpu.DriverVersion
    $smiVer = $null
    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) { $smiVer = (nvidia-smi --query-gpu=driver_version --format=csv,noheader 2>$null | Select-Object -First 1) }
    if ($smiVer) { $manifest.NvidiaDriver = $smiVer.Trim() }
    Add-Result 'OK' 'NVIDIA' ("{0} - driver {1} ({2})" -f $gpu.Name, $manifest.NvidiaDriver, $gpu.DriverVersion)
    if ($gpu.CurrentRefreshRate) { Add-Result 'INFO' 'NVIDIA' ("Display: {0}x{1} @ {2} Hz" -f $gpu.CurrentHorizontalResolution, $gpu.CurrentVerticalResolution, $gpu.CurrentRefreshRate) }
    # (general purpose: the driver's own settings file and the card's colour values are NOT saved - they only fit
    #  this exact card. Your 3D settings + vibrance below are applied through the driver on any NVIDIA card.)
    # Read the live values straight from the driver: digital vibrance (not in the DRS file) + every 3D setting you changed
    try {
        Add-Type -Path (Join-Path $PSScriptRoot 'Tools\NvTool.cs') -ErrorAction Stop
        $vib = @()
        foreach ($line in [NvTool]::GetVibrance()) {
            $p = $line -split '\|'
            $vib += [ordered]@{ Index = [int]$p[0]; Display = $p[1]; Level = [int]$p[2]; Default = [int]$p[5] }
            Add-Result 'OK' 'NVIDIA' ("Digital vibrance {0} = {1}% (default {2}%)" -f $p[1], $p[2], $p[5])
        }
        $manifest.NvidiaVibrance = $vib
        $set3d = @()
        foreach ($line in [NvTool]::GetGlobal3D()) {
            $p = $line -split '\|'
            if ($p[2] -eq '0' -and $p[3] -eq '0' -and $p[4] -eq '0') {
                $set3d += [ordered]@{ Id = $p[0]; Name = $p[1]; Value = [uint32]$p[5] }
                Add-Result 'OK' 'NVIDIA' ("3D setting: {0} = {1}" -f $p[1], $p[5])
            }
        }
        $manifest.NvidiaGlobal3D = $set3d
        # Every setting you changed in EVERY profile (global + per-game, e.g. Call of Duty) - readable list + restore fallback
        $allUser = @()
        foreach ($line in [NvTool]::GetAllUserSettings()) {
            $p = $line -split '\|', 5
            $allUser += [ordered]@{ Profile = $p[0]; Id = $p[1]; Name = $p[2]; Type = [int]$p[3]; Value = $p[4] }
            if ($p[0] -ne 'Base Profile') { Add-Result 'OK' 'NVIDIA' ("Program profile: {0} > {1} = {2}" -f $p[0], $p[2], $p[4]) }
        }
        $manifest.NvidiaUserSettings = $allUser
        Add-Result 'OK' 'NVIDIA' "$($allUser.Count) changed NVIDIA settings recorded across all profiles"
    } catch { Add-Result 'WARN' 'NVIDIA' "Could not read live NVIDIA values: $($_.Exception.Message)" }
    # Windows display mode (resolution + refresh rate) - a fresh install often drops to 60 Hz
    try {
        Add-Type -Path (Join-Path $PSScriptRoot 'Tools\DisplayMode.cs') -ErrorAction Stop
        $dm = [DisplayMode]::Get() -split '\|'
        $manifest.DisplayMode = [ordered]@{ Width = [int]$dm[0]; Height = [int]$dm[1]; Hz = [int]$dm[2] }
        Add-Result 'OK' 'NVIDIA' ("Display mode: {0}x{1} @ {2} Hz" -f $dm[0], $dm[1], $dm[2])
    } catch { Add-Result 'WARN' 'NVIDIA' "Could not read display mode: $($_.Exception.Message)" }
    [void](Export-RegVerified 'HKCU\Software\NVIDIA Corporation\Global\ShadowPlay' (Join-Path $nvDir 'ShadowPlay.reg') 'NVIDIA' 'Overlay / ShadowPlay settings')
    foreach ($j in 'storage.json', 'overrides.json') {
        [void](Copy-Verified "$env:LOCALAPPDATA\NVIDIA Corporation\NVIDIA App\$j" (Join-Path $nvDir 'App') 'NVIDIA' "NVIDIA App $j")
    }
} else {
    Add-Result 'SKIP' 'NVIDIA' 'No NVIDIA driver detected'
}

# ---------------------------------------------------------------- 04
Write-GhostStep 4 'MSI Afterburner'
# (general purpose: overclock / fan profiles are NOT saved - they only fit this exact card. Restore installs Afterburner.)
$abDir = Get-AfterburnerDir
if ($abDir) { Add-Result 'INFO' 'Afterburner' "Installed at $abDir - restore installs it fresh (your overclock stays on this PC only)" }
else { Add-Result 'SKIP' 'Afterburner' 'MSI Afterburner not installed' }

# ---------------------------------------------------------------- 05
Write-GhostStep 5 'Call of Duty config (MurkTweaks files)'
$codPlayers = "$env:LOCALAPPDATA\Activision\Call of Duty\players"
if (Test-Path $codPlayers) {
    [void](Copy-Verified $codPlayers (Join-Path $Stage 'CallOfDuty\players') 'Call of Duty' 'COD players folder (graphics + profile config)')
    $ro = @(Get-ChildItem $codPlayers -Recurse -File -Force | Where-Object { $_.IsReadOnly } | ForEach-Object { $_.FullName.Substring($codPlayers.Length + 1) })
    $manifest.CodReadOnlyFiles = $ro
    $sys = Get-ChildItem $codPlayers -File -Filter 's.*.txt' -ErrorAction SilentlyContinue
    foreach ($s in $sys) { Add-Result 'INFO' 'Call of Duty' ("Graphics config: {0} (last changed {1})" -f $s.Name, $s.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) }
    if ($ro.Count -gt 0) { Add-Result 'INFO' 'Call of Duty' "Read-only (locked) files recorded: $($ro -join ', ')" }
} else { Add-Result 'SKIP' 'Call of Duty' "COD config folder not found ($codPlayers)" }
$codInstall = @('C:\XboxGames\Call of Duty', 'D:\XboxGames\Call of Duty', 'E:\XboxGames\Call of Duty') | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($codInstall) { $manifest.CodInstall = $codInstall; Add-Result 'INFO' 'Call of Duty' "Game installed at $codInstall (Xbox app)" }

# ---------------------------------------------------------------- 06
Write-GhostStep 6 'Power plan'
$active = (powercfg /getactivescheme | Out-String)
if ($active -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s+\((.+)\)') {
    $planGuid = $Matches[1]; $planName = $Matches[2]
    $powFile = Join-Path $Stage 'Power\ActivePlan.pow'
    New-Item -ItemType Directory -Force -Path (Split-Path $powFile -Parent) | Out-Null
    powercfg /export $powFile $planGuid | Out-Null
    $manifest.PowerPlanGuid = $planGuid
    $manifest.PowerPlanName = $planName
    if ((Test-Path $powFile) -and (Get-Item $powFile).Length -gt 0) { Add-Result 'OK' 'Power plan' "$planName exported + verified" }
    else { Add-Result 'FAIL' 'Power plan' 'Export failed' }
} else { Add-Result 'FAIL' 'Power plan' 'Could not read the active power plan' }

# ---------------------------------------------------------------- 07
Write-GhostStep 7 'Theme + wallpaper'
$pers = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction SilentlyContinue
$manifest.Theme = [ordered]@{
    AppsUseLightTheme    = $pers.AppsUseLightTheme
    SystemUsesLightTheme = $pers.SystemUsesLightTheme
    EnableTransparency   = $pers.EnableTransparency
}
Add-Result 'OK' 'Theme' ("Dark apps: {0}, dark system: {1}, transparency: {2}" -f ($pers.AppsUseLightTheme -eq 0), ($pers.SystemUsesLightTheme -eq 0), ($pers.EnableTransparency -eq 1))
$bgType = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers' -ErrorAction SilentlyContinue).BackgroundType
$slideKey = Get-ItemProperty 'HKCU:\Control Panel\Personalization\Desktop Slideshow' -ErrorAction SilentlyContinue
$manifest.Slideshow = [ordered]@{
    Enabled    = ($bgType -eq 2)
    IntervalMs = if ($slideKey.Interval) { [int64]$slideKey.Interval } else { 1800000 }
    Shuffle    = ($slideKey.Shuffle -eq 1)
    Folder     = 'Pictures\GHOST Wallpapers'
}
$wp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop').WallPaper
if ($bgType -eq 2) {
    Add-Result 'OK' 'Theme' ("Wallpaper slideshow ON - every {0} min, shuffle {1}" -f ($manifest.Slideshow.IntervalMs / 60000), $manifest.Slideshow.Shuffle)
    $wp = $null   # slideshow uses the GHOST wallpaper pack (saved in step 10)
}
if ($wp -and (Test-Path $wp)) {
    if (Copy-Verified $wp (Join-Path $Stage 'Theme') 'Theme' "Wallpaper ($(Split-Path $wp -Leaf))") { $manifest.WallpaperFile = Split-Path $wp -Leaf }
} elseif ($bgType -ne 2) { Add-Result 'SKIP' 'Theme' 'No wallpaper file set' }

# Account picture: the white Ghost (transparent) from Tools\AccountPicture - restore puts it on ANY account name
$apKit = Join-Path $Root 'Tools\AccountPicture'
$apSizes = @(Get-ChildItem $apKit -File -Filter 'Image*.png' -ErrorAction SilentlyContinue | ForEach-Object Name)
if ($apSizes.Count -and (Copy-Verified $apKit (Join-Path $Stage 'AccountPicture') 'Theme' "Ghost account picture ($($apSizes.Count) sizes)")) {
    $manifest.AccountPicture = $apSizes
} else { Add-Result 'WARN' 'Theme' "Ghost account picture missing from $apKit" }

# ---------------------------------------------------------------- 08
Write-GhostStep 8 'Gaming settings (Game DVR, game mode, GPU scheduling)'
$tweakDefs = @(
    @{ Path = 'HKCU:\System\GameConfigStore';                                 Name = 'GameDVR_Enabled';          Label = 'Game DVR' },
    @{ Path = 'HKCU:\System\GameConfigStore';                                 Name = 'GameDVR_FSEBehaviorMode';  Label = 'Fullscreen optimisations mode' },
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR';      Name = 'AppCaptureEnabled';        Label = 'Background capture' },
    @{ Path = 'HKCU:\Software\Microsoft\GameBar';                             Name = 'AutoGameModeEnabled';      Label = 'Game Mode' },
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers';       Name = 'HwSchMode';                Label = 'Hardware GPU scheduling' },
    @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings'; Name = 'TaskbarEndTask'; Label = 'Taskbar right-click End task' },
    @{ Path = 'HKCU:\Control Panel\Keyboard';                                 Name = 'PrintScreenKeyForSnippingEnabled'; Label = 'PrintScreen opens Snipping Tool (0 = off, ShareX gets the key)' }
)
$savedTweaks = @()
foreach ($t in $tweakDefs) {
    $val = (Get-ItemProperty -Path $t.Path -Name $t.Name -ErrorAction SilentlyContinue).($t.Name)
    if ($null -ne $val) {
        $savedTweaks += [ordered]@{ Path = $t.Path; Name = $t.Name; Value = [int]$val; Label = $t.Label }
        Add-Result 'OK' 'Gaming' "$($t.Label) = $val"
    } else { Add-Result 'INFO' 'Gaming' "$($t.Label) = Windows default (not saved)" }
}
$manifest.GamingTweaks = $savedTweaks

# ---------------------------------------------------------------- 09
Write-GhostStep 9 'Taskbar pinned apps'
[void](Export-RegVerified 'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband' (Join-Path $Stage 'Taskbar\Taskband.reg') 'Taskbar' 'Pinned app order')
[void](Copy-Verified "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar" (Join-Path $Stage 'Taskbar\Pinned') 'Taskbar' 'Pinned app shortcuts')

# ---------------------------------------------------------------- 10
Write-GhostStep 10 'Ghost Toolbox'
[void](Copy-Verified 'C:\Ghost Toolbox\GHOST-TOOLBOX.X64.config' (Join-Path $Stage 'Ghost') 'Ghost' 'Ghost Toolbox config')
[void](Copy-Verified "$env:USERPROFILE\Desktop\GHOST" (Join-Path $Stage 'Ghost\Desktop-GHOST') 'Ghost' 'GHOST desktop folder (wallpapers + toolbox settings)')
# Ghost Toolbox V2 - the whole program (newer than the one on the Ghost Spectre ISO). Downloads = temp files, skipped.
$tbExe = 'C:\Ghost Toolbox\GHOST-TOOLBOX.X64.EXE'
if (Test-Path $tbExe) {
    $manifest.GhostToolboxVersion = (Get-Item $tbExe).VersionInfo.FileVersion
    $tbOk = $true
    # The downloader's free tools (ffmpeg, ffprobe, deno, yt-dlp = ~450 MB) are NOT saved: the restore downloads them fresh
    $script:CopySkip = '\\Bin\\Downloader\\(ffmpeg|ffprobe|deno|yt-dlp)\.exe$'
    foreach ($item in Get-ChildItem 'C:\Ghost Toolbox' -Force | Where-Object { $_.Name -ne 'Downloads' }) {
        $dest = if ($item.PSIsContainer) { Join-Path $Stage "Ghost\Toolbox\$($item.Name)" } else { Join-Path $Stage 'Ghost\Toolbox' }
        if (-not (Copy-Verified $item.FullName $dest 'Ghost' "Ghost Toolbox V2: $($item.Name)")) { $tbOk = $false }
    }
    $script:CopySkip = $null
    if ($tbOk) { Add-Result 'OK' 'Ghost' "Ghost Toolbox V2 ($($manifest.GhostToolboxVersion)) saved in full" }
} else { Add-Result 'SKIP' 'Ghost' 'Ghost Toolbox not found' }
# Ghost Toolbox's own settings: taskbar monitor (CPU/GPU/network + visualizer), widgets, tray options
$tbSettings = Join-Path $env:LOCALAPPDATA 'GhostToolbox\settings.json'
if (Test-Path $tbSettings) {
    [void](Copy-Verified $tbSettings (Join-Path $Stage 'Ghost\ToolboxSettings') 'Ghost' 'Ghost Toolbox settings (taskbar monitor, visualizer, widgets)')
    try {
        $tbs = Get-Content $tbSettings -Raw | ConvertFrom-Json
        Add-Result 'INFO' 'Ghost' "Taskbar monitor: $(if ($tbs.TaskbarMonitorEnabled) { 'ON' } else { 'off' }), visualizer: $(if ($tbs.TrayShowViz) { 'ON' } else { 'off' })"
    } catch {}
} else { Add-Result 'SKIP' 'Ghost' 'Ghost Toolbox settings not found (open Ghost Toolbox once)' }
# "Start with Windows" in Ghost Toolbox = a sign-in task with admin rights. Save it so restore can recreate it.
$tbTask = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.Actions | Where-Object { $_.Execute -like '*GHOST-TOOLBOX*' } } | Select-Object -First 1
if ($tbTask) {
    $xmlPath = Join-Path $Stage 'Ghost\ToolboxStartup.xml'
    New-Item -ItemType Directory -Force -Path (Split-Path $xmlPath) | Out-Null
    Export-ScheduledTask -TaskName $tbTask.TaskName -TaskPath $tbTask.TaskPath | Set-Content -Path $xmlPath -Encoding Unicode
    $manifest.GhostToolboxStartupTask = $tbTask.TaskName
    Add-Result 'OK' 'Ghost' "Ghost Toolbox starts with Windows (task '$($tbTask.TaskName)') - saved"
} else {
    $manifest.GhostToolboxStartupTask = $null
    Add-Result 'WARN' 'Ghost' 'Ghost Toolbox does NOT start with Windows - the taskbar monitor disappears after every restart. Ghost Toolbox > Settings > turn on "Start with Windows", then back up again'
}
# Xbox fix: Microsoft Gaming Repair Tool (+ desktop shortcut on restore)
$grt = @('C:\GHOST Tools\GamingRepairTool.exe', "$env:USERPROFILE\Downloads\GamingRepairTool.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($grt) { [void](Copy-Verified $grt (Join-Path $Stage 'Tools') 'Xbox Fix' 'Xbox fix - Microsoft Gaming Repair Tool') }
if (Test-Path 'C:\GHOST Tools\xbox.ico') { [void](Copy-Verified 'C:\GHOST Tools\xbox.ico' (Join-Path $Stage 'Tools') 'Xbox Fix' 'Xbox logo icon') }
else { Add-Result 'SKIP' 'Xbox Fix' 'GamingRepairTool.exe not found' }
# GHOST End Task hotkey (Alt+4 force-closes the program in front) - the restore rebuilds it from Tools\GhostEndTask.cs
$etLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'GHOST End Task (Alt+4).lnk'
if (Test-Path $etLnk) {
    $manifest.EndTaskHotkey = (New-Object -ComObject WScript.Shell).CreateShortcut($etLnk).Arguments
    Add-Result 'OK' 'End Task' "Hotkey $($manifest.EndTaskHotkey) recorded (starts with Windows)"
} else { Add-Result 'SKIP' 'End Task' 'Hotkey tool not set up' }

# ---------------------------------------------------------------- 11
Write-GhostStep 11 'Desktop extras + ShareX'
if (Test-Path "$env:USERPROFILE\Desktop\enable-loudness-equalisation-main") {
    [void](Copy-Verified "$env:USERPROFILE\Desktop\enable-loudness-equalisation-main" (Join-Path $Stage 'Desktop\enable-loudness-equalisation-main') 'Desktop' 'Loudness equalisation tool')
} elseif (Test-Path "$env:USERPROFILE\Desktop\GHOST\enable-loudness-equalisation-main") {
    Add-Result 'OK' 'Desktop' 'Loudness equalisation tool - inside Desktop\GHOST (saved with that folder)'
}
# Which audio outputs have loudness equalisation on (restore switches it on by itself)
$lFlag = '{fc52a749-4be9-4510-896e-966ba6525980},3'; $lRel = '{9c00eeed-edce-4cd8-ae08-cb05e8ef57a0},3'
$manifest.Loudness = @(foreach ($k in Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render' -ErrorAction SilentlyContinue) {
    $fx = Get-ItemProperty (Join-Path $k.PSPath 'FxProperties') -ErrorAction SilentlyContinue
    if ($fx -and $fx.$lFlag -and $fx.$lFlag[8] -eq 255) {
        $p = Get-ItemProperty (Join-Path $k.PSPath 'Properties') -ErrorAction SilentlyContinue
        [ordered]@{ Name = "$($p.'{a45c254e-df1c-4efd-8020-67d146a850e0},2') ($($p.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6'))"; Release = $(if ($fx.$lRel) { [int]$fx.$lRel[8] } else { 4 }) }
    }
})
if ($manifest.Loudness.Count) { Add-Result 'OK' 'Desktop' "Loudness equalisation on for: $(($manifest.Loudness | ForEach-Object { "$($_.Name) (release $($_.Release))" }) -join ', ')" }
else { Add-Result 'INFO' 'Desktop' 'Loudness equalisation is not on for any output' }
# Game shortcuts (.url) are not saved - GHOST SETUP sets up Windows + launchers, not games
# ShareX: settings, hotkeys, upload config, history (Logs skipped - they change while ShareX runs)
$sxDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'ShareX'
if (Test-Path $sxDir) {
    # ShareX locks History.db while running: close it for the copy, start it again after
    $sxProc = Get-Process ShareX -ErrorAction SilentlyContinue | Select-Object -First 1
    $sxExePath = if ($sxProc) { $sxProc.Path } else { $null }
    if ($sxProc) {
        Add-Result 'INFO' 'ShareX' 'Closing ShareX for a moment so its files can be copied'
        Get-Process ShareX -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 2
    }
    # Settings only - NOT History.db (your screenshot history) and NOT Backup (old weekly copies)
    $manifest.ShareXStartup = Test-Path (Join-Path ([Environment]::GetFolderPath('Startup')) 'ShareX.lnk')
    Add-Result 'OK' 'ShareX' "Starts with Windows: $($manifest.ShareXStartup)"

# App icon choices (Discord + launchers); the icon tool ships in Tools\
$aiFile = 'C:\Tools\GhostIcons\choices.json'
$manifest.AppIcons = if (Test-Path $aiFile) { Get-Content $aiFile -Raw | ConvertFrom-Json } else { $null }
Add-Result 'OK' 'Icons' "App icons: $(if ($manifest.AppIcons) { ($manifest.AppIcons.PSObject.Properties | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ', ' } else { 'original' })"
    foreach ($sxItem in 'ApplicationConfig.json', 'HotkeysConfig.json', 'UploadersConfig.json', 'ImageEffects') {
        $sxPath = Join-Path $sxDir $sxItem
        if ((Test-Path $sxPath) -and ((-not (Get-Item $sxPath).PSIsContainer) -or @(Get-ChildItem $sxPath -Recurse -File).Count)) {
            $sxDest = if ((Get-Item $sxPath).PSIsContainer) { Join-Path $Stage "ShareX\$sxItem" } else { Join-Path $Stage 'ShareX' }
            [void](Copy-Verified $sxPath $sxDest 'ShareX' "ShareX $sxItem")
        }
    }
    if ($sxExePath -and (Test-Path $sxExePath)) {
        Start-AsUser $sxExePath '-silent'
        Start-Sleep -Seconds 6
        if (Get-Process ShareX -ErrorAction SilentlyContinue) { Add-Result 'OK' 'ShareX' 'ShareX started again' }
        else { Add-Result 'WARN' 'ShareX' 'ShareX did not restart - open it from the Start menu' }
    }
    Add-Result 'INFO' 'ShareX' 'UploadersConfig.json can hold upload logins - keep this backup drive private'
} else { Add-Result 'SKIP' 'ShareX' 'ShareX settings not found' }

# ---------------------------------------------------------------- 12
Write-GhostStep 12 'Programs (downloaded fresh on restore - nothing stored)'
Add-Result 'INFO' 'Programs' 'Apps, NVIDIA driver + app, Xbox app and Vencord are downloaded (newest versions) during restore'

# ---------------------------------------------------------------- 13
Write-GhostStep 13 'Verify + finalise backup'
$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
Get-ItemProperty $keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
    Sort-Object DisplayName -Unique | Select-Object DisplayName, DisplayVersion, Publisher |
    Format-Table -AutoSize | Out-String -Width 220 | Set-Content (Join-Path $Stage 'InstalledApps.txt') -Encoding UTF8
Add-Result 'OK' 'Finalise' 'Installed apps list saved (InstalledApps.txt)'

$manifest | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $Stage 'manifest.json') -Encoding UTF8
# Fingerprint every file so the restore can prove the backup is intact
$hashes = [ordered]@{}
$stageBase = (Get-Item $Stage).FullName.TrimEnd('\')
Get-ChildItem $Stage -Recurse -File -Force | Where-Object { $_.Name -ne 'files.json' } | ForEach-Object {
    $hashes[$_.FullName.Substring($stageBase.Length + 1)] = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
}
$hashes | ConvertTo-Json | Set-Content (Join-Path $Stage 'files.json') -Encoding UTF8
Add-Result 'OK' 'Finalise' "$($hashes.Count) file fingerprints written (files.json)"

$failCount = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
if ($failCount -eq 0) {
    $hadOld = Test-Path $Final
    if ($hadOld) {
        if (Test-Path $Previous) { Remove-Item $Previous -Recurse -Force }
        Rename-Item $Final 'Backup_previous'
        # Ghost Toolbox is ~800 MB: keep ONE copy (in the new backup), not a second one in the older backup
        $prevTb = Join-Path $Previous 'Ghost\Toolbox'
        if (Test-Path $prevTb) {
            Remove-Item $prevTb -Recurse -Force
            $prevHashFile = Join-Path $Previous 'files.json'
            if (Test-Path $prevHashFile) {
                $ph = Get-Content $prevHashFile -Raw | ConvertFrom-Json; $keep = [ordered]@{}
                foreach ($p in $ph.PSObject.Properties) { if ($p.Name -notlike 'Ghost\Toolbox\*') { $keep[$p.Name] = $p.Value } }
                $keep | ConvertTo-Json | Set-Content $prevHashFile -Encoding UTF8
            }
        }
    }
    Rename-Item $Stage 'Backup'
    if ($hadOld) { Add-Result 'OK' 'Finalise' 'New backup is live (old one kept as Backup_previous)' }
    else { Add-Result 'OK' 'Finalise' 'Backup is live' }
} else {
    $failedDir = Join-Path $Root 'Backup_failed'
    if (Test-Path $failedDir) { Remove-Item $failedDir -Recurse -Force }
    Rename-Item $Stage 'Backup_failed'
    Add-Result 'FAIL' 'Finalise' 'Errors found - your previous good backup was NOT replaced. Check Backup_failed + the log.'
}

# ======================================================================
#  SUMMARY
# ======================================================================
Write-Host ''
Write-Host ('    ' + ('=' * 62)) -ForegroundColor DarkGray
$counts = $script:Results | Group-Object Status | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Count }
Write-Host ('    RESULT  ' + ($counts -join '   ')) -ForegroundColor White
if ($failCount -eq 0) { Write-Host '    BACKUP COMPLETE - every file verified.' -ForegroundColor Green }
else { Write-Host "    BACKUP HAD $failCount ERROR(S) - see the red lines above." -ForegroundColor Red }
Write-Host "    Log: $LogFile" -ForegroundColor DarkGray
Write-Host ('    ' + ('=' * 62)) -ForegroundColor DarkGray
try { Stop-Transcript | Out-Null } catch {}
if (-not $NoPause) { Read-Host '    Press Enter to close' | Out-Null }
