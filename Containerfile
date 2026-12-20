# A toolchain image for Rattle, https://github.com/anthropics/rattle.
#
#   bootstrapper  builds the compiler from source. scripts/bootstrap runs it, with the build folder on the host.
#   toolchain     holds that compiler, Bazelisk and the source it was built from. scripts/image builds it.
#
# Builds with Podman or Docker. versions.env has the build arguments.

ARG BASE_IMAGE=docker.io/library/ubuntu:24.04

FROM ${BASE_IMAGE} AS base
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# Rattle asks for Bash 4.4 or later, GNU coreutils 8.31 or later and gcc. Ubuntu 24.04 has Bash 5.2 and coreutils 9.4.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl g++ gcc git libc6-dev python3 unzip xz-utils zip \
 && rm -rf /var/lib/apt/lists/*

# The whole repository, because the build reads antt/ and x86-model/ beside rattle/.
FROM base AS source
ARG RATTLE_REPOSITORY=https://github.com/anthropics/rattle
ARG RATTLE_COMMIT
RUN test -n "$RATTLE_COMMIT" || { echo "RATTLE_COMMIT is empty: pass the build arguments in versions.env" >&2; exit 1; } \
 && git init -q /opt/rattle \
 && git -C /opt/rattle fetch -q --depth 1 "$RATTLE_REPOSITORY" "$RATTLE_COMMIT" \
 && git -C /opt/rattle checkout -q FETCH_HEAD \
 && test "$(git -C /opt/rattle rev-parse HEAD)" = "$RATTLE_COMMIT"

FROM source AS bootstrapper
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
    | sh -s -- -y --no-modify-path --profile minimal --default-toolchain none
# The nightly that antt/rust-toolchain.toml names, with the musl target that bootstrap.sh links antt for.
RUN cd /opt/rattle/antt \
 && channel=$(sed -n 's/^channel = "\(.*\)"$/\1/p' rust-toolchain.toml) \
 && test -n "$channel" \
 && rustup toolchain install "$channel" --profile minimal --component clippy,rustfmt \
      --target x86_64-unknown-linux-musl
WORKDIR /opt/rattle/rattle
CMD ["./bootstrap.sh"]

FROM source AS toolchain
ARG RATTLE_COMMIT
ARG BAZELISK_VERSION
ARG BAZELISK_SHA256
RUN curl -fsSLo /usr/local/bin/bazel \
      "https://github.com/bazelbuild/bazelisk/releases/download/v${BAZELISK_VERSION}/bazelisk-linux-amd64" \
 && echo "${BAZELISK_SHA256}  /usr/local/bin/bazel" | sha256sum -c - \
 && chmod 755 /usr/local/bin/bazel
# Bazelisk keeps the Bazel that .bazelversion names here, outside the cache volume that scripts/rattle mounts.
ENV BAZELISK_HOME=/opt/bazelisk
RUN cd /opt/rattle/rattle && bazel --version
# The compiler from scripts/bootstrap, where Rattle's BUILD.bazel looks for it.
ARG RATTLE_BINARY=dist/rattle
COPY ${RATTLE_BINARY} /opt/rattle/rattle/build/rattle
RUN test -x /opt/rattle/rattle/build/rattle
COPY template /opt/rattle-template
LABEL org.opencontainers.image.source="https://github.com/ngmisl/rattle-toolchain" \
      org.opencontainers.image.description="Rattle compiler, bootstrapped from source, with Bazelisk" \
      org.opencontainers.image.licenses="Apache-2.0 AND MIT" \
      rattle.commit="${RATTLE_COMMIT}"
WORKDIR /work
CMD ["bash"]
