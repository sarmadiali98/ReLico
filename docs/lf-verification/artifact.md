# LF verification artifact

This artifact implements bounded translation validation of a restricted, closed LF fragment using prioritized Timed Rebeca. The supported scope includes logical actions and timers. The Lean guarantees apply to the checked finite representations and their stated assumptions. Native LF parsing and execution and the full RMC semantics remain trusted boundaries. See the [claim ledger](claim-evidence.md), [formal report](m45-consolidated-report.md), [research guide](research-guide.md), and [experimental protocol](m5-protocol.md).

## Replay with Docker

Use Docker with Linux containers on x86-64. An ARM host can use amd64 emulation, which may be considerably slower. Building requires internet access and several GB of disk space. The build downloads pinned tool versions and verifies the hashes listed in `scripts/install-dependencies.sh`. The image includes the pinned benchmark checkout and toolchain.

From the repository root:

~~~bash
docker build --platform linux/amd64 -f evaluation/m5/Dockerfile -t relico-artifact .
mkdir -p replay-results
docker run --rm --platform linux/amd64 --network none --cpus=2 --memory=8g \
  -v "$PWD/replay-results:/results" relico-artifact replay
~~~

The replay checks the archived study's verification bundles and retained observations, regenerates the tables and figures, and compares them with the archived analysis. It exits nonzero on a mismatch. Inspect `replay-results/build.log`, `replay-results/replay.log`, and `replay-results/analysis/`. This checks retained evidence; it does not rerun the original timed experiments. The GitHub Actions **Artifact replay** workflow runs the same offline replay on pushes to main, relevant pull requests and manual dispatches. Its artifact contains replay logs, tool versions, the image ID, generated analysis and the positive and negative demonstration bundles.

## Use the CI-built image

Successful main-branch runs upload the tested image as the `artifact-image`
Actions artifact. Download it from the workflow run, extract the downloaded
archive and load the image. GitHub requires sign-in for Actions downloads and
retains artifacts for a limited period. The Dockerfile remains available for
rebuilding after expiration.

~~~bash
gh run download RUN_ID --repo sarmadiali98/ReLico --name artifact-image --dir image-download
docker load < image-download/relico-artifact.tar.gz
docker tag relico-artifact:ci relico-artifact
mkdir -p replay-results
docker run --rm --platform linux/amd64 --network none --cpus=2 --memory=8g \
  -v "$PWD/replay-results:/results" relico-artifact replay
~~~

For a clean tracked export and a complete offline study rerun, use
`evaluation/m5/run-container.sh /absolute/path/to/new-results` from a clean
committed checkout. The runner records the revision, source archive hash and
image ID. This full run can take hours.

## Replay the clean M5 study

The [clean study report](m5-final-report.md) gives archive validation commands,
results and the independent replication workflow.

## Run the study again

A new measurement run is substantially more expensive and depends on host performance. Use a fresh output directory. The command runs the selected paired cases with a 300-second per-tool timeout and skips the separate original-corpus screen.

~~~bash
mkdir -p study-results
docker run --rm --platform linux/amd64 --network none --cpus=2 --memory=8g \
  -v "$PWD/study-results:/results" relico-artifact study
~~~

The study writes `study-results/study/` and `study-results/analysis/`. Measurements will vary. For the protocol, inclusion decisions and interpretation see [M5 protocol](m5-protocol.md) and [working study](m5-working-study.md). A failed or timed-out run is not a successful verification. The archived working study is preliminary evidence.

## Verify a working example

The demo translates the pinned TrainDoor2 LF model, checks both a satisfied
and a violated query using RMC and Lean, and replays both bundles. Use a fresh
output directory for each run.

~~~bash
mkdir -p demo-results
docker run --rm --platform linux/amd64 --network none --cpus=2 --memory=8g \
  -v "$PWD/demo-results:/results" relico-artifact demo
~~~

Inspect `demo-results/demo/sink-3/report.json` and
`demo-results/demo/sink-4/witness.json`. A successful demo checks both expected
outcomes. The same demo runs in GitHub Actions.

## Inspect or verify a model

The image also accepts commands. For example, run the command help or replay a bundle extracted from the archive.

~~~bash
docker run --rm --network none relico-artifact python3 tools/reverse/relico_lf.py --help
docker run --rm --network none relico-artifact bash -c \
  'mkdir /tmp/study; tar -xzf docs/lf-verification/m45-data/m5-working-study.tar.gz -C /tmp/study; find /tmp/study -name manifest.json | head'
~~~

Use `tools/reverse/replay_bundle.py BUNDLE_DIRECTORY` to replay a specific bundle. The [research guide](research-guide.md) explains the algorithm, scheduling examples, proof boundaries, queries and interpretation. The [claim ledger](claim-evidence.md) links claims to evidence.

## Troubleshooting

- If the build cannot download tools, configure Docker's network or proxy and retry. Downloads and the UCLID build require network access during image construction.
- If Docker reports an architecture mismatch, enable amd64 emulation or use an x86-64 host.
- If replay fails, inspect the mounted logs and verify the image was rebuilt from the intended revision. Replay requires no network.
- If the study runs out of memory or times out, retain the output and report the limits and failure. Changing limits changes the experimental conditions.
