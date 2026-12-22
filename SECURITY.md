# Security Policy

## Reporting a vulnerability

Please do **not** open a public issue for security problems. Report privately
through GitHub's "Report a vulnerability" feature on this repository (Security
tab). Include steps to reproduce and the affected version.

## Design principles

- Official vendor installation sources only
- No execution of unverified downloaded scripts
- File hash verification where vendors publish hashes
- No secrets (API keys, passwords, tokens) in logs or reports
- Minimal administrator privilege; elevation only when a task requires it
- Existing configuration and PATH are never modified silently
- All commands are built from validated manifest data, never from raw user input

These are design goals. Each one is documented as implemented only after it
has been implemented and tested.
