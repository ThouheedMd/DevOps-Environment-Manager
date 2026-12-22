# Integration tests: validate the REAL configuration shipped in this repository and
# exercise the engine end to end in dry-run mode (no installs, detection mocked).
BeforeAll {
    $script:root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).ProviderPath
    . (Join-Path $root 'scripts\main.ps1')
    $script:cfg = Import-DEvMConfig -Root $root
}

Describe 'Shipped configuration' {
    It 'has no validation errors' {
        $cfg.Errors | Should -BeNullOrEmpty
    }
    It 'defines the 14 categories and all tools from the specification' {
        @($cfg.Categories).Count | Should -Be 14
        foreach ($id in @('powershell7', 'winget', 'wsl2', 'ubuntu', 'bash', 'ssh', 'git', 'github-cli', 'gitlab-cli', 'vscode', 'python', 'java',
                'jenkins', 'azure-pipelines', 'gitlab-ci', 'github-actions', 'docker', 'docker-compose', 'podman', 'kubernetes', 'kubectl', 'minikube', 'helm',
                'terraform', 'bicep', 'pulumi', 'ansible', 'puppet', 'chef', 'prometheus', 'grafana', 'opentelemetry', 'zabbix', 'elk', 'loki', 'fluent-bit',
                'trivy', 'sonarqube', 'checkov', 'owasp-zap', 'azure-cli', 'aws-cli', 'gcloud', 'maven', 'gradle', 'nexus', 'artifactory')) {
            (Get-DEvMToolById -Config $cfg -Id $id) | Should -Not -BeNullOrEmpty -Because "tool '$id' must exist"
        }
    }
    It 'defines the 7 required profiles' {
        $names = @($cfg.Profiles | ForEach-Object { $_.name })
        foreach ($n in @('Beginner DevOps', 'CI/CD Engineer', 'Cloud Engineer', 'Kubernetes Engineer', 'Monitoring Engineer', 'Security Engineer', 'Complete DevOps Environment')) {
            $names | Should -Contain $n
        }
    }
    It 'only automates tools that can be verified' {
        foreach ($t in @($cfg.Tools | Where-Object { $_.support -eq 'automated' })) { $t.verify | Should -Not -BeNullOrEmpty -Because $t.id }
    }
    It 'resolves every tool without cycles or missing dependencies' {
        foreach ($t in $cfg.Tools) { { Resolve-DEvMDependencies -Tools $cfg.Tools -Ids @([string]$t.id) } | Should -Not -Throw }
    }
    It 'resolves the Complete profile' {
        @(Get-DEvMProfileToolIds -Config $cfg -ProfileName 'Complete DevOps Environment').Count | Should -Be @($cfg.Tools).Count
    }
}

Describe 'Dry-run install of every automated tool' {
    BeforeAll {
        Mock Write-DEvMLog { }
        Mock Get-DEvMToolStatus { [pscustomobject]@{ Id = 'x'; Name = 'x'; Installed = $false; OnPath = $false; Version = $null; Path = $null; Source = $null; Detail = '' } }
        Mock Invoke-DEvMCommand { throw 'dry run must not execute anything' }
    }
    It 'produces a valid command for each automated tool and executes nothing' {
        foreach ($t in @($cfg.Tools | Where-Object { $_.support -eq 'automated' })) {
            $r = Invoke-DEvMToolOperation -Tool $t -Operation Install -DryRun
            $r.Status | Should -Be 'DryRun' -Because $t.id
            @($r.Commands).Count | Should -BeGreaterThan 0
        }
    }
    It 'plans minikube with its dependencies in order' {
        $plan = @(New-DEvMInstallPlan -Config $cfg -Ids @('minikube'))
        $ids = @($plan | ForEach-Object { $_.Id })
        $ids.IndexOf('wsl2') | Should -BeLessThan $ids.IndexOf('docker')
        $ids.IndexOf('docker') | Should -BeLessThan $ids.IndexOf('minikube')
        $ids[-1] | Should -Be 'minikube'
    }
}
