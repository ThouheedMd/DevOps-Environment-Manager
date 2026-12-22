<#
.SYNOPSIS
    Test runner: runs all unit and integration tests with Pester 5.

.EXAMPLE
    .\tests\Pester.Tests.ps1
    .\tests\Pester.Tests.ps1 -Suite Unit

.NOTES
    Requires Pester 5:  Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
#>
[CmdletBinding()]
param([ValidateSet('All', 'Unit', 'Integration')][string]$Suite = 'All')

# If Pester itself discovers this file (Invoke-Pester .\tests), do nothing: the real tests live in unit\ and integration\.
if (@(Get-PSCallStack | Where-Object { $_.Command -like 'Invoke-Pester*' }).Count -gt 0) { return }

$pester = Get-Module -ListAvailable -Name Pester | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester -or $pester.Version.Major -lt 5) {
    Write-Host 'Pester 5 is required. Run: Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck' -ForegroundColor Red
    exit 2
}
Import-Module Pester -MinimumVersion 5.0

$paths = @()
if ($Suite -in @('All', 'Unit')) { $paths += (Join-Path $PSScriptRoot 'unit') }
if ($Suite -in @('All', 'Integration')) { $paths += (Join-Path $PSScriptRoot 'integration') }

$config = New-PesterConfiguration
$config.Run.Path = $paths
$config.Run.Exit = $true
$config.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $config
