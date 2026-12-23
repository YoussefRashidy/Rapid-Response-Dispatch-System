# Load test summary

Run: `20261223-230802`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 5000 | 0 | 22.75 | 37.06 | 1759.02 |
| duty_off (warm-up) | 500 | 0 | 40.95 | 97.75 | 181.7 |
| duty_on (warm-up) | 500 | 0 | 64.78 | 128.69 | 188.15 |
| location | 78794 | 2 | 39.86 | 38.99 | 4436.62 |
| mission | 502 | 0 | 71.7 | 140.88 | 158.65 |
| report | 5000 | 0 | 21.6 | 28.83 | 1883.49 |
| resolve | 5000 | 0 | 34.26 | 58.61 | 2105.21 |
| signup (warm-up) | 520 | 0 | 214.82 | 862.67 | 944.09 |
| **Overall (steady state)** | 94296 | 2 | 37.86 | 42.57 | 4436.62 |

## Simulation

- WebSocket assignment delay: 5000 missions, avg 866.45 ms, p95 855.45 ms, max 4738.32 ms
- operators: 500
- windowStartedAt: 1798060101.5576344
- windowEndedAt: 1798060401.5706625
- drainedAt: 1798060503.1547058
- drainSeconds: 101.584
- totalSeconds: 401.597

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 5000}
- Unresolved incidents: 0
