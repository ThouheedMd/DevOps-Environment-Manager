# Tools Checklist

Implementation and test status of every planned tool.

- **Support** shows what DEvM can do: *automated* means it can install, verify and (where marked) uninstall through a package manager; *manual* means DEvM only detects the tool and links to official instructions; *service* is a cloud service with nothing to install.
- **Tested** is ticked only for operations that were run successfully on a real machine (Windows 11, PowerShell 7.7) and recorded. `verify` means detection and the version check worked; `install` means a real install ran and was verified afterwards. Anything unticked is implemented but not yet confirmed on real hardware: please report your results.

## 01 System Prerequisites

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| PowerShell 7 | automated | winget `Microsoft.PowerShell` | yes | [x] verify (2026-12-20) |
| WinGet | manual | - | no | [x] verify (2026-12-20) |
| WSL2 | automated | wsl --install | no | [x] verify (2026-12-20) |

## 02 Linux Environment

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Ubuntu (WSL) | automated | wsl --install -d Ubuntu | no | [x] verify (2026-12-20) |
| Bash | manual | - | no | [x] verify (2026-12-20) |
| OpenSSH client (WSL) | automated | apt `openssh-client` | yes | [x] verify (2026-12-20) |

## 03 Version Control

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Git | automated | winget `Git.Git` | yes | [x] verify (2026-12-20) |
| GitHub CLI | automated | winget `GitHub.cli` | yes | [x] install + verify (2026-12-20) |
| GitLab CLI | automated | winget `GLab.GLab` | yes | [ ] |

## 04 Development Tools

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Visual Studio Code | automated | winget `Microsoft.VisualStudioCode` | yes | [x] verify (2026-12-20) |
| Python 3.12 | automated | winget `Python.Python.3.12` | yes | [x] verify (Python 3.13 detected; manifest pins 3.12) (2026-12-20) |
| Java (Microsoft OpenJDK 17) | automated | winget `Microsoft.OpenJDK.17` | yes | [ ] |

## 05 CI/CD

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Jenkins | manual | - | no | [ ] |
| Azure Pipelines | service | - | no | [ ] |
| GitLab CI | service | - | no | [ ] |
| GitHub Actions | service | - | no | [ ] |

## 06 Containers

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Docker Desktop | automated | winget `Docker.DockerDesktop` | yes | [ ] detected; health check failed because the engine was stopped |
| Docker Compose | manual | - | no | [x] verify (2026-12-20) |
| Podman | automated | winget `RedHat.Podman` | yes | [ ] |

## 07 Orchestration

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Kubernetes (local cluster) | manual | - | no | [ ] |
| kubectl | automated | winget `Kubernetes.kubectl` | yes | [x] verify (2026-12-20) |
| Minikube | automated | winget `Kubernetes.minikube` | yes | [x] verify (2026-12-20) |
| Helm | automated | winget `Helm.Helm` | yes | [ ] |

## 08 Infrastructure as Code

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Terraform | automated | winget `Hashicorp.Terraform` | yes | [x] verify (2026-12-20) |
| Bicep | automated | winget `Microsoft.Bicep` | yes | [ ] |
| Pulumi | automated | winget `Pulumi.Pulumi` | yes | [ ] |

## 09 Configuration Management

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Ansible (WSL) | automated | apt `ansible` | yes | [ ] |
| Puppet | manual | - | no | [ ] |
| Chef | manual | - | no | [ ] |

## 10 Monitoring and Observability

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Prometheus | manual | - | no | [ ] |
| Grafana | manual | - | no | [ ] |
| OpenTelemetry Collector | manual | - | no | [ ] |
| Zabbix | manual | - | no | [ ] |

## 11 Logging

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| ELK Stack | manual | - | no | [ ] |
| Loki | manual | - | no | [ ] |
| Fluent Bit | manual | - | no | [ ] |

## 12 Security and Code Quality

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Trivy | automated | winget `AquaSecurity.Trivy` | yes | [ ] |
| SonarQube | manual | - | no | [ ] |
| Checkov | automated | pip `checkov` | yes | [ ] |
| OWASP ZAP | manual | - | no | [ ] |

## 13 Cloud Platforms

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Azure CLI | automated | winget `Microsoft.AzureCLI` | yes | [x] verify (2026-12-20) |
| AWS CLI | automated | winget `Amazon.AWSCLI` | yes | [ ] |
| Google Cloud CLI | automated | winget `Google.CloudSDK` | yes | [ ] |

## 14 Build and Artifacts

| Tool | Support | Package | Uninstall | Tested |
|---|---|---|---|---|
| Maven | manual | - | no | [ ] |
| Gradle | automated | winget `Gradle.Gradle` | yes | [ ] |
| Nexus Repository | manual | - | no | [ ] |
| JFrog Artifactory | manual | - | no | [ ] |

Totals: 47 tools, 25 automated, 22 manual or service.
