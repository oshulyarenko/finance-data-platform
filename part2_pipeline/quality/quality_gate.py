#!/usr/bin/env python3
"""
Data quality gate for raw finance transactions.

Reads the raw CSV seeded into s3://finance-data-landing/transactions/dt=<date>/,
validates each row, and routes it to one of two prefixes in the SAME bucket:

  - transactions/validated/dt=<date>/transactions.csv  (passed all checks)
  - transactions/quarantine/dt=<date>/transactions.csv (failed one or more checks,
    with a `quarantine_reason` column explaining why)

dbt's staging model only ever reads from the `validated/` prefix (see
part2_pipeline/transform/dbt/models/staging), so malformed rows never reach
the curated layer -- they are quarantined here, not silently dropped and not
allowed to corrupt downstream aggregates.

Checks enforced:
  - transaction_id is present (not null / not empty)      -> missing_transaction_id
  - transaction_id is unique within the batch              -> duplicate_transaction_id
  - amount > 0                                              -> non_positive_amount

Usage:
    python3 part2_pipeline/quality/quality_gate.py
    python3 part2_pipeline/quality/quality_gate.py --date 2026-07-31
"""

import argparse
import os
from datetime import date

import duckdb
import pandas as pd


def connect_duckdb() -> duckdb.DuckDBPyConnection:
    con = duckdb.connect()
    con.execute("INSTALL httpfs; LOAD httpfs;")
    con.execute(f"SET s3_endpoint = '{_endpoint_host()}';")
    con.execute("SET s3_use_ssl = false;")
    con.execute("SET s3_url_style = 'path';")
    con.execute(f"SET s3_access_key_id = '{os.environ.get('AWS_ACCESS_KEY_ID', 'test')}';")
    con.execute(f"SET s3_secret_access_key = '{os.environ.get('AWS_SECRET_ACCESS_KEY', 'test')}';")
    con.execute(f"SET s3_region = '{os.environ.get('AWS_DEFAULT_REGION', 'us-east-1')}';")
    return con


def _endpoint_host() -> str:
    # duckdb's s3_endpoint wants host[:port], not a scheme.
    endpoint = os.environ.get("AWS_ENDPOINT_URL", "http://localhost:4566")
    return endpoint.replace("http://", "").replace("https://", "")


def evaluate(df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    reasons = pd.Series([""] * len(df), index=df.index)

    missing_id = df["transaction_id"].isna() | (df["transaction_id"].astype(str).str.strip() == "")
    reasons = reasons.mask(missing_id, reasons + "missing_transaction_id;")

    non_positive = pd.to_numeric(df["amount"], errors="coerce").fillna(0) <= 0
    reasons = reasons.mask(non_positive, reasons + "non_positive_amount;")

    duplicate_id = df["transaction_id"].duplicated(keep="first") & ~missing_id
    reasons = reasons.mask(duplicate_id, reasons + "duplicate_transaction_id;")

    is_bad = reasons != ""
    quarantine_df = df[is_bad].copy()
    quarantine_df["quarantine_reason"] = reasons[is_bad].str.rstrip(";")
    valid_df = df[~is_bad].copy()

    return valid_df, quarantine_df


def write_csv_to_s3(con: duckdb.DuckDBPyConnection, df: pd.DataFrame, bucket: str, key: str) -> None:
    con.register("_df", df)
    con.execute(f"COPY _df TO 's3://{bucket}/{key}' (FORMAT CSV, HEADER true);")
    con.unregister("_df")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bucket", default="finance-data-landing")
    parser.add_argument("--date", default=date.today().isoformat())
    args = parser.parse_args()

    con = connect_duckdb()

    raw_key = f"s3://{args.bucket}/transactions/dt={args.date}/transactions.csv"
    df = con.execute(f"SELECT * FROM read_csv_auto('{raw_key}', ALL_VARCHAR=TRUE)").df()
    df["amount"] = pd.to_numeric(df["amount"], errors="coerce")

    valid_df, quarantine_df = evaluate(df)

    validated_key = f"transactions/validated/dt={args.date}/transactions.csv"
    quarantine_key = f"transactions/quarantine/dt={args.date}/transactions.csv"

    write_csv_to_s3(con, valid_df, args.bucket, validated_key)
    if not quarantine_df.empty:
        write_csv_to_s3(con, quarantine_df, args.bucket, quarantine_key)

    print(f"Quality gate results for dt={args.date}:")
    print(f"  total records:    {len(df)}")
    print(f"  valid (passed):   {len(valid_df)}  -> s3://{args.bucket}/{validated_key}")
    print(f"  quarantined:      {len(quarantine_df)}  -> s3://{args.bucket}/{quarantine_key}")
    if not quarantine_df.empty:
        print("  reasons:")
        for reason, count in quarantine_df["quarantine_reason"].value_counts().items():
            print(f"    - {reason}: {count}")


if __name__ == "__main__":
    main()
