# CI/CD

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Jenkins**: manual. CI server. Not automated: run it as a service or in a container.
- **Azure Pipelines**: service. Cloud CI/CD service (no local install).
- **GitLab CI**: service. Cloud CI/CD service built into GitLab.
- **GitHub Actions**: service. Cloud CI/CD service built into GitHub.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
