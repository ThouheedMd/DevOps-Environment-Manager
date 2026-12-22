<#
    DEvM - scripts/check-system.ps1
    System compatibility check (read-only).
#>

function Invoke-DEvMSystemCheck {
    <#
    .SYNOPSIS
        Gathers system facts and returns compatibility results (no output printed).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $distro = [string](Get-DEvMProp $Config.Settings 'defaultDistro' 'Ubuntu')
    $netHost = [string](Get-DEvMProp $Config.Settings 'networkTestHost' 'github.com')
    $sys = Get-DEvMSystemInfo
    $wsl = Get-DEvMWslState -Distro $distro
    $net = Test-DEvMNetwork -HostName $netHost
    $checks = @(Test-DEvMCompatibility -SystemInfo $sys -WslState $wsl -NetworkOk $net -Settings $Config.Settings)
    return [pscustomobject]@{ System = $sys; Wsl = $wsl; NetworkOk = $net; Checks = $checks }
}

function Show-DEvMSystemCheck {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    Write-Host ''
    Write-Host '--- System compatibility check (read-only) ---' -ForegroundColor Cyan
    $r = Invoke-DEvMSystemCheck -Config $Config
    foreach ($c in $r.Checks) {
        $color = switch ($c.Status) {
            'Pass' { 'Green' }
            'Warn' { 'Yellow' }
            'Fail' { 'Red' }
            default { 'Gray' }
        }
        Write-Host ('[{0,-4}] {1,-26} {2}' -f $c.Status, $c.Check, $c.Detail) -ForegroundColor $color
    }
    $fails = @($r.Checks | Where-Object { $_.Status -eq 'Fail' }).Count
    $warns = @($r.Checks | Where-Object { $_.Status -eq 'Warn' }).Count
    Write-Host ''
    Write-Host "Result: $fails failed, $warns warnings." -ForegroundColor Cyan
    Write-DEvMLog -Level INFO -Message "System check finished: $fails failed, $warns warnings." -NoConsole
    return $r
}
