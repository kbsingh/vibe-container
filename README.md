# vibe-container

Run the [Mistral Vibe CLI](https://github.com/mistralai/mistral-vibe) inside a
rootless, SELinux-friendly Podman container on Fedora/RHEL (x86_64 and
aarch64).

Each `vibe-container-run` starts one container whose working directory is a
host directory you choose, mounted at `/data`. Your vibe config and
credentials (`~/.vibe`, including `.env` with `MISTRAL_API_KEY`) are mounted
**read-only**, so you never log in inside a container and the container can
never modify host files.

## Requirements

- Fedora or RHEL with **rootless Podman >= 4** (>= 5 recommended; rootless is enforced at install and run time), `containers-common` (SELinux `:z` volume labeling), and subuid/subgid entries for your user; likely works on other Linux distros as well — open issues if you hit challenges
- Network access at build time to `registry.access.redhat.com` (UBI10 base), `github.com` (pinned uv release), and `pypi.org` (mistral-vibe); at update-check time to `pypi.org` and the base registry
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
| `install.sh [--scripts-only]` | One-time setup: pre-req checks → image build → installs commands to `~/.local/bin`, assets to `~/.local/share/vibe-container`, seeds `~/.vibe/container_tpl`, prints setup help. `--scripts-only` skips checks+build and only refreshes the wrapper scripts (use after `git pull`) |
| `vibe-container-build [--version VER] [--platform linux/arm64] ...` | Builds the image from the base image's resolved digest; smoke-tests `vibe --version` (with the real runtime flags, asserting the version); only then tags `localhost/vibe:<version>-<yyyymmddThhmmss>` and moves `localhost/vibe:latest` |
| `vibe-container-run [--name N] [--image I] <data-dir> [vibe args...]` | Runs one container on `<data-dir>` (mounted at `/data`); everything after `<data-dir>` goes verbatim to the vibe CLI |
| `vibe-container-ps [--all]` | Lists vibe containers: name, image tag, status, vibe build version, data dir, and the newest session in that data dir's `.vibe-home` (LAST SESSION) |
| `vibe-container-update [--check] [--prune] [--force]` | Checks PyPI + the base image digest for updates and rebuilds if needed; `--check` reports only (exit 0 up to date, 1 update available, 2 error/unknown), `--prune` removes old unused image tags (keeping the newest `$VIBE_CONTAINER_KEEP_TAGS`) |

Examples:

```sh
vibe-container-run ~/src/myproject                          # interactive
vibe-container-run ~/src/myproject -- -c                    # continue last session there
vibe-container-run ~/src/myproject -- -p "summarize this repo" --auto-approve   # headless
vibe-container-run --image localhost/vibe:3.1.4-20261001T120000 ~/src/old   # run a specific build
vibe-container-ps --all
```

## How it works

- **Image**: `Containerfile` builds `FROM` the base image's resolved `@sha256:` digest (default `registry.access.redhat.com/ubi10/ubi:latest`, multi-arch amd64 + arm64), installs `uv` from a version-pinned GitHub release verified by per-arch sha256, a standalone GIL-enabled Python 3.14, and `mistral-vibe` pinned to the resolved version. Version, build date, base image and base digest are image labels, so `vibe-container-ps` and `vibe-container-update` can use them.
- **Run**: rootless only (asserted), `podman run --userns=keep-id --cap-drop=ALL --security-opt=no-new-privileges --init --read-only --tmpfs /tmp --tmpfs /home/vibe`, so the container runs as your host uid, has no capabilities, a read-only root filesystem, and mounted files keep their ownership.
- **Mounts** — everything from the host is read-only (`ro,z`) except the data dir, which is your own working content:
  - `<data-dir>` → `/data:z` (rw) — the vibe working directory; also holds `/data/.vibe-home`, the persistent runtime vibe state (see below)
  - `$VIBE_HOME` (default `~/.vibe`) → `/vibe-home-ro:ro,z` — host vibe state: config, `.env` credentials, skills, templates. Never writable from inside.
  - `$VIBE_CONTAINER_TPL_DIR` (default `$VIBE_HOME/container_tpl`) → `/vibe-home-ro/container_tpl:ro,z` — your templates, always read-only in the container
  - `~/.gitconfig` → `/home/vibe/.gitconfig:ro,z` and `~/.config/git` → `/home/vibe/.config/git:ro,z` (when present) — host git config, read-only
- **Runtime state**: the entrypoint seeds `/data/.vibe-home` (the runtime `VIBE_HOME`) from the read-only `/vibe-home-ro` at container start, copying only a whitelist (`config.toml`, `hooks.toml`, `skills/`, `agents/`, `prompts/`, `AGENTS.md`) fresh each time and removing entries deleted on the host. `.env` is never copied — it is symlinked to the read-only `/vibe-home-ro/.env`. Sessions, history and logs persist with the data dir — `vibe-container-run <dir> -- -c` / `--resume` works across container restarts — and are auditable on the host at `<dir>/.vibe-home/logs/session/`. No host file outside `/data` is ever modified from inside a container. `git config --global` inside a container fails by design (read-only; if the host has no `~/.gitconfig`, git writes an ephemeral container-local one); use `git config --local` in the project or `GIT_AUTHOR_*`/`GIT_COMMITTER_*` env vars.
- **Trust**: `--trust` (which enables a project's local `.vibe/` config, hooks and `AGENTS.md`) is injected only per `VIBE_CONTAINER_TRUST`: `auto` (default) injects it when the host `trusted_folders.toml` trusts the data dir, `always` always, `never` never. Untrusted dirs get a note and run without project config. All other args pass through unvalidated and vibe's exit code propagates.
- **Naming/labels**: containers are named `vibe-<sanitized-basename>-<hash8-of-path>` (override with `--name`; a stopped leftover for the same data dir is reclaimed) and labeled `vibe.container=true` and `vibe.data-dir=<path>`; `vibe-container-ps` filters on the marker label. Two containers on the same data dir are refused unless `VIBE_CONTAINER_ALLOW_SHARED_DATA=1`.

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
| `VIBE_HOME` | `~/.vibe` | Host vibe home mounted ro at `/vibe-home-ro` |
| `VIBE_CONTAINER_TPL_DIR` | `$VIBE_HOME/container_tpl` | Template dir mounted ro at `/vibe-home-ro/container_tpl` |
| `VIBE_CONTAINER_IMAGE` | `localhost/vibe:latest` | Image `vibe-container-run` uses |
| `VIBE_CONTAINER_IMAGE_REPO` | `localhost/vibe` | Image repository for builds |
| `VIBE_CONTAINER_BASE_IMAGE` | `registry.access.redhat.com/ubi10/ubi:latest` | Base image for builds (use an `@sha256:...` digest to pin it) |
| `VIBE_VERSION` | latest from PyPI | Pin the mistral-vibe version at build time |
| `VIBE_CONTAINER_KEEP_TAGS` | `1` | How many old versioned image tags `vibe-container-update --prune` keeps as rollback points |
| `VIBE_CONTAINER_TRUST` | `auto` | `auto` = inject `--trust` only when the host trust db trusts the data dir; `always` / `never` override |
| `VIBE_CONTAINER_ALLOW_SHARED_DATA` | unset | Set to `1` to allow two containers on the same data dir (not recommended) |
| `VIBE_CONTAINER_ALLOW_ROOTFUL` | unset | Set to `1` to allow rootful podman (warned; breaks the isolation model) |

## Templates (`~/.vibe/container_tpl`)

`install.sh` seeds this directory from `templates/` (never overwriting). It
holds `env.example` (MISTRAL_API_KEY placeholder — copy to `~/.vibe/.env` and
fill in your key yourself), `config.toml.example`, `gitconfig.example`, and a
commented `hooks.toml.example`. The directory is mounted read-only into every
container, so templates are always safe from modification by the container.
Set `VIBE_CONTAINER_TPL_DIR` to use several template sets.

## Detach and Attach

* the attach/detach flow works at the podman level, Ctrl+P + Ctrl+Q will detach you
* `vibe-container-ps` will find you the container name
* `podman attach <container-name>` gets you back, reattached

## Updating and upgrading

Updates happen by **rebuilding the image**, never inside a container: containers are `--rm`, so the image is the source of truth. (The template config sets `enable_update_checks = false`; an in-container `vibe update` would be lost on exit anyway.)

```sh
vibe-container-update --check    # report only: exit 0 = up to date, 1 = update available, 2 = error/unknown
vibe-container-update            # rebuild if needed; :latest moves only after a passing smoke test
vibe-container-update --prune    # also delete old unused localhost/vibe:* tags and dangling vibe builds
vibe-container-build             # force a rebuild directly (same as install.sh's build step)
install.sh --scripts-only        # refresh the wrapper scripts after 'git pull' (no rebuild)
```

`vibe-container-update` decides by comparing:

- the target `mistral-vibe` version (`$VIBE_VERSION` if pinned, else latest on PyPI) vs the `vibe.build-version` label of `localhost/vibe:latest`, and
- the current digest of the base image recorded in the image's `vibe.base-image` label (pulled with a cached `podman pull`, then compared against the recorded `vibe.base-digest`) — so UBI security updates trigger a rebuild too. A failed base check is reported as UNKNOWN (exit 2 in `--check` mode), never as "up to date".

Version resolution at build time: `--version` flag → `$VIBE_VERSION` → latest from PyPI. Each build is tagged `localhost/vibe:<version>-<yyyymmddThhmmss>` (unique per build, so same-day rebuilds keep the old tag as a rollback point) and `localhost/vibe:latest` is moved to it only after the smoke test passes.

What that means day to day:

- **Running containers keep their old image** until restarted. `vibe-container-ps` shows each one's image tag and `VIBE BUILD` column; to move an instance, exit it and re-run the same `vibe-container-run <dir>` command (new runs default to `:latest`).
- **Rollback**: `vibe-container-run --image localhost/vibe:<old-version>-<timestamp> <dir>`, or set `VIBE_CONTAINER_IMAGE`. Old tags stay local until pruned.
- **Your host is never modified**: `/data` is written (your project + the per-dir runtime state), `~/.vibe` and everything else mounted from the host is read-only.
- **Pinning the base**: `ubi10/ubi:latest` is a moving tag, but builds already resolve it to a digest (`FROM <repo>@<digest>`); to track a different tag, set `VIBE_CONTAINER_BASE_IMAGE`.
- **Automation**: run it from a systemd user timer or cron, e.g. weekly `vibe-container-update --prune`, daily `vibe-container-update --check` (notify on exit 1). A failed build or smoke test never moves `:latest` — it stays on the last image that passed.

## Notes and limitations

- MCP servers that use OAuth store tokens in the host OS keyring, which a
  headless container does not have — use API-key/static auth (`api_key_env`)
  for MCP servers inside containers. Node-based (`npx`) MCP servers and
  ssh-agent/credential-helper workflows are not available in the image.
- Container runtime state lives in `<data-dir>/.vibe-home` (persistent,
  host-auditable). This repo's `.gitignore` covers it for this repo only;
  `vibe-container-run` warns when a data dir is a git repo without
  `.vibe-home/` ignored.
- `:z` on the mounts recursively relabels the data dir and host vibe home for
  SELinux (shared label, so several containers can share them). This changes
  host metadata and is slow on very large trees; not supported on some
  filesystems (e.g. NFS).
- Telemetry: vibe has `enable_telemetry = true` by default; the shipped
  `config.toml.example` disables it, but nothing enforces that unless you
  copy it — check `~/.vibe/config.toml` if you care.
- Host git configs using `includeIf` with host-specific `gitdir:` paths will
  not match container paths.
- `VIBE_CONTAINER_TPL` inside the container is wrapper metadata (the read-only
  template path), not a vibe CLI feature.
- Reviews: `docs/agentic-review.md` records the external review this
  hardening round addressed.

## ToDo

- `VIBE_CONTAINER_EXTRA_MOUNTS`: env var for additional host files/dirs to
  mount read-only into containers, e.g.
  `VIBE_CONTAINER_EXTRA_MOUNTS="~/.git-credentials:/home/vibe/.git-credentials:ro,z,~/.ssh:/home/vibe/.ssh:ro,z"`
  (format: comma-separated `host-path:container-path:options`). Not yet
  implemented — add in `vibe-container-run` where the mounts array is built.

## License

Apache License 2.0 — see [LICENSE](LICENSE). The image label
`org.opencontainers.image.licenses` matches.

