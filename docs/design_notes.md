# Phase 1 Design Notes

## 1. Schema Design (Slice 5)

TODO (Esraa)

## 2. Priority Formula & Assignment Engine (Slice 1)

TODO (Yousef)

## 3. Double-Assignment Prevention & Concurrency Control (Slice 2 - Mostafa)

### Why Application Checks Fail

Checking `SELECT status FROM operators WHERE user_id = ?` in Java and running `UPDATE incidents` later leaves a check-then-act (TOCTOU) window. Under InnoDB default `REPEATABLE READ`, two concurrent transactions reading an `available` operator both pass the check before either commits an update. Both transactions then assign different incidents to the same operator.

### Defense-in-Depth Locking and Engine Constraint

Concurrency control combines row locking in the stored procedure with a storage-engine constraint on `incidents`:

1. **Row locking with `FOR UPDATE SKIP LOCKED`**: Assignment transactions acquire an exclusive lock on one `pending` incident and one `available` operator. The incident query uses `FOR UPDATE OF i SKIP LOCKED` so concurrent calls claim distinct queue rows without locking the shared severity-weight row. If every current candidate is temporarily locked, the procedure retries briefly; if its nearest operator batch is locked, it widens the candidate set while preserving distance order.
2. **Stored generated column and unique index (`V8__integrity_constraints_and_triggers.sql`)**: `incidents` defines `active_operator_id BIGINT GENERATED ALWAYS AS (CASE WHEN status IN ('assigned', 'arrived') THEN operator_id ELSE NULL END) STORED` with `UNIQUE INDEX uq_incidents_active_operator (active_operator_id)`. Any bug or raw SQL path that attempts to give a second active incident to the same operator fails inside InnoDB with `ERROR 1062 (23000)`. Resolved rows compute `NULL` for `active_operator_id`, and MySQL allows multiple `NULL` entries in a unique index, preserving full assignment history on one table. The operator foreign key uses `ON DELETE RESTRICT`: MySQL disallows `SET NULL` when the foreign-key column is the base of a stored generated column, and restricting deletion also preserves incident attribution.

### Lifecycle, Hijack Prevention, and Row Checks

`V8__integrity_constraints_and_triggers.sql` enforces state validity directly in MySQL:

- **Triggers (`trg_incidents_before_insert`, `trg_incidents_before_update`)**: New incidents must start as `pending` with `operator_id IS NULL`. Status transitions may only advance along `pending -> assigned -> arrived -> resolved`. Once `status <> 'pending'`, `operator_id` cannot be cleared or changed (`ERROR 1644`, `SQLSTATE '45000'`).
- **Row `CHECK` constraints**: Coordinates are bounded (`latitude BETWEEN -90 AND 90`, `longitude BETWEEN -180 AND 180`), `pending` rows require `operator_id IS NULL AND assigned_at IS NULL`, non-pending rows require non-null `operator_id` and `assigned_at`, and timestamps must satisfy `assigned_at <= arrived_at <= resolved_at`.
- **Severity enforcement**: `incidents.severity` uses `fk_incidents_severity` referencing `severity_weights(severity)` (rows 1 to 5), so `V8` avoids adding a duplicate `CHECK` constraint.

### Concurrency Proof & Drift Verification

`tests/concurrency/concurrency_test.py` opens one `mysql.connector` connection per worker thread and releases all 50 threads at the same instant via `threading.Barrier(50)`:

1. **Contention test**: 50 `pending` incidents, 50 `available` operators, 50 threads. Verifies 50 assigned incidents, 50 `busy` operators, and 0 rows from `zero_double_assignment.sql` and `drift_checks.sql`.
2. **Scarcity test**: 50 `pending` incidents, 5 `available` operators, 50 threads. Verifies 5 assigned incidents, 45 remaining `pending`, and 0 double-assignment or drift rows.
3. **Engine Error 1062 race**: 2 threads execute raw `UPDATE incidents` targeting the same `operator_id` simultaneously. Verifies 1 commit and 1 `ERROR 1062`.

The admin endpoint `GET /api/admin/integrity-check` runs the three verification queries (`zero_double_assignment`, busy operator without active incident, active incident with non-busy operator) over `JdbcTemplate`.

### Verification Status (Member 2)

The Docker runner completed on MySQL 8.0.46 with Java 25.0.2. Migrations V1, V2, V3, V4, V6, V7, and V8 applied successfully; V5 was intentionally omitted to keep the concurrency baseline empty. `zero_double_assignment.sql` and `drift_checks.sql` returned zero rows. The rejection proof produced the expected `1062` duplicate-assignment error and two `1644` lifecycle errors.

The real concurrency run passed all scenarios: 50 assignments with 50 operators; 5 assignments and 45 pending incidents with five operators; and one success plus one `1062` rejection in the direct-update race. Maven reported `Tests run: 6, Failures: 0, Errors: 0, Skipped: 0` and `BUILD SUCCESS`. The runner also started the server against the disposable database and confirmed `GET /api/admin/integrity-check` returned HTTP 200 with `healthy=true`.

The runner dropped its generated `dispatch_test_*` database and restored MySQL's original `log_bin_trust_function_creators` value. It left the Compose service running because it was already running before the check began.

## 4. Operator Lifecycle (Slice 3)

TODO (Anas)

## 5. Spatial Candidate Lookup & Indexing (Slice 4)

TODO (Nour)
