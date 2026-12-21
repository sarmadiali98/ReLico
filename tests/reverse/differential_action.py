#!/usr/bin/env python3
"""Compare the pinned LogicalAction fixture with native LF on one execution."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run():
    source = ROOT / "tests/reverse/fixtures/LogicalAction.lf"
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        (work / "src").mkdir()
        instrumented = source.read_text().replace(
            "self->total = self->total + add->value;",
            'self->total = self->total + add->value;\n'
            '        printf("OBS %lld %u %d\\n", (long long)lf_time_logical_elapsed(), '
            '(unsigned)lf_tag().microstep, self->total);')
        (work / "src/LogicalAction.lf").write_text(instrumented)
        subprocess.run(["lfc", "src/LogicalAction.lf"], cwd=work, check=True)
        native = subprocess.run([str(work / "bin/LogicalAction")], cwd=work,
                                capture_output=True, text=True, check=True)
        subprocess.run([sys.executable, str(ROOT / "tools/reverse/relico_lf.py"), str(source),
                        "--out", str(work / "model"), "--tick-ns", "1000000000",
                        "--horizon", "1", "--radix", "4", "--on", "w:1",
                        "--state", "w.total", "--equals", "3"], cwd=ROOT, check=True,
                       stdout=subprocess.DEVNULL)
        ref = json.loads((work / "model/reference.json").read_text())
        program = json.loads((work / "model/program.json").read_text())
        rid = 1
        sid = program["states"][0]["id"]
        expected = []
        for snap in ref["snapshots"]:
            for reaction, store in snap["commits"]:
                if reaction == rid:
                    expected.append((snap["tag"]["time"] * 10**9, snap["tag"]["micro"],
                                     dict(store)[sid]["int"]["n"]))
        observed = [tuple(map(int, row)) for row in
                    re.findall(r"OBS (\d+) (\d+) (-?\d+)", native.stdout)]
        print("Native", observed)
        print("Source model", expected)
        if not observed or observed != expected:
            raise SystemExit("native and source observations differ")


if __name__ == "__main__":
    run()
