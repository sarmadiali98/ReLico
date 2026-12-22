# M4.5 corrective work

**Status — partial. M5 release and unsupervised paper handoff remain blocked.** The changes below improve the executable boundary and evidence. They do not establish unconditional correctness of LF-to-TR compilation. Read the [student guide](research-guide.md) for the proposed paper and the [M4 report](m4-report.md) for historical measurements.

## Frontend regression

The historical frontend interpreted C `010` as decimal 10. Native C interprets it as octal 8. The old graph certificate could accept the wrong parsed program. The current frontend rejects this literal, leading-zero C scheduling offsets, decrement tokens, out-of-scope locals and self-initializers without an outer binding. It separates timer names from schedulable actions.

```bash
python3 tools/reverse/lf_frontend.py tests/reverse/fixtures/Octal.lf --out /tmp/octal --tick-ns 1
# Expected nonzero exit and diagnostic for 010
python3 -m unittest discover -s tests/reverse
```

The parser supports a deliberately small syntax. C arithmetic overflow, integer promotions, evaluation order, LF runtime details and all accepted grammar forms still require a formal or differential correspondence argument. The frontend is trusted. Do not infer full C or LF conformance from these regressions.

## Evidence and replay

```bash
lake build
base=$(mktemp -d)
git clone https://github.com/lf-lang/lf-verifier-benchmarks "$base/bench"
git -C "$base/bench" checkout 088cb5142f9f40ae41cc98c8c76788cb3878eaeb
python3 tools/reverse/relico_lf.py "$base/bench/benchmarks/src/TrainDoor2.lf" \
  --out "$base/check" --tick-ns 1000000000 --horizon 1 --radix 4 \
  --on s:0 --state s.sum --equals 4 --verify
python3 tools/reverse/replay_bundle.py "$base/check"
cat "$base/check/witness.json"
```

Install the pinned dependencies described in [M0](m0-report.md) and [M2](m2-report.md) first. A successful process exit can report a violated query. The witness now retains edge indices for a reachable failing commit in the complete extracted graph. It is a graph witness. Its fidelity to native LF depends on the frontend and semantic correspondence. It does not reconstruct an independently executed LF trace. Replay checks hashes, source reparsing, graph extraction and the Lean checker. Hashes detect changes relative to the manifest and do not authenticate an RMC run. Preserve full bundles for independent reruns.

## Finding checklist

| Finding | Change and evidence | Remaining work |
|---|---|---|
| C literal, token and scope errors | `lf_frontend.py`, `test_m45.py`, Octal fixture | Differential grammar, typing, arithmetic bounds and runtime tests |
| Timer versus action | Separate frontend symbol kinds; regression rejects timer value access | Audit timer source and effect rules against pinned LF |
| Graph provenance | `certify.py`, `manifest.json`, `replay_bundle.py` check initial ID, required fault fields, synchronized clocks, time-edge deltas, commit tags, hashes and re-extraction | RMC execution remains trusted; elapsed time, queue, keeper and dispatch refinement need independent validation |
| Partial counterexample | `violating_path` traverses actual extracted edges; unreachable commits rejected | Prove projected raw path correspondence to concrete source execution and preserve source spans and values |
| Safety observation | `Transfer.commitsSafe_of_labelSafe` proves reflection given explicit coverage and value agreement | Establish coverage, uniqueness and ownership for reachable source commits; connect monitor and raw safety to checked theorem |
| Progress | Existing `validated_source_progress` and `validated_target_progress` bound consecutive silent steps | No liveness, deadlock or physical-time guarantee. Prove bounded completion and terminal fidelity separately |
| Scheduling | Logical actions, message-server and actor priorities retained | Differential tests for collisions, timer/startup ties, delayed tags, feedback, capacity and integer limits remain necessary |
| LF verdict parsing | `study.py:lf_verdict` requires consistent counts and a unique verdict; regression covers contradictory output | Audit exit codes and diagnostics against all pinned tool versions |
| Selection and predictions | `audit_results.py` reports each recorded group including warm-ups and disagreements without prediction filtering | Existing timing analysis remains conditional on alignment; publish exclusions and redesign future study before claims |
| Workload comparability | Historical study retained unchanged | Prove matching horizons and non-vacuity, archive exact instrumented variants and generated predicates, compare manual models before ratios |
| Coverage and scalability | Historical 24-file screen and three selected programs retained | Run all eligible inputs, report denominators, censored runs, original property support and state growth |
| Reproducibility | Bundle replay and study analysis commands documented | Pin all container inputs, run a fresh frozen study and independently replicate on a second machine |
| Student handoff | [Research guide](research-guide.md) covers terminology, example, theorem mapping and paper structure | Update results after new experiments and validate the tutorial with an independent student |

## Experimental evidence

```bash
python3 evaluation/m4/audit_results.py --study docs/lf-verification/m4-data --out /tmp/m45-audit.json
python3 evaluation/m4/analyze.py --study docs/lf-verification/m4-data --out /tmp/m45-analysis
```

The archived records contain 12 measured groups and four warm-up groups. The new audit reports agreement in all 12 measured groups. These are four queries over three programs. The counts do not establish general equivalence, performance superiority or coverage of the original annotations. Historical data and plots are preserved. The original LF screen, stable execution screen and paired study have different denominators. The recorded study was exploratory and used a shared host.

## Proof boundary and paper claims

`compileValidated_sound` establishes correspondence to the supplied normalized raw graph and successful progress checks. `checked_safety_reflection` transfers a successful target safety check to published source labels. `tagObservation_member` and `commitsSafe_of_tagObservation` establish raw safety from label safety given unique commit IDs and declared reaction/state ownership. These hypotheses remain to be proved for reachable executions. The checker compares generated text and recomputes transitions in Lean. The RMC interpreter, extraction, frontend, executable execution and mathematical-to-machine arithmetic remain trusted boundaries.

A defensible paper describes bounded per-artifact translation validation under these assumptions. Describe scheduling and the fragment precisely. The mapping and priority approach have prior work in [Sirjani et al.](https://www.mdpi.com/2227-7390/8/7/1068). The [student guide](research-guide.md) lists further literature and a comparison plan. Establish novelty with a systematic related-work comparison before making priority claims.

## Release gates

- [x] Reject the reproduced octal counterexample and test common scope errors.
- [x] Retain a reachable extracted graph witness and test rejection of unreachable commits.
- [x] Check bundle integrity and re-extract before certificate replay.
- [ ] Prove reachable observation coverage, negative-result transfer and concrete target semantics.
- [ ] Validate real clock and queue behavior and differential scheduling against pinned LF.
- [ ] Freeze and rerun a comprehensive comparable study with complete exclusions and tool provenance.
- [ ] Verify installation from a clean release export and replicate on a second machine.
- [ ] Have a student independently reproduce a result, explain its assumptions and draft the paper.

The student can start a scoped draft using the guide. Claims about arbitrary LF programs, full compiler correctness or release-ready reproducibility remain unsupported.

## Local validation record

The full Lake build completed with 399 jobs. All four Lean test files and 27 Python tests passed. A fresh TrainDoor2 run at tick 1 s, horizon 1 and radix 4 produced accepted certificates for both queries. Bundle replay returned true for sum 3 and false for sum 4. Both used the installed RMC 2.14 and Java 17 toolchain. The runs were local and their temporary output directories are outside the repository. These checks do not constitute independent release replication.

## Earlier proof and scheduling checkpoint

`Transfer.tagObservation_member` proves that a unique raw commit for a declared reaction appears in the published snapshot. `commitsSafe_of_tagObservation` uses that result and `lookup_localFields` to reflect label safety to raw commits. The theorem requires uniqueness and declaration/ownership hypotheses. An induction establishing these for all reachable source states is still open.

The RMC extractor now checks that actor clocks agree, time edges advance by their recorded delta, message edges preserve the clock, and reaction tags encode the observed clock within bounds. Synthetic delay and tag mutations are tested in `test_graph_clocks.py`. Queue selection and keeper termination still require independent semantic checks.

Run `python3 tests/reverse/differential_action.py` with `lfc` installed. The native LogicalAction fixture and source interpreter both produced (1 s, 0, 1) and (1 s, 1, 3). This checks one collision scenario and one execution. It does not establish scheduler equivalence.

This is a useful point for an independent Astra review of the proof premises, clock checks and differential harness. Further work should establish reachable invariants and test additional scheduling cases before release.

## Response to independent review

The review identified a source parsing failure and gaps in evidence replay. The following changes address the reproduced cases.

- `lf_frontend.py` rejects backslashes and trigraph markers in reaction bodies before tokenization. This conservatively excludes C line splicing and escapes. See `tests/reverse/fixtures/Splice.lf` and `test_review_fixes.py`.
- `ReachableAudit.lean` defines finite reachability and proves `reachableBufferCheck_sound`. The checker enforces this audit over the closed source state list. It checks unique buffered IDs, membership in declared reactions, disjointness from remaining IDs and ownership and lookup for the queried state. This is a bounded checked invariant. Preservation by every source step and eventual publication have yet to be proved.
- `certify.py` checks actor membership, source queue eligibility for dispatched messages, execution times, clock deltas, and keeper boundary and queue shape. It does not prove full priority selection or message argument fidelity. These remain trusted.
- Schema 2 manifests include final report, conditional witness, reference and query-run XML. `replay_bundle.py` checks consistency and recomputes the deterministic raw graph witness. It checks the Lean result against the query verdict. Hashes provide integrity relative to the manifest, with RMC execution still trusted. Schema 1 bundles require regeneration for this replay.
- Reports include `referenceQueryFirings` and `referenceQueryVacuous` for one reference execution. These fields do not establish global non-vacuity.
- The LF verdict parser rejects unexpected fatal summaries. Historical measurements remain unchanged.

Local validation included 30 Python tests, successful fresh TrainDoor2 queries for 3 and 4, and a vacuous query with zero reference firings. All three replayed. A rehashed contradictory report was rejected. Full scheduling refinement, publication and negative-result transfer, broader native differential testing and independent replication remain open.

## Scheduling comparison and proof checkpoint

The new `completedBuffer_publication` theorem establishes the label of a successful outgoing step from a completed buffer. It assumes a successful destination. Preservation and eventual completion remain open. The native differential harness now compares all reaction IDs, tags and state values for the LogicalAction and Mixed fixtures. The optional `--verify` also checks and replays TR certificates. These fixtures have one reactor and one integer state, and the harness currently compares a single native execution with one reference execution.

Run `python3 tests/reverse/differential_scheduling.py --verify` with the M4 tools installed. Both fixtures matched and their certificates replayed locally. The remaining tasks are tracked in the [roadmap](remaining-roadmap.md).

## Consolidated corrective batch

The checker now enforces `researchVerdictCheck`. Its positive theorem covers reachable queried buffered commits using a bounded same-tag publication audit over all outgoing paths. Its negative theorem establishes a reachable published snapshot with a present unequal value. This is a checked per-instance obligation. The general preservation and publication theorem without the bounded audit remains open.

Replay regenerates the reference and compiler output, checks graph-wide firing metadata and reconstructs a witness through the publication edge. The extractor checks queue contents, dispatch priorities, message argument shape and tag consistency, queue conservation and earliest time advancement. Newly enqueued payload values and RMC execution still depend on trusted tool behavior.

The native differential suite includes a multi-reactor fan-out and guarded join. The study runner retains complete per-run bundles and classifies outcomes independently of predictions. See the [claim ledger](claim-evidence.md), [M5 protocol](m5-protocol.md) and [remaining roadmap](remaining-roadmap.md).

The historical measurements remain unchanged. The new frontend screen is not a final eligibility assessment. The clean export, full final evaluation, independent replication and student exercise remain release gates.
