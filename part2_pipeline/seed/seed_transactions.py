#!/usr/bin/env python3
"""
Seed raw daily finance transactions into s3://finance-data-landing/.

Generates synthetic transaction records with Faker and uploads them as a CSV
partitioned by ingestion date (transactions/dt=YYYY-MM-DD/transactions.csv).
Deliberately injects a small number of malformed records so the downstream
quality gate (part2_pipeline/quality/quality_gate.py) has something to catch:

  - one record with a missing transaction_id
  - one record with a negative amount
  - one record with a transaction_id duplicated from another row

The brief's guidance ("1-2 malformed records, e.g. negative amounts or
missing IDs") doesn't itself produce a duplicate ID, but the gate's PK
uniqueness check needs one to actually exercise -- otherwise that check path
is implemented but never proven on a normal run. Default is therefore 3, one
of each type; use --malformed to dial it down to 2 or 1 if you want to match
the brief's count literally.

Usage:
    python3 part2_pipeline/seed/seed_transactions.py
    python3 part2_pipeline/seed/seed_transactions.py --num-records 1000 --malformed 3
"""

import argparse
import csv
import io
import os
import random
import uuid
from datetime import date, datetime

import boto3
from faker import Faker

CATEGORIES = [
    "Groceries",
    "Utilities",
    "Travel",
    "Software",
    "Payroll",
    "Office Supplies",
    "Marketing",
    "Rent",
]
CURRENCIES = ["AUD", "USD"]


def build_s3_client():
    return boto3.client(
        "s3",
        endpoint_url=os.environ.get("AWS_ENDPOINT_URL", "http://localhost:4566"),
        aws_access_key_id=os.environ.get("AWS_ACCESS_KEY_ID", "test"),
        aws_secret_access_key=os.environ.get("AWS_SECRET_ACCESS_KEY", "test"),
        region_name=os.environ.get("AWS_DEFAULT_REGION", "us-east-1"),
    )


def generate_transactions(fake: Faker, num_records: int, txn_date: date) -> list[dict]:
    records = []
    for _ in range(num_records):
        records.append(
            {
                "transaction_id": str(uuid.uuid4()),
                "account_id": f"acct-{fake.random_int(min=1000, max=1099)}",
                "category": random.choice(CATEGORIES),
                "amount": round(random.uniform(5.0, 2500.0), 2),
                "currency": random.choice(CURRENCIES),
                "merchant": fake.company(),
                "transaction_date": txn_date.isoformat(),
            }
        )
    return records


def inject_malformed_records(records: list[dict], count: int) -> list[dict]:
    """Corrupt `count` random records in place-ish (returns a new list) so the
    quality gate has real, deterministic failures to quarantine:

        1 -> missing transaction_id
        2 -> + negative amount
        3 -> + duplicated transaction_id (exercises the PK-uniqueness check)
    """
    records = list(records)
    if count >= 1 and len(records) > 0:
        idx = random.randrange(len(records))
        records[idx] = {**records[idx], "transaction_id": ""}  # missing PK
    if count >= 2 and len(records) > 1:
        idx = random.randrange(len(records))
        records[idx] = {**records[idx], "amount": -abs(records[idx]["amount"] or 1.0)}
    if count >= 3 and len(records) > 2:
        # Pick two distinct, still-valid rows and give the second one the
        # first one's transaction_id, so a genuine duplicate PK exists.
        candidates = [i for i, r in enumerate(records) if r["transaction_id"]]
        src_idx, dst_idx = random.sample(candidates, 2)
        records[dst_idx] = {**records[dst_idx], "transaction_id": records[src_idx]["transaction_id"]}
    return records


def to_csv_bytes(records: list[dict]) -> bytes:
    buffer = io.StringIO()
    fieldnames = [
        "transaction_id",
        "account_id",
        "category",
        "amount",
        "currency",
        "merchant",
        "transaction_date",
    ]
    writer = csv.DictWriter(buffer, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(records)
    return buffer.getvalue().encode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--num-records", type=int, default=500)
    parser.add_argument("--malformed", type=int, default=3, choices=[0, 1, 2, 3])
    parser.add_argument("--bucket", default="finance-data-landing")
    parser.add_argument(
        "--date",
        default=date.today().isoformat(),
        help="Ingestion date partition (YYYY-MM-DD). Defaults to today.",
    )
    parser.add_argument("--seed", type=int, default=None, help="Random seed for reproducibility.")
    args = parser.parse_args()

    if args.seed is not None:
        random.seed(args.seed)
        Faker.seed(args.seed)

    txn_date = datetime.strptime(args.date, "%Y-%m-%d").date()
    fake = Faker()

    records = generate_transactions(fake, args.num_records, txn_date)
    records = inject_malformed_records(records, args.malformed)
    random.shuffle(records)

    payload = to_csv_bytes(records)
    key = f"transactions/dt={txn_date.isoformat()}/transactions.csv"

    s3 = build_s3_client()
    s3.put_object(Bucket=args.bucket, Key=key, Body=payload, ContentType="text/csv")

    print(
        f"Seeded {len(records)} records "
        f"({args.malformed} deliberately malformed) to "
        f"s3://{args.bucket}/{key}"
    )


if __name__ == "__main__":
    main()
