# Load test results

All runs below were made with `run_tier.ps1` on **one machine**: Windows 11,
Intel64 Family 6 Model 154 (20 logical CPUs), with the Spring server and the
load scripts sharing the host. That is the caveat the report must carry: the
server had fewer cores than in the two-machine setup the course asks for.

The index comparison runs every tier twice, once with `idx_incidents_status`
and once with it dropped. Runs are sequential and paired (keep, then drop) so
both sides see similar machine conditions.

## All tiers, index kept vs dropped

| Tier | Index | Ops | Incidents | API calls | Errors | Avg ms | p95 ms | Max ms | WS assign p95 ms | Drain s | Total s | Double assignments |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Baseline | kept | 100 | 1,000 | 19,575 | 0 | 11.31 | 13.89 | 450.8 | 9.08 | 113.9 | 413.9 | 0 |
| Baseline | dropped | 100 | 1,000 | 16,666 | 1 | 13.19 | 22.35 | 492.4 | 18.84 | 41.3 | 341.4 | 0 |
| Stress | kept | 500 | 5,000 | 91,530 | 5 | 29.05 | 29.55 | 3,539.5 | 23.35 | 85.5 | 385.5 | 0 |
| Stress | dropped | 500 | 5,000 | 93,906 | 0 | 29.82 | 31.64 | 3,828.9 | 24.05 | 97.6 | 397.6 | 0 |
| Spike | kept | 1,000 | 1,000 | 56,876 | 8 | 141.19 | 155.01 | 8,563.7 | 4,166.9 | 111.5 | 141.6 | 0 |
| Spike | dropped | 1,000 | 1,000 | 59,356 | 3 | 132.09 | 108.46 | 8,564.6 | 4,172.7 | 117.6 | 147.6 | 0 |

## Per-endpoint p95 (ms)

| Tier | Index | report | location | arrive | resolve |
|---|---|---:|---:|---:|---:|
| Baseline | kept | 10.6 | 12.6 | 12.8 | 18.8 |
| Baseline | dropped | 16.0 | 21.3 | 21.6 | 27.8 |
| Stress | kept | 20.6 | 27.9 | 27.3 | 40.9 |
| Stress | dropped | 22.0 | 28.0 | 27.6 | 54.2 |
| Spike | kept | 461.9 | 136.5 | 195.0 | 328.8 |
| Spike | dropped | 151.9 | 79.9 | 190.4 | 255.8 |

## What the numbers say

- Every run passed the zero-double-assignment proof and resolved every incident.
- The index effect is small and inside run-to-run noise at these data sizes.
  Stress is the only tier where dropping it is consistently worse: avg +2.7%,
  p95 +7.1%, resolve p95 +32%, drain +14%. Baseline moved the other way on
  drain, and Spike is CPU-saturated: the WebSocket assignment p95 is about
  4.2 s either way because the load generator, server and database share one
  laptop.
- The database benchmark (`database/perf/results.md`) is where the index shows
  clearly: at ~1,060 pending incidents the pending pick is 15.3 ms with it and
  187.0 ms without it (12.2x), and the candidate search is 33 ms vs 104 ms
  (3.2x). Keep the index: it pays off as incident history grows, which is
  exactly when the load test's backlog gets larger than today's.
- Spike is the CPU limit, not a database limit: 1,000 operators, 1,000
  incidents in 30 s, 3-8 failed location calls out of ~57-59k, and all
  incidents still resolved.
