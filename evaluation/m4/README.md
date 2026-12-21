# M4 study protocol

The study screens all 24 pinned original LF files with LF 0.11.0's experimental verifier. Original annotations and tool errors are kept separate from custom query results. The paired study uses four queries chosen in `study.py` before measurement. It compares the bounded RMC workflow, the LF/Uclid/Z3 verifier on a custom annotation, and instrumented native LF execution.

## Measurement design

- One warm-up and three measured repetitions, with randomized tool order using seed 20261221. Each command has a 120-second timeout. Original-property screening has a 45-second timeout.
- Run in a clean Linux amd64 container with two CPUs of quota, 8 GiB RAM, no swap and networking disabled. The host is shared, so CPU scheduling and storage contention can affect measurements.
- End-to-end RMC time includes frontend, Lean translation, native compilation, query checking, full graph extraction and Lean certificate checking. LF verifier time includes its compiler and internal Uclid/Z3 verification. These workflows provide different guarantees, so ratios describe workflow cost only.
- Native LF runtime measurements exclude compilation. Compilation is timed separately. The runtime prints the queried reaction's logical time, microstep and state. Its observations must match the source reference before inclusion.
- Literal parenthesized state initializers rejected by LF 0.11.0's C target are normalized to assignment syntax in the LF comparison variants. Original inputs and hashes remain unchanged. The custom LF annotation uses a tag-end state predicate guarded by the reaction bit. The selected cases require the reference's post-reaction value to equal its tag-end value. No claim is made for arbitrary properties.
- The original LF annotations are not translated. Manual Rebeca properties are screened independently and remain unpaired until their semantics and bounds are audited.
- Record elapsed wall time, peak child RSS from Linux time(1), source hashes, results, model size and graph counts. RSS is the maximum reported process RSS, not aggregate concurrent memory. Timed-out, failed or unaligned runs are excluded from paired statistics and listed separately.

## Reproduce

Install Lean 4.32.1, LF 0.11.0, Uclid 0.9.5, Z3 4.8.8 and RMC 2.14. Set `LEAN_HOME`, `LF_HOME`, `UCLID_HOME`, `Z3_HOME` and `RMC_JAR` to their installed paths. The image preparation script stages these distributions locally, verifies the RMC checksum and builds a digest-pinned Python base image. Debian package versions can vary with repository updates. Record the resulting image ID.

~~~sh
evaluation/m4/prepare-image.sh /tmp/relico-m4-context
evaluation/m4/run-container.sh /path/to/pinned/lf-verifier-benchmarks /tmp/relico-m4-output
python3 evaluation/m4/analyze.py --study /tmp/relico-m4-output/study --out /tmp/relico-m4-analysis
~~~

The checkout must be at revision `088cb5142f9f40ae41cc98c8c76788cb3878eaeb`. The runner verifies every LF source hash and the RMC jar hash. The image contains locally installed external distributions and should not be redistributed without checking their licenses.

Manual candidates can be screened separately, outside the timed run.

~~~sh
python3 evaluation/m4/manual.py --bench-root /path/to/benchmarks \
  --rmc-jar /path/to/rmc-2.14.jar --out /tmp/relico-manual
~~~

The raw JSON contains warm-ups, individual measurements and phase timings. The analysis retains only fully aligned repetitions for its tables, ratios and plots. Logs and selected generated artifacts are retained alongside the raw data.
