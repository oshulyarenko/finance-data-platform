with source as (

    select * from {{ source('finance_landing', 'transactions') }}

),

renamed as (

    select
        transaction_id::varchar    as transaction_id,
        account_id::varchar        as account_id,
        category::varchar          as category,
        amount::decimal(12, 2)     as amount,
        currency::varchar          as currency,
        merchant::varchar          as merchant,
        transaction_date::date     as transaction_date,
        current_timestamp          as _loaded_at

    from source

)

select * from renamed
