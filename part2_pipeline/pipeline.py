#!/usr/bin/env python3
"""
Orchestrator for the finance data pipeline.

Runs, in order: seed -> quality gate -> dbt transform -> dbt test. A plain
Python runner (over Airflow/Dagster) is a deliberate choice for this
4-step, non-branching, run-once-a-day DAG -- see README.md "Trade-offs" for
why a heavier orchestrator wasn't worth the setup time in a 3-4hr build.

Usage:
    python3 part2_pipeline/pipeline.py
    make pipeline
"""

import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
DBT_DIR = "part2_pipeline/transform/dbt"

STEPS = [
    ("Seeding raw transactions", ["python3", "part2_pipeline/seed/seed_transactions.py"]),
    ("Running data quality gate", ["python3", "part2_pipeline/quality/quality_gate.py"]),
    ("Running dbt transform (staging -> curated Parquet)", ["dbt", "run", "--project-dir", DBT_DIR, "--profiles-dir", DBT_DIR]),
    ("Running dbt tests", ["dbt", "test", "--project-dir", DBT_DIR, "--profiles-dir", DBT_DIR]),
]


def main():
    for label, cmd in STEPS:
        print(f"\n=== {label} ===")
        result = subprocess.run(cmd, cwd=REPO_ROOT)
        if result.returncode != 0:
            print(f"\nPipeline stopped: step failed -- {label}", file=sys.stderr)
            sys.exit(result.returncode)

    print("\nPipeline complete.")
    print("Curated output: s3://finance-data-curated/daily_category_spend/category=<...>/*.parquet")


if __name__ == "__main__":
    main()
