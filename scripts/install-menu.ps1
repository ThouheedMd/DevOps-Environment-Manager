<#
    DEvM - scripts/install-menu.ps1
    Interactive helpers, category/tool selection, plan preview, install flow.
    Depends on: all scripts/common modules.
#>

function Read-DEvMYesNo {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Prompt, [bool]$Default = $false)
    $hint = '[y/N]'
    if ($Default) { $hint = '[Y/n]' }
    $answer = Read-Host "$Prompt $hint"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
    return ($answer.Trim() -match '^(y|yes)$')
}

function ConvertTo-DEvMSelectionIndexes {
    <#
    .SYNOPSIS
        Parses input such as "1,3,5-7" into valid 1-based indexes within Max (invalid parts ignored).
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text, [Parameter(Mandatory)][int]$Max)
    $out = New-Object 'System.Collections.Generic.List[int]'
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    foreach ($part in ($Text -split '[,\s]+' | Where-Object { $_ })) {
        if ($part -match '^(\d+)-(\d+)$') {
            $a = [int]$Matches[1]; $b = [int]$Matches[2]
            if ($a -gt $b) { $a, $b = $b, $a }
            for ($i = $a; $i -le $b; $i++) { if ($i -ge 1 -and $i -le $Max -and -not $out.Contains($i)) { $out.Add($i) } }
        }
        elseif ($part -match '^\d+$') {
            $i = [int]$part
            if ($i -ge 1 -and $i -le $Max -and -not $out.Contains($i)) { $out.Add($i) }
        }
    }
    return $out.ToArray()
}

function Show-DEvMCategoryMenu {
    <#
    .SYNOPSIS
        Category browser. Returns the updated selection (string[] of tool ids).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Selection = @())
    $sel = @($Selection)
    while ($true) {
        Write-Host ''
        Write-Host '--- Categories ---' -ForegroundColor Cyan
        $cats = @($Config.Categories)
        for ($i = 0; $i -lt $cats.Count; $i++) {
            $count = @($Config.Tools | Where-Object { $_.category -eq $cats[$i].id -and ($sel -contains [string]$_.id) }).Count
            Write-Host ('{0,2}) {1}  [{2} selected]' -f ($i + 1), $cats[$i].name, $count)
        }
        Write-Host ' 0) Back'
        $choice = Read-Host 'Choose a category'
        if ($choice -eq '0' -or [string]::IsNullOrWhiteSpace($choice)) { return $sel }
        $idx = @(ConvertTo-DEvMSelectionIndexes -Text $choice -Max $cats.Count)
        if ($idx.Count -ne 1) { Write-Host 'Please enter one category number.' -ForegroundColor Yellow; continue }
        $cat = $cats[$idx[0] - 1]
        $tools = @($Config.Tools | Where-Object { $_.category -eq $cat.id })
        while ($true) {
            Write-Host ''
            Write-Host "--- $($cat.name) ---" -ForegroundColor Cyan
            for ($t = 0; $t -lt $tools.Count; $t++) {
                $mark = ' '
                if ($sel -contains [string]$tools[$t].id) { $mark = 'x' }
                Write-Host ('{0,2}) [{1}] {2} ({3})' -f ($t + 1), $mark, $tools[$t].name, $tools[$t].support)
                Write-Host ('       {0}' -f $tools[$t].description) -ForegroundColor DarkGray
            }
            Write-Host ''
            $in = Read-Host 'Toggle tools (e.g. 1,3 or 1-2), or Enter to go back'
            if ([string]::IsNullOrWhiteSpace($in)) { break }
            foreach ($n in @(ConvertTo-DEvMSelectionIndexes -Text $in -Max $tools.Count)) {
                $id = [string]$tools[$n - 1].id
                if ($sel -contains $id) { $sel = @($sel | Where-Object { $_ -ne $id }) } else { $sel += $id }
            }
        }
    }
}

function Show-DEvMProfileMenu {
    <#
    .SYNOPSIS
        Lets the user add a profile's tools to the selection. Returns the updated selection.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Selection = @())
    $sel = @($Selection)
    $profiles = @($Config.Profiles)
    Write-Host ''
    Write-Host '--- Profiles (adds tools to your selection; installs nothing) ---' -ForegroundColor Cyan
    for ($i = 0; $i -lt $profiles.Count; $i++) {
        $ids = @(Get-DEvMProfileToolIds -Config $Config -ProfileName $profiles[$i].name)
        $tag = ''
        if ($profiles[$i].custom) { $tag = ' [custom]' }
        Write-Host ('{0,2}) {1}{2}  ({3} tools)' -f ($i + 1), $profiles[$i].name, $tag, $ids.Count)
    }
    Write-Host ' 0) Back'
    $choice = Read-Host 'Choose a profile'
    $idx = @(ConvertTo-DEvMSelectionIndexes -Text $choice -Max $profiles.Count)
    if ($idx.Count -ne 1) { return $sel }
    $name = [string]$profiles[$idx[0] - 1].name
    $ids = @(Get-DEvMProfileToolIds -Config $Config -ProfileName $name)
    foreach ($id in $ids) { if ($sel -notcontains $id) { $sel += $id } }
    Write-Host "Added profile '$name'. Selection now has $($sel.Count) tools." -ForegroundColor Green
    return $sel
}

function Show-DEvMPlan {
    <#
    .SYNOPSIS
        Builds and prints the plan: dependency order, status, resources. Returns the plan items.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Selection)
    if (@($Selection).Count -eq 0) {
        Write-Host 'Nothing selected yet. Use the category menu or a profile first.' -ForegroundColor Yellow
        return @()
    }
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    try { $plan = @(New-DEvMInstallPlan -Config $Config -Ids $Selection -Distro $distro) }
    catch {
        Write-Host "Cannot build a plan: $($_.Exception.Message)" -ForegroundColor Red
        Write-DEvMLog -Level ERROR -Message "Plan failed: $($_.Exception.Message)" -NoConsole
        return @()
    }
    Write-Host ''
    Write-Host '--- Installation plan (dependencies first) ---' -ForegroundColor Cyan
    $plan | Select-Object Order, Name, Role, Action, Version, Manager, RequiresAdmin | Format-Table -AutoSize | Out-Host
    $manual = @($plan | Where-Object { $_.Action -eq 'Manual' })
    foreach ($m in $manual) { Write-Host "Manual: $($m.Name) - $($m.Note)" -ForegroundColor Yellow }
    $sys = Get-DEvMSystemInfo
    $est = Get-DEvMResourceEstimate -PlanItems $plan -FreeDiskGB $sys.SystemDriveFreeGB
    Write-Host ("Estimate: {0} tool(s) to install, about {1} MB disk, peak RAM guidance {2} MB. ({3})" -f $est.ToolCount, $est.TotalDiskMB, $est.PeakRamMB, $est.Note)
    if (-not $est.DiskSufficient) { Write-Host 'Warning: estimated disk need exceeds free space on the system drive.' -ForegroundColor Red }
    return $plan
}

function Start-DEvMInstallFlow {
    <#
    .SYNOPSIS
        Plan -> confirm -> install -> verify -> report.
    .PARAMETER DryRun
        Forces dry-run. When not given and running interactively, the user is asked.
    .PARAMETER Yes
        Skips the confirmation prompt (non-interactive use). Ignored for dry runs.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Selection,
        [switch]$DryRun,
        [switch]$AskDryRun,
        [switch]$Yes,
        [switch]$SaveReport
    )
    if (@($Selection).Count -eq 0) { Write-Host 'No tools selected. Use the category menu or a profile first.' -ForegroundColor Yellow; return @() }
    $plan = @(Show-DEvMPlan -Config $Config -Selection $Selection)
    if ($plan.Count -eq 0) { return @() }

    $isDry = [bool]$DryRun
    if ($AskDryRun) { $isDry = Read-DEvMYesNo -Prompt 'Dry run only (show commands, change nothing)?' -Default ([bool](Get-DEvMProp $Config.Settings 'dryRunByDefault' $true)) }

    $toInstall = @($plan | Where-Object { $_.Action -eq 'Install' })
    if ($toInstall.Count -eq 0 -and -not $isDry) {
        Write-Host 'Nothing to install automatically.' -ForegroundColor Yellow
        return @()
    }
    if (-not $isDry -and -not $Yes) {
        Write-Host ''
        Write-Host 'The following will run (official package managers only):' -ForegroundColor Cyan
        foreach ($i in $toInstall) { Write-Host (" - {0} via {1}" -f $i.Name, $i.Manager) }
        Write-Host 'winget installs accept the package and source agreements on your behalf.'
        $answer = Read-Host "Type 'yes' to install, anything else cancels"
        if ($answer.Trim().ToLower() -ne 'yes') { Write-Host 'Cancelled. Nothing was changed.' -ForegroundColor Yellow; return @() }
    }
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $results = @(Invoke-DEvMInstallPlan -Config $Config -Plan $plan -Distro $distro -DryRun:$isDry)

    Write-Host ''
    Write-Host '--- Results ---' -ForegroundColor Cyan
    $results | Select-Object Name, Status, Message | Format-Table -AutoSize -Wrap | Out-Host
    foreach ($r in @($results | Where-Object { $_.Status -eq 'DryRun' })) {
        foreach ($c in @($r.Commands)) { Write-Host "  would run: $c" -ForegroundColor DarkGray }
    }
    if (-not $isDry) { Save-DEvMHistoryResults -Config $Config -Results $results -RunId (New-DEvMRunId) }

    $wantReport = [bool]$SaveReport
    if ($AskDryRun) { $wantReport = Read-DEvMYesNo -Prompt 'Save a report file?' -Default ([bool](Get-DEvMProp $Config.Settings 'saveReportsByDefault' $false)) }
    elseif (-not $wantReport) { $wantReport = [bool](Get-DEvMProp $Config.Settings 'saveReportsByDefault' $false) }
    if ($wantReport) {
        try {
            $dir = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'reportDirectory' 'reports'))
            $md = ConvertTo-DEvMOperationMarkdown -Results $results -Title ($(if ($isDry) { 'DEvM Dry-Run Report' } else { 'DEvM Installation Report' }))
            $paths = Export-DEvMReport -Directory $dir -Name 'install' -Object $results -Markdown $md
            Write-Host "Report saved: $($paths.Markdown)" -ForegroundColor Green
        }
        catch { Write-Host "Could not save the report: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
    return $results
}
