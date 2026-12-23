# Load test summary

Run: `20261223-230020`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 1000 | 0 | 13.8 | 19.41 | 224.66 |
| duty_off (warm-up) | 100 | 0 | 37.09 | 61.55 | 86.71 |
| duty_on (warm-up) | 100 | 0 | 93.49 | 233.96 | 243.13 |
| location | 12931 | 0 | 17.1 | 23.05 | 721.06 |
| mission | 100 | 0 | 172.56 | 211.54 | 223.96 |
| report | 1000 | 0 | 10.71 | 14.71 | 199.88 |
| resolve | 1000 | 0 | 19.74 | 30.47 | 516.81 |
| signup (warm-up) | 120 | 0 | 613.56 | 1838.18 | 1844.22 |
| **Overall (steady state)** | 16031 | 0 | 17.63 | 24.87 | 721.06 |

## Simulation

- WebSocket assignment delay: 1000 missions, avg 846.71 ms, p95 853.27 ms, max 1280.48 ms
- operators: 100
- windowStartedAt: 1798059633.5867608
- windowEndedAt: 1798059933.6010995
- drainedAt: 1798059958.9517038
- drainSeconds: 25.351
- totalSeconds: 325.365

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 1000}
- Unresolved incidents: 0
