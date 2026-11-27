#!/usr/bin/env bash
# Same as submit-from-pipeline.sh without the argo CLI (REST API).
set -euo pipefail
: "${ARGO_SERVER:?}" "${ARGO_NAMESPACE:?}" "${ARGO_TOKEN:?}"
TEMPLATE="${1:?usage: $0 <workflow-template>}"

curl -sS --fail-with-body \
  -H "Authorization: ${ARGO_TOKEN}" \
  -H "Content-Type: application/json" \
  -X POST "https://${ARGO_SERVER}/api/v1/workflows/${ARGO_NAMESPACE}/submit" \
  -d "{\"resourceKind\":\"WorkflowTemplate\",\"resourceName\":\"${TEMPLATE}\",\"submitOptions\":{\"labels\":\"submitted-by=ci\"}}"
