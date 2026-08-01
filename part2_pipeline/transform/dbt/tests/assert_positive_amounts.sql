-- dbt fails the build if this returns any rows. This re-asserts the
-- amount > 0 rule that quality_gate.py already enforced upstream --
-- belt-and-braces, same pattern as the schema.yml tests on the warehouse
-- layer, applied one layer later at the transform boundary.

select *
from {{ ref('stg_finance__transactions') }}
where amount <= 0
