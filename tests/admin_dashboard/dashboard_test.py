"""Checks the admin dashboard endpoints against values worked out by hand.

run_checks.ps1 starts the API on a disposable database and runs this script. It needs
API_URL, ADMIN_TOKEN, OTHER_TOKEN (a citizen) and the DB_* variables.

The incidents below sit on 1 January 2025, so data from other tests never falls inside the windows.
"""
import json
import os
import urllib.error
import urllib.parse
import urllib.request

import mysql.connector

API = os.environ["API_URL"]
failures = 0


def check(name, actual, expected):
    global failures
    same = abs(actual - expected) < 0.001 if isinstance(expected, float) and actual is not None else actual == expected
    if not same:
        failures += 1
    print(f"      {'PASS' if same else 'FAIL'}: {name}" + ("" if same else f" (expected {expected}, got {actual})"))


def get(path, token=os.environ["ADMIN_TOKEN"], **params):
    url = f"{API}{path}" + (f"?{urllib.parse.urlencode(params)}" if params else "")
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, None


def stats(start, end):
    return get("/api/admin/stats", **{"from": f"2025-01-01T{start}Z", "to": f"2025-01-01T{end}Z"})[1]


db = mysql.connector.connect(
    host=os.environ["DB_HOST"], port=int(os.environ["DB_PORT"]), user=os.environ["DB_USER"],
    password=os.environ["DB_PASSWORD"], database=os.environ["DB_NAME"], autocommit=True)
cur = db.cursor()
cur.execute("SET time_zone = '+00:00'")


def user(role, name):
    cur.execute("INSERT INTO users (role, full_name, email, password_hash) VALUES (%s, %s, %s, 'x')",
                (role, name, f"{name}@dashboard.test"))
    user_id = cur.lastrowid
    if role == "operator":
        cur.execute("INSERT INTO operators (user_id, callsign) VALUES (%s, %s)", (user_id, name))
    return user_id


def incident(reporter, operator, created, assigned, arrived, resolved):
    """Moves one incident through its lifecycle the way the triggers require."""
    day = "2025-01-01 "
    cur.execute("INSERT INTO incidents (reporter_id, severity, latitude, longitude, description, created_at) "
                "VALUES (%s, 3, 31.2, 29.91, 'dashboard test', %s)", (reporter, day + created))
    incident_id = cur.lastrowid
    cur.execute("UPDATE incidents SET operator_id = %s, status = 'assigned', assigned_at = %s WHERE id = %s",
                (operator, day + assigned, incident_id))
    cur.execute("UPDATE incidents SET status = 'arrived', arrived_at = %s WHERE id = %s", (day + arrived, incident_id))
    cur.execute("UPDATE incidents SET status = 'resolved', resolved_at = %s WHERE id = %s",
                (day + resolved, incident_id))
    return incident_id


citizen, unit_a, unit_b = user("citizen", "dash-citizen"), user("operator", "dash-a"), user("operator", "dash-b")
try:
    # On duty inside 10:00-11:00: A for 30 minutes, B for 60 minutes = 5400 s
    cur.executemany("INSERT INTO duty_sessions (operator_id, started_at, ended_at) VALUES (%s, %s, %s)", [
        (unit_a, "2025-01-01 09:30:00", "2025-01-01 10:30:00"),
        (unit_b, "2025-01-01 10:00:00", "2025-01-01 11:30:00")])
    # Mission time inside 10:00-11:00: 15 + 10 + 10 minutes = 2100 s
    incident(citizen, unit_a, "08:00:00", "08:01:00", "08:02:00", "08:03:00")  # fully outside
    incident(citizen, unit_a, "09:50:00", "09:55:00", "10:05:00", "10:15:00")  # response 900 s
    incident(citizen, unit_b, "10:10:00", "10:10:00.5", "10:10:00.5", "10:20:00.5")  # response 0.5 s, equal times
    incident(citizen, unit_b, "10:10:00", "10:50:00", "11:05:00", "11:10:00")  # arrives after the window

    print("Statistics for 10:00-11:00, compared with hand-calculated values")
    result = stats("10:00:00", "11:00:00")
    check("average response time", result["responseTime"]["averageSeconds"], 450.25)
    check("minimum response time", result["responseTime"]["minSeconds"], 0.5)
    check("maximum response time", result["responseTime"]["maxSeconds"], 900.0)
    check("arrived incidents", result["responseTime"]["arrivedIncidents"], 2)
    check("utilization over time", result["utilization"]["overTime"], 2100 / 5400)
    check("incidents in the hour", result["incidentsPerHour"], [{"hour": "2025-01-01T10:00:00Z", "incidents": 2}])
    check("hours without incidents are included",
          [row["incidents"] for row in stats("08:30:00", "11:30:00")["incidentsPerHour"]], [0, 1, 2, 0])

    print("Empty values and bad input")
    result = stats("01:00:00", "02:00:00")
    check("no arrivals gives null", result["responseTime"]["averageSeconds"], None)
    check("nobody on duty gives null", result["utilization"]["overTime"], None)
    check("from after to", get("/api/admin/stats", **{"from": "2025-01-02T00:00:00Z", "to": "2025-01-01T00:00:00Z"})[0], 400)
    check("range over 31 days", get("/api/admin/stats", **{"from": "2024-01-01T00:00:00Z"})[0], 400)
    check("from is not a time", get("/api/admin/stats", **{"from": "yesterday"})[0], 400)
    check("bad cursor", get("/api/admin/feed", before="abc")[0], 400)
    check("page size 0", get("/api/admin/feed", limit=0)[0], 400)
    check("unknown path is 404, not 401", get("/api/admin/nothing")[0], 404)
    check("default statistics window", get("/api/admin/stats")[0], 200)

    print("The feed returns every event exactly once, newest first")
    cur.execute("""
        SELECT CONCAT(id, '-', type) FROM (
            SELECT id, created_at AS at, 0 AS n, 'REPORTED' AS type FROM incidents
            UNION ALL SELECT id, assigned_at, 1, 'ASSIGNED' FROM incidents WHERE assigned_at IS NOT NULL
            UNION ALL SELECT id, arrived_at,  2, 'ARRIVED'  FROM incidents WHERE arrived_at  IS NOT NULL
            UNION ALL SELECT id, resolved_at, 3, 'RESOLVED' FROM incidents WHERE resolved_at IS NOT NULL) AS e
        ORDER BY at DESC, id DESC, n DESC""")
    expected = [row[0] for row in cur.fetchall()]
    for size in (1, 3, 200):  # 1 and 3 split events that share a time across pages
        # Small pages start at the test's own events, so the run stays short
        wanted = expected if size == 200 else expected[-16:]
        params = {"limit": size}
        if size != 200:
            params["before"] = "1735776000000-0-0"  # 2 January 2025
        seen = []
        while True:
            page = get("/api/admin/feed", **params)[1]
            seen += [event["id"] for event in page["events"]]
            if page["nextCursor"] is None:
                break
            params["before"] = page["nextCursor"]
        check(f"page size {size}: {len(wanted)} events", seen == wanted, True)

    print("Active incidents and access")
    cur.execute("SELECT COUNT(*) FROM incidents WHERE status <> 'resolved'")
    check("active incidents", len(get("/api/admin/incidents/active")[1]), cur.fetchone()[0])
    for path in ("/api/admin/incidents/active", "/api/admin/stats", "/api/admin/feed"):
        check(f"citizen is refused: {path}", get(path, token=os.environ["OTHER_TOKEN"])[0], 403)
finally:
    cur.execute("DELETE FROM incidents WHERE reporter_id = %s", (citizen,))
    cur.execute("DELETE FROM users WHERE id IN (%s, %s, %s)", (citizen, unit_a, unit_b))
    db.close()

if failures:
    raise SystemExit(f"{failures} dashboard checks failed.")
print("All dashboard checks passed.")
