# Load test summary

Run: `20261221-230007`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 1000 | 0 | 65.27 | 142.66 | 5681.27 |
| duty_off (warm-up) | 1000 | 0 | 578.6 | 958.56 | 1030.53 |
| duty_on (warm-up) | 1000 | 0 | 48.78 | 77.05 | 202.55 |
| location | 51028 | 2 | 364.07 | 3298.63 | 18164.21 |
| mission | 1001 | 0 | 33.07 | 72.62 | 152.59 |
| report | 1000 | 0 | 38.88 | 156.33 | 1160.11 |
| resolve | 1000 | 0 | 85.59 | 192.08 | 8638.54 |
| signup (warm-up) | 1020 | 0 | 204.71 | 233.39 | 1054.58 |
| **Overall (steady state)** | 55029 | 2 | 341.65 | 3164.04 | 18164.21 |

## Simulation

- WebSocket assignment delay: 1000 missions, avg 567.31 ms, p95 3701.35 ms, max 4938.43 ms
- operators: 1000
- windowStartedAt: 1797886832.8683364
- windowEndedAt: 1797886862.8943818
- drainedAt: 1797886987.1496687
- drainSeconds: 124.281
- totalSeconds: 154.281

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 1000}
- Unresolved incidents: 0
