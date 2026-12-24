#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

bash tools/ref125/build.sh
ref_output=$(docker run --rm --platform linux/amd64 \
    -v "$PWD/tools/ref125:/ref:ro" \
    -v "$PWD/tools/tests:/shared:ro" \
    -v "$PWD/build/ref125:/build:ro" \
    qemutest:x86 bash /ref/run.sh)
printf '%s\n' "$ref_output"

port_output=$(bash tools/test-boundary.sh)
printf '%s\n' "$port_output"

marker='KABCDEFGHIJKL MNOPQRSTUVWXYZ0123'
expected_probes=(
    L00140000414243444546474858595A00000000
    W0008010041423F3F3F3F3F3F544F4F00000000
    S00010002454D414E4520202054585400000000
    D00010000202020202020202020202000000000
    R00000000202020202020202020202000000000
)
compact_output() { tr -d '[:space:]' <<<"$1"; }
ref_compact=$(compact_output "$ref_output")
port_compact=$(compact_output "$port_output")
for expected in "${expected_probes[@]}"; do
    for kernel in reference port; do
        if [[ $kernel == reference ]]; then output=$ref_compact; else output=$port_compact; fi
        [[ $output == *"$expected"* ]] || {
            printf '%s AH=29h probe mismatch: expected <%s>\n' "$kernel" "$expected" >&2
            exit 1
        }
    done
done
ref_marker=$(printf '%s\n' "$ref_output" | grep -oF "$marker" | head -n 1 || true)
port_marker=$(printf '%s\n' "$port_output" | grep -oF "$marker" | head -n 1 || true)
[[ "$ref_marker" == "$marker" && "$port_marker" == "$marker" ]] || {
    printf 'kernel marker mismatch: reference <%s>, port <%s>\n' "$ref_marker" "$port_marker" >&2
    exit 1
}
printf 'PASS: source-built reference and AndLang port produced identical FCB boundary/reopen marker: %s\n' "$marker"
printf 'PASS: source-built reference and AndLang port matched all five AH=29h SI/AL/FCB probes\n'
