select
    connection_id,
    count(*) as event_count
from {{ source('fivetran_metadata', 'log') }}
where connection_id is not null
group by connection_id
