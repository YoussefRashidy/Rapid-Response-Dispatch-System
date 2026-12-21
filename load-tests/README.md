# Load tests

The Phase 2 load tests for the Rapid Response Dispatch System: a **citizen
script** that reports incidents and an **operator script** that registers,
goes on duty, moves along streets, sends locations and resolves assignments.

## Files

| File | What it does |
|---|---|
| `config.json` | Every setting: city area, speed, update interval, tiers, machine ranges, concurrency |
| `citizen.py` | Reports `incidents` incidents spread over the window, from a pool of citizen accounts |
| `operator_load.py` | One concurrent task per operator: account, token, WebSocket, movement, missions |
| `run_tier.py` | Coordinates a run on this machine: waits for both scripts, sets the start time, runs the proof |
| `run_tier.ps1` | The full local run: Docker MySQL, migrations, route grid, server, load test |
| `merge_results.py` | Turns the per-script JSON files into `summary.json` and `summary.md` |
| `prepare_routes.py` | Precomputes the OSRM street grid once (needs OSRM running) |
| `routes.py` | Polyline walking and grid stitching |
| `common.py` | Config, metrics, REST client, timing, database helpers |
| `RESULTS.md` | The measured Baseline / Stress / Spike / index A/B results |

## One-machine quick start

Requirements: Docker Desktop, Java 25, Maven, Python 3.14.

```powershell
# once, to download the Egypt map and prepare OSRM (about 300 MB, ~6 minutes)
.\routing\prepare_map.ps1

# run a tier
.\load-tests\run_tier.ps1 -Tier baseline
```

The runner uses MySQL in Docker on **port 3307**, so your local MySQL on 3306 is
never touched. It recreates the database from the migrations before every tier
(the V5 demo seed is skipped), builds and starts the server, runs the scripts,
then stops the server.

```powershell
.\load-tests\run_tier.ps1 -Tier stress
.\load-tests\run_tier.ps1 -Tier spike
.\load-tests\run_tier.ps1 -Tier baseline -IndexMode drop   # before/after index comparison
```

If something else already uses port 8080, pass `-ServerPort 8081` (the scripts are
pointed at that port automatically).

## What a run does

1. **Warm-up** (not measured): operators sign up through the real API, open one
   WebSocket each, and go on duty; citizens sign up.
2. **Injection window**: citizens report incidents evenly across the window
   (Baseline 1,000 in 5 min, Stress 5,000 in 5 min, Spike 1,000 in 30 s).
   Operators send a location every 2-3 s the whole time.
3. **Drain**: no new incidents; operators keep driving and resolving until the
   database has no pending, assigned or arrived incidents (hard cap: 900 s).
4. **Proof**: `database/proofs/zero_double_assignment.sql` and a count by status.

Operators drive at 120 km/h (33 m/s) along precomputed OSRM street routes,
arrive within 25 m, and resolve after 0-2 s. OSRM is stopped during the
measurement, so it never competes with the server.

## Results

Each run writes `results/<tier>/<timestamp>/`:

| File | Contents |
|---|---|
| `citizen.json`, `operator.json` | Raw latency samples per endpoint, errors, WebSocket assignment delays |
| `summary.md`, `summary.json` | Merged avg/p95/max per endpoint, overall steady-state numbers, drain time, proof |
| `proof.json` | Double-assignment rows (must be empty), incident counts by status |
| `config.json` | The exact settings of the run |
| `citizen.log`, `operator.log` | Script output |

The PDF numbers are in `summary.md`: **avg and p95 API response time** per
endpoint and overall, plus the **zero-double-assignment** result.

## Splitting across machines

The brief allows several load machines. Edit `machineRanges` for the tier, for
example `[[1, 250], [251, 500]]`, and run on each machine with its index:

```powershell
python operator_load.py --tier stress --run-dir <shared run dir> --machine-index 0 --start-at <epoch>
python operator_load.py --tier stress --run-dir <shared run dir> --machine-index 1 --start-at <epoch>
```

`--start-at` keeps all machines on the same window; without it, each script
waits for a `start` file written by `run_tier.py`. Copy the JSON files into one
run directory and run `merge_results.py` to merge them.

## Single-machine caveat

When the server and the load scripts share one laptop, they compete for CPU.
Those runs are still useful, but record the machine and say in the report that
the server had fewer cores than in a two-machine setup.
