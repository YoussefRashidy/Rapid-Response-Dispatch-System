-- Drift Check A: Operators marked 'busy' who have no active incident. Expected: 0 rows.
SELECT
    o.user_id AS operator_id,
    o.status
FROM operators o
WHERE o.status = 'busy'
  AND NOT EXISTS (
      SELECT 1
      FROM incidents i
      WHERE i.operator_id = o.user_id
        AND i.status IN ('assigned', 'arrived')
  );

-- Drift Check B: Active incidents whose assigned operator is not marked 'busy'. Expected: 0 rows.
SELECT
    i.id AS incident_id,
    i.status AS incident_status,
    o.user_id AS operator_id,
    o.status AS operator_status
FROM incidents i
JOIN operators o ON o.user_id = i.operator_id
WHERE i.status IN ('assigned', 'arrived')
  AND o.status <> 'busy';

