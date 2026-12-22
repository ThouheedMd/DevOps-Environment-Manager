BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    foreach ($m in @('logging', 'security', 'config', 'dependencies', 'detection', 'verification', 'reporting', 'management')) { . (Join-Path $common "$m.ps1") }
    . (Join-Path $PSScriptRoot '..\..\scripts\install-menu.ps1')
}

Describe 'ConvertTo-DEvMSelectionIndexes' {
    It 'parses lists and ranges and ignores invalid parts' {
        (ConvertTo-DEvMSelectionIndexes -Text '1,3,5-6' -Max 10) -join ',' | Should -Be '1,3,5,6'
        (ConvertTo-DEvMSelectionIndexes -Text '2 4' -Max 10) -join ',' | Should -Be '2,4'
        @(ConvertTo-DEvMSelectionIndexes -Text '0,99,abc,-1' -Max 5).Count | Should -Be 0
        (ConvertTo-DEvMSelectionIndexes -Text '3,3,3' -Max 5) -join ',' | Should -Be '3'
        (ConvertTo-DEvMSelectionIndexes -Text '6-4' -Max 6) -join ',' | Should -Be '4,5,6'
    }
    It 'handles empty input' {
        @(ConvertTo-DEvMSelectionIndexes -Text '' -Max 5).Count | Should -Be 0
        @(ConvertTo-DEvMSelectionIndexes -Text $null -Max 5).Count | Should -Be 0
    }
}

Describe 'Install flow with an empty selection' {
    It 'shows a message instead of failing parameter binding' {
        Mock Write-Host { }
        $cfg = [pscustomobject]@{ Tools = @(); Settings = [pscustomobject]@{}; Root = $TestDrive }
        { Start-DEvMInstallFlow -Config $cfg -Selection @() } | Should -Not -Throw
        @(Start-DEvMInstallFlow -Config $cfg -Selection @()).Count | Should -Be 0
        { Show-DEvMPlan -Config $cfg -Selection @() } | Should -Not -Throw
    }
}

Describe 'Get-DEvMProfileToolIds' {
    BeforeAll {
        $script:cfg = [pscustomobject]@{
            Tools    = @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' })
            Profiles = @([pscustomobject]@{ name = 'Some'; tools = @('a') }, [pscustomobject]@{ name = 'All'; tools = '*' })
        }
    }
    It 'returns listed ids' { (Get-DEvMProfileToolIds -Config $cfg -ProfileName 'Some') -join ',' | Should -Be 'a' }
    It 'expands "*" to all tools' { @(Get-DEvMProfileToolIds -Config $cfg -ProfileName 'All').Count | Should -Be 2 }
    It 'throws for an unknown profile' { { Get-DEvMProfileToolIds -Config $cfg -ProfileName 'Nope' } | Should -Throw '*Unknown profile*' }
}

Describe 'Backup-DEvMConfig' {
    It 'copies config files into a new folder and never overwrites' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null
        foreach ($f in 'settings', 'tools', 'profiles') { '{}' | Set-Content (Join-Path $root "config\$f.json") }
        $home2 = Join-Path $TestDrive 'home'
        New-Item -ItemType Directory -Path (Join-Path $home2 '.ssh') -Force | Out-Null
        'cfg' | Set-Content (Join-Path $home2 '.gitconfig')
        'KEY' | Set-Content (Join-Path $home2 '.ssh\id_rsa')
        $bk = Join-Path $TestDrive 'backups'

        $a = Backup-DEvMConfig -Root $root -BackupDirectory $bk -UserHome $home2 -IncludeUserConfigs
        $b = Backup-DEvMConfig -Root $root -BackupDirectory $bk -UserHome $home2 -IncludeUserConfigs
        $a.Destination | Should -Not -Be $b.Destination
        Test-Path (Join-Path $a.Destination 'devm-config\tools.json') | Should -BeTrue
        Test-Path (Join-Path $a.Destination 'user\.gitconfig') | Should -BeTrue
        @(Get-ChildItem $a.Destination -Recurse -Filter 'id_rsa').Count | Should -Be 0
    }
    It 'skips user files unless requested' {
        $root = Join-Path $TestDrive 'repo2'
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null
        foreach ($f in 'settings', 'tools', 'profiles') { '{}' | Set-Content (Join-Path $root "config\$f.json") }
        $r = Backup-DEvMConfig -Root $root -BackupDirectory (Join-Path $TestDrive 'bk2') -UserHome $TestDrive
        @($r.Copied).Count | Should -Be 3
    }
}

Describe 'Reporting' {
    It 'redacts secrets in exported reports and never overwrites' {
        $dir = Join-Path $TestDrive 'reports'
        $obj = [pscustomobject]@{ note = 'password=hunter2' }
        $a = Export-DEvMReport -Directory $dir -Name 'test' -Object $obj -Markdown '# t token=abc123'
        $b = Export-DEvMReport -Directory $dir -Name 'test' -Object $obj -Markdown '# t'
        $a.Json | Should -Not -Be $b.Json
        (Get-Content $a.Json -Raw) | Should -Not -Match 'hunter2'
        (Get-Content $a.Markdown -Raw) | Should -Not -Match 'abc123'
    }
    It 'rejects unsafe report names' {
        { Export-DEvMReport -Directory $TestDrive -Name '..\x' -Object @{} -Markdown 'x' } | Should -Throw
    }
    It 'renders an operation report with a failures section' {
        $r = @([pscustomobject]@{ Name = 'Git'; Operation = 'Install'; Status = 'Failed'; Message = 'exit 5'; Commands = @('winget install') })
        $md = ConvertTo-DEvMOperationMarkdown -Results $r
        $md | Should -Match 'Failures and follow-ups'
        $md | Should -Match 'Git'
    }
    It 'renders an inventory table' {
        $inv = [pscustomobject]@{
            GeneratedAt = 'now'
            System = [pscustomobject]@{ OSCaption = 'Win'; OSBuild = 1; Architecture = 'AMD64'; PowerShellVersion = '7'; PowerShellEdition = 'Core'; IsAdmin = $false; RamGB = 8; SystemDriveFreeGB = 50 }
            Wsl = [pscustomobject]@{ WslInstalled = $false; UbuntuInstalled = $false }
            Tools = @([pscustomobject]@{ Name = 'Git'; Status = 'Healthy'; Version = '2.0.0'; Source = 'x'; Support = 'automated' })
        }
        (ConvertTo-DEvMInventoryMarkdown -Inventory $inv) | Should -Match '\| Git \| Healthy \| 2.0.0'
    }
}

Describe 'Test-DEvMToolHealth' {
    BeforeAll {
        $script:tool = [pscustomobject]@{
            id = 'docker'; name = 'Docker'; category = 'c'; support = 'automated'
            verify = [pscustomobject]@{ command = 'docker'; args = @('--version'); versionRegex = '(\d+\.\d+\.\d+)' }
            health = [pscustomobject]@{ command = 'docker'; args = @('info') }
        }
        $script:st = [pscustomobject]@{ Id = 'docker'; Name = 'Docker'; Installed = $true; OnPath = $true; Version = '27.0.0'; Path = 'C:\d'; Source = 's'; Detail = '' }
    }
    It 'is Healthy when installed and the health check passes' {
        Mock Get-DEvMToolStatus { $st }
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @(); Path = 'docker' } }
        (Test-DEvMToolHealth -Tool $tool).Status | Should -Be 'Healthy'
    }
    It 'is Unhealthy when the health check fails' {
        Mock Get-DEvMToolStatus { $st }
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 1; Output = @(); Path = 'docker' } }
        (Test-DEvMToolHealth -Tool $tool).Status | Should -Be 'Unhealthy'
    }
    It 'is NotInstalled when detection fails and NotApplicable without verify' {
        Mock Get-DEvMToolStatus { [pscustomobject]@{ Installed = $false; OnPath = $false; Version = $null; Path = $null; Source = $null; Detail = 'x' } }
        (Test-DEvMToolHealth -Tool $tool).Status | Should -Be 'NotInstalled'
        (Test-DEvMToolHealth -Tool ([pscustomobject]@{ id = 's'; name = 'S'; category = 'c' })).Status | Should -Be 'NotApplicable'
    }
}
