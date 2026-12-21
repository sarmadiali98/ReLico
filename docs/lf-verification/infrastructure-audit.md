# Infrastructure audit for LF verification

## Component map

| Existing component | Use | Work required |
|---|---|---|
| `Relico/LF/GeneralSyntax.lean` | Reuse types, values, expressions and statements selectively | Add direct connections, general LF triggers and tag semantics as needed. Its current AST describes generated C++-target LF and requires delayed connections |
| `Relico/LF/GeneralRuntime.lean`, `GeneralSemantics.lean`, `Scheduling.lean` | Reference for tags, queues and execution | Define an independent source LF semantics. Existing semantics was designed for generated LF and selects equal tags by queue position |
| `Relico/LF/GeneralEvaluation.lean` | Candidate expression evaluator | Check integer ranges, overflow, evaluation order and C target behavior before reuse |
| `Relico/DTR/GeneralSyntax.lean` | Candidate target AST | Extend only where scheduler code needs constructs absent from the current DTR fragment |
| `Relico/DTR/GeneralRuntime.lean`, `GeneralSemantics.lean`, `GeneralActorSelection.lean` | Target execution semantics | Model emitted message servers, actor priorities and target queue behavior. Prove priority ordering and target execution progress |
| `Relico/Translation/GeneralBasic.lean`, `GeneralRouting.lean` | Forward translation patterns | Reuse naming and routing ideas. Implement a separate LF-to-DTR compiler |
| `Relico/Frontend/GeneralDecoder.lean`, `GeneralSchema.lean`, `GeneralElaborator.lean` | Decoder and diagnostics patterns | Existing input is Rebeca-derived JSON. Add a pinned LF parser adapter and separate schema |
| `Relico/LF/GeneralCppPrinter.lean` | LF output and runtime comparison | Add Rebeca serialization for the target; validate emitted text against the external parser |
| `Relico/Common/WeakTransition.lean`, `WeakExecution.lean` | Generic weak steps and traces | Reuse definitions, instantiate fresh labels and prove both directions |
| `Relico/Correctness/GeneralLabelWeakBisimulation.lean`, `GeneralWeakBisimulation.lean` | Proof organization | Existing theorem is conditional and forward-oriented. Do not reuse its correspondence as an unconditional theorem |
| `Relico/Tests/GeneralActorSelection.lean`, `GeneralSemantics.lean` | Existing selector regression pins | Add reverse-specific scheduling and collision cases |
| `frontend/java-bridge/`, `frontend/lean-bridge/` | Build and interchange patterns | Existing bridge parses Rebeca. Add LF input independently |
| `Relico/Benchmark/GeneralArtifactExporter.lean`, `verifier-benchmarks/`, `tools/relico_bench.py` | Artifact and experiment infrastructure | Add RMC and LF adapters, verdict normalization and a separate reverse registry |

## Scheduling finding

The source selector in the forward pipeline orders ready actors by arrival and then by actor priority. The LF selector compares tags and retains the first event on a tie. Existing pins in `Relico/Tests/GeneralActorSelection.lean` and `Relico/Tests/GeneralSemantics.lean` exercise these independently.

`tests/reverse/SelectorWitness.lean` proposes a combined value-level check using the actual selectors. At time 4 the synthetic source chooses fast (priority 1) over plain (no priority), while the target queue [plain, fast] selects plain at tag (4,0). Reversing the target queue selects fast. This is a selector discrepancy on synthetic states with no classes or reactors declared. It does not establish reachability from a well-formed translated program. The original F76 finding and its partial-quotient decision are recorded in [decision 0042](../decisions/0042-within-tag-partial-quotient.md).

Run from the root after installing the pinned toolchain:

~~~sh
lake build
lake env lean tests/reverse/SelectorWitness.lean
lake build RelicoTests
~~~

The pinned Lean 4.32.1 archive was downloaded directly from the official GitHub release and checked against the published SHA-256. `lake build` and `lake env lean tests/reverse/SelectorWitness.lean` both passed. The witness checks synthetic selector inputs, with the reachability limitation above.

## Reverse-direction obligations

1. Decide whether labels expose full tag snapshots or individual reaction firings. Prove same-tag ordering and coalescing for that choice.
2. Prove that dependency ordering respects port reads and local reaction declaration order. Check that independent steps commute including future event effects.
3. Prove that prioritized ingress and reaction servers group equal-tag deliveries, preserve values and presence, and process each enabled reaction once.
4. Prove storage bounds, minimum-tag selection, delay arithmetic and absence of hidden divergence.
5. Relate intermediate target instructions to source boundaries in both directions. State reachability and well-formedness hypotheses explicitly.
6. Prove monitor correctness separately from trace correspondence. Check original LF property sampling against the chosen observations.
7. Test actual LF and RMC execution for conformance. The parsers, printers and external runtimes remain outside the Lean theorem unless separately verified.

## Next implementation slice

Build the pinned toolchain and run the existing selector tests first. Then model TrainDoor2 with a direct connection and two simultaneous inputs to Sink. Compare its tags and sum against the reference interpreter and emitted Rebeca. Add a failing sum predicate and decode the RMC witness. Keep any unsupported syntax and unverified assumptions visible in the report.
