#!/usr/bin/env python3
"""Report all recorded repetitions without filtering on predicted verdicts."""
import argparse
import collections
import json
from pathlib import Path
from study import CASES


def audit(study):
    predictions = {f"{name}-{expected}": verdict
                   for name, tick, horizon, on, state, expected, verdict in CASES}
    records = json.loads((study / "paired/raw.json").read_text())
    groups = collections.defaultdict(dict)
    for r in records:
        key = (r["case"], r["repetition"], r["warmup"])
        if r["tool"] in groups[key]:
            raise ValueError(f"duplicate measurement {key} {r['tool']}")
        groups[key][r["tool"]] = r
    rows = []
    for (case, rep, warmup), tools in sorted(groups.items()):
        a, b = (tools.get(t, {}) for t in ("rmc", "lf-verifier"))
        av, bv = a.get("verdict"), b.get("verdict")
        logical = {"satisfied", "assertion failed"}
        comparable = (a.get("status") == b.get("status") == "completed"
                      and av in logical and bv in logical)
        rows.append({"case": case, "repetition": rep, "warmup": warmup,
                     "prediction": predictions.get(case), "rmc": av, "lfVerifier": bv,
                     "solverAgreement": av == bv if comparable else None,
                     "predictionMatchesRmc": av == predictions.get(case) if comparable else None,
                     "runtimeAligned": tools.get("lf-runtime", {}).get("aligned"),
                     "statuses": {k: v["status"] for k, v in tools.items()}})
    return rows


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.write_text(json.dumps(audit(args.study), indent=2) + "\n")
