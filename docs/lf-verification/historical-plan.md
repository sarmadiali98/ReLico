[Docker artifact and independent replay](artifact.md) · [Research guide](research-guide.md)

# Verifying Lingua Franca programs with Timed Rebeca

Read the [M4.5 corrective report](m45-report.md) and [research writing guide](research-guide.md) for current guarantees and release blockers.

**Research plan · baseline ReLico 6ac670cb25698734d4ac152b5b3d7cd78175a8c2**

The [M4 evaluation report](m4-report.md) records the clean-container study and its limits. The [M3 report](m3-report.md) records the expanded fragment and the 24-file audit. The [M2 implementation and proof report](m2-report.md) records the executable compiler, bounded experiments, checked lemmas and remaining correspondence obligations. M2 establishes bounded per-artifact weak bisimulation against the RMC graph, conditional on the trusted toolchain boundary described there.

Given a supported LF program and a property, generate a Timed Rebeca model, run RMC, and return either a scoped safety result or a counterexample expressed in LF tags, reactions and source locations. Unsupported programs, unsupported properties and incomplete searches get separate outcomes. The sections below describe the research plan. The M2 report records the implemented bounded workflow and its limits. The [input inventory](corpus.csv) is available now.

## What the paper should establish

1. **Semantics.** Can we implement LF tag processing using ordinary Timed Rebeca message servers while preserving all observable choices in both directions?
2. **Verification.** For which LF observations and properties does a completed target check establish the corresponding source result? Can a user replay violations?
3. **Coverage and cost.** How much unedited LF code and how many original properties survive the pipeline? On matched problems, how do outcomes, runtime and memory compare with the LF verifier and manual models?

The main deliverable is a theorem about an executable translation together with a separately justified property mapping. A useful negative result would identify the first LF construct or observation that invalidates a simpler actor mapping and give a minimal witness.

### Evidence and design constraints

- Sarmadi et al., *ReLico: Formally Verified Code for Cyber-Physical Systems*, supplied FSEN manuscript, Definition 1, Theorem 1 and appendix. Reuse its two-way matching argument, time and causality lemmas as proof patterns. Symmetry relates an existing translated pair. It supplies no compiler for independently written LF. The manuscript's 41 forward examples are a regression pool, separate from the LF evaluation.
- Check every reused claim against [the current proof boundary](../trusted-boundary.md) and [General claims](../claims/general-family-correctness.md). [GeneralWeakBisimulation.lean](../../Relico/Correctness/GeneralWeakBisimulation.lean) documents F76. Arrival plus actor priority and tag plus queue order can disagree on consumption. Record a competing same-time delivery test before attempting proof reuse. Never assume selector agreement as an unchecked premise.
- Sirjani, Lee and Khamespanah, [Verification of Cyberphysical Systems](https://www.mdpi.com/2227-7390/8/7/1068), §§4–6. Reconstruct the reactor/class, reaction/server and connection/send mapping with priorities as a baseline. Their train-door example motivates separate event and logical-time observations. Logical correctness by itself makes no claim about physical door closure, clock alignment or actuator latency.
- The [LF benchmark suite](https://github.com/lf-lang/lf-verifier-benchmarks/tree/088cb5142f9f40ae41cc98c8c76788cb3878eaeb) includes a [manual porting guide](https://github.com/lf-lang/lf-verifier-benchmarks/blob/088cb5142f9f40ae41cc98c8c76788cb3878eaeb/rebeca/README.md). Audit its buffer size 10, auxiliary messages, action policies and property files individually. TrainDoor.property is empty at this revision. A model pair alone gives no verdict oracle.
- Before claiming novelty, update the literature review on LF verification, bounded MTL, actor translation, superdense time and mechanized compiler correctness. Publish a comparison matrix with source fragment, scheduling, property semantics, proof level and executable artifacts.

## 1. Freeze a checkable source contract

Start with the **C target** used by the train-door inputs. Pin an LF release and matching language/runtime tests. Write independent SOS rules for the following core and a decidable Lean acceptance check. Record a source span, feature code and suggested remedy for each rejection.

| Area | First release | Gate for expansion |
|---|---|---|
| Structure | Closed static main with named leaf instances, scalar ports, explicit wiring, fan-out and one writer per input | Prove flattening before hierarchy, banks or multiports |
| Reactions | Startup and port triggers, multiple triggers with one firing per tag, declared reads and effects, fixed local order | Reject instantaneous dependency cycles and ambiguous writes |
| Bodies | Initialized Boolean and fixed-range signed integer state, locals, assignments, conditionals, pure checked expressions, presence tests, present value reads and lf_set | Parse the C subset structurally. Prove defined reads and arithmetic ranges or reject. Reject pointers beyond recognized LF access patterns, foreign calls, loops and hidden effects |
| Time | Integral ticks, direct and delayed edges, logical actions with constant offsets and minimum delay | Add timers and minimum-spacing policies with tested collision rules |
| Environment | Closed startup, finite time horizon H and proved storage limits | Later add a finite input automaton with visible input choices. Physical actions, deadlines, federation, modes and threads stay out of scope |

Require a finite microstep bound for each time, initially by rejecting cycles in the graph including explicit zero delays. Reject unrepresentable tag arithmetic. Treat absent ports separately from zero values. Check that the selected LF version agrees with the rules for default initialization, direct edges and explicit zero delay. Make these conformance tests release blockers. Keep a separate manifest for any edited inputs.

## 2. Translation algorithm

Use one rebec per LF reactor, with prioritized ingress and reaction message servers. Compute distinct actor priorities from the instantaneous reactor dependency graph and reaction priorities from the reaction dependency order. Restrict this backend to acyclic instantaneous reactor graphs. Encode bounded superdense tags as `t*B+m` in Rebeca arrival time, where a certified radix `B` exceeds every reachable microstep. Positive delays reset the microstep by using `d*B-m`; zero delays advance one encoded tick.

The executable Lean reference model and priority plan are described in [the language and scheduling specification](language-and-scheduling.md). Logical actions are reactor-local and support constant offsets, minimum delay and collision deferral without declared minimum spacing. Physical actions remain excluded. The [generated backend](../../Relico/Reverse/Rebeca.lean) is checked per artifact by the [bounded validator](../../Relico/Reverse/ValidatedCompiler.lean).

Build the reaction dependency DAG from declaration order, trigger edges and same-tag data dependencies including non-trigger reads. Prove that ingress and reaction priorities preserve coalescing and that unordered reactions commute. Keep failures and bound violations explicit.

### First worked test

TrainDoor.lf sends 1 to Train and 2 to Door at startup, both after one second. Expect startup at (0,0) and both receivers in the fired set at (1 s,0). In TrainDoor2.lf the direct links must yield one Sink invocation with sum 3 at that same tag. Reverse the order of independent producers and require identical snapshots. Change one direct edge to explicit zero and require a different tag or a diagnostic for an absent read. A naive server per arrival can fire Sink early.

The original bounded-until annotation has expect=false. Test whether simultaneous train and door firings satisfy the LF verifier's particular until convention. Record endpoint inclusion and reaction sampling before comparing verdicts. If the reference distinguishes the two firings, mark this query incompatible with tag sampling and develop an event-level semantics separately. Never change the expectation to fit the backend.

## 3. Mechanize the correspondence

Use a fresh Relico/Reverse namespace. Audit [WeakTransition](../../Relico/Common/WeakTransition.lean), [LF syntax](../../Relico/LF/GeneralSyntax.lean) and [DTR semantics](../../Relico/DTR/GeneralSemantics.lean) for reuse. Extend syntax where necessary. Give the target a semantics for actual emitted actor statements, queue operations and server execution independent of the LF interpreter. A proof against a second copy of the source stepping function would leave code generation unjustified.

Let L(P,H) be the LF tag transition system with internal reaction processing and T(M) the generated actor transition system. Rename target commits to source names through an injective instance/reaction map. Hide dispatch, scans, assignments and housekeeping as τ. Labels carry tag, fired set and specified observations, plus final status. Use ghost commit labels with a proof that they agree with the stored monitor inputs.

~~~text
compile(P,H) = ok M  implies  ∃ R, R(initL, initT) ∧
  ∀ s q, R(s,q) →
    (∀ a s', s —a→ s' → ∃ q', q ⇒a q' ∧ R(s',q')) ∧
    (∀ a q', q —a→ q' → ∃ s', s ⇒a s' ∧ R(s',q'))
~~~

Here ⇒τ is zero or more hidden steps and ⇒a for visible a is τ* a τ*. Quantify over all accepted inputs. Prove certificate soundness from the checker returning success. List any remaining hypotheses literally in the paper.

1. **Initialization and representation.** Relate instance stores, normalized pending event multisets, tag, presence, fired set and status at boundaries. Show the startup constructor establishes this relation.
2. **Local execution.** Prove expression evaluation, assignment, conditional, frame and routing lemmas. Show calendar insertion and extraction preserve multiplicities and minimum tags.
3. **Scheduling.** Prove readiness, once-only firing, same-tag closure, microstep progression and positive-delay reset. Use a commuting diamond for independent reactions. If it fails, restrict acceptance to unique enabled order until repaired.
4. **Intermediate states.** Relate partial server execution to the preceding boundary via a ghost snapshot, completed prefix and residual work. Show all internal continuations normalize to the same next observation and related boundary. This permits stuttering during scans and alternate independent orders. Rule out hidden branches that lose a choice.
5. **Both simulations.** Match each visible LF commit by finite target steps. In reverse exhaust target rules, ruling out extra commits, skipped minima and spurious termination. Prove internal progress by remaining instructions and unprocessed reactions. Prove finite tag progress separately. Weak bisimulation alone permits hidden divergence.
6. **Transfer.** Derive equality of finite observable traces and completed statuses. Prove monitor correctness independently, then compose. Run Lean builds and inspect theorem axioms. No placeholder proofs or assumed run-level correspondence. Publish theorem names, dependencies and unresolved obligations.

If reverse matching fails, preserve the counterexample. A proved inclusion of LF traces in target traces can still support universal safety with possible spurious witnesses. Label that weaker result explicitly.

## 4. Property and counterexample workflow

Start with universal safety over published snapshots, e.g. whenever Sink fires its sum is 3. Compile a pure predicate to a sticky bad flag read by an RMC invariant. Prove by induction that bad holds exactly when a violating snapshot occurred. Instrumentation must preserve projected execution, including the last update. For a known violation, mutate the check to sum = 4.

Next define a versioned grammar for bounded G, F and U over reaction bits and state. Resolve names against source IDs. Specify interval endpoints, equal-time microsteps, empty intervals, nested horizons and finite termination. Compare a slow independent trace evaluator against generated monitors over exhaustive short traces. For pending eventualities finalize only with sufficient lookahead and an explicit end convention. Otherwise return inconclusive. Never infer arbitrary temporal or physical safety from weak bisimulation.

Each report includes source hash, property text and interpretation, assumptions, bounds, checker status and source map. Decode RMC traces into ordered commits with prior state, changed values and source spans. Replay in the independent LF interpreter and, where possible, instrumented LF execution. Classify mismatches as translation, monitor, runtime, baseline or unresolved. Keep raw witnesses. Validate witness extraction on the first failure before scaling.

## 5. Engineering and reproducible evaluation

Proposed layout and ownership by workstream:

| Path | Deliverable |
|---|---|
| frontend/lf/ | Pinned LF parser adapter, restricted C AST, source spans and versioned JSON |
| Relico/Reverse/ | Decoder, acceptance checker, source semantics, translator, target semantics, proofs and monitors |
| tests/reverse/ | Golden models, rejection diagnostics, trace tests, mutation cases and proof examples |
| verifier-benchmarks/reverse/ | Manifest, pinned checkout script, baseline adapters, RMC runner, witness decoder and analysis |
| docs/lf-verification/ | Language reference, theorem ledger, installation, tutorial, troubleshooting and replication guide |

The proof starts at the checked Lean representation. Audit parsing, C interpretation, printing, RMC, trace decoding, LF runtime and environment separately. Round-trip printed models through a target parser and compare normalized ASTs. Pin tool hashes, retain generated files and publish the trusted boundary. Reuse the [existing harness](../../verifier-benchmarks/README.md) for RMC 2.14 and LF verification in isolated environments. Keep forward results untouched.

Longer-term CLI contract. The current commands are in the M2 report.

~~~sh
relico-lf check TrainDoor2.lf --explain
relico-lf translate TrainDoor2.lf --horizon 1s --out run/
relico-lf verify run/ --property sink_sum --backend rmc
relico-lf replay run/ --witness run/witness.json
relico-lf evaluate --manifest study.json --out results/
~~~

The tutorial must supply the separate sink_sum query, show the original annotation path, and demonstrate a negative result and an unsupported case. Store the model, property, mapping, bounds, tool versions, stdout, stderr, status JSON and trace in each run directory.

### Benchmark protocol

- Freeze [all 24 main inputs](corpus.csv) at the linked revision. The inventory records 14 true and 10 false expectation literals and 11 same-name manual directories. Verify SHA-256 before use. Directory matches are candidates only. Inventory tests and wip separately as stress cases. Preserve upstream licenses.
- First use TrainDoor and TrainDoor2. Then test feedback, Factorial and Fibonacci for actions and timers, SafeSend and UnsafeSend for negative controls, and Railroad, Election and ADASModel for coverage limits. Treat these as candidates until checked. Factorial contains printf and a zero-delay schedule. Report any logging removal as an edited variant.
- Generate small graphs varying depth, fan-out, simultaneous triggers, delayed feedback, storage and horizon. Include cycles, conflicting writes, absent reads, overflow, swapped priorities and disabled coalescing. Enumerate small reachable state pairs and check weak matching independently. Minimize failures and retain seeds.
- Compare generated RMC against the pinned LF verifier with Uclid5/Z3 and separately against audited manual RMC models. Match initialization, observation granularity, property, time units, horizon and search completeness. BMC depth is not a time bound. Exclude mismatched pairs from speed ratios and explain every exclusion.
- Record counts at parse, acceptance, property support, generation, checker completion and replay, each over the original denominator. Separate satisfied within bounds, violated, unknown, unsupported, timeout, memory limit and tool failure. Report native verdicts separately from replay status. Require zero unexplained discrepancies for any agreement claim.
- Pre-register machine, container digests, CPU affinity, memory cap, timeout and repetitions before the full run. Suggested starting protocol is one warm-up and five randomized paired runs, 300 seconds and 8 GiB per run. Save raw wall time, peak RSS, generated bytes, state/transition counts where available, translation and verification times separately. Report medians, IQR, paired ratios and censored counts. Analyze scaling independently of tiny examples.

## 6. Milestones and paper handoff

The current remaining work is tracked in the [remaining roadmap](remaining-roadmap.md). Historical milestone entries below retain their original scope.

| Gate | Exit evidence |
|---|---|
| M0 · feasibility | Pin sources, run existing smoke tests, reproduce F76-style tie and train-door observations, confirm RMC witness extraction and termination semantics |
| M1 · vertical slice | Unedited LF to emitted model for two train-door inputs, independent trace comparison, one passing and one failing custom invariant with replay |
| M2 · proof core | Bounded per-artifact translation validation, weak bisimulation, progress and safety transfer are checked against the RMC graph. Toolchain assumptions remain explicit. See the [M2 report](m2-report.md). |
| M3 · expansion | All 24 inputs reclassified. Bounded timers, explicit source lists and multiple potential output writers added with checks and tests. See the [M3 report](m3-report.md) for coverage and limits |
| M4 · evaluation | [Bounded study](m4-report.md) completed with a clean container, raw measurements, plots and explicit exclusions |
| M4.5 · correction | [Corrective report](m45-report.md) records completed fixes and open proof and evaluation obligations. |
| M5 · release | Independent replication from a tagged checkout, archived artifact with checksums, paper claims linked to theorem or result rows |

Run fast validation on pull requests with lake build, proof integrity checks, decoder tests and the two examples. Schedule the external-tool corpus separately. Before release rerun from empty caches and test the published commands on a second machine. Document external downloads and license limits.

Write the paper around the train-door ambiguity, then formalize the fragment and observations, present the algorithm and cost, prove correspondence and property transfer, describe the implementation boundary, answer the three research questions and discuss threats. Include a scheduling diagram, relation invariant table, coverage waterfall, verdict matrix and paired time/memory plots. Archive rejected programs and negative results. Distinguish deterministic closed executions from exploration over environments, and bounded verification from unbounded correctness. If the closed fragment yields only one trace, include direct LF simulation as a cost baseline and explain what model checking adds before claiming a practical advantage.

## Consolidated research handoff

- [M4.5 consolidated report](m45-consolidated-report.md)
- [Claim and evidence ledger](claim-evidence.md)
- [M5 evaluation protocol](m5-protocol.md)
- [Research guide](research-guide.md)
- [Remaining roadmap](remaining-roadmap.md)
