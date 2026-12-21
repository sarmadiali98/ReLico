#!/usr/bin/env python3
"""Screen candidate manual Rebeca models. Properties are unaligned and unpaired."""
import argparse
import csv
import json
import os
import shutil
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from relico_lf import prepare_rmc
from study import digest, measured, write


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bench-root", type=Path, required=True)
    ap.add_argument("--rmc-jar", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)
    bench = args.bench_root.resolve()
    jar = args.rmc_jar.resolve()
    if digest(jar) != "a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5":
        raise SystemExit("RMC hash mismatch")
    java = prepare_rmc(out, jar, 120, os.environ.copy())
    inventory = list(csv.DictReader((ROOT / "docs/lf-verification/features.csv").open()))
    rows, executed = [], set()
    for item in inventory:
        prop = item["manual_property"]
        row = {"source": item["source"], "property": prop, "alignment": "unreviewed"}
        if not prop or item["manual_property_status"] == "empty":
            row["status"] = "missing-or-empty"
        elif prop in executed:
            row["status"] = "shared-candidate"
        else:
            executed.add(prop)
            p = bench / prop
            model = p.with_suffix(".rebeca")
            case = out / p.stem
            case.mkdir()
            row.update(modelSha256=digest(model), propertySha256=digest(p))
            gen = measured([*java, "-s", model, "-p", p, "-o", case, "-v", "2.3",
                            "-e", "TIMED_REBECA", "--tts", "-x", case / "statespace.xml"],
                           case, case / "generation.log", 120)
            row["generation"] = gen
            cpp = sorted(case.glob("*.cpp"))
            if gen["status"] != "completed" or not cpp:
                row["status"] = "generation-error"
            else:
                build = measured(["c++", *cpp, "-w", "-o", case / "checker"], case,
                                 case / "compile.log", 120)
                row["compilation"] = build
                if build["status"] != "completed":
                    row["status"] = "compile-error"
                else:
                    check = measured([case / "checker", "-o", case / "result.xml"], case,
                                     case / "verify.log", 120)
                    row["verification"] = check
                    try:
                        row["verdict"] = ET.parse(case / "result.xml").findtext("./checked-property/result")
                    except (OSError, ET.ParseError):
                        row["verdict"] = None
                    row["status"] = "checked" if row["verdict"] else check["status"]
            # Logs and hashes suffice for the unpaired screening record.
            for f in case.iterdir():
                if f.is_file() and f.suffix != ".log":
                    f.unlink()
        rows.append(row)
    write(out / "summary.json", rows)


if __name__ == "__main__":
    main()
