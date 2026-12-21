#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
context="${1:?usage: prepare-image.sh NEW_CONTEXT_DIRECTORY}"
: "${LEAN_HOME:?set LEAN_HOME to the Lean 4.32.1 toolchain directory}"
: "${LF_HOME:?set LF_HOME to the LF 0.11.0 CLI directory}"
: "${UCLID_HOME:?set UCLID_HOME to the Uclid 0.9.5 distribution directory}"
: "${Z3_HOME:?set Z3_HOME to the Z3 4.8.8 directory}"
: "${RMC_JAR:?set RMC_JAR to the RMC 2.14 jar}"
test ! -e "$context"
echo "a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5  $RMC_JAR" | sha256sum -c -
"$LEAN_HOME/bin/lean" --version | grep '4.32.1'
mkdir -p "$context/tools" "$context/tools/rmc"
cp "$root/evaluation/m4/Dockerfile" "$context/Dockerfile"
# Hard links avoid a second copy when staging on the same filesystem.
cp -al "$LEAN_HOME" "$context/tools/lean" 2>/dev/null || {
  rm -rf "$context/tools/lean"
  cp -a "$LEAN_HOME" "$context/tools/lean"
}
cp -a "$LF_HOME" "$context/tools/lf"
cp -a "$UCLID_HOME" "$context/tools/uclid"
mkdir "$context/tools/z3"
cp -a "$Z3_HOME/z3" "$Z3_HOME/libz3.so" "$Z3_HOME/libz3java.so" \
  "$Z3_HOME/com.microsoft.z3.jar" "$context/tools/z3/"
cp "$RMC_JAR" "$context/tools/rmc/rmc-2.14.jar"
(cd "$context" && docker build -t relico-m4:local .)
