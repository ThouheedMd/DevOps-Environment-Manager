# Pester 5 tests for scripts/common/logging.ps1
BeforeAll {
    . (Join-Path $PSScriptRoot '..\..\scripts\common\logging.ps1')
}

Describe 'Protect-DEvMSecret' {
    It 'redacts password assignments' {
        Protect-DEvMSecret 'login password=hunter2 ok' | Should -Not -Match 'hunter2'
    }
    It 'redacts quoted values with spaces' {
        Protect-DEvMSecret 'client_secret: "abc def ghi"' | Should -Not -Match 'abc def'
    }
    It 'redacts bearer tokens' {
        Protect-DEvMSecret 'Authorization: Bearer abc.DEF-123' | Should -Not -Match 'abc\.DEF'
    }
    It 'redacts GitHub tokens' {
        $t = 'ghp_' + ('a' * 36)
        Protect-DEvMSecret "token is $t" | Should -Not -Match 'ghp_a'
    }
    It 'redacts AWS access key IDs' {
        Protect-DEvMSecret 'key AKIAABCDEFGHIJKLMNOP end' | Should -Not -Match 'AKIAABCDEFGHIJKLMNOP'
    }
    It 'redacts URL credentials but keeps the host' {
        $r = Protect-DEvMSecret 'clone https://bob:s3cret@github.com/x/y.git'
        $r | Should -Not -Match 's3cret'
        $r | Should -Match 'github\.com'
    }
    It 'leaves normal text unchanged' {
        Protect-DEvMSecret 'Installing Git version 2.47.0' | Should -Be 'Installing Git version 2.47.0'
    }
    It 'handles empty and null input' {
        Protect-DEvMSecret '' | Should -Be ''
        Protect-DEvMSecret $null | Should -BeNullOrEmpty
    }
}

Describe 'Logging' {
    It 'creates a timestamped log file and writes redacted lines' {
        $path = Initialize-DEvMLog -LogDirectory (Join-Path $TestDrive 'logs')
        Test-Path $path | Should -BeTrue
        Split-Path $path -Leaf | Should -Match '^devm-\d{8}-\d{6}\.log$'

        Write-DEvMLog -Level INFO -Message 'hello password=topsecret' -NoConsole
        $content = Get-Content $path -Raw
        $content | Should -Match '\[INFO\] hello'
        $content | Should -Not -Match 'topsecret'
    }
    It 'respects the minimum level' {
        $path = Initialize-DEvMLog -LogDirectory (Join-Path $TestDrive 'logs2') -MinimumLevel WARN
        Write-DEvMLog -Level INFO -Message 'quiet' -NoConsole
        Write-DEvMLog -Level ERROR -Message 'loud' -NoConsole
        $content = Get-Content $path -Raw
        $content | Should -Not -Match 'quiet'
        $content | Should -Match 'loud'
    }
}
