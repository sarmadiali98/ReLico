#!/usr/bin/env python3
"""Validate study records against replayed bundles and retained observations."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def replay(study):
    from validate import validate
    return validate(study.resolve())


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, required=True)
    print(f"Validated {replay(ap.parse_args().study)} groups")
