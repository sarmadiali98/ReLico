# Remaining LF-to-TR research plan

## Scope

Retain the restricted LF fragment, logical actions, timers and both priority
levels. The claim remains bounded per-artifact translation validation. See the
[claim ledger](claim-evidence.md) for the trusted boundaries.

## M4.5 and M5

- [x] Consolidate bounded proof and executable evidence checks.
- [x] Reproduce archived evidence and positive/negative examples in GitHub CI.
- [x] Freeze the 24-input decision plan and run the ten selected queries from
  a clean tracked export.
- [x] Validate all 40 groups, package the bundles and generate final tables
  and plots. See the [clean study report](m5-final-report.md).
- [x] Run the full study on an independent host and compare outcomes and
  timings. The [GitHub run](https://github.com/sarmadiali98/ReLico/actions/runs/51089108984)
  passed packaged validation with zero outcome differences.
- [x] Review the replication comparison and record host-specific timing limits.

## Paper and release

- [ ] Update the claim ledger and research guide with replication findings.
- [ ] Review related work and novelty against the exact supported fragment.
- [ ] Finalize limitations, threats to validity and interpretation of custom
  queries and timing comparisons.
- [ ] Check licenses and attribution, then publish a versioned release with
  checksums, evidence and reviewer instructions.

The general preservation theorem and unconditional native LF/RMC correctness
remain outside the bounded claim. Additional language features are not needed
for the current study.
