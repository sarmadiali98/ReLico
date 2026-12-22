#!/usr/bin/env python3
"""Exercise evidence rejection on a temporary copy of the archived pilot."""
import json
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    with tempfile.TemporaryDirectory() as tmp:
        # This archive is the repository's trusted pilot fixture.
        with tarfile.open(ROOT / "docs/lf-verification/m45-data/local-pilot.tar.gz") as tar:
            tar.extractall(tmp, filter="data")
        study = Path(tmp) / "pilot"
        command = [sys.executable, str(ROOT / "evaluation/m5/validate.py"), "--study", str(study)]
        subprocess.run(command, check=True)
        path = study / "paired/raw.json"
        original = path.read_text()
        for mutation in ("verdict", "bundle", "native", "duplicate", "missing"):
            rows = json.loads(original)
            rmc = next(r for r in rows if r["case"] == "TrainDoor2-3" and
                       r["repetition"] == 0 and r["tool"] == "rmc")
            if mutation == "verdict":
                for r in rows:
                    if r["case"] == "TrainDoor2-3" and r["repetition"] == 0 and r["tool"] != "lf-runtime":
                        r["verdict"] = "assertion failed"
            elif mutation == "bundle":
                rmc["bundle"] = rmc["bundle"].replace("run-0/", "run--1/")
            elif mutation == "native":
                next(r for r in rows if r["case"] == "TrainDoor2-3" and
                     r["repetition"] == 0 and r["tool"] == "lf-runtime")["observations"] = []
            elif mutation == "duplicate":
                rows.append(rmc.copy())
            else:
                rows.remove(rmc)
            path.write_text(json.dumps(rows))
            result = subprocess.run(command, capture_output=True, text=True)
            if result.returncode == 0:
                raise AssertionError(f"accepted {mutation}")
            print(f"Rejected {mutation}")
        path.write_text(original)


if __name__ == "__main__":
    main()
