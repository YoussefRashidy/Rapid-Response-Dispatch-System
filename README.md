# Rapid Response Dispatch System

An emergency dispatch platform that takes incident reports from citizens, queues them by severity and waiting time, assigns the nearest free unit with no human dispatcher, and tracks the mission live until it is resolved. The database itself guarantees that **no unit is ever assigned two active incidents**.

Built for the Database Systems course, Computer and Systems Engineering, Alexandria University.

## Demo

https://github.com/user-attachments/assets/7eb0ac1b-ff29-49ea-996a-488f511f8a86

## Contents

- [Features](#features)
- [Architecture](#architecture)
- [How dispatch works](#how-dispatch-works)
- [Database design](#database-design)
- [Getting started](#getting-started)
- [Configuration](#configuration)
- [API](#api)
- [Simulation and testing](#simulation-and-testing)
- [Performance](#performance)
- [Troubleshooting](#troubleshooting)
- [Project structure](#project-structure)
- [Documentation](#documentation)
- [Team](#team)

## Features

| Who | What they can do |
|---|---|
| **Citizen** (Android) | Sign up, confirm the incident's place on a map, report it with a severity from 1 to 5, and follow the assigned unit live |
| **Operator** (Android) | Go on and off duty, share location in the background, get mission notifications, mark arrival and resolution |
| **Admin** (web) | Watch incidents, units and mission lines on a live map, with the event feed, response times and utilization |

Across all three:

- Automatic assignment with priority aging, so low-severity incidents do not starve
- Live updates over WebSocket
- Street routes and ETA from a self-hosted OSRM, with a straight-line fallback
- JWT authentication with `citizen`, `operator` and `admin` roles

## Architecture

```mermaid
flowchart LR
    M["Mobile app<br/>Expo / React Native"]
    W["Admin web<br/>React + MapLibre"]
    S["Server<br/>Spring Boot"]
    D[("MySQL 8<br/>procedures, triggers, views")]
    O["OSRM<br/>optional"]

    M -- REST --> S
    W -- REST --> S
    S -- "WebSocket /ws" --> M
    S -- "WebSocket /ws" --> W
    S -- JDBC --> D
    S -. "route, 1 s timeout" .-> O
```

| Layer | Technology |
|---|---|
| Server | Java 25, Spring Boot 4.2, Spring JDBC (no ORM), Spring Security |
| Database | MySQL 8, hand-written SQL |
| Admin web | React 19, TypeScript, Vite, MapLibre GL |
| Mobile | Expo, React Native (Android) |
| Shared client code | TypeScript npm workspace (`shared/`) |
| Routing | OSRM with OpenStreetMap data of Egypt |
| Testing and load | JUnit, Vitest, Python (`asyncio`, `aiohttp`), PowerShell runners |

## How dispatch works

### Incident lifecycle

```mermaid
stateDiagram-v2
    direction LR
    [*] --> pending : reported
    pending --> assigned : dispatcher
    assigned --> arrived : operator
    arrived --> resolved : operator
    resolved --> [*]
```

A trigger rejects any other transition, and an assigned incident cannot be handed to another operator.

An operator is `off_duty`, `available` or `busy`. An operator who goes off duty while busy finishes the current mission first, then goes off duty without receiving a new one.

### Priority

$$P = w_{\text{severity}} + r \cdot t_{\text{wait}}$$

where $t_{\text{wait}}$ is in minutes and $r = 25$ points per minute. Ties go to the older incident, then the lower id.

| Severity | 1 | 2 | 3 | 4 | 5 |
|---|---:|---:|---:|---:|---:|
| Weight $w$ | 10 | 25 | 45 | 70 | 100 |

A severity-1 incident passes a *new* severity-5 one after $(100 - 10)/25 = 3.6$ minutes. The priority is computed when the incident is picked, never stored.

### Choosing a unit

1. Search a latitude/longitude box around the incident, starting at 1 km and doubling up to 50 km, until 5 candidates are found or the limit is reached.
2. Keep only `available` operators whose position is at most **15 seconds old**.
3. Rank them by `ST_Distance_Sphere` and take the nearest one that can be locked.

A new report is picked up by a sweep that runs every 2 seconds. Going on duty and resolving an incident trigger dispatch immediately.

### No double assignment

1. **Locking:** `assign_next_incident` locks one incident and one operator with `FOR UPDATE SKIP LOCKED` in a single transaction.
2. **Unique constraint:** the generated column `active_operator_id` equals `operator_id` while an incident is `assigned` or `arrived`, and is `NULL` otherwise. A unique index on it rejects a second active mission with error `1062`, even from raw SQL.
3. **Triggers and `CHECK` constraints:** they enforce the lifecycle order, timestamp order and coordinate bounds.

`GET /api/admin/integrity-check` verifies the invariant against the live database.


## Database design

```mermaid
erDiagram
    users ||--o| operators : "is"
    users ||--o{ incidents : "reports"
    operators |o--o{ incidents : "handles"
    operators ||--o| current_locations : "is at"
    operators ||--o{ duty_sessions : "works"
    severity_weights ||--o{ incidents : "weighs"

    users {
        bigint id PK
        enum role
        string email UK
    }
    operators {
        bigint user_id PK, FK
        enum status
        string callsign UK
        boolean pending_off_duty
    }
    incidents {
        bigint id PK
        bigint reporter_id FK
        bigint operator_id FK
        tinyint severity FK
        enum status
        bigint active_operator_id UK
    }
    current_locations {
        bigint operator_id PK, FK
        decimal latitude
        decimal longitude
        datetime recorded_at
    }
    duty_sessions {
        bigint id PK
        bigint operator_id FK
        datetime started_at
        datetime ended_at
    }
    severity_weights {
        tinyint severity PK
        decimal weight
    }
    system_config {
        string config_key PK
        string config_value
    }
```

- **GPS writes are separate from dispatch locks.** Positions live in `current_locations`, so frequent updates never lock the `operators` rows that assignment needs.
- **`incidents` is the single source of truth** for assignments and history. `operators.status` is a synced flag, checked by the drift queries.
- **All times are UTC**, written with the database clock (`DATETIME(3)`).

The reasoning behind each choice is in the [decision log](docs/decision_log.md) and [design notes](docs/design_notes.md).

## Getting started

### Prerequisites

| Tool | Version | Needed for |
|---|---|---|
| Java (JDK) | 25 | Server |
| Maven | 3.9+ | Server |
| MySQL | 8.0.16+ (older versions ignore `CHECK`) | Database; installed or through Docker |
| Node.js | 22+ | Admin web and mobile |
| Android Studio and SDK | recent | Building the mobile app |
| Docker Desktop | recent | Optional: MySQL, OSRM, load tests |
| Python 3 | recent | Optional: simulation and tests |

### 1. Start MySQL

Choose one option.

**Option A: Docker**

```bash
docker compose up -d      # the first start takes a minute
docker compose ps         # wait for "healthy"
```

`docker compose stop` keeps the data. `docker compose down -v` deletes it.

If port 3306 is taken by a local MySQL, create a `.env` file in the project root containing `DB_PORT=3307`, run `docker compose up -d` again, and point the server at port 3307 (see [Configuration](#configuration)).

**Option B: Installed MySQL.** Connect as `root` and run once:

```sql
CREATE DATABASE dispatch;
CREATE USER 'dispatch'@'%' IDENTIFIED BY 'dispatch';
GRANT ALL PRIVILEGES ON dispatch.* TO 'dispatch'@'%';
```

### 2. Apply the migrations

Flyway is disabled, so apply the files in `server/src/main/resources/db/migration/` yourself, in numeric order (`V1` to `V13`).

> **Run them as `root`.** With MySQL's default binary logging, the `dispatch` user cannot create triggers and `V4` fails with `ERROR 1419`.
>
> **`V1` drops and recreates the `dispatch` database.** Running the migrations again resets all data.

Docker (Bash or PowerShell):

```bash
docker cp server/src/main/resources/db/migration dispatch-mysql:/tmp/
docker exec dispatch-mysql sh -c 'for f in $(ls /tmp/migration/V*.sql | sort -V); do echo $f; mysql -uroot -proot dispatch < $f || exit 1; done'
```

Installed MySQL, Bash:

```bash
for f in $(ls server/src/main/resources/db/migration/V*.sql | sort -V); do echo "source $f"; done | mysql -u root -p dispatch
```

Installed MySQL, PowerShell (`mysql.exe` must be on `PATH`):

```powershell
Get-ChildItem server\src\main\resources\db\migration\V*.sql |
  Sort-Object { [int]($_.Name -replace '^V(\d+).*', '$1') } |
  ForEach-Object { "source $($_.FullName -replace '\\', '/')" } |
  mysql -u root -p dispatch
```

You can also open and run each file in MySQL Workbench.

For a demo database with no sample incidents (Docker, PowerShell), `.\database\reset-demo-db.ps1` replaces this step.

### 3. Run the server

```bash
cd server
mvn spring-boot:run
```

Or run `DispatchApplication` in IntelliJ. Then open Swagger UI at <http://localhost:8080/swagger-ui.html>.

### 4. Run the admin web app

From the project root:

```bash
npm install
npm run admin
```

Open <http://localhost:5173> and sign in as `admin@dispatch.local`. Other roles are refused. The map tiles need an internet connection.

If the server is elsewhere, copy `admin-web/.env.example` to `admin-web/.env.local` and set `VITE_API_URL`.

### 5. Run the mobile app (Android)

The first build downloads the Android NDK and libraries: allow about 10 GB of disk space and half an hour.

1. Start an emulator, or connect a phone with USB debugging.
2. Set the Java and SDK paths (PowerShell, once per terminal):
   ```powershell
   $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
   $env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
   ```
3. Build and open the app from the project root:
   ```powershell
   npm install
   npm run android -w mobile
   ```

Later, `npm run mobile` is enough unless `mobile/app.json` or a library changed. `mobile/android/` is generated, so do not edit or commit it.

The app finds the server by itself during development. To set another address, tap **Change** on the login screen (for example `192.168.1.5:8080`). A real phone must be on the same network, with port 8080 allowed through the firewall.

Operators must allow location to go on duty, and notifications to hear about missions while the screen is off. If location sharing stops, turn off battery saving for the app.

### 6. Street routes (optional)

```powershell
.\routing\prepare_map.ps1     # once
```

This downloads the Egypt map and starts OSRM on port 5001. Preparation needs about 7 GB of Docker memory and 2.8 GB of disk. Afterwards, `docker compose up -d osrm` is enough. Without OSRM, routes are straight lines marked as approximate. See [routing.md](docs/routing.md).

### Demo accounts

All seeded accounts use the password `password123`.

| Role | Email |
|---|---|
| Admin | `admin@dispatch.local` |
| Citizen | `citizen1@example.com` to `citizen10@example.com` |
| Operator | `operator1@dispatch.local` and following |

> **Why does my incident stay pending?** Seeded operators do not send positions, and dispatch ignores positions older than 15 seconds. Put an operator on duty in the app, or run the simulation.

## Configuration

The server defaults work with the Docker setup. Override them with environment variables:

| Variable | Default |
|---|---|
| `DB_URL` | `jdbc:mysql://localhost:3306/dispatch?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false` |
| `DB_USER` / `DB_PASSWORD` | `dispatch` / `dispatch` |
| `DB_POOL_SIZE` | `20` |
| `JWT_SECRET` | a development-only value; set your own (32+ characters) outside local use |
| `JWT_EXPIRY_HOURS` | `12` |
| `CORS_ALLOWED_ORIGINS` | `http://localhost:5173` |
| `OSRM_URL` | `http://localhost:5001` |

Alternatively, copy `server/src/main/resources/application-local.properties.example` to `application-local.properties`, fill it in, and activate the `local` Spring profile. That file and `.env` are git-ignored.

Dispatch behaviour is tuned in the database, without code changes:

| `system_config` key | Default |
|---|---|
| `aging_rate_per_min` | `25` |
| `candidate_limit` | `5` |
| `max_location_age_sec` | `15` |
| `candidate_initial_radius_m` | `1000` |
| `candidate_max_radius_m` | `50000` |
| `operator_speed_kmh` | `120` (used for ETA) |

Severity weights are in the `severity_weights` table.

## API

Send the token from signup or login as `Authorization: Bearer <token>`.

| Method and path | Access | Purpose |
|---|---|---|
| `POST /api/auth/signup` | Public | Create a citizen or operator account |
| `POST /api/auth/login` | Public | Get a token |
| `GET /api/auth/me` | Signed in | Current user |
| `POST /api/incidents` | Citizen, operator | Report an incident |
| `GET /api/incidents/mine` | Citizen, operator | Own reports |
| `GET /api/incidents/{id}` | Reporter, assigned operator, admin | Incident details |
| `GET /api/incidents/{id}/route` | Reporter, assigned operator, admin | Route and ETA |
| `GET /api/operators/me` | Operator | Profile and status |
| `GET /api/operators/me/mission` | Operator | Current mission |
| `POST /api/operators/me/duty/on`, `/duty/off` | Operator | Start or end duty |
| `POST /api/operators/me/location` | Operator | Send position |
| `POST /api/operators/me/arrive`, `/resolve` | Operator | Advance the mission |
| `GET /api/admin/incidents/active` | Admin | Active incidents |
| `GET /api/admin/queue` | Admin | Pending incidents in priority order |
| `GET /api/admin/operators`, `/operators/{id}` | Admin | Units |
| `POST /api/admin/operators` | Admin | Promote a citizen to operator |
| `GET /api/admin/stats` | Admin | Counts, response times, utilization |
| `GET /api/admin/feed` | Admin | Event feed (cursor paging) |
| `GET /api/admin/integrity-check` | Admin | Verify assignment invariants |

Users who may not see an incident get `404`, not `403`, so ids cannot be probed.

Full schemas are in Swagger UI, [openapi.json](api-docs/openapi.json) and the [Postman collection](api-docs/postman_collection.json).

**Live updates:** connect to `ws://localhost:8080/ws` and send `{"type":"auth","token":"..."}` within 10 seconds. See [realtime_messages.md](docs/realtime_messages.md).

## Simulation and testing

### Demo simulation

40 virtual operators and 50 incidents over one minute, against a running server:

```bash
pip install -r load-tests/requirements.txt
python simulation/simulate.py                  # database proof on port 3307
python simulation/simulate.py --db-port 3306   # database on the default port
python simulation/simulate.py --no-proof       # without database access
```

### Tests

| What | Command |
|---|---|
| Server tests | `cd server && mvn test` |
| Web, mobile and shared tests | `npm test` |
| Type check and web build | `npm run build` |
| Full verification, installed MySQL (PowerShell) | `.\tests\run_checks.ps1` |
| Full verification, Docker (PowerShell) | `.\tests\run_checks.ps1 -Docker` |

The full verification uses a temporary database. It runs the SQL proofs, the 50-thread concurrency tests, the Maven and web tests, and live endpoint and WebSocket checks. See [tests/concurrency/README.md](tests/concurrency/README.md).

The SQL proofs can also be run alone (the first two should return no rows; the third is meant to produce errors):

```bash
mysql -u dispatch -pdispatch dispatch < database/proofs/zero_double_assignment.sql
mysql -u dispatch -pdispatch dispatch < database/proofs/drift_checks.sql
mysql --force -u dispatch -pdispatch dispatch < database/proofs/constraint_rejects_duplicate.sql
```

### Load tests

```powershell
.\load-tests\run_tier.ps1 -Tier baseline    # or stress, spike
```

This needs Docker, a prepared OSRM map, and port 8080 free. **It recreates the database.** See [load-tests/README.md](load-tests/README.md).

## Performance

### Load tiers

Server and MySQL on one laptop, load scripts on a second one, same LAN.

| Tier | Operators | Incidents | API calls | Errors | Avg ms | p95 ms | Double assignments |
|---|---:|---:|---:|---:|---:|---:|---:|
| Baseline | 100 | 1,000 | 16,031 | 0 | 17.63 | 24.87 | 0 |
| Stress | 500 | 5,000 | 94,296 | 2 | 37.86 | 42.57 | 0 |
| Spike | 1,000 | 1,000 | 63,876 | 8 | 142.61 | 160.40 | 0 |

All incidents were resolved in every run. Details: [RESULTS.md](load-tests/RESULTS.md).

### Indexing

Median timings with about 100,000 operators and 51,000 incidents:

| Query | Without index | With index |
|---|---:|---:|
| Pending incident pick | 186.99 ms | 15.28 ms |
| Nearest 5 operators | 104.36 ms | 32.92 ms |
| Citizen's incident list | 37.10 ms | 0.29 ms |
| Open duty session lookup | 115.30 ms | 0.26 ms |
| Newest event feed page | 32.94 ms | 0.70 ms |

For the nearest-operator search at 100,000 operators, a B-tree bounding box (66.6 ms) beat a `SPATIAL` R-tree (96.0 ms) and a full scan (2,688 ms). That benchmark is separate from the table above. Scripts and reports are in [database/perf](database/perf/README.md).

## Troubleshooting

| Problem | Fix |
|---|---|
| `ERROR 1419` during migrations | Run the migrations as `root` |
| `Access denied for user` | Check the username and password, or your local settings |
| `Communications link failure` | MySQL is not running, or is on another port |
| Docker: "ports are not available" | Put `DB_PORT=3307` in `.env` |
| Server shows the wrong data | It is connected to the other MySQL (3306 or 3307) |
| Local settings are ignored | Activate the `local` profile |
| `Port 5173 is already in use` | Close the other copy of the web app; the server only accepts port 5173 by default |
| Phone cannot connect | Same Wi-Fi, no VPN, port 8080 allowed; on newer Android allow access to nearby devices |
| Emulator screen turns black on the map | Start it with `emulator -avd <name> -gpu host` |

## Project structure

```text
.
├── server/                 Spring Boot API, WebSocket and SQL migrations
├── admin-web/              Admin dashboard
├── mobile/                 Android app for citizens and operators
├── shared/                 TypeScript types, API client and theme
├── database/               SQL proofs, benchmarks, demo reset
├── routing/                OSRM map preparation
├── simulation/             Short demo simulation
├── load-tests/             Baseline, stress and spike tests
├── tests/                  Verification runner and integration tests
├── api-docs/               OpenAPI and Postman files
├── docs/                   Design documents
├── part-b-shark-tank/      Part B: database design for Fati's, a dessert business
└── report.pdf              Technical report for Part A
```

## Documentation

- [Technical report](report.pdf)
- [Design notes](docs/design_notes.md)
- [Decision log](docs/decision_log.md)
- [Live messages](docs/realtime_messages.md)
- [Street routes](docs/routing.md)
- [ERD (draw.io)](docs/dispatch_erd.drawio)
- [Part B summary](part-b-shark-tank/fati_s_business_summary.md)

## Team

| # | Name |
| :-: | :--- |
| 1 | Anas Ali |
| 2 | Esraa Abdelhay |
| 3 | Mostafa Fathy |
| 4 | Nour Ahmed Mahmoud |
| 5 | Yousef Ali |
