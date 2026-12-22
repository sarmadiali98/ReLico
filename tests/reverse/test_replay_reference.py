import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/reverse"))
from replay_bundle import compare_regenerated


class ReferenceReplayTests(unittest.TestCase):
    def test_fabricated_empty_reference_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            generated, bundle = root / "generated", root / "bundle"
            generated.mkdir()
            bundle.mkdir()
            for directory in (generated, bundle):
                (directory / "model.rebeca").write_text("model")
                (directory / "model.property").write_text("property")
            (generated / "reference.json").write_text(json.dumps({"snapshots": [{"fired": [0]}]}))
            (bundle / "reference.json").write_text(json.dumps({"snapshots": []}))
            with self.assertRaisesRegex(ValueError, "reference.json"):
                compare_regenerated(generated, bundle)

    def test_matching_reference(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "reference.json").write_text('{"snapshots": []}')
            (root / "model.rebeca").write_text("model")
            (root / "model.property").write_text("property")
            compare_regenerated(root, root)
