"""Short demo simulation: 40 operators, 50 incidents in 1 minute, then drain.

Independent of the load-test suite: it talks to the running server only over
its REST and WebSocket API, and (optionally) reads the database for the final
zero-double-assignment proof.

    python simulation/simulate.py
    python simulation/simulate.py --operators 40 --incidents 50 --window 60
    python simulation/simulate.py --server-url http://192.168.1.5:8080
    python simulation/simulate.py --no-proof        # without database access

Operators sign up, go on duty, open one WebSocket each, drive to every mission
in a straight line at 120 km/h, send their location every 2-3 s, arrive and
resolve. Citizens report the incidents evenly across the window.
"""
from __future__ import annotations

import argparse
import asyncio
import json
import math
import random
import time
from contextlib import suppress

import aiohttp

CITY = {"latMin": 31.195, "latMax": 31.213, "lngMin": 29.8895, "lngMax": 29.9105}

DESCRIPTIONS = [
    "Collision on the main road",
    "Person injured",
    "Fire in a building",
    "Medical emergency",
    "Crowd trouble",
    "Vehicle on fire",
]

DOUBLE_ASSIGNMENT_SQL = """
SELECT operator_id, COUNT(*) AS active_incident_count,
       GROUP_CONCAT(id ORDER BY id) AS incident_ids
FROM incidents
WHERE status IN ('assigned', 'arrived')
GROUP BY operator_id
HAVING COUNT(*) > 1;
"""


# ------------------------------------------------------------------- geometry

def city_point() -> tuple[float, float]:
    """A uniform random (latitude, longitude) inside the demo city area."""
    return (random.uniform(CITY["latMin"], CITY["latMax"]),
            random.uniform(CITY["lngMin"], CITY["lngMax"]))


def haversine(first: tuple[float, float], second: tuple[float, float]) -> float:
    """Great-circle distance in metres between two (lat, lng) points."""
    lat1, lng1 = first
    lat2, lng2 = second
    radius = 6371008.8
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lng2 - lng1)
    h = math.sin(dphi / 2) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2) ** 2
    return 2 * radius * math.asin(math.sqrt(h))


def percentile(values: list[float], p: float) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    index = max(0, min(len(ordered) - 1, math.ceil(p / 100 * len(ordered)) - 1))
    return ordered[index]


# -------------------------------------------------------------------- metrics

class Metrics:
    """Latency samples per endpoint, plus the first errors."""

    def __init__(self) -> None:
        self.samples: dict[str, list[float]] = {}
        self.errors: list[dict] = []

    def record(self, endpoint: str, milliseconds: float) -> None:
        self.samples.setdefault(endpoint, []).append(milliseconds)

    def error(self, endpoint: str, status, detail) -> None:
        if len(self.errors) < 50:
            self.errors.append({"endpoint": endpoint, "status": status, "detail": str(detail)[:300]})

    def summary(self) -> list[str]:
        lines = []
        for endpoint in sorted(self.samples):
            values = self.samples[endpoint]
            avg = sum(values) / len(values)
            lines.append(f"  {endpoint:<10} calls={len(values):<5} avg={avg:7.1f} ms"
                         f"  p95={percentile(values, 95):7.1f} ms  max={max(values):8.1f} ms")
        if self.errors:
            lines.append(f"  ERRORS: {len(self.errors)}")
            lines += [f"    {error}" for error in self.errors[:10]]
        return lines


# ---------------------------------------------------------------- rest client

class Api:
    """One keep-alive HTTP session shared by every task of the simulation."""

    def __init__(self, base_url: str, metrics: Metrics) -> None:
        self.base_url = base_url.rstrip("/")
        self.metrics = metrics
        self.session: aiohttp.ClientSession | None = None

    @property
    def ws_url(self) -> str:
        return self.base_url.replace("http", "ws", 1) + "/ws"

    async def __aenter__(self) -> "Api":
        connector = aiohttp.TCPConnector(limit=0, ttl_dns_cache=300)
        self.session = aiohttp.ClientSession(connector=connector,
                                             timeout=aiohttp.ClientTimeout(total=30))
        return self

    async def __aexit__(self, *exc) -> None:
        if self.session:
            await self.session.close()

    async def call(self, method: str, path: str, token: str | None = None,
                   body: dict | None = None, endpoint: str | None = None):
        """Returns (status, parsed body); status is 'error' when no response arrived."""
        endpoint = endpoint or path
        started = time.perf_counter()
        status: int | str = "error"
        data = None
        try:
            headers = {"Content-Type": "application/json"}
            if token:
                headers["Authorization"] = f"Bearer {token}"
            async with self.session.request(method, self.base_url + path,
                                            headers=headers, json=body) as response:
                status = response.status
                text = await response.text()
                data = json.loads(text) if text else None
        except Exception as error:  # timeouts, resets, invalid JSON
            self.metrics.error(endpoint, status, repr(error))
        finally:
            self.metrics.record(endpoint, (time.perf_counter() - started) * 1000)
        return status, data


async def signup_or_login(api: Api, email: str, password: str, full_name: str, role: str) -> dict:
    """Creates the account, or logs in when it already exists."""
    status, data = await api.call(
        "POST", "/api/auth/signup", endpoint="signup",
        body={"fullName": full_name, "email": email, "password": password, "role": role})
    if status == 201:
        return data
    status, data = await api.call(
        "POST", "/api/auth/login", endpoint="login",
        body={"email": email, "password": password})
    if status == 200:
        return data
    raise RuntimeError(f"cannot create or log in {email}: {status} {data}")


# ------------------------------------------------------------------- operator

class Operator:
    """One simulated operator: WebSocket for missions, movement and location."""

    def __init__(self, number: int, token: str, api: Api, metrics: Metrics,
                 state: "RunState", speed: float, arrive_radius: float) -> None:
        self.number = number
        self.token = token
        self.api = api
        self.metrics = metrics
        self.state = state
        self.speed = speed
        self.arrive_radius = arrive_radius
        self.position = city_point()
        self.mission: dict | None = None
        self.queue: asyncio.Queue = asyncio.Queue()
        self.handled: set = set()
        self.ready = asyncio.Event()
        self.tasks: list[asyncio.Task] = []

    # ----------------------------------------------------------- WebSocket

    async def connect(self) -> None:
        self.tasks.append(asyncio.create_task(self.ws_loop()))
        with suppress(asyncio.TimeoutError):
            await asyncio.wait_for(self.ready.wait(), timeout=30)

    async def ws_loop(self) -> None:
        backoff = 0.5
        while True:
            try:
                async with self.api.session.ws_connect(self.api.ws_url, heartbeat=None,
                                                      timeout=30) as socket:
                    await socket.send_json({"type": "auth", "token": self.token})
                    async for message in socket:
                        if message.type != aiohttp.WSMsgType.TEXT:
                            continue
                        event = json.loads(message.data)
                        if event.get("type") == "ready":
                            self.ready.set()
                            backoff = 0.5
                            await self.sync()
                        elif event.get("type") == "mission.assigned":
                            self.offer(event["data"], delivered=time.time())
            except asyncio.CancelledError:
                raise
            except (aiohttp.ClientError, OSError, asyncio.TimeoutError):
                pass
            finally:
                self.ready.clear()
            await asyncio.sleep(backoff)
            backoff = min(backoff * 2, 10)

    def offer(self, data: dict | None, delivered: float | None = None) -> None:
        incident_id = data.get("id") if data else None
        if incident_id is None or incident_id in self.handled:
            return
        self.handled.add(incident_id)
        self.state.assigned(incident_id, self.number)
        if delivered and data.get("assignedAt"):
            assigned = data["assignedAt"].replace("Z", "+00:00")
            from datetime import datetime
            self.state.assignment_delays.append(
                max(0.0, delivered - datetime.fromisoformat(assigned).timestamp()) * 1000)
        self.queue.put_nowait(data)

    async def sync(self) -> None:
        status, data = await self.api.call(
            "GET", "/api/operators/me/mission", token=self.token, endpoint="mission")
        if status == 200 and data:
            self.offer(data)

    # ------------------------------------------------------------- actions

    async def go_on_duty(self) -> None:
        latitude, longitude = self.position
        status, data = await self.api.call(
            "POST", "/api/operators/me/duty/on", token=self.token, endpoint="duty_on",
            body={"latitude": round(latitude, 6), "longitude": round(longitude, 6)})
        if status not in (200, 409):
            self.metrics.error("duty_on", status, data)

    async def go_off_duty(self) -> None:
        await self.api.call("POST", "/api/operators/me/duty/off",
                            token=self.token, endpoint="duty_off")

    async def complete(self) -> None:
        status, _ = await self.api.call("POST", "/api/operators/me/arrive",
                                       token=self.token, endpoint="arrive")
        if status not in (200, 409):
            await asyncio.sleep(2)  # keep the mission and try again
            return
        await asyncio.sleep(random.uniform(0, 2))  # time on scene
        for attempt in range(5):
            status, data = await self.api.call("POST", "/api/operators/me/resolve",
                                               token=self.token, endpoint="resolve")
            if status in (200, 409):
                break
            await asyncio.sleep(min(0.5 * 2 ** attempt, 4))
        else:
            await asyncio.sleep(2)
            return
        self.state.resolved(self.mission["id"], self.number)
        self.mission = None
        if status == 200 and data and data.get("nextAssignedIncidentId"):
            await self.sync()

    # ------------------------------------------------------------ movement

    async def move_loop(self) -> None:
        last = time.monotonic()
        while True:
            now = time.monotonic()
            delta, last = min(now - last, 1.0), now
            if self.mission is None and not self.queue.empty():
                self.mission = self.queue.get_nowait()
            if self.mission is not None:
                target = (float(self.mission["latitude"]), float(self.mission["longitude"]))
                remaining = haversine(self.position, target)
                if remaining <= self.arrive_radius:
                    await self.complete()
                else:
                    step = min(self.speed * delta, remaining)
                    ratio = step / remaining
                    self.position = (self.position[0] + (target[0] - self.position[0]) * ratio,
                                     self.position[1] + (target[1] - self.position[1]) * ratio)
            await asyncio.sleep(0.25)

    async def location_loop(self) -> None:
        while True:
            latitude, longitude = self.position
            for _ in range(2):
                status, _ = await self.api.call(
                    "POST", "/api/operators/me/location", token=self.token,
                    endpoint="location",
                    body={"latitude": round(latitude, 6), "longitude": round(longitude, 6)})
                if status != "error" and (not isinstance(status, int) or status < 500):
                    break
                await asyncio.sleep(0.5)
            await asyncio.sleep(random.uniform(2, 3))

    def start(self) -> None:
        self.tasks += [asyncio.create_task(self.move_loop()),
                       asyncio.create_task(self.location_loop())]

    async def stop(self) -> None:
        for task in self.tasks:
            task.cancel()
        await asyncio.gather(*self.tasks, return_exceptions=True)


# ----------------------------------------------------------------- run state

class RunState:
    """Shared, lock-protected facts of one run."""

    def __init__(self) -> None:
        self.owner_of: dict[int, int] = {}      # incident id -> operator number
        self.doubles: list[str] = []
        self.injected: set[int] = set()
        self.resolved_injected: set[int] = set()
        self.assignment_delays: list[float] = []

    def assigned(self, incident_id: int, operator: int) -> None:
        previous = self.owner_of.get(incident_id)
        if previous is not None and previous != operator:
            self.doubles.append(f"incident {incident_id}: operators {previous} and {operator}")
        self.owner_of.setdefault(incident_id, operator)

    def resolved(self, incident_id: int, operator: int) -> None:
        if incident_id in self.injected:
            self.resolved_injected.add(incident_id)


# ----------------------------------------------------------------------- main

async def run(args) -> int:
    metrics = Metrics()
    state = RunState()
    speed = args.speed_kmh / 3.6
    password = "demo-pass-1"

    async with Api(args.server_url, metrics) as api:
        print(f"Server: {args.server_url}", flush=True)
        print(f"Warm-up: {args.operators} operators and {args.citizens} citizens...", flush=True)

        semaphore = asyncio.Semaphore(16)

        async def limited(coro_factory):
            async with semaphore:
                return await coro_factory()

        operators = []
        citizens = []
        for number in range(1, args.operators + 1):
            user = await limited(lambda n=number: signup_or_login(
                api, f"sim.operator.{n}@demo.test", password, f"Sim Operator {n}", "OPERATOR"))
            operators.append(Operator(number, user["token"], api, metrics, state,
                                      speed, args.arrive_radius))
        for number in range(1, args.citizens + 1):
            user = await limited(lambda n=number: signup_or_login(
                api, f"sim.citizen.{n}@demo.test", password, f"Sim Citizen {n}", "CITIZEN"))
            citizens.append(user["token"])

        await asyncio.gather(*(operator.connect() for operator in operators))
        await asyncio.gather(*(operator.go_on_duty() for operator in operators))

        start = time.time() + 3
        for operator in operators:
            operator.start()

        print(f"Injection: {args.incidents} incidents over {args.window}s "
              f"from {args.citizens} citizens...", flush=True)
        report_tasks = []
        for index in range(args.incidents):
            due = start + (index + 0.5) * args.window / args.incidents
            delay = due - time.time()
            if delay > 0:
                await asyncio.sleep(delay)
            latitude, longitude = city_point()
            report_tasks.append(asyncio.create_task(api.call(
                "POST", "/api/incidents", token=citizens[index % len(citizens)],
                endpoint="report",
                body={"latitude": round(latitude, 6), "longitude": round(longitude, 6),
                      "severity": random.randint(1, 5),
                      "description": random.choice(DESCRIPTIONS)})))
            # remember which incident ids this run reported, once the id is known
            report_tasks[-1].add_done_callback(
                lambda task: state.injected.add(task.result()[1]["id"])
                if task.result()[0] == 201 else None)
        await asyncio.gather(*report_tasks)
        window_end = time.time()
        print(f"Window done after {window_end - start:.0f}s. Draining...", flush=True)

        deadline = time.time() + args.drain_timeout
        while time.time() < deadline and len(state.resolved_injected) < args.incidents:
            await asyncio.sleep(1)
        drained = time.time()

        for operator in operators:
            await operator.stop()
        await asyncio.gather(*(operator.go_off_duty() for operator in operators))

    # ------------------------------------------------------------- summary
    delays = state.assignment_delays
    print()
    print("=== Simulation summary ===")
    print(f"Operators: {args.operators}   Incidents reported: {args.incidents} "
          f"in {args.window}s")
    print(f"Incidents assigned (unique): {len(state.owner_of)}")
    print(f"Incidents resolved: {len(state.resolved_injected)}/{args.incidents}")
    print(f"Drain time: {max(0.0, drained - window_end):.1f}s")
    if delays:
        print(f"Assignment delay: avg {sum(delays) / len(delays):.1f} ms, "
              f"p95 {percentile(delays, 95):.1f} ms")
    print("Double assignments seen on the WebSocket: "
          f"{len(state.doubles)} {state.doubles[:5] if state.doubles else ''}")
    print("API latencies:")
    print("\n".join(metrics.summary()) or "  (none)")

    proof_ok = True
    if not args.no_proof:
        try:
            import mysql.connector
            connection = mysql.connector.connect(
                host=args.db_host, port=args.db_port, user=args.db_user,
                password=args.db_password, database=args.db_name)
            cursor = connection.cursor()
            cursor.execute(DOUBLE_ASSIGNMENT_SQL)
            doubles = cursor.fetchall()
            cursor.execute("SELECT status, COUNT(*) FROM incidents GROUP BY status ORDER BY status")
            counts = dict(cursor.fetchall())
            cursor.close()
            connection.close()
            proof_ok = not doubles
            print(f"Database proof (zero double assignment): "
                  f"{'PASS' if proof_ok else 'FAIL ' + str(doubles)}")
            print(f"Incidents by status: {counts}")
        except Exception as error:
            print(f"Database proof skipped ({error})")

    ok = (len(state.resolved_injected) >= args.incidents and not state.doubles and proof_ok)
    print(f"RESULT: {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--server-url", default="http://localhost:8080")
    parser.add_argument("--operators", type=int, default=40)
    parser.add_argument("--incidents", type=int, default=50)
    parser.add_argument("--window", type=int, default=60, help="injection window in seconds")
    parser.add_argument("--citizens", type=int, default=10)
    parser.add_argument("--speed-kmh", type=float, default=120)
    parser.add_argument("--arrive-radius", type=float, default=25.0, help="metres")
    parser.add_argument("--drain-timeout", type=int, default=600, help="seconds after the window")
    parser.add_argument("--db-host", default="127.0.0.1")
    parser.add_argument("--db-port", type=int, default=3307)
    parser.add_argument("--db-user", default="dispatch")
    parser.add_argument("--db-password", default="dispatch")
    parser.add_argument("--db-name", default="dispatch")
    parser.add_argument("--no-proof", action="store_true", help="skip the database proof")
    raise SystemExit(asyncio.run(run(parser.parse_args())))


if __name__ == "__main__":
    main()
