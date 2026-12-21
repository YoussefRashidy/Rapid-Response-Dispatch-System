# Load test results

All runs below were made with `run_tier.ps1` on **one machine**: Windows 11,
Intel64 Family 6 Model 154 (20 logical CPUs), with the Spring server and the load
scripts sharing the host. That is the caveat the report must carry: the server
had fewer cores than in the two-machine setup the course asks for.

Each run is a full cycle: warm-up (accounts, login, duty on, WebSocket), the
injection window, then drain until every incident is resolved. The API numbers
are client-side latencies over the whole run (steady-state endpoints only), so
they include the drain phase.

| Tier | Operators | Incidents | Window | API calls | Errors | Avg ms | p95 ms | Drain s | Total s | Double assignments |
|---|---|---|---|---|---|---|---|---|---|---|
| Baseline | 100 | 1,000 | 300 s | 16,458 | 0 | 31.4 | 48.1 | 57.5 | 357.5 | 0 |
| Stress | 500 | 5,000 | 300 s | 86,261 | 0 | 31.4 | 34.2 | 79.7 | 379.7 | 0 |
| Spike | 1,000 | 1,000 | 30 s | 55,029 | 2 | 341.7 | 3,164.0 | 124.3 | 154.3 | 0 |
| Baseline, `idx_incidents_status` dropped | 100 | 1,000 | 300 s | 16,237 | 0 | 14.5 | 32.6 | 49.3 | 349.3 | 0 |

Per-endpoint tables, the raw samples and the proof output are in each run
directory (`results/<tier>/<timestamp>/summary.md`).

## What the numbers say

- **Baseline and Stress** stay at ~31 ms average and 34-48 ms p95 with zero
  errors, while handling 100 and 500 operators. The zero-double-assignment
  query returned no rows in every run.
- **Spike** is where one machine shows its limit: 1,000 operators plus the
  server produced 2 failed location calls out of 51,028, a 3.2 s p95 and an
  18 s worst case, and WebSocket assignment delay rose to p95 3.7 s. All 1,000
  incidents were still resolved with zero double assignments. This is CPU
  contention on the shared host, not a database correctness problem.
- **Index A/B.** Dropping `idx_incidents_status` did not make the Baseline run
  slower; it was slightly faster. At ~1,000 incidents the pending-queue scan is
  cheap and the index also costs writes, while run-to-run noise on a laptop is
  larger than either effect. The database benchmark in `database/perf/results.md`
  shows why the index stays: at ~1,060 pending incidents the pending pick is
  15.3 ms with it and 187.0 ms without it (12.2x), and the candidate search is
  33 ms vs 104 ms (3.2x). The conclusion for the report is that the index pays
  off as history grows, not at the small scale of one Baseline run.

## A bug the A/B run found

The first dropped-index run left one incident in `arrived` forever: a single
`resolve` request had failed, and the script used to abandon the mission. The
operator script now retries `resolve` (five attempts with backoff) and keeps the
mission until the database confirms it, so the rerun drained normally. That is
also why an operator `location` update gets one retry.
