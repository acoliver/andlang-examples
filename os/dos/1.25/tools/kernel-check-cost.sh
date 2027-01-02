#!/bin/bash
# Measure the cost of restoring each arithmetic check in the bare kernel.
# Usage: bash tools/kernel-check-cost.sh [function ...] (default: all sites)
set -euo pipefail
cd "$(dirname "$0")/.."
dos_project=$PWD
root=$(cd ../../../.. && pwd)
. tools/compiler.sh
export OW=${OW:-$root/dos-port}
work=$(mktemp -d "${TMPDIR:-/tmp}/dos125-cost.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/src" "$work/tools"
cp src/kernel_startup.asm "$work/src/"
cp tools/compiler.sh "$work/tools/"
grep -q '^perl tools/kernel-stack.pl ' build.sh
# Stop at the map check. Over-budget variants are measurements only and
# must never be installed on a boot disk. Keep the production link flags.
sed '/^perl tools\/kernel-stack.pl/,$d' build.sh >"$work/link.sh"
sed '/^\/\/ HOSTED-BEGIN/,/^\/\/ HOSTED-END/d' src/main.and >"$work/input.and"
if (( $# == 0 )); then
    set -- all-checked $(awk '/^@unchecked$/ { getline; sub(/\(.*/, "", $2); print $2 }' "$work/input.and")
fi
cd "$work"
echo 'function linked-bytes delta'
for fn in baseline "$@"; do
    FN=$fn perl -0777 -pe '
        my $name = $ENV{FN};
        if ($name eq "all-checked") {
            s/^\@unchecked\n//mg;
        } elsif ($name ne "baseline") {
            my $n = s/^\@unchecked\n(?=fn \Q$name\E\()//mg;
            die "expected one annotation on $name\n" unless $n == 1;
        }
    ' input.and >src/main.and
    sh link.sh >link.log 2>&1 || { cat link.log >&2; exit 1; }
    bytes=$(wc -c <build/dos125.com)
    if [[ $fn == baseline ]]; then base=$bytes; fi
    printf '%s %d %+d\n' "$fn" "$bytes" "$((bytes - base))"
done
