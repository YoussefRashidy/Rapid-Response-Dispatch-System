# Demo Day Checklist

What the TA asked for: **server, MySQL and the admin panel running, the mobile app on two
phones (one citizen, one on-duty operator), a simulation script ready for a short run
(50 incidents in 1 minute with 40 operators), and the video, final report, decision log,
load-test scripts and results open.**

Everything below runs on one laptop (Windows, PowerShell). Both phones and the laptop must
be on the **same Wi-Fi network** - no USB, no Android SDK build needed in this flow.

**Repo root** = the folder containing `docker-compose.yml`.
Open every PowerShell window there unless a step says otherwise.

---

## 0. Before the slot (do this once, not on demo day)

| Tool | Version | Where |
|---|---|---|
| Java | 25 | `C:\Program Files\Java\jdk-25` (the server needs it) |
| Maven | 3.9+ | on PATH |
| Node.js | 22+ | on PATH |
| Docker Desktop | running | MySQL 8.0 container |
| Two Android phones | same Wi-Fi as the laptop | one citizen, one operator |

Install the Node packages once (from the repo root):

```powershell
npm install
```

Find the laptop's Wi-Fi IP once (you will need it in step 5):

```powershell
ipconfig
# note the IPv4 Address of your Wi-Fi adapter, e.g. 192.168.1.5
```

If Windows Firewall prompts about Node/Java on the private network, allow it
(the phones need ports **8080** - API - and **8081** - Metro bundler - reachable).

---

## 1. Start MySQL (Docker, port 3307)

The project database lives in the `dispatch-mysql` container on **port 3307** (a native
MySQL on 3306 also exists on this laptop but belongs to another project - leave it alone).
The database is already migrated and seeded; `.env` in the repo root sets `DB_PORT=3307`.

**Where:** repo root · **Terminal A** (keep open)

```powershell
docker compose up -d mysql
docker compose ps          # wait until "healthy"
```

If the database ever needs a reset (drops all data and re-seeds):

```powershell
# V1 creates the database, so it runs WITHOUT a database argument; the rest target dispatch.
Get-Content -Raw "server\src\main\resources\db\migration\V1__schema.sql" | docker exec -e MYSQL_PWD=root -i dispatch-mysql mysql -uroot
$rest = @('V2__seed_priority_config.sql','V3__procedures.sql','V4__triggers.sql','V5__seed.sql','V6__make_current_locations_lat_lng_nullable.sql','V7__drop_operators_last_seen_at.sql','V8__integrity_constraints_and_triggers.sql','V9__operator_lifecycle_schema_edit.sql','V10__operator_lifecycle_procedures.sql','V11__register_operator.sql','V12__admin_dashboard.sql','V13__routing_config.sql')
foreach ($m in $rest) { Get-Content -Raw "server\src\main\resources\db\migration\$m" | docker exec -e MYSQL_PWD=root -i dispatch-mysql mysql -uroot dispatch }
```

## 2. Start the server

**Where:** repo root, then `server` · **Terminal B** (keep open).
Env vars must be set in this same terminal before Maven starts:

```powershell
$env:JAVA_HOME = "C:\Program Files\Java\jdk-25"
$env:DB_URL = "jdbc:mysql://localhost:3307/dispatch?serverTimezone=UTC&allowPublicKeyRetrieval=true&useSSL=false"
cd server
mvn spring-boot:run
```

Check: <http://localhost:8080/swagger-ui.html> opens.

## 3. Optional: street routes (OSRM)

The map data is already prepared, so start the routing container if you want real street
routes instead of straight lines (everything still works without it):

**Where:** repo root · **Terminal A**

```powershell
docker compose --profile routing up -d osrm
docker compose ps              # osrm should be "running"
```

## 4. Start the admin panel

**Where:** repo root · **Terminal C** (keep open)

```powershell
npm run admin
```

Open <http://localhost:5173>, sign in as `admin@dispatch.local` / `password123`.
(`admin-web/.env.local` points the panel at the API on port 8080.)

## 5. The two phones (same Wi-Fi)

1. Make sure both phones are on the **same Wi-Fi network** as the laptop (disable mobile
   data / VPN on the phones if they keep switching networks).
2. Start the bundler:

   **Where:** repo root · **Terminal D** (keep open)

   ```powershell
   npm run mobile
   ```

   Metro prints a QR code / URL like `exp://192.168.1.5:8081`.
3. On each phone, open the **Rapid Response** app (or Expo Go if that is your setup) and
   connect to that URL / scan the QR code.
4. On the login screen the server address should already read `http://<laptop-ip>:8080`
   - the app derives it from the bundler host automatically. If it shows something else,
   tap **Change** and enter `<laptop-ip>:8080`, e.g. `192.168.1.5:8080`, then Save.

Log in:

| Phone | Account | Password |
|---|---|---|
| Citizen | `citizen1@example.com` | `password123` |
| Operator | `operator1@dispatch.local` | `password123` |

On the operator phone: allow location **and** notifications, then go **On duty**.
The admin panel should show the unit.

Quick phone connectivity test: in the phone browser open
`http://<laptop-ip>:8080/swagger-ui.html` - if it loads, the network + firewall are fine.

## 6. Phone demo flow (do this before the simulation)

1. Operator phone is on duty (location sharing active).
2. Citizen phone reports an incident.
3. Operator phone receives the mission -> drive/accept -> arrive -> resolve.
4. The admin panel shows the incident and unit move through the states.

Run the simulation only after this: its 40 virtual operators would otherwise take the
incident meant for the operator phone.

## 7. Run the simulation (50 incidents / 1 minute / 40 operators)

Independent script: `simulation/simulate.py` (only talks to the running server;
the database proof is optional).

**Where:** repo root · **Terminal E** (server from step 2 must be running)

```powershell
python simulation\simulate.py
# same as:
python simulation\simulate.py --operators 40 --incidents 50 --window 60

# server on another address / no database proof:
python simulation\simulate.py --server-url http://192.168.1.5:8080 --no-proof
```

It prints API latencies, assignment delay, double assignments, and the database
zero-double-assignment proof, then `RESULT: PASS`. Validated on this machine with the
exact numbers (50/50 assigned and resolved, 0 double assignments).

## 8. Load tests (optional, if you want to show them)

**Where:** repo root. ⚠️ This recreates the `dispatch` database from migrations and
starts its own server on 8080 - stop Terminal B's server first.

```powershell
.\load-tests\run_tier.ps1 -Tier baseline
```

Results land in `load-tests/results/<tier>/<timestamp>/` (`summary.md`, `proof.json`).
If PowerShell blocks scripts:
`powershell -ExecutionPolicy Bypass -File .\load-tests\run_tier.ps1 -Tier baseline`

## 9. Submission

- Submit the code **before 12 PM** through the TA's form (one submission per team).
- Upload to a Drive folder shared with `mo2menmhamdy@gmail.com`.
- Have these open on screen: the **video**, the **final report**, the **decision log**
  (`docs/decision_log.md`), the **load-test scripts** (`load-tests/`) and the
  **load-test results** (`load-tests/results/`).

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Server: `Communications link failure` | MySQL container is not running or not on 3307 (`docker compose ps`) |
| Server: `Unknown database 'dispatch'` | `DB_URL` in Terminal B doesn't point at `localhost:3307/dispatch` - re-set it before `mvn` |
| Server: `Access denied` | `DB_URL`/`DB_USER`/`DB_PASSWORD` mismatch; defaults are `dispatch`/`dispatch` |
| `Port 8080 is already in use` | Stop the leftover server: `Get-NetTCPConnection -LocalPort 8080 -State Listen` then kill its PID |
| Phones cannot reach the server | Same Wi-Fi on all devices (no VPN/mobile-data switching); allow ports 8080/8081 in Windows Firewall; check the app's server address is `http://<laptop-ip>:8080`; test `http://<laptop-ip>:8080/swagger-ui.html` in the phone browser |
| Laptop IP changed (DHCP) | Re-run `ipconfig`, reconnect the apps with the new `exp://<ip>:8081` URL, and set the server address again |
| Phone shows a blank/black map | Needs internet for map tiles; street data is local |
| Operator cannot go on duty | Location permission must be allowed ("while using" is enough for the demo); turn off battery saving for the app if sharing stops |
<div>
</div>
