# Concurrency Proof Tests

Verifies InnoDB double-assignment prevention under simultaneous load using `threading.Barrier` and isolated per-thread connections.

## Prerequisites

Install the MySQL Python driver:

```bash
pip install mysql-connector-python
```

Create an isolated test database (or use a clean `dispatch` schema with no active/pending seed incidents) and load `V1` through `V8` in order. For `--mode stub`, also load `stub_procedures.sql`:

```bash
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V1__schema.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V2__seed_priority_config.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V3__procedures.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V4__triggers.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V6__make_current_locations_lat_lng_nullable.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V7__drop_operators_last_seen_at.sql
mysql -u dispatch -pdispatch dispatch_test < server/src/main/resources/db/migration/V8__integrity_constraints_and_triggers.sql
mysql -u dispatch -pdispatch dispatch_test < tests/concurrency/stub_procedures.sql
```

## Run

Run against the dev stub procedure:

```bash
python tests/concurrency/concurrency_test.py --database dispatch_test --mode stub
```

Once `find_candidate_operators` and the burst-safe `assign_next_incident` procedure are merged to `main`, run against the real procedure:

```bash
python tests/concurrency/concurrency_test.py --database dispatch_test --mode real
```

## Scenarios Covered

1. **50-Thread Contention:** 50 pending incidents, 50 available operators, 50 simultaneous threads. Expects 50 assigned, 0 double assignments, 0 drift rows.
2. **Scarcity:** 50 pending incidents, 5 available operators, 50 simultaneous threads. Expects 5 assigned, 45 pending, 0 double assignments, 0 drift rows.
3. **Engine Error 1062 Race:** 2 threads forcing the same `operator_id` on 2 incidents via raw `UPDATE`. Expects 1 commit and 1 `ERROR 1062` from `uq_incidents_active_operator`.
