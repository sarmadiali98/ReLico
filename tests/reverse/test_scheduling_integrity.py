import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from certify import raw_target
from relico_lf import query_graph_summary, violating_path


MODEL = """reactiveclass R0(8) {
 @priority(2) msgsrv boot(int t, int m) {}
 @priority(1) msgsrv react0(int t, int m) {}
}
reactiveclass HorizonKeeper(2) {
 @priority(1) msgsrv spin() {}
}
main {
 @priority(2) R0 a0():();
 @priority(3) HorizonKeeper keeper():();
}"""


def state(name, queue, clock=0):
    messages = "".join(f'<message arrival="{arrival}" deadline="infinity" sender="a0">{body}</message>'
                       for body, arrival in queue)
    return (f'<state id="{name}"><rebec name="a0"><now>{clock}</now>'
            '<statevariables><variable name="R0.fault">0</variable></statevariables>'
            f'<queue>{messages}</queue></rebec><rebec name="keeper"><now>{clock}</now>'
            '<statevariables/><queue/></rebec></state>')


class SchedulingIntegrityTests(unittest.TestCase):
    def extract(self, xml, model=MODEL):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "graph.xml"
            path.write_text("<transitionsystem>" + xml + "</transitionsystem>")
            return raw_target(path, {"owners": [0], "reactions": [], "states": []},
                              {"radix": 4, "horizon": 1}, model)

    def test_priority_and_queue_conservation(self):
        boot, react = ("boot(0, 0)", 0), ("react0(0, 0)", 0)
        xml = (state("1_0", [boot, react]) + state("2_0", [react]) +
               '<transition source="1_0" destination="2_0" executionTime="0" shift="0">'
               '<messageserver title="BOOT" owner="a0" sender="a0"/></transition>')
        with self.assertRaisesRegex(ValueError, "message-server priority"):
            self.extract(xml)
        # A plan in which boot has the higher priority is legal.
        legal = MODEL.replace("@priority(2) msgsrv boot", "@priority(0) msgsrv boot")
        self.assertEqual(len(self.extract(xml, legal)), 1)
        with self.assertRaisesRegex(ValueError, "loses queued"):
            self.extract(xml.replace(state("2_0", [react]), state("2_0", [])), legal)

    def test_advance_must_choose_earliest(self):
        pending = [("boot(1, 0)", 4), ("react0(2, 0)", 8)]
        xml = (state("1_0", pending) + state("2_0", pending, 2) +
               '<transition source="1_0" destination="2_0" executionTime="0" shift="0">'
               '<time value="2"/></transition>')
        with self.assertRaisesRegex(ValueError, "earliest"):
            self.extract(xml)

    def test_payload_change_in_pending_queue_rejected(self):
        boot, react = ("boot(0, 0)", 0), ("react0(0, 0)", 0)
        xml = (state("1_0", [boot, react]) + state("2_0", [("react0(1, 0)", 4)]) +
               '<transition source="1_0" destination="2_0" executionTime="0" shift="0">'
               '<messageserver title="BOOT" owner="a0" sender="a0"/></transition>')
        legal = MODEL.replace("@priority(2) msgsrv boot", "@priority(0) msgsrv boot")
        with self.assertRaisesRegex(ValueError, "loses queued"):
            self.extract(xml, legal)


class PublicationWitnessTests(unittest.TestCase):
    def test_requires_publication(self):
        commit = {"tag": {"time": 0, "micro": 0}, "reaction": 0,
                  "states": [[0, {"int": {"n": 2}}]]}
        raw = [{"src": 0, "dst": 1, "commit": commit}]
        q = {"reaction": 0, "state": 0, "expected": {"int": {"n": 1}}}
        meta = {"reactions": {"0": {"name": "r", "line": 3}}, "states": {"0": "r.x"}}
        self.assertTrue(query_graph_summary(raw, q)["graphQueryReachable"])
        with self.assertRaisesRegex(RuntimeError, "no reachable published"):
            violating_path(raw, {}, q, meta)
        raw.append({"src": 1, "dst": 1, "spin": True, "commit": None})
        witness = violating_path(raw, {}, q, meta)
        self.assertEqual(witness["edges"], [0, 1])
        self.assertEqual(witness["publicationEdge"], 1)
        self.assertFalse(query_graph_summary(raw[1:], q)["graphQueryReachable"])


if __name__ == "__main__":
    unittest.main()
