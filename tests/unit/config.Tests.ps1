BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    . (Join-Path $common 'security.ps1')
    . (Join-Path $common 'dependencies.ps1')
    . (Join-Path $common 'config.ps1')

    function New-TestTool {
        param([string]$Id = 'git', [hashtable]$Override = @{})
        $t = [ordered]@{
            id = $Id; name = $Id; category = 'c1'; description = 'd'; platforms = @('windows')
            support = 'automated'; package = [pscustomobject]@{ manager = 'winget'; id = 'Git.Git' }
            dependencies = @(); verify = [pscustomobject]@{ command = 'git'; args = @('--version') }
        }
        foreach ($k in $Override.Keys) { $t[$k] = $Override[$k] }
        return [pscustomobject]$t
    }
    $script:cats = @([pscustomobject]@{ id = 'c1'; name = 'Cat' })
}

Describe 'Test-DEvMToolManifest' {
    It 'accepts a valid tool' {
        @(Test-DEvMToolManifest -Tools @(New-TestTool) -Categories $cats).Count | Should -Be 0
    }
    It 'reports duplicate ids' {
        $e = Test-DEvMToolManifest -Tools @((New-TestTool 'a'), (New-TestTool 'a')) -Categories $cats
        ($e -join ' ') | Should -Match 'Duplicate'
    }
    It 'reports unknown category' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ category = 'zzz' }) -Categories $cats
        ($e -join ' ') | Should -Match 'unknown category'
    }
    It 'reports unknown dependency' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ dependencies = @('ghost') }) -Categories $cats
        ($e -join ' ') | Should -Match 'unknown tool'
    }
    It 'reports circular dependency' {
        $e = Test-DEvMToolManifest -Tools @((New-TestTool 'a' @{ dependencies = @('b') }), (New-TestTool 'b' @{ dependencies = @('a') })) -Categories $cats
        ($e -join ' ') | Should -Match 'Circular'
    }
    It 'rejects an unsupported package manager' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ package = [pscustomobject]@{ manager = 'curl-bash' } }) -Categories $cats
        ($e -join ' ') | Should -Match 'unsupported package manager'
    }
    It 'rejects an unsafe winget id' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ package = [pscustomobject]@{ manager = 'winget'; id = 'Git.Git; calc' } }) -Categories $cats
        ($e -join ' ') | Should -Match 'unsafe'
    }
    It 'requires automated tools to be verifiable' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ verify = $null }) -Categories $cats
        ($e -join ' ') | Should -Match 'verify'
    }
    It 'rejects an unsafe verify command' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ verify = [pscustomobject]@{ command = 'x && y' } }) -Categories $cats
        ($e -join ' ') | Should -Match 'unsafe'
    }
    It 'rejects automated + manual manager' {
        $e = Test-DEvMToolManifest -Tools @(New-TestTool 'a' @{ package = [pscustomobject]@{ manager = 'manual' } }) -Categories $cats
        ($e -join ' ') | Should -Match "cannot be 'automated'"
    }
}

Describe 'Test-DEvMProfiles' {
    It 'accepts known ids and "*"' {
        $tools = @(New-TestTool 'a')
        @(Test-DEvMProfiles -Profiles @([pscustomobject]@{ name = 'p'; tools = @('a') }, [pscustomobject]@{ name = 'all'; tools = '*' }) -Tools $tools).Count | Should -Be 0
    }
    It 'accepts a profile with exactly one tool (array must not unroll)' {
        $tools = @(New-TestTool 'a')
        @(Test-DEvMProfiles -Profiles @([pscustomobject]@{ name = 'solo'; tools = @('a') }) -Tools $tools).Count | Should -Be 0
    }
    It 'rejects unknown tool ids and duplicate names' {
        $tools = @(New-TestTool 'a')
        $e = Test-DEvMProfiles -Profiles @([pscustomobject]@{ name = 'p'; tools = @('zzz') }, [pscustomobject]@{ name = 'p'; tools = @('a') }) -Tools $tools
        ($e -join ' ') | Should -Match 'unknown tool'
        ($e -join ' ') | Should -Match 'Duplicate'
    }
}

Describe 'Import-DEvMConfig / Read-DEvMJsonFile' {
    It 'throws a clear error for a missing file' {
        { Read-DEvMJsonFile -Path (Join-Path $TestDrive 'missing.json') } | Should -Throw '*not found*'
    }
    It 'throws a clear error for invalid JSON' {
        $f = Join-Path $TestDrive 'bad.json'
        [System.IO.File]::WriteAllText($f, '{ not json')
        { Read-DEvMJsonFile -Path $f } | Should -Throw '*Invalid JSON*'
    }
    It 'loads a minimal valid config folder' {
        $root = Join-Path $TestDrive 'repo'
        New-Item -ItemType Directory -Path (Join-Path $root 'config') -Force | Out-Null
        '{"projectVersion":"1.0.0"}' | Set-Content (Join-Path $root 'config\settings.json')
        '{"categories":[{"id":"c1","name":"C"}],"tools":[{"id":"a","name":"A","category":"c1","description":"d","platforms":["windows"],"support":"manual","package":{"manager":"manual"},"dependencies":[]}]}' | Set-Content (Join-Path $root 'config\tools.json')
        '{"profiles":[{"name":"p","tools":["a"]}]}' | Set-Content (Join-Path $root 'config\profiles.json')
        $c = Import-DEvMConfig -Root $root
        @($c.Errors).Count | Should -Be 0
        @($c.Tools).Count | Should -Be 1
    }
}
