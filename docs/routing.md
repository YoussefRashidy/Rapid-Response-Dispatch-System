# Street routes

`GET /api/incidents/{id}/route` returns the way from the unit to its incident. It uses [OSRM](https://project-osrm.org), a free routing server that runs in Docker with the OpenStreetMap data of Egypt. Without OSRM everything still works, but routes are straight lines.

## Setup (optional, once)

```powershell
.\routing\prepare_map.ps1
```

It downloads about 300 MB (the map and the OSRM image), prepares the map and starts OSRM at `http://localhost:5001`. Preparing takes about 6 minutes after the download and needs about 7 GB of memory for Docker. The result uses 2.8 GB of disk space, and OSRM uses about 2 GB of memory while it runs. If a computer has less, copy the `routing/data` folder from a teammate who has run it.

Later, `docker compose up -d osrm` starts it and `docker compose stop osrm` stops it. Set `OSRM_PORT` to use another port, and then `OSRM_URL` for the server.

## The endpoint

```json
{"incidentId": 107, "distanceMeters": 2871, "etaSeconds": 87, "approximate": false,
 "line": {"type": "LineString", "coordinates": [[29.900081, 31.197907], [29.900001, 31.197856]]}}
```

- `line` is GeoJSON, so each point is `[longitude, latitude]`. MapLibre draws it as it is.
- The ETA is the distance divided by `operator_speed_kmh` in `system_config` (120 km/h, the speed of the course simulation).
- `approximate` is `true` when the line is straight: OSRM is off or slow, or there is no street within 1 km. Show it differently, for example as a dashed line.
- After a failure the server waits 10 seconds before it asks OSRM again, so requests stay fast while OSRM is down.

| Status | Meaning |
|---|---|
| 404 | The incident does not exist, or this user may not see it |
| 409 | No unit is on the way: the incident is still pending, or the unit has arrived |

**For the apps:** load the route when the mission starts, then again about every 15 seconds. Between those, move only the unit's marker.

## For the load-test scripts

Use the same OSRM to move simulated operators along real streets:

```
http://localhost:5001/route/v1/driving/{fromLng},{fromLat};{toLng},{toLat}?overview=full&geometries=geojson
```

The line is in `routes[0].geometry.coordinates`, longitude first. At 120 km/h a unit moves about 33 m per second, so walk along the line and send the point reached at each location update.

Prepare all routes before the measurement starts. OSRM uses processor time and memory, and would otherwise affect the results.
