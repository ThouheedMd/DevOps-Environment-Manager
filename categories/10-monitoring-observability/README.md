# Monitoring and Observability

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **Prometheus**: manual. Metrics and alerting.
- **Grafana**: manual. Dashboards and visualization.
- **OpenTelemetry Collector**: manual. Telemetry collection pipeline.
- **Zabbix**: manual. Infrastructure monitoring.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
