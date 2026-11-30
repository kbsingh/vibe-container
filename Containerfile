# syntax=docker/dockerfile:1
#
# Container image for the Mistral Vibe CLI (github.com/mistralai/mistral-vibe).
#
# Multi-arch: the UBI10 base image and uv's standalone CPython builds are both
# published for x86_64 (amd64) and aarch64 (arm64), so this Containerfile
# builds natively on either without emulation.
#
# Build args:
#   BASE_IMAGE   base image (default: latest UBI10, freely pullable, no auth)
#   VIBE_VERSION mistral-vibe version to install (default: latest from PyPI)
#   BUILD_DATE   datestamp recorded in the image labels (set by the build script)
#   BASE_DIGEST  digest of the pulled base image (set by the build script)

ARG BASE_IMAGE=registry.access.redhat.com/ubi10/ubi:latest
FROM ${BASE_IMAGE}

ARG VIBE_VERSION=""
ARG BUILD_DATE=""
ARG BASE_DIGEST=""

LABEL org.opencontainers.image.title="mistral-vibe" \
      org.opencontainers.image.description="Mistral Vibe CLI in a rootless, SELinux-friendly container" \
      org.opencontainers.image.licenses="Apache-2.0" \
      vibe.build-version="${VIBE_VERSION}" \
      vibe.build-date="${BUILD_DATE}" \
      vibe.base-image="${BASE_IMAGE}" \
      vibe.base-digest="${BASE_DIGEST}"

# Runtime tools: git (vibe inspects repos), CA certificates + curl (TLS and the
# uv installer), tar/gzip (uv installer archives). Weak deps off to stay slim.
RUN dnf install -y --setopt=install_weak_deps=0 \
        ca-certificates curl git tar gzip \
    && dnf clean all \
    && rm -rf /var/cache/dnf

# uv, straight from the official installer; it selects the binary matching the
# build architecture (x86_64 or aarch64).
ENV UV_INSTALL_DIR=/usr/local/bin
RUN curl -LsSf https://astral.sh/uv/install.sh | sh -s -- --no-modify-path

# Python 3.14 (uv-managed standalone, GIL-enabled build) plus the vibe CLI.
# mistral-vibe needs a GIL-enabled Python >= 3.12; 3.14 is the recommended one.
# UV_TOOL_BIN_DIR puts the `vibe` binary directly on PATH.
ENV UV_PYTHON_INSTALL_DIR=/opt/uv-python \
    UV_TOOL_DIR=/opt/uv-tools \
    UV_TOOL_BIN_DIR=/usr/local/bin \
    PATH="/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin" \
    VIBE_HOME=/data/.vibe-home \
    CONTAINER_VIBE_HOME_RO=/vibe-home-ro \
    VIBE_CONTAINER_TPL=/vibe-home-ro/container_tpl \
    HOME=/home/vibe \
    TERM=xterm-256color
RUN uv python install 3.14 \
 && if [ -n "${VIBE_VERSION}" ]; then \
        uv tool install --python 3.14 "mistral-vibe==${VIBE_VERSION}"; \
    else \
        uv tool install --python 3.14 mistral-vibe; \
    fi

# Mount points and the entrypoint. The directories are world-writable so that
# a rootless container started with --userns=keep-id (any host uid) can use
# them even before volumes are mounted over. At runtime the run script mounts:
#   /data          rw  - the user's working content (also holds /data/.vibe-home,
#                        the persistent runtime VIBE_HOME seeded from -ro)
#   /vibe-home-ro  ro  - the host's $VIBE_HOME (config, .env, skills, templates)
#   /home/vibe/.gitconfig, /home/vibe/.config/git  ro - host git config
COPY entrypoint.sh /usr/local/bin/vibe-container-entrypoint
RUN chmod 0755 /usr/local/bin/vibe-container-entrypoint \
 && install -d -m 0777 /data /vibe-home-ro /home/vibe

WORKDIR /data
ENTRYPOINT ["/usr/local/bin/vibe-container-entrypoint"]
