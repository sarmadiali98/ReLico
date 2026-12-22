#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:?usage: smoke.sh NEW_OUTPUT_DIRECTORY}"
test ! -e "$out"
mkdir -p "$out"
for case in positive negative; do
  if [ "$case" = positive ]; then
    src=FanoutJoin; on=j:0; state=j.result; val=5; expected='satisfied'
  else
    src=Mixed; on=w:2; state=w.result; val=1232; expected='assertion failed'
  fi
  python3 tools/reverse/relico_lf.py "tests/reverse/fixtures/$src.lf" --out "$out/$case" \
    --tick-ns 1 --horizon 1 --radix 4 --on "$on" --state "$state" --equals "$val" --verify \
    > "$out/$case.log" 2>&1
  python3 tools/reverse/replay_bundle.py "$out/$case" >> "$out/$case.log" 2>&1
  python3 - "$out/$case/report.json" "$expected" <<'PY'
import json, sys
assert json.load(open(sys.argv[1]))["verdict"] == sys.argv[2]
PY
done
python3 tests/reverse/mutate_bundle.py "$out/negative"
