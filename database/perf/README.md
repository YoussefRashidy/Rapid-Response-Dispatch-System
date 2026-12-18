# Performance scripts

Everything here produces the numbers used in the design notes and decision log.
Each script builds its own database, so it never touches your `dispatch` database,
and writes a Markdown report you can commit next to it.

| Script | What it answers | Report | Decision log |
|---|---|---|---|
| `run_strategy_benchmark.ps1` | Which nearest-operator search to use: full scan, B-tree box or SPATIAL box | `strategy_results.md` | entry 7 |
| `run_timing.ps1` | How much each index on a hot query helps, and what it costs on writes | `results.md` | entry 12 |
| `run_timing.ps1 -Group feed` | The same for the admin event feed and its four time indexes (V12) | `feed_results.md` | entry 29 |

## Before you run

- MySQL 8 running: `docker compose up -d` (root/root on port 3306) or your local install.
- **Plug the laptop in and close heavy programs.** On battery the CPU slows down several
  times and the milliseconds mean nothing. The `Reads` and `EXPLAIN` sections don't
  depend on speed.
- Don't run two scripts at the same time against the same server.

## Run

From the repository root, in PowerShell:

```powershell
.\database\perf\run_strategy_benchmark.ps1 -User root -Password YOUR_PASSWORD
.\database\perf\run_timing.ps1 -User root -Password YOUR_PASSWORD
```

If scripts are blocked, start them with
`powershell -ExecutionPolicy Bypass -File .\database\perf\<script>.ps1 ...`.

Useful options:

| Option | Script | Meaning |
|---|---|---|
| `-Port 3307` | both | another server port |
| `-Group feed` | timing | measure the admin feed only, about a minute; the Phase 1 report is left alone |
| `-Rounds 5` | both | more rounds, steadier medians (default 3) |
| `-Sizes 1000,10000` | strategy | skip the 100k fleet; about a minute instead of several |
| `-Database name` | both | use another scratch database name |

## What each script does

**`run_strategy_benchmark.ps1`** loads `strategy_benchmark.sql`: a small copy of `operators`
and `current_locations` with an extra `POINT` column (only option C needs it), at
1k, 10k and 100k operators with 60% and 10% available. For each setup it checks that
all three strategies return the same operators (checksums), times the full scan once on
20 incidents (it reads every operator, so where the incident is doesn't matter), and
times B and C on 50 incidents for several rounds, alternating which goes first. At 100k
it also times 10,000 location updates with only the B-tree index, only the SPATIAL
index, and neither, and captures `EXPLAIN ANALYZE` for B and C.

**`run_timing.ps1`** loads every migration, runs `volume_generator.sql` (100k operators,
~51k incidents) and `timing.sql`, then times the real hot queries with and without their
indexes. Our own indexes are dropped and re-added; indexes a foreign key needs are skipped
with `IGNORE INDEX`. It also captures `EXPLAIN ANALYZE` for each query.

Both scripts take the median over rounds, run write tests inside a rolled-back
transaction (so the time is index work, not disk syncs), and record the date, commit,
MySQL version and machine in the report (the strategy report also records the buffer
pool size, which affects speed a lot: MySQL's default is 128 MB).
