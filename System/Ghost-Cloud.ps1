<#
    GHOST SPECTRE // BACKUP ON GITHUB
    -Upload    puts the "Backup" folder on GitHub, in a PRIVATE repo only you can see
    -Download  gets the newest one back (use it on a fresh Windows before "Restore")

    The backup holds your account picture, CoD settings and app settings, so it never goes in
    the public ghost-setup repo. It goes in <your GitHub name>/ghost-setup-backup (private),
    as a zip on a release (zips can be up to 2 GB there; normal repo files can't be over 100 MB).
#>
param([switch]$Upload, [switch]$Download, [switch]$NoPause)

$ErrorActionPreference = 'Continue'   # gh writes progress to stderr; failures are checked by exit code
$Root     = $PSScriptRoot
$RepoName = 'ghost-setup-backup'
$Keep     = 3          # how many backups to keep on GitHub (oldest are removed)

function Say([string]$t, [string]$c = 'Gray') { Write-Host "  $t" -ForegroundColor $c }
function Done { if (-not $NoPause) { Write-Host ''; Read-Host '  Press Enter to close' | Out-Null } }

# ------------------------------------------------------------------ GitHub CLI + sign-in
function Get-Gh {
    $gh = Get-Command gh -ErrorAction SilentlyContinue
    if ($gh) { return $gh.Source }
    foreach ($p in "$env:ProgramFiles\GitHub CLI\gh.exe", "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe", "$env:TEMP\ghost-gh\bin\gh.exe") {
        if (Test-Path $p) { return $p }
    }
    # Not installed: fetch the portable GitHub CLI (official release zip, nothing is installed, no winget needed)
    Say 'Getting GitHub CLI (needed to reach your private backup)...' Cyan
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        $rel = Invoke-RestMethod 'https://api.github.com/repos/cli/cli/releases/latest' -Headers @{ 'User-Agent' = 'ghost-setup' } -TimeoutSec 30
        $asset = $rel.assets | Where-Object { $_.name -like '*_windows_amd64.zip' } | Select-Object -First 1
        $zip = Join-Path $env:TEMP 'ghost-gh.zip'
        Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing -TimeoutSec 300
        Remove-Item "$env:TEMP\ghost-gh" -Recurse -Force -ErrorAction SilentlyContinue
        Expand-Archive $zip "$env:TEMP\ghost-gh" -Force
        Remove-Item $zip -Force -ErrorAction SilentlyContinue
    } catch {} finally { $ProgressPreference = $old }
    if (Test-Path "$env:TEMP\ghost-gh\bin\gh.exe") { return "$env:TEMP\ghost-gh\bin\gh.exe" }
    throw 'Could not get GitHub CLI - check the internet connection and try again.'
}

$script:TempLogin = $null
function Connect-Gh([string]$gh) {
    & $gh auth status *> $null
    if ($LASTEXITCODE -ne 0) {
        # Sign in just for this run, in a throw-away folder: removed again when we're done,
        # so your GitHub account is NOT left signed in on this PC (e.g. a friend's PC)
        $script:TempLogin = Join-Path $env:TEMP ('ghost-ghcfg-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Force $script:TempLogin | Out-Null
        $env:GH_CONFIG_DIR = $script:TempLogin
        Write-Host ''
        Say 'SIGN IN TO GITHUB (one time):' Yellow
        Say '  A code appears below. Easiest + safest: on YOUR phone go to  github.com/login/device' White
        Say '  and type the code there (no password typed on this PC). Then come back here.' White
        Say '  (Or press Enter when asked and sign in in the browser that opens.)' DarkGray
        Write-Host ''
        & $gh auth login --hostname github.com --git-protocol https --web --insecure-storage
        if ($LASTEXITCODE -ne 0) { throw 'GitHub sign-in did not finish.' }
    }
    $login = (& $gh api user --jq .login).Trim()
    if (-not $login) { throw 'Could not read your GitHub name.' }
    "$login/$RepoName"
}

function Disconnect-Temp([string]$gh) {
    if (-not $script:TempLogin) { return }
    & $gh auth logout --hostname github.com *> $null
    Remove-Item Env:\GH_CONFIG_DIR -ErrorAction SilentlyContinue
    Remove-Item $script:TempLogin -Recurse -Force -ErrorAction SilentlyContinue
    $script:TempLogin = $null
    Say 'Signed GitHub out again on this PC.' DarkGray
}
# ------------------------------------------------------------------ upload
function Invoke-Upload {
    $src = Join-Path $Root 'Backup'
    $mf  = Join-Path $src 'manifest.json'
    if (-not (Test-Path $mf)) { throw 'There is no backup yet - choose 1 in the menu first.' }
    $m = Get-Content $mf -Raw -ErrorAction Stop | ConvertFrom-Json
    $when = (Get-Item $mf).LastWriteTime
    try { $when = [datetime]$m.Created } catch {}
    $tag  = 'backup-' + $when.ToString('yyyyMMdd-HHmm')

    $gh = Get-Gh; $repo = Connect-Gh $gh
    & $gh repo view $repo *> $null
    if ($LASTEXITCODE -ne 0) {
        Say "Creating your PRIVATE repo $repo ..." Cyan
        & $gh repo create $repo --private --description 'Ghost Spectre PC backup (private). Restore it with GHOST SETUP, option 9.' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Could not create $repo." }
    }
    if ((& $gh repo view $repo --json isPrivate --jq .isPrivate).Trim() -ne 'true') {
        throw "$repo is PUBLIC - not uploading your backup there. Make it private on GitHub first."
    }
    # GitHub can't hold releases in an empty repo: give it a README first
    & $gh api "repos/$repo/commits?per_page=1" *> $null
    if ($LASTEXITCODE -ne 0) {
        $readme = "# Ghost Spectre PC backup (private)`n`nEach release holds one backup zip. On a new Windows: open GHOST SETUP, choose 9 (get my backup from GitHub), then 2 (restore).`n"
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($readme))
        & $gh api -X PUT "repos/$repo/contents/README.md" -f message='Add README' -f content=$b64 *> $null
        if ($LASTEXITCODE -ne 0) { throw "Could not set up $repo." }
    }
    & $gh release view $tag --repo $repo *> $null
    if ($LASTEXITCODE -eq 0) { Say "This backup ($tag) is already on GitHub - nothing to do." Green; return }

    $zip = Join-Path $env:TEMP "ghost-$tag.zip"
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Say 'Zipping the backup...' Cyan
    $7z = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, "$env:ProgramFiles\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z) { & $7z a -tzip -mx=5 $zip "$src\*" | Out-Null; if ($LASTEXITCODE -ne 0) { throw '7-Zip failed.' } }
    else { Compress-Archive -Path "$src\*" -DestinationPath $zip -CompressionLevel Optimal -ErrorAction Stop }
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    $mb = [math]::Round((Get-Item $zip).Length / 1MB)

    Say "Uploading $mb MB to $repo (private)..." Cyan
    $notes = "Backup from $($m.Computer), $($when.ToString('d MMMM yyyy h:mm tt')).`nSHA256: $hash"
    & $gh release create $tag $zip --repo $repo --title "Backup $($when.ToString('d MMM yyyy h:mm tt'))" --notes $notes | Out-Null
    $ok = $LASTEXITCODE -eq 0
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    if (-not $ok) { throw 'Upload failed (internet?). Your backup on this drive is fine - try again.' }

    # keep the newest few, remove older ones
    $old = @(& $gh release list --repo $repo --limit 100 --json tagName,createdAt --jq 'sort_by(.createdAt) | reverse | .[].tagName') | Where-Object { $_ -like 'backup-*' } | Select-Object -Skip $Keep
    foreach ($t in $old) { & $gh release delete $t --repo $repo --yes --cleanup-tag *> $null }
    Say "DONE - backup is on GitHub: https://github.com/$repo/releases (only you can see it)" Green
}

# ------------------------------------------------------------------ download
function Invoke-Download {
    $gh = Get-Gh; $repo = Connect-Gh $gh
    $tag = (& $gh release list --repo $repo --limit 1 --json tagName --jq '.[0].tagName' 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $tag) { throw "No backup found on GitHub ($repo). Upload one first (menu option 8 on your old PC)." }
    $tag = $tag.Trim()
    $body = (@(& $gh release view $tag --repo $repo --json body --jq .body) -join "`n")
    Say "Newest backup on GitHub: $tag" White
    Say (($body -split "`n")[0]) Gray

    $final = Join-Path $Root 'Backup'
    if (Test-Path (Join-Path $final 'manifest.json')) {
        Say 'This drive already has a backup. It will become the "older one" (and the current older one is removed).' Yellow
        if ((Read-Host '  Type Y and press Enter to replace it with the GitHub one').Trim().ToUpper() -ne 'Y') { Say 'Nothing changed.' Gray; return }
    }

    $tmp = Join-Path $env:TEMP 'ghost-backup-dl'
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory $tmp -ErrorAction Stop | Out-Null
    Say 'Downloading...' Cyan
    & $gh release download $tag --repo $repo --pattern '*.zip' --dir $tmp
    if ($LASTEXITCODE -ne 0) { throw 'Download failed (internet?). Nothing on this drive was changed.' }
    $zip = Get-ChildItem $tmp -Filter *.zip | Select-Object -First 1
    if ($body -match 'SHA256:\s*([0-9A-F]{64})') {
        if ((Get-FileHash $zip.FullName -Algorithm SHA256).Hash -ne $Matches[1]) { throw 'The download is damaged (checksum mismatch). Nothing on this drive was changed - try again.' }
        Say 'Download checked - intact.' Green
    }

    $stage = Join-Path $Root 'Backup_download'
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    Say 'Unpacking...' Cyan
    Expand-Archive -LiteralPath $zip.FullName -DestinationPath $stage -Force -ErrorAction Stop
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path (Join-Path $stage 'manifest.json'))) { Remove-Item $stage -Recurse -Force; throw 'The zip has no manifest.json - not a GHOST backup.' }

    $prev = Join-Path $Root 'Backup_previous'
    if (Test-Path $final) {
        if (Test-Path $prev) { Remove-Item $prev -Recurse -Force -ErrorAction Stop }
        Rename-Item $final 'Backup_previous' -ErrorAction Stop
    }
    Rename-Item $stage 'Backup' -ErrorAction Stop
    Say 'DONE - the GitHub backup is on this drive. Restore = option 2.' Green
}

try {
    if ($Upload) { Invoke-Upload } elseif ($Download) { Invoke-Download } else { Say 'Use -Upload or -Download.' Yellow }
} catch {
    Say "FAILED: $($_.Exception.Message)" Red
} finally {
    if ($script:TempLogin) { Disconnect-Temp (Get-Gh) }
}
Done
