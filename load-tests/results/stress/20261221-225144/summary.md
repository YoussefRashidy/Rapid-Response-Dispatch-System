# Load test summary

Run: `20261221-225144`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 5000 | 0 | 17.01 | 28.98 | 271.76 |
| duty_off (warm-up) | 500 | 0 | 966.33 | 1272.61 | 1317.06 |
| duty_on (warm-up) | 500 | 0 | 47.38 | 73.74 | 117.45 |
| location | 70759 | 0 | 34.55 | 34.19 | 3129.64 |
| mission | 502 | 0 | 34.97 | 133.67 | 135.06 |
| report | 5000 | 0 | 9.97 | 15.48 | 363.23 |
| resolve | 5000 | 0 | 22.7 | 41.51 | 471.38 |
| signup (warm-up) | 520 | 0 | 209.82 | 858.58 | 938.38 |
| **Overall (steady state)** | 86261 | 0 | 31.42 | 34.2 | 3129.64 |

## Simulation

- WebSocket assignment delay: 5000 missions, avg 20.96 ms, p95 22.16 ms, max 2258.9 ms
- operators: 500
- windowStartedAt: 1797886320.7704327
- windowEndedAt: 1797886620.7966044
- drainedAt: 1797886700.4918432
- drainSeconds: 79.721
- totalSeconds: 379.721

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 5000}
- Unresolved incidents: 0
