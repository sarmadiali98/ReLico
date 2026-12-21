import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools/reverse"), str(ROOT / "evaluation/m4")]
from lf_frontend import ParseError, parse
from study import lf_verdict


class ReviewFixTests(unittest.TestCase):
    def test_splice_rejected(self):
        source = (ROOT / "tests/reverse/fixtures/Splice.lf").read_text()
        with self.assertRaisesRegex(ParseError, "line continuations"):
            parse(source, "Splice.lf", 1)

    def test_trigraph_in_comment_rejected(self):
        source = (ROOT / "tests/reverse/fixtures/Splice.lf").read_text()
        with self.assertRaises(ParseError):
            parse(source.replace(chr(92), "??/"), "Splice.lf", 1)

    def test_fatal_cannot_be_satisfied(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "log"
            log.write_text("1 assertions passed.\n0 assertions failed.\n"
                           "0 assertions indeterminate.\nValid!\n"
                           "lfc: fatal error: Aborting due to 2 previous errors.\n")
            self.assertEqual(lf_verdict(log, {"status": "exit-error", "exitCode": 1}),
                             "tool-error")


if __name__ == "__main__":
    unittest.main()
