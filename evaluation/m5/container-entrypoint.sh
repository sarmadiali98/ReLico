#!/usr/bin/env bash
set -euo pipefail
cd /opt/relico
export PATH="/opt/relico-cache/bin:/opt/relico-cache/verifiers/bin:$PATH"
export LD_LIBRARY_PATH="/opt/relico-cache/verifiers/z3/4.8.8/bin:${LD_LIBRARY_PATH:-}"
if [ "${1:-replay}" = replay ]; then
  out="${RELICO_OUTPUT:-/results}"
  mkdir -p "$out" /tmp/relico-replay
  sha256sum -c docs/lf-verification/m45-data/m5-working-study.sha256 > "$out/archive-check.log"
  {
    printf 'revision=%s\n' "${RELICO_REVISION:-unrecorded}"
    uname -m
    lean --version
    lfc --version
    z3 --version
  } > "$out/toolchain.txt"
  lake build relico-lf-check-bisim > "$out/build.log" 2>&1
  tar -xzf docs/lf-verification/m45-data/m5-working-study.tar.gz -C /tmp/relico-replay
  python3 evaluation/m4/analyze.py --study /tmp/relico-replay/pilot --out "$out/analysis" > "$out/replay.log" 2>&1
  echo "Evidence validation and analysis completed." >> "$out/replay.log"
  diff -r docs/lf-verification/m45-data/m5-working-analysis "$out/analysis"
  echo "Archived study replay and analysis comparison passed."
elif [ "$1" = demo ]; then
  bash evaluation/m5/demo.sh
elif [ "$1" = study ]; then
  out="${RELICO_OUTPUT:-/results}"
  mkdir -p "$out"
  python3 evaluation/m4/study.py --bench-root /opt/bench --rmc-jar "$RELICO_M4_RMC" \
    --plan docs/lf-verification/m5-proposed-inputs.json --skip-screen --timeout 300 --out "$out/study"
  python3 evaluation/m4/analyze.py --study "$out/study" --out "$out/analysis"
else
  exec "$@"
fi
