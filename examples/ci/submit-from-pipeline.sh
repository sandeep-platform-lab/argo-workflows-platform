#!/usr/bin/env bash
# Submit a run of a WorkflowTemplate from a CI pipeline (Azure DevOps / GitHub Actions / Jenkins)
# using the tenant's ci-submitter token ("client" auth mode on the Argo Server).
#
# Required env:
#   ARGO_SERVER      e.g. <ARGO_WORKFLOWS_HOSTNAME>:443
#   ARGO_NAMESPACE   e.g. awf-team-alpha
#   ARGO_TOKEN       "Bearer <token>" - from pipeline secret store (never echo it)
set -euo pipefail

: "${ARGO_SERVER:?}" "${ARGO_NAMESPACE:?}" "${ARGO_TOKEN:?}"
TEMPLATE="${1:?usage: $0 <workflow-template> [param=value ...]}"; shift

params=()
for kv in "$@"; do params+=(--parameter "$kv"); done

export ARGO_SECURE=true ARGO_HTTP1=true
argo submit --from "workflowtemplate/${TEMPLATE}" \
  --namespace "$ARGO_NAMESPACE" \
  --labels "submitted-by=ci,ci-run=${CI_RUN_ID:-local}" \
  "${params[@]}" \
  --wait --log
