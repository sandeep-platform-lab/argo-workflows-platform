# Responsibilities — Platform vs Project (Tenant)

The shared Argo Workflows service follows a **shared-responsibility model**: the platform team
runs the *service* and its guard-rails; each project owns *what it runs* inside its namespace.

**R** = Responsible (does the work) · **A** = Accountable (signs off) · **C** = Consulted · **I** = Informed

## RACI matrix

| # | Activity | Platform | Project |
|---|---|---|---|
| **Service** ||||
| 1 | Install, configure, upgrade Argo Workflows (controller, server, CRDs) | **R/A** | I |
| 2 | High availability, capacity of controller/server, archive DB | **R/A** | I |
| 3 | Platform `ClusterWorkflowTemplates` library | **R/A** | C (request features) |
| 4 | Monitoring/alerting of the service (controller health, queues, API errors) | **R/A** | I |
| 5 | Platform incident response (UI down, controller stuck) | **R/A** | I |
| 6 | Upgrade communication & deprecation notices (e.g. v4 `schedule`→`schedules`) | **R/A** | I (must act) |
| **Identity & access** ||||
| 7 | Entra ID app registration, SSO configuration | **R/A** | — |
| 8 | Create tenant Entra security groups | R (via IaC/IAM process) | **A** (owns membership) |
| 9 | Manage group membership (who is admin/dev/viewer) | — | **R/A** |
| 10 | SSO RBAC mapping (ServiceAccounts, Roles) | **R/A** (chart) | C (persona choice) |
| 11 | Workload identity (managed identity + federation) | R (IaC) | **A** (requests scope of access) |
| 12 | Rotate CI submitter tokens | C | **R/A** |
| **Tenancy & governance** ||||
| 13 | Tenant onboarding PR (`tenants/<env>/<tenant>/values.yaml`) | A (review/merge) | **R** (author) |
| 14 | Namespace, quotas, LimitRange, NetworkPolicies, PSA | **R/A** | C |
| 15 | Kyverno policies & controller defaults | **R/A** | I |
| 16 | Policy exception requests | A (approve) | **R** (justify) |
| 17 | Quota increase requests | A | **R** |
| 18 | Cost attribution (labels, chargeback reports) | **R** | **A** (pays) |
| **Workloads** ||||
| 19 | Container images for jobs (build, scan, sign, push to approved ACR) | C (provides ACR & scanning) | **R/A** |
| 20 | WorkflowTemplates, CronWorkflows, parameters, retries | — | **R/A** |
| 21 | Tenant workflows repo + Argo CD workloads app content | — | **R/A** |
| 22 | Job correctness, idempotency, data quality | — | **R/A** |
| 23 | Tenant Azure resources (storage container content, tenant Key Vault secrets) | C (provisions) | **R/A** |
| 24 | Job-level alerting (business failures, SLAs) | C (provides metrics & exit-notify template) | **R/A** |
| 25 | Workflow failure triage | C (if platform cause) | **R/A** |
| 26 | Data retention of artifacts/logs in tenant storage | C | **R/A** |
| **Lifecycle** ||||
| 27 | Promotion dev → prod of tenant scaffolding | A | **R** |
| 28 | Offboarding (namespace, groups, identities, storage deletion) | **R** | **A** (requests, confirms data retention) |

## Platform team commits to

- Service SLO: Argo Server availability 99.5 % (business hours) / controller leader present 99.9 % — <SLO_TO_CONFIRM>
- Upgrades: minor upgrade at least every 6 months; announced ≥ 2 weeks ahead with a dev soak.
- Paved road: a tenant can go from PR to first workflow in dev within 1 business day (once IaC prerequisites exist).
- No tenant can affect another tenant's workflows, secrets or data.

## Projects commit to

- Only run images from approved registries, built by their pipeline and scanned.
- Make jobs **idempotent** and safe to retry (pods can be evicted — node upgrades, spot nodes).
- Keep workflow definitions in Git (prod); UI is for operating runs, not editing definitions.
- Keep group membership current (leavers removed) and review access quarterly.
- Stay within quota; size requests realistically (quota is charged back).
- React to platform deprecation notices within the announced window.

## Escalation

| Symptom | First responder |
|---|---|
| UI/API unavailable, login fails for everyone, controller not progressing any tenant | Platform on-call (<PLATFORM_ONCALL_CHANNEL>) |
| One tenant's workflow fails, quota exceeded, policy denies something | Tenant team (check [governance.md](governance.md) first), then platform support channel |
| Suspected cross-tenant access | Platform on-call + Security, **P1** |
