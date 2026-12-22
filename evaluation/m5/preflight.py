#!/usr/bin/env python3
"""Check source translation and reference firing counts for proposed inputs."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(bench, plan, verify=False):
    rows = []
    with tempfile.TemporaryDirectory() as tmp:
        for row in plan["rows"]:
            if "tickNs" not in row:
                continue
            source = bench / row["source"]
            out = Path(tmp) / source.stem
            cmd = [sys.executable, str(ROOT / "tools/reverse/relico_lf.py"), str(source),
                   "--out", str(out), "--tick-ns", str(row["tickNs"]),
                   "--horizon", str(row["horizon"]), "--radix", str(row["radix"]),
                   "--capacity", str(row["capacity"]), "--on", row["on"],
                   "--state", row["state"], "--equals", str(row["expected"])]
            if verify:
                cmd += ["--verify", "--timeout", "90"]
            try:
                result = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=150 if verify else 90)
                report = json.loads((out / "report.json").read_text()) if result.returncode == 0 else {}
                log = out / "translation.log"
                lines = log.read_text().strip().splitlines() if log.exists() else []
                rows.append(dict(source=row["source"], exit=result.returncode,
                                 referenceQueryFirings=report.get("referenceQueryFirings"),
                                 verdict=report.get("verdict"),
                                 detail=lines[-1] if lines else result.stderr.strip()))
            except subprocess.TimeoutExpired:
                rows.append(dict(source=row["source"], exit=None, detail="timeout"))
    return rows


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--plan", type=Path, default=ROOT / "docs/lf-verification/m5-proposed-inputs.json")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.write_text(json.dumps(run(args.bench_root.resolve(),
                                      json.loads(args.plan.read_text()), args.verify), indent=2) + "\n")
