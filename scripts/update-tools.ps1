<#
    DEvM - scripts/update-tools.ps1
    Update manager. Update detection is best effort and only works for WinGet tools;
    tools not installed through DEvM's package are reported as NotManaged and left alone.
#>

function Get-DEvMUpdateRows {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $rows = @()
    foreach ($t in @($Config.Tools | Where-Object { $_.support -eq 'automated' })) {
        $st = Get-DEvMToolStatus -Tool $t -Distro $distro
        if (-not $st.Installed) { continue }
        $rows += [pscustomobject]@{
            Id = [string]$t.id; Name = [string]$t.name; Version = $st.Version
            Update = (Get-DEvMOutdatedStatus -Tool $t); Manager = [string]$t.package.manager
        }
    }
    return $rows
}

function Start-DEvMUpdateFlow {
    <#
    .SYNOPSIS
        Lists installed automated tools and updates the chosen ones (confirmation required unless dry-run).
        -Ids skips the interactive pick (command-line use); -Yes skips the confirmation.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$DryRun, [string[]]$Ids = @(), [switch]$Yes)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    Write-Host ''
    Write-Host '--- Update manager ---' -ForegroundColor Cyan
    Write-Host 'Checking installed automated tools (update detection is best effort and WinGet-only)...'

    $rows = @(Get-DEvMUpdateRows -Config $Config)
    if ($rows.Count -eq 0) { Write-Host 'No installed automated tools found.' -ForegroundColor Yellow; return @() }

    $chosen = @()
    if (@($Ids).Count -gt 0) {
        foreach ($id in $Ids) {
            $row = $rows | Where-Object { $_.Id -eq $id } | Select-Object -First 1
            if ($row) { $chosen += $row } else { Write-Host "Skipping '$id': not installed or not automated." -ForegroundColor Yellow }
        }
    }
    else {
        for ($i = 0; $i -lt $rows.Count; $i++) {
            Write-Host ('{0,2}) {1,-28} {2,-12} update: {3}' -f ($i + 1), $rows[$i].Name, $rows[$i].Version, $rows[$i].Update)
        }
        $in = Read-Host 'Tools to update (e.g. 1,3), Enter to cancel'
        foreach ($n in @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $rows.Count)) { $chosen += $rows[$n - 1] }
    }
    if ($chosen.Count -eq 0) { Write-Host 'Cancelled. Nothing was changed.'; return @() }

    $isDry = [bool]$DryRun
    if (-not $isDry -and -not $Yes) {
        $ok = Read-Host "Update $((($chosen | ForEach-Object { $_.Name }) -join ', ')) ? Type 'yes' to continue"
        if ($ok.Trim().ToLower() -ne 'yes') { Write-Host 'Cancelled. Nothing was changed.'; return @() }
    }
    $results = @()
    foreach ($c in $chosen) {
        $tool = Get-DEvMToolById -Config $Config -Id $c.Id
        $results += Update-DEvMTool -Tool $tool -Distro $distro -DryRun:$isDry
    }
    $results | Select-Object Name, Status, Message | Format-Table -AutoSize -Wrap | Out-Host
    foreach ($r in @($results | Where-Object { $_.Status -eq 'DryRun' })) {
        foreach ($c in @($r.Commands)) { Write-Host "  would run: $c" -ForegroundColor DarkGray }
    }
    if (-not $isDry) { Save-DEvMHistoryResults -Config $Config -Results $results -RunId (New-DEvMRunId) }
    return $results
}
