#!/bin/sh
# Build the codegen probe
set -e
cd "$(dirname "$0")"
ANDLANG="${ANDLANG:-andlang}"
"$ANDLANG" build . -o codegen-probe
echo "built: $(pwd)/codegen-probe"
