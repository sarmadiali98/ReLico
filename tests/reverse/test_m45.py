import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools/reverse"), str(ROOT / "evaluation/m4")]
from lf_frontend import ParseError, parse
from relico_lf import violating_path
from study import lf_verdict


class CorrectiveTests(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT / "tests/reverse/fixtures/LogicalAction.lf").read_text()

    def body(self, body):
        return self.source.replace("self->total = self->total + add->value;", body)

    def test_ambiguous_c(self):
        for body in ("self->total = 010;", "self->total = 08;",
                     "int x = 1; self->total = x--1;",
                     "int x = x; self->total = x;",
                     "if (true) { int x = 1; } self->total = x;"):
            with self.subTest(body=body), self.assertRaises(ParseError):
                parse(self.body(body), "test.lf", 10**9)

    def test_timer_not_action(self):
        source = self.source.replace("logical action add(1 sec):int", "timer add(1 sec, 1 sec)")
        with self.assertRaises(ParseError):
            parse(source, "test.lf", 10**9)

    def test_schedule_literal(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("add, 0, 1", "add, 010, 1"), "test.lf", 1)

    def test_inconsistent_verdict(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "log"
            p.write_text("0 assertions failed.\n0 assertions passed.\n0 assertions indeterminate.\nNot valid!")
            self.assertEqual(lf_verdict(p, {"status": "completed", "exitCode": 0}), "no-verdict")

    def test_path_requires_reachable_commit(self):
        raw = [{"src": 2, "dst": 3, "commit": {"reaction": 0, "states": [[0, 2]]}}]
        with self.assertRaisesRegex(RuntimeError, "no reachable"):
            violating_path(raw, {}, {"reaction": 0, "state": 0, "expected": 1}, {})


if __name__ == "__main__":
    unittest.main()
