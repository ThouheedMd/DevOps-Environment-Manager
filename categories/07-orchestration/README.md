# Orchestration

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Kubernetes (local cluster)**: manual. A reachable cluster (Docker Desktop's built-in one or Minikube).
- **kubectl**: automated. Kubernetes command-line client.
- **Minikube**: automated. Local single-node Kubernetes.
- **Helm**: automated. Kubernetes package manager.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
