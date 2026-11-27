# ADR-0001: One cluster-wide Argo Workflows installation shared by all tenants

- Status: Accepted · Date: 2026-11-27

## Context
Many projects need a batch/job engine. Options:
1. One Argo Workflows install per project (namespace-scoped controller + server each).
2. One cluster-wide controller + server, tenants isolated by namespace.
3. Managed vCluster/cluster per project.

## Decision
Option 2: a single, HA, cluster-wide installation in namespace `argo`, operated by the platform team.
Tenants get namespaces `awf-<tenant>`; isolation by RBAC, quotas, NetworkPolicy, PSA, Kyverno.

## Consequences
- ✅ One upgrade, one config, consistent security; low overhead per tenant (only namespaced objects).
- ✅ Single UI/API endpoint with SSO for everyone.
- ⚠️ Shared failure domain: a controller outage affects every tenant → HA, alerts, capacity limits
  (`parallelism`, `namespaceParallelism`, `resourceRateLimit`).
- ⚠️ Noisy neighbours → per-namespace parallelism label + ResourceQuota.
- ⚠️ All tenants on the same Argo version → upgrade policy with notice (governance.md §5).
- Revisit if a tenant needs a different version or a hard isolation boundary (then option 3 for that tenant,
  using `controller.instanceID` to keep controllers apart).
