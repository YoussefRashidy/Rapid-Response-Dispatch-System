import argparse
import os
import threading
import mysql.connector


TEST_PREFIX = "m2_test_"


def connect(args):
    return mysql.connector.connect(
        host=args.host,
        port=args.port,
        user=args.user,
        password=args.password,
        database=args.database,
        autocommit=True,
    )


def cleanup(conn):
    cur = conn.cursor()
    cur.execute(
        "DELETE i FROM incidents i JOIN users u ON u.id = i.reporter_id WHERE u.email LIKE %s",
        (f"{TEST_PREFIX}%",),
    )
    cur.execute("DELETE FROM users WHERE email LIKE %s", (f"{TEST_PREFIX}%",))
    cur.close()


def assert_clean_baseline(conn):
    cur = conn.cursor()
    cur.execute("SELECT COUNT(*) FROM incidents WHERE status IN ('pending', 'assigned', 'arrived')")
    inc_count = cur.fetchone()[0]
    cur.execute("SELECT COUNT(*) FROM operators WHERE status IN ('available', 'busy')")
    op_count = cur.fetchone()[0]
    cur.close()
    if inc_count > 0 or op_count > 0:
        raise RuntimeError(
            f"Database has {inc_count} active/pending incidents and {op_count} available/busy operators. "
            "Run against a clean/test database (e.g. dispatch_test) so burst counts stay exact."
        )


def seed_scenario(conn, num_incidents, num_operators):
    cur = conn.cursor()
    cur.execute("INSERT IGNORE INTO severity_weights (severity, weight) VALUES (3, 45.00)")

    cur.execute(
        "INSERT INTO users (role, full_name, email, password_hash) VALUES ('citizen', 'Test Citizen', %s, 'hash')",
        (f"{TEST_PREFIX}citizen@local",),
    )
    citizen_id = cur.lastrowid

    operator_ids = []
    for idx in range(num_operators):
        cur.execute(
            "INSERT INTO users (role, full_name, email, password_hash) VALUES ('operator', %s, %s, 'hash')",
            (f"Test Op {idx}", f"{TEST_PREFIX}op_{idx}@local"),
        )
        op_id = cur.lastrowid
        operator_ids.append(op_id)
        cur.execute(
            "INSERT INTO operators (user_id, status, callsign) VALUES (%s, 'available', %s)",
            (op_id, f"M2T-{idx:03d}"),
        )
        cur.execute(
            "INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at) "
            "VALUES (%s, 31.200000, 29.918000, NOW(3))",
            (op_id,),
        )

    incident_ids = []
    for idx in range(num_incidents):
        cur.execute(
            "INSERT INTO incidents (reporter_id, severity, latitude, longitude, description) "
            "VALUES (%s, 3, 31.200500, 29.918500, %s)",
            (citizen_id, f"{TEST_PREFIX}incident_{idx}"),
        )
        incident_ids.append(cur.lastrowid)

    cur.close()
    return incident_ids, operator_ids


def run_burst(args, threads):
    barrier = threading.Barrier(threads)
    results = []
    lock = threading.Lock()

    def worker():
        conn = connect(args)
        try:
            cur = conn.cursor()
            barrier.wait()
            if args.mode == "stub":
                cur.execute("CALL stub_assign_next_incident(@inc, @op, @st)")
            else:
                cur.execute("CALL assign_next_incident(5, @inc, @op, @st)")
            cur.execute("SELECT @inc, @op, @st")
            row = cur.fetchone()
            cur.close()
            with lock:
                results.append(row)
        except Exception as exc:
            with lock:
                results.append(("ERROR", None, str(exc)))
        finally:
            conn.close()

    workers = [threading.Thread(target=worker) for _ in range(threads)]
    for t in workers:
        t.start()
    for t in workers:
        t.join()
    return results


def verify_invariants(conn, expected_assigned, expected_pending):
    cur = conn.cursor()

    cur.execute("SELECT COUNT(*) FROM incidents WHERE status = 'assigned'")
    assigned = cur.fetchone()[0]
    cur.execute("SELECT COUNT(*) FROM incidents WHERE status = 'pending'")
    pending = cur.fetchone()[0]
    cur.execute("SELECT COUNT(*) FROM operators WHERE status = 'busy'")
    busy = cur.fetchone()[0]

    assert assigned == expected_assigned, f"Expected {expected_assigned} assigned, got {assigned}"
    assert pending == expected_pending, f"Expected {expected_pending} pending, got {pending}"
    assert busy == expected_assigned, f"Expected {expected_assigned} busy operators, got {busy}"

    # Zero double assignments
    cur.execute("""
        SELECT operator_id, COUNT(*)
        FROM incidents
        WHERE status IN ('assigned', 'arrived')
        GROUP BY operator_id
        HAVING COUNT(*) > 1
    """)
    doubles = cur.fetchall()
    assert len(doubles) == 0, f"Double assignments found: {doubles}"

    # Drift Check A: busy operator without active incident
    cur.execute("""
        SELECT o.user_id
        FROM operators o
        WHERE o.status = 'busy'
          AND NOT EXISTS (
              SELECT 1 FROM incidents i
              WHERE i.operator_id = o.user_id AND i.status IN ('assigned', 'arrived')
          )
    """)
    drift_a = cur.fetchall()
    assert len(drift_a) == 0, f"Drift A (busy without incident): {drift_a}"

    # Drift Check B: active incident whose operator is not busy
    cur.execute("""
        SELECT i.id, o.user_id, o.status
        FROM incidents i
        JOIN operators o ON o.user_id = i.operator_id
        WHERE i.status IN ('assigned', 'arrived') AND o.status <> 'busy'
    """)
    drift_b = cur.fetchall()
    assert len(drift_b) == 0, f"Drift B (active incident, non-busy operator): {drift_b}"

    cur.close()


def run_engine_1062_race(args, conn):
    incident_ids, operator_ids = seed_scenario(conn, 2, 1)
    target_op = operator_ids[0]
    barrier = threading.Barrier(2)
    errnos = []
    lock = threading.Lock()

    def racer(inc_id):
        c = connect(args)
        try:
            cur = c.cursor()
            barrier.wait()
            cur.execute(
                "UPDATE incidents SET operator_id = %s, status = 'assigned', assigned_at = NOW(3) WHERE id = %s",
                (target_op, inc_id),
            )
            cur.close()
            with lock:
                errnos.append(0)
        except mysql.connector.Error as exc:
            with lock:
                errnos.append(exc.errno)
        finally:
            c.close()

    t1 = threading.Thread(target=racer, args=(incident_ids[0],))
    t2 = threading.Thread(target=racer, args=(incident_ids[1],))
    t1.start()
    t2.start()
    t1.join()
    t2.join()

    assert sorted(errnos) == [0, 1062], f"Expected [0, 1062] from raw concurrent UPDATE, got {errnos}"


def main():
    parser = argparse.ArgumentParser(description="Concurrency proof tests for dispatch assignments")
    parser.add_argument("--host", default=os.getenv("DB_HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int, default=int(os.getenv("DB_PORT", "3306")))
    parser.add_argument("--user", default=os.getenv("DB_USER", "dispatch"))
    parser.add_argument("--password", default=os.getenv("DB_PASSWORD", "dispatch"))
    parser.add_argument("--database", default=os.getenv("DB_NAME", "dispatch"))
    parser.add_argument("--mode", choices=["stub", "real"], default="stub")
    parser.add_argument("--threads", type=int, default=50)
    args = parser.parse_args()

    conn = connect(args)
    try:
        cleanup(conn)
        assert_clean_baseline(conn)

        print(f"[1/3] Contention test ({args.threads} incidents, {args.threads} operators, {args.threads} threads, mode={args.mode})...")
        seed_scenario(conn, args.threads, args.threads)
        results_1 = run_burst(args, args.threads)
        failed_results = [result for result in results_1 if result[2] != "ASSIGNED"]
        if failed_results:
            print(f"      Thread failures ({len(failed_results)}): {failed_results[:10]}")
        verify_invariants(conn, expected_assigned=args.threads, expected_pending=0)
        print(f"      PASS: {sum(1 for r in results_1 if r[2] == 'ASSIGNED')} assigned, 0 double assignments, 0 drift rows.")
        cleanup(conn)

        print(f"[2/3] Scarcity test ({args.threads} incidents, 5 operators, {args.threads} threads, mode={args.mode})...")
        seed_scenario(conn, args.threads, 5)
        run_burst(args, args.threads)
        verify_invariants(conn, expected_assigned=5, expected_pending=args.threads - 5)
        print(f"      PASS: 5 assigned, {args.threads - 5} pending, 0 double assignments, 0 drift rows.")
        cleanup(conn)

        print("[3/3] Raw InnoDB Error 1062 race test (2 threads forcing same operator_id)...")
        run_engine_1062_race(args, conn)
        print("      PASS: 1 committed, 1 rejected with MySQL Error 1062 (uq_incidents_active_operator).")
    finally:
        cleanup(conn)
        conn.close()


if __name__ == "__main__":
    main()
