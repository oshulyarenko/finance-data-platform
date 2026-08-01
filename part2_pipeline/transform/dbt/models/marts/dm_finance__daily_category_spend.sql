{{ config(
    materialized='external',
    location="s3://finance-data-curated/daily_category_spend",
    options={
        "partition_by": "category",
        "format": "parquet",
    },
) }}
-- Note: no `overwrite` option here -- DuckDB's OVERWRITE flag for partitioned
-- COPY output is only implemented for local filesystems, not remote (S3)
-- targets; passing it against an S3 location raises "Not implemented Error:
-- OVERWRITE is not supported for remote file systems". Re-running this model
-- against S3 still replaces the objects at each partition key (S3 PUT is
-- naturally idempotent per key), it just doesn't need/support the explicit
-- flag the way a local-disk target would.

with transactions as (

    select * from {{ ref('stg_finance__transactions') }}

),

daily_category as (

    select
        transaction_date,
        category,
        count(*)              as transaction_count,
        sum(amount)            as total_spend,
        avg(amount)             as avg_transaction_amount

    from transactions
    group by all

)

select * from daily_category
order by transaction_date, category
