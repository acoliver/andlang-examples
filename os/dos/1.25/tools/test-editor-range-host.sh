#!/bin/bash
# Run the editor's real range parser without the DOS keyboard and filesystem.
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to the host compiler}"
work=$(mktemp -d "${TMPDIR:?}/editor-range.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export ANDLANG_CACHE_DIR="$work/cache"
sed -n '/^struct CommandRange {/,/^}/p; /^fn is_digit(/,/^}/p; /^fn is_space(/,/^}/p;
    /^fn skip_spaces(/,/^}/p; /^fn parse_number(/,/^}/p; /^impl CommandRange {/,/^}/p' \
    edlin/src/main.and >"$work/range.and"
cat >>"$work/range.and" <<'EOF'
fn check(text: str, valid: bool, present: bool, first: u16, last: u16, offset: u16, code: i32) {
    var range = CommandRange { first: 0, last: 0, present: false, command_offset: 0 }
    var buf: [u8; 128] = [0; 128]
    var pos: usize = 0
    for c in text.bytes() {
        buf[pos] = c
        pos += 1
    }
    buf[pos] = 13
    if range.parse(buf.as_mut_ptr()) != valid { std.process.exit(code) }
    if valid && (range.present != present || range.first != first || range.last != last || range.command_offset != offset) {
        std.process.exit(code)
    }
}

fn main() {
    check("\t l", true, false, 0, 0, 2, 1)
    check("7", true, true, 7, 7, 1, 2)
    check("2-3D", true, true, 2, 3, 3, 3)
    check(" 2 -\t12 r", true, true, 2, 12, 8, 4)
    check("65536-65538L", true, true, 0, 2, 11, 5)
    check("1-", false, false, 0, 0, 0, 6)
    check("1- d", false, false, 0, 0, 0, 7)
    check("1,2", false, false, 0, 0, 0, 8)
}
EOF
"$ANDLANG" build "$work/range.and" -o "$work/check"
"$work/check"
echo 'PASS: EDLIN command offsets, decimal word wrap and malformed ranges'
