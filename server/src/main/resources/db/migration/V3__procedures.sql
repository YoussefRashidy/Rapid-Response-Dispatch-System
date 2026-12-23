-- V3__procedures.sql
-- assign_next_incident
DELIMITER $$

CREATE PROCEDURE assign_next_incident(
    IN  p_max_candidates INT,
    OUT p_incident_id    BIGINT,
    OUT p_operator_id    BIGINT,
    OUT p_status         VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_incident_id        BIGINT         DEFAULT NULL;
    DECLARE v_cand_inc_id        BIGINT         DEFAULT NULL;
    DECLARE v_operator_id        BIGINT         DEFAULT NULL;
    DECLARE v_cand_op_id         BIGINT         DEFAULT NULL;
    DECLARE v_lat                DECIMAL(9, 6);
    DECLARE v_lng                DECIMAL(9, 6);
    DECLARE v_op_status          VARCHAR(20);
    DECLARE v_aging_rate         DECIMAL(10, 4) DEFAULT 15.0000;
    DECLARE v_attempt            INT            DEFAULT 0;
    DECLARE v_done               INT            DEFAULT 0;
    DECLARE v_fetched            INT            DEFAULT 0;
    DECLARE v_incident_limit     INT            DEFAULT 50;
    DECLARE v_incident_limit_max INT            DEFAULT 1600;
    DECLARE v_candidate_limit    INT            DEFAULT 5;
    DECLARE v_candidate_count    INT            DEFAULT 0;

    -- Ordered batch of pending incidents. Plain non-locking read: it holds no row locks,
    -- and the variables (aging rate, limit) are read when the cursor is opened.
    DECLARE cur_incidents CURSOR FOR
SELECT i.id
FROM incidents i
         JOIN severity_weights sw ON i.severity = sw.severity
WHERE i.status = 'pending'
ORDER BY (sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0) * v_aging_rate) DESC,
         i.created_at ASC,
         i.id ASC
    LIMIT v_incident_limit;

DECLARE cur_candidates CURSOR FOR
SELECT operator_id
FROM tmp_candidate_operators
ORDER BY distance_m ASC;

DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    DECLARE EXIT HANDLER FOR 1062
BEGIN
ROLLBACK;
DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
        SET p_incident_id = NULL;
        SET p_operator_id = NULL;
        SET p_status      = 'CONFLICT_1062';
END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
        SET p_incident_id = NULL;
        SET p_operator_id = NULL;
        SET p_status      = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_incident_id = NULL;
    SET p_operator_id = NULL;
    SET p_status      = 'NO_PENDING_INCIDENT';

SELECT CAST(config_value AS DECIMAL(10, 4))
INTO v_aging_rate
FROM system_config
WHERE config_key = 'aging_rate_per_min';

-- ------------------------------------------------------------------
-- Problem 1: pick and lock the highest-priority pending incident.
--
-- Sort once (no locks), then walk the ordered list and lock ONE row at a
-- time by primary key with SKIP LOCKED. The status recheck is required
-- because the list is a snapshot and may be stale by the time we lock.
-- ------------------------------------------------------------------
incident_search_loop: LOOP
        SET v_attempt = v_attempt + 1;
        IF v_attempt > 100 THEN
            SET p_status = 'CONTENTION_RETRY_EXCEEDED';
            LEAVE proc_body;
END IF;

        SET v_incident_id = NULL;
        SET v_fetched     = 0;
        SET v_done        = 0;

        -- Open BEFORE starting the transaction so the sort is a fresh read
        -- outside the transaction's snapshot and takes no locks.
OPEN cur_incidents;
START TRANSACTION;

incident_loop: LOOP
            FETCH cur_incidents INTO v_cand_inc_id;
            IF v_done = 1 THEN
                LEAVE incident_loop;
END IF;
            SET v_fetched = v_fetched + 1;

SELECT i.id, i.latitude, i.longitude
INTO v_incident_id, v_lat, v_lng
FROM incidents i
WHERE i.id = v_cand_inc_id
  AND i.status = 'pending'
    FOR UPDATE SKIP LOCKED;

IF v_incident_id IS NOT NULL THEN
                LEAVE incident_loop;
END IF;

            -- An empty SELECT ... INTO fires NOT FOUND and sets v_done = 1.
            -- Reset it, or the next FETCH would look like an exhausted cursor.
            SET v_done = 0;
END LOOP incident_loop;
CLOSE cur_incidents;

IF v_incident_id IS NOT NULL THEN
            LEAVE incident_search_loop;     -- incident row stays locked, transaction stays open
END IF;

ROLLBACK;

IF v_fetched >= v_incident_limit THEN
            -- Full batch, and every row in it was taken or locked: look deeper next round.
            SET v_incident_limit = LEAST(v_incident_limit * 2, v_incident_limit_max);
ELSE
            -- The batch covered every pending incident at open time.
            IF NOT EXISTS (SELECT 1 FROM incidents WHERE status = 'pending') THEN
                SET p_status = 'NO_PENDING_INCIDENT';
                LEAVE proc_body;
END IF;
            -- Pending incidents exist but others are mid-assignment: back off briefly and retry.
            DO SLEEP(0.01);
END IF;
END LOOP incident_search_loop;

    -- ------------------------------------------------------------------
    -- Problem 2: find and lock the nearest available operator.
    -- ------------------------------------------------------------------
    SET v_candidate_limit = GREATEST(COALESCE(p_max_candidates, 5), 1);

    candidate_search_loop: LOOP
        DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
        CREATE TEMPORARY TABLE tmp_candidate_operators (
            operator_id BIGINT PRIMARY KEY,
            distance_m  DOUBLE NOT NULL
        ) ENGINE = MEMORY;

CALL find_candidate_operators(v_lat, v_lng, v_candidate_limit);
SET v_done        = 0;
        SET v_operator_id = NULL;

OPEN cur_candidates;
candidate_loop: LOOP
            FETCH cur_candidates INTO v_cand_op_id;
            IF v_done = 1 THEN
                LEAVE candidate_loop;
END IF;

            SET v_op_status = NULL;
SELECT status
INTO v_op_status
FROM operators
WHERE user_id = v_cand_op_id
  AND status = 'available'
    FOR UPDATE SKIP LOCKED;

IF v_op_status = 'available' THEN
                SET v_operator_id = v_cand_op_id;
                LEAVE candidate_loop;
END IF;
            SET v_done = 0;
END LOOP candidate_loop;
CLOSE cur_candidates;

IF v_operator_id IS NOT NULL THEN
            LEAVE candidate_search_loop;
END IF;

SELECT COUNT(*) INTO v_candidate_count FROM tmp_candidate_operators;
IF v_candidate_count < v_candidate_limit THEN
            -- Search was exhaustive (fewer rows than the limit) and nobody could be locked.
            DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
ROLLBACK;
SET p_status = 'NO_AVAILABLE_OPERATOR';
            LEAVE proc_body;
END IF;

        SET v_candidate_limit = v_candidate_limit * 2;
END LOOP candidate_search_loop;
    DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;

    -- ------------------------------------------------------------------
    -- Commit the assignment (both rows are locked by this transaction).
    -- ------------------------------------------------------------------
UPDATE incidents
SET operator_id = v_operator_id,
    status      = 'assigned',
    assigned_at = NOW(3)
WHERE id = v_incident_id;

UPDATE operators
SET status = 'busy'
WHERE user_id = v_operator_id;

COMMIT;

SET p_incident_id = v_incident_id;
    SET p_operator_id = v_operator_id;
    SET p_status      = 'ASSIGNED';
END proc_body$$

DELIMITER ;


DELIMITER $$

CREATE PROCEDURE find_candidate_operators(
    IN p_lat   DECIMAL(9, 6),
    IN p_lng   DECIMAL(9, 6),
    IN p_limit INT
)
BEGIN
    DECLARE v_done       INT DEFAULT 0;
    DECLARE v_found      INT DEFAULT 0;
    DECLARE v_op_id      BIGINT;
    DECLARE v_dist       DOUBLE;
    DECLARE v_radius     DOUBLE;
    DECLARE v_max_radius DOUBLE;
    DECLARE v_max_age    INT;
    DECLARE v_cutoff     DATETIME(3);
    DECLARE v_dlat       DOUBLE;
    DECLARE v_dlng       DOUBLE;
    DECLARE v_lat_min    DECIMAL(10, 6);
    DECLARE v_lat_max    DECIMAL(10, 6);
    DECLARE v_lng_min    DECIMAL(10, 6);
    DECLARE v_lng_max    DECIMAL(10, 6);

    -- Variables are read when the cursor is opened, so each OPEN uses the current box.
    DECLARE cur_nearby CURSOR FOR
        SELECT cl.operator_id,
               ST_Distance_Sphere(POINT(cl.longitude, cl.latitude), POINT(p_lng, p_lat)) AS dist
        FROM current_locations cl
                 STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
        WHERE cl.latitude BETWEEN v_lat_min AND v_lat_max
          AND cl.longitude BETWEEN v_lng_min AND v_lng_max
          AND cl.recorded_at >= v_cutoff
          AND o.status = 'available'
        HAVING dist <= v_radius
        ORDER BY dist, cl.operator_id
        LIMIT p_limit;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    IF p_limit IS NULL OR p_limit < 1 THEN
        SET p_limit = 5;
    END IF;

    SELECT COALESCE(MAX(CASE WHEN config_key = 'max_location_age_sec'      THEN CAST(config_value AS UNSIGNED) END), 15),
           COALESCE(MAX(CASE WHEN config_key = 'candidate_initial_radius_m' THEN CAST(config_value AS DECIMAL(12, 2)) END), 1000),
           COALESCE(MAX(CASE WHEN config_key = 'candidate_max_radius_m'     THEN CAST(config_value AS DECIMAL(12, 2)) END), 50000)
    INTO v_max_age, v_radius, v_max_radius
    FROM system_config
    WHERE config_key IN ('max_location_age_sec', 'candidate_initial_radius_m', 'candidate_max_radius_m');

    SET v_cutoff = NOW(3) - INTERVAL v_max_age SECOND;
    SET v_radius = LEAST(v_radius, v_max_radius);

    widen_loop: LOOP
        DELETE FROM tmp_candidate_operators;

        -- 1 degree of latitude is about 111,320 m. A degree of longitude shrinks by cos(latitude).
        -- 1e-6 of padding keeps DECIMAL rounding from cutting off a point on the edge.
        SET v_dlat    = v_radius / 111320;
        SET v_dlng    = LEAST(v_dlat / GREATEST(COS(RADIANS(p_lat)), 0.000001), 360);
        SET v_lat_min = p_lat - v_dlat - 0.000001;
        SET v_lat_max = p_lat + v_dlat + 0.000001;
        SET v_lng_min = p_lng - v_dlng - 0.000001;
        SET v_lng_max = p_lng + v_dlng + 0.000001;

        SET v_found = 0;
        SET v_done  = 0;
        OPEN cur_nearby;
        fetch_loop: LOOP
            FETCH cur_nearby INTO v_op_id, v_dist;
            IF v_done = 1 THEN
                LEAVE fetch_loop;
            END IF;
            INSERT INTO tmp_candidate_operators (operator_id, distance_m) VALUES (v_op_id, v_dist);
            SET v_found = v_found + 1;
        END LOOP fetch_loop;
        CLOSE cur_nearby;

        IF v_found >= p_limit OR v_radius >= v_max_radius THEN
            LEAVE widen_loop;
        END IF;
        SET v_radius = LEAST(v_radius * 2, v_max_radius);
    END LOOP widen_loop;
END$$

DELIMITER ;
