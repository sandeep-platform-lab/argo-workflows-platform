# CLAUDE.md — Shared Argo Workflows platform (AKS, Argo CD)

## What this repo is
GitOps source of truth for a **multi-tenant Argo Workflows service** on a shared AKS cluster.
Platform team operates one cluster-wide controller/server in ns `argo`; each project is a tenant in
ns `awf-<tenant>`. Deployed only by Argo CD. Design: `docs/architecture.md`; decisions: `docs/adr/`.

## Layout (where to change what)
- `argocd/` — app-of-apps Helm chart (AppProjects, Applications, tenant ApplicationSet). Env via `values-<env>.yaml`.
- `platform/argo-workflows/` — wrapper chart; upstream `argo-workflows` chart is a pinned dependency
  (values under the `argo-workflows:` key; wrapper-only settings under `platform:`).
- `platform/policies/` — Kyverno ClusterPolicies (Audit in dev, Enforce in prod) + `tests/`.
- `charts/argo-tenant/` — everything a tenant namespace gets. Guard-rails in `templates/_validate.tpl`
  and `values.schema.json`; platform-owned knobs under `platformDefaults`.
- `tenants/<env>/<tenant>/values.yaml` — onboarding files. `tenants/_template/` is the copy source.
- `examples/` — tenant-side workflows and CI submission scripts.

## Environments
- `lab` = local k3d cluster `k3d-lab` (kube context `k3d-lab`), deployed by its existing Argo CD from
  github.com/sandeep-platform-lab/argo-workflows-platform `main`. Real Entra ID SSO (app `argo-workflows-lab`).
  Stand-ins under `lab/` (ESO Kubernetes store, Postgres, Azurite). See `docs/lab.md`.
- `dev`/`prod` = AKS, still placeholders. Env overlays: `values-<env>.yaml` in `argocd/`, `platform/*`, `charts/argo-tenant/`.
- Changes reach the lab only after `git push` (Argo CD syncs from GitHub). Never commit secrets: lab secrets live
  in ns `lab-secrets`, seeded by `scripts/lab/*.sh`.

## Commands
- `scripts/validate.sh` — must pass before any change is done (helm lint/template for every chart, env and tenant;
  kubeconform and `kyverno test` run only if installed).
- `scripts/list-placeholders.sh [--count|--strict]` — unresolved `<UPPER_SNAKE>` placeholders.
- `KUBE_CONTEXT=k3d-lab scripts/lab/smoke-test.sh` — end-to-end checks on the lab (SSO redirect, isolation, run, archive, policies).
- Render one tenant: `helm template t charts/argo-tenant -f tenants/dev/<t>/values.yaml --set tenant.name=<t>`.

## Conventions
- Placeholders are `<UPPER_SNAKE_CASE>`; add new ones to `docs/placeholders.md`.
- Target Argo Workflows **v4.x**: CronWorkflow uses `schedules:` (list), not `schedule:`; use `mutexes`/`semaphores`.
- In Helm templates, Argo `{{workflow.*}}` / ApplicationSet `{{ .path.* }}` expressions must be escaped
  (`{{ "{{...}}" }}` or `printf`); Kyverno JMESPath with backtick literals → use `{{ "..." | quote }}`.
  ClusterWorkflowTemplates live as plain files in `platform/argo-workflows/files/` to avoid escaping.
- SSO RBAC: rules are Entra **group object IDs**; precedence admin 20 > developer 10 > viewer 5 (tenant ns);
  platform-admin 100 > support 50 > `sso-default` 0 (argo ns). `sso-default` must never get namespaced rights.
- Workflow pods may only use `wf-executor` or `wf-*` service accounts (Kyverno + schema).
- Never template resource quantities in (Cluster)WorkflowTemplates: full CRDs validate them (use size presets).
- Kyverno: no `element.*` in `validate.message` outside `foreach`; no JMESPath multiselects over optional paths
  and no `to_number()` on ints (both error → rule silently allows or wrongly denies). After any policy change run
  `scripts/lab/policy-matrix.sh` against the lab — `kyverno test` alone did not catch these.
- Argo CD ordering: AppProjects wave -10; secrets/ExternalSecrets before their consumers; syncPolicy has retry +
  SkipDryRunOnMissingResource because sibling apps install CRDs.
- Never add cluster-scoped resources to `charts/argo-tenant` except the Namespace.
- When changing behaviour, update the matching doc (governance/RBAC/RACI) and add an ADR for decisions.

## Out of scope here
AKS, Entra apps/groups, Key Vaults, PostgreSQL, storage, managed identities — provided by IaC; only referenced via placeholders.
