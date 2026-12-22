<#
.SYNOPSIS
    End-to-end smoke test: runs every DEvM feature that is safe to run and prints PASS/FAIL.

.DESCRIPTION
    Changes NOTHING on your system except files inside this project (logs\, reports\, backups\).
    It never installs, updates or uninstalls anything (installs run as dry runs only).

    Run from the project folder:
        .\tests\smoke-test.ps1
        .\tests\smoke-test.ps1 -SkipPester     # skip the Pester suite

    A result file is written to reports\smoke-test-<time>.txt. Send me that file if anything fails.
#>
[CmdletBinding()]
param([switch]$SkipPester)

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath
$ps = (Get-Process -Id $PID).Path
$mainScript = Join-Path $root 'main.ps1'
$results = New-Object System.Collections.Generic.List[object]

function Add-Result {
    param([string]$Name, [bool]$Pass, [string]$Detail = '')
    $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass; Detail = $Detail })
    if ($Pass) { Write-Host ('[PASS] ' + $Name) -ForegroundColor Green }
    else { Write-Host ('[FAIL] ' + $Name + '  ' + $Detail) -ForegroundColor Red }
}

function Invoke-Main {
    # Runs main.ps1 in a child PowerShell so exit codes and screen output can be checked.
    param([string[]]$MainArgs = @(), [string]$InputText = '')
    if ($InputText) {
        $out = $InputText | & $ps -NoProfile -ExecutionPolicy Bypass -File $mainScript @MainArgs 2>&1
    }
    else {
        $out = & $ps -NoProfile -ExecutionPolicy Bypass -File $mainScript @MainArgs 2>&1
    }
    $code = $LASTEXITCODE
    $text = (@($out | ForEach-Object { "$_" }) -join "`n")
    return [pscustomobject]@{ ExitCode = $code; Text = $text }
}

function Test-Run {
    param([string]$Name, [string[]]$MainArgs, [string]$Expect, [int[]]$ExitCode = @(0), [string]$InputText = '', [string]$Forbid = '')
    try {
        $r = Invoke-Main -MainArgs $MainArgs -InputText $InputText
        $ok = ($ExitCode -contains $r.ExitCode) -and ($r.Text -match $Expect)
        if ($ok -and $Forbid -and ($r.Text -match $Forbid)) { $ok = $false }
        $detail = ''
        if (-not $ok) {
            $tail = (($r.Text -split "`n") | Select-Object -Last 6) -join ' | '
            $detail = "exit=$($r.ExitCode) expected=$($ExitCode -join '/') pattern='$Expect' output tail: $tail"
        }
        Add-Result -Name $Name -Pass $ok -Detail $detail
    }
    catch { Add-Result -Name $Name -Pass $false -Detail $_.Exception.Message }
}

Write-Host ''
Write-Host '=== DEvM smoke test (changes nothing outside this project) ===' -ForegroundColor Cyan
Write-Host "PowerShell: $($PSVersionTable.PSVersion)   Project: $root"
Write-Host ''

# --- 1. Configuration loads and validates (in-process)
try {
    . (Join-Path $root 'scripts\main.ps1')
    $cfg = Import-DEvMConfig -Root $root
    Add-Result 'Config loads without validation errors' (@($cfg.Errors).Count -eq 0) (@($cfg.Errors) -join '; ')
    Add-Result 'Manifest has 14 categories, 47 tools and at least 7 profiles' ((@($cfg.Categories).Count -eq 14) -and (@($cfg.Tools).Count -eq 47) -and (@($cfg.Profiles).Count -ge 7)) "found $(@($cfg.Categories).Count)/$(@($cfg.Tools).Count)/$(@($cfg.Profiles).Count)"
    $order = @(Resolve-DEvMDependencies -Tools $cfg.Tools -Ids @('minikube'))
    Add-Result 'Dependency order: wsl2 < docker < minikube' (($order.IndexOf('wsl2') -lt $order.IndexOf('docker')) -and ($order.IndexOf('docker') -lt $order.IndexOf('minikube'))) ($order -join ',')
    Add-Result 'Secret redaction works' ((Protect-DEvMSecret 'password=abc123 token: ghp_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx') -notmatch 'abc123|ghp_x') ''
    Add-Result 'Unsafe identifiers are rejected' (-not (Test-DEvMSafeIdentifier -Value 'Git.Git; calc' -Kind winget)) ''
}
catch { Add-Result 'Config and engine load' $false $_.Exception.Message }

# --- 2. Commands (child processes)
Test-Run 'Command: check'        @('-Command', 'check')                      'Result: \d+ failed'
Test-Run 'Command: profiles'     @('-Command', 'profiles')                   'Beginner DevOps'
Test-Run 'Command: tree'         @('-Command', 'tree', '-Tool', 'minikube')  'Docker'
Test-Run 'Command: plan'         @('-Command', 'plan', '-Tool', 'minikube')  'Installation plan'
Test-Run 'Command: install (dry run only)' @('-Command', 'install', '-Tool', 'git') 'Dry-run mode' 0 '' 'Type .yes. to install'
Test-Run 'Command: verify'       @('-Command', 'verify', '-Tool', 'git')     'Healthy: \d+ of 1'
Test-Run 'Command: inventory'    @('-Command', 'inventory')                  'Report saved'
Test-Run 'Command: path'         @('-Command', 'path')                       '.' 0
Test-Run 'Command: backup'       @('-Command', 'backup')                     'Backup created'
Test-Run 'Unknown tool is rejected cleanly' @('-Command', 'plan', '-Tool', 'not-a-tool') 'Unknown tool id' 1

Test-Run 'Command: update (dry run)'    @('-Command', 'update', '-Tool', 'git')           'Update manager' @(0, 1)
Test-Run 'Command: uninstall (dry run)' @('-Command', 'uninstall', '-Tool', 'github-cli') 'Uninstall manager' @(0, 1)
Test-Run 'Command: undo (dry run)'      @('-Command', 'undo')                              'Undo last installation run' @(0, 1)
Test-Run 'Command: restore (list)'      @('-Command', 'restore')                           'Restore configuration'
Test-Run 'Command: search'              @('-Command', 'search', '-Query', 'git')           'found'
Test-Run 'Command: info'                @('-Command', 'info', '-Tool', 'git')              'Category:'
Test-Run 'Command: readiness'           @('-Command', 'readiness')                         'Score: \d+/100'
Test-Run 'Command: doctor'              @('-Command', 'doctor')                            'Environment Doctor' @(0, 1)
Test-Run 'Command: security'            @('-Command', 'security')                          'Security audit' @(0, 1)
Test-Run 'Command: audit'               @('-Command', 'audit')                             'Complete environment audit' @(0, 1)
Test-Run 'Command: history'             @('-Command', 'history')                           'Installation history'
Test-Run 'Command: validate'            @('-Command', 'validate')                          'valid'
Test-Run 'Command: settings'            @('-Command', 'settings')                          'dryRunByDefault'
Test-Run 'Comma-separated -Tool values' @('-Command', 'plan', '-Tool', 'git,vscode')       'Installation plan'

# --- 3. Interactive menu driven by piped input
Test-Run 'Menu: header and exit'                      @() 'Platform:.*PowerShell:' 0 "0`n"
Test-Run 'Menu: empty selection shows a message'      @() 'No tools selected' 0 "1`n2`n0`n0`n"
Test-Run 'Menu: select GitHub CLI, review the plan'   @() 'GitHub CLI' 0 "2`n1`n3`n2`n`n0`n0`n1`n1`n0`n0`n"
Test-Run 'Menu: dry-run install of a selection'       @() '--- Results ---' 0 "2`n1`n3`n2`n`n0`n0`n1`n2`ny`nn`n0`n0`n" 'Type .yes. to install'
Test-Run 'Menu: Tool Explorer search'                 @() 'found' 0 "2`n2`ngit`n`n0`n0`n"
Test-Run 'Menu: settings view'                        @() 'dryRunByDefault' 0 "9`n1`n0`n0`n"
Test-Run 'Menu: reports and history screens'          @() 'Installation history' 0 "8`n1`n3`n0`n0`n"

# --- 4. Files produced
$logs = @(Get-ChildItem -Path (Join-Path $root 'logs') -Filter 'devm-*.log' -ErrorAction SilentlyContinue)
Add-Result 'Log files were written' ($logs.Count -gt 0) "found $($logs.Count)"
$reports = @(Get-ChildItem -Path (Join-Path $root 'reports') -Filter 'devm-*.md' -ErrorAction SilentlyContinue)
Add-Result 'Report files were written' ($reports.Count -gt 0) "found $($reports.Count)"
$leak = @($logs + $reports | Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match 'password=\w|ghp_[A-Za-z0-9]{20}' })
Add-Result 'No secrets in logs or reports' ($leak.Count -eq 0) ''

# --- 5. Pester suite
if (-not $SkipPester) {
    try {
        $r = & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Pester.Tests.ps1') 2>&1
        $code = $LASTEXITCODE
        $summary = @($r | ForEach-Object { "$_" } | Where-Object { $_ -match 'Tests Passed' }) | Select-Object -Last 1
        Add-Result 'Pester unit + integration tests' ($code -eq 0) "$summary (exit code $code)"
    }
    catch { Add-Result 'Pester unit + integration tests' $false $_.Exception.Message }
}

# --- Summary
$pass = @($results | Where-Object { $_.Pass }).Count
$fail = $results.Count - $pass
Write-Host ''
Write-Host "=== $pass passed, $fail failed, $($results.Count) total ===" -ForegroundColor Cyan
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$reportDir = Join-Path $root 'reports'
if (-not (Test-Path $reportDir)) { New-Item -ItemType Directory -Path $reportDir -Force | Out-Null }
$file = Join-Path $reportDir "smoke-test-$stamp.txt"
$lines = @("DEvM smoke test $stamp", "PowerShell $($PSVersionTable.PSVersion)", '')
foreach ($x in $results) { $lines += ('{0}  {1}  {2}' -f $(if ($x.Pass) { 'PASS' } else { 'FAIL' }), $x.Name, $x.Detail) }
$lines += @('', "$pass passed, $fail failed")
[System.IO.File]::WriteAllText($file, ($lines -join [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Result file: $file"
if ($fail -gt 0) { exit 1 } else { exit 0 }
