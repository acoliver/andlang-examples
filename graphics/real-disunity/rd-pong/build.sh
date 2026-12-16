#!/bin/sh
# Build both sides of the Linux desktop binding at the same revision.
set -eu
cd "$(dirname "$0")"
revision=8530609253391a861383f552ae602eb38f0116ba
engine=${RD_DIR:-$PWD/target/engine-$revision}
if [ -z "${RD_DIR:-}" ] && [ ! -d "$engine/.git" ]; then
    git init -q "$engine"
    git -C "$engine" fetch --depth=1 https://github.com/acoliver/real-disunity.git "$revision"
    git -C "$engine" checkout -q --detach FETCH_HEAD
fi
engine=$(cd "$engine" && pwd)
if [ "$(git -C "$engine" rev-parse HEAD)" != "$revision" ]; then
    echo "Expected Real Disunity $revision in $engine" >&2
    exit 1
fi
sdk=$engine/bindings/andlang
export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$PWD/target/native}
export CARGO_INCREMENTAL=0
(cd "$sdk/native" && cargo build --release --locked)
# Stage the SDK interface, not an absolute symlink: Andlang canonicalizes
# symlinks when resolving package paths in the lock file.
mkdir -p target/desktop/src target/lib
cp "$sdk/andlang.toml" target/desktop/
cp "$sdk/src/lib.and" target/desktop/src/
cp "$CARGO_TARGET_DIR/release/librd_desktop.so" target/lib/
export LIBRARY_PATH=$PWD/target/lib${LIBRARY_PATH:+:$LIBRARY_PATH}
"${ANDLANG:-andlang}" build --locked --release
