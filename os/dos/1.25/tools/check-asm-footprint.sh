#!/bin/sh
set -eu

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

capacity=$(awk '
    /^static mut [A-Za-z_][A-Za-z0-9_]*: \[u8; [0-9]+\]/ {
        line = $0
        sub(/^.*\[u8; /, "", line)
        sub(/\].*$/, "", line)
        total += line + 0
        count++
    }
    END {
        printf "%d %d\n", total, count
    }
' "$project/asm/src/main.and")
set -- $capacity
array_bytes=$1
array_count=$2
printf 'Explicit global u8 array capacity: %s bytes (%s arrays)\n' "$array_bytes" "$array_count"
printf 'Fresh generated C: %s bytes\n' "$(wc -c < "$scratch/asm.c" | tr -d ' ')"
shasum -a 256 "$scratch/asm.c"
printf 'Fresh C: %s\n' "$scratch/asm.c"
if command -v wcc >/dev/null 2>&1 && command -v wlink >/dev/null 2>&1 && command -v wasm >/dev/null 2>&1; then
    echo "Native OpenWatcom tools are on PATH; this check does not invoke them."
else
    echo "No native OpenWatcom wcc/wasm/wlink set on PATH; no 16-bit link or COM size is claimed."
fi
if [ "$array_bytes" -gt 28672 ]; then
    printf 'FAIL: declared global u8 arrays alone exceed the 28672-byte COM file budget by %s bytes\n' "$((array_bytes - 28672))" >&2
    exit 1
fi
