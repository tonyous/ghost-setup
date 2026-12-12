<#
    GHOST SPECTRE // BACKUP ON GITHUB (password-locked)
    -Upload    (your PC)  zips the "Backup" folder, locks it with YOUR password (AES-256) and puts it
                          on the GHOST SETUP GitHub page. Needs your GitHub sign-in (already on your PC).
    -Download  (any PC)   downloads it - no GitHub account or sign-in - and asks for the password.

    The file is public but encrypted: without the password it is unreadable noise.
    Your password is never uploaded. On your PC it is remembered (Windows-protected, this user only)
    so later uploads don't ask again.
#>
param([switch]$Upload, [switch]$Download, [switch]$NoPause, [string]$Password, [string]$Tag = 'backup')

$ErrorActionPreference = 'Continue'   # gh writes progress to stderr; failures are checked by exit code
$Root    = $PSScriptRoot
$KeyFile = Join-Path $Root 'cloud-key.dat'            # your password, Windows-protected (never on GitHub)
$Repo    = 'tonyous/ghost-setup'
try { $c = Get-Content (Join-Path $Root 'update.json') -Raw | ConvertFrom-Json; if ($c.Repo) { $Repo = $c.Repo } } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Security

function Say([string]$t, [string]$c = 'Gray') { Write-Host "  $t" -ForegroundColor $c }
function Done { if (-not $NoPause) { Write-Host ''; Read-Host '  Press Enter to close' | Out-Null } }
function Get-Plain([Security.SecureString]$s) { [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }

# ------------------------------------------------------------------ AES-256 lock / unlock
# File: "GHOSTENC1" | salt 16 | iv 16 | AES-256-CBC data | HMAC-SHA256 32 (over everything before it)
$Magic = [Text.Encoding]::ASCII.GetBytes('GHOSTENC1')
function Get-Keys([string]$pw, [byte[]]$salt) {
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($pw, $salt, 300000, [Security.Cryptography.HashAlgorithmName]::SHA256)
    $k = $kdf.GetBytes(64); $kdf.Dispose()
    @{ Enc = [byte[]]$k[0..31]; Mac = [byte[]]$k[32..63] }
}
function Lock-File([string]$in, [string]$out, [string]$pw) {
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $salt = New-Object byte[] 16; $iv = New-Object byte[] 16; $rng.GetBytes($salt); $rng.GetBytes($iv)
    $k = Get-Keys $pw $salt
    $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = $k.Enc; $aes.IV = $iv
    $tmpOut = "$out.part"
    $fo = [IO.File]::Create($tmpOut)
    $fo.Write($Magic, 0, $Magic.Length); $fo.Write($salt, 0, 16); $fo.Write($iv, 0, 16)
    $cs = New-Object Security.Cryptography.CryptoStream($fo, $aes.CreateEncryptor(), 'Write')
    $fi = [IO.File]::OpenRead($in); $fi.CopyTo($cs); $fi.Close(); $cs.FlushFinalBlock(); $cs.Close()   # also closes $fo
    $aes.Dispose()
    # MAC over everything written so far, appended at the end
    $h = New-Object Security.Cryptography.HMACSHA256(, $k.Mac)
    $fr = [IO.File]::OpenRead($tmpOut); $mac = $h.ComputeHash($fr); $fr.Close()
    $fa = [IO.File]::Open($tmpOut, 'Append'); $fa.Write($mac, 0, 32); $fa.Close()
    Move-Item $tmpOut $out -Force
}
# returns $true, or $false when the password is wrong / the file is damaged (nothing written then)
function Unlock-File([string]$in, [string]$out, [string]$pw) {
    $fi = [IO.File]::OpenRead($in)
    try {
        $len = $fi.Length; if ($len -lt ($Magic.Length + 32 + 16 + 32)) { return $false }
        $head = New-Object byte[] ($Magic.Length + 32); [void]$fi.Read($head, 0, $head.Length)
        for ($i = 0; $i -lt $Magic.Length; $i++) { if ($head[$i] -ne $Magic[$i]) { return $false } }
        $salt = [byte[]]$head[$Magic.Length..($Magic.Length + 15)]; $iv = [byte[]]$head[($Magic.Length + 16)..($Magic.Length + 31)]
        $k = Get-Keys $pw $salt
        # check the MAC first: wrong password or damaged download -> stop before writing anything
        $h = New-Object Security.Cryptography.HMACSHA256(, $k.Mac)
        $fi.Position = 0; $buf = New-Object byte[] 1048576; $left = $len - 32
        while ($left -gt 0) { $n = $fi.Read($buf, 0, [int][Math]::Min($buf.Length, $left)); [void]$h.TransformBlock($buf, 0, $n, $null, 0); $left -= $n }
        [void]$h.TransformFinalBlock((New-Object byte[] 0), 0, 0)
        $want = New-Object byte[] 32; [void]$fi.Read($want, 0, 32)
        if ([Convert]::ToBase64String($h.Hash) -ne [Convert]::ToBase64String($want)) { return $false }
        # decrypt
        $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = $k.Enc; $aes.IV = $iv
        $fi.Position = $Magic.Length + 32; $fo = [IO.File]::Create($out)
        $cs = New-Object Security.Cryptography.CryptoStream($fo, $aes.CreateDecryptor(), 'Write')
        $left = $len - 32 - $fi.Position
        while ($left -gt 0) { $n = $fi.Read($buf, 0, [int][Math]::Min($buf.Length, $left)); $cs.Write($buf, 0, $n); $left -= $n }
        $cs.FlushFinalBlock(); $cs.Close(); $aes.Dispose()
        return $true
    } finally { $fi.Close() }
}

# ------------------------------------------------------------------ password (your PC)
function Get-SavedPassword {
    if ($Password) { return $Password }
    if (Test-Path $KeyFile) {
        try { return [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($KeyFile), $null, 'CurrentUser')) } catch {}
    }
    Write-Host ''
    Say 'Choose a password for your GitHub backup.' Yellow
    Say 'You type it on the new / friend''s PC to unlock the backup. Don''t lose it - it can''t be recovered.' Gray
    while ($true) {
        $a = Get-Plain (Read-Host '  Password' -AsSecureString)
        if ($a.Length -lt 6) { Say 'At least 6 characters, please.' Red; continue }
        $b = Get-Plain (Read-Host '  Same password again' -AsSecureString)
        if ($a -ne $b) { Say 'They don''t match - try again.' Red; continue }
        break
    }
    [IO.File]::WriteAllBytes($KeyFile, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($a), $null, 'CurrentUser'))
    Say 'Password remembered on this PC (Windows-protected) - you won''t be asked again here.' DarkGray
    $a
}

function Get-Gh {
    $gh = Get-Command gh -ErrorAction SilentlyContinue
    if ($gh) { return $gh.Source }
    foreach ($p in "$env:ProgramFiles\GitHub CLI\gh.exe", "${env:ProgramFiles(x86)}\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe") { if (Test-Path $p) { return $p } }
    throw 'Uploading needs GitHub CLI signed in on this PC (cli.github.com). Downloading does not.'
}

# ------------------------------------------------------------------ upload (your PC)
function Invoke-Upload {
    $src = Join-Path $Root 'Backup'; $mf = Join-Path $src 'manifest.json'
    if (-not (Test-Path $mf)) { throw 'There is no backup yet - choose 1 in the menu first.' }
    $m = Get-Content $mf -Raw -ErrorAction Stop | ConvertFrom-Json
    $when = (Get-Item $mf).LastWriteTime; try { $when = [datetime]$m.Created } catch {}
    $gh = Get-Gh
    & $gh auth status *> $null
    if ($LASTEXITCODE -ne 0) { & $gh auth login --hostname github.com --git-protocol https --web; if ($LASTEXITCODE -ne 0) { throw 'GitHub sign-in did not finish.' } }
    $pw = Get-SavedPassword

    $stamp = $when.ToString('yyyyMMdd-HHmm'); $name = "ghost-backup-$stamp.enc"
    $zip = Join-Path $env:TEMP "ghost-backup-$stamp.zip"; $enc = Join-Path $env:TEMP $name; $chk = "$zip.check"
    Remove-Item $zip, $enc, $chk -Force -ErrorAction SilentlyContinue
    Say 'Zipping the backup...' Cyan
    $7z = @((Get-Command 7z -ErrorAction SilentlyContinue).Source, "$env:ProgramFiles\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z) { & $7z a -tzip -mx=5 $zip "$src\*" | Out-Null; if ($LASTEXITCODE -ne 0) { throw '7-Zip failed.' } }
    else { Compress-Archive -Path "$src\*" -DestinationPath $zip -CompressionLevel Optimal -ErrorAction Stop }
    Say 'Locking it with your password (AES-256)...' Cyan
    Lock-File $zip $enc $pw
    # prove it unlocks before uploading
    if (-not (Unlock-File $enc $chk $pw) -or (Get-FileHash $chk).Hash -ne (Get-FileHash $zip).Hash) { Remove-Item $zip, $enc, $chk -Force -ErrorAction SilentlyContinue; throw 'Lock self-check failed - nothing uploaded.' }
    Remove-Item $zip, $chk -Force -ErrorAction SilentlyContinue

    & $gh release view $Tag --repo $Repo *> $null
    if ($LASTEXITCODE -ne 0) {
        & $gh release create $Tag --repo $Repo --title 'Backup (password-locked)' --latest=false --notes 'Password-locked GHOST SETUP backup. On the new PC: open GHOST SETUP, press 2 and Enter, type the password.' | Out-Null
        if ($LASTEXITCODE -ne 0) { Remove-Item $enc -Force -ErrorAction SilentlyContinue; throw 'Could not create the backup spot on GitHub.' }
    }
    $mb = [math]::Round((Get-Item $enc).Length / 1MB)
    Say "Uploading $mb MB..." Cyan
    & $gh release upload $Tag $enc --repo $Repo --clobber | Out-Null
    $ok = $LASTEXITCODE -eq 0
    Remove-Item $enc -Force -ErrorAction SilentlyContinue
    if (-not $ok) { throw 'Upload failed (internet?). Your backup on this drive is fine - try again.' }
    # remove older locked backups (only after the new one is safely up)
    $assets = @(& $gh release view $Tag --repo $Repo --json assets --jq '.assets[].name') | Where-Object { $_ -like 'ghost-backup-*.enc' -and $_ -ne $name }
    foreach ($a in $assets) { & $gh release delete-asset $Tag $a --repo $Repo --yes *> $null }
    Say "DONE - locked backup from $($when.ToString('d MMM yyyy h:mm tt')) is on GitHub." Green
    Say 'On a new / friend''s PC: GHOST SETUP, press 2, Enter, type the password.' Green
}

# ------------------------------------------------------------------ download (any PC, no sign-in)
function Invoke-Download {
    $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        try { $rel = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/tags/$Tag" -Headers @{ 'User-Agent' = 'ghost-setup' } -TimeoutSec 30 }
        catch { throw 'Could not reach GitHub, or no backup has been uploaded yet (menu 8 on your PC).' }
        $asset = $rel.assets | Where-Object { $_.name -like 'ghost-backup-*.enc' } | Sort-Object name -Descending | Select-Object -First 1
        if (-not $asset) { throw 'No backup has been uploaded yet (menu 8 on your PC).' }
        $stamp = $asset.name -replace '^ghost-backup-|\.enc$', ''
        try { Say ('Backup on GitHub: ' + [datetime]::ParseExact($stamp, 'yyyyMMdd-HHmm', $null).ToString('d MMMM yyyy, h:mm tt')) White } catch { Say "Backup on GitHub: $stamp" White }

        $final = Join-Path $Root 'Backup'
        if (Test-Path (Join-Path $final 'manifest.json')) {
            Say 'This drive already has a backup. It will become the "older one" (the current older one is removed).' Yellow
            if ((Read-Host '  Type Y and press Enter to replace it with the GitHub one').Trim().ToUpper() -ne 'Y') { Say 'Nothing changed.' Gray; return }
        }
        $tmp = Join-Path $env:TEMP 'ghost-backup-dl'
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $tmp -ErrorAction Stop | Out-Null
        $enc = Join-Path $tmp $asset.name; $zip = Join-Path $tmp 'backup.zip'
        Say "Downloading $([math]::Round($asset.size / 1MB)) MB..." Cyan
        try { Invoke-WebRequest $asset.browser_download_url -OutFile $enc -UseBasicParsing -TimeoutSec 1800 }
        catch { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw 'Download failed (internet?). Nothing on this drive was changed.' }

        $tries = 0
        while ($true) {
            $pw = if ($Password) { $Password } else { Get-Plain (Read-Host '  Type the backup password and press Enter' -AsSecureString) }
            Say 'Unlocking...' Cyan
            if (Unlock-File $enc $zip $pw) { Say 'Unlocked + checked - intact.' Green; break }
            Remove-Item $zip -Force -ErrorAction SilentlyContinue
            $tries++
            if ($Password -or $tries -ge 5) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw 'Wrong password (or damaged download). Nothing on this drive was changed.' }
            Say 'Wrong password - try again.' Red
        }

        $stage = Join-Path $Root 'Backup_download'
        Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
        Say 'Unpacking...' Cyan
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force -ErrorAction Stop
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path (Join-Path $stage 'manifest.json'))) { Remove-Item $stage -Recurse -Force; throw 'The download has no manifest.json - not a GHOST backup.' }
        $prev = Join-Path $Root 'Backup_previous'
        if (Test-Path $final) {
            if (Test-Path $prev) { Remove-Item $prev -Recurse -Force -ErrorAction Stop }
            Rename-Item $final 'Backup_previous' -ErrorAction Stop
        }
        Rename-Item $stage 'Backup' -ErrorAction Stop
        Say 'DONE - the backup is on this drive.' Green
    } finally { $ProgressPreference = $old }
}

try {
    if ($Upload) { Invoke-Upload } elseif ($Download) { Invoke-Download } else { Say 'Use -Upload or -Download.' Yellow }
} catch {
    Say "FAILED: $($_.Exception.Message)" Red
}
Done
