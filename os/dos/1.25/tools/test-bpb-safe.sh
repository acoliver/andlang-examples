#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to a self-hosted compiler}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export ANDLANG_CACHE_DIR="$tmp/cache"
# Compile the exact production functions without any raw memory adapter.
sed -n '/^fn bpb_word(/,/^}/p; /^fn bpb_geometry(/,/^}/p; /^fn bpb_data(/,/^}/p' src/main.and > "$tmp/bpb.and"
cat >> "$tmp/bpb.and" <<'EOF'
fn main() {
    var b: [u8; 512] = [0; 512]
    b[12] = 2
    b[13] = 2
    b[14] = 1
    b[16] = 2
    b[17] = 224
    b[19] = 64
    b[20] = 11
    b[22] = 9
    b[24] = 18
    b[26] = 2
    if bpb_data(b, 2880) != (19, 33, 1424) { panic("1.44 MB") }
    b[17] = 225
    if bpb_data(b, 2880) != (19, 34, 1424) { panic("partial directory sector") }
    b[17] = 224
    b[23] = 1
    if bpb_data(b, 2880).1 != 0 { panic("ignored high byte of FAT length") }
    b[23] = 0
    b[22] = 1
    if bpb_data(b, 2880).1 != 0 { panic("short FAT") }
    b[22] = 9
    b[13] = 0
    if bpb_data(b, 2880).1 != 0 { panic("zero cluster size") }
    b[13] = 3
    if bpb_data(b, 2880).1 != 0 { panic("non-power-of-two cluster size") }
    b[13] = 2
    b[17] = 255
    b[18] = 255
    if bpb_data(b, 2880).1 != 0 { panic("directory size wrapped") }
    b[19] = 160
    b[20] = 5
    b[24] = 9
    if bpb_geometry(b, 2880, 18, 2) != (1440, 9, 2) { panic("720 KiB") }
    b[26] = 0
    if bpb_geometry(b, 2880, 18, 2) != (2880, 18, 2) { panic("invalid geometry") }
}
EOF
"$ANDLANG" run "$tmp/bpb.and"
