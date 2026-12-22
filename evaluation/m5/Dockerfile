FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive \
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64 \
    JAVA17_HOME=/usr/lib/jvm/java-17-openjdk-amd64 \
    RELICO_CACHE_DIR=/opt/relico-cache \
    ELAN_HOME=/opt/elan
ENV PATH="/opt/elan/bin:/opt/relico-cache/verifiers/bin:/opt/relico-cache/bin:/usr/lib/jvm/java-17-openjdk-amd64/bin:${PATH}"
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git unzip xz-utils tar gzip bash python3 build-essential \
    cmake time libgmp-dev openjdk-17-jdk-headless && rm -rf /var/lib/apt/lists/*
COPY lean-toolchain /opt/build/lean-toolchain
RUN curl -fsSL https://raw.githubusercontent.com/leanprover/elan/master/elan-init.sh -o /tmp/elan-init.sh \
    && sh /tmp/elan-init.sh -y --default-toolchain "$(cat /opt/build/lean-toolchain)" \
    && rm /tmp/elan-init.sh
COPY scripts/install-dependencies.sh /opt/build/install-dependencies.sh
RUN bash /opt/build/install-dependencies.sh --with-lfc --with-verifiers \
    && mkdir -p /opt/relico-cache/bin \
    && ln -s "$(find /opt/relico-cache/lf -type f -name lfc | head -n 1)" /opt/relico-cache/bin/lfc
ENV RELICO_M4_RMC=/opt/relico-cache/rmc/2.14/rmc-2.14.jar \
    LD_LIBRARY_PATH=/opt/relico-cache/verifiers/z3/4.8.8/bin
# Include the pinned benchmark checkout for optional study reruns.
RUN git clone https://github.com/lf-lang/lf-verifier-benchmarks.git /opt/bench \
    && git -C /opt/bench checkout --detach 088cb5142f9f40ae41cc98c8c76788cb3878eaeb
RUN elan toolchain install "$(cat /opt/build/lean-toolchain)" && lean --version
ARG RELICO_REVISION=unrecorded
ENV RELICO_REVISION=${RELICO_REVISION}
COPY . /opt/relico
WORKDIR /opt/relico
RUN lake build relico-lf-check-bisim relico-lf-explore relico-lf-explore-target
ENTRYPOINT ["bash", "evaluation/m5/container-entrypoint.sh"]
