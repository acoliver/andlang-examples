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
ref_marker=$(printf '%s\n' "$ref_output" | grep -oF "$marker" | head -n 1 || true)
port_marker=$(printf '%s\n' "$port_output" | grep -oF "$marker" | head -n 1 || true)
[[ "$ref_marker" == "$marker" ]] || {
    printf 'reference marker mismatch: expected <%s>, got <%s>\n' "$marker" "$ref_marker" >&2
    exit 1
}
[[ "$port_marker" == "$marker" ]] || {
    printf 'port marker mismatch: expected <%s>, got <%s>\n' "$marker" "$port_marker" >&2
    exit 1
}
[[ "$ref_marker" == "$port_marker" ]] || {
    printf 'kernel marker mismatch: reference <%s>, port <%s>\n' "$ref_marker" "$port_marker" >&2
    exit 1
}
printf 'PASS: source-built reference and AndLang port produced identical FCB boundary/reopen marker: %s\n' "$marker"
