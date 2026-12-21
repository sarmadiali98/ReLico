FROM python:3.12.10-slim-bookworm@sha256:fd95fa221297a88e1cf49c55ec1828edd7c5a428187e67b5d1805692d11588db
RUN apt-get update && apt-get install -y --no-install-recommends \
    openjdk-17-jdk-headless g++ gcc make cmake git time bash libgmp-dev ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY tools/ /opt/relico-tools/
ENV PATH="/opt/relico-tools/lean/bin:/opt/relico-tools/lf/bin:/opt/relico-tools/uclid/bin:/opt/relico-tools/z3:/usr/lib/jvm/java-17-openjdk-amd64/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ENV LD_LIBRARY_PATH=/opt/relico-tools/z3
ENV RELICO_M4_RMC=/opt/relico-tools/rmc/rmc-2.14.jar
WORKDIR /work
