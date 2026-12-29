# Sourced by build scripts after setting root and dos_project.
export ANDLANG_ROOT=${ANDLANG_ROOT:-$root/andlang}
export ANDLANG_DOS_TOOLS=${ANDLANG_DOS_TOOLS:-$dos_project/build/toolchain}
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$ANDLANG_ROOT/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$ANDLANG_ROOT/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$ANDLANG_DOS_TOOLS/cache}
if [ -z "${ANDLANG:-}" ] && [ -z "${ANDLANG_WATCOM:-}" ]; then
    if ! cmp -s "$dos_project/tools/andlang.rev" "$ANDLANG_DOS_TOOLS/andlang.rev" ||
       [ "$(git -C "$ANDLANG_ROOT" rev-parse HEAD)" != "$(cat "$dos_project/tools/andlang.rev")" ]; then
        echo "Run sh tools/prepare-compiler.sh in $dos_project with the pinned Andlang checkout." >&2
        exit 1
    fi
    ANDLANG=$ANDLANG_DOS_TOOLS/andlang2
    ANDLANG_WATCOM=$ANDLANG_DOS_TOOLS/watcom
fi
if [ ! -x "${ANDLANG:-}" ] || [ ! -x "${ANDLANG_WATCOM:-}" ] ||
   [ ! -f "$ANDLANG_RUNTIME_DIR/andlang_kernel.h" ]; then
    echo "Need a self-hosted DOS compiler, its runtime and the Watcom converter. See README.md." >&2
    exit 1
fi
export ANDLANG ANDLANG_WATCOM
emit_dos_c() (
    set -eu
    tmp=$(mktemp -d "$(dirname "$2")/.emit.XXXXXXXX") || exit 1
    trap 'rm -rf "$tmp"' EXIT
    "$ANDLANG" emit-c --kernel "$1" -o "$tmp/input.c" || exit 1
    "$ANDLANG_WATCOM" < "$tmp/input.c" > "$tmp/output.c" || exit 1
    test -s "$tmp/output.c" || exit 1
    mv "$tmp/output.c" "$2"
)
