.PHONY: demo demo-lint up infra pipeline seed gate dbt-run dbt-test lint down clean

# Zero-install path: everything (Terraform, Python, dbt, tfsec) runs inside
# the `runner` container. Host only needs Docker Desktop + a LocalStack
# account/token in .env. This is the recommended entrypoint for anyone who
# doesn't already have the native toolchain installed.
demo:
	docker compose up -d localstack
	@echo "Waiting for LocalStack S3 to be ready..."
	@until curl -sf http://localhost:4566/_localstack/health 2>/dev/null | grep -q '"s3"'; do sleep 2; done
	docker compose build runner
	docker compose run --rm runner bash docker/run_all.sh

demo-lint:
	docker compose build runner
	docker compose run --rm runner bash part1_infrastructure/scripts/lint.sh

# --- Native path below: requires Terraform, Python, dbt, tfsec installed on
# the host. Kept for parity with the original repo / anyone who prefers it. ---

# One-command startup: brings up LocalStack, provisions infra with Terraform,
# then runs the full Part 2 pipeline (seed -> quality gate -> dbt transform -> dbt test).
up:
	docker compose up -d
	@echo "Waiting for LocalStack S3 to be ready..."
	@until curl -sf http://localhost:4566/_localstack/health 2>/dev/null | grep -q '"s3"'; do sleep 2; done
	$(MAKE) infra
	$(MAKE) pipeline

infra:
	cd part1_infrastructure/envs/local && terraform init -input=false && terraform apply -auto-approve

pipeline:
	python3 part2_pipeline/pipeline.py

seed:
	python3 part2_pipeline/seed/seed_transactions.py

gate:
	python3 part2_pipeline/quality/quality_gate.py

dbt-run:
	cd part2_pipeline/transform/dbt && dbt run --profiles-dir .

dbt-test:
	cd part2_pipeline/transform/dbt && dbt test --profiles-dir .

lint:
	bash part1_infrastructure/scripts/lint.sh

down:
	docker compose down -v

clean: down
	rm -rf part1_infrastructure/envs/local/.terraform
	rm -f  part1_infrastructure/envs/local/terraform.tfstate*
	rm -rf part2_pipeline/transform/dbt/target part2_pipeline/transform/dbt/logs part2_pipeline/transform/dbt/dbt_packages
	rm -f  part2_pipeline/transform/dbt/*.duckdb
	rm -f  *.duckdb
