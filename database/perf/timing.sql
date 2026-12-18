-- timing.sql
-- ------------------------------------------------------------------
-- Timing procedures for the hot queries. Loaded by run_timing.ps1 into the perf
-- database after the migrations and volume_generator.sql. Don't load it into the dev
-- database: it changes max_location_age_sec there (see below).
--
-- Each procedure runs one hot query many times with different parameters and
-- returns the total time in ms (o_ms) and how many times it ran (o_calls).
-- The SQL is copied from the code that runs it in the app, so the timings are
-- for the real query:
--
--   perf_time_candidates     find_candidate_operators()             V3__procedures.sql
--                            200 calls, at the first 200 pending incidents (by id)
--   perf_time_pending_pick   pending pick in assign_next_incident() V3__procedures.sql
--                            200 calls
--   perf_time_my_incidents   IncidentDao.findByReporter
--                            1,000 calls, generated citizens 1..1000
--   perf_time_active_duty    DutySessionDao.findActiveDutySessionByOperatorId
--                            1,000 calls, generated operators 1..1000
--   perf_time_location_updates  the write in update_location()     V10__operator_lifecycle_procedures.sql
--                            10,000 updates by primary key
--   perf_time_feed_first     DashboardDao.findFeed, first page (51 rows, as the app asks for)
--                            100 calls
--   perf_time_feed_older     DashboardDao.findFeed, pages 1 to 29 days back
--                            100 calls
--   perf_time_response_time  DashboardDao.findResponseTime, last 24 hours
--                            100 calls
--   perf_time_lifecycle      one incident from report to resolve, the write cost of the
--                            four lifecycle time indexes. 2,000 incidents
--
-- "Without index" is measured in two ways:
--   * Our own indexes (idx_current_locations_box, idx_incidents_status and the
--     four lifecycle time indexes from V12) are
--     dropped by run_timing.ps1 and added back afterwards, so the real query or
--     procedure runs unchanged.
--   * Indexes a foreign key depends on can't be dropped while the foreign key
--     exists, so for those p_use_index = 0 adds IGNORE INDEX to the same query:
--     fk_incidents_reporter (incidents.reporter_id) and uq_duty_sessions_one_open
--     (duty_sessions.operator_id). The second comes from V9; MySQL then drops the
--     foreign key's own index fk_duty_sessions_operator because it is redundant.
-- ------------------------------------------------------------------

-- The timing runs take minutes, much longer than the 15-second freshness window.
-- Positions are refreshed once and the window is widened in the perf database only,
-- so the freshness filter still runs but drops nobody halfway through a run.
-- Off-duty operators are still excluded by status.
UPDATE system_config SET config_value = '86400' WHERE config_key = 'max_location_age_sec';
UPDATE current_locations cl
JOIN operators o ON o.user_id = cl.operator_id
SET cl.recorded_at = NOW(3)
WHERE o.status <> 'off_duty';

DROP PROCEDURE IF EXISTS perf_time_candidates;
DROP PROCEDURE IF EXISTS perf_time_pending_pick;
DROP PROCEDURE IF EXISTS perf_time_my_incidents;
DROP PROCEDURE IF EXISTS perf_time_active_duty;
DROP PROCEDURE IF EXISTS perf_time_location_updates;
DROP PROCEDURE IF EXISTS perf_time_feed_first;
DROP PROCEDURE IF EXISTS perf_time_feed_older;
DROP PROCEDURE IF EXISTS perf_time_response_time;
DROP PROCEDURE IF EXISTS perf_time_lifecycle;

DELIMITER $$

-- find_candidate_operators(lat, lng, 5) at the first 200 pending incidents.
CREATE PROCEDURE perf_time_candidates(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_lat, v_lng DECIMAL(9, 6);
    DECLARE v_t0 DATETIME(6);
    DECLARE cur CURSOR FOR
        SELECT latitude, longitude FROM incidents WHERE status = 'pending' ORDER BY id LIMIT 200;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
    CREATE TEMPORARY TABLE tmp_candidate_operators (
        operator_id BIGINT PRIMARY KEY,
        distance_m  DOUBLE NOT NULL
    ) ENGINE = MEMORY;

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    OPEN cur;
    l: LOOP
        FETCH cur INTO v_lat, v_lng;
        IF v_done = 1 THEN LEAVE l; END IF;
        CALL find_candidate_operators(v_lat, v_lng, 5);
        SET v_done = 0;
        SET o_calls = o_calls + 1;
    END LOOP;
    CLOSE cur;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
    DROP TEMPORARY TABLE tmp_candidate_operators;
END$$

-- The pending-incident pick from assign_next_incident(), read only (no lock, no assignment).
CREATE PROCEDURE perf_time_pending_pick(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_id BIGINT;
    DECLARE v_lat, v_lng DECIMAL(9, 6);
    DECLARE v_aging_rate DECIMAL(10, 4);
    DECLARE v_t0 DATETIME(6);

    SELECT CAST(config_value AS DECIMAL(10, 4)) INTO v_aging_rate
    FROM system_config WHERE config_key = 'aging_rate_per_min';

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    WHILE o_calls < 200 DO
        SELECT i.id, i.latitude, i.longitude
        INTO v_id, v_lat, v_lng
        FROM incidents i
                 JOIN severity_weights sw ON i.severity = sw.severity
        WHERE i.status = 'pending'
        ORDER BY (sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0) * v_aging_rate) DESC,
                 i.created_at ASC,
                 i.id ASC
        LIMIT 1;
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- "My incidents" for 1,000 citizens. GROUP_CONCAT(... ORDER BY ...) makes MySQL read
-- and sort every matching row, as the app's list query does.
CREATE PROCEDURE perf_time_my_incidents(IN p_use_index BOOLEAN, OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_reporter BIGINT;
    DECLARE v_n INT;
    DECLARE v_ids TEXT;
    DECLARE v_t0 DATETIME(6);
    DECLARE cur CURSOR FOR
        SELECT id FROM users WHERE email LIKE 'perf\_citizen\_%@perf.local' ORDER BY id LIMIT 1000;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    OPEN cur;
    l: LOOP
        FETCH cur INTO v_reporter;
        IF v_done = 1 THEN LEAVE l; END IF;
        IF p_use_index THEN
            SELECT COUNT(*), GROUP_CONCAT(id ORDER BY created_at DESC, id DESC) INTO v_n, v_ids
            FROM incidents
            WHERE reporter_id = v_reporter;
        ELSE
            SELECT COUNT(*), GROUP_CONCAT(id ORDER BY created_at DESC, id DESC) INTO v_n, v_ids
            FROM incidents IGNORE INDEX (fk_incidents_reporter)
            WHERE reporter_id = v_reporter;
        END IF;
        SET o_calls = o_calls + 1;
    END LOOP;
    CLOSE cur;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- Open duty session lookup for 1,000 operators.
CREATE PROCEDURE perf_time_active_duty(IN p_use_index BOOLEAN, OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_operator BIGINT;
    DECLARE v_session BIGINT;
    DECLARE v_t0 DATETIME(6);
    DECLARE cur CURSOR FOR
        SELECT id FROM users WHERE email LIKE 'perf\_op\_%@perf.local' ORDER BY id LIMIT 1000;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    OPEN cur;
    l: LOOP
        FETCH cur INTO v_operator;
        IF v_done = 1 THEN LEAVE l; END IF;
        SET v_session = NULL;
        IF p_use_index THEN
            SELECT id INTO v_session FROM duty_sessions
            WHERE operator_id = v_operator AND ended_at IS NULL
            ORDER BY started_at DESC LIMIT 1;
        ELSE
            SELECT id INTO v_session FROM duty_sessions IGNORE INDEX (uq_duty_sessions_one_open)
            WHERE operator_id = v_operator AND ended_at IS NULL
            ORDER BY started_at DESC LIMIT 1;
        END IF;
        -- Off-duty operators have no open session; that NOT FOUND sets v_done, so reset it.
        SET v_done = 0;
        SET o_calls = o_calls + 1;
    END LOOP;
    CLOSE cur;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- 10,000 location updates by primary key, the write cost of idx_current_locations_box.
-- They run in one transaction, so the time is index maintenance, not 10,000 disk syncs
-- (those cost the same with or without the index and would hide the difference).
-- The transaction is rolled back, so positions are unchanged for the next round.
CREATE PROCEDURE perf_time_location_updates(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_lo, v_hi, v_id BIGINT;
    DECLARE v_t0 DATETIME(6);

    SELECT MIN(id), MAX(id) INTO v_lo, v_hi FROM users WHERE email LIKE 'perf\_op\_%@perf.local';

    SET o_calls = 0;
    START TRANSACTION;
    SET v_t0 = NOW(6);
    WHILE o_calls < 10000 DO
        -- Pick the operator first: RAND() inside WHERE is re-evaluated for every row,
        -- which turns each update into a full table scan instead of a primary-key lookup.
        SET v_id = v_lo + FLOOR(RAND(o_calls * 7) * (v_hi - v_lo + 1));
        UPDATE current_locations
        SET latitude    = latitude  + (RAND(o_calls * 3) - 0.5) * 0.0004,
            longitude   = longitude + (RAND(o_calls * 5) - 0.5) * 0.0004,
            recorded_at = NOW(3)
        WHERE operator_id = v_id;
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
    ROLLBACK;
END$$

-- The newest page of the admin event feed.
CREATE PROCEDURE perf_time_feed_first(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_rows INT;
    DECLARE v_oldest DATETIME(3);
    DECLARE v_t0 DATETIME(6);

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    WHILE o_calls < 100 DO
        SELECT COUNT(*), MIN(event_at) INTO v_rows, v_oldest FROM (
            SELECT e.type_rank, e.event_at, i.id, i.severity, i.status, i.latitude, i.longitude, o.callsign
            FROM (SELECT * FROM (
                  (SELECT id AS incident_id, created_at AS event_at, 0 AS type_rank FROM incidents
                   WHERE created_at IS NOT NULL ORDER BY created_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, assigned_at AS event_at, 1 AS type_rank FROM incidents
                   WHERE assigned_at IS NOT NULL ORDER BY assigned_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, arrived_at AS event_at, 2 AS type_rank FROM incidents
                   WHERE arrived_at IS NOT NULL ORDER BY arrived_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, resolved_at AS event_at, 3 AS type_rank FROM incidents
                   WHERE resolved_at IS NOT NULL ORDER BY resolved_at DESC, id DESC LIMIT 51)) AS merged
                  ORDER BY event_at DESC, incident_id DESC, type_rank DESC LIMIT 51) AS e
            JOIN incidents i ON i.id = e.incident_id
            LEFT JOIN operators o ON o.user_id = i.operator_id
            ORDER BY e.event_at DESC, e.incident_id DESC, e.type_rank DESC
        ) AS page;
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- "Load older" at 100 different points in the last 30 days of history.
CREATE PROCEDURE perf_time_feed_older(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_rows INT;
    DECLARE v_oldest DATETIME(3);
    DECLARE v_before DATETIME(3);
    DECLARE v_t0 DATETIME(6);

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    WHILE o_calls < 100 DO
        SET v_before = NOW(3) - INTERVAL (1440 + FLOOR(RAND(o_calls * 11) * 40320)) MINUTE;
        SELECT COUNT(*), MIN(event_at) INTO v_rows, v_oldest FROM (
            SELECT e.type_rank, e.event_at, i.id, i.severity, i.status, i.latitude, i.longitude, o.callsign
            FROM (SELECT * FROM (
                  (SELECT id AS incident_id, created_at AS event_at, 0 AS type_rank FROM incidents
                   WHERE created_at <= v_before AND (created_at < v_before OR id < 0) ORDER BY created_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, assigned_at AS event_at, 1 AS type_rank FROM incidents
                   WHERE assigned_at <= v_before AND (assigned_at < v_before OR id < 0) ORDER BY assigned_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, arrived_at AS event_at, 2 AS type_rank FROM incidents
                   WHERE arrived_at <= v_before AND (arrived_at < v_before OR id < 0) ORDER BY arrived_at DESC, id DESC LIMIT 51)
                  UNION ALL
                  (SELECT id AS incident_id, resolved_at AS event_at, 3 AS type_rank FROM incidents
                   WHERE resolved_at <= v_before AND (resolved_at < v_before OR id < 0) ORDER BY resolved_at DESC, id DESC LIMIT 51)) AS merged
                  ORDER BY event_at DESC, incident_id DESC, type_rank DESC LIMIT 51) AS e
            JOIN incidents i ON i.id = e.incident_id
            LEFT JOIN operators o ON o.user_id = i.operator_id
            ORDER BY e.event_at DESC, e.incident_id DESC, e.type_rank DESC
        ) AS page;
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- Average, minimum and maximum response time of the last 24 hours.
CREATE PROCEDURE perf_time_response_time(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_avg, v_min, v_max DOUBLE;
    DECLARE v_arrived INT;
    DECLARE v_t0 DATETIME(6);

    SET o_calls = 0;
    SET v_t0 = NOW(6);
    WHILE o_calls < 100 DO
        SELECT AVG(response_seconds), MIN(response_seconds), MAX(response_seconds), COUNT(*)
        INTO v_avg, v_min, v_max, v_arrived
        FROM v_response_times
        WHERE arrived_at >= NOW(3) - INTERVAL 24 HOUR AND arrived_at < NOW(3);
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
END$$

-- Reports, assigns, arrives and resolves 2,000 incidents one at a time, so one call is one whole
-- incident. Each one gets its own operator: reusing one operator would pile up deleted entries
-- for the same key in uq_incidents_active_operator and hide the cost being measured.
-- One transaction, rolled back, for the same reasons as perf_time_location_updates.
CREATE PROCEDURE perf_time_lifecycle(OUT o_ms DOUBLE, OUT o_calls INT)
BEGIN
    DECLARE v_reporter, v_operator, v_id BIGINT;
    DECLARE v_t0 DATETIME(6);

    SELECT MIN(id) INTO v_reporter FROM users WHERE email LIKE 'perf\_citizen\_%@perf.local';
    SET v_operator = 0;

    SET o_calls = 0;
    START TRANSACTION;
    SET v_t0 = NOW(6);
    WHILE o_calls < 2000 DO
        SELECT user_id INTO v_operator FROM operators
        WHERE user_id > v_operator AND status = 'available' ORDER BY user_id LIMIT 1;
        INSERT INTO incidents (reporter_id, severity, latitude, longitude, description)
        VALUES (v_reporter, 3, 31.200000, 29.910000, 'Timing run');
        SET v_id = LAST_INSERT_ID();
        UPDATE incidents SET operator_id = v_operator, status = 'assigned', assigned_at = NOW(3) WHERE id = v_id;
        UPDATE incidents SET status = 'arrived', arrived_at = NOW(3) WHERE id = v_id;
        UPDATE incidents SET status = 'resolved', resolved_at = NOW(3) WHERE id = v_id;
        SET o_calls = o_calls + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
    ROLLBACK;
END$$

DELIMITER ;
