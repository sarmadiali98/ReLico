#!/usr/bin/env python3
"""Bind pilot records to replayed bundles and retained tool observations."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "evaluation/m4"))
from study import CASES, cases_from_plan, lf_verdict, reference_observations, variants


def load(path):
    return json.loads(path.read_text())


def validate(study):
    env = load(study / "environment.json")
    records = load(study / "paired/raw.json")
    if env.get("inputPlanSha256") and hashlib.sha256((study / "input-plan.json").read_bytes()).hexdigest() != env["inputPlanSha256"]:
        raise ValueError("input plan hash differs")
    cases = cases_from_plan(load(study / "input-plan.json")) if (study / "input-plan.json").exists() else CASES
    planned = {(f"{n}-{v}", rep): (n, tick, h, on, state, value)
               for n, tick, h, on, state, value, verdict in cases
               for v in [value] for rep in range(-env["warmups"], env["repetitions"])}
    with (ROOT / "docs/lf-verification/corpus.csv").open(newline="") as stream:
        hashes = {Path(row["source"]).stem: row["sha256"] for row in csv.DictReader(stream)}
    plan_rows = {Path(r["source"]).stem: r for r in load(study / "input-plan.json")["rows"]} if (study / "input-plan.json").exists() else {}
    groups = {}
    for r in records:
        key = (r["case"], r["repetition"])
        if key not in planned or r["tool"] not in ("rmc", "lf-verifier", "lf-runtime"):
            raise ValueError(f"unplanned measurement {key}")
        group = groups.setdefault(key, {})
        if r["tool"] in group or r["warmup"] != (key[1] < 0):
            raise ValueError(f"duplicate or invalid measurement {key}")
        group[r["tool"]] = r
    if set(groups) != set(planned):
        raise ValueError("missing groups")
    for key, group in groups.items():
        if len(group) != 3:
            raise ValueError(f"incomplete group {key}")
        name, tick, horizon, on, state, value = planned[key]
        base = study / "paired" / key[0]
        case = load(base / "case.json")
        if (case["query"] != [on, state, value] or case["tickNs"] != tick or
                case["horizon"] != horizon):
            raise ValueError(f"case identity differs {key}")
        run = base / f"run-{key[1]}"
        rmc, lf, native = (group[t] for t in ("rmc", "lf-verifier", "lf-runtime"))
        # Failed runs remain in the denominator and cannot enter timing summaries.
        if any(r["status"] != "completed" for r in group.values()):
            if any(r.get("aligned") for r in group.values()) or any(
                    r.get("verdict") in ("satisfied", "assertion failed") for r in group.values()):
                raise ValueError(f"incomplete group claims a verdict or alignment {key}")
            continue
        bundle = (study / "paired" / rmc["bundle"]).resolve()
        if bundle != (run / "rmc-output").resolve():
            raise ValueError(f"substituted bundle {key}")
        if hashlib.sha256((bundle / "manifest.json").read_bytes()).hexdigest() != rmc["manifestSha256"]:
            raise ValueError(f"manifest differs {key}")
        subprocess.run([sys.executable, str(ROOT / "tools/reverse/replay_bundle.py"), str(bundle)],
                       cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
        cfg, q, meta = (load(bundle / f) for f in ("config.json", "query.json", "source-map.json"))
        source = bundle / "source.lf"
        digest = hashlib.sha256(source.read_bytes()).hexdigest()
        if digest != hashes[name] or digest != case["sourceSha256"] or cfg != {"horizon": horizon, "radix": 4, "capacity": 16}:
            raise ValueError(f"source or bounds differ {key}")
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / (name + ".lf")
            src.write_bytes(source.read_bytes())
            vf, sf, rid, sid, spec = variants(src, Path(tmp) / "variants", tick, horizon, on, state, value)
            if (case["lfSpec"] != spec or q != {"reaction": rid, "state": sid, "expected": {"int": {"n": value}}}
                    or vf.read_bytes() != (base / "variants/verify-src" / (name + ".lf")).read_bytes()
                    or sf.read_bytes() != (base / "variants/sim-src" / (name + ".lf")).read_bytes()):
                raise ValueError(f"query or variants differ {key}")
        if plan_rows:
            row = plan_rows[name]
            variant_hashes = {kind: hashlib.sha256((base / "variants" / folder / (name + ".lf")).read_bytes()).hexdigest()
                      for kind, folder in (("verify", "verify-src"), ("sim", "sim-src"))}
            if variant_hashes != row["variantSha256"] or spec != row["lfSpec"]:
                raise ValueError(f"frozen variant differs {key}")
        if env.get("evidenceSchema", 2) >= 3:
            files = lf.get("uclFiles", {})
            actual = {str(f.relative_to(run / "ucl")): hashlib.sha256(f.read_bytes()).hexdigest()
                      for f in (run / "ucl").rglob("*.ucl")}
            if not files or files != actual or not any("BMC_relico_eval" in f for f in files):
                raise ValueError(f"missing or altered UCLID evidence {key}")
        verdict = load(bundle / "report.json")["verdict"]
        observed_lf = lf_verdict(run / "lf-verifier.log", {"status": lf["status"], "exitCode": lf["exitCode"]})
        obs = [[int(a), int(b), int(c)] for a,b,c in re.findall(
            r"RELICO_OBS (\d+) (\d+) (-?\d+)", (run / "lf-runtime.log").read_text())
            if int(a) <= horizon * tick]
        expected = [list(x) for x in reference_observations(load(bundle / "reference.json"), rid, sid, tick)]
        if rmc["verdict"] != verdict or lf["verdict"] != observed_lf or native["observations"] != obs:
            raise ValueError(f"record disagrees with evidence {key}")
        aligned = bool(expected) and obs == expected
        eligible = aligned and verdict == observed_lf
        if native.get("aligned") != aligned or any(r.get("aligned") != eligible for r in (rmc, lf)):
            raise ValueError(f"alignment differs {key}")
    return len(groups)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, required=True)
    print(f"Validated {validate(ap.parse_args().study.resolve())} groups")
