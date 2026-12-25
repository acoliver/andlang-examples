#!/bin/sh
set -eu

if [ "${1:-}" = "--linked" ]; then
    [ "$#" -eq 3 ] || { echo "usage: $0 --linked COM-file linker-map" >&2; exit 2; }
    artifact=$2
    map=$3
    [ -f "$artifact" ] || { echo "missing linked COM file: $artifact" >&2; exit 2; }
    [ -s "$map" ] || { echo "missing or empty linker map: $map" >&2; exit 2; }
    size=$(wc -c < "$artifact" | tr -d ' ')
    printf 'Linked COM file: %s bytes (cap: 28672 bytes)\n' "$size"
    if [ "$size" -gt 28672 ]; then
        printf 'FAIL: linked COM file exceeds the 28672-byte cap by %s bytes\n' "$((size - 28672))" >&2
        exit 1
    fi
    echo "PASS: linked COM file is within the on-disk cap; map supplied: $map"
    echo "Runtime PSP/image/BSS/stack segment fit is not established by file size alone."
    exit 0
fi
[ "$#" -eq 0 ] || { echo "usage: $0 [--linked COM-file linker-map]" >&2; exit 2; }

project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
root=$(CDPATH= cd -- "$project/../../../.." && pwd)
: "${TMPDIR:?Set TMPDIR to an explicit external scratch directory}"
case "$TMPDIR" in
    "$project"/*) echo "TMPDIR must be outside the project" >&2; exit 2 ;;
esac

if [ -z "${ANDLANG:-}" ]; then
    if [ -x "$root/andlang/target/debug/andlang" ]; then
        ANDLANG="$root/andlang/target/debug/andlang"
    else
        ANDLANG=andlang
    fi
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$TMPDIR/dos125/cache}

scratch=$(mktemp -d "$TMPDIR/dos125/asm-footprint.XXXXXX")
"$ANDLANG" emit-c --kernel "$project/asm/src/main.and" -o "$scratch/asm.c"

storage=$(awk '
    /^static mut [A-Za-z_][A-Za-z0-9_]*: \[[A-Za-z0-9_]+; [0-9]+\]/ {
        line = $0
        type = line
        sub(/^.*: \[/, "", type)
        sub(/;.*/, "", type)
        sub(/^.*; /, "", line)
        sub(/\].*$/, "", line)
        bytes = line + 0
        if (type == "u8") bytes *= 1
        else if (type == "u16") bytes *= 2
        else if (type == "u32") bytes *= 4
        else if (type == "u64") bytes *= 8
        else unknown++
        total += bytes
        count++
        next
    }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u8([ =]|$)/ { total++; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u16([ =]|$)/ { total += 2; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u32([ =]|$)/ { total += 4; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u64([ =]|$)/ { total += 8; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*:/ { unknown++ }
    END { printf "%d %d %d %d\n", total, count, scalars, unknown }
' "$project/asm/src/main.and")
set -- $storage
static_bytes=$1
array_count=$2
scalar_count=$3
unknown_count=$4
printf 'Declared static storage estimate: %s bytes (%s recognized arrays, %s recognized scalars)\n' "$static_bytes" "$array_count" "$scalar_count"
printf 'Unrecognized mutable static declarations: %s\n' "$unknown_count"
printf 'Fresh generated C: %s bytes\n' "$(wc -c < "$scratch/asm.c" | tr -d ' ')"
shasum -a 256 "$scratch/asm.c"
printf 'Fresh C: %s\n' "$scratch/asm.c"
echo "Source-only result: emission succeeded; 16-bit link, on-disk COM size, BSS placement, and runtime stack/segment fit are unverified."
