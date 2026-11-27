# Architecture — Argo Workflows as a Shared Platform Service on AKS

> Status: **Design v1** · Owner: Platform Engineering · Last reviewed: 2026-11-27
> Target versions: Argo Workflows **v4.1.x** (upstream Helm chart `argo-workflows` **2.0.19**), Argo CD ≥ 2.10, Kyverno ≥ 1.13, External Secrets Operator ≥ 0.17 (`external-secrets.io/v1`)

## 1. Problem statement

Many projects run batch / scheduled jobs on-prem (cron, Control-M, Jenkins jobs, scripts on VMs).
They need to move those jobs to Kubernetes. Running one Argo Workflows install per project
wastes capacity, multiplies upgrade work, and creates inconsistent security posture.

**Goal:** a single, platform-operated Argo Workflows service on the shared AKS cluster, in which each
project ("tenant") gets an isolated namespace to run its workflows, with:

- **SSO** via Microsoft Entra ID for the UI and API, mapped to per-tenant permissions
- **RBAC** that prevents one tenant from seeing or touching another tenant's workflows, pods or secrets
- **Governance** (quotas, policies, defaults, image provenance, cost attribution) enforced by the platform, not by convention
- **Everything delivered by Argo CD** from Git — no `kubectl apply` or `helm install` by humans
- **Self-service onboarding** via a pull request containing one values file

## 2. Design principles

| Principle | What it means here |
|---|---|
| Namespace = tenant boundary | All isolation (RBAC, quota, network, policy, artifacts, identity) is anchored on the tenant namespace. |
| One controller, many namespaces | One cluster-wide workflow controller + Argo Server (HA), owned by the platform. See [ADR-0001](adr/0001-single-shared-controller.md). |
| Group-based access only | No per-user grants. Entra ID security groups → Argo SSO RBAC ServiceAccounts → namespaced Roles. See [ADR-0002](adr/0002-sso-rbac-namespace-delegation.md). |
| Secure by default, opt-out by exception | Pod Security `restricted`, default-deny network, approved registries, TTL/podGC defaults. Exceptions go through an ADR-style request. |
| Paved road, not a cage | Platform ships `ClusterWorkflowTemplates`, examples and a tenant chart so the easy path is also the compliant path. |
| GitOps all the way | Platform repo (this repo) is the source of truth for the platform *and* tenant scaffolding; tenant repos are the source of truth for their workflows. |

## 3. High-level architecture

```mermaid
flowchart LR
  subgraph Entra["Microsoft Entra ID"]
    APP["App registration<br/>argo-workflows-&lt;env&gt;"]
    GRP["Security groups<br/>grp-awf-&lt;tenant&gt;-admin/dev/view<br/>grp-awf-platform-admin"]
  end

  subgraph Git["Git"]
    PREPO["Platform repo (this repo)<br/>charts · policies · tenants/*"]
    TREPO1["team-alpha repo<br/>WorkflowTemplates · CronWorkflows"]
    TREPO2["team-beta repo"]
  end

  subgraph AKS["Shared AKS cluster"]
    direction TB
    subgraph argocd["ns: argocd (shared)"]
      ACD["Argo CD"]
    end
    subgraph argo["ns: argo (platform)"]
      SRV["Argo Server x2<br/>UI + API, SSO"]
      CTRL["Workflow Controller x2<br/>leader election"]
      CWFT["ClusterWorkflowTemplates<br/>(platform library)"]
    end
    subgraph shared["shared operators (pre-existing)"]
      KYV["Kyverno"]
      ESO["External Secrets"]
      ING["Ingress controller"]
      WI["Workload Identity webhook"]
      PROM["Prometheus / Grafana"]
    end
    subgraph ta["ns: awf-team-alpha"]
      TA_WF["Workflows / Pods"]
      TA_SA["SAs: sso-admin/dev/view<br/>wf-executor, ci-submitter"]
    end
    subgraph tb["ns: awf-team-beta"]
      TB_WF["Workflows / Pods"]
    end
  end

  subgraph Azure["Azure services"]
    KV["Key Vault<br/>(platform + per tenant)"]
    PG["PostgreSQL Flexible<br/>workflow archive"]
    BLOB["Storage accounts<br/>artifacts per tenant"]
    ACR["ACR<br/>approved images"]
  end

  Users(("Project users")) -->|HTTPS| ING --> SRV
  SRV -->|OIDC| APP
  PREPO --> ACD
  TREPO1 --> ACD
  TREPO2 --> ACD
  ACD -->|platform apps| argo
  ACD -->|tenant scaffolding| ta
  ACD -->|tenant scaffolding| tb
  ACD -->|tenant workflows| ta
  CTRL -->|creates pods| TA_WF
  CTRL -->|creates pods| TB_WF
  CTRL --> PG
  ESO --> KV
  TA_WF -->|workload identity| BLOB
  TA_WF -->|pull| ACR
  KYV -.->|admission| ta
  KYV -.->|admission| tb
  PROM -.->|scrape| CTRL
```

### Components and ownership

| Component | Namespace | Delivered by | Owner |
|---|---|---|---|
| Argo Workflows controller + server, CRDs | `argo` | `platform/argo-workflows` wrapper chart | Platform |
| Platform ClusterWorkflowTemplates | cluster | same chart | Platform |
| SSO + archive secrets (from Key Vault) | `argo` | same chart (ExternalSecret) | Platform |
| Governance policies | cluster | `platform/policies` chart (Kyverno) | Platform |
| Tenant namespace scaffolding | `awf-<tenant>` | `charts/argo-tenant` + `tenants/<env>/<tenant>/values.yaml` | Platform (chart) / Tenant (values PR) |
| Tenant Argo CD AppProject + Application | `argocd` | `charts/argo-tenant` | Platform |
| WorkflowTemplates, CronWorkflows, ConfigMaps | `awf-<tenant>` | tenant's own repo via its AppProject | Tenant |
| Azure resources (Entra groups, storage, KV, MI) | — | Terraform / landing zone (out of scope, placeholders) | Platform provisions, tenant requests |

## 4. Argo CD delivery model (app-of-apps)

```mermaid
flowchart TD
  ROOT["bootstrap/argo-workflows-&lt;env&gt;.yaml<br/>root Application (applied once)"]
  ROOT --> CH["argocd/ Helm chart<br/>values-&lt;env&gt;.yaml"]
  CH --> P1["AppProject<br/>platform-argo-workflows"]
  CH --> P2["AppProject<br/>argo-workflows-tenancy"]
  CH --> A1["Application: argo-workflows<br/>wave 0 · platform/argo-workflows"]
  CH --> A2["Application: argo-workflows-policies<br/>wave 1 · platform/policies"]
  CH --> AS["ApplicationSet: argo-workflows-tenants<br/>wave 2 · git files generator<br/>tenants/&lt;env&gt;/*/values.yaml"]
  AS --> T1["Application: awf-tenant-team-alpha<br/>charts/argo-tenant + values"]
  AS --> T2["Application: awf-tenant-team-beta"]
  T1 --> T1P["AppProject: awf-team-alpha<br/>(only its ns, only Argo kinds)"]
  T1 --> T1A["Application: awf-team-alpha-workloads<br/>→ tenant repo"]
```

- **Sync waves** guarantee CRDs/controller → policies → tenants.
- **Projects scope blast radius**: `platform-argo-workflows` may create cluster-scoped resources;
  `argo-workflows-tenancy` may create only `Namespace` cluster-wide plus namespaced scaffolding;
  each tenant AppProject may create only Argo Workflow kinds + ConfigMaps/ExternalSecrets **in its own namespace**.
- **Environments** = separate clusters (dev, prod). Each cluster has its own root Application and
  values file; tenant onboarding to prod is a separate PR from dev (promotion gate).

## 5. Identity, SSO and RBAC

```mermaid
sequenceDiagram
  autonumber
  actor U as User (member of grp-awf-team-alpha-dev)
  participant S as Argo Server
  participant E as Entra ID
  participant K as Kube API
  U->>S: GET /workflows/awf-team-alpha
  S->>E: OIDC auth code flow (scopes openid profile email)
  E-->>S: id_token with groups claim (object IDs)
  Note over S: SSO_DELEGATE_RBAC_TO_NAMESPACE=true
  S->>K: list SAs in awf-team-alpha with rbac-rule annotation
  Note over S: evaluate rules by precedence<br/>sso-admin (20) ✗ · sso-developer (10) ✓
  S->>K: impersonate SA token "sso-developer" → list workflows
  K-->>S: allowed by Role awf-developer
  S-->>U: workflows of team-alpha only
  Note over S,K: No match in tenant ns → fallback to SA in "argo" ns<br/>(sso-default: no namespaced rights)
```

| Persona | Entra group | SSO ServiceAccount | Permissions |
|---|---|---|---|
| Platform admin | `grp-awf-platform-admin` | `argo/sso-platform-admin` | `argo-workflows-admin` cluster-wide |
| Platform support | `grp-awf-platform-support` | `argo/sso-platform-support` | `argo-workflows-view` cluster-wide |
| Tenant admin | `grp-awf-<tenant>-admin` | `<ns>/sso-admin` | full Argo CRUD in own ns, read pods/logs, events |
| Tenant developer | `grp-awf-<tenant>-dev` | `<ns>/sso-developer` | submit/resubmit/stop/retry, CRUD workflows, read templates |
| Tenant viewer | `grp-awf-<tenant>-view` | `<ns>/sso-viewer` | read-only + logs |
| Tenant CI (machine) | — (SA token) | `<ns>/ci-submitter` | create workflows from templates only (`client` auth mode) |
| Everybody else | any | `argo/sso-default` | read ClusterWorkflowTemplates only |

**Workload identity** (what workflow *pods* can do in Azure) is separate from user identity:
each tenant gets a user-assigned managed identity federated to `<ns>/wf-executor`; pods use it to
reach their own storage container / Key Vault. No storage keys are stored in the cluster.

## 6. Tenant namespace anatomy

```mermaid
flowchart TB
  subgraph NS["Namespace awf-team-alpha<br/>labels: platform tenant, cost-center, PSA=restricted,<br/>workflows.argoproj.io/parallelism-limit"]
    direction TB
    Q["ResourceQuota + LimitRange"]
    NP["NetworkPolicies<br/>default-deny + DNS + kube-api + allowed egress"]
    SSO["SSO SAs + token Secrets<br/>sso-admin · sso-developer · sso-viewer"]
    R["Roles + RoleBindings<br/>awf-admin · awf-developer · awf-viewer · awf-executor"]
    EX["SA wf-executor<br/>azure.workload.identity/client-id"]
    CI["SA ci-submitter + token"]
    AR["ConfigMap artifact-repositories<br/>(Azure Blob, useSDKCreds)"]
    SS["SecretStore → tenant Key Vault (optional)"]
    WF["Tenant-owned: WorkflowTemplates, CronWorkflows, Workflows"]
  end
```

## 7. Governance controls (defence in depth)

| Layer | Control | Where |
|---|---|---|
| Admission (K8s) | Pod Security Admission `restricted` (enforce) | namespace labels (tenant chart) |
| Admission (Kyverno) | Approved image registries; allowed workflow SA names; no `podSpecPatch`; max `activeDeadlineSeconds`; required tenant namespace labels; inject workload-identity pod label | `platform/policies` |
| Controller | `workflowDefaults` (TTL, podGC, deadline, securityContext), `namespaceParallelism`, `resourceRateLimit`, executor & main container security contexts, optional `workflowRestrictions.templateReferencing` | `platform/argo-workflows/values*.yaml` |
| Capacity | ResourceQuota + LimitRange per tenant, per-namespace parallelism label | tenant chart |
| Network | Default-deny ingress/egress, explicit allow-list | tenant chart |
| GitOps | AppProject kind/namespace whitelists; CODEOWNERS on `tenants/` | `argocd/`, `.github/CODEOWNERS` |
| Cost | `cost-center` / `project` labels on namespace, propagated to pods via `workflowDefaults.podMetadata` → AKS cost analysis | tenant chart + controller defaults |
| Audit | Argo Server + controller logs, K8s audit logs, workflow archive (Postgres) | platform |

## 8. Data & state

| Data | Store | Retention | Owner |
|---|---|---|---|
| Live workflows | etcd (CRs) | `ttlStrategy` default 3 days after completion | Platform default, tenant may shorten |
| Workflow history | PostgreSQL archive | `archiveTTL` (default 30d) | Platform |
| Logs / artifacts | Tenant storage account (container per tenant) | tenant lifecycle policy | Tenant |
| Secrets | Key Vault → ESO → K8s Secret | rotation per KV policy | Platform (platform KV) / Tenant (tenant KV) |

## 9. Availability & scale

- Controller: 2 replicas, leader election, PDB; server: 2+ replicas with HPA, PDB, topology spread.
- `parallelism` (global) and `namespaceParallelism` cap API-server pressure; `resourceRateLimit` caps pod creation rate.
- Optional dedicated node pool (`workload=argo-workflows`) via tenant `nodeSelector`/tolerations
  injected through workflow defaults — placeholder in values.
- DR: everything is in Git; archive DB has Azure PITR backups; RPO = DB backup RPO, RTO = cluster rebuild + Argo CD sync.

## 10. Out of scope (placeholders only)

AKS cluster provisioning, Entra app registration/groups, Key Vaults, PostgreSQL, storage accounts,
managed identities and federated credentials. These are expected from Terraform / the landing zone.
Every value needed from them is listed in [placeholders.md](placeholders.md).

## Related docs

- [Responsibilities (RACI)](responsibilities.md)
- [RBAC & SSO](rbac-and-sso.md)
- [Governance](governance.md)
- [Tenant onboarding](tenant-onboarding.md)
- [Operations runbook](operations.md)
- [ADRs](adr/)
