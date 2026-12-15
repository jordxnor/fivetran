
{% macro insert_cleaning() %}

{% set source_table = source('bronze', 'test') %}

{% set columns = adapter.get_columns_in_relation(source_table) %}

{% set business_columns = [] %}

{% for col in columns %}
    {% if col.name | lower not in ['_row', '_fivetran_synced'] %}
        {% do business_columns.append(col.name) %}
    {% endif %}
{% endfor %}

{% call statement('insert_cleaning', auto_begin=True) %}

INSERT INTO public."Cleaning"
(
    {% for col in business_columns %}
        {{ adapter.quote(col) }}
        {% if not loop.last %},{% endif %}
    {% endfor %}
)

WITH preparation AS (

    SELECT
        *,

        NULLIF(
            REGEXP_REPLACE(
                customer_id::text,
                '[^0-9]', '', 'g'
            ), ''
        )::integer::text AS _dbt_id_number,

        REGEXP_REPLACE(
            customer_name::text,
            '[^A-Za-z]', '', 'g'
        ) AS _dbt_name_letters,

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

            {{ adapter.quote(col) }}

        {% endif %}

        {% if not loop.last %},{% endif %}

    {% endfor %}

    'Fivetran' as created_by

FROM preparation

WHERE _dbt_id_number IS NOT NULL

{% endcall %}

{% do adapter.commit() %}

{% do log('INSERT into public.Cleaning completed successfully', info=True) %}

{% endmacro %}
