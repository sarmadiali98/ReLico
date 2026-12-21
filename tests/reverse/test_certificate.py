import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from certify import candidate, tau_ranks


class CertificateTests(unittest.TestCase):
    def test_internal_stutter(self):
        a = [{"src": 0, "label": {"snapshot": 1}, "dst": 1}]
        b = [{"src": 0, "label": None, "dst": 1},
             {"src": 1, "label": {"snapshot": 1}, "dst": 2}]
        self.assertIn((0, 0), candidate(a, 2, b, 3))
        self.assertEqual(tau_ranks(b, 3), [1, 0, 0])

    def test_different_observation_rejected(self):
        a = [{"src": 0, "label": {"snapshot": 1}, "dst": 1}]
        b = [{"src": 0, "label": {"snapshot": 2}, "dst": 1}]
        with self.assertRaises(ValueError):
            candidate(a, 2, b, 2)

    def test_internal_cycle_rejected(self):
        with self.assertRaises(ValueError):
            tau_ranks([{"src": 0, "label": None, "dst": 0}], 1)


if __name__ == "__main__":
    unittest.main()
