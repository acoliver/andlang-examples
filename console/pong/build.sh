#!/bin/sh
# Build the Pong executable next to this script.
# Requires the andlang binary: on PATH, or set ANDLANG to its location.
# Usage: ./build.sh   (then ./pong)
set -e
cd "$(dirname "$0")"
ANDLANG="${ANDLANG:-andlang}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cc -std=c11 -O2 -c term.c -o "$TMP/term.o"
ar rcs "$TMP/libpong_term.a" "$TMP/term.o"
LIBRARY_PATH="$TMP" "$ANDLANG" build main.and -o pong
echo "built: $(pwd)/pong"
