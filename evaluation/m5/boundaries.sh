#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:?usage: boundaries.sh NEW_OUTPUT_DIRECTORY}"
test ! -e "$out"
mkdir -p "$out"
for kind in capacity radix; do
  if [ "$kind" = capacity ]; then
    src=FanoutJoin; on=j:0; state=j.result; val=5; radix=4; capacity=1
    expected='queue overflow'
  else
    src=Mixed; on=w:2; state=w.result; val=1232; radix=1; capacity=16
    expected='reference execution exhausted fuel'
  fi
  if python3 tools/reverse/relico_lf.py "tests/reverse/fixtures/$src.lf" \
      --out "$out/$kind" --tick-ns 1 --horizon 1 --radix "$radix" --capacity "$capacity" \
      --on "$on" --state "$state" --equals "$val" --verify > "$out/$kind.log" 2>&1; then
    echo "Unexpected success for $kind" >&2
    exit 1
  fi
  grep -q "$expected" "$out/$kind.log"
  echo "$kind rejected"
done
