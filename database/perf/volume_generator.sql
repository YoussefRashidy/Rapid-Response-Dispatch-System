-- volume_generator.sql
-- ------------------------------------------------------------------
-- Fills a database with enough data to make index timings meaningful.
--
-- Run it on a FRESH database, after all the migrations, for example:
--   mysql -u root -p dispatch_perf < volume_generator.sql
-- Never run it on the database you use for development. It adds about 110k users.
--
-- Default output (change the SET lines below to resize):
--   10,000 citizens        reporters for the incidents
--   100,000 operators      users (role 'operator') + operators + current_locations
--                          60% available, 10% busy, 30% off_duty
--   ~51,000 incidents      one active incident (assigned/arrived) per busy operator,
--                          40,000 resolved, 1,000 pending
--   ~170,000 duty_sessions an open shift per on-duty operator + one closed shift each
--
-- Everything sits inside the same Alexandria area as V5__seed.sql
-- (lat 31.10 .. 31.32, lng 29.80 .. 30.10).
--
-- The data is consistent, so integrity checks pass on it:
--   * every busy operator has exactly one active incident, and nobody else has one
--   * timestamps follow the lifecycle: created < assigned < arrived < resolved < now
--   * an arrived operator is standing at the incident
--
-- Incidents are inserted as 'pending' and then moved forward with UPDATEs
-- (pending -> assigned -> arrived -> resolved), the same path real incidents take.
-- That keeps the generator working with the integrity triggers and CHECK constraints
-- (V8 on the Concurrency-Proof branch), which only allow new incidents in 'pending'
-- and one step forward at a time.
--
-- The data is deterministic: values come from RAND(n) with a fixed seed per row,
-- so two runs on fresh databases produce the same rows (only NOW() differs).
--
-- Generated accounts use emails ending in @perf.local and the seed's dev password
-- (password123), so they can also be used for API load tests.
--
-- @gen_resolved must not exceed @gen_operators: each resolved incident gets its own
-- operator, so the unique active-operator index never sees two at once.
-- ------------------------------------------------------------------

SET @gen_citizens  = 10000;
SET @gen_operators = 100000;
SET @gen_resolved  = 40000;
SET @gen_pending   = 1000;
SET @status_off    = 'off_duty';
SET @dev_hash      = '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy';

DROP PROCEDURE IF EXISTS perf_generate;

DELIMITER $$

CREATE PROCEDURE perf_generate()
BEGIN
    DECLARE v_max      INT;
    DECLARE v_base     BIGINT;  -- incident ids: active = base + n,
    DECLARE v_res_base BIGINT;  -- resolved = res_base + n,
    DECLARE v_pen_base BIGINT;  -- pending  = pen_base + n

    IF EXISTS (SELECT 1 FROM users WHERE email LIKE '%@perf.local') THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Volume data already present (@perf.local users). Use a fresh database.';
    END IF;
    IF @gen_resolved > @gen_operators OR @gen_operators % 13 = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = '@gen_resolved must not exceed @gen_operators, and @gen_operators must not be a multiple of 13.';
    END IF;

    -- A numbers table 1..max, used by every INSERT below.
    SET v_max = GREATEST(@gen_citizens, @gen_operators, @gen_resolved, @gen_pending);
    SET SESSION cte_max_recursion_depth = v_max + 1;
    DROP TEMPORARY TABLE IF EXISTS perf_seq;
    CREATE TEMPORARY TABLE perf_seq (n INT NOT NULL PRIMARY KEY);
    INSERT INTO perf_seq
    WITH RECURSIVE s (n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM s WHERE n < v_max)
    SELECT n FROM s;

    -- 1. Citizens -----------------------------------------------------
    INSERT INTO users (role, full_name, email, password_hash, phone)
    SELECT 'citizen', CONCAT('Perf Citizen ', n), CONCAT('perf_citizen_', n, '@perf.local'),
           @dev_hash, CONCAT('011', LPAD(n, 8, '0'))
    FROM perf_seq WHERE n <= @gen_citizens;

    DROP TEMPORARY TABLE IF EXISTS perf_citizens;
    CREATE TEMPORARY TABLE perf_citizens (n INT NOT NULL PRIMARY KEY, user_id BIGINT NOT NULL);
    INSERT INTO perf_citizens
    SELECT s.n, u.id FROM perf_seq s
    JOIN users u ON u.email = CONCAT('perf_citizen_', s.n, '@perf.local')
    WHERE s.n <= @gen_citizens;

    -- 2. Operators: user rows first (the role trigger checks them) -----
    INSERT INTO users (role, full_name, email, password_hash, phone)
    SELECT 'operator', CONCAT('Perf Unit ', n), CONCAT('perf_op_', n, '@perf.local'),
           @dev_hash, CONCAT('012', LPAD(n, 8, '0'))
    FROM perf_seq WHERE n <= @gen_operators;

    -- n -> user_id, status and position, decided once so every table agrees.
    DROP TEMPORARY TABLE IF EXISTS perf_ops;
    CREATE TEMPORARY TABLE perf_ops (
        n         INT          NOT NULL PRIMARY KEY,
        user_id   BIGINT       NOT NULL,
        status    VARCHAR(20)  NOT NULL,
        latitude  DECIMAL(9,6) NOT NULL,
        longitude DECIMAL(9,6) NOT NULL,
        KEY (status)
    );
    INSERT INTO perf_ops
    SELECT s.n, u.id,
           CASE WHEN RAND(s.n * 7919) < 0.60 THEN 'available'
                WHEN RAND(s.n * 7919) < 0.70 THEN 'busy'
                ELSE @status_off END,
           ROUND(31.10 + RAND(s.n * 104729) * 0.22, 6),
           ROUND(29.80 + RAND(s.n * 1299709) * 0.30, 6)
    FROM perf_seq s
    JOIN users u ON u.email = CONCAT('perf_op_', s.n, '@perf.local')
    WHERE s.n <= @gen_operators;

    INSERT INTO operators (user_id, status, callsign)
    SELECT user_id, status, CONCAT('PERF-', n) FROM perf_ops;

    -- On-duty positions are a few seconds old; off-duty ones are 1 to 48 hours old.
    INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at)
    SELECT user_id, latitude, longitude,
           IF(status = @status_off,
              NOW(3) - INTERVAL (3600 + FLOOR(RAND(n * 31) * 169200)) SECOND,
              NOW(3) - INTERVAL FLOOR(RAND(n * 31) * 10) SECOND)
    FROM perf_ops;

    -- 3. Duty sessions: open shift for on-duty operators, one closed shift for everyone.
    INSERT INTO duty_sessions (operator_id, started_at, ended_at)
    SELECT user_id, NOW(3) - INTERVAL (1 + FLOOR(RAND(n * 37) * 8)) HOUR, NULL
    FROM perf_ops WHERE status <> @status_off;

    INSERT INTO duty_sessions (operator_id, started_at, ended_at)
    SELECT user_id,
           NOW(3) - INTERVAL (24 + FLOOR(RAND(n * 41) * 24)) HOUR,
           NOW(3) - INTERVAL (24 + FLOOR(RAND(n * 41) * 24)) HOUR + INTERVAL 8 HOUR
    FROM perf_ops;

    -- 4. Incidents -----------------------------------------------------
    -- Severity mix: 1: 30%, 2: 25%, 3: 20%, 4: 15%, 5: 10%.
    -- Ids are set explicitly so each group can be found again for the UPDATEs below
    -- (bulk inserts don't guarantee consecutive AUTO_INCREMENT values).
    SELECT COALESCE(MAX(id), 0) INTO v_base FROM incidents;
    SET v_res_base = v_base + @gen_operators;
    SET v_pen_base = v_res_base + @gen_resolved;

    -- 4a. Resolved history over the last 30 days, each handled by a different operator.
    --     Done before 4b so its operators are free while passing through 'assigned'.
    INSERT INTO incidents (id, reporter_id, severity, latitude, longitude, description, created_at)
    SELECT v_res_base + s.n, c.user_id,
           ELT(1 + (RAND(s.n * 73) >= 0.30) + (RAND(s.n * 73) >= 0.55)
                 + (RAND(s.n * 73) >= 0.75) + (RAND(s.n * 73) >= 0.90), 1, 2, 3, 4, 5),
           ROUND(31.10 + RAND(s.n * 79) * 0.22, 6),
           ROUND(29.80 + RAND(s.n * 83) * 0.30, 6),
           ELT(1 + s.n % 5, 'Traffic collision with injuries', 'Fire reported in a building',
               'Person collapsed on the street', 'Gas leak smell reported', 'Fight in progress'),
           NOW(3) - INTERVAL (7200 + FLOOR(RAND(s.n * 89) * 2584800)) SECOND
    FROM perf_seq s
    JOIN perf_citizens c ON c.n = 1 + (s.n * 7) % @gen_citizens
    WHERE s.n <= @gen_resolved;

    -- (n * 13) % operators gives every n a different operator, because 13 and the
    -- default operator count share no factor.
    UPDATE incidents i
    JOIN perf_ops o ON o.n = 1 + ((i.id - v_res_base) * 13) % @gen_operators
    SET i.operator_id = o.user_id,
        i.status      = 'assigned',
        i.assigned_at = i.created_at + INTERVAL (30 + FLOOR(RAND((i.id - v_res_base) * 61) * 270)) SECOND
    WHERE i.id BETWEEN v_res_base + 1 AND v_res_base + @gen_resolved;

    UPDATE incidents
    SET status     = 'arrived',
        arrived_at = assigned_at + INTERVAL (270 + FLOOR(RAND((id - v_res_base) * 67) * 900)) SECOND
    WHERE id BETWEEN v_res_base + 1 AND v_res_base + @gen_resolved;

    UPDATE incidents
    SET status      = 'resolved',
        resolved_at = arrived_at + INTERVAL (900 + FLOOR(RAND((id - v_res_base) * 71) * 3000)) SECOND
    WHERE id BETWEEN v_res_base + 1 AND v_res_base + @gen_resolved;

    -- 4b. One active incident per busy operator, created 10 to 40 minutes ago.
    --     Odd n stays 'assigned' (on the way) a few hundred metres away.
    --     Even n is 'arrived': the incident is exactly where the operator stands.
    INSERT INTO incidents (id, reporter_id, severity, latitude, longitude, description, created_at)
    SELECT v_base + o.n, c.user_id,
           ELT(1 + (RAND(o.n * 43) >= 0.30) + (RAND(o.n * 43) >= 0.55)
                 + (RAND(o.n * 43) >= 0.75) + (RAND(o.n * 43) >= 0.90), 1, 2, 3, 4, 5),
           IF(o.n % 2 = 0, o.latitude,  ROUND(o.latitude  + (RAND(o.n * 47) - 0.5) * 0.01, 6)),
           IF(o.n % 2 = 0, o.longitude, ROUND(o.longitude + (RAND(o.n * 53) - 0.5) * 0.01, 6)),
           ELT(1 + o.n % 5, 'Traffic collision with injuries', 'Fire reported in a building',
               'Person collapsed on the street', 'Gas leak smell reported', 'Fight in progress'),
           NOW(3) - INTERVAL (600 + FLOOR(RAND(o.n * 59) * 1800)) SECOND
    FROM perf_ops o
    JOIN perf_citizens c ON c.n = 1 + o.n % @gen_citizens
    WHERE o.status = 'busy';

    UPDATE incidents i
    JOIN perf_ops o ON i.id = v_base + o.n
    SET i.operator_id = o.user_id,
        i.status      = 'assigned',
        i.assigned_at = i.created_at + INTERVAL 30 SECOND
    WHERE o.status = 'busy';

    UPDATE incidents
    SET status     = 'arrived',
        arrived_at = created_at + INTERVAL 5 MINUTE
    WHERE id BETWEEN v_base + 1 AND v_base + @gen_operators
      AND (id - v_base) % 2 = 0;

    -- 4c. Pending backlog from the last 30 minutes.
    INSERT INTO incidents (id, reporter_id, severity, latitude, longitude, description, created_at)
    SELECT v_pen_base + s.n, c.user_id,
           ELT(1 + (RAND(s.n * 97) >= 0.30) + (RAND(s.n * 97) >= 0.55)
                 + (RAND(s.n * 97) >= 0.75) + (RAND(s.n * 97) >= 0.90), 1, 2, 3, 4, 5),
           ROUND(31.10 + RAND(s.n * 101) * 0.22, 6),
           ROUND(29.80 + RAND(s.n * 103) * 0.30, 6),
           ELT(1 + s.n % 5, 'Traffic collision with injuries', 'Fire reported in a building',
               'Person collapsed on the street', 'Gas leak smell reported', 'Fight in progress'),
           NOW(3) - INTERVAL FLOOR(RAND(s.n * 107) * 1800) SECOND
    FROM perf_seq s
    JOIN perf_citizens c ON c.n = 1 + (s.n * 11) % @gen_citizens
    WHERE s.n <= @gen_pending;

    DROP TEMPORARY TABLE perf_seq;
    DROP TEMPORARY TABLE perf_citizens;
    DROP TEMPORARY TABLE perf_ops;
END$$

DELIMITER ;

CALL perf_generate();
DROP PROCEDURE perf_generate;

-- Fresh statistics so the optimizer sees the real table sizes.
ANALYZE TABLE users, operators, current_locations, duty_sessions, incidents;

-- Summary
SELECT 'users'             AS table_name, COUNT(*) AS row_count FROM users
UNION ALL SELECT 'operators',         COUNT(*) FROM operators
UNION ALL SELECT 'current_locations', COUNT(*) FROM current_locations
UNION ALL SELECT 'duty_sessions',     COUNT(*) FROM duty_sessions
UNION ALL SELECT 'incidents',         COUNT(*) FROM incidents;

SELECT status, COUNT(*) AS operators FROM operators GROUP BY status ORDER BY status;
SELECT status, COUNT(*) AS incidents FROM incidents GROUP BY status ORDER BY status;
