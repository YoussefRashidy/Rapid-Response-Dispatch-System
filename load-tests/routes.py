"""Street paths for the simulated operators.

A WalkPath is a polyline with cumulative distances, so a moving operator can
ask for the point at a given distance in O(log n). GridRoutes stitches a path
from a coarse grid of precomputed OSRM routes: straight leg to a grid node,
the street route between nodes, then a straight leg to the target. It tries
several nearby node pairs and keeps the shortest route, because a node across
the Eastern Harbour can otherwise turn a 1 km trip into an 8 km detour.
Without a prepared cache everything falls back to a straight line.
"""
from __future__ import annotations

import bisect
import json
import random
from pathlib import Path

from common import BASE_DIR, city_point, haversine

NEARBY_NODES = 4
DETOUR_FACTOR = 2.0
DETOUR_SLACK = 500  # metres


class WalkPath:
    def __init__(self, points):
        self.points = [(float(lat), float(lng)) for lat, lng in points]
        self.cumulative = [0.0]
        for first, second in zip(self.points, self.points[1:]):
            self.cumulative.append(self.cumulative[-1] + haversine(first, second))

    @property
    def length(self) -> float:
        return self.cumulative[-1] if self.points else 0.0

    def at(self, distance: float) -> tuple[float, float]:
        if not self.points:
            raise ValueError("empty path")
        if distance <= 0:
            return self.points[0]
        if distance >= self.length:
            return self.points[-1]
        index = bisect.bisect_right(self.cumulative, distance) - 1
        span = self.cumulative[index + 1] - self.cumulative[index]
        ratio = 0.0 if span == 0 else (distance - self.cumulative[index]) / span
        first, second = self.points[index], self.points[index + 1]
        return (first[0] + (second[0] - first[0]) * ratio,
                first[1] + (second[1] - first[1]) * ratio)


class GridRoutes:
    def __init__(self, config: dict):
        self.city = config["city"]
        self.cache_path = BASE_DIR / config["osrm"]["cache"]
        self.nodes: list[tuple[float, float]] = []
        self.routes: dict[str, list[tuple[float, float]]] = {}
        if self.cache_path.exists():
            data = json.loads(self.cache_path.read_text(encoding="utf-8"))
            self.nodes = [(float(lat), float(lng)) for lat, lng in data["nodes"]]
            self.routes = {key: [(float(lat), float(lng)) for lat, lng in route["points"]]
                           for key, route in data["routes"].items()}
        self._walk_paths = {key: WalkPath(points) for key, points in self.routes.items()}

    @property
    def available(self) -> bool:
        return bool(self.nodes)

    def nearest(self, point: tuple[float, float]) -> int:
        return self.nearest_many(point, 1)[0]

    def nearest_many(self, point: tuple[float, float], count: int) -> list[int]:
        return sorted(range(len(self.nodes)),
                      key=lambda index: haversine(point, self.nodes[index]))[:count]

    def street_point(self) -> tuple[float, float]:
        """A random point on a real street (or anywhere in the city without routes)."""
        if not self._walk_paths:
            return city_point(self.city)
        path = self._walk_paths[random.choice(list(self._walk_paths))]
        return path.at(random.uniform(0, path.length))

    def path(self, start: tuple[float, float], end: tuple[float, float]) -> WalkPath:
        direct = WalkPath([start, end])
        if not self.available:
            return direct
        best = None
        for first in self.nearest_many(start, NEARBY_NODES):
            for second in self.nearest_many(end, NEARBY_NODES):
                if first == second:
                    candidate = direct
                else:
                    street = self.routes.get(f"{first}-{second}")
                    if not street:
                        continue
                    candidate = WalkPath([start] + street + [end])
                if best is None or candidate.length < best.length:
                    best = candidate
        if best is None or best.length > direct.length * DETOUR_FACTOR + DETOUR_SLACK:
            return direct
        return best


def cache_path(config: dict) -> Path:
    return BASE_DIR / config["osrm"]["cache"]
