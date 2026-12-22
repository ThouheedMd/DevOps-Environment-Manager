<#
    DEvM - scripts/main.ps1
    Loads every module and defines Start-DEvM (interactive menu + command dispatcher).
    This file is DOT-SOURCED by the root main.ps1; do not run it directly.
#>

$script:DEvMScriptsDir = $PSScriptRoot
$script:DEvMExitCode = 0

foreach ($module in @('logging', 'security', 'config', 'dependencies', 'detection', 'installation', 'verification', 'reporting', 'management', 'history', 'doctor')) {
    . (Join-Path (Join-Path $script:DEvMScriptsDir 'common') "$module.ps1")
}
foreach ($flow in @('check-system', 'install-menu', 'verify-all', 'update-tools', 'uninstall-tools', 'diagnostics', 'explorer', 'manage-menu', 'menus')) {
    . (Join-Path $script:DEvMScriptsDir "$flow.ps1")
}

function Resolve-DEvMToolArgument {
    <#
    .SYNOPSIS
        Builds a selection from -Tool ids and/or -Profile. Accepts comma-separated values
        (needed when started with -File). Throws on unknown ids.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Tool = @(), [string]$Profile)
    $ids = @()
    foreach ($item in @($Tool | Where-Object { $_ })) {
        foreach ($t in @($item -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
            if (-not (Get-DEvMToolById -Config $Config -Id $t)) { throw "Unknown tool id: '$t'. Use 'search' or the category menu to find valid ids." }
            $ids += $t
        }
    }
    if ($Profile) { $ids += @(Get-DEvMProfileToolIds -Config $Config -ProfileName $Profile) }
    return @($ids | Select-Object -Unique)
}

function Start-DEvM {
    <#
    .SYNOPSIS
        Entry point used by main.ps1. Sets $script:DEvMExitCode (0 ok, 1 problems, 2 config error).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [string]$Command = 'menu',
        [string[]]$Tool = @(),
        [string]$Profile,
        [string]$Query,
        [string]$Path,
        [switch]$DryRun,
        [switch]$Execute,
        [switch]$Yes,
        [switch]$SaveReport,
        [switch]$Overwrite
    )
    $script:DEvMExitCode = 0

    try { $config = Import-DEvMConfig -Root $Root }
    catch {
        Write-Host "Cannot load configuration: $($_.Exception.Message)" -ForegroundColor Red
        $script:DEvMExitCode = 2
        return
    }
    if (@($config.Errors).Count -gt 0) {
        Write-Host 'Configuration errors found:' -ForegroundColor Red
        foreach ($e in $config.Errors) { Write-Host " - $e" -ForegroundColor Red }
        $script:DEvMExitCode = 2
        return
    }

    try {
        $logDir = Join-Path $Root ([string](Get-DEvMProp $config.Settings 'logDirectory' 'logs'))
        $level = [string](Get-DEvMProp $config.Settings 'logLevel' 'INFO')
        $logPath = Initialize-DEvMLog -LogDirectory $logDir -MinimumLevel $level
        Write-DEvMLog -Level INFO -Message "DEvM started (command: $Command). Log: $logPath" -NoConsole
    }
    catch { Write-Host "Warning: logging to file is unavailable: $($_.Exception.Message)" -ForegroundColor Yellow }

    if ($Command -ne 'menu') { foreach ($w in @($config.Warnings)) { Write-Host "Warning: $w" -ForegroundColor Yellow } }

    $settingsDry = [bool](Get-DEvMProp $config.Settings 'dryRunByDefault' $true)
    $effectiveDry = ($DryRun.IsPresent -or ((-not $Execute.IsPresent) -and $settingsDry))
    $bad = @('Failed', 'Blocked', 'Unverified')

    try {
        switch ($Command) {
            'check' {
                $r = Show-DEvMSystemCheck -Config $config
                if (@($r.Checks | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'verify' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                $null = Show-DEvMVerification -Config $config -Ids $ids
            }
            'inventory' { $null = Export-DEvMEnvironmentReport -Config $config }
            'plan' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                if ($ids.Count -eq 0) { Write-Host 'Give -Tool and/or -Profile.' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                else { $null = Show-DEvMPlan -Config $config -Selection $ids }
            }
            'install' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                if ($ids.Count -eq 0) { Write-Host 'Give -Tool and/or -Profile.' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                else {
                    if ($effectiveDry) { Write-Host 'Dry-run mode (add -Execute to really install).' -ForegroundColor Cyan }
                    $res = @(Start-DEvMInstallFlow -Config $config -Selection $ids -DryRun:$effectiveDry -Yes:$Yes -SaveReport:$SaveReport)
                    if (@($res | Where-Object { $bad -contains $_.Status }).Count -gt 0) { $script:DEvMExitCode = 1 }
                }
            }
            'update' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                if ($effectiveDry) { Write-Host 'Dry-run mode (add -Execute to really update).' -ForegroundColor Cyan }
                $res = @(Start-DEvMUpdateFlow -Config $config -DryRun:$effectiveDry -Ids $ids -Yes:$Yes)
                if (@($res | Where-Object { $bad -contains $_.Status }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'uninstall' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                if ($ids.Count -ne 1) { Write-Host 'Give exactly one -Tool to uninstall.' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                else {
                    if ($effectiveDry) { Write-Host 'Dry-run mode (add -Execute to really uninstall).' -ForegroundColor Cyan }
                    $res = @(Start-DEvMUninstallFlow -Config $config -DryRun:$effectiveDry -Id $ids[0] -Yes:$Yes)
                    if (@($res | Where-Object { $bad -contains $_.Status }).Count -gt 0) { $script:DEvMExitCode = 1 }
                }
            }
            'undo' {
                if ($effectiveDry) { Write-Host 'Dry-run mode (add -Execute to really uninstall).' -ForegroundColor Cyan }
                $res = @(Start-DEvMUndoFlow -Config $config -DryRun:$effectiveDry -Yes:$Yes)
                if (@($res | Where-Object { $bad -contains $_.Status }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'tree' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool -Profile $Profile)
                if ($ids.Count -eq 0) { $ids = @($config.Tools | ForEach-Object { [string]$_.id }) }
                foreach ($id in $ids) { Get-DEvMDependencyTreeLines -Tools $config.Tools -Id $id | ForEach-Object { Write-Host $_ } }
            }
            'path' { Get-DEvMPathReport | Format-Table -AutoSize | Out-Host }
            'backup' { $null = Start-DEvMBackupFlow -Config $config -IncludeUserConfigs }
            'restore' {
                if (-not $Path) { $null = Start-DEvMRestoreFlow -Config $config -ListOnly; Write-Host 'Restore one with: -Command restore -Path <backup folder name> (dry run unless -Execute; add -Overwrite to replace differing files).' }
                else {
                    $rows = @(Start-DEvMRestoreFlow -Config $config -Name $Path -DryRun:$effectiveDry -AllowOverwrite:$Overwrite -Yes:$Yes)
                    if (@($rows | Where-Object { $_.Status -eq 'Failed' }).Count -gt 0) { $script:DEvMExitCode = 1 }
                }
            }
            'profiles' {
                foreach ($p in $config.Profiles) {
                    $ids = @(Get-DEvMProfileToolIds -Config $config -ProfileName $p.name)
                    $tag = ''
                    if ($p.custom) { $tag = ' [custom]' }
                    Write-Host ("{0}{1}: {2}" -f $p.name, $tag, ($ids -join ', '))
                }
            }
            'search' {
                if (-not $Query) { Write-Host 'Give -Query <text>.' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                else { $null = Show-DEvMSearch -Config $config -Query $Query -NoPrompt }
            }
            'info' {
                $ids = @(Resolve-DEvMToolArgument -Config $config -Tool $Tool)
                if ($ids.Count -eq 0) { Write-Host 'Give -Tool <id>.' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                foreach ($id in $ids) { $null = Show-DEvMToolInfo -Config $config -Id $id }
            }
            'doctor' {
                $f = @(Show-DEvMDoctor -Config $config)
                if (@($f | Where-Object { $_.Severity -eq 'High' }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'readiness' { $null = Show-DEvMReadiness -Config $config }
            'audit' {
                $r = Start-DEvMFullAudit -Config $config -SaveReport:$SaveReport
                if (@($r.Audit | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'security' {
                $a = @(Show-DEvMSecurityAudit -Config $config)
                if (@($a | Where-Object { $_.Status -eq 'Fail' }).Count -gt 0) { $script:DEvMExitCode = 1 }
            }
            'history' { $null = Show-DEvMHistory -Config $config }
            'validate' {
                $v = Show-DEvMConfigValidation -Config $config
                if (@($v.Errors).Count -gt 0) { $script:DEvMExitCode = 2 }
            }
            'settings' {
                if ($Query -and $Query -match '^([A-Za-z]+)=(.*)$') { Start-DEvMChangeSettingFlow -Config $config -Name $Matches[1] -Value $Matches[2] }
                elseif ($Query) { Write-Host 'Use -Query name=value, for example -Query logLevel=DEBUG' -ForegroundColor Yellow; $script:DEvMExitCode = 1 }
                Show-DEvMSettings -Config $config
            }
            'menu' { Start-DEvMMenu -Config $config -DryRunDefault $effectiveDry }
            default { Write-Host "Unknown command '$Command'." -ForegroundColor Red; $script:DEvMExitCode = 1 }
        }
    }
    catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        Write-DEvMLog -Level ERROR -Message "Unhandled error in command '$Command': $($_.Exception.Message)" -NoConsole
        $script:DEvMExitCode = 1
    }
}
