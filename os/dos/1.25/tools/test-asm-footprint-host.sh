#!/bin/sh
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
: "${TMPDIR:?Set TMPDIR to an explicit external scratch directory}"
case "$TMPDIR" in "$project"/*) echo "TMPDIR must be outside the project" >&2; exit 2 ;; esac
scratch=${ASM_FOOTPRINT_WORK:-$TMPDIR/dos125/asm-footprint-regression-expression-20261227}
mkdir -p "$scratch"
if ! awk '
    /check-asm-footprint.sh --linked \.\.\/build\/asm\/ASM\.COM \.\.\/build\/asm\/ASM\.map/ { gate = NR }
    /size=\$\(wc -c/ { size = NR }
    /sha256sum \.\.\/build\/asm\/ASM\.COM/ { hash = NR }
    END { exit !(gate > 0 && size > gate && hash > gate) }
' "$project/asm/build.sh"; then
    echo "ASM build must run the linked map checker before reporting or hashing the COM" >&2
    exit 1
fi
cat > "$scratch/valid.map" <<'MAP'
Open Watcom Linker Version 2.0
Executable Image: ASM.COM
DGROUP                          0000:0000            00008000
Segment                Class          Group          Address         Size
_TEXT                  CODE           DGROUP         0000:0000       00007000
_DATA                  DATA           DGROUP         0700:0000       00000100
CONST                  DATA           DGROUP         0710:0000       00000000
CONST2                 DATA           DGROUP         0710:0000       00000000
_BSS                   BSS            DGROUP         0710:0000       00000F00
0000:0100      start
Stack size:  1000 (4096.)
MAP
make_file() { truncate -s "$2" "$scratch/ASM.COM"; }
run_ok() {
    touch "$scratch/$2.map"
    if ! sh "$project/tools/check-asm-footprint.sh" --linked "$scratch/ASM.COM" "$scratch/$2.map" > "$scratch/$1.out" 2>&1; then
        cat "$scratch/$1.out" >&2
        echo "expected pass: $1" >&2
        exit 1
    fi
    grep -q 'Dynamic stack use is unverified' "$scratch/$1.out"
}
run_bad() {
    if [ "$2" != stale ]; then touch "$scratch/$2.map"; fi
    if sh "$project/tools/check-asm-footprint.sh" --linked "$scratch/ASM.COM" "$scratch/$2.map" > "$scratch/$1.out" 2>&1; then
        echo "expected failure: $1" >&2
        exit 1
    fi
}

cp "$scratch/valid.map" "$scratch/cap.map"
make_file cap 28672
run_ok cap cap
make_file overflow 28673
cp "$scratch/valid.map" "$scratch/overflow.map"
run_bad overflow overflow
grep -Fq 'exceeds the 28672-byte cap by 1 ' "$scratch/overflow.out"

# Synthetic geometry from the #85 prototype. The file exceeds the
# project budget even though the linked data fits below the stack.
make_file prototype 40624
sed -e 's/00008000/0000D4A8/' -e 's/00007000/00009EB0/' \
    -e 's/0700:0000/09EB:0000/' -e 's/0710:0000/09FB:0000/g' \
    -e 's/00000F00/000034F8/' "$scratch/valid.map" > "$scratch/prototype.map"
run_bad prototype prototype
grep -Fq 'exceeds the 28672-byte cap by 11952 bytes' "$scratch/prototype.out"
grep -Fxq 'Static BSS-to-stack headroom: 11094 bytes' "$scratch/prototype.out"
grep -Fq 'Dynamic stack use is unverified' "$scratch/prototype.out"

make_file malformed 1000
sed 's/00008000/not-a-size/' "$scratch/valid.map" > "$scratch/malformed.map"
run_bad malformed malformed
make_file truncated 1000
sed '/_BSS/d' "$scratch/valid.map" > "$scratch/truncated.map"
run_bad truncated truncated
make_file overlap 1000
sed 's/0710:0000       00000F00/0708:0000       00000F00/' "$scratch/valid.map" > "$scratch/overlap.map"
run_bad overlap overlap
grep -Fq 'overlapping segments' "$scratch/overlap.out"
make_file stale 1000
cp "$scratch/valid.map" "$scratch/stale.map"
touch -t 200001010000 "$scratch/stale.map"
run_bad stale stale

make_file origin 1000
sed 's/0000:0000       00007000/0001:0000       00007000/' "$scratch/valid.map" > "$scratch/origin.map"
run_bad origin origin
make_file bss-cross 28672
sed -e 's/00008000/0000FFFE/' -e 's/00000F00/00008EFE/' "$scratch/valid.map" > "$scratch/bss-cross.map"
run_bad bss-cross bss-cross
grep -Fq 'BSS reaches or crosses startup stack start' "$scratch/bss-cross.out"

printf 'ASM footprint host regression passed: exact cap, oversize layout, overflow, malformed, truncated, overlap, wrong origin, stale map, and BSS/stack collision. Evidence: %s\n' "$scratch"
