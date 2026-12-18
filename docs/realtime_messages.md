# Live messages

How the apps and the load-test scripts receive changes. Actions, reports and locations are still sent over REST; the WebSocket only sends changes to the client.

## Connecting

1. Open `ws://<host>:8080/ws` and send the token as the first message, within 10 seconds:
   ```json
   {"type": "auth", "token": "<JWT from login or sign-up>"}
   ```
2. Wait for `ready`.
3. Load the current state over REST. Messages sent while a client was offline are not repeated, so do this after every reconnect too.

| User | Load after `ready` |
|---|---|
| Citizen | `GET /api/incidents/mine` |
| Operator | `GET /api/operators/me`, `GET /api/operators/me/mission` |
| Admin | `GET /api/admin/incidents/active`, `GET /api/admin/operators`, `GET /api/admin/stats`, `GET /api/admin/feed` |

The server pings every 20 seconds and disconnects a client that has not answered for 50 seconds. Browsers, React Native and the Python `websockets` library answer by themselves, as long as the program keeps reading.

| Close code | Meaning | What the client does |
|---|---|---|
| 4401 | The token is missing, wrong or expired | Log in again |
| 4408 | No token within 10 seconds | Reconnect and send it |
| 4409, or any other | The connection was lost or too slow | Reconnect after a short, growing wait |

## Messages

Every message is `{"type": "...", "at": "<UTC time it was sent>", "data": ...}`.

| Type | Sent to | `data` |
|---|---|---|
| `ready` | The client | `{"userId", "role"}` |
| `mission.assigned` | The assigned operator | The incident, the same as `GET /api/incidents/{id}` |
| `incident.updated` | The reporter and all admins | The incident, the same as `GET /api/incidents/{id}` |
| `operator.location` | The reporter of the operator's active incident | `{"incidentId", "operatorId", "latitude", "longitude", "recordedAt"}`, at most once per second |
| `operator.updated` | All admins | One unit, the same as in `GET /api/admin/operators` |
| `locations` | All admins | A list of `{"operatorId", "latitude", "longitude", "recordedAt"}`: the units that reported since the last batch, once per second |
| `stats` | All admins | The same as `GET /api/admin/stats`, every 5 seconds |

Example:

```json
{"type": "mission.assigned", "at": "2026-12-18T19:58:17.493Z", "data": {
  "id": 107, "reporterId": 1039, "operatorId": 1040, "severity": 5,
  "latitude": 31.2, "longitude": 29.91, "description": "Collision", "status": "assigned",
  "createdAt": "2026-12-18T19:58:17.486Z", "assignedAt": "2026-12-18T19:58:17.492Z",
  "arrivedAt": null, "resolvedAt": null,
  "operator": {"fullName": "Alex Rivera", "callsign": "OP-7", "latitude": 31.2, "longitude": 29.91,
               "positionAt": "2026-12-18T19:58:17.475Z"}}}
```

- Messages hold the state at the moment they are sent. When two changes follow quickly, the first message can already show the second one, and the next can be the same again. Replace what the client has; do not count messages.
- For the live event feed, build the events from the four times in `incident.updated`. The id `<incident id>-<REPORTED, ASSIGNED, ARRIVED or RESOLVED>` matches `GET /api/admin/feed`, so repeated events can be skipped.

## For the load-test scripts

- Open one connection per operator and keep reading from it.
- Time from assignment to delivery is the time the script receives `mission.assigned` minus `assignedAt`. This needs the script and the database on the same clock. Otherwise measure from sending the report.
- [realtime_test.py](../tests/realtime/realtime_test.py) has a small working client that runs 500 operators.
