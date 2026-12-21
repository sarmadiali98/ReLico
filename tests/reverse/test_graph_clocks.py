import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from certify import raw_target


def state(ident, clock, tag):
    return f'''<state id="{ident}"><rebec name="a0"><now>{clock}</now>
      <statevariables><variable name="A.fault">0</variable>
      <variable name="A.lastR">0</variable><variable name="A.lastT">{tag}</variable>
      <variable name="A.lastM">0</variable></statevariables>
      <queue><message arrival="{clock}" sender="a0">react0()</message></queue></rebec></state>'''


class ClockTests(unittest.TestCase):
    def extract(self, target_clock=4, tag=1, delay=4):
        xml = ('<transitionsystem>' + state("1_0", 0, 0) + state("2_0", target_clock, tag)
               + f'<transition source="1_0" destination="2_0"><time value="{delay}"/></transition>'
               + '<transition source="2_0" destination="2_0"><messageserver title="REACT0" owner="a0" sender="a0"/></transition>'
               + '</transitionsystem>')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "graph.xml"
            path.write_text(xml)
            return raw_target(path, {"reactions": [{"owner": 0}], "states": []},
                              {"radix": 4, "horizon": 2})

    def test_valid(self):
        self.assertEqual(self.extract()[1]["commit"]["tag"], {"time": 1, "micro": 0})

    def test_mutated_delay_and_tag(self):
        for args in ({"delay": 3}, {"tag": 0}):
            with self.subTest(args=args), self.assertRaises(ValueError):
                self.extract(**args)


if __name__ == "__main__":
    unittest.main()
