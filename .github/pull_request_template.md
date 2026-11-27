## Change type
- [ ] Tenant onboarding / change (`tenants/<env>/<tenant>/values.yaml`)
- [ ] Platform change (chart, policies, Argo CD)
- [ ] Upstream version bump
- [ ] Docs

## Tenant changes
- Tenant / environment:
- [ ] Entra groups exist and object IDs are correct
- [ ] Managed identity + federated credential for `awf-<tenant>/wf-executor` exist (IaC PR: <link>)
- [ ] Storage container + RBAC (Storage Blob Data Contributor) exist
- [ ] Quota within the standard tier, or capacity request approved: <link>
- [ ] CODEOWNERS line added for the tenant directory
- [ ] For prod: same tenant has run in dev for ≥ 1 week

## Platform changes
- [ ] `scripts/validate.sh` passes locally
- [ ] Tested on dev cluster; impact on existing tenants described below
- [ ] Docs / ADR updated if behaviour or responsibilities changed

## Impact / rollback
