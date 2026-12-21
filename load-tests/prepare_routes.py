"""Precomputes the street-route grid used by the operator script.

Run once with OSRM up (routing/prepare_map.ps1 starts it):

    python prepare_routes.py

For an N x N grid of nodes inside the city area it asks OSRM for every ordered
pair and stores the polylines in routing_cache/grid_<N>.json. The operator
script then never calls OSRM during a measurement, as docs/routing.md asks.
"""
from __future__ import annotations

import argparse
import asyncio
import time
from pathlib import Path

import aiohttp

from common import load_config, write_json
from routes import cache_path


def grid_nodes(city: dict, size: int) -> list[tuple[float, float]]:
    """Row-major grid: index = lat_row * size + lng_column."""
    lat_step = (city["latMax"] - city["latMin"]) / size
    lng_step = (city["lngMax"] - city["lngMin"]) / size
    return [(city["latMin"] + (row + 0.5) * lat_step,
             city["lngMin"] + (column + 0.5) * lng_step)
            for row in range(size) for column in range(size)]


async def fetch_route(session: aiohttp.ClientSession, url: str, start, end):
    request = (f"{url}/route/v1/driving/{start[1]:.6f},{start[0]:.6f};"
               f"{end[1]:.6f},{end[0]:.6f}?overview=full&geometries=geojson")
    async with session.get(request) as response:
        data = await response.json()
    if data.get("code") != "Ok" or not data.get("routes"):
        return None
    route = data["routes"][0]
    points = [[lat, lng] for lng, lat in route["geometry"]["coordinates"]]
    return {"distance": route["distance"], "points": points}


async def prepare(config: dict) -> None:
    size = int(config["osrm"]["grid"])
    nodes = grid_nodes(config["city"], size)
    pairs = [(first, second) for first in range(size * size) for second in range(size * size)
             if first != second]
    url = config["osrm"]["url"].rstrip("/")
    routes: dict[str, dict] = {}
    done = 0
    timeout = aiohttp.ClientTimeout(total=30)
    async with aiohttp.ClientSession(timeout=timeout) as session:
        semaphore = asyncio.Semaphore(16)

        async def one(first: int, second: int):
            nonlocal done
            async with semaphore:
                route = await fetch_route(session, url, nodes[first], nodes[second])
            done += 1
            if done % 200 == 0:
                print(f"  {done}/{len(pairs)} routes", flush=True)
            if route:
                routes[f"{first}-{second}"] = route

        await asyncio.gather(*(one(first, second) for first, second in pairs))

    path = cache_path(config)
    write_json(path, {
        "generatedAt": time.time(),
        "osrm": url,
        "grid": size,
        "nodes": [[lat, lng] for lat, lng in nodes],
        "routes": routes,
    })
    print(f"Saved {len(routes)} street routes to {path}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", default=None, help="config.json to use")
    args = parser.parse_args()
    config = load_config(args.config)
    path = cache_path(config)
    if path.exists():
        print(f"{path} already exists; delete it to rebuild.")
        return
    asyncio.run(prepare(config))


if __name__ == "__main__":
    main()
