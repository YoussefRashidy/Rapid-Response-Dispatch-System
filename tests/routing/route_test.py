"""Checks GET /api/incidents/{id}/route against a running API.

run_checks.ps1 starts the API on a disposable database and runs this script. It needs API_URL, JWT_SECRET and the
DB_* variables. EXPECT_STREETS=1 means OSRM is running; otherwise every route must be a straight line.
"""
import base64
import hashlib
import hmac
import json
import math
import os
import time
import urllib.error
import urllib.request

import mysql.connector

EXPECT_STREETS = os.environ.get("EXPECT_STREETS") == "1"
# Two points in Downtown Alexandria, about 1.8 km apart
UNIT, INCIDENT = (31.1980, 29.9000), (31.2001, 29.9187)
FAR = (36.0, 10.0)  # in the sea: there is no street nearby
failures = 0


def check(name, passed, detail=""):
    global failures
    failures += not passed
    print(f"      {'PASS' if passed else 'FAIL'}: {name}" + (f" ({detail})" if detail else ""))


def token(user_id, role):
    def part(raw):
        return base64.urlsafe_b64encode(raw).rstrip(b"=")
    body = part(b'{"alg":"HS256","typ":"JWT"}') + b"." + part(json.dumps(
        {"sub": str(user_id), "role": role, "exp": int(time.time()) + 3600}).encode())
    return (body + b"." + part(hmac.new(os.environ["JWT_SECRET"].encode(), body, hashlib.sha256).digest())).decode()


def route(incident_id, user_id=None, role=None):
    request = urllib.request.Request(f"{os.environ['API_URL']}/api/incidents/{incident_id}/route")
    if user_id:
        request.add_header("Authorization", f"Bearer {token(user_id, role)}")
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, None


def meters(a, b):
    lat1, lng1, lat2, lng2 = map(math.radians, (*a, *b))
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    return 2 * 6370986 * math.asin(math.sqrt(h))


db = mysql.connector.connect(
    host=os.environ["DB_HOST"], port=int(os.environ["DB_PORT"]), user=os.environ["DB_USER"],
    password=os.environ["DB_PASSWORD"], database=os.environ["DB_NAME"], autocommit=True)
cur = db.cursor()
users = []


def user(role, name):
    cur.execute("INSERT INTO users (role, full_name, email, password_hash) VALUES (%s, %s, %s, 'x')",
                (role, name, f"{name}@route.test"))
    users.append(cur.lastrowid)
    return users[-1]


def move(operator, place):
    cur.execute("REPLACE INTO current_locations (operator_id, latitude, longitude, recorded_at) "
                "VALUES (%s, %s, %s, UTC_TIMESTAMP(3))", (operator, *place))


citizen, other, admin, operator = (user("citizen", "route-citizen"), user("citizen", "route-other"),
                                   user("admin", "route-admin"), user("operator", "route-unit"))
try:
    cur.execute("INSERT INTO operators (user_id, callsign) VALUES (%s, 'route-unit')", (operator,))
    # Not assigned by the dispatcher: the unit has no duty session, so the test places it itself
    cur.execute("INSERT INTO incidents (reporter_id, severity, latitude, longitude, description) "
                "VALUES (%s, 3, %s, %s, 'route test')", (citizen, *INCIDENT))
    incident = cur.lastrowid
    check("no unit yet gives 409", route(incident, citizen, "citizen")[0] == 409)

    move(operator, UNIT)
    cur.execute("UPDATE incidents SET operator_id = %s, status = 'assigned', assigned_at = UTC_TIMESTAMP(3) "
                "WHERE id = %s", (operator, incident))

    print("Who may see the route")
    answers = [route(incident, *who) for who in ((citizen, "citizen"), (operator, "operator"), (admin, "admin"))]
    check("the reporter, the unit and an admin get it", [status for status, _ in answers] == [200] * 3)
    check("another citizen gets 404", route(incident, other, "citizen")[0] == 404)
    check("an unknown incident gives 404", route(999999999, citizen, "citizen")[0] == 404)
    check("no token gives 401", route(incident)[0] == 401)

    print("With OSRM" if EXPECT_STREETS else "Without OSRM")
    result = answers[0][1]
    line = [(lat, lng) for lng, lat in result["line"]["coordinates"]]
    straight = meters(UNIT, INCIDENT)
    detail = f"{result['distanceMeters']} m, {result['etaSeconds']} s, {len(line)} points; straight line {straight:.0f} m"
    if EXPECT_STREETS:
        length = sum(meters(a, b) for a, b in zip(line, line[1:]))
        check("the route follows streets", not result["approximate"] and len(line) > 10
              and result["distanceMeters"] > straight, detail)
        check("the line is as long as the distance", abs(length - result["distanceMeters"]) < 0.01 * length)
    else:
        check("the route is a straight line marked as approximate",
              result["approximate"] and line == [UNIT, INCIDENT] and abs(result["distanceMeters"] - straight) <= 1, detail)
    check("the line starts at the unit and ends at the incident",
          meters(line[0], UNIT) < 100 and meters(line[-1], INCIDENT) < 100)
    check("the arrival time is distance / 120 km/h",
          abs(result["etaSeconds"] - result["distanceMeters"] / (120 / 3.6)) <= 1.1)

    move(operator, FAR)
    status, result = route(incident, citizen, "citizen")
    check("a unit far from any street gets a straight line", status == 200 and result["approximate"])

    cur.execute("UPDATE incidents SET status = 'arrived', arrived_at = UTC_TIMESTAMP(3) WHERE id = %s", (incident,))
    check("after arriving there is no route (409)", route(incident, citizen, "citizen")[0] == 409)
finally:
    cur.execute("DELETE FROM incidents WHERE reporter_id = %s", (citizen,))
    cur.execute(f"DELETE FROM users WHERE id IN ({', '.join(map(str, users))})")
    db.close()

if failures:
    raise SystemExit(f"{failures} route checks failed.")
print("All route checks passed.")
