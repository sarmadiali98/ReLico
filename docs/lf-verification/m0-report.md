# M0 feasibility report

## Tool and verifier checks

The checks ran in a separate copy at `/home/ali/relico-m0-run` to avoid changing benchmark outputs in the repository. Raw logs and generated files remain there.

| Check | Result |
|---|---|
| `verifier-benchmarks/scripts/check_env.sh` | Passed |
| TR/RMC AircraftDoor smoke | Satisfied, generation/compile/verification exit codes 0, 7 states and 8 transitions |
| LF/Uclid/Z3 AircraftDoor smoke | Valid after setting `LD_LIBRARY_PATH=/opt/z3` and `JAVA_TOOL_OPTIONS=-Djava.library.path=/opt/z3`. All three exit codes 0, SMT generated |
| Initial LF smoke | Failed to load `libz3java`. The wrapper returned 0 despite the failed verifier. Check CSV exit codes and verdicts |
| RMC artifact | 2.14, SHA-256 `a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5` |
| LF compiler | 0.11.0 |
| Z3 | 4.8.8 |
| Java | 25.0.5.1 |

The LF and TR smoke inputs come from the existing ReLico harness. The LF smoke file hash differs from the upstream benchmark file hash. These runs establish tool availability and do not establish equivalence of the two models.

For Linux hosts with the same native libraries, prefer the following environment for the full artifact smoke test. Setting only the library path avoids Java startup messages contaminating version output.

~~~sh
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
export PATH="$JAVA_HOME/bin:$PATH"
export LD_LIBRARY_PATH="/opt/z3:${LD_LIBRARY_PATH:-}"
unset JAVA_TOOL_OPTIONS
bash smoke-test.sh
~~~

The full artifact smoke test passed all eight gates with this environment. Java 25 failed the Maven parser build with `TypeTag :: UNKNOWN`. A run with Java 17 and `JAVA_TOOL_OPTIONS` reached LF compilation but failed the version check because the option printed a banner. The clean Java 17 run passed. Logs are at `/home/ali/relico-m0-run/artifact-smoke-clean.log` and `/tmp/relico-artifact-smoke.252342`.

## Corpus audit

The pinned upstream revision is `088cb5142f9f40ae41cc98c8c76788cb3878eaeb`. [features.csv](features.csv) inventories the 24 main LF files, including file hashes, lexical feature counts, expected annotation literals and candidate manual property files. Regenerate from a clean checkout of that revision.

~~~sh
python3 tests/reverse/audit_corpus.py /path/to/lf-verifier-benchmarks --out /tmp/features.csv
diff -u docs/lf-verification/features.csv /tmp/features.csv
~~~

Counts are lexical estimates, including declarations in the main reactor. They do not resolve imports, expand instances or validate C. The scanner checks revision and file hashes. It treats Election and Election2 as candidates for the same manual Election directory pending a semantic review.

- 14 annotations have `expect=true` and 10 have `expect=false`. These are upstream expectations, subject to execution and semantic alignment.
- 11 LF names match manual directories. Election2 additionally maps to the candidate Election directory. Raft and TrainDoor3–5 have manual directories without matching main LF filenames.
- Four LF rows have candidate nonempty property files, including the two Election rows sharing one file. Eight have empty property files and twelve have no candidate file. Nonempty files are not validated translations of the LF annotations.
- AircraftDoor, Election, Railroad and Raft have populated manual property files. TrainDoor5 has a bounded-sum assertion, while the TrainDoor, TrainDoor2 and TrainDoorFeedback property files are empty. Audit the source models and properties before using these as paired results.

## First implementation candidates

| Input | Reason | Main concern |
|---|---|---|
| TrainDoor | Startup and two positive delays | Original bounded-until property sampling |
| TrainDoor2 | Direct connections and multiple triggers | Coalescing and presence of both inputs |
| AircraftDoor | Small verifier smoke case | Align original property and model versions |
| TrainDoorFeedback | Feedback and logical action | Action scheduling and minimum delay |
| Factorial, Fibonacci | Timers and logical actions | C arithmetic and printf effects |
| ADASModel | Physical and logical actions | Physical environment outside initial fragment |

The initial translator should target TrainDoor and TrainDoor2. Verify a separate Sink sum invariant and a deliberately false variant. Keep the original annotations and report unsupported temporal semantics until their sampling convention is established.

## Lean toolchain

Lean 4.32.1 was installed from the official GitHub release after the default elan download failed. Published SHA-256 `57d5c062a6b4bae6fba511a1704aa124dff461c37d0fc94585637fbb7d951b50` matched. `lake build` passed with existing warnings, and `lake env lean tests/reverse/SelectorWitness.lean` passed.

## Proxy and downloads

The desktop GNOME proxy is configured for `127.0.0.1:10808`, while APT uses the HTTP proxy `http://127.0.0.1:10809/`. Both ports accepted TCP connections, but the HTTP request through 10808 timed out. A release download through 10809 succeeded and its SHA-256 matched the pinned RMC artifact. The Lean archive was obtained directly from the official GitHub release URL before the proxy audit.

For a command needing the working HTTP proxy, set `HTTPS_PROXY=http://127.0.0.1:10809` in that command's environment or use `curl --proxy http://127.0.0.1:10809`. No system proxy settings were changed.

## Scheduling evidence

See the [infrastructure audit](infrastructure-audit.md) for scheduling evidence and proof obligations. The selector witness is synthetic. The Lean witness passed. It establishes selector behavior, not reachability from a well-formed translated program.

## M0 disposition

Toolchain, existing artifact smoke, verifier smoke, corpus inventory and the synthetic selector checks passed. The selector checks demonstrate the ordering difference in the actual Lean definitions. A reachable, well-formed translated-program witness and LF runtime conformance tests remain for the scheduling implementation milestone. No reverse translator or bisimulation theorem has been implemented yet.
