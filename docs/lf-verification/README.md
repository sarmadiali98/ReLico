# LF verification with Timed Rebeca

ReLico translates a restricted, closed Lingua Franca fragment into prioritized
Timed Rebeca and validates bounded observation correspondence with Lean.
Logical actions, timers, message-server priorities and rebec priorities are
part of the supported design. Native LF and RMC semantics remain trusted
boundaries.

## Start here

1. [Docker artifact and independent replay](artifact.md) gives the build,
   offline replay, verification demo and full study commands.
2. [Research guide](research-guide.md) explains the model, scheduling,
   proof structure, examples and paper organization.
3. [Claim and evidence ledger](claim-evidence.md) maps scientific claims
   to theorems, implementation and experiments.
4. [M4.5 consolidated report](m45-consolidated-report.md) records the
   correctness scope and remaining assumptions.
5. [M5 protocol](m5-protocol.md) and [working study](m5-working-study.md)
   describe selection, results, exclusions and measurement limits.

## Evidence

The archived working study and its analysis are in
[`m45-data/`](m45-data/). The replay command checks the retained bundles and
regenerates the analysis. The GitHub Actions Artifact replay workflow also
runs fresh positive and negative verification examples. Successful main-branch
runs publish a revision-tagged container image to GitHub Container Registry.

The [remaining roadmap](remaining-roadmap.md) and
[historical plan](historical-plan.md) preserve development context. Use the
current protocol and claim ledger when interpreting results.
