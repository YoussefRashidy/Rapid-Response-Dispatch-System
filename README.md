## Team Members

| # | Name |
| :-: | :--- |
| 1 | Anas Ali |
| 2 | Esraa Abdelhay |
| 3 | Mostafa Fathy |
| 4 | Nour Ahmed Mahmoud |
| 5 | Yousef Ali |

## Demo

https://github.com/user-attachments/assets/7eb0ac1b-ff29-49ea-996a-488f511f8a86

## How to run

You need **Java 25** (matching `pom.xml`), **Maven 3.9+**, and **MySQL 8.0.16 or newer** so the database enforces `CHECK` constraints. Get MySQL in either of the two ways below.

### Step 1: Start the database (pick ONE)

#### Option A: Docker (if you have Docker Desktop)
Open Docker Desktop, then run this in the project root:
```bash
docker compose up -d      # start MySQL (first time takes a minute)
docker compose ps         # wait until it says "healthy"
```
Useful later:
```bash
docker compose stop       # stop it (data is kept)
docker compose start      # start it again
docker compose down -v    # delete everything and start clean (then run "up -d" again)
```

> **Do you also have MySQL / Workbench installed on your computer?**
> Then port 3306 is probably taken and Docker will fail with *"ports are not available"*.
> Run Docker's MySQL on port 3307 instead:
> 1. Create a file named `.env` in the project root containing one line (no quotes, no spaces):
>    ```
>    DB_PORT=3307
>    ```
> 2. Run `docker compose down` and then `docker compose up -d`.
> 3. Tell the server to use port 3307 (see "Using different settings" below).
>
> Or skip Docker and use Option B with your installed MySQL.

#### Option B: MySQL installed on your computer (Workbench)
Open Workbench (or any MySQL client), connect as `root`, and run:
```sql
CREATE DATABASE dispatch;
CREATE USER 'dispatch'@'%' IDENTIFIED BY 'dispatch';
GRANT ALL PRIVILEGES ON dispatch.* TO 'dispatch'@'%';
```
You only do this once. To start clean later: `DROP DATABASE dispatch;` and run the first line again.

### Step 2: Apply SQL migrations in order

Flyway is disabled in `application.properties`, so run the SQL files in `server/src/main/resources/db/migration/` in version order against `dispatch`:

1. `V1__schema.sql`
2. `V2__seed_priority_config.sql`
3. `V3__procedures.sql`
4. `V4__triggers.sql`
5. `V5__seed.sql` (seed accounts use password `password123`; run before `V8`)
6. `V6__make_current_locations_lat_lng_nullable.sql`
7. `V7__drop_operators_last_seen_at.sql`
8. `V8__integrity_constraints_and_triggers.sql`
9. `V9__operator_lifecycle_schema_edit.sql`
10. `V10__operator_lifecycle_procedures.sql`
11. `V11__register_operator.sql`
12. `V12__admin_dashboard.sql`
13. `V13__routing_config.sql`

`V1` drops and recreates the `dispatch` database, so running the list again also resets your data. Do that after pulling a change to any of these files.

### Step 3: Run the server
Open the project in IntelliJ and run `DispatchApplication`
(or, from the `server` folder: `mvn spring-boot:run`).

Swagger UI is at `http://localhost:8080/swagger-ui.html`. A Postman collection is in [postman_collection.json](api-docs/postman_collection.json).

The apps receive changes over a WebSocket at `ws://localhost:8080/ws`. The messages are described in [realtime_messages.md](docs/realtime_messages.md).

Optional: for routes that follow streets, run `./routing/prepare_map.ps1` once. Without it routes are straight lines. See [routing.md](docs/routing.md).

### Step 4: Run the admin web app
Needs Node.js 22 or newer. From the project root:
```bash
npm install
npm run admin
```
Open `http://localhost:5173` and sign in with `admin@dispatch.local`. Citizen and operator accounts are refused here.

If the server is not at `http://localhost:8080`, copy `admin-web/.env.example` to `admin-web/.env.local` and change the address. The map needs an internet connection; without it, incidents and units are shown on an empty background.

The demo units do not send positions, and the dispatcher only uses units with a position from the last 15 seconds. New incidents therefore stay waiting until a unit is on duty and sending its location.

### Step 5: Run the mobile app (Android)
Needs Node.js 22 or newer, and Android Studio with its Android SDK. The first build downloads the Android NDK and libraries: allow about 10 GB of free disk space and half an hour. Later builds take a few minutes.

1. Start an emulator in Android Studio, or connect a phone with USB debugging.
2. Tell the build where Java and the SDK are (PowerShell, once per terminal):
   ```powershell
   $env:JAVA_HOME = "C:\Program Files\Android\Android Studio\jbr"
   $env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
   ```
3. From the project root, build and open the app:
   ```powershell
   npm install
   npm run android -w mobile
   ```
   The next time, `npm run mobile` is enough, unless `mobile/app.json` or a library changed.

The app must reach the server over the network. During development it finds the address by itself. On the login screen, **Change** sets another one, for example `192.168.1.5:8080`. If a phone cannot connect, check that it is on the same Wi-Fi and that the Windows firewall allows port 8080. Newer Android versions also ask for access to nearby devices, which the app needs to reach the server.

If the screen turns black in the emulator when the map opens, start the emulator with hardware graphics: `emulator -avd <name> -gpu host`.

Citizens can sign up in the app, or use `citizen1@example.com`. Operators can sign up too, or use `operator1@dispatch.local`. Demo operators may already have a mission; a new operator starts off duty.

An operator must allow the location to go on duty, and notifications to hear about missions while the screen is off. The app then keeps sharing the location in the background and shows an "On duty" notification. If sharing stops on a real phone, turn off battery saving for this app.

`mobile/android/` is generated from `mobile/app.json`, so do not edit or commit it.

### Step 6: Run integrity proofs and concurrency tests

Run the SQL proofs:
```bash
mysql -u dispatch -pdispatch dispatch < database/proofs/zero_double_assignment.sql
mysql -u dispatch -pdispatch dispatch < database/proofs/drift_checks.sql
mysql --force -u dispatch -pdispatch dispatch < database/proofs/constraint_rejects_duplicate.sql
```

See [tests/concurrency/README.md](tests/concurrency/README.md) to run the 50-thread concurrency burst tests (`concurrency_test.py`).

To automatically create an isolated test database, apply its migrations, run the SQL proofs, concurrency scenarios, Maven tests, web tests, and live checks of the integrity, dashboard, route and WebSocket endpoints (with 500 connected operators), use either command from the project root:

```powershell
./tests/run_checks.ps1
./tests/run_checks.ps1 -Docker
```

The first command uses native MySQL. The second uses Docker Desktop and reads credentials and port from Compose settings. If the configured host port is busy, it selects a free port for this run. The script removes its temporary database and stops MySQL if it started the Compose service; pass `-KeepDatabase` to retain the database for inspection.

### Using different settings? (only if the defaults don't fit)
The defaults are database `dispatch`, user `dispatch`, password `dispatch`, port `3306`.
If yours are different (for example Docker on port 3307, or another password):
1. In `server/src/main/resources/`, copy `application-local.properties.example`
   to `application-local.properties` and fill in your values. For Docker on 3307, the URL becomes:
   ```
   spring.datasource.url=jdbc:mysql://localhost:3307/dispatch?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false
   ```
2. In IntelliJ: Run > Edit Configurations > `DispatchApplication` > **Active profiles**: `local`

Both files (`.env` and `application-local.properties`) are git-ignored, so your settings stay on your machine.

### Common problems
| Problem | Fix |
|---|---|
| `Access denied for user` | Wrong username or password. Check Step 1 (Option B) or your local file |
| `Communications link failure` / connection refused | MySQL isn't running, or the port is different from 3306 |
| Docker: *"ports are not available"* / port 3306 in use | You also have MySQL installed. Use `DB_PORT=3307` in `.env` (see the note under Option A), or use Option B |
| Docker fails with *"failed to read .env"* | The `.env` file must contain only `DB_PORT=3307`, with no quotes or extra text |
| Server connects but you see the wrong data | It is connected to your installed MySQL (3306), not Docker (3307). Check the port in `application-local.properties` and that the `local` profile is active |
| Your local settings are ignored | The `local` profile isn't active in IntelliJ |
| `Port 5173 is already in use` | Close the other copy of the web app. The server only accepts browsers from port 5173 |
