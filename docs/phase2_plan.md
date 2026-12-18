# Phase 2 Plan: Live Updates, Admin Web and Mobile App

This file splits our Phase 2 work into branches and lists the decisions behind each one.

**In scope:** the backend additions, the admin web dashboard and the Android app (citizen and operator).
**Handled by other team members:** load-test scripts, load-test results, the before/after indexing result, the video and the final report.

**Sources:** the course document (*Databases Course Project*) wins over everything else. After it comes this plan, then the design reference in `stitch_emergency_incident_reporting_app/`.

## 1. Branches

| # | Branch | What it delivers | Needs | Status |
|:-:|---|---|---|---|
| 1 | `feat/p2-api-foundation` | Operator sign-up, priority values, UTC times, CORS, tracking and active-mission data | – | Done |
| 2 | `feat/p2-admin-api` | Active incidents, statistics and event feed | 1 | Done |
| 3 | `feat/p2-realtime` | WebSocket server and live messages | 1 | Done |
| 4 | `feat/p2-routing` | OSRM, route and ETA endpoint | 1 | Done |
| 5 | `feat/p2-admin-web` | Admin login and live dashboard | 1, 2, 3 | Done |
| 6 | `feat/p2-mobile-citizen` | App setup, login and sign-up, citizen screens | 1, 3, 4, 5 | Done |
| 7 | `feat/p2-mobile-operator` | Duty, background location and mission screens | 6 | Done |

Working rules:
- Start each branch from the latest `main`, and finish and merge it before starting the next one.
- A branch is finished when its "Done when" list passes and `tests/run_checks.ps1` still passes.
- Update the Status column in the same branch: Not started → In progress → Done.
- Copy each branch's decisions into `decision_log.md` (from Entry 23) with the date, options, AI input and an owner who can defend it.

## 2. Decisions

### General

| ID | Decision | Why |
|---|---|---|
| G1 | React Native with Expo for mobile, React with Vite and TypeScript for the admin web | The two apps can share types, API code, colours and the map style |
| G2 | Android only, using a development build | MapLibre does not run in Expo Go |
| G3 | MapLibre with OpenFreeMap tiles; start from the Positron style and recolour it to match the design | Free and needs no key. The map URL stays in config, and the OpenStreetMap credit stays visible |
| G4 | Folders `admin-web/`, `mobile/` and `shared/`, joined as npm workspaces | One copy of the shared code |
| G5 | The server runs on one machine on the local network, and its address is a setting in each app | The document asks for a local network; a phone cannot reach `localhost` |

### Backend

| ID | Decision | Why |
|---|---|---|
| B1 | Operators sign up directly. The role may be citizen or operator, never admin | The document says operators register, and admins come only from seed data |
| B2 | A `register_operator` procedure creates the `users` and `operators` rows in one transaction, with callsign `OP-<user id>` | An account is never half-created, and the form needs no callsign field |
| B3 | Severity weights 10, 25, 45, 70, 100 with aging of 25 points per minute | A severity 1 passes a new severity 5 after 3.6 minutes, so aging shows during the 7–8 minute load test. At 1.5 per minute it would take 100 minutes |
| B4 | Every API time is UTC and ends in `Z`; apps convert to local time | Times without a zone could show 2–3 hours off in Egypt |
| B5 | Utilization has two values: **now** = busy ÷ on-duty units, and **over time** = mission time ÷ on-duty time | "Now" matches the design; "over time" follows Entry 11 |
| B6 | Response time is `created_at` to `arrived_at` | It is how long the citizen waits for help |
| B7 | The event feed is read from the timestamps on `incidents`; there is no log table | The data is already there, and a second copy could disagree |
| B8 | All statistics come from our own SQL views or queries | Required by the document |

### Live updates

| ID | Decision | Why |
|---|---|---|
| L1 | Plain WebSocket with JSON messages at `/ws`, without STOMP | Simple for the apps, and for load-test scripts that open one connection per operator |
| L2 | The client's first message carries the JWT, and the server closes connections that do not send a valid one | Browsers cannot set an `Authorization` header on a WebSocket, and tokens should not be in URLs |
| L3 | The socket only sends changes from server to client. Actions and GPS stay on REST | One place for validation, and the existing endpoints keep working |
| L4 | Messages are sent after the database commit, and a failed send never affects the assignment | The database stays the source of truth |
| L5 | Assignment messages are sent from `AssignmentService`, not only `AssignmentTrigger` | Going on duty and resolving also assign incidents, sometimes to another operator |
| L6 | The admin gets operator positions as one batch per second | 500 operators send about 200 updates per second |
| L7 | After connecting or reconnecting, the client reloads its state over REST | Messages sent while it was offline are not replayed |

### Apps

| ID | Decision | Why |
|---|---|---|
| A1 | The feed opens with the latest 50 events, adds new ones live, and has "Load older". The browser keeps about 200 live events | The admin sees what led to the current state, and memory stays small. Nothing is lost, because the history is in the database |
| A2 | No street names. Feed rows show severity and status, and clicking one moves the map to the incident | Names need an address lookup service, and the document does not ask for them |
| A3 | Dashed lines join each operator to their active incident and disappear when it is resolved | They show who is going where; they are not the route |
| A4 | Incidents and units are drawn as map layers, not as separate HTML markers | The map must stay smooth with 1,000 units and thousands of incidents |
| A5 | The route comes from OSRM running in Docker. ETA = road distance ÷ a configured speed (120 km/h for the simulation) | The document requires a route, and a straight line makes the trip look too short |
| A6 | If OSRM is down, show a straight line marked as approximate | A mission must still work without the route |
| A7 | No Firebase. The operator app stays connected through its background location service and shows a local notification | The document asks for a live push, which the WebSocket covers |
| A8 | No cancel, reject or reassign action | The document has no accept step, and the flow is only assigned → arrived → resolved |

## 3. API contract

Agree on any change here before coding it, because the apps and the load-test scripts depend on it.

### REST

| Method and path | Change | Branch |
|---|---|:-:|
| `POST /api/auth/signup` | Add optional `role` (`CITIZEN` by default, or `OPERATOR`) | 1 |
| `GET /api/auth/me` | Add `fullName` | 1 |
| `GET /api/incidents/{id}`, `GET /api/incidents/mine` | Add `operator` (name, callsign, position, position time). The position is included only while the incident is assigned or arrived | 1 |
| `GET /api/operators/me` | Add `completedToday` (the day starts at midnight in Egypt) | 1 |
| `GET /api/operators/me/mission` | New. The active incident, or `204` when there is none | 1 |
| `GET /api/admin/incidents/active` | New. Pending, assigned and arrived incidents | 2 |
| `GET /api/admin/stats` | New. Live counts, response time, incidents per hour and both utilization values | 2 |
| `GET /api/admin/feed?limit=50&before=<cursor>` | New. Newest first | 2 |
| `GET /api/incidents/{id}/route` | New. Route line, distance, ETA and an `approximate` flag, or `409` when no unit is on the way. Same access rule as `GET /api/incidents/{id}`. Details: [routing.md](routing.md) | 4 |

`GET /api/admin/operators` already returns all units with their last position, so it stays as it is. `POST /api/admin/operators` (promotion) also stays, but no screen uses it.

### WebSocket

First message from the client: `{"type": "auth", "token": "<JWT>"}`
Every later message from the server: `{"type": "...", "at": "<UTC time>", "data": {...}}`
Fields, close codes and examples: [realtime_messages.md](realtime_messages.md)

| Type | Sent to | When |
|---|---|---|
| `ready` | The client | The token was accepted |
| `mission.assigned` | The assigned operator | An incident is assigned to them |
| `incident.updated` | The reporter and all admins | An incident is created, assigned, arrived or resolved |
| `operator.location` | The reporter of that operator's active incident | The operator reports a position, at most once per second |
| `operator.updated` | All admins | A unit signs up or changes status |
| `locations` | All admins | Once per second, only the units that reported since the last batch |
| `stats` | All admins | Every 5 seconds while an admin is connected |

## 4. Tasks by branch

### 1. `feat/p2-api-foundation`
Decisions: B1–B4, G5

- [x] Add `V11__register_operator.sql` and the `role` field on sign-up
- [x] Remove the severity weights and aging rate from `V5__seed.sql`, so `V2` is their only source
- [x] Update the priority section of `design_notes.md` to the B3 values
- [x] Return UTC times everywhere, and make the database session use UTC on every machine
- [x] Allow the admin web origin (CORS), read from config
- [x] Add the REST changes marked branch 1
- [x] Add `V11` to `tests/run_checks.ps1`, and add the missing `V9` and `V10` plus `V11` to the README list
- [x] Update Swagger and Postman

**Done when**
- An operator can sign up, go on duty and receive an assignment without an admin.
- Signing up as admin is rejected.
- A fresh database has the B3 values after all migrations, including `V5`.
- A citizen cannot see another citizen's incident or its operator's position.

Everyone must recreate their local database after this merge, because `V5` changes.

### 2. `feat/p2-admin-api`
Decisions: B5–B8, A1

- [x] Add `V12__admin_dashboard.sql`
- [x] Write the statistics queries: the last 24 hours by default, with optional `from` and `to` so a load test can be measured alone
- [x] Count only the part of each mission and duty session that falls inside the chosen window
- [x] Write the feed query: four event types, newest first, with a cursor that does not skip or repeat events with the same time
- [x] Check the feed and statistics queries with `EXPLAIN ANALYZE` on generated data, and add an index only if the numbers justify it
- [x] Update `run_checks.ps1`, the README, Swagger and Postman

**Done when**
- Hand-calculated results on a small data set match the API.
- No on-duty units or no arrived incidents gives an empty value, not an error.
- Paging through the whole feed returns every event exactly once.
- A citizen or operator token gets `403`.

### 3. `feat/p2-realtime`
Decisions: L1–L7

- [x] Add the `/ws` endpoint, the token check, and a limit on how long a client may wait before authenticating
- [x] Track connections by user, allow several per user, and remove dead ones with a heartbeat
- [x] Send every message in the contract, after commit
- [x] Stop a slow client from blocking the others
- [x] Replace the TODO in `AssignmentTrigger` by sending from `AssignmentService`
- [x] Document the messages for the load-test scripts

**Done when**
- An assignment reaches the right operator from all three paths: a new report, going on duty and resolving.
- Citizens and operators never receive admin messages or another user's data.
- Killing a connection mid-assignment leaves the assignment saved.
- 500 operator connections stay open while locations are being sent.

### 4. `feat/p2-routing`
Decisions: A5, A6

- [x] Add OSRM to `docker-compose.yml`, with a script that downloads and prepares the Egypt map data
- [x] Keep the map data out of git
- [x] Add the route endpoint, with a short timeout and the straight-line fallback
- [x] Add `V13__routing_config.sql` with the operator speed setting
- [x] Tell the load-test owners how to use the same OSRM for moving along streets

**Done when**
- A route between two Alexandria points follows real streets.
- Stopping OSRM returns an approximate route, not an error.
- Someone who cannot see the incident gets `404`.

### 5. `feat/p2-admin-web`
Decisions: G1, G3–G5, A1–A4
Design: `admin_login`, `admin_dispatch_dashboard`

- [x] Set up the workspaces, the `shared/` code and the recoloured map style
- [x] Build the login page, and reject accounts that are not admin
- [x] Build the map: severity pins that pulse while unassigned, units by status, dashed lines and the legend
- [x] Build the statistics panel: counts, response times, both utilization values and incidents per hour
- [x] Build the live feed
- [x] Make the "Live" badge show the real connection state, and reload after a reconnect

**Done when**
- Reporting, assigning, arriving and resolving all appear without refreshing.
- Restarting the server leaves the page correct once it reconnects.
- Events between the first load and the first live message are neither missed nor repeated.
- The map stays usable with 1,000 units on it.

### 6. `feat/p2-mobile-citizen`
Decisions: G1–G5, A5, A6
Design: `rapid_response_login_sign_up`, `citizen_report_home`, `citizen_my_reports`, `citizen_incident_status`

- [x] Set up Expo, an Android development build and navigation by role
- [x] Build login and sign-up. Add the full name field, which the design is missing but the server requires
- [x] Store the token securely, and return to login when it expires
- [x] Build the report screen: GPS, draggable pin, severity and description
- [x] Build My Reports
- [x] Build the status screen: timeline, live operator position and ETA

**Done when**
- A report sent from a real phone appears on the dashboard.
- The status screen moves through all four steps without refreshing.
- Denying GPS permission still lets the citizen place the pin by hand.
- A failed request keeps what the citizen typed.

### 7. `feat/p2-mobile-operator`
Decisions: A5–A8
Design: `operator_home`, `operator_active_mission`

- [x] Build the on/off duty screen, including "off duty after this mission" for busy operators
- [x] Send the location every 3 seconds, also in the background and while standing still. Dispatch ignores positions older than 15 seconds
- [x] Open a new assignment live, with a local notification when the app is in the background
- [x] Build the mission screen: route, distance, ETA, then one button that changes from Mark Arrived to Mark Resolved
- [x] Reopen on the active mission after the app closes or reconnects

**Done when**
- An operator with the screen off still gets an assignment.
- Closing and reopening the app mid-mission returns to that mission.
- Resolving moves straight to the next incident when one is assigned.
- A full run works with two phones and the dashboard: report → assigned → arrived → resolved.

Tested in the Android emulator with the dashboard open. Still to do: the full run on two real phones, because phone makers can limit background apps more than the emulator does.

## 5. Still to agree with the load-test owners

- The exact corners of the 2 km × 2 km area. The design shows Downtown and the Eastern Harbour.
- The WebSocket messages in section 3, before their operator script is written.
