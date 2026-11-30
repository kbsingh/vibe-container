# vibe container templates

This directory is mounted **read-only** into every vibe container at
`/vibe-home-ro/container_tpl`. Point `VIBE_CONTAINER_TPL_DIR` at another
directory on the host to use a different template set.

Use it as a shelf of ready-made config snippets. Copy what you need into your
real vibe home (`~/.vibe`) — containers read the real files from there:

```sh
cp env.example         ~/.vibe/.env          # then edit: add your MISTRAL_API_KEY
cp config.toml.example ~/.vibe/config.toml
cp gitconfig.example   ~/.gitconfig
```

Never put real secrets in this directory: it is visible (read-only) inside
every vibe container.
