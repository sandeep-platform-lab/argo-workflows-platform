# Shared Argo Workflows Platform (AKS)

Argo Workflows offered as a **multi-tenant platform service** on the shared AKS cluster. Projects migrate
on-prem batch jobs (cron, Control-M, scripts on VMs) into **their own namespace** and submit workflows through
one SSO-protected UI/API. Everything is delivered by **Argo CD** from this repository.

```
 Entra ID SSO ──► Argo Server (HA) ──► awf-team-alpha  awf-team-beta  awf-...   (one namespace per project)
                  Workflow Controller ─┘   quotas · RBAC · NetworkPolicy · PSA · Kyverno · workload identity
 Git (this repo) ──► Argo CD ──► platform + tenant scaffolding      Git (tenant repos) ──► tenant workflows
```

| Version | |
|---|---|
| Argo Workflows | v4.1.7 (upstream chart `argo-workflows` 2.0.19) |
| Requires | Argo CD ≥ 2.10, Kyverno ≥ 1.13, External Secrets ≥ 0.17, Azure Workload Identity |

## Documentation

| Doc | For |
|---|---|
| [Architecture](docs/architecture.md) | Design, diagrams, components |
| [Responsibilities (RACI)](docs/responsibilities.md) | What the platform does vs what projects do |
| [RBAC & SSO](docs/rbac-and-sso.md) | Entra ID setup, personas, CI tokens, workload identity |
| [Governance](docs/governance.md) | Guard-rails, tiers, cost, exceptions, deprecations |
| [Tenant onboarding](docs/tenant-onboarding.md) | Step-by-step for projects + migration recipe |
| [Operations](docs/operations.md) | Bootstrap, upgrades, alerts, DR, offboarding |
| [Placeholders](docs/placeholders.md) | Every value to fill for a real cluster |
| [Lab environment](docs/lab.md) | Full replica on a local k3d cluster with real Entra ID SSO |
| [ADRs](docs/adr/) | Key decisions and their trade-offs |

## Repository layout

```
bootstrap/                     root Application per cluster (the only manual kubectl apply)
argocd/                        app-of-apps Helm chart: AppProjects, Applications, tenant ApplicationSet
platform/argo-workflows/       wrapper chart around upstream argo-workflows (SSO, HA, archive, defaults,
                               platform ClusterWorkflowTemplates, ExternalSecrets, NetworkPolicy, alerts)
platform/policies/             Kyverno guard-rails (+ tests/)
charts/argo-tenant/            tenant scaffolding chart (namespace, quota, RBAC, identity, artifacts, Argo CD project)
tenants/<env>/<tenant>/        one values file per tenant per environment  ← onboarding happens here
tenants/_template/             copy this to onboard
examples/tenant-repo/          what a project's own workflow repo looks like
examples/ci/                   submitting workflows from CI pipelines
lab/                           LAB ONLY stand-ins: secret store, Postgres, Azurite (see docs/lab.md)
scripts/                       validate.sh, list-placeholders.sh, lab/ (entra-setup, seed-secrets, smoke-test)
```

## Environments

| Env | Cluster | Branch | Values |
|---|---|---|---|
| lab | local k3d `k3d-lab` (existing Argo CD) | `main` | `values-lab.yaml`, `tenants/lab/` |
| dev | AKS dev (placeholder) | `main` | `values-dev.yaml`, `tenants/dev/` |
| prod | AKS prod (placeholder) | `release/prod` | `values-prod.yaml`, `tenants/prod/` |

## Quick start

```bash
scripts/validate.sh                 # lint + render all charts, envs and tenants (+ kubeconform / kyverno if installed)
scripts/list-placeholders.sh        # what still needs real values
kubectl apply -f bootstrap/argo-workflows-dev.yaml   # once per cluster, by a platform admin
```

Onboard a project: see [docs/tenant-onboarding.md](docs/tenant-onboarding.md) — in short,
`cp -r tenants/_template tenants/dev/<name>`, fill it, open a PR.
