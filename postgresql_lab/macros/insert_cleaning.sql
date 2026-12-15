
{% macro insert_cleaning() %}

{% set source_table = source('bronze', 'test') %}

{% set columns = adapter.get_columns_in_relation(source_table) %}

{% set business_columns = [] %}

-- Extract all business columns

{% for col in columns %}
    {% if col.name | lower not in [
        '_row',
        '_fivetran_synced',
        'created_by'
    ] %}
        {% do business_columns.append(col.name) %}
    {% endif %}
{% endfor %}

{% call statement('insert_cleaning', auto_begin=True) %}

INSERT INTO public."Cleaning"
(
    {% for col in business_columns %}
        {{ adapter.quote(col) }},
    {% endfor %}

    created_by
)

WITH preparation AS (

    SELECT
        *,

        -- Prepare customer ID
        NULLIF(
            REGEXP_REPLACE(
                customer_id::text,
                '[^0-9]', '', 'g'
            ), ''
        )::integer::text AS _dbt_id_number,

        -- Validate customer name
        REGEXP_REPLACE(
            customer_name::text,
            '[^A-Za-z]', '', 'g'
        ) AS _dbt_name_letters,

        -- Prepare customer name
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

    {% for col in business_columns %}

        {% if col | lower == 'customer_id' %}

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

        {% elif col | lower == 'customer_name' %}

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

            -- Other business columns: As-is mapping

            {{ adapter.quote(col) }}

        {% endif %},

    {% endfor %}

    -- Hardcoded value

    'Fivetran' AS created_by

FROM preparation

-- Reject invalid customer ID

WHERE _dbt_id_number IS NOT NULL

{% endcall %}

{% do adapter.commit() %}

{% do log(
    'INSERT into public.Cleaning completed successfully',
    info=True
) %}

{% endmacro %}
