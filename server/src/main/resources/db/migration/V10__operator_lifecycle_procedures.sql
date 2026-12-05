-- V10__operator_lifecycle_procedures.sql
-- Atomic stored procedures for the operator lifecycle.
-- Expected business outcomes return via OUT p_status (matching V3__procedures.sql);
-- unexpected SQL errors roll back and RESIGNAL.

DELIMITER $$

-- 1. promote_to_operator
CREATE PROCEDURE promote_to_operator(
    IN  p_user_id  BIGINT,
    IN  p_callsign VARCHAR(50),
    OUT p_status   VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR 1062
BEGIN
ROLLBACK;
SET p_status = 'DUPLICATE_CALLSIGN';
END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
SET p_status = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_status = NULL;

START TRANSACTION;

SELECT role INTO v_role
FROM users
WHERE id = p_user_id
    FOR UPDATE;

IF v_role IS NULL THEN
        ROLLBACK;
        SET p_status = 'USER_NOT_FOUND';
        LEAVE proc_body;
END IF;

    IF v_role <> 'citizen' THEN
        ROLLBACK;
        SET p_status = 'NOT_A_CITIZEN';
        LEAVE proc_body;
END IF;

UPDATE users
SET role = 'operator'
WHERE id = p_user_id;

INSERT INTO operators (user_id, status, callsign, pending_off_duty)
VALUES (p_user_id, 'off_duty', TRIM(p_callsign), FALSE);

COMMIT;
SET p_status = 'PROMOTED';
END proc_body$$

-- 2. go_on_duty
CREATE PROCEDURE go_on_duty(
    IN  p_operator_id BIGINT,
    IN  p_lat         DECIMAL(9, 6),
    IN  p_lng         DECIMAL(9, 6),
    OUT p_session_id  BIGINT,
    OUT p_status      VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE v_now    DATETIME(3);

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR 1062
BEGIN
ROLLBACK;
SET p_session_id = NULL;
        SET p_status     = 'OPEN_SESSION_EXISTS';
END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
SET p_session_id = NULL;
        SET p_status     = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_session_id = NULL;
    SET p_status     = NULL;

START TRANSACTION;

SELECT status INTO v_status
FROM operators
WHERE user_id = p_operator_id
    FOR UPDATE;

IF v_status IS NULL THEN
        ROLLBACK;
        SET p_status = 'OPERATOR_NOT_FOUND';
        LEAVE proc_body;
END IF;

    IF v_status <> 'off_duty' THEN
        ROLLBACK;
        SET p_status = 'ALREADY_ON_DUTY';
        LEAVE proc_body;
END IF;

    SET v_now = NOW(3);

INSERT INTO duty_sessions (operator_id, started_at, ended_at)
VALUES (p_operator_id, v_now, NULL);
SET p_session_id = LAST_INSERT_ID();

INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at)
VALUES (p_operator_id, p_lat, p_lng, v_now)
    ON DUPLICATE KEY UPDATE
                         latitude    = p_lat,
                         longitude   = p_lng,
                         recorded_at = v_now;

UPDATE operators
SET status = 'available', pending_off_duty = FALSE
WHERE user_id = p_operator_id;

COMMIT;
SET p_status = 'ON_DUTY';
END proc_body$$

-- 3. go_off_duty
CREATE PROCEDURE go_off_duty(
    IN  p_operator_id BIGINT,
    OUT p_status      VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE v_now    DATETIME(3);

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
SET p_status = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_status = NULL;

START TRANSACTION;

SELECT status INTO v_status
FROM operators
WHERE user_id = p_operator_id
    FOR UPDATE;

IF v_status IS NULL THEN
        ROLLBACK;
        SET p_status = 'OPERATOR_NOT_FOUND';
        LEAVE proc_body;
END IF;

    IF v_status = 'off_duty' THEN
        ROLLBACK;
        SET p_status = 'ALREADY_OFF_DUTY';
        LEAVE proc_body;
END IF;

    IF v_status = 'busy' THEN
UPDATE operators
SET pending_off_duty = TRUE
WHERE user_id = p_operator_id;

COMMIT;
SET p_status = 'PENDING_OFF_DUTY';
ELSE
        SET v_now = NOW(3);

UPDATE duty_sessions
SET ended_at = GREATEST(v_now, started_at)
WHERE operator_id = p_operator_id
  AND ended_at IS NULL;

UPDATE operators
SET status = 'off_duty', pending_off_duty = FALSE
WHERE user_id = p_operator_id;

COMMIT;
SET p_status = 'OFF_DUTY';
END IF;
END proc_body$$

-- 4. update_location (lock-free read on operators so GPS pings never block dispatch)
CREATE PROCEDURE update_location(
    IN  p_operator_id BIGINT,
    IN  p_lat         DECIMAL(9, 6),
    IN  p_lng         DECIMAL(9, 6),
    OUT p_recorded_at DATETIME(3),
    OUT p_status      VARCHAR(32)
        )
    proc_body: BEGIN
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE v_now    DATETIME(3);

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
        SET p_recorded_at = NULL;
        SET p_status      = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_recorded_at = NULL;
    SET p_status      = NULL;

SELECT status INTO v_status
FROM operators
WHERE user_id = p_operator_id;

IF v_status IS NULL THEN
        SET p_status = 'OPERATOR_NOT_FOUND';
        LEAVE proc_body;
END IF;

    IF v_status = 'off_duty' THEN
        SET p_status = 'OPERATOR_OFF_DUTY';
        LEAVE proc_body;
END IF;

    SET v_now = NOW(3);

INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at)
VALUES (p_operator_id, p_lat, p_lng, v_now)
    ON DUPLICATE KEY UPDATE
                         latitude    = p_lat,
                         longitude   = p_lng,
                         recorded_at = v_now;

SET p_recorded_at = v_now;
    SET p_status      = 'UPDATED';
END proc_body$$

-- 5. mark_arrived
CREATE PROCEDURE mark_arrived(
    IN  p_operator_id BIGINT,
    OUT p_incident_id BIGINT,
    OUT p_arrived_at  DATETIME(3),
    OUT p_status      VARCHAR(32)
        )
    proc_body: BEGIN
    DECLARE v_incident_id BIGINT      DEFAULT NULL;
    DECLARE v_inc_status  VARCHAR(20) DEFAULT NULL;
    DECLARE v_assigned_at DATETIME(3) DEFAULT NULL;
    DECLARE v_now         DATETIME(3);

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
SET p_incident_id = NULL;
        SET p_arrived_at  = NULL;
        SET p_status      = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_incident_id = NULL;
    SET p_arrived_at  = NULL;
    SET p_status      = NULL;

START TRANSACTION;

SELECT id, status, assigned_at
INTO v_incident_id, v_inc_status, v_assigned_at
FROM incidents
WHERE operator_id = p_operator_id
  AND status IN ('assigned', 'arrived')
    LIMIT 1
    FOR UPDATE;

IF v_incident_id IS NULL THEN
        IF NOT EXISTS (SELECT 1 FROM operators WHERE user_id = p_operator_id) THEN
            ROLLBACK;
            SET p_status = 'OPERATOR_NOT_FOUND';
ELSE
            ROLLBACK;
            SET p_status = 'NO_ACTIVE_INCIDENT';
END IF;
        LEAVE proc_body;
END IF;

    IF v_inc_status = 'arrived' THEN
        ROLLBACK;
        SET p_status = 'ALREADY_ARRIVED';
        LEAVE proc_body;
END IF;

    SET v_now = GREATEST(NOW(3), COALESCE(v_assigned_at, NOW(3)));

UPDATE incidents
SET status = 'arrived', arrived_at = v_now
WHERE id = v_incident_id;

COMMIT;

SET p_incident_id = v_incident_id;
    SET p_arrived_at  = v_now;
    SET p_status      = 'ARRIVED';
END proc_body$$

-- 6. mark_resolved (locks incidents before operators to match assign_next_incident)
CREATE PROCEDURE mark_resolved(
    IN  p_operator_id BIGINT,
    OUT p_incident_id BIGINT,
    OUT p_resolved_at DATETIME(3),
    OUT p_status      VARCHAR(32)
        )
    proc_body: BEGIN
    DECLARE v_incident_id      BIGINT      DEFAULT NULL;
    DECLARE v_inc_status       VARCHAR(20) DEFAULT NULL;
    DECLARE v_arrived_at       DATETIME(3) DEFAULT NULL;
    DECLARE v_pending_off_duty TINYINT(1)  DEFAULT 0;
    DECLARE v_now              DATETIME(3);

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
BEGIN
ROLLBACK;
SET p_incident_id = NULL;
        SET p_resolved_at = NULL;
        SET p_status      = 'SQLEXCEPTION';
        RESIGNAL;
END;

    SET p_incident_id = NULL;
    SET p_resolved_at = NULL;
    SET p_status      = NULL;

START TRANSACTION;

SELECT id, status, arrived_at
INTO v_incident_id, v_inc_status, v_arrived_at
FROM incidents
WHERE operator_id = p_operator_id
  AND status IN ('assigned', 'arrived')
    LIMIT 1
    FOR UPDATE;

IF v_incident_id IS NULL THEN
        IF NOT EXISTS (SELECT 1 FROM operators WHERE user_id = p_operator_id) THEN
            ROLLBACK;
            SET p_status = 'OPERATOR_NOT_FOUND';
ELSE
            ROLLBACK;
            SET p_status = 'NO_ACTIVE_INCIDENT';
END IF;
        LEAVE proc_body;
END IF;

    IF v_inc_status = 'assigned' THEN
        ROLLBACK;
        SET p_status = 'NOT_ARRIVED_YET';
        LEAVE proc_body;
END IF;

SELECT pending_off_duty INTO v_pending_off_duty
FROM operators
WHERE user_id = p_operator_id
    FOR UPDATE;

SET v_now = GREATEST(NOW(3), COALESCE(v_arrived_at, NOW(3)));

UPDATE incidents
SET status = 'resolved', resolved_at = v_now
WHERE id = v_incident_id;

IF v_pending_off_duty = 1 THEN
UPDATE duty_sessions
SET ended_at = GREATEST(v_now, started_at)
WHERE operator_id = p_operator_id
  AND ended_at IS NULL;

UPDATE operators
SET status = 'off_duty', pending_off_duty = FALSE
WHERE user_id = p_operator_id;

COMMIT;
SET p_status = 'RESOLVED_OFF_DUTY';
ELSE
UPDATE operators
SET status = 'available', pending_off_duty = FALSE
WHERE user_id = p_operator_id;

COMMIT;
SET p_status = 'RESOLVED_AVAILABLE';
END IF;

    SET p_incident_id = v_incident_id;
    SET p_resolved_at = v_now;
END proc_body$$

DELIMITER ;