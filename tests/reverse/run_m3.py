#!/usr/bin/env python3
"""Run bounded, RMC-certified M3 cases with explicit custom queries."""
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
    rev = subprocess.check_output(["git", "-C", args.bench_root, "rev-parse", "HEAD"], text=True).strip()
    if rev != REV or hashlib.sha256(args.rmc_jar.read_bytes()).hexdigest() != RMC_SHA:
        ap.error("benchmark revision or RMC hash differs from the pinned version")
    hashes = {r["source"]: r["sha256"] for r in
              csv.DictReader((ROOT / "docs/lf-verification/corpus.csv").open())}
    bench = args.bench_root / "benchmarks/src"
    fixtures = ROOT / "tests/reverse/fixtures"
    cases = [
        ("timers", fixtures / "Timers.lf", 1, 4, "clock:0", "clock.ok", "true", "satisfied"),
        ("shared-pass", fixtures / "SharedOutput.lf", 1, 1, "p:1", "p.count", "2", "satisfied"),
        ("shared-fail", fixtures / "SharedOutput.lf", 1, 1, "c:0", "c.received", "2", "assertion failed"),
        ("process-sync", bench / "ProcessSync.lf", 1, 2, "task:0",
         "task.tm_synchronization_processing_counter", "1", "assertion failed"),
        ("traffic-light", bench / "TrafficLight.lf", 10**9, 3, "t:1", "t._mode", "0", "satisfied"),
    ]
    for _, src, *_ in cases:
        if src.parent == bench:
            key = str(src.relative_to(args.bench_root))
            if hashlib.sha256(src.read_bytes()).hexdigest() != hashes[key]:
                ap.error(f"benchmark hash mismatch: {key}")
    args.out.mkdir(parents=True, exist_ok=False)
    results = {}
    for name, src, tick, horizon, on, state, expected, verdict in cases:
        out = args.out.resolve() / name
        log = args.out / (name + ".log")
        with log.open("w") as stream:
            subprocess.run([sys.executable, ROOT / "tools/reverse/relico_lf.py", src,
                            "--out", out, "--tick-ns", str(tick), "--horizon", str(horizon),
                            "--radix", "4", "--on", on, "--state", state, "--equals", expected,
                            "--rmc-jar", args.rmc_jar.resolve(), "--timeout", "120", "--verify"],
                           stdout=stream, stderr=subprocess.STDOUT, check=True)
        report = json.loads((out / "report.json").read_text())
        if (report["verdict"] != verdict or report["translationValidation"] !=
                "bounded weak bisimulation certified" or
                report["certifiedTargetSafety"] != (verdict == "satisfied")):
            raise RuntimeError(f"{name}: unexpected report")
        results[name] = {"verdict": verdict, "evidence": report["evidence"]["traceComparison"],
                         "translationValidation": report["translationValidation"],
                         "sourceSha256": report["sourceSha256"], "tickNs": tick,
                         "bounds": report["bounds"]}
    (args.out / "summary.json").write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
