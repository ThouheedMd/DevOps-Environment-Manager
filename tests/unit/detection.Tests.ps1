BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    . (Join-Path $common 'logging.ps1')
    . (Join-Path $common 'security.ps1')
    . (Join-Path $common 'config.ps1')
    . (Join-Path $common 'detection.ps1')
    $script:gitTool = [pscustomobject]@{
        id = 'git'; name = 'Git'
        verify = [pscustomobject]@{ command = 'git'; args = @('--version'); versionRegex = '(\d+\.\d+\.\d+)' }
    }
}

Describe 'ConvertFrom-DEvMVersionOutput' {
    It 'extracts the first capture group' {
        ConvertFrom-DEvMVersionOutput -Lines @('git version 2.47.0.windows.1') -Regex '(\d+\.\d+\.\d+)' | Should -Be '2.47.0'
    }
    It 'returns null when nothing matches or no regex is given' {
        ConvertFrom-DEvMVersionOutput -Lines @('nothing') -Regex '(\d+\.\d+)' | Should -BeNullOrEmpty
        ConvertFrom-DEvMVersionOutput -Lines @('1.2.3') -Regex '' | Should -BeNullOrEmpty
    }
}

Describe 'Get-DEvMInstallSource' {
    It 'recognises common locations' {
        Get-DEvMInstallSource -Path 'C:\Program Files\Git\cmd\git.exe' | Should -Match 'Program Files'
        Get-DEvMInstallSource -Path 'C:\Users\a\AppData\Local\Microsoft\WindowsApps\winget.exe' | Should -Match 'Store'
        Get-DEvMInstallSource -Path 'x' -RunIn wsl | Should -Match 'WSL'
    }
}

Describe 'Get-DEvMVerifyInvocation' {
    It 'wraps WSL tools with wsl --exec' {
        $t = [pscustomobject]@{ verify = [pscustomobject]@{ command = 'ansible'; args = @('--version'); runIn = 'wsl' } }
        $i = Get-DEvMVerifyInvocation -Tool $t -Distro 'Ubuntu'
        $i.FilePath | Should -Be 'wsl'
        ($i.ArgumentList -join ' ') | Should -Be '-d Ubuntu --exec ansible --version'
    }
    It 'rejects an unsafe distro name' {
        $t = [pscustomobject]@{ verify = [pscustomobject]@{ command = 'x'; runIn = 'wsl' } }
        { Get-DEvMVerifyInvocation -Tool $t -Distro 'a; b' } | Should -Throw
    }
    It 'returns null when the tool has no verify block' {
        Get-DEvMVerifyInvocation -Tool ([pscustomobject]@{ id = 'x' }) | Should -BeNullOrEmpty
    }
}

Describe 'Get-DEvMToolStatus' {
    It 'reports not installed when the command is missing' {
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $false; ExitCode = $null; Output = @(); Path = $null } }
        $s = Get-DEvMToolStatus -Tool $gitTool
        $s.Installed | Should -BeFalse
        $s.OnPath | Should -BeFalse
    }
    It 'reports not installed when the verify command fails' {
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 1; Output = @('boom'); Path = 'C:\x\git.exe' } }
        $s = Get-DEvMToolStatus -Tool $gitTool
        $s.Installed | Should -BeFalse
        $s.OnPath | Should -BeTrue
    }
    It 'reports installed with version and source on success' {
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @('git version 2.47.0.windows.1'); Path = 'C:\Program Files\Git\cmd\git.exe' } }
        $s = Get-DEvMToolStatus -Tool $gitTool
        $s.Installed | Should -BeTrue
        $s.Version | Should -Be '2.47.0'
        $s.Source | Should -Match 'Program Files'
    }
    It 'handles tools without local detection' {
        $s = Get-DEvMToolStatus -Tool ([pscustomobject]@{ id = 'svc'; name = 'Service' })
        $s.Installed | Should -BeFalse
        $s.Detail | Should -Match 'no local detection'
    }
}

Describe 'Test-DEvMCompatibility' {
    BeforeAll {
        $script:okSys = [pscustomobject]@{ IsWindows = $true; OSCaption = 'Windows 11'; OSBuild = 22631; Architecture = 'AMD64'; PowerShellVersion = '7.4.6'; PowerShellMajor = 7; IsAdmin = $false; RamGB = 16; SystemDriveFreeGB = 100 }
        $script:noWsl = [pscustomobject]@{ WslInstalled = $false; WslStatusOk = $false; Distros = @(); UbuntuInstalled = $false; Detail = '' }
    }
    It 'passes a healthy system and only warns about WSL' {
        $r = Test-DEvMCompatibility -SystemInfo $okSys -WslState $noWsl -NetworkOk $true
        @($r | Where-Object { $_.Status -eq 'Fail' }).Count | Should -Be 0
        ($r | Where-Object { $_.Check -eq 'WSL' }).Status | Should -Be 'Warn'
    }
    It 'fails an old Windows build' {
        $old = $okSys.PSObject.Copy(); $old.OSBuild = 18000
        ($r = Test-DEvMCompatibility -SystemInfo $old -WslState $noWsl) | Out-Null
        ($r | Where-Object { $_.Check -eq 'Windows build' }).Status | Should -Be 'Fail'
    }
    It 'warns about low RAM and disk' {
        $low = $okSys.PSObject.Copy(); $low.RamGB = 4; $low.SystemDriveFreeGB = 5
        $r = Test-DEvMCompatibility -SystemInfo $low -WslState $noWsl
        ($r | Where-Object { $_.Check -eq 'RAM' }).Status | Should -Be 'Warn'
        ($r | Where-Object { $_.Check -eq 'Free disk (system drive)' }).Status | Should -Be 'Warn'
    }
}
