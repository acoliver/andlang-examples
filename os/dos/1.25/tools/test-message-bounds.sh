#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to a self-hosted compiler}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export ANDLANG_CACHE_DIR="$tmp/cache"
sed -n '/^static CRIT24_/p; /^fn bios_print(/,/^}/p; /^fn crit24_text(/,/^}/p' command/src/resident.and > "$tmp/messages.and"
sed -n '/^fn print_2digit(/,/^}/p' command/src/main.and >> "$tmp/messages.and"
cat >> "$tmp/messages.and" <<'EOF'
fn bios_out(c: u8) { const ch = c as! char; print("{ch}") }
fn con_out(c: u8) { bios_out(c) }
fn main() {
    const unterminated: [u8; 2] = [65, 66]
    bios_print(unterminated[..])
    const early: [u8; 3] = [67, 36, 68]
    bios_print(early[..])
    print_2digit(0)
    print_2digit(9)
    print_2digit(59)
    for i in 0..8 { crit24_text(((i as! u16) & 1) << 8, (i as! u16) * 2) }
    crit24_text(0x8001, 0xFFF)
}
EOF
"$ANDLANG" run "$tmp/messages.and" > "$tmp/out"
tr -d '\r' <"$tmp/out" >"$tmp/text"
cat >"$tmp/expected" <<'TXT'
ABC000959
Write protect error reading drive A

Not ready error writing drive A

Data error reading drive A

Seek error writing drive A

Sector not found error reading drive A

Write fault error writing drive A

Disk error reading drive A

Disk error writing drive A

File allocation table bad, drive B
TXT
diff "$tmp/expected" "$tmp/text"
# DOS AH=09h still expects a sentinel within each EDLIN literal.
python3 - <<'PY'
import pathlib, re
s = pathlib.Path("edlin/src/main.and").read_text()
names = set(re.findall(r"(?:print_msg|prompt_yn)\(((?:HELP|MSG)_\w+)\.as_ptr\(\)\)",s))
assert len(names) >= 20
for name in names:
    m = re.search(r"static "+name+r": \[u8; (\d+)\] = \[([^\]]+)\]",s)
    assert m, name
    data = bytes(map(int,m[2].split(",")))
    assert len(data)==int(m[1]) and b"$" in data, name
PY
