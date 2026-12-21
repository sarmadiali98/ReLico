# M2 bounded compiler validation

This report describes the M2 scope. The [M3 report](m3-report.md) documents subsequent extensions.

M2 provides an executable LF-to-Timed-Rebeca compiler and a Lean-proved, per-model translation validator. A model is accepted by the verification workflow only after the complete RMC graph passes the validator. The theorem covers the supported bounded fragment and the structured observations defined below.

## Result

The validator establishes two-way weak bisimulation between the LF transition system and the projected graph of the emitted Rebeca model. It also checks a decreasing rank for internal steps on both sides. Safety queries over published observations transfer in both directions.

The theorem is conditional on the fidelity of the RMC graph and its XML adapter. The LF/C parser, the RMC toolchain and its timing compatibility patch remain trusted components. There is no Lean proof of the LF runtime, C compiler, RMC, or the complete Rebeca language. The compiler is validated per artifact rather than proved correct for every possible program without running the validator.

## Algorithm

1. [The frontend](../../tools/reverse/lf_frontend.py) parses flat C-target LF, resolves IDs and retains source locations. [The Lean checker](../../Relico/Reverse/Validate.lean) checks ownership, types, interfaces, unique writers and dependency cycles.
2. [The compiler](../../Relico/Reverse/Rebeca.lean) emits one rebec per reactor, prioritized ingress and reaction servers, bounded logical-action calendars, and a sticky query flag. [The priority plan](../../Relico/Reverse/PriorityPlan.lean) encodes tags as `t*B+m`.
3. RMC checks the requested query and exports a separate complete graph using a true assertion. The XML adapter records each actor commit's tag, reaction and local state. It rejects unknown message servers and any fault flag.
4. [SourceExplorer](../../Relico/Reverse/SourceExplorer.lean) enumerates every ready source reaction and the calendar transitions. Its reaction rules are proved sound and complete against the declarative source step. [TargetExplorer](../../Relico/Reverse/TargetExplorer.lean) independently projects the RMC transitions to the same tag observations. A terminal keeper self-loop is collapsed only after checking that the node has exclusively spin self-loops.
5. Python proposes a relation and internal-step ranks. [FiniteBisim](../../Relico/Reverse/FiniteBisim.lean) checks both directions of weak matching. [FiniteExplorer](../../Relico/Reverse/FiniteExplorer.lean) checks graph closure and proves that the finite certificate implies bisimulation of the underlying successor systems. Truncated exploration, faults, stuck states and internal cycles are rejected.
6. [ValidatedCompiler](../../Relico/Reverse/ValidatedCompiler.lean) combines compilation and validation. The driver reconstructs the graphs in Lean, checks the certificate, and compares the emitted model and property byte-for-byte with the compiler output. The separate Lean safety check must agree with the RMC verdict.

## Observations and scope

A visible label is a logical tag and a declaration-ordered list of fired reaction IDs with the owning reactor's state immediately after each reaction. Independent reaction orders at the same tag are normalized. Internal processing, ingress, time advancement and tags without firings are hidden. Faults are distinct from normal labels.

The query selects one reaction and a state of its instance. It checks that state after every invocation of the reaction. Queries with no invocation hold vacuously. Original LF bounded-until annotations are retained as metadata and are not translated. Physical actions, timers, hierarchy, external input and arbitrary C remain outside the supported fragment.

The horizon is inclusive. The caller supplies the tick, radix and mailbox capacity. Action calendars are limited to 256 slots. Source and target exploration each have a 5,000-state limit. A bound failure or incomplete RMC run cannot produce a certified result.

## Proof ledger

| Theorem | Claim |
|---|---|
| [compileValidated_sound](../../Relico/Reverse/ValidatedCompiler.lean) | Successful validation returns the compiler output and a two-way weak correspondence with the projected RMC graph |
| [validated_source_progress and validated_target_progress](../../Relico/Reverse/ValidatedCompiler.lean) | A checked rank bounds every internal path in the represented systems |
| [checked_safety_reflection](../../Relico/Reverse/ValidatedCompiler.lean) | A successful target observation safety check implies source query safety |
| [validateBoth_sound](../../Relico/Reverse/FiniteExplorer.lean) | Closed finite graphs and a checked relation induce weak matching in both directions |
| [tagObservation_safe](../../Relico/Reverse/Transfer.lean) | Local-state normalization preserves a well-owned source query |
| [sourceNext_reaction_sound and sourceNext_reaction_complete](../../Relico/Reverse/SourceExplorer.lean) | Successful reaction transitions agree with the declarative source rule |

The earlier [ordering](../../Relico/Reverse/OrderProof.lean), [dispatch](../../Relico/Reverse/DispatchProof.lean) and [monitor](../../Relico/Reverse/MonitorProof.lean) lemmas remain available. The validation theorem avoids assuming that the priority plan alone establishes actor scheduling correctness.

## Trusted boundary

The certificate proves a property of the graph actually supplied to Lean. The workflow obtains that graph from RMC run on the generated model. Correctness and completeness of RMC's exported transition system, its XML extraction, and the timing patch are external assumptions. A graph from another model would invalidate that connection. The driver retains the generated model, both RMC runs, raw graph, certificate and logs for audit.

The pinned RMC 2.14 jar drops timed suffix expressions in its bundled listener. [The compatibility patch](../../tools/reverse/RmcTimedListenerPatch.java) restores them in a shadow class. A timing probe checks two distinct generated arrival delays before verification. The original jar remains unchanged.

## Reproduce

Use the pinned Lean toolchain, Python 3, Java and javac (tested with Java 17), and a C++ compiler. Obtain RMC 2.14 as described in the [M0 report](m0-report.md). Its SHA-256 is `a39112046d99e0895cf47f890242ace21db896e609f7eef86751a0d416d477f5`.

~~~sh
git clone https://github.com/lf-lang/lf-verifier-benchmarks /tmp/lf-verifier-benchmarks
git -C /tmp/lf-verifier-benchmarks checkout 088cb5142f9f40ae41cc98c8c76788cb3878eaeb
lake build Relico.Reverse.ValidatedCompiler Relico.Reverse.OrderProof Relico.Reverse.MonitorProof
lake env lean tests/reverse/SchedulerTests.lean
lake env lean tests/reverse/CertificateTests.lean
python3 -m unittest discover -s tests/reverse -p 'test_*.py' -v
python3 tests/reverse/run_m2.py --bench-root /tmp/lf-verifier-benchmarks \
  --rmc-jar /path/to/rmc-2.14.jar --out /tmp/relico-m2-results
~~~

For one query

~~~sh
python3 tools/reverse/relico_lf.py /tmp/lf-verifier-benchmarks/benchmarks/src/TrainDoor2.lf \
  --tick-ns 1000000000 --horizon 1 --radix 8 --on s:0 --state s.sum \
  --equals 3 --rmc-jar /path/to/rmc-2.14.jar --verify --out /tmp/relico-sink
~~~

Omit `--verify` for translation only. Verification retains `bisim-certificate.json`, `raw-target.json`, the complete RMC graph and logs. A failed query produces `witness.json` after reference comparison. Tool errors and rejected certificates produce `failure.json`.

## Integration cases

The runner checks the upstream revision and hashes. TrainDoor and TrainDoor2 are unmodified. The other inputs are local fixtures.

| Input | Query | Expected |
|---|---|---|
| TrainDoor | after `t:0`, `t.received = 1` | Satisfied |
| TrainDoor2 | after `s:0`, `s.sum = 3` | Satisfied |
| TrainDoor2 | after `s:0`, `s.sum = 4` | Violation |
| LogicalActionCheck | after `w:2`, `w.total = 3` | Satisfied |
| LogicalAction | after `w:1`, `w.total = 3` | Violation |
| Presence | after `c:0`, `c.result = 1` | Satisfied |

The integration runner requires a new output directory. The [certified results](m2-results/summary.json) cover six cases, with four satisfied queries and two replayed violations. The [sink-pass certificate bundle](m2-results/sink-pass/certificate/) can be checked without rerunning RMC.

~~~sh
b=docs/lf-verification/m2-results/sink-pass/certificate
lake env lean --run tools/reverse/CheckBisim.lean \
  "$b/program.json" "$b/config.json" "$b/query.json" \
  "$b/model.rebeca" "$b/model.property" "$b/raw-target.json" \
  "$b/bisim-certificate.json"
~~~

This replay checks the supplied graph and compiler output. Re-run the integration workflow to regenerate the graph from RMC. The original bounded-until properties and the larger corpus remain future evaluation work.
