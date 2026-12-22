# System Requirements

> Figures are targets from the design, not validated by testing.

| Item | Requirement |
|---|---|
| OS | Windows 10 build 19041+ or Windows 11 |
| Architecture | x64 (ARM64 not evaluated) |
| PowerShell | 7.x recommended; 5.1 supported where practical |
| WinGet | Needed for automated installs of most tools (install "App Installer" from the Microsoft Store) |
| WSL2 / Ubuntu | Only for Linux-side tools (ssh, ansible) and Docker's WSL2 backend; requires virtualization enabled in firmware |
| Pester 5 | Only for running the test suite |
| Network | HTTPS access to the package sources |

## Resources

Defaults checked by the system check (change in `config/settings.json`): 8 GB RAM, 20 GB free on the system drive. Heavy tools (Docker, Minikube, ELK, SonarQube) need more; per-tool estimates are in the manifest and are rough.

## Privileges

DEvM runs as a normal user and never elevates itself. Only `wsl2` is flagged as requiring an elevated PowerShell; Docker Desktop shows its own UAC prompt.
