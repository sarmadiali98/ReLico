# LF fragment and scheduling specification

## Scope

M1 defines a closed, static model in [Syntax.lean](../../Relico/Reverse/Syntax.lean). IDs identify instances, reactions, ports and variables after name resolution. Instance IDs, reaction IDs, port IDs and state IDs each have their own namespace. Input and output ports share a namespace. Reactions are listed in source declaration order. Locals have reaction scope and constant initial values on each invocation. The future frontend must preserve these identities and order.

| Construct | Representation and meaning |
|---|---|
| Instances | Flat list of owners with scalar ports and initialized state |
| Triggers | Startup, input presence, logical actions or timers. Any trigger enables the reaction, once per tag |
| Reads and effects | Explicit input source lists, input reads and output writes. A trigger input must also appear in reads |
| Values | Boolean or signed 32-bit integer. Arithmetic is checked for overflow |
| Bodies | Literal, state, local and input reads, presence tests, boolean negation, arithmetic, comparisons, equality and short-circuit boolean operations |
| Statements | State/local assignment, output emission, sequencing and conditional |
| Connections | One writer per input, fan-out allowed. Direct, explicit zero delay or positive integral delay |
| Logical actions | Reactor-local actions with optional integer/Boolean payload, constant minimum delay and constant scheduling offset. No declared minimum spacing |
| Action scheduling | Schedule from the owning reaction, with a payload matching the declaration. Colliding pending events for the same action advance to the next free microstep |
| Timers | Reactor-local logical timers with nonnegative offset and optional positive period. A zero offset fires at (0,0). Recurrence resets the microstep to zero |
| Time | Nonnegative integral ticks and microsteps. The frontend must choose an exact tick unit |

The fragment excludes physical actions, dynamic topology, hierarchy, arbitrary C calls and external inputs. Explicit minimum spacing and its defer/drop/replace policies remain unsupported. Multiple reactions may potentially write one output. Two actual writes to that output at the same tag are rejected. The latter is checked during execution. A frontend must reject unsupported C constructs and preserve C evaluation rules, including integer conversions. The AST uses mathematical operations with checked signed 32-bit results. Establishing correspondence to C requires range and definedness evidence.

The [checker](../../Relico/Reverse/Validate.lean) checks identifiers, ownership, types, declared interfaces, connection types, unique input writers and acyclicity of the graph containing direct and zero-time edges, including zero-offset logical schedules. Positive-delay feedback is allowed. These checks are conservative. They do not establish that every dynamic read is present or that arithmetic cannot overflow. Such failures produce an error and cannot yield a verification success. A future compiler needs static certificates or a justified error-state treatment.

## Tags and observations

A tag is a pair `(t, m)`, ordered lexicographically. The initial tag is `(0, 0)`. A direct connection delivers at the current tag. An explicit delay of zero delivers at `(t, m+1)`. A positive delay `d` delivers at `(t+d, 0)`. A logical action uses its minimum delay plus the scheduling offset. The default collision rule advances a colliding pending action event by microsteps until its tag is free. Action presence and payload are available only at the resulting tag. At each tag, transient port and action presence and fired bits are cleared before all pending deliveries at that tag are loaded. An absent input has no value.

A snapshot records the tag, fired reactions, present inputs, emitted outputs and post-tag state. The fired collection is intended as a set and stores as finite maps for observational comparison. The executable model retains list order for debugging. Independent reactions may appear in different orders, and map order may differ. A proof must compare normalized observations. Within-owner declaration order and data dependencies remain significant.

Startup is enabled at the initial tag only. A run processes tags with time at most the inclusive horizon. An empty calendar ends the run; a next event beyond the horizon returns `horizon`. A fuel limit returns `fuelExhausted` and cannot establish safety. Errors are separate from all three outcomes. The initial tag is observed even if no startup reaction fires.

## Source scheduling rules

[Specification.lean](../../Relico/Reverse/Specification.lean) defines a relational choice of ready reaction and finite tag completion. It shares expression, body and routing primitives with the executable model. These rules are a proposed semantics for the accepted fragment. Conformance to the pinned LF runtime remains to be established.

Write `a ≺ b` when a precedes b in the same owner's declaration order, or a writes a directly connected output that b reads. A reaction is ready for processing when all its predecessors among the remaining reactions have been processed. Processing a ready reaction has two cases.

- If any trigger is present, execute its body once, update state and route emitted values. Add its ID to the fired set.
- Otherwise, remove it from the remaining set without changing the work state.

Continue until no reactions remain. A cycle prevents completion and is rejected by the checker. The graph includes all declared reads and writes, including possible conditional effects. For the closed fragment, state ownership separates different reactors. The proof still needs to show that unordered reactions commute on normalized observations and pending deliveries.

## Executable reference scheduler

[Scheduler.lean](../../Relico/Reverse/Scheduler.lean) implements the following algorithm. [Evaluation.lean](../../Relico/Reverse/Evaluation.lean) implements the local body interpreter.

~~~text
check declarations, types, interfaces and connections
reject cycles in direct plus zero-delay graph
compute stable topological order using direct edges and owner order
initialize state and the timer calendar
process (0,0) with startup enabled
repeat while calendar has a tag within H and fuel remains
  remove all deliveries at the minimum tag
  reject duplicate deliveries to an input
  for each reaction in topological order
    if any trigger is present
      execute body with fresh locals
      reject absent reads, overflow and repeated output emission
      route direct outputs into current tag inputs
      insert delayed outputs into calendar at their new tags
  record snapshot
return finished, horizon, fuelExhausted or error
~~~

The first implementation scans the calendar linearly. Topological sorting selects the first ready reaction in declaration-list order. A tag processes each reaction at most once. Direct dependencies ensure producers are processed before consumers, including consumers that only read a port. A reaction with several present triggers fires once. A zero-delay delivery enters a later microstep and cannot enable a reaction at the current tag.

## Planned Timed Rebeca backend

Use one rebec per LF reactor instance. Generate message servers for input reception, logical action reception, startup and individual reactions. [PriorityPlan.lean](../../Relico/Reverse/PriorityPlan.lean) computes an actor order and assigns numeric priorities. Lower numbers denote higher priority. The backend requires an acyclic instantaneous graph of reactor instances, in addition to the reaction graph checks. Reject a priority plan when this stronger condition fails.

### Scheduling with priorities

1. Build the instantaneous reactor graph from direct connections and declared reads. Give each rebec a distinct `@priority` in producer-before-consumer topological order.
2. Give ingress and startup message servers priority 1. Give reaction servers distinct priorities starting at 2 in the computed reaction order. An ingress server records presence and value, then requests each newly enabled reaction at most once for the tag. Each reaction server executes its body once and sends direct deliveries to destination ingress servers.
3. Preserve local declaration order and direct data dependencies in the reaction order. Ingress has higher local priority than reaction execution so multiple available inputs are collected before a reaction fires. Carry the LF tag with each message. Reset transient presence and firing flags on the first message for a new tag.
4. Schedule logical actions on their owning rebec. Track pending action tags and payloads at scheduling time to implement collision deferral. Send the action ingress message for its final tag. Remove the pending entry on receipt.

This uses the two priority levels described in [Actors Upgraded](https://rebeca-lang.org/assets/papers/2024/ActorsUpgraded.pdf) and the mapping in [Verification of Cyberphysical Systems](https://www.mdpi.com/2227-7390/8/7/1068). RMC behavior needs conformance tests. Equal priorities can leave choices nondeterministic, so ingress operations with equal priority must commute.

### Superdense time

Use a certified radix `B` and encode `(t,m)` as Rebeca arrival time `t*B+m`, requiring `m < B` for every reachable tag. Direct sends use zero additional encoded time. Explicit zero delay and zero-delay actions advance one encoded tick. A positive delay `d` sends with encoded delay `d*B-m` to reset the microstep. For deferred actions use the difference between the final encoded tag and the sending tag. Pass source tags as data for decoding and checks.

Rebeca priorities resolve work at the same encoded arrival time. They remain static per rebec and message server. They cannot by themselves represent an arbitrary changing microstep. The encoding preserves the distinction between successive microsteps while priorities enforce dependency order within a tag.

[PriorityPlan.lean](../../Relico/Reverse/PriorityPlan.lean) defines the encoding and delay calculation and proves the single-microstep delay lemma. The encoding includes checked order and positive-delay lemmas. The radix and integer bounds still require a reachability proof. Derive a conservative bound from the horizon, zero-time dependency graph, fan-out and action scheduling. Include collision deferral in that bound. Reject an unrepresentable model or report a bound violation.

### Backend obligations

Prove that actor priority prevents a consumer from firing before all same-tag producers have delivered. Prove ingress priority, reaction priority and queued/fired flags establish coalescing and local order. Test same-tag deliveries from several actors, same-owner direct paths, and later microsteps that compete with earlier tags. Prove that the selected RMC semantics respects the required priority and arrival ordering.

For safety monitoring, generate a lowest-priority observer rebec. Send tag-stamped observation updates to it and publish after all participating actors have completed the tag. The observer needs its own coalescing protocol and a proof that its finalization cannot run early. Check generated models with RMC, retain source maps and replay counterexamples.

The stable Lean scheduler remains an executable reference. The [M2 report](m2-report.md) describes the implemented distributed compiler and bounded translation validation, including its trusted boundary.

## Proof obligations

The following remain open for the reverse direction.

1. Show the executable dependency test agrees with the declarative relation and the topological order contains every reaction exactly once.
2. Show minimum selection and cohort extraction preserve all deliveries and advance tags.
3. Prove type preservation, definedness conditions and bounds for accepted executions, or model failures explicitly in the theorem.
4. Prove independent reaction commutation and equivalence of the stable scheduler to the relational source rules on normalized observations.
5. Prove priority scheduling, encoded tag ordering, action collision handling and target correspondence in both directions, including intermediate steps, termination and progress.
6. Prove safety monitor correctness and property transfer. Establish temporal property sampling separately.
7. Check conformance against the pinned LF runtime and RMC using differential tests. Record any differences and revise the fragment or rules when necessary.

## M1 regression tests

~~~sh
lake build Relico.Reverse.Specification
lake env lean tests/reverse/SchedulerTests.lean
lake env lean tests/reverse/SelectorWitness.lean
~~~

The tests use hand-built ASTs inspired by TrainDoor2. They cover coalescing, producer order, cutoff, fuel exhaustion, zero-delay behavior, cycle rejection and overflow. They do not parse or execute the upstream LF files.

The logical action rules follow the no-minimum-spacing case described in the [LF action documentation](https://www.lf-lang.org/docs/writing-reactors/actions/). Check collision behavior against the pinned LF 0.11.0 runtime before claiming conformance.
