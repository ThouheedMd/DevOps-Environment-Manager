# Publishing DEvM to GitHub

Run these on your computer from the project folder (not inside a nested copy).

## 1. Final local checks

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tests\Pester.Tests.ps1       # all tests must pass
.\tests\smoke-test.ps1         # all checks must pass (installs nothing)
.\main.ps1 -Command audit      # no failed security checks
```

Optional: `Install-Module PSScriptAnalyzer -Scope CurrentUser; Invoke-ScriptAnalyzer -Path . -Recurse -Severity Error`

Make sure no personal data is committed: `logs\`, `reports\`, `backups\` and `*.local.json` are git-ignored.

## 2. Create the repository

On GitHub: **New repository** > name `devops-environment-manager` > no README/license (the project has them) > Create.

```powershell
git init
git add .
git status                      # review the list
git commit -m "DEvM v1.0.0"
git branch -M main
git remote add origin https://github.com/<your-user>/devops-environment-manager.git
git push -u origin main
```

## 3. Tag and release

```powershell
git tag -a v1.0.0 -m "DEvM v1.0.0"
git push origin v1.0.0
```

On GitHub: **Releases > Draft a new release**, choose `v1.0.0`, paste the 1.0.0 section of CHANGELOG.md, and state the test status from the README honestly.

## 4. After publishing

- Open the **Actions** tab and confirm the workflow passes (it runs on Windows). Fix anything it reports.
- Add screenshots of the menu to the README.
- Enable **Private vulnerability reporting** (Settings > Security) so SECURITY.md works.
- Add topics: `powershell`, `devops`, `windows`, `wsl`, `winget`.
