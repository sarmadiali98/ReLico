#!/usr/bin/env python3
"""Compare native LF, source commits and optionally certified TR on small fixtures."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
CASES = (
    ("LogicalAction", 10**9, 1, "w:1", "w.total", "3"),
    ("Mixed", 1, 1, "w:2", "w.result", "1232"),
)


def run_case(case, verify):
    name, tick, horizon, query, state, expected = case
    source = ROOT / "tests/reverse/fixtures" / (name + ".lf")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "src").mkdir()
        text = source.read_text()
        # These fixtures have one reactor, one integer state and no nested
        # code delimiters. Instrument each reaction in declaration order.
        index = 0

        def instrument(match):
            nonlocal index
            rid = index
            index += 1
            field = state.split(".")[1]
            return match[1] + (f'\n printf("OBS {rid} %lld %u %d\\n", '
                               f'(long long)lf_time_logical_elapsed(), '
                               f'(unsigned)lf_tag().microstep, self->{field});\n') + "=}"

        instrumented = re.sub(r"(\{=.*?)=}", instrument, text, flags=re.S)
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
        if len(program["states"]) != 1:
            raise ValueError("fixture must have exactly one state")
        sid = program["states"][0]["id"]
        wanted = [(rid, snap["tag"]["time"] * tick, snap["tag"]["micro"],
                   dict(store)[sid]["int"]["n"])
                  for snap in reference["snapshots"] for rid, store in snap["commits"]]
        observed = [tuple(map(int, row)) for row in re.findall(
            r"OBS (\d+) (\d+) (\d+) (-?\d+)", native.stdout)]
        print(name, "native", observed, "source", wanted)
        if not observed or observed != wanted:
            raise ValueError("native observations differ from reference")
        if verify:
            subprocess.run([sys.executable, str(ROOT / "tools/reverse/replay_bundle.py"),
                            str(work / "model")], cwd=ROOT, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="also run RMC and replay")
    args = parser.parse_args()
    for case in CASES:
        run_case(case, args.verify)
