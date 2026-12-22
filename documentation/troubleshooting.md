# Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| "running scripts is disabled" | `Set-ExecutionPolicy -Scope Process Bypass` in the current window |
| Pester errors like `Should -Not -Match` not found | Old Pester 3 is loaded. Install Pester 5 and restart PowerShell |
| "Configuration errors found" at start | A JSON file was edited incorrectly; the message names the tool and field. Restore from `backups\` or Git |
| Tool shows *Unverified* after install | PATH not refreshed or reboot pending. Open a new terminal, run `.\main.ps1 -Command verify` |
| `winget could not find package` | The package id in `config/tools.json` is wrong or the source is unavailable. Nothing was installed. Check with `winget search <name>` and fix the id |
| Python "not found" though installed | The Microsoft Store alias is hijacking `python`. Disable it in Settings > Apps > Advanced app settings > App execution aliases |
| Checkov installed but not detected | The pip user Scripts folder is not on PATH. Add it yourself (DEvM never edits PATH) |
| `Blocked: requires an elevated PowerShell` | Reopen PowerShell as Administrator for WSL2 |
| Docker "Unhealthy" | The daemon is not running. Start Docker Desktop, verify again |
| WSL output looks spaced out | wsl.exe emits UTF-16; DEvM strips null characters, report if you still see it |
| Network check warns | Corporate proxy or offline; package managers may still work |

Logs are in `logs\`, reports in `reports\`. Report bugs with the log file (secrets are redacted, but review it first).
