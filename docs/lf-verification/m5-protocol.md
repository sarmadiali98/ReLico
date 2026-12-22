# M5 evaluation protocol

The [clean study report](m5-final-report.md) records the frozen plan hash,
completed measurements and remaining independent replication. Earlier pilot
notes below retain their historical context.

## Questions

1. Which inputs and queries can the restricted frontend and bounded validator handle?
2. For accepted instances, do native LF observations and the certified TR projection agree on selected scheduling scenarios?
3. What does validation cost, including source exploration, compilation and RMC execution?

These questions do not establish equivalence for arbitrary LF or superiority over other verifiers. The validator explores the source as well as the target.

## Inputs and decisions

The corpus is pinned in `corpus.csv` and the benchmark revision is in `evaluation/m4/study.py`. The [frontend screen](m45-frontend-screen.json) accounts for all 24 inputs at a 1 ns tick. Parsing is an initial filter only. Reproduce it with:

~~~bash
python3 evaluation/m5/screen.py --bench-root /path/to/lf-verifier-benchmarks --out /tmp/frontend-screen.json
diff -u docs/lf-verification/m45-frontend-screen.json /tmp/frontend-screen.json
~~~

The selected-query pilot uses the four cases in `CASES`, with the exact tick, horizon, query and property recorded in each case directory. The variants remove original annotations and insert a post-reaction invariant. The native probe samples the queried reaction. The comparison requires agreement with the tag-end value at every queried firing and a nonempty observation sequence. Original annotations and manually written Rebeca properties are not presumed equivalent. The pilot is exploratory.

Before a final study, record a row for every corpus input with its eligibility decision, selected property and sampling rule, tick, inclusive horizon, radix, capacity, source and variant hashes, and exclusion reason. Use the frontend screen as the starting inventory. Select queries independently of observed solver outcomes. Keep unsupported cases, timeouts and vacuous cases in the denominator. Check manual models only after independently aligning their properties and horizons.

## Execution and analysis

The pilot runner uses seed 20261221 to shuffle tool order. Its defaults are one warm-up and three measured repetitions with a 120 second timeout. Linux `time` records peak child RSS in KiB. The container runner limits CPU to two and memory to 8 GiB. Record hardware, image ID, tool versions and actual limits with the results. The pilot retains every RMC output directory, including failed partial runs, and records manifest hashes for complete bundles.

Logical outcomes are parsed before prediction agreement is calculated. Report all groups with `evaluation/m5/report.py`. Only complete, solver-agreeing, nonvacuous groups with matching native observations enter paired timing summaries. Warm-ups are excluded from timing. The historical analysis remains reproducible with the historical records. Ratios compare end-to-end pipelines with different tasks and include validation overhead. They are descriptive.

~~~bash
python3 evaluation/m4/study.py --bench-root /path/to/bench --rmc-jar /path/to/rmc-2.14.jar --out /tmp/new-pilot
python3 evaluation/m5/report.py --study /tmp/new-pilot --out /tmp/coverage.json
python3 evaluation/m4/analyze.py --study /tmp/new-pilot --out /tmp/pilot-analysis
python3 evaluation/m5/replay.py --study /tmp/new-pilot
~~~

Install the LF verifier, UCLID5 and Z3 as described in `evaluation/m4/README.md`. Ensure the Z3 Java native library is on the library path. A missing library is a tool failure.

## Release gate

The working study is preliminary. Freeze the protocol and revision after
reviewing the selected predicates and evidence. From a clean committed checkout,
run `evaluation/m5/run-container.sh /absolute/path/to/new-results` to export the
tracked source, build the image, record its identity, replay the archived study,
verify both demo outcomes and rerun the measurements offline. The output
directory must not exist. See [artifact instructions](artifact.md) for individual
commands and resource requirements.

Record the image ID, source revision, host configuration and deviations when
replicating on another machine. Distribution packages are installed from Ubuntu
repositories, so retain the image digest or image archive for exact reuse.
