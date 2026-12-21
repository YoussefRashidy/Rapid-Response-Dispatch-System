"""Citizen load-test script.

A pool of citizen accounts reports incidents at random locations inside the
fixed city area, spread evenly across the tier's time window. It has no
WebSocket: the citizen app's job in this test is to create load.

Run through run_tier.py (which coordinates the start) or directly:

    python citizen.py --tier baseline --run-dir results/baseline/<run>
"""
from __future__ import annotations

import argparse
import asyncio
import random
from pathlib import Path

from common import (Api, Metrics, load_config, signup_or_login,
                    sleep_until, wait_for_start, write_json)
from routes import GridRoutes

DESCRIPTIONS = [
    "Collision on the main road",
    "Person injured",
    "Fire in a building",
    "Medical emergency",
    "Crowd trouble",
    "Vehicle on fire",
    "Someone unconscious",
    "Gas smell inside a shop",
]


async def create_citizens(api: Api, config: dict) -> list[dict]:
    pool = config["accounts"]["citizenPool"]
    password = config["accounts"]["password"]
    pattern = config["accounts"]["citizenEmail"]
    semaphore = asyncio.Semaphore(config["run"]["signupConcurrency"])

    async def one(number: int) -> dict:
        async with semaphore:
            return await signup_or_login(api, pattern.format(n=number), password,
                                         f"Load Citizen {number}", "CITIZEN")

    return list(await asyncio.gather(*(one(number) for number in range(1, pool + 1))))


async def report(api: Api, citizen: dict, config: dict, grid: GridRoutes,
                 semaphore: asyncio.Semaphore) -> None:
    async with semaphore:
        latitude, longitude = grid.street_point()
        await api.call(
            "POST", "/api/incidents", token=citizen["token"], endpoint="report",
            body={"latitude": round(latitude, 6), "longitude": round(longitude, 6),
                  "severity": random.randint(1, 5),
                  "description": random.choice(DESCRIPTIONS)})


async def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--machine-index", type=int, default=0)
    parser.add_argument("--start-at", type=float, default=None)
    parser.add_argument("--config", default=None)
    parser.add_argument("--server-url", default=None,
                        help="override server.baseUrl (for a server on another port or machine)")
    args = parser.parse_args()

    config = load_config(args.config)
    if args.server_url:
        config["server"]["baseUrl"] = args.server_url
    tier = config["tiers"][args.tier]
    run_dir = Path(args.run_dir)
    metrics = Metrics("citizen")

    async with Api(config["server"]["baseUrl"], metrics) as api:
        grid = GridRoutes(config)
        citizens = await create_citizens(api, config)
        metrics.note("citizens", len(citizens))
        start = await wait_for_start(run_dir, "citizen", args.start_at,
                                     config["run"]["warmupTimeoutSeconds"])
        metrics.note("windowStartedAt", start)

        total = tier["incidents"]
        window = tier["windowSeconds"]
        semaphore = asyncio.Semaphore(config["run"]["reportConcurrency"])
        tasks = []
        for index in range(total):
            due = start + (index + 0.5) * window / total
            due += random.uniform(-0.3, 0.3) * window / total
            await sleep_until(due)
            citizen = citizens[index % len(citizens)]
            tasks.append(asyncio.create_task(report(api, citizen, config, grid, semaphore)))
        await asyncio.gather(*tasks)
        metrics.note("reports", total)

    write_json(run_dir / "citizen.json", metrics.to_dict())
    print(f"citizen: {tier['incidents']} incidents over {tier['windowSeconds']}s", flush=True)


if __name__ == "__main__":
    asyncio.run(main())
