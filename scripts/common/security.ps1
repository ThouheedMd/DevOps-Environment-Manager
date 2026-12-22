<#
    DEvM - scripts/common/security.ps1
    Input validation, safe command execution, URL and hash checks.
    ASCII only, PowerShell 7 and Windows PowerShell 5.1 compatible.

    Design rules:
      * Commands are NEVER built as strings and run with Invoke-Expression.
      * Executables are resolved with Get-Command and run with an argument ARRAY.
      * Package ids and command names must match strict patterns.
#>

$script:DEvMAllowedManagers = @('winget', 'apt', 'pip', 'wsl', 'manual')

function Test-DEvMSafeIdentifier {
    <#
    .SYNOPSIS
        Returns $true only if Value matches the strict pattern for its Kind.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory)][ValidateSet('winget', 'apt', 'pip', 'command', 'distro')][string]$Kind
    )
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $patterns = @{
        winget  = '^[A-Za-z0-9][A-Za-z0-9.\-_+]{1,127}$'
        apt     = '^[a-z0-9][a-z0-9+.\-]{1,63}$'
        pip     = '^[A-Za-z0-9][A-Za-z0-9._\-]{0,63}$'
        command = '^[A-Za-z0-9][A-Za-z0-9._\-]{0,63}$'
        distro  = '^[A-Za-z0-9][A-Za-z0-9._\-]{0,63}$'
    }
    return ($Value -cmatch $patterns[$Kind])
}

function Test-DEvMTrustedUrl {
    <#
    .SYNOPSIS
        Returns $true for absolute https URLs without embedded credentials whose
        host is (a subdomain of) one of the trusted hosts.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()][AllowEmptyString()][string]$Url,
        [string[]]$TrustedHosts = @()
    )
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    $uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$uri)) { return $false }
    if ($uri.Scheme -ne 'https') { return $false }
    if (-not [string]::IsNullOrEmpty($uri.UserInfo)) { return $false }
    foreach ($h in $TrustedHosts) {
        if ([string]::IsNullOrWhiteSpace($h)) { continue }
        if ($uri.Host -ieq $h) { return $true }
        if ($uri.Host.EndsWith('.' + $h, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Test-DEvMFileHash {
    <#
    .SYNOPSIS
        Compares a file's hash with an expected value (case-insensitive).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ExpectedHash,
        [ValidateSet('SHA256', 'SHA384', 'SHA512')][string]$Algorithm = 'SHA256'
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm $Algorithm).Hash
    $expected = ($ExpectedHash -replace '\s', '')
    return ($actual -ieq $expected)
}

function Format-DEvMCommandLine {
    <#
    .SYNOPSIS
        Builds a display-only command line (never executed as text).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @()
    )
    $parts = @($FilePath)
    foreach ($a in $ArgumentList) {
        if ($a -match '\s') { $parts += ('"{0}"' -f $a) } else { $parts += $a }
    }
    return ($parts -join ' ')
}

function Test-DEvMAdmin {
    <#
    .SYNOPSIS
        $true when the current Windows process is elevated. $false elsewhere.
    #>
    [CmdletBinding()]
    param()
    if ($env:OS -ne 'Windows_NT') { return $false }
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch { return $false }
}

function Invoke-DEvMCommand {
    <#
    .SYNOPSIS
        Runs an external program safely and captures its output.
    .OUTPUTS
        PSCustomObject: Found, ExitCode, Output (string[]), Path
    .NOTES
        FilePath must be a bare command name (no paths, no metacharacters).
        Native stderr is merged into Output and never throws.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @()
    )
    if (-not (Test-DEvMSafeIdentifier -Value $FilePath -Kind command)) {
        throw "Refusing to run unsafe command name: '$FilePath'"
    }
    $cmd = Get-Command -Name $FilePath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) {
        return [pscustomobject]@{ Found = $false; ExitCode = $null; Output = @(); Path = $null }
    }

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = 0
    try {
        $raw = & $cmd.Source @ArgumentList 2>&1
        $code = $LASTEXITCODE
        $lines = @($raw | ForEach-Object { ("$_" -replace "`0", '').TrimEnd() })
        return [pscustomobject]@{ Found = $true; ExitCode = $code; Output = $lines; Path = $cmd.Source }
    }
    catch {
        return [pscustomobject]@{ Found = $true; ExitCode = -1; Output = @($_.Exception.Message); Path = $cmd.Source }
    }
    finally {
        $ErrorActionPreference = $previous
    }
}
