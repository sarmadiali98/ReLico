# M5 clean study

## Status

The clean tracked-export study completed at revision
`7bf3ddd1e92e0a954dde818cb03e130d2e9235be`. All 120 tool runs completed,
all 40 groups aligned and passed evidence validation, and the 30 measured
groups entered the timing summaries. Six selected queries were satisfied and
four were violated. The full independent
[GitHub replication](https://github.com/sarmadiali98/ReLico/actions/runs/51089108984)
also passed. It completed 120 tool runs and validated all 40 groups with zero
logical or native-observation differences. The two studies ran on different
hosts using the same frozen input plan.

## Evidence and protocol

- [Clean study archive](m5-data/clean-study.tar.gz) contains the input plan,
  raw records, variants, logs, generated UCLID inputs and complete replayable
  verification bundles. Generated executables are omitted.
- [Provenance](m5-data/PROVENANCE.txt) records the source archive hash,
  image ID, host CPU and resource limits.
- [Analysis](m5-data/analysis/) contains the verdict matrix, coverage figure,
  wall-time and RSS plots, aggregates and paired ratios.
- [Input decisions](m5-input-decisions.csv) account for all 24 corpus files.
  Four failed parsing, seven failed translation, one exhausted reference
  fuel, one had no queried firing and one exceeded the source exploration
  limit. These exclusions apply to the selected queries and bounds.

The study used one warm-up and three measured repetitions per input, with
seed 20261221, a 300-second tool timeout, two CPU quota and 8 GiB memory.
The seed controls tool order. Native observations are single executions.
The queries are custom invariants, generally the first assigned integer
state compared with its initial value. They do not automatically represent
the original benchmark properties.

## Results and interpretation

The RMC and LF verifier verdicts agreed for all 40 groups. The native
observations agreed with the source reference in every group. The median
paired RMC/LF-verifier wall-time ratio across the three measured repetitions
ranged from 1.40 to 5.72 across cases. These are descriptive ratios for
different end-to-end pipelines on one host. The RMC pipeline includes
translation validation and source exploration. They do not establish general
performance superiority. Native runtime measurements cover a different task
and should not be interpreted as verification times.

The verified property concerns the selected reaction and bounded horizon.
Native LF parsing and execution, RMC semantics and XML fidelity remain trusted
boundaries. A matching native run does not prove equivalence of arbitrary LF
programs. See the [claim ledger](claim-evidence.md).

## Independent replication

The GitHub-hosted run used revision
`d68bc9dcdff7f4bab793bc84e30823adf40e693c` on an AMD EPYC 9V74 runner.
The baseline used an Intel i5-8500. Both used a two-CPU quota, 8 GiB memory
and the same tool and query configuration. The replication reproduced six
satisfied and four violated queries. Its per-case median RMC/LF-verifier
wall-time ratios ranged from 1.46 to 6.41. The replication's RMC case medians
were 0.76–0.91 times the baseline medians. Host differences and shared-runner
load limit interpretation of these timings.

The [replication archive](m5-data/replication/replication.tar.gz),
[comparison](m5-data/replication/comparison.json),
[provenance](m5-data/replication/PROVENANCE.txt) and
[analysis](m5-data/replication/analysis/) preserve the independent evidence.
The workflow replayed the packaged archive before publishing it.

## Replay

From the repository root, build or load the artifact image as described in
[artifact instructions](artifact.md). Then run

~~~bash
sha256sum -c docs/lf-verification/m5-data/clean-study.sha256
docker run --rm --network none --cpus=2 --memory=8g \
  -v "$PWD/docs/lf-verification/m5-data:/evidence:ro" relico-artifact bash -c '
    set -e
    mkdir /tmp/clean
    tar -xzf /evidence/clean-study.tar.gz -C /tmp/clean
    python3 evaluation/m5/validate.py --study /tmp/clean/pilot
    python3 evaluation/m4/analyze.py --study /tmp/clean/pilot --out /tmp/analysis
    diff -r /evidence/analysis /tmp/analysis
  '
~~~

The `M5 independent replication` workflow runs a new study on a GitHub-hosted
runner, validates its packaged evidence and compares logical outcomes and
native observations with the baseline. Timing comparisons remain separate
by host. Dispatch it from the Actions tab to repeat the study. The
`m5-replication` artifact contains the archive, analysis, provenance and comparison.
