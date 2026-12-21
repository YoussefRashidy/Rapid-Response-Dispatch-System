"""Merges the JSON files of one load-test run into summary.json and summary.md.

    python merge_results.py results/baseline/20260101-120000

Every citizen/operator file in the run directory contributes its latency
samples, so a run split over several machines merges the same way.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from common import percentile, read_json, write_json

WARMUP_ENDPOINTS = {"signup", "login", "duty_on", "duty_off"}


def stats(samples: list) -> dict:
    values = [ms for ms, _ in samples]
    statuses: dict[str, int] = {}
    for _, status in samples:
        statuses[str(status)] = statuses.get(str(status), 0) + 1
    errors = sum(1 for _, status in samples
                 if not (isinstance(status, int) and 200 <= status < 300))
    return {
        "count": len(values),
        "errors": errors,
        "avgMs": round(sum(values) / len(values), 2) if values else None,
        "p95Ms": round(percentile(values, 95), 2) if values else None,
        "maxMs": round(max(values), 2) if values else None,
        "statuses": statuses,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_dir")
    args = parser.parse_args()
    run_dir = Path(args.run_dir)

    merged: dict[str, list] = {}
    roles: dict[str, int] = {}
    assignment_delays: list[float] = []
    notes: dict = {}

    for path in sorted(run_dir.glob("*.json")):
        if path.name in {"summary.json", "config.json", "proof.json"}:
            continue
        data = read_json(path)
        role = data.get("role")
        if role not in {"citizen", "operator"}:
            continue
        roles[role] = roles.get(role, 0) + 1
        for endpoint, samples in data.get("samples", {}).items():
            merged.setdefault(endpoint, []).extend(samples)
        assignment_delays.extend(data.get("assignmentDelaysMs", []))
        notes.update(data.get("notes", {}))

    endpoints = {name: stats(samples) for name, samples in merged.items()}
    steady = [sample for name, samples in merged.items()
              if name not in WARMUP_ENDPOINTS for sample in samples]
    summary = {
        "runDir": str(run_dir),
        "roles": roles,
        "endpoints": endpoints,
        "overall": stats(steady),
        "assignmentDelay": {
            "count": len(assignment_delays),
            "avgMs": round(sum(assignment_delays) / len(assignment_delays), 2) if assignment_delays else None,
            "p95Ms": round(percentile(assignment_delays, 95), 2) if assignment_delays else None,
            "maxMs": round(max(assignment_delays), 2) if assignment_delays else None,
        },
        "notes": notes,
    }
    proof_path = run_dir / "proof.json"
    if proof_path.exists():
        summary["proof"] = read_json(proof_path)

    write_json(run_dir / "summary.json", summary)

    def row(name: str, value: dict) -> str:
        return (f"| {name} | {value['count']} | {value['errors']} | {value['avgMs']} "
                f"| {value['p95Ms']} | {value['maxMs']} |")

    lines = [
        "# Load test summary",
        "",
        f"Run: `{run_dir.name}`",
        "",
        "| Endpoint | Calls | Errors | Avg ms | p95 ms | Max ms |",
        "|---|---|---|---|---|---|",
    ]
    for name in sorted(endpoints):
        suffix = " (warm-up)" if name in WARMUP_ENDPOINTS else ""
        lines.append(row(name + suffix, endpoints[name]))
    lines.append(row("**Overall (steady state)**", summary["overall"]))
    lines += ["", "## Simulation", ""]
    delay = summary["assignmentDelay"]
    lines.append(f"- WebSocket assignment delay: {delay['count']} missions, "
                 f"avg {delay['avgMs']} ms, p95 {delay['p95Ms']} ms, max {delay['maxMs']} ms")
    for key in ("operators", "windowStartedAt", "windowEndedAt", "drainedAt",
                "drainSeconds", "totalSeconds", "drainTimedOut"):
        if key in notes:
            lines.append(f"- {key}: {notes[key]}")
    if "proof" in summary:
        proof = summary["proof"]
        lines += ["", "## Database proof", "",
                  f"- Double assignments: {'PASS (none)' if proof['pass'] and not proof['doubleAssignments'] else proof['doubleAssignments']}",
                  f"- Incidents by status: {proof['statusCounts']}",
                  f"- Unresolved incidents: {proof['unresolved']}"]
    (run_dir / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Wrote {run_dir / 'summary.md'}")


if __name__ == "__main__":
    main()
