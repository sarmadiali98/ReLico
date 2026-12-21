"""Build a candidate weak bisimulation from a complete RMC graph.

The candidate is checked independently by Lean. RMC XML and the source
 explorer output are retained alongside the certificate.
"""
from collections import defaultdict, deque
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET


def raw_target(path, program):
    root = ET.parse(path).getroot()
    nodes = root.findall("state")
    if not nodes:
        raise ValueError("empty RMC state space")
    ids = {n.attrib["id"]: i for i, n in enumerate(nodes)}
    variables = []
    for node in nodes:
        owners = {}
        for actor in node.findall("rebec"):
            fields = {v.attrib["name"].split(".", 1)[-1]: (v.text or "").strip()
                      for v in actor.findall("./statevariables/variable")}
            if fields.get("fault", "0") != "0":
                raise ValueError("RMC reached a backend fault")
            owners[actor.attrib["name"]] = fields
        variables.append(owners)
    edges = []
    for edge in root.findall("transition"):
        src = ids[edge.attrib["source"]]
        dst = ids[edge.attrib["destination"]]
        msg = edge.find("messageserver")
        title = msg.attrib.get("title", "") if msg is not None else ""
        commit = None
        match = re.fullmatch(r"REACT(\d+)", title)
        if match:
            rid = int(match[1])
            owner = program["reactions"][rid]["owner"]
            fields = variables[dst][f"a{owner}"]
            if int(fields["lastR"]) != rid:
                raise ValueError("reaction commit marker mismatch")
            values = []
            for state in program["states"]:
                if state["owner"] != owner:
                    continue
                value = fields[f's{state["id"]}'].lower()
                if "int" in state["initial"]:
                    v = {"int": {"n": int(value)}}
                elif value in ("0", "false", "1", "true"):
                    v = {"bool": {"b": value in ("1", "true")}}
                else:
                    raise ValueError(f"unknown boolean representation {value}")
                values.append([state["id"], v])
            commit = {"tag": {"time": int(fields["lastT"]), "micro": int(fields["lastM"])},
                      "reaction": rid, "states": values}
        elif title and not re.fullmatch(r"BOOT|IN\d+|ACT\d+|SPIN", title):
            raise ValueError(f"unknown RMC message server {title!r}")
        elif not title and edge.find("time") is None:
            raise ValueError("unknown RMC transition")
        edges.append({"src": src, "dst": dst, "spin": title == "SPIN", "commit": commit})
    return edges


def weak_edges(edges, size):
    outgoing = defaultdict(list)
    for e in edges:
        label = json.dumps(e["label"], sort_keys=True) if e["label"] is not None else None
        outgoing[e["src"]].append((label, e["dst"]))
    tau = []
    for start in range(size):
        seen = {start}
        todo = [start]
        while todo:
            for label, dest in outgoing[todo.pop()]:
                if label is None and dest not in seen:
                    seen.add(dest)
                    todo.append(dest)
        tau.append(seen)
    weak = {}
    for start in range(size):
        weak[start, None] = tau[start]
        for middle in tau[start]:
            for label, dest in outgoing[middle]:
                if label is not None:
                    weak.setdefault((start, label), set()).update(tau[dest])
    return outgoing, weak


def candidate(source, ns, target, nt):
    so, sw = weak_edges(source, ns)
    to, tw = weak_edges(target, nt)
    rel = {(s, t) for s in range(ns) for t in range(nt)}
    while True:
        new = {(s, t) for s, t in rel
               if all(any((s2, t2) in rel for t2 in tw.get((t, label), ()))
                      for label, s2 in so[s])
               and all(any((s2, t2) in rel for s2 in sw.get((s, label), ()))
                       for label, t2 in to[t])}
        if new == rel:
            break
        rel = new
    if (0, 0) not in rel:
        raise ValueError("initial source and RMC states are not weakly bisimilar")
    return sorted(rel)


def tau_ranks(edges, size):
    """Produce a candidate decreasing rank for every internal edge."""
    outgoing = [set() for _ in range(size)]
    incoming = [set() for _ in range(size)]
    for e in edges:
        if e["label"] is None:
            a, b = e["src"], e["dst"]
            outgoing[a].add(b)
            incoming[b].add(a)
    remaining = [len(s) for s in outgoing]
    todo = deque(i for i, n in enumerate(remaining) if n == 0)
    ranks = [0] * size
    processed = 0
    while todo:
        b = todo.popleft()
        processed += 1
        for a in incoming[b]:
            ranks[a] = max(ranks[a], ranks[b] + 1)
            remaining[a] -= 1
            if remaining[a] == 0:
                todo.append(a)
    if processed != size:
        raise ValueError("internal cycle in normalized transition system")
    return ranks


def write_certificate(source_path, target_path, output):
    source = json.loads(Path(source_path).read_text())
    target = json.loads(Path(target_path).read_text())
    ns = 1 + max((max(e["src"], e["dst"]) for e in source), default=0)
    nt = 1 + max((max(e["src"], e["dst"]) for e in target), default=0)
    relation = candidate(source, ns, target, nt)
    cert = {"source": source, "target": target, "relation": relation,
            "fuel": max(ns, nt), "sourceRanks": tau_ranks(source, ns),
            "targetRanks": tau_ranks(target, nt)}
    Path(output).write_text(json.dumps(cert, indent=2) + "\n")
