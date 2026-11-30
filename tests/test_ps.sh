#!/usr/bin/env bash
# Tests for vibe-container-ps: LAST SESSION must be read from a real-schema
# meta.json (environment.working_directory) under logs/session/unified/<id>/.
set -u
REPO="${REPO:?set REPO to the repo root}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export FAKE_PODMAN_LOG="$T/podman.log"

fails=0
check() {
    local desc="$1"; shift
    if "$@"; then echo "ok   - $desc"; else echo "FAIL - $desc"; fails=$((fails + 1)); fi
}

# fixture: data dir with a real-schema session file
mkdir -p "$T/data/.vibe-home/logs/session/unified/abc123"
cp "$REPO/tests/fixtures/meta.json" "$T/data/.vibe-home/logs/session/unified/abc123/meta.json"

export FAKE_PS_JSON="[{\"Names\":[\"vibe-x\"],\"Image\":\"localhost/vibe:latest\",\"Status\":\"Up 5 minutes\",\"State\":\"running\",\"Labels\":{\"vibe.container\":\"true\",\"vibe.data-dir\":\"$T/data\",\"vibe.build-version\":\"3.1.5\"}}]"
out="$(HOME="$T" FAKE_ROOTLESS=true bash "$REPO/vibe-container-ps" 2>/dev/null)"
check "LAST SESSION shows fixture title" bash -c "printf '%s' '$out' | grep -q 'fix the parser bug'"
check "row shows image tag and data dir" bash -c "printf '%s' '$out' | grep -q 'localhost/vibe:latest' && printf '%s' '$out' | grep -q '$T/data'"

export FAKE_PS_JSON="[]"
out="$(HOME="$T" FAKE_ROOTLESS=true bash "$REPO/vibe-container-ps" 2>/dev/null)"
check "empty state message" bash -c "printf '%s' '$out' | grep -q 'No vibe containers running'"

exit "$fails"
