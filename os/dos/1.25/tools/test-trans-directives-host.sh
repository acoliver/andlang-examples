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

# Take the translation code and give it an input string and an output buffer.
cat >"$work/harness.and" <<'EOF'
static mut INPUT: [u8; 128] = [0; 128]
static mut IN_LEN: u16 = 0
static mut IN_POS: u16 = 0
static mut OUTPUT: [u8; 4096] = [0; 4096]
static mut OUT_POS: u16 = 0
static mut LAST: u8 = 0

fn fail(message: *u8) {
    std.process.exit(90)
}

fn get() -> u8 {
    unsafe {
        LAST = 0x1A
        if IN_POS < IN_LEN {
            LAST = std.ptr.read(INPUT.as_mut_ptr().offset(IN_POS as! isize))
            IN_POS = IN_POS + 1
        }
        LAST
    }
}

fn put(c: u8) {
    unsafe {
        if OUT_POS >= 4096 { std.process.exit(91) }
        std.ptr.write(OUTPUT.as_mut_ptr().offset(OUT_POS as! isize), c & 0x7F)
        OUT_POS = OUT_POS + 1
    }
}

EOF
awk '
    /^\/\/ Translation\. The host test takes/ { copying = 1 }
    /^\/\/ COMMAND has parsed the file name/ { exit }
    copying { print }
' "$source" >>"$work/harness.and"
grep -q '^fn translate()' "$work/harness.and" || { echo 'error: translation code not found' >&2; exit 1; }

cat >>"$work/harness.and" <<'EOF'
// The output must be `expected` and then the Ctrl-Z that ended the input and
// 127 more.
fn check(input: str, expected: str, failure: i32) {
    unsafe {
        IN_LEN = input.len() as! u16
        if IN_LEN > 128 { std.process.exit(92) }
        var k: u16 = 0
        while k < IN_LEN {
            std.ptr.write(INPUT.as_mut_ptr().offset(k as! isize), std.ptr.read(input.as_ptr().offset(k as! isize)))
            k = k + 1
        }
        IN_POS = 0
        OUT_POS = 0
        translate()
        const n = expected.len() as! u16
        if OUT_POS != n + 128 { std.process.exit(failure) }
        var i: u16 = 0
        while i < OUT_POS {
            var want: u8 = 0x1A
            if i < n { want = std.ptr.read(expected.as_ptr().offset(i as! isize)) }
            if std.ptr.read(OUTPUT.as_mut_ptr().offset(i as! isize)) != want { std.process.exit(failure) }
            i = i + 1
        }
    }
}

fn main() {
    check("\tDM 'A,B'\r\n", "\tDM\t'A,B'\r\n", 1)
    check("\tDM 'A;B',C ; tail\r\n", "\tDM\t'A;B',CL \t; tail\r\n", 2)
    check("\tdm 'x;y'\r\n", "\tDM\t'x;y'\r\n", 3)
    check("LABEL DM 'A;B' ; tail\r\n", "LABEL:\tDM\t'A;B' \t; tail\r\n", 4)
    // These differ from the reference, so compare-trans.sh cannot check them.
    check("\tENDIF\r\n", "\tENDIF\r\n", 5)
    check("\tBOGUS A\r\n", "BOGUS\tAL,\r\n*** Opcode Error \r\n", 6)
    check("\tQ\r\n", "Q\t,\r\n*** Opcode Error \r\n", 7)
    // A prefix or a suffix of an opcode is not a match. The high-bit
    // marker from RET also terminates the next bad-character diagnostic.
    check("\tENDI\r\n", "\tENDI\t,\r\n*** Opcode Error \r\n", 8)
    check("\tLDX\r\n", "\tLDX\t,\r\n*** Opcode Error \r\n", 9)
    check("\tRET\r\n\t?\r\n", "\tRET\r\nRET\t,\r\n*** Opcode Error ?\r\n", 10)
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'TRANS directives and opcode exact-output host test passed\n'
