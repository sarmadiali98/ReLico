#!/usr/bin/env python3
"""Archive replayable pilot evidence without generated executables."""
import argparse
import hashlib
import json
from pathlib import Path
import tarfile
import tempfile
import shutil


def pack(study, output, provenance=None):
    if output.exists():
        raise ValueError("output must be new")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "pilot"
        root.mkdir()

        def copy(path):
            relative = path.relative_to(study)
            target = root / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)

        for path in study.glob("*.json"):
            copy(path)
        paired = study / "paired"
        for path in paired.glob("*.json"):
            copy(path)
        for case in (p for p in paired.iterdir() if p.is_dir()):
            for path in case.glob("*"):
                if path.is_file() and path.suffix in (".json", ".log", ".rss"):
                    copy(path)
            for path in (case / "variants").rglob("*"):
                if path.is_file() and (path.suffix in (".lf", ".ucl")):
                    copy(path)
            for run in case.glob("run-*"):
                for path in run.glob("*"):
                    if path.is_file() and path.suffix in (".log", ".rss"):
                        copy(path)
                for path in (run / "ucl").rglob("*.ucl"):
                    copy(path)
                bundle = run / "rmc-output"
                if (bundle / "manifest.json").exists():
                    manifest = json.loads((bundle / "manifest.json").read_text())
                    copy(bundle / "manifest.json")
                    for name in manifest["files"]:
                        path = (bundle / name).resolve()
                        if not path.is_relative_to(bundle.resolve()):
                            raise ValueError("invalid bundle path")
                        copy(path)
                if bundle.exists():
                    for path in bundle.rglob("*.log"):
                        copy(path)
        if provenance is not None:
            shutil.copy2(provenance, root / "PROVENANCE.txt")
        else:
            (root / "PROVENANCE.txt").write_text(
                "Exploratory local pilot. The working tree changed during execution. "
                "Timings are unsuitable for release comparisons. Full bundles, variants, "
                "logs and raw records are retained. Generated executables are omitted.\n")
        with tarfile.open(output, "w:gz") as tar:
            tar.add(root, arcname="pilot")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--provenance", type=Path, help="measurement provenance to include in the archive")
    args = ap.parse_args()
    pack(args.study.resolve(), args.out, args.provenance)
    print(hashlib.sha256(args.out.read_bytes()).hexdigest())
