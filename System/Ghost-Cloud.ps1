<#
    GHOST SPECTRE // BACKUP ON GITHUB - everyone has their OWN backup
    -Upload    puts this PC's backup on YOUR GitHub (signs in to GitHub once, in the browser, if needed).
               The GHOST SETUP owner's goes on the GHOST SETUP page; everyone else's on <their name>/ghost-backup (private).
    -Download  gets a backup: the one this PC used last, else the signed-in person's, else it asks whose
               (just Enter = the standard GHOST backup, no account needed).
    -Find      looks on this PC and any USB stick / other drive for a GHOST backup (folder or ghost-backup zip)
               and copies the newest one here. No internet needed.
    -Quiet     with -Upload: only upload if already signed in (used after "1 Backup"), never asks anything.
    -Owner X   with -Download: get X's backup.
#>
param([switch]$Find, [switch]$Upload, [switch]$Download, [switch]$NoPause, [switch]$Quiet, [string]$Owner, [string]$Tag = 'backup')

$ErrorActionPreference = 'Continue'   # gh writes progress to stderr; failures are checked by exit code
$Root = $PSScriptRoot
$Repo = 'tonyous/ghost-setup'
try { $c = Get-Content (Join-Path $Root 'update.json') -Raw | ConvertFrom-Json; if ($c.Repo) { $Repo = $c.Repo } } catch {}
$MainOwner = $Repo.Split('/')[0]
$OwnerFile = Join-Path $Root 'backup-owner.txt'   # whose backup this PC uses (not part of GHOST SETUP itself)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Say([string]$t, [string]$c = 'Gray') { Write-Host "  $t" -ForegroundColor $c }
function Done { if (-not $NoPause) { Write-Host ''; Read-Host '  Press Enter to close' | Out-Null } }
# where a person's backup lives: the GHOST SETUP owner's on the GHOST SETUP page, anyone else's in their own repo
function Get-BackupRepo([string]$who) { if ($who -ieq $MainOwner) { $Repo } else { "$who/ghost-backup" } }

function Find-Gh {
    $g = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $g) { foreach ($p in "$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe") { if (Test-Path $p) { $g = $p } } }
    $g
}
function Get-Gh {   # GitHub's own tool; installed by itself if missing
    $g = Find-Gh; if ($g) { return $g }
    Say 'Getting the GitHub tool (one time)...' Cyan
    $wg = (Get-Command winget -ErrorAction SilentlyContinue).Source
    if ($wg) { & $wg install --id GitHub.cli --exact --silent --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Null }
    $g = Find-Gh; if (-not $g) { throw 'Could not get the GitHub tool - check the internet and try again.' }
    $g
}
function Get-Login($gh) { if (-not $gh) { return '' }; (@(& $gh api user --jq .login 2>$null) -join '').Trim() }
function Connect-GitHub($gh, [string]$want) {   # one-time GitHub sign-in in the browser
    $who = Get-Login $gh
    if ($who -and (-not $want -or $who -ieq $want)) { return $who }
    Write-Host ''
    if ($want) { Say "Sign in to GitHub as '$want' (one time). Your browser opens - copy the code shown here into it." Yellow }
    else { Say 'Sign in to GitHub (one time - free account at github.com if you have none).' Yellow; Say 'Your browser opens - copy the code shown here into it.' Yellow }
    & $gh auth login --web --git-protocol https --hostname github.com
    $who = Get-Login $gh
    if (-not $who) { throw 'GitHub sign-in did not finish - try again.' }
    $who
}
# Loading bar:  [##########..........]  50%   580 / 1169 MB   11.2 MB/s   about 0:52 left
function Show-Bar([double]$done, [double]$total, [datetime]$start, [string]$unit = 'MB') {
    if ($total -le 0) { return }
    $pct = [math]::Min([double]1, [double]$done / [double]$total); $w = 30; $n = [int]($pct * $w)
    $secs = ((Get-Date) - $start).TotalSeconds
    $eta = if ($pct -gt 0.01 -and $secs -gt 2) { $left = $secs / $pct - $secs; 'about {0}:{1:D2} left' -f [int][math]::Floor($left / 60), [int]($left % 60) } else { 'working out time left...' }
    $speed = if ($secs -gt 1 -and $unit -eq 'MB') { '{0,5:N1} MB/s' -f ($done / $secs) } else { '' }
    $amount = if ($unit -eq 'MB') { '{0,5:N0} / {1:N0} MB' -f $done, $total } else { '' }
    $line = '  [' + ('#' * $n) + ('.' * ($w - $n)) + ']' + (' {0,3}%' -f [int]($pct * 100)) + "   $amount   $speed   $eta"
    $cw = try { [Console]::WindowWidth - 1 } catch { 120 }
    if ($line.Length -gt $cw) { $line = $line.Substring(0, $cw) }
    Write-Host ("`r" + $line.PadRight($cw)) -NoNewline -ForegroundColor Cyan
}

# Upload a file to a GitHub release with a loading bar (falls back to gh, no bar, if this way fails)
function Send-ReleaseFile($gh, [string]$target, [string]$file) {
    $token = (@(& $gh auth token 2>$null) -join '').Trim()
    $relId = (@(& $gh api "repos/$target/releases/tags/$Tag" --jq .id 2>$null) -join '').Trim()
    if (-not $token -or -not $relId) { return $false }
    $name = Split-Path $file -Leaf; $size = (Get-Item $file).Length
    $req = [Net.HttpWebRequest]::Create("https://uploads.github.com/repos/$target/releases/$relId/assets?name=$([uri]::EscapeDataString($name))")
    $req.Method = 'POST'; $req.ContentType = 'application/zip'; $req.ContentLength = $size
    $req.AllowWriteStreamBuffering = $false; $req.SendChunked = $false
    $req.Timeout = 3600000; $req.ReadWriteTimeout = 600000; $req.UserAgent = 'ghost-setup'
    $req.Headers.Add('Authorization', "token $token"); $req.Accept = 'application/vnd.github+json'
    $in = [IO.File]::OpenRead($file); $buf = New-Object byte[] (1MB); $sent = 0; $start = Get-Date; $last = [datetime]::MinValue
    try {
        $out = $req.GetRequestStream()
        while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $out.Write($buf, 0, $r); $sent += $r
            if (((Get-Date) - $last).TotalMilliseconds -ge 250) { Show-Bar ($sent / 1MB) ($size / 1MB) $start; $last = Get-Date }
        }
        $out.Close(); Show-Bar ($size / 1MB) ($size / 1MB) $start; Write-Host ''
        Say 'Checking it arrived...' DarkGray
        $resp = $req.GetResponse(); $resp.Close()
        return $true
    } catch {
        Write-Host ''; Say "This upload way failed ($($_.Exception.Message)) - trying GitHub's own tool..." Yellow
        & $gh release delete-asset $Tag $name --repo $target --yes *> $null   # half-sent leftover
        return $false
    } finally { $in.Close() }
}

function Save-Owner([string]$who) { if ($who) { Set-Content $OwnerFile $who -Encoding ascii } }

# ------------------------------------------------------------------ upload: to the signed-in person's own GitHub
function Invoke-Upload {
    $src = Join-Path $Root 'Backup'; $mf = Join-Path $src 'manifest.json'
    if (-not (Test-Path $mf)) { throw 'There is no backup yet - choose 1 first.' }
    $m = Get-Content $mf -Raw -ErrorAction Stop | ConvertFrom-Json
    $when = (Get-Item $mf).LastWriteTime; try { $when = [datetime]$m.Created } catch {}
    if ($Quiet) { $gh = Find-Gh; $who = Get-Login $gh; if (-not $who) { return } }   # after "1 Backup": only if already signed in
    else { $gh = Get-Gh; $who = Connect-GitHub $gh '' }
    $target = Get-BackupRepo $who
    Say "Your backup goes to: github.com/$target" Cyan

    if ($target -ne $Repo) {   # first time: make the person's own private backup spot
        & $gh repo view $target *> $null
        if ($LASTEXITCODE -ne 0) {
            & $gh repo create $target --private --add-readme --description 'My GHOST SETUP backup (private)' | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "Could not make github.com/$target." }
            Start-Sleep 3
        }
    }

    $name = 'ghost-backup-' + $when.ToString('yyyyMMdd-HHmm') + '.zip'
    $zip = Join-Path $env:TEMP $name
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Say 'Zipping the backup...' Cyan
    $7z = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, "$env:ProgramFiles\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z) {
        # 7-Zip reports its % to a file; show it as a loading bar
        $plog = Join-Path $env:TEMP 'ghost-zip-progress.txt'; Remove-Item $plog -Force -ErrorAction SilentlyContinue
        $p = Start-Process $7z -ArgumentList 'a', '-tzip', '-mx=5', '-bsp1', '-bso0', "`"$zip`"", "`"$src\*`"" -NoNewWindow -PassThru -RedirectStandardOutput $plog
        [void]$p.Handle   # keeps the exit code readable
        $start = Get-Date
        while (-not $p.HasExited) {
            Start-Sleep -Milliseconds 400
            $txt = try { [IO.File]::ReadAllText($plog) } catch { '' }
            $m = [regex]::Matches($txt, '(\d+)%'); if ($m.Count) { Show-Bar ([int]$m[$m.Count - 1].Groups[1].Value) 100 $start '%' }
        }
        $p.WaitForExit(); Show-Bar 100 100 $start '%'; Write-Host ''
        Remove-Item $plog -Force -ErrorAction SilentlyContinue
        if ($p.ExitCode -ne 0 -or -not (Test-Path $zip)) { throw '7-Zip failed.' }
    }
    else {
        $job = Start-Job { param($s, $z) Compress-Archive -Path "$s\*" -DestinationPath $z -CompressionLevel Optimal -ErrorAction Stop } -ArgumentList $src, $zip
        $start = Get-Date; $srcMB = [math]::Max(1, (Get-ChildItem $src -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1MB)
        while ($job.State -eq 'Running') {   # no % from Windows' zipper: estimate from the zip size (about 2:1)
            Start-Sleep -Milliseconds 500
            $now = if (Test-Path $zip) { (Get-Item $zip).Length / 1MB } else { 0 }
            Show-Bar ([math]::Min($now * 2, $srcMB * 0.99)) $srcMB $start
        }
        Receive-Job $job -ErrorAction Stop | Out-Null; Remove-Job $job; Show-Bar $srcMB $srcMB $start; Write-Host ''
    }

    & $gh release view $Tag --repo $target *> $null
    if ($LASTEXITCODE -ne 0) {
        & $gh release create $Tag --repo $target --title 'Backup' --latest=false --notes 'GHOST SETUP backup. On the new PC: open GHOST SETUP, press 2, Enter.' | Out-Null
        if ($LASTEXITCODE -ne 0) { Remove-Item $zip -Force -ErrorAction SilentlyContinue; throw 'Could not create the backup spot on GitHub.' }
    }
    Say "Uploading $([math]::Round((Get-Item $zip).Length / 1MB)) MB to GitHub..." Cyan
    $ok = Send-ReleaseFile $gh $target $zip
    if (-not $ok) {
        Say 'Uploading (no bar this way - it is working, please wait)...' DarkGray
        & $gh release upload $Tag $zip --repo $target --clobber | Out-Null
        $ok = $LASTEXITCODE -eq 0
    }
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    if (-not $ok) { throw 'Upload failed (internet?). Try again.' }
    # keep only the newest backup (removed only after the new one is safely up)
    foreach ($a in @(& $gh release view $Tag --repo $target --json assets --jq '.assets[].name') | Where-Object { $_ -like 'ghost-backup-*' -and $_ -ne $name }) {
        & $gh release delete-asset $Tag $a --repo $target --yes *> $null
    }
    Save-Owner $who
    Say "DONE - your backup is on GitHub ($who)." Green
}

# ------------------------------------------------------------------ find: a backup on a USB stick / any drive of this PC
function Test-GhostManifest([string]$mf) {
    try { $m = Get-Content -LiteralPath $mf -Raw -ErrorAction Stop | ConvertFrom-Json } catch { return $null }
    if (-not ($m.PSObject.Properties.Name -contains 'Created' -and $m.PSObject.Properties.Name -contains 'Computer' -and $m.PSObject.Properties.Name -contains 'GhostToolboxVersion')) { return $null }
    $when = [datetime]::MinValue; try { $when = [datetime]$m.Created } catch {}
    [pscustomobject]@{ When = $when; Pc = $m.Computer }
}
function Invoke-Find {
    Say 'Looking for a backup on this PC and any USB stick...' Cyan
    $mine = (Join-Path $Root 'Backup').TrimEnd('\')
    $skip = '\\(Windows|Program Files|Program Files \(x86\)|ProgramData|\$Recycle\.Bin|System Volume Information|Recovery|AppData|node_modules|\.git|XboxGames|SteamLibrary|steamapps|Battle\.net|Call of Duty)(\\|$)'
    $found = New-Object System.Collections.Generic.List[object]
    # every drive (USB sticks first), a few folders deep - quick, no full-disk crawl
    $roots = @(Get-CimInstance Win32_LogicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -in 2, 3 } | Sort-Object { if ($_.DriveType -eq 2) { 0 } else { 1 } } | ForEach-Object { $_.DeviceID + '\' })
    $roots += @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), (Join-Path $env:USERPROFILE 'Downloads'))
    foreach ($r in ($roots | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique)) {
        $depth = if ($r.Length -le 3) { 5 } else { 4 }
        foreach ($mf in Get-ChildItem -LiteralPath $r -Recurse -Depth $depth -Filter manifest.json -File -Force -ErrorAction SilentlyContinue) {
            if ($mf.FullName -match $skip -or $mf.DirectoryName.TrimEnd('\') -ieq $mine) { continue }
            if (-not (Test-Path (Join-Path $mf.DirectoryName 'files.json'))) { continue }
            $i = Test-GhostManifest $mf.FullName; if ($i) { $found.Add([pscustomobject]@{ Kind = 'folder'; Path = $mf.DirectoryName; When = $i.When; Pc = $i.Pc }) }
        }
        foreach ($z in Get-ChildItem -LiteralPath $r -Recurse -Depth $depth -Filter 'ghost-backup-*.zip' -File -Force -ErrorAction SilentlyContinue) {
            if ($z.FullName -match $skip) { continue }
            $w = [datetime]::MinValue; try { $w = [datetime]::ParseExact(($z.BaseName -replace '^ghost-backup-', ''), 'yyyyMMdd-HHmm', $null) } catch { $w = $z.LastWriteTime }
            $found.Add([pscustomobject]@{ Kind = 'zip'; Path = $z.FullName; When = $w; Pc = '' })
        }
    }
    $best = $found | Sort-Object When -Descending | Select-Object -First 1
    if (-not $best) { Say 'No backup found on this PC or a USB stick.' DarkGray; return $false }
    Say "Found a backup from $($best.When.ToString('d MMM yyyy, h:mm tt'))$(if ($best.Pc) { " ($($best.Pc))" }) at: $($best.Path)" Green

    $stage = Join-Path $Root 'Backup_download'
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    Say 'Copying it here...' Cyan
    if ($best.Kind -eq 'zip') { Expand-Archive -LiteralPath $best.Path -DestinationPath $stage -Force -ErrorAction Stop }
    else { robocopy $best.Path $stage /E /R:2 /W:2 /NFL /NDL /NJH /NJS /NP | Out-Null; if ($LASTEXITCODE -ge 8) { throw "Could not copy the backup from $($best.Path)." } }
    if (-not (Test-Path (Join-Path $stage 'manifest.json'))) { Remove-Item $stage -Recurse -Force; throw 'That is not a complete GHOST backup.' }
    $final = Join-Path $Root 'Backup'; $prev = Join-Path $Root 'Backup_previous'
    if (Test-Path $final) {
        if (Test-Path $prev) { Remove-Item $prev -Recurse -Force -ErrorAction Stop }
        Rename-Item $final 'Backup_previous' -ErrorAction Stop
    }
    Rename-Item $stage 'Backup' -ErrorAction Stop
    Say 'Backup ready.' Green
    return $true
}

# ------------------------------------------------------------------ download: this PC's person's backup
function Invoke-Download {
    $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        # whose? 1. asked for  2. the one this PC used before  3. whoever is signed in to GitHub here  4. ask (Enter = standard)
        $who = $Owner
        if (-not $who -and (Test-Path $OwnerFile)) { $who = (Get-Content $OwnerFile -Raw).Trim() }
        $fromLogin = $false
        if (-not $who) { $who = Get-Login (Find-Gh); $fromLogin = [bool]$who }
        if (-not $who) {
            Write-Host ''
            Say 'No backup found on this PC or a USB stick - getting one online.' Cyan
            Say 'Not sure what this means? Just press Enter (the standard GHOST setup, no account needed).' Gray
            Say 'Only if you saved your own backup online before: type your GitHub name.' DarkGray
            $a = Read-Host '  Enter = standard GHOST setup'
            $who = if ($a.Trim()) { $a.Trim().TrimStart('@') } else { $MainOwner }
        }
        $target = Get-BackupRepo $who

        $tmp = Join-Path $env:TEMP 'ghost-backup-dl'
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $tmp -ErrorAction Stop | Out-Null
        $zip = $null
        # public (the standard backup): no account, no sign-in
        $rel = $null
        try { $rel = Invoke-RestMethod "https://api.github.com/repos/$target/releases/tags/$Tag" -Headers @{ 'User-Agent' = 'ghost-setup' } -TimeoutSec 30 } catch {}
        if ($rel) {
            $asset = $rel.assets | Where-Object { $_.name -like 'ghost-backup-*.zip' } | Sort-Object name -Descending | Select-Object -First 1
            if (-not $asset) { throw "There is no backup on github.com/$target yet." }
            $zip = Join-Path $tmp $asset.name
            Say "Downloading $who's backup ($([math]::Round($asset.size / 1MB)) MB)..." Cyan
            $got = $false
            for ($i = 1; $i -le 3 -and -not $got; $i++) {   # retry a flaky connection by itself
                try { Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing -TimeoutSec 1800; $got = ((Get-Item $zip).Length -eq $asset.size) } catch { Start-Sleep 5 }
            }
            if (-not $got) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw 'Download failed - check the internet and try again.' }
        } else {
            # private (someone's own backup): sign in as that person once, then download
            $gh = Get-Gh
            if ($fromLogin) { & $gh repo view $target *> $null; if ($LASTEXITCODE -ne 0) { Say "$who has no backup of their own yet - using the standard GHOST backup." Yellow; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; & $PSCommandPath -Download -NoPause -Owner $MainOwner; return } }
            [void](Connect-GitHub $gh $who)
            Say "Downloading $who's backup..." Cyan
            & $gh release download $Tag --repo $target --pattern 'ghost-backup-*.zip' --dir $tmp --clobber
            $zip = Get-ChildItem $tmp -Filter 'ghost-backup-*.zip' | Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
            if (-not $zip -and $fromLogin) {   # signed in here but never saved a backup of their own: use the standard one
                Say "$who has no backup of their own yet - using the standard GHOST backup." Yellow
                Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
                & $PSCommandPath -Download -NoPause -Owner $MainOwner; return
            }
            if (-not $zip) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw "No backup found for '$who' (github.com/$target) - check the name, or press 1 on their PC first." }
        }

        $stage = Join-Path $Root 'Backup_download'
        Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
        Say 'Unpacking...' Cyan
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force -ErrorAction Stop
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path (Join-Path $stage 'manifest.json'))) { Remove-Item $stage -Recurse -Force; throw 'The download is not a GHOST backup.' }
        # a backup already on this drive is kept as the "older one"
        $final = Join-Path $Root 'Backup'; $prev = Join-Path $Root 'Backup_previous'
        if (Test-Path $final) {
            if (Test-Path $prev) { Remove-Item $prev -Recurse -Force -ErrorAction Stop }
            Rename-Item $final 'Backup_previous' -ErrorAction Stop
        }
        Rename-Item $stage 'Backup' -ErrorAction Stop
        Save-Owner $who
        Say "Backup downloaded ($who)." Green
    } finally { $ProgressPreference = $old }
}

try {
    if ($Find) { [void](Invoke-Find) } elseif ($Upload) { Invoke-Upload } elseif ($Download) { Invoke-Download } else { Say 'Use -Upload or -Download.' Yellow }
} catch {
    Say "FAILED: $($_.Exception.Message)" Red
}
Done
