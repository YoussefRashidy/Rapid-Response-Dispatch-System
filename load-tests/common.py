"""Shared helpers for the Rapid Response load tests.

The two load scripts (citizen.py and operator.py) and the runner (run_tier.py)
use this module for configuration, timing, metrics and the REST client.
"""
from __future__ import annotations

import asyncio
import json
import math
import random
import time
from datetime import datetime
from pathlib import Path

import aiohttp

BASE_DIR = Path(__file__).resolve().parent
REPO_ROOT = BASE_DIR.parent


# ---------------------------------------------------------------- config/files

def load_config(path: str | Path | None = None) -> dict:
    with open(path or BASE_DIR / "config.json", encoding="utf-8") as handle:
        return json.load(handle)


def read_json(path: str | Path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def write_json(path: str | Path, data) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(data, handle, indent=1)


# ------------------------------------------------------------------- geometry

def city_point(city: dict) -> tuple[float, float]:
    """A uniform random (latitude, longitude) inside the fixed city area."""
    return (random.uniform(city["latMin"], city["latMax"]),
            random.uniform(city["lngMin"], city["lngMax"]))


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
    """Nearest-rank percentile (p95 of 100 values is the 95th smallest)."""
    if not values:
        return None
    ordered = sorted(values)
    index = max(0, min(len(ordered) - 1, math.ceil(p / 100 * len(ordered)) - 1))
    return ordered[index]


# ---------------------------------------------------------------------- timing

def random_seconds(value) -> float:
    """A number, or a random value between the two ends of [min, max]."""
    if isinstance(value, (list, tuple)):
        return random.uniform(float(value[0]), float(value[1]))
    return float(value)


def parse_time(value: str | None) -> float | None:
    """An API UTC timestamp such as 2026-12-18T19:58:17.493Z -> epoch seconds."""
    if not value:
        return None
    return datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()


async def sleep_until(target: float) -> None:
    delay = target - time.time()
    if delay > 0:
        await asyncio.sleep(delay)


# --------------------------------------------------------------------- metrics

class Metrics:
    """Latency samples and errors, written to one JSON file per script.

    samples: endpoint -> [[milliseconds, status], ...]. Status is the HTTP
    code, or the string "error" when no response arrived.
    """

    def __init__(self, role: str):
        self.role = role
        self.started_at = time.time()
        self.samples: dict[str, list] = {}
        self.errors: list[dict] = []
        self.assignment_delays_ms: list[float] = []
        self.notes: dict = {}

    def record(self, endpoint: str, milliseconds: float, status) -> None:
        self.samples.setdefault(endpoint, []).append([round(milliseconds, 3), status])

    def error(self, endpoint: str, status, detail) -> None:
        if len(self.errors) < 200:
            self.errors.append({"endpoint": endpoint, "status": status,
                                "detail": str(detail)[:400], "at": time.time()})

    def note(self, key: str, value) -> None:
        self.notes[key] = value

    def to_dict(self) -> dict:
        return {
            "role": self.role,
            "startedAt": self.started_at,
            "endedAt": time.time(),
            "samples": self.samples,
            "errors": self.errors,
            "assignmentDelaysMs": self.assignment_delays_ms,
            "notes": self.notes,
        }


# ------------------------------------------------------------------ rest client

class Api:
    """One keep-alive HTTP session shared by every task of a script."""

    def __init__(self, base_url: str, metrics: Metrics):
        self.base_url = base_url.rstrip("/")
        self.metrics = metrics
        self.session: aiohttp.ClientSession | None = None

    @property
    def ws_url(self) -> str:
        return self.base_url.replace("http", "ws", 1)

    async def __aenter__(self) -> "Api":
        connector = aiohttp.TCPConnector(limit=0, ttl_dns_cache=300)
        timeout = aiohttp.ClientTimeout(total=30)
        self.session = aiohttp.ClientSession(connector=connector, timeout=timeout)
        return self

    async def __aexit__(self, *exc) -> None:
        await self.session.close()

    async def call(self, method: str, path: str, token: str | None = None,
                   body: dict | None = None, endpoint: str | None = None):
        """Returns (status, parsed body); status is "error" when no response arrived."""
        endpoint = endpoint or path
        started = time.perf_counter()
        status = "error"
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
            self.metrics.record(endpoint, (time.perf_counter() - started) * 1000, status)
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


# ------------------------------------------------------------------- database

def db_connect(config: dict):
    import mysql.connector
    settings = config["database"]
    return mysql.connector.connect(
        host=settings["host"], port=settings["port"], user=settings["user"],
        password=settings["password"], database=settings["name"], autocommit=True)


async def wait_for_drain(config: dict, metrics: Metrics) -> float:
    """Waits until no incident is pending, assigned or arrived (or the cap)."""
    deadline = time.time() + config["run"]["drainCapSeconds"]
    connection = db_connect(config)
    cursor = connection.cursor()
    query = "SELECT COUNT(*) FROM incidents WHERE status IN ('pending', 'assigned', 'arrived')"
    try:
        while time.time() < deadline:
            cursor.execute(query)
            if cursor.fetchone()[0] == 0:
                await asyncio.sleep(config["run"]["settleSeconds"])
                cursor.execute(query)
                if cursor.fetchone()[0] == 0:
                    return time.time()
            await asyncio.sleep(2)
        metrics.note("drainTimedOut", True)
        return time.time()
    finally:
        cursor.close()
        connection.close()


# ------------------------------------------------------------ run coordination

async def limited(items, limit: int, action):
    """Runs action(item) for every item, at most limit at a time."""
    semaphore = asyncio.Semaphore(limit)

    async def one(item):
        async with semaphore:
            return await action(item)

    return await asyncio.gather(*(one(item) for item in items))


def mark_ready(run_dir: str | Path, role: str) -> None:
    run_dir = Path(run_dir)
    run_dir.mkdir(parents=True, exist_ok=True)
    (run_dir / f"{role}.ready").write_text(str(time.time()), encoding="utf-8")


async def wait_for_start(run_dir: str | Path, role: str, start_at: float | None = None,
                         timeout: float = 900) -> float:
    """Waits for the shared start time: --start-at, or the runner's 'start' file."""
    run_dir = Path(run_dir)
    if start_at:
        target = float(start_at)
    else:
        mark_ready(run_dir, role)
        start_file = run_dir / "start"
        deadline = time.time() + timeout
        while not start_file.exists():
            if time.time() > deadline:
                raise TimeoutError(f"{role}: no start file in {run_dir} after {timeout:.0f}s")
            await asyncio.sleep(0.2)
        target = float(start_file.read_text(encoding="utf-8").strip())
    await sleep_until(target)
    return target
