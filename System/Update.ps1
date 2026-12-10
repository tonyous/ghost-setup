<#
  Update.ps1 - gets the newest GHOST SETUP scripts from GitHub.
  Only the scripts/tools are replaced. Your backups (System\Backup, Backup_previous) and Logs are never touched.
    -Check   only say whether an update is waiting (used by the menu header)
#>
param([switch]$Check)
$Sys  = $PSScriptRoot
$Top  = Split-Path $Sys
$Cfg  = Join-Path $Sys 'update.json'          # which GitHub repo (on GitHub too)
$Ver  = Join-Path $Sys 'update-installed.txt' # which version this PC has (local only)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not (Test-Path $Cfg)) { if (-not $Check) { Write-Host '    No GitHub repo set up for updates (System\update.json missing).' -ForegroundColor Yellow }; return }
$conf = Get-Content $Cfg -Raw | ConvertFrom-Json
$repo = $conf.Repo; $branch = if ($conf.Branch) { $conf.Branch } else { 'main' }
$gh = Get-Command gh -ErrorAction SilentlyContinue

# newest commit on GitHub (public repo: plain web request; private repo: needs 'gh auth login' on this PC)
function Get-Latest {
    try { return (Invoke-RestMethod "https://api.github.com/repos/$repo/commits/$branch" -Headers @{ 'User-Agent' = 'ghost-setup' } -TimeoutSec 8) } catch {}
    if ($gh) { try { $j = & $gh.Source api "repos/$repo/commits/$branch" 2>$null; if ($LASTEXITCODE -eq 0) { return ($j | ConvertFrom-Json) } } catch {} }
    $null
}
$latest = Get-Latest
if (-not $latest) {
    if (-not $Check) { Write-Host "    Could not reach github.com/$repo (no internet, or the repo is private and this PC is not logged in to GitHub)." -ForegroundColor Red }
    return
}
$newSha = $latest.sha; $have = if (Test-Path $Ver) { (Get-Content $Ver -Raw).Trim() } else { '' }
if ($Check) { if ($newSha -ne $have) { return 'available' } else { return 'current' } }

Write-Host ''
Write-Host "    GitHub:  $repo ($branch)" -ForegroundColor Gray
Write-Host "    Newest:  $($newSha.Substring(0,7))  $($latest.commit.message.Split("`n")[0])" -ForegroundColor Gray
Write-Host "    Yours:   $(if ($have) { $have.Substring(0,7) } else { 'unknown' })" -ForegroundColor Gray
if ($newSha -eq $have) { Write-Host '    You already have the newest version.' -ForegroundColor Green; return }

$tmp = Join-Path $env:TEMP "ghost-update-$([guid]::NewGuid().ToString('N').Substring(0,8))"
New-Item -ItemType Directory -Force $tmp | Out-Null
$zip = Join-Path $tmp 'src.zip'
Write-Host '    Downloading...' -ForegroundColor Cyan
$ok = $false
try { Invoke-WebRequest "https://codeload.github.com/$repo/zip/$newSha" -OutFile $zip -UseBasicParsing -TimeoutSec 60; $ok = $true } catch {}
if (-not $ok -and $gh) { cmd /c "`"$($gh.Source)`" api repos/$repo/zipball/$newSha > `"$zip`"" ; $ok = (Test-Path $zip) -and (Get-Item $zip).Length -gt 1000 }
if (-not $ok) { Write-Host '    Download failed - nothing was changed.' -ForegroundColor Red; Remove-Item $tmp -Recurse -Force; return }

Expand-Archive $zip (Join-Path $tmp 'x') -Force
$src = Get-ChildItem (Join-Path $tmp 'x') -Directory | Select-Object -First 1
if (-not $src -or -not (Test-Path (Join-Path $src.FullName 'System\Menu.ps1'))) { Write-Host '    The download does not look like GHOST SETUP - nothing was changed.' -ForegroundColor Red; Remove-Item $tmp -Recurse -Force; return }

# check the new version before touching anything: every script must parse, every C# tool must compile
Write-Host '    Checking the new version...' -ForegroundColor Cyan
$bad = @()
foreach ($ps in Get-ChildItem $src.FullName -Recurse -Include *.ps1) {
    $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($ps.FullName, [ref]$null, [ref]$e)
    if ($e.Count) { $bad += "$($ps.Name): $($e[0].Message) (line $($e[0].Extent.StartLineNumber))" }
}
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (Test-Path $csc) {
    foreach ($cs in Get-ChildItem (Join-Path $src.FullName 'System\Tools') -Filter *.cs -ErrorAction SilentlyContinue) {
        $out = Join-Path $tmp "$($cs.BaseName).dll"
        $msg = & $csc /nologo /target:library /r:System.Drawing.dll /r:System.Windows.Forms.dll "/out:$out" $cs.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { $bad += "$($cs.Name): $((@($msg) | Where-Object { $_ -match 'error' } | Select-Object -First 1))" }
    }
}
if ($bad) {
    Write-Host '    The new version has errors, so it was NOT installed - you keep the version you have:' -ForegroundColor Red
    $bad | Select-Object -First 5 | ForEach-Object { Write-Host "      $_" -ForegroundColor DarkGray }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; return
}

# keep a copy of the current scripts in case the new ones misbehave
$keep = Join-Path $Sys 'Logs\before-update'
robocopy $Top $keep /MIR /XD (Join-Path $Sys 'Backup') (Join-Path $Sys 'Backup_previous') (Join-Path $Sys 'Logs') (Join-Path $Top '.git') /NFL /NDL /NJH /NJS /NP | Out-Null
# copy the new scripts in; backups and logs are excluded both ways
robocopy $src.FullName $Top /E /XD Backup Backup_previous Logs .git .github /XF update-installed.txt .gitignore /NFL /NDL /NJH /NJS /NP | Out-Null
$rc = $LASTEXITCODE
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($rc -ge 8) {   # half-copied: put the old version straight back
    robocopy $keep $Top /E /NFL /NDL /NJH /NJS /NP | Out-Null
    Write-Host "    Copy failed (robocopy $rc) - your previous version was put back, nothing changed." -ForegroundColor Red; return
}

Set-Content $Ver $newSha -Encoding ascii
# the app icon kit also runs from C:\Tools\GhostIcons - refresh it there too
$gi = 'C:\Tools\GhostIcons'
if (Test-Path $gi) { foreach ($f in 'App-Icons.ps1', 'IconKit.cs') { Copy-Item (Join-Path $Sys "Tools\$f") $gi -Force -ErrorAction SilentlyContinue } }
Write-Host "    Updated to $($newSha.Substring(0,7)). Old scripts saved in System\Logs\before-update." -ForegroundColor Green
'updated'
