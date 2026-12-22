# Changelog

All notable changes are documented here. Format based on Keep a Changelog; versioning follows Semantic Versioning.

## [1.0.0] - 2026-12-21

### Added
- Foundation: repository structure, MIT license, documentation.
- Core engine: logging with secret redaction, security validation, configuration reader and validation, dependency resolution, system and tool detection.
- Install engine for WinGet, pip, apt (WSL) and WSL with dry run, verification and plans.
- Grouped interactive menu with a status header, and a full command-line interface.
- Environment Doctor, readiness score, security audit, complete audit with optional report.
- Tool Explorer (search, tool information) and custom profiles (save, delete, export, import).
- Installation history and "Undo last installation run".
- Configuration backup and restore with conflict protection and safety copies.
- Allowlisted settings editor.
- 47 tool definitions (25 automated, 22 manual or cloud service) and 7 profiles.
- Pester unit and integration tests, end-to-end smoke test, GitHub Actions workflow, Bash helpers.

### Safety
- Uninstall and update only act on tools installed through DEvM's package (`NotManaged` otherwise).
- Reports are optional; restore and settings changes keep safety copies.

### Known limitations
- Offline installation and PATH editing are not implemented.
- Update detection is WinGet-only. Plugins are planned for a later version.
- See the README "Test status" section for what is confirmed on real hardware.
