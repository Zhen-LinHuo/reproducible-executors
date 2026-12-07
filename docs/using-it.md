# Using this image

What it gives you, what it deliberately does not, and what to do about a
missing tool. For the exact list of packages, see
[`toolchain.md`](toolchain.md) — generated from the recipe, so it is never stale.

## The image is a job environment, not a runner

`ghcr.io/zhen-linhuo/reproducible-executors/executor-guixsd` is the container a
CI **job** runs in. It does not schedule anything and it registers nowhere. Use
it as your job's `container:`, and every `run:` step executes inside it.

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    container:
      image: ghcr.io/zhen-linhuo/reproducible-executors/executor-guixsd:v0.2.3
      options: --privileged   # see "Building inside it" below
    steps:
      - uses: actions/checkout@v4
      - name: put the system profile on PATH
        run: echo "/run/current-system/profile/bin" >> "$GITHUB_PATH"
      - run: make check
```

Two things are needed before anything else works, and both must happen **before**
`actions/checkout` if you use it:

1. **`/run/current-system/profile/bin` on `PATH`.** The image's tools live in
   the Guix system profile, not in `/usr/bin`. Without this line `make`, `uv`
   and `gh` are all "not found".
2. **TLS trust and workspace ownership.** Guix's own CA bundle is at
   `/run/current-system/profile/etc/ssl/certs`; git and curl inside the image
   need to be pointed at it, and git needs `safe.directory` because the
   checkout belongs to a different uid than the one the container runs as.

```yaml
      - name: TLS trust and workspace ownership (before checkout)
        run: |
          {
            echo "SSL_CERT_FILE=/run/current-system/profile/etc/ssl/certs/ca-certificates.crt"
            echo "SSL_CERT_DIR=/run/current-system/profile/etc/ssl/certs"
            echo "CURL_CA_BUNDLE=/run/current-system/profile/etc/ssl/certs/ca-certificates.crt"
            echo "GIT_SSL_CAINFO=/run/current-system/profile/etc/ssl/certs/ca-certificates.crt"
            echo "GIT_CONFIG_COUNT=1"
            echo "GIT_CONFIG_KEY_0=safe.directory"
            echo "GIT_CONFIG_VALUE_0=*"
          } >> "$GITHUB_ENV"
```

A complete, working example is `gradus`'s `.github/workflows/docs.yml`.

## Guix locks the environment; make defines the steps

The convention this image is built for: the project declares what it needs in a
Guix file, `make` defines the steps, and CI runs `make`. The image supplies
`guix`, `make`, `guile` and the rest of the runner's needs, so a project does
not have to provision them itself.

```bash
guix shell -m guix.scm -- make check
```

`make` is in the image. That is the entire reason it is there: before v0.2.3 it
was not, so a project had to resolve its own profile just to run its own
Makefile.

## Languages

The image carries a runtime for the three languages whose dependency
resolution Guix itself completes:

| Language | In the image | What to use for locked dependencies |
|:--|:--|:--|
| **C / C++** | `gcc-toolchain`, `make`, `autoconf`, `automake`, `libtool`, `pkg-config` | Guix *is* the package manager — declare libraries in `guix.scm` |
| **Python** | `python`, `uv` | `uv.lock`, via `uv sync --locked` / `uv run --locked` |
| **Node** | `node` (ships `npm`, `npx`, `corepack`) | `npm` with `package-lock.json`, or `pnpm` — see below |
| **Guile / Scheme** | `guile`, `guix` | `channels.scm` and the manifest |

**Everything else is the project's own decision** and belongs in that project's
`guix.scm` or `channels.scm`: Rust, Go, Java, Ruby, PHP, .NET. That is not a
limitation to work around — it is what keeps this image small enough to pull
quickly and honest about what it contains.

### Python: use `uv`, not pip

There is no `pip` and no `virtualenv` in the image. `uv` is the one supported
way to lock a Python environment, and a second installer is a second, unlocked
path to depend on by accident.

```bash
uv sync --locked --group dev     # install exactly what uv.lock says
uv run --locked pytest           # run inside that environment
```

If a project's manifest still lists `python-pip`, that is the project's
choice — but note the failure mode it hides: `pip` falls back to whatever the
host has on `PATH`, so the build can pass locally and fail in CI, or use a
different version in each.

### Node: `npm` is there, `pnpm` is a channel away

`node` ships `npm`, `npx` and `corepack`, so a project using `npm` with
`package-lock.json` needs nothing extra.

`pnpm` is **not** in this image, because it is not in official Guix, and this
image resolves only official Guix — that rule is what keeps a public build from
depending on a repository we own. A project that wants `pnpm` declares the
`capsa` channel itself and gets a version-pinned standalone binary from it:

```scheme
;; the project's channels.scm, alongside %default-guix-channel
(channel
  (name 'capsa)
  (url "https://github.com/Zhen-LinHuo/capsa")
  (commit "<pinned commit>")
  (introduction
   (make-channel-introduction
    "a35d5ddf0b14149a3f61a93347de3901d0600bb4"
    (openpgp-fingerprint
     "B0F3 115E 1443 6730 10CE 9164 7C40 3CA2 E7B6 861C"))))
```

Then `guix shell -L <capsa checkout> ... -- make ...` brings `pnpm` in for that
job only. The image stays generic; the project stays explicit.

### Why `corepack` is not the recommended path

`corepack` resolves a package manager at run time from a registry, so the
version a build actually uses is not pinned by the repository that invoked it.
A standalone binary from a channel, or `npm ci` against a committed lockfile,
is pinned. Prefer those.

## Building inside it

The image can build other images, which is how it rebuilds itself. That needs
three things, and they are the reason for `--privileged` in the example above:

- **`--privileged`** — `guix-daemon`'s build sandbox calls `clone(2)` with
  `CLONE_NEWNS|CLONE_NEWPID`; GitHub's default seccomp profile blocks it. The
  error it produces (`&store-protocol-error ... clone: Operation not
  permitted`) names the wrong thing and is easy to misread as a git problem.
- **A running daemon** — the runner starts the container with `--entrypoint
  tail`, so boot never happens and `guix-daemon` never starts. Start it in a
  step; `/var/guix/daemon-socket/socket` is what to wait for.
- **Writable `/run` and `/tmp`** — activation creates `/run/current-system`,
  and builds want `TMPDIR`.

## What is missing, and what to do

| Symptom | Cause | Fix |
|:--|:--|:--|
| `make: command not found` | profile not on `PATH` | the `GITHUB_PATH` step above |
| `command not found` for a tool you expected | it is a base-set tool but nothing puts the profile on `PATH` | same |
| `git: SSL certificate problem` | CA bundle not pointed at | the `GITHUB_ENV` block above |
| `detected dubious ownership` | checkout uid differs | `safe.directory` above |
| `clone: Operation not permitted` | seccomp, not git | `--privileged` |
| `failed to connect to /var/guix/daemon-socket/socket` | daemon never started | start it; wait for the socket |
| a tool this image deliberately omits | see `toolchain.md` | declare it in your project's `guix.scm` |

## Reporting a missing tool

If a tool is absent that most projects would need — and that official Guix
carries — open an issue with the tool, the version, and what needs it. The
inclusion rule is in `executor/guixsd/config.scm`, and a change to it should
come with a change to that rule, not around it.
