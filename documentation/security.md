# Security

See also the policy in [SECURITY.md](../SECURITY.md).

## What is implemented

| Rule | How |
|---|---|
| No unsafe command execution | Commands run as argument arrays via `Invoke-DEvMCommand`; names and package ids must match strict regexes; no `Invoke-Expression`; no shell strings |
| Official sources only | Only WinGet (`--source winget`), apt, pip and `wsl --install` are allowed managers; the manifest validator rejects anything else |
| No unverified scripts | No `curl | bash` or downloaded-script execution anywhere |
| Integrity | WinGet verifies installer hashes itself; `Test-DEvMFileHash` and `Test-DEvMTrustedUrl` exist (unit tested) for any future direct download |
| No secrets in logs | `Protect-DEvMSecret` redacts passwords, tokens, bearer headers, GitHub/AWS keys and URL credentials in logs and reports (best effort) |
| Protect existing config | Report and backup files never overwrite; existing installs are never replaced |
| Least privilege | Never self-elevates; blocks admin-only actions with instructions |
| PATH | Only the *current process* PATH is refreshed for verification; persistent PATH is never modified |
| Backups | Exclude SSH keys, kube config, cloud credentials; only `~/.gitconfig` and `~/.ssh/config` on request |

## Limits

- Redaction is pattern based; do not put secrets in tool names or messages.
- winget accept-agreements flags are passed after you confirm the plan.
- `winget upgrade` text parsing for update checks is a heuristic.
- None of this has been security-audited. Review the code before use in sensitive environments.
