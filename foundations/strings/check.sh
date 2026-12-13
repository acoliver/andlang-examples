#!/bin/sh
set -eu
cd "$(dirname "$0")"

# Native builds and the reference interpreter must agree, including UTF-8.
andlang build --locked
./target/andl/debug/strings > target/debug.out
diff -u expected.out target/debug.out
andlang build --locked --release
./target/andl/release/strings > target/release.out
diff -u expected.out target/release.out
andlang interp --error-format=short . > target/interp.out
diff -u expected.out target/interp.out
andlang test --locked
andlang test --locked --release
andlang test --interp --error-format=short .

# A borrow conflict fails during checking. A bad byte offset fails at runtime.
expect_failure() {
    status=0
    expected=$1
    message=$2
    shift 2
    "$@" > target/mistake.log 2>&1 || status=$?
    if [ "$status" -ne "$expected" ] || ! grep -Fq "$message" target/mistake.log; then
        echo "Expected status $expected and '$message' from $*" >&2
        cat target/mistake.log >&2
        exit 1
    fi
    echo "Confirmed $message"
}

expect_failure 1 'error[E0601]' andlang check --error-format=short mistakes/mutate_borrowed.and
expect_failure 101 'byte index 4 is not a char boundary' andlang run --error-format=short mistakes/split_scalar.and
