# Operations runbook (platform team)

## 1. First-time bootstrap (per cluster)

Prerequisites on the shared cluster (normally already present as shared operators):
Argo CD (with Entra SSO), Kyverno ≥ 1.13, External Secrets Operator ≥ 0.17 (`external-secrets.io/v1`)
with a `ClusterSecretStore` to the platform Key Vault, ingress controller, cert-manager, Prometheus Operator,
Azure Workload Identity (AKS OIDC issuer + webhook).

Azure prerequisites: Entra app registration + platform groups, PostgreSQL Flexible Server + database
`argo_workflows`, Key Vault secrets for SSO and DB, ACR with mirrored Argo images (see §5).

```bash
scripts/list-placeholders.sh            # fill every placeholder for the target env (see docs/placeholders.md)
scripts/validate.sh
kubectl apply -f bootstrap/argo-workflows-dev.yaml   # the only manual apply, ever
```

Argo CD then syncs in waves: `argo-workflows` (0) → `argo-workflows-policies` (1) → tenants (2).

Smoke test:

```bash
argo version --short
# Log in to the UI as a platform admin; check the archive tab is enabled.
kubectl -n argo get externalsecret          # SecretSynced=True
kubectl get clusterpolicy | grep awf-       # Ready
```

## 2. Upgrades

1. Read the upstream upgrade notes (https://argo-workflows.readthedocs.io/en/latest/upgrading/) and
   the chart changelog. Note anything that impacts tenants → announcement.
2. Bump `dependencies[0].version` and `appVersion` in `platform/argo-workflows/Chart.yaml`,
   run `helm dependency update platform/argo-workflows`, diff the rendered output:
   `helm template ... > new.yaml && diff <(old) new.yaml`.
3. Mirror the new images (§5).
4. Merge to `main` → dev syncs. Soak ≥ 1 week; watch alerts and tenant failure rates.
5. PR `main` → `release/prod` in the change window.

Rollback: revert the PR. CRDs are kept (`crds.keep: true`); the archive DB schema migrates forward only —
take a PITR restore point before prod upgrades.

## 3. Monitoring & alerts

Defined in `platform/argo-workflows/templates/prometheusrule.yaml`.

| Alert | Meaning | First steps |
|---|---|---|
| ArgoWorkflowsNoLeader {#no-leader} | No controller is leader → nothing progresses | `kubectl -n argo get pods,lease`; check controller logs; check API server health |
| ArgoWorkflowsQueueBacklog {#queue-backlog} | Controller can't keep up | Check `workflowWorkers`, API throttling, a tenant flooding submissions (`argo_workflows_total_count` by namespace) |
| ArgoWorkflowsControllerPanics {#panic} | Controller recovered from panic | Grab logs/stack, find the workflow, open upstream issue |
| ArgoWorkflowsCronSubmissionErrors {#cron-errors} | CronWorkflows fail to submit | Usually tenant spec or quota; route to tenant |
| ArgoWorkflowsK8sApiErrors {#k8s-api} | 5xx from API server | AKS control plane health, `resourceRateLimit` |
| ArgoWorkflowsTenantFailureRate | A tenant fails a lot | Informational to tenant via namespace routing |

Dashboards: import the upstream Argo Workflows Grafana dashboard; add a per-namespace view
(`argo_workflows_total_count` by `namespace`, `phase`). Logs → Log Analytics (container insights).

## 4. Common operations

| Task | How |
|---|---|
| Raise a tenant's quota | PR on `tenants/<env>/<tenant>/values.yaml` (within platform max) |
| Change platform max quota | PR on `charts/argo-tenant/values.yaml` → `platformDefaults` |
| Emergency: stop a runaway tenant | `argo cron suspend -n awf-<t> --all` and `argo stop -n awf-<t> --all`, then lower `parallelismLimit` (e.g. 1) via an expedited PR — manual label edits are reverted by Argo CD self-heal |
| Emergency: suspend all crons of a tenant | `argo cron suspend -n awf-<t> --all` (tenant devs can do this too) |
| Rotate SSO client secret | Rotate in Entra → update Key Vault → ESO refreshes (≤ 1 h) → `kubectl -n argo rollout restart deploy/argo-workflows-server` |
| Rotate DB password | Update Key Vault → ESO → restart controller |
| Add a platform CWFT | Add file in `platform/argo-workflows/files/cluster-workflow-templates/`, document it in the README |
| Policy exception | See [governance.md §4](governance.md#4-exception-process) |

## 5. Image mirroring

All images must come from `<PLATFORM_ACR_LOGIN_SERVER>` (registry policy). Per upgrade:

```bash
V=v4.1.7
for img in workflow-controller argocli argoexec argo-workflows-crdinstaller; do
  az acr import --name <PLATFORM_ACR_NAME> --source quay.io/argoproj/$img:$V --image argoproj/$img:$V
done
```

## 6. Backup & DR

| What | How | RPO / RTO |
|---|---|---|
| Configuration (platform + tenants) | Git | 0 / minutes (re-sync) |
| Workflow archive | Azure PostgreSQL PITR + geo-redundant backup | <RPO> / <RTO> |
| Live workflow state | etcd (AKS managed). Running workflows on a lost cluster are **not** recovered — tenants resubmit (jobs must be idempotent) | n/a |
| Artifacts / logs | Tenant storage account (ZRS/GRS per tenant choice) | tenant-owned |

Cluster rebuild: provision AKS → install shared operators → `kubectl apply -f bootstrap/...` → re-create
federated credentials if the OIDC issuer URL changed (IaC).

## 7. Tenant offboarding {#tenant-offboarding}

1. Tenant confirms in the ticket that data in storage/Key Vault can be deleted or has been exported.
2. PR removes `tenants/<env>/<tenant>/` and the CODEOWNERS line. Argo CD prunes the tenant app
   (dev automatically; prod: sync with prune manually). The ApplicationSet uses
   `preserveResourcesOnDeletion`, and the namespace has `Delete=false`, so the namespace stays.
3. `argo cron suspend -n awf-<t> --all`, wait for running workflows, then `kubectl delete ns awf-<t>`.
4. IaC: remove MI + federated credentials, storage, Key Vault, Entra groups.
