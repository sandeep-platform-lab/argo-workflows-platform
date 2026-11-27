#!/usr/bin/env bash
# Local + CI validation: helm lint/template for every chart and environment, every tenant file,
# schema validation (kubeconform), and Kyverno policy tests.
# Optional tools are skipped with a warning when absent: kubeconform, kyverno.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=.build; rm -rf "$OUT"; mkdir -p "$OUT"
ENVS=(dev prod lab)
fail() { echo "FAIL: $*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

echo "==> helm dependency build"
helm repo add argo https://argoproj.github.io/argo-helm --force-update >/dev/null
helm dependency build platform/argo-workflows >/dev/null

for env in "${ENVS[@]}"; do
  echo "==> [$env] app-of-apps"
  helm lint argocd -f argocd/values.yaml -f "argocd/values-$env.yaml" >/dev/null || fail "argocd lint $env"
  helm template root argocd -f argocd/values.yaml -f "argocd/values-$env.yaml" > "$OUT/argocd-$env.yaml"

  echo "==> [$env] platform/argo-workflows"
  helm lint platform/argo-workflows -f "platform/argo-workflows/values-$env.yaml" >/dev/null || fail "platform lint $env"
  helm template argo-workflows platform/argo-workflows -n argo -f "platform/argo-workflows/values-$env.yaml" > "$OUT/platform-$env.yaml"

  echo "==> [$env] platform/policies"
  helm lint platform/policies -f "platform/policies/values-$env.yaml" >/dev/null || fail "policies lint $env"
  helm template policies platform/policies -f "platform/policies/values-$env.yaml" > "$OUT/policies-$env.yaml"

  for f in tenants/"$env"/*/values.yaml; do
    [ -e "$f" ] || continue
    t=$(basename "$(dirname "$f")")
    echo "==> [$env] tenant $t"
    helm template "$t" charts/argo-tenant -f "charts/argo-tenant/values-$env.yaml" -f "$f" --set "tenant.name=$t" --set "global.environment=$env" \
      > "$OUT/tenant-$env-$t.yaml" || fail "tenant $env/$t"
  done
done

if have kubeconform; then
  KC=(kubeconform -strict -summary -ignore-missing-schemas -schema-location default
      -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json')
  echo "==> kubeconform (lab: fully resolved, must pass)"
  "${KC[@]}" "$OUT"/*-lab*.yaml examples/tenant-repo/argo-workflows/lab/*.yaml
  echo "==> kubeconform (dev/prod: informational until placeholders are filled)"
  "${KC[@]}" "$OUT"/*-dev*.yaml "$OUT"/*-prod*.yaml examples/tenant-repo/argo-workflows/dev/*.yaml \
    || echo "WARN: dev/prod schema findings above (expected while <PLACEHOLDERS> remain)"
else
  echo "WARN: kubeconform not installed - schema validation skipped"
fi

if have kyverno; then
  echo "==> kyverno test"
  mkdir -p platform/policies/tests/.rendered
  helm template policies platform/policies -f platform/policies/tests/policy-values.yaml \
    > platform/policies/tests/.rendered/policies.yaml
  kyverno test platform/policies/tests
else
  echo "WARN: kyverno CLI not installed - policy tests skipped"
fi

echo "==> placeholders still to fill (informational)"
scripts/list-placeholders.sh --count
echo "All checks passed."
