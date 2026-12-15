
{{ config(
    materialized='table',
    post_hook='
        INSERT INTO public."Cleaning"
        (
            transaction_id,
            customer_id,
            customer_name
        )
        SELECT
            transaction_id,
            customer_id,
            customer_name
        FROM {{ this }}
        WHERE customer_id IS NOT NULL
    '
) }}

{% set source_table = source('bronze', 'test') %}

{% if execute %}

{% set columns = adapter.get_columns_in_relation(source_table) %}

WITH preparation AS (

    SELECT
        *,

        -- Customer ID preparation
        NULLIF(
            REGEXP_REPLACE(
                customer_id::text,
                '[^0-9]', '', 'g'
            ), ''
        )::integer::text AS _dbt_id_number,

        -- Customer name validation
        REGEXP_REPLACE(
            customer_name::text,
            '[^A-Za-z]', '', 'g'
        ) AS _dbt_name_letters,

        -- Customer name cleaning
        REGEXP_REPLACE(
            REPLACE(
                REGEXP_REPLACE(
                    customer_name::text,
                    '([A-Za-z0-9_]+), *([A-Za-z0-9_]+)',
                    E'\\2 \\1',
                    'g'
                ),
                '@', 'a'
            ),
            '[^A-Za-z ]', '', 'g'
        ) AS _dbt_name_cleaned

    FROM {{ source_table }}

)

SELECT

    {% for col in columns
        if col.name | lower not in
        ['_row', '_fivetran_synced'] %}

        {% if col.name | lower == 'customer_id' %}

            -- Rule 1: Customer ID transformation
            CASE
                WHEN _dbt_id_number IS NULL
                THEN NULL

                ELSE 'CUST-' || LPAD(
                    _dbt_id_number,
                    GREATEST(4, LENGTH(_dbt_id_number)),
                    '0'
                )
            END AS customer_id

        {% elif col.name | lower == 'customer_name' %}

            -- Rule 2: Customer name transformation
            CASE
                WHEN customer_name IS NULL
                    OR LOWER(_dbt_name_letters) IN (
                        '', 'na', 'null', 'unknown'
                    )
                THEN NULL

                ELSE NULLIF(
                    INITCAP(
                        REGEXP_REPLACE(
                            TRIM(_dbt_name_cleaned),
                            ' +', ' ', 'g'
                        )
                    ), ''
                )
            END AS customer_name

        {% else %}

            -- Other columns: As-is mapping
            {{ adapter.quote(col.name) }}

        {% endif %}

        {% if not loop.last %},{% endif %}

    {% endfor %}

FROM preparation

{% else %}

SELECT * FROM {{ source_table }}

{% endif %}
