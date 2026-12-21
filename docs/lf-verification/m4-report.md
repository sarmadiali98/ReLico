# M4 evaluation report

## Result

The clean, network-disabled Linux container build passed. The study screened all 24 original LF files and completed four custom-query comparisons across three distinct programs. All 12 measured repetitions aligned between the bounded RMC certificate, the custom LF/Uclid/Z3 verdict and instrumented native LF execution. Two queries were satisfied and two produced counterexamples.

This is a small, bounded study. It does not establish agreement for the original LF temporal properties or for the full corpus.

## Original corpus

| Observed LF verifier outcome | Files |
|---|---:|
| Valid | 2 |
| Not valid | 1 |
| Tool error | 18 |
| Timeout | 3 |

The three verdicts agree with their source expectation literals. Fourteen tool errors came from the C target rejecting parenthesized state initialization. Four came from unknown Uclid identifiers. Election, Railroad and Subway exceeded the 45-second screening limit. The screen used original files and annotations without edits.

The manual candidate screen found 20 missing or empty properties, one shared candidate and three unique nonempty candidates. AircraftDoor returned `deadlock`, Election2 returned `satisfied`, and Railroad failed generation on an undefined `lf_schedule_outUpdated` call. These results remain unpaired because the manual properties, initialization and observation conventions have not been matched to LF.

## Custom comparisons

| Query | Result | RMC median s | LF verifier median s | Native LF median ms |
|---|---|---:|---:|---:|
| TrainDoor2 sink sum = 3 | Satisfied | 23.045 | 7.693 | 3.582 |
| TrainDoor2 sink sum = 4 | Violation | 22.560 | 7.894 | 3.636 |
| ProcessSync counter = 1 | Violation | 18.953 | 4.740 | 2.605 |
| TrafficLight mode = 0 | Satisfied | 21.755 | 12.903 | 3.675 |

The custom LF annotations use a bounded always predicate guarded by the selected reaction. Native runtime instrumentation records the reaction's logical tag and state. Each recorded sequence matched the Lean reference. For the selected cases, the reference also checks that the queried state at the reaction commit equals the state at tag end. The LF comparison variants normalize literal parenthesized state initializers to assignment syntax and replace the original annotation. The Rebeca workflow uses the original input.

One warm-up and three measured repetitions ran in randomized tool order with seed 20261221. The container used two CPUs of quota and 8 GiB RAM with no swap. The host was shared. Each measured command had a 120-second timeout. Native LF compilation was measured separately and excluded from runtime execution time.

The RMC workflow includes translation, query checking, a complete graph export and Lean certificate validation. LF verifier time includes LF compilation and its internal Uclid/Z3 check. These workflows provide different guarantees. Median paired RMC-to-LF-verifier wall ratios ranged from 1.68 to 4.00 and describe these workflows on this host. They do not establish a general algorithmic speed advantage. Native execution is a cost baseline and supplies no exhaustive verification guarantee.

## Evidence

- [Study protocol](../../evaluation/m4/README.md)
- [Raw measurements](m4-data/paired/raw.json), including warm-ups and phase times
- [Aggregates](m4-data/analysis/aggregates.csv), [verdict matrix](m4-data/analysis/verdict-matrix.csv), [paired ratios](m4-data/analysis/paired-ratios.json)
- [Wall time](m4-data/analysis/wall.svg), [peak RSS](m4-data/analysis/rss.svg), [original outcomes](m4-data/analysis/original.svg), [coverage by scope](m4-data/analysis/coverage.svg)
- [Original screening](m4-data/original/summary.json), [manual screening](m4-data/manual-summary.json)
- [Environment](m4-data/environment.json), [tool versions](m4-data/tool-versions.txt), [image ID](m4-data/image-id.txt), [clean build](m4-data/clean-build.log)
- [Raw logs and RSS files](m4-data/logs.tar.gz)
- Each case under [paired](m4-data/paired/) retains the model, graph, query, program and replayable certificate. All four certificates were replayed successfully.

## Limitations and next gate

Peak RSS is the maximum reported process RSS, not the sum of concurrent processes. Three repetitions provide limited uncertainty estimates. The RMC proof relies on its exported graph and the XML adapter. Original temporal properties remain untranslated, and the manual models are not paired baselines. The 24-file screen is not a 24-file certification study.

A whole-project review is timely before M5. Ask Astra to examine the LF semantics and frontend boundary, the bounded bisimulation and trusted components, the custom-query alignment, and the measurement methodology. M5 still requires independent replication and a release artifact.
