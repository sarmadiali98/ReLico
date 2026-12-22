#!/usr/bin/env python3
"""Check bundle integrity, re-extract the graph and rerun the Lean checker."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import xml.etree.ElementTree as ET

from certify import raw_target
from lf_frontend import parse
from relico_lf import decode_graph, violating_path, query_graph_summary

ROOT = Path(__file__).resolve().parents[2]


def compare_regenerated(directory, bundle):
    for name in ("reference.json", "model.rebeca", "model.property"):
        regenerated = directory / name
        if name.endswith(".json"):
            same = json.loads(regenerated.read_text()) == json.loads((bundle / name).read_text())
        else:
            same = regenerated.read_bytes() == (bundle / name).read_bytes()
        if not same:
            raise ValueError(f"regenerated {name} differs")


def xml_signature(element):
    return (element.tag, tuple(sorted(element.attrib.items())), (element.text or "").strip(),
            tuple(xml_signature(child) for child in element))


def validate_rmc_evidence(bundle, verdict):
    complete = bundle / "rmc-complete"
    if (complete / "complete.property").read_text() != "property { Assertion { Complete: true; } }\n":
        raise ValueError("invalid complete property")
    for folder, expected, message in ((complete, "satisfied", None),
                                      (bundle / "rmc", verdict, "Safety" if verdict == "assertion failed" else None)):
        root = ET.parse(folder / "result.xml").getroot()
        checks = root.findall("checked-property")
        if (root.tag != "model-checking-report" or len(checks) != 1 or
                checks[0].findtext("name") != "Deadlock-Freedom and No Deadline Missed" or
                checks[0].findtext("result") != expected or checks[0].findtext("message") != message):
            raise ValueError("invalid RMC result identity or verdict")
    full = ET.parse(complete / "statespace.xml").getroot()
    query = ET.parse(bundle / "rmc/statespace.xml").getroot()
    if full.tag != "transitionsystem" or query.tag != "transitionsystem":
        raise ValueError("invalid RMC graph")
    states = {s.attrib["id"]: xml_signature(s) for s in full.findall("state")}
    subset = query.findall("state")
    if not subset or subset[0].attrib.get("id") != "1_0" or any(
            states.get(s.attrib["id"]) != xml_signature(s) for s in subset):
        raise ValueError("query states differ from complete graph")
    edges = {xml_signature(e) for e in full.findall("transition")}
    if any(xml_signature(e) not in edges for e in query.findall("transition")):
        raise ValueError("query transitions differ from complete graph")
    ids = {s.attrib["id"] for s in subset}
    if len(ids) != len(subset):
        raise ValueError("duplicate query state")
    reachable = {"1_0"}
    transitions = query.findall("transition")
    for edge in transitions:
        if edge.attrib["source"] not in ids or edge.attrib["destination"] not in ids:
            raise ValueError("dangling query transition")
    while True:
        expanded = reachable | {e.attrib["destination"] for e in transitions
                                if e.attrib["source"] in reachable}
        if expanded == reachable:
            break
        reachable = expanded
    if reachable != ids:
        raise ValueError("unreachable query states")
    owner = json.loads((bundle / "program.json").read_text())["reactions"][
        json.loads((bundle / "query.json").read_text())["reaction"]]["owner"]
    bad_ids = {s.attrib["id"] for s in full.findall("state")
               if any(v.attrib.get("name") == f"R{owner}.bad" and (v.text or "").strip() == "1"
                      for v in s.findall("./rebec/statevariables/variable"))}
    if verdict == "satisfied" and bad_ids:
        raise ValueError("satisfied result contradicts complete graph")
    if verdict == "assertion failed" and not any(
            e.attrib["source"] in reachable and e.attrib["destination"] in bad_ids
            for e in full.findall("transition")) and not (reachable & bad_ids):
        # RMC can stop before exporting the violating successor.
        raise ValueError("query prefix does not reach a Safety violation")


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
    validate_rmc_evidence(bundle, verdict)
    program = json.loads((bundle / "program.json").read_text())
    parsed, meta = parse((bundle / "source.lf").read_text(),
                         manifest["sourceLabel"], manifest["tickNs"])
    if parsed != program or meta != json.loads((bundle / "source-map.json").read_text()):
        raise ValueError("source reparse differs from bundle")
    config = json.loads((bundle / "config.json").read_text())
    query = json.loads((bundle / "query.json").read_text())
    # Recompute the reference with the same Lean interpreter used by the
    # translator. Hashes alone cannot establish the contents of a trace.
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["lake", "env", "lean", "--run", "tools/reverse/Main.lean",
                        str(bundle / "program.json"), str(bundle / "config.json"),
                        str(bundle / "query.json"), tmp], cwd=ROOT, check=True)
        compare_regenerated(Path(tmp), bundle)
    if ET.parse(bundle / "rmc-complete/result.xml").findtext("./checked-property/result") != "satisfied":
        raise ValueError("complete graph run did not succeed")
    raw = raw_target(bundle / "rmc-complete/statespace.xml", program, config,
                     (bundle / "model.rebeca").read_text())
    if raw != json.loads((bundle / "raw-target.json").read_text()):
        raise ValueError("re-extracted graph differs")
    if (report["status"] != "checked" or report["verdict"] != verdict or
            report["query"] != query or report["bounds"] != config or
            report["sourceSha256"] != manifest["files"]["source.lf"] or
            report["certifiedTargetSafety"] != (verdict == "satisfied")):
        raise ValueError("report disagrees with bundle")
    for key, value in query_graph_summary(raw, query).items():
        if report.get(key) != value:
            raise ValueError(f"report graph query metadata differs: {key}")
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
