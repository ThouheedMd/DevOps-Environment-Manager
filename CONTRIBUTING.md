# Contributing

Thanks for your interest in DEvM.

## Ground rules

1. Reliability, safety and verification matter more than the number of tools.
2. Only implement operations that are supported and tested. Do not simulate features.
3. Keep modules independent; installation logic is driven by JSON manifests.
4. Never log secrets. Never overwrite user configuration without permission.
5. Every install module needs a verification step and dry-run support.

## Workflow

1. Open an issue describing the change.
2. Fork and create a branch (`feature/<name>` or `fix/<name>`).
3. Add or update Pester tests and documentation.
4. Run the test suite locally (`Invoke-Pester ./tests`).
5. Open a pull request describing what was tested and on which Windows version.

## Style

- PowerShell 7 first; keep PowerShell 5.1 compatibility where practical.
- Use approved verbs, `[CmdletBinding()]`, and `try/catch` with meaningful errors.
- Prefer clear, beginner-readable code with comments explaining why.
