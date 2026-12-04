-- V3__procedures.sql
DELIMITER $$

CREATE PROCEDURE assign_next_incident(
    IN  p_max_candidates INT,
    OUT p_incident_id    BIGINT,
    OUT p_operator_id    BIGINT,
    OUT p_status         VARCHAR(32)
)
    proc_body: BEGIN
    DECLARE v_incident_id  BIGINT         DEFAULT NULL;
    DECLARE v_operator_id  BIGINT         DEFAULT NULL;
    DECLARE v_cand_op_id   BIGINT         DEFAULT NULL;
    DECLARE v_lat          DECIMAL(9, 6);
    DECLARE v_lng          DECIMAL(9, 6);
    DECLARE v_inc_status   VARCHAR(20);
    DECLARE v_op_status    VARCHAR(20);
    DECLARE v_aging_rate   DECIMAL(10, 4) DEFAULT 15.0000;
    DECLARE v_attempt      INT            DEFAULT 0;
    DECLARE v_done         INT            DEFAULT 0;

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
        END ;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
        BEGIN
            ROLLBACK;
            DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
            SET p_incident_id = NULL;
            SET p_operator_id = NULL;
            SET p_status = 'SQLEXCEPTION';
            RESIGNAL;
        END;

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
    DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators;
    CREATE TEMPORARY TABLE tmp_candidate_operators(
           operator_id BIGINT PRIMARY KEY ,
           distance_m DOUBLE NOT NULL
    ) ENGINE = MEMORY ;

    CALL find_candidate_operators(v_lat, v_lng, COALESCE(p_max_candidates, 5));
    SET v_done = 0 ;
    SET v_operator_id = NULL ;

    OPEN cur_candidates;
    candidate_loop: LOOP
        FETCH cur_candidates INTO v_cand_op_id ;
        IF v_done = 1 THEN
           LEAVE candidate_loop;
        END IF;
        SET v_op_status = NULL;
        SELECT status INTO v_op_status
        FROM operators
        WHERE user_id = v_cand_op_id AND status = 'available'
        FOR UPDATE SKIP LOCKED ;

        IF v_op_status = 'available' THEN
            SET v_operator_id = v_cand_op_id;
            LEAVE candidate_loop;
        END IF;
        SET v_done = 0 ;
    END LOOP candidate_loop ;
    CLOSE cur_candidates ;
    DROP TEMPORARY TABLE IF EXISTS tmp_candidate_operators ;
    IF v_operator_id IS NULL THEN
       ROLLBACK ;
       SET p_status = 'NO_AVAILABLE_OPERATOR';
       LEAVE proc_body;
    END IF ;

    UPDATE incidents
    SET operator_id = v_operator_id,
        status = 'assigned',
        assigned_at = NOW(3)
    WHERE id = v_incident_id ;

    UPDATE operators
    SET status = 'busy'
    WHERE user_id = v_operator_id;

    COMMIT ;

    SET p_incident_id = v_incident_id;
    SET p_operator_id = v_operator_id;
    SET p_status      = 'ASSIGNED';

END proc_body$$

DELIMITER ;