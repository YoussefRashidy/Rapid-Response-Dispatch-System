-- strategy_benchmark.sql
-- ------------------------------------------------------------------
-- Compares three ways to find the nearest available operators (decision log, entry 7):
--
--   A  full scan: exact distance to every fresh, available operator, then sort
--   B  B-tree box: range scan on (latitude, longitude, recorded_at), then exact distance
--      (what find_candidate_operators does)
--   C  SPATIAL (R-tree) box: MBRContains on a POINT column, then exact distance
--
-- Loaded by run_strategy_benchmark.ps1 into its own database (never the dev database).
-- It uses its own small copy of operators and current_locations instead of the
-- migrations because option C needs a POINT column that the real schema does not have,
-- and the fleet size must change between runs (1k, 10k, 100k operators).
--
-- The tables operators and current_locations are created by the runner before each
-- populate() call (DDL is kept out of procedures).
-- ------------------------------------------------------------------

DROP TABLE IF EXISTS bench_seq;
DROP TABLE IF EXISTS bench_incidents;
DROP TABLE IF EXISTS bench_meta;

-- Numbers 1..100000.
CREATE TABLE bench_seq (n INT NOT NULL PRIMARY KEY);
INSERT INTO bench_seq
SELECT a.d + 10 * b.d + 100 * c.d + 1000 * e.d + 10000 * f.d + 1
FROM (SELECT 0 d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) a,
     (SELECT 0 d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) b,
     (SELECT 0 d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) c,
     (SELECT 0 d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) e,
     (SELECT 0 d UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) f;

-- 200 incident positions over the same Alexandria area as volume_generator.sql
-- (lat 31.10-31.32, lng 29.80-30.10). Fixed seeds, so every run searches the same points.
CREATE TABLE bench_incidents (
    id        INT          NOT NULL PRIMARY KEY,
    latitude  DECIMAL(9,6) NOT NULL,
    longitude DECIMAL(9,6) NOT NULL
);
INSERT INTO bench_incidents
SELECT n, ROUND(31.10 + RAND(n * 7) * 0.22, 6), ROUND(29.80 + RAND(n * 13) * 0.30, 6)
FROM bench_seq WHERE n <= 200;

-- Freshness cutoff, fixed at load time so no position goes stale during a long run.
CREATE TABLE bench_meta (cutoff DATETIME(3) NOT NULL);

DROP PROCEDURE IF EXISTS bench_populate;
DROP PROCEDURE IF EXISTS bench_search;
DROP PROCEDURE IF EXISTS bench_updates;

DELIMITER $$

-- p_n operators; p_available share of them available, 3/4 of the rest busy, the rest off duty.
-- 95% of positions are 0-60 s old, 5% are 10 minutes old (stale). Fixed seeds: same data every run.
CREATE PROCEDURE bench_populate(IN p_n INT, IN p_available DOUBLE)
BEGIN
    DELETE FROM bench_meta;
    INSERT INTO bench_meta VALUES (NOW(3) - INTERVAL 2 MINUTE);

    INSERT INTO operators (user_id, status)
    SELECT n,
           CASE WHEN RAND(n) < p_available THEN 'available'
                WHEN RAND(n) < p_available + (1 - p_available) * 0.75 THEN 'busy'
                ELSE 'off_duty' END
    FROM bench_seq WHERE n <= p_n;

    INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at, pt)
    SELECT n, lat, lng,
           IF(RAND(n * 3) < 0.05, NOW(3) - INTERVAL 10 MINUTE, NOW(3) - INTERVAL FLOOR(RAND(n * 5) * 60) SECOND),
           POINT(lng, lat)
    FROM (SELECT n,
                 ROUND(31.10 + RAND(n * 11) * 0.22, 6) AS lat,
                 ROUND(29.80 + RAND(n * 17) * 0.30, 6) AS lng
          FROM bench_seq WHERE n <= p_n) s;
END$$

-- Runs one strategy for incidents p_first..p_last, p_limit operators each.
-- Returns total ms, boxes tried per search (A always 1) and a checksum of the operators found,
-- so the runner can check that A, B and C return the same operators.
-- Radius: starts at 1,000 m and doubles up to 50,000 m, as in find_candidate_operators.
CREATE PROCEDURE bench_search(IN p_variant CHAR(1), IN p_first INT, IN p_last INT, IN p_limit INT,
                              OUT o_ms DOUBLE, OUT o_boxes DOUBLE, OUT o_checksum BIGINT)
BEGIN
    DECLARE v_done INT DEFAULT 0;
    DECLARE v_lat, v_lng DECIMAL(9,6);
    DECLARE v_lat_min, v_lat_max, v_lng_min, v_lng_max DECIMAL(10,6);
    DECLARE v_radius, v_dlat, v_dlng DOUBLE;
    DECLARE v_found INT;
    DECLARE v_sum BIGINT;
    DECLARE v_boxes INT DEFAULT 0;
    DECLARE v_searches INT DEFAULT 0;
    DECLARE v_checksum BIGINT DEFAULT 0;
    DECLARE v_cutoff DATETIME(3);
    DECLARE v_t0 DATETIME(6);
    DECLARE cur CURSOR FOR
        SELECT latitude, longitude FROM bench_incidents WHERE id BETWEEN p_first AND p_last ORDER BY id;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    SELECT cutoff INTO v_cutoff FROM bench_meta;
    SET v_t0 = NOW(6);
    OPEN cur;
    search_loop: LOOP
        FETCH cur INTO v_lat, v_lng;
        IF v_done = 1 THEN LEAVE search_loop; END IF;

        IF p_variant = 'A' THEN
            SELECT COUNT(*), COALESCE(SUM(id), 0) INTO v_found, v_sum FROM (
                SELECT cl.operator_id AS id,
                       ST_Distance_Sphere(POINT(cl.longitude, cl.latitude), POINT(v_lng, v_lat)) AS dist
                FROM current_locations cl IGNORE INDEX (idx_box)
                JOIN operators o ON o.user_id = cl.operator_id
                WHERE o.status = 'available' AND cl.recorded_at > v_cutoff
                ORDER BY dist, id LIMIT p_limit) t;
            SET v_boxes = v_boxes + 1;
        ELSE
            SET v_radius = 1000;
            box_loop: LOOP
                SET v_dlat = v_radius / 111320;
                SET v_dlng = v_dlat / COS(RADIANS(v_lat));
                SET v_lat_min = v_lat - v_dlat - 0.000001;
                SET v_lat_max = v_lat + v_dlat + 0.000001;
                SET v_lng_min = v_lng - v_dlng - 0.000001;
                SET v_lng_max = v_lng + v_dlng + 0.000001;
                IF p_variant = 'B' THEN
                    SELECT COUNT(*), COALESCE(SUM(id), 0) INTO v_found, v_sum FROM (
                        SELECT cl.operator_id AS id,
                               ST_Distance_Sphere(POINT(cl.longitude, cl.latitude), POINT(v_lng, v_lat)) AS dist
                        FROM current_locations cl FORCE INDEX (idx_box)
                        STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
                        WHERE cl.latitude BETWEEN v_lat_min AND v_lat_max
                          AND cl.longitude BETWEEN v_lng_min AND v_lng_max
                          AND cl.recorded_at > v_cutoff
                          AND o.status = 'available'
                        HAVING dist <= v_radius
                        ORDER BY dist, id LIMIT p_limit) t;
                ELSE
                    SELECT COUNT(*), COALESCE(SUM(id), 0) INTO v_found, v_sum FROM (
                        SELECT cl.operator_id AS id,
                               ST_Distance_Sphere(cl.pt, POINT(v_lng, v_lat)) AS dist
                        FROM current_locations cl FORCE INDEX (sidx_pt)
                        STRAIGHT_JOIN operators o ON o.user_id = cl.operator_id
                        WHERE MBRContains(ST_MakeEnvelope(POINT(v_lng_min, v_lat_min), POINT(v_lng_max, v_lat_max)), cl.pt)
                          AND cl.recorded_at > v_cutoff
                          AND o.status = 'available'
                        HAVING dist <= v_radius
                        ORDER BY dist, id LIMIT p_limit) t;
                END IF;
                SET v_boxes = v_boxes + 1;
                IF v_found >= p_limit OR v_radius >= 50000 THEN LEAVE box_loop; END IF;
                SET v_radius = LEAST(v_radius * 2, 50000);
            END LOOP;
        END IF;

        SET v_checksum = v_checksum + v_sum;
        SET v_searches = v_searches + 1;
    END LOOP;
    CLOSE cur;

    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
    SET o_boxes = v_boxes / v_searches;
    SET o_checksum = v_checksum;
END$$

-- p_count location updates by primary key, the same small move every config gets.
-- pt is always kept in sync, so the only difference between configs is which index is maintained.
-- One transaction, rolled back: the time is index maintenance, not disk syncs (as in timing.sql).
CREATE PROCEDURE bench_updates(IN p_count INT, OUT o_ms DOUBLE)
BEGIN
    DECLARE v_i INT DEFAULT 0;
    DECLARE v_n INT;
    DECLARE v_id BIGINT;
    DECLARE v_t0 DATETIME(6);

    SELECT COUNT(*) INTO v_n FROM current_locations;
    START TRANSACTION;
    SET v_t0 = NOW(6);
    WHILE v_i < p_count DO
        SET v_id = 1 + FLOOR(RAND(v_i * 7) * v_n);
        UPDATE current_locations
        SET latitude    = latitude  + (RAND(v_i * 3) - 0.5) * 0.0004,
            longitude   = longitude + (RAND(v_i * 5) - 0.5) * 0.0004,
            recorded_at = NOW(3),
            pt          = POINT(longitude, latitude)
        WHERE operator_id = v_id;
        SET v_i = v_i + 1;
    END WHILE;
    SET o_ms = TIMESTAMPDIFF(MICROSECOND, v_t0, NOW(6)) / 1000;
    ROLLBACK;
END$$

DELIMITER ;
