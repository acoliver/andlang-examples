#!/bin/sh
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
export LD_LIBRARY_PATH=$root/target/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
exec "$root/target/andl/release/rd_pong" "$@"
