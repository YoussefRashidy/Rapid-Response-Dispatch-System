# Concurrency Proof Tests

Verifies InnoDB double-assignment prevention under simultaneous load using `threading.Barrier` and isolated per-thread connections.

## Prerequisites

Use either native MySQL 8.0.16+ with `mysql.exe` available in PowerShell, or Docker Desktop. The automated runner creates a unique disposable test database, applies the test migrations, runs SQL proofs, installs the Python MySQL driver into the ignored `.venv` if needed, runs the real concurrency scenarios and Maven tests, smoke-tests the live integrity endpoint, then drops only the database it created.

Run it from the repository root:

```powershell
.\tests\run_checks.ps1
```

For Docker, start Docker Desktop and run:

```powershell
.\tests\run_checks.ps1 -Docker
```

Docker mode reads the MySQL username and passwords from Compose settings, then starts the Compose MySQL service. If its configured host port is occupied, the runner selects an available port for this run. No local MySQL client or credential lookup is needed. The runner enables MySQL function creation for the migrations and restores its prior setting afterward. It stops the Compose service at the end if the service was not already running. Native mode prompts for the MySQL administrator password; set `MYSQL_ADMIN_PASSWORD` to skip that prompt. Both modes create the `dispatch` database user if needed and grant it access to the temporary test database. Use `-KeepDatabase` to retain the generated database for inspection; otherwise only that uniquely named database is dropped at the end.

The script deliberately skips `V5__seed.sql`: sample incidents/operators would violate the concurrency harness's clean-baseline requirement. It applies `V1`, `V2`, `V3`, `V4`, `V6`, `V7`, and `V8`, then runs the real assignment procedure. Two developers can run the script at the same time because each receives a different database.

To run only the Python concurrency test manually, first create a clean test database and apply the same migrations. For `--mode stub`, also load `stub_procedures.sql`:

```sql
CREATE DATABASE dispatch_test;
CREATE USER IF NOT EXISTS 'dispatch'@'%' IDENTIFIED BY 'dispatch';
GRANT ALL PRIVILEGES ON dispatch_test.* TO 'dispatch'@'%';
```

Do not point the harness at the seeded `dispatch` application database or run two copies against the same test schema.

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

The same clean schema works for `--mode real`; `V3__procedures.sql` defines both `assign_next_incident` and `find_candidate_operators`. Do not run two copies of the concurrency test at the same time against one schema: each run checks whole-database counts and cleans up the shared `m2_test_` data prefix.

## Run

Run against the dev stub procedure:

```bash
python tests/concurrency/concurrency_test.py --database dispatch_test --mode stub
```

Run against the merged assignment procedure for the final concurrency proof:

```bash
python tests/concurrency/concurrency_test.py --database dispatch_test --mode real
```

## Scenarios Covered

1. **50-Thread Contention:** 50 pending incidents, 50 available operators, 50 simultaneous threads. Expects 50 assigned, 0 double assignments, 0 drift rows.
2. **Scarcity:** 50 pending incidents, 5 available operators, 50 simultaneous threads. Expects 5 assigned, 45 pending, 0 double assignments, 0 drift rows.
3. **Engine Error 1062 Race:** 2 threads forcing the same `operator_id` on 2 incidents via raw `UPDATE`. Expects 1 commit and 1 `ERROR 1062` from `uq_incidents_active_operator`.
