#!/bin/sh
# Entrypoint for the mistral-vibe container.
#
# The host's $VIBE_HOME is mounted read-only at /vibe-home-ro. Vibe needs a
# writable VIBE_HOME (config, logs, sessions, history), so seed the runtime
# home (VIBE_HOME, default /data/.vibe-home) from the read-only host state.
# Because it lives in /data (the container's rw working mount), sessions,
# history and audit logs persist across container runs for that data dir and
# --resume works, while no host file outside /data is ever writable from
# inside.
#
# Only a whitelist of host files is copied (MANAGED below), fresh on every
# start - the host is the source of truth - and removed from the runtime home
# when deleted on the host. Everything else in VIBE_HOME (logs, sessions,
# vibehistory, caches) is container state and is never overwritten or deleted
# here. .env is NOT copied: the run script mounts it read-only at
# $VIBE_HOME/.env, so no credential copy ever lands in the project tree.
#
# Runs the vibe CLI with /data as the working directory. Every argument given
# to the container is passed straight through to vibe (the run wrapper decides
# about --trust); invalid arguments are reported by vibe itself, and its exit
# code is what the container exits with.
set -eu

VIBE_STATE="${VIBE_HOME:-/data/.vibe-home}"
RO_HOME="${CONTAINER_VIBE_HOME_RO:-/vibe-home-ro}"

MANAGED="config.toml hooks.toml skills agents prompts AGENTS.md"

if [ -d "$RO_HOME" ] && [ -n "$(ls -A "$RO_HOME" 2>/dev/null)" ]; then
    mkdir -p "$VIBE_STATE"
    # Credentials: link .env to the read-only host copy instead of copying it,
    # so no credential file ever lands in the project tree (and no nested file
    # mount is needed inside /data).
    if [ -f "$RO_HOME/.env" ]; then
        ln -sfn "$RO_HOME/.env" "$VIBE_STATE/.env"
    fi
    for item in $MANAGED; do
        if [ -e "$RO_HOME/$item" ]; then
            rm -rf "$VIBE_STATE/$item"
            cp -a "$RO_HOME/$item" "$VIBE_STATE/$item"
        elif [ -e "$VIBE_STATE/$item" ]; then
            rm -rf "$VIBE_STATE/$item"   # deleted on the host -> propagate
        fi
    done
fi

cd /data
exec vibe "$@"
