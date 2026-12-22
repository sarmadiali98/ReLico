#!/usr/bin/env python3
"""List all planned and recorded paired groups, including exclusions."""
import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "m4"))
from study import CASES, cases_from_plan


def report(study):
    env = json.loads((study / "environment.json").read_text())
    records = json.loads((study / "paired/raw.json").read_text())
    groups = {}
    for r in records:
        key = (r["case"], r["repetition"])
        tools = groups.setdefault(key, {})
        if r["tool"] in tools:
            raise ValueError(f"duplicate record: {key} {r['tool']}")
        tools[r["tool"]] = r
    cases = cases_from_plan(json.loads((study / "input-plan.json").read_text())) if (study / "input-plan.json").exists() else CASES
    planned = {(f"{name}-{expected}", rep)
               for name, tick, horizon, on, state, expected, verdict in cases
               for rep in range(-env["warmups"], env["repetitions"])}
    rows = []
    for case, rep in sorted(planned | set(groups)):
        tools = groups.get((case, rep), {})
        complete = (set(tools) == {"rmc", "lf-verifier", "lf-runtime"} and
                    all(r["status"] == "completed" for r in tools.values()))
        a, b = tools.get("rmc", {}).get("verdict"), tools.get("lf-verifier", {}).get("verdict")
        agree = a == b if a in {"satisfied", "assertion failed"} and b in {
            "satisfied", "assertion failed"} else None
        rows.append({"case": case, "repetition": rep, "warmup": rep < 0,
                     "planned": (case, rep) in planned, "solverAgreement": agree,
                     "timingEligible": bool((case, rep) in planned and rep >= 0 and complete and agree and all(
                         r.get("aligned") for r in tools.values())),
                     "tools": {k: {f: v.get(f) for f in
                                ("status", "verdict", "prediction", "matchesPrediction",
                                 "aligned", "samplingMismatch", "bundle", "manifestSha256")}
                               for k, v in tools.items()}})
    return {"scope": "selected-query pilot, all planned groups including warmups",
            "groups": rows}


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    from validate import validate
    validate(args.study.resolve())
    args.out.write_text(json.dumps(report(args.study), indent=2) + "\n")
