# Architecture

DEvM is configuration-driven: the engine contains no per-tool install procedures. Tool behavior is described in `config/tools.json` and executed by shared functions.

```
main.ps1  ->  scripts/main.ps1  (Start-DEvM, menu, command dispatcher)
                  |
                  +-- scripts/check-system.ps1     system check flow
                  +-- scripts/install-menu.ps1     selection, plan, install flow
                  +-- scripts/verify-all.ps1       verification + reports
                  +-- scripts/update-tools.ps1     update manager
                  +-- scripts/uninstall-tools.ps1  uninstall manager
                  |
                  v
          scripts/common/  (engine modules, dot-sourced in this order)
            logging  security  config  dependencies  detection
            installation  verification  reporting  management
                  |
                  v
          config/tools.json  profiles.json  settings.json
```

## Modules

| Module | Responsibility |
|---|---|
| logging | Timestamped log file, levels, `Protect-DEvMSecret` redaction |
| security | Strict identifier patterns, trusted-URL and file-hash checks, safe command runner (no `Invoke-Expression`, argument arrays only), admin check |
| config | Loads and validates settings, tools, profiles; manifest schema checks |
| dependencies | Dependency-first ordering, cycle detection, dependents, ASCII tree |
| detection | System info, WSL/Ubuntu, network, compatibility results, per-tool detection and version parsing |
| installation | Command building per package manager, install/update/uninstall engine, install plan, resource estimate |
| verification | Command, version and health checks |
| reporting | Inventory and operation reports (JSON + Markdown), redacted |
| management | Profiles, configuration backup, read-only PATH report |

Modules depend only on modules listed before them. Tests dot-source just what they need.

## Manifest (`config/tools.json`)

Each tool: `id`, `name`, `category`, `description`, `platforms`, `support` (`automated` | `manual` | `service`), `package` (`manager` plus `id`/`name`/`mode`/`distro`), `dependencies`, `verify` (`command`, `args`, `versionRegex`, `runIn`), optional `health`, `uninstall` (bool), `requirements` (`diskMB`, `ramMB`, `requiresAdmin`), `docs`, `manualNote`. Validation runs on every start and refuses to continue on any error.

## Install flow

1. Detect (read-only) and let the user select tools or a profile
2. Resolve dependencies into an ordered plan; mark each item Install / AlreadyInstalled / Manual
3. Show estimate; user chooses dry run or real run; real run needs the word `yes`
4. For each item: skip if a dependency was not satisfied, else pre-check the package exists (WinGet), run the validated command, refresh the *current process* PATH, verify
5. Write a timestamped report; failures show the exit code and a redacted output tail

## Design rules

Never replace an existing install; never elevate; never claim success without verification; unsupported means documented as unsupported.
