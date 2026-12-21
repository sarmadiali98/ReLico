#!/usr/bin/env python3
"""Parse the supported flat LF/C fragment into Relico.Reverse JSON."""
import argparse
import json
from pathlib import Path
import re

TOKEN = re.compile(r'(?P<space>\s+)|(?P<comment>//[^\n]*|/\*.*?\*/)|'
                   r'(?P<code>\{=.*?=\})|(?P<string>"(?:\\.|[^"\\])*")|'
                   r'(?P<word>[A-Za-z_][A-Za-z_0-9]*)|(?P<num>[0-9]+)|'
                   r'(?P<op>->|\+\+|--|==|!=|<=|>=|&&|\|\||\+=|-=|[{}()\[\]:;,.@=+*<>!/-])', re.S)
UNITS = {"ns": 1, "nsec": 1, "nsecs": 1, "us": 1000, "usec": 1000,
         "ms": 10**6, "msec": 10**6, "sec": 10**9, "s": 10**9,
         "minute": 60*10**9, "min": 60*10**9}


class ParseError(ValueError):
    pass


class Tokens:
    def __init__(self, source, label):
        self.source, self.label, self.tokens, self.i = source, label, [], 0
        pos = 0
        while pos < len(source):
            m = TOKEN.match(source, pos)
            if not m:
                raise ParseError(f"{label}:{source.count(chr(10), 0, pos)+1}: unexpected {source[pos:pos+16]!r}")
            if m.lastgroup not in ("space", "comment"):
                self.tokens.append((m.group(), pos))
            pos = m.end()

    def peek(self):
        return self.tokens[self.i][0] if self.i < len(self.tokens) else "<eof>"

    def line(self):
        pos = self.tokens[self.i][1] if self.i < len(self.tokens) else len(self.source)
        return self.source.count("\n", 0, pos) + 1

    def fail(self, msg):
        raise ParseError(f"{self.label}:{self.line()}: {msg}; got {self.peek()!r}")

    def pop(self):
        t = self.peek()
        if t == "<eof>":
            self.fail("unexpected end")
        self.i += 1
        return t

    def accept(self, t):
        if self.peek() == t:
            self.i += 1
            return True
        return False

    def expect(self, t):
        if not self.accept(t):
            self.fail(f"expected {t!r}")

    def name(self):
        if not re.fullmatch(r'[A-Za-z_]\w*', self.peek()):
            self.fail("expected identifier")
        return self.pop()

    def separators(self):
        while self.accept(";"):
            pass


def ty(t):
    x = t.pop()
    if x not in ("int", "bool", "boolean"):
        t.fail("only int and bool are supported")
    return "int" if x == "int" else "bool"


def duration(t, tick):
    if not t.peek().isdigit():
        t.fail("expected nonnegative time literal")
    n = int(t.pop())
    if n == 0 and t.peek() not in UNITS:
        return 0
    unit = t.pop()
    if unit not in UNITS:
        t.fail("unknown time unit")
    ns = n * UNITS[unit]
    if ns % tick:
        t.fail("time is not an exact multiple of tick")
    return ns // tick


def val(typ, value):
    return {"int": {"n": value}} if typ == "int" else {"bool": {"b": value}}


def literal(t, typ):
    if typ == "bool":
        if t.peek() not in ("true", "false"):
            t.fail("expected boolean")
        return val(typ, t.pop() == "true")
    sign = -1 if t.accept("-") else 1
    if not t.peek().isdigit():
        t.fail("expected integer")
    if len(t.peek()) > 1 and t.peek().startswith("0"):
        t.fail("ambiguous leading-zero integer")
    return val(typ, sign * int(t.pop()))


def tag(name, **fields):
    return {name: fields}


def seq(stmts):
    result = "skip"
    for s in reversed(stmts):
        result = tag("seq", a=s, b=result)
    return result


OPS = {"||": (1, "or"), "&&": (2, "and"), "==": (3, "eq"), "!=": (3, "ne"),
       "<": (4, "lt"), "<=": (4, "le"), ">": (4, "gt"), ">=": (4, "ge"),
       "+": (5, "add"), "-": (5, "sub"), "*": (6, "mul")}


class Body:
    def __init__(self, text, label, symbols, tick):
        # C performs line splicing before recognizing comments. Trigraphs
        # can also introduce a backslash on compilers that enable them.
        if "\\" in text or "??" in text:
            raise ParseError(f"{label}: C escapes, line continuations and trigraphs are unsupported")
        self.t = Tokens(text, label)
        self.syms, self.tick = symbols, tick
        self.locals = {}
        self.next_local = 0

    def integer(self):
        token = self.t.peek()
        if not token.isascii() or not token.isdigit() or (len(token) > 1 and token[0] == "0"):
            self.t.fail("only unambiguous decimal C integers are supported")
        n = int(self.t.pop())
        if n > 2147483647:
            self.t.fail("C integer literal exceeds supported range")
        return n

    def sym(self, name, kind):
        x = self.syms.get(name)
        if not x or x[0] != kind:
            self.t.fail(f"expected {kind} {name}")
        return x[1]

    def expr(self, minprec=0):
        t = self.t
        if t.accept("!"):
            e = tag("neg", e=self.expr(7))
        elif t.accept("-"):
            if not t.peek().isdigit():
                t.fail("only negative integer literals are supported")
            e = tag("lit", v=val("int", -self.integer()))
        elif t.accept("("):
            e = self.expr()
            t.expect(")")
        elif t.peek().isdigit():
            e = tag("lit", v=val("int", self.integer()))
        elif t.peek() in ("true", "false"):
            e = tag("lit", v=val("bool", t.pop() == "true"))
        else:
            name = t.name()
            if name == "self":
                t.expect("->")
                e = tag("state", id=self.sym(t.name(), "state"))
            elif name in self.locals:
                e = tag("localVar", id=self.locals[name])
            else:
                t.expect("->")
                field = t.name()
                kind, ident, _ = self.syms.get(name, (None, None, None))
                if kind == "input" and field in ("value", "is_present"):
                    e = tag("input" if field == "value" else "present", id=ident)
                elif kind == "action" and field in ("value", "is_present"):
                    e = tag("actionValue" if field == "value" else "actionPresent", id=ident)
                else:
                    t.fail("unsupported value access")
        while t.peek() in OPS and OPS[t.peek()][0] >= minprec:
            prec, op = OPS[t.pop()]
            rhs = self.expr(prec + 1)
            if op in ("ne", "gt", "ge"):
                if op == "ne":
                    e = tag("neg", e=tag("bin", op="eq", a=e, b=rhs))
                else:
                    e = tag("bin", op="lt" if op == "gt" else "le", a=rhs, b=e)
            else:
                e = tag("bin", op=op, a=e, b=rhs)
        return e

    def block(self):
        self.t.expect("{")
        outer = self.locals.copy()
        stmts = []
        while not self.t.accept("}"):
            stmts.append(self.stmt())
        self.locals = outer
        return seq(stmts)

    def branch(self):
        outer = self.locals.copy()
        result = self.block() if self.t.peek() == "{" else self.stmt()
        self.locals = outer
        return result

    def stmt(self):
        t = self.t
        if t.accept("if"):
            t.expect("(")
            cond = self.expr()
            t.expect(")")
            yes = self.branch()
            no = self.branch() if t.accept("else") else "skip"
            return tag("ite", cond=cond, yes=yes, no=no)
        if t.peek() == "lf_set":
            t.pop(); t.expect("(")
            ident = self.sym(t.name(), "output")
            t.expect(","); e = self.expr(); t.expect(")"); t.expect(";")
            return tag("emit", id=ident, e=e)
        if t.peek() in ("lf_schedule", "lf_schedule_int"):
            fn = t.pop(); t.expect("(")
            ident = self.sym(t.name(), "action")
            t.expect(",")
            if not t.peek().isdigit():
                t.fail("schedule offset must be a constant in nanoseconds")
            ns = self.integer()
            if ns % self.tick:
                t.fail("schedule offset is not an exact multiple of tick")
            value = None
            if fn == "lf_schedule_int":
                t.expect(","); value = self.expr()
            t.expect(")"); t.expect(";")
            return tag("schedule", id=ident, offset=ns//self.tick, value=value)
        if t.peek() in ("int", "bool", "boolean"):
            typ = ty(t); name = t.name()
            if name in self.locals or name in self.syms:
                t.fail("shadowed local")
            ident = self.next_local
            self.next_local += 1
            self.local_values.append([ident, val(typ, False if typ == "bool" else 0)])
            t.expect("="); e = self.expr(); t.expect(";")
            self.locals[name] = ident
            return tag("localSet", id=ident, e=e)
        if t.accept("self"):
            t.expect("->"); ident = self.sym(t.name(), "state"); kind = "stateSet"
        else:
            name = t.name()
            if name not in self.locals:
                t.fail("unsupported statement")
            ident, kind = self.locals[name], "localSet"
        op = t.pop()
        if op not in ("=", "+=", "-="):
            t.fail("expected assignment")
        e = self.expr(); t.expect(";")
        if op != "=":
            old = tag("state" if kind == "stateSet" else "localVar", id=ident)
            e = tag("bin", op="add" if op == "+=" else "sub", a=old, b=e)
        return tag(kind, id=ident, e=e)

    def parse(self):
        self.local_values = []
        stmts = []
        while self.t.peek() != "<eof>":
            stmts.append(self.stmt())
        return seq(stmts), self.local_values


def walk(node, key):
    if isinstance(node, dict):
        if key in node:
            return True
        return any(walk(v, key) for v in node.values())
    if isinstance(node, list):
        return any(walk(v, key) for v in node)
    return False


def ids_for(node, keys):
    found = set()
    if isinstance(node, dict):
        for k, v in node.items():
            if k in keys and isinstance(v, dict) and "id" in v:
                found.add(v["id"])
            found.update(ids_for(v, keys))
    elif isinstance(node, list):
        for v in node:
            found.update(ids_for(v, keys))
    return found


def parse(source, label, tick):
    if tick <= 0:
        raise ParseError("tick must be positive")
    t = Tokens(source, label)
    classes, instances, connections = {}, [], []
    main_name = None
    properties = []
    if t.accept("target"):
        t.expect("C"); t.separators()
        if t.accept("{"):
            # Fast execution changes wall-clock pacing only. Other target
            # options may change termination or runtime semantics.
            t.expect("fast"); t.expect(":"); t.expect("true")
            t.accept(","); t.expect("}"); t.separators()
    while t.peek() != "<eof>":
        if t.peek() == "@":
            start = t.tokens[t.i][1]
            t.pop(); t.expect("property"); t.expect("(")
            depth = 1
            while depth:
                tok = t.pop()
                depth += (tok == "(") - (tok == ")")
            properties.append(source[start:t.tokens[t.i - 1][1]+1])
            continue
        if t.accept("main"):
            t.expect("reactor")
            main_name = t.name() if t.peek() != "{" else Path(label).stem
            t.expect("{")
            while not t.accept("}"):
                name = t.name()
                if t.accept("="):
                    t.expect("new"); cls = t.name(); t.expect("("); t.expect(")")
                    instances.append((name, cls))
                else:
                    t.expect("."); src = t.name(); t.expect("->")
                    dstOwner = t.name(); t.expect("."); dst = t.name()
                    delay = duration(t, tick) if t.accept("after") else None
                    connections.append((name, src, dstOwner, dst, delay))
                t.separators()
            t.separators()
            if t.peek() != "<eof>":
                t.fail("main reactor must be last")
            break
        t.expect("reactor"); cls = t.name()
        if cls in classes:
            t.fail("duplicate reactor")
        t.expect("{")
        decls, reactions = [], []
        while not t.accept("}"):
            line = t.line()
            kind = t.pop()
            if kind in ("input", "output", "state"):
                name = t.name(); t.expect(":"); typ = ty(t)
                initial = val(typ, False if typ == "bool" else 0)
                if t.accept("="):
                    if kind != "state":
                        t.fail("port initialization is unsupported")
                    initial = literal(t, typ)
                elif kind == "state" and t.accept("("):
                    initial = literal(t, typ)
                    t.expect(")")
                decls.append((kind, name, typ, initial))
            elif kind == "logical":
                t.expect("action"); name = t.name(); delay = 0
                if t.accept("("):
                    if t.peek() != ")":
                        delay = duration(t, tick)
                    t.expect(")")
                typ = ty(t) if t.accept(":") else None
                decls.append(("action", name, typ, delay))
            elif kind == "timer":
                name = t.name()
                offset, period = 0, None
                if t.accept("("):
                    offset = duration(t, tick)
                    if t.accept(","):
                        period = duration(t, tick)
                        if period == 0:
                            t.fail("timer period must be positive")
                    t.expect(")")
                decls.append(("timer", name, None, (offset, period)))
            elif kind == "@":
                t.expect("label"); t.expect("(")
                if not t.peek().startswith('"'):
                    t.fail("expected label string")
                t.pop(); t.expect(")")
            elif kind == "reaction":
                t.expect("("); triggers = [t.name()]
                while t.accept(","):
                    triggers.append(t.name())
                t.expect(")")
                sources = []
                if re.fullmatch(r'[A-Za-z_]\w*', t.peek()):
                    sources.append(t.name())
                    while t.accept(","):
                        sources.append(t.name())
                effects = []
                if t.accept("->"):
                    effects.append(t.name())
                    while t.accept(","):
                        effects.append(t.name())
                code = t.pop()
                if not code.startswith("{="):
                    t.fail("expected C reaction body")
                reactions.append((triggers, sources, effects, code[2:-2], line))
            else:
                t.fail(f"unsupported reactor member {kind}")
            t.separators()
        classes[cls] = decls, reactions
        t.separators()
    if main_name is None:
        raise ParseError(f"{label}: missing main reactor")
    p = {k: [] for k in ("owners", "states", "inputs", "outputs", "actions", "reactions", "connections")}
    meta = {"main": main_name, "originalProperties": properties, "owners": {}, "states": {}, "ports": {}, "actions": {}, "reactions": {}}
    tables = {}
    for owner, (instance, cls) in enumerate(instances):
        if instance in tables or cls not in classes:
            raise ParseError(f"duplicate instance or unknown class: {instance}/{cls}")
        p["owners"].append(owner); meta["owners"][str(owner)] = instance
        syms = {}
        decls, rx = classes[cls]
        for kind, name, typ, initial in decls:
            if name in syms:
                raise ParseError(f"duplicate declaration {cls}.{name}")
            if kind == "state":
                ident = len(p["states"])
                p["states"].append(dict(id=ident, owner=owner, initial=initial))
                meta["states"][str(ident)] = f"{instance}.{name}"
            elif kind in ("action", "timer"):
                ident = len(p["actions"])
                if kind == "timer":
                    offset, period = initial
                    p["actions"].append(dict(id=ident, owner=owner, minDelay=0, payload=None,
                                             timerOffset=offset, timerPeriod=period))
                else:
                    p["actions"].append(dict(id=ident, owner=owner, minDelay=initial, payload=typ))
                meta["actions"][str(ident)] = f"{instance}.{name}"
            else:
                ident = len(p["inputs"]) + len(p["outputs"])
                p[kind+"s"].append(dict(id=ident, owner=owner, ty=typ))
                meta["ports"][str(ident)] = f"{instance}.{name}"
            syms[name] = kind, ident, typ
        tables[instance] = syms
        for index, (trigs, sources, effects, code, line) in enumerate(rx):
            body, locals_ = Body(code, f"{label}:{line} ({instance})", syms, tick).parse()
            triggers = []
            for name in trigs:
                if name == "startup":
                    triggers.append("startup")
                else:
                    kind, ident, _ = syms.get(name, (None, None, None))
                    if kind not in ("input", "action", "timer"):
                        raise ParseError(f"invalid trigger {instance}.{name}")
                    triggers.append(tag("action" if kind == "timer" else kind, **({"port": ident} if kind == "input" else {"id": ident})))
            writes, schedules = [], []
            for name in effects:
                kind, ident, _ = syms.get(name, (None, None, None))
                if kind == "output":
                    writes.append(ident)
                elif kind == "action":
                    schedules.append(ident)
                else:
                    raise ParseError(f"invalid effect {instance}.{name}")
            reads = ids_for(body, {"input", "present"})
            action_reads = ids_for(body, {"actionValue", "actionPresent"})
            for tr in triggers:
                if isinstance(tr, dict):
                    if "input" in tr: reads.add(tr["input"]["port"])
                    if "action" in tr: action_reads.add(tr["action"]["id"])
            declared_sources = set()
            declared_actions = set()
            for name in sources:
                kind, ident, _ = syms.get(name, (None, None, None))
                if kind == "input":
                    declared_sources.add(ident)
                elif kind == "action":
                    declared_actions.add(ident)
                else:
                    raise ParseError(f"{label}:{line}: invalid source {instance}.{name}")
            reads.update(declared_sources)
            action_reads.update(declared_actions)
            trigger_inputs = {tr["input"]["port"] for tr in triggers
                              if isinstance(tr, dict) and "input" in tr}
            trigger_actions = {tr["action"]["id"] for tr in triggers
                               if isinstance(tr, dict) and "action" in tr}
            if reads - trigger_inputs - declared_sources or action_reads - trigger_actions - declared_actions:
                raise ParseError(f"{label}:{line}: non-trigger reads require an explicit LF "
                                 "source list, which this frontend does not support")
            rid = len(p["reactions"])
            p["reactions"].append(dict(id=rid, owner=owner, triggers=triggers, reads=sorted(reads),
                                       writes=writes, locals=locals_, body=body,
                                       actionReads=sorted(action_reads), schedules=schedules))
            meta["reactions"][str(rid)] = dict(name=f"{main_name}_{instance}_reaction_{index}",
                                               instance=instance, index=index, line=line)
    for a, out, b, inp, delay in connections:
        try:
            ka, ia, _ = tables[a][out]; kb, ib, _ = tables[b][inp]
        except KeyError as e:
            raise ParseError(f"unknown connection endpoint {e}") from e
        if ka != "output" or kb != "input":
            raise ParseError("connection must go from output to input")
        p["connections"].append(dict(output=ia, input=ib, delay=delay))
    return p, meta


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source", type=Path); ap.add_argument("--tick-ns", type=int, default=10**6)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()
    try:
        p, meta = parse(args.source.read_text(), str(args.source), args.tick_ns)
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / "program.json").write_text(json.dumps(p, indent=2)+"\n")
        (args.out / "source-map.json").write_text(json.dumps(meta, indent=2)+"\n")
    except (ParseError, OSError) as e:
        ap.exit(1, f"{e}\n")


if __name__ == "__main__":
    main()
