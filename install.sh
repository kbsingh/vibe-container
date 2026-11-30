#!/usr/bin/env bash
# install.sh - one-time setup for the vibe-container tooling.
#
#   1. checks prerequisites (podman rootless, version, subuid/subgid, SELinux
#      tooling, base image and PyPI reachable, vibe home present, ...)
#   2. builds the container image via vibe-container-build
#   3. installs the vibe-container-* commands into ~/.local/bin and their
#      assets (Containerfile, entrypoint.sh, vibe-container-env.sh) into
#      ~/.local/share/vibe-container
#   4. seeds the container template dir (~/.vibe/container_tpl) from
#      templates/ if it does not exist yet (never overwrites)
#   5. prints setup instructions
#
# Any hard check failure aborts before anything is built or installed.
# Extra arguments are passed to vibe-container-build (e.g. --version 3.1.5).
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# shellcheck source=vibe-container-env.sh
source "$REPO_DIR/vibe-container-env.sh"

# --scripts-only: skip the prerequisite checks and the image build; just
# (re)install the commands and assets and refresh the template dir seed. Use
# after 'git pull' to update the wrapper tooling without rebuilding the image.
SCRIPTS_ONLY=0
if [[ "${1:-}" == "--scripts-only" ]]; then
    SCRIPTS_ONLY=1
    shift
fi

failures=0
section() { printf '\n== %s ==\n' "$1"; }
pass()    { printf '  PASS  %s\n' "$1"; }
warn()    { printf '  WARN  %s\n' "$1"; }
fail()    { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }

VIBE_HOME_HOST="${VIBE_HOME:-$HOME/.vibe}"
TPL_DIR="${VIBE_CONTAINER_TPL_DIR:-$VIBE_HOME_HOST/container_tpl}"

if [[ "$SCRIPTS_ONLY" -eq 1 ]]; then
    echo "install.sh: --scripts-only: skipping prerequisite checks and image build"
else
section "Prerequisite checks"

# 1. podman present, rootless, and actually running rootless. The whole
# security model (userns=keep-id ownership, read-only host mounts) depends on
# rootless operation; a rootful podman would silently break it. Override only
# with VIBE_CONTAINER_ALLOW_ROOTFUL=1, with the warning below.
if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
    if [[ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == "true" ]]; then
        pass "podman present and rootless ($(podman --version))"
    elif [[ "${VIBE_CONTAINER_ALLOW_ROOTFUL:-0}" == "1" ]]; then
        warn "podman is running ROOTFUL (VIBE_CONTAINER_ALLOW_ROOTFUL=1 override); the container will run as root and host mounts lose their protection"
    else
        fail "podman is not running rootless (e.g. run via sudo?). Re-run as your normal user; override with VIBE_CONTAINER_ALLOW_ROOTFUL=1 if you really mean it"
    fi
else
    fail "podman not usable (install with: sudo dnf install podman)"
fi

# 2. podman version: >= 4 required (--userns=keep-id), >= 5 recommended.
if command -v podman >/dev/null 2>&1; then
    ver="$(podman --version | awk '{print $3}')"
    major="${ver%%.*}"
    if [[ "$major" -ge 5 ]]; then
        pass "podman version $ver (>= 5)"
    elif [[ "$major" -eq 4 ]]; then
        warn "podman version $ver works, but >= 5 is recommended"
    else
        fail "podman version $ver too old (need >= 4 for --userns=keep-id)"
    fi
fi

# 3. subuid/subgid entries for the current user (rootless user namespaces).
user="$(id -un)"
if grep -q "^${user}:" /etc/subuid 2>/dev/null && grep -q "^${user}:" /etc/subgid 2>/dev/null; then
    pass "subuid/subgid entries exist for '$user'"
else
    fail "no subuid/subgid entry for '$user' (e.g.: sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 '$user', then re-login)"
fi

# 4. SELinux tooling (volume mounts rely on :z labeling via containers-common).
if command -v getenforce >/dev/null 2>&1; then
    pass "SELinux $(getenforce); volume mounts use :z labels"
else
    warn "getenforce not found; if SELinux is enforcing, ensure containers-common is installed (sudo dnf install containers-common)"
fi

# 5. Base image reachable (UBI images pull without authentication).
if command -v podman >/dev/null 2>&1 && podman manifest inspect "$VIBE_CONTAINER_BASE_IMAGE" >/dev/null 2>&1; then
    pass "base image reachable: $VIBE_CONTAINER_BASE_IMAGE"
else
    fail "cannot pull/inspect base image $VIBE_CONTAINER_BASE_IMAGE (network or registry issue?)"
fi

# 6. PyPI reachable (the build installs mistral-vibe from PyPI).
if command -v curl >/dev/null 2>&1 && curl -fsSI -o /dev/null https://pypi.org/simple/ 2>/dev/null; then
    pass "pypi.org reachable (via curl)"
elif command -v python3 >/dev/null 2>&1 && python3 -c 'import urllib.request; urllib.request.urlopen("https://pypi.org/simple/", timeout=10)' 2>/dev/null; then
    pass "pypi.org reachable (via python3)"
else
    fail "cannot reach pypi.org (needed to install mistral-vibe during the build)"
fi

# 7. python3 (used by the scripts for the PyPI lookup and session listing).
if command -v python3 >/dev/null 2>&1; then
    pass "python3 present ($(python3 --version 2>&1))"
else
    fail "python3 not found (dnf install python3)"
fi

# 8. Vibe home exists, and .env carries a MISTRAL_API_KEY line (presence
#    check only - the value is never read or printed; browser sign-in cannot
#    work inside a container, so the API key is the auth path there).
if [[ -d "$VIBE_HOME_HOST" ]]; then
    pass "vibe home exists: $VIBE_HOME_HOST"
    if [[ -f "$VIBE_HOME_HOST/.env" ]] && grep -q '^MISTRAL_API_KEY=' "$VIBE_HOME_HOST/.env"; then
        pass "MISTRAL_API_KEY is present in $VIBE_HOME_HOST/.env"
    else
        warn "no 'MISTRAL_API_KEY=' line in $VIBE_HOME_HOST/.env (presence check only) - add your key there yourself; see $TPL_DIR/env.example"
    fi
else
    fail "vibe home $VIBE_HOME_HOST not found; run vibe once on the host to create it, or set VIBE_HOME"
fi

if [[ "$failures" -gt 0 ]]; then
    echo
    echo "install.sh: $failures prerequisite check(s) FAILED - fix the above and re-run." >&2
    exit 1
fi

section "Building the container image"
bash "$REPO_DIR/vibe-container-build" "$@"
fi

section "Installing scripts"
BIN_DIR="$HOME/.local/bin"
SHARE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/vibe-container"
mkdir -p "$BIN_DIR" "$SHARE_DIR"
install -m 0644 "$REPO_DIR/vibe-container-env.sh" "$REPO_DIR/Containerfile" "$SHARE_DIR/"
install -m 0755 "$REPO_DIR/entrypoint.sh" "$SHARE_DIR/"
install -m 0755 "$REPO_DIR/vibe-container-build" "$REPO_DIR/vibe-container-run" "$REPO_DIR/vibe-container-ps" "$REPO_DIR/vibe-container-update" "$BIN_DIR/"
pass "commands installed to $BIN_DIR (vibe-container-build, vibe-container-run, vibe-container-ps, vibe-container-update)"
pass "assets installed to $SHARE_DIR"
case ":$PATH:" in
    *":$BIN_DIR:"*) pass "$BIN_DIR is in PATH" ;;
    *) warn "$BIN_DIR is not in PATH - add: export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

section "Seeding the container template dir"
if [[ -d "$TPL_DIR" ]]; then
    pass "template dir already exists: $TPL_DIR (left untouched)"
else
    mkdir -p "$TPL_DIR"
    cp "$REPO_DIR"/templates/* "$TPL_DIR/"
    pass "created $TPL_DIR from templates/ (mounted read-only inside containers)"
fi

section "Setup instructions"
cat <<EOF

Done. Next steps:

1. API key (required inside containers - browser sign-in cannot work there):
   make sure $VIBE_HOME_HOST/.env contains a line 'MISTRAL_API_KEY=...' - edit
   the file yourself and add your key. A placeholder is available at:
       $TPL_DIR/env.example

2. Optional config - copy and adjust the examples from $TPL_DIR:
       cp $TPL_DIR/config.toml.example $VIBE_HOME_HOST/config.toml
       cp $TPL_DIR/gitconfig.example ~/.gitconfig

3. Run vibe in a project directory (extra vibe CLI args pass straight through):
       vibe-container-run /path/to/project
       vibe-container-run /path/to/project -- -p "summarize this repo" --auto-approve

4. List running vibe containers:
       vibe-container-ps            # add --all to include stopped ones

5. Update the image (new mistral-vibe release or new UBI base):
       vibe-container-update --check   # report only (exit 1 = update available)
       vibe-container-update            # rebuild if needed, moves :latest
       vibe-container-update --prune    # also remove old unused image tags
   Or force a rebuild directly:
       vibe-container-build         # tags $VIBE_CONTAINER_IMAGE_REPO:<version>-<date> + :latest

Environment variables:
  VIBE_HOME                 host vibe home, mounted ro at /vibe-home-ro; runtime state
                            persists in <data-dir>/.vibe-home (default ~/.vibe)
  VIBE_CONTAINER_TPL_DIR    template dir, mounted ro at /vibe-home-ro/container_tpl
                            (default \$VIBE_HOME/container_tpl)
  VIBE_CONTAINER_IMAGE      image vibe-container-run uses (default $VIBE_CONTAINER_IMAGE_REPO:latest)
  VIBE_CONTAINER_IMAGE_REPO image repository (default $VIBE_CONTAINER_IMAGE_REPO)
  VIBE_CONTAINER_BASE_IMAGE base image for builds (default $VIBE_CONTAINER_BASE_IMAGE)
  VIBE_VERSION              pin the mistral-vibe version at build time

EOF
