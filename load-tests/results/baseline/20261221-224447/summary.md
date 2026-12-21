# Load test summary

Run: `20261221-224447`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 1000 | 0 | 29.32 | 47.04 | 64.94 |
| duty_off (warm-up) | 100 | 0 | 241.65 | 419.96 | 460.89 |
| duty_on (warm-up) | 100 | 0 | 71.45 | 139.19 | 146.13 |
| location | 13358 | 0 | 31.72 | 47.34 | 484.08 |
| mission | 100 | 0 | 69.85 | 139.9 | 140.72 |
| report | 1000 | 0 | 22.42 | 36.35 | 60.52 |
| resolve | 1000 | 0 | 33.73 | 66.55 | 109.93 |
| signup (warm-up) | 120 | 0 | 376.58 | 946.14 | 961.54 |
| **Overall (steady state)** | 16458 | 0 | 31.37 | 48.1 | 484.08 |

## Simulation

- WebSocket assignment delay: 1000 missions, avg 22.58 ms, p95 35.3 ms, max 215.04 ms
- operators: 100
- windowStartedAt: 1797885897.3035066
- windowEndedAt: 1797886197.3203986
- drainedAt: 1797886254.7793431
- drainSeconds: 57.476
- totalSeconds: 357.476

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 1000}
- Unresolved incidents: 0
