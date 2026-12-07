#!/bin/sh
# Build the GW-BASIC interpreter next to this script.
# Requires the andlang binary: on PATH, or set ANDLANG to its location.
# Usage: ./build.sh   (then ./gwbasic program.bas)
set -e
cd "$(dirname "$0")"
ANDLANG="${ANDLANG:-andlang}"
"$ANDLANG" build . -o gwbasic
echo "built: $(pwd)/gwbasic"