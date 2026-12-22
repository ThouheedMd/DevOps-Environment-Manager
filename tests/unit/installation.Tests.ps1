BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    foreach ($m in @('logging', 'security', 'config', 'dependencies', 'detection', 'installation')) { . (Join-Path $common "$m.ps1") }

    function New-Tool {
        param([string]$Id = 'git', $Package = $null, [string]$Support = 'automated', [bool]$Uninstall = $true, [string[]]$Deps = @(), [bool]$Admin = $false)
        if (-not $Package) { $Package = [pscustomobject]@{ manager = 'winget'; id = 'Git.Git' } }
        [pscustomobject]@{
            id = $Id; name = $Id; support = $Support; package = $Package; uninstall = $Uninstall; dependencies = $Deps
            verify = [pscustomobject]@{ command = $Id; args = @('--version') }
            requirements = [pscustomobject]@{ diskMB = 100; ramMB = 512; requiresAdmin = $Admin }
            manualNote = 'do it by hand'; docs = 'https://example.org'
        }
    }
    $script:notInstalled = [pscustomobject]@{ Id = 'x'; Name = 'x'; Installed = $false; OnPath = $false; Version = $null; Path = $null; Source = $null; Detail = '' }
    $script:installed = [pscustomobject]@{ Id = 'x'; Name = 'x'; Installed = $true; OnPath = $true; Version = '1.2.3'; Path = 'C:\x'; Source = 'x'; Detail = '' }
}

Describe 'Get-DEvMToolCommands' {
    It 'builds a winget install command' {
        $c = @(Get-DEvMToolCommands -Tool (New-Tool) -Operation Install)
        $c[0].FilePath | Should -Be 'winget'
        ($c[0].ArgumentList -join ' ') | Should -Be 'install --id Git.Git --exact --source winget --accept-package-agreements --accept-source-agreements'
    }
    It 'builds winget upgrade and uninstall commands' {
        (@(Get-DEvMToolCommands -Tool (New-Tool) -Operation Update)[0].ArgumentList)[0] | Should -Be 'upgrade'
        (@(Get-DEvMToolCommands -Tool (New-Tool) -Operation Uninstall)[0].ArgumentList)[0] | Should -Be 'uninstall'
    }
    It 'builds pip commands that use --user' {
        $t = New-Tool -Id 'checkov' -Package ([pscustomobject]@{ manager = 'pip'; name = 'checkov' })
        $c = @(Get-DEvMToolCommands -Tool $t -Operation Install)
        $c[0].FilePath | Should -Be 'python'
        ($c[0].ArgumentList -join ' ') | Should -Be '-m pip install --user checkov'
    }
    It 'builds apt commands through wsl (update then install)' {
        $t = New-Tool -Id 'ansible' -Package ([pscustomobject]@{ manager = 'apt'; name = 'ansible' })
        $c = @(Get-DEvMToolCommands -Tool $t -Operation Install -Distro 'Ubuntu')
        $c.Count | Should -Be 2
        ($c[1].ArgumentList -join ' ') | Should -Be '-d Ubuntu --exec sudo apt-get install -y ansible'
    }
    It 'builds WSL feature and distro commands' {
        $f = New-Tool -Id 'wsl2' -Package ([pscustomobject]@{ manager = 'wsl'; mode = 'feature' })
        (@(Get-DEvMToolCommands -Tool $f -Operation Install)[0].ArgumentList -join ' ') | Should -Be '--install --no-distribution'
        $d = New-Tool -Id 'ubuntu' -Package ([pscustomobject]@{ manager = 'wsl'; mode = 'distro'; distro = 'Ubuntu' })
        (@(Get-DEvMToolCommands -Tool $d -Operation Install)[0].ArgumentList -join ' ') | Should -Be '--install -d Ubuntu'
    }
    It 'refuses to uninstall WSL' {
        $f = New-Tool -Id 'wsl2' -Package ([pscustomobject]@{ manager = 'wsl'; mode = 'feature' })
        { Get-DEvMToolCommands -Tool $f -Operation Uninstall } | Should -Throw
    }
    It 'refuses manual tools, unsafe ids and tools without uninstall support' {
        { Get-DEvMToolCommands -Tool (New-Tool -Support manual) -Operation Install } | Should -Throw '*not automated*'
        { Get-DEvMToolCommands -Tool (New-Tool -Package ([pscustomobject]@{ manager = 'winget'; id = 'Git.Git; calc' })) -Operation Install } | Should -Throw '*Unsafe*'
        { Get-DEvMToolCommands -Tool (New-Tool -Uninstall $false) -Operation Uninstall } | Should -Throw '*not supported*'
    }
}

Describe 'Invoke-DEvMToolOperation' {
    BeforeEach {
        Mock Write-DEvMLog { }
        Mock Update-DEvMSessionPath { }
    }
    It 'returns Manual for non-automated tools without running anything' {
        Mock Invoke-DEvMCommand { throw 'must not run' }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool -Support manual) -Operation Install
        $r.Status | Should -Be 'Manual'
        $r.Message | Should -Match 'by hand'
    }
    It 'never replaces an existing installation' {
        Mock Get-DEvMToolStatus { $installed }
        Mock Invoke-DEvMCommand { throw 'must not run' }
        (Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install).Status | Should -Be 'AlreadyInstalled'
    }
    It 'dry run reports commands and runs nothing' {
        Mock Get-DEvMToolStatus { $notInstalled }
        Mock Invoke-DEvMCommand { throw 'must not run' }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install -DryRun
        $r.Status | Should -Be 'DryRun'
        $r.Commands[0] | Should -Match '^winget install --id Git.Git'
        Should -Invoke Invoke-DEvMCommand -Times 0
    }
    It 'blocks admin-only installs from a normal shell' {
        Mock Get-DEvMToolStatus { $notInstalled }
        Mock Test-DEvMAdmin { $false }
        Mock Invoke-DEvMCommand { throw 'must not run' }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool -Admin $true) -Operation Install
        $r.Status | Should -Be 'Blocked'
    }
    It 'stops when winget cannot find the package' {
        Mock Get-DEvMToolStatus { $notInstalled }
        Mock Test-DEvMAdmin { $true }
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 1; Output = @('No package found'); Path = 'winget' } }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install
        $r.Status | Should -Be 'Failed'
        $r.Message | Should -Match 'could not find package'
        Should -Invoke Invoke-DEvMCommand -Times 1
    }
    It 'installs and verifies successfully' {
        $script:calls = 0
        Mock Get-DEvMToolStatus { $script:calls++; if ($script:calls -eq 1) { $notInstalled } else { $installed } }
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @('ok'); Path = 'winget' } }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install
        $r.Status | Should -Be 'Installed'
        $r.Verified | Should -BeTrue
        $r.Version | Should -Be '1.2.3'
    }
    It 'reports Unverified when the tool is not detected after install' {
        Mock Get-DEvMToolStatus { $notInstalled }
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @('ok'); Path = 'winget' } }
        (Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install).Status | Should -Be 'Unverified'
    }
    It 'reports Failed with the exit code when the installer fails' {
        Mock Get-DEvMToolStatus { $notInstalled }
        Mock Invoke-DEvMCommand {
            if ($ArgumentList[0] -eq 'show') { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @(); Path = 'winget' } }
            else { [pscustomobject]@{ Found = $true; ExitCode = 5; Output = @('installer error'); Path = 'winget' } }
        }
        $r = Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Install
        $r.Status | Should -Be 'Failed'
        $r.Message | Should -Match 'code 5'
    }
    It 'does nothing when uninstalling a tool that is not installed' {
        Mock Get-DEvMToolStatus { $notInstalled }
        (Invoke-DEvMToolOperation -Tool (New-Tool) -Operation Uninstall).Status | Should -Be 'NotInstalled'
    }
}

Describe 'New-DEvMInstallPlan and Get-DEvMResourceEstimate' {
    BeforeAll {
        $script:cfg = [pscustomobject]@{ Tools = @((New-Tool 'winget' -Support manual), (New-Tool 'git' -Deps @('winget')), (New-Tool 'vscode' -Deps @('winget'))) }
    }
    It 'orders dependencies first and marks manual and installed items' {
        Mock Get-DEvMToolStatus { if ($Tool.id -eq 'winget') { $installed } else { $notInstalled } }
        $p = @(New-DEvMInstallPlan -Config $cfg -Ids @('git', 'vscode'))
        $p[0].Id | Should -Be 'winget'
        $p[0].Action | Should -Be 'AlreadyInstalled'
        $p[0].Role | Should -Be 'Dependency'
        ($p | Where-Object { $_.Id -eq 'git' }).Action | Should -Be 'Install'
    }
    It 'counts only items that will be installed' {
        $items = @(
            [pscustomobject]@{ Action = 'Install'; DiskMB = 300; RamMB = 1024 },
            [pscustomobject]@{ Action = 'Install'; DiskMB = 200; RamMB = 4096 },
            [pscustomobject]@{ Action = 'AlreadyInstalled'; DiskMB = 9999; RamMB = 9999 }
        )
        $e = Get-DEvMResourceEstimate -PlanItems $items -FreeDiskGB 50
        $e.TotalDiskMB | Should -Be 500
        $e.PeakRamMB | Should -Be 4096
        $e.DiskSufficient | Should -BeTrue
        (Get-DEvMResourceEstimate -PlanItems $items -FreeDiskGB 0.1).DiskSufficient | Should -BeFalse
    }
}

Describe 'Invoke-DEvMInstallPlan' {
    BeforeEach { Mock Write-DEvMLog { }; Mock Write-Progress { } }
    It 'skips dependents of a dependency that could not be satisfied' {
        $tools = @((New-Tool 'winget' -Support manual), (New-Tool 'git' -Deps @('winget')))
        $cfg = [pscustomobject]@{ Tools = $tools }
        $plan = @(
            [pscustomobject]@{ Id = 'winget'; Name = 'winget'; Action = 'Manual'; Dependencies = @(); Version = $null },
            [pscustomobject]@{ Id = 'git'; Name = 'git'; Action = 'Install'; Dependencies = @('winget'); Version = $null }
        )
        Mock Get-DEvMToolStatus { $notInstalled }
        $r = @(Invoke-DEvMInstallPlan -Config $cfg -Plan $plan -DryRun)
        $r[0].Status | Should -Be 'Manual'
        $r[1].Status | Should -Be 'Skipped'
    }
    It 'reports an already installed tool as AlreadyInstalled even when its dependency is missing' {
        $tools = @((New-Tool 'winget' -Support manual), (New-Tool 'git' -Deps @('winget')))
        $cfg = [pscustomobject]@{ Tools = $tools }
        $plan = @(
            [pscustomobject]@{ Id = 'winget'; Name = 'winget'; Action = 'Manual'; Dependencies = @(); Version = $null },
            [pscustomobject]@{ Id = 'git'; Name = 'git'; Action = 'AlreadyInstalled'; Dependencies = @('winget'); Version = '2.51.1' }
        )
        Mock Get-DEvMToolStatus { $notInstalled }
        $r = @(Invoke-DEvMInstallPlan -Config $cfg -Plan $plan -DryRun)
        $r[1].Status | Should -Be 'AlreadyInstalled'
    }
}
