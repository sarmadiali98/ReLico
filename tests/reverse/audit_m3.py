#!/usr/bin/env python3
"""Classify the pinned 24-file LF corpus through parsing, planning and bounded source execution."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from lf_frontend import ParseError, parse

REV = "088cb5142f9f40ae41cc98c8c76788cb3878eaeb"


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    rev = subprocess.check_output(["git", "-C", args.bench_root, "rev-parse", "HEAD"], text=True).strip()
    if rev != REV:
        ap.error(f"expected revision {REV}")
    rows, accepted = [], []
    for entry in csv.DictReader((ROOT / "docs/lf-verification/corpus.csv").open()):
        path = args.bench_root / entry["source"]
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != entry["sha256"]:
            ap.error(f"hash mismatch: {path}")
        row = {"source": entry["source"], "sha256": entry["sha256"]}
        try:
            program, _ = parse(data.decode(), entry["source"], 1)
            row.update(timers=sum(a.get("timerOffset") is not None for a in program["actions"]),
                       reactions=len(program["reactions"]))
            accepted.append({"name": entry["source"], "program": program})
        except ParseError as e:
            row.update(stage="parse-rejected", detail=str(e))
        rows.append(row)
    with tempfile.TemporaryDirectory() as td:
        inp, out = Path(td) / "input.json", Path(td) / "output.json"
        inp.write_text(json.dumps(accepted))
        subprocess.run(["lake", "build", "Relico.Reverse.Rebeca"], cwd=ROOT, check=True,
                       stdout=subprocess.DEVNULL)
        subprocess.run(["lake", "env", "lean", "--run", "tools/reverse/Audit.lean", inp, out],
                       cwd=ROOT, check=True)
        results = {r["name"]: r for r in json.loads(out.read_text())}
    for row in rows:
        if row["source"] in results:
            row.update({k: v for k, v in results[row["source"]].items() if k != "name"})
    report = {"revision": REV, "tickNs": 1, "horizonTicks": 10, "radix": 8,
              "scope": "frontend, priority plan and stable source run only; no RMC certificate",
              "rows": rows}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    from collections import Counter
    print(dict(Counter(r["stage"] for r in rows)))


if __name__ == "__main__":
    main()
