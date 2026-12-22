#!/usr/bin/env python3
"""Integration test: rehashed fabricated evidence must fail replay."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def run(bundle):
    replay = [sys.executable, str(ROOT / "tools/reverse/replay_bundle.py")]
    subprocess.run([*replay, bundle], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    with tempfile.TemporaryDirectory() as tmp:
        for mutation in ("reference", "witness", "report"):
            dest = Path(tmp) / mutation
            shutil.copytree(bundle, dest)
            changed = []
            if mutation == "reference":
                ref = json.loads((dest / "reference.json").read_text())
                ref["snapshots"] = []
                (dest / "reference.json").write_text(json.dumps(ref))
                changed.append("reference.json")
                report = json.loads((dest / "report.json").read_text())
                report["referenceQueryFirings"] = 0
                report["referenceQueryVacuous"] = True
                (dest / "report.json").write_text(json.dumps(report))
                changed.append("report.json")
            elif mutation == "witness":
                witness = json.loads((dest / "witness.json").read_text())
                witness["edges"] = []
                (dest / "witness.json").write_text(json.dumps(witness))
                changed.append("witness.json")
            else:
                report = json.loads((dest / "report.json").read_text())
                report["verdict"] = "satisfied"
                (dest / "report.json").write_text(json.dumps(report))
                changed.append("report.json")
            manifest = json.loads((dest / "manifest.json").read_text())
            for name in changed:
                manifest["files"][name] = hashlib.sha256((dest / name).read_bytes()).hexdigest()
            (dest / "manifest.json").write_text(json.dumps(manifest))
            result = subprocess.run([*replay, dest], cwd=ROOT, capture_output=True, text=True)
            if result.returncode == 0:
                raise ValueError(f"{mutation} mutation was accepted")
            print(f"Rejected {mutation}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("negative_bundle", type=Path)
    run(ap.parse_args().negative_bundle.resolve())
