#!/usr/bin/env bash
# Lab only: creates (idempotently) the Entra ID app registration + test groups for Argo Workflows SSO,
# stores the client credentials in the lab "secret store" namespace (lab-secrets) and prints the
# NON-secret IDs to put into the lab values files.
#
#   KUBE_CONTEXT=k3d-lab scripts/lab/entra-setup.sh [--rotate-secret]
#
# Requires: az (logged in to the target directory), kubectl.
set -euo pipefail
CTX="${KUBE_CONTEXT:-k3d-lab}"
APP_NAME="${APP_NAME:-argo-workflows-lab}"
# Entra accepts http:// redirects only for host "localhost" (AADSTS500117) -> UI login via port-forward.
REDIRECT="${REDIRECT_URL:-http://localhost:2746/oauth2/callback}"
SECRET_NS=lab-secrets
PERSONAS=(platform-admin platform-support team-alpha-admin team-alpha-dev team-alpha-view team-beta-admin team-beta-dev)
# The signed-in user is added to this group only, so tenant isolation can be observed in the UI.
MY_GROUP="${MY_GROUP:-team-alpha-dev}"
ROTATE=false; [ "${1:-}" = "--rotate-secret" ] && ROTATE=true

k() { kubectl --context "$CTX" "$@"; }
TENANT_ID=$(az account show --query tenantId -o tsv)
ME=$(az ad signed-in-user show --query id -o tsv)

# --- App registration ------------------------------------------------------------------
APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
if [ -z "$APP_ID" ]; then
  APP_ID=$(az ad app create --display-name "$APP_NAME" --sign-in-audience AzureADMyOrg \
    --web-redirect-uris "$REDIRECT" --query appId -o tsv)
  ROTATE=true
  echo "created app registration $APP_NAME" >&2
fi
az ad app update --id "$APP_ID" --web-redirect-uris "$REDIRECT" --set groupMembershipClaims=SecurityGroup
az ad sp show --id "$APP_ID" >/dev/null 2>&1 || az ad sp create --id "$APP_ID" >/dev/null

# --- Groups ------------------------------------------------------------------------------
declare -A GID
for g in "${PERSONAS[@]}"; do
  name="grp-awf-lab-$g"
  id=$(az ad group list --display-name "$name" --query "[0].id" -o tsv)
  if [ -z "$id" ]; then
    id=$(az ad group create --display-name "$name" --mail-nickname "$name" \
      --description "Argo Workflows lab persona $g" --query id -o tsv)
    echo "created group $name" >&2
  fi
  GID[$g]=$id
done
if [ "$(az ad group member check --group "${GID[$MY_GROUP]}" --member-id "$ME" --query value -o tsv)" != "true" ]; then
  az ad group member add --group "${GID[$MY_GROUP]}" --member-id "$ME"
  echo "added signed-in user to grp-awf-lab-$MY_GROUP" >&2
fi

# --- Secrets into the lab secret store (never printed) -----------------------------------
k create namespace "$SECRET_NS" --dry-run=client -o yaml | k apply -f - >/dev/null
k -n "$SECRET_NS" create secret generic argo-sso-client-id --from-literal=value="$APP_ID" \
  --dry-run=client -o yaml | k apply -f - >/dev/null
if $ROTATE || ! k -n "$SECRET_NS" get secret argo-sso-client-secret >/dev/null 2>&1; then
  az ad app credential reset --id "$APP_ID" --display-name "argo-workflows-lab" --years 1 \
    --query password -o tsv 2>/dev/null \
  | k -n "$SECRET_NS" create secret generic argo-sso-client-secret --from-file=value=/dev/stdin \
      --dry-run=client -o yaml | k apply -f - >/dev/null
  echo "client secret (re)generated and stored in $SECRET_NS/argo-sso-client-secret" >&2
fi

# --- Non-secret IDs for the values files ---------------------------------------------------
{
  printf '{"tenantId":"%s","appId":"%s","redirectUrl":"%s","groups":{' "$TENANT_ID" "$APP_ID" "$REDIRECT"
  first=true
  for g in "${PERSONAS[@]}"; do $first || printf ','; first=false; printf '"%s":"%s"' "$g" "${GID[$g]}"; done
  printf '}}\n'
}
