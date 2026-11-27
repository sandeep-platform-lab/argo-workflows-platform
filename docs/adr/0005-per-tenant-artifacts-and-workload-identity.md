# ADR-0005: Per-tenant artifact repository with Azure Workload Identity (no storage keys)

- Status: Accepted · Date: 2026-11-27

## Context
A single global artifact repository would let any tenant's pods read others' artifacts and would need a
shared credential.

## Decision
- No global artifact repository in the controller config.
- Each tenant namespace gets ConfigMap `artifact-repositories` (default key `azure-blob`) pointing at the
  tenant's own storage account/container with `useSDKCreds: true`.
- Pods run as `wf-executor`, federated to the tenant's managed identity; the identity has Blob Data
  Contributor on that container only.

## Consequences
- ✅ Data isolation and chargeback per tenant; no secrets to rotate.
- ✅ Same identity gives jobs access to the tenant's other Azure resources (least privilege by IaC).
- ⚠️ Onboarding depends on IaC (MI + federated credential + storage) being ready first.
