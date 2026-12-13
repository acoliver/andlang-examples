#!/bin/sh
# Check independent packages with golden stdout from the repository root.
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -eq 0 ]; then
    for golden in */*/expected.out; do
        [ -f "$golden" ] || continue
        set -- "$@" "${golden%/expected.out}"
    done
fi
if [ "$#" -eq 0 ]; then
    echo "No example packages with expected.out in this checkout" >&2
    exit 1
fi

for package do
    echo "Checking $package"
    (
        cd "$package"
        test -f expected.out
        mkdir -p target
        input=/dev/null
        if [ -f input.txt ]; then input=input.txt; fi
        andlang run --locked --release < "$input" > target/actual.out
        diff -u expected.out target/actual.out
    )
done
echo "Passed $# examples"
