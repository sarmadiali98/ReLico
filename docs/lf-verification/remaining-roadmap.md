# Remaining LF-to-TR research plan

## Scope

Freeze the restricted LF fragment. Retain logical actions, timers, message-server priorities and rebec priorities. The paper concerns machine-checked bounded translation validation. Read the [claim ledger](claim-evidence.md) for the exact boundary.

## M4.5 consolidated candidate

- [x] Check reachable buffer invariants and bounded same-tag publication witnesses.
- [x] Connect accepted positive and negative verdicts to source observations in Lean.
- [x] Regenerate reference evidence and validate saved witness and report on replay.
- [x] Check queue eligibility, both priority levels, conservation, clock advancement and keeper shape.
- [x] Exercise native scheduling with collision and multi-reactor fan-out/join fixtures.
- [x] Preserve full study bundles and separate observed outcomes from predictions.
- [x] Prepare clean tracked-export runner, corpus screen and claim ledger.
- [ ] Obtain consolidated review of the candidate and its evidence. Resolve any false verdict before freezing the study.

The general preservation and universal publication proof remains open. The bounded publication search is sufficient for the stated positive result. The correctness of native LF parsing and RMC execution remains a trusted boundary.

## M5 final evaluation

1. Freeze the revision and a per-input protocol for all 24 corpus files. Record queries, limits, exclusions and sampling rules. See [the protocol](m5-protocol.md).
2. Run a clean tracked export in the pinned tool image. Preserve all attempts, failures, versions and complete bundles. Replay every completed bundle and regenerate tables and figures.
3. Independently replicate on a second machine. Record deviations and investigate mismatches before release.
4. Have a novice student reproduce a verdict and a table, explain a proof and draft the evaluation and limitations. Fix gaps in the [student guide](research-guide.md) and retest.
5. Publish a versioned artifact with licenses, checksums and the final claim ledger.

## Review checkpoint

Request one Astra project-management review of the consolidated M4.5 candidate and M5 protocol when the local verification report is complete. Routine implementation and test changes do not need review. Escalate a new false verdict or a change to the core claim immediately.

## M5 working study status

The ten-input working study completed and its packaged evidence validated.
See [the study report](m5-working-study.md). Remaining release work includes
reviewing query relevance, a clean tracked-export run after authorization,
independent replication and the student exercise.
