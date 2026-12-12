<#
  App-Icons.ps1 - custom icons for Discord and game launchers (GHOST SETUP)
    -Pick                    window: one row per installed app, click a look per app, or use the ALL row
    -Apply "discord=gradient,steam=ghost-neon-purple"   set looks by name ('original' = put the app's own icon back)
    -All <look>              same look for every installed app
    -Repair                  put chosen icons back if an app update reset them (run by the logon task)
  Icons are built from each app's OWN icon (works for apps installed later too) into C:\Tools\GhostIcons\<app>.
#>
param([switch]$Pick, [string]$Apply, [string]$All, [switch]$Repair, [switch]$Quiet)

$Root    = 'C:\Tools\GhostIcons'          # not under AppData: some app containers redirect AppData
$Choices = Join-Path $Root 'choices.json'
$Task    = 'GHOST app icons'
$pf86 = ${env:ProgramFiles(x86)}; $pf = $env:ProgramFiles; $la = $env:LOCALAPPDATA

# Id, Name, Icon (source candidates; a scriptblock is run to find it), Match (shortcut target patterns),
# Mode (how the logo is lifted out of the icon: light / alpha / shape), Kind (app / folders / thispc / recyclebin)
$Xbox = { $p = Get-AppxPackage Microsoft.GamingApp -ErrorAction SilentlyContinue; if ($p) { Join-Path $p.InstallLocation 'Assets\Xbox_AppList.targetsize-256_altform-unplated.png' } }
# Games: found from Steam (any library), Battle.net, the Xbox app or Windows' list of installed programs.
# Their looks are made from the game's OWN icon (the one its shortcut shows), like every other app.
function Find-Game([string[]]$Folders, [string]$Id, [string[]]$Urls, [string[]]$Exes) {
    $ok = { param($p) if ($p) { $p = ($p -split ',(?=-?\d+$)')[0].Trim('"') }; if ($p -and $p -notlike '*GhostIcons*' -and (Test-Path -LiteralPath $p)) { $p } }
    # 1. the icon a shortcut had before GHOST changed it (saved the first time)
    $mf = Join-Path $Root "$Id\originals.json"
    if (Test-Path $mf) { foreach ($v in (Get-Content $mf -Raw | ConvertFrom-Json).PSObject.Properties.Value) { $p = & $ok $v; if ($p) { return $p } } }
    # 2. a Steam / Battle.net desktop shortcut's own icon
    foreach ($u in Get-ChildItem ([Environment]::GetFolderPath('Desktop')), ([Environment]::GetFolderPath('CommonDesktopDirectory')) -Filter *.url -ErrorAction SilentlyContinue) {
        $txt = Get-Content -LiteralPath $u.FullName -ErrorAction SilentlyContinue; $url = $txt | Where-Object { $_ -like 'URL=*' } | Select-Object -First 1
        if (-not $url -or -not ($Urls | Where-Object { $url.Substring(4) -like $_ })) { continue }
        $ic = $txt | Where-Object { $_ -like 'IconFile=*' } | Select-Object -First 1; if ($ic) { $p = & $ok $ic.Substring(9); if ($p) { return $p } }
    }
    # 3. the game folder: the Xbox app's game icon, or the icon inside the game's program
    $roots = New-Object System.Collections.Generic.List[string]
    foreach ($s in "$pf86\Steam", "$pf\Steam") {
        $vdf = Join-Path $s 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) { foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) { $roots.Add((Join-Path ($m.Groups[1].Value -replace '\\\\', '\') 'steamapps\common')) } }
        $roots.Add((Join-Path $s 'steamapps\common'))
    }
    foreach ($d in Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue) { $roots.Add((Join-Path $d.Root 'XboxGames')); $roots.Add((Join-Path $d.Root 'SteamLibrary\steamapps\common')) }
    $roots.Add($pf86); $roots.Add($pf)
    foreach ($r in $roots) { foreach ($n in $Folders) {
        $dir = Join-Path $r $n; if (-not (Test-Path $dir)) { continue }
        foreach ($p in 'Content\Square44x44Logo.ico', 'Square44x44Logo.ico') { if (Test-Path (Join-Path $dir $p)) { return (Join-Path $dir $p) } }
        foreach ($e in $Exes) { $x = Get-ChildItem $dir -Recurse -Depth 2 -Filter $e -ErrorAction SilentlyContinue | Select-Object -First 1; if ($x) { return $x.FullName } }
    } }
    # 4. Windows' installed-programs list
    foreach ($u in Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue) {
        $n = $u.DisplayName; if ($Folders | Where-Object { $n -like "$_*" }) { $p = & $ok $u.DisplayIcon; if ($p) { return $p } }
    }
}
$Apps = @(
    @{ Id = 'discord';     Name = 'Discord';         Icon = @("$la\Discord\app.ico");                                                                   Match = @("$la\Discord\*") }
    @{ Id = 'steam';       Name = 'Steam';           Icon = @("$pf86\Steam\steam.exe", "$pf\Steam\steam.exe");                                         Match = @('*\Steam\steam.exe') }
    @{ Id = 'epic';        Name = 'Epic Games';      Icon = @("$pf\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe", "$pf86\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe"); Match = @('*\EpicGamesLauncher.exe') }
    @{ Id = 'battlenet';   Name = 'Battle.net';      Icon = @("$pf86\Battle.net\Battle.net Launcher.exe", "$pf86\Battle.net\Battle.net.exe");          Match = @('*\Battle.net\Battle.net*.exe') }
    @{ Id = 'xbox';        Name = 'Xbox';            Icon = @($Xbox);                                                                                   Match = @('*explorer.exe shell:AppsFolder\Microsoft.GamingApp_*'); Desktop = 'Xbox' }
    @{ Id = 'nvidia';      Name = 'NVIDIA App';      Icon = @("$pf\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe");                                 Match = @('*\NVIDIA App\CEF\NVIDIA App.exe') }
    @{ Id = 'amp';         Name = 'AMP';             Icon = @("$la\AMP\amp.exe");                                                                       Match = @('*\AMP\amp.exe'); Mode = 'alpha' }
    @{ Id = 'chrome';      Name = 'Google Chrome';   Icon = @("$pf\Google\Chrome\Application\chrome.exe", "$pf86\Google\Chrome\Application\chrome.exe", "$la\Google\Chrome\Application\chrome.exe"); Match = @('*\Google\Chrome\Application\chrome.exe') }
    @{ Id = 'edge';        Name = 'Microsoft Edge';  Icon = @("$pf86\Microsoft\Edge\Application\msedge.exe", "$pf\Microsoft\Edge\Application\msedge.exe"); Match = @('*\Microsoft\Edge\Application\msedge.exe') }
    @{ Id = 'firefox';     Name = 'Firefox';         Icon = @("$pf\Mozilla Firefox\firefox.exe", "$pf86\Mozilla Firefox\firefox.exe");                 Match = @('*\Mozilla Firefox\firefox.exe') }
    @{ Id = 'brave';       Name = 'Brave';           Icon = @("$pf\BraveSoftware\Brave-Browser\Application\brave.exe");                                Match = @('*\Brave-Browser\Application\brave.exe'); Mode = 'shape' }
    @{ Id = 'sharex';      Name = 'ShareX';          Icon = @("$pf\ShareX\ShareX.exe");                                                                 Match = @('*\ShareX\ShareX.exe'); Mode = 'alpha' }
    @{ Id = 'afterburner'; Name = 'MSI Afterburner'; Icon = @("$pf86\MSI Afterburner\MSIAfterburner.exe");                                             Match = @('*\MSI Afterburner\MSIAfterburner.exe'); Mode = 'shape' }
    @{ Id = 'cpuz';        Name = 'CPU-Z';           Icon = @("$pf\CPUID\CPU-Z\cpuz.exe");                                                              Match = @('*\CPU-Z\cpuz.exe') }
    @{ Id = 'gcc';         Name = 'GIGABYTE Control Center'; Icon = @("$pf\GIGABYTE\Control Center\GCC.exe");                                          Match = @('*\GIGABYTE\Control Center\*') }
    @{ Id = 'ghosttoolbox'; Name = 'Ghost Toolbox';  Icon = @('C:\Ghost Toolbox\GHOST-TOOLBOX.X64.EXE');                                Match = @('*\Ghost Toolbox\GHOST-TOOLBOX*.EXE') }
    @{ Id = 'opencode';    Name = 'OpenCode';        Icon = @("$la\Programs\ai.opencode.desktop\OpenCode.exe", "$la\Packages\Claude_pzs8sxrjxfjjc\LocalCache\Local\Programs\ai.opencode.desktop\OpenCode.exe"); Match = @('*\ai.opencode.desktop\OpenCode.exe') }
    # Url = Steam / Battle.net web shortcuts (.url) on the desktop; LinkName = shortcuts with no program path (Xbox games)
    @{ Id = 'arcraiders';  Name = 'ARC Raiders';     Icon = @({ Find-Game @('Arc Raiders', 'ARC Raiders') 'arcraiders' @('steam://rungameid/1808500*') @('PioneerGame.exe') }); Remember = $true
       Match = @('*\Arc Raiders\PioneerGame*.exe'); Url = @('steam://rungameid/1808500*'); LinkName = @('ARC Raiders.lnk') }
    @{ Id = 'callofduty';  Name = 'Call of Duty';    Icon = @({ Find-Game @('Call of Duty') 'callofduty' @('steam://rungameid/1938090*', 'steam://rungameid/2933620*') @('cod.exe', 'bootstrapper.exe') }); Remember = $true
       Match = @('*\Call of Duty\*cod*.exe', '*\Call of Duty\*bootstrapper*.exe', '*Battle.net*.exe*auks*'); Url = @('steam://rungameid/1938090*', 'steam://rungameid/2933620*', 'battlenet://*auks*')
       LinkName = @('Call of Duty.lnk', 'Call of Duty®.lnk', 'Call of Duty HQ.lnk') }
    @{ Id = 'spotify';     Name = 'Spotify';         Icon = @("$env:APPDATA\Spotify\Spotify.exe");                                                      Match = @('*\Spotify\Spotify.exe') }
    @{ Id = 'obs';         Name = 'OBS Studio';      Icon = @("$pf\obs-studio\bin\64bit\obs64.exe");                                                    Match = @('*\obs-studio\bin\64bit\obs64.exe') }
    @{ Id = 'ubisoft';     Name = 'Ubisoft Connect'; Icon = @("$pf86\Ubisoft\Ubisoft Game Launcher\UbisoftConnect.exe", "$pf86\Ubisoft\Ubisoft Game Launcher\upc.exe"); Match = @('*\Ubisoft Game Launcher\*') }
    @{ Id = 'ea';          Name = 'EA app';          Icon = @("$pf\Electronic Arts\EA Desktop\EA Desktop\EADesktop.exe", "$pf\Electronic Arts\EA Desktop\EA Desktop\EALauncher.exe"); Match = @('*\Electronic Arts\EA Desktop\*') }
    @{ Id = 'gog';         Name = 'GOG Galaxy';      Icon = @("$pf86\GOG Galaxy\GalaxyClient.exe", "$pf\GOG Galaxy\GalaxyClient.exe");                Match = @('*\GOG Galaxy\GalaxyClient.exe') }
    @{ Id = 'riot';        Name = 'Riot Client';     Icon = @('C:\Riot Games\Riot Client\RiotClientServices.exe');                                     Match = @('*\Riot Client\RiotClientServices.exe') }
    @{ Id = 'rockstar';    Name = 'Rockstar Games';  Icon = @("$pf\Rockstar Games\Launcher\Launcher.exe", "$pf\Rockstar Games\Launcher\LauncherPatcher.exe"); Match = @('*\Rockstar Games\Launcher\*') }
    # NoArgs: only plain PowerShell shortcuts - ones that run a script or tool (Visual Studio's) keep their own icon
    @{ Id = 'powershell';  Name = 'PowerShell';      Icon = @("$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe");                       Match = @('*\WindowsPowerShell\v1.0\powershell.exe', '*\PowerShell\7\pwsh.exe'); NoArgs = $true }
    # File Explorer's pins have no program path, so they are found by name; Original = the icon Windows gives them
    @{ Id = 'explorer';    Name = 'File Explorer';   Icon = @("$env:WINDIR\explorer.exe"); LinkName = @('File Explorer.lnk'); Original = '%windir%\explorer.exe,0' }
    @{ Id = 'folders';     Name = 'Folders';         Kind = 'folders' }
    @{ Id = 'thispc';      Name = 'This PC';         Kind = 'thispc' }
    @{ Id = 'recyclebin';  Name = 'Recycle Bin';     Kind = 'recyclebin' }
)
$ShellIcons = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Shell Icons'           # 3 = folder, 4 = open folder
$PcIconKey  = 'HKCU:\Software\Classes\CLSID\{20D04FE0-3AEA-1069-A2D8-08002B30309D}\DefaultIcon'
$BinIconKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\DefaultIcon'   # (default) / empty / full

function Say([string]$t, [string]$c = 'Gray') { if (-not $Quiet) { Write-Host "    $t" -ForegroundColor $c } }
function Get-Kind($app) { if ($app.Kind) { $app.Kind } else { 'app' } }
function Get-IconSource($app) {
    if ((Get-Kind $app) -ne 'app') { return 'builtin' }
    foreach ($p in $app.Icon) { if ($p -is [scriptblock]) { $p = & $p }; if ($p -and (Test-Path $p)) { return $p } }; $null
}
function Get-InstalledApps { $Apps | Where-Object { Get-IconSource $_ } }

function Install-Kit {
    New-Item -ItemType Directory -Force $Root | Out-Null
    foreach ($f in 'App-Icons.ps1', 'IconKit.cs') { $src = Join-Path $PSScriptRoot $f; if ((Test-Path $src) -and ($PSScriptRoot -ne $Root)) { Copy-Item $src (Join-Path $Root $f) -Force } }
    $ex = Join-Path $PSScriptRoot 'AppIconExtras'; if ((Test-Path $ex) -and ($PSScriptRoot -ne $Root)) { Copy-Item $ex (Join-Path $Root 'extras') -Recurse -Force }
}
function Get-KitFile { $cs = Join-Path $Root 'IconKit.cs'; if (-not (Test-Path $cs)) { $cs = Join-Path $PSScriptRoot 'IconKit.cs' }; $cs }
function Load-Kit {
    if ('IconKit' -as [type]) { return }
    Add-Type -AssemblyName System.Drawing
    Add-Type -Path (Get-KitFile) -ReferencedAssemblies System.Drawing
}
# builds (or rebuilds after an app update or a new icon kit) every look for one app
function Build-App($app) {
    $src = Get-IconSource $app; if (-not $src) { return $false }
    $dir = Join-Path $Root $app.Id; $stamp = Join-Path $dir '_source.txt'
    $kit = (Get-Item (Get-KitFile)).Length
    $sig = if ($src -eq 'builtin') { "builtin|$kit" } else { '{0}|{1}|{2}|{3}' -f $src, (Get-Item $src).Length, (Get-Item $src).LastWriteTimeUtc.Ticks, $kit }
    $looks = @(Get-Looks $app)
    $have = (Test-Path $stamp) -and ((Get-Content $stamp -Raw).Trim() -eq $sig) -and -not ($looks | Where-Object { -not (Test-Path (Join-Path $dir "$_.ico")) })
    if ($have) { return $true }
    Load-Kit
    switch (Get-Kind $app) {
        'folders' { [void][IconKit]::BuildFolders($dir) }
        'thispc'  { [void][IconKit]::BuildPC($dir) }
        'recyclebin' { [void][IconKit]::BuildBin($dir) }
        default {
            $logoSrc = $src
            if ($app.Logo -eq 'ghost') { $g = Join-Path $Root 'extras\discord\ghost-spectre.png'; if (Test-Path $g) { $logoSrc = $g } }   # Ghost Toolbox wears the Ghost Spectre ghost
            $mode = if ($app.Mode) { $app.Mode } else { 'light' }
            [void][IconKit]::BuildAll($logoSrc, $dir, $mode)
            if ($logoSrc -ne $src) { $o = [IconKit]::Extract($src); if ($o) { $o.Save((Join-Path $dir '_source.png')) } }
        }
    }
    $ex = Join-Path $Root "extras\$($app.Id)"; if (Test-Path $ex) { Copy-Item (Join-Path $ex '*') $dir -Force }
    Set-Content $stamp $sig -Encoding ascii
    return $true
}
function Get-Looks($app) {
    Load-Kit; $l = @([IconKit]::Styles)
    $ex = Join-Path $Root "extras\$($app.Id)"; if (Test-Path $ex) { $l += @(Get-ChildItem $ex -Filter *.ico | ForEach-Object BaseName) }
    $l
}
# choices.json v2: the old blurple->pink look was renamed from 'gradient' to 'blurple-pink' when AMP's gradient took the name
function ConvertTo-V2($h) { if (-not $h.ContainsKey('_v')) { foreach ($k in @($h.Keys)) { if ($h[$k] -eq 'gradient') { $h[$k] = 'blurple-pink' } }; $h['_v'] = 2 }; $h }
function Read-Choices { $h = @{}; if (Test-Path $Choices) { (Get-Content $Choices -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } }; if ($h.Count) { $h = ConvertTo-V2 $h } else { $h['_v'] = 2 }; $h }
function Save-Choices($h) { ($h | ConvertTo-Json) | Set-Content $Choices -Encoding UTF8 }

$NotHere = '\\GHOST-SETUP[^\\]*\\|\\Backup(_previous|_download)?\\'   # never touch shortcuts saved inside a GHOST SETUP backup
function Get-AppLinks($app) {
    if (-not $app.Match -and -not $app.LinkName -and -not $app.Url) { return }
    $sh = New-Object -ComObject WScript.Shell
    $dirs = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
              [Environment]::GetFolderPath('CommonPrograms'), (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'),
              # hidden shortcuts Windows uses for the taskbar icon of RUNNING apps that aren't pinned (Steam, Battle.net...)
              (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\ImplicitAppShortcuts'))
    if ($app.Url) {   # web shortcuts (.url): Steam / Battle.net games on the desktop
        foreach ($f in (Get-ChildItem $dirs -Recurse -Filter *.url -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch $NotHere })) {
            $txt = Get-Content -LiteralPath $f.FullName -ErrorAction SilentlyContinue
            $u = ($txt | Where-Object { $_ -like 'URL=*' } | Select-Object -First 1); if (-not $u) { continue }; $u = $u.Substring(4)
            if (-not ($app.Url | Where-Object { $u -like $_ })) { continue }
            $file = ($txt | Where-Object { $_ -like 'IconFile=*' } | Select-Object -First 1); $idx = ($txt | Where-Object { $_ -like 'IconIndex=*' } | Select-Object -First 1)
            $lk = [pscustomobject]@{ FullName = $f.FullName; IconLocation = $(if ($file) { '{0},{1}' -f $file.Substring(9), $(if ($idx) { $idx.Substring(10) } else { 0 }) } else { ',0' }) }
            $lk | Add-Member ScriptMethod Save {
                $file, $idx = $this.IconLocation -split ',(?=-?\d+$)'
                $lines = @(Get-Content -LiteralPath $this.FullName | Where-Object { $_ -notlike 'IconFile=*' -and $_ -notlike 'IconIndex=*' })
                $at = [array]::IndexOf($lines, '[InternetShortcut]'); if ($at -lt 0) { $lines += '[InternetShortcut]'; $at = $lines.Count - 1 }
                $new = @(); if ($file) { $new += "IconFile=$file"; $new += "IconIndex=$([int]$idx)" }
                $lines = @($lines[0..$at]) + $new + @(if ($at + 1 -lt $lines.Count) { $lines[($at + 1)..($lines.Count - 1)] })
                Set-Content -LiteralPath $this.FullName $lines -Encoding Default
            }
            [pscustomobject]@{ Path = $f.FullName; Link = $lk }
        }
    }
    foreach ($f in (Get-ChildItem $dirs -Recurse -Filter *.lnk -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch $NotHere })) {
        $s = $sh.CreateShortcut($f.FullName); $full = "$($s.TargetPath) $($s.Arguments)"
        if ($app.LinkName -and $app.LinkName -contains $f.Name) { [pscustomobject]@{ Path = $f.FullName; Link = $s }; continue }
        if (-not $app.Match) { continue }
        if ($app.NoArgs -and $s.Arguments.Trim()) { continue }
        foreach ($m in $app.Match) { if ($s.TargetPath -like $m -or $full -like $m) { [pscustomobject]@{ Path = $f.FullName; Link = $s }; break } }
    }
}
function Get-OriginalIcon($app) { if ($app.Original) { return $app.Original }; $src = Get-IconSource $app; if ($src -like '*.ico') { "$src,0" } else { ",0" } }   # ",0" = the program's own icon
function Restart-Explorer { Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep -Milliseconds 800; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe } }
$script:NeedExplorer = $false

function Set-SpecialFolders([string]$look) {
    # Desktop, Documents, Downloads, Pictures, Music and Videos have their own icons. Windows 11 takes them from the
    # per-user CLSID DefaultIcon, so each gets ITS OWN icon recoloured there. 'original' removes our entries again.
    # first id = This PC entry, then the library / known-folder ids that carry the same icon
    $ids = [ordered]@{ Desktop   = @('{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}', '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}')
                       Documents = @('{d3162b92-9365-467a-956b-92703aca08af}', '{A8CDFF1C-4878-43be-B5FD-F8091C1C60D0}', '{FDD39AD0-238F-46AF-ADB4-6C85480369C7}')
                       Downloads = @('{088e3905-0323-4b02-9826-5d99428e115f}', '{374DE290-123F-4565-9164-39C4925E467B}')
                       Pictures  = @('{24ad3ad4-a569-4530-98e1-ab02f9417aa8}', '{3ADD1653-EB32-4cb0-BBD7-DFA0ABB5ACCA}', '{33E28130-4E1E-4676-835A-98395C3BC3BB}')
                       Music     = @('{3dfdf296-dbec-4fb4-81d1-6a3438bcf4de}', '{1CF1260C-4DD0-4ebb-811F-33C572699FDE}', '{4BD8D571-6D19-48D3-BE97-422220080E43}')
                       Videos    = @('{f86fa3ab-70d2-4fc7-9c99-fcbf05467f3a}', '{A0953C92-50DC-43bf-BE83-3742FED03C9C}', '{18989B1D-99B5-455B-841C-AB7C74E4DDFC}') }
    $sp = Join-Path $Root 'folders\special'; New-Item -ItemType Directory -Force $sp | Out-Null; $n = 0
    foreach ($name in $ids.Keys) {
      $ico = Join-Path $sp "$name-$look.ico"
      foreach ($cl in $ids[$name]) {
        $key = "HKCU:\Software\Classes\CLSID\$cl\DefaultIcon"
        $cur = if (Test-Path $key) { (Get-ItemProperty $key -ErrorAction SilentlyContinue).'(default)' } else { $null }
        if ($look -eq 'original') { if ($cur -like '*GhostIcons*') { Remove-Item $key -Force; $n++ }; continue }
        if (-not (Test-Path $ico)) {
            $src = (Get-ItemProperty "HKLM:\SOFTWARE\Classes\CLSID\$($ids[$name][0])\DefaultIcon" -ErrorAction SilentlyContinue).'(default)'; if (-not $src) { continue }
            $file, $idx = [Environment]::ExpandEnvironmentVariables($src) -split ',(?=-?\d+$)'
            Load-Kit; $bm = [IconKit]::Extract($file, [int]$idx); if (-not $bm) { continue }
            [IconKit]::SaveIco([IconKit]::Recolor($bm, $look), $ico)
        }
        if ($cur -ne "$ico,0") { New-Item $key -Force | Out-Null; Set-Item $key -Value "$ico,0"; $n++ }
      }
    }
    # zipped folders (.zip) and other archives Windows opens itself (.7z .rar .tar .gz): the zipper-folder icon
    $zico = Join-Path $sp "Zip-$look.ico"
    foreach ($progId in 'CompressedFolder', 'ArchiveFolder') {
        $key = "HKCU:\Software\Classes\$progId\DefaultIcon"
        $cur = if (Test-Path $key) { (Get-ItemProperty $key -ErrorAction SilentlyContinue).'(default)' } else { $null }
        if ($look -eq 'original') { if ($cur -like '*GhostIcons*') { Remove-Item $key -Force; $n++ }; continue }
        if (-not (Test-Path $zico)) {
            Load-Kit; $bm = [IconKit]::Extract("$env:SystemRoot\System32\zipfldr.dll", 0); if (-not $bm) { continue }
            [IconKit]::SaveIco([IconKit]::Recolor($bm, $look), $zico)
        }
        if ($cur -ne "$zico,0") { New-Item $key -Force | Out-Null; Set-Item $key -Value "$zico,0"; $n++ }
    }
    if ($n) { $script:NeedExplorer = $true }
    $n
}
function Set-AppIcon($app, [string]$look) {
    $ico = Join-Path (Join-Path $Root $app.Id) "$look.ico"
    switch (Get-Kind $app) {
        'folders' {   # every folder in Explorer (all users) - 'original' removes the override
            $want = if ($look -eq 'original') { $null } else { "$ico,0" }
            # Windows 11 draws folders that contain files with its own yellow preview picture, which ignores the folder icon.
            # 'Always show icons, never thumbnails' makes every folder use the chosen icon (photos/videos then show as icons too).
            $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; $keep = Join-Path $Root 'folders\iconsonly-before.txt'
            $io = (Get-ItemProperty $adv -Name IconsOnly -ErrorAction SilentlyContinue).IconsOnly
            if ($want) {
                if (-not (Test-Path $keep)) { New-Item -ItemType Directory -Force (Split-Path $keep) | Out-Null; Set-Content $keep "$io" -Encoding ascii }
                if ($io -ne 1) { Set-ItemProperty $adv IconsOnly 1 -Type DWord; $script:NeedExplorer = $true }
            } elseif (Test-Path $keep) {
                $prev = (Get-Content $keep -Raw).Trim(); if ($prev -eq '') { Remove-ItemProperty $adv -Name IconsOnly -ErrorAction SilentlyContinue } else { Set-ItemProperty $adv IconsOnly ([int]$prev) -Type DWord }
                Remove-Item $keep -Force; $script:NeedExplorer = $true
            }
            $sf = Set-SpecialFolders $look
            $now = (Get-ItemProperty $ShellIcons -Name '3' -ErrorAction SilentlyContinue).'3'
            if ($now -eq $want) { return $sf }
            if ($want) { New-Item $ShellIcons -Force | Out-Null; Set-ItemProperty $ShellIcons '3' $want; Set-ItemProperty $ShellIcons '4' $want }
            else { Remove-ItemProperty $ShellIcons -Name '3', '4' -ErrorAction SilentlyContinue }
            $script:NeedExplorer = $true; return 1
        }
        'thispc' {
            $want = if ($look -eq 'original') { $null } else { "$ico,0" }
            $now = (Get-ItemProperty $PcIconKey -ErrorAction SilentlyContinue).'(default)'
            if ($now -eq $want) { return 0 }
            if ($want) { New-Item $PcIconKey -Force | Out-Null; Set-Item $PcIconKey -Value $want } else { Remove-Item $PcIconKey -Force -ErrorAction SilentlyContinue }
            $script:NeedExplorer = $true; return 1
        }
        'recyclebin' {   # empty and full bin; the values Windows had are saved first and put back on 'original'
            $keep = Join-Path $Root 'recyclebin\original.json'
            $cur = Get-ItemProperty $BinIconKey -ErrorAction SilentlyContinue
            if ($look -eq 'original') {
                if (-not (Test-Path $keep)) { return 0 }
                $o = Get-Content $keep -Raw | ConvertFrom-Json
                foreach ($v in 'empty', 'full') { if ($o.$v) { Set-ItemProperty $BinIconKey $v $o.$v } }
                if ($o.def) { Set-Item $BinIconKey -Value $o.def }
                Remove-Item $keep -Force; $script:NeedExplorer = $true; return 1
            }
            $full = Join-Path (Join-Path $Root $app.Id) "$look-full.ico"
            if ($cur.empty -eq "$ico,0" -and $cur.full -eq "$full,0") { return 0 }
            if (-not (Test-Path $keep)) {
                $res = '%SystemRoot%\System32\imageres.dll'
                $o = @{ def   = if ($cur.'(default)' -and $cur.'(default)' -notlike '*GhostIcons*') { $cur.'(default)' } else { "$res,-55" }
                        empty = if ($cur.empty -and $cur.empty -notlike '*GhostIcons*') { $cur.empty } else { "$res,-55" }
                        full  = if ($cur.full -and $cur.full -notlike '*GhostIcons*') { $cur.full } else { "$res,-54" } }
                $o | ConvertTo-Json | Set-Content $keep -Encoding UTF8
            }
            if (-not (Test-Path $BinIconKey)) { New-Item $BinIconKey -Force | Out-Null }
            $isEmpty = (-not $cur.'(default)') -or ($cur.'(default)' -eq $cur.empty)
            Set-ItemProperty $BinIconKey empty "$ico,0"; Set-ItemProperty $BinIconKey full "$full,0"
            Set-Item $BinIconKey -Value $(if ($isEmpty) { "$ico,0" } else { "$full,0" })
            $script:NeedExplorer = $true; return 1
        }
    }
    $want = if ($look -eq 'original') { Get-OriginalIcon $app } else { "$ico,0" }
    $changed = 0; $sh = New-Object -ComObject WScript.Shell
    if ($app.Id -eq 'discord' -and $look -ne 'original') {   # Discord also gets a desktop shortcut + taskbar pin
        $exe = Join-Path $la 'Discord\Discord.exe'; $links = @(Get-AppLinks $app)
        $desk = [Environment]::GetFolderPath('Desktop'); $pin = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
        foreach ($d in $desk, $pin) { if ((Test-Path $exe) -and -not ($links | Where-Object { $_.Path -like "$d\*" })) {
            New-Item -ItemType Directory -Force $d | Out-Null; $s = $sh.CreateShortcut((Join-Path $d 'Discord.lnk'))
            $s.TargetPath = $exe; $s.Arguments = '--processStart Discord.exe'; $s.WorkingDirectory = Split-Path $exe; $s.IconLocation = $want; $s.Save(); $changed++ } }
    }
    if ($app.Desktop) {   # Store apps (Xbox) have no shortcut file to change: make a desktop one; 'original' removes it again
        $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) "$($app.Desktop).lnk"
        if ($look -eq 'original') { if (Test-Path $lnk) { if ($sh.CreateShortcut($lnk).Description -eq 'GHOST icon') { Remove-Item $lnk -Force; $changed++ } }; return $changed }
        if (-not (Test-Path $lnk)) { $s = $sh.CreateShortcut($lnk); $s.TargetPath = "$env:WINDIR\explorer.exe"; $s.Arguments = 'shell:AppsFolder\Microsoft.GamingApp_8wekyb3d8bbwe!Microsoft.Xbox.App'; $s.Description = 'GHOST icon'; $s.IconLocation = $want; $s.Save(); $changed++ }
    }
    $mem = $null; $memFile = Join-Path (Join-Path $Root $app.Id) 'originals.json'
    if ($app.Remember) { $mem = @{}; if (Test-Path $memFile) { (Get-Content $memFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $mem[$_.Name] = $_.Value } } }
    foreach ($l in @(Get-AppLinks $app)) {
        $w = $want
        if ($mem -ne $null) {
            if (-not $mem.ContainsKey($l.Path) -and $l.Link.IconLocation -notlike '*GhostIcons*') { $mem[$l.Path] = $l.Link.IconLocation }
            if ($look -eq 'original') { if ($mem.ContainsKey($l.Path)) { $w = $mem[$l.Path] } else { continue } }
        }
        if ($l.Link.IconLocation -ne $w) { try { $l.Link.IconLocation = $w; $l.Link.Save(); $changed++ } catch { Say "Could not change $($l.Path) ($($_.Exception.Message))" 'Yellow' } }
    }
    if ($mem -ne $null -and $mem.Count) { New-Item -ItemType Directory -Force (Split-Path $memFile) | Out-Null; $mem | ConvertTo-Json | Set-Content $memFile -Encoding UTF8 }
    return $changed
}function Update-Shell { Start-Process ie4uinit.exe -ArgumentList '-show' -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue }

function Register-RepairTask {
    Unregister-ScheduledTask -TaskName 'GHOST Discord icon' -Confirm:$false -ErrorAction SilentlyContinue   # older Discord-only version
    $vbs = Join-Path $Root 'repair-hidden.vbs'; $ps1 = Join-Path $Root 'App-Icons.ps1'
    Set-Content $vbs ('CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""' + $ps1 + '"" -Repair -Quiet", 0, True') -Encoding ascii
    $act = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$vbs`""
    $t1 = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"; $t1.Delay = 'PT2M'
    $t1.Repetition = (New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 30)).Repetition
    $pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest   # Highest: Steam/Epic shortcuts live in all-users folders
    $st = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 3) -StartWhenAvailable
    Register-ScheduledTask -TaskName $Task -Action $act -Trigger $t1 -Principal $pr -Settings $st -Force | Out-Null
}

# ------------------------------------------------------------------ picker
function Show-Picker {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing; [System.Windows.Forms.Application]::EnableVisualStyles()
    $apps = @(Get-InstalledApps); if (-not $apps) { Say 'None of the supported apps are installed' 'Yellow'; return $null }
    foreach ($a in $apps) { [void](Build-App $a) }
    $cur = Read-Choices; $sel = @{}; foreach ($a in $apps) { $sel[$a.Id] = if ($cur[$a.Id]) { $cur[$a.Id] } else { 'original' } }
    $looks = @([IconKit]::Styles); $extra = @{}; foreach ($a in $apps) { $extra[$a.Id] = @(Get-Looks $a | Where-Object { $looks -notcontains $_ }) }
    $cols = @('original') + $looks + @($extra.Values | ForEach-Object { $_ } | Select-Object -Unique)
    $cell = 62; $left = 170; $top = 96
    $f = New-Object Windows.Forms.Form; $f.Text = 'GHOST SETUP - app icons'; $f.BackColor = [Drawing.Color]::FromArgb(20, 20, 24); $f.ForeColor = [Drawing.Color]::White
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true; $f.Font = New-Object Drawing.Font 'Segoe UI', 9
    $hdr = New-Object Windows.Forms.Label; $hdr.Text = 'Pick a look per row - or click one in the ALL row to give everything the same look.'; $hdr.AutoSize = $true; $hdr.Location = '16,12'; $hdr.Font = New-Object Drawing.Font 'Segoe UI', 10, ([Drawing.FontStyle]::Bold); $f.Controls.Add($hdr)
    $tip = New-Object Windows.Forms.ToolTip
    $hl = [Drawing.Color]::FromArgb(180, 76, 255); $dim = [Drawing.Color]::FromArgb(45, 45, 52)
    $script:btn = @{}
    # column names
    for ($c = 0; $c -lt $cols.Count; $c++) { $lb = New-Object Windows.Forms.Label; $lb.Text = ($cols[$c] -replace '^ghost-', 'g-'); $lb.Font = New-Object Drawing.Font 'Segoe UI', 7; $lb.ForeColor = [Drawing.Color]::Silver
        $lb.Size = New-Object Drawing.Size ($cell - 2), 28; $lb.TextAlign = 'BottomCenter'; $lb.Location = New-Object Drawing.Point ($left + $c * $cell), ($top - 30); $f.Controls.Add($lb) }
    $rows = @(@{ Id = '*'; Name = 'ALL' }) + $apps
    for ($r = 0; $r -lt $rows.Count; $r++) {
        $a = $rows[$r]; $y = $top + $r * ($cell + 6) + $(if ($r -gt 0) { 10 } else { 0 })
        $nl = New-Object Windows.Forms.Label; $nl.Text = $a.Name; $nl.AutoSize = $false; $nl.Size = New-Object Drawing.Size ($left - 20), $cell; $nl.TextAlign = 'MiddleLeft'; $nl.Location = New-Object Drawing.Point 16, $y
        $nl.Font = New-Object Drawing.Font 'Segoe UI', 10, ([Drawing.FontStyle]::Bold); if ($r -eq 0) { $nl.ForeColor = $hl }; $f.Controls.Add($nl)
        for ($c = 0; $c -lt $cols.Count; $c++) {
            $look = $cols[$c]; $appId = $(if ($r -eq 0) { $apps[0].Id } else { $a.Id })
            if ($r -gt 0 -and $look -ne 'original' -and $looks -notcontains $look -and $extra[$a.Id] -notcontains $look) { continue }   # extra look this app does not have
            if ($r -eq 0 -and $looks -notcontains $look -and $look -ne 'original') { continue }
            $b = New-Object Windows.Forms.Button; $b.Size = New-Object Drawing.Size ($cell - 4), ($cell - 4); $b.Location = New-Object Drawing.Point ($left + $c * $cell), $y
            $b.FlatStyle = 'Flat'; $b.BackColor = [Drawing.Color]::FromArgb(28, 28, 34); $b.FlatAppearance.BorderColor = $dim; $b.FlatAppearance.BorderSize = 1; $b.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(50, 44, 66)
            $png = if ($look -eq 'original') { Join-Path (Join-Path $Root $appId) '_source.png' } else { Join-Path (Join-Path $Root $appId) "$look.png" }
            if ($r -eq 0 -and $look -eq 'original') { $b.Text = 'ORIG'; $b.Font = New-Object Drawing.Font 'Segoe UI', 7, ([Drawing.FontStyle]::Bold) }
            elseif (Test-Path $png) { $im = [Drawing.Image]::FromFile($png); $b.Image = New-Object Drawing.Bitmap $im, ($cell - 12), ($cell - 12); $im.Dispose() }
            $b.Tag = "$($a.Id)|$look"; $tip.SetToolTip($b, "$($a.Name): $look")
            $b.Add_Click({
                $id, $lk = $this.Tag -split '\|', 2
                $targets = if ($id -eq '*') { @($script:btn.Keys | ForEach-Object { ($_ -split '\|')[0] } | Where-Object { $_ -ne '*' } | Select-Object -Unique) } else { @($id) }
                foreach ($t in $targets) { $sel[$t] = $lk }
                foreach ($k in @($script:btn.Keys)) { $kid, $klk = $k -split '\|', 2; if ($kid -eq '*') { continue }
                    $on = ($sel[$kid] -eq $klk); $script:btn[$k].FlatAppearance.BorderColor = $(if ($on) { $hl } else { $dim }); $script:btn[$k].FlatAppearance.BorderSize = $(if ($on) { 3 } else { 1 }) }
            })
            $script:btn["$($a.Id)|$look"] = $b; $f.Controls.Add($b)
        }
    }
    foreach ($k in @($script:btn.Keys)) { $kid, $klk = $k -split '\|', 2; if ($kid -ne '*' -and $sel[$kid] -eq $klk) { $script:btn[$k].FlatAppearance.BorderColor = $hl; $script:btn[$k].FlatAppearance.BorderSize = 3 } }
    $yb = 8
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'Apply'; $ok.Size = '140,36'; $ok.FlatStyle = 'Flat'; $ok.BackColor = [Drawing.Color]::FromArgb(110, 50, 170); $ok.Font = New-Object Drawing.Font 'Segoe UI', 10, ([Drawing.FontStyle]::Bold)
    $ok.Location = New-Object Drawing.Point ($left + $cols.Count * $cell - 300), $yb; $ok.Add_Click({ $script:result = $sel; $f.Close() }); $f.Controls.Add($ok)
    $cn = New-Object Windows.Forms.Button; $cn.Text = 'Skip (no change)'; $cn.Size = '150,36'; $cn.FlatStyle = 'Flat'; $cn.BackColor = [Drawing.Color]::FromArgb(40, 40, 48)
    $cn.Location = New-Object Drawing.Point ($left + $cols.Count * $cell - 150), $yb; $cn.Add_Click({ $script:result = $null; $f.Close() }); $f.Controls.Add($cn)
    $full = $top + $rows.Count * ($cell + 6) + 30; $maxH = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height - 60
    $f.AutoScroll = $true; $f.ClientSize = New-Object Drawing.Size ($left + $cols.Count * $cell + 36), ([math]::Min($full, $maxH))
    $script:result = $null; [void]$f.ShowDialog(); return $script:result
}

# ------------------------------------------------------------------ main
if ($Repair) {
    $ch = Read-Choices; $n = 0
    foreach ($app in $Apps) { $lk = $ch[$app.Id]; if (-not $lk -or $lk -eq 'original' -or -not (Get-IconSource $app)) { continue }
        if (-not (Test-Path (Join-Path (Join-Path $Root $app.Id) "$lk.ico"))) { [void](Build-App $app) }
        $n += Set-AppIcon $app $lk }
    if ($n) { Update-Shell }
    exit 0
}

Install-Kit
# migrate the older Discord-only choice
$old = Join-Path $Root 'Discord\chosen.txt'; if ((Test-Path $old) -and -not (Test-Path $Choices)) { Save-Choices @{ discord = (Get-Content $old -Raw).Trim() } }

$plan = @{}
if ($Pick) { $plan = Show-Picker; if (-not $plan) { Say 'App icons: no change' 'DarkYellow'; return 'skip' } }
elseif ($All) { foreach ($a in Get-InstalledApps) { $plan[$a.Id] = $All } }
elseif ($Apply) { foreach ($pair in ($Apply -split '[,;]')) { $k, $v = $pair -split '=', 2; if ($k -and $v) { $plan[$k.Trim().ToLower()] = $v.Trim() } } }
else { Say 'Use -Pick, -All <look> or -Apply "app=look,..."' 'Yellow'; return }
$plan.Remove('_v')

$ch = Read-Choices; $done = @()
foreach ($app in $Apps) {
    if (-not $plan.ContainsKey($app.Id)) { continue }
    if (-not (Get-IconSource $app)) { Say "$($app.Name) is not installed - skipped" 'DarkYellow'; continue }
    $lk = $plan[$app.Id]
    if ($lk -ne 'original') { [void](Build-App $app); if (-not (Test-Path (Join-Path (Join-Path $Root $app.Id) "$lk.ico"))) { Say "$($app.Name): no look called '$lk'" 'Red'; continue } }
    $n = Set-AppIcon $app $lk; $ch[$app.Id] = $lk; $done += "$($app.Name)=$lk"
    Say "$($app.Name): $lk ($n change(s))" 'Green'
}
Save-Choices $ch; Update-Shell; if ($script:NeedExplorer) { Say 'Restarting Explorer so folders / This PC show the new look...' 'Cyan'; Restart-Explorer }
if ($ch.Keys | Where-Object { $_ -notlike '_*' -and $ch[$_] -ne 'original' }) { Register-RepairTask } else { Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue }
return ($done -join ', ')
