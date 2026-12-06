#!/bin/sh
# Build the Pong executable next to this script.
# Requires the andlang binary: on PATH, or set ANDLANG to its location.
# Usage: ./build.sh   (then ./pong)
set -e
cd "$(dirname "$0")"
ANDLANG="${ANDLANG:-andlang}"
"$ANDLANG" build . -o pong
echo "built: $(pwd)/pong"
