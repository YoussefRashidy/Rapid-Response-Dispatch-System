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

1. **Row locking with `FOR UPDATE SKIP LOCKED`**: Assignment transactions acquire an exclusive row lock on one `pending` incident and one `available` operator. `SKIP LOCKED` lets concurrent transactions pass over rows already claimed by in-flight transactions instead of blocking in a lock queue or triggering unnecessary lock-wait timeouts.
2. **Stored generated column and unique index (`V8__integrity_constraints_and_triggers.sql`)**: `incidents` defines `active_operator_id BIGINT GENERATED ALWAYS AS (CASE WHEN status IN ('assigned', 'arrived') THEN operator_id ELSE NULL END) STORED` with `UNIQUE INDEX uq_incidents_active_operator (active_operator_id)`. Any bug or raw SQL path that attempts to give a second active incident to the same operator fails inside InnoDB with `ERROR 1062 (23000)`. Resolved rows compute `NULL` for `active_operator_id`, and MySQL allows multiple `NULL` entries in a unique index, preserving full assignment history on one table.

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

TODO (Mostafa): Paste verified 0-row SQL output and `concurrency_test.py --mode real` output after running against Docker MySQL with `find_candidate_operators` merged.

## 4. Operator Lifecycle (Slice 3)

TODO (Anas)

## 5. Spatial Candidate Lookup & Indexing (Slice 4)

TODO (Nour)
