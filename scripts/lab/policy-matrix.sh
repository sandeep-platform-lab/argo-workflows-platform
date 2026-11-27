#!/usr/bin/env bash
# Live admission test matrix for awf-restrict-workflow-spec (server-side dry-run only: nothing is created).
# Catches what `kyverno test` can miss: on a real cluster an erroring rule may silently allow the request.
#   KUBE_CONTEXT=k3d-lab NS=awf-team-alpha scripts/lab/policy-matrix.sh
set -uo pipefail
K="kubectl --context ${KUBE_CONTEXT:-k3d-lab}"; NS="${NS:-awf-team-alpha}"; f=0
IMG=docker.io/library/busybox:1.37.0
t() { r=$(echo "$3" | $K create --dry-run=server -f - 2>&1 | grep -v Warning)
  if echo "$r" | grep -q 'created (server dry run)'; then got=allow; else got=deny; fi
  if [ "$got" = "$1" ]; then printf "PASS  %-5s %s\n" "$1" "$2"; else printf "FAIL  expect=%s got=%s %s\n%s\n" "$1" "$got" "$2" "$(echo "$r" | sed -n 4,6p)"; f=$((f+1)); fi; }
W=$'apiVersion: argoproj.io/v1alpha1\nkind: Workflow\nmetadata: { generateName: m-, namespace: '"$NS"$' }\nspec:\n  entrypoint: m'
T="  templates: [{ name: m, container: { image: $IMG } }]"
C=$'apiVersion: argoproj.io/v1alpha1\nkind: CronWorkflow\nmetadata: { name: m-cron, namespace: '"$NS"$' }\nspec:\n  schedules: ["0 * * * *"]\n  workflowSpec:\n    entrypoint: m'
CT="    templates: [{ name: m, container: { image: $IMG } }]"
t allow "plain workflow"            "$W"$'\n'"$T"
t allow "serviceAccountName wf-*"   "$W"$'\n  serviceAccountName: wf-reporting\n'"$T"
t allow "workflowTemplateRef only"  $'apiVersion: argoproj.io/v1alpha1\nkind: Workflow\nmetadata: { generateName: m-, namespace: '"$NS"$' }\nspec:\n  workflowTemplateRef: { name: nightly-etl }'
t allow "deadline 600"              "$W"$'\n  activeDeadlineSeconds: 600\n'"$T"
t deny  "deadline above max"        "$W"$'\n  activeDeadlineSeconds: 999999\n'"$T"
t deny  "serviceAccountName sso-admin" "$W"$'\n  serviceAccountName: sso-admin\n'"$T"
t deny  "template SA default"       "$W"$'\n  templates: [{ name: m, serviceAccountName: default, container: { image: '"$IMG"$' } }]'
t deny  "spec.podSpecPatch"         "$W"$'\n  podSpecPatch: \'{}\'\n'"$T"
t deny  "template podSpecPatch"     "$W"$'\n  templates: [{ name: m, podSpecPatch: \'{}\', container: { image: '"$IMG"$' } }]'
t deny  "hostNetwork"               "$W"$'\n  hostNetwork: true\n'"$T"
t allow "cron plain"                "$C"$'\n'"$CT"
t deny  "cron SA sso-admin"         "$C"$'\n    serviceAccountName: sso-admin\n'"$CT"
t deny  "cron podSpecPatch"         "$C"$'\n    podSpecPatch: \'{}\'\n'"$CT"
t deny  "cron deadline above max"   "$C"$'\n    activeDeadlineSeconds: 999999\n'"$CT"
echo "failures=$f"; [ "$f" -eq 0 ]
