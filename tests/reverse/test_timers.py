import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from lf_frontend import ParseError, parse


class TimerFrontendTests(unittest.TestCase):
    def setUp(self):
        self.source = (ROOT / "tests/reverse/fixtures/Timers.lf").read_text()

    def test_timer_declarations(self):
        p, meta = parse(self.source, "timers.lf", 1)
        self.assertEqual([(a["timerOffset"], a["timerPeriod"]) for a in p["actions"]],
                         [(0, 2), (1, None)])
        self.assertEqual(meta["actions"]["0"], "clock.tick")

    def test_zero_period_rejected(self):
        with self.assertRaisesRegex(ParseError, "period must be positive"):
            parse(self.source.replace("2 nsec", "0"), "bad.lf", 1)

    def test_tick_alignment_required(self):
        with self.assertRaisesRegex(ParseError, "exact multiple"):
            parse(self.source, "bad.lf", 2)

    def test_source_list_and_single_statement_branches(self):
        source = """target C
reactor A {
  input x:int
  input y:int
  state v:int(0)
  reaction(x) y {=
    if (y->is_present) self->v = y->value;
    else if (x->value > 0) self->v = x->value;
    else self->v = 0;
  =}
}
main reactor { a = new A() }
"""
        p, _ = parse(source, "sources.lf", 1)
        self.assertEqual(p["reactions"][0]["reads"], [0, 1])
        self.assertEqual(p["reactions"][0]["triggers"], [{"input": {"port": 0}}])

    def test_fast_target_config(self):
        parse(self.source.replace("target C;", "target C { fast: true }"), "fast.lf", 1)

    def test_other_target_options_rejected(self):
        with self.assertRaises(ParseError):
            parse(self.source.replace("target C;", "target C { timeout: 1 sec }"), "bad.lf", 1)


if __name__ == "__main__":
    unittest.main()
