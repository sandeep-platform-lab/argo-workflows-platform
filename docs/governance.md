# Governance

What the platform enforces, where it is enforced, and how to ask for an exception.
Rule of thumb: **if it matters, it is enforced by a machine, not by a wiki page.**

## 1. Guard-rails catalogue

| Area | Rule | Enforced by | Dev | Prod |
|---|---|---|---|---|
| Pod security | PSA `restricted` (non-root, no privilege escalation, drop ALL caps, seccomp) | Namespace labels | enforce | enforce |
| Pod security defaults | Controller injects compliant `securityContext` for main + executor containers | `mainContainer`, `executor`, `workflowDefaults` | ✓ | ✓ |
| Images | Only `<PLATFORM_ACR_LOGIN_SERVER>/` and `<TENANT_SHARED_ACR_LOGIN_SERVER>/` | Kyverno `awf-restrict-image-registries` | audit | enforce |
| Identity | Workflows may run only as `wf-executor` or `wf-*` SAs | Kyverno `awf-restrict-workflow-spec` | audit | enforce |
| Bypass | `podSpecPatch` forbidden | Kyverno | audit | enforce |
| Host access | `hostNetwork` in workflow spec forbidden (PSA blocks the rest) | Kyverno + PSA | audit | enforce |
| Run time | `activeDeadlineSeconds` ≤ 48 h dev / 24 h prod; default 24 h | Kyverno + `workflowDefaults` | ✓ | ✓ |
| Clean-up | TTL 1 day (success) / 3 days (completed), `podGC: OnPodCompletion` | `workflowDefaults` | ✓ | ✓ |
| Provenance of definitions | Workflows must reference a WorkflowTemplate | `workflowRestrictions.templateReferencing: Strict` | off | **on** |
| Capacity | ResourceQuota (CPU, memory, pods, workflows, cronworkflows, PVCs; no LoadBalancers/NodePorts) | Tenant chart | ✓ | ✓ |
| Capacity | Default/max container resources | LimitRange | ✓ | ✓ |
| Concurrency | Running workflows per namespace (`workflows.argoproj.io/parallelism-limit`), global `parallelism`, pod creation rate limit | Controller | 10 default | 20 default |
| Network | Default deny; allow same-ns, DNS, API server, platform private endpoints, declared tenant egress | NetworkPolicy | ✓ | ✓ |
| Ownership | Namespace must carry tenant, owner, cost-center labels | Kyverno `awf-require-tenant-namespace-labels` + chart schema | ✓ | ✓ |
| Quota ceilings | Tenant file cannot exceed platform max (64 CPU / 256 Gi / 500 pods / parallelism 50) | Chart `_validate.tpl` (fails render → CI + Argo CD) | ✓ | ✓ |
| GitOps scope | Tenant repo may deliver only WorkflowTemplate, CronWorkflow, WorkflowEventBinding, ConfigMap, ExternalSecret into its own namespace | Tenant AppProject | ✓ | ✓ |
| Repo allow-list | Tenant repo must be under an approved org prefix | Chart `_validate.tpl` | ✓ | ✓ |
| Change control | All changes via PR; CODEOWNERS = platform (+ tenant for its directory) | Git host branch protection | ✓ | ✓ |
| Secrets | No secrets in Git; Key Vault → ESO only | Review + AppProject (no `Secret` kind for tenants) | ✓ | ✓ |
| Archive | Workflow history kept 7 d dev / 90 d prod in Postgres | Controller persistence | ✓ | ✓ |

Dev runs Kyverno in **Audit** so tenants can iterate; violations appear in `PolicyReport`s:
`kubectl get policyreport -n awf-<tenant>`. Anything that fails in dev audit **will be blocked in prod**.

## 2. Standard tiers

| Tier | CPU req | Memory req | Pods | Parallel workflows | Support |
|---|---|---|---|---|---|
| standard | ≤ 8 | ≤ 32 Gi | ≤ 100 | 10 | business hours |
| critical | ≤ 32 | ≤ 128 Gi | ≤ 300 | 30 | on-call routing via `tier` label |

Requests beyond the tier need a capacity request (template: <CAPACITY_REQUEST_LINK>).

## 3. Cost attribution

- Namespace labels `platform.example.com/tenant` and `platform.example.com/cost-center`.
- Enable AKS cost analysis (namespace-level) or OpenCost; chargeback = namespace share of node cost.
  Quota (not usage) is the basis for reserved capacity if the cluster is right-sized per quota.

## 4. Exception process

1. Open a PR changing the tenant file **and** a short exception record in the PR description:
   what, why, duration, compensating control, risk owner (project) and approver (platform + security).
2. Exceptions are implemented with **scoped** mechanisms only, for example:
   - `podSecurity.level: baseline` for one tenant (never `privileged`).
   - Kyverno `PolicyException` limited to a namespace + resource name (add under `platform/policies/templates/exceptions/`).
3. Every exception has an expiry date; the platform reviews them monthly.

Never granted on the shared cluster: privileged pods, host paths, host network, cluster-scoped
RBAC for tenants, access to other tenants' namespaces.

## 5. Upgrade & deprecation policy

- Upstream chart is pinned (`platform/argo-workflows/Chart.yaml`); see [operations.md](operations.md#upgrades).
- Breaking changes are announced to all tenant owners (from the `platform.example.com/owner` annotations)
  with at least two weeks' notice and a dev soak period.
- Known v4 changes affecting tenants: `CronWorkflow.spec.schedule` → `schedules` (list);
  singular `mutex`/`semaphore` → `mutexes`/`semaphores`; `podPriority` removed; output parameter
  expressions that evaluate to `nil` now fail unless `valueFrom.default` is set.
