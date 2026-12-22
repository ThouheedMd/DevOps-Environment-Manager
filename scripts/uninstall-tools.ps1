<#
    DEvM - scripts/uninstall-tools.ps1
    Safe uninstall and "undo last installation run".
    Only tools whose manifest allows uninstall AND that are installed through DEvM's package
    are offered. The uninstaller of a tool may leave settings and data behind; DEvM never
    purges user data and never removes dependencies automatically.
#>

function Get-DEvMRemovableRows {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $rows = @()
    $skipped = @()
    foreach ($t in @($Config.Tools | Where-Object { $_.support -eq 'automated' -and $_.uninstall })) {
        $st = Get-DEvMToolStatus -Tool $t -Distro $distro
        if (-not $st.Installed) { continue }
        if (Test-DEvMPackageManaged -Tool $t -Distro $distro) {
            $rows += [pscustomobject]@{ Id = [string]$t.id; Name = [string]$t.name; Version = $st.Version }
        }
        else { $skipped += [string]$t.name }
    }
    return [pscustomobject]@{ Rows = $rows; NotManaged = $skipped }
}

function Get-DEvMInstalledDependentNames {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Id, [string]$Distro = 'Ubuntu')
    $names = @()
    foreach ($d in @(Get-DEvMDependents -Tools $Config.Tools -Id $Id)) {
        $dt = Get-DEvMToolById -Config $Config -Id $d
        if ((Get-DEvMToolStatus -Tool $dt -Distro $Distro).Installed) { $names += [string]$dt.name }
    }
    return $names
}

function Start-DEvMUninstallFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$DryRun, [string]$Id = '', [switch]$Yes)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    Write-Host ''
    Write-Host '--- Uninstall manager ---' -ForegroundColor Cyan

    if ($Id) {
        $tool = Get-DEvMToolById -Config $Config -Id $Id
        if (-not $tool) { throw "Unknown tool id: '$Id'" }
        $row = [pscustomobject]@{ Id = [string]$tool.id; Name = [string]$tool.name }
    }
    else {
        Write-Host 'Scanning installed tools that DEvM can remove...'
        $scan = Get-DEvMRemovableRows -Config $Config
        $rows = @($scan.Rows)
        if (@($scan.NotManaged).Count -gt 0) {
            Write-Host ("Not offered (detected, but not installed through DEvM's package): {0}" -f (@($scan.NotManaged) -join ', ')) -ForegroundColor DarkYellow
        }
        if ($rows.Count -eq 0) { Write-Host 'No removable tools detected.' -ForegroundColor Yellow; return @() }
        for ($i = 0; $i -lt $rows.Count; $i++) { Write-Host ('{0,2}) {1,-28} {2}' -f ($i + 1), $rows[$i].Name, $rows[$i].Version) }
        $in = Read-Host 'Tool to remove (one number), Enter to cancel'
        $idx = @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $rows.Count)
        if ($idx.Count -ne 1) { Write-Host 'Cancelled. Nothing was changed.'; return @() }
        $row = $rows[$idx[0] - 1]
        $tool = Get-DEvMToolById -Config $Config -Id $row.Id
    }

    $dependents = @(Get-DEvMInstalledDependentNames -Config $Config -Id $row.Id -Distro $distro)
    if ($dependents.Count -gt 0) {
        Write-Host ("Warning: these installed tools depend on {0}: {1}" -f $row.Name, ($dependents -join ', ')) -ForegroundColor Red
    }
    Write-Host 'User configuration and data are not deleted by DEvM, but the uninstaller of the tool may remove its own files.' -ForegroundColor Yellow

    $isDry = [bool]$DryRun
    if (-not $isDry -and -not $Yes) {
        $typed = Read-Host "Type the tool id '$($row.Id)' to confirm removal"
        if ($typed.Trim() -ne $row.Id) { Write-Host 'Cancelled. Nothing was changed.'; return @() }
    }
    $r = Uninstall-DEvMTool -Tool $tool -Distro $distro -DryRun:$isDry
    Write-Host "$($r.Name): $($r.Status). $($r.Message)"
    foreach ($c in @($r.Commands)) { Write-Host "  command: $c" -ForegroundColor DarkGray }
    Write-DEvMLog -Level INFO -Message "Uninstall $($r.Name): $($r.Status)" -NoConsole
    if (-not $isDry) { Save-DEvMHistoryResults -Config $Config -Results @($r) -RunId (New-DEvMRunId) }
    return @($r)
}

function Start-DEvMUndoFlow {
    <#
    .SYNOPSIS
        Uninstalls what the most recent real install run installed (from the history file),
        in reverse order. This is an uninstall, not a system rollback: settings, data and
        packages that were already present are not touched.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$DryRun, [switch]$Yes)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    Write-Host ''
    Write-Host '--- Undo last installation run ---' -ForegroundColor Cyan
    $entries = @(Get-DEvMLastInstallRun -Path (Get-DEvMHistoryPath -Config $Config))
    if ($entries.Count -eq 0) { Write-Host 'No installation run found in the history.' -ForegroundColor Yellow; return @() }
    Write-Host "Run started $($entries[0].time). It installed:"
    foreach ($e in $entries) { Write-Host (" - {0}" -f $e.name) }
    Write-Host 'Only these tools would be uninstalled, newest first. Data and settings are not purged.' -ForegroundColor Yellow

    $isDry = [bool]$DryRun
    if (-not $isDry -and -not $Yes) {
        $a = Read-Host "Type 'yes' to uninstall them"
        if ($a.Trim().ToLower() -ne 'yes') { Write-Host 'Cancelled. Nothing was changed.'; return @() }
    }
    $results = @()
    $rev = @($entries)
    [array]::Reverse($rev)
    foreach ($e in $rev) {
        $tool = Get-DEvMToolById -Config $Config -Id ([string]$e.id)
        if (-not $tool) { Write-Host "Skipping '$($e.id)': no longer in the manifest." -ForegroundColor Yellow; continue }
        $results += Uninstall-DEvMTool -Tool $tool -Distro $distro -DryRun:$isDry
    }
    $results | Select-Object Name, Status, Message | Format-Table -AutoSize -Wrap | Out-Host
    foreach ($r in @($results | Where-Object { $_.Status -eq 'DryRun' })) {
        foreach ($c in @($r.Commands)) { Write-Host "  would run: $c" -ForegroundColor DarkGray }
    }
    if (-not $isDry) { Save-DEvMHistoryResults -Config $Config -Results $results -RunId (New-DEvMRunId) }
    return $results
}
