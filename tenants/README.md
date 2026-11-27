# Tenants

One directory per tenant per environment: `tenants/<env>/<tenant>/values.yaml`.
The directory name **is** the tenant name and the namespace suffix (`awf-<tenant>`).

- Values are rendered with `charts/argo-tenant` (see its `values.yaml` for all keys and `values.schema.json` for rules).
- Do not set `global.*` or `platformDefaults.*` here — they are platform-owned.
- `team-alpha` and `team-beta` are examples; replace them.

Guide: [docs/tenant-onboarding.md](../docs/tenant-onboarding.md).
