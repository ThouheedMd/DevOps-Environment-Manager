# Logging

Tools in this category (definitions live in `config/tools.json`, the single source of truth):

- **ELK Stack**: manual. Elasticsearch, Logstash, Kibana. Resource heavy.
- **Loki**: manual. Log aggregation.
- **Fluent Bit**: manual. Log processor and forwarder.

Install, verify and uninstall logic is shared engine code driven by the manifest; there are no per-category scripts. See `documentation/architecture.md`.
