#!/usr/bin/env python3
"""Propose queries without consulting solver results. Review before freezing."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools/reverse"), str(ROOT / "evaluation/m4")]
from lf_frontend import parse, ids_for
from study import variants, CASES, REV


def plan(bench):
    import subprocess
    rev = subprocess.check_output(["git", "-C", str(bench), "rev-parse", "HEAD"], text=True).strip()
    if rev != REV:
        raise ValueError("benchmark revision differs")
    with (ROOT / "docs/lf-verification/corpus.csv").open(newline="") as f:
        corpus = list(csv.DictReader(f))
    rows = []
    for entry in corpus:
        source = bench / entry["source"]
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        if digest != entry["sha256"]:
            raise ValueError(f"source hash differs {source}")
        row = dict(source=entry["source"], sha256=digest)
        for tick in (10**9, 10**6, 1000, 1):
            try:
                p, meta = parse(source.read_text(), source.name, tick)
                break
            except ValueError:
                pass
        else:
            rows.append(dict(row, decision="exclude", reason="frontend rejected at 1 ns"))
            continue
        choices = []
        for r in p["reactions"]:
            # Select a state actually assigned by this reaction.
            def assigned(node):
                if isinstance(node, dict):
                    if "stateSet" in node:
                        yield node["stateSet"]["id"]
                    for value in node.values():
                        yield from assigned(value)
                elif isinstance(node, list):
                    for value in node:
                        yield from assigned(value)
            written = set(assigned(r["body"]))
            for s in p["states"]:
                if s["owner"] == r["owner"] and s["id"] in written and "int" in s["initial"]:
                    m = meta["reactions"][str(r["id"])]
                    choices.append((f'{m["instance"]}:{m["index"]}', meta["states"][str(s["id"])],
                                    s["initial"]["int"]["n"]))
        if not choices:
            rows.append(dict(row, decision="exclude", reason="no integer state assigned by a reaction"))
            continue
        on, state, value = choices[0]
        # Retain existing preregistered pilot predicates for these programs.
        pilot = next((c for c in CASES if c[0] == source.stem), None)
        horizon = 3
        if pilot:
            _, tick, horizon, on, state, value, _ = pilot
        try:
            with tempfile.TemporaryDirectory() as tmp:
                vf, sf, _, _, spec = variants(source, Path(tmp) / "variants", tick, horizon,
                                               on, state, value)
                hashes = {k: hashlib.sha256(v.read_bytes()).hexdigest()
                          for k, v in (("verify", vf), ("sim", sf))}
            rows.append(dict(row, decision="candidate", tickNs=tick, horizon=horizon,
                             radix=4, capacity=16, on=on, state=state, expected=value,
                             sampling="each named reaction commit", lfSpec=spec, variantSha256=hashes,
                             reason="existing pilot" if pilot else "first assigned integer state in declaration order"))
        except (ValueError, KeyError, IndexError, StopIteration) as error:
            rows.append(dict(row, decision="exclude", reason=f"variant generation failed: {error}"))
    return dict(benchmarkRevision=rev, status="proposed; execution and semantic alignment pending",
                selection="coarsest supported tick; first assigned integer state; initial value as invariant",
                rows=rows)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    args.out.write_text(json.dumps(plan(args.bench_root.resolve()), indent=2) + "\n")
