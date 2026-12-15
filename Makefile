EMACS   ?= emacs
PACKAGE := agnostic-llm.el

.PHONY: all check lint checkdoc compile test clean help

all: lint compile test

check: all

help:
	@echo "Targets:"
	@echo "  lint     Run package-lint + checkdoc (auto-installs package-lint from MELPA)"
	@echo "  checkdoc Run checkdoc over the package; fail on any finding"
	@echo "  compile  Byte-compile with warnings as errors"
	@echo "  test     Run the version bump checks and ERT suite in batch mode"
	@echo "  clean    Remove .elc files"
	@echo "  major    Cut a release: bump MAJOR and promote CHANGELOG.md"
	@echo "  minor    Cut a release: bump MINOR and promote CHANGELOG.md"
	@echo "  patch    Cut a release: bump PATCH and promote CHANGELOG.md"
	@echo "  build    Cut a release: bump BUILD and promote CHANGELOG.md"
	@echo "  rev      Cut a release: bump REV and promote CHANGELOG.md"
	@echo "  all      lint + compile + test (mirrors CI; alias: check)"
	@echo "  help     This message"
	@echo ""
	@echo "compile and test run package-initialize so installed deps (transient,"
	@echo "vterm) are on load-path.  Override Emacs with EMACS=...; e.g."
	@echo "make compile EMACS=/usr/bin/emacs29"

lint: checkdoc
	$(EMACS) --batch \
	  --eval "(require 'package)" \
	  --eval "(add-to-list 'package-archives '(\"melpa\" . \"https://melpa.org/packages/\"))" \
	  --eval "(package-initialize)" \
	  --eval "(unless (package-installed-p 'package-lint) (package-refresh-contents) (package-install 'package-lint))" \
	  -l package-lint \
	  -f package-lint-batch-and-exit \
	  $(PACKAGE)

checkdoc:
	$(EMACS) --batch \
	  --eval "(require 'checkdoc)" \
	  --eval "(setq checkdoc-autofix-flag 'never)" \
	  --eval "(checkdoc-file \"$(PACKAGE)\")" \
	  --eval "(when (get-buffer \"*Warnings*\") (kill-emacs 1))"

compile: clean
	$(EMACS) --batch \
	  --eval "(require 'package)" \
	  --eval "(package-initialize)" \
	  --eval "(setq byte-compile-error-on-warn t)" \
	  -L . \
	  -f batch-byte-compile $(PACKAGE)

test:
	sh test/test-version-bumps.sh
	$(EMACS) --batch \
	  --eval "(require 'package)" \
	  --eval "(package-initialize)" \
	  -L . -L test \
	  -l test/test-agnostic-llm.el \
	  -f ert-run-tests-batch-and-exit

clean:
	rm -f *.elc

# --- Release cuts ------------------------------------------------------------
# agnostic-llm versions are MAJOR.MINOR.PATCH.BUILD.YYYYMMDD.REV (package-build /
# ELPA style, e.g. 0.1.0.0.20260713.0).  `make major|minor|patch|build' bumps
# that base component, resets the lower base components, stamps today's date and
# resets REV; `make rev' bumps REV for another release the same day.  The version
# is written to the Package-Version header of $(PACKAGE) and the changelog's
# populated Unreleased section is promoted to the dated release heading.
.PHONY: major minor patch build rev
major: BUMP := major
minor: BUMP := minor
patch: BUMP := patch
build: BUMP := build
rev:   BUMP := rev
major minor patch build rev:
	@tools/cut $(BUMP) $(CUT_DATE)

ELPA_TOOLS ?= $(abspath ../elpa)
-include $(ELPA_TOOLS)/package.mk
