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
work="${ASM_PRN_FINALIZATION_WORK:-$scratch/asm-prn-finalization-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"
printf 'ASM PRN finalization host evidence: %s\n' "$work"

extract_function() {
    local name="$1"
    awk -v name="$name" '
        !copying && $0 ~ "^fn " name "\\(" { copying=1 }
        copying {
            print
            depth += gsub(/\{/, "{")
            depth -= gsub(/\}/, "}")
            if (depth == 0) exit
        }
    ' "$source" >>"$work/harness.and"
    printf '\n' >>"$work/harness.and"
}

cat >"$work/harness.and" <<'EOF'
static mut ERR_COUNT: u16 = 0
static mut PRN_MODE: u8 = 1
static mut HEX_ENABLED: u8 = 1
static mut OUT_ERROR: u8 = 0
static mut PRN_BYTES: [u8; 64] = [0; 64]
static mut PRN_FCB: [u8; 37] = [0; 37]
static mut HEX_FCB: [u8; 37] = [0; 37]
static mut MSG_WRITE: [u8; 1] = [0; 1]
static mut MSG_ERRORS: [u8; 1] = [0; 1]
static mut MSG_COMPLETE: [u8; 1] = [0; 1]
static mut PRN_LEN: u16 = 0
static mut PRN_CLOSED: u8 = 0
static mut HEX_EOF_POS: u16 = 0
static mut PRN_EOF_POS: u16 = 0
static mut PRN_EOF_COUNT: u8 = 0
static mut EVENT: u16 = 0
static mut SUMMARY_POS: u16 = 0
static mut HEX_CLOSE_POS: u16 = 0
static mut PRN_CLOSE_POS: u16 = 0
static mut DELETE_CALLS: u16 = 0
static mut FILE_CALLS_AFTER_CLOSE: u16 = 0
static mut PASS2_FIXTURE: u8 = 0
static mut MESSAGE_KIND: u8 = 0

@unchecked
fn run_pass(pass: u16) { unsafe { if pass == 2 { PASS2_FIXTURE = 1; ERR_COUNT = 7 } } }
@unchecked
fn con_out(_c: u8) {}
@unchecked
fn prn_putc(c: u8) {
    unsafe {
        if PRN_CLOSED != 0 { return }
        EVENT = EVENT + 1
        if SUMMARY_POS == 0 && c == 69 { SUMMARY_POS = EVENT }
        if c == 26 { PRN_EOF_POS = EVENT; PRN_EOF_COUNT = PRN_EOF_COUNT + 1 }
        std.ptr.write(PRN_BYTES.as_mut_ptr().offset(PRN_LEN as isize), c)
        PRN_LEN = PRN_LEN + 1
    }
}
@unchecked
fn hex_putc(c: u8) {
    unsafe {
        EVENT = EVENT + 1
        if c == 26 { HEX_EOF_POS = EVENT }
    }
}
@unchecked
fn hex_put_hex2(_v: u8) {}
@unchecked
fn hex_put_hex4(_v: u16) {}
@unchecked
fn write_symbol_table() {}
@unchecked
fn flush_rec() {}
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        if PRN_CLOSED != 0 { FILE_CALLS_AFTER_CLOSE = FILE_CALLS_AFTER_CLOSE + 1 }
        if ah == 0x13 { DELETE_CALLS = DELETE_CALLS + 1 }
        if ah == 0x10 {
            EVENT = EVENT + 1
            if fcb == HEX_FCB.as_mut_ptr() { HEX_CLOSE_POS = EVENT }
            if fcb == PRN_FCB.as_mut_ptr() { PRN_CLOSED = 1; PRN_CLOSE_POS = EVENT }
        }
    }
    0
}
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if p == MSG_WRITE.as_mut_ptr() { MESSAGE_KIND = 1 }
        if p == MSG_ERRORS.as_mut_ptr() { MESSAGE_KIND = 2 }
        if p == MSG_COMPLETE.as_mut_ptr() { MESSAGE_KIND = 3 }
    }
}
@unchecked
fn print_crlf() {}

EOF

if ! awk '
    /^fn main\(/ { in_main=1 }
    in_main && /run_pass\(1\)/ { pass1=1 }
    pass1 && /\/\/ Outputs:/ { outputs=1; exit }
    pass1 && /fcb_call\(0x10|fcb_call\(0x13|create_output\(/ { bad=1 }
    END { exit !(pass1 && outputs && !bad) }
' "$source"; then
    echo 'error: pass-one error path assumes an output FCB was opened' >&2
    exit 1
fi

extract_function final_count_char
extract_function report_error_count
extract_function write_eof

# Keep the output-finalization statements in main synchronized with this host
# test. Only DOS file creation, output bytes and messages are stubbed.
awk '
    /^fn main\(/ { in_main=1 }
    in_main && /        run_pass\(2\)/ { copy=1 }
    copy {
        if ($0 == "    }") { exit }
        sub(/^        /, "")
        print
    }
' "$source" >"$work/finalization.body"
if ! grep -q '^run_pass(2)' "$work/finalization.body" || ! grep -q '^write_symbol_table()' "$work/finalization.body" || ! grep -q '^report_error_count()' "$work/finalization.body"; then
    echo 'error: failed to extract production finalization statements' >&2
    exit 1
fi
{
    echo '@unchecked'
    echo 'fn finish_outputs() {'
    cat "$work/finalization.body"
    echo '}'
} >>"$work/harness.and"

cat >>"$work/harness.and" <<'EOF'
fn check(value: bool, code: u8) { if !value { std.process.exit(code as! i32) } }
fn main() {
    unsafe {
        ERR_COUNT = 0
        PRN_MODE = 1
        HEX_ENABLED = 1
        finish_outputs()
        check(PASS2_FIXTURE == 1 && ERR_COUNT == 7 && MESSAGE_KIND == 2, 18)
        check(PRN_CLOSED == 1, 1)
        check(DELETE_CALLS == 0 && FILE_CALLS_AFTER_CLOSE == 0, 19)
        check(PRN_LEN > 20, 2)
        check(PRN_BYTES[0] == 13 && PRN_BYTES[1] == 10, 3)
        check(PRN_BYTES[2] == 13 && PRN_BYTES[3] == 10, 4)
        check(PRN_BYTES[4] == 69 && PRN_BYTES[5] == 114, 5)
        check(PRN_BYTES[(PRN_LEN - 3) as usize] == 13 && PRN_BYTES[(PRN_LEN - 2) as usize] == 10, 6)
        check(HEX_EOF_POS > 0, 7)
        check(SUMMARY_POS > 0, 8)
        check(SUMMARY_POS < HEX_EOF_POS, 11)
        check(HEX_EOF_POS < HEX_CLOSE_POS, 12)
        check(HEX_CLOSE_POS < PRN_EOF_POS && PRN_EOF_POS < PRN_CLOSE_POS, 13)
        check(PRN_EOF_COUNT == 1 && PRN_BYTES[(PRN_LEN - 1) as usize] == 26, 9)
        const len_after_close = PRN_LEN
        prn_putc(65)
        check(PRN_LEN == len_after_close, 10)

        EVENT = 0
        PRN_MODE = 2
        PRN_LEN = 0
        PRN_CLOSED = 0
        PRN_EOF_POS = 0
        PRN_EOF_COUNT = 0
        HEX_EOF_POS = 0
        HEX_CLOSE_POS = 0
        PRN_CLOSE_POS = 0
        SUMMARY_POS = 0
        finish_outputs()
        check(PRN_EOF_COUNT == 0 && PRN_CLOSE_POS == 0 && PRN_LEN == 0, 14)

        EVENT = 0
        PRN_MODE = 3
        PRN_LEN = 0
        PRN_CLOSED = 0
        PRN_EOF_POS = 0
        PRN_EOF_COUNT = 0
        HEX_EOF_POS = 0
        HEX_CLOSE_POS = 0
        PRN_CLOSE_POS = 0
        SUMMARY_POS = 0
        finish_outputs()
        check(PRN_EOF_COUNT == 0 && PRN_CLOSE_POS == 0, 15)

        EVENT = 0
        PRN_MODE = 0
        HEX_ENABLED = 0
        PRN_LEN = 0
        PRN_CLOSED = 0
        PRN_EOF_POS = 0
        PRN_EOF_COUNT = 0
        HEX_EOF_POS = 0
        HEX_CLOSE_POS = 0
        PRN_CLOSE_POS = 0
        SUMMARY_POS = 0
        finish_outputs()
        check(PRN_EOF_COUNT == 0 && PRN_CLOSE_POS == 0 && HEX_CLOSE_POS == 0, 16)
        check(PRN_LEN == 0, 17)

        EVENT = 0
        PRN_MODE = 1
        HEX_ENABLED = 1
        OUT_ERROR = 1
        PRN_CLOSED = 0
        DELETE_CALLS = 0
        FILE_CALLS_AFTER_CLOSE = 0
        MESSAGE_KIND = 0
        finish_outputs()
        check(MESSAGE_KIND == 1 && DELETE_CALLS == 2, 20)
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: summary -> HEX Ctrl-Z -> HEX close -> file-only PRN Ctrl-Z -> PRN close; suppressed/device routes have no file terminator or close\n'
