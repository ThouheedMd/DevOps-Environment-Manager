<#
    DEvM - scripts/common/reporting.ps1
    System inventory, installation reports, report files (JSON + Markdown).
    Depends on: logging.ps1 (Protect-DEvMSecret), detection.ps1, verification.ps1
    All report text passes through Protect-DEvMSecret before it is written.
#>

function New-DEvMInventory {
    <#
    .SYNOPSIS
        Builds a system + software inventory object (read-only).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [string]$Distro = 'Ubuntu', [object[]]$ToolResults = $null)
    $sys = Get-DEvMSystemInfo
    $wsl = Get-DEvMWslState -Distro $Distro
    if ($null -eq $ToolResults) { $ToolResults = @(Invoke-DEvMVerifyAll -Config $Config -Distro $Distro) }
    return [pscustomobject]@{
        GeneratedAt = (Get-Date).ToString('o')
        DEvMVersion = [string](Get-DEvMProp $Config.Settings 'projectVersion' '')
        System      = $sys
        Wsl         = $wsl
        Tools       = @($ToolResults)
    }
}

function ConvertTo-DEvMMarkdownCell {
    param($Value)
    $s = [string]$Value
    return ($s -replace '\|', '/' -replace '\r?\n', ' ')
}

function ConvertTo-DEvMInventoryMarkdown {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Inventory)
    $s = $Inventory.System
    $lines = @(
        '# DEvM Environment Report', '',
        "Generated: $($Inventory.GeneratedAt)", '',
        '## System', '',
        "- OS: $($s.OSCaption) (build $($s.OSBuild))",
        "- Architecture: $($s.Architecture)",
        "- PowerShell: $($s.PowerShellVersion) ($($s.PowerShellEdition))",
        "- Administrator: $($s.IsAdmin)",
        "- RAM: $($s.RamGB) GB",
        "- System drive free: $($s.SystemDriveFreeGB) GB",
        "- WSL installed: $($Inventory.Wsl.WslInstalled); Ubuntu: $($Inventory.Wsl.UbuntuInstalled)",
        '', '## Tools', '',
        '| Tool | Status | Version | Source | Support |', '|---|---|---|---|---|'
    )
    foreach ($t in $Inventory.Tools) {
        $lines += ('| {0} | {1} | {2} | {3} | {4} |' -f (ConvertTo-DEvMMarkdownCell $t.Name), $t.Status,
            (ConvertTo-DEvMMarkdownCell $t.Version), (ConvertTo-DEvMMarkdownCell $t.Source), $t.Support)
    }
    $healthy = @($Inventory.Tools | Where-Object { $_.Status -eq 'Healthy' }).Count
    $lines += @('', "Healthy tools: $healthy of $(@($Inventory.Tools).Count)", '')
    return ($lines -join [Environment]::NewLine)
}

function ConvertTo-DEvMOperationMarkdown {
    <#
    .SYNOPSIS
        Markdown report for install/update/uninstall results (failure details included, secrets redacted later).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Results, [string]$Title = 'DEvM Operation Report')
    $lines = @("# $Title", '', "Generated: $((Get-Date).ToString('o'))", '',
        '| Tool | Operation | Status | Details |', '|---|---|---|---|')
    foreach ($r in $Results) {
        $lines += ('| {0} | {1} | {2} | {3} |' -f (ConvertTo-DEvMMarkdownCell $r.Name), $r.Operation, $r.Status, (ConvertTo-DEvMMarkdownCell $r.Message))
    }
    $failed = @($Results | Where-Object { $_.Status -in @('Failed', 'Blocked', 'Unverified') })
    if ($failed.Count -gt 0) {
        $lines += @('', '## Failures and follow-ups', '')
        foreach ($f in $failed) {
            $lines += "- **$($f.Name)** ($($f.Status)): $($f.Message)"
            foreach ($c in @($f.Commands)) { $lines += "  - command: ``$c``" }
        }
    }
    $lines += ''
    return ($lines -join [Environment]::NewLine)
}

function Export-DEvMReport {
    <#
    .SYNOPSIS
        Writes <Name>-<timestamp>.json and .md into Directory (never overwrites; secrets redacted).
    .OUTPUTS
        Hashtable-like object with Json and Markdown paths.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Object,
        [Parameter(Mandatory)][string]$Markdown
    )
    if ($Name -notmatch '^[A-Za-z0-9\-]+$') { throw "Invalid report name: '$Name'" }
    if (-not (Test-Path -LiteralPath $Directory)) { New-Item -ItemType Directory -Path $Directory -Force | Out-Null }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $base = Join-Path (Resolve-Path -LiteralPath $Directory).ProviderPath "devm-$Name-$stamp"
    $jsonPath = "$base.json"
    $mdPath = "$base.md"
    $n = 1
    while ((Test-Path -LiteralPath $jsonPath) -or (Test-Path -LiteralPath $mdPath)) {
        $jsonPath = "$base-$n.json"; $mdPath = "$base-$n.md"; $n++
    }
    $enc = New-Object System.Text.UTF8Encoding($false)
    $json = Protect-DEvMSecret -Text ($Object | ConvertTo-Json -Depth 8)
    [System.IO.File]::WriteAllText($jsonPath, $json, $enc)
    [System.IO.File]::WriteAllText($mdPath, (Protect-DEvMSecret -Text $Markdown), $enc)
    return [pscustomobject]@{ Json = $jsonPath; Markdown = $mdPath }
}

function ConvertTo-DEvMAuditMarkdown {
    <#
    .SYNOPSIS
        Markdown text of the complete environment audit (readiness, doctor findings, security audit).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Readiness,
        [object[]]$Findings = @(),
        [object[]]$Audit = @(),
        [object[]]$Categories = @(),
        [object[]]$Profiles = @()
    )
    $lines = @('# DEvM Environment Audit', '', "Generated: $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))", '')
    $lines += '## Readiness'
    $lines += ''
    $lines += ('Score: **{0}/100** ({1}) - {2} healthy, {3} need attention, {4} not installed, out of {5} detectable tools.' -f $Readiness.Score, $Readiness.Rating, $Readiness.Healthy, $Readiness.Unhealthy, $Readiness.Missing, $Readiness.Total)
    $lines += ''
    if (@($Categories).Count -gt 0) {
        $lines += '| Category | Tools | Healthy | Needs attention | Missing |'
        $lines += '|---|---|---|---|---|'
        foreach ($c in $Categories) { $lines += ('| {0} | {1} | {2} | {3} | {4} |' -f (ConvertTo-DEvMMarkdownCell $c.Category), $c.Tools, $c.Healthy, $c.NeedsAttention, $c.Missing) }
        $lines += ''
    }
    if (@($Profiles).Count -gt 0) {
        $lines += '| Profile | Score | Rating |'
        $lines += '|---|---|---|'
        foreach ($p in $Profiles) { $lines += ('| {0} | {1} | {2} |' -f (ConvertTo-DEvMMarkdownCell $p.Profile), $p.Score, $p.Rating) }
        $lines += ''
    }
    $lines += '## Doctor findings'
    $lines += ''
    if (@($Findings).Count -eq 0) { $lines += 'No problems found.' }
    else {
        $lines += '| Severity | Area | Finding | Suggested fix |'
        $lines += '|---|---|---|---|'
        foreach ($f in $Findings) { $lines += ('| {0} | {1} | {2} | {3} |' -f $f.Severity, (ConvertTo-DEvMMarkdownCell $f.Area), (ConvertTo-DEvMMarkdownCell $f.Message), (ConvertTo-DEvMMarkdownCell $f.Suggestion)) }
    }
    $lines += ''
    $lines += '## Security audit'
    $lines += ''
    $lines += '| Check | Status | Detail |'
    $lines += '|---|---|---|'
    foreach ($a in $Audit) { $lines += ('| {0} | {1} | {2} |' -f (ConvertTo-DEvMMarkdownCell $a.Check), $a.Status, (ConvertTo-DEvMMarkdownCell $a.Detail)) }
    $lines += ''
    return ($lines -join [Environment]::NewLine)
}
