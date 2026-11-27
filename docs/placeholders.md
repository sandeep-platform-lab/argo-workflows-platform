# Placeholders

Every environment-specific value is a `<UPPER_SNAKE_CASE>` token. List what is left with
`scripts/list-placeholders.sh`; the prod branch CI runs `--strict` and fails if any remain in
`argocd/`, `bootstrap/`, `platform/` or `tenants/{dev,prod}/`.

## Cluster & GitOps

| Placeholder | Where | Source / example |
|---|---|---|
| `<AKS_DEV_API_SERVER_URL>`, `<AKS_PROD_API_SERVER_URL>` | `argocd/values-<env>.yaml` | Cluster URL as registered in Argo CD, or `https://kubernetes.default.svc` |
| `<AKS_API_SERVER_URL>` | `argocd/values.yaml` (default) | overridden per env |
| `<AKS_API_SERVER_CIDR>` | `charts/argo-tenant/values.yaml` | API server IP/32 (private cluster: private endpoint IP; public: API server IP or authorised range) |
| `<PRIVATE_ENDPOINTS_SUBNET_CIDR>` | `charts/argo-tenant/values.yaml` | Subnet holding private endpoints for Storage/KV/ACR |
| `<PLATFORM_GITOPS_REPO_URL>` | `argocd/values.yaml`, `bootstrap/*` | URL of this repo |
| `<ARGOCD_BOOTSTRAP_PROJECT>` | `bootstrap/*` | Argo CD project used for root apps on the shared Argo CD |
| `<TENANT_REPO_URL_PREFIX>` | `charts/argo-tenant/values.yaml` | e.g. `https://dev.azure.com/<org>/` |

## Identity

| Placeholder | Where | Source |
|---|---|---|
| `<ENTRA_TENANT_ID>` | platform values | Entra directory (tenant) ID |
| `<PLATFORM_ADMIN_GROUP_OBJECT_ID>`, `<PLATFORM_SUPPORT_GROUP_OBJECT_ID>` | platform values, `argocd/values.yaml` | Entra groups |
| `<KV_SECRET_ARGO_SSO_CLIENT_ID>`, `<KV_SECRET_ARGO_SSO_CLIENT_SECRET>` | platform values | Key Vault secret names for the app registration |
| `<PLATFORM_CLUSTER_SECRET_STORE>` | platform values | Name of the ESO `ClusterSecretStore` to the platform Key Vault |

## Argo Workflows service

| Placeholder | Where | Source |
|---|---|---|
| `<ARGO_WORKFLOWS_HOSTNAME>` (`_DEV`, `_PROD`) | platform values | DNS name, e.g. `workflows.dev.platform.example.com` |
| `<INGRESS_CLASS_NAME>`, `<CLUSTER_ISSUER_NAME>` | platform values | Shared ingress controller / cert-manager issuer |
| `<INGRESS_CONTROLLER_NAMESPACE>`, `<MONITORING_NAMESPACE>` | platform values | For NetworkPolicies |
| `<POSTGRES_HOST>` (`_DEV`, `_PROD`) | platform values | Azure PostgreSQL Flexible FQDN |
| `<KV_SECRET_ARGO_DB_USERNAME>`, `<KV_SECRET_ARGO_DB_PASSWORD>` | platform values | Key Vault secret names |
| `<PLATFORM_ACR_LOGIN_SERVER>` | platform values, policies | e.g. `platformacr.azurecr.io` |
| `<TENANT_SHARED_ACR_LOGIN_SERVER>` | policies | ACR where projects push job images |
| `<UTILITY_IMAGE_TAG>` | platform values | Tag of the platform utility image (curl/sh, non-root) |
| `<PLATFORM_PRIORITY_CLASS>` | platform values | Shared PriorityClass for platform components |
| `<PROMETHEUS_RULE_SELECTOR_LABEL>` | platform values | Label value your Prometheus selects rules/ServiceMonitors by |
| `<LOG_ANALYTICS_WORKFLOW_LINK>`, `<LOG_ANALYTICS_POD_LINK>` | platform values | Deep links; Argo substitutes `${metadata.namespace}`, `${metadata.name}` |
| `<RUNBOOK_BASE_URL>` | PrometheusRule | Where docs/operations.md is published |

## Per tenant (`tenants/<env>/<tenant>/values.yaml`)

| Placeholder | Source |
|---|---|
| `<TENANT_*_GROUP_OBJECT_ID>` | Entra groups `grp-awf-<tenant>-admin/dev/view` |
| `<TENANT_MANAGED_IDENTITY_CLIENT_ID>` | MI `mi-awf-<tenant>-<env>` |
| `<TENANT_STORAGE_ACCOUNT_NAME>` | Storage account for artifacts |
| `<TENANT_KEYVAULT_NAME>` | Tenant Key Vault |
| `<TENANT_GIT_REPO_URL>` | Tenant workflows repo |
| `<OWNER_DL_OR_EMAIL>`, `<COST_CENTER>`, `<SUPPORT_CHANNEL_OR_ONCALL>`, `<PROJECT_DISPLAY_NAME>` | Project |

The `team-alpha` / `team-beta` files are **examples**: replace or delete them before real use.

## Governance files

`.github/CODEOWNERS` uses `@<ORG>/<PLATFORM_TEAM>` and `@<ORG>/<SECURITY_TEAM>` — replace with real team handles.
