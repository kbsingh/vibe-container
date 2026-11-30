#!/bin/sh
# Entrypoint for the mistral-vibe container.
#
# The host's $VIBE_HOME is mounted read-only at /vibe-home-ro. Vibe needs a
# writable VIBE_HOME (config, .env, logs, sessions, history), so seed the
# runtime home /data/.vibe-home from the read-only host state. Because it
# lives in /data (the container's rw working mount), sessions, history and
# audit logs persist across container runs for that data dir and --resume
# works, while no host file outside /data is ever writable from inside.
# logs/ is excluded from the seed: session/audit logs accumulate only in the
# per-data-dir state, never copied back and forth with the host.
#
# Runs the vibe CLI with /data as the working directory. Every argument given
# to the container is passed straight through to vibe; the only flag we add is
# --trust, so the /data workdir does not trigger the interactive trust prompt
# (the host's trusted_folders.toml cannot match the container path /data).
# Invalid user arguments are reported by vibe itself, and its exit code is
# what the container exits with.
set -eu

VIBE_STATE=/data/.vibe-home
if [ -d /vibe-home-ro ] && [ -n "$(ls -A /vibe-home-ro 2>/dev/null)" ]; then
    mkdir -p "$VIBE_STATE"
    tar -C /vibe-home-ro --exclude=./logs -cf - . | tar -C "$VIBE_STATE" -xf -
fi

cd /data
exec vibe --trust "$@"
