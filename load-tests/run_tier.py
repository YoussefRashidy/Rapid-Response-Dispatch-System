"""Runs one tier on this machine: starts both load scripts and merges the result.

    python run_tier.py --tier baseline [--index-mode keep|drop]

It waits until both scripts are warmed up, writes the shared start time,
waits for them to finish, then runs the zero-double-assignment proof and
writes summary.json / summary.md. run_tier.ps1 prepares the database and the
server around it.
"""
from __future__ import annotations

import argparse
import os
import platform
import subprocess
import sys
import time
from pathlib import Path

from common import BASE_DIR, REPO_ROOT, db_connect, load_config, write_json


def wait_for_ready(run_dir: Path, processes: list[subprocess.Popen], deadline: float) -> None:
    wanted = [run_dir / "citizen.ready", run_dir / "operator.ready"]
    while time.time() < deadline:
        if all(path.exists() for path in wanted):
            return
        for process in processes:
            if process.poll() is not None:
                raise SystemExit(f"{Path(process.args[1]).name} exited early; see {run_dir}")
        time.sleep(0.5)
    raise SystemExit(f"Warm-up did not finish within {deadline - time.time():.0f}s; see {run_dir}")


def run_proof(config: dict) -> dict:
    connection = db_connect(config)
    cursor = connection.cursor()
    try:
        proof_sql = (REPO_ROOT / "database/proofs/zero_double_assignment.sql").read_text(encoding="utf-8")
        cursor.execute(proof_sql)
        doubles = [{"operatorId": row[0], "activeIncidents": row[1], "incidentIds": row[2]}
                   for row in cursor.fetchall()]
        cursor.execute("SELECT status, COUNT(*) FROM incidents GROUP BY status ORDER BY status")
        counts = {status: count for status, count in cursor.fetchall()}
        unresolved = sum(counts.get(status, 0) for status in ("pending", "assigned", "arrived"))
        return {
            "pass": not doubles and unresolved == 0,
            "doubleAssignments": doubles,
            "statusCounts": counts,
            "totalIncidents": sum(counts.values()),
            "unresolved": unresolved,
        }
    finally:
        cursor.close()
        connection.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier", required=True)
    parser.add_argument("--machine-index", type=int, default=0)
    parser.add_argument("--index-mode", choices=["keep", "drop"], default="keep")
    parser.add_argument("--server-url", default=None)
    parser.add_argument("--config", default=None)
    args = parser.parse_args()

    config = load_config(args.config)
    tier = config["tiers"][args.tier]
    stamp = time.strftime("%Y%m%d-%H%M%S")
    suffix = "" if args.index_mode == "keep" else f"-{args.index_mode}-index"
    run_dir = BASE_DIR / config["run"]["resultsDir"] / args.tier / f"{stamp}{suffix}"
    run_dir.mkdir(parents=True, exist_ok=True)
    write_json(run_dir / "config.json", config)
    write_json(run_dir / "machine.json", {
        "platform": platform.platform(),
        "processor": platform.processor(),
        "cpuCount": os.cpu_count(),
        "note": "Single machine: the server and the load scripts shared this host.",
    })
    print(f"Run directory: {run_dir}")

    logs, processes = {}, []
    scripts = {"citizen": "citizen.py", "operator": "operator_load.py"}
    for role in ("citizen", "operator"):
        logs[role] = open(run_dir / f"{role}.log", "w", encoding="utf-8")
        command = [sys.executable, str(BASE_DIR / scripts[role]), "--tier", args.tier,
                   "--run-dir", str(run_dir), "--machine-index", str(args.machine_index)]
        if args.config:
            command += ["--config", str(Path(args.config).resolve())]
        if args.server_url:
            command += ["--server-url", args.server_url]
        processes.append(subprocess.Popen(command, stdout=logs[role], stderr=subprocess.STDOUT))

    try:
        wait_for_ready(run_dir, processes,
                       time.time() + config["run"]["warmupTimeoutSeconds"])
        start = time.time() + 5
        (run_dir / "start").write_text(str(start), encoding="utf-8")
        print(f"Measuring from {time.strftime('%H:%M:%S', time.localtime(start))} "
              f"for {tier['windowSeconds']}s + drain")

        timeout = tier["windowSeconds"] + config["run"]["drainCapSeconds"] + 300
        exit_codes = []
        for process in processes:
            try:
                exit_codes.append(process.wait(timeout=timeout))
            except subprocess.TimeoutExpired:
                process.kill()
                exit_codes.append("timeout")
    finally:
        for log in logs.values():
            log.close()

    proof = run_proof(config)
    write_json(run_dir / "proof.json", proof)
    subprocess.run([sys.executable, str(BASE_DIR / "merge_results.py"), str(run_dir)],
                   check=False)
    print(f"Proof: {'PASS' if proof['pass'] else 'FAIL'} "
          f"(double assignments: {len(proof['doubleAssignments'])}, "
          f"unresolved: {proof['unresolved']}, statuses: {proof['statusCounts']})")
    if any(code != 0 for code in exit_codes) or not proof["pass"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
