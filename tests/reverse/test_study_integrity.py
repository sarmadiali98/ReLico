import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "evaluation/m4"), str(ROOT / "evaluation/m5")]
from study import lf_verdict
from report import report


class StudyIntegrityTests(unittest.TestCase):
    def test_counterexample_independent_of_prediction(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "lf.log"
            log.write_text("1 assertion failed.\n0 assertions passed.\n"
                           "0 assertions indeterminate.\nNot valid!\n"
                           "ERROR: The expected result does not match the actual result. Expected: true, Result: false\n"
                           "fatal error: Aborting due to 1 previous error.\n")
            self.assertEqual(lf_verdict(log, {"status": "exit-error", "exitCode": 1}),
                             "assertion failed")

    def test_missing_and_disagreeing_groups_are_visible(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "paired").mkdir()
            (root / "environment.json").write_text(json.dumps({"warmups": 1, "repetitions": 1}))
            records = [{"case": "TrainDoor2-3", "repetition": 0, "tool": tool,
                        "status": "completed", "verdict": verdict, "aligned": False}
                       for tool, verdict in (("rmc", "assertion failed"),
                                             ("lf-verifier", "satisfied"))]
            (root / "paired/raw.json").write_text(json.dumps(records))
            rows = report(root)["groups"]
            self.assertEqual(len(rows), 8)
            row = next(r for r in rows if r["case"] == "TrainDoor2-3" and r["repetition"] == 0)
            self.assertFalse(row["solverAgreement"])
            self.assertFalse(row["timingEligible"])
            self.assertTrue(any(not r["tools"] for r in rows))


if __name__ == "__main__":
    unittest.main()
