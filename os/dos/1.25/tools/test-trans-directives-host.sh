#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch=${TMPDIR:-$root/.andlang-tmp}/dos125
mkdir -p "$scratch"
work=$(mktemp -d "$scratch/trans-directives.XXXXXXXX")
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest TRANS host evidence: %s\n' "$work"
source=${TRANS_SOURCE:-"$script_dir/../trans/src/main.and"}

awk '
    /^fn upper\(/ { copying = 1 }
    /^fn seed_fcb\(/ { exit }
    copying { print }
    !copying && (/^static mut INPUT:/ || /^static mut OUTPUT:/ || /^static mut OUT_POS:/ ||
        /^static mut OUT_OVERFLOW:/ || /^static mut LABEL_NEXT:/ ||
        /^static mut WARN_DJNZ:/ || /^static mut WARN_PAR:/ || /^static mut ERR_BIT:/ ||
        /^static mut OPERR:/) { print }
' "$source" >"$work/harness.and"

cat >>"$work/harness.and" <<'EOF'

fn check(input: *mut u8, input_len: u16, expected: *mut u8, expected_len: u16, failure: u8) {
    unsafe {
        var i: u16 = 0
        while i < input_len {
            std.ptr.write(INPUT.as_mut_ptr().offset(i as! isize), std.ptr.read(input.offset(i as! isize)))
            i = i + 1
        }
        OUT_POS = 0
        OUT_OVERFLOW = false
        const _ = translate_line(0, input_len)
        if OUT_OVERFLOW || OUT_POS != expected_len + 2 { std.process.exit(failure as! i32) }
        i = 0
        while i < expected_len {
            if std.ptr.read(OUTPUT.as_mut_ptr().offset(i as! isize)) != std.ptr.read(expected.offset(i as! isize)) {
                std.process.exit(failure as! i32)
            }
            i = i + 1
        }
        if std.ptr.read(OUTPUT.as_mut_ptr().offset(expected_len as! isize)) != 13 ||
            std.ptr.read(OUTPUT.as_mut_ptr().offset((expected_len + 1) as! isize)) != 10 {
            std.process.exit(failure as! i32)
        }
    }
}

fn main() {
    check("DM 'A,B'".as_ptr() as *mut u8, 8, "DM\t'A,B'".as_ptr() as *mut u8, 8, 1)
    check("DM 'A;B',C ; tail".as_ptr() as *mut u8, 17, "DM\t'A;B',C \t; tail".as_ptr() as *mut u8, 18, 2)
    check("dm 'x;y'".as_ptr() as *mut u8, 8, "DM\t'x;y'".as_ptr() as *mut u8, 8, 3)
    unsafe {
        std.ptr.write(INPUT.as_mut_ptr(), 68)
        std.ptr.write(INPUT.as_mut_ptr().offset(1), 77)
        std.ptr.write(INPUT.as_mut_ptr().offset(2), 88)
    }
    if is_directive(0, 3) { std.process.exit(4) }
    check("LABEL DM 'A;B' ; tail".as_ptr() as *mut u8, 21, "LABEL:\tDM\t'A;B' \t; tail".as_ptr() as *mut u8, 23, 5)
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'TRANS DM exact-output host test passed\n'
