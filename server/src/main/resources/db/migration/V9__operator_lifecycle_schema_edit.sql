-- V9__operator_lifecycle_schema_edit.sql
-- Operator lifecycle schema constraints and atomic stored procedures.
-- Expected business outcomes are returned via OUT p_status (matching V3__procedures.sql);
-- unexpected SQL errors roll back and RESIGNAL.

-- =====================================================================
-- 1. Schema updates & integrity constraints
-- =====================================================================

ALTER TABLE operators
    ADD COLUMN pending_off_duty BOOLEAN NOT NULL DEFAULT FALSE AFTER callsign;

ALTER TABLE duty_sessions
    ADD UNIQUE INDEX uq_duty_sessions_one_open (operator_id, (IF(ended_at IS NULL, 1, NULL))),
    ADD CONSTRAINT chk_duty_sessions_time_order CHECK (ended_at IS NULL OR ended_at >= started_at);