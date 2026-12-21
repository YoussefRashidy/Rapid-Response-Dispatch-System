# Load test summary

Run: `20261221-232734-drop-index`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 1000 | 0 | 11.18 | 15.08 | 37.42 |
| duty_off (warm-up) | 100 | 0 | 283.81 | 535.35 | 600.8 |
| duty_on (warm-up) | 100 | 0 | 60.83 | 114.76 | 120.1 |
| location | 13137 | 0 | 14.69 | 33.74 | 353.43 |
| mission | 100 | 0 | 67.63 | 145.57 | 148.12 |
| report | 1000 | 0 | 8.4 | 10.83 | 54.86 |
| resolve | 1000 | 0 | 15.28 | 20.05 | 43.96 |
| signup (warm-up) | 120 | 0 | 364.95 | 895.84 | 921.14 |
| **Overall (steady state)** | 16237 | 0 | 14.45 | 32.58 | 353.43 |

## Simulation

- WebSocket assignment delay: 1000 missions, avg 6.78 ms, p95 9.03 ms, max 115.8 ms
- operators: 100
- windowStartedAt: 1797888463.5168
- windowEndedAt: 1797888763.5440848
- drainedAt: 1797888812.860748
- drainSeconds: 49.344
- totalSeconds: 349.344

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 1000}
- Unresolved incidents: 0
