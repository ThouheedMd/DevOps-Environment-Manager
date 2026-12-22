# System Prerequisites

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **PowerShell 7**: automated. Modern cross-platform PowerShell (pwsh).
- **WinGet**: manual. Windows Package Manager (part of Microsoft 'App Installer').
- **WSL2**: automated. Windows Subsystem for Linux (enables Linux tools). May require a reboot.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
