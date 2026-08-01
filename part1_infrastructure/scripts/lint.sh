#!/usr/bin/env bash
# Static checks for part1_infrastructure. Wired up via `make lint`.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> terraform fmt -check -recursive"
terraform fmt -check -recursive .

echo "==> terraform validate (per environment)"
for env_dir in envs/*/; do
  echo "  -- ${env_dir}"
  (cd "${env_dir}" && terraform init -backend=false -input=false -upgrade=false >/dev/null && terraform validate)
done

echo "==> tfsec (static security scan)"
if command -v tfsec >/dev/null 2>&1; then
  tfsec .
else
  echo "tfsec not found -- skipping. Install: brew install tfsec (or) https://github.com/aquasecurity/tfsec"
fi

echo "All infrastructure checks passed."
