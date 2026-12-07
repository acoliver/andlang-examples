#!/bin/sh
# Build the Andlang webserver. Requires the andlang binary: on PATH, or
# set ANDLANG to its location.
# Usage: ./build.sh   (then ./webserver [port] [docroot])
set -e
cd "$(dirname "$0")"
ANDLANG="${ANDLANG:-andlang}"
"$ANDLANG" build . -o webserver
echo "built: $(pwd)/webserver"
