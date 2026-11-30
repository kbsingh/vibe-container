#!/usr/bin/env bash
# Tests for vibe-container-run using the fake podman. Run via run_tests.sh.
set -u
REPO="${REPO:?set REPO to the repo root}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export FAKE_PODMAN_LOG="$T/podman.log"
mkdir -p "$T/home/.vibe" "$T/data"
echo 'trusted = []' >"$T/home/.vibe/trusted_folders.toml"
printf '[user]\n\tname = T\n' >"$T/home/.gitconfig"

fails=0
check() { # check <description> <condition...>
    local desc="$1"; shift
    if "$@"; then
        echo "ok   - $desc"
    else
        echo "FAIL - $desc"
        fails=$((fails + 1))
    fi
}
grep_q() { grep -q -- "$1" "$2"; }

run_env() { # common fake env
    HOME="$T/home" FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_CONTAINER_EXISTS=0 \
        bash "$REPO/vibe-container-run" "$@"
}

# --- basic run: mounts, pass-through, exit code --------------------------------
run_env "$T/data" --version >"$T/out" 2>"$T/err"
rc=$?
check "run exits 0" test "$rc" -eq 0
check "data dir mounted rw :z" grep_q "-v $T/data:/data:z" "$FAKE_PODMAN_LOG"
check "host vibe home mounted ro,z" grep_q "-v $T/home/.vibe:/vibe-home-ro:ro,z" "$FAKE_PODMAN_LOG"
check "gitconfig mounted ro,z" grep_q ":/home/vibe/.gitconfig:ro,z" "$FAKE_PODMAN_LOG"
check "vibe args passed verbatim after image" grep_q "localhost/vibe:latest --version" "$FAKE_PODMAN_LOG"
check "container labeled with marker + data dir" grep_q "vibe.container=true" "$FAKE_PODMAN_LOG"
check "read-only rootfs + hardening flags" grep_q "--read-only" "$FAKE_PODMAN_LOG"
check "untrusted dir: no --trust injected, note printed" bash -c "! grep -q -- '--trust' '$FAKE_PODMAN_LOG' && grep -q 'not in the host trusted_folders' '$T/err'"

# --- trust modes ----------------------------------------------------------------
: >"$FAKE_PODMAN_LOG"
HOME="$T/home" FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_CONTAINER_EXISTS=0 \
    VIBE_CONTAINER_TRUST=always bash "$REPO/vibe-container-run" "$T/data" --version >/dev/null 2>&1
check "VIBE_CONTAINER_TRUST=always injects --trust" grep_q "--trust" "$FAKE_PODMAN_LOG"

: >"$FAKE_PODMAN_LOG"
echo "trusted = [\"$T/data\"]" >"$T/home/.vibe/trusted_folders.toml"
run_env "$T/data" --version >/dev/null 2>&1
check "auto trusts data dir present in host trust db" grep_q "--trust" "$FAKE_PODMAN_LOG"
echo 'trusted = []' >"$T/home/.vibe/trusted_folders.toml"

# --- name sanitization ------------------------------------------------------------
: >"$FAKE_PODMAN_LOG"
mkdir -p "$T/my project"
run_env "$T/my project" --version >/dev/null 2>&1
check "dir name with space sanitized in container name" grep_q "vibe-my_project-" "$FAKE_PODMAN_LOG"

# --- guards -----------------------------------------------------------------------
run_env / --version >"$T/out" 2>"$T/err"; rc=$?
check "DATA_DIR=/ refused" bash -c "test $rc -ne 0 && grep -q 'refusing to use /' '$T/err'"

: >"$FAKE_PODMAN_LOG"
HOME="$T/home" FAKE_ROOTLESS=true FAKE_IMAGE_EXISTS=1 FAKE_CONTAINER_EXISTS=0 FAKE_PS_NAMES="vibe-other" \
    bash "$REPO/vibe-container-run" "$T/data" --version >"$T/out" 2>"$T/err"; rc=$?
check "shared data dir refused" bash -c "test $rc -ne 0 && grep -q 'already used by running container' '$T/err'"

# --- rootless enforcement ----------------------------------------------------------
HOME="$T/home" FAKE_ROOTLESS=false FAKE_IMAGE_EXISTS=1 bash "$REPO/vibe-container-run" "$T/data" --version >/dev/null 2>"$T/err"; rc=$?
check "rootful podman refused" bash -c "test $rc -ne 0 && grep -q 'rootless podman required' '$T/err'"

exit "$fails"
