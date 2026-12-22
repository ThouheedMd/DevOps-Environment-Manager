<#
    DEvM - scripts/explorer.ps1
    Tool information, search and custom profile screens.
#>

function Show-DEvMToolInfo {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Id)
    $t = Get-DEvMToolById -Config $Config -Id $Id
    if (-not $t) { throw "Unknown tool id: '$Id'" }
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $cat = $Config.Categories | Where-Object { [string]$_.id -eq [string]$t.category } | Select-Object -First 1
    $st = Get-DEvMToolStatus -Tool $t -Distro $distro
    Write-Host ''
    Write-Host "--- $($t.name) ($($t.id)) ---" -ForegroundColor Cyan
    Write-Host "Category:     $($cat.name)"
    Write-Host "Description:  $($t.description)"
    Write-Host "Support:      $($t.support)"
    $pkg = Get-DEvMProp $t 'package'
    if ($pkg) { Write-Host ("Package:      {0} {1}" -f $pkg.manager, (Get-DEvMProp $pkg 'id' (Get-DEvMProp $pkg 'name' ''))) }
    $deps = @(Get-DEvMToolDeps -Tool $t)
    if ($deps.Count -gt 0) { Write-Host "Depends on:   $($deps -join ', ')" }
    $dependents = @(Get-DEvMDependents -Tools $Config.Tools -Id $Id)
    if ($dependents.Count -gt 0) { Write-Host "Needed by:    $($dependents -join ', ')" }
    $req = Get-DEvMProp $t 'requirements'
    if ($req) {
        if ([bool](Get-DEvMProp $req 'requiresAdmin' $false)) { Write-Host 'Needs admin:  yes (to install)' }
        $disk = Get-DEvMProp $req 'diskMB'
        if ($disk) { Write-Host "Disk (est.):  $disk MB" }
    }
    Write-Host "Uninstall:    $(if ([bool](Get-DEvMProp $t 'uninstall' $false)) { 'supported' } else { 'not automated' })"
    $note = Get-DEvMProp $t 'manualNote'
    if ($note) { Write-Host "Note:         $note" }
    $docs = Get-DEvMProp $t 'docs'
    if ($docs) { Write-Host "Docs:         $docs" }
    if ($st.Installed) { Write-Host ("Detected:     yes, version {0} ({1})" -f $st.Version, $st.Source) -ForegroundColor Green }
    else { Write-Host 'Detected:     no' -ForegroundColor Yellow }
    return $st
}

function Show-DEvMSearch {
    <#
    .SYNOPSIS
        Searches tools; interactively offers to add results to the selection. Returns the selection.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Query, [string[]]$Selection = @(), [switch]$NoPrompt)
    if ([string]::IsNullOrWhiteSpace($Query)) { $Query = Read-Host 'Search for (name, description or category)' }
    $hits = @(Search-DEvMTool -Config $Config -Query $Query)
    Write-Host ''
    Write-Host "--- Search: '$Query' ($($hits.Count) found) ---" -ForegroundColor Cyan
    for ($i = 0; $i -lt $hits.Count; $i++) {
        Write-Host ('{0,2}) {1,-26} {2,-10} {3}' -f ($i + 1), $hits[$i].name, $hits[$i].support, $hits[$i].description)
    }
    $sel = @($Selection)
    if ($hits.Count -gt 0 -and -not $NoPrompt) {
        $in = Read-Host 'Add to selection (e.g. 1,3), Enter to skip'
        foreach ($n in @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $hits.Count)) {
            $id = [string]$hits[$n - 1].id
            if ($sel -notcontains $id) { $sel += $id }
        }
    }
    return $sel
}

function Show-DEvMSelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Selection = @())
    if (@($Selection).Count -eq 0) { Write-Host 'Nothing selected yet.' -ForegroundColor Yellow; return }
    Write-Host ''
    Write-Host "--- Selection ($(@($Selection).Count)) ---" -ForegroundColor Cyan
    foreach ($id in $Selection) {
        $t = Get-DEvMToolById -Config $Config -Id $id
        if ($t) { Write-Host (" - {0} ({1})" -f $t.name, $t.support) }
    }
}

function Start-DEvMSaveProfileFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Selection = @())
    if (@($Selection).Count -eq 0) { Write-Host 'Select tools first (Tool Explorer), then save them as a profile.' -ForegroundColor Yellow; return }
    $name = Read-Host 'Name for the new profile'
    Save-DEvMCustomProfile -Config $Config -Name $name.Trim() -ToolIds $Selection
    Sync-DEvMConfigProfiles -Config $Config
    Write-Host "Saved custom profile '$($name.Trim())' ($(@($Selection).Count) tools) to config\profiles.local.json." -ForegroundColor Green
}

function Start-DEvMDeleteProfileFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $custom = @($Config.Profiles | Where-Object { $_.custom })
    if ($custom.Count -eq 0) { Write-Host 'There are no custom profiles.' -ForegroundColor Yellow; return }
    for ($i = 0; $i -lt $custom.Count; $i++) { Write-Host ('{0,2}) {1}' -f ($i + 1), $custom[$i].name) }
    $in = Read-Host 'Profile to delete (one number), Enter to cancel'
    $idx = @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $custom.Count)
    if ($idx.Count -ne 1) { Write-Host 'Cancelled.'; return }
    $name = [string]$custom[$idx[0] - 1].name
    if (-not (Read-DEvMYesNo -Prompt "Delete custom profile '$name'? (a backup copy of the file is kept)" -Default $false)) { Write-Host 'Cancelled.'; return }
    Remove-DEvMCustomProfile -Config $Config -Name $name
    Sync-DEvMConfigProfiles -Config $Config
    Write-Host "Deleted '$name'." -ForegroundColor Green
}

function Start-DEvMExportProfilesFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Path)
    if (-not $Path) { $Path = Read-Host 'Export to which file (e.g. C:\Temp\my-profiles.json)' }
    if ([string]::IsNullOrWhiteSpace($Path)) { Write-Host 'Cancelled.'; return }
    Export-DEvMCustomProfiles -Config $Config -Path $Path.Trim()
    Write-Host "Exported to $($Path.Trim())" -ForegroundColor Green
}

function Start-DEvMImportProfilesFlow {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Path)
    if (-not $Path) { $Path = Read-Host 'Import from which file' }
    if ([string]::IsNullOrWhiteSpace($Path)) { Write-Host 'Cancelled.'; return }
    $r = Import-DEvMCustomProfiles -Config $Config -Path $Path.Trim()
    Sync-DEvMConfigProfiles -Config $Config
    foreach ($a in $r.Added) { Write-Host "Imported: $a" -ForegroundColor Green }
    foreach ($s in $r.Skipped) { Write-Host "Skipped: $s" -ForegroundColor Yellow }
    if (@($r.Added).Count -eq 0 -and @($r.Skipped).Count -eq 0) { Write-Host 'The file contains no profiles.' -ForegroundColor Yellow }
    return $r
}
