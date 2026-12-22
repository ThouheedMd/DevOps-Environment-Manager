# Dependencies

Dependencies are declared per tool in `config/tools.json` (`dependencies`). The engine resolves them depth-first, installs dependencies before dependents, skips anything already installed, and refuses circular or unknown references (validated every time the configuration is loaded).

A dependency that is only *manual* (for example WinGet) and not installed blocks its dependents: DEvM reports them as skipped instead of guessing.

| Tool | Depends on |
|---|---|
| powershell7 | winget |
| winget | - |
| wsl2 | - |
| ubuntu | wsl2 |
| bash | ubuntu |
| ssh | ubuntu |
| git | winget |
| github-cli | winget |
| gitlab-cli | winget |
| vscode | winget |
| python | winget |
| java | winget |
| jenkins | java |
| azure-pipelines | - |
| gitlab-ci | - |
| github-actions | - |
| docker | winget, wsl2 |
| docker-compose | docker |
| podman | winget |
| kubernetes | kubectl |
| kubectl | winget |
| minikube | winget, docker, kubectl |
| helm | winget, kubectl |
| terraform | winget |
| bicep | winget |
| pulumi | winget |
| ansible | ubuntu |
| puppet | - |
| chef | - |
| prometheus | - |
| grafana | - |
| opentelemetry | - |
| zabbix | - |
| elk | - |
| loki | - |
| fluent-bit | - |
| trivy | winget |
| sonarqube | java |
| checkov | python |
| owasp-zap | java |
| azure-cli | winget |
| aws-cli | winget |
| gcloud | winget |
| maven | java |
| gradle | winget, java |
| nexus | java |
| artifactory | - |

Use the 'Dependency tree' menu entry or `.\main.ps1 -Command tree -Tool minikube` to view a tree.
