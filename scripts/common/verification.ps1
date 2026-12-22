<#
    DEvM - scripts/common/verification.ps1
    Version checks, command availability, health checks.
    Depends on: detection.ps1, config.ps1
#>

function Test-DEvMToolHealth {
    <#
    .SYNOPSIS
        Verifies one tool: command available, verify command succeeds, version found,
        optional health check (for example 'docker info' for the daemon).
    .OUTPUTS
        Id, Name, Status (Healthy | Unhealthy | NotInstalled | NotApplicable), Version, Path, Source, Checks
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu')

    $result = [ordered]@{
        Id = [string]$Tool.id; Name = [string]$Tool.name; Category = [string]$Tool.category
        Status = 'NotInstalled'; Version = $null; Path = $null; Source = $null
        Support = [string](Get-DEvMProp $Tool 'support' 'manual'); Checks = @()
    }
    if ($null -eq (Get-DEvMProp $Tool 'verify')) {
        $result.Status = 'NotApplicable'
        $result.Checks = @([pscustomobject]@{ Check = 'Local detection'; Passed = $false; Detail = 'This tool cannot be detected automatically.' })
        return [pscustomobject]$result
    }

    $st = Get-DEvMToolStatus -Tool $Tool -Distro $Distro
    $checks = @()
    $checks += [pscustomobject]@{ Check = 'Command available'; Passed = [bool]$st.OnPath; Detail = $st.Detail }
    $checks += [pscustomobject]@{ Check = 'Verification command succeeds'; Passed = [bool]$st.Installed; Detail = $st.Detail }
    $result.Path = $st.Path
    $result.Source = $st.Source
    $result.Version = $st.Version

    if (-not $st.Installed) {
        $result.Checks = $checks
        return [pscustomobject]$result
    }

    $rx = [string](Get-DEvMProp (Get-DEvMProp $Tool 'verify') 'versionRegex' '')
    if ($rx) {
        $checks += [pscustomobject]@{ Check = 'Version detected'; Passed = ($null -ne $st.Version); Detail = [string]$st.Version }
    }

    $healthy = $true
    $inv = Get-DEvMVerifyInvocation -Tool $Tool -Distro $Distro -Block health
    if ($null -ne $inv) {
        $h = Invoke-DEvMCommand -FilePath $inv.FilePath -ArgumentList $inv.ArgumentList
        $ok = ($h.Found -and $h.ExitCode -eq 0)
        $detail = 'passed'
        if (-not $ok) { $detail = "health command failed (exit code $($h.ExitCode)); for example the service or daemon may not be running" }
        $checks += [pscustomobject]@{ Check = 'Health check'; Passed = $ok; Detail = $detail }
        if (-not $ok) { $healthy = $false }
    }
    $result.Checks = $checks
    if ($healthy) { $result.Status = 'Healthy' } else { $result.Status = 'Unhealthy' }
    return [pscustomobject]$result
}

function Invoke-DEvMVerifyAll {
    <#
    .SYNOPSIS
        Verifies the given tool ids (default: every tool) and returns the results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string[]]$Ids = @(), [string]$Distro = 'Ubuntu')
    $tools = @($Config.Tools)
    if (@($Ids).Count -gt 0) { $tools = @($tools | Where-Object { $Ids -contains [string]$_.id }) }
    $results = @()
    $i = 0
    foreach ($t in $tools) {
        $i++
        Write-Progress -Activity 'DEvM verification' -Status "$($t.name) ($i of $($tools.Count))" -PercentComplete (($i / [math]::Max($tools.Count, 1)) * 100)
        $results += Test-DEvMToolHealth -Tool $t -Distro $Distro
    }
    Write-Progress -Activity 'DEvM verification' -Completed
    return $results
}
