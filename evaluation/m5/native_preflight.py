#!/usr/bin/env python3
"""Compare native LF probes and LF verifier results with bounded source references."""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "evaluation/m4"), str(ROOT / "tools/reverse")]
from study import variants, reference_observations, lf_verdict, measured


def run(row, bench, out, jar, timeout):
    name = Path(row["source"]).stem
    work = out / name
    work.mkdir()
    source = bench / row["source"]
    if hashlib.sha256(source.read_bytes()).hexdigest() != row["sha256"]:
        raise ValueError(f"source hash differs {name}")
    tick, horizon = row["tickNs"], row["horizon"]
    vf, sf, rid, sid, spec = variants(source, work / "variants", tick, horizon,
                                      row["on"], row["state"], row["expected"])
    result = {"source": row["source"], "lfSpec": spec}
    command = [sys.executable, ROOT / "tools/reverse/relico_lf.py", source,
               "--out", work / "tr", "--tick-ns", tick, "--horizon", horizon,
               "--radix", row["radix"], "--capacity", row["capacity"], "--on", row["on"],
               "--state", row["state"], "--equals", row["expected"], "--rmc-jar", jar,
               "--verify", "--timeout", timeout]
    tr = measured(command, ROOT, work / "tr.log", timeout)
    result["trStatus"] = tr["status"]
    if tr["status"] != "completed":
        return result
    report = json.loads((work / "tr/report.json").read_text())
    result["trVerdict"] = report["verdict"]
    ref = json.loads((work / "tr/reference.json").read_text())
    try:
        expected = reference_observations(ref, rid, sid, tick)
    except (KeyError, ValueError) as error:
        result["samplingError"] = str(error)
        expected = []
    result["sourceObservations"] = expected
    compile_result = measured(["lfc", sf], sf.parents[1], work / "compile.log", timeout)
    if compile_result["status"] != "completed":
        result["nativeStatus"] = "compile-error"
    else:
        native = measured([sf.parents[1] / "bin" / name], sf.parents[1], work / "native.log", timeout)
        obs = [tuple(map(int, match)) for match in re.findall(
            r"RELICO_OBS (\d+) (\d+) (-?\d+)", (work / "native.log").read_text())]
        obs = [x for x in obs if x[0] <= horizon * tick]
        result.update(nativeStatus=native["status"], nativeObservations=obs,
                      nativeAligned=native["status"] == "completed" and bool(expected) and obs == expected)
    lf = measured(["lfc", "--verify", "--no-compile", vf], vf.parents[1],
                  work / "lf-verifier.log", timeout)
    result["lfVerdict"] = lf_verdict(work / "lf-verifier.log", lf)
    result["eligible"] = (result.get("nativeAligned", False) and
                          result["lfVerdict"] == result["trVerdict"])
    return result


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--plan", type=Path, default=ROOT / "docs/lf-verification/m5-proposed-inputs.json")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--rmc-jar", type=Path, required=True)
    ap.add_argument("--timeout", type=int, default=180)
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=False)
    rows = [r for r in json.loads(args.plan.read_text())["rows"] if r["decision"] == "candidate"]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(lambda r: run(r, args.bench_root.resolve(), args.out.resolve(),
                                              args.rmc_jar.resolve(), args.timeout), rows))
    (args.out / "summary.json").write_text(json.dumps(results, indent=2) + "\n")
