# Shared constants and helpers for the vibe-container tooling.
#
# Sourced by the vibe-container-* scripts after they compute SCRIPT_DIR (the
# directory of the running script). Every value can be overridden via the
# environment; see README.md for the full list. This file lives next to the
# scripts in the repo and is installed to ~/.local/share/vibe-container.

# Container image repository. Tags are appended to this: :latest (moving
# pointer to the newest build) and :<vibe-version>-<yyyymmdd> (exact builds).
VIBE_CONTAINER_IMAGE_REPO="${VIBE_CONTAINER_IMAGE_REPO:-localhost/vibe}"

# Default base image for builds: latest UBI10 (multi-arch, no auth needed).
VIBE_CONTAINER_BASE_IMAGE="${VIBE_CONTAINER_BASE_IMAGE:-registry.access.redhat.com/ubi10/ubi:latest}"

# Paths inside the container.
#
# Everything mounted from the host is READ-ONLY (ro,z) except the data dir,
# which is the user's own working content and the container's designated
# context. Vibe needs a writable VIBE_HOME at runtime (logs, sessions, locks,
# history), so the host $VIBE_HOME is mounted read-only at /vibe-home-ro and
# the entrypoint seeds the writable runtime home /data/.vibe-home from it.
# Runtime state therefore persists with the data dir (sessions, history,
# audit logs; --resume works) while no host file outside /data is ever
# writable from inside the container.
CONTAINER_DATA_DIR="/data"                        # host data dir, mounted rw (:z)
CONTAINER_VIBE_HOME="/data/.vibe-home"            # writable runtime VIBE_HOME (persists in data dir)
CONTAINER_VIBE_HOME_RO="/vibe-home-ro"            # host $VIBE_HOME, mounted ro (:ro,z)
CONTAINER_TPL_DIR="/vibe-home-ro/container_tpl"   # template dir, read-only
CONTAINER_HOME="/home/vibe"                       # container-local $HOME (git config ro,z)

# Container labels. vibe.container marks our containers for vibe-container-ps;
# vibe.data-dir records which host directory a container works on.
# vibe.build-version / vibe.build-date come from the image labels at build time.
LABEL_MARKER="vibe.container=true"
LABEL_DATA_DIR="vibe.data-dir"
LABEL_BUILD_VERSION="vibe.build-version"
LABEL_BUILD_DATE="vibe.build-date"
LABEL_BASE_IMAGE="vibe.base-image"
LABEL_BASE_DIGEST="vibe.base-digest"

# vibe_container_resolve_asset_dir SCRIPT_DIR
# Echo the directory holding Containerfile, entrypoint.sh and this file:
# the script's own directory when running from the git repo, otherwise the
# installed share directory (~/.local/share/vibe-container, made by install.sh).
vibe_container_resolve_asset_dir() {
    local script_dir="$1"
    if [[ -f "$script_dir/vibe-container-env.sh" && -f "$script_dir/Containerfile" ]]; then
        printf '%s\n' "$script_dir"
    else
        printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/vibe-container"
    fi
}

# vibe_container_require_assets ASSET_DIR - die with a clear message when the
# assets are missing (scripts copied somewhere without install.sh).
vibe_container_require_assets() {
    local dir="$1"
    if [[ ! -f "$dir/vibe-container-env.sh" || ! -f "$dir/Containerfile" || ! -f "$dir/entrypoint.sh" ]]; then
        echo "error: vibe-container assets (Containerfile, entrypoint.sh, vibe-container-env.sh)" >&2
        echo "not found in '$dir'. Run install.sh from the vibe-container repo first." >&2
        exit 1
    fi
}

# vibe_container_podman_extra_args - print extra arguments for podman on this
# host, one per line. Rootless podman on a host without a systemd user session
# (no lingering) warns - and for 'podman build', fails inside crun with an
# sd-bus "Access denied" error - when the systemd cgroup manager is selected,
# so pass --cgroup-manager=cgroupfs explicitly. Usage:
#   mapfile -t PODMAN_EXTRA < <(vibe_container_podman_extra_args)
#   podman "${PODMAN_EXTRA[@]}" run ...
vibe_container_podman_extra_args() {
    if [[ "$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null)" == "true" ]]; then
        printf '%s\n' --cgroup-manager=cgroupfs
    fi
}
