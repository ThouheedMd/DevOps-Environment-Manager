# Installation Guide

## 1. Get the project

Download the ZIP or clone the repository, then open PowerShell in the folder. Prefer PowerShell 7 (`pwsh`).

## 2. Run the tests first

```powershell
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
.\tests\Pester.Tests.ps1
```

Fix or report any failure before installing anything with DEvM. If scripts are blocked, run `Set-ExecutionPolicy -Scope Process Bypass`.

## 3. Check your system

```powershell
.\main.ps1 -Command check
```

## 4. Choose tools

Interactive: `.\main.ps1`, then option 2 (categories) or 3 (profile), then 4 (review the plan).
Command line: `.\main.ps1 -Command plan -Tool kubectl,helm`

## 5. Dry run, then install

```powershell
.\main.ps1 -Command install -Tool git          # dry run, shows exact commands
.\main.ps1 -Command install -Tool git -Execute # asks you to type 'yes'
```

If a tool needs an elevated shell (WSL2) DEvM stops and tells you; reopen PowerShell as Administrator and retry. A reboot may be needed after WSL2 or Docker.

## 6. Verify and report

```powershell
.\main.ps1 -Command verify
.\main.ps1 -Command inventory     # report files in reports\
```

If a freshly installed tool is reported *Unverified*, open a new terminal (PATH refresh) and verify again.

## Linux side

Inside Ubuntu: `linux/setup-ubuntu.sh` (apt update) and `linux/install-linux-tools.sh` (allowlisted packages). Both ask for confirmation and support `--dry-run`.
