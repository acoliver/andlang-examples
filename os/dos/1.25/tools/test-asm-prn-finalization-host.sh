#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${ASM_PRN_FINALIZATION_WORK:-${TMPDIR:?}/dos125/asm-prn-finalization-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"
: >"$work/harness.and"

extract_function() {
    local name="$1"
    if [[ $name == finalize_outputs ]] && ! grep -q '^fn finalize_outputs(' "$source"; then
        printf '@unchecked\nfn finalize_outputs() {\n    unsafe {\n' >>"$work/harness.and"
        awk '
            !copying && /^[[:space:]]*write_symbol_table\(\)$/ { copying=1 }
            copying {
                print
                if ($0 ~ /^[[:space:]]*print_crlf\(\)$/) exit
            }
        ' "$source" >>"$work/harness.and"
        printf '    }\n}\n\n' >>"$work/harness.and"
        return
    fi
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
static mut SYM_CONSOLE: u8 = 0
static mut LISTING_REPLAY: u8 = 0
static mut Y_DATA_LINE: u8 = 0
static mut OUTB: [u8; 1] = [0; 1]
static mut PRN_FCB: [u8; 37] = [0; 37]
static mut HEX_FCB: [u8; 37] = [0; 37]
static mut MSG_WRITE: [u8; 24] = [69,114,114,111,114,32,119,114,105,116,105,110,103,32,111,117,116,112,117,116,36,0,0,0]
static mut MSG_ERRORS: [u8; 17] = [65,115,115,101,109,98,108,121,32,101,114,114,111,114,115,36,0]
static mut MSG_COMPLETE: [u8; 20] = [65,115,115,101,109,98,108,121,32,99,111,109,112,108,101,116,101,36,0,0]
static mut MESSAGE: [u8; 32] = [0; 32]
static mut MESSAGE_LEN: u16 = 0
static mut EVENT: [u16; 256] = [0; 256]
static mut EVENT_LEN: u16 = 0
static mut FAIL_WRITE: u8 = 0
static mut FAIL_CLOSE: u8 = 0
static mut MESSAGE_KIND: u8 = 0
static mut HEX_WRITES: u16 = 0
static mut PRN_WRITES: u16 = 0
static mut HEX_CLOSES: u16 = 0
static mut PRN_CLOSES: u16 = 0
static mut HEX_DELETES: u16 = 0
static mut PRN_DELETES: u16 = 0

@unchecked
fn hex_char(n: u16) -> u8 { if n < 10 { (48 + n) as! u8 } else { (55 + n) as! u8 } }
@unchecked
fn wr(p: *mut u8, off: isize, value: u8) { unsafe { std.ptr.write(p.offset(off), value) } }
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn con_out(_c: u8) {}
@unchecked
fn interrupt21(_ax: u16, _bx: u16, _cx: u16, _dx: u16, _si: u16, _di: u16) -> u16 { 0 }
@unchecked
fn write_symbol_table() { log_event(90) }
@unchecked
fn flush_rec() { log_event(91) }
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if p == MSG_WRITE.as_mut_ptr() { MESSAGE_KIND = 1 }
        if p == MSG_ERRORS.as_mut_ptr() { MESSAGE_KIND = 2 }
        if p == MSG_COMPLETE.as_mut_ptr() { MESSAGE_KIND = 3 }
        MESSAGE_LEN = 0
        while std.ptr.read(p.offset(MESSAGE_LEN as! isize)) != 36 {
            std.ptr.write(MESSAGE.as_mut_ptr().offset(MESSAGE_LEN as! isize), std.ptr.read(p.offset(MESSAGE_LEN as! isize)))
            MESSAGE_LEN = MESSAGE_LEN + 1
        }
    }
}
@unchecked
fn print_crlf() { log_event(92) }
@unchecked
fn log_event(value: u16) {
    unsafe { std.ptr.write(EVENT.as_mut_ptr().offset(EVENT_LEN as! isize), value); EVENT_LEN = EVENT_LEN + 1 }
}
@unchecked
fn event_at(index: u16) -> u16 { unsafe { std.ptr.read(EVENT.as_mut_ptr().offset(index as! isize)) } }
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        const is_hex = fcb == HEX_FCB.as_mut_ptr()
        if ah == 0x15 {
            if is_hex { HEX_WRITES = HEX_WRITES + 1; log_event(100) }
            else { PRN_WRITES = PRN_WRITES + 1; log_event(200) }
            if (is_hex && FAIL_WRITE == 1) || (!is_hex && FAIL_WRITE == 2) { return 0xFF }
            return 0
        }
        if ah == 0x10 {
            if is_hex { HEX_CLOSES = HEX_CLOSES + 1; log_event(101) }
            else { PRN_CLOSES = PRN_CLOSES + 1; log_event(201) }
            if (is_hex && FAIL_CLOSE == 1) || (!is_hex && FAIL_CLOSE == 2) { return 0xFF }
            return 0
        }
        if ah == 0x13 {
            if is_hex { HEX_DELETES = HEX_DELETES + 1; log_event(102) }
            else { PRN_DELETES = PRN_DELETES + 1; log_event(202) }
        }
    }
    0
}

EOF
for function in hex_putc prn_putc hex_put_hex2 hex_put_hex4 prn_put_hex2 prn_put_hex4 prn_put_dec5 final_count_char report_error_count write_eof finalize_outputs; do
    extract_function "$function"
done
cat >>"$work/harness.and" <<'EOF'
fn check(value: bool, code: u8) { if !value { std.process.exit(code as! i32) } }
fn message_equals(expected: *mut u8, len: u16) -> bool {
    unsafe {
        if MESSAGE_LEN != len { return false }
        var i: u16 = 0
        while i < len {
            if std.ptr.read(expected.offset(i as! isize)) != std.ptr.read(MESSAGE.as_mut_ptr().offset(i as! isize)) { return false }
            i = i + 1
        }
        true
    }
}
fn reset(write_error: u8, close_error: u8, assembly_errors: u16) {
    unsafe {
        ERR_COUNT = assembly_errors
        OUT_ERROR = 0
        FAIL_WRITE = write_error
        FAIL_CLOSE = close_error
        MESSAGE_KIND = 0
        EVENT_LEN = 0
        HEX_WRITES = 0
        PRN_WRITES = 0
        HEX_CLOSES = 0
        PRN_CLOSES = 0
        HEX_DELETES = 0
        PRN_DELETES = 0
    }
}
fn main() {
    unsafe {
        HEX_ENABLED = 1
        PRN_MODE = 1
        reset(0, 0, 0)
        finalize_outputs()
        check(OUT_ERROR == 0 && MESSAGE_KIND == 3 && message_equals("Assembly complete".as_ptr() as *mut u8, 17), 1)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 0 && PRN_DELETES == 0, 2)
        check(event_at(0) == 90 && event_at(1) == 91 && HEX_WRITES == 14 && PRN_WRITES > 10, 3)
        check(event_at(EVENT_LEN - 4) == 101 && event_at(EVENT_LEN - 3) == 200 && event_at(EVENT_LEN - 2) == 201 && event_at(EVENT_LEN - 1) == 92, 4)

        reset(1, 0, 0)
        finalize_outputs()
        check(OUT_ERROR == 1 && MESSAGE_KIND == 1 && message_equals("Error writing output".as_ptr() as *mut u8, 20), 5)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 1 && PRN_DELETES == 1, 6)
        check(event_at(EVENT_LEN - 4) == 201 && event_at(EVENT_LEN - 3) == 102 && event_at(EVENT_LEN - 2) == 202 && event_at(EVENT_LEN - 1) == 92, 7)
        check(message_equals("Error writing output".as_ptr() as *mut u8, 20), 18)

        reset(2, 0, 0)
        finalize_outputs()
        check(OUT_ERROR == 1 && MESSAGE_KIND == 1 && message_equals("Error writing output".as_ptr() as *mut u8, 20), 8)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 1 && PRN_DELETES == 1, 9)
        check(event_at(EVENT_LEN - 4) == 201 && event_at(EVENT_LEN - 3) == 102 && event_at(EVENT_LEN - 2) == 202 && event_at(EVENT_LEN - 1) == 92, 20)

        reset(0, 1, 0)
        finalize_outputs()
        check(OUT_ERROR == 1 && MESSAGE_KIND == 1 && message_equals("Error writing output".as_ptr() as *mut u8, 20), 10)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 1 && PRN_DELETES == 1, 11)
        check(event_at(EVENT_LEN - 4) == 201 && event_at(EVENT_LEN - 3) == 102 && event_at(EVENT_LEN - 2) == 202 && event_at(EVENT_LEN - 1) == 92, 21)

        reset(0, 2, 0)
        finalize_outputs()
        check(OUT_ERROR == 1 && MESSAGE_KIND == 1 && message_equals("Error writing output".as_ptr() as *mut u8, 20), 12)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 1 && PRN_DELETES == 1, 13)
        check(event_at(EVENT_LEN - 4) == 201 && event_at(EVENT_LEN - 3) == 102 && event_at(EVENT_LEN - 2) == 202 && event_at(EVENT_LEN - 1) == 92, 22)

        reset(0, 0, 3)
        finalize_outputs()
        check(OUT_ERROR == 0 && MESSAGE_KIND == 2 && message_equals("Assembly errors".as_ptr() as *mut u8, 15), 14)
        check(HEX_CLOSES == 1 && PRN_CLOSES == 1 && HEX_DELETES == 0 && PRN_DELETES == 0, 15)

        PRN_MODE = 2
        reset(0, 0, 0)
        finalize_outputs()
        check(PRN_CLOSES == 0 && PRN_DELETES == 0 && MESSAGE_KIND == 3, 16)
        HEX_ENABLED = 0
        PRN_MODE = 0
        reset(0, 0, 0)
        finalize_outputs()
        check(HEX_CLOSES == 0 && HEX_DELETES == 0 && MESSAGE_KIND == 3, 17)
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: HEX/PRN write and close failures report output error and delete only after both closes; success and assembly errors retain output\n'
