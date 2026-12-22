# Configuration Management

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Ansible (WSL)**: automated. Configuration management, installed in Ubuntu via apt.
- **Puppet**: manual. Configuration management.
- **Chef**: manual. Configuration management.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
