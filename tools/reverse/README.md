# LF to Timed Rebeca

This directory contains the command-line driver, LF/C frontend, RMC adapter,
certificate construction and replay tools. The translator and its proof
definitions live in [Relico/Reverse](../../Relico/Reverse/). The supported
fragment is closed LF with integer and Boolean state, logical actions, timers
and a restricted set of C expressions and statements.

The result is **bounded per-instance translation validation**. Lean checks
correspondence between the parsed source model and a supplied normalized RMC
graph. LF/C parsing, native LF semantics, RMC execution and XML fidelity remain
trusted boundaries. A successful check does not establish unconditional
correctness for arbitrary LF programs.

## Try an example

Follow the [Docker instructions](../../docs/lf-verification/artifact.md) to build
`relico-artifact`. Then run

~~~bash
mkdir -p examples-out
docker run --rm --network none -v "$PWD/examples-out:/results" relico-artifact demo
~~~

Compare `examples-out/demo/sink-3/source.lf` with
`examples-out/demo/sink-3/model.rebeca` and `model.property`.
The `sink-4` directory contains a violated query and `witness.json`.
Both directories include a certificate, RMC graph and report.

To translate a local file with the installed toolchain, run from the repository
root. Choose a fresh output directory and supply the instance, reaction index,
state and expected value for that file.

~~~bash
python3 tools/reverse/relico_lf.py /path/to/program.lf \
  --tick-ns 1000000000 --horizon 1 --radix 4 \
  --on s:0 --state s.sum --equals 3 --out /tmp/lf-translation
~~~

This emits the model without checking RMC. Add `--verify --rmc-jar PATH` for
verification, then run `python3 tools/reverse/replay_bundle.py OUTPUT_DIR`.
The full toolchain setup and pinned downloads are described in the
[artifact instructions](../../docs/lf-verification/artifact.md).

## Translation algorithm

Inputs are an LF program, a tick size, an inclusive horizon H, a radix B for
microsteps, a mailbox capacity and a query `(reaction, state, expected)`.
The query checks the state immediately after each execution of that reaction.
A reaction that never fires makes this safety query vacuous.

1. **Parse and validate.** `lf_frontend.py` assigns IDs to instances, ports,
   actions, states and reactions and parses the supported C bodies into a typed
   intermediate representation. Time literals must be exact multiples of the
   tick. The driver writes the program, source map, bounds and query as JSON.
   Lean's `Validate.check` checks ownership, types, IDs, connections and
   scheduling restrictions.
2. **Plan priorities.** `priorityPlan` orders reactions by declaration order
   within each owner and direct data dependencies. It separately orders owners
   by instantaneous dependencies. Cycles unsupported by this backend are
   rejected. Lower numbers have higher priority. Ingress servers use priority
   1, reaction servers use the planned reaction priorities starting at 2, and
   rebec priorities follow the owner order.
3. **Emit actors and message servers.** `compileRebeca` creates one rebec per
   owner. Ingress servers store incoming values and queue triggered reactions
   once per tag. Reaction servers execute the translated body, record the
   reaction and tag, and set a sticky `bad` flag when the selected query
   fails. Generated guards detect unsupported absent reads and other faults.
   A keeper self-message beyond the horizon lets RMC reach a stable terminal
   spin without stopping at deadlock.
4. **Encode time and actions.** Represent tag `(t,m)` as `t*B + m` with
   `0 <= m < B`. A direct connection keeps the tag. An explicit zero delay
   advances to `(t,m+1)` if representable. A positive delay d advances to
   `(t+d,0)` with encoded delay `d*B-m`. Logical actions use pending slots to
   defer collisions to the next free microstep. Timers use their offset and
   period. Out-of-horizon deliveries are omitted from the bounded model.
5. **Build two transition systems.** Lean explores the source rules, including
   ready reactions and tag boundaries. RMC runs the generated model and
   exports the complete graph using a true assertion. `raw_target` checks
   actor identities, queues, clock advances, priority and keeper shape, then
   extracts reaction commits from the XML. RMC also checks the requested
   assertion separately. Generated text and properties are checked against
   Lean's compiler output.
6. **Normalize and certify.** Internal queue and dispatch steps become silent
   transitions. Reaction commits are grouped into a tag observation in
   declaration order, with each reaction's owner-local post-state. The Python
   candidate builder computes silent closures and repeatedly removes pairs
   that cannot match a step in either direction. It also proposes decreasing
   ranks for silent edges. Lean reconstructs the graphs, checks closure,
   initial pairing, both matching directions and ranks, and checks bounded
   publication and the query verdict.
7. **Report and replay.** The driver compares the RMC verdict with the checked
   target safety result. A violation includes a reconstructed path.
   `replay_bundle.py` reparses the source, regenerates the compiler output
   and reference, checks retained evidence and reruns the Lean checker.
   A timeout, fault, exhausted bound or rejected certificate supplies no
   successful safety verdict.

## Certificate construction in pseudocode

Here `tau` denotes a silent transition and `label` a published snapshot or
fault. A weak match for a visible label has zero or more silent steps on either
side of the same label. A silent step may match a silent path of length zero.

~~~text
S := explore sourceNext from initialSource within the horizon
T := normalize the complete RMC graph using targetNext
R := all pairs of states in S and T
repeat
    Rnext := pairs (s,t) in R such that
        every step from s has a weak match from t ending in R
        and every step from t has a weak match from s ending in R
    R := Rnext
until Rnext equals the previous R
reject if the initial pair is absent
construct decreasing ranks for silent edges; reject silent cycles
Lean checks the proposed relation, ranks, publication and verdict
~~~

The Python relation is a proposal. Acceptance depends on the Lean checks.
The exploration and publication checks have finite bounds and can reject a
program that lies outside the supported scope.

## Code map

| File | Role |
|---|---|
| [lf_frontend.py](lf_frontend.py) | Tokenization, restricted LF/C parsing, IDs and source map |
| [relico_lf.py](relico_lf.py) | CLI, build and RMC orchestration, reports and witness extraction |
| [Main.lean](Main.lean) | JSON entry point for compilation and reference execution |
| [certify.py](certify.py) | RMC XML checks, raw graph extraction, candidate relation and silent ranks |
| [CheckBisim.lean](CheckBisim.lean) | Reconstructs graphs and compiler output, checks the certificate and verdict |
| [replay_bundle.py](replay_bundle.py) | Regenerates evidence and checks the saved bundle |
| [RmcTimedListenerPatch.java](RmcTimedListenerPatch.java) | RMC timed-listener compatibility patch |

### Lean definitions and proof map

| Files | What to read |
|---|---|
| [Syntax](../../Relico/Reverse/Syntax.lean), [Validate](../../Relico/Reverse/Validate.lean) | Program representation, types, dependencies and acceptance checks |
| [Evaluation](../../Relico/Reverse/Evaluation.lean), [Scheduler](../../Relico/Reverse/Scheduler.lean) | Expression execution, routing, pending actions and reference runs |
| [Specification](../../Relico/Reverse/Specification.lean), [SourceExplorer](../../Relico/Reverse/SourceExplorer.lean) | Declarative ready-step rules and source successors; `sourceNext_reaction_sound` and `sourceNext_reaction_complete` |
| [PriorityPlan](../../Relico/Reverse/PriorityPlan.lean), [OrderProof](../../Relico/Reverse/OrderProof.lean), [Bounds](../../Relico/Reverse/Bounds.lean) | Priority ordering and tag encoding; `tag_encoding_strict`, `tag_encoding_injective`, `encoded_positive_delay` |
| [Rebeca](../../Relico/Reverse/Rebeca.lean) | Executable `compileRebeca`, actor and server generation, query monitor and keeper |
| [DispatchProof](../../Relico/Reverse/DispatchProof.lean), [TimerProof](../../Relico/Reverse/TimerProof.lean), [SharedOutputProof](../../Relico/Reverse/SharedOutputProof.lean) | Local dispatch correspondence, timer and shared-output properties |
| [TargetExplorer](../../Relico/Reverse/TargetExplorer.lean) | Normalizes supplied RMC edges into target steps and published observations |
| [FiniteBisim](../../Relico/Reverse/FiniteBisim.lean), [FiniteExplorer](../../Relico/Reverse/FiniteExplorer.lean) | Weak matching, graph closure and `validateBoth_sound` |
| [ValidatedCompiler](../../Relico/Reverse/ValidatedCompiler.lean) | `compileValidated_sound`, `translationCheck_sound`, progress checks and safety reflection |
| [Transfer](../../Relico/Reverse/Transfer.lean), [MonitorProof](../../Relico/Reverse/MonitorProof.lean) | Trace transfer, published safety and sticky monitor properties |
| [ReachableAudit](../../Relico/Reverse/ReachableAudit.lean) | Bounded publication and reachable commits; `researchVerdictCheck_positive` and `researchVerdictCheck_negative` |

The positive theorem covers published observations and reachable queried
commits under the accepted checks. The negative theorem establishes a reachable
source observation with a present unequal value. Read the theorem signatures
for the precise hypotheses. The Python witness is checked separately against
the raw graph.

## Walk through TrainDoor2

At startup the controller sends values to the train and door reactors.
Their outputs reach the sink at the same logical tag. The sink waits for its
inputs and computes the sum. In the demo, the query `s.sum == 3` is satisfied
and `s.sum == 4` is violated. Inspect the generated ingress servers, reaction
servers and `bad` updates, then compare the report with the reference snapshots
and the negative witness.

For the scientific scope and measured results, see the
[claim ledger](../../docs/lf-verification/claim-evidence.md),
[clean study report](../../docs/lf-verification/m5-final-report.md) and
[research writing guide](../../docs/lf-verification/research-guide.md).
