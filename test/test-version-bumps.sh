#!/bin/sh
# Run from the repository root.
set -eu

work=$(mktemp -d)
trap 'chmod u+w "$work"; rm -rf "$work"' EXIT
mkdir "$work/tools"
cp Makefile "$work/"
cp tools/cut "$work/tools/"
cd "$work"
package=agnostic-llm.el
day=2026-12-04
status=0

fixture() {
    printf ';;; agnostic-llm.el\n;; Package-Version: %s\n(message "untouched")\n' "$1"
}

changelog() {
    printf '# Changelog\n\n## Unreleased\n\n### Fixed\n\n- A visible fix.\n\n## %s - 2000-01-01\n\n- Older work.\n' "$1"
}

readme() {
    printf '# agnostic-llm\n\n[![Version](https://img.shields.io/badge/version-%s-176B62.svg)](CHANGELOG.md)\n\nExample version: 1.2.3.4.20000101.7\n' "$1"
}

check_readme() {
    if ! readme "$1" | diff -u - README.md; then
        echo "Expected README version $1 and unchanged surrounding text" >&2
        status=1
    fi
}

check_bump() {
    fixture "$2" > "$package"
    changelog "$2" > CHANGELOG.md
    readme "$2" > README.md
    fixture "$3" > expected
    if ! make "$1" CUT_DATE="$day" || ! diff -u expected "$package"; then
        echo "make $1 failed to write $3" >&2
        status=1
    fi
    headings=$(sed -n '/^## /p' CHANGELOG.md)
    expected_headings=$(printf '## Unreleased\n## %s - %s\n## %s - 2000-01-01' "$3" "$day" "$2")
    if [ "$headings" != "$expected_headings" ] || ! grep -q '^- A visible fix\.$' CHANGELOG.md; then
        echo "make $1 failed to promote the changelog" >&2
        status=1
    fi
    check_readme "$3"
    if find . -maxdepth 1 -name 'agnostic-llm.el.??????' -o -name 'CHANGELOG.md.??????' -o -name 'README.md.??????' | grep -q .; then
        echo "make $1 left a temporary file" >&2
        status=1
    fi
}

old=1.2.3.4.20000101.7
check_bump major "$old" "2.0.0.0.20261204.0"
check_bump minor "$old" "1.3.0.0.20261204.0"
check_bump patch "$old" "1.2.4.0.20261204.0"
check_bump build "$old" "1.2.3.5.20261204.0"
check_bump rev "$old" "1.2.3.4.20261204.0"
check_bump rev "1.2.3.4.20261204.7" "1.2.3.4.20261204.8"

fixture "$old" > "$package"
readme "$old" > README.md
printf '# Changelog\n\n## Unreleased\n\n## %s - 2000-01-01\n' "$old" > CHANGELOG.md
if output=$(make minor CUT_DATE="$day" 2>&1) || printf '%s\n' "$output" | grep -q ' -> '; then
    echo "make minor released an empty changelog" >&2
    status=1
fi
if ! grep -q "^;; Package-Version: $old\$" "$package"; then
    echo "make minor changed the package after an empty changelog" >&2
    status=1
fi

check_readme "$old"

fixture "$old" > "$package"
readme "$old" > README.md
changelog 9.9.9.9.20000101.0 > CHANGELOG.md
if output=$(make minor CUT_DATE="$day" 2>&1) || printf '%s\n' "$output" | grep -q ' -> '; then
    echo "make minor released a changelog with the wrong previous version" >&2
    status=1
fi

check_readme "$old"

fixture "$old" > "$package"
readme "$old" > README.md
changelog "$old" > CHANGELOG.md
chmod a-w "$package" .
if [ ! -w . ] && [ ! -w "$package" ]; then
    if output=$(make minor CUT_DATE="$day" 2>&1) || printf '%s\n' "$output" | grep -q ' -> '; then
        echo "make minor reported success in a read-only directory" >&2
        status=1
    fi
fi
check_readme "$old"
exit "$status"
