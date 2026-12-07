;;; guix.scm — everything a contributor and CI need for the documentation site.
;;; No network at build time beyond substitutes.
;;;
;;;   guix shell -D -f guix.scm -- make site
;;;
;;; A package rather than a manifest, and used with -D: the shell then carries
;;; the inputs AND the development dependencies, which is what a manifest alone
;;; does not give. CI and a contributor therefore enter the same environment.
;;;
;;; The lock is split in two, and each layer owns what it can pin:
;;;
;;;   Guix — the interpreter and the site toolchain (mkdocs, the Material
;;;          theme, its extensions). This file.
;;;   nothing yet — the site has no Python dependencies beyond mkdocs itself,
;;;          so there is no uv.lock. When one appears, it goes in a uv.lock and
;;;          the Makefile drives uv, the same two-layer split the fleet's other
;;;          projects use.

(use-modules (gnu packages python)
             (gnu packages python-xyz)
             (guix build-system trivial)
             (guix gexp)
             (guix packages))

(package
  (name "reproducible-executors-docs")
  (version "0")
  (source #f)
  (build-system trivial-build-system)
  (arguments
   (list #:builder #~(mkdir-p (string-append #$output "/share"))))
  (inputs (list python
                python-mkdocs
                python-mkdocs-material
                python-pymdown-extensions))
  (synopsis "Documentation environment for the CI executor")
  (description
   "The Python interpreter and the site toolchain the documentation build
uses. The image's own toolchain does not come from here: the recipe in
executor/guixsd/config.scm decides it.")
  (home-page "https://zhen-linhuo.github.io/reproducible-executors/")
  (license #f))
