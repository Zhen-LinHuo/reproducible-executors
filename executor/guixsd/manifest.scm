;;; Guix manifest for the CI job executor toolchain.
;;;
;;; Kept in lockstep with executor/guixsd/config.scm: config.scm bakes this set
;;; into the image, this file expresses the same set for a local
;;; `guix shell -m manifest.scm`. Change one, change the other — the two drifted
;;; once already (this file carried "make" while config.scm, which decides the
;;; image, did not).
;;;
;;; Inclusion rule — the image is a PUBLIC artefact, so every package here must
;;; exist in official Guix. A tool that only lives in a channel we own (pnpm,
;;; in capsa) stays out; the project that needs it declares that channel.
;;;
;;; Language policy — a language belongs here only when Guix itself completes
;;; that language's usual dependency resolution:
;;;   C/C++   gcc-toolchain: Guix IS the package manager, so nothing else
;;;   Python  python + uv:   Guix carries the common stack (torch, gymnasium,
;;;                          numpy, pandas, matplotlib); uv pins the deep ML
;;;                          trees Guix does not package
;;;   Node    node:          Guix carries the build system; node ships
;;;                          npm/npx/corepack, so no extra manager is needed
;;; Not here, on purpose: rust, go, java, ruby, php, dotnet (each project
;;; declares its own), cmake (Guix + make covers the build), pip and
;;; virtualenv (uv is the single supported way to lock a Python environment).

(use-modules (gnu packages))

(specifications->manifest
 '(
   ;; === VCS ===
   "git"
   "git-lfs"

   ;; === Python ===
   "python"
   "uv"

   ;; === Node ===
   "node"

   ;; === C/C++ ===
   "gcc-toolchain"
   "pkg-config"

   ;; === Guix essentials (guix shell inside jobs) ===
   "guile"
   "guix"

   ;; === Automation driver — guix locks the environment, make runs the steps ===
   "make"

   ;; === CI tooling ===
   "jq"          ; reading JSON out of APIs and action payloads
   "github-cli"  ; gh: releases, PRs, API calls in CI steps
   "ripgrep"     ; rg: text search in scripts and gates
   "openssh"     ; ssh/ssh-keygen: deploy steps and key handling
   "rsync"       ; publishing and mirroring
   "shellcheck"  ; static checking of the shell a gate runs
   "autoconf"    ; ./configure for C projects
   "automake"
   "libtool"

   ;; === CI runner runtime (the GitHub runner itself, NOT our code) =======
   ;; sh: there is no package called "sh" in Guix; bash supplies /bin/sh.
   ;; bash: GitHub's default shell for `run:` blocks is `bash -e {0}`.
   ;; node: runs the JS actions (checkout, cache, login) and the runner itself.
   "bash"
   "which"

   ;; === Networking (downloads, package indexes) ===
   "curl"
   "wget"
   "nss-certs"

   ;; === Compression ===
   "gzip"
   "tar"
   "xz"
   "zstd"

   ;; === Core utilities (in the OS base already; listed so that a local
   ;;     `guix shell -m` matches the image) ===
   "coreutils"
   "grep"
   "sed"
   "gawk"
   "findutils"

   ;; === Container runtime ===
   "podman"
   ))
