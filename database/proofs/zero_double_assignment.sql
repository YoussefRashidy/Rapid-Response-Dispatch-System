-- Returns any operator holding more than one active ('assigned' or 'arrived') incident.
-- Expected result: 0 rows.
SELECT
    operator_id,
    COUNT(*) AS active_incident_count,
    GROUP_CONCAT(id ORDER BY id) AS incident_ids
FROM incidents
WHERE status IN ('assigned', 'arrived')
GROUP BY operator_id
HAVING COUNT(*) > 1;
