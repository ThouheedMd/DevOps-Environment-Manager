<#
    DEvM - scripts/common/installation.ps1
    Install / update / uninstall engine, install plans, resource estimates.
    Depends on: security.ps1, config.ps1, dependencies.ps1, detection.ps1, logging.ps1

    Safety rules implemented here:
      * Only package managers listed in the manifest allowlist are used.
      * Commands are built from validated manifest data and run as argument arrays.
      * Existing installations are never replaced silently.
      * DEvM never elevates itself; tools that need an elevated shell are blocked with a message.
      * Every install is verified afterwards (never assumed).
      * -DryRun shows the exact commands and runs nothing that changes the system.
#>

function New-DEvMOpResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Tool,
        [Parameter(Mandatory)][string]$Operation,
        [Parameter(Mandatory)][string]$Status,
        [string]$Message = '',
        [string[]]$Commands = @(),
        $Version = $null,
        [bool]$Verified = $false
    )
    return [pscustomobject]@{
        Id        = [string]$Tool.id
        Name      = [string]$Tool.name
        Operation = $Operation
        Status    = $Status
        Message   = $Message
        Commands  = @($Commands)
        Version   = $Version
        Verified  = $Verified
    }
}

function Get-DEvMToolCommands {
    <#
    .SYNOPSIS
        Builds the validated command list for an operation. Throws if unsupported or unsafe.
    .OUTPUTS
        Objects with FilePath, ArgumentList, Description
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Tool,
        [Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Update')][string]$Operation,
        [string]$Distro = 'Ubuntu'
    )
    $support = [string](Get-DEvMProp $Tool 'support' 'manual')
    if ($support -ne 'automated') {
        throw "'$($Tool.name)' is not automated (support: $support). Follow its documentation."
    }
    if ($Operation -eq 'Uninstall' -and -not [bool](Get-DEvMProp $Tool 'uninstall' $false)) {
        throw "Uninstall is not supported for '$($Tool.name)'."
    }
    $pkg = $Tool.package
    $mgr = [string](Get-DEvMProp $pkg 'manager' '')

    switch ($mgr) {
        'winget' {
            $wid = [string]$pkg.id
            if (-not (Test-DEvMSafeIdentifier -Value $wid -Kind winget)) { throw "Unsafe winget package id: '$wid'" }
            $common = @('--id', $wid, '--exact', '--source', 'winget')
            $agree = @('--accept-package-agreements', '--accept-source-agreements')
            if ($Operation -eq 'Install') { $a = @('install') + $common + $agree }
            elseif ($Operation -eq 'Update') { $a = @('upgrade') + $common + $agree }
            else { $a = @('uninstall') + $common }
            return @([pscustomobject]@{ FilePath = 'winget'; ArgumentList = $a; Description = "winget $Operation $wid" })
        }
        'pip' {
            $n = [string]$pkg.name
            if (-not (Test-DEvMSafeIdentifier -Value $n -Kind pip)) { throw "Unsafe pip package name: '$n'" }
            if ($Operation -eq 'Install') { $a = @('-m', 'pip', 'install', '--user', $n) }
            elseif ($Operation -eq 'Update') { $a = @('-m', 'pip', 'install', '--user', '--upgrade', $n) }
            else { $a = @('-m', 'pip', 'uninstall', '-y', $n) }
            return @([pscustomobject]@{ FilePath = 'python'; ArgumentList = $a; Description = "pip $Operation $n" })
        }
        'apt' {
            $n = [string]$pkg.name
            if (-not (Test-DEvMSafeIdentifier -Value $n -Kind apt)) { throw "Unsafe apt package name: '$n'" }
            if (-not (Test-DEvMSafeIdentifier -Value $Distro -Kind distro)) { throw "Unsafe distro name: '$Distro'" }
            $base = @('-d', $Distro, '--exec', 'sudo', 'apt-get')
            if ($Operation -eq 'Install') {
                return @(
                    [pscustomobject]@{ FilePath = 'wsl'; ArgumentList = ($base + @('update')); Description = 'apt-get update' },
                    [pscustomobject]@{ FilePath = 'wsl'; ArgumentList = ($base + @('install', '-y', $n)); Description = "apt-get install $n" }
                )
            }
            if ($Operation -eq 'Update') {
                return @([pscustomobject]@{ FilePath = 'wsl'; ArgumentList = ($base + @('install', '--only-upgrade', '-y', $n)); Description = "apt-get upgrade $n" })
            }
            return @([pscustomobject]@{ FilePath = 'wsl'; ArgumentList = ($base + @('remove', '-y', $n)); Description = "apt-get remove $n" })
        }
        'wsl' {
            $mode = [string]$pkg.mode
            if ($Operation -eq 'Uninstall') { throw "Uninstalling WSL or a distribution can destroy data and is not automated." }
            if ($Operation -eq 'Update') {
                if ($mode -ne 'feature') { throw "Updating a WSL distribution is done inside Linux (apt)." }
                return @([pscustomobject]@{ FilePath = 'wsl'; ArgumentList = @('--update'); Description = 'wsl --update' })
            }
            if ($mode -eq 'feature') {
                return @([pscustomobject]@{ FilePath = 'wsl'; ArgumentList = @('--install', '--no-distribution'); Description = 'wsl --install --no-distribution' })
            }
            if ($mode -eq 'distro') {
                $d = [string]$pkg.distro
                if (-not (Test-DEvMSafeIdentifier -Value $d -Kind distro)) { throw "Unsafe distro name: '$d'" }
                return @([pscustomobject]@{ FilePath = 'wsl'; ArgumentList = @('--install', '-d', $d); Description = "wsl --install -d $d" })
            }
            throw "Unknown wsl mode '$mode'"
        }
        default { throw "Package manager '$mgr' is not supported for automation." }
    }
}

function Update-DEvMSessionPath {
    <#
    .SYNOPSIS
        Adds machine/user PATH entries that are missing from THIS PowerShell process only,
        so freshly installed tools can be verified. Nothing persistent is modified.
    #>
    [CmdletBinding()]
    param()
    if ($env:OS -ne 'Windows_NT') { return }
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $current = @($env:Path -split ';' | Where-Object { $_ })
    $added = 0
    foreach ($p in (($machine + ';' + $user) -split ';')) {
        if ($p -and ($current -notcontains $p)) { $current += $p; $added++ }
    }
    if ($added -gt 0) {
        $env:Path = $current -join ';'
        Write-DEvMLog -Level INFO -Message "Session PATH refreshed for verification ($added new entries, current process only)."
    }
}

function Test-DEvMPackageManaged {
    <#
    .SYNOPSIS
        True when the tool's manifest package is the one the package manager knows about.
        Prevents uninstall/update of look-alike installs (for example another Python version
        or a Store app) through the wrong package id.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu')
    $pkg = Get-DEvMProp $Tool 'package'
    $mgr = [string](Get-DEvMProp $pkg 'manager' '')
    switch ($mgr) {
        'winget' {
            $id = [string]$pkg.id
            if (-not (Test-DEvMSafeIdentifier -Value $id -Kind winget)) { return $false }
            $r = Invoke-DEvMCommand -FilePath 'winget' -ArgumentList @('list', '--id', $id, '--exact', '--source', 'winget', '--accept-source-agreements')
            return ($r.Found -and $r.ExitCode -eq 0)
        }
        'pip' {
            $n = [string]$pkg.name
            if (-not (Test-DEvMSafeIdentifier -Value $n -Kind pip)) { return $false }
            $r = Invoke-DEvMCommand -FilePath 'python' -ArgumentList @('-m', 'pip', 'show', $n)
            return ($r.Found -and $r.ExitCode -eq 0)
        }
        'apt' {
            $n = [string]$pkg.name
            if (-not (Test-DEvMSafeIdentifier -Value $n -Kind apt)) { return $false }
            if (-not (Test-DEvMSafeIdentifier -Value $Distro -Kind distro)) { return $false }
            $r = Invoke-DEvMCommand -FilePath 'wsl' -ArgumentList @('-d', $Distro, '--exec', 'dpkg', '-s', $n)
            return ($r.Found -and $r.ExitCode -eq 0)
        }
        'wsl' { return $true }
        default { return $false }
    }
}

function Invoke-DEvMToolOperation {
    <#
    .SYNOPSIS
        Core engine: runs Install, Update or Uninstall for one tool with all safety checks.
    .OUTPUTS
        Result object (see New-DEvMOpResult). Status values:
        Installed, Updated, Uninstalled, AlreadyInstalled, NotInstalled, DryRun,
        Manual, Blocked, Unverified, Failed, NotManaged
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Tool,
        [Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Update')][string]$Operation,
        [string]$Distro = 'Ubuntu',
        [switch]$DryRun
    )

    $support = [string](Get-DEvMProp $Tool 'support' 'manual')
    if ($support -ne 'automated') {
        $note = [string](Get-DEvMProp $Tool 'manualNote' 'No automated support.')
        $docs = [string](Get-DEvMProp $Tool 'docs' '')
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Manual' -Message ("$note $docs").Trim()
    }

    $before = Get-DEvMToolStatus -Tool $Tool -Distro $Distro
    if ($Operation -eq 'Install' -and $before.Installed) {
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'AlreadyInstalled' -Version $before.Version -Verified $true `
            -Message "Already installed (version: $($before.Version)). Not replaced."
    }
    if ($Operation -ne 'Install' -and -not $before.Installed) {
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'NotInstalled' -Message 'Not detected on this system; nothing to do.'
    }

    if ($Operation -ne 'Install' -and -not (Test-DEvMPackageManaged -Tool $Tool -Distro $Distro)) {
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'NotManaged' `
            -Message "Detected, but not installed through DEvM's package ($($Tool.package.manager): $(Get-DEvMProp $Tool.package 'id' (Get-DEvMProp $Tool.package 'name' ''))). Not touched; manage it with whatever installed it."
    }

    try { $cmds = @(Get-DEvMToolCommands -Tool $Tool -Operation $Operation -Distro $Distro) }
    catch { return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Failed' -Message $_.Exception.Message }
    $lines = @($cmds | ForEach-Object { Format-DEvMCommandLine -FilePath $_.FilePath -ArgumentList $_.ArgumentList })

    $req = Get-DEvMProp $Tool 'requirements'
    $needsAdmin = [bool](Get-DEvMProp $req 'requiresAdmin' $false)

    if ($DryRun) {
        $msg = 'Dry run: nothing was changed.'
        if ($needsAdmin -and $Operation -eq 'Install') { $msg += ' Needs an elevated (administrator) PowerShell when run for real.' }
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'DryRun' -Message $msg -Commands $lines
    }

    if ($needsAdmin -and $Operation -eq 'Install' -and -not (Test-DEvMAdmin)) {
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Blocked' -Commands $lines `
            -Message 'Requires an elevated PowerShell. Re-open PowerShell as Administrator and run again (DEvM does not elevate itself).'
    }

    $mgr = [string]$Tool.package.manager
    if ($mgr -eq 'winget' -and $Operation -ne 'Uninstall') {
        $pre = Invoke-DEvMCommand -FilePath 'winget' -ArgumentList @('show', '--id', [string]$Tool.package.id, '--exact', '--source', 'winget', '--accept-source-agreements')
        if (-not $pre.Found) {
            return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Failed' -Commands $lines -Message "winget was not found. Install 'App Installer' first."
        }
        if ($pre.ExitCode -ne 0) {
            return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Failed' -Commands $lines `
                -Message "winget could not find package '$($Tool.package.id)' in the official source (exit code $($pre.ExitCode)). Nothing was installed."
        }
    }

    foreach ($c in $cmds) {
        $text = Format-DEvMCommandLine -FilePath $c.FilePath -ArgumentList $c.ArgumentList
        Write-DEvMLog -Level INFO -Message "Running: $text"
        $r = Invoke-DEvMCommand -FilePath $c.FilePath -ArgumentList $c.ArgumentList
        if (-not $r.Found) {
            return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Failed' -Commands $lines -Message "'$($c.FilePath)' was not found on PATH."
        }
        $tail = (@($r.Output | Where-Object { $_ } | Select-Object -Last 5) -join ' | ')
        Write-DEvMLog -Level DEBUG -Message "Exit code $($r.ExitCode). Output tail: $tail" -NoConsole
        if ($r.ExitCode -ne 0) {
            return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Failed' -Commands $lines `
                -Message "Command exited with code $($r.ExitCode). $tail"
        }
    }

    if ($Operation -ne 'Uninstall') { Update-DEvMSessionPath }
    $after = Get-DEvMToolStatus -Tool $Tool -Distro $Distro

    if ($Operation -eq 'Uninstall') {
        if (-not $after.Installed) {
            return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Uninstalled' -Commands $lines -Verified $true -Message 'Removed and no longer detected.'
        }
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Unverified' -Commands $lines `
            -Message 'Uninstall command finished but the tool is still detected. Open a new terminal and verify again.'
    }
    $okStatus = 'Installed'
    if ($Operation -eq 'Update') { $okStatus = 'Updated' }
    if ($after.Installed) {
        return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status $okStatus -Commands $lines -Version $after.Version -Verified $true `
            -Message "Verified (version: $($after.Version))."
    }
    return New-DEvMOpResult -Tool $Tool -Operation $Operation -Status 'Unverified' -Commands $lines `
        -Message 'Command finished but the tool was not detected. Open a new terminal (PATH may need a refresh), then run Verify. A reboot may be required.'
}

function Install-DEvMTool {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu', [switch]$DryRun)
    return Invoke-DEvMToolOperation -Tool $Tool -Operation Install -Distro $Distro -DryRun:$DryRun
}
function Update-DEvMTool {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu', [switch]$DryRun)
    return Invoke-DEvMToolOperation -Tool $Tool -Operation Update -Distro $Distro -DryRun:$DryRun
}
function Uninstall-DEvMTool {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu', [switch]$DryRun)
    return Invoke-DEvMToolOperation -Tool $Tool -Operation Uninstall -Distro $Distro -DryRun:$DryRun
}

function New-DEvMInstallPlan {
    <#
    .SYNOPSIS
        Resolves dependencies and returns an ordered plan. Read-only (detection only).
        Action: Install, AlreadyInstalled or Manual.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string[]]$Ids,
        [string]$Distro = 'Ubuntu'
    )
    $order = @(Resolve-DEvMDependencies -Tools $Config.Tools -Ids $Ids)
    $map = @{}
    foreach ($t in $Config.Tools) { $map[[string]$t.id] = $t }
    $items = @()
    $n = 0
    foreach ($id in $order) {
        $n++
        $t = $map[$id]
        $st = Get-DEvMToolStatus -Tool $t -Distro $Distro
        $support = [string](Get-DEvMProp $t 'support' 'manual')
        $action = 'Install'
        if ($st.Installed) { $action = 'AlreadyInstalled' }
        elseif ($support -ne 'automated') { $action = 'Manual' }
        $role = 'Dependency'
        if ($Ids -contains $id) { $role = 'Selected' }
        $req = Get-DEvMProp $t 'requirements'
        $items += [pscustomobject]@{
            Order         = $n
            Id            = $id
            Name          = [string]$t.name
            Role          = $role
            Action        = $action
            Installed     = [bool]$st.Installed
            Version       = $st.Version
            Manager       = [string]$t.package.manager
            Dependencies  = @(Get-DEvMToolDeps -Tool $t)
            DiskMB        = [int](Get-DEvMProp $req 'diskMB' 0)
            RamMB         = [int](Get-DEvMProp $req 'ramMB' 0)
            RequiresAdmin = [bool](Get-DEvMProp $req 'requiresAdmin' $false)
            Note          = [string](Get-DEvMProp $t 'manualNote' '')
        }
    }
    return $items
}

function Get-DEvMResourceEstimate {
    <#
    .SYNOPSIS
        Rough resource estimate for plan items whose Action is Install (manifest figures are estimates).
    #>
    [CmdletBinding()]
    param([object[]]$PlanItems = @(), [double]$FreeDiskGB = 0)
    $todo = @($PlanItems | Where-Object { $_.Action -eq 'Install' })
    $disk = 0
    $peak = 0
    foreach ($i in $todo) {
        $disk += [int]$i.DiskMB
        if ([int]$i.RamMB -gt $peak) { $peak = [int]$i.RamMB }
    }
    $sufficient = $true
    if ($FreeDiskGB -gt 0) { $sufficient = (($disk / 1024.0) -lt $FreeDiskGB) }
    return [pscustomobject]@{
        ToolCount       = $todo.Count
        TotalDiskMB     = $disk
        PeakRamMB       = $peak
        FreeDiskGB      = $FreeDiskGB
        DiskSufficient  = $sufficient
        Note            = 'Figures are rough manifest estimates, not measurements.'
    }
}

function Invoke-DEvMInstallPlan {
    <#
    .SYNOPSIS
        Executes a plan in order. Dependents of a tool that could not be satisfied are skipped.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][object[]]$Plan,
        [string]$Distro = 'Ubuntu',
        [switch]$DryRun
    )
    $map = @{}
    foreach ($t in $Config.Tools) { $map[[string]$t.id] = $t }
    $results = @()
    $unsatisfied = @{}
    $total = @($Plan).Count
    $i = 0
    foreach ($item in $Plan) {
        $i++
        Write-Progress -Activity 'DEvM installation plan' -Status "$($item.Name) ($i of $total)" -PercentComplete (($i / [math]::Max($total, 1)) * 100)
        $tool = $map[[string]$item.Id]

        # A tool that is already installed needs nothing, even if one of its dependencies is missing.
        if ($item.Action -eq 'AlreadyInstalled') {
            $results += New-DEvMOpResult -Tool $tool -Operation 'Install' -Status 'AlreadyInstalled' -Version $item.Version -Verified $true -Message "Already installed (version: $($item.Version))."
            continue
        }
        $blockedBy = @($item.Dependencies | Where-Object { $unsatisfied.ContainsKey([string]$_) })
        if ($blockedBy.Count -gt 0) {
            $unsatisfied[[string]$item.Id] = $true
            $results += New-DEvMOpResult -Tool $tool -Operation 'Install' -Status 'Skipped' -Message ("Skipped: dependency not satisfied (" + ($blockedBy -join ', ') + ').')
            continue
        }
        $r = Invoke-DEvMToolOperation -Tool $tool -Operation Install -Distro $Distro -DryRun:$DryRun
        $results += $r
        $ok = @('Installed', 'AlreadyInstalled')
        if ($DryRun) { $ok += 'DryRun' }
        if ($ok -notcontains $r.Status) { $unsatisfied[[string]$item.Id] = $true }
        Write-DEvMLog -Level INFO -Message "$($item.Name): $($r.Status). $($r.Message)" -NoConsole
    }
    Write-Progress -Activity 'DEvM installation plan' -Completed
    return $results
}
