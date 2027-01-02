#!/bin/sh
# Combined source gate. No OpenWatcom, assembler or emulator required.
set -eu
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
dos_project=$PWD
. "$dos_project/tools/compiler.sh"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
# A failed converter can still write a partial file. Test in conditional
# context too, where the shell may disable errexit inside the function.
printf 'fn main() {}\n' > "$out/empty.and"
printf 'previous\n' > "$out/prior"
printf '#!/bin/sh\necho partial\nexit 1\n' > "$out/fail"
chmod +x "$out/fail"
if (ANDLANG_WATCOM="$out/fail"; emit_dos_c "$out/empty.and" "$out/prior"); then
    echo "converter failure was ignored" >&2
    exit 1
fi
grep -qx previous "$out/prior"
sed '/^\/\/ HOSTED-BEGIN/,/^\/\/ HOSTED-END/d; s/^fn boot()/fn main()/' src/main.and > "$out/bare.and"
emit_dos_c "$out/bare.and" "$out/dos125.c"
emit_dos_c src/main.and "$out/hosted.c"
for program in command asm edlin hex2bin trans; do
    emit_dos_c "$program/src/main.and" "$out/$program.c"
done
for file in "$out"/*.c; do
    # Parse the C around the target-only instructions. Never run this
    # stand-in or use it as input to the target build.
    sed -E '/^[[:space:]]*_asm /d; s/AND_UNUSED interrupt /AND_UNUSED void /g' "$file" > "$out/syntax.i.c.tmp"
    "${CC:-cc}" -x c -DAND_DOS -std=gnu89 -ffreestanding -fsyntax-only \
        -Werror=implicit-function-declaration -Werror=declaration-after-statement \
        -Wno-pointer-to-int-cast -Wno-int-to-pointer-cast -Wno-discarded-qualifiers \
        "$out/syntax.i.c.tmp"
    echo "Parsed $(basename "$file") with Watcom assembly omitted"
done
for test in bpb-safe message-bounds dm-byte mkboot-bytes; do
    sh "tools/test-$test.sh"
done
echo "Host checks passed. Watcom linking and guest execution still require the standalone suite."
