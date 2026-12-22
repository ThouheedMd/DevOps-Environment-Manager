<#
    DEvM - scripts/common/doctor.ps1
    Environment Doctor, readiness score, security audit, category summary.
    All functions are read-only and work on data passed in, so they are unit-testable.
    Depends on: config.ps1, dependencies.ps1, management.ps1
#>

$script:DEvMSeverityOrder = @{ High = 0; Medium = 1; Low = 2; Info = 3 }

function New-DEvMFinding {
    [CmdletBinding()]
    param([string]$Severity, [string]$Area, [string]$Message, [string]$Suggestion = '')
    return [pscustomobject]@{ Severity = $Severity; Area = $Area; Message = $Message; Suggestion = $Suggestion }
}

function Get-DEvMReadiness {
    <#
    .SYNOPSIS
        Readiness score 0-100 for a set of verification results.
        Healthy = 1 point, Unhealthy = 0.5, NotInstalled = 0, NotApplicable is ignored.
    #>
    [CmdletBinding()]
    param([object[]]$Results = @())
    $applicable = @($Results | Where-Object { $_.Status -ne 'NotApplicable' })
    $healthy = @($applicable | Where-Object { $_.Status -eq 'Healthy' }).Count
    $unhealthy = @($applicable | Where-Object { $_.Status -eq 'Unhealthy' }).Count
    $missing = @($applicable | Where-Object { $_.Status -eq 'NotInstalled' }).Count
    $total = $applicable.Count
    $score = 0
    if ($total -gt 0) { $score = [int][math]::Round(100 * ($healthy + (0.5 * $unhealthy)) / $total) }
    $rating = 'Poor'
    if ($score -ge 90) { $rating = 'Excellent' }
    elseif ($score -ge 70) { $rating = 'Good' }
    elseif ($score -ge 40) { $rating = 'Fair' }
    return [pscustomobject]@{ Score = $score; Rating = $rating; Healthy = $healthy; Unhealthy = $unhealthy; Missing = $missing; Total = $total }
}

function Get-DEvMProfileReadiness {
    <#
    .SYNOPSIS
        Readiness score of every profile (built-in and custom) from verification results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = @())
    $rows = @()
    foreach ($p in $Config.Profiles) {
        $ids = @(Get-DEvMProfileToolIds -Config $Config -ProfileName ([string]$p.name))
        $subset = @($Results | Where-Object { $ids -contains [string]$_.Id })
        $r = Get-DEvMReadiness -Results $subset
        $rows += [pscustomobject]@{ Profile = [string]$p.name; Score = $r.Score; Rating = $r.Rating; Healthy = $r.Healthy; Total = $r.Total }
    }
    return $rows
}

function Get-DEvMCategorySummary {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = @())
    $rows = @()
    foreach ($c in $Config.Categories) {
        $rs = @($Results | Where-Object { [string]$_.Category -eq [string]$c.id })
        $rows += [pscustomobject]@{
            Category        = [string]$c.name
            Tools           = $rs.Count
            Healthy         = @($rs | Where-Object { $_.Status -eq 'Healthy' }).Count
            NeedsAttention  = @($rs | Where-Object { $_.Status -eq 'Unhealthy' }).Count
            Missing         = @($rs | Where-Object { $_.Status -eq 'NotInstalled' }).Count
            NoCheck         = @($rs | Where-Object { $_.Status -eq 'NotApplicable' }).Count
        }
    }
    return $rows
}

function Get-DEvMMissingDependencies {
    <#
    .SYNOPSIS
        Conflict detection: installed tools whose declared runtime dependency is not detected.
        The install-time-only dependency 'winget' is ignored.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Config, [object[]]$Results = @())
    $byId = @{}
    foreach ($r in $Results) { $byId[[string]$r.Id] = $r }
    $rows = @()
    foreach ($t in $Config.Tools) {
        $r = $byId[[string]$t.id]
        if ($null -eq $r) { continue }
        if (@('Healthy', 'Unhealthy') -notcontains $r.Status) { continue }
        foreach ($d in @(Get-DEvMToolDeps -Tool $t)) {
            if ([string]$d -eq 'winget') { continue }
            $dr = $byId[[string]$d]
            if ($null -ne $dr -and $dr.Status -eq 'NotInstalled') {
                $rows += [pscustomobject]@{ Tool = [string]$t.name; Dependency = [string]$dr.Name }
            }
        }
    }
    return $rows
}

function Invoke-DEvMDoctor {
    <#
    .SYNOPSIS
        Diagnoses common problems from verification results, compatibility checks and PATH rows.
        Returns findings sorted by severity (High first), each with a suggested fix.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [object[]]$Results = @(),
        [object[]]$Checks = @(),
        [object[]]$PathRows = @()
    )
    $f = New-Object 'System.Collections.Generic.List[object]'
    $byId = @{}
    foreach ($r in $Results) { $byId[[string]$r.Id] = $r }

    foreach ($c in $Checks) {
        if ($c.Status -eq 'Fail') { $f.Add((New-DEvMFinding 'High' 'System' "$($c.Check): $($c.Detail)" 'This blocks parts of DEvM. Resolve it first (for example update Windows).')) }
        elseif ($c.Status -eq 'Warn' -and $c.Check -notin @('WSL', 'Ubuntu (WSL)')) {
            $f.Add((New-DEvMFinding 'Medium' 'System' "$($c.Check): $($c.Detail)" 'Review the value; DEvM still works but some tools may struggle.'))
        }
    }

    $wg = $byId['winget']
    if ($null -ne $wg -and $wg.Status -ne 'Healthy') {
        $f.Add((New-DEvMFinding 'High' 'Package manager' 'WinGet is not working, so DEvM cannot install, update or uninstall WinGet-based tools.' "Install 'App Installer' from the Microsoft Store, or run: Install-Module Microsoft.WinGet.Client -Scope CurrentUser; Repair-WinGetPackageManager"))
    }

    foreach ($r in $Results) {
        if ($r.Status -eq 'Unhealthy') {
            $failed = @($r.Checks | Where-Object { -not $_.Passed })
            $why = ''
            if ($failed.Count -gt 0) { $why = [string]$failed[0].Detail }
            $tip = 'Check that the tool or its service is running, then verify again.'
            if ($r.Id -eq 'docker') { $tip = 'Start Docker Desktop and wait until the engine says it is running, then verify again.' }
            $f.Add((New-DEvMFinding 'Medium' $r.Name "$($r.Name) is installed but its health check failed. $why" $tip))
        }
        elseif ($r.Status -eq 'NotInstalled') {
            $onPath = @($r.Checks | Where-Object { $_.Check -eq 'Command available' -and $_.Passed }).Count -gt 0
            $tool = $Config.Tools | Where-Object { [string]$_.id -eq [string]$r.Id } | Select-Object -First 1
            $verify = Get-DEvMProp $tool 'verify'
            $inWsl = ([string](Get-DEvMProp $verify 'runIn' '') -eq 'wsl')
            # WSL tools: 'on PATH' only means wsl.exe exists, so a failure just means the tool is not installed.
            # The Kubernetes cluster check is reported separately (kubectl finding below).
            if ($onPath -and -not $inWsl -and [string]$r.Id -ne 'kubernetes') {
                $f.Add((New-DEvMFinding 'Medium' $r.Name "$($r.Name) was found on PATH but its verification command failed." 'Run the tool manually to see the error. Reinstall or repair it if it is broken.'))
            }
        }
    }

    $docker = $byId['docker']; $wsl2 = $byId['wsl2']
    if ($null -ne $docker -and @('Healthy', 'Unhealthy') -contains $docker.Status -and $null -ne $wsl2 -and $wsl2.Status -ne 'Healthy') {
        $f.Add((New-DEvMFinding 'Medium' 'Docker' 'Docker Desktop is installed but WSL2 is not healthy (its usual backend).' 'Check WSL with: wsl --status'))
    }
    $kubectl = $byId['kubectl']; $k8s = $byId['kubernetes']
    if ($null -ne $kubectl -and $kubectl.Status -eq 'Healthy' -and $null -ne $k8s -and $k8s.Status -eq 'NotInstalled') {
        $f.Add((New-DEvMFinding 'Info' 'Kubernetes' 'kubectl is installed but no Kubernetes cluster is reachable.' 'Enable Kubernetes in Docker Desktop or run: minikube start'))
    }

    foreach ($row in @(Get-DEvMMissingDependencies -Config $Config -Results $Results)) {
        $f.Add((New-DEvMFinding 'Low' $row.Tool "$($row.Tool) is installed but its dependency '$($row.Dependency)' was not detected." "Install or repair $($row.Dependency) (DEvM can install it if it is automated)."))
    }

    $missingPath = @($PathRows | Where-Object { -not $_.Exists })
    $dupPath = @($PathRows | Where-Object { $_.Duplicate })
    if ($missingPath.Count -gt 0) { $f.Add((New-DEvMFinding 'Low' 'PATH' "$($missingPath.Count) PATH entries point to folders that do not exist." 'Remove stale entries in Settings > System > About > Advanced system settings > Environment Variables. DEvM never edits PATH.')) }
    if ($dupPath.Count -gt 0) { $f.Add((New-DEvMFinding 'Info' 'PATH' "$($dupPath.Count) duplicate PATH entries." 'Harmless, but you can remove the duplicates by hand.')) }

    return @($f.ToArray() | Sort-Object { $script:DEvMSeverityOrder[$_.Severity] })
}

function Invoke-DEvMSecurityAudit {
    <#
    .SYNOPSIS
        Read-only security and permission checks. Status: Pass, Warn or Fail.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [object[]]$PathRows = @(),
        [object[]]$ExecutionPolicies = $null,
        [bool]$IsAdmin = (Test-DEvMAdmin),
        [string]$UserHome = $HOME
    )
    $out = New-Object 'System.Collections.Generic.List[object]'
    function Add-Audit([string]$Check, [string]$Status, [string]$Detail) {
        $out.Add([pscustomobject]@{ Check = $Check; Status = $Status; Detail = $Detail })
    }

    if ($IsAdmin) { Add-Audit 'Privileges' 'Warn' 'Running elevated. Only WSL installation needs this; use a normal window otherwise.' }
    else { Add-Audit 'Privileges' 'Pass' 'Running without administrator rights.' }

    if ($null -eq $ExecutionPolicies) {
        try { $ExecutionPolicies = @(Get-ExecutionPolicy -List) } catch { $ExecutionPolicies = @() }
    }
    $loose = @($ExecutionPolicies | Where-Object { @('CurrentUser', 'LocalMachine') -contains [string]$_.Scope -and @('Unrestricted', 'Bypass') -contains [string]$_.ExecutionPolicy })
    if ($loose.Count -gt 0) { Add-Audit 'Execution policy' 'Warn' ("Permanently set to " + (($loose | ForEach-Object { "$($_.Scope)=$($_.ExecutionPolicy)" }) -join ', ') + '. Prefer RemoteSigned and use -Scope Process Bypass when needed.') }
    else { Add-Audit 'Execution policy' 'Pass' 'No permanent Unrestricted or Bypass policy (user or machine scope).' }

    $auto = @($Config.Tools | Where-Object { $_.support -eq 'automated' })
    $allowed = @('winget', 'apt', 'pip', 'wsl')
    $bad = @($auto | Where-Object { $allowed -notcontains [string]$_.package.manager })
    if ($bad.Count -eq 0) { Add-Audit 'Install sources' 'Pass' "$($auto.Count) automated tools use only official package managers (winget, apt, pip, wsl)." }
    else { Add-Audit 'Install sources' 'Fail' ("Unexpected package managers: " + (($bad | ForEach-Object { $_.id }) -join ', ')) }

    $hosts = @(Get-DEvMProp $Config.Settings 'trustedHosts' @())
    if ($hosts.Count -gt 0) { Add-Audit 'Trusted hosts' 'Pass' "$($hosts.Count) hosts configured for URL validation (https only)." }
    else { Add-Audit 'Trusted hosts' 'Warn' 'No trustedHosts configured in settings.json.' }

    $missing = @($PathRows | Where-Object { -not $_.Exists })
    $dups = @($PathRows | Where-Object { $_.Duplicate })
    $risky = @($PathRows | Where-Object { [string]$_.Entry -match '(?i)\\(temp|tmp|downloads)(\\|$)' })
    if ($risky.Count -gt 0) { Add-Audit 'PATH: risky folders' 'Warn' ("PATH contains Temp or Downloads folders (hijack risk): " + ((@($risky | ForEach-Object { $_.Entry } | Select-Object -Unique)) -join '; ')) }
    else { Add-Audit 'PATH: risky folders' 'Pass' 'No Temp or Downloads folders on PATH.' }
    if ($missing.Count -gt 0) { Add-Audit 'PATH: missing folders' 'Warn' "$($missing.Count) entries point to folders that do not exist." }
    else { Add-Audit 'PATH: missing folders' 'Pass' 'All PATH folders exist.' }
    if ($dups.Count -gt 0) { Add-Audit 'PATH: duplicates' 'Warn' "$($dups.Count) duplicate entries." }
    else { Add-Audit 'PATH: duplicates' 'Pass' 'No duplicate entries.' }

    $rx = '(?i)(password|passwd|pwd|secret|token|api[_-]?key)\s*[=:]\s*(?!\[REDACTED\])\S+|gh[pousr]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}'
    $hits = @()
    foreach ($sub in @('logs', 'reports')) {
        $dir = Join-Path $Config.Root $sub
        if (Test-Path -LiteralPath $dir) {
            foreach ($file in @(Get-ChildItem -LiteralPath $dir -File -Recurse -ErrorAction SilentlyContinue | Where-Object { @('.log', '.md', '.json', '.jsonl', '.txt') -contains $_.Extension })) {
                $text = [System.IO.File]::ReadAllText($file.FullName)
                if ($text -match $rx) { $hits += $file.Name }
            }
        }
    }
    if ($hits.Count -eq 0) { Add-Audit 'Secrets in logs and reports' 'Pass' 'No secret-like text found in logs or reports.' }
    else { Add-Audit 'Secrets in logs and reports' 'Fail' ("Secret-like text found in: " + ($hits -join ', ') + '. Delete these files and report the problem.') }

    $gi = Join-Path $Config.Root '.gitignore'
    if (Test-Path -LiteralPath $gi) {
        $giText = [System.IO.File]::ReadAllText($gi)
        $need = @('logs/', 'reports/', 'backups/', '*.local.json')
        $lack = @($need | Where-Object { -not $giText.Contains($_) })
        if ($lack.Count -eq 0) { Add-Audit 'Git ignore rules' 'Pass' 'logs, reports, backups and local config are ignored by Git.' }
        else { Add-Audit 'Git ignore rules' 'Warn' ("Missing in .gitignore: " + ($lack -join ', ')) }
    }
    else { Add-Audit 'Git ignore rules' 'Warn' 'No .gitignore found in the project.' }

    if (Test-Path -LiteralPath (Join-Path $UserHome '.git-credentials')) {
        Add-Audit 'Git credential file' 'Warn' '~/.git-credentials stores credentials in plain text. Prefer Git Credential Manager.'
    }
    else { Add-Audit 'Git credential file' 'Pass' 'No plain-text ~/.git-credentials file.' }

    return $out.ToArray()
}
