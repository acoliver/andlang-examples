#!/bin/sh
# The rejected programs stay outside src/ so normal package builds succeed.
set -eu
cd "$(dirname "$0")"
mkdir -p target

andlang build --locked
./target/andl/debug/ownership > target/debug.out
diff -u expected.out target/debug.out
andlang build --locked --release
./target/andl/release/ownership > target/release.out
diff -u expected.out target/release.out
andlang interp --error-format=short src/main.and > target/interp.out
diff -u expected.out target/interp.out
echo "Debug, release and interpreter output match expected.out"

expect_rejection() {
    file="compile_fail/$1.and"
    log="target/$1.log"
    if andlang check --error-format=short "$file" > "$log" 2>&1; then
        echo "$file unexpectedly passed" >&2
        exit 1
    else
        status=$?
    fi
    # A missing tool, a crash or a different diagnostic must fail the test.
    if [ "$status" -ne 1 ] || [ "$(grep -c 'error\[' "$log")" -ne 1 ] ||
        ! grep -Fq "error[$2]:" "$log"; then
        echo "Expected exactly one $2 error for $file" >&2
        cat "$log" >&2
        exit 1
    fi
    echo "$file rejected with $2"
}

expect_rejection use_after_move E0505
expect_rejection grow_during_borrow E0601
expect_rejection overlapping_views E0603
expect_rejection escape_local E0613
expect_rejection move_from_index E0530
