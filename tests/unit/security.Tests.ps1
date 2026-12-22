BeforeAll {
    $common = Join-Path $PSScriptRoot '..\..\scripts\common'
    . (Join-Path $common 'security.ps1')
}

Describe 'Test-DEvMSafeIdentifier' {
    It 'accepts normal winget ids' {
        Test-DEvMSafeIdentifier -Value 'Git.Git' -Kind winget | Should -BeTrue
        Test-DEvMSafeIdentifier -Value 'Python.Python.3.12' -Kind winget | Should -BeTrue
    }
    It 'rejects shell metacharacters' {
        foreach ($bad in @('Git.Git; calc', 'a b', 'x&y', 'x|y', '$(whoami)', '..\evil', 'a`b', "a'b")) {
            Test-DEvMSafeIdentifier -Value $bad -Kind winget | Should -BeFalse
        }
    }
    It 'rejects empty or null' {
        Test-DEvMSafeIdentifier -Value '' -Kind command | Should -BeFalse
        Test-DEvMSafeIdentifier -Value $null -Kind command | Should -BeFalse
    }
    It 'validates apt names (lowercase only)' {
        Test-DEvMSafeIdentifier -Value 'openssh-client' -Kind apt | Should -BeTrue
        Test-DEvMSafeIdentifier -Value 'OpenSSH' -Kind apt | Should -BeFalse
    }
    It 'rejects command names containing paths' {
        Test-DEvMSafeIdentifier -Value 'C:\Windows\cmd.exe' -Kind command | Should -BeFalse
        Test-DEvMSafeIdentifier -Value 'git' -Kind command | Should -BeTrue
    }
}

Describe 'Test-DEvMTrustedUrl' {
    BeforeAll { $script:hosts = @('github.com', 'microsoft.com') }
    It 'accepts https on a trusted host or subdomain' {
        Test-DEvMTrustedUrl -Url 'https://github.com/x/y' -TrustedHosts $hosts | Should -BeTrue
        Test-DEvMTrustedUrl -Url 'https://aka.ms.microsoft.com/a' -TrustedHosts $hosts | Should -BeTrue
    }
    It 'rejects http, look-alike hosts, credentials and junk' {
        Test-DEvMTrustedUrl -Url 'http://github.com/x' -TrustedHosts $hosts | Should -BeFalse
        Test-DEvMTrustedUrl -Url 'https://evilgithub.com/x' -TrustedHosts $hosts | Should -BeFalse
        Test-DEvMTrustedUrl -Url 'https://github.com.evil.io/x' -TrustedHosts $hosts | Should -BeFalse
        Test-DEvMTrustedUrl -Url 'https://user:pw@github.com/x' -TrustedHosts $hosts | Should -BeFalse
        Test-DEvMTrustedUrl -Url 'not a url' -TrustedHosts $hosts | Should -BeFalse
        Test-DEvMTrustedUrl -Url '' -TrustedHosts $hosts | Should -BeFalse
    }
}

Describe 'Test-DEvMFileHash' {
    It 'matches the correct hash and rejects a wrong one' {
        $f = Join-Path $TestDrive 'a.txt'
        [System.IO.File]::WriteAllText($f, 'hello')
        $h = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash
        Test-DEvMFileHash -Path $f -ExpectedHash $h | Should -BeTrue
        Test-DEvMFileHash -Path $f -ExpectedHash $h.ToLower() | Should -BeTrue
        Test-DEvMFileHash -Path $f -ExpectedHash ('0' * 64) | Should -BeFalse
    }
    It 'returns false for a missing file' {
        Test-DEvMFileHash -Path (Join-Path $TestDrive 'nope.bin') -ExpectedHash 'abc' | Should -BeFalse
    }
}

Describe 'Format-DEvMCommandLine' {
    It 'quotes arguments with spaces' {
        Format-DEvMCommandLine -FilePath 'wsl' -ArgumentList @('-d', 'My Distro') | Should -Be 'wsl -d "My Distro"'
    }
}

Describe 'Invoke-DEvMCommand' {
    It 'refuses unsafe command names' {
        { Invoke-DEvMCommand -FilePath 'git; calc' } | Should -Throw
        { Invoke-DEvMCommand -FilePath 'C:\x\y.exe' } | Should -Throw
    }
    It 'reports Found = false for a missing command' {
        $r = Invoke-DEvMCommand -FilePath 'devm-definitely-not-a-command'
        $r.Found | Should -BeFalse
    }
    It 'captures output and exit code of a real command (pwsh)' -Skip:(-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        $r = Invoke-DEvMCommand -FilePath 'pwsh' -ArgumentList @('-NoProfile', '-Command', 'Write-Output hi; exit 3')
        $r.Found | Should -BeTrue
        $r.ExitCode | Should -Be 3
        ($r.Output -join ' ') | Should -Match 'hi'
    }
}
