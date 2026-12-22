<#
    DEvM - scripts/common/logging.ps1
    Phase 2, Step 1: logging engine with secret redaction.
    Works in PowerShell 7 and Windows PowerShell 5.1.

    Usage (dot-source it):
        . .\scripts\common\logging.ps1
        Initialize-DEvMLog -LogDirectory .\logs
        Write-DEvMLog -Level INFO -Message 'Starting'
#>

# Module-level state (script scope, set by Initialize-DEvMLog)
$script:DEvMLogPath  = $null
$script:DEvMMinLevel = 'INFO'
$script:DEvMLevelRank = @{ DEBUG = 0; INFO = 1; WARN = 2; ERROR = 3 }

function Protect-DEvMSecret {
    <#
    .SYNOPSIS
        Returns the text with likely secrets replaced by [REDACTED].
    .DESCRIPTION
        Best-effort pattern matching. It cannot catch every possible secret,
        so callers should still avoid passing secrets to the logger.
    #>
    [CmdletBinding()]
    param([AllowNull()][AllowEmptyString()][string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return $Text }

    # Known token formats
    $Text = $Text -replace 'github_pat_[A-Za-z0-9_]{20,}', '[REDACTED]'
    $Text = $Text -replace '\bgh[pousr]_[A-Za-z0-9]{20,}', '[REDACTED]'
    $Text = $Text -replace '\b(AKIA|ASIA)[0-9A-Z]{16}\b', '[REDACTED]'

    # Authorization: Bearer <token>
    $Text = $Text -replace '(?i)(bearer\s+)[A-Za-z0-9\-\._~\+/]+=*', '$1[REDACTED]'

    # Credentials inside URLs: scheme://user:password@host
    $Text = $Text -replace '(?i)([a-z][a-z0-9+.\-]*://)([^/\s:@]+):([^@\s/]+)@', '$1$2:[REDACTED]@'

    # key=value or key: value where the key looks sensitive
    $pattern = '(?i)([A-Za-z0-9_\-]*(?:password|passwd|pwd|secret|token|api[_\-]?key|access[_\-]?key)[A-Za-z0-9_\-]*)(\s*[=:]\s*)("[^"]*"|''[^'']*''|\S+)'
    $Text = $Text -replace $pattern, '$1$2[REDACTED]'

    return $Text
}

function Initialize-DEvMLog {
    <#
    .SYNOPSIS
        Creates the log directory (if needed) and starts a new timestamped log file.
    .OUTPUTS
        The full path of the log file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$LogDirectory,
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$MinimumLevel = 'INFO'
    )

    if (-not (Test-Path -LiteralPath $LogDirectory)) {
        New-Item -ItemType Directory -Path $LogDirectory -Force | Out-Null
    }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $resolved = (Resolve-Path -LiteralPath $LogDirectory).ProviderPath
    $script:DEvMLogPath  = Join-Path $resolved "devm-$stamp.log"
    $script:DEvMMinLevel = $MinimumLevel

    # Create the file now so a permissions problem fails early
    [System.IO.File]::WriteAllText($script:DEvMLogPath, '', (New-Object System.Text.UTF8Encoding($false)))
    return $script:DEvMLogPath
}

function Get-DEvMLogPath {
    [CmdletBinding()]
    param()
    return $script:DEvMLogPath
}

function Write-DEvMLog {
    <#
    .SYNOPSIS
        Writes a redacted, timestamped message to the console and the log file.
    .NOTES
        Logging must never break the caller: file write errors are reported as a
        warning and swallowed.
    #>
    [CmdletBinding()]
    param(
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')][string]$Level = 'INFO',
        [Parameter(Mandatory, Position = 0)][AllowEmptyString()][string]$Message,
        [switch]$NoConsole
    )

    if ($script:DEvMLevelRank[$Level] -lt $script:DEvMLevelRank[$script:DEvMMinLevel]) { return }

    $safe = Protect-DEvMSecret -Text $Message
    $time = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss.fffzzz'
    $line = '{0} [{1}] {2}' -f $time, $Level, $safe

    if (-not $NoConsole) {
        $color = switch ($Level) {
            'DEBUG' { 'DarkGray' }
            'INFO'  { 'White' }
            'WARN'  { 'Yellow' }
            'ERROR' { 'Red' }
        }
        Write-Host $line -ForegroundColor $color
    }

    if ($script:DEvMLogPath) {
        try {
            [System.IO.File]::AppendAllText($script:DEvMLogPath, $line + [Environment]::NewLine,
                (New-Object System.Text.UTF8Encoding($false)))
        }
        catch {
            Write-Warning "DEvM log write failed: $($_.Exception.Message)"
        }
    }
}
