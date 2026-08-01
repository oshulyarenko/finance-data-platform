# Finance Data Platform (Take-Home) — Docker Edition

A local-first prototype: Terraform-provisioned, multi-tenant S3 data lake (via LocalStack) plus a finance transactions pipeline with a data quality gate and a dbt/DuckDB transform layer.

This is a containerized clone of the original `finance_data_platform` repo — same Terraform, same Python, same dbt project, byte-for-byte. The only thing added here is a `runner` container that bundles Terraform, Python, dbt, and tfsec, so **the only things you need installed are Docker Desktop and a free LocalStack account** — no local Terraform/Python/dbt/tfsec setup. Useful if you're handing this to someone (an interviewer, a teammate) who shouldn't have to install a whole toolchain just to run it.

## Tools you need (and what needs signing in)

| Tool | Account needed? | Notes |
|---|---|---|
| Docker Desktop | No | Runs both the LocalStack container and the `runner` container that does everything else. |
| [LocalStack](https://app.localstack.cloud) | **Yes — free Hobby tier, still required** | This doesn't go away just because everything else is containerized — the LocalStack container itself needs a valid token to start, regardless of how the surrounding tooling runs. Sign up, copy your token into `.env` as `LOCALSTACK_AUTH_TOKEN`. No credit card, ~2 minutes. |

That's it for the Docker path. Terraform, Python, dbt, and tfsec are all baked into the `runner` image (`docker/Dockerfile`) — you don't install any of them yourself. (If you'd rather run natively without Docker for the pipeline steps, see "Native path" below — same tools-needed list as before applies there.)

One practical note: building the `runner` image and running `terraform init` inside it both need normal internet access the first time (to pull the base Python image, install Terraform/tfsec, and download the `hashicorp/aws` Terraform provider). After that first run, Docker's layer cache and Terraform's provider cache make repeat runs fast.

**Caveat worth knowing:** LocalStack's free Hobby tier emulates S3 and lets you create IAM roles/policies as objects, but it does not actually *enforce* IAM permissions on API calls — that's a Pro feature ($39/mo). So `terraform apply` will correctly create both roles with the exact least-privilege policies below, and you can inspect/review them, but you can't locally prove "finance_analyst gets an AccessDenied on write" the way you could against real AWS or LocalStack Pro. This is called out explicitly rather than glossed over — see Trade-offs below.

## Quick start (Docker — recommended, minimal install)

```bash
cp .env.example .env        # fill in LOCALSTACK_AUTH_TOKEN

make demo   # one command: builds the runner image, starts LocalStack, terraform apply, runs the full pipeline
```

`make demo` = start LocalStack → build the `runner` image (Terraform + Python + dbt + tfsec bundled) → run `docker/run_all.sh` inside it, which does `terraform apply` (buckets + IAM) → seed transactions → quality gate → `dbt run` (staging + curated Parquet) → `dbt test`. Everything happens inside containers talking to each other over the Docker network (`runner` reaches LocalStack at `http://localstack:4566`, not `localhost`).

```bash
make demo-lint   # terraform fmt -check, validate, tfsec -- also runs inside the container
make down        # stop LocalStack
```

To see what's actually in the buckets afterwards, use the [LocalStack Resource Browser](https://app.localstack.cloud) in your browser (`localhost:4566` is still exposed to the host via the port mapping in `docker-compose.yml`), or `docker compose run --rm runner bash` to get an interactive shell inside the same environment the pipeline ran in.

## Native path (optional — if you already have the toolchain installed)

Everything below works exactly as it did in the original repo, if you'd rather not use Docker for the pipeline steps (LocalStack itself still runs in a container either way):

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp part2_pipeline/transform/dbt/profiles.yml.example part2_pipeline/transform/dbt/profiles.yml
brew install tfsec          # optional, needed for make lint's security scan

make up        # docker compose up (LocalStack only) -> terraform apply -> full pipeline, run natively
make seed      # push a fresh day's raw transactions to landing
make gate      # run the quality gate over that day's raw file
make dbt-run   # transform validated data -> partitioned Parquet in curated
make dbt-test  # unique/not_null tests + a custom amount>0 assertion
make lint      # terraform fmt -check, validate, tfsec
make down      # stop LocalStack
```

## Architecture

```
Part 1 — Infrastructure (Terraform + LocalStack)
─────────────────────────────────────────────────
  local.domains = { finance, marketing }
        │
        ▼
  module.data_lake_bucket (for_each over domain × layer)
        │
        ├── s3://finance-data-landing/     (SSE-S3, 90-day lifecycle, access-logged)
        ├── s3://finance-data-curated/     (SSE-S3, retained, access-logged)
        ├── s3://marketing-data-landing/
        └── s3://marketing-data-curated/
        │           all four -> access logs delivered to
        │           s3://finance-data-platform-access-logs/<bucket-name>/
        │
  module.iam_role (for_each over role config)
        ├── data_engineer     -- s3:* on *-data-landing / *-data-curated
        └── finance_analyst   -- s3:GetObject/ListBucket on finance-data-curated only

Part 2 — Pipeline (Python + DuckDB + dbt)
─────────────────────────────────────────────────
  seed_transactions.py (Faker, +3 malformed rows: missing/negative/duplicate)
        │  boto3 PUT
        ▼
  s3://finance-data-landing/transactions/dt=<date>/transactions.csv
        │
        ▼
  quality_gate.py (DuckDB: PK uniqueness + amount>0)
        │
        ├── transactions/validated/dt=<date>/...    ──┐
        └── transactions/quarantine/dt=<date>/...      │ (with quarantine_reason)
                                                          ▼
                                            dbt source (finance_landing.transactions)
                                                          │
                                          stg_finance__transactions (view)
                                                          │
                                    dm_finance__daily_category_spend
                                          (external, Parquet, partition_by=category)
                                                          │
                                                          ▼
                              s3://finance-data-curated/daily_category_spend/category=.../*.parquet
```

## part1_infrastructure/

- `modules/s3_bucket/` — one bucket per call: SSE-S3 encryption, versioning, public-access block, optional expiry lifecycle rule, optional access-logging target.
- `modules/iam_role/` — one role + one inline policy per call.
- `envs/local/` — wires both modules via `for_each` over `locals.domains` / `locals.iam_roles` (one map entry = one bucket or role, not a copy-pasted resource block per domain).
- `policies/*.json` — the actual IAM policy documents, as literal, reviewable JSON (S3 ARNs don't include account/region, so they're static and don't need `terraform apply` to read). `data_engineer` is scoped to the `*-data-landing`/`*-data-curated` naming convention (not truly `*`); `finance_analyst` is scoped to exactly `finance-data-curated`.
- `scripts/lint.sh` — `terraform fmt -check`, `terraform validate` per environment, `tfsec` if installed.

## part2_pipeline/

- `seed/seed_transactions.py` — Faker-generated daily transactions, deterministic malformed-record injection (1 missing `transaction_id`, 1 negative `amount`, 1 duplicated `transaction_id` — one of each failure type the gate checks for, so every check path is actually exercised on a default run, not just implemented), uploaded straight to landing via boto3.
- `quality/quality_gate.py` — reads the raw file with DuckDB, checks PK presence/uniqueness and `amount > 0`, and **routes** (not drops) rows: clean rows to `validated/`, bad rows to `quarantine/` with a `quarantine_reason` column.
- `transform/dbt/` — dbt-duckdb project. Staging model reads only from `validated/`; the mart aggregates daily spend/count by category and writes it straight to curated as partitioned Parquet via dbt-duckdb's `external` materialization. Tests (`unique`, `not_null`, plus a singular `amount > 0` assertion) provide a second, declarative check at the transform boundary — defense in depth on top of the Python gate.
- `pipeline.py` — orchestrates seed → gate → dbt run → dbt test, in order, stopping on first failure.

## docker/

- `Dockerfile` — the `runner` image: `python:3.11-slim` base + Terraform (via HashiCorp's apt repo) + tfsec (pinned to v1.28.14, the same version this repo was verified against) + the pip packages from `requirements.txt`. Nothing project-specific is baked in beyond dependencies — the actual code is mounted in at `/workspace` via the `runner` service's `volumes:` in `docker-compose.yml`, not copied into the image, so editing a `.tf` or `.py` file doesn't require a rebuild.
- `run_all.sh` — what the `runner` container actually executes: `terraform apply`, then copies `profiles.yml.example` to `profiles.yml` if it's not already there, then runs `pipeline.py`. This is the containerized equivalent of `make up`'s native sequence.

## Trade-offs / design decisions

- **LocalStack over real AWS free tier**: zero cloud-account setup, fully reproducible on any machine. Trade-off: no live IAM enforcement testing (see caveat above) and no realistic cross-account/network behavior.
- **Plain Python orchestrator over Airflow/Dagster**: this is a 4-step, non-branching, run-once-a-day DAG. Standing up a scheduler for that inside a 3–4hr window would trade "clean execution" for "impressive-looking infra nobody's exercising." Airflow would be the production choice once there are retries, backfills, or cross-pipeline dependencies to manage.
- **DuckDB + dbt over Spark/Polars-only**: DuckDB reads/writes S3 and Parquet natively with no cluster, and dbt gives declarative, testable, documented transformations instead of hand-rolled aggregation scripts — same SQL-first approach used in production.
- **Quarantine as a Python step, not a dbt test**: dbt tests are pass/fail assertions that abort the whole build; the brief asks for bad rows to be quarantined so they don't block or corrupt the pipeline, which needs row-level routing before the transform layer, not a post-hoc assertion.
- **Static IAM policy JSON over dynamically-generated Terraform data sources**: the deliverable explicitly asks for reviewable "IAM policy documents"; since S3 ARNs are region/account-agnostic, static JSON can be both the source of truth and something a reviewer can read without running `terraform apply`.
- **Not built, given the time cap**: cross-account access to marketing's buckets by data_engineer isn't tested end-to-end (no LocalStack IAM enforcement, as above); no incremental/merge logic in dbt (each run does a `--full-refresh`-style overwrite of the mart, fine for a daily batch demo, not for high-volume production); no CI workflow wired up (`.pre-commit-config.yaml` and `.sqlfluff` are in place, ready for a GitHub Actions job to run them on PR).
- **A separate `runner` container instead of one all-in-one image**: LocalStack ships its own official image, and bundling Terraform/Python/dbt into that same image would mean maintaining a fork of it just to add a few packages. Two containers (`localstack` + `runner`) talking over the Docker network is simpler to reason about and keeps LocalStack's image exactly as published upstream.

## tfsec findings and how they were handled

Running `make lint` with tfsec installed surfaces findings across the 5 buckets (4 data buckets + 1 access-log target bucket). None were ignored blindly:

**HIGH — "Bucket does not encrypt data with a customer managed key" (`aws-s3-encryption-customer-key`), all 5 buckets.** Suppressed with an inline `#tfsec:ignore` comment directly above `aws_s3_bucket_server_side_encryption_configuration` in `modules/s3_bucket/main.tf`, not fixed, because fixing it means switching from SSE-S3 to SSE-KMS with a customer-managed key — and the brief explicitly asks for SSE-S3. tfsec is correct that SSE-KMS is the stricter option in general; it's deliberately not what's implemented here, so the finding is documented as an accepted, brief-driven trade-off rather than silently disabled repo-wide.

**MEDIUM — "Bucket does not have logging enabled" (`aws-s3-enable-bucket-logging`).** Fixed for the 4 data buckets for real: a dedicated `finance-data-platform-access-logs` bucket (`envs/local/s3.tf`) receives access logs from all four, via new `logging_enabled`/`logging_target_bucket` parameters on `modules/s3_bucket` (`logging_enabled` is a plain bool, kept separate from the target-bucket reference specifically because `count` can't be conditioned on a value -- like another bucket's not-yet-created id -- that's unknown until apply) and a log-delivery bucket policy (`policies/access_log_bucket_policy.json`) granting the `logging.s3.amazonaws.com` service principal write access, the standard modern (non-ACL) pattern for S3 server access logging.

The log bucket itself still trips this same finding, and that one's suppressed rather than fixed -- a log bucket logging itself is a self-referencing loop, which AWS itself advises against, so `logging_enabled` is deliberately left at its default `false` for `module.access_log_bucket`. The `#tfsec:ignore:aws-s3-enable-bucket-logging` comment sits on the shared `aws_s3_bucket` resource in `modules/s3_bucket/main.tf`, which is instantiated by every bucket in this project -- tfsec's ignore comments apply per HCL block, not per module instance, so there's no way to scope the suppression to only the log bucket. In practice this doesn't currently hide anything real (the 4 data buckets already pass because they have their own logging config attached), but it's worth knowing: if a future bucket gets added to this module and its author forgets to set `logging_enabled = true`, this ignore comment will silently mask that regression instead of tfsec catching it. Flagged here rather than pretending the suppression is perfectly scoped.

Caveat consistent with the IAM-enforcement one already noted above: S3 access log delivery is a background process performed by AWS's own infrastructure, not something the S3 API itself does synchronously — LocalStack's free tier almost certainly accepts the `aws_s3_bucket_logging` configuration (so `terraform apply` and tfsec are both satisfied) without actually running the delivery mechanism behind it. So don't expect to see real log files show up under `finance-data-platform-access-logs/` locally; the Terraform is correct and would work against real AWS, it just can't be proven end-to-end on LocalStack the way the rest of the pipeline can.

## Known gap: curated buckets have no lifecycle policy

The brief asks for bucket lifecycle policies. Landing buckets have one (`lifecycle_expiration_days = 90` in `envs/local/locals.tf`, wired through `modules/s3_bucket`) — curated buckets currently don't, because `lifecycle_expiration_days` is set to `null` for them (see `domain_buckets` in `locals.tf`). That was a deliberate "curated data is the source of truth, don't auto-delete it" choice, but "no policy at all" is a weaker answer than "a policy that doesn't delete anything." A reviewer checking the requirement literally would mark this incomplete.

**How to fix it**, if/when you want to close this gap:

1. Add a transition (not expiration) variable to `modules/s3_bucket/variables.tf`:
   ```hcl
   variable "lifecycle_transition_days" {
     type    = number
     default = null
   }
   variable "lifecycle_transition_storage_class" {
     type    = string
     default = "STANDARD_IA"
   }
   ```
2. In `modules/s3_bucket/main.tf`, widen the `count` condition on `aws_s3_bucket_lifecycle_configuration.this` to trigger when either `lifecycle_expiration_days` or `lifecycle_transition_days` is set, and add a `dynamic "transition"` block alongside the existing `dynamic "expiration"`/plain `expiration` block, driven by `var.lifecycle_transition_days`.
3. In `envs/local/locals.tf`, give curated buckets `lifecycle_transition_days = 30` (no expiration) and, optionally, give landing buckets a transition too (e.g. 30 days to IA, then expire at 90) so both tiers age out of Standard storage rather than just landing.
4. Re-run `terraform plan` to confirm only the lifecycle resource changes, then `terraform apply`.

This keeps curated data retained indefinitely (nothing gets deleted) while still satisfying "enable bucket lifecycle policies" for both bucket tiers, not just landing.

## Query data via DuckDB
- Install the package `brew install duckdb`
- Run `duckdb finance_data_platform.duckdb -ui`
- Open the new Notebook and run (only for the first session):
```bash
INSTALL httpfs;
LOAD httpfs;

CREATE PERSISTENT SECRET localstack_s3 (
    TYPE s3,
    PROVIDER config,
    KEY_ID 'test',
    SECRET 'test',
    REGION 'us-east-1',
    ENDPOINT 'localhost:4566',
    USE_SSL false,
    URL_STYLE 'path'
);
```
- Then at the next cell query table:
```sql
from finance_data_platform.main_staging.stg_finance__transactions
select
	transaction_id,
	account_id,
	category,
	amount,
	currency,
	merchant,
	transaction_date,
	_loaded_at
limit 100;
```
- `.quit` to exit.
