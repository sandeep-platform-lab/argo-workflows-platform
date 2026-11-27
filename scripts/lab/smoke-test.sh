#!/usr/bin/env bash
# Lab end-to-end checks against the deployed platform (REST API through the Traefik ingress).
#   KUBE_CONTEXT=k3d-lab scripts/lab/smoke-test.sh
set -uo pipefail
CTX="${KUBE_CONTEXT:-k3d-lab}"
SERVER="${ARGO_URL:-http://argo-workflows.localhost:8080}"
k() { kubectl --context "$CTX" "$@"; }
pass=0; failn=0
ok()   { echo "  PASS  $*"; pass=$((pass+1)); }
bad()  { echo "  FAIL  $*"; failn=$((failn+1)); }
token() { echo "Bearer $(k -n "awf-$1" get secret ci-submitter.service-account-token -o jsonpath='{.data.token}' | base64 -d)"; }
api() { # tenant method path [json]
  local t=$1 m=$2 p=$3 d=${4:-}
  curl -s -o /tmp/awf-smoke.$$ -w '%{http_code}' -X "$m" -H "Authorization: $(token "$t")" \
    -H 'Content-Type: application/json' ${d:+-d "$d"} "$SERVER$p"
}
body() { cat /tmp/awf-smoke.$$; }
wfname() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("metadata",{}).get("name",""))' /tmp/awf-smoke.$$ 2>/dev/null; }
archived() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(" ".join(i["metadata"]["name"] for i in (d.get("items") or [])))' /tmp/awf-smoke.$$ 2>/dev/null; }

echo "== 1. GitOps: all Argo CD applications Synced/Healthy"
bad_apps=$(k -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.status.sync.status}{" "}{.status.health.status}{"\n"}{end}' \
  | grep -E '^(argo-workflows|awf-|lab-(external-secrets|secret-store|backing-services) )' | grep -vE ' Synced Healthy$' || true)
[ -z "$bad_apps" ] && ok "all platform/tenant apps Synced+Healthy" || bad "not healthy: $bad_apps"

echo "== 2. SSO: login redirects to Entra ID"
loc=$(curl -s -o /dev/null -w '%{redirect_url}' "$SERVER/oauth2/redirect")
[[ "$loc" == https://login.microsoftonline.com/* ]] && ok "redirect -> login.microsoftonline.com" || bad "redirect was: $loc"

echo "== 3. Tenant isolation"
c=$(api team-alpha GET "/api/v1/workflows/awf-team-alpha"); [ "$c" = 200 ] && ok "team-alpha CI can list its own workflows" || bad "team-alpha own list -> $c"
c=$(api team-beta GET "/api/v1/workflows/awf-team-alpha");  [ "$c" = 403 ] && ok "team-beta CI denied on awf-team-alpha (403)" || bad "team-beta cross-tenant list -> $c"
c=$(api team-alpha GET "/api/v1/workflow-templates/awf-team-alpha"); [ "$c" = 200 ] && body | grep -q nightly-etl \
  && ok "WorkflowTemplate nightly-etl delivered by tenant GitOps app" || bad "templates -> $c $(body | head -c 200)"

echo "== 4. Run the ETL template (artifacts via Azurite, archive via Postgres)"
c=$(api team-alpha POST "/api/v1/workflows/awf-team-alpha/submit" '{"resourceKind":"WorkflowTemplate","resourceName":"nightly-etl","submitOptions":{"labels":"submitted-by=smoke-test"}}')
name=$(wfname)
[ "$c" = 200 ] && ok "submitted $name" || bad "submit -> $c $(body | head -c 300)"
phase=""; for _ in $(seq 1 36); do
  phase=$(k -n awf-team-alpha get wf "$name" -o jsonpath='{.status.phase}' 2>/dev/null)
  [[ "$phase" =~ ^(Succeeded|Failed|Error)$ ]] && break; sleep 5; done
[ "$phase" = Succeeded ] && ok "workflow Succeeded (extract -> transform via platform CWFT -> load with artifact)" \
  || bad "workflow phase=$phase: $(k -n awf-team-alpha get wf "$name" -o jsonpath='{.status.message}')"
sleep 5
c=$(api team-alpha GET "/api/v1/archived-workflows?namespace=awf-team-alpha&listOptions.labelSelector=submitted-by%3Dsmoke-test")
[ "$c" = 200 ] && [ -n "$name" ] && archived | grep -qw "$name" && ok "workflow $name present in Postgres archive" || bad "archive -> $c (looking for '$name')"

echo "== 5. Governance (Kyverno Enforce)"
c=$(api team-alpha POST "/api/v1/workflows/awf-team-alpha" '{"workflow":{"metadata":{"generateName":"bad-sa-"},"spec":{"serviceAccountName":"sso-admin","entrypoint":"m","templates":[{"name":"m","container":{"image":"docker.io/library/busybox:1.37.0"}}]}}}')
[ "$c" != 200 ] && body | grep -qi 'serviceAccountName' && ok "workflow with serviceAccountName=sso-admin rejected" || bad "bad SA -> $c $(body | head -c 200)"
c=$(api team-alpha POST "/api/v1/workflows/awf-team-alpha" '{"workflow":{"metadata":{"generateName":"bad-patch-"},"spec":{"podSpecPatch":"{\"hostNetwork\":true}","entrypoint":"m","templates":[{"name":"m","container":{"image":"docker.io/library/busybox:1.37.0"}}]}}}')
[ "$c" != 200 ] && body | grep -qi 'podSpecPatch' && ok "workflow with podSpecPatch rejected" || bad "podSpecPatch -> $c $(body | head -c 200)"
c=$(api team-alpha POST "/api/v1/workflows/awf-team-alpha" '{"workflow":{"metadata":{"generateName":"bad-registry-","labels":{"submitted-by":"smoke-test"}},"spec":{"entrypoint":"m","templates":[{"name":"m","container":{"image":"ghcr.io/example/unapproved:1","command":["true"]}}]}}}')
bname=$(wfname)
msg=""; for _ in $(seq 1 12); do msg=$(k -n awf-team-alpha get wf "$bname" -o jsonpath='{.status.nodes.*.message}' 2>/dev/null); [ -n "$msg" ] && break; sleep 5; done
echo "$msg" | grep -qi 'approved registry' && ok "pod with unapproved registry blocked at admission" || bad "registry policy: $msg"
k -n awf-team-alpha delete wf "$bname" --wait=false >/dev/null 2>&1

echo "== 6. Platform guard-rails on the namespace"
psa=$(k get ns awf-team-alpha -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}')
[ "$psa" = restricted ] && ok "PSA enforce=restricted" || bad "PSA=$psa"
k -n awf-team-alpha get resourcequota tenant-quota >/dev/null 2>&1 && ok "ResourceQuota present" || bad "quota missing"

rm -f /tmp/awf-smoke.$$
echo; echo "passed=$pass failed=$failn"; [ "$failn" -eq 0 ]
