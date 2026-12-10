<#
  Self-Test.ps1 - quick health check of GHOST SETUP. Changes nothing on this PC.
  Run it before uploading a change:   powershell -ExecutionPolicy Bypass -File System\Tools\Self-Test.ps1
    -DryRun   also run the restore in dry-run mode (needs admin, takes a few minutes)
  Exit code 0 = all passed.
#>
param([switch]$DryRun)
$Sys = Split-Path $PSScriptRoot; $Top = Split-Path $Sys
$fail = 0; $pass = 0
function Check([string]$name, [scriptblock]$test) {
    try { $r = & $test; if ($r -is [string] -and $r) { throw $r } ; $script:pass++; Write-Host "  PASS  $name" -ForegroundColor Green }
    catch { $script:fail++; Write-Host "  FAIL  $name" -ForegroundColor Red; Write-Host "        $($_.Exception.Message)" -ForegroundColor DarkGray }
}
$tmp = Join-Path $env:TEMP "ghost-selftest-$([guid]::NewGuid().ToString('N').Substring(0,6))"; New-Item -ItemType Directory -Force $tmp | Out-Null
Write-Host ''; Write-Host '  GHOST SETUP self-test' -ForegroundColor Magenta

# 1. every PowerShell script parses
foreach ($ps in Get-ChildItem $Top -Recurse -Include *.ps1 | Where-Object { $_.FullName -notmatch '\\(Backup|Backup_previous|Logs|\.git)\\' }) {
    Check "parses: $($ps.FullName.Substring($Top.Length + 1))" {
        $e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($ps.FullName, [ref]$null, [ref]$e)
        if ($e.Count) { "$($e[0].Message) (line $($e[0].Extent.StartLineNumber))" }
    }
}
# 2. every C# tool compiles
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
foreach ($cs in Get-ChildItem (Join-Path $Sys 'Tools') -Filter *.cs) {
    Check "compiles: $($cs.Name)" {
        $m = & $csc /nologo /target:library /r:System.Drawing.dll /r:System.Windows.Forms.dll "/out:$tmp\$($cs.BaseName).dll" $cs.FullName 2>&1
        if ($LASTEXITCODE) { (@($m) | Where-Object { $_ -match 'error' } | Select-Object -First 1) -as [string] }
    }
}
# 3. files the menu and restore rely on
Check 'menu files present' {
    $need = 'GHOST SETUP.bat', 'System\Menu.ps1', 'System\Ghost-Backup.ps1', 'System\Ghost-Restore.ps1', 'System\Update.ps1', 'System\update.json',
            'System\Tools\App-Icons.ps1', 'System\Tools\IconKit.cs', 'System\Tools\GhostEndTask.cs', 'System\Tools\GhostToolboxTray.cs'
    $miss = $need | Where-Object { -not (Test-Path (Join-Path $Top $_)) }; if ($miss) { "missing: $($miss -join ', ')" }
}
Check 'update.json is valid' { $c = Get-Content (Join-Path $Sys 'update.json') -Raw | ConvertFrom-Json; if (-not $c.Repo) { 'no Repo' } }
# 4. icon kit: app list is sane, and every look builds for folders / This PC / Recycle Bin / an app
$ai = Join-Path $Sys 'Tools\App-Icons.ps1'
Check 'app list: found, no duplicate ids' {
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($ai, [ref]$null, [ref]$null)
    $ids = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true) | ForEach-Object {
        foreach ($kv in $_.KeyValuePairs) { if ($kv.Item1.Extent.Text -eq 'Id') { $kv.Item2.Extent.Text.Trim("' ") } } })
    if ($ids.Count -lt 10) { "only $($ids.Count) apps found" }
    $dup = $ids | Group-Object | Where-Object Count -gt 1; if ($dup) { "duplicate id: $($dup.Name -join ', ')" }
}
$kitTest = @"
Add-Type -AssemblyName System.Drawing
Add-Type -Path '$Sys\Tools\IconKit.cs' -ReferencedAssemblies System.Drawing
`$n = [IconKit]::Styles.Count; `$bad = @()
if ([IconKit]::BuildFolders('$tmp\folders') -lt `$n) { `$bad += 'folders' }
if ([IconKit]::BuildPC('$tmp\thispc') -lt `$n) { `$bad += 'thispc' }
if ([IconKit]::BuildBin('$tmp\bin') -lt `$n) { `$bad += 'recyclebin' }
foreach (`$st in [IconKit]::Styles) { if (-not (Test-Path '$tmp\bin\' + `$st + '-full.ico')) { `$bad += "bin full `$st" } }
`$src = [IconKit]::Extract("`$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe")
foreach (`$st in [IconKit]::Styles) { `$b = [IconKit]::Recolor(`$src, `$st); if (`$b.Width -lt 16) { `$bad += "app `$st" } }
`$small = Get-ChildItem '$tmp' -Recurse -Filter *.ico | Where-Object Length -lt 500; if (`$small) { `$bad += "empty icons: `$(`$small.Count)" }
if (`$bad) { 'FAIL ' + (`$bad -join ', ') } else { 'OK' }
"@
Set-Content "$tmp\kit.ps1" $kitTest -Encoding UTF8
Check 'icon kit builds every look (folders, This PC, Recycle Bin, apps)' {
    $r = @(powershell -NoProfile -ExecutionPolicy Bypass -File "$tmp\kit.ps1" 2>&1)[-1]; if ($r -ne 'OK') { "$r" }
}
# 5. optional: full restore dry run (changes nothing)
if ($DryRun) {
    Check 'restore dry run finishes without script errors' {
        $log = "$tmp\dry.log"
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "& '$Sys\Ghost-Restore.ps1' -DryRun -Yes -NoPause *> '$log'"
        $errs = @(Select-String $log -Pattern 'ParserError|RuntimeException|is not recognized|Cannot bind|You cannot call a method')
        if ($errs) { "$($errs.Count) error(s), first: $($errs[0].Line.Trim())" }
    }
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ''
if ($fail) { Write-Host "  $fail failed, $pass passed" -ForegroundColor Red; exit 1 } else { Write-Host "  All $pass checks passed" -ForegroundColor Green; exit 0 }
