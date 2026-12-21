import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "evaluation/m4"))
from study import lf_verdict, reference_observations


class StudyTests(unittest.TestCase):
    def verdict(self, text, code=0):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "lf.log"
            p.write_text(text)
            return lf_verdict(p, {"status": "completed" if code == 0 else "exit-error",
                                  "exitCode": code})

    def test_zero_indeterminate_is_not_an_error(self):
        self.assertEqual(self.verdict("1 assertions passed.\n0 assertions failed.\n0 assertions indeterminate.\nValid!"),
                         "satisfied")

    def test_expected_mismatch_is_still_a_verdict(self):
        log = ("0 assertions passed.\n1 assertions failed.\n0 assertions indeterminate.\n"
               "Not valid!\nlfc: error: ERROR: The expected result does not match the actual result.\n"
               "lfc: fatal error: Aborting due to 1 previous error.\n")
        self.assertEqual(self.verdict(log, 1), "assertion failed")

    def test_parse_failure_is_not_a_counterexample(self):
        self.assertEqual(self.verdict("Type error: missing name\nNot valid!\n1 assertions failed.", 1),
                         "tool-error")

    def test_tag_end_must_match_commit(self):
        ref = {"snapshots": [{"tag": {"time": 1, "micro": 0},
                              "commits": [[2, [[3, {"int": {"n": 1}}]]]],
                              "states": [[3, {"int": {"n": 2}}]]}]}
        with self.assertRaisesRegex(ValueError, "tag-end"):
            reference_observations(ref, 2, 3, 1000)


if __name__ == "__main__":
    unittest.main()
