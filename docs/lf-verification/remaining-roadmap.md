# Remaining LF-to-TR research plan

## Current baseline

M0–M4 established the restricted frontend, priority-based Timed Rebeca backend, bounded translation validation and exploratory evaluation. M4.5 adds source parsing regressions, checked reachable buffer invariants, clock and queue checks, schema 2 replay and native scheduling comparisons. See [M4.5](m45-report.md) and [M4](m4-report.md) for evidence and limits.

The design remains logical actions only, with both message-server and rebec priorities. The checked relation concerns the parsed source and normalized supplied graph. LF/C parsing and RMC graph fidelity remain trusted.

## M4.5 completion

1. Prove preservation of commit buffers through successful source steps, and publication when processing completes. Use `completedBuffer_publication`, `sourceNext_reaction_sound` and `reachableBufferCheck_sound` as starting points. Establish a decreasing remaining-reaction measure and handle fault and dead-end cases explicitly. Acceptance requires a checked theorem linking every successful reachable commit to a published observation or an explicit excluded fault.
2. Connect published label safety to raw commits using `commitsSafe_of_tagObservation`. Establish the reverse direction for violations via reachable paths and `trace_transfer`. Include missing-value and vacuity cases. State the exact finite-trace hypotheses.
3. Validate extracted RMC transitions against queue contents and both priority levels, including message arguments, clock advances and keeper termination. Mutation tests must reject altered owners, payloads, delays, pending work and illegal priority choices. Permit independent scheduling alternatives.
4. Expand `differential_scheduling.py` with guarded reads, fan-out, timer ties, radix and capacity boundaries. Compare native LF, source commits and certified TR observations. Preserve tool versions and distinguish incomplete runs.

## M5 evaluation and artifact

1. Freeze the protocol and exact source variants before new measurements. Publish all attempted cases, exclusions, timeouts, firing counts and matching horizons. Compare manual models only after checking semantic alignment. Preserve historical M4 results.
2. Pin container inputs and dependency hashes. Build from a clean export with empty caches, run both positive and negative examples and verify schema 2 bundles. Record environment, commands, resource limits and checksums.
3. Arrange independent replication on a second machine. Record deviations and publish a release archive with the revision, evidence and license information.
4. Have a student follow [the guide](student-guide.md), reproduce a result and draft the proof and evaluation sections. Address gaps discovered in that exercise.

## Paper handoff

Map every claim to a theorem, explicit assumption or result row. Explain the observation projection and bounded validation scope. Compare related work on LF verification, timed actors and translation validation. Avoid claims of general compiler correctness, liveness or performance superiority without corresponding evidence.

## Review checkpoint

Ask Astra to act as project manager after the M4.5 proof and scheduling tasks above have a consolidated evidence report. Request a review of the entire batch, remaining risks and proposed M5 protocol. Routine implementation and test iterations can proceed between reviews.
