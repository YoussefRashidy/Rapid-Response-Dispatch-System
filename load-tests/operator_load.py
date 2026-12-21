"""Operator load-test script.

Each operator runs three concurrent loops: a WebSocket that queues assigned
missions, a movement loop that drives to them and resolves them, and a
location loop that reports its position every 2-3 seconds. Warm-up creates the
account, goes on duty and opens the socket before the shared start time.

    python operator_load.py --tier baseline --run-dir results/baseline/<run>
"""
from __future__ import annotations

import argparse
import asyncio
import json
import time
from contextlib import suppress
from pathlib import Path

import aiohttp

from common import (Api, Metrics, haversine, limited, load_config,
                    parse_time, random_seconds, signup_or_login,
                    wait_for_drain, wait_for_start, write_json)
from routes import GridRoutes


def target(mission: dict) -> tuple[float, float]:
    return float(mission["latitude"]), float(mission["longitude"])


class Operator:
    def __init__(self, token: str, config: dict, api: Api,
                 metrics: Metrics, grid: GridRoutes):
        self.token, self.config, self.api = token, config, api
        self.metrics, self.grid = metrics, grid
        self.speed = config["simulation"]["operatorSpeedKmh"] / 3.6
        self.ws_url = api.ws_url + "/ws"
        self.position = grid.street_point()
        self.mission = None
        self.missions = asyncio.Queue()
        self.path = None
        self.distance = 0.0
        self.idle_path = None
        self.idle_distance = 0.0
        self.ready = asyncio.Event()
        self.tasks: list[asyncio.Task] = []

    # ------------------------------------------------------------- WebSocket

    async def connect(self) -> None:
        self.tasks.append(asyncio.create_task(self.ws_loop()))
        with suppress(asyncio.TimeoutError):
            await asyncio.wait_for(self.ready.wait(), timeout=30)

    async def ws_loop(self) -> None:
        backoff = 0.5
        while True:
            try:
                async with self.api.session.ws_connect(self.ws_url, heartbeat=None,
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

    # --------------------------------------------------------------- missions

    def offer(self, data: dict | None, delivered: float | None = None) -> None:
        incident_id = data.get("id") if data else None
        # The server keeps at most one active mission per operator, so a queued
        # mission means this message is a repeat (messages are not counted).
        if incident_id is None or (self.mission and self.mission["id"] == incident_id) \
                or not self.missions.empty():
            return
        if delivered:
            assigned = parse_time(data.get("assignedAt"))
            if assigned:
                self.metrics.assignment_delays_ms.append(
                    round(max(0.0, delivered - assigned) * 1000, 3))
        self.missions.put_nowait(data)

    async def sync(self) -> None:
        status, data = await self.api.call(
            "GET", "/api/operators/me/mission", token=self.token, endpoint="mission")
        if status == 200 and data:
            self.offer(data)

    # ---------------------------------------------------------------- actions

    async def go_on_duty(self) -> None:
        status, data = await self.api.call(
            "POST", "/api/operators/me/duty/on", token=self.token, endpoint="duty_on",
            body={"latitude": round(self.position[0], 6),
                  "longitude": round(self.position[1], 6)})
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
        await asyncio.sleep(random_seconds(self.config["simulation"]["onSceneSeconds"]))
        for attempt in range(5):
            status, data = await self.api.call("POST", "/api/operators/me/resolve",
                                               token=self.token, endpoint="resolve")
            if status in (200, 409):
                break
            await asyncio.sleep(min(0.5 * 2 ** attempt, 4))
        else:
            await asyncio.sleep(2)  # still arrived in the database; retry next tick
            return
        self.mission = None
        if status == 200 and data and data.get("nextAssignedIncidentId"):
            await self.sync()

    # --------------------------------------------------------------- movement

    async def move_loop(self) -> None:
        last, next_sync = time.monotonic(), 0.0
        radius = self.config["simulation"]["arriveRadiusMeters"]
        while True:
            now = time.monotonic()
            delta, last = min(now - last, 1.0), now
            if self.mission is None and not self.missions.empty():
                self.mission = self.missions.get_nowait()
                self.path = self.grid.path(self.position, target(self.mission))
                self.distance = 0.0
            if self.mission is None:
                if self.idle_path is None or self.idle_distance >= self.idle_path.length:
                    self.idle_path = self.grid.path(self.grid.street_point(),
                                                    self.grid.street_point())
                    self.idle_distance = 0.0
                self.idle_distance = min(self.idle_path.length,
                                        self.idle_distance + self.speed * delta)
                self.position = self.idle_path.at(self.idle_distance)
            else:
                self.distance = min(self.path.length, self.distance + self.speed * delta)
                self.position = self.path.at(self.distance)
                if (self.distance >= self.path.length - 0.5
                        or haversine(self.position, target(self.mission)) <= radius):
                    await self.complete()
            if not self.ready.is_set() and time.time() >= next_sync:
                next_sync = time.time() + 5  # REST safety net while the socket is down
                await self.sync()
            await asyncio.sleep(self.config["simulation"]["tickSeconds"])

    async def location_loop(self) -> None:
        while True:
            body = {"latitude": round(self.position[0], 6),
                    "longitude": round(self.position[1], 6)}
            for _ in range(2):
                status, _ = await self.api.call(
                    "POST", "/api/operators/me/location", token=self.token,
                    endpoint="location", body=body)
                if status != "error" and (not isinstance(status, int) or status < 500):
                    break
                await asyncio.sleep(0.5)
            await asyncio.sleep(random_seconds(
                self.config["simulation"]["locationEverySeconds"]))

    def start(self) -> None:
        self.tasks += [asyncio.create_task(self.move_loop()),
                       asyncio.create_task(self.location_loop())]

    async def stop(self) -> None:
        for task in self.tasks:
            task.cancel()
        await asyncio.gather(*self.tasks, return_exceptions=True)


# ------------------------------------------------------------------- warm-up

async def sign_up(number: int, api: Api, config: dict,
                  metrics: Metrics, grid: GridRoutes) -> Operator:
    user = await signup_or_login(
        api, config["accounts"]["operatorEmail"].format(n=number),
        config["accounts"]["password"], f"Load Operator {number}", "OPERATOR")
    return Operator(user["token"], config, api, metrics, grid)


# ----------------------------------------------------------------------- main

async def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--machine-index", type=int, default=0)
    parser.add_argument("--start-at", type=float, default=None,
                        help="shared start time (epoch seconds); otherwise the run dir's start file")
    parser.add_argument("--config", default=None)
    parser.add_argument("--server-url", default=None,
                        help="override server.baseUrl (for a server on another port or machine)")
    args = parser.parse_args()

    config = load_config(args.config)
    if args.server_url:
        config["server"]["baseUrl"] = args.server_url
    tier = config["tiers"][args.tier]
    run_dir = Path(args.run_dir)
    metrics = Metrics("operator")

    async with Api(config["server"]["baseUrl"], metrics) as api:
        grid = GridRoutes(config)
        first, last = tier["machineRanges"][args.machine_index]
        operators = await limited(
            range(first, last + 1), config["run"]["signupConcurrency"],
            lambda number: sign_up(number, api, config, metrics, grid))
        await limited(operators, config["run"]["connectConcurrency"], Operator.connect)
        await limited(operators, config["run"]["warmupConcurrency"], Operator.go_on_duty)

        start = await wait_for_start(run_dir, "operator", args.start_at,
                                     config["run"]["warmupTimeoutSeconds"])
        for operator in operators:
            operator.start()
        await asyncio.sleep(tier["windowSeconds"])
        window_end = time.time()

        drained = await wait_for_drain(config, metrics)
        metrics.notes.update({
            "operators": len(operators),
            "windowStartedAt": start,
            "windowEndedAt": window_end,
            "drainedAt": drained,
            "drainSeconds": round(drained - window_end, 3),
            "totalSeconds": round(drained - start, 3),
        })

        await asyncio.gather(*(operator.stop() for operator in operators))
        await limited(operators, config["run"]["warmupConcurrency"], Operator.go_off_duty)

    write_json(run_dir / "operator.json", metrics.to_dict())
    print(f"operator: {len(operators)} operators, "
          f"total {metrics.notes['totalSeconds']:.0f}s", flush=True)


if __name__ == "__main__":
    asyncio.run(main())
