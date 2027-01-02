#!/bin/bash
# Build, then run every host test, QEMU test and reference comparison.
# Usage: bash tools/full-suite.sh [log-directory]   (default build/suite)
#
# The host tests use the compiler in HOST_ANDLANG_ROOT (default: the andlang
# checkout beside this repository). Everything else uses tools/compiler.sh.
# Temporary files go in a new directory under SUITE_TMP (default: the directory
# that holds this checkout). asm-footprint fails if they are in the checkout.
set -u
cd "$(dirname "$0")/.." || exit 1
dos_project=$PWD
root=$(cd ../../../.. && pwd)
checkout=$(cd ../../.. && pwd -P)
out=${1:-build/suite}
host_root=${HOST_ANDLANG_ROOT:-$root/andlang}

base=$(cd "${SUITE_TMP:-$checkout/..}" && pwd -P) || exit 1
case "$base/" in
    "$checkout"/*) echo "error: SUITE_TMP must be outside $checkout" >&2; exit 1;;
esac
tmp=$(mktemp -d "$base/dos125-suite.XXXXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
export TMPDIR=$tmp TMP=$tmp TEMP=$tmp
. tools/compiler.sh

rm -rf "$out"
mkdir -p "$out" || exit 1
sum=$out/summary.txt
: >"$sum"
state() {
    echo "$1 $(date +%H:%M:%S) $(git rev-parse HEAD) changes=$(git status --porcelain | wc -l | tr -d ' ')" >>"$out/state.txt"
}
run() { # label command...
    local label=$1 start=$SECONDS rc
    shift
    "$@" >"$out/${label// /-}.log" 2>&1
    rc=$?
    echo "$label $((SECONDS - start))s $rc" | tee -a "$sum"
}
# A subshell, so the host compiler settings do not reach the guest tests.
host() (
    unset ANDLANG_WATCOM
    export ANDLANG=$host_root/target/debug/andlang
    export ANDLANG_STD_DIR=$host_root/stage0/std ANDLANG_RUNTIME_DIR=$host_root/stage0/runtime
    bash "$1"
)
state start
run build sh build.sh
for f in tools/test-*-host.sh; do
    t=${f#tools/test-}
    run "host ${t%-host.sh}" host "$f"
done
for f in tools/test-*.sh; do
    case $f in *-host.sh) continue;; esac
    t=${f#tools/test-}
    # boot-8086 needs NASM, which the test image has.
    if [[ $t == boot-8086.sh ]] && ! command -v nasm >/dev/null; then
        run 'qemu boot-8086' docker run --rm --platform linux/amd64 -v "$dos_project:/dos:ro" \
            -e TMPDIR=/tmp -w /dos qemutest:x86 sh "$f"
        continue
    fi
    run "qemu ${t%.sh}" bash "$f"
done
for f in tools/ref125/compare*.sh; do run "ref $(basename "$f" .sh)" bash "$f"; done
if [[ -n ${VIRTUALXT_ROOT:-} ]]; then
    run "xt memory" bash tools/size-report.sh
else
    echo 'SKIP: xt memory (VIRTUALXT_ROOT unset)' | tee -a "$sum"
fi
state end
failed=$(awk '$1 != "SKIP:" && $NF != 0' "$sum")
echo "$(grep -c ' 0$' "$sum") of $(grep -vc '^SKIP:' "$sum") steps passed"
[[ -z $failed ]] || { printf 'FAILED:\n%s\n' "$failed" >&2; exit 1; }
