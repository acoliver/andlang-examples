#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch="${TMPDIR:?}/dos125"
mkdir -p "$scratch"
work=$(mktemp -d "$scratch/asm-main-host.XXXXXXXX")
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM main host evidence: %s\n' "$work"
source="$script_dir/../asm/src/main.and"

awk '
    entry {
        if (!entry_copy && /^[[:space:]]*set_ext\(IN_FCB\.as_mut_ptr\(\), 65, 83, 77\)/) {
            print "@unchecked"
            print "fn guest_main() {"
            print "    unsafe {"
            entry_copy=1
            entry_depth=2
        }
        if (entry_copy) {
            print
            entry_depth += gsub(/\{/, "{")
            entry_depth -= gsub(/\}/, "}")
            if (entry_depth == 0) entry=0
        }
        next
    }
    skip {
        depth += gsub(/\{/, "{")
        depth -= gsub(/\}/, "}")
        if (depth == 0) skip=0
        next
    }
    /^@unchecked$/ { annotation=$0; next }
    /^fn main\(/ { entry=1; next }
    /^fn / {
        excluded = $0 ~ /^fn (interrupt21|con_out|print_str|print_crlf|set_dta|fcb_call|fcb_open|parse29)\(/
        if (excluded) {
            annotation=""
            depth = gsub(/\{/, "{") - gsub(/\}/, "}")
            skip = depth > 0
            next
        }
        if (annotation != "") print annotation
        annotation=""
        print
        next
    }
    !skip { if (annotation != "") { print annotation; annotation="" }; print }
' "$source" >"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

static mut HEX_OUT: [u8; 512] = [0; 512]
static mut HEX_LEN: u16 = 0
static mut PRN_OUT: [u8; 4096] = [0; 4096]
static mut PRN_LEN: u16 = 0
static mut INPUT_BYTES: [u8; 256] = [0; 256]
static mut INPUT_LEN: u16 = 0
static mut INPUT_POS: u16 = 0
static mut INPUT_FAIL: u8 = 0
static mut CREATE_COUNT: u16 = 0
static mut CLOSE_COUNT: u16 = 0
static mut FAIL_CLOSE: u8 = 0
static mut CONSOLE: [u8; 128] = [0; 128]
static mut CONSOLE_LEN: u16 = 0
static mut SUMMARY: u8 = 0

@unchecked
fn interrupt21(_ax: u16, _bx: u16, _cx: u16, _dx: u16, _si: u16, _di: u16) -> u16 { 0 }
@unchecked
fn con_out(c: u8) {
    unsafe {
        std.ptr.write(CONSOLE.as_mut_ptr().offset(CONSOLE_LEN as! isize), c)
        CONSOLE_LEN = CONSOLE_LEN + 1
    }
}
@unchecked
fn print_str(p: *mut u8) { unsafe { if p == MSG_COMPLETE.as_mut_ptr() { SUMMARY = 1 } } }
@unchecked
fn print_crlf() { con_out(13); con_out(10) }
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_open(_fcb: *mut u8) -> u8 { 0 }
@unchecked
fn parse29(_input: *mut u8, _fcb: *mut u8) -> Parse29Result { Parse29Result { code: 0, si: 0 } }
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        if ah == 0x14 {
            if INPUT_FAIL != 0 { return 0xFF }
            if INPUT_POS >= INPUT_LEN { return 1 }
            var i: u16 = 0
            while i < 1024 {
                if INPUT_POS + i < INPUT_LEN {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), INPUT_BYTES[(INPUT_POS + i) as usize])
                } else {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0)
                }
                i = i + 1
            }
            const remaining = INPUT_LEN - INPUT_POS
            INPUT_POS = INPUT_LEN
            if remaining < 1024 { return 3 }
            return 0
        }
        if ah == 0x16 { CREATE_COUNT = CREATE_COUNT + 1; return 0 }
        if ah == 0x15 {
            if fcb == HEX_FCB.as_mut_ptr() {
                std.ptr.write(HEX_OUT.as_mut_ptr().offset(HEX_LEN as! isize), OUTB[0])
                HEX_LEN = HEX_LEN + 1
            } else {
                std.ptr.write(PRN_OUT.as_mut_ptr().offset(PRN_LEN as! isize), OUTB[0])
                PRN_LEN = PRN_LEN + 1
            }
            return 0
        }
        if ah == 0x10 { CLOSE_COUNT = CLOSE_COUNT + 1; if FAIL_CLOSE != 0 { return 0xFF }; return 0 }
        if ah == 0x13 { return 0 }
    }
    0
}

@unchecked
fn check(value: bool, code: u8) { if !value { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn reset() {
    unsafe {
        HEX_LEN = 0
        PRN_LEN = 0
        INPUT_POS = 0
        INPUT_FAIL = 0
        CREATE_COUNT = 0
        CLOSE_COUNT = 0
        FAIL_CLOSE = 0
        CONSOLE_LEN = 0
        SUMMARY = 0
        INPUT_LEN = 36
        const text = "ORG 100H\r\nSTART: DB 01H,02H\r\nEND\r\n"
        var i: u16 = 0
        while i < INPUT_LEN {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(i as! isize), std.ptr.read(text.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        HEX_ENABLED = 1
        PRN_MODE = 1
        SYM_REQUEST = 0
        ERR_COUNT = 0
    }
}
fn main() {
    unsafe {
        reset()
        guest_main()
        const expected_hex = ":020100000102FA\r\n:0000000000\r\n"
        var expected_len: u16 = 0
        while std.ptr.read(expected_hex.as_ptr().offset(expected_len as! isize)) != 0 { expected_len = expected_len + 1 }
        check(HEX_LEN == expected_len + 1 && HEX_OUT[expected_len as usize] == 0x1A, 1)
        var i: u16 = 0
        while i < expected_len {
            check(HEX_OUT[i as usize] == std.ptr.read(expected_hex.as_ptr().offset(i as! isize)), 2)
            i = i + 1
        }
        const expected_prn = "\r\n\r\nError Count = 0000\r\n"
        var prn_len: u16 = 0
        while std.ptr.read(expected_prn.as_ptr().offset(prn_len as! isize)) != 0 { prn_len = prn_len + 1 }
        check(PRN_LEN >= prn_len + 1 && PRN_OUT[(PRN_LEN - 1) as usize] == 0x1A, 3)
        i = 0
        while i < prn_len {
            check(PRN_OUT[(PRN_LEN - prn_len - 1 + i) as usize] == std.ptr.read(expected_prn.as_ptr().offset(i as! isize)), 4)
            i = i + 1
        }
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && ERR_COUNT == 0 && SUMMARY == 1, 5)

        reset()
        INPUT_FAIL = 1
        guest_main()
        check(CREATE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0 && CLOSE_COUNT == 1, 5)
    }
    println("Guest ASM main host test passed")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: production ASM source loading, two passes, output creation, summary, and close path; early source-read failure creates no output\n'
