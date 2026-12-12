<#
    GHOST SPECTRE // BACKUP ON GITHUB
    -Upload    (your PC)  zips the "Backup" folder and puts it on the GHOST SETUP GitHub page.
    -Download  (any PC)   downloads it. No account, no sign-in, no password, no questions.
#>
param([switch]$Upload, [switch]$Download, [switch]$NoPause, [string]$Tag = 'backup')

$ErrorActionPreference = 'Continue'   # gh writes progress to stderr; failures are checked by exit code
$Root = $PSScriptRoot
$Repo = 'tonyous/ghost-setup'
try { $c = Get-Content (Join-Path $Root 'update.json') -Raw | ConvertFrom-Json; if ($c.Repo) { $Repo = $c.Repo } } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Say([string]$t, [string]$c = 'Gray') { Write-Host "  $t" -ForegroundColor $c }
function Done { if (-not $NoPause) { Write-Host ''; Read-Host '  Press Enter to close' | Out-Null } }

# ------------------------------------------------------------------ upload (your PC - uses the GitHub sign-in already on it)
function Invoke-Upload {
    $src = Join-Path $Root 'Backup'; $mf = Join-Path $src 'manifest.json'
    if (-not (Test-Path $mf)) { throw 'There is no backup yet - choose 1 first.' }
    $m = Get-Content $mf -Raw -ErrorAction Stop | ConvertFrom-Json
    $when = (Get-Item $mf).LastWriteTime; try { $when = [datetime]$m.Created } catch {}
    $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $gh) { foreach ($p in "$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe") { if (Test-Path $p) { $gh = $p } } }
    if (-not $gh) { throw 'Uploading only works on your own PC (GitHub CLI is not on this one).' }
    # only the owner of the GHOST SETUP GitHub page can upload; on anyone else's PC just skip quietly
    if ((@(& $gh api user --jq .login 2>$null) -join '').Trim() -ne $Repo.Split('/')[0]) { return }

    $name = 'ghost-backup-' + $when.ToString('yyyyMMdd-HHmm') + '.zip'
    $zip = Join-Path $env:TEMP $name
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Say 'Zipping the backup...' Cyan
    $7z = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, "$env:ProgramFiles\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z) { & $7z a -tzip -mx=5 $zip "$src\*" | Out-Null; if ($LASTEXITCODE -ne 0) { throw '7-Zip failed.' } }
    else { Compress-Archive -Path "$src\*" -DestinationPath $zip -CompressionLevel Optimal -ErrorAction Stop }

    & $gh release view $Tag --repo $Repo *> $null
    if ($LASTEXITCODE -ne 0) {
        & $gh release create $Tag --repo $Repo --title 'Backup' --latest=false --notes 'GHOST SETUP backup. On the new PC: open GHOST SETUP, press 2, Enter.' | Out-Null
        if ($LASTEXITCODE -ne 0) { Remove-Item $zip -Force -ErrorAction SilentlyContinue; throw 'Could not create the backup spot on GitHub.' }
    }
    Say "Uploading $([math]::Round((Get-Item $zip).Length / 1MB)) MB..." Cyan
    & $gh release upload $Tag $zip --repo $Repo --clobber | Out-Null
    $ok = $LASTEXITCODE -eq 0
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    if (-not $ok) { throw 'Upload failed (internet?). Try again.' }
    # keep only the newest backup on GitHub (removed only after the new one is safely up)
    foreach ($a in @(& $gh release view $Tag --repo $Repo --json assets --jq '.assets[].name') | Where-Object { $_ -like 'ghost-backup-*' -and $_ -ne $name }) {
        & $gh release delete-asset $Tag $a --repo $Repo --yes *> $null
    }
    Say 'DONE - backup is on GitHub.' Green
}

# ------------------------------------------------------------------ download (any PC)
function Invoke-Download {
    $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        try { $rel = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/tags/$Tag" -Headers @{ 'User-Agent' = 'ghost-setup' } -TimeoutSec 30 }
        catch { throw 'Could not reach GitHub - check the internet and try again.' }
        $asset = $rel.assets | Where-Object { $_.name -like 'ghost-backup-*.zip' } | Sort-Object name -Descending | Select-Object -First 1
        if (-not $asset) { throw 'There is no backup on GitHub yet.' }

        $tmp = Join-Path $env:TEMP 'ghost-backup-dl'
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $tmp -ErrorAction Stop | Out-Null
        $zip = Join-Path $tmp $asset.name
        Say "Downloading your backup ($([math]::Round($asset.size / 1MB)) MB)..." Cyan
        $got = $false
        for ($i = 1; $i -le 3 -and -not $got; $i++) {   # retry a flaky connection by itself
            try { Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing -TimeoutSec 1800; $got = ((Get-Item $zip).Length -eq $asset.size) } catch { Start-Sleep 5 }
        }
        if (-not $got) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw 'Download failed - check the internet and try again.' }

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
        Say 'Backup downloaded.' Green
    } finally { $ProgressPreference = $old }
}

try {
    if ($Upload) { Invoke-Upload } elseif ($Download) { Invoke-Download } else { Say 'Use -Upload or -Download.' Yellow }
} catch {
    Say "FAILED: $($_.Exception.Message)" Red
}
Done
