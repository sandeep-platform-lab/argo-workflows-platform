#!/usr/bin/env bash
# Lists every <UPPER_SNAKE_CASE> placeholder still present in the repo.
#   scripts/list-placeholders.sh            -> placeholder + files
#   scripts/list-placeholders.sh --count    -> number of distinct placeholders
#   scripts/list-placeholders.sh --strict   -> exit 1 if any remain in platform/, argocd/, tenants/<env>/ (use before prod)
set -euo pipefail
cd "$(dirname "$0")/.."
PATHS=(argocd bootstrap platform charts tenants)
pattern='<[A-Z][A-Z0-9_]+>'
case "${1:-}" in
  --count)  grep -rhoE "$pattern" "${PATHS[@]}" --include='*.yaml' | sort -u | wc -l | xargs echo "distinct placeholders:";;
  --strict) if grep -rlE "$pattern" argocd bootstrap platform tenants/dev tenants/prod --include='*.yaml'; then
              echo "Unresolved placeholders found (above)"; exit 1; fi;;
  *)        grep -rnoE "$pattern" "${PATHS[@]}" --include='*.yaml' | awk -F: '{print $3"\t"$1}' | sort -u;;
esac
