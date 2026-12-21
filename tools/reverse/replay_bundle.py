#!/usr/bin/env python3
"""Check bundle integrity, re-extract the graph and rerun the Lean checker."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

from certify import raw_target
from lf_frontend import parse
from relico_lf import decode_graph, violating_path

ROOT = Path(__file__).resolve().parents[2]


def replay(bundle):
    manifest = json.loads((bundle / "manifest.json").read_text())
    required = {"program.json", "source-map.json", "config.json", "query.json",
                "model.rebeca", "model.property", "raw-target.json",
                "bisim-certificate.json", "rmc-complete/statespace.xml",
                "rmc-complete/complete.property", "rmc-complete/result.xml", "source.lf",
                "reference.json", "report.json", "rmc/result.xml", "rmc/statespace.xml"}
    report = json.loads((bundle / "report.json").read_text())
    verdict = ET.parse(bundle / "rmc/result.xml").findtext("./checked-property/result")
    if verdict not in ("satisfied", "assertion failed"):
        raise ValueError("invalid query verdict")
    if verdict == "assertion failed":
        required.add("witness.json")
    if manifest["schema"] != 2 or set(manifest["files"]) != required:
        raise ValueError("unexpected manifest schema or file set")
    for name in required:
        if hashlib.sha256((bundle / name).read_bytes()).hexdigest() != manifest["files"][name]:
            raise ValueError(f"hash mismatch: {name}")
    program = json.loads((bundle / "program.json").read_text())
    parsed, meta = parse((bundle / "source.lf").read_text(),
                         manifest["sourceLabel"], manifest["tickNs"])
    if parsed != program or meta != json.loads((bundle / "source-map.json").read_text()):
        raise ValueError("source reparse differs from bundle")
    config = json.loads((bundle / "config.json").read_text())
    query = json.loads((bundle / "query.json").read_text())
    if ET.parse(bundle / "rmc-complete/result.xml").findtext("./checked-property/result") != "satisfied":
        raise ValueError("complete graph run did not succeed")
    raw = raw_target(bundle / "rmc-complete/statespace.xml", program, config)
    if raw != json.loads((bundle / "raw-target.json").read_text()):
        raise ValueError("re-extracted graph differs")
    if (report["status"] != "checked" or report["verdict"] != verdict or
            report["query"] != query or report["bounds"] != config or
            report["sourceSha256"] != manifest["files"]["source.lf"] or
            report["certifiedTargetSafety"] != (verdict == "satisfied")):
        raise ValueError("report disagrees with bundle")
    if verdict == "assertion failed":
        witness = json.loads((bundle / "witness.json").read_text())
        expected = violating_path(raw, program, query, meta)
        if witness != expected or report["evidence"] != witness:
            raise ValueError("witness differs from reachable graph path")
    else:
        reference = json.loads((bundle / "reference.json").read_text())
        evidence = decode_graph(bundle / "rmc/statespace.xml", reference, program, meta, query, verdict)
        if report["evidence"] != evidence:
            raise ValueError("report evidence differs from query graph")
    reference = json.loads((bundle / "reference.json").read_text())
    count = sum(s["fired"].count(query["reaction"]) for s in reference["snapshots"])
    if report["referenceQueryFirings"] != count or report["referenceQueryVacuous"] != (count == 0):
        raise ValueError("report firing count differs")
    subprocess.run(["lake", "build", "relico-lf-check-bisim"], cwd=ROOT, check=True)
    checked = subprocess.run([str(ROOT / ".lake/build/bin/relico-lf-check-bisim"),
                    *[str(bundle / name) for name in
                      ("program.json", "config.json", "query.json", "model.rebeca",
                       "model.property", "raw-target.json", "bisim-certificate.json")]],
                   cwd=ROOT, check=True, capture_output=True, text=True)
    expected = "query-safe: " + ("true" if verdict == "satisfied" else "false")
    if expected not in checked.stdout.splitlines():
        raise ValueError("Lean safety result disagrees with query verdict")
    print(checked.stdout, end="")
    print("Bundle integrity and graph correspondence checked. RMC provenance remains trusted.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    replay(parser.parse_args().bundle.resolve())
