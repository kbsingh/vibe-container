#!/bin/sh
# Entrypoint for the mistral-vibe container.
#
# Runs the vibe CLI with /data as the working directory. Every argument given
# to the container is passed straight through to vibe; the only flag we add is
# --trust, so the /data workdir does not trigger the interactive trust prompt
# (the host's trusted_folders.toml cannot match the container path /data).
# Invalid user arguments are reported by vibe itself, and its exit code is
# what the container exits with.
set -eu

cd /data
exec vibe --trust "$@"
