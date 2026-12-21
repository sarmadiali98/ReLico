#!/usr/bin/env python3
"""Run the pinned train-door and logical-action integration checks."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
REV = "088cb5142f9f40ae41cc98c8c76788cb3878eaeb"
RMC_SHA = "a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5"


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--rmc-jar", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    bench = args.bench_root.resolve()
    revision = subprocess.check_output(["git", "-C", bench, "rev-parse", "HEAD"], text=True).strip()
    if revision != REV:
        ap.error(f"benchmark revision must be {REV}")
    if hashlib.sha256(args.rmc_jar.read_bytes()).hexdigest() != RMC_SHA:
        ap.error("RMC jar does not match the pinned SHA-256")
    with (ROOT / "docs/lf-verification/corpus.csv").open() as f:
        hashes = {row["source"]: row["sha256"] for row in csv.DictReader(f)}
    cases = [
        ("door", bench / "benchmarks/src/TrainDoor.lf", "t:0", "t.received", "1", 1, 8, "satisfied"),
        ("sink-pass", bench / "benchmarks/src/TrainDoor2.lf", "s:0", "s.sum", "3", 1, 8, "satisfied"),
        ("sink-fail", bench / "benchmarks/src/TrainDoor2.lf", "s:0", "s.sum", "4", 1, 8, "assertion failed"),
        ("action-pass", ROOT / "tests/reverse/fixtures/LogicalActionCheck.lf",
         "w:2", "w.total", "3", 2, 4, "satisfied"),
        ("action-fail", ROOT / "tests/reverse/fixtures/LogicalAction.lf",
         "w:1", "w.total", "3", 1, 4, "assertion failed"),
        ("presence", ROOT / "tests/reverse/fixtures/Presence.lf",
         "c:0", "c.result", "1", 1, 4, "satisfied"),
    ]
    for _, source, *_ in cases[:3]:
        rel = str(source.relative_to(bench))
        if hashlib.sha256(source.read_bytes()).hexdigest() != hashes[rel]:
            ap.error(f"benchmark content differs from inventory: {rel}")
    args.out.mkdir(parents=True, exist_ok=False)
    results = {}
    for name, source, on, state, expected, horizon, radix, verdict in cases:
        out = args.out.resolve() / name
        subprocess.run([sys.executable, ROOT / "tools/reverse/relico_lf.py", source,
                        "--out", out, "--tick-ns", "1000000000", "--horizon", str(horizon),
                        "--radix", str(radix), "--on", on, "--state", state,
                        "--equals", expected, "--rmc-jar", args.rmc_jar.resolve(), "--verify"],
                       check=True, stdout=subprocess.DEVNULL)
        report = json.loads((out / "report.json").read_text())
        if report["verdict"] != verdict:
            raise RuntimeError(f"{name}: expected {verdict}, got {report['verdict']}")
        if report.get("translationValidation") != "bounded weak bisimulation certified":
            raise RuntimeError(f"{name}: missing translation certificate")
        if report.get("certifiedTargetSafety") != (verdict == "satisfied"):
            raise RuntimeError(f"{name}: certified safety disagrees with expected verdict")
        results[name] = {"verdict": report["verdict"], "evidence": report["evidence"]["traceComparison"],
                         "translationValidation": report["translationValidation"],
                         "certifiedTargetSafety": report["certifiedTargetSafety"]}
    (args.out / "summary.json").write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
