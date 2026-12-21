#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
bench="$(realpath "${1:?usage: run-container.sh BENCHMARK_CHECKOUT NEW_OUTPUT_DIRECTORY}")"
out="$(realpath -m "${2:?missing output directory}")"
test ! -e "$out"
mkdir -p "$out"
docker image inspect relico-m4:local --format '{{.Id}}' > "$out/image-id.txt"
docker run --rm --network none --cpus=2 --memory=8g --memory-swap=8g \
  -v "$root:/src:ro" -v "$bench:/bench:ro" -v "$out:/results" relico-m4:local \
  bash -euo pipefail -c '
    mkdir -p /work/repo
    tar -C /src --exclude=.git --exclude=.lake --exclude=.test-results --exclude=__pycache__ -cf - . |
      tar -C /work/repo -xf -
    cd /work/repo
    lake build > /results/clean-build.log 2>&1
    python3 evaluation/m4/study.py --bench-root /bench --out /results/study
    python3 evaluation/m4/manual.py --bench-root /bench --rmc-jar "$RELICO_M4_RMC" --out /results/manual
    python3 evaluation/m4/analyze.py --study /results/study --out /results/analysis
  '
