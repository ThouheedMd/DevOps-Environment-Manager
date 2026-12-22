<#
    DEvM - scripts/common/history.ps1
    Installation history (JSON Lines file in the logs folder) and the "undo last run" data.
    Depends on: logging.ps1 (Protect-DEvMSecret, Write-DEvMLog), config.ps1 (Get-DEvMProp)
    Messages are redacted before they are stored.
#>

function Get-DEvMHistoryPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config)
    $dir = [string](Get-DEvMProp $Config.Settings 'logDirectory' 'logs')
    return (Join-Path (Join-Path $Config.Root $dir) 'history.jsonl')
}

function New-DEvMRunId {
    [CmdletBinding()]
    param()
    return ((Get-Date -Format 'yyyyMMddHHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
}

function Add-DEvMHistory {
    <#
    .SYNOPSIS
        Appends one JSON line per result. Never rewrites or deletes existing history.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][object[]]$Results,
        [string]$RunId = ''
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $enc = New-Object System.Text.UTF8Encoding($false)
    foreach ($r in $Results) {
        $entry = [ordered]@{
            time      = (Get-Date).ToString('o')
            runId     = $RunId
            operation = [string]$r.Operation
            id        = [string]$r.Id
            name      = [string]$r.Name
            status    = [string]$r.Status
            version   = [string]$r.Version
            message   = (Protect-DEvMSecret -Text ([string]$r.Message))
        }
        $line = ($entry | ConvertTo-Json -Compress)
        [System.IO.File]::AppendAllText($Path, $line + [Environment]::NewLine, $enc)
    }
}

function Get-DEvMHistory {
    <#
    .SYNOPSIS
        Reads history entries (oldest first). Last = 0 returns everything. Bad lines are ignored.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [int]$Last = 50)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
    $entries = @()
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try { $entries += ($line | ConvertFrom-Json) } catch { }
    }
    if ($Last -gt 0 -and $entries.Count -gt $Last) { $entries = @($entries | Select-Object -Last $Last) }
    return $entries
}

function Get-DEvMLastInstallRun {
    <#
    .SYNOPSIS
        Returns the entries (status Installed) of the most recent run that installed something.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $all = @(Get-DEvMHistory -Path $Path -Last 0)
    $installed = @($all | Where-Object { $_.operation -eq 'Install' -and $_.status -eq 'Installed' -and $_.runId })
    if ($installed.Count -eq 0) { return @() }
    $run = [string]$installed[$installed.Count - 1].runId
    return @($installed | Where-Object { [string]$_.runId -eq $run })
}

function Save-DEvMHistoryResults {
    <#
    .SYNOPSIS
        Records the meaningful results of a real run (dry runs and no-ops are not recorded).
        Failing to write history never breaks the caller.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = @(), [string]$RunId = '')
    $skip = @('DryRun', 'AlreadyInstalled', 'Manual', 'NotInstalled')
    $keep = @($Results | Where-Object { $skip -notcontains $_.Status })
    if ($keep.Count -eq 0) { return }
    try { Add-DEvMHistory -Path (Get-DEvMHistoryPath -Config $Config) -Results $keep -RunId $RunId }
    catch { Write-DEvMLog -Level WARN -Message "Could not write history: $($_.Exception.Message)" -NoConsole }
}
