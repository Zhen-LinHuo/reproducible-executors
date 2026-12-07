# Reproducible CI Executors

A **job executor** image for CI, built declaratively with Guix System: the
container a job actually runs in, not the runner that schedules it. The same
recipe and the same pinned channel commit produce the same image, byte for
byte.

```bash
podman pull ghcr.io/zhen-linhuo/reproducible-executors/executor-guixsd:latest
```

## Start here

| Page | What you get |
|:--|:--|
| [Using the image](using-it.md) | how to run a job in it, the two setup steps every job needs, and what to do when a tool is missing |
| [What is inside](toolchain.md) | every package and its version — generated from the recipe, so it is never stale |
| [Substitutes](substitute-sources.md) | which build farms the image can be fetched from, and in what order |

## What it is for

CI needs two things, and this repository builds the second:

1. **Runner** — polls the job queue and starts job containers. Not built here.
2. **Job executor** — the environment a job runs in. **This repository.**

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    container:
      image: ghcr.io/zhen-linhuo/reproducible-executors/executor-guixsd:v0.2.3
      options: --privileged
    steps:
      - run: echo "/run/current-system/profile/bin" >> "$GITHUB_PATH"
      - uses: actions/checkout@v4
      - run: make check
```

Two properties make it worth using over a stock image:

- **Reproducible** — one declarative file in git decides the environment, and
  the same inputs produce the same image digest. Verified by rebuilding the
  same commit twice and comparing what the registry reports.
- **Self-bootstrapping** — the regular CI path builds the image *inside the
  image that already exists*, so the executor is exercised on every push and
  needs no hand-maintained build host.

## What it deliberately leaves out

The image is published publicly, so a single rule decides its contents:
**everything it resolves comes from official Guix, and a language enters only
when Guix itself completes that language's dependency resolution.** That means
C/C++, Python and Node runtimes, plus the tools CI steps actually call — and
nothing else.

`cmake`, `pnpm`, Rust, Go, .NET and the rest are a calling project's own
decision, declared in that project's `guix.scm` or `channels.scm`.
[Using the image](using-it.md) shows how, and why that keeps the image small
and the project explicit.

## Source

- Recipe: [`executor/guixsd/config.scm`](https://github.com/Zhen-LinHuo/reproducible-executors/blob/master/executor/guixsd/config.scm)
- How the image is produced: [`README.md`](https://github.com/Zhen-LinHuo/reproducible-executors/blob/master/README.md)
- Licence: Apache-2.0
