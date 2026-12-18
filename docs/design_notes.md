# Phase 1 Design Notes

## 1. Schema Design (Slice 5)

Seven tables, in third normal form. Each one holds one kind of fact, and anything that changes at a different rate from the rest gets its own table:

| Table | Holds | Why it is separate |
|---|---|---|
| `users` | Every account: `role` (`citizen`, `operator`, `admin`), name, unique email, password hash | One login path for all roles. People choose citizen or operator when they sign up; admins exist only in the seed data |
| `operators` | One row per operator, keyed by `user_id`: `status` (`off_duty`, `available`, `busy`), unique `callsign`, `pending_off_duty` | Fields only operators have. The trigger `trg_operators_check_role` rejects a row whose user is not an operator. `status` is what dispatch locks and filters on |
| `incidents` | A report and its whole lifecycle: reporter, severity, position, `status` (`pending`, `assigned`, `arrived`, `resolved`), the assigned `operator_id` and the four lifecycle timestamps | The single source of truth for assignments (section 3). History stays in the same table: a resolved incident keeps its operator and times |
| `current_locations` | One row per operator: latest `latitude`, `longitude`, `recorded_at` | GPS pings arrive every few seconds. Keeping them off `operators` means a location write never touches the row dispatch locks. Only the latest position is kept; we chose not to store a location history |
| `duty_sessions` | One row per shift: `started_at`, `ended_at` (`NULL` while open) | Shift history for reporting. V9 allows only one open session per operator (`uq_duty_sessions_one_open`) and requires `ended_at >= started_at` |
| `severity_weights` | Severity 1-5 and its priority weight | A lookup table, so `incidents.severity` is a foreign key and weights can be retuned without touching code (section 2) |
| `system_config` | Key-value tunables: aging rate, search radii, location freshness, candidate count | Operational settings change without a deploy |

**Keys and deletes.** Surrogate `BIGINT` keys everywhere except the 1-to-1 extensions (`operators`, `current_locations`), which reuse the parent's key, so the relationship cannot become 1-to-many by mistake. Deleting a user cascades to their operator profile, position and shifts, but an operator with incidents cannot be deleted (`ON DELETE RESTRICT`), so incident history never loses its operator.

**Redundancy we accept on purpose.** `operators.status` repeats what the incidents imply (busy means one active incident). It is kept because dispatch must filter and lock available operators cheaply, and `drift_checks.sql` proves the two agree (section 3). `incidents.active_operator_id` is a generated column, so it cannot drift.

**Types.** All eight timestamp columns are `DATETIME(3)`: aging and response times need sub-second order, and same-second reports must not tie. Times are written with the database clock `NOW(3)`, never from Java, so comparisons such as the 15-second freshness check use one clock. Every database session runs in UTC, and the API returns times in UTC with a `Z`. Coordinates are `DECIMAL(9,6)` (about 0.1 m), bounded by `CHECK` constraints. Closed sets of values (`role`, `status`) are `ENUM`s.

## 2. Priority Formula & Assignment Engine (Slice 1)

### The formula

```
effective_priority = severity_weight + aging_rate_per_min × minutes_waiting
```

`severity_weight` comes from `severity_weights` and `aging_rate_per_min` from `system_config`. The seeded values (`V2__seed_priority_config.sql`) are:

| Severity | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|
| Weight | 10 | 25 | 45 | 70 | 100 |

with an aging rate of 25 points per minute. Ties go to the older incident (`created_at`), then the lower `id`, so the order is always fully determined.

**Why these numbers.** The gaps between levels (15, 20, 25, 30) grow with severity, so the more urgent of two incidents that arrive close together goes first, and critical ones stand out most. Aging guarantees that nothing waits forever: an incident gains 25 points a minute, so a severity-1 report overtakes a brand-new severity-2 after 36 seconds, and overtakes even a brand-new severity-5 after 3.6 minutes ((100 - 10) / 25). We chose the rate for the load test, where the backlog lasts about 7 to 8 minutes: at a slow rate such as 1.5 points a minute, an incident would gain only 12 points in that time and aging would hardly change the order. The ratio between the weight gaps and the aging rate sets the trade-off between urgency and fairness, and both are data, so they can be tuned without code.

**Computed, never stored.** The priority is calculated in the query at the moment of the pick, from `created_at` and `NOW(3)`. A stored score would need a job to update every pending row every minute and would always be slightly stale. The cost is that the sort cannot use an index. `idx_incidents_status` narrows the work to pending incidents, which stay a small share of all incidents. With 51,134 incidents of which 1,060 are pending, the pick takes about 15 ms instead of 187 ms (`database/perf/results.md`). The admin queue (`GET /api/admin/queue`) uses the same expression, so it shows exactly the order dispatch follows.

### The assignment engine

`assign_next_incident` (`V3__procedures.sql`) does one assignment per call, in one transaction:

1. Lock the pending incident with the highest priority, skipping incidents other calls have locked (`FOR UPDATE SKIP LOCKED`).
2. Call `find_candidate_operators` for the nearest available operators with a fresh position (section 5).
3. Lock the nearest one that is still available, skipping locked operators. If every candidate is locked, the batch doubles and the search runs again.
4. Set the incident to `assigned` with `assigned_at = NOW(3)`, set the operator to `busy`, and commit.

The procedure reports its outcome in `p_status`: `ASSIGNED`, `NO_PENDING_INCIDENT`, `NO_AVAILABLE_OPERATOR`, `CONTENTION_RETRY_EXCEEDED` or `CONFLICT_1062`. The highest-priority incident gets the nearest operator. This is a greedy rule: simple and predictable, but not a global optimum across all pending incidents.

**When it runs.** `AssignmentTrigger` sweeps every 2 seconds. Up to four workers call the procedure repeatedly until nothing more can be assigned, and back off with random pauses on contention. When an operator goes on duty or resolves an incident, the service also tries a dispatch immediately, so the operator gets their next incident in the same response. A new report is picked up by the next sweep, within about 2 seconds.

**Known limitation.** If the top incident has no available operator within 50 km, the call returns `NO_AVAILABLE_OPERATOR` and that sweep stops. Lower-priority incidents that do have an operator nearby wait for the next sweep, and keep waiting while the top incident stays unservable.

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

Every operator action is one stored procedure in `V10__operator_lifecycle_procedures.sql`, called from `/api/operators/me/...`. Each runs in one transaction and reports its outcome in an `OUT p_status` code, which `OperatorService` maps to an HTTP response. All times are written with `NOW(3)`.

```
off_duty  --go_on_duty-------------->  available
available --assign_next_incident---->  busy
available --go_off_duty------------->  off_duty
busy      --mark_resolved----------->  available   (normal case)
busy      --mark_resolved----------->  off_duty    (if go_off_duty was requested while busy)
```

| Procedure | What it does | Main outcomes |
|---|---|---|
| `register_operator` | Operator sign-up: creates the user and an `off_duty` operator row in one transaction, with callsign `OP-<user id>` | `REGISTERED`, `DUPLICATE_EMAIL` |
| `promote_to_operator` | Changes a citizen's `role` and creates an `off_duty` operator row | `PROMOTED`, `NOT_A_CITIZEN`, `DUPLICATE_CALLSIGN` |
| `go_on_duty` | Opens a duty session, writes the first position and sets `available` | `ON_DUTY`, `ALREADY_ON_DUTY` |
| `go_off_duty` | If `available`: closes the session and sets `off_duty`. If `busy`: only sets `pending_off_duty` | `OFF_DUTY`, `PENDING_OFF_DUTY` |
| `update_location` | Upserts the operator's row in `current_locations` | `UPDATED`, `OPERATOR_OFF_DUTY` |
| `mark_arrived` | Moves the operator's active incident from `assigned` to `arrived` | `ARRIVED`, `NO_ACTIVE_INCIDENT` |
| `mark_resolved` | Moves it from `arrived` to `resolved`, then frees the operator | `RESOLVED_AVAILABLE`, `RESOLVED_OFF_DUTY`, `NOT_ARRIVED_YET` |

**Going off duty while busy.** An operator who asks to stop mid-incident must not abandon it. `go_off_duty` only records the request in `pending_off_duty`; `mark_resolved` then closes the shift and sets `off_duty` instead of `available`, in the same transaction that resolves the incident. So the operator is never offered a new incident in between.

**Locking.** State changes lock the operator row (`SELECT ... FOR UPDATE`) before reading its status, so a duty change and an assignment cannot interleave. The assignment engine skips a locked operator (`SKIP LOCKED`) instead of waiting. `mark_resolved` locks the incident first and the operator second, the same order as `assign_next_incident`, so the two cannot deadlock each other. `update_location` is the exception. It reads `operators.status` without a lock and writes only `current_locations`, so the most frequent request never waits on dispatch and never blocks it.

**Consistent times.** `mark_arrived` and `mark_resolved` use `GREATEST(NOW(3), previous timestamp)`, and closing a session uses `GREATEST(NOW(3), started_at)`. The `CHECK` constraints on timestamp order (V8, V9) therefore hold even if the clock steps back.

**Dispatch on state change.** After `go_on_duty` and `mark_resolved`, the service immediately tries a dispatch (section 2). If the dispatch picks this operator, the new incident is returned in the same response.

## 5. Spatial Candidate Lookup & Indexing (Slice 4)

`find_candidate_operators(lat, lng, limit)` (`V3__procedures.sql`) returns the nearest available operators whose position is fresh, nearest first, for `assign_next_incident` to try in order.

**Search.** It searches a latitude/longitude box around the incident. One degree of latitude is about 111,320 m, and a degree of longitude shrinks by cos(latitude). The box index `idx_current_locations_box (latitude, longitude, recorded_at)` returns the operators inside the box. Each one is joined to `operators` by primary key to check `status = 'available'`. The exact distance is computed with `ST_Distance_Sphere`, and `HAVING dist <= radius` drops the box corners, so the result is a true circle. Results are ordered by distance, then by `operator_id` for ties. The radius starts at 1,000 m (`candidate_initial_radius_m`) and doubles until enough operators are found or it reaches 50,000 m (`candidate_max_radius_m`). In the benchmark a search needed about 1.5 boxes on average with 60% of operators available, and about 3 with 10%.

**Freshness.** Positions older than `max_location_age_sec` (15 s) are ignored, so an operator whose app stopped sending is not dispatched. `recorded_at` is the last column of the index, so stale rows are dropped inside the index without reading the table. Both sides of the comparison use the database clock (section 1).

**Why a B-tree box and not a spatial index.** We compared three strategies with `database/perf/run_strategy_benchmark.ps1` at 1k, 10k and 100k operators, with 60% and 10% of them available. All three returned the same operators in every setup.

| Operators (60% available) | Full scan | B-tree box | SPATIAL (R-tree) box |
|---|---|---|---|
| 1,000 | 27.7 ms | 7.5 ms | 3.4 ms |
| 10,000 | 274.7 ms | 12.4 ms | 14.4 ms |
| 100,000 | 2,688.1 ms | 66.6 ms | 96.0 ms |

The full scan grows with the fleet. The B-tree box was faster than the spatial index in 5 of 6 setups; spatial won only at the smallest size. The spatial index reads fewer entries, but it stores only the shape, so every hit needs a row read to check `recorded_at`. The B-tree index already contains `recorded_at`, and `operator_id` as the primary key, so the location table is never read. Spatial also needs an extra `POINT` column kept in sync, and it was no cheaper on location writes (0.46 against 0.29 ms per update). Full results: `database/perf/strategy_results.md`.

**Status by join, not by copy.** `status` stays on `operators` and is joined by primary key. Copying it into `current_locations` would let one index filter on it, but every status change would then also write the location row, and the two copies could drift. `STRAIGHT_JOIN` makes MySQL start from the box, not from every available operator.

**Handing results over.** A MySQL procedure cannot read the result set of a procedure it calls. So the caller creates `tmp_candidate_operators (operator_id, distance_m)` and the search fills it from a cursor, one row at a time. An `INSERT ... SELECT` would be one statement, but under `REPEATABLE READ` it locks every location row it reads and would block GPS updates. The cursor's plain `SELECT` is a consistent read with no locks. That is safe, because the caller locks the operator it picks and re-checks `available` (section 3).

### Indexes for the hot queries

We added an index only where a frequent query needed one, and proved each one with `EXPLAIN ANALYZE` and timings on generated data: 100,012 operators and 51,134 incidents, from `database/perf/volume_generator.sql`. Reproduce with `database/perf/run_timing.ps1`; results in `database/perf/results.md`.

| Query | Index | With | Without |
|---|---|---|---|
| Nearest operators | `current_locations (latitude, longitude, recorded_at)` (added) | 32.9 ms | 104.4 ms |
| Pending pick | `incidents (status)` (added) | 15.3 ms | 187.0 ms |
| A citizen's incidents | foreign-key index on `incidents.reporter_id` | 0.29 ms | 37.1 ms |
| Open duty session | `uq_duty_sessions_one_open` (V9) | 0.26 ms | 115.3 ms |

The write cost is small: a location update takes 0.26 ms with the box index against 0.21 ms without. We deliberately did not add `incidents (status, created_at)`, because the pick sorts on a computed priority, so `created_at` in the index cannot remove the sort. Nor did we add `operators (status)`, because the search reaches operators by primary key.
