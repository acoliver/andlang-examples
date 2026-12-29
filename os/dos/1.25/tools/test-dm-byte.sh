#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to a self-hosted compiler}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export ANDLANG_CACHE_DIR="$tmp/cache"
sed -n '/^fn dm_last_byte(/,/^}/p' asm/src/main.and > "$tmp/dm.and"
cat >> "$tmp/dm.and" <<'EOF'
fn main() {
    for v in 0..256 {
        if dm_last_byte(v as! u16, false, 0) != ((v | 128) as! u8) { panic("plain byte") }
        for a in 0..256 {
            const expected = ((((v + 256 - a) % 256) | 128) + a) % 256
            if dm_last_byte(v as! u16, true, a as! u16) != expected as! u8 { panic("forward byte") }
        }
    }
    if dm_last_byte(0, true, 65535) != 128 { panic("full-width addend") }
}
EOF
"$ANDLANG" run "$tmp/dm.and"
