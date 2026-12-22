# Security and Code Quality

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Trivy**: automated. Vulnerability and misconfiguration scanner.
- **SonarQube**: manual. Code quality server.
- **Checkov**: automated. IaC static analysis (installed with pip --user).
- **OWASP ZAP**: manual. Web application security scanner.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
