<#
    DEvM - scripts/manage-menu.ps1
    Backup / restore, history, saved reports and settings screens.
#>

function Start-DEvMBackupFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$IncludeUserConfigs)
    $dest = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'backupDirectory' 'backups'))
    $b = Backup-DEvMConfig -Root $Config.Root -BackupDirectory $dest -IncludeUserConfigs:$IncludeUserConfigs
    Write-Host "Backup created: $($b.Destination) ($(@($b.Copied).Count) files)" -ForegroundColor Green
    foreach ($s in @($b.Skipped)) { Write-Host "  skipped: $s" -ForegroundColor DarkGray }
    return $b
}

function Start-DEvMRestoreFlow {
    <#
    .SYNOPSIS
        Lists backups, shows what a restore would do, and restores after confirmation.
        Files that already exist and differ are only overwritten when you agree, and a copy is kept.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Name = '', [switch]$DryRun, [switch]$AllowOverwrite, [switch]$Yes, [switch]$ListOnly)
    $dir = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'backupDirectory' 'backups'))
    $backups = @(Get-DEvMBackups -BackupDirectory $dir)
    Write-Host ''
    Write-Host '--- Restore configuration ---' -ForegroundColor Cyan
    if ($backups.Count -eq 0) { Write-Host 'No backups found. Create one first.' -ForegroundColor Yellow; return @() }
    for ($i = 0; $i -lt $backups.Count; $i++) { Write-Host ('{0,2}) {1}  ({2} files)' -f ($i + 1), $backups[$i].Name, $backups[$i].Files) }
    if ($ListOnly) { return @() }

    $chosen = $null
    if ($Name) { $chosen = $backups | Where-Object { $_.Name -eq $Name } | Select-Object -First 1; if (-not $chosen) { throw "No backup named '$Name'." } }
    else {
        $in = Read-Host 'Backup to restore (one number), Enter to cancel'
        $idx = @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $backups.Count)
        if ($idx.Count -ne 1) { Write-Host 'Cancelled. Nothing was changed.'; return @() }
        $chosen = $backups[$idx[0] - 1]
    }
    $plan = @(Get-DEvMRestorePlan -Root $Config.Root -BackupPath $chosen.Path)
    if ($plan.Count -eq 0) { Write-Host 'This backup contains nothing DEvM can restore.' -ForegroundColor Yellow; return @() }
    $plan | Select-Object Relative, Action, Target | Format-Table -AutoSize -Wrap | Out-Host
    $conflicts = @($plan | Where-Object { $_.Action -eq 'Conflict' })
    $overwrite = [bool]$AllowOverwrite
    if ($conflicts.Count -gt 0 -and -not $overwrite -and -not $Yes -and -not $DryRun) {
        $overwrite = Read-DEvMYesNo -Prompt "$($conflicts.Count) file(s) exist and differ. Overwrite them (a .before-restore copy is kept)?" -Default $false
    }
    if (-not $DryRun -and -not $Yes) {
        $a = Read-Host "Type 'yes' to restore"
        if ($a.Trim().ToLower() -ne 'yes') { Write-Host 'Cancelled. Nothing was changed.'; return @() }
    }
    $rows = @(Restore-DEvMBackup -Root $Config.Root -BackupPath $chosen.Path -AllowOverwrite:$overwrite -DryRun:$DryRun)
    $rows | Format-Table -AutoSize -Wrap | Out-Host
    Write-DEvMLog -Level INFO -Message "Restore from $($chosen.Name): $(@($rows | Where-Object { $_.Status -in @('Restored','Overwritten') }).Count) file(s) restored." -NoConsole
    return $rows
}

function Show-DEvMHistory {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [int]$Last = 30)
    $entries = @(Get-DEvMHistory -Path (Get-DEvMHistoryPath -Config $Config) -Last $Last)
    Write-Host ''
    Write-Host '--- Installation history ---' -ForegroundColor Cyan
    if ($entries.Count -eq 0) { Write-Host 'No history yet. Real installs, updates and uninstalls are recorded here (dry runs are not).' -ForegroundColor Yellow; return @() }
    $entries | ForEach-Object {
        [pscustomobject]@{ Time = ([string]$_.time).Substring(0, [math]::Min(19, ([string]$_.time).Length)); Operation = $_.operation; Tool = $_.name; Status = $_.status; Version = $_.version }
    } | Format-Table -AutoSize | Out-Host
    return $entries
}

function Show-DEvMSavedReports {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $dir = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'reportDirectory' 'reports'))
    Write-Host ''
    Write-Host '--- Saved reports ---' -ForegroundColor Cyan
    $files = @()
    if (Test-Path -LiteralPath $dir) { $files = @(Get-ChildItem -LiteralPath $dir -File -Filter 'devm-*.md' | Sort-Object LastWriteTime -Descending) }
    if ($files.Count -eq 0) { Write-Host 'No saved reports yet.' -ForegroundColor Yellow; return @() }
    $files | Select-Object Name, @{ n = 'Saved'; e = { $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm') } }, @{ n = 'KB'; e = { [math]::Max(1, [int]($_.Length / 1KB)) } } | Format-Table -AutoSize | Out-Host
    Write-Host "Folder: $dir"
    return $files
}

function Show-DEvMSettings {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    Write-Host ''
    Write-Host '--- Settings (config\settings.json) ---' -ForegroundColor Cyan
    foreach ($n in Get-DEvMEditableSettingNames) {
        Write-Host ('{0,-22} {1}' -f $n, (Get-DEvMProp $Config.Settings $n '(not set)'))
    }
    Write-Host 'Other keys (folders, trustedHosts) are edited by hand in the file.' -ForegroundColor DarkGray
}

function Start-DEvMChangeSettingFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Name, [string]$Value)
    if (-not $Name) {
        $names = @(Get-DEvMEditableSettingNames)
        for ($i = 0; $i -lt $names.Count; $i++) { Write-Host ('{0,2}) {1}' -f ($i + 1), $names[$i]) }
        $in = Read-Host 'Setting to change (one number), Enter to cancel'
        $idx = @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $names.Count)
        if ($idx.Count -ne 1) { Write-Host 'Cancelled.'; return }
        $Name = $names[$idx[0] - 1]
        $Value = Read-Host "New value for $Name"
    }
    $v = Set-DEvMSetting -Root $Config.Root -Name $Name -Value $Value -Config $Config
    Write-Host "$Name = $v (previous file kept as settings.json.bak-<time>)" -ForegroundColor Green
}
