# vibe container templates

This directory is mounted **read-only** into every vibe container at
`/vibe-home-ro/container_tpl`. Point `VIBE_CONTAINER_TPL_DIR` at another
directory on the host to use a different template set.

Use it as a shelf of ready-made config snippets. Copy what you need into your
real vibe home (`~/.vibe`) — containers read the real files from there.
Use `cp -n` (never overwrite) and then edit, so an existing `.env` with your
real API key or an existing git identity is not clobbered:

```sh
cp -n env.example         ~/.vibe/.env          # then edit: add your MISTRAL_API_KEY
cp -n config.toml.example ~/.vibe/config.toml
cp -n gitconfig.example   ~/.gitconfig
```

Never put real secrets in this directory: it is visible (read-only) inside
every vibe container.
