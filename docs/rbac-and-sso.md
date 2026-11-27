# RBAC & SSO

How people and machines authenticate to the shared Argo Workflows service and what they are
allowed to do. Background: [ADR-0002](adr/0002-sso-rbac-namespace-delegation.md).

## 1. Three identities, three mechanisms

| Who | Authenticates with | Authorised by |
|---|---|---|
| Humans (UI, `argo` CLI with SSO token) | Entra ID OIDC (`sso` auth mode) | rbac-rule on ServiceAccounts → Roles |
| Machines (tenant CI pipelines) | ServiceAccount bearer token (`client` auth mode) | `ci-submitter` Role |
| Workflow pods (accessing Azure) | Azure Workload Identity (federated SA token) | Azure RBAC on the tenant's managed identity |

Humans with `kubectl` access (optional, `kubectlAccess.enabled`) are authorised by the **same**
Roles, bound directly to their Entra group via AKS Entra ID integration.

## 2. Entra ID setup (platform, one-off per environment)

> Done via IaC or the identity team. Values feed `platform/argo-workflows/values*.yaml` and Key Vault.

1. **App registration** `argo-workflows-<env>`
   - Redirect URI (Web): `https://<ARGO_WORKFLOWS_HOSTNAME>/oauth2/callback`
   - Client secret → Key Vault secret `<KV_SECRET_ARGO_SSO_CLIENT_SECRET>`; client ID → `<KV_SECRET_ARGO_SSO_CLIENT_ID>`
   - Token configuration → **Add groups claim** → *Security groups*, emitted as **Group ID** in the ID token
   - Enterprise application → *Assignment required = Yes*; assign only `grp-awf-*` groups.
     This keeps users under the 200-group overage limit (beyond it Entra omits the `groups` claim).
2. **Platform groups**: `grp-awf-platform-admin`, `grp-awf-platform-support`.
3. Put the object IDs into `platform.ssoRbac.*` in `platform/argo-workflows/values.yaml`.

## 3. Tenant groups (per project)

Naming convention: `grp-awf-<tenant>-admin`, `grp-awf-<tenant>-dev`, `grp-awf-<tenant>-view`.
The project owns membership; the platform only references the **object IDs** in the tenant file.

## 4. How a request is authorised

The Argo Server runs with `SSO_DELEGATE_RBAC_TO_NAMESPACE=true`:

1. User logs in; the server keeps the user's `groups` claim.
2. For a request on namespace `awf-team-alpha` the server lists ServiceAccounts there that have a
   `workflows.argoproj.io/rbac-rule` annotation and evaluates each rule (an `expr` expression) against the claims.
3. Highest `workflows.argoproj.io/rbac-rule-precedence` among the matches wins. The server uses that SA's
   token (Secret named in `workflows.argoproj.io/service-account-token.name`) for the Kubernetes call.
4. If **no** SA in the tenant namespace matches, the server falls back to SAs in the `argo` namespace
   (platform personas, then `sso-default`).

Consequences we rely on:

- `argo/sso-default` (rule `true`) has **only** `get/list/watch` on `clusterworkflowtemplates` — so a user
  in no tenant group sees nothing in any namespace.
- Platform admins/support are not members of tenant groups; they reach tenant namespaces through the
  fallback and their **ClusterRoleBindings** (`argo-workflows-admin` / `argo-workflows-view` + pod/log read).

## 5. Personas and permissions

| Persona | Precedence | Argo resources | Pods / logs / events | Other |
|---|---|---|---|---|
| `sso-admin` | 20 | full CRUD on workflows, templates, cron, event bindings | read + delete pods | read CI token Secret |
| `sso-developer` | 10 | CRUD workflows; read templates; update/patch cronworkflows (suspend/resume) | read | — |
| `sso-viewer` | 5 | read | read | — |
| `ci-submitter` | n/a | create/get/list/watch workflows; read templates | read logs | — |
| `wf-executor` (pods) | n/a | create/patch `workflowtaskresults` (executor minimum) | — | Azure MI via workload identity |

Defined in [`charts/argo-tenant/templates/rbac-roles.yaml`](../charts/argo-tenant/templates/rbac-roles.yaml).
**No persona can read arbitrary Secrets, create Roles/RoleBindings or change quotas/NetworkPolicies.**

> Why can developers still create ad-hoc Workflows? To operate (resubmit, run with other parameters).
> In **prod** the controller sets `workflowRestrictions.templateReferencing: Strict`, so every Workflow
> must reference a WorkflowTemplate that came from Git.

## 6. CI pipelines (client auth mode)

1. Tenant admin retrieves the token once:
   `kubectl -n awf-<tenant> get secret ci-submitter.service-account-token -o jsonpath='{.data.token}' | base64 -d`
   (or the platform shares it via a secure channel when `kubectlAccess` is disabled).
2. Store it as `ARGO_TOKEN="Bearer <token>"` in the pipeline secret store.
3. Submit with [`examples/ci/submit-from-pipeline.sh`](../examples/ci/submit-from-pipeline.sh).
4. Rotate: delete the Secret; Argo CD recreates it with a new token; update the pipeline.

## 7. Workload identity for pods

Per tenant (IaC):

1. User-assigned managed identity `mi-awf-<tenant>-<env>`.
2. Federated credential: issuer = AKS OIDC issuer `<AKS_OIDC_ISSUER_URL>`, subject
   `system:serviceaccount:awf-<tenant>:wf-executor` (repeat for `kv-reader` and any `wf-*` extras).
3. Azure RBAC: `Storage Blob Data Contributor` on the tenant artifact container, `Key Vault Secrets User`
   on the tenant vault, plus whatever the jobs need.
4. Client ID → `workloadIdentity.clientId` in the tenant file.

The namespace label `platform.example.com/workload-identity=enabled` makes Kyverno add
`azure.workload.identity/use: "true"` to every Workflow's `podMetadata`, so tenants do not need to remember it.

## 8. Argo CD access for tenants

The tenant chart creates AppProject `awf-<tenant>` with two roles bound to the tenant's Entra groups:
`tenant-admin` (sync/manage the workloads app) and `tenant-read`. Tenants cannot see platform apps
or other tenants' apps. Argo CD itself must already have Entra SSO configured (shared Argo CD — out of scope).

## 9. Access reviews & audit

- Quarterly: project owners review `grp-awf-<tenant>-*` membership (Entra access reviews recommended).
- Argo Server logs (JSON) include the SSO subject and the SA used per request → Log Analytics.
- Kubernetes audit logs show the impersonated SA for every write.
