# The automation entry point. CI calls these targets; so does a contributor.
#
# Nothing here installs anything. The toolchain arrives from
# `guix shell -D -f guix.scm`, which is also how CI enters the environment.
#
# This is the convention this repository *ships*: guix locks the environment,
# make defines the steps, CI runs make.

SHELL := /bin/bash

GUIX = guix shell -D -f guix.scm --

.PHONY: site toolchain check check-docs clean

site:
	$(GUIX) mkdocs build --clean --strict

# docs/toolchain.md is generated from config.scm. Editing it by hand is what
# caused two drifts: a "gcc" that had become "gcc-toolchain", and a "make" that
# was in manifest.scm but not in the file that decides the image.
toolchain:
	guix time-machine -C .guix/channels.scm -- \
	  repl executor/guixsd/report-toolchain.scm > docs/toolchain.md

# Gate: the committed document must equal what the recipe generates now.
check-docs:
	guix time-machine -C .guix/channels.scm -- \
	  repl executor/guixsd/report-toolchain.scm > /tmp/toolchain.md
	@diff -u docs/toolchain.md /tmp/toolchain.md \
	  || { echo "docs/toolchain.md is stale — run 'make toolchain'"; exit 1; }
	@echo "docs/toolchain.md: in sync with the recipe"

check: check-docs
	guix time-machine -C .guix/channels.scm -- \
	  repl executor/guixsd/extract-special-files.scm > /tmp/special-files.tsv
	@n=$$(grep -vc '^#' /tmp/special-files.tsv || true); \
	  echo "special-files: $$n entries"; \
	  case "$$n" in ''|*[!0-9]*) echo "could not count special-files"; exit 1;; esac; \
	  [ "$$n" -ge 30 ] || { echo "expected ~35 special-files entries"; exit 1; }

clean:
	rm -rf site
