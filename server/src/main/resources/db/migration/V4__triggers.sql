-- V4__triggers.sql
DELIMITER $$

CREATE TRIGGER trg_operators_check_role
    BEFORE INSERT ON operators
    FOR EACH ROW
BEGIN
    DECLARE v_role VARCHAR(20);

    SELECT role INTO v_role
    FROM users
    WHERE id = NEW.user_id;

    IF v_role IS NULL OR v_role <> 'operator' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Cannot create operator profile: user role must be operator';
END IF;
END$$

DELIMITER ;