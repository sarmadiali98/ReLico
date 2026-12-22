#!/usr/bin/env bash
set -euo pipefail
out="${RELICO_OUTPUT:-/results}/demo"
mkdir -p "$(dirname "$out")"
if [ -e "$out" ]; then
  echo "Output already exists: $out. Use a fresh output directory." >&2
  exit 1
fi
for expected in 3 4; do
  bundle="$out/sink-$expected"
  python3 tools/reverse/relico_lf.py /opt/bench/benchmarks/src/TrainDoor2.lf \
    --tick-ns 1000000000 --horizon 1 --radix 4 --on s:0 --state s.sum \
    --equals "$expected" --verify --rmc-jar "$RELICO_M4_RMC" --out "$bundle"
  python3 tools/reverse/replay_bundle.py "$bundle"
done
python3 - "$out" <<'PY'
import json
from pathlib import Path
import sys
root = Path(sys.argv[1])
for expected, verdict in ((3, "satisfied"), (4, "assertion failed")):
    report = json.loads((root / f"sink-{expected}" / "report.json").read_text())
    if report["status"] != "checked" or report["verdict"] != verdict:
        raise SystemExit(f"Unexpected verdict for {expected}: {report}")
    print(f"sum == {expected}: {verdict}")
PY
