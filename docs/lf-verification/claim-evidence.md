# Claim and evidence ledger

This ledger describes the current executable acceptance boundary. It is a guide to statements in Lean and evidence in the repository. Inspect the declarations for full hypotheses before quoting a theorem.

| Claim | Evidence | Boundary |
|---|---|---|
| Accepted finite systems weakly match in both directions | `translationCheck_sound`, `compileValidated_sound`, `FiniteExplorer.validateBoth_sound` | Parsed program and supplied normalized graph; finite closure and candidate relation checked |
| Consecutive silent steps have a rank bound | `validated_source_progress`, `validated_target_progress` | Represented states and accepted rank checks; no real-time or general liveness guarantee |
| A successful query check covers published source labels | `checked_safety_reflection` | Accepted translation check and true target safety check |
| Every reachable buffered queried commit has a same-tag publication witness with the same queried value | `publicationSearch_sound`, `publicationAudit_sound`, `reachableCommit_safe` | The audit checks every outgoing path within a bounded suffix. `publicationAll_step` exposes the step condition and `publicationAll_sound` derives a publication witness. This is a per-instance check |
| Positive verdict covers reachable successful queried commits | `researchVerdictCheck_positive` | Successful research verdict check and true target safety check; reachability in the source model |
| Negative verdict entails a reachable source snapshot with a present unequal value | `researchVerdictCheck_negative`, `badObservationB_sound`, `violationSearch_sound` | Successful verdict check and false target safety check. Missing values and faults do not count as violations |
| Generated model and property match the checked compiler output | `tools/reverse/CheckBisim.lean`, `compileValidated` | Executable string comparison. The supplied RMC graph is not proved to be the semantics of this text |
| Reference and witness evidence can be reconstructed | `tools/reverse/replay_bundle.py`, `mutate_bundle.py` | Replays the Lean checker and regenerates the reference. Checksums do not authenticate RMC execution |
| Selected native scheduling examples agree | `tests/reverse/differential_scheduling.py --verify`, `fixtures/FanoutJoin.lf` | One native run per fixture, comparing by tag and reaction. A checked TR certificate is also replayed |
| Historical timings describe selected workloads | `m4-data/paired/raw.json`, `m4-data/analysis/` | Four queries on three programs. Exploratory measurements on one host, conditioned on alignment |

## Trusted boundaries

The LF/C frontend, its supported syntax and arithmetic, the correspondence of our source semantics to native LF, RMC and the timed-listener patch, XML export completeness and fidelity, and the executable toolchain remain trusted. The queue checks validate dispatch eligibility, priority, conservation of pending messages, clock advance and keeper shape. They do not independently execute every generated message-server body or prove the values of newly enqueued messages. The Lean checker validates a supplied graph against the source model, not an arbitrary native LF program. The Python witness path is independently recomputed on replay; the Lean negative theorem establishes existence of a source violation, not identity with each Python edge.

The generated model uses logical actions, timers, message-server priorities and rebec priorities. Physical actions and arbitrary C are outside scope. The model uses bounded integer and tag representations. Resource exhaustion is an error, never a proof of safety. Bounded per-artifact validation is the scientific claim. Unconditional compiler correctness, native LF equivalence and performance superiority remain unproved.

## Audit commands

~~~bash
lake env lean tests/reverse/ResearchAuditTests.lean
lake build
bash tests/reverse/replay_historical.sh
python3 -m unittest discover -s tests/reverse -p 'test_*.py'
~~~

The Lean axiom report uses the standard `propext`, `Quot.sound` and, for the top-level verdict theorems, `Classical.choice`. Inspect the output after any proof change.

Study reporting additionally checks recorded outcomes against replayed
bundles and retained logs through `evaluation/m5/validate.py`. The check
establishes consistency of supplied evidence. Tool provenance and the
semantics of generated UCLID and RMC remain trusted.

## M5 clean study

The [clean study report](m5-final-report.md) and
[analysis](m5-data/analysis/) support agreement for ten selected inputs and
their custom bounded queries. The [archive](m5-data/clean-study.tar.gz) binds
all 40 groups to their retained evidence. The
[independent replication](m5-data/replication/comparison.json) matched all
logical outcomes and native observations on a second host. Timings remain
host-specific. The earlier working-study measurements remain historical.
