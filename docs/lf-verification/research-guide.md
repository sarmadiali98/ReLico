# Writing the LF → Timed Rebeca paper

Start with the [consolidated audit](m45-consolidated-report.md). Work from the repository root. Write the results and limitations first and write the abstract last. Treat the M0–M4 reports as records of development. When they conflict with the code or a reproduced result, cite the narrower result and log the discrepancy.

Read the [translator algorithm and code map](../../tools/reverse/README.md) for the full pipeline and proof-file guide.

## The question

Can we turn a closed LF model into a prioritized actor model, and check for each bounded instance whether the two systems allow the same published observations? Why bother if native execution is faster? Native execution shows one run. The validator attempts to account for every represented scheduling choice, detect extra or missing observations and transfer a selected invariant. Its cost and limited coverage are part of the result. The source checker also explores the LF graph, so demonstrate the additional benefit of RMC before claiming that it makes verification cheaper.

A **reactor** owns state and runs reactions when triggers are present. A **tag** is a logical time and a microstep ordered lexicographically. A direct wire preserves both. An explicit zero delay advances the microstep. A positive delay advances time and resets the microstep. A **rebec** owns a mailbox and executes a message server when a selected message is dispatched. A **transition system** contains states and labeled edges. A **safety query** forbids a bad observation. It holds vacuously when the selected reaction never fires. Always report the firing count.

## First lab

Start with the [Docker artifact instructions](artifact.md). Build the image,
run `replay` and `demo`, and inspect the mounted results. The demo checks a
satisfied and a violated query. Compare their reports and the negative witness.
The archived study includes 40 groups. Its replay validates evidence and
regenerates the figures without rerunning timed experiments.

For a new model, mount its directory and a fresh output directory into the
image. Build the checker before invoking the translator.

~~~bash
mkdir -p new-results
docker run --rm --network none -v "$PWD:/work:ro" -v "$PWD/new-results:/results" \
  relico-artifact bash -c '
    python3 tools/reverse/relico_lf.py /opt/bench/benchmarks/src/TrainDoor2.lf \
      --tick-ns 1000000000 --horizon 1 --radix 4 --on s:0 --state s.sum \
      --equals 4 --verify --rmc-jar "$RELICO_M4_RMC" --out /results/example
    python3 tools/reverse/replay_bundle.py /results/example
  '
~~~

A rejected certificate supplies no verification result. Reference firing
counts describe one execution. A zero queried count indicates a vacuous
reference result. Inspect the query, model, reference and report together.
For a tool failure inspect the logs in the output directory. Never turn a
timeout, tool error or truncated search into a logical verdict.

## Draw the running example

Use [the generated model](m4-data/paired/TrainDoor2-3/artifacts/model.rebeca) and [the reference trace](m4-data/paired/TrainDoor2-3/artifacts/reference.json). Tick length is one second, radix B is four and the inclusive horizon is one tick.

~~~text
(0,0)  controller react0
          ├── 1 after 1 s ──► train react1 ────► in6 ──┐
          └── 2 after 1 s ──► door  react2 ────► in7 ──┤
(1,0)                                                  └──► sink react3 once
                                                            s.sum = 1 + 2
~~~

1. Parse declarations, assign IDs and validate typed reads, effects and connection ownership. Compute reaction order from local declaration order and direct data dependencies. Topologically order owners separately.
2. In this instance controller, train, door and sink have actor priorities 1 through 4. Smaller numbers have precedence. Inside each actor ingress priority is 1 and reactions use priorities from 2 upward. These are separate choices. The train and door can appear in either order in the LF exploration. Publication uses declaration order, so do not claim equality of dispatch sequences.
3. Encode a tag as tB+m with m below B. A positive delay d takes dB−m encoded units. From (0,2) to (1,0) the delay is 2. From startup each delayed message takes 4. At the sink both input handlers store the values, and the q3 bit avoids a second enqueue. Ingress precedes react3. The monitor sets bad for expected 4 and leaves it clear for 3. The later keeper spin is normalized away.
4. Break one wire by adding an explicit zero delay after the producer. Predict why the unguarded sum now tries to read an absent input. Distinguish a rejected execution from an invariant violation.

## Walk the proof backwards

Read [ValidatedCompiler](../../Relico/Reverse/ValidatedCompiler.lean) first. Let S denote sourceNext, T denote targetNext over the supplied graph and R denote Paired. If the validated compiler returns successfully, the initial pair is in R. From any related pair, every single S edge must be matched on T and vice versa, reaching another related pair. A silent edge may be matched by zero or more silent edges. A visible edge requires exactly one identical visible label surrounded by silent edges. The label contains a tag and declaration-ordered reaction IDs with owner-local post-reaction stores. Empty firing tags, queue operations and clock edges are hidden. Thus the result concerns observations under this projection.

| Claim to explain | Inspect under Relico/Reverse | Conditions to state |
|---|---|---|
| Successful reaction edges implement the declared ready-step rule | SourceExplorer.sourceNext_reaction_sound and sourceNext_reaction_complete, Specification.SourceStep | Shared runReaction primitive, successful edges, no independent proof of C semantics |
| Tag encoding preserves strict order and is injective on bounded microsteps | PriorityPlan.tag_encoding_strict and tag_encoding_injective, encoded_positive_delay | Supply microstep bounds and distinguish mathematical integers from generated arithmetic |
| Topological priorities respect dependency edges | OrderProof.planned_actor_priority | Valid priority plan and theorem premises. Actual RMC dispatch is external |
| A checked pair relation matches weak steps both ways | FiniteBisim.check_sound, FiniteExplorer.validateBoth_sound | Closure and initial pairing are added at the explorer layer. An empty relation alone proves nothing about startup |
| Successful validated compilation yields correspondence | ValidatedCompiler.compileValidated_sound | Raw graph, candidate relation, fuel and ranks supplied. Text-to-graph fidelity trusted |
| Silent paths have bounded length | validated_source_progress and validated_target_progress | Checked ranks and represented start. Normalized systems only |
| Safety transfers between published traces | Transfer.trace_transfer, validated_safety, validated_safety_reflection and checked_safety_reflection | The last theorem assumes translationCheck and a true executable safety check. Transfer.commitsSafe_of_tagObservation additionally requires unique IDs and declared ownership. ReachableAudit.reachableBufferCheck_sound establishes checked buffer invariants for represented reachable states. The newer research verdict check establishes bounded publication and negative-result transfer. See the claim ledger for exact conditions |
| A sticky flag records an abstract violation | MonitorProof.monitor_exact | Abstract commit list. See review for the missing executable link |
| These four queries gave the recorded outcomes | [Matrix](m4-data/analysis/verdict-matrix.csv), [raw records](m4-data/paired/raw.json), [logs](m4-data/logs.tar.gz) | Three distinct programs, selected predicates, one instrumented reaction per case, bounded runs |

The names above use filenames for navigation. To see actual namespaces and hypotheses, save this example as a temporary Lean file and run `lake env lean /path/to/file.lean`.

~~~lean
import Relico.Reverse.ValidatedCompiler
open Relico.Reverse
#print compileValidated_sound
#print checked_safety_reflection
#print axioms compileValidated_sound
#print axioms checked_safety_reflection
~~~

Python proposes R by deleting pairs that fail either direction until stable. Lean rebuilds the two successor graphs and checks closure, matching, initial states and silent ranks. This separation means a poor candidate can prevent acceptance. It cannot justify a false relation under the checked definitions. Parsing and graph extraction can still change the systems being related. The native checker executes Lean code. The shipped JSON is input to that executable, not a standalone kernel proof of a particular LF file.

## Section-by-section writing plan

| Section | Write and demonstrate |
|---|---|
| Introduction | State the problem with two simultaneous inputs. Pose questions about preservation, practical coverage and verification cost. State exactly which artifacts are automated. |
| Background | Explain logical time, actors, weak steps and safety using the diagram. Distinguish a physical door from a logical state variable. |
| Related work | Compare translation direction, source fragment, observation granularity, tool, proof boundary and degree of automation using the sources below. |
| Language and algorithm | Give a grammar table from Syntax and Validate, a rejection example and the scheduling steps above. Explain collision deferral, one-shot and periodic timers, and the owner-cycle restriction. |
| Correctness | Define S, T, R and the label. Show both matching clauses, closure and rank arguments. State assumptions in the theorem paragraph. Include the historical octal counterexample and its rejection. |
| Implementation | Trace one ID from LF through JSON, generated server, raw edge, published label and property. Explain the Java patch and its probe. |
| Evaluation | Use [M4](m4-report.md) and report all denominators. Explain the two sink mutations, timer case and TrafficLight. Separate setup, elapsed times and RSS. Cite the exact CSV rows and show exclusions. |
| Discussion and threats | Address selection bias, bounded horizons, legacy syntax normalization, missing manual alignments, graph provenance, trust in checker execution and the cost of enumerating source choices. |
| Conclusion and artifact appendix | Answer each question at the demonstrated scope. Include the exact release revision, environment, commands and limitations. Leave unsupported claims out of the abstract. |

### Literature and novelty

The plausible contribution is the combination of an executable LF/C-fragment priority backend, explicit tag-level projection and machine-checked per-instance validation against RMC exports. Establish priority through a systematic search before claiming a first. Keep a dated table of search terms, included papers, versions and differences.

- [Sirjani, Lee and Khamespanah, Verification of Cyberphysical Systems](https://www.mdpi.com/2227-7390/8/7/1068), especially sections 4–5, already discuss the mapping, priorities and observation granularity. Explain what automation and checked evidence add.
- [Towards Building Verifiable CPS using Lingua Franca](https://people.eecs.berkeley.edu/~sseshia/pubdir/lfverifier-tecs23.pdf) motivates the Uclid5 baseline. Compare complete thresholds, supported C expressions, properties and sampling.
- [Reactor model Lean development](https://github.com/lf-lang/reactor-model) provides an independent semantics reference. Investigate whether the ready-step and timer rules refine that model.
- [Efficient Verification of Lingua Franca Programs](https://link.springer.com/chapter/10.1007/978-3-032-22749-2_2) gives a rewriting-logic comparison. Investigate overlapping programs and property classes before claiming broader coverage.
- [Timed Actors and Their Formal Verification](https://arxiv.org/abs/2309.07302) provides target background. Compare the exact RMC version and transition semantics. Study classical translation validation, divergence-sensitive weak bisimulation and certifying model checking separately.
- Check [LF actions](https://www.lf-lang.org/docs/writing-reactors/actions/) and [timers](https://www.lf-lang.org/docs/writing-reactors/time-and-timers/) against the pinned runtime. Record discrepancies between current documentation and historical binaries.

**Independent writing test.** Regenerate a figure, justify one table cell from raw records, explain why the sink fires once, identify the precise type of checked_safety_reflection, and demonstrate why a parser error could pass the graph checker before the fix. If any step requires unpublished knowledge, record it as an artifact defect before circulating the draft.

## Replay the archived certificates

The historical M4 bundles predate schema 2 manifests. Replay their certificates directly after building the checker.

~~~bash
lake build
for c in TrainDoor2-3 TrainDoor2-4 ProcessSync-1 TrafficLight-0; do
  b="docs/lf-verification/m4-data/paired/$c/artifacts"
  .lake/build/bin/relico-lf-check-bisim "$b"/{program.json,config.json,query.json,model.rebeca,model.property,raw-target.json,bisim-certificate.json} || exit 1
done
~~~

For a newly generated bundle use `python3 tools/reverse/replay_bundle.py PATH`. This checks the listed files and graph correspondence. RMC execution and LF interpretation remain trusted. The historical certificates have narrower provenance evidence.

## Reading the consolidated checker

Read [the claim ledger](claim-evidence.md) alongside `Relico/Reverse/ReachableAudit.lean`. Start with `researchVerdictCheck`. It combines translation and progress checks, a buffer audit, a bounded publication search and a verdict check. The bounded audit checks every outgoing path for same-tag publication of each queried buffered commit. A publication witness then suffices for safety reflection. The positive theorem uses it to connect the published safety result to every reachable queried commit. The negative theorem searches for a snapshot with a present unequal value, then transfers the visible trace to the source.

Run `lake env lean tests/reverse/ResearchAuditTests.lean` and read the axiom output. In a scratch file import `Relico.Reverse.ReachableAudit` and use `#print researchVerdictCheck_positive` and `#print researchVerdictCheck_negative` after opening `Relico.Reverse`. Explain the assumptions in your own words.

## Scheduling lab

Run `python3 tests/reverse/differential_scheduling.py --verify` with LF and RMC installed. In FanoutJoin, the producer sends one value to two independent reactors. The join waits for both inputs at the same tag. Compare by reaction ID and tag because independent reactions can appear in either order. Then inspect Mixed for zero-delay collisions and positive delay from a nonzero microstep. Each run is one native execution. Use the checked certificate to discuss the bounded normalized systems.

Run a negative verification and inspect `witness.json`. Its edge list includes the publication edge. Compare it with `report.json` and run `python3 tests/reverse/mutate_bundle.py PATH_TO_NEGATIVE_BUNDLE`. The mutation test changes checksums along with the evidence. Explain why hashes alone cannot establish correctness.

For evaluation writing, read [the M5 protocol](m5-protocol.md). Distinguish the 24-file frontend screen, the four-query pilot and a final study. Describe exclusions, non-vacuity, sampling and limits before comparing times. Record any missing information in the handoff checklist.

## M5 evaluation exercise

Use [the working study](m5-working-study.md) to extract and validate the
archive. Trace one row of the verdict matrix to its query, LF log, TR report
and Lean certificate. Explain why the 14 excluded inputs do not enter the
timing comparison. Regenerate the wall-time plot and discuss the limits of
comparing the two pipelines. Use the offline replay and demo to check each step before drafting.
