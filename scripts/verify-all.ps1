<#
    DEvM - scripts/verify-all.ps1
    Verification and environment report flows (read-only detection).
#>

function Show-DEvMVerification {
    <#
    .SYNOPSIS
        Verifies the given ids (or all tools when none) and prints a table. Returns results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Ids = @())
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    Write-Host ''
    Write-Host '--- Verification (read-only) ---' -ForegroundColor Cyan
    $results = @(Invoke-DEvMVerifyAll -Config $Config -Ids $Ids -Distro $distro)
    $results | Select-Object Name, Status, Version, Source | Format-Table -AutoSize | Out-Host
    $ok = @($results | Where-Object { $_.Status -eq 'Healthy' }).Count
    $bad = @($results | Where-Object { $_.Status -eq 'Unhealthy' })
    Write-Host "Healthy: $ok of $($results.Count)" -ForegroundColor Cyan
    foreach ($b in $bad) {
        foreach ($c in @($b.Checks | Where-Object { -not $_.Passed })) {
            Write-Host "Unhealthy: $($b.Name) - $($c.Check): $($c.Detail)" -ForegroundColor Yellow
        }
    }
    Write-DEvMLog -Level INFO -Message "Verification finished: $ok healthy of $($results.Count)." -NoConsole
    return $results
}

function Export-DEvMEnvironmentReport {
    <#
    .SYNOPSIS
        Creates the inventory (system + all tools) and saves JSON + Markdown to the reports folder.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$ToolResults = $null)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $inv = New-DEvMInventory -Config $Config -Distro $distro -ToolResults $ToolResults
    $dir = Join-Path $Config.Root ([string](Get-DEvMProp $Config.Settings 'reportDirectory' 'reports'))
    $paths = Export-DEvMReport -Directory $dir -Name 'inventory' -Object $inv -Markdown (ConvertTo-DEvMInventoryMarkdown -Inventory $inv)
    Write-Host "Report saved:" -ForegroundColor Green
    Write-Host "  $($paths.Markdown)"
    Write-Host "  $($paths.Json)"
    return $paths
}
