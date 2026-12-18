# Alexandria University
**Faculty of Engineering — Computer and Systems Engineering**  
**Course:** Database Systems

# Design Decision Log
**Project:** Smart Emergency Dispatch Optimization System  
**Deliverable:** Part A: Rapid Response Dispatch — Phase 1

## Team Members

| # | Name | ID |
| :-: | :--- | :--- |
| 1 | Anas Ali | 23010300 |
| 2 | Esraa Abdelhay | 23010276 |
| 3 | Mostafa Fathy | 23010849 |
| 4 | Nour Ahmed Mahmoud | 23010913 |
| 5 | Yousef Ali | 23010999 |

---

## Decision Index by Domain

* **1. Schema, State & Data Integrity:** Entries 1, 3, 10, 11, 15, 19, 25, 27
* **2. Concurrency, Dispatch & Background Processing:** Entries 2, 4, 5, 6, 16
* **3. Spatial Search, Priority & Indexing:** Entries 7, 8, 9, 12, 21, 22, 24, 29
* **4. API Boundaries, Procedures & Verification:** Entries 13, 14, 17, 18, 20, 23, 26, 28

---

## 1. Schema, State & Data Integrity

### Entry 1 — One active incident per operator
> **Owner:** Yousef | **Date:** 2 December 2026

* **Decision:** Enforce one active incident per operator using a generated column (`active_operator_id`), a `UNIQUE` index, and triggers on `incidents`.
* **Context:** Application-level checks race under concurrent dispatch, and two-way foreign keys cause update anomalies.
* **Options Considered:**
    1. **Application locks only:** No schema change; protects only callers that take the lock, so direct SQL or a missed code path can bypass it.
    2. **Separate `assignments` table with filtered uniqueness:** Can keep reassignment history; extra table and join, and MySQL has no filtered indexes, so uniqueness still needs a generated column or functional index.
    3. **Generated column, `UNIQUE` index, and triggers on `incidents`:** Enforced by the database for every writer with no extra join; extra write overhead, trigger logic is less visible, callers must handle error `1062`, and the operator foreign key's referential actions are restricted.
* **Choice & Reason:** **Option 3.** InnoDB rejects duplicates (error `1062`) for any caller, and `NULL` on resolved rows keeps history without extra joins. The operator foreign key uses `ON DELETE RESTRICT` so deleting an operator cannot erase incident attribution.
* **AI Input:** Proposed the template with `INT`; we changed it to `BIGINT` to match `operator_id`. MySQL rejected `ON DELETE SET NULL` because `operator_id` is the base of a stored generated column, so we changed the delete action to `RESTRICT`.

---

### Entry 3 — Canonical incident state
> **Owner:** Yousef | **Date:** 4 December 2026

* **Decision:** Keep canonical state on `incidents` (operator, status, timestamps); `operators.status` is a synced flag.
* **Context:** Updating two tables risks state drift if one path misses an update.
* **Options Considered:**
    1. **Two-way foreign keys:** Direct lookup from either side; both references must be updated together and can disagree.
    2. **Separate `assignments` history table:** Preserves every assignment, including reassignments; extra table, join, and writes, and current state must be derived or kept in sync.
    3. **Single source on `incidents` plus SQL drift checks:** One canonical lifecycle record and no extra join; no reassignment history, and `operators.status` can still drift, which the checks detect but do not prevent.
* **Choice & Reason:** **Option 3.** One lifecycle record and no extra joins; dispatch filters `operators.status` for available. Verified by a drift-check script and an integrity-check endpoint.
* **AI Input:** Generated drift queries using `o.id`; we corrected the join to `o.user_id`.

---

### Entry 10 — Separate live locations table
> **Owner:** Esraa | **Date:** 2 December 2026

* **Decision:** Keep live positions in a separate `current_locations` table, with no location history table.
* **Context:** About 200 location writes per second at 500 operators touch rows that assignment locks with `SKIP LOCKED`, so the nearest operator can be skipped. The brief does not require history.
* **Options Considered:**
    1. **Separate current table:** Writes never lock `operators`; one extra table and a join.
    2. **`lat` and `lng` on `operators`:** Simplest, small collision window.
    3. **Plain read, then lock only the chosen row:** Exact, more procedure logic.
    4. **Also keep a history table:** Replay and debugging, but the heaviest writes and a cleanup plan.
* **Choice & Reason:** **Option 1** and no history table.
* **AI Input:** Pointed out the lock collision and recommended the separate table.

---

### Entry 11 — Duty sessions & functional unique index
> **Owner:** Anas | **Date:** 3 December 2026

* **Decision:** Keep a `duty_sessions` table with one row per on-duty period, enforced by a functional unique index.
* **Context:** Utilization is mission time over duty time. Mission time comes from `incidents`; `operators.status` only says whether an operator is on duty now, and an operator must never hold two open shifts.
* **Options Considered:**
    1. **Sessions table with a MySQL 8 functional unique index `(operator_id, (IF(ended_at IS NULL, 1, NULL)))`:** Accurate, handles repeated toggling, no extra column or FK rewrite.
    2. **Stored generated `active_operator_id` column:** Adds a visible column and forces changing `fk_duty_sessions_operator` from `CASCADE` to `RESTRICT`.
    3. **`duty_started_at` column:** Keeps only the latest session.
* **Choice & Reason:** **Option 1.** `uq_duty_sessions_one_open` rejects duplicate open shifts (error `1062`) while allowing unlimited closed shifts, paired with `CHECK (ended_at IS NULL OR ended_at >= started_at)`.
* **AI Input:** First proposed a stored generated `active_operator_id` column and FK rewrite; we rejected the extra column and used a functional unique index instead.

---

### Entry 15 — Millisecond timestamp precision
> **Owner:** Yousef | **Date:** 3 December 2026

* **Decision:** Use `DATETIME(3)` timestamps; `created_at` defaults to the current time with milliseconds.
* **Context:** Aging uses microsecond differences and response times use the lifecycle timestamps; plain `DATETIME` drops fractions, so same-second reports tie.
* **Options Considered:**
    1. **`DATETIME`:** Smaller; ties and coarse times.
    2. **`DATETIME(3)`:** Millisecond precision, enough here.
    3. **`DATETIME(6)`:** Finest, beyond network jitter.
* **Choice & Reason:** **Option 2.** Millisecond precision distinguishes reports made within the same second (though ties remain possible) and is sufficient for aging and response times.
* **AI Input:** Consulted AI about `TIMESTAMP` and `DATETIME(3)`; we used `DATETIME(3)`. The exact recommendation was not recorded.

---

### Entry 19 — Join operator status on primary key
> **Owner:** Nour | **Date:** 3 December 2026

* **Decision:** Read operator status by joining `operators` on its primary key, not by copying `status` into `current_locations`.
* **Context:** The search needs both the position and `status = 'available'`. They live in different tables (Entry 10), so no single index can filter on both.
* **Options Considered:**
    1. **Copy `status` into `current_locations`:** One index could hold status and position; but every status change also writes the location row, colliding with GPS updates, and the two copies can drift (Entry 3).
    2. **Join `operators` by primary key for each operator inside the box:** One source of truth; one key lookup per box row.
    3. **Put positions back on `operators`:** One table; GPS writes lock the rows dispatch locks (rejected in Entry 10).
* **Choice & Reason:** **Option 2.** The box already narrows the search to operators near the incident, so the extra lookups are few. `STRAIGHT_JOIN` makes MySQL start from the location box instead of from every available operator.
* **AI Input:** Explained that the index cannot include `status`, so the box index must do the narrowing. We kept `status` on `operators` so location updates never lock the operator row.

---

## 2. Concurrency, Dispatch & Background Processing

### Entry 2 — Optimistic pick & `FOR UPDATE SKIP LOCKED`
> **Owner:** Yousef | **Date:** 3 December 2026

* **Decision:** Use `REPEATABLE READ` with an optimistic incident pick: select without locking, lock the chosen row with `FOR UPDATE SKIP LOCKED`, recheck its status, and make at most 5 attempts.
* **Context:** Concurrent dispatchers can select the same pending incident or operator, leading to double assignment. Dispatch must prevent this without serializing all assignments.
* **Options Considered:**
    1. **Table-level lock (effectively serial dispatch):** Simple and keeps strict priority order; no parallel assignment and long queues under load.
    2. **Lock only the highest-priority row and wait for it:** Favours priority order; dispatchers queue behind the same row, with a risk of lock wait timeouts.
    3. **Optimistic pick, then lock with `SKIP LOCKED`:** No waiting on a locked row and other incidents can proceed; priority order is not strict, and a call can exhaust its attempts under contention.
* **Choice & Reason:** **Option 3.** The priority search takes no row locks. If the chosen row is locked, the next attempt skips one position further down the priority list; if it is no longer pending, the attempt is retried. Operators are tried nearest first and locked the same way. Error `1062` returns a conflict status; error `1213` rolls back and is re-raised to the caller.
* **AI Input:** Drafted the concurrency test. We kept the barrier isolation and stub procedure and checked behaviour with Docker runs.

---

### Entry 4 — Stored procedure dispatch vs. triggers
> **Owner:** Yousef | **Date:** 2 December 2026

* **Decision:** Dispatch logic lives in a stored procedure called by the server; triggers only guard integrity.
* **Context:** Assignment must be atomic, run on report, on duty, and resolve, and hold under 50+ simultaneous attempts.
* **Options Considered:**
    1. **Trigger on incident insert:** Immediate, but a failure rolls back the report, it cannot update its own table (error `1442`) or `COMMIT`, covers only one of three moments, and gives the server no hook for the live push.
    2. **Procedure called by the server:** Own short transaction, returns IDs for the push, testable directly; relies on callers to run it.
    3. **Database event every 1–2 s:** Recovers missed work even if the server is down; adds latency if used alone, and cannot directly notify the server.
* **Choice & Reason:** **Option 2.** It serves all three moments through one path and keeps the report independent of assignment. No database event: periodic recovery runs in the server (Entry 5), so it can reuse the retry logic and receive the assigned IDs. Entries 1 and 3 guard integrity.
* **AI Input:** Used AI to explain the options and check this entry against our implementation. Any earlier design suggestions were not recorded.

---

### Entry 5 — Background executor & scheduled sweep
> **Owner:** Esraa | **Date:** 4 December 2026

* **Decision:** Dispatch runs on a background executor; the scheduled sweep is the dispatch trigger; failures are logged and never fail the report.
* **Context:** If dispatch shared the insert's transaction, a failure would lose a saved report. Waiting for dispatch inside the request adds its lock waits to the API response time under load.
* **Options Considered:**
    1. **Same transaction (trigger or one procedure):** Atomic, but a failure undoes the report and locks last longer.
    2. **After commit, synchronous, failure caught:** Report always safe and the response shows the latest state; the request waits.
    3. **After commit on a separate executor:** Fast response; the response may show `pending`, and there are more moving parts (thread pool, dropped triggers, retries).
* **Choice & Reason:** **Option 3.** The scheduled sweep calls `fire()` every 2 s, and `fire()` queues a run and returns at once. Incident reporting does not call `fire()` directly, so a saved report is typically dispatched on the next sweep. Each run drains pending work, retrying up to 5 times with a random 20–100 ms back-off on deadlocks and contention. The pool has 4 workers and a queue of 4; extra triggers can be dropped because a later sweep retries pending work. Clients see assignment by polling or the Phase 2 WebSocket push.
* **AI Input:** The AI compared synchronous and executor-based dispatch. We kept the executor and chose the scheduled sweep as the report dispatch path.

---

### Entry 6 — Shortlist of $N$ nearest operators
> **Owner:** Nour | **Date:** 3 December 2026

* **Decision:** Try a shortlist of $N$ nearest operators, not only the nearest.
* **Context:** Another transaction may hold or take the nearest operator while we try to lock it.
* **Options Considered:**
    1. **Nearest only:** Simplest, but concurrent calls collide and losers find no operator although others are free.
    2. **$N$ nearest (for example 5):** Falls through to the next nearest; more search work as the radius widens.
    3. **All available:** Most robust, needless scan.
* **Choice & Reason:** **Option 2**, starting with $N = 5$ when no value is passed. If every candidate in that batch is locked, the procedure widens the batch until it finds an available operator or exhausts the available candidates.
* **AI Input:** The AI recommended a shortlist over the single nearest operator and suggested 5 to 10. We kept 5 as the starting value.

---

### Entry 16 — Deferred off-duty flag for busy operators
> **Owner:** Anas | **Date:** 4 December 2026

* **Decision:** Support deferred off-duty for busy operators via `operators.pending_off_duty`.
* **Context:** During a backlog, `mark_resolved` immediately triggers `assign_next_incident()`, leaving busy operators no time window to go off duty.
* **Options Considered:**
    1. **Time-based cooldown after resolve:** Needs a background timer, adds a 4th status that breaks drift checks, and hurts Stress-tier throughput.
    2. **Reject `duty/off` while `busy` with 409:** Traps operators until the queue empties.
    3. **Deferred `pending_off_duty` boolean flag on `operators`.**
* **Choice & Reason:** **Option 3.** Calling `go_off_duty` while `busy` sets `pending_off_duty = TRUE`; `mark_resolved` then closes the shift, sets `off_duty`, and skips dispatch. Keeps `operators.status` to three values with zero impact on other slices.
* **AI Input:** Flagged the drift-check and load-test issues in our cooldown idea and proposed `pending_off_duty`; we adopted it over a timer.

---

## 3. Spatial Search, Priority & Indexing

### Entry 7 — Widening bounding-box search on B-tree index
> **Owner:** Nour | **Date:** 2 December 2026

* **Decision:** Find nearby operators using a widening latitude/longitude box on a B-tree index, then calculate exact distances with `ST_Distance_Sphere`.
* **Context:** Each dispatch needs the nearest available operators based on fresh location data. A full scan is simple but its cost grows with the fleet. Filtering introduces some overhead on small datasets, but avoids calculating distances for every operator as the fleet grows. Since `status` lives on `operators`, neither index type can filter by availability directly (Entry 19).
* **Options Considered:**
    1. **Full scan:** Calculate the exact distance to every operator, then sort. Simplest approach, but every dispatch reads and calculates distances for the entire fleet.
    2. **B-tree box:** Use a range scan on `(latitude, longitude, recorded_at)`, then calculate exact distances for the candidates. Freshness is checked through the index, and `operator_id` is available through the primary key, so the location lookup does not need to read the table. The bounding box is calculated and widened in the procedure.
    3. **`SPATIAL` (R-tree) index on a `POINT` column:** Provides built-in spatial box searches, but stores only the spatial coordinates. Every matching row still requires a table read to check `recorded_at`. It also requires an additional `POINT` column kept in sync with `latitude` and `longitude`, and axis order depends on the SRID. Maintaining the spatial index also introduces additional write overhead.
    4. **H3 or grid cells:** Provide fast lookups, but MySQL has no built-in H3 functions, so the application must calculate cells and search neighbouring rings.
* **Choice & Reason:** **Option 2.** The B-tree approach narrows the search to operators near the incident, checks location freshness through the index, and requires no additional column or external library. Compared with the R-tree, it also avoids the additional overhead of maintaining a separate spatial index and synchronizing a `POINT` column. The search starts with a configurable radius and progressively widens it until enough candidates are found or the maximum radius is reached. `HAVING dist <= radius` excludes candidates in the corners of the bounding box that fall outside the actual radius. Ties are resolved using the lower `operator_id`.
* **AI Input:** We discussed whether to optimize for a growing fleet or only for the assignment tests, since introducing a filter adds overhead on small datasets. The AI explained the trade-offs between a B-tree bounding-box search and an R-tree spatial index, including the additional maintenance cost of the R-tree and the fact that neither index can filter by operator availability because `status` lives on `operators`. We chose the B-tree approach because it provides an efficient location lookup without introducing the additional storage, synchronization, and maintenance overhead of a separate spatial index.

---

### Entry 8 — Compute aged priority at pick time
> **Owner:** Yousef | **Date:** 3 December 2026

* **Decision:** Compute aged priority when picking an incident, not in a stored priority column.
* **Context:** The next incident is the one with the highest weight plus aging; the query runs on every report and resolve while a backlog builds.
* **Options Considered:**
    1. **Compute at pick time from `created_at`:** Always exact, no job; the `ORDER BY` cannot use an index (the status index limits the scan).
    2. **Stored priority updated by a job:** Indexable order; stale between runs, extra writes and a job.
* **Choice & Reason:** **Option 1** for correctness and simplicity.
* **AI Input:** AI pointed out that a time-independent key, `weight - rate * created_at`, could be stored and indexed without periodic updates. We kept computing at pick time to avoid a derived column that must be recomputed when weights or the rate change.

---

### Entry 9 — Tunable severity weights & aging rate
> **Owner:** Esraa | **Date:** 4 December 2026

* **Decision:** Priority is `weight[severity] + minutes_waiting * aging_rate`; weights live in `severity_weights`, and the rate lives in `system_config`.
* **Context:** The brief needs priority that grows with waiting time, and a justified formula. Tests last about 7–8 minutes, so aging must show in that window.
* **Options Considered:**
    1. **Fixed multiplier (`severity * 20`):** One number, no join; severity 5 is only 5 times severity 1.
    2. **Weight table:** Any shape, tunable without code changes; extra table, each value needs a reason.
* **Choice & Reason:** **Option 2.** Weights 10, 25, 45, 70, and 100 for severity 1 to 5. Aging rate: 25 points per minute (`aging_rate_per_min`). A severity-1 incident overtakes a fresh severity 5 after 3.6 minutes, while severity 5 still wins when waits are similar.
* **AI Input:** The AI suggested linear weights 10 to 50 at 10 points per minute so aging shows within the test window. We kept the idea of tuning from the test window but chose our own values.

---

### Entry 12 — Targeted indexing verified with `EXPLAIN ANALYZE`
> **Owner:** Nour | **Date:** 5 December 2026

* **Decision:** Index only the columns that hot queries filter on, and prove each index with `EXPLAIN ANALYZE` and before/after timings on generated data.
* **Context:** Hot queries run on every report, resolve, and location ping: the nearest search, the pending pick in `assign_next_incident`, a citizen's incident list, the open-shift lookup, and location writes. With the 12-operator seed every query takes about 0 ms, so an index's value only shows on large data.
* **Options Considered:**
    1. **Index every filtered or sorted column:** Fast reads, but every write updates more indexes.
    2. **One index per hot query, checked with `EXPLAIN` and timed:** Low write cost; needs measuring.
    3. **Primary and foreign keys only:** No write cost, but the pending pick scans every incident.
* **Choice & Reason:** **Option 2.** Added `current_locations (latitude, longitude, recorded_at)` (Entry 7) and `incidents (status)`; kept the foreign-key index on `incidents.reporter_id` and the index of Entry 11, which also serves the open-shift lookup. Not added: `(status, created_at)`, because the pick sorts on a computed priority, so `created_at` in the index cannot remove the sort; and `operators (status)`, because the search reaches operators by primary key.
* **AI Input:** The AI proposed `incidents (status)` and explained why adding `created_at` would not help.

---

### Entry 21 — Exact spherical distance inside bounding box
> **Owner:** Nour | **Date:** 4 December 2026

* **Decision:** Use `ST_Distance_Sphere` to calculate exact distances, only for operators inside the bounding box.
* **Context:** The bounding box is a preliminary filter, not an exact radius check: its corners can contain operators farther away than the requested radius.
* **Options Considered:**
    1. **`ST_Distance_Sphere`:** Built-in MySQL function, returns distance in metres, and handles spherical distance calculations without requiring custom formulas.
    2. **Haversine written in SQL:** Produces the same type of result but requires implementing and maintaining the formula manually.
    3. **Flat (equirectangular) formula:** Simpler calculations, but introduces distance errors that grow with distance.
* **Choice & Reason:** **Option 1.** It is the simplest and least error-prone approach because MySQL handles the distance calculation for us. There is no need to implement, debug, or maintain a custom formula. `HAVING dist <= radius` excludes operators in the bounding-box corners that fall outside the requested radius. The box's longitude half-width is the latitude half-width divided by `cos(latitude)`.
* **AI Input:** AI recommended `ST_Distance_Sphere` and highlighted the importance of passing coordinates in the correct order to `POINT` (longitude first).

---

### Entry 22 — Location freshness filter on database clock
> **Owner:** Nour | **Date:** 5 December 2026

* **Decision:** Ignore positions older than 15 seconds, with both sides of the comparison on the database clock.
* **Context:** An operator whose app stopped sending is not really available.
* **Options Considered:**
    1. **No freshness filter:** Simplest; dispatches to silent operators.
    2. **Age filter with times from the app:** Correct only while both clocks and time zones agree.
    3. **Age filter with every time written by `NOW(3)` in SQL.**
* **Choice & Reason:** **Option 3**, with `max_location_age_sec = 15` in `system_config`. `recorded_at` is the last column of the box index, so stale rows are dropped inside the index.
* **AI Input:** Spotted the clock mismatch while reading the location code and proposed writing `NOW(3)` in SQL.

---

## 4. API Boundaries, Procedures & Verification

### Entry 13 — Operators allowed to use citizen reporting endpoints
> **Owner:** Esraa | **Date:** 4 December 2026

* **Decision:** One role per account, but operators may also call the citizen endpoints and report incidents.
* **Context:** The brief gives reporting to citizens, yet an operator may witness an emergency, and all roles share one `users` table.
* **Options Considered:**
    1. **Operators cannot report:** Strict, but needs a second account and email.
    2. **Operators may use citizen endpoints:** One-line security rule, one login; an on-duty operator could be assigned to their own report.
    3. **`user_roles` table with a role choice at login:** Flexible, extra table and code.
* **Choice & Reason:** **Option 2.** The role comes from the JWT, never from the client; admins are seed-only. Open: allow self-assignment or exclude the reporter? *[decide]*
* **AI Input:** First suggested citizen-only. After our question it laid out the options, recommended 2, and flagged self-assignment. We kept 2 and rejected 1 and 3.

---

### Entry 14 — Return `404` instead of `403` for unauthorized incident access
> **Owner:** Esraa | **Date:** 2 December 2026

* **Decision:** Return `404`, not `403`, for incidents a user may not see.
* **Context:** An incident by ID is visible to its reporter, its assigned operator, and admins.
* **Options Considered:**
    1. **`403`:** Accurate, but confirms the ID exists.
    2. **`404`:** Does not reveal which IDs exist; slightly less informative.
* **Choice & Reason:** **Option 2**, so callers cannot probe for valid incident IDs.
* **AI Input:** Reviewed the existing choice and agreed; no change.

---

### Entry 17 — Return procedure outcomes via `OUT p_status` codes
> **Owner:** Anas | **Date:** 5 December 2026

* **Decision:** Return expected operator-lifecycle procedure outcomes via `OUT p_status` codes instead of `SIGNAL SQLSTATE '45000'`.
* **Context:** Six procedures (`promote_to_operator`, `go_on_duty`, `go_off_duty`, `update_location`, `mark_arrived`, `mark_resolved`) must report expected conflicts cleanly to `OperatorService`.
* **Options Considered:**
    1. **`SIGNAL SQLSTATE '45000'` with prefixed messages parsed in Java:** Brittle string slicing, inconsistent with `V3`.
    2. **`OUT p_status VARCHAR(32)` codes (matching `assign_next_incident`), reserving `RESIGNAL` for unexpected SQL errors.**
* **Choice & Reason:** **Option 2.** Lets `OperatorService` switch directly on exact status codes, keeps one convention across all stored procedures, and simplifies `mark_resolved` (`RESOLVED_AVAILABLE` vs. `RESOLVED_OFF_DUTY`).
* **AI Input:** Initially generated `SIGNAL` prefixes and a redundant `v_not_found` flag; we switched to `OUT p_status` codes and replaced `v_not_found` with `IS NULL` checks.

---

### Entry 18 — Split validation between DTOs and locked SQL procedures
> **Owner:** Anas | **Date:** 2 December 2026

* **Decision:** Validate input shape/bounds in Spring DTOs, keep state checks in locked SQL procedures, and use lock-free reads in `update_location`.
* **Context:** High-frequency GPS pings and concurrent lifecycle requests must avoid wasted DB round-trips, TOCTOU races, and lock contention with dispatch.
* **Options Considered:**
    1. **Validate all inputs and state in SQL:** Extra procedure boilerplate and DB round-trips for malformed payloads.
    2. **Validate state in Java before SQL:** Causes TOCTOU races and doubles round-trips.
    3. **DTO `@Valid` for shape/bounds, locked SQL checks for state, lock-free `SELECT` on `operators` for GPS pings.**
* **Choice & Reason:** **Option 3.** Fails bad payloads before borrowing a DB connection, keeps state transitions atomic, and prevents GPS pings from blocking `FOR UPDATE SKIP LOCKED` dispatch while still rejecting `off_duty` updates.
* **AI Input:** Initially placed lat/lng and blank-callsign checks inside the SQL procedures; we moved input validation to DTOs and kept only live-state checks in SQL.

---

### Entry 20 — Generic Docker-backed verification runner
> **Owner:** Mostafa | **Date:** 5 December 2026

* **Decision:** Use a generic Docker-backed runner for repeatable local verification.
* **Context:** Manual database creation and credential lookup were error-prone, and a local MySQL service can occupy Docker's default port `3306`.
* **Options Considered:**
    1. Require each developer to create a test schema and enter credentials.
    2. Use a fixed host port and shared credentials.
    3. Read credentials from Compose, create a uniquely named test database, and choose a free host port when needed.
* **Choice & Reason:** **Option 3.** The runner reads credentials from Compose, uses a unique test database, skips seed migration `V5`, and selects a free host port if `3306` is busy. It applies migrations, runs SQL proofs and concurrency scenarios, runs Maven tests, and checks the live integrity endpoint. It detects JDK 25, temporarily enables and restores `log_bin_trust_function_creators`, drops only its generated database, and stops MySQL only if it started the service.
* **AI Input:** We fixed argument handling and PowerShell native-command stderr handling exposed by real runs. On MySQL 8.0.46 and Java 25.0.2, all 50 incidents assigned with 50 operators; with five operators, five assigned and 45 remained pending; the direct-update race produced one success and one expected `1062`. Maven tests passed and the live integrity endpoint returned HTTP 200 healthy.

---

## 5. Phase 2 Decisions

### Entry 23 — Operators sign up directly
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Sign-up accepts the role citizen or operator, never admin. `register_operator` creates the user and the operator profile in one transaction, with callsign `OP-<user id>`.
* **Context:** The brief says operators register themselves, and the load test creates hundreds of operator accounts. Until now an admin had to promote a citizen.
* **Options Considered:**
    1. **Admin promotes a citizen:** Controls who becomes an operator; contradicts the brief, needs an extra screen, and the operator must log in again because the role is in the JWT.
    2. **Two inserts from Java:** No new procedure; a failure between them could leave an operator without a profile unless the code manages the transaction.
    3. **One stored procedure:** Atomic and consistent with the other lifecycle procedures (Entry 17); one more migration.
* **Choice & Reason:** **Option 3.** It matches the brief and never leaves half an account. In a real deployment, new operators would need approval.
* **AI Input:** First advised keeping admin promotion. After reading the brief it corrected this and proposed the procedure and the generated callsign; we kept both.

---

### Entry 24 — One source for the priority values
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Use the Entry 9 values (weights 10, 25, 45, 70, 100 and aging of 25 per minute), seeded only in `V2`.
* **Context:** `V5` overwrote `V2` with 10, 20, 40, 80, 160 and 1.5 per minute, so the app and the design notes disagreed with Entry 9 and with the test runner, which skips `V5`.
* **Options Considered:**
    1. **Keep the `V5` values:** Severity dominates strongly; an incident gains only 12 points in an 8-minute test, so aging barely changes the order.
    2. **Keep the Entry 9 values:** Aging is visible during the load test; long waits can outrank severity within minutes.
* **Choice & Reason:** **Option 2.** The brief wants the backlog to test priority aging. A severity 1 passes a new severity 5 after 3.6 minutes instead of 100.
* **AI Input:** Found the mismatch, compared both sets over the test window and recommended Option 2. We asked it to pick the more reasonable set and accepted its choice.

---

### Entry 25 — UTC in every session and response
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Every server connection sets its session to UTC, and the API returns times as UTC ending in `Z`.
* **Context:** `DATETIME` stores no zone. Docker's MySQL runs in UTC but an installed MySQL uses the computer's zone, and the API sent times without a zone, so phones in Egypt could be 2 to 3 hours off.
* **Options Considered:**
    1. **Ask everyone to configure MySQL for UTC:** No code; easy to forget, and the error is silent.
    2. **Change the columns to `TIMESTAMP`:** MySQL converts automatically; alters eight columns and still depends on the session zone.
    3. **Set the session zone in the connection pool and send UTC:** One setting that works on every machine; tools such as Workbench still use their own zone.
* **Choice & Reason:** **Option 3.** It needs no schema change, and the apps convert to local time themselves.
* **AI Input:** Pointed out the missing zone and proposed Option 3. It was checked against a MySQL server running at UTC+2.

---

### Entry 26 — Share the operator's position only during the mission
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** An incident response includes the operator's name and callsign once assigned, and their position only while the incident is `assigned` or `arrived`.
* **Context:** The citizen's status screen shows the operator moving, but a citizen should not be able to follow an operator afterwards.
* **Options Considered:**
    1. **A separate tracking endpoint:** Smaller incident responses; a second request and a second access check.
    2. **Always include the position:** Simplest query; exposes the operator after the mission ends.
    3. **Join the position only for active incidents:** One request, and the rule is in the SQL join; three more joins by primary key.
* **Choice & Reason:** **Option 3.** It reuses the access rule of Entry 14, and no client can forget to hide the position.
* **AI Input:** Proposed the rule and the join condition; we kept it.

---

### Entry 27 — Build the event feed from incident timestamps
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** The admin feed is a query over the four lifecycle timestamps on `incidents`, read in pages with a cursor of time, incident id and event type.
* **Context:** The dashboard shows what happened and when, including events from before the admin opened it.
* **Options Considered:**
    1. **A separate event log table:** Simple query and room for other event types; every transition writes twice, and the log can disagree with `incidents` (Entry 3).
    2. **`UNION ALL` over the existing timestamps:** No extra writes and it cannot drift; a longer query, limited to these four events.
* **Choice & Reason:** **Option 2.** The data already exists. The cursor replaces `OFFSET`, which would repeat events when new ones arrive between pages, and the id and type keep events with the same millisecond from being skipped.
* **AI Input:** Proposed deriving the feed and the three-part cursor; we kept both. A test pages through events with equal times, one at a time.

---

### Entry 28 — Two utilization values and a chosen time window
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Report utilization "now" (busy ÷ on-duty units) and "over time" (mission time ÷ on-duty time). Statistics cover the last 24 hours unless `from` and `to` are given.
* **Context:** The design shows busy units out of on-duty units, while Entry 11 defines utilization by time. Load tests last minutes and must be measured without older data.
* **Options Considered:**
    1. **Only "now":** Simple; says nothing about a finished test.
    2. **Only "over time":** Good for reports; slow to react on a live dashboard.
    3. **Both, with an optional window:** Answers both questions; more queries, and missions and shifts must be cut at the window edges.
* **Choice & Reason:** **Option 3.** An open mission or shift counts until the end of the window. With nobody on duty the value is empty, not zero.
* **AI Input:** Explained the two definitions; we asked for both. The results were checked against values worked out by hand.

---

### Entry 29 — Index the four lifecycle timestamps
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Add an index on each of `created_at`, `assigned_at`, `arrived_at` and `resolved_at`.
* **Context:** Without them the feed scans `incidents` four times for every page, and the cost grows with the history.
* **Options Considered:**
    1. **No new indexes:** No extra write cost; slower as incidents accumulate.
    2. **Four single-column indexes:** Each event type reads one page in order, because InnoDB indexes end with the primary key; four more indexes to maintain.
* **Choice & Reason:** **Option 2.** Median of 5 rounds on 51,134 incidents, from `database/perf/feed_results.md`:

| Operation | Without | With |
|---|---|---|
| Newest feed page | 32.9 ms | 0.7 ms |
| Older feed page | 32.3 ms | 1.0 ms |
| Response time, last 24 hours | 8.2 ms | 6.0 ms |
| One incident from report to resolve (write cost) | 0.616 ms | 0.617 ms |

The write cost is smaller than the variation between rounds. The statistics gain little, so the feed is the reason for the indexes. Anyone can repeat the test with `run_timing.ps1 -Group feed`.

* **AI Input:** Wrote and ran the timing. Its first write test reused one operator and gave misleading times, so it was corrected to use a different operator for each incident.

---

### Entry 30 — Send live messages from one ordered thread
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Services publish an event after the database change. One background thread reads the current row and sends it to the reporter, the operator and the admins.
* **Context:** A push must not slow down or break an assignment, and a client must never end on an older state than the database.
* **Options Considered:**
    1. **Send inside the request:** Simple; the request waits for the sends, and two requests can deliver their messages in the wrong order.
    2. **Several background threads:** Faster; has the same ordering problem.
    3. **One background thread that reads the row when it sends:** A later message is never older than an earlier one; all messages share one thread, so it must stay fast.
* **Choice & Reason:** **Option 3.** With 500 operators connected and about 170 locations per second, 20 reports reached their operator in 28 ms at the median and 58 ms at most, counted from sending the report (`tests/realtime/realtime_test.py`, server and test on one laptop). Locations do not use this thread; they go out in one batch per second.
* **AI Input:** Proposed the single ordered thread, and wrote the code and the test.

---

### Entry 31 — A queue for each connection
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** Every connection has its own queue of up to 200 messages and its own virtual thread. A client whose queue is full, or that misses two pings, is disconnected and reloads over REST.
* **Context:** Sending to a phone with a bad connection can block for many seconds, and everyone after it would wait.
* **Options Considered:**
    1. **Send to clients one after another:** No extra memory; one stuck client delays the rest.
    2. **An unlimited queue:** Never drops a client; memory grows for every stuck client.
    3. **A limited queue per connection:** Only the slow client is affected; it has to reconnect.
* **Choice & Reason:** **Option 3.** A unit test blocks one client and checks that another still gets every message. The live test keeps an admin that never reads connected during the 500-operator run.
* **AI Input:** Suggested the limited queue and tested it with a client that stops reading.

---

### Entry 32 — Street routes from our own OSRM, with a straight line as backup
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** The server gets routes from OSRM running in Docker with the map of Egypt. If OSRM fails, it returns a straight line marked as approximate. ETA = distance ÷ `operator_speed_kmh`.
* **Context:** The course document asks for a route on the operator's map and suggests a fixed speed of 120 km/h. A mission must not depend on a second service.
* **Options Considered:**
    1. **Public OSRM demo server:** No setup; limited requests, and it can disappear during a demo.
    2. **Our own OSRM, called by the apps:** Less work for our server; the apps would need a second address and their own backup.
    3. **Our own OSRM, called by our server:** One access rule and one backup for both apps; preparing the map once needs about 7 GB of memory.
* **Choice & Reason:** **Option 3.** OSRM is optional, so teammates who do not work on maps can skip it. The server waits at most 1 second for an answer and pauses for 10 seconds after a failure. We use our own speed because OSRM's travel times follow normal street speeds, not the simulation's.
* **AI Input:** Proposed the backup and the pause, and wrote the code and the tests.

---

### Entry 33 — The dashboard connects first and loads second
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** The page opens the WebSocket, then loads the incidents, units, statistics and feed over REST. Messages that arrive during the load wait, and are applied on top of it. Every reconnect does the same again.
* **Context:** The server does not repeat missed messages, so a change between the load and the first message could be lost, and a change in both could show twice.
* **Options Considered:**
    1. **Load first, then connect:** Simple; changes in between are lost.
    2. **Number the messages and replay them:** No full reload; the server must store messages for every client.
    3. **Connect first, then load:** A change is in the load, in a message, or in both, so the page must ignore repeats.
* **Choice & Reason:** **Option 3.** Repeats are easy to ignore: an incident's status only moves forward, an older position is skipped, and live feed events have the same ids as the events from the API. After a server restart with changes in between, the page matched the API's latest 50 events and its counts.
* **AI Input:** Proposed the order and wrote the code, the unit tests and the restart test.

---

### Entry 34 — Incidents and units are map layers, not HTML markers
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** MapLibre draws incidents, units and mission lines as layers. Live changes are collected and drawn every 150 ms.
* **Context:** The load test puts up to 1,000 units and thousands of incidents on the map, with about 200 positions per second.
* **Options Considered:**
    1. **One HTML element per pin:** Easy to style; the browser has to move thousands of elements.
    2. **Map layers:** Drawn by the graphics card; pins are limited to circles, icons and text.
* **Choice & Reason:** **Option 2.** With 998 units and 2,000 extra incidents, while 198 positions per second arrived, the page stayed at 60 frames per second on one developer laptop. This was not a formal load test.
* **AI Input:** Suggested layers and measured the frame rate.

---

### Entry 35 — A report needs a confirmed place
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** The pin follows the phone's GPS until the citizen drags it or taps the map. Without GPS, the report cannot be sent until the citizen has placed the pin.
* **Context:** GPS can be refused, switched off or slow. The map has to start somewhere, so there is always a pin on it.
* **Options Considered:**
    1. **Require GPS:** Always a real position; a citizen who refuses it cannot report at all.
    2. **Send the pin wherever it is:** Nothing blocks the report; a unit can be sent to the city centre by mistake.
    3. **Accept GPS or a placed pin, nothing else:** One extra step for citizens without GPS.
* **Choice & Reason:** **Option 3.** A wrong place costs more than one extra step. The text stays on the screen after every error.
* **AI Input:** Pointed out the risk of sending the starting position, and wrote the screen.

---

### Entry 36 — The citizen app is live only while it is open
> **Owner:** *[assign]* | **Date:** 18 December 2026

* **Decision:** The citizen app closes its WebSocket in the background. When it opens again, it reconnects and loads the reports over REST.
* **Context:** Android stops network work of apps in the background, and a dead connection can look open for a while.
* **Options Considered:**
    1. **Keep the connection with a background service:** Updates arrive at any time; needs a permanent notification and uses battery.
    2. **Firebase notifications:** Reliable in the background; we decided against Firebase, and it needs internet access.
    3. **Connect only while open:** Simple; the citizen sees changes after opening the app.
* **Choice & Reason:** **Option 3.** Only operators must be reached in the background, and their app will use a location service for that.
* **AI Input:** Compared the options and wrote the code.

---

### Entry 37 — A foreground service keeps operators reachable
> **Owner:** *[assign]* | **Date:** 19 December 2026

* **Decision:** On duty, the operator app runs an Android foreground service with a visible "On duty" notification. Each new GPS position sends the location, keeps the connection alive and, every 30 seconds, checks for a missed mission.
* **Context:** The dispatcher ignores positions older than 15 seconds. Android stops the timers of an app in the background, so repeating work needs something else to start it.
* **Options Considered:**
    1. **Background location task:** Can restart a closed app; needs the "always allow" permission, and Android may delay the work.
    2. **Foreground service with a running app:** Needs only the normal location permission; GPS uses battery, and a force-stopped app must be opened again.
* **Choice & Reason:** **Option 2.** In the emulator the position stayed under 3 seconds old while standing still, with the screen off, in forced deep sleep and after swiping the app away. Real phones are still to be tested.
* **AI Input:** Compared the options, wrote the code and ran the emulator tests, which showed that the library's default setting does not turn GPS on.

---

### Entry 38 — The phone makes the mission notification itself
> **Owner:** *[assign]* | **Date:** 19 December 2026

* **Decision:** The WebSocket message `mission.assigned` makes the app show a local notification when it is in the background. No push service is used.
* **Context:** The foreground service already keeps the connection open (Entry 37), and we decided against Firebase.
* **Options Considered:**
    1. **Firebase push messages:** Can reach a closed app; needs a Google project and internet access.
    2. **Local notification:** Works on a local network; only reaches operators whose app is running.
* **Choice & Reason:** **Option 2.** An operator whose app is not running sends no location, so the dispatcher does not choose them anyway. The `expo-notifications` library contains Google's messaging library, but we do not configure or use it.
* **AI Input:** Pointed out the included library and wrote the code.
