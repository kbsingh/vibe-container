# vibe-container

Run the [Mistral Vibe CLI](https://github.com/mistralai/mistral-vibe) inside a
rootless, SELinux-friendly Podman container on Fedora/RHEL (x86_64 and
aarch64).

Each `vibe-container-run` starts one container whose working directory is a
host directory you choose, mounted at `/data`. Your vibe config and
credentials (`~/.vibe`, including `.env` with `MISTRAL_API_KEY`) are mounted
in, so you never log in inside a container.

## Requirements

- Fedora or RHEL with **rootless Podman >= 4** (>= 5 recommended), `containers-common` (SELinux `:z` volume labeling), and subuid/subgid entries for your user
- Network access to `registry.access.redhat.com` (UBI10 base), `astral.sh` (uv), and `pypi.org` (mistral-vibe) at build time
- An existing vibe home (`~/.vibe`) with `MISTRAL_API_KEY` in `~/.vibe/.env` — browser sign-in cannot work inside a container, the API key is the auth path

## Quick start

```sh
git clone <this repo> vibe-container && cd vibe-container
./install.sh                 # checks prereqs, builds the image, installs the commands
$EDITOR ~/.vibe/.env         # add MISTRAL_API_KEY=... yourself
vibe-container-run ~/src/myproject
```

## Commands

| Command | What it does |
|---|---|
| `install.sh` | One-time setup: pre-req checks → image build → installs commands to `~/.local/bin`, assets to `~/.local/share/vibe-container`, seeds `~/.vibe/container_tpl`, prints setup help |
| `vibe-container-build [--version VER] [--platform linux/arm64] ...` | Builds the image; tags `localhost/vibe:<version>-<yyyymmdd>` and `localhost/vibe:latest`; smoke-tests `vibe --version` |
| `vibe-container-run [--name N] [--image I] <data-dir> [vibe args...]` | Runs one container on `<data-dir>` (mounted at `/data`); everything after `<data-dir>` goes verbatim to the vibe CLI |
| `vibe-container-ps [--all]` | Lists vibe containers (name, image tag, status, vibe build version, data dir) plus the last container session activity |
| `vibe-container-update [--check] [--prune] [--force]` | Checks PyPI + the UBI base digest for updates and rebuilds if needed; `--check` reports only, `--prune` removes old unused image tags |

Examples:

```sh
vibe-container-run ~/src/myproject                          # interactive
vibe-container-run ~/src/myproject -- -c                    # continue last session there
vibe-container-run ~/src/myproject -- -p "summarize this repo" --auto-approve   # headless
vibe-container-run --image localhost/vibe:3.1.4-20261001 ~/src/old   # run a specific build
vibe-container-ps --all
```

## How it works

- **Image**: `Containerfile` builds on `registry.access.redhat.com/ubi10/ubi:latest` (multi-arch: amd64 + arm64), installs `uv` from astral.sh, a standalone GIL-enabled Python 3.14, and `mistral-vibe` pinned to the resolved version. Version and build date are image labels, so `vibe-container-ps` can show them.
- **Run**: rootless `podman run --userns=keep-id --cap-drop=ALL`, so the container runs as your host uid and mounted files keep their ownership.
- **Mounts** (SELinux `:z` shared labels):
  - `<data-dir>` → `/data:z` (rw) — the vibe working directory
  - `$VIBE_HOME` (default `~/.vibe`) → `/vibe-home:z` (rw) — config, `.env` credentials, skills, session logs
  - `$VIBE_CONTAINER_TPL_DIR` (default `$VIBE_HOME/container_tpl`) → `/vibe-home/container_tpl:ro,z` — your templates, always read-only in the container
  - `~/.gitconfig` → `/home/vibe/.gitconfig:ro` (if present)
- **Entrypoint**: `exec vibe --trust "$@"` in `/data`. `--trust` is the only injected flag (the host trust database cannot match the container path `/data`); all other args pass through unvalidated and vibe's exit code propagates.
- **Naming/labels**: containers are named `vibe-<basename>-<hash8-of-path>` (override with `--name`) and labeled `vibe.container=true` and `vibe.data-dir=<path>`; `vibe-container-ps` filters on the marker label.

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
| `VIBE_HOME` | `~/.vibe` | Host vibe home mounted rw at `/vibe-home` |
| `VIBE_CONTAINER_TPL_DIR` | `$VIBE_HOME/container_tpl` | Template dir mounted ro at `/vibe-home/container_tpl` |
| `VIBE_CONTAINER_IMAGE` | `localhost/vibe:latest` | Image `vibe-container-run` uses |
| `VIBE_CONTAINER_IMAGE_REPO` | `localhost/vibe` | Image repository for builds |
| `VIBE_CONTAINER_BASE_IMAGE` | `registry.access.redhat.com/ubi10/ubi:latest` | Base image for builds (use an `@sha256:...` digest to pin it) |
| `VIBE_VERSION` | latest from PyPI | Pin the mistral-vibe version at build time |

## Templates (`~/.vibe/container_tpl`)

`install.sh` seeds this directory from `templates/` (never overwriting). It
holds `env.example` (MISTRAL_API_KEY placeholder — copy to `~/.vibe/.env` and
fill in your key yourself), `config.toml.example`, `gitconfig.example`, and a
commented `hooks.toml.example`. The directory is mounted read-only into every
container, so templates are always safe from modification by the container.
Set `VIBE_CONTAINER_TPL_DIR` to use several template sets.

## Updating and upgrading

Updates happen by **rebuilding the image**, never inside a container: containers are `--rm`, so the image is the source of truth. (The template config sets `enable_update_checks = false`; an in-container `vibe update` would be lost on exit anyway.)

```sh
vibe-container-update --check    # report only: exit 0 = up to date, 1 = update available
vibe-container-update            # rebuild if needed; moves :latest after a successful build + smoke test
vibe-container-update --prune    # also delete old unused localhost/vibe:* tags and dangling vibe builds
vibe-container-build             # force a rebuild directly (same as install.sh's build step)
```

`vibe-container-update` decides by comparing:

- the latest `mistral-vibe` on PyPI vs the `vibe.build-version` label of `localhost/vibe:latest`, and
- the remote digest of the base image (a registry HEAD request, no download) vs the `vibe.base-digest` label recorded at build time — so UBI security updates trigger a rebuild too.

Version resolution at build time: `--version` flag → `$VIBE_VERSION` → latest from PyPI. Each build is tagged `localhost/vibe:<version>-<yyyymmdd>` and `localhost/vibe:latest` is moved to it.

What that means day to day:

- **Running containers keep their old image** until restarted. `vibe-container-ps` shows each one's image tag and `VIBE BUILD` column; to move an instance, exit it and re-run the same `vibe-container-run <dir>` command (new runs default to `:latest`).
- **Rollback**: `vibe-container-run --image localhost/vibe:<old-version>-<date> <dir>`, or set `VIBE_CONTAINER_IMAGE`. Old tags stay local until pruned.
- **Your data is never touched**: `/data` and `~/.vibe` (sessions, history, `.env`, skills) are mounts, not image content.
- **Pinning the base**: `ubi10/ubi:latest` is a moving tag; to freeze it, set `VIBE_CONTAINER_BASE_IMAGE` to a digest, e.g. `registry.access.redhat.com/ubi10/ubi@sha256:...`.
- **Automation**: run it from a systemd user timer or cron, e.g. weekly `vibe-container-update --prune`, daily `vibe-container-update --check` (notify when exit code is 1). A failed build never moves `:latest` — it stays on the last image that passed the smoke test.

## Notes and limitations

- MCP servers that use OAuth store tokens in the host OS keyring, which a
  headless container does not have — use API-key/static auth (`api_key_env`)
  for MCP servers inside containers.
- Sessions from all containers share `$VIBE_HOME/logs/session` (each records
  its cwd); `vibe-container-ps` reports the newest one with `cwd=/data`.
- To update vibe, see "Updating and upgrading" below (usually
  `vibe-container-update`); the new image gets a new versioned tag and
  `latest` moves to it. Old tags stay available for rollback via `--image`.

## Repo layout

```
├── Containerfile          # UBI10-based image, multi-arch
├── entrypoint.sh          # exec vibe --trust "$@" in /data
├── install.sh             # prereq checks + build + install + instructions
├── vibe-container-build   # build the image (versioned + latest tags)
├── vibe-container-run     # run one instance on a data dir
├── vibe-container-ps      # list running vibe containers
├── vibe-container-update  # check for/apply updates, optional prune of old images
├── vibe-container-env.sh  # shared constants, sourced by the scripts
├── templates/             # seeds ~/.vibe/container_tpl
└── README.md
```
