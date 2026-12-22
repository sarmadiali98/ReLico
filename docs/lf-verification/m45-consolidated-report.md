# M4.5 consolidated candidate

## Decision

The bounded validation candidate is ready for a consolidated project-management review. M5 release is still blocked on the final study protocol, independent replication and the student handoff exercise. No commit or push has been made for this batch.

The design remains logical actions and timers with message-server and rebec priorities. The proposed paper concerns bounded per-artifact translation validation.

## Formal guarantees

`researchVerdictCheck` combines the translation, progress, buffer, publication and verdict checks. The executable also checks compilation and exact emitted text.

- `researchVerdictCheck_positive` establishes published source safety and safety of every reachable queried buffered commit when the target check is true.
- `publicationAll` checks all outgoing paths within a bounded suffix for a matching same-tag observation. Dead ends and faults cannot discharge the check. `publicationAll_step` exposes the step condition and `publicationAll_sound` yields a witness.
- `researchVerdictCheck_negative` establishes a reachable source snapshot with a present unequal queried value. The target search excludes missing values and faults as negative evidence.
- The axiom report is in [the clean-container evidence](m45-data/clean-container/axioms.log). The top-level theorems use standard Lean axioms including classical choice.

These statements concern the parsed source and supplied normalized graph. The general preservation and publication theorem without the bounded audit remains open. LF/C semantic fidelity, RMC execution and XML fidelity remain trusted. The Python witness is checked against the raw graph through publication. Its individual edges are not identified with the existential Lean trace.

## Execution integrity

Replay regenerates the reference and compiler output, checks hashes, re-extracts the graph, reconstructs the witness and checks report consistency. Query firing metadata distinguishes one reference run from reachable raw graph edges. The extractor checks clock origin and advancement, actor and server priorities, queue conservation, message shape and tag consistency, and keeper termination. It does not independently evaluate each newly sent payload. The Lean graph check remains the observation-level validation.

The mutation test rejected rehashed fabricated reference, witness and report files. Capacity one produced an RMC queue overflow and was rejected. Radix one on Mixed exhausted reference fuel and was rejected. Neither is a safety verdict. Run `bash evaluation/m5/boundaries.sh NEW_DIRECTORY` to reproduce these cases.

## Evidence

- A clean container built 400 Lean jobs, replayed four historical certificates, regenerated historical analysis, ran 36 Python tests and checked both fresh verdicts. It also ran and replayed three native differential fixtures. See [clean-container evidence](m45-data/clean-container/).
- The container used the locally prepared image identified in `image-id.txt` and a frozen working-tree export identified by `source-tar.sha256`. This export included uncommitted files. It was not a published revision. The source tar remains in the local temporary export directory. The final two Python regression tests and the added boundary runner were checked locally afterward. The clean tracked-revision runner still needs a run after an authorized commit.
- The local Python suite now passes 38 tests. The boundary runner passed locally. The packaged clean smoke bundles were extracted and replayed locally with both verdicts.
- The native fixtures cover action collisions, timer/startup ties, positive delay from a nonzero microstep, and multi-reactor fan-out with guarded join. [Native observations](m45-data/clean-container/native.json) compare by tag and reaction. These are individual native executions.
- The [local pilot archive](m45-data/local-pilot.tar.gz) preserves eight complete schema 2 bundles, variants, logs, raw records and environment metadata. All eight replayed after extraction. Four queries on three programs produced eight agreeing groups including warm-ups. The working tree changed during this pilot, so its timings cannot support release comparisons. An earlier attempt lacked the Z3 Java library path and was classified as a tool error.

## Remaining gates

1. Review the bounded all-path proof and its cost on larger instances. Investigate newly enqueued payload correctness or retain the explicit RMC trust boundary.
2. Freeze a per-input protocol for all 24 corpus files. The frontend screen found 20 parsed and four rejected at a 1 ns tick. Parsing alone does not imply executable eligibility. Select query semantics and limits before measuring.
3. Run the clean tracked-export workflow from an authorized revision. Preserve all failures and replay all bundles. Regenerate tables and plots.
4. Replicate on a second machine and conduct the independent student exercise. Update the claim ledger and guide with results.

See [the claim ledger](claim-evidence.md), [M5 protocol](m5-protocol.md) and [remaining roadmap](remaining-roadmap.md). A student can draft the scoped method and proof sections now. Final evaluation claims and independent paper readiness remain unverified.

## Review corrections

The study validator now binds recorded verdicts and native observations to
replayed bundles and retained logs. Query replay checks the complete property,
result identity and the query graph against the complete graph. A truncated
query may end immediately before a violating transition. The validator checks
that transition in the complete graph. New runs retain generated UCLID files.
Warm-ups are excluded from timing eligibility. The input decision inventory
records the remaining per-input protocol work.

The archived mutation regression `python3 tests/reverse/mutate_study.py`
rejects changed verdicts, substituted bundles, native observations, duplicate
records and missing records. Both archived smoke verdicts and all eight pilot
groups were replayed after the correction. A final comprehensive protocol
remains open. The decision inventory deliberately leaves unselected queries
pending. A fresh study with the new UCLID capture and a clean tracked revision
still needs to be run.
