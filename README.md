# DevOps Environment Manager (DEvM)

**INSTALL • CONFIGURE • VERIFY • MANAGE**

An interactive, modular, configuration-driven tool that helps you check, install, verify and maintain a DevOps environment on Windows 10/11 (with Ubuntu through WSL2). Everything is selective: nothing is installed unless you choose it, review the plan and confirm.

> **Status: v1.0.0.** Checked by static analysis, an independent code review, 100+ Pester tests and an end-to-end smoke test (see [Test status](#test-status)). Verification, dry-run, install (GitHub CLI) and the menus were confirmed on a real Windows 11 + PowerShell 7 machine. Features not marked as tested in [documentation/tools-checklist.md](documentation/tools-checklist.md) are implemented but not yet confirmed on real hardware: please run the tests and report problems.

## Features

| Area | What it does |
|---|---|
| Grouped menu | Status header (platform, PowerShell, WSL, counts, environment health) and nine groups plus a complete audit |
| System check | Windows version/build, PowerShell, architecture, admin, RAM, disk, WSL, Ubuntu, network |
| Tool detection and verification | Runs each tool's verify command (a folder on disk never counts), reads the version, optional health check (e.g. `docker info`) |
| Install / update / uninstall | WinGet, pip (`--user`), apt (inside WSL), `wsl --install`; verified after every install; existing installs are never replaced |
| Safe removal | Uninstall and update only touch tools installed through DEvM's package (others are reported as `NotManaged`); confirmation required; no data purge |
| Undo last installation run | Uninstalls what the last real install run installed, newest first (an uninstall, not a system rollback) |
| Dry run | Default. Shows exact commands, runs nothing |
| Environment Doctor | Finds problems (broken WinGet, stopped Docker, missing dependencies, stale PATH) and suggests fixes; changes nothing |
| Readiness score | 0-100 per environment, per category and per profile |
| Security audit | Privileges, execution policy, install sources, PATH risks, secrets in logs/reports, .gitignore rules, plain-text Git credentials |
| Tool Explorer | Browse categories, search, tool information (dependencies, dependents, requirements, detection) |
| Profiles | 7 built-in plus your own custom profiles (`config/profiles.local.json`, git-ignored); export and import, never overwriting |
| Backup and restore | Backups of DEvM config (+ optional `.gitconfig`, ssh config; never keys); restore shows a plan, skips differing files unless you agree, keeps a `.before-restore` copy |
| History and reports | Real operations are recorded in `logs/history.jsonl` (secrets redacted); JSON + Markdown reports are optional |
| Settings | Allowlisted settings can be changed in the menu; the previous file is kept |

## What is NOT implemented (honest list)

- **Offline installation**: not implemented.
- **Editing PATH / environment variables**: not implemented; DEvM only reports PATH.
- **Automated install for 22 of 47 tools** (Jenkins, Prometheus, Grafana, ELK, SonarQube, Maven, Chef, ...): these are *manual* or *cloud service* entries. DEvM detects them and links the official instructions.
- **Update detection** works for WinGet tools only (best effort).
- **System rollback**: "Undo last installation run" only uninstalls; it cannot restore settings, data or earlier versions.
- **Download hash verification**: `Test-DEvMFileHash` exists and is tested, but DEvM installs only through package managers (WinGet verifies installer hashes itself) and never downloads files directly.
- **Plugins**: planned for a later version.

## Quick start

```powershell
# 1. Get Pester 5 and run the tests (recommended first step)
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
.\tests\Pester.Tests.ps1

# 1b. Run the end-to-end smoke test (safe: installs nothing; prints PASS/FAIL per feature)
.\tests\smoke-test.ps1

# 2. Start the interactive menu
.\main.ps1

# 3. Or use commands
.\main.ps1 -Command check                         # system compatibility
.\main.ps1 -Command plan -Tool minikube           # plan with dependencies
.\main.ps1 -Command install -Tool git,vscode      # dry run (default)
.\main.ps1 -Command install -Tool git,vscode -Execute   # really install (asks you to type 'yes')
.\main.ps1 -Command verify                        # verify everything
.\main.ps1 -Command inventory                     # write a report to reports\
.\main.ps1 -Command doctor                        # Environment Doctor
.\main.ps1 -Command readiness                     # readiness score
.\main.ps1 -Command audit -SaveReport             # complete audit + report
.\main.ps1 -Command search -Query docker          # find tools
.\main.ps1 -Command info -Tool terraform          # tool details
.\main.ps1 -Command update -Tool git              # dry run; add -Execute to update
.\main.ps1 -Command uninstall -Tool github-cli    # dry run; add -Execute to remove
.\main.ps1 -Command undo                          # dry run of "undo last installation run"
.\main.ps1 -Command restore                       # list backups; -Path <name> to restore
.\main.ps1 -Command history | validate | settings | security | profiles
```

All commands: `menu check verify inventory plan install update uninstall undo tree path backup restore profiles search info doctor readiness audit security history validate settings`. Installs, updates, uninstalls and restores are dry runs unless you pass `-Execute`.

## Test status

- Automated: `tests\Pester.Tests.ps1` (unit + integration) and `tests\smoke-test.ps1` (end to end, installs nothing).
- Confirmed on a real Windows 11 / PowerShell 7.7 machine: configuration loading, system check, detection and verification of 14 tools, plans, dry-run install, real install + re-run of GitHub CLI, backup, reports, menus.
- Not yet confirmed on real hardware: real uninstall and update, pip and apt operations, WSL installation, Windows PowerShell 5.1, the CI workflow. See the checklist.

If scripts are blocked: `Set-ExecutionPolicy -Scope Process Bypass` (affects only the current window).

## Project facts

| Item | Value |
|---|---|
| Version | 1.0.0 (target) |
| License | MIT, Copyright (c) 2026 Mohammed Thouheed |
| Platform | Windows 10/11, Ubuntu through WSL2 |
| Language | PowerShell 7 primary (5.1 where practical), Bash secondary |
| Config | JSON (`config/`) |
| Package managers | WinGet, apt, pip, wsl |
| Tests / CI | Pester 5, GitHub Actions |

## Repository layout

```
main.ps1                 launcher
config/                  tools.json, profiles.json, settings.json
scripts/                 menus and flows; scripts/common = shared engine modules
linux/                   Bash helpers for Ubuntu on WSL2
categories/              per-category docs (manifest is in config/tools.json)
tests/                   unit/, integration/, Pester.Tests.ps1 runner
documentation/           architecture, requirements, checklist, security, ...
logs/  reports/          runtime output (git-ignored)
```

## Documentation

[Architecture](documentation/architecture.md) · [Installation guide](documentation/installation-guide.md) · [System requirements](documentation/system-requirements.md) · [Tools checklist](documentation/tools-checklist.md) · [Dependencies](documentation/dependencies.md) · [Security](documentation/security.md) · [Troubleshooting](documentation/troubleshooting.md)

## Safety principles

No install without a plan and confirmation; no silent PATH changes (DEvM never changes persistent PATH); no replacing existing versions; no unverified scripts (`curl | bash` style is never used); no secrets in logs; DEvM never elevates itself. See [SECURITY.md](SECURITY.md).

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md). MIT licensed, see [LICENSE](LICENSE).
# DevOps-Environment-Manager
