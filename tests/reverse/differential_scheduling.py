#!/usr/bin/env python3
"""Compare native LF, source commits and optionally certified TR on small fixtures."""
import argparse
import hashlib
import platform
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools/reverse"))
from lf_frontend import parse

ROOT = Path(__file__).resolve().parents[2]
CASES = (
    ("LogicalAction", 10**9, 1, "w:1", "w.total", "3", "assertion failed"),
    ("Mixed", 1, 1, "w:2", "w.result", "1232", "assertion failed"),
    ("FanoutJoin", 1, 1, "j:0", "j.result", "5", "satisfied"),
)


def run_case(case, verify):
    name, tick, horizon, query, state, expected, verdict = case
    source = ROOT / "tests/reverse/fixtures" / (name + ".lf")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "src").mkdir()
        text = source.read_text()
        program, meta = parse(text, str(source), tick)
        # Each fixture has one integer state per owner and a distinct
        # reactor definition per instance. Insert probes by source location.
        lines = text.splitlines(keepends=True)
        edits = []
        for rid, reaction in enumerate(program["reactions"]):
            owner = reaction["owner"]
            local = [s for s in program["states"] if s["owner"] == owner]
            if len(local) != 1 or "int" not in local[0]["initial"]:
                raise ValueError("fixture needs one integer state per owner")
            field = meta["states"][str(local[0]["id"])].split(".")[1]
            start = sum(map(len, lines[:meta["reactions"][str(rid)]["line"] - 1]))
            end = text.index("=}", text.index("{=", start))
            probe = (f'\n printf("OBS {rid} %lld %u %d\\n", '
                     f'(long long)lf_time_logical_elapsed(), '
                     f'(unsigned)lf_tag().microstep, self->{field});\n')
            edits.append((end, probe))
        instrumented = text
        for end, probe in sorted(edits, reverse=True):
            instrumented = instrumented[:end] + probe + instrumented[end:]
        (work / "src" / (name + ".lf")).write_text(instrumented)
        subprocess.run(["lfc", f"src/{name}.lf"], cwd=work, check=True,
                       stdout=subprocess.DEVNULL)
        native = subprocess.run([str(work / "bin" / name)], cwd=work,
                                capture_output=True, text=True, check=True)
        command = [sys.executable, str(ROOT / "tools/reverse/relico_lf.py"), str(source),
                   "--out", str(work / "model"), "--tick-ns", str(tick),
                   "--horizon", str(horizon), "--radix", "4", "--on", query,
                   "--state", state, "--equals", expected]
        if verify:
            command.append("--verify")
        subprocess.run(command, cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
        program = json.loads((work / "model/program.json").read_text())
        reference = json.loads((work / "model/reference.json").read_text())
        wanted = []
        for snap in reference["snapshots"]:
            for rid, store in snap["commits"]:
                owner = program["reactions"][rid]["owner"]
                sid = next(s["id"] for s in program["states"] if s["owner"] == owner)
                wanted.append((rid, snap["tag"]["time"] * tick, snap["tag"]["micro"],
                               dict(store)[sid]["int"]["n"]))
        observed = [tuple(map(int, row)) for row in re.findall(
            r"OBS (\d+) (\d+) (\d+) (-?\d+)", native.stdout)]
        print(name, "native", observed, "source", wanted)
        if not observed or sorted(observed) != sorted(wanted):
            raise ValueError("native observations differ from reference")
        verdict_observed = None
        if verify:
            report = json.loads((work / "model/report.json").read_text())
            verdict_observed = report["verdict"]
            if verdict_observed != verdict:
                raise ValueError(f"expected {verdict}, got {report['verdict']}")
            subprocess.run([sys.executable, str(ROOT / "tools/reverse/replay_bundle.py"),
                            str(work / "model")], cwd=ROOT, check=True)
        return {"fixture": name, "sourceSha256": hashlib.sha256(source.read_bytes()).hexdigest(),
                "tickNs": tick, "horizon": horizon, "radix": 4, "query": [query, state, expected],
                "nativeObservations": observed, "sourceObservations": wanted,
                "trVerdict": verdict_observed, "expectedVerdict": verdict,
                "bundleReplayed": verify}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="also run RMC and replay")
    parser.add_argument("--out", type=Path, help="write observations to a new JSON file")
    args = parser.parse_args()
    results = [run_case(case, args.verify) for case in CASES]
    if args.out:
        with args.out.open("x") as stream:
            json.dump({"platform": platform.platform(), "scope": "one native run per fixture",
                       "cases": results}, stream, indent=2)
            stream.write("\n")
