"""Build a candidate weak bisimulation from a complete RMC graph.

The candidate is checked independently by Lean. RMC XML and the source
 explorer output are retained alongside the certificate.
"""
from collections import Counter, defaultdict, deque
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET


def priority_tables(model):
    """Read priorities from the restricted generated model syntax."""
    actors = {f"a{i}": int(priority) for priority, i in re.findall(
        r"@priority\((\d+)\) R\d+ a(\d+)\(", model)}
    keeper = re.findall(r"@priority\((\d+)\) HorizonKeeper keeper\(", model)
    if len(keeper) != 1:
        raise ValueError("missing keeper priority")
    actors["keeper"] = int(keeper[0])
    servers = {}
    for name, body in re.findall(r"reactiveclass (R\d+|HorizonKeeper)\([^\n]*\) \{(.*?)(?=\nreactiveclass |\nmain |\Z)",
                                 model, re.DOTALL):
        owner = "keeper" if name == "HorizonKeeper" else "a" + name[1:]
        servers[owner] = {method.lower(): int(priority) for priority, method in
                          re.findall(r"@priority\((\d+)\) msgsrv (\w+)\(", body)}
    if set(actors) != set(servers):
        raise ValueError("incomplete generated priority tables")
    return actors, servers


def raw_target(path, program, config, model=None):
    root = ET.parse(path).getroot()
    nodes = root.findall("state")
    if not nodes:
        raise ValueError("empty RMC state space")
    if nodes[0].attrib["id"] != "1_0":
        raise ValueError("unexpected RMC initial state identifier")
    ids = {n.attrib["id"]: i for i, n in enumerate(nodes)}
    if len(ids) != len(nodes):
        raise ValueError("duplicate RMC state identifier")
    variables = []
    clocks = []
    queues = []
    expected_actors = {f"a{owner}" for owner in program.get("owners", [])} | {"keeper"}
    priorities = priority_tables(model) if model is not None else None
    for node in nodes:
        owners = {}
        now = set()
        queue = {}
        for actor in node.findall("rebec"):
            clock = actor.findtext("now")
            if clock is None:
                raise ValueError("missing RMC actor clock")
            now.add(int(clock))
            fields = {v.attrib["name"].split(".", 1)[-1]: (v.text or "").strip()
                      for v in actor.findall("./statevariables/variable")}
            if actor.attrib["name"] != "keeper" and "fault" not in fields:
                raise ValueError("missing RMC fault field")
            if fields.get("fault", "0") != "0":
                raise ValueError("RMC reached a backend fault")
            owners[actor.attrib["name"]] = fields
            queue[actor.attrib["name"]] = [
                ((m.text or "").strip(), m.attrib) for m in actor.findall("./queue/message")]
        if "owners" in program and set(owners) != expected_actors:
            raise ValueError("unexpected or missing RMC actors")
        if len(now) != 1:
            raise ValueError("inconsistent RMC actor clocks")
        clocks.append(now.pop())
        variables.append(owners)
        queues.append(queue)
    if priorities:
        actors, servers = priorities
        if clocks[0] != 0:
            raise ValueError("RMC clock does not start at zero")
        for clock, queue in zip(clocks, queues):
            for owner, messages in queue.items():
                for text, attrs in messages:
                    match = re.fullmatch(r"(\w+)\(([^()]*)\)", text)
                    if not match or match[1] not in servers[owner]:
                        raise ValueError("unknown queued message")
                    if attrs.get("sender") not in actors or attrs.get("deadline") != "infinity":
                        raise ValueError("invalid queued message sender or deadline")
                    arrival = int(attrs["arrival"])
                    if arrival < clock:
                        raise ValueError("queued message arrived before actor clock")
                    args = [v.strip() for v in match[2].split(",")] if match[2] else []
                    method = match[1]
                    arity = 0 if method == "spin" else 3 if re.fullmatch(r"(?:in|act)\d+", method) else 2
                    if len(args) != arity or any(not re.fullmatch(r"-?\d+|true|false", v) for v in args):
                        raise ValueError("invalid queued message arguments")
                    if arity:
                        t, micro = map(int, args[-2:])
                        if not (t >= 0 and 0 <= micro < config["radix"] and
                                t * config["radix"] + micro == arrival):
                            raise ValueError("queued tag disagrees with arrival")
    edges = []
    for edge in root.findall("transition"):
        src = ids[edge.attrib["source"]]
        dst = ids[edge.attrib["destination"]]
        time_edge = edge.find("time")
        delta = clocks[dst] - clocks[src]
        if edge.attrib.get("shift", "0") != "0":
            raise ValueError("unsupported RMC time shift")
        if "executionTime" in edge.attrib and int(edge.attrib["executionTime"]) != clocks[src]:
            raise ValueError("RMC execution time disagrees with actor clock")
        if time_edge is not None:
            if delta <= 0 or delta != int(time_edge.attrib["value"]):
                raise ValueError("RMC time edge disagrees with actor clocks")
            if priorities:
                arrivals = [int(attrs["arrival"]) for messages in queues[src].values()
                            for _, attrs in messages]
                if not arrivals or min(arrivals) != clocks[dst] or min(arrivals) <= clocks[src]:
                    raise ValueError("RMC time advance is not the earliest pending arrival")
        elif delta != 0:
            raise ValueError("RMC message edge changes actor clocks")
        msg = edge.find("messageserver")
        title = msg.attrib.get("title", "") if msg is not None else ""
        if priorities:
            def mailbox(queue):
                return Counter((actor, text, tuple(sorted(attrs.items())))
                               for actor, messages in queue.items() for text, attrs in messages)
            before, after = mailbox(queues[src]), mailbox(queues[dst])
            if time_edge is not None:
                if msg is not None or before != after:
                    raise ValueError("time advance changes message queues")
            elif msg is not None:
                owner = msg.attrib.get("owner")
                candidates = [key for key in before if key[0] == owner and
                              key[1].split("(", 1)[0] == title.lower() and
                              dict(key[2]).get("sender") == msg.attrib.get("sender") and
                              int(dict(key[2])["arrival"]) == clocks[src]]
                if not any(not ((before - Counter([key])) - after) and
                           all(dict(k[2]).get("sender") == owner
                               for k in after - (before - Counter([key])))
                           for key in candidates):
                    raise ValueError("dispatch loses queued messages or forges sender")
            else:
                raise ValueError("transition has neither time nor message")
        if msg is not None:
            owner = msg.attrib.get("owner")
            if owner not in queues[src]:
                raise ValueError("unknown message owner")
            eligible = [(text, attrs) for text, attrs in queues[src][owner]
                        if text.split("(", 1)[0] == title.lower()
                        and attrs.get("sender") == msg.attrib.get("sender")
                        and int(attrs.get("arrival", "-1")) == clocks[src]]
            if not eligible:
                raise ValueError("dispatched message absent from eligible source queue")
            if priorities:
                actors, servers = priorities
                ready = {a: [(text.split("(", 1)[0], attrs) for text, attrs in messages
                             if int(attrs["arrival"]) <= clocks[src]]
                         for a, messages in queues[src].items()}
                if any(actors[a] < actors[owner] for a, messages in ready.items() if messages):
                    raise ValueError("dispatch violates rebec priority")
                chosen = servers[owner][title.lower()]
                if any(servers[owner][method] < chosen for method, _ in ready[owner]):
                    raise ValueError("dispatch violates message-server priority")
        commit = None
        match = re.fullmatch(r"REACT(\d+)", title)
        if match:
            rid = int(match[1])
            owner = program["reactions"][rid]["owner"]
            if msg.attrib.get("owner") != f"a{owner}":
                raise ValueError("reaction dispatch owner mismatch")
            fields = variables[dst][f"a{owner}"]
            if int(fields["lastR"]) != rid:
                raise ValueError("reaction commit marker mismatch")
            time, micro = int(fields["lastT"]), int(fields["lastM"])
            if not (0 <= micro < config["radix"] and 0 <= time <= config["horizon"]):
                raise ValueError("reaction tag outside configured bounds")
            if time * config["radix"] + micro != clocks[dst]:
                raise ValueError("reaction tag disagrees with RMC clock")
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
            commit = {"tag": {"time": time, "micro": micro},
                      "reaction": rid, "states": values}
        elif title and not re.fullmatch(r"BOOT|IN\d+|ACT\d+|SPIN", title):
            raise ValueError(f"unknown RMC message server {title!r}")
        elif not title and edge.find("time") is None:
            raise ValueError("unknown RMC transition")
        if title == "SPIN":
            boundary = (config["horizon"] + 1) * config["radix"]
            if (msg.attrib.get("owner") != "keeper" or src != dst or clocks[src] != boundary
                    or "keeper" not in queues[src]):
                raise ValueError("invalid keeper boundary or owner")
            pending = queues[src]
            if any(messages for actor, messages in pending.items() if actor != "keeper"):
                raise ValueError("pending actor work at keeper boundary")
            keeper = pending["keeper"]
            if (len(keeper) != 1 or keeper[0][0] != "spin()" or
                    int(keeper[0][1].get("arrival", "-1")) != boundary):
                raise ValueError("invalid keeper queue")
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
