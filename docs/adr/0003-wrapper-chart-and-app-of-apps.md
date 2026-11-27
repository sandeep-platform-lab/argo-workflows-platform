# ADR-0003: Wrapper Helm chart around upstream + Argo CD app-of-apps with ApplicationSet for tenants

- Status: Accepted · Date: 2026-11-27

## Context
We need enterprise additions (ExternalSecrets, SSO personas, CWFT library, NetworkPolicies, alerts) next
to the upstream chart, environment overlays, and self-service tenant onboarding — all deployed by Argo CD.

## Decision
- `platform/argo-workflows` is a wrapper chart with the upstream `argo-workflows` chart as a pinned dependency.
- `argocd/` is a small Helm chart (app-of-apps) rendering AppProjects, Applications and an ApplicationSet;
  one root Application per cluster in `bootstrap/`.
- Tenants: git-files ApplicationSet over `tenants/<env>/*/values.yaml` → `charts/argo-tenant` via
  multi-source (`$values` ref). The tenant chart also creates the tenant's AppProject and workloads Application.

## Consequences
- ✅ `helm template` reproduces exactly what Argo CD applies → testable in CI.
- ✅ Onboarding = one file; offboarding = delete it (with namespace protection).
- ✅ Environment promotion via branches (`main` → dev, `release/prod` → prod).
- ⚠️ Wrapper must track upstream values changes on upgrades.
- ⚠️ ApplicationSet template uses Go templating escaped inside Helm — keep the escaping pattern
  `{{ printf "{{ .path.basename }}" }}`.
