#!/usr/bin/env python3
"""Translate a restricted LF program and optionally check a snapshot invariant with RMC."""
import argparse
from collections import defaultdict, deque
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from lf_frontend import ParseError, parse
from certify import raw_target, write_certificate

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_RMC = Path(os.environ.get("RELICO_M4_RMC",
                                  str(Path.home() / ".cache/relico/rmc/2.14/rmc-2.14.jar")))
BIN = ROOT / ".lake/build/bin"


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_manifest(out, source, jar, tick_ns, verdict):
    files = ["program.json", "source-map.json", "config.json", "query.json",
             "model.rebeca", "model.property", "raw-target.json",
             "bisim-certificate.json", "rmc-complete/statespace.xml",
             "rmc-complete/complete.property", "rmc-complete/result.xml", "source.lf",
             "reference.json", "report.json", "rmc/result.xml", "rmc/statespace.xml"]
    if verdict == "assertion failed":
        files.append("witness.json")
    shutil.copyfile(source, out / "source.lf")
    write_json(out / "manifest.json", {
        "schema": 2, "tickNs": tick_ns, "sourceLabel": str(source),
        "files": {f: file_hash(out / f) for f in files},
        "rmcJarSha256": file_hash(jar),
        "patchSha256": file_hash(ROOT / "tools/reverse/RmcTimedListenerPatch.java"),
        "trust": "Hashes detect changes relative to this manifest; they do not authenticate RMC execution."
    })


def run_logged(cmd, cwd, log, timeout, env):
    with log.open("w") as stream:
        p = subprocess.run([str(x) for x in cmd], cwd=cwd, stdout=stream,
                           stderr=subprocess.STDOUT, timeout=timeout, env=env)
    if p.returncode:
        raise RuntimeError(f"{cmd[0]} exited {p.returncode}; see {log}")


def prepare_rmc(out, jar, timeout, env):
    """Shadow the broken timed listener and check the generated arrival times."""
    work = out / "rmc-tooling"
    classes = work / "classes"
    classes.mkdir(parents=True)
    run_logged(["javac", "-cp", jar, "-d", classes,
                ROOT / "tools/reverse/RmcTimedListenerPatch.java"],
               work, work / "javac.log", timeout, env)
    cp = str(classes) + os.pathsep + str(jar)
    run_logged(["java", "-cp", cp, "RmcTimedListenerPatch", classes],
               work, work / "patch.log", timeout, env)
    probe = work / "probe.rebeca"
    probe.write_text("""reactiveclass A(3) {
 statevars { int x; }
 A() { x=0; self.foo() after(5); self.bar() after(1); }
 @priority(1) msgsrv foo() { x=1; }
 @priority(2) msgsrv bar() { x=2; }
}
main { @priority(1) A a():(); }
""")
    generated = work / "probe"
    generated.mkdir()
    java = ["java", "-cp", cp, "org.rebecalang.rmc.RMC"]
    run_logged([*java, "-s", probe, "-o", generated, "-v", "2.3",
                "-e", "TIMED_REBECA", "--tts"], work, work / "probe.log", timeout, env)
    cpp = (generated / "AActor.cpp").read_text()
    if not all(re.search(r"_timed_msg_" + method + r"\(myID,\s*" + str(delay) +
                         r"\s*\+\s*_ref_now", cpp)
               for method, delay in (("foo", 5), ("bar", 1))):
        raise RuntimeError("RMC timed suffix compatibility probe failed")
    return java


def certify_translation(out, java, program, timeout, env):
    """Check the complete actor graph, independently of the query verdict."""
    full = out / "rmc-complete"
    full.mkdir()
    prop = full / "complete.property"
    prop.write_text("property { Assertion { Complete: true; } }\n")
    run_logged([*java, "-s", out/"model.rebeca", "-p", prop, "-o", full,
                "-v", "2.3", "-e", "TIMED_REBECA", "--tts",
                "-x", full/"statespace.xml"], full, full/"generation.log", timeout, env)
    cpp = sorted(full.glob("*.cpp"))
    if not cpp:
        raise RuntimeError("RMC generated no complete-graph C++")
    run_logged(["c++", *cpp, "-w", "-o", full/"checker"], full, full/"compile.log", timeout, env)
    run_logged([full/"checker", "-o", full/"result.xml"], full, full/"verify.log", timeout, env)
    verdict = ET.parse(full/"result.xml").findtext("./checked-property/result")
    if verdict != "satisfied":
        raise RuntimeError(f"complete RMC graph has verdict {verdict!r}")
    config = json.loads((out / "config.json").read_text())
    write_json(out/"raw-target.json", raw_target(full/"statespace.xml", program, config,
                                                (out/"model.rebeca").read_text()))
    run_logged([BIN / "relico-lf-explore",
                out/"program.json", out/"config.json", out/"source-graph.json"],
               ROOT, out/"source-explore.log", timeout, env)
    run_logged([BIN / "relico-lf-explore-target",
                out/"program.json", out/"raw-target.json", out/"target-graph.json"],
               ROOT, out/"target-explore.log", timeout, env)
    write_certificate(out/"source-graph.json", out/"target-graph.json", out/"bisim-certificate.json")
    log = out/"bisim-check.log"
    run_logged([BIN / "relico-lf-check-bisim",
                out/"program.json", out/"config.json", out/"query.json",
                out/"model.rebeca", out/"model.property", out/"raw-target.json",
                out/"bisim-certificate.json"], ROOT, log, timeout, env)
    match = re.search(r"^query-safe: (true|false)$", log.read_text(), re.MULTILINE)
    if not match:
        raise RuntimeError("Lean did not return a query safety result")
    return match[1] == "true"


def state_vars(node):
    return {v.attrib["name"].split(".", 1)[-1]: (v.text or "").strip()
            for v in node.findall("./rebec/statevariables/variable")}


def owner_vars(node):
    return {r.attrib["name"]: {v.attrib["name"].split(".", 1)[-1]: (v.text or "").strip()
            for v in r.findall("./statevariables/variable")} for r in node.findall("rebec")}


def value_text(value):
    if "int" in value:
        return str(value["int"]["n"])
    return str(value["bool"]["b"]).lower()


def decode_graph(path, reference, program, meta, query, verdict):
    """Check completed RMC paths and reconstruct an assertion witness."""
    root = ET.parse(path).getroot()
    states = {s.attrib["id"]: s for s in root.findall("state")}
    edges = defaultdict(list)
    for edge in root.findall("transition"):
        msg = edge.find("messageserver")
        title = msg.attrib.get("title", "") if msg is not None else ""
        edges[edge.attrib["source"]].append((edge.attrib["destination"], title))
    expected = {(s["tag"]["time"], s["tag"]["micro"], r)
                for s in reference["snapshots"] for r in s["fired"]}
    if not states:
        raise RuntimeError("RMC exported no states")
    first = next(iter(states))

    def event(dest, title):
        match = re.fullmatch(r"REACT(\d+)", title)
        if not match:
            return None
        rid = int(match[1])
        owner = program["reactions"][rid]["owner"]
        v = owner_vars(states[dest])[f"a{owner}"]
        return int(v["lastT"]), int(v["lastM"]), rid

    if verdict == "satisfied":
        todo = deque([(first, frozenset())]); visited = set(); terminals = 0
        while todo:
            sid, seen = todo.popleft()
            if (sid, seen) in visited:
                continue
            visited.add((sid, seen))
            if len(visited) > 100000:
                raise RuntimeError("graph comparison limit exceeded")
            outgoing = edges[sid]
            if outgoing and all(title == "SPIN" for _, title in outgoing):
                terminals += 1
                if seen != expected:
                    raise RuntimeError(f"trace mismatch: missing {expected-seen}, extra {seen-expected}")
                actual = owner_vars(states[sid])
                for ident, value in reference["snapshots"][-1]["states"]:
                    owner = next(s["owner"] for s in program["states"] if s["id"] == ident)
                    got = actual[f"a{owner}"][f"s{ident}"]
                    if got != value_text(value):
                        raise RuntimeError(f"final state mismatch for state {ident}: {got}")
                continue
            for dest, title in outgoing:
                if dest not in states:
                    raise RuntimeError(f"missing graph state {dest}")
                ev = event(dest, title)
                if ev and (ev in seen or ev not in expected):
                    raise RuntimeError(f"unexpected reaction {ev}")
                todo.append((dest, seen | {ev} if ev else seen))
        if not terminals:
            raise RuntimeError("no completed horizon path found")
        return {"traceComparison": "matched", "completedPaths": terminals,
                "referenceFirings": len(expected)}

    if verdict == "assertion failed":
        # The query trace may end with a queued message rather than its
        # execution. Obtain an actual path from the complete graph below.
        return {"traceComparison": "pending complete-graph witness"}
    raise RuntimeError(f"RMC returned {verdict!r}, which is not a safety verdict")


def violating_path(raw, program, query, meta):
    """Find a reachable failing commit and the edge that publishes its tag.

    This follows the buffering rules of TargetExplorer.targetNextCore. RMC
    provenance remains a separate trust boundary.
    """
    outgoing = defaultdict(list)
    for index, edge in enumerate(raw):
        outgoing[edge["src"]].append((index, edge))
    # State includes the buffered edge indices because a raw node alone does
    # not determine which observations have yet to be published.
    initial = (0, None, ())
    todo = deque([initial])
    previous = {initial: None}
    while todo:
        current = todo.popleft()
        node, tag, buffered = current
        for index, edge in outgoing[node]:
            commit = edge.get("commit")
            new_tag = ((commit["tag"]["time"], commit["tag"]["micro"])
                       if commit else None)
            publish = edge.get("spin", False) or (new_tag is not None and
                                                tag is not None and new_tag != tag)
            if publish:
                for ci in buffered:
                    c = raw[ci]["commit"]
                    if c["reaction"] != query["reaction"]:
                        continue
                    values = dict(c["states"])
                    if query["state"] not in values:
                        raise RuntimeError("queried state missing from raw commit")
                    actual = values[query["state"]]
                    if actual == query["expected"]:
                        continue
                    indices = [index]
                    at = current
                    while previous[at] is not None:
                        parent, ix = previous[at]
                        indices.append(ix)
                        at = parent
                    indices.reverse()
                    firings = []
                    for ix in indices:
                        fired = raw[ix].get("commit")
                        if fired:
                            reaction = meta["reactions"][str(fired["reaction"])]
                            firings.append({**fired["tag"], "reaction": reaction["name"],
                                            "sourceLine": reaction["line"]})
                    return {"traceComparison": "complete raw graph path to publication",
                            "edges": indices, "publicationEdge": index,
                            "publishedTag": {"time": tag[0], "micro": tag[1]},
                            "firings": firings, "state": meta["states"][str(query["state"])],
                            "actual": actual, "expected": query["expected"]}
            if edge.get("spin", False):
                continue
            next_tag, next_buffer = tag, buffered
            if commit:
                if tag is not None and new_tag != tag and new_tag <= tag:
                    continue  # TargetExplorer would enter fault.
                if new_tag != tag:
                    next_tag, next_buffer = new_tag, ()
                if any(raw[i]["commit"]["reaction"] == commit["reaction"] for i in next_buffer):
                    continue  # Duplicate commit at one tag is a fault.
                next_buffer = (*next_buffer, index)
            dest = (edge["dst"], next_tag, next_buffer)
            if dest not in previous:
                previous[dest] = (current, index)
                todo.append(dest)
    raise RuntimeError("no reachable published violating commit")


def query_graph_summary(raw, query):
    """Count reachable raw firing edges, including alternative schedules."""
    outgoing = defaultdict(list)
    for edge in raw:
        outgoing[edge["src"]].append(edge)
    seen, todo, count = {0}, deque([0]), 0
    while todo:
        node = todo.popleft()
        for edge in outgoing[node]:
            commit = edge.get("commit")
            if commit and commit["reaction"] == query["reaction"]:
                count += 1
            dst = edge["dst"]
            if dst not in seen:
                seen.add(dst)
                todo.append(dst)
    return {"graphQueryReachable": count > 0, "graphQueryVacuous": count == 0,
            "graphQueryFiringEdges": count,
            "graphQueryScope": "reachable raw graph edges within configured bounds"}



def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source", type=Path)
    ap.add_argument("--out", required=True, type=Path, help="new or empty directory")
    ap.add_argument("--tick-ns", type=int, default=10**6)
    ap.add_argument("--horizon", type=int, required=True, help="inclusive horizon in ticks")
    ap.add_argument("--radix", type=int, default=8)
    ap.add_argument("--capacity", type=int, default=16)
    ap.add_argument("--on", required=True, help="instance:reaction-index, e.g. s:0")
    ap.add_argument("--state", required=True, help="instance.state, e.g. s.sum")
    ap.add_argument("--equals", required=True)
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--rmc-jar", type=Path, default=DEFAULT_RMC)
    ap.add_argument("--timeout", type=int, default=300)
    args = ap.parse_args()
    out = args.out.resolve()
    if out.exists() and any(out.iterdir()):
        ap.error("output directory must be empty")
    if args.horizon < 0 or args.radix <= 0 or args.capacity <= 0 or args.timeout <= 0:
        ap.error("invalid bounds")
    env = os.environ.copy()
    java17 = Path("/usr/lib/jvm/java-17-openjdk-amd64")
    if java17.is_dir() and "JAVA_HOME" not in env:
        env["JAVA_HOME"] = str(java17)
        env["PATH"] = str(java17 / "bin") + os.pathsep + env["PATH"]
    try:
        started = time.perf_counter()
        timings = {}
        program, meta = parse(args.source.read_text(), str(args.source), args.tick_ns)
        owner, index = args.on.rsplit(":", 1)
        matches = [int(k) for k, r in meta["reactions"].items()
                   if r["instance"] == owner and r["index"] == int(index)]
        states = [int(k) for k, name in meta["states"].items() if name == args.state]
        if len(matches) != 1 or len(states) != 1:
            raise ValueError("unknown reaction or state")
        decl = next(s for s in program["states"] if s["id"] == states[0])
        if "bool" in decl["initial"]:
            if args.equals not in ("true", "false"):
                raise ValueError("boolean query needs true or false")
            expected = {"bool": {"b": args.equals == "true"}}
        else:
            expected = {"int": {"n": int(args.equals)}}
        query = {"reaction": matches[0], "state": states[0], "expected": expected}
        config = {"horizon": args.horizon, "radix": args.radix, "capacity": args.capacity}
        out.mkdir(parents=True, exist_ok=True)
        write_json(out / "program.json", program)
        write_json(out / "source-map.json", meta)
        write_json(out / "config.json", config)
        write_json(out / "query.json", query)
        timings["frontendSeconds"] = time.perf_counter() - started
        phase = time.perf_counter()
        targets = ["Relico.Reverse.Rebeca"]
        if args.verify:
            targets += ["relico-lf-explore", "relico-lf-explore-target", "relico-lf-check-bisim"]
        run_logged(["lake", "build", *targets], ROOT, out/"lean-build.log", args.timeout, env)
        timings["buildSeconds"] = time.perf_counter() - phase
        phase = time.perf_counter()
        run_logged(["lake", "env", "lean", "--run", "tools/reverse/Main.lean",
                    out/"program.json", out/"config.json", out/"query.json", out],
                   ROOT, out/"translation.log", args.timeout, env)
        timings["translationAndReferenceSeconds"] = time.perf_counter() - phase
        report = {"status": "translated", "query": query, "bounds": config,
                  "sourceSha256": hashlib.sha256(args.source.read_bytes()).hexdigest(),
                  "querySemantics": "state immediately after each named reaction",
                  "originalPropertiesTranslated": False,
                  "translationValidation": "not run"}
        reference = json.loads((out/"reference.json").read_text())
        count = sum(s["fired"].count(query["reaction"]) for s in reference["snapshots"])
        report["referenceQueryFirings"] = count
        report["referenceQueryVacuous"] = count == 0
        report["referenceCountScope"] = "one source execution within the horizon"
        if reference["stop"] == "fuelExhausted":
            raise RuntimeError("reference execution exhausted fuel")
        if args.verify:
            phase = time.perf_counter()
            rmc = out / "rmc"; rmc.mkdir()
            jar = args.rmc_jar.resolve()
            java = prepare_rmc(out, jar, args.timeout, env)
            run_logged([*java, "-s", out/"model.rebeca", "-p", out/"model.property",
                        "-o", rmc, "-v", "2.3", "-e", "TIMED_REBECA", "--tts",
                        "-x", rmc/"statespace.xml"], rmc, rmc/"generation.log", args.timeout, env)
            cpp = sorted(rmc.glob("*.cpp"))
            if not cpp:
                raise RuntimeError("RMC generated no C++; inspect generation.log")
            run_logged(["c++", *cpp, "-w", "-o", rmc/"checker"], rmc, rmc/"compile.log", args.timeout, env)
            run_logged([rmc/"checker", "-o", rmc/"result.xml"], rmc, rmc/"verify.log", args.timeout, env)
            verdict = ET.parse(rmc/"result.xml").findtext("./checked-property/result")
            timings["rmcQuerySeconds"] = time.perf_counter() - phase
            report.update(verdict=verdict, evidence=decode_graph(rmc/"statespace.xml", reference,
                                                                program, meta, query, verdict))
            phase = time.perf_counter()
            safe = certify_translation(out, java, program, args.timeout, env)
            timings["certificationSeconds"] = time.perf_counter() - phase
            if safe != (verdict == "satisfied"):
                raise RuntimeError("RMC verdict disagrees with the certified tag observations")
            report.update(query_graph_summary(json.loads((out / "raw-target.json").read_text()), query))
            report["translationValidation"] = "bounded weak bisimulation certified"
            report["certifiedTargetSafety"] = safe
            report["rmcJarSha256"] = hashlib.sha256(jar.read_bytes()).hexdigest()
            if verdict == "assertion failed":
                raw = json.loads((out / "raw-target.json").read_text())
                report["evidence"] = violating_path(raw, program, query, meta)
                write_json(out / "witness.json", report["evidence"])
            report["status"] = "checked"
        report["timings"] = timings
        write_json(out/"report.json", report)
        if args.verify:
            write_manifest(out, args.source, jar, args.tick_ns, verdict)
        print(json.dumps(report, indent=2))
        return 0
    except (ParseError, ValueError, KeyError, OSError, RuntimeError, subprocess.TimeoutExpired, ET.ParseError) as e:
        print(f"error: {e}", file=sys.stderr)
        if out.is_dir():
            write_json(out/"failure.json", {"status": "error", "detail": str(e)})
        return 1


if __name__ == "__main__":
    sys.exit(main())
