# Load test summary

Run: `20261223-231756`

| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |
|---|---|---|---|---|---|
| arrive | 1000 | 0 | 68.54 | 175.63 | 1912.39 |
| duty_off (warm-up) | 1000 | 0 | 35.71 | 76.85 | 165.65 |
| duty_on (warm-up) | 1000 | 0 | 40.69 | 56.63 | 156.74 |
| location | 59875 | 8 | 148.29 | 160.51 | 10228.43 |
| mission | 1001 | 0 | 85.56 | 181.15 | 270.22 |
| report | 1000 | 0 | 23.78 | 28.76 | 763.14 |
| resolve | 1000 | 0 | 53.01 | 148.52 | 487.48 |
| signup (warm-up) | 1020 | 0 | 190.0 | 195.21 | 1018.96 |
| **Overall (steady state)** | 63876 | 8 | 142.61 | 160.4 | 10228.43 |

## Simulation

- WebSocket assignment delay: 1000 missions, avg 2024.0 ms, p95 7407.77 ms, max 8806.85 ms
- operators: 1000
- windowStartedAt: 1798060701.4325953
- windowEndedAt: 1798060731.498139
- drainedAt: 1798060863.7838974
- drainSeconds: 132.286
- totalSeconds: 162.351

## Database proof

- Double assignments: PASS (none)
- Incidents by status: {'resolved': 1000}
- Unresolved incidents: 0
