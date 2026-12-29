#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
boot_source=${BOOT_SOURCE:-boot/boot.asm}

if ! grep -Eq '^cpu[[:space:]]+8086$' "$boot_source"; then
    echo "boot source must pin NASM to CPU 8086" >&2
    exit 1
fi
if [ -z "${TMPDIR:-}" ]; then
    echo "TMPDIR must name the configured scratch directory" >&2
    exit 1
fi

scratch_root=$TMPDIR/dos125
mkdir -p "$scratch_root"
python3 tools/test-boot-arithmetic.py "$boot_source"
out=$(mktemp -d "$scratch_root/boot8086-regression.XXXXXX")

awk '
    {
        sub(/;.*/, "")
        line = tolower($0)
        if (line ~ /^[[:space:]]*\.reloc_loop:[[:space:]]*$/) in_loop = 1
        if (in_loop) {
            if (line ~ /(^|[^[:alnum:]_])(cl|ch|cx)([^[:alnum:]_]|$)/) bad = 1
            if (line ~ /^[[:space:]]*loop[[:space:]]+\.reloc_loop([[:space:]]|$)/) loop_seen = 1
            if (loop_seen) in_loop = 0
        }
    }
    END {
        if (!loop_seen) {
            print "relocation loop must end with loop .reloc_loop" > "/dev/stderr"
            exit 1
        }
        if (bad) {
            print "relocation loop must not use CL, CH or CX" > "/dev/stderr"
            exit 1
        }
    }
' "$boot_source"

if ! command -v nasm >/dev/null 2>&1; then
    echo "NASM is required for the 8086 boot-sector regression" >&2
    exit 77
fi

nasm -f bin -o "$out/boot.bin" "$boot_source"
bytes=$(wc -c < "$out/boot.bin" | tr -d ' ')
[ "$bytes" = 512 ] || { echo "boot sector is $bytes bytes, expected 512" >&2; exit 1; }
signature=$(od -An -tx1 -j 510 -N 2 "$out/boot.bin" | tr -d '[:space:]')
[ "$signature" = 55aa ] || { echo "boot sector signature is $signature, expected 55aa" >&2; exit 1; }
echo "NASM 8086 boot sector passed: $bytes bytes, signature $signature"
