-- V3__procedures.sql
DELIMITER $$

CREATE PROCEDURE assign_next_incident(
    IN  p_max_candidates INT,
    OUT p_incident_id    BIGINT,
    OUT p_operator_id    BIGINT,
    OUT p_status         VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_incident_id BIGINT         DEFAULT NULL;
    DECLARE v_lat         DECIMAL(9, 6);
    DECLARE v_lng         DECIMAL(9, 6);
    DECLARE v_inc_status  VARCHAR(20);
    DECLARE v_aging_rate  DECIMAL(10, 4) DEFAULT 15.0000;
    DECLARE v_attempt     INT            DEFAULT 0;

    SET p_incident_id = NULL;
    SET p_operator_id = NULL;
    SET p_status      = 'NO_PENDING_INCIDENT';

SELECT CAST(config_value AS DECIMAL(10, 4))
INTO v_aging_rate
FROM system_config
WHERE config_key = 'aging_rate_per_min' ;

pick_highest_priority_incident_loop: LOOP
        SET v_attempt = v_attempt + 1;
        IF v_attempt > 5 THEN
            SET p_status = 'CONTENTION_RETRY_EXCEEDED';
            LEAVE proc_body;
END IF;

        SET v_incident_id = NULL;

SELECT i.id, i.latitude, i.longitude
INTO v_incident_id, v_lat, v_lng
FROM incidents i
         JOIN severity_weights sw ON i.severity = sw.severity
WHERE i.status = 'pending'
ORDER BY (sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0) * v_aging_rate) DESC,
         i.created_at ASC,
         i.id ASC
    LIMIT 1;

IF v_incident_id IS NULL THEN
            SET p_status = 'NO_PENDING_INCIDENT';
            LEAVE proc_body;
END IF;

START TRANSACTION;

SET v_inc_status = NULL;

SELECT status
INTO v_inc_status
FROM incidents
WHERE id = v_incident_id
    FOR UPDATE;

IF v_inc_status = 'pending' THEN
            LEAVE pick_highest_priority_incident_loop;
END IF;

ROLLBACK;
END LOOP pick_highest_priority_incident_loop;

    -- Problem 2 (find and lock nearest available operator) goes here

END proc_body$$

DELIMITER ;