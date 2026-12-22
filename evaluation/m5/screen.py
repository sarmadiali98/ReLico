#!/usr/bin/env python3
"""Inventory all pinned corpus inputs at the current frontend boundary."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from lf_frontend import ParseError, parse
sys.path.insert(0, str(ROOT / "evaluation/m4"))
from study import REV


def screen(bench):
    rev = subprocess.check_output(["git", "-c", f"safe.directory={bench}", "-C", bench,
                                   "rev-parse", "HEAD"], text=True).strip()
    if rev != REV:
        raise ValueError("benchmark revision mismatch")
    with (ROOT / "docs/lf-verification/corpus.csv").open(newline="") as stream:
        corpus = list(csv.DictReader(stream))
    rows = []
    for entry in corpus:
        source = (bench / entry["source"]).read_bytes()
        if hashlib.sha256(source).hexdigest() != entry["sha256"]:
            raise ValueError(f"hash mismatch: {entry['source']}")
        row = {"source": entry["source"], "sha256": entry["sha256"]}
        # A 1 ns tick avoids introducing a separate coarse-tick rejection.
        try:
            program, _ = parse(source.decode(), entry["source"], 1)
            row.update(frontend="parsed", owners=len(program["owners"]),
                       reactions=len(program["reactions"]), actions=len(program["actions"]))
        except (ParseError, ValueError) as error:
            row.update(frontend="rejected", reason=str(error))
        rows.append(row)
    return {"benchmarkRevision": rev, "tickNs": 1,
            "scope": "frontend screen only; parsing does not certify a model or query",
            "rows": rows}


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.write_text(json.dumps(screen(args.bench_root.resolve()), indent=2) + "\n")
