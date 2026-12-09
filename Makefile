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
	@echo "  major    Bump MAJOR, reset lower parts, stamp date, reset REV"
	@echo "  minor    Bump MINOR, reset lower parts, stamp date, reset REV"
	@echo "  patch    Bump PATCH, reset BUILD, stamp date, reset REV"
	@echo "  build    Bump BUILD, stamp date, reset REV"
	@echo "  rev      Bump REV for another release the same day"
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

# --- Version bumping ---------------------------------------------------------
# agnostic-llm versions are MAJOR.MINOR.PATCH.BUILD.YYYYMMDD.REV (package-build /
# ELPA style, e.g. 0.1.0.0.20260713.0).  `make major|minor|patch|build' bumps
# that base component, resets the lower base components, stamps today's date and
# resets REV; `make rev' bumps REV for another release the same day.  The version
# is written to the Package-Version header of $(PACKAGE).
.PHONY: major minor patch build rev bump-version
major: BUMP := major
minor: BUMP := minor
patch: BUMP := patch
build: BUMP := build
rev:   BUMP := rev
major minor patch build rev: bump-version

bump-version:
	@set -e; \
	cur=`sed -n 's/^;; Package-Version: *\([0-9.]*\).*/\1/p' $(PACKAGE)`; \
	test -n "$$cur" || { echo "error: could not read version from $(PACKAGE)"; exit 1; }; \
	set -- `echo "$$cur" | tr '.' ' '`; \
	maj=$${1:-0}; min=$${2:-0}; pat=$${3:-0}; bld=$${4:-0}; olddate=$${5:-0}; rev=$${6:-0}; \
	today=`date +%Y%m%d`; \
	case "$(BUMP)" in \
	  major) maj=$$((maj+1)); min=0; pat=0; bld=0; rev=0 ;; \
	  minor) min=$$((min+1)); pat=0; bld=0; rev=0 ;; \
	  patch) pat=$$((pat+1)); bld=0; rev=0 ;; \
	  build) bld=$$((bld+1)); rev=0 ;; \
	  rev)   if [ "$$olddate" = "$$today" ]; then rev=$$((rev+1)); else rev=0; fi ;; \
	  *) echo "usage: make major|minor|patch|build|rev"; exit 1 ;; \
	esac; \
	new="$$maj.$$min.$$pat.$$bld.$$today.$$rev"; \
	tmp=`mktemp "$(PACKAGE).XXXXXX"`; \
	trap 'rm -f "$$tmp"' 0; \
	sed "s/^;; Package-Version: .*/;; Package-Version: $$new/" $(PACKAGE) > "$$tmp"; \
	cat "$$tmp" > $(PACKAGE); \
	echo "agnostic-llm: $$cur -> $$new"

ELPA_TOOLS ?= $(abspath ../elpa)
-include $(ELPA_TOOLS)/package.mk
