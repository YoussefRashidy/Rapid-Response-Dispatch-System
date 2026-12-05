-- Reproducible proof that InnoDB constraints and triggers block:
--   1) Assigning a second active incident to the same operator (ERROR 1062)
--   2) Overwriting operator_id on an active incident (ERROR 1644)
--   3) Skipping a lifecycle state (ERROR 1644)
-- Run with: mysql --force -u dispatch -pdispatch dispatch < database/proofs/constraint_rejects_duplicate.sql

INSERT IGNORE INTO severity_weights (severity, weight) VALUES (3, 45.00);

INSERT INTO users (role, full_name, email, password_hash) VALUES
    ('citizen',  'Proof Citizen',    'proof_citizen@test.local', '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy'),
    ('operator', 'Proof Operator 1', 'proof_op1@test.local',     '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy'),
    ('operator', 'Proof Operator 2', 'proof_op2@test.local',     '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy');

SET @proof_c   = (SELECT id FROM users WHERE email = 'proof_citizen@test.local');
SET @proof_op1 = (SELECT id FROM users WHERE email = 'proof_op1@test.local');
SET @proof_op2 = (SELECT id FROM users WHERE email = 'proof_op2@test.local');

INSERT INTO operators (user_id, status, callsign) VALUES
    (@proof_op1, 'available', 'PROOF-01'),
    (@proof_op2, 'available', 'PROOF-02');

INSERT INTO incidents (reporter_id, severity, latitude, longitude, description)
VALUES (@proof_c, 3, 31.200000, 29.918000, 'Proof incident 1');
SET @proof_inc1 = LAST_INSERT_ID();

INSERT INTO incidents (reporter_id, severity, latitude, longitude, description)
VALUES (@proof_c, 3, 31.201000, 29.919000, 'Proof incident 2');
SET @proof_inc2 = LAST_INSERT_ID();

-- 1. First active assignment succeeds
UPDATE incidents
SET operator_id = @proof_op1, status = 'assigned', assigned_at = NOW(3)
WHERE id = @proof_inc1;

-- 2. Expected FAIL -> ERROR 1062 (23000): Duplicate entry '...' for key 'incidents.uq_incidents_active_operator'
UPDATE incidents
SET operator_id = @proof_op1, status = 'assigned', assigned_at = NOW(3)
WHERE id = @proof_inc2;

-- 3. Expected FAIL -> ERROR 1644 (45000): Cannot reassign or clear operator_id once incident is assigned
UPDATE incidents
SET operator_id = @proof_op2
WHERE id = @proof_inc1;

-- 4. Expected FAIL -> ERROR 1644 (45000): Illegal incident status transition
UPDATE incidents
SET status = 'resolved', resolved_at = NOW(3)
WHERE id = @proof_inc2;

-- Cleanup proof rows
DELETE FROM incidents WHERE id IN (@proof_inc1, @proof_inc2);
DELETE FROM operators WHERE user_id IN (@proof_op1, @proof_op2);
DELETE FROM users WHERE id IN (@proof_c, @proof_op1, @proof_op2);
