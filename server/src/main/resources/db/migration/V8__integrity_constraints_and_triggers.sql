-- V8__integrity_constraints_and_triggers.sql
-- Database-level mutual exclusion, CHECK constraints, and lifecycle triggers on incidents.
ALTER TABLE incidents DROP FOREIGN KEY fk_incidents_operator;

ALTER TABLE incidents
    ADD CONSTRAINT fk_incidents_operator
    FOREIGN KEY (operator_id) REFERENCES operators (user_id);
-- Generated column + UNIQUE index: NULL when resolved so history is preserved, unique per active operator.
-- Its base column cannot participate in an ON DELETE SET NULL foreign key, so preserve incident history with RESTRICT.
ALTER TABLE incidents
    DROP FOREIGN KEY fk_incidents_operator;

ALTER TABLE incidents
    ADD CONSTRAINT fk_incidents_operator
        FOREIGN KEY (operator_id) REFERENCES operators (user_id) ON DELETE RESTRICT;

ALTER TABLE incidents
    ADD COLUMN active_operator_id BIGINT
        GENERATED ALWAYS AS (
            CASE
                WHEN status IN ('assigned', 'arrived') THEN operator_id
                ELSE NULL
            END
        ) STORED,
    ADD UNIQUE INDEX uq_incidents_active_operator (active_operator_id);

-- Severity is already enforced by fk_incidents_severity -> severity_weights(severity).
ALTER TABLE incidents
    ADD CONSTRAINT chk_incidents_lat
        CHECK (latitude BETWEEN -90.000000 AND 90.000000),
    ADD CONSTRAINT chk_incidents_lng
        CHECK (longitude BETWEEN -180.000000 AND 180.000000),
    ADD CONSTRAINT chk_incidents_status_operator
        CHECK (
            (status = 'pending' AND operator_id IS NULL AND assigned_at IS NULL)
            OR
            (status IN ('assigned', 'arrived', 'resolved') AND operator_id IS NOT NULL AND assigned_at IS NOT NULL)
        ),
    ADD CONSTRAINT chk_incidents_timestamps
        CHECK (
            (arrived_at IS NULL OR (assigned_at IS NOT NULL AND arrived_at >= assigned_at))
            AND
            (resolved_at IS NULL OR (arrived_at IS NOT NULL AND resolved_at >= arrived_at))
        );

DELIMITER $$

CREATE TRIGGER trg_incidents_before_insert
    BEFORE INSERT ON incidents
    FOR EACH ROW
BEGIN
    IF NEW.status <> 'pending' OR NEW.operator_id IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'New incidents must start in pending status with NULL operator_id';
    END IF;
END$$

CREATE TRIGGER trg_incidents_before_update
    BEFORE UPDATE ON incidents
    FOR EACH ROW
BEGIN
    IF NEW.status <> OLD.status THEN
        IF NOT (
            (OLD.status = 'pending'  AND NEW.status = 'assigned') OR
            (OLD.status = 'assigned' AND NEW.status = 'arrived')  OR
            (OLD.status = 'arrived'  AND NEW.status = 'resolved')
        ) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Illegal incident status transition';
        END IF;
    END IF;

    IF OLD.status <> 'pending' THEN
        IF NEW.operator_id IS NULL OR NEW.operator_id <> OLD.operator_id THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Cannot reassign or clear operator_id once incident is assigned';
        END IF;
    END IF;
END$$

DELIMITER ;

