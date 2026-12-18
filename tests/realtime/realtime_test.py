"""Checks the WebSocket messages against a running API, then holds 500 operator connections open under load.

run_checks.ps1 starts the API on a disposable database and runs this script. It needs API_URL, JWT_SECRET
and the DB_* variables, and expects app.realtime.auth-timeout=2s and app.realtime.ping-interval=2s.
"""
import asyncio
import base64
import hashlib
import hmac
import json
import os
import random
import socket
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import mysql.connector
from websockets.asyncio.client import connect
from websockets.exceptions import ConnectionClosed

API = os.environ["API_URL"]
WS = API.replace("http", "ws", 1) + "/ws"
OPERATORS = 500
LOAD_SECONDS = 15
LOCATION_EVERY = 2.5  # 500 operators = 200 locations per second
# Far from the positions other tests use, so their leftovers cannot take part
LAT, LNG = 24.09, 32.90
failures = 0


def check(name, passed, detail=""):
    global failures
    failures += not passed
    print(f"      {'PASS' if passed else 'FAIL'}: {name}" + (f" ({detail})" if detail else ""), flush=True)


def token(user_id, role, expires_in=3600):
    def part(raw):
        return base64.urlsafe_b64encode(raw).rstrip(b"=")
    now = int(time.time())
    body = part(b'{"alg":"HS256","typ":"JWT"}') + b"." + part(json.dumps(
        {"sub": str(user_id), "role": role, "iat": now, "exp": now + expires_in}).encode())
    signature = hmac.new(os.environ["JWT_SECRET"].encode(), body, hashlib.sha256).digest()
    return (body + b"." + part(signature)).decode()


db = mysql.connector.connect(
    host=os.environ["DB_HOST"], port=int(os.environ["DB_PORT"]), user=os.environ["DB_USER"],
    password=os.environ["DB_PASSWORD"], database=os.environ["DB_NAME"], autocommit=True)
cur = db.cursor()
pool = ThreadPoolExecutor(50)
users = []


def rest(method, path, auth=None, body=None):
    request = urllib.request.Request(API + path, method=method, data=json.dumps(body or {}).encode()
                                     if method == "POST" else None, headers={"Content-Type": "application/json"})
    if auth:
        request.add_header("Authorization", f"Bearer {auth}")
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            text = response.read()
            return response.status, json.loads(text) if text else None
    except urllib.error.HTTPError as error:
        return error.code, None


def call(*args):
    return asyncio.get_running_loop().run_in_executor(pool, lambda: rest(*args))


class Client:
    """A user with a connection. Keeps every message it receives."""

    def __init__(self, user_id, role):
        self.id, self.role, self.token = user_id, role, token(user_id, role)
        self.messages, self.socket, self.reader = [], None, None

    async def connect(self):
        # ping_interval=None: the server sends the pings, and the library answers them
        self.socket = await connect(WS, ping_interval=None, open_timeout=30)
        await self.socket.send(json.dumps({"type": "auth", "token": self.token}))
        self.reader = asyncio.create_task(self.read())
        await self.wait(lambda m: m["type"] == "ready")
        return self

    async def read(self):
        try:
            async for raw in self.socket:
                self.messages.append(json.loads(raw) | {"received": time.time()})
        except ConnectionClosed:
            pass

    def found(self, match):
        return [m for m in self.messages if match(m)]

    async def wait(self, match, seconds=10):
        end = time.time() + seconds
        while time.time() < end:
            if self.found(match):
                return self.found(match)[0]
            await asyncio.sleep(0.01)
        return None

    async def post(self, path, body=None):
        return await call("POST", path, self.token, body)

    async def on_duty(self, spread=0.0):
        return await self.post("/api/operators/me/duty/on", position(spread))

    async def report(self, severity=3):
        status, body = await self.post("/api/incidents", position() | {"severity": severity, "description": "Realtime test"})
        assert status == 201, status
        return body["id"]


def position(spread=0.0):
    return {"latitude": round(LAT + random.uniform(-spread, spread), 6),
            "longitude": round(LNG + random.uniform(-spread, spread), 6)}


def add_users(role, count, prefix):
    cur.executemany("INSERT INTO users (role, full_name, email, password_hash) VALUES (%s, %s, %s, 'x')",
                    [(role, f"{prefix} {i}", f"{prefix}{i}@realtime.test") for i in range(count)])
    cur.execute("SELECT id FROM users WHERE email LIKE %s ORDER BY id", (f"{prefix}%@realtime.test",))
    ids = [row[0] for row in cur.fetchall()]
    if role == "operator":
        cur.executemany("INSERT INTO operators (user_id, callsign) VALUES (%s, %s)",
                        [(user_id, f"{prefix}{i}") for i, user_id in enumerate(ids)])
    users.extend(ids)
    return [Client(user_id, role) for user_id in ids]


def incident_is(kind, incident_id, status=None):
    return lambda m: (m["type"] == kind and m["data"]["id"] == incident_id
                      and status in (None, m["data"]["status"]))


async def close_code(first_message):
    connection = await connect(WS, ping_interval=None)
    if first_message is not None:
        await connection.send(first_message)
    await asyncio.wait_for(connection.wait_closed(), 10)
    return connection.close_code


async def check_sign_in(citizen):
    print("Signing in")
    auth = lambda value: json.dumps({"type": "auth", "token": value})
    cases = [("no token in time", None, 4408), ("not JSON", "hello", 4401),
             ("wrong token", auth(citizen.token[:-3] + "abc"), 4401),
             ("expired token", auth(token(citizen.id, "citizen", -10)), 4401)]
    for (name, _, expected), code in zip(cases, await asyncio.gather(*(close_code(c[1]) for c in cases))):
        check(f"{name} closes with {expected}", code == expected, f"got {code}")


async def check_lifecycle(admin, citizens, operators):
    print("The three ways to get an assignment")
    citizen, other = citizens
    first, second, killed = operators
    second_screen = await Client(citizen.id, "citizen").connect()

    await first.on_duty()
    check("admin sees the unit go on duty", await admin.wait(
        lambda m: m["type"] == "operator.updated" and m["data"]["userId"] == first.id
        and m["data"]["status"] != "OFF_DUTY") is not None)

    one = await citizen.report()
    check("new report: the operator is told", await first.wait(incident_is("mission.assigned", one)) is not None)
    check("the citizen sees the assigned unit",
          ((await citizen.wait(incident_is("incident.updated", one, "assigned"))) or {"data": {}})["data"]
          .get("operator") is not None)
    check("the citizen's second device sees it too",
          await second_screen.wait(incident_is("incident.updated", one, "assigned")) is not None)

    await first.post("/api/operators/me/location", {"latitude": 24.091, "longitude": 32.901})
    moved = await citizen.wait(lambda m: m["type"] == "operator.location" and m["data"]["latitude"] == 24.091)
    check("the citizen sees the unit move", moved is not None and moved["data"]["incidentId"] == one)
    check("admin gets the position in a batch", await admin.wait(
        lambda m: m["type"] == "locations" and any(p["operatorId"] == first.id for p in m["data"])) is not None)

    two = await other.report()  # nobody is free
    await first.post("/api/operators/me/arrive")
    await first.post("/api/operators/me/resolve")
    check("resolving: the next incident arrives", await first.wait(incident_is("mission.assigned", two)) is not None)
    for status in ("arrived", "resolved"):
        check(f"citizen and admin see '{status}'",
              None not in [await c.wait(incident_is("incident.updated", one, status)) for c in (citizen, admin)])

    three = await citizen.report()  # nobody is free
    await second.on_duty()
    check("going on duty: the waiting incident arrives",
          await second.wait(incident_is("mission.assigned", three)) is not None)

    print("A connection that dies does not affect the assignment")
    await killed.on_duty()
    killed.socket.transport.abort()
    four = await citizen.report()
    await citizen.wait(incident_is("incident.updated", four, "assigned"))
    cur.execute("SELECT operator_id, status FROM incidents WHERE id = %s", (four,))
    check("the incident is assigned in the database", cur.fetchone() == (killed.id, "assigned"))
    killed.messages.clear()
    await killed.connect()
    status, mission = await call("GET", "/api/operators/me/mission", killed.token)
    check("after reconnecting, REST returns the mission", status == 200 and mission["id"] == four)

    print("Who receives what")
    mine, theirs = {one, three, four}, {two}
    allowed = {"ready", "incident.updated", "operator.location"}
    for client, incidents in ((citizen, mine), (other, theirs)):
        seen = {m["data"].get("incidentId", m["data"].get("id")) for m in client.messages if m["type"] != "ready"}
        check("a citizen only hears about their own incidents",
              {m["type"] for m in client.messages} <= allowed and seen <= incidents, f"{len(seen)} incidents")
    check("operators only get their missions", all(
        m["type"] in ("ready", "mission.assigned") and (m["type"] == "ready" or m["data"]["operatorId"] == c.id)
        for c in (first, second) for m in c.messages))
    check("each mission is announced once", sorted(
        m["data"]["id"] for c in (first, second) for m in c.messages if m["type"] == "mission.assigned")
        == sorted([one, two, three]))
    check("admin gets statistics", await admin.wait(lambda m: m["type"] == "stats", 7) is not None)

    status, body = await call("POST", "/api/auth/signup", None, {
        "fullName": "New Unit", "email": "signup@realtime.test", "password": "test-password-1", "role": "OPERATOR"})
    if status == 201:
        users.append(body["userId"])
    check("admin sees a unit sign up", status == 201 and await admin.wait(
        lambda m: m["type"] == "operator.updated" and m["data"]["userId"] == body["userId"]) is not None)


async def drive(operator, stop_at, results):
    """Sends a location every LOCATION_EVERY seconds, like the app."""
    await asyncio.sleep(random.uniform(0, LOCATION_EVERY))
    while time.time() < stop_at:
        started = time.time()
        results.append((await operator.post("/api/operators/me/location", position(0.01)))[0])
        await asyncio.sleep(max(0, LOCATION_EVERY - (time.time() - started)))


def open_silent_connection(auth_token):
    """A signed-in client that never reads or answers pings. The library always answers, so this is a plain socket."""
    address = urllib.parse.urlsplit(API)
    silent = socket.create_connection((address.hostname, address.port), timeout=10)
    silent.sendall((f"GET /ws HTTP/1.1\r\nHost: {address.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                    "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
    reply = silent.recv(12)
    assert reply == b"HTTP/1.1 101", reply
    text = json.dumps({"type": "auth", "token": auth_token}).encode()
    # A text frame of 126 to 65535 bytes, with a zero mask
    silent.sendall(b"\x81\xfe" + len(text).to_bytes(2, "big") + bytes(4) + text)
    return silent


def how_it_ended(silent):
    """Reads what the server sent meanwhile. The close message cannot get through when the client's buffer is full,
    so the server then cuts the connection instead."""
    close_message, received = (4409).to_bytes(2, "big") + b"No answer to ping", b""
    silent.settimeout(10)
    try:
        while close_message not in received:
            data = silent.recv(1 << 16)
            if not data:
                return "connection cut"
            received = received[-100:] + data
        return "close code 4409"
    except TimeoutError:
        return None  # still open
    except OSError:
        return "connection cut"
    finally:
        silent.close()


async def check_load(admin, citizens, operators):
    print(f"{OPERATORS} operators connected, each sending a location every {LOCATION_EVERY} seconds")
    for start in range(0, OPERATORS, 50):
        await asyncio.gather(*(o.connect() for o in operators[start:start + 50]))
    check("all are connected", all(o.found(lambda m: m["type"] == "ready") for o in operators))
    on_duty = await asyncio.gather(*(o.on_duty(0.01) for o in operators))
    check("all are on duty", all(status == 200 for status, _ in on_duty))

    silent_admin = await asyncio.to_thread(open_silent_connection, admin.token)

    admin.messages.clear()
    started, results = time.time(), []
    drivers = [asyncio.create_task(drive(o, started + LOAD_SECONDS, results)) for o in operators]
    await asyncio.sleep(2)
    delays = []
    for i in range(20):
        reported = time.time()
        incident_id = await citizens[i % 2].report(5)
        message = await admin.wait(incident_is("incident.updated", incident_id, "assigned"))
        operator = next((o for o in operators if message and o.id == message["data"]["operatorId"]), None)
        told = operator and await operator.wait(incident_is("mission.assigned", incident_id))
        if told:
            delays.append(told["received"] - reported)
        await asyncio.sleep(0.3)
    await asyncio.gather(*drivers)
    elapsed = time.time() - started
    await asyncio.sleep(1.5)

    check("every location was accepted", set(results) == {200},
          f"{len(results)} in {elapsed:.0f} s = {len(results) / elapsed:.0f} per second")
    closed = sum(o.socket.close_code is not None for o in operators)
    check("every operator is still connected", closed == 0, f"{closed} closed, pinged every 2 s")
    batches = admin.found(lambda m: m["type"] == "locations")
    check("admin gets about one batch per second", len(batches) <= elapsed + 4, f"{len(batches)} batches")
    check("the batches cover every unit", {p["operatorId"] for m in batches for p in m["data"]}
          >= {o.id for o in operators})
    check("all 20 reports reached their operator", len(delays) == 20)
    if delays:
        delays.sort()
        check("each within one second of being reported", delays[-1] < 1,
              f"median {delays[len(delays) // 2] * 1000:.0f} ms, slowest {delays[-1] * 1000:.0f} ms")
    ended = await asyncio.to_thread(how_it_ended, silent_admin)
    check("an admin that never reads or answers is disconnected", ended is not None, ended or "still open")


async def main():
    cur.execute("SELECT COUNT(*) FROM incidents WHERE status = 'pending'")
    if cur.fetchone()[0]:
        # They are older, so they are picked before the incidents of this test
        raise SystemExit("Run this on a database without pending incidents.")
    admin = await add_users("admin", 1, "rt-admin")[0].connect()
    citizens = add_users("citizen", 2, "rt-citizen")
    operators = add_users("operator", 3, "rt-unit")
    await asyncio.gather(*(c.connect() for c in citizens + operators))
    await check_sign_in(citizens[0])
    await check_lifecycle(admin, citizens, operators)
    await check_load(admin, citizens, add_users("operator", OPERATORS, "rt-load"))


try:
    asyncio.run(main())
finally:
    for start in range(0, len(users), 200):
        ids = users[start:start + 200]
        marks = ", ".join(["%s"] * len(ids))
        cur.execute(f"DELETE FROM incidents WHERE reporter_id IN ({marks})", ids)
    for start in range(0, len(users), 200):
        ids = users[start:start + 200]
        cur.execute(f"DELETE FROM users WHERE id IN ({', '.join(['%s'] * len(ids))})", ids)
    db.close()
    pool.shutdown(wait=False)

if failures:
    raise SystemExit(f"{failures} realtime checks failed.")
print("All realtime checks passed.")
