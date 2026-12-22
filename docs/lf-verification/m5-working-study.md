# M5 working study

The ten-input study completed on the uncommitted working checkout. It is
provisional evidence for the paper. The clean tracked revision and a second
machine remain to be checked.

## Results

The plan accounts for 24 corpus files. Four failed frontend parsing, seven
failed translation, one exhausted reference fuel, one had no queried firing,
and one exceeded the bounded source exploration limit. Ten selected inputs
passed native preflight. The study ran one warm-up and three measured
repetitions per input with a 300 second tool timeout.

All 120 tool runs completed. All 40 groups passed evidence validation.
The 30 measured groups aligned. Six input queries were satisfied and four
were violated. The reported results concern the selected custom predicates
and bounded horizons. They do not establish general performance superiority.

## Reproduce and inspect

The [study archive](m45-data/m5-working-study.tar.gz) retains the input plan,
raw records, source variants, tool logs, UCLID inputs and complete replayable
TR bundles. Generated executables are omitted. Verify the archive using
`sha256sum -c docs/lf-verification/m45-data/m5-working-study.sha256`.

~~~bash
d=$(mktemp -d)
tar xf docs/lf-verification/m45-data/m5-working-study.tar.gz -C "$d"
python3 evaluation/m5/validate.py --study "$d/pilot"
python3 evaluation/m4/analyze.py --study "$d/pilot" --out "$d/analysis"
~~~

The packaged archive passed validation for all 40 groups. Tables and figures
are in [the analysis directory](m45-data/m5-working-analysis/). Start with
`verdict-matrix.csv` and `aggregates.csv`. Explain exclusions using
`m5-proposed-inputs.json` and distinguish warm-ups from measurements.

## Replication and interpretation

Use the [artifact instructions](artifact.md) for the offline replay, fresh
verification demo and full measurement rerun. The GitHub Actions Artifact
replay workflow checks the archived evidence on a separate runner. The working
measurements remain tied to the original working checkout and are exploratory.
Record the image ID, host configuration and deviations when comparing a new
measurement run. The selected initial-value predicates are custom queries and
may not capture the original benchmark properties.

The study compares single native executions with queried source observations.
The LF verifier and RMC have different internal semantics and costs.
The checked correspondence is bounded and depends on the trusted frontend
and tool execution boundaries described in the claim ledger.
