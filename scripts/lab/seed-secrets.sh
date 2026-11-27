#!/usr/bin/env bash
# Lab only: seeds the non-Entra secrets into the lab secret store namespace (stand-in for Key Vault).
# Idempotent: existing values are kept (delete a secret to regenerate it).
set -euo pipefail
CTX="${KUBE_CONTEXT:-k3d-lab}"; NS=lab-secrets
k() { kubectl --context "$CTX" "$@"; }
put() { # name value
  k -n "$NS" get secret "$1" >/dev/null 2>&1 && return 0
  k -n "$NS" create secret generic "$1" --from-literal=value="$2" >/dev/null && echo "seeded $NS/$1" >&2
}
k create namespace "$NS" --dry-run=client -o yaml | k apply -f - >/dev/null
put argo-db-username argo
put argo-db-password "$(openssl rand -base64 24 | tr -d '/+=')"
# Azurite well-known development account key (public, documented by Microsoft; emulator only).
put azurite-account-key "Eby8vdM02xNOcqFlqUwJPLlmEtlCDXJ1OUzFT50uSRZ6IFsuFq2UVErCz4I6tq/K1SZFPTOtr/KBHBeksoGMGw=="
