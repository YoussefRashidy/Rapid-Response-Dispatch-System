-- shortcut: dev/test stub until Nour's find_candidate_operators and Yousef's burst retry fix land on main.
-- Kept outside db/migration/ so Flyway/production migrations are unaffected.

DROP PROCEDURE IF EXISTS stub_assign_next_incident;

DELIMITER $$

CREATE PROCEDURE stub_assign_next_incident(
    OUT p_incident_id BIGINT,
    OUT p_operator_id BIGINT,
    OUT p_status      VARCHAR(32)
)
proc_body: BEGIN
    DECLARE v_incident_id BIGINT DEFAULT NULL;
    DECLARE v_operator_id BIGINT DEFAULT NULL;
    DECLARE v_aging_rate  DECIMAL(10, 4) DEFAULT 15.0000;

    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SET p_incident_id = NULL;
        SET p_operator_id = NULL;
        SET p_status = 'CONFLICT_1062';
    END;

    DECLARE EXIT HANDLER FOR 1213
    BEGIN
        ROLLBACK;
        SET p_incident_id = NULL;
        SET p_operator_id = NULL;
        SET p_status = 'DEADLOCK_1213';
    END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_incident_id = NULL;
        SET p_operator_id = NULL;
        SET p_status = 'SQLEXCEPTION';
        RESIGNAL;
    END;

    SET p_incident_id = NULL;
    SET p_operator_id = NULL;
    SET p_status = 'NO_PENDING_INCIDENT';

    SELECT COALESCE(
        (SELECT CAST(config_value AS DECIMAL(10, 4))
         FROM system_config
         WHERE config_key = 'aging_rate_per_min'
         LIMIT 1),
        15.0000
    ) INTO v_aging_rate;

    START TRANSACTION;

    -- Lock the highest-priority unlocked pending incident without stalling concurrent threads.
    SELECT i.id INTO v_incident_id
    FROM incidents i
    JOIN severity_weights sw ON sw.severity = i.severity
    WHERE i.status = 'pending'
    ORDER BY (sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0) * v_aging_rate) DESC,
             i.created_at ASC,
             i.id ASC
    LIMIT 1
    FOR UPDATE OF i SKIP LOCKED;

    IF v_incident_id IS NULL THEN
        ROLLBACK;
        SET p_status = 'NO_PENDING_INCIDENT';
        LEAVE proc_body;
    END IF;

    -- Lock the first unlocked available operator.
    SELECT o.user_id INTO v_operator_id
    FROM operators o
    WHERE o.status = 'available'
    ORDER BY o.user_id ASC
    LIMIT 1
    FOR UPDATE SKIP LOCKED;

    IF v_operator_id IS NULL THEN
        ROLLBACK;
        SET p_status = 'NO_AVAILABLE_OPERATOR';
        LEAVE proc_body;
    END IF;

    UPDATE incidents
    SET operator_id = v_operator_id,
        status = 'assigned',
        assigned_at = NOW(3)
    WHERE id = v_incident_id;

    UPDATE operators
    SET status = 'busy'
    WHERE user_id = v_operator_id;

    COMMIT;

    SET p_incident_id = v_incident_id;
    SET p_operator_id = v_operator_id;
    SET p_status = 'ASSIGNED';
END proc_body$$

DELIMITER ;

