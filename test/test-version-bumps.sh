#!/bin/sh
# Run from the repository root.
set -eu

work=$(mktemp -d)
trap 'chmod u+w "$work"; rm -rf "$work"' EXIT
cp Makefile "$work/"
cd "$work"
package=agnostic-llm.el
today=20261204
printf '#!/bin/sh\necho %s\n' "$today" > date
chmod +x date
export PATH="$PWD:$PATH"
status=0

fixture() {
    printf ';;; agnostic-llm.el\n;; Package-Version: %s\n(message "untouched")\n' "$1"
}

check_bump() {
    fixture "$2" > "$package"
    fixture "$3" > expected
    if ! make "$1" || ! diff -u expected "$package"; then
        echo "make $1 failed to write $3" >&2
        status=1
    fi
}

old=1.2.3.4.20000101.7
check_bump major "$old" "2.0.0.0.$today.0"
check_bump minor "$old" "1.3.0.0.$today.0"
check_bump patch "$old" "1.2.4.0.$today.0"
check_bump build "$old" "1.2.3.5.$today.0"
check_bump rev "$old" "1.2.3.4.$today.0"
check_bump rev "1.2.3.4.$today.7" "1.2.3.4.$today.8"

chmod a-w "$package" .
if [ ! -w . ] && [ ! -w "$package" ]; then
    if output=$(make minor 2>&1) || printf '%s\n' "$output" | grep -q ' -> '; then
        echo "make minor reported success in a read-only directory" >&2
        status=1
    fi
fi
exit "$status"
