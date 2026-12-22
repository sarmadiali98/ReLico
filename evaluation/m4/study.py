#!/usr/bin/env python3
"""Run the preregistered M4 study. Generated directories must be new."""
import argparse
import collections
import csv
import hashlib
import json
import os
import platform
import random
import re
import shutil
import signal
import statistics
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from lf_frontend import parse

REV = "088cb5142f9f40ae41cc98c8c76788cb3878eaeb"
RMC_SHA = "a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5"
SEED = 20261221
# Queries are custom post-reaction invariants, never the upstream annotations.
CASES = [
    ("TrainDoor2", 10**9, 1, "s:0", "s.sum", 3, "satisfied"),
    ("TrainDoor2", 10**9, 1, "s:0", "s.sum", 4, "assertion failed"),
    ("ProcessSync", 1, 2, "task:0", "task.tm_synchronization_processing_counter", 1, "assertion failed"),
    ("TrafficLight", 10**9, 3, "t:1", "t._mode", 0, "satisfied"),
]


def cases_from_plan(plan):
    cases = []
    for row in plan["rows"]:
        if row["decision"] != "candidate":
            continue
        if not row.get("nativePreflight", {}).get("eligible"):
            raise ValueError("plan contains an unvalidated candidate")
        cases.append((Path(row["source"]).stem, row["tickNs"], row["horizon"],
                      row["on"], row["state"], row["expected"], None))
    if not cases or len({c[0] for c in cases}) != len(cases):
        raise ValueError("empty plan or duplicate input")
    return cases


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def measured(command, cwd, log, timeout):
    """Linux time(1) reports peak child RSS in KiB. Kill the whole group on timeout."""
    rss = log.with_suffix(".rss")
    start = time.perf_counter()
    with log.open("w") as stream:
        p = subprocess.Popen(["/usr/bin/time", "-f", "%M", "-o", str(rss),
                              *map(str, command)], cwd=cwd, stdout=stream,
                             stderr=subprocess.STDOUT, start_new_session=True)
        try:
            code = p.wait(timeout=timeout)
            status = "completed" if code == 0 else "exit-error"
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGKILL)
            p.wait()
            code, status = None, "timeout"
    elapsed = time.perf_counter() - start
    try:
        peak = int(rss.read_text().splitlines()[-1])
    except (OSError, ValueError, IndexError):
        peak = None
    return {"status": status, "exitCode": code, "wallSeconds": elapsed, "peakRssKiB": peak}


def lf_verdict(log, measurement):
    text = re.sub(r"\x1b\[[0-9;]*m", "", log.read_text(errors="replace"))
    # lfc can print 'Not valid!' after a failed UCLID parse.
    if measurement["status"] == "timeout":
        return "timeout"
    # Only the expected false assertion may account for an exit-1 summary.
    mismatch = re.findall(r"^.*ERROR: The expected result does not match the actual result\..*$",
                          text, re.MULTILINE)
    fatal = re.findall(r"^.*fatal error: Aborting due to (\d+) previous errors?\..*$",
                       text, re.MULTILINE)
    if mismatch or fatal or measurement["exitCode"] != 0:
        if not (len(mismatch) == 1 and fatal == ["1"] and measurement["exitCode"] == 1
                and "Not valid!" in text):
            return "tool-error"
        text = re.sub(r"^.*ERROR: The expected result does not match the actual result\..*$",
                      "", text, flags=re.MULTILINE)
        text = re.sub(r"^.*fatal error: Aborting due to 1 previous error\..*$",
                      "", text, flags=re.MULTILINE)
    if re.search(r"Type error|Parsing failed|fatal error|[1-9]\d* assertions? indeterminate|[Ee]rror:", text):
        return "tool-error"
    if measurement["exitCode"] not in (0, 1):
        return "tool-error"
    counts = {}
    for kind in ("passed", "failed", "indeterminate"):
        matches = re.findall(r"\b(\d+) assertions? " + kind + r"\.", text)
        if len(matches) != 1:
            return "no-verdict"
        counts[kind] = int(matches[0])
    verdicts = re.findall(r"^\s*(Not valid!|Valid!)\s*$", text, re.MULTILINE)
    if counts["indeterminate"] or len(verdicts) != 1:
        return "no-verdict"
    if verdicts == ["Not valid!"] and counts["failed"] > 0:
        return "assertion failed"
    if verdicts == ["Valid!"] and counts["passed"] > 0 and counts["failed"] == 0:
        return "satisfied"
    return "no-verdict"


def locate_query(program, meta, on, state):
    owner, index = on.split(":")
    rid, reaction = next((int(k), v) for k, v in meta["reactions"].items()
                         if v["instance"] == owner and v["index"] == int(index))
    sid = next(int(k) for k, v in meta["states"].items() if v == state)
    assert program["states"][sid]["owner"] == program["reactions"][rid]["owner"]
    return rid, sid, reaction


def variants(source, dest, tick, horizon, on, state, expected):
    raw = source.read_text()
    program, meta = parse(raw, str(source), tick)
    rid, sid, reaction = locate_query(program, meta, on, state)
    for prop in meta["originalProperties"]:
        raw = raw.replace(prop, "")
    # LF 0.11's C target rejects the parenthesized initialization used by
    # several upstream benchmarks. Normalize literal initializers explicitly.
    raw = re.sub(r"\bstate\s+(\w+)\s*:\s*(int|bool|boolean)\s*\(\s*(-?\d+|true|false)\s*\)",
                 r"state \1:\2 = \3", raw)
    dest.mkdir(parents=True)
    # The LF verifier numbers reactions from one. This mapping is checked
    # against actual generated models in the paired run.
    main = meta["main"]
    owner, index = on.split(":")
    symbol = f"{main}_{owner}_reaction_{int(index) + 1}"
    variable = f"{main}_{state.replace('.', '_')}"
    unit = {10**9: "sec", 10**6: "msec", 1000: "usec", 1: "nsec"}[tick]
    spec = f"G[0, {horizon} {unit}](({symbol}) ==> ({variable} == {expected}))"
    annotation = f'@property(name="relico_eval", tactic="bmc", spec="{spec}", expect=true)\n'
    pos = raw.index("main reactor")
    verified = raw[:pos] + annotation + raw[pos:]
    verify_dir = dest / "verify-src"
    verify_dir.mkdir()
    (verify_dir / source.name).write_text(verified)
    # Instrument only the selected reaction. The chosen classes have one
    # instance each. The runtime is stopped one tick later and filtered to H.
    lines = raw.splitlines(keepends=True)
    start = sum(map(len, lines[:reaction["line"] - 1]))
    end = raw.index("=}", raw.index("{=", start))
    field = state.split(".")[1]
    probe = ('\n        printf("RELICO_OBS %lld %u %d\\n", '
             '(long long)lf_time_logical_elapsed(), (unsigned)lf_tag().microstep, '
             f'(int)self->{field});\n    ')
    sim = raw[:end] + probe + raw[end:]
    sim, count = re.subn(r"target\s+C\s*;?", f"target C {{ fast: true, timeout: {horizon + 1} {unit} }}",
                         sim, count=1)
    if count != 1:
        raise ValueError("unexpected target declaration")
    sim_dir = dest / "sim-src"
    sim_dir.mkdir()
    (sim_dir / source.name).write_text(sim)
    return verify_dir / source.name, sim_dir / source.name, rid, sid, spec


def reference_observations(reference, rid, sid, tick):
    observations = []
    for snap in reference["snapshots"]:
        for reaction, store in snap["commits"]:
            if reaction != rid:
                continue
            value = dict(store)[sid]
            scalar = value["int"]["n"] if "int" in value else int(value["bool"]["b"])
            observations.append((snap["tag"]["time"] * tick, snap["tag"]["micro"], scalar))
            # The verifier samples the tag state. Require equality at the
            # queried commit and end of that tag for this comparison.
            end = dict(snap["states"])[sid]
            if end != value:
                raise ValueError("post-reaction and tag-end observations differ")
    return observations


def size_and_graph(run):
    model = run / "model.rebeca"
    xml = run / "rmc-complete/statespace.xml"
    import xml.etree.ElementTree as ET
    root = ET.parse(xml).getroot()
    generated = sum(p.stat().st_size for p in (run / "rmc").glob("*")
                    if p.suffix in (".cpp", ".h"))
    return {"modelBytes": model.stat().st_size, "queryCppBytes": generated,
            "states": len(root.findall("state")), "transitions": len(root.findall("transition"))}


def screen(bench, out, timeout):
    rows = []
    for source in sorted((bench / "benchmarks/src").glob("*.lf")):
        case = out / source.stem
        (case / "src").mkdir(parents=True)
        target = case / "src" / source.name
        shutil.copy2(source, target)
        log = case / "lf.log"
        m = measured(["lfc", "--verify", "--no-compile", target], case, log, timeout)
        rows.append({"source": source.name, "sha256": digest(source),
                     "verdict": lf_verdict(log, m), **m})
        # Keep logs and measurements, discard generated models.
        for folder in ("mod-gen", "src-gen", "bin", "include"):
            shutil.rmtree(case / folder, ignore_errors=True)
    write(out / "summary.json", rows)


def summarize(out, records):
    rows = []
    keys = sorted({(r["case"], r["tool"]) for r in records if not r["warmup"]})
    for case, tool in keys:
        values = [r for r in records if r["case"] == case and r["tool"] == tool and not r["warmup"]]
        valid = [r for r in values if r["status"] == "completed" and r.get("aligned")]
        row = {"case": case, "tool": tool, "runs": len(values), "alignedRuns": len(valid)}
        for field in ("wallSeconds", "peakRssKiB"):
            xs = [r[field] for r in valid if r[field] is not None]
            row[field + "Median"] = statistics.median(xs) if xs else None
            row[field + "IQR"] = (statistics.quantiles(xs, n=4, method="inclusive")[2] -
                                   statistics.quantiles(xs, n=4, method="inclusive")[0]) if len(xs) > 1 else None
        rows.append(row)
    write(out / "summary.json", rows)
    with (out / "summary.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    # A dependency-free SVG of end-to-end wall medians.
    width, line = 900, 27
    maxval = max((r["wallSecondsMedian"] or 0 for r in rows), default=1) or 1
    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{55+line*len(rows)}">',
           '<rect width="100%" height="100%" fill="white"/>',
           '<text x="12" y="22" font-size="16">Aligned runs: median wall seconds</text>']
    for i, r in enumerate(rows):
        y = 40 + i * line
        value = r["wallSecondsMedian"] or 0
        label = f'{r["case"]} / {r["tool"]}'
        svg.extend([f'<text x="12" y="{y+14}" font-size="12">{label}</text>',
                    f'<rect x="290" y="{y}" width="{value/maxval*510:.1f}" height="17" fill="#356b9a"/>',
                    f'<text x="{300+value/maxval*510:.1f}" y="{y+14}" font-size="12">{value:.3f}</text>'])
    (out / "wall.svg").write_text("\n".join(svg + ["</svg>"]))


def paired(bench, jar, out, repetitions, warmups, timeout, cases=None):
    out.mkdir()
    rng = random.Random(SEED)
    records = []
    for num, (name, tick, horizon, on, state, expected, verdict) in enumerate(cases if cases is not None else CASES):
        case = f"{name}-{expected}"
        base = out / case
        base.mkdir()
        source = bench / "benchmarks/src" / f"{name}.lf"
        vf, sf, rid, sid, spec = variants(source, base / "variants", tick, horizon, on, state, expected)
        write(base / "case.json", {"sourceSha256": digest(source), "query": [on, state, expected],
                                  "tickNs": tick, "horizon": horizon, "lfSpec": spec})
        compile_result = measured(["lfc", sf], sf.parents[1], base / "sim-compile.log", timeout)
        write(base / "sim-compile.json", compile_result)
        binary = sf.parents[1] / "bin" / name
        simulation_ready = compile_result["status"] == "completed" and binary.is_file()
        expected_observations = None
        for rep in range(-warmups, repetitions):
            expected_observations = None
            order = ["rmc", "lf-verifier", "lf-runtime"]
            rng.shuffle(order)
            runroot = base / f"run-{rep}"
            runroot.mkdir()
            for tool in order:
                log = runroot / f"{tool}.log"
                if tool == "rmc":
                    target = runroot / "rmc-output"
                    cmd = [sys.executable, ROOT / "tools/reverse/relico_lf.py", source,
                           "--out", target, "--tick-ns", tick, "--horizon", horizon,
                           "--radix", 4, "--on", on, "--state", state, "--equals", expected,
                           "--rmc-jar", jar, "--timeout", timeout, "--verify"]
                    m = measured(cmd, ROOT, log, timeout)
                    if m["status"] == "completed":
                        report = json.loads((target / "report.json").read_text())
                        ref = json.loads((target / "reference.json").read_text())
                        try:
                            expected_observations = reference_observations(ref, rid, sid, tick)
                        except (ValueError, KeyError) as error:
                            m["samplingMismatch"] = str(error)
                        m.update(size_and_graph(target))
                        m["phaseSeconds"] = report.get("timings")
                        m["verdict"] = report["verdict"]
                        m["aligned"] = False
                        if rep == repetitions - 1:
                            artifacts = base / "artifacts"
                            artifacts.mkdir()
                            for f in ("program.json", "config.json", "query.json",
                                      "model.rebeca", "model.property", "report.json",
                                      "bisim-certificate.json", "raw-target.json", "reference.json"):
                                shutil.copy2(target / f, artifacts / f)
                    # Retain complete schema 2 bundles and partial outputs on
                    # failure for each repetition, including warm-ups.
                    if target.is_dir():
                        m["bundle"] = str(target.relative_to(out))
                        manifest = target / "manifest.json"
                        m["manifestSha256"] = digest(manifest) if manifest.exists() else None
                elif tool == "lf-verifier":
                    work = runroot / "lf"
                    (work / "src").mkdir(parents=True)
                    local = work / "src" / vf.name
                    shutil.copy2(vf, local)
                    m = measured(["lfc", "--verify", "--no-compile", local], work, log, timeout)
                    m["verdict"] = lf_verdict(log, m)
                    m["aligned"] = False
                    # lfc returns 1 when expect=true and the assertion is
                    # false. A parsed, expected counterexample is a result.
                    if (m["verdict"] == "assertion failed" and
                            m["status"] == "exit-error" and m["exitCode"] == 1):
                        m["status"] = "completed"
                    # Preserve generated verifier input, including BMC thresholds,
                    # before removing the bulky compiler output.
                    generated = list(work.rglob("*.ucl"))
                    evidence = runroot / "ucl"
                    evidence.mkdir()
                    for file in generated:
                        dest = evidence / file.relative_to(work)
                        dest.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(file, dest)
                    m["uclFiles"] = {str(f.relative_to(evidence)): digest(f)
                                     for f in evidence.rglob("*.ucl")}
                    shutil.rmtree(work, ignore_errors=True)
                else:
                    m = (measured([binary], sf.parents[1], log, timeout) if simulation_ready else
                         {"status": "compile-error", "exitCode": None,
                          "wallSeconds": None, "peakRssKiB": None})
                    if not simulation_ready:
                        log.write_text("Simulation compilation failed; see sim-compile.log\n")
                    obs = [(int(a), int(b), int(c)) for a, b, c in
                           re.findall(r"RELICO_OBS (\d+) (\d+) (-?\d+)", log.read_text())]
                    obs = [o for o in obs if o[0] <= horizon * tick]
                    m["observations"] = obs
                    # Alignment is finalized after the RMC reference is available.
                    m["aligned"] = False
                records.append({"case": case, "tool": tool, "repetition": rep,
                                "warmup": rep < 0, **m})
            group = {r["tool"]: r for r in records
                     if r["case"] == case and r["repetition"] == rep}
            runtime, rmc, verifier = (group[t] for t in ("lf-runtime", "rmc", "lf-verifier"))
            runtime["aligned"] = (runtime["status"] == "completed" and
                                  runtime["observations"] == expected_observations and
                                  bool(expected_observations))
            logical = {"satisfied", "assertion failed"}
            agree = (rmc["status"] == verifier["status"] == "completed" and
                     rmc.get("verdict") in logical and rmc.get("verdict") == verifier.get("verdict"))
            rmc["aligned"] = verifier["aligned"] = bool(agree and runtime["aligned"])
            for result in (rmc, verifier):
                result["prediction"] = verdict
                result["matchesPrediction"] = (result.get("verdict") == verdict
                                                if result.get("verdict") in logical else None)
            write(out / "raw.json", records)
    summarize(out, records)


def tool_identity(command):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=15)
        return {"exitCode": result.returncode,
                "output": (result.stdout + result.stderr).strip()[:4000]}
    except (OSError, subprocess.TimeoutExpired) as error:
        return {"error": str(error)}


def checkout_identity():
    if os.environ.get("RELICO_REVISION") == "unrecorded":
        return {"revision": "unrecorded", "dirty": True,
                "identitySource": "container build without a supplied revision"}
    if os.environ.get("RELICO_REVISION"):
        return {"revision": os.environ["RELICO_REVISION"], "dirty": False,
                "identitySource": "tracked archive supplied by container runner"}
    return {"revision": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT,
                                                 text=True).strip(),
            "dirty": bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)),
            "identitySource": "working checkout"}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--rmc-jar", type=Path, default=os.environ.get("RELICO_M4_RMC"))
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--repetitions", type=int, default=3)
    ap.add_argument("--warmups", type=int, default=1)
    ap.add_argument("--timeout", type=int, default=120)
    ap.add_argument("--screen-timeout", type=int, default=45)
    ap.add_argument("--plan", type=Path, help="validated M5 input plan")
    ap.add_argument("--skip-screen", action="store_true")
    args = ap.parse_args()
    bench = args.bench_root.resolve()
    rev = subprocess.check_output(["git", "-c", f"safe.directory={bench}", "-C", bench,
                                   "rev-parse", "HEAD"], text=True).strip()
    if rev != REV or not args.rmc_jar or digest(Path(args.rmc_jar)) != RMC_SHA:
        ap.error("pinned benchmark revision or RMC hash mismatch")
    manifest = list(csv.DictReader((ROOT / "docs/lf-verification/corpus.csv").open()))
    for row in manifest:
        if digest(bench / row["source"]) != row["sha256"]:
            ap.error(f"source hash mismatch: {row['source']}")
    if min(args.repetitions, args.warmups, args.timeout, args.screen_timeout) < 1:
        ap.error("all limits must be positive")
    out = args.out.resolve()
    plan = json.loads(args.plan.read_text()) if args.plan else None
    cases = cases_from_plan(plan) if plan else None
    out.mkdir(parents=True, exist_ok=False)
    if plan:
        write(out / "input-plan.json", plan)
    write(out / "environment.json", {"platform": platform.platform(), "machine": platform.machine(),
          "cpuAffinity": sorted(os.sched_getaffinity(0)), "seed": SEED, "revision": rev,
          "rmcSha256": RMC_SHA, "repetitions": args.repetitions, "warmups": args.warmups,
          "timeoutSeconds": args.timeout, "screenTimeoutSeconds": args.screen_timeout,
          "evidenceSchema": 3, "inputPlanSha256": digest(out / "input-plan.json") if plan else None,
          "repository": checkout_identity(),
          "tools": {name: tool_identity(cmd) for name, cmd in {
              "lean": ["lean", "--version"], "lfc": ["lfc", "--version"],
              "java": ["java", "-version"], "cxx": ["c++", "--version"],
              "uclid": ["uclid", "--version"]}.items()},
          "libraryPath": os.environ.get("LD_LIBRARY_PATH"),
          "cpuMax": Path("/sys/fs/cgroup/cpu.max").read_text().strip()
                    if Path("/sys/fs/cgroup/cpu.max").exists() else None})
    subprocess.run(["lake", "build", "relico-lf-explore", "relico-lf-explore-target",
                    "relico-lf-check-bisim"], cwd=ROOT, check=True)
    if not args.skip_screen:
        screen(bench, out / "original", args.screen_timeout)
    paired(bench, Path(args.rmc_jar).resolve(), out / "paired",
           args.repetitions, args.warmups, args.timeout, cases)


if __name__ == "__main__":
    main()
