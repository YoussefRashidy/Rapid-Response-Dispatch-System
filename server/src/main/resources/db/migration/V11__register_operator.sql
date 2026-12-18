-- V11__register_operator.sql
-- Operator self sign-up: creates the user and the operator profile in one transaction.
-- The callsign is generated from the user id, so it is unique without asking the operator for one.

DELIMITER $$

CREATE PROCEDURE register_operator(
    IN  p_full_name     VARCHAR(120),
    IN  p_email         VARCHAR(255),
    IN  p_password_hash VARCHAR(255),
    IN  p_phone         VARCHAR(30),
    OUT p_user_id       BIGINT,
    OUT p_status        VARCHAR(32)
)
proc_body: BEGIN
    -- users.email and operators.callsign are both unique, so 1062 alone does not say which one
    -- failed. v_user_created tells them apart.
    DECLARE v_user_created BOOLEAN DEFAULT FALSE;

    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SET p_user_id = NULL;
        SET p_status  = IF(v_user_created, 'DUPLICATE_CALLSIGN', 'DUPLICATE_EMAIL');
    END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_user_id = NULL;
        SET p_status  = 'SQLEXCEPTION';
        RESIGNAL;
    END;

    SET p_user_id = NULL;
    SET p_status  = NULL;

    START TRANSACTION;

    INSERT INTO users (role, full_name, email, password_hash, phone)
    VALUES ('operator', p_full_name, p_email, p_password_hash, p_phone);
    SET p_user_id      = LAST_INSERT_ID();
    SET v_user_created = TRUE;

    INSERT INTO operators (user_id, status, callsign, pending_off_duty)
    VALUES (p_user_id, 'off_duty', CONCAT('OP-', p_user_id), FALSE);

    COMMIT;
    SET p_status = 'REGISTERED';
END proc_body$$

DELIMITER ;
