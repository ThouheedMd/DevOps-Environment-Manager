BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    foreach ($m in @('logging', 'security', 'config', 'dependencies', 'detection', 'installation', 'verification', 'reporting', 'management', 'history', 'doctor')) { . (Join-Path $common "$m.ps1") }
    . (Join-Path $PSScriptRoot '..\..\scripts\install-menu.ps1')
    . (Join-Path $PSScriptRoot '..\..\scripts\main.ps1')

    function New-FakeRoot {
        param([string]$Name)
        $root = Join-Path $TestDrive $Name
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null
        $repo = Join-Path $PSScriptRoot '..\..\config'
        foreach ($f in 'settings.json', 'tools.json', 'profiles.json') { Copy-Item (Join-Path $repo $f) (Join-Path $root "config\$f") }
        return $root
    }
    function New-Res { param($Id, $Status, $Cat = 'c1'); [pscustomobject]@{ Id = $Id; Name = $Id; Category = $Cat; Status = $Status; Version = '1'; Path = ''; Source = ''; Support = 'automated'; Checks = @() } }
}

Describe 'History' {
    It 'writes, reads and redacts' {
        $cfg = [pscustomobject]@{ Root = (Join-Path $TestDrive 'h1'); Settings = [pscustomobject]@{ logDirectory = 'logs' } }
        $p = Get-DEvMHistoryPath -Config $cfg
        $res = @([pscustomobject]@{ Operation = 'Install'; Id = 'git'; Name = 'Git'; Status = 'Installed'; Version = '1'; Message = 'token=abc123secret ok' })
        Add-DEvMHistory -Path $p -Results $res -RunId 'r1'
        $e = @(Get-DEvMHistory -Path $p -Last 0)
        $e.Count | Should -Be 1
        $e[0].id | Should -Be 'git'
        $e[0].message | Should -Not -Match 'abc123secret'
    }
    It 'ignores corrupt lines and returns the last install run' {
        $p = Join-Path $TestDrive 'h2\history.jsonl'
        New-Item -ItemType Directory -Path (Split-Path $p) -Force | Out-Null
        Add-DEvMHistory -Path $p -RunId 'r1' -Results @([pscustomobject]@{ Operation = 'Install'; Id = 'a'; Name = 'a'; Status = 'Installed'; Version = ''; Message = '' })
        Add-Content -LiteralPath $p -Value 'not json'
        Add-DEvMHistory -Path $p -RunId 'r2' -Results @(
            [pscustomobject]@{ Operation = 'Install'; Id = 'b'; Name = 'b'; Status = 'Installed'; Version = ''; Message = '' },
            [pscustomobject]@{ Operation = 'Install'; Id = 'c'; Name = 'c'; Status = 'Failed'; Version = ''; Message = '' })
        $run = @(Get-DEvMLastInstallRun -Path $p)
        $run.Count | Should -Be 1
        $run[0].id | Should -Be 'b'
    }
    It 'does not record dry runs' {
        Mock Write-DEvMLog { }
        $cfg = [pscustomobject]@{ Root = (Join-Path $TestDrive 'h3'); Settings = [pscustomobject]@{ logDirectory = 'logs' } }
        Save-DEvMHistoryResults -Config $cfg -RunId 'x' -Results @([pscustomobject]@{ Operation = 'Install'; Id = 'a'; Name = 'a'; Status = 'DryRun'; Version = ''; Message = '' })
        Test-Path (Get-DEvMHistoryPath -Config $cfg) | Should -BeFalse
    }
}

Describe 'Readiness and Doctor' {
    It 'scores healthy, unhealthy and missing' {
        $r = Get-DEvMReadiness -Results @((New-Res a Healthy), (New-Res b Unhealthy), (New-Res c NotInstalled), (New-Res d NotInstalled), (New-Res e NotApplicable))
        $r.Total | Should -Be 4
        $r.Score | Should -Be 38
        $r.Rating | Should -Be 'Poor'
        (Get-DEvMReadiness -Results @((New-Res a Healthy))).Rating | Should -Be 'Excellent'
        (Get-DEvMReadiness -Results @()).Score | Should -Be 0
    }
    It 'reports a broken WinGet as High and sorts by severity' {
        $cfg = [pscustomobject]@{ Tools = @(); Categories = @(); Profiles = @() }
        $f = @(Invoke-DEvMDoctor -Config $cfg -Results @((New-Res winget NotInstalled), (New-Res docker Unhealthy)) -PathRows @([pscustomobject]@{ Entry = 'C:\x'; Exists = $false; Duplicate = $false }))
        $f[0].Severity | Should -Be 'High'
        @($f | Where-Object { $_.Area -eq 'PATH' }).Count | Should -Be 1
    }
    It 'does not flag WSL tools or the Kubernetes cluster check as broken installs' {
        $tools = @(
            [pscustomobject]@{ id = 'ansible'; verify = [pscustomobject]@{ command = 'ansible'; runIn = 'wsl' } },
            [pscustomobject]@{ id = 'kubernetes'; verify = [pscustomobject]@{ command = 'kubectl' } },
            [pscustomobject]@{ id = 'foo'; verify = [pscustomobject]@{ command = 'foo' } })
        $cfg = [pscustomobject]@{ Tools = $tools; Categories = @(); Profiles = @() }
        $onPath = @([pscustomobject]@{ Check = 'Command available'; Passed = $true; Detail = '' })
        $res = @(
            [pscustomobject]@{ Id = 'ansible'; Name = 'Ansible'; Category = 'c'; Status = 'NotInstalled'; Checks = $onPath },
            [pscustomobject]@{ Id = 'kubernetes'; Name = 'Kubernetes'; Category = 'c'; Status = 'NotInstalled'; Checks = $onPath },
            [pscustomobject]@{ Id = 'foo'; Name = 'Foo'; Category = 'c'; Status = 'NotInstalled'; Checks = $onPath })
        $f = @(Invoke-DEvMDoctor -Config $cfg -Results $res)
        $f.Count | Should -Be 1
        $f[0].Area | Should -Be 'Foo'
    }
    It 'summarises categories' {
        $cfg = [pscustomobject]@{ Categories = @([pscustomobject]@{ id = 'c1'; name = 'One' }) }
        $s = @(Get-DEvMCategorySummary -Config $cfg -Results @((New-Res a Healthy), (New-Res b NotInstalled)))
        $s[0].Tools | Should -Be 2
        $s[0].Healthy | Should -Be 1
        $s[0].Missing | Should -Be 1
    }
}

Describe 'Security audit' {
    It 'passes on a clean project and fails on a leaked secret' {
        $root = New-FakeRoot 'aud'
        Set-Content (Join-Path $root '.gitignore') "logs/`nreports/`nbackups/`n*.local.json"
        $cfg = Import-DEvMConfig -Root $root
        $rows = @(Invoke-DEvMSecurityAudit -Config $cfg -IsAdmin $false -UserHome $TestDrive -ExecutionPolicies @([pscustomobject]@{ Scope = 'CurrentUser'; ExecutionPolicy = 'RemoteSigned' }))
        @($rows | Where-Object { $_.Status -eq 'Fail' }).Count | Should -Be 0
        New-Item -ItemType Directory -Path (Join-Path $root 'logs') -Force | Out-Null
        Set-Content (Join-Path $root 'logs\x.log') 'password=hunter2'
        $rows = @(Invoke-DEvMSecurityAudit -Config $cfg -IsAdmin $false -UserHome $TestDrive -ExecutionPolicies @())
        ($rows | Where-Object { $_.Check -eq 'Secrets in logs and reports' }).Status | Should -Be 'Fail'
    }
    It 'warns about permissive execution policy and admin' {
        $root = New-FakeRoot 'aud2'
        $cfg = Import-DEvMConfig -Root $root
        $rows = @(Invoke-DEvMSecurityAudit -Config $cfg -IsAdmin $true -UserHome $TestDrive -ExecutionPolicies @([pscustomobject]@{ Scope = 'CurrentUser'; ExecutionPolicy = 'Bypass' }))
        ($rows | Where-Object { $_.Check -eq 'Privileges' }).Status | Should -Be 'Warn'
        ($rows | Where-Object { $_.Check -eq 'Execution policy' }).Status | Should -Be 'Warn'
    }
}

Describe 'Custom profiles' {
    BeforeEach { Mock Write-DEvMLog { } }
    It 'saves, loads, rejects built-in names and deletes' {
        $root = New-FakeRoot 'cp1'
        $cfg = Import-DEvMConfig -Root $root
        Save-DEvMCustomProfile -Config $cfg -Name 'Mine' -ToolIds @('git')
        $cfg2 = Import-DEvMConfig -Root $root
        $mine = $cfg2.Profiles | Where-Object { $_.name -eq 'Mine' }
        $mine.custom | Should -BeTrue
        (Get-DEvMProfileToolIds -Config $cfg2 -ProfileName 'Mine') -join ',' | Should -Be 'git'
        $builtin = [string]($cfg.Profiles[0].name)
        { Save-DEvMCustomProfile -Config $cfg -Name $builtin -ToolIds @('git') } | Should -Throw '*built-in*'
        { Save-DEvMCustomProfile -Config $cfg -Name 'Bad' -ToolIds @('nope') } | Should -Throw '*Unknown tool*'
        Remove-DEvMCustomProfile -Config $cfg2 -Name 'Mine'
        @((Import-DEvMConfig -Root $root).Profiles | Where-Object { $_.custom }).Count | Should -Be 0
    }
    It 'ignores a broken profiles.local.json with a warning' {
        $root = New-FakeRoot 'cp2'
        Set-Content (Join-Path $root 'config\profiles.local.json') '{ broken'
        $cfg = Import-DEvMConfig -Root $root
        @($cfg.Errors).Count | Should -Be 0
        @($cfg.Warnings).Count | Should -BeGreaterThan 0
    }
    It 'exports without overwriting and imports without clashes' {
        $root = New-FakeRoot 'cp3'
        $cfg = Import-DEvMConfig -Root $root
        Save-DEvMCustomProfile -Config $cfg -Name 'Mine' -ToolIds @('git', 'vscode')
        $out = Join-Path $TestDrive 'exp.json'
        Export-DEvMCustomProfiles -Config $cfg -Path $out
        { Export-DEvMCustomProfiles -Config $cfg -Path $out } | Should -Throw '*not overwriting*'
        $root2 = New-FakeRoot 'cp4'
        $cfg2 = Import-DEvMConfig -Root $root2
        $r = Import-DEvMCustomProfiles -Config $cfg2 -Path $out
        $r.Added -join ',' | Should -Be 'Mine'
        $cfg2 = Import-DEvMConfig -Root $root2
        $r2 = Import-DEvMCustomProfiles -Config $cfg2 -Path $out
        @($r2.Added).Count | Should -Be 0
        @($r2.Skipped).Count | Should -Be 1
    }
}

Describe 'Search-DEvMTool' {
    It 'matches all words case-insensitively' {
        $root = New-FakeRoot 'se'
        $cfg = Import-DEvMConfig -Root $root
        @(Search-DEvMTool -Config $cfg -Query 'GIT').Count | Should -BeGreaterThan 0
        @(Search-DEvMTool -Config $cfg -Query 'zzzzqqq').Count | Should -Be 0
        @(Search-DEvMTool -Config $cfg -Query '   ').Count | Should -Be 0
    }
}

Describe 'Backup restore' {
    BeforeEach { Mock Write-DEvMLog { } }
    It 'restores missing files, skips conflicts, overwrites only when allowed with a safety copy' {
        $root = New-FakeRoot 'rs'
        $bk = Join-Path $TestDrive 'rs-backups'
        $b = Backup-DEvMConfig -Root $root -BackupDirectory $bk -UserHome $TestDrive
        Remove-Item (Join-Path $root 'config\profiles.json')
        Set-Content (Join-Path $root 'config\settings.json') '{"changed":true}'
        $plan = @(Get-DEvMRestorePlan -Root $root -BackupPath $b.Destination -UserHome $TestDrive)
        ($plan | Where-Object { $_.Relative -like '*profiles.json' }).Action | Should -Be 'Restore'
        ($plan | Where-Object { $_.Relative -like '*settings.json' }).Action | Should -Be 'Conflict'

        $dry = @(Restore-DEvMBackup -Root $root -BackupPath $b.Destination -UserHome $TestDrive -DryRun)
        Test-Path (Join-Path $root 'config\profiles.json') | Should -BeFalse

        $r = @(Restore-DEvMBackup -Root $root -BackupPath $b.Destination -UserHome $TestDrive)
        Test-Path (Join-Path $root 'config\profiles.json') | Should -BeTrue
        ($r | Where-Object { $_.Target -like '*settings.json' }).Status | Should -Be 'SkippedConflict'
        (Get-Content (Join-Path $root 'config\settings.json') -Raw) | Should -Match 'changed'

        $r = @(Restore-DEvMBackup -Root $root -BackupPath $b.Destination -UserHome $TestDrive -AllowOverwrite)
        ($r | Where-Object { $_.Target -like '*settings.json' }).Status | Should -Be 'Overwritten'
        @(Get-ChildItem (Join-Path $root 'config') -Filter 'settings.json.before-restore-*').Count | Should -Be 1
    }
    It 'lists backups newest first' {
        $bk = Join-Path $TestDrive 'lb'
        New-Item -ItemType Directory -Path (Join-Path $bk 'config-20200101-000000') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $bk 'config-20210101-000000') -Force | Out-Null
        (@(Get-DEvMBackups -BackupDirectory $bk))[0].Name | Should -Be 'config-20210101-000000'
    }
}

Describe 'Settings' {
    It 'changes only allowlisted settings, validates values and keeps a backup' {
        $root = New-FakeRoot 'st'
        Set-DEvMSetting -Root $root -Name 'logLevel' -Value 'debug' | Should -Be 'DEBUG'
        (Get-Content (Join-Path $root 'config\settings.json') -Raw) | Should -Match 'DEBUG'
        @(Get-ChildItem (Join-Path $root 'config') -Filter 'settings.json.bak-*').Count | Should -Be 1
        { Set-DEvMSetting -Root $root -Name 'trustedHosts' -Value 'x' } | Should -Throw '*cannot be changed*'
        { Set-DEvMSetting -Root $root -Name 'dryRunByDefault' -Value 'maybe' } | Should -Throw '*true or false*'
        { Set-DEvMSetting -Root $root -Name 'minimumRamGB' -Value '-5' } | Should -Throw '*between*'
        { Set-DEvMSetting -Root $root -Name 'defaultDistro' -Value 'a;b' } | Should -Throw '*valid distribution*'
    }
}

Describe 'Managed-package check' {
    BeforeEach { Mock Write-DEvMLog { } }
    It 'uses winget list for winget packages' {
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 0; Output = @('x'); Path = 'winget' } }
        $t = [pscustomobject]@{ package = [pscustomobject]@{ manager = 'winget'; id = 'Git.Git' } }
        Test-DEvMPackageManaged -Tool $t | Should -BeTrue
        Should -Invoke Invoke-DEvMCommand -ParameterFilter { $ArgumentList[0] -eq 'list' }
    }
    It 'is false when the package manager does not know the package' {
        Mock Invoke-DEvMCommand { [pscustomobject]@{ Found = $true; ExitCode = 1; Output = @(); Path = 'winget' } }
        $t = [pscustomobject]@{ package = [pscustomobject]@{ manager = 'winget'; id = 'Git.Git' } }
        Test-DEvMPackageManaged -Tool $t | Should -BeFalse
    }
    It 'returns NotManaged for uninstall and update of unmanaged installs and runs nothing' {
        Mock Get-DEvMToolStatus { [pscustomobject]@{ Id = 'x'; Name = 'x'; Installed = $true; OnPath = $true; Version = '1'; Path = ''; Source = ''; Detail = '' } }
        Mock Test-DEvMPackageManaged { $false }
        Mock Invoke-DEvMCommand { throw 'must not run' }
        $t = [pscustomobject]@{ id = 'py'; name = 'py'; support = 'automated'; uninstall = $true; package = [pscustomobject]@{ manager = 'winget'; id = 'Python.Python.3.12' } }
        (Invoke-DEvMToolOperation -Tool $t -Operation Uninstall).Status | Should -Be 'NotManaged'
        (Invoke-DEvMToolOperation -Tool $t -Operation Update -DryRun).Status | Should -Be 'NotManaged'
    }
}

Describe 'Resolve-DEvMToolArgument' {
    It 'splits comma separated values and rejects unknown ids' {
        $cfg = [pscustomobject]@{ Tools = @([pscustomobject]@{ id = 'a' }, [pscustomobject]@{ id = 'b' }); Profiles = @() }
        (Resolve-DEvMToolArgument -Config $cfg -Tool @('a,b')) -join ',' | Should -Be 'a,b'
        { Resolve-DEvMToolArgument -Config $cfg -Tool @('a,zzz') } | Should -Throw '*Unknown tool*'
    }
}

Describe 'Audit report markdown' {
    It 'renders readiness, findings and audit' {
        $md = ConvertTo-DEvMAuditMarkdown -Readiness (Get-DEvMReadiness -Results @((New-Res a Healthy))) `
            -Findings @((New-DEvMFinding 'High' 'X' 'msg' 'fix')) -Audit @([pscustomobject]@{ Check = 'c'; Status = 'Pass'; Detail = 'd' })
        $md | Should -Match 'Score: \*\*100/100\*\*'
        $md | Should -Match '\| High \| X \| msg \| fix \|'
    }
}
