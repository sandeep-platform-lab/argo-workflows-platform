# Lab environment (k3d)

A full replica of the platform on the local `k3d-lab` cluster, deployed by the cluster's existing
Argo CD from this repository (`environment: lab`). It exercises the same charts, Argo CD wiring, SSO,
RBAC and governance as AKS. Only the landing-zone services are replaced by in-cluster stand-ins.

## What is the same as AKS, and what is substituted

| Concern | AKS (dev/prod) | Lab (k3d) |
|---|---|---|
| Delivery | Argo CD app-of-apps + tenant ApplicationSet | **same** (`bootstrap/argo-workflows-lab.yaml`) |
| Argo Workflows chart, defaults, CWFTs | `platform/argo-workflows` | **same** + `values-lab.yaml` |
| SSO | Entra ID app registration | **same**: real Entra ID app `argo-workflows-lab`, groups `grp-awf-lab-*` |
| SSO namespace RBAC, personas, CI tokens | tenant chart | **same** |
| Kyverno guard-rails | Audit (dev) / Enforce (prod) | **Enforce** (to demonstrate denials) |
| PSA restricted, quotas, NetworkPolicies | tenant chart | **same** (k3s enforces NetworkPolicy) |
| Secrets | Key Vault → ESO | Namespace `lab-secrets` → ESO `ClusterSecretStore lab-secret-store` (Kubernetes provider) |
| Workflow archive | Azure PostgreSQL | Postgres StatefulSet in `lab-awf-services` |
| Artifacts | Azure Blob per tenant + workload identity | Azurite (Blob emulator), container per tenant, account key via ESO |
| Images | Platform ACR (mirrored) | quay.io / docker.io / mcr.microsoft.com (registry policy lists them) |
| Ingress / TLS | Shared ingress + cert-manager (https) | Traefik `http://argo-workflows.localhost:8080` (API/CI); SSO login via port-forward `http://localhost:2746` |
| Workload identity | Azure WI | disabled |

```mermaid
flowchart LR
  subgraph k3d["k3d-lab"]
    ACD["Argo CD (existing)"] --> ROOT["argo-workflows-platform-lab"]
    ROOT --> ESO["lab-external-secrets<br/>(wave -3)"]
    ROOT --> SS["lab-secret-store<br/>(wave -2)"]
    ROOT --> BS["lab-backing-services<br/>Postgres + Azurite (wave -1)"]
    ROOT --> AW["argo-workflows (wave 0)"]
    ROOT --> POL["argo-workflows-policies (wave 1)"]
    ROOT --> TS["argo-workflows-tenants (wave 2)"]
    TS --> TA["awf-tenant-team-alpha"] --> TAW["awf-team-alpha-workloads<br/>examples/tenant-repo/argo-workflows/lab"]
    TS --> TB["awf-tenant-team-beta"]
  end
  GH["github.com/sandeep-platform-lab/<br/>argo-workflows-platform"] --> ACD
  AW -. OIDC .-> ENTRA["Entra ID<br/>argo-workflows-lab"]
```

## Set up from scratch

```bash
# 1. Entra app + groups; stores client id/secret in lab-secrets (secret never printed or committed).
#    Prints the non-secret IDs -> put them in platform/argo-workflows/values-lab.yaml,
#    argocd/values-lab.yaml and tenants/lab/*/values.yaml.
KUBE_CONTEXT=k3d-lab scripts/lab/entra-setup.sh

# 2. Other lab secrets (DB credentials, Azurite key).
KUBE_CONTEXT=k3d-lab scripts/lab/seed-secrets.sh

# 3. Bootstrap (the only manual apply).
kubectl --context k3d-lab apply -f bootstrap/argo-workflows-lab.yaml

# 4. Verify end to end.
KUBE_CONTEXT=k3d-lab scripts/lab/smoke-test.sh
```

## Try it

- UI with SSO: `kubectl --context k3d-lab -n argo port-forward svc/argo-workflows-server 2746:2746`, then open
  <http://localhost:2746> and **Login** with your Entra account. Entra ID allows plain-http redirect URIs only for
  the exact host `localhost`; with any other host, sign-in fails with *AADSTS500117 (reply uri isn't using a secure scheme)*.
  `http://argo-workflows.localhost:8080` (Traefik) serves the same UI and API for token/CI access, but SSO login there needs TLS.
  `entra-setup.sh` adds you to `grp-awf-lab-team-alpha-dev` only, so you see `awf-team-alpha`,
  can submit/stop workflows there, and get *forbidden* on `awf-team-beta`.
- Change persona: add yourself to another group, e.g. platform admin (sees everything):
  `az ad group member add --group grp-awf-lab-platform-admin --member-id $(az ad signed-in-user show --query id -o tsv)`.
  Then log out and in again (group claims are read at login).
- Submit as CI: `scripts/lab/smoke-test.sh` shows the REST calls with the `ci-submitter` token.
- Onboard a new lab tenant: copy `tenants/lab/team-beta` to `tenants/lab/<name>`, add a container name in
  `lab/backing-services/azurite.yaml`, commit and push. The ApplicationSet does the rest.

## Tear down

```bash
kubectl --context k3d-lab -n argocd delete application argo-workflows-platform-lab   # cascades to child apps
# Namespaces are protected (Delete=false): remove them explicitly
kubectl --context k3d-lab delete ns argo awf-team-alpha awf-team-beta lab-awf-services lab-secrets external-secrets
az ad app delete --id $(az ad app list --display-name argo-workflows-lab --query "[0].appId" -o tsv)
for g in $(az ad group list --query "[?starts_with(displayName,'grp-awf-lab-')].id" -o tsv); do az ad group delete --group "$g"; done
```
