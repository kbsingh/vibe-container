#!/usr/bin/env bash
# Tests for vibe-container-update --check using fake podman + fake curl.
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

LABELS='{"vibe.build-version":"3.1.5","vibe.base-digest":"sha256:aaa","vibe.base-image":"registry.access.redhat.com/ubi10/ubi:latest"}'

run_check() {
    HOME="$T" FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_LABELS_JSON="$LABELS" \
        FAKE_DIGEST="${FAKE_DIGEST:-sha256:aaa}" FAKE_PYPI_VERSION="${FAKE_PYPI_VERSION:-3.1.5}" \
        bash "$REPO/vibe-container-update" --check >"$T/out" 2>"$T/err"
    echo $?
}

# up to date: version and digest match
FAKE_DIGEST=sha256:aaa rc="$(run_check)"
check "up to date exits 0" test "$rc" -eq 0
check "up to date message" grep -q "up to date" "$T/out"
check "--check never builds" bash -c "! grep -q 'podman build' '$FAKE_PODMAN_LOG'"

# pypi newer -> update available
: >"$FAKE_PODMAN_LOG"
FAKE_DIGEST=sha256:aaa FAKE_PYPI_VERSION=9.9.9 rc="$(run_check)"
check "newer PyPI version exits 1" test "$rc" -eq 1
check "reports update available" grep -q "UPDATE AVAILABLE" "$T/out"

# base digest moved -> update available
: >"$FAKE_PODMAN_LOG"
FAKE_DIGEST=sha256:bbb rc="$(run_check)"
check "base digest move exits 1" test "$rc" -eq 1

# pin: VIBE_VERSION matching image -> up to date even if PyPI newer
: >"$FAKE_PODMAN_LOG"
FAKE_DIGEST=sha256:aaa FAKE_PYPI_VERSION=9.9.9 rc="$(HOME="$T" VIBE_VERSION=3.1.5 FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_LABELS_JSON="$LABELS" FAKE_DIGEST=sha256:aaa FAKE_PYPI_VERSION=9.9.9 bash "$REPO/vibe-container-update" --check >"$T/out" 2>&1; echo $?)"
check "matching pin exits 0 despite newer PyPI" test "$rc" -eq 0
check "pin reported" grep -q "pinned via VIBE_VERSION" "$T/out"

# pin: VIBE_VERSION different from image -> update available
FAKE_PYPI_VERSION=9.9.9 rc="$(HOME="$T" VIBE_VERSION=3.1.4 FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_LABELS_JSON="$LABELS" FAKE_DIGEST=sha256:aaa bash "$REPO/vibe-container-update" --check >"$T/out" 2>&1; echo $?)"
check "mismatched pin exits 1" test "$rc" -eq 1

exit "$fails"
