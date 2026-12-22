#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
lake build
lake build relico-lf-check-bisim
for c in TrainDoor2-3 TrainDoor2-4 ProcessSync-1 TrafficLight-0; do
  b="docs/lf-verification/m4-data/paired/$c/artifacts"
  result=$(.lake/build/bin/relico-lf-check-bisim "$b"/{program.json,config.json,query.json,model.rebeca,model.property,raw-target.json,bisim-certificate.json})
  case "$c" in TrainDoor2-3|TrafficLight-0) expected=true ;; *) expected=false ;; esac
  grep -qx "query-safe: $expected" <<<"$result"
  echo "$c $expected"
done
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
python3 evaluation/m4/analyze.py --study docs/lf-verification/m4-data --out "$out/analysis"
diff -r docs/lf-verification/m4-data/analysis "$out/analysis"
