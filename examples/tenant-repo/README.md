# Example tenant repository layout

This is what a project's **own** repo looks like. The platform creates an Argo CD Application
(`awf-<tenant>-workloads`) that syncs `argo-workflows/<env>/` into the tenant namespace.

```
argo-workflows/
  dev/
    workflowtemplate-nightly-etl.yaml   # the job definition (migrated on-prem script)
    cronworkflow-nightly-etl.yaml       # the schedule (replaces crontab / Control-M)
    externalsecret-notify-webhook.yaml  # secret from the tenant Key Vault
  prod/
    ...same, promoted via PR
```

Allowed kinds (enforced by the tenant AppProject): `WorkflowTemplate`, `CronWorkflow`,
`WorkflowEventBinding`, `ConfigMap`, `ExternalSecret` (if a SecretStore is enabled).
Anything else (Deployments, Roles, Secrets with literal values, ...) is rejected by Argo CD.
