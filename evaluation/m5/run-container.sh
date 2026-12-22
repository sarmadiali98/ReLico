#!/usr/bin/env bash
# Build the artifact from a clean tracked revision and run the study offline.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$(realpath -m "${1:?usage: run-container.sh NEW_OUTPUT_DIRECTORY}")"
if [ -e "$out" ]; then
  echo "Output already exists: $out" >&2
  exit 1
fi
if [ -n "$(git -C "$root" status --porcelain)" ]; then
  echo "A clean committed checkout is required for a release export." >&2
  exit 1
fi
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
revision="$(git -C "$root" rev-parse HEAD)"
git -C "$root" archive --format=tar HEAD > "$stage/source.tar"
mkdir "$stage/source"
tar -xf "$stage/source.tar" -C "$stage/source"
image="relico-artifact:${revision}"
docker build --platform linux/amd64 --build-arg "RELICO_REVISION=$revision" \
  -f "$stage/source/evaluation/m5/Dockerfile" -t "$image" "$stage/source"
mkdir -p "$out"
printf '%s\n' "$revision" > "$out/revision.txt"
sha256sum "$stage/source.tar" | cut -d' ' -f1 > "$out/source-tar.sha256"
docker image inspect "$image" --format '{{.Id}}' > "$out/image-id.txt"
for mode in replay demo study; do
  docker run --rm --platform linux/amd64 --network none --cpus=2 --memory=8g \
    -v "$out:/results" "$image" "$mode"
done
