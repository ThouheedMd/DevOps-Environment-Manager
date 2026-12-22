<#
    DEvM - scripts/diagnostics.ps1
    Read-only diagnostics: health scan (cached), readiness score, Environment Doctor,
    security audit, conflict detection, configuration validation, complete audit.
    Nothing here changes the system.
#>

$script:DEvMHealthCache = $null

function Get-DEvMHealthResults {
    <#
    .SYNOPSIS
        Verification results for all tools. Cached for the session; -Refresh rescans.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$Refresh)
    if ($Refresh -or $null -eq $script:DEvMHealthCache) {
        $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
        Write-Host 'Scanning all tools (read-only)...' -ForegroundColor DarkGray
        $script:DEvMHealthCache = @(Invoke-DEvMVerifyAll -Config $Config -Distro $distro)
    }
    return @($script:DEvMHealthCache)
}

function Clear-DEvMHealthCache { $script:DEvMHealthCache = $null }

function Show-DEvMReadiness {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = $null)
    if ($null -eq $Results) { $Results = @(Get-DEvMHealthResults -Config $Config -Refresh) }
    $r = Get-DEvMReadiness -Results $Results
    $color = 'Red'
    if ($r.Rating -eq 'Excellent') { $color = 'Green' } elseif ($r.Rating -eq 'Good') { $color = 'Green' } elseif ($r.Rating -eq 'Fair') { $color = 'Yellow' }
    Write-Host ''
    Write-Host '--- Environment readiness ---' -ForegroundColor Cyan
    Write-Host ("Score: {0}/100 ({1})" -f $r.Score, $r.Rating) -ForegroundColor $color
    Write-Host ("{0} healthy, {1} need attention, {2} not installed, of {3} detectable tools." -f $r.Healthy, $r.Unhealthy, $r.Missing, $r.Total)
    Write-Host 'Healthy = 1 point, needs attention = 0.5, not installed = 0. Tools DEvM cannot detect are ignored.' -ForegroundColor DarkGray
    Write-Host ''
    Get-DEvMCategorySummary -Config $Config -Results $Results | Format-Table -AutoSize | Out-Host
    Get-DEvMProfileReadiness -Config $Config -Results $Results | Format-Table -AutoSize | Out-Host
    return $r
}

function Show-DEvMDoctor {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = $null)
    if ($null -eq $Results) { $Results = @(Get-DEvMHealthResults -Config $Config -Refresh) }
    $sys = Invoke-DEvMSystemCheck -Config $Config
    $findings = @(Invoke-DEvMDoctor -Config $Config -Results $Results -Checks $sys.Checks -PathRows @(Get-DEvMPathReport))
    Write-Host ''
    Write-Host '--- Environment Doctor ---' -ForegroundColor Cyan
    if ($findings.Count -eq 0) { Write-Host 'No problems found.' -ForegroundColor Green; return @() }
    foreach ($f in $findings) {
        $color = switch ($f.Severity) { 'High' { 'Red' } 'Medium' { 'Yellow' } 'Low' { 'DarkYellow' } default { 'Gray' } }
        Write-Host ("[{0,-6}] {1}: {2}" -f $f.Severity, $f.Area, $f.Message) -ForegroundColor $color
        if ($f.Suggestion) { Write-Host ("         Fix: {0}" -f $f.Suggestion) -ForegroundColor DarkGray }
    }
    Write-Host ''
    Write-Host "$($findings.Count) finding(s). The Doctor only reports; it changes nothing." -ForegroundColor Cyan
    return $findings
}

function Show-DEvMSecurityAudit {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $rows = @(Invoke-DEvMSecurityAudit -Config $Config -PathRows @(Get-DEvMPathReport))
    Write-Host ''
    Write-Host '--- Security audit (read-only) ---' -ForegroundColor Cyan
    foreach ($a in $rows) {
        $color = switch ($a.Status) { 'Pass' { 'Green' } 'Warn' { 'Yellow' } 'Fail' { 'Red' } default { 'Gray' } }
        Write-Host ('[{0,-4}] {1,-28} {2}' -f $a.Status, $a.Check, $a.Detail) -ForegroundColor $color
    }
    $fails = @($rows | Where-Object { $_.Status -eq 'Fail' }).Count
    $warns = @($rows | Where-Object { $_.Status -eq 'Warn' }).Count
    Write-Host ''
    Write-Host "Result: $fails failed, $warns warnings." -ForegroundColor Cyan
    return $rows
}

function Show-DEvMConflicts {
    <#
    .SYNOPSIS
        Conflict detection: circular dependencies in the manifest and installed tools whose
        dependency is missing.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = $null)
    if ($null -eq $Results) { $Results = @(Get-DEvMHealthResults -Config $Config -Refresh) }
    Write-Host ''
    Write-Host '--- Dependency conflicts ---' -ForegroundColor Cyan
    $cycles = @(Test-DEvMDependencyCycles -Tools $Config.Tools)
    $missing = @(Get-DEvMMissingDependencies -Config $Config -Results $Results)
    if ($cycles.Count -eq 0) { Write-Host 'No circular dependencies in the manifest.' -ForegroundColor Green }
    foreach ($c in $cycles) { Write-Host "Cycle: $c" -ForegroundColor Red }
    if ($missing.Count -eq 0) { Write-Host 'No installed tool is missing a dependency.' -ForegroundColor Green }
    foreach ($m in $missing) { Write-Host ("{0} is installed but its dependency {1} was not detected." -f $m.Tool, $m.Dependency) -ForegroundColor Yellow }
    return [pscustomobject]@{ Cycles = $cycles; MissingDependencies = $missing }
}

function Show-DEvMConfigValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    Write-Host ''
    Write-Host '--- Configuration validation ---' -ForegroundColor Cyan
    $fresh = Import-DEvMConfig -Root $Config.Root
    $errs = @($fresh.Errors)
    $warns = @($fresh.Warnings)
    Write-Host ("Tools: {0}  Categories: {1}  Profiles: {2}" -f @($fresh.Tools).Count, @($fresh.Categories).Count, @($fresh.Profiles).Count)
    if ($errs.Count -eq 0) { Write-Host 'tools.json and profiles.json are valid.' -ForegroundColor Green }
    foreach ($e in $errs) { Write-Host "Error: $e" -ForegroundColor Red }
    foreach ($w in $warns) { Write-Host "Warning: $w" -ForegroundColor Yellow }
    return [pscustomobject]@{ Errors = $errs; Warnings = $warns }
}

function Start-DEvMFullAudit {
    <#
    .SYNOPSIS
        Complete environment audit: system, readiness, doctor, security. Optionally saves a report.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [switch]$SaveReport)
    Write-Host ''
    Write-Host '=== Complete environment audit ===' -ForegroundColor Cyan
    $null = Show-DEvMSystemCheck -Config $Config
    $results = @(Get-DEvMHealthResults -Config $Config -Refresh)
    $ready = Show-DEvMReadiness -Config $Config -Results $results
    $findings = @(Show-DEvMDoctor -Config $Config -Results $results)
    $audit = @(Show-DEvMSecurityAudit -Config $Config)
    $null = Show-DEvMConflicts -Config $Config -Results $results
    if ($SaveReport) {
        $md = ConvertTo-DEvMAuditMarkdown -Readiness $ready -Findings $findings -Audit $audit `
            -Categories @(Get-DEvMCategorySummary -Config $Config -Results $results) -Profiles @(Get-DEvMProfileReadiness -Config $Config -Results $results)
        $obj = [pscustomobject]@{ Readiness = $ready; Findings = $findings; Audit = $audit }
        $dir = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'reportDirectory' 'reports'))
        $paths = Export-DEvMReport -Directory $dir -Name 'audit' -Object $obj -Markdown $md
        Write-Host "Audit report saved: $($paths.Markdown)" -ForegroundColor Green
    }
    return [pscustomobject]@{ Readiness = $ready; Findings = $findings; Audit = $audit }
}
