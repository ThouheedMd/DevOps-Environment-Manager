# Linux Environment

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Ubuntu (WSL)**: automated. Ubuntu distribution running in WSL2.
- **Bash**: manual. Bash shell, included with Ubuntu.
- **OpenSSH client (WSL)**: automated. SSH client inside Ubuntu.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
