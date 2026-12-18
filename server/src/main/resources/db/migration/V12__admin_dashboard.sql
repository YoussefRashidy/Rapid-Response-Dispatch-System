-- V12__admin_dashboard.sql
-- Views behind the admin statistics panel (GET /api/admin/stats) and indexes for the event feed.

-- 1. The numbers that describe this moment. Always exactly one row.
CREATE VIEW v_live_counts AS
SELECT inc.active_incidents,
       inc.waiting_incidents,
       ops.available_units,
       ops.busy_units,
       ops.available_units + ops.busy_units AS on_duty_units
FROM (SELECT COUNT(IF(status IN ('assigned', 'arrived'), 1, NULL)) AS active_incidents,
             COUNT(IF(status = 'pending', 1, NULL))                AS waiting_incidents
      FROM incidents
      WHERE status IN ('pending', 'assigned', 'arrived')) AS inc
         CROSS JOIN
     (SELECT COUNT(IF(status = 'available', 1, NULL)) AS available_units,
             COUNT(IF(status = 'busy', 1, NULL))      AS busy_units
      FROM operators) AS ops;

-- 2. Response time: how long the citizen waited, from the report until the operator arrived.
CREATE VIEW v_response_times AS
SELECT id AS incident_id,
       severity,
       created_at,
       arrived_at,
       TIMESTAMPDIFF(MICROSECOND, created_at, arrived_at) / 1000000.0 AS response_seconds
FROM incidents
WHERE arrived_at IS NOT NULL;

-- 3. Missions: from the assignment until the operator is free again (NULL while active).
CREATE VIEW v_missions AS
SELECT id AS incident_id,
       operator_id,
       assigned_at AS started_at,
       resolved_at AS ended_at
FROM incidents
WHERE assigned_at IS NOT NULL;

-- 4. The feed reads the newest rows of each lifecycle time. With these it reads only one page per
--    event type instead of the whole table: 33 ms -> 0.7 ms at 51,000 incidents
--    (database/perf/feed_results.md).
ALTER TABLE incidents
    ADD INDEX idx_incidents_created_at (created_at),
    ADD INDEX idx_incidents_assigned_at (assigned_at),
    ADD INDEX idx_incidents_arrived_at (arrived_at),
    ADD INDEX idx_incidents_resolved_at (resolved_at);
