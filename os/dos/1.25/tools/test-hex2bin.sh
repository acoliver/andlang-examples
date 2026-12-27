#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
scratch_root=${TMPDIR:?TMPDIR must point to the approved external staging area}/dos125
mkdir -p "$scratch_root"
if [[ -z ${ANDLANG:-} ]]; then
    ANDLANG="$root/andlang/target/debug/andlang"
fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work=$(mktemp -d "$scratch_root/hex2bin-native.XXXXXXXX")
printf 'Native HEX2BIN evidence: %s\n' "$work"
"$ANDLANG" build "$script_dir/scp/hex2bin.and" -o "$work/hex2bin"

# DOS HEX2BIN's default adjustment is -0100h, so 0100h loads at
# output offset zero. Check bytes, not only the utility's status.
printf ':0401000001020304F1\n:00000001FF\n' >"$work/default.hex"
printf '\001\002\003\004' >"$work/expected.bin"
"$work/hex2bin" "$work/default.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# Two data records leave a two-byte hole, which must be zero-filled.
printf ':02010000AABB98\n:02010400CCDD50\n:00000001FF\n' >"$work/gaps.hex"
printf '\252\273\000\000\314\335' >"$work/expected.bin"
"$work/hex2bin" "$work/gaps.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# A positive origin adjustment moves a record at address zero to 10h.
printf ':020000001122CB\n:00000001FF\n' >"$work/origin.hex"
printf '\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\021\042' >"$work/expected.bin"
"$work/hex2bin" "$work/origin.hex" "$work/actual.bin" +0010
cmp "$work/expected.bin" "$work/actual.bin"

# The reference scans the second FCB from its first byte: an unsigned
# hex adjustment is positive, and a '-' sign makes it negative.
printf ':02000000AABB99\n:00000001FF\n' >"$work/unsigned.hex"
printf '\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\252\273' >"$work/expected.bin"
"$work/hex2bin" "$work/unsigned.hex" "$work/actual.bin" 0010
cmp "$work/expected.bin" "$work/actual.bin"
printf ':02020000AABB97\n:00000001FF\n' >"$work/negative.hex"
printf '\252\273' >"$work/expected.bin"
"$work/hex2bin" "$work/negative.hex" "$work/actual.bin" -0200
cmp "$work/expected.bin" "$work/actual.bin"

# Historical mode accepts a checksum mismatch: the reference never
# verifies the checksum. The data byte lands as written.
printf ':0101000002FD\n:00000001FF\n' >"$work/badsum.hex"
printf '\002' >"$work/expected.bin"
"$work/hex2bin" "$work/badsum.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# Historical mode accepts a non-data record type with a data payload:
# the type byte is discarded. Type 2 here writes its payload.
printf ':02010002AABB96\n:00000001FF\n' >"$work/type2.hex"
printf '\252\273' >"$work/expected.bin"
"$work/hex2bin" "$work/type2.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# Historical mode tolerates junk before the first colon and a
# missing EOF record: the scan stops at end of file.
printf 'junk:0101000001FE\n' >"$work/junk.hex"
printf '\001' >"$work/expected.bin"
"$work/hex2bin" "$work/junk.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# A zero-count record ends conversion regardless of type, so a
# second record after it is ignored.
printf ':00000002FE\n:0101000001FE\n' >"$work/zero.hex"
: >"$work/expected.bin"
"$work/hex2bin" "$work/zero.hex" "$work/actual.bin"
cmp "$work/expected.bin" "$work/actual.bin"

# A trailing non-hex digit in the adjustment ends the scan instead
# of rejecting the argument: 10X adjusts by 0010h.
printf ':020000001122CB\n:00000001FF\n' >"$work/trailing.hex"
printf '\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\021\042' >"$work/expected.bin"
"$work/hex2bin" "$work/trailing.hex" "$work/actual.bin" 10X
cmp "$work/expected.bin" "$work/actual.bin"

# Bare input and output names gain .HEX and .COM, as the reference
# defaults the first FCB extension to HEX and rewrites the output
# extension to COM.
cd "$work"
printf ':0401000001020304F1\n:00000001FF\n' >bare.hex
printf '\001\002\003\004' >expected.bin
"$work/hex2bin" bare bareout
cmp expected.bin bareout.COM
cd "$script_dir"

# Historical errors: a non-hex digit and an address below zero
# print the reference's messages and write no output.
printf ':010100000GFE\n:00000001FF\n' >"$work/bad.hex"
if "$work/hex2bin" "$work/bad.hex" "$work/rejected.bin" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted a malformed hex digit' >&2
    exit 1
fi
[[ ! -e $work/rejected.bin ]]
grep -q 'Error in HEX file--conversion aborted' "$work/stderr"
printf ':02010000AABB98\n:00000001FF\n' >"$work/bad.hex"
if "$work/hex2bin" "$work/bad.hex" "$work/rejected.bin" -0200 >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted an address below zero' >&2
    exit 1
fi
[[ ! -e $work/rejected.bin ]]
grep -q 'Address out of range--conversion aborted' "$work/stderr"

# --strict retains the historical strict validation: checksums,
# types 0/1 only, colon, EOF, no data after EOF.
expect_strict_rejected() {
    local label=$1
    if "$work/hex2bin" --strict "$work/bad.hex" "$work/rejected.bin" >"$work/stdout" 2>"$work/stderr"; then
        echo "error: --strict accepted $label" >&2
        exit 1
    fi
    if [[ -e $work/rejected.bin ]]; then
        echo "error: --strict wrote output for $label" >&2
        exit 1
    fi
}

printf ':0100000001FF\n:00000001FF\n' >"$work/bad.hex"
expect_strict_rejected 'a checksum mismatch'
printf ':010100000GFE\n:00000001FF\n' >"$work/bad.hex"
expect_strict_rejected 'a malformed hex digit'
printf ':0100000001FE\n' >"$work/bad.hex"
expect_strict_rejected 'a missing EOF record'
printf '0100000001FE\n:00000001FF\n' >"$work/bad.hex"
expect_strict_rejected 'a missing record colon'
printf ':02000002AABB9C\n:00000001FF\n' >"$work/bad.hex"
expect_strict_rejected 'an unsupported record type'
printf ':02010000AABB98\n:00000001FF\n' >"$work/bad.hex"
if "$work/hex2bin" --strict "$work/bad.hex" "$work/rejected.bin" -0200 >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: --strict accepted an address below zero' >&2
    exit 1
fi
[[ ! -e $work/rejected.bin ]]
printf ':00000001FF\n:00000001FF\n' >"$work/bad.hex"
expect_strict_rejected 'data after the EOF record'

# --strict still converts valid input, with the flag in either
# position.
printf ':02010000AABB98\n:02010400CCDD50\n:00000001FF\n' >"$work/strict.hex"
printf '\252\273\000\000\314\335' >"$work/expected.bin"
"$work/hex2bin" --strict "$work/strict.hex" "$work/strict.bin"
cmp "$work/expected.bin" "$work/strict.bin"
"$work/hex2bin" "$work/strict.hex" "$work/strict.bin" --strict
cmp "$work/expected.bin" "$work/strict.bin"

printf 'PASS: historical HEX2BIN default (checksum/type/EOF tolerance, zero-count stop, junk scan, trailing-junk adjustment, .HEX/.COM defaulting, reference error messages) and --strict validation (checksum, type, colon, EOF, data after EOF)'
