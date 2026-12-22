<#
    DEvM - scripts/menus.ps1
    Grouped interactive menus with a status header. The selection lives in $script:DEvMSelection
    and the last health scan in $script:DEvMHealthCache (diagnostics.ps1).
#>

$script:DEvMSelection = @()
$script:DEvMHeaderInfo = $null

function Get-DEvMHeaderInfo {
    # Platform / PowerShell / WSL facts, gathered once per menu session.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    if ($null -eq $script:DEvMHeaderInfo) {
        $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
        $sys = Get-DEvMSystemInfo
        $wsl = Get-DEvMWslState -Distro $distro
        $wslText = 'not installed'
        if ($wsl.WslInstalled) {
            $wslText = 'installed'
            if ($wsl.UbuntuInstalled) { $wslText += ", $distro present" }
        }
        $script:DEvMHeaderInfo = [pscustomobject]@{
            Platform = "$($sys.OSCaption) (build $($sys.OSBuild))"
            PowerShell = "$($sys.PowerShellVersion) ($($sys.PowerShellEdition))"
            Wsl = $wslText
        }
    }
    return $script:DEvMHeaderInfo
}

function Show-DEvMBanner {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $version = [string](Get-DEvMProp $Config.Settings 'projectVersion' '')
    $h = Get-DEvMHeaderInfo -Config $Config
    Write-Host ''
    Write-Host "=== DevOps Environment Manager (DEvM) $version ===" -ForegroundColor Cyan
    Write-Host 'INSTALL . CONFIGURE . VERIFY . MANAGE' -ForegroundColor DarkCyan
    Write-Host ("Platform: {0}  |  PowerShell: {1}  |  WSL: {2}" -f $h.Platform, $h.PowerShell, $h.Wsl)
    $custom = @($Config.Profiles | Where-Object { $_.custom }).Count
    Write-Host ("Tools: {0}  |  Categories: {1}  |  Profiles: {2} ({3} custom)  |  Selected: {4}" -f @($Config.Tools).Count, @($Config.Categories).Count, @($Config.Profiles).Count, $custom, @($script:DEvMSelection).Count)
    if ($null -eq $script:DEvMHealthCache) { Write-Host 'Environment health: not scanned yet (use Diagnostics > Health check)' -ForegroundColor DarkGray }
    else {
        $r = Get-DEvMReadiness -Results @($script:DEvMHealthCache)
        Write-Host ("Environment health: {0}/100 ({1}) - {2} healthy, {3} need attention, {4} not installed" -f $r.Score, $r.Rating, $r.Healthy, $r.Unhealthy, $r.Missing)
    }
    Write-Host 'Feature status: documentation\tools-checklist.md' -ForegroundColor DarkGray
}

function Read-DEvMMenuChoice {
    [CmdletBinding()]
    param([string]$Prompt = 'Choose an option')
    $c = Read-Host $Prompt
    if ($null -eq $c) { return '0' }
    return $c.Trim()
}

function Invoke-DEvMMenuAction {
    # Runs one menu action; an error is shown and logged but never ends the menu.
    [CmdletBinding()]
    param([Parameter(Mandatory)][scriptblock]$Action, [string]$Label = 'action')
    try { & $Action }
    catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        Write-DEvMLog -Level ERROR -Message "Menu action '$Label' failed: $($_.Exception.Message)" -NoConsole
    }
}

function Start-DEvMManagementMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [bool]$DryRunDefault = $true)
    while ($true) {
        Write-Host ''
        Write-Host '--- Environment Management ---' -ForegroundColor Cyan
        Write-Host ' 1) Review installation plan'
        Write-Host ' 2) Install selected tools'
        Write-Host ' 3) Update tools'
        Write-Host ' 4) Uninstall a tool'
        Write-Host ' 5) Undo last installation run'
        Write-Host ' 6) Verify tools'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "management $c" -Action {
            switch ($c) {
                '1' { $null = Show-DEvMPlan -Config $Config -Selection @($script:DEvMSelection) }
                '2' { $null = Start-DEvMInstallFlow -Config $Config -Selection @($script:DEvMSelection) -AskDryRun }
                '3' { $null = Start-DEvMUpdateFlow -Config $Config -DryRun:(Read-DEvMYesNo -Prompt 'Dry run only?' -Default $true) }
                '4' { $null = Start-DEvMUninstallFlow -Config $Config -DryRun:(Read-DEvMYesNo -Prompt 'Dry run only?' -Default $true) }
                '5' { $null = Start-DEvMUndoFlow -Config $Config -DryRun:(Read-DEvMYesNo -Prompt 'Dry run only?' -Default $true) }
                '6' {
                    if (@($script:DEvMSelection).Count -gt 0 -and (Read-DEvMYesNo -Prompt 'Verify only the selected tools?' -Default $true)) { $null = Show-DEvMVerification -Config $Config -Ids @($script:DEvMSelection) }
                    else { $script:DEvMHealthCache = @(Show-DEvMVerification -Config $Config) }
                }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMExplorerMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Tool Explorer ---' -ForegroundColor Cyan
        Write-Host ' 1) Browse categories and select tools'
        Write-Host ' 2) Search tools'
        Write-Host ' 3) Tool information'
        Write-Host ' 4) Show current selection'
        Write-Host ' 5) Clear selection'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "explorer $c" -Action {
            switch ($c) {
                '1' { $script:DEvMSelection = @(Show-DEvMCategoryMenu -Config $Config -Selection @($script:DEvMSelection)) }
                '2' { $script:DEvMSelection = @(Show-DEvMSearch -Config $Config -Selection @($script:DEvMSelection)) }
                '3' {
                    $id = (Read-Host 'Tool id (see search or categories)').Trim()
                    if ($id) { $null = Show-DEvMToolInfo -Config $Config -Id $id }
                }
                '4' { Show-DEvMSelection -Config $Config -Selection @($script:DEvMSelection) }
                '5' { $script:DEvMSelection = @(); Write-Host 'Selection cleared.' }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMProfilesMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Environment Profiles ---' -ForegroundColor Cyan
        Write-Host ' 1) Add a profile to the selection'
        Write-Host ' 2) Save current selection as a custom profile'
        Write-Host ' 3) Delete a custom profile'
        Write-Host ' 4) Export custom profiles'
        Write-Host ' 5) Import profiles'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "profiles $c" -Action {
            switch ($c) {
                '1' { $script:DEvMSelection = @(Show-DEvMProfileMenu -Config $Config -Selection @($script:DEvMSelection)) }
                '2' { Start-DEvMSaveProfileFlow -Config $Config -Selection @($script:DEvMSelection) }
                '3' { Start-DEvMDeleteProfileFlow -Config $Config }
                '4' { Start-DEvMExportProfilesFlow -Config $Config }
                '5' { $null = Start-DEvMImportProfilesFlow -Config $Config }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMDiagnosticsMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- System Diagnostics ---' -ForegroundColor Cyan
        Write-Host ' 1) System compatibility check'
        Write-Host ' 2) Health check (verify all tools)'
        Write-Host ' 3) Environment Doctor'
        Write-Host ' 4) Readiness score'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "diagnostics $c" -Action {
            switch ($c) {
                '1' { $null = Show-DEvMSystemCheck -Config $Config }
                '2' { $script:DEvMHealthCache = @(Show-DEvMVerification -Config $Config) }
                '3' { $null = Show-DEvMDoctor -Config $Config -Results @(Get-DEvMHealthResults -Config $Config -Refresh) }
                '4' { $null = Show-DEvMReadiness -Config $Config -Results @(Get-DEvMHealthResults -Config $Config -Refresh) }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMDependencyMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Dependency Management ---' -ForegroundColor Cyan
        Write-Host ' 1) Dependency tree of selection'
        Write-Host ' 2) Conflict detection'
        Write-Host ' 3) Validate configuration'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "dependencies $c" -Action {
            switch ($c) {
                '1' {
                    if (@($script:DEvMSelection).Count -eq 0) { Write-Host 'Nothing selected yet.' -ForegroundColor Yellow }
                    else { foreach ($id in @($script:DEvMSelection)) { Get-DEvMDependencyTreeLines -Tools $Config.Tools -Id $id | ForEach-Object { Write-Host $_ } } }
                }
                '2' { $null = Show-DEvMConflicts -Config $Config -Results @(Get-DEvMHealthResults -Config $Config) }
                '3' { $null = Show-DEvMConfigValidation -Config $Config }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMSecurityMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Security Center ---' -ForegroundColor Cyan
        Write-Host ' 1) Security audit'
        Write-Host ' 2) PATH report (read-only)'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "security $c" -Action {
            switch ($c) {
                '1' { $null = Show-DEvMSecurityAudit -Config $Config }
                '2' { Get-DEvMPathReport | Format-Table -AutoSize | Out-Host }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMConfigMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Configuration Management ---' -ForegroundColor Cyan
        Write-Host ' 1) Back up configuration'
        Write-Host ' 2) Restore configuration from a backup'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "config $c" -Action {
            switch ($c) {
                '1' {
                    $inc = Read-DEvMYesNo -Prompt 'Also include ~/.gitconfig and ~/.ssh/config (never keys)?' -Default $false
                    $null = Start-DEvMBackupFlow -Config $Config -IncludeUserConfigs:$inc
                }
                '2' { $null = Start-DEvMRestoreFlow -Config $Config }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMReportsMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Reports & History ---' -ForegroundColor Cyan
        Write-Host ' 1) Installation history'
        Write-Host ' 2) Save environment report'
        Write-Host ' 3) Show saved reports'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "reports $c" -Action {
            switch ($c) {
                '1' { $null = Show-DEvMHistory -Config $Config }
                '2' { $null = Export-DEvMEnvironmentReport -Config $Config }
                '3' { $null = Show-DEvMSavedReports -Config $Config }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMSettingsMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    while ($true) {
        Write-Host ''
        Write-Host '--- Settings & Preferences ---' -ForegroundColor Cyan
        Write-Host ' 1) View settings'
        Write-Host ' 2) Change a setting'
        Write-Host ' 0) Back'
        $c = Read-DEvMMenuChoice
        Invoke-DEvMMenuAction -Label "settings $c" -Action {
            switch ($c) {
                '1' { Show-DEvMSettings -Config $Config }
                '2' { Show-DEvMSettings -Config $Config; Start-DEvMChangeSettingFlow -Config $Config }
                '0' { }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
        if ($c -eq '0') { return }
    }
}

function Start-DEvMMenu {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [bool]$DryRunDefault = $true)
    $script:DEvMSelection = @()
    $script:DEvMHeaderInfo = $null
    foreach ($w in @($Config.Warnings)) { Write-Host "Warning: $w" -ForegroundColor Yellow }
    while ($true) {
        Show-DEvMBanner -Config $Config
        Write-Host ' 1) Environment Management   (plan, install, update, uninstall, undo, verify)'
        Write-Host ' 2) Tool Explorer            (browse, search, info, selection)'
        Write-Host ' 3) Environment Profiles     (built-in and custom)'
        Write-Host ' 4) System Diagnostics       (check, health, Doctor, readiness)'
        Write-Host ' 5) Dependency Management    (tree, conflicts, validation)'
        Write-Host ' 6) Security Center          (audit, PATH)'
        Write-Host ' 7) Configuration Management (backup, restore)'
        Write-Host ' 8) Reports & History'
        Write-Host ' 9) Settings & Preferences'
        Write-Host '10) Run complete environment audit'
        Write-Host ' 0) Exit'
        $c = Read-DEvMMenuChoice
        if ($c -eq '0') { Write-Host 'Goodbye.'; return }
        Invoke-DEvMMenuAction -Label "main $c" -Action {
            switch ($c) {
                '1' { Start-DEvMManagementMenu -Config $Config -DryRunDefault $DryRunDefault }
                '2' { Start-DEvMExplorerMenu -Config $Config }
                '3' { Start-DEvMProfilesMenu -Config $Config }
                '4' { Start-DEvMDiagnosticsMenu -Config $Config }
                '5' { Start-DEvMDependencyMenu -Config $Config }
                '6' { Start-DEvMSecurityMenu -Config $Config }
                '7' { Start-DEvMConfigMenu -Config $Config }
                '8' { Start-DEvMReportsMenu -Config $Config }
                '9' { Start-DEvMSettingsMenu -Config $Config }
                '10' {
                    $save = Read-DEvMYesNo -Prompt 'Save the audit as a report file?' -Default $false
                    $null = Start-DEvMFullAudit -Config $Config -SaveReport:$save
                }
                default { Write-Host 'Please choose a number from the menu.' -ForegroundColor Yellow }
            }
        }
    }
}
