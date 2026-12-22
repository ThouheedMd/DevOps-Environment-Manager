BeforeAll {
    . (Join-Path $PSScriptRoot '..\..\scripts\common\dependencies.ps1')
    function T([string]$id, [string[]]$deps = @()) { [pscustomobject]@{ id = $id; name = $id.ToUpper(); dependencies = $deps } }
}

Describe 'Resolve-DEvMDependencies' {
    It 'puts dependencies before dependents' {
        $tools = @((T 'minikube' @('docker', 'kubectl')), (T 'docker' @('wsl2')), (T 'kubectl'), (T 'wsl2'))
        $o = Resolve-DEvMDependencies -Tools $tools -Ids 'minikube'
        $o.IndexOf('wsl2') | Should -BeLessThan $o.IndexOf('docker')
        $o.IndexOf('docker') | Should -BeLessThan $o.IndexOf('minikube')
        $o.IndexOf('kubectl') | Should -BeLessThan $o.IndexOf('minikube')
    }
    It 'does not duplicate shared dependencies' {
        $tools = @((T 'a' @('c')), (T 'b' @('c')), (T 'c'))
        $o = @(Resolve-DEvMDependencies -Tools $tools -Ids @('a', 'b'))
        @($o | Where-Object { $_ -eq 'c' }).Count | Should -Be 1
        $o.Count | Should -Be 3
    }
    It 'throws on circular dependencies' {
        $tools = @((T 'a' @('b')), (T 'b' @('a')))
        { Resolve-DEvMDependencies -Tools $tools -Ids 'a' } | Should -Throw '*Circular*'
    }
    It 'throws on missing dependencies' {
        { Resolve-DEvMDependencies -Tools @((T 'a' @('ghost'))) -Ids 'a' } | Should -Throw '*missing dependency*'
    }
    It 'throws on an unknown requested id' {
        { Resolve-DEvMDependencies -Tools @((T 'a')) -Ids 'zzz' } | Should -Throw
    }
}

Describe 'Test-DEvMDependencyCycles' {
    It 'returns nothing for an acyclic graph' {
        @(Test-DEvMDependencyCycles -Tools @((T 'a' @('b')), (T 'b'))).Count | Should -Be 0
    }
    It 'detects a three-node cycle' {
        @(Test-DEvMDependencyCycles -Tools @((T 'a' @('b')), (T 'b' @('c')), (T 'c' @('a')))).Count | Should -BeGreaterThan 0
    }
}

Describe 'Get-DEvMDependents' {
    It 'finds transitive dependents' {
        $tools = @((T 'a' @('b')), (T 'b' @('c')), (T 'c'), (T 'd'))
        $d = @(Get-DEvMDependents -Tools $tools -Id 'c')
        $d | Should -Contain 'a'
        $d | Should -Contain 'b'
        $d | Should -Not -Contain 'd'
    }
}

Describe 'Get-DEvMDependencyTreeLines' {
    It 'renders an indented tree' {
        $tools = @((T 'a' @('b')), (T 'b'))
        $l = @(Get-DEvMDependencyTreeLines -Tools $tools -Id 'a')
        $l[0] | Should -Be 'A (a)'
        $l[1] | Should -Match '\+-- B \(b\)'
    }
    It 'does not loop forever on a cycle' {
        $tools = @((T 'a' @('b')), (T 'b' @('a')))
        (@(Get-DEvMDependencyTreeLines -Tools $tools -Id 'a') -join ' ') | Should -Match 'cycle'
    }
}
