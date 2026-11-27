# Tenant onboarding guide (for projects)

From "we have on-prem jobs" to "they run on the shared Argo Workflows service".
Expected lead time: **1–3 business days**, mostly the identity/IaC prerequisites.

```mermaid
flowchart LR
  A["1 · Request<br/>(ticket)"] --> B["2 · Prerequisites<br/>groups, MI, storage, KV<br/>(IaC PR)"]
  B --> C["3 · Onboarding PR<br/>tenants/dev/&lt;t&gt;/values.yaml"]
  C --> D["4 · Review + merge<br/>platform + tenant"]
  D --> E["5 · Argo CD sync<br/>namespace ready"]
  E --> F["6 · Tenant repo<br/>templates + crons"]
  F --> G["7 · Soak in dev ≥ 1 week"]
  G --> H["8 · Prod PR<br/>tenants/prod/&lt;t&gt;/"]
```

## 1. Request

Open a request (<ONBOARDING_REQUEST_LINK>) with: project name (becomes `awf-<name>`), owner, cost center,
support contact, expected workload (number of jobs, peak concurrency, CPU/memory per job), data the jobs
touch (on-prem DBs, APIs, storage), and whether you need a Key Vault.

## 2. Prerequisites (provisioned by IaC — platform runs it, you review)

| Item | Name convention | Feeds |
|---|---|---|
| Entra groups | `grp-awf-<tenant>-admin` / `-dev` / `-view` | `sso.*Groups` (object IDs) |
| Managed identity | `mi-awf-<tenant>-<env>` + federated credential for `awf-<tenant>/wf-executor` (and `kv-reader`) | `workloadIdentity.clientId` |
| Storage | account `<TENANT_STORAGE_ACCOUNT_NAME>`, container `argo-artifacts`, MI = Blob Data Contributor | `artifactRepository.*` |
| Key Vault (optional) | `kv-awf-<tenant>-<env>`, MI = Secrets User | `secretStore.vaultUrl` |
| Network | firewall / NSG rules to on-prem systems | `networkPolicy.egress` |
| Images | repository in approved ACR, pipeline push rights | your image references |

## 3. Onboarding PR

```bash
cp -r tenants/_template tenants/dev/<tenant>
$EDITOR tenants/dev/<tenant>/values.yaml   # fill every <PLACEHOLDER>
scripts/validate.sh                        # must pass
```

Also add your CODEOWNERS line: `/tenants/*/<tenant>/  @<ORG>/<PLATFORM_TEAM> @<ORG>/<tenant>-admins`.

Validation fails fast if: the name is invalid, owner/cost-center/admin group missing, quota above the
platform maximum, workload identity enabled without a client ID, or the repo URL is outside the allowed org.

## 4–5. Merge and sync

After merge, the `argo-workflows-tenants` ApplicationSet creates `awf-tenant-<tenant>`, which creates:
namespace, quota, LimitRange, NetworkPolicies, SSO personas, `wf-executor`, `ci-submitter`, artifact repository,
optional SecretStore, and your Argo CD project + `awf-<tenant>-workloads` Application.

Verify:

```bash
# UI: https://<ARGO_WORKFLOWS_HOSTNAME>/workflows/awf-<tenant>  (log in with SSO)
argo list -n awf-<tenant>
kubectl -n awf-<tenant> get resourcequota,limitrange,networkpolicy,sa   # if kubectlAccess is enabled
```

## 6. Your workflow repository

Use [`examples/tenant-repo`](../examples/tenant-repo) as the starting point. Migration recipe per on-prem job:

| On-prem | Argo Workflows |
|---|---|
| crontab / Control-M schedule | `CronWorkflow.spec.schedules` + `timezone` + `concurrencyPolicy: Forbid` |
| shell script on a VM | container image with the script → `WorkflowTemplate` (or `platform-container-job`) |
| job chain / dependencies | `dag` with `depends` |
| retry on failure | `retryStrategy` (make the step idempotent!) |
| credentials file on the VM | Key Vault secret → `ExternalSecret` → env var / volume |
| output files on a share | output artifacts → tenant Blob container (automatic) |
| email on failure | `onExit` + `platform-exit-notify` |

Checklist for each template:

- [ ] Image from the approved ACR, pinned tag (no `latest`)
- [ ] Image runs as non-root (PSA `restricted`)
- [ ] `resources.requests` set realistically; memory limit = request
- [ ] Explicit `activeDeadlineSeconds` (≤ platform max)
- [ ] Step is idempotent and safe to retry
- [ ] No `serviceAccountName` (default `wf-executor`) or a provisioned `wf-*` SA
- [ ] Secrets only via `ExternalSecret`

## 7–8. Prod

Run in dev for at least a week (check `kubectl get policyreport -n awf-<tenant>` is clean — prod enforces what
dev only audits). Then copy the file to `tenants/prod/<tenant>/values.yaml` with prod identities/storage and
open a PR; the platform merges it to `release/prod` per the change calendar.

## Offboarding

Delete `tenants/<env>/<tenant>/` via PR. The namespace is protected (`Delete=false`); the platform deletes it
after you confirm data retention, then removes identities, groups and storage via IaC. See
[operations.md](operations.md#tenant-offboarding).

## FAQ

- **My pod is rejected with "violates PodSecurity restricted".** Your image probably runs as root. Build it
  with a non-root `USER`, or set `securityContext.runAsUser` in the template.
- **"exceeded quota".** Lower requests or reduce parallelism (`parallelism` in the workflow), or request more quota.
- **Workflow stays Pending.** You hit the namespace parallelism limit — check `argo list -n awf-<tenant> --running`.
- **Can I use Helm/Kustomize in my repo?** Yes — the workloads Application is a plain Argo CD source; it may
  point to a Helm chart or Kustomize directory, as long as it only renders allowed kinds.
