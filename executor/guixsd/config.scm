;;; Guix System executor image — single-layer (option A).
;;;
;;; OS base + job toolchain baked into ONE image via `guix system image`.
;;; The toolchain list mirrors manifest.scm (kept as reference + local
;;; `guix shell -m` use); edit BOTH when changing the toolchain.
;;;
;;; Build:
;;;   guix system image -t docker executor/guixsd/config.scm > executor.tar.gz
;;;   podman load < executor.tar.gz

(use-modules (gnu) (gnu packages))
(use-package-modules admin base bash compression gawk node nss)
(use-service-modules base networking ssh)

(operating-system
  (host-name "executor")
  (timezone "UTC")
  (locale "en_US.utf8")

  ;; bootloader REQUIRED (never #f) — docker-image type doesn't look it up
  ;; but the operating-system record demands a value.
  (bootloader (bootloader-configuration
               (bootloader grub-bootloader)
               (targets '())))

  ;; No (kernel ...) field — default is %base-kernel (linux-libre).

  (file-systems (cons (file-system
                        (mount-point "/")
                        (device "/dev/sda1")
                        (type "ext4"))
                      %base-file-systems))

  (users (cons (user-account
                (name "executor")
                (group "users")
                (supplementary-groups '("wheel" "netdev"))
                (home-directory "/home/executor"))
               %base-user-accounts))

  ;; Job toolchain (mirrors manifest.scm — keep both in sync).
  ;;
  ;; Inclusion rule — this image is a PUBLIC artefact, so everything it
  ;; resolves must come from official Guix: a channel we do not own keeps the
  ;; dependency chain publishable, and keeps any non-public repository out of
  ;; a public build. A tool that only lives in capsa (pnpm is the one) is NOT
  ;; baked in here; the project that needs it declares the channel itself.
  ;;
  ;; Language policy — a language enters only when its usual dependency
  ;; resolution is something Guix itself completes. Three do:
  ;;   C/C++   gcc-toolchain — Guix is the package manager; nothing else needed
  ;;   Python  python + uv   — Guix carries the common stack (torch, gymnasium,
  ;;                           numpy, pandas, matplotlib) but not the deep ML
  ;;                           trees, which is what uv's uv.lock pins
  ;;   Node    node          — Guix carries the node build system and node
  ;;                           itself ships npm/npx/corepack; a project wanting
  ;;                           pnpm declares capsa and gets a pinned ELF binary
  ;; Deliberately absent: rust, go, java, ruby, php, dotnet (project-declared),
  ;; and cmake (Guix + make covers the build).
  ;;
  ;; specification->package resolves each name by string against the imported
  ;; module set, so adding a package here needs no use-package-modules change;
  ;; only a bare variable reference (special-files) does.
  (packages
   (append
    (map specification->package
         '(;; === VCS ===
           "git"
           "git-lfs"

           ;; === Python ===
           ;; Interpreter only. No pip, no virtualenv: uv is the one supported
           ;; way to lock a Python environment, and a second installer in the
           ;; image is a second, unlocked path to depend on by accident.
           "python"
           "uv"

           ;; === Node ===
           "node"

           ;; === C/C++ ===
           ;; The full toolchain (cc/c++ wrappers, libc headers, ld), not the
           ;; bare "gcc" package, which only supplied libstdc++/libgcc_s for
           ;; the host's external node. Without the wrappers `./configure`
           ;; cannot find a compiler.
           "gcc-toolchain"
           "pkg-config"

           ;; === Guix essentials (guix shell inside jobs) ===
           "guile"
           "guix"

           ;; === Automation driver ===
           ;; The fleet convention is that guix locks the environment and a
           ;; Makefile defines the steps. make was absent from %base-packages,
           ;; so until now every project had to resolve its own profile just
           ;; to run its own Makefile.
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

           ;; === CI runner runtime (the GitHub runner itself) ===
           "bash"
           "which"   ; /bin/which — special-files declares the link (config.scm:141)
                     ; and Verify probes it. Was a DEAD declaration: not in this
                     ; field → no store item → SPG fails (gate caught it).

           ;; === Networking ===
           "curl"
           "wget"

           ;; === Container runtime ===
           ;; The executor's whole purpose is to run containerised CI jobs and
           ;; to load/tag/push the images it builds (stage-2 bootstrap pushes
           ;; its own output to GHCR). A CI executor therefore must ship a
           ;; container tool. Stage-2 login/tag/push call podman; without it
           ;; those steps exit 127 (run 39364714348). load/tag/push are pure
           ;; image operations + HTTP upload — no nested container run needed.
           "podman"

           ;; nss-certs, gzip, xz, zstd, coreutils, grep, sed, gawk, findutils
           ;; omitted — already in %base-packages (conflict if listed).
           ))
    %base-packages))

  (services
   (append
    (list
     (service openssh-service-type
              (openssh-configuration
               (permit-root-login #f)
               (password-authentication? #f)))
     (service dhcpcd-service-type)

     ;; GitHub Actions container protocol: the runner's `docker create`
     ;; hard-codes --entrypoint "tail" (and its init runs sh/cat), so these
     ;; must exist in /bin.
     ;;
     ;; special-files-service-type, NOT activation-service-type: special-files
     ;; materialises the symlinks into the root file system AT BUILD TIME
     ;; (same mechanism gnu/system/images/wsl2.scm uses for /bin/sh), while an
     ;; activation script only runs at VM boot — which a docker container never
     ;; reaches, so /bin stayed empty and the runner died with
     ;; `exec: "tail": executable file not found in $PATH`.
     ;; The value is a quasiquote alist of (target-path . store-item) — the
     ;; EXACT shape Guix's own %base-services uses (gnu/services/base.scm
     ;; L4257). file-append must be evaluated at CONFIG time (Guile), not in
     ;; a runtime lambda/map: special-files' activate script is compiled from
     ;; this list, and a runtime-resolved package breaks it with
     ;; `activate-service.scm.drv failed with exit code 1`.
     (service special-files-service-type
              `(("/bin/sh" ,(file-append bash "/bin/sh"))
                ("/bin/bash" ,(file-append bash "/bin/bash"))
                ;; /usr/bin/env — shebang `#!/usr/bin/env python3` everywhere;
                ;; same entry gnu/system/images/wsl2.scm adds.
                ("/usr/bin/env" ,(file-append coreutils "/bin/env"))
                ;; /bin/tar — the toolchain ships tar (compression list), but
                ;; /bin is a single profile symlink, so pin it explicitly like
                ;; every other runner-hardcoded tool.
                ("/bin/tar" ,(file-append tar "/bin/tar"))
                ("/bin/tail" ,(file-append coreutils "/bin/tail"))
                ("/bin/head" ,(file-append coreutils "/bin/head"))
                ("/bin/cat" ,(file-append coreutils "/bin/cat"))
                ("/bin/ls" ,(file-append coreutils "/bin/ls"))
                ("/bin/env" ,(file-append coreutils "/bin/env"))
                ("/bin/sleep" ,(file-append coreutils "/bin/sleep"))
                ("/bin/cut" ,(file-append coreutils "/bin/cut"))
                ("/bin/sort" ,(file-append coreutils "/bin/sort"))
                ("/bin/uniq" ,(file-append coreutils "/bin/uniq"))
                ("/bin/wc" ,(file-append coreutils "/bin/wc"))
                ("/bin/tee" ,(file-append coreutils "/bin/tee"))
                ("/bin/mkdir" ,(file-append coreutils "/bin/mkdir"))
                ("/bin/rm" ,(file-append coreutils "/bin/rm"))
                ("/bin/cp" ,(file-append coreutils "/bin/cp"))
                ("/bin/mv" ,(file-append coreutils "/bin/mv"))
                ("/bin/ln" ,(file-append coreutils "/bin/ln"))
                ("/bin/chmod" ,(file-append coreutils "/bin/chmod"))
                ("/bin/chown" ,(file-append coreutils "/bin/chown"))
                ("/bin/echo" ,(file-append coreutils "/bin/echo"))
                ("/bin/printf" ,(file-append coreutils "/bin/printf"))
                ("/bin/true" ,(file-append coreutils "/bin/true"))
                ("/bin/false" ,(file-append coreutils "/bin/false"))
                ("/bin/grep" ,(file-append grep "/bin/grep"))
                ("/bin/sed" ,(file-append sed "/bin/sed"))
                ("/bin/awk" ,(file-append gawk "/bin/awk"))
                ("/bin/gawk" ,(file-append gawk "/bin/gawk"))
                ("/bin/find" ,(file-append findutils "/bin/find"))
                ("/bin/xargs" ,(file-append findutils "/bin/xargs"))
                ("/bin/tar" ,(file-append tar "/bin/tar"))
                ("/bin/gzip" ,(file-append gzip "/bin/gzip"))
                ("/bin/node" ,(file-append node "/bin/node"))
                ("/bin/which" ,(file-append which "/bin/which")))))
    %base-services)))
