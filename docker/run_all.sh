#!/usr/bin/env bash
# Runs inside the `runner` container: provisions infra with Terraform, then
# runs the full Part 2 pipeline. Talks to LocalStack over the Docker network
# (service name `localstack`), not localhost -- endpoint config comes from
# env vars set on the `runner` service in docker-compose.yml.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "=== terraform init + apply ==="
(cd part1_infrastructure/envs/local && terraform init -input=false && terraform apply -auto-approve)

echo "=== dbt profile setup ==="
if [ ! -f part2_pipeline/transform/dbt/profiles.yml ]; then
  cp part2_pipeline/transform/dbt/profiles.yml.example part2_pipeline/transform/dbt/profiles.yml
fi

echo "=== pipeline (seed -> quality gate -> dbt run -> dbt test) ==="
python3 part2_pipeline/pipeline.py

echo ""
echo "Done. Buckets and IAM roles provisioned, curated Parquet written to"
echo "s3://finance-data-curated/daily_category_spend/ inside LocalStack."
