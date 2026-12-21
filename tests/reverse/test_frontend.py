import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from lf_frontend import ParseError, parse


class FrontendTests(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT / "tests/reverse/fixtures/LogicalAction.lf").read_text()

    def test_logical_action_and_source_map(self):
        p, m = parse(self.source, "action.lf", 10**9)
        self.assertEqual(p["actions"][0]["minDelay"], 1)
        self.assertEqual(p["reactions"][1]["triggers"], [{"action": {"id": 0}}])
        self.assertEqual(p["reactions"][0]["schedules"], [0])
        self.assertEqual(m["states"]["0"], "w.total")
        self.assertEqual(m["reactions"]["1"]["line"], 10)

    def test_physical_action_rejected(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("logical action", "physical action"), "bad.lf", 10**9)

    def test_foreign_call_rejected(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("lf_schedule_int(add, 0, 1)", "printf(1)"), "bad.lf", 10**9)

    def test_fractional_tick_rejected(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("1 sec", "1 msec"), "bad.lf", 10**9)

    def test_undeclared_effect_rejected(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("-> add", "-> missing"), "bad.lf", 10**9)

    def test_nontrigger_read_requires_source_list(self):
        source = self.source.replace("lf_schedule_int(add, 0, 1);",
                                     "self->total = add->value;")
        with self.assertRaisesRegex(ParseError, "non-trigger reads"):
            parse(source, "bad.lf", 10**9)

    def test_original_property_is_preserved_as_metadata(self):
        source = self.source.replace("reactor Worker", '@property(name="p", spec="G(x)", expect=true)\nreactor Worker')
        _, meta = parse(source, "action.lf", 10**9)
        self.assertEqual(len(meta["originalProperties"]), 1)


if __name__ == "__main__":
    unittest.main()
