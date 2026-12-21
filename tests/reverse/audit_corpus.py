#!/usr/bin/env python3
"""Inventory LF syntax tokens and candidate manual ports. Counts are lexical estimates."""
import argparse
import csv
import hashlib
from pathlib import Path
import re
import subprocess

REVISION = "088cb5142f9f40ae41cc98c8c76788cb3878eaeb"
ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    revision = subprocess.check_output(
        ["git", "-C", str(args.checkout), "rev-parse", "HEAD"], text=True
    ).strip()
    if revision != REVISION:
        parser.error(f"expected {REVISION}, got {revision}")
    with (ROOT / "docs/lf-verification/corpus.csv").open(newline="") as stream:
        manifest = list(csv.DictReader(stream))
    rows = []
    for item in manifest:
        path = args.checkout / item["source"]
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != item["sha256"]:
            parser.error(f"hash mismatch: {path}")
        # Remove comments for rough token counts. This is not an LF/C parser.
        source = re.sub(r"/\*.*?\*/|//[^\n]*", "", data.decode(), flags=re.S)
        patterns = {
            "reactors": r"(?m)^\s*(?:main\s+)?reactor\b",
            "instances": r"\bnew\s+\w+\s*\(",
            "reactions": r"\breaction\s*\(",
            "timers": r"\btimer\s+\w+",
            "logical_actions": r"\blogical\s+action\b",
            "physical_actions": r"\bphysical\s+action\b",
            "after_tokens": r"\bafter\b",
            "state_decls": r"\bstate\s+\w+",
            "schedule_calls": r"\blf_schedule\w*\s*\(",
            "printf_calls": r"\bprintf\s*\(",
        }
        row = {"source": item["source"], "sha256": item["sha256"],
               **{key: len(re.findall(pattern, source)) for key, pattern in patterns.items()},
               "expect_literal": item["expect_literal"]}
        name = path.stem
        candidates = [args.checkout / "rebeca" / name]
        if name == "Election2":
            candidates.append(args.checkout / "rebeca/Election")
        directory = next((p for p in candidates if p.is_dir()), None)
        props = sorted(directory.rglob("*.property")) if directory else []
        row["manual_property"] = "|".join(str(p.relative_to(args.checkout)) for p in props)
        row["manual_property_status"] = (
            "missing" if not props else "nonempty_unmatched" if any(
                re.search(r"\b(?:Assertion|assertion|define|LTL|ltl)\b",
                          re.sub(r"//[^\n]*", "", p.read_text()))
                for p in props) else "empty"
        )
        rows.append(row)
    with args.out.open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main()
