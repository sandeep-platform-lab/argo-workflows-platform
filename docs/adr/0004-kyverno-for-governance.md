# ADR-0004: Kyverno + Pod Security Admission + controller defaults for governance

- Status: Accepted · Date: 2026-11-27

## Context
Governance must cover pods *and* Argo custom resources (e.g. forbid `podSpecPatch`, restrict
`serviceAccountName`). PSA alone covers only pods; Gatekeeper and Kyverno both cover CRs. Kyverno is
already a shared operator on the cluster.

## Decision
Three layers:
1. **Controller defaults** make the compliant path automatic (securityContext, TTL, podGC, deadlines, SA).
2. **PSA `restricted`** on every tenant namespace (baseline only by exception).
3. **Kyverno ClusterPolicies** (`platform/policies`) for registries, Argo spec restrictions, namespace labels,
   and a mutation adding the workload-identity pod label. Audit in dev, Enforce in prod.

## Consequences
- ✅ Defence in depth; tenants see violations early in dev via PolicyReports.
- ⚠️ Requires Kyverno ≥ 1.13 (rule-level `failureAction`).
- ⚠️ Policies depend on Argo CRD field paths — re-run policy tests on every Argo upgrade.
