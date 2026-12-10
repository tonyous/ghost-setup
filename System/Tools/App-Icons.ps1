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

# id, name, icon source candidates, shortcut target patterns
$Apps = @(
    @{ Id = 'discord';   Name = 'Discord';          Icon = @("$la\Discord\app.ico");                                                                   Match = @("$la\Discord\*") }
    @{ Id = 'steam';     Name = 'Steam';            Icon = @("$pf86\Steam\steam.exe", "$pf\Steam\steam.exe");                                         Match = @('*\Steam\steam.exe') }
    @{ Id = 'epic';      Name = 'Epic Games';       Icon = @("$pf\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe", "$pf86\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe"); Match = @('*\EpicGamesLauncher.exe') }
    @{ Id = 'battlenet'; Name = 'Battle.net';       Icon = @("$pf86\Battle.net\Battle.net Launcher.exe", "$pf86\Battle.net\Battle.net.exe");          Match = @('*\Battle.net\Battle.net*.exe') }
    @{ Id = 'ubisoft';   Name = 'Ubisoft Connect';  Icon = @("$pf86\Ubisoft\Ubisoft Game Launcher\UbisoftConnect.exe", "$pf86\Ubisoft\Ubisoft Game Launcher\upc.exe"); Match = @('*\Ubisoft Game Launcher\*') }
    @{ Id = 'ea';        Name = 'EA app';           Icon = @("$pf\Electronic Arts\EA Desktop\EA Desktop\EADesktop.exe", "$pf\Electronic Arts\EA Desktop\EA Desktop\EALauncher.exe"); Match = @('*\Electronic Arts\EA Desktop\*') }
    @{ Id = 'gog';       Name = 'GOG Galaxy';       Icon = @("$pf86\GOG Galaxy\GalaxyClient.exe", "$pf\GOG Galaxy\GalaxyClient.exe");                Match = @('*\GOG Galaxy\GalaxyClient.exe') }
    @{ Id = 'riot';      Name = 'Riot Client';      Icon = @('C:\Riot Games\Riot Client\RiotClientServices.exe');                                     Match = @('*\Riot Client\RiotClientServices.exe') }
    @{ Id = 'rockstar';  Name = 'Rockstar Games';   Icon = @("$pf\Rockstar Games\Launcher\Launcher.exe", "$pf\Rockstar Games\Launcher\LauncherPatcher.exe"); Match = @('*\Rockstar Games\Launcher\*') }
)

function Say([string]$t, [string]$c = 'Gray') { if (-not $Quiet) { Write-Host "    $t" -ForegroundColor $c } }
function Get-IconSource($app) { foreach ($p in $app.Icon) { if (Test-Path $p) { return $p } }; $null }
function Get-InstalledApps { $Apps | Where-Object { Get-IconSource $_ } }

function Install-Kit {
    New-Item -ItemType Directory -Force $Root | Out-Null
    foreach ($f in 'App-Icons.ps1', 'IconKit.cs') { $src = Join-Path $PSScriptRoot $f; if ((Test-Path $src) -and ($PSScriptRoot -ne $Root)) { Copy-Item $src (Join-Path $Root $f) -Force } }
    $ex = Join-Path $PSScriptRoot 'AppIconExtras'; if ((Test-Path $ex) -and ($PSScriptRoot -ne $Root)) { Copy-Item $ex (Join-Path $Root 'extras') -Recurse -Force }
}
function Load-Kit {
    if ('IconKit' -as [type]) { return }
    Add-Type -AssemblyName System.Drawing
    $cs = Join-Path $Root 'IconKit.cs'; if (-not (Test-Path $cs)) { $cs = Join-Path $PSScriptRoot 'IconKit.cs' }
    Add-Type -Path $cs -ReferencedAssemblies System.Drawing
}
# builds (or rebuilds after an app update changed its icon) every look for one app
function Build-App($app) {
    $src = Get-IconSource $app; if (-not $src) { return $false }
    $dir = Join-Path $Root $app.Id; $stamp = Join-Path $dir '_source.txt'
    $sig = '{0}|{1}|{2}' -f $src, (Get-Item $src).Length, (Get-Item $src).LastWriteTimeUtc.Ticks
    $looks = @(Get-Looks $app)
    $have = (Test-Path $stamp) -and ((Get-Content $stamp -Raw).Trim() -eq $sig) -and -not ($looks | Where-Object { -not (Test-Path (Join-Path $dir "$_.ico")) })
    if ($have) { return $true }
    Load-Kit; [void][IconKit]::BuildAll($src, $dir)
    $ex = Join-Path $Root "extras\$($app.Id)"; if (Test-Path $ex) { Copy-Item (Join-Path $ex '*') $dir -Force }
    Set-Content $stamp $sig -Encoding ascii
    return $true
}
function Get-Looks($app) {
    Load-Kit; $l = @([IconKit]::Styles)
    $ex = Join-Path $Root "extras\$($app.Id)"; if (Test-Path $ex) { $l += @(Get-ChildItem $ex -Filter *.ico | ForEach-Object BaseName) }
    $l
}
function Read-Choices { $h = @{}; if (Test-Path $Choices) { (Get-Content $Choices -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } }; $h }
function Save-Choices($h) { ($h | ConvertTo-Json) | Set-Content $Choices -Encoding UTF8 }

function Get-AppLinks($app) {
    $sh = New-Object -ComObject WScript.Shell
    $dirs = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
              [Environment]::GetFolderPath('CommonPrograms'), (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'))
    foreach ($f in (Get-ChildItem $dirs -Recurse -Filter *.lnk -ErrorAction SilentlyContinue)) {
        $s = $sh.CreateShortcut($f.FullName)
        foreach ($m in $app.Match) { if ($s.TargetPath -like $m) { [pscustomobject]@{ Path = $f.FullName; Link = $s }; break } }
    }
}
function Get-OriginalIcon($app) { $src = Get-IconSource $app; if ($src -like '*.ico') { "$src,0" } else { ",0" } }   # ",0" = the program's own icon

function Set-AppIcon($app, [string]$look) {
    $want = if ($look -eq 'original') { Get-OriginalIcon $app } else { "$(Join-Path (Join-Path $Root $app.Id) "$look.ico"),0" }
    $changed = 0
    if ($app.Id -eq 'discord' -and $look -ne 'original') {   # Discord also gets a desktop shortcut + taskbar pin
        $exe = Join-Path $la 'Discord\Discord.exe'; $links = @(Get-AppLinks $app); $sh = New-Object -ComObject WScript.Shell
        $desk = [Environment]::GetFolderPath('Desktop'); $pin = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
        foreach ($d in $desk, $pin) { if ((Test-Path $exe) -and -not ($links | Where-Object { $_.Path -like "$d\*" })) {
            New-Item -ItemType Directory -Force $d | Out-Null; $s = $sh.CreateShortcut((Join-Path $d 'Discord.lnk'))
            $s.TargetPath = $exe; $s.Arguments = '--processStart Discord.exe'; $s.WorkingDirectory = Split-Path $exe; $s.IconLocation = $want; $s.Save(); $changed++ } }
    }
    foreach ($l in @(Get-AppLinks $app)) {
        if ($l.Link.IconLocation -ne $want) { try { $l.Link.IconLocation = $want; $l.Link.Save(); $changed++ } catch { Say "Could not change $($l.Path) ($($_.Exception.Message))" 'Yellow' } }
    }
    return $changed
}
function Update-Shell { Start-Process ie4uinit.exe -ArgumentList '-show' -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue }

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
    $cell = 62; $left = 150; $top = 70
    $f = New-Object Windows.Forms.Form; $f.Text = 'GHOST SETUP - app icons'; $f.BackColor = [Drawing.Color]::FromArgb(20, 20, 24); $f.ForeColor = [Drawing.Color]::White
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true; $f.Font = New-Object Drawing.Font 'Segoe UI', 9
    $hdr = New-Object Windows.Forms.Label; $hdr.Text = 'Click a look for each app - or click one in the ALL APPS row to give every app the same look.'; $hdr.AutoSize = $true; $hdr.Location = '16,12'; $hdr.Font = New-Object Drawing.Font 'Segoe UI', 10, ([Drawing.FontStyle]::Bold); $f.Controls.Add($hdr)
    $tip = New-Object Windows.Forms.ToolTip
    $hl = [Drawing.Color]::FromArgb(180, 76, 255); $dim = [Drawing.Color]::FromArgb(45, 45, 52)
    $script:btn = @{}
    # column names
    for ($c = 0; $c -lt $cols.Count; $c++) { $lb = New-Object Windows.Forms.Label; $lb.Text = ($cols[$c] -replace '^ghost-', 'g-'); $lb.Font = New-Object Drawing.Font 'Segoe UI', 7; $lb.ForeColor = [Drawing.Color]::Silver
        $lb.Size = New-Object Drawing.Size ($cell - 2), 28; $lb.TextAlign = 'BottomCenter'; $lb.Location = New-Object Drawing.Point ($left + $c * $cell), ($top - 30); $f.Controls.Add($lb) }
    $rows = @(@{ Id = '*'; Name = 'ALL APPS' }) + $apps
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
    $yb = $top + $rows.Count * ($cell + 6) + 24
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'Apply'; $ok.Size = '140,36'; $ok.FlatStyle = 'Flat'; $ok.BackColor = [Drawing.Color]::FromArgb(110, 50, 170); $ok.Font = New-Object Drawing.Font 'Segoe UI', 10, ([Drawing.FontStyle]::Bold)
    $ok.Location = New-Object Drawing.Point ($left + $cols.Count * $cell - 300), $yb; $ok.Add_Click({ $script:result = $sel; $f.Close() }); $f.Controls.Add($ok)
    $cn = New-Object Windows.Forms.Button; $cn.Text = 'Skip (no change)'; $cn.Size = '150,36'; $cn.FlatStyle = 'Flat'; $cn.BackColor = [Drawing.Color]::FromArgb(40, 40, 48)
    $cn.Location = New-Object Drawing.Point ($left + $cols.Count * $cell - 150), $yb; $cn.Add_Click({ $script:result = $null; $f.Close() }); $f.Controls.Add($cn)
    $f.ClientSize = New-Object Drawing.Size ($left + $cols.Count * $cell + 16), ($yb + 52)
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

$ch = Read-Choices; $done = @()
foreach ($app in $Apps) {
    if (-not $plan.ContainsKey($app.Id)) { continue }
    if (-not (Get-IconSource $app)) { Say "$($app.Name) is not installed - skipped" 'DarkYellow'; continue }
    $lk = $plan[$app.Id]
    if ($lk -ne 'original') { [void](Build-App $app); if (-not (Test-Path (Join-Path (Join-Path $Root $app.Id) "$lk.ico"))) { Say "$($app.Name): no look called '$lk'" 'Red'; continue } }
    $n = Set-AppIcon $app $lk; $ch[$app.Id] = $lk; $done += "$($app.Name)=$lk"
    Say "$($app.Name): $lk ($n shortcut(s) updated)" 'Green'
}
Save-Choices $ch; Update-Shell
if ($ch.Values | Where-Object { $_ -ne 'original' }) { Register-RepairTask } else { Unregister-ScheduledTask -TaskName $Task -Confirm:$false -ErrorAction SilentlyContinue }
return ($done -join ', ')
