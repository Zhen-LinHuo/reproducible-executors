# Agent Instructions

## Scope

This repository builds one reproducible CI **job executor** image (NOT a runner) from a declarative Guix System configuration. The agent may:

- Edit `executor/guixsd/config.scm`, `executor/guixsd/manifest.scm`, `executor/guixsd/inject.py`, `.guix/channels.scm`, and workflow YAML files
- Build and test the image locally (podman or docker)
- Push the executor image to GHCR through CI
- Update the pinned channel commit

The agent must NOT:

- Modify upstream Guix package definitions (contribute upstream instead)
- Bypass CI to push the executor image directly to GHCR
- Hardcode credentials in configs (use GitHub Secrets)

## Working style

Concise, present-tense, forward-looking. State rules, not history.

## Principles

- **Declarative first** — All system configuration lives in `executor/guixsd/config.scm` and `manifest.scm`. Imperative steps belong in CI workflow steps or in `inject.py`, and only where unavoidable.
- **The image is produced in two stages** — `guix system image -t docker` exports a *raw* tarball; `inject.py` then writes the activation-time files (`/bin`, `/lib64`, `/run/current-system`, `/root`, `/etc`) into the layer tar and regenerates `config.json` — deterministically, with no `podman commit`. Never publish the raw tarball: without the injection it has no `/bin`, no `/etc` and no build users.
- **Reproducibility over convenience** — Pin the channel commit, keep the channel introduction verbatim from upstream, verify rebuilds are bit-identical.
- **Fat executor, stateless runner** — The executor carries `guix`, `make`, `uv`, `python3`, `node`, `gcc-toolchain`, `git`, `bash` and the CI tools a project's own steps call; the runner stays thin.
- **The recipe is the single source for what ships** — `config.scm` decides the image; `manifest.scm` expresses the same set for local use; `docs/toolchain.md` is *generated* from `config.scm` by `report-toolchain.scm` and CI fails when it is stale. Never hand-edit `docs/toolchain.md`, and never add a third hand-maintained copy of the list.
- **Inclusion rule** — the image is public, so every package comes from official Guix; a language enters only when Guix itself completes that language's dependency resolution. A tool that lives only in a channel we own (pnpm in capsa) stays out, and the project that wants it declares the channel.
- **Verification: run the change, don't describe it** — Before declaring work done, build the image, run `inject.py`, and boot the result to probe the toolchain, the build users, the CA bundle and `/etc/services`.

## Completion discipline

Before declaring work done:

- Check the change's blast radius (the image is used by both CI stages and by the deployment containers)
- Update every affected project document — README, `docs/using-it.md`, this file, VERSION
- Regenerate `docs/toolchain.md` if the package list changed (`guix repl executor/guixsd/report-toolchain.scm > docs/toolchain.md`); CI fails when it is stale
- Verify the image builds successfully (or explain why it can't be verified)
- Confirm `guix system image -t docker executor/guixsd/config.scm` completes without errors, and that `inject.py` finishes cleanly
- Confirm the self-bootstrapping workflow still passes: the image must be able to rebuild itself
