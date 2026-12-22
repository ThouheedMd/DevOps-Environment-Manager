# Containers

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Docker Desktop**: automated. Container runtime and tools. Shows a UAC prompt; a reboot or sign-out may be needed.
- **Docker Compose**: manual. Compose v2 (bundled with Docker Desktop).
- **Podman**: automated. Daemonless container engine.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
