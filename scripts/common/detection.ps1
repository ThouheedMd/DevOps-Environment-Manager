<#
    DEvM - scripts/common/detection.ps1
    System detection and tool detection (read-only; changes nothing).
    Depends on: security.ps1, config.ps1 (Get-DEvMProp)
#>

function Test-DEvMIsWindows {
    [CmdletBinding()]
    param()
    return ($env:OS -eq 'Windows_NT')
}

function Get-DEvMSystemInfo {
    <#
    .SYNOPSIS
        Collects OS, PowerShell, architecture, privilege, RAM and disk information.
    #>
    [CmdletBinding()]
    param()

    $info = [ordered]@{
        IsWindows         = (Test-DEvMIsWindows)
        OSCaption         = 'Unknown'
        OSVersion         = ''
        OSBuild           = 0
        Architecture      = ''
        PowerShellVersion = $PSVersionTable.PSVersion.ToString()
        PowerShellMajor   = [int]$PSVersionTable.PSVersion.Major
        PowerShellEdition = [string]$PSVersionTable.PSEdition
        IsAdmin           = (Test-DEvMAdmin)
        RamGB             = 0
        Disks             = @()
        SystemDriveFreeGB = 0
    }

    if ($info.IsWindows) {
        $info.Architecture = [string]$env:PROCESSOR_ARCHITECTURE
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $info.OSCaption = [string]$os.Caption
            $info.OSVersion = [string]$os.Version
            $info.OSBuild = [int]$os.BuildNumber
        }
        catch { $info.OSCaption = 'Windows (details unavailable)' }
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $info.RamGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        }
        catch { }
        try {
            $disks = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
            $info.Disks = @($disks | ForEach-Object {
                    [pscustomobject]@{
                        Drive  = [string]$_.DeviceID
                        SizeGB = [math]::Round($_.Size / 1GB, 1)
                        FreeGB = [math]::Round($_.FreeSpace / 1GB, 1)
                    }
                })
            $sys = $env:SystemDrive
            $match = $info.Disks | Where-Object { $_.Drive -eq $sys } | Select-Object -First 1
            if ($match) { $info.SystemDriveFreeGB = $match.FreeGB }
        }
        catch { }
    }
    else {
        $info.OSCaption = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
        $info.Architecture = [string][System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
    }
    return [pscustomobject]$info
}

function Get-DEvMWslState {
    <#
    .SYNOPSIS
        Detects WSL and the Ubuntu distribution by running wsl.exe (read-only).
    #>
    [CmdletBinding()]
    param([string]$Distro = 'Ubuntu')

    $state = [ordered]@{
        WslInstalled    = $false
        WslStatusOk     = $false
        Distros         = @()
        UbuntuInstalled = $false
        Detail          = ''
    }
    $s = Invoke-DEvMCommand -FilePath 'wsl' -ArgumentList @('--status')
    if (-not $s.Found) {
        $state.Detail = 'wsl.exe not found'
        return [pscustomobject]$state
    }
    $state.WslInstalled = $true
    $state.WslStatusOk = ($s.ExitCode -eq 0)
    $l = Invoke-DEvMCommand -FilePath 'wsl' -ArgumentList @('--list', '--quiet')
    if ($l.Found -and $l.ExitCode -eq 0) {
        $state.Distros = @($l.Output | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    $state.UbuntuInstalled = (@($state.Distros | Where-Object { $_ -like "$Distro*" }).Count -gt 0)
    if (-not $state.WslStatusOk) { $state.Detail = 'wsl --status reported a problem' }
    return [pscustomobject]$state
}

function Test-DEvMNetwork {
    <#
    .SYNOPSIS
        TCP connectivity test (default github.com:443). Returns $true/$false.
    #>
    [CmdletBinding()]
    param([string]$HostName = 'github.com', [int]$Port = 443, [int]$TimeoutMs = 3000)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) { return $false }
        $client.EndConnect($iar)
        return $client.Connected
    }
    catch { return $false }
    finally { $client.Close() }
}

function Test-DEvMCompatibility {
    <#
    .SYNOPSIS
        Turns system facts into Pass/Warn/Fail/Info check results.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$SystemInfo,
        [Parameter(Mandatory)]$WslState,
        [bool]$NetworkOk = $true,
        $Settings = $null
    )
    $minRam = [double](Get-DEvMProp $Settings 'minimumRamGB' 8)
    $minDisk = [double](Get-DEvMProp $Settings 'minimumDiskGB' 20)
    $results = New-Object 'System.Collections.Generic.List[object]'
    function Add-Check($List, $Name, $Status, $Detail) {
        $List.Add([pscustomobject]@{ Check = $Name; Status = $Status; Detail = $Detail })
    }

    if ($SystemInfo.IsWindows) { Add-Check $results 'Operating system' 'Pass' $SystemInfo.OSCaption }
    else { Add-Check $results 'Operating system' 'Fail' "Windows 10/11 is required (found: $($SystemInfo.OSCaption))" }

    if ($SystemInfo.IsWindows) {
        if ($SystemInfo.OSBuild -ge 19041) { Add-Check $results 'Windows build' 'Pass' "build $($SystemInfo.OSBuild) (WSL2 capable)" }
        elseif ($SystemInfo.OSBuild -gt 0) { Add-Check $results 'Windows build' 'Fail' "build $($SystemInfo.OSBuild); 19041 or newer is needed for WSL2" }
        else { Add-Check $results 'Windows build' 'Warn' 'build could not be detected' }
    }

    if (@('AMD64', 'X64', 'ARM64') -contains $SystemInfo.Architecture.ToUpper()) {
        Add-Check $results 'Architecture' 'Pass' $SystemInfo.Architecture
    }
    else { Add-Check $results 'Architecture' 'Warn' "untested architecture: $($SystemInfo.Architecture)" }

    if ($SystemInfo.PowerShellMajor -ge 7) { Add-Check $results 'PowerShell' 'Pass' "version $($SystemInfo.PowerShellVersion)" }
    else { Add-Check $results 'PowerShell' 'Warn' "version $($SystemInfo.PowerShellVersion): works where practical; PowerShell 7 is recommended" }

    if ($SystemInfo.IsAdmin) { Add-Check $results 'Administrator' 'Info' 'running elevated (only needed for some tasks such as enabling WSL)' }
    else { Add-Check $results 'Administrator' 'Info' 'not elevated (recommended; DEvM never elevates itself)' }

    if ($SystemInfo.RamGB -ge $minRam) { Add-Check $results 'RAM' 'Pass' "$($SystemInfo.RamGB) GB" }
    elseif ($SystemInfo.RamGB -gt 0) { Add-Check $results 'RAM' 'Warn' "$($SystemInfo.RamGB) GB (recommended: $minRam GB for containers and Kubernetes)" }
    else { Add-Check $results 'RAM' 'Warn' 'could not be detected' }

    if ($SystemInfo.SystemDriveFreeGB -ge $minDisk) { Add-Check $results 'Free disk (system drive)' 'Pass' "$($SystemInfo.SystemDriveFreeGB) GB free" }
    elseif ($SystemInfo.SystemDriveFreeGB -gt 0) { Add-Check $results 'Free disk (system drive)' 'Warn' "$($SystemInfo.SystemDriveFreeGB) GB free (recommended: $minDisk GB)" }
    else { Add-Check $results 'Free disk (system drive)' 'Warn' 'could not be detected' }

    if ($WslState.WslInstalled -and $WslState.WslStatusOk) { Add-Check $results 'WSL' 'Pass' 'wsl --status succeeded' }
    elseif ($WslState.WslInstalled) { Add-Check $results 'WSL' 'Warn' $WslState.Detail }
    else { Add-Check $results 'WSL' 'Warn' 'not detected (install via category 01 if you need Linux tools)' }

    if ($WslState.UbuntuInstalled) { Add-Check $results 'Ubuntu (WSL)' 'Pass' (($WslState.Distros -join ', ')) }
    else { Add-Check $results 'Ubuntu (WSL)' 'Warn' 'not detected' }

    if ($NetworkOk) { Add-Check $results 'Network' 'Pass' 'outbound HTTPS reachable' }
    else { Add-Check $results 'Network' 'Warn' 'could not reach the test host (proxy or offline?)' }

    return $results.ToArray()
}

function ConvertFrom-DEvMVersionOutput {
    <#
    .SYNOPSIS
        Extracts a version string from command output using a regex (first group, else whole match).
    #>
    [CmdletBinding()]
    param([string[]]$Lines = @(), [string]$Regex)
    if ([string]::IsNullOrEmpty($Regex)) { return $null }
    foreach ($line in $Lines) {
        $m = [regex]::Match([string]$line, $Regex)
        if ($m.Success) {
            if ($m.Groups.Count -gt 1 -and $m.Groups[1].Success) { return $m.Groups[1].Value }
            return $m.Value
        }
    }
    return $null
}

function Get-DEvMInstallSource {
    <#
    .SYNOPSIS
        Best-effort guess of where an executable came from, based on its path.
    #>
    [CmdletBinding()]
    param([string]$Path, [string]$RunIn = 'windows')
    if ($RunIn -eq 'wsl') { return 'WSL (Linux)' }
    if ([string]::IsNullOrEmpty($Path)) { return $null }
    if ($Path -match '\\WindowsApps\\') { return 'Microsoft Store / App Installer' }
    if ($Path -match '\\Microsoft\\WinGet\\') { return 'WinGet (user links)' }
    if ($Path -match '\\chocolatey\\') { return 'Chocolatey' }
    if ($Path -match '\\scoop\\') { return 'Scoop' }
    if ($Path -match '\\Program Files( \(x86\))?\\') { return 'System install (Program Files)' }
    if ($Path -match '\\AppData\\') { return 'User install (AppData)' }
    return 'Other'
}

function Get-DEvMVerifyInvocation {
    <#
    .SYNOPSIS
        Builds FilePath/ArgumentList for a tool's 'verify' or 'health' block.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Tool,
        [string]$Distro = 'Ubuntu',
        [ValidateSet('verify', 'health')][string]$Block = 'verify'
    )
    $spec = Get-DEvMProp $Tool $Block
    if ($null -eq $spec) { return $null }
    $argList = @()
    $specArgs = Get-DEvMProp $spec 'args'
    if ($null -ne $specArgs) { $argList = @(@($specArgs) | ForEach-Object { [string]$_ }) }
    $runIn = [string](Get-DEvMProp $spec 'runIn' 'windows')
    if ($runIn -eq 'wsl') {
        if (-not (Test-DEvMSafeIdentifier -Value $Distro -Kind distro)) { throw "Unsafe distro name: '$Distro'" }
        return [pscustomobject]@{
            FilePath     = 'wsl'
            ArgumentList = @('-d', $Distro, '--exec', [string]$spec.command) + $argList
            RunIn        = 'wsl'
            VersionRegex = [string](Get-DEvMProp $spec 'versionRegex' '')
        }
    }
    return [pscustomobject]@{
        FilePath     = [string]$spec.command
        ArgumentList = $argList
        RunIn        = 'windows'
        VersionRegex = [string](Get-DEvMProp $spec 'versionRegex' '')
    }
}

function Get-DEvMToolStatus {
    <#
    .SYNOPSIS
        Detects whether a tool is actually usable (never judged by folder existence).
    .OUTPUTS
        PSCustomObject: Id, Name, Installed, OnPath, Version, Path, Source, Detail
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool, [string]$Distro = 'Ubuntu')

    $status = [ordered]@{
        Id = [string]$Tool.id; Name = [string]$Tool.name
        Installed = $false; OnPath = $false
        Version = $null; Path = $null; Source = $null; Detail = ''
    }
    $inv = Get-DEvMVerifyInvocation -Tool $Tool -Distro $Distro -Block verify
    if ($null -eq $inv) {
        $status.Detail = 'no local detection available for this tool'
        return [pscustomobject]$status
    }
    $r = Invoke-DEvMCommand -FilePath $inv.FilePath -ArgumentList $inv.ArgumentList
    if (-not $r.Found) {
        $status.Detail = "'$($inv.FilePath)' was not found on PATH"
        return [pscustomobject]$status
    }
    $status.OnPath = $true
    $status.Path = $r.Path
    $status.Source = Get-DEvMInstallSource -Path $r.Path -RunIn $inv.RunIn
    if ($r.ExitCode -ne 0) {
        $status.Detail = "verification command exited with code $($r.ExitCode)"
        return [pscustomobject]$status
    }
    $status.Installed = $true
    $status.Version = ConvertFrom-DEvMVersionOutput -Lines $r.Output -Regex $inv.VersionRegex
    return [pscustomobject]$status
}

function Get-DEvMOutdatedStatus {
    <#
    .SYNOPSIS
        Best-effort update check (winget tools only). Returns UpToDate, Outdated or Unknown.
    .NOTES
        Parses winget's English text output, so it is a heuristic; treat Unknown as "check manually".
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Tool)
    $pkg = Get-DEvMProp $Tool 'package'
    if ([string](Get-DEvMProp $pkg 'manager' '') -ne 'winget') { return 'Unknown' }
    $id = [string]$pkg.id
    if (-not (Test-DEvMSafeIdentifier -Value $id -Kind winget)) { return 'Unknown' }
    $r = Invoke-DEvMCommand -FilePath 'winget' -ArgumentList @('upgrade', '--id', $id, '--exact', '--source', 'winget', '--accept-source-agreements')
    if (-not $r.Found) { return 'Unknown' }
    $text = ($r.Output -join "`n")
    if ($text -match 'No installed package found|No available upgrade found|No newer package versions') { return 'UpToDate' }
    if ($text -match [regex]::Escape($id)) { return 'Outdated' }
    return 'Unknown'
}
