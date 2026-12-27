#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${ASM_CREATION_HOST_WORK:-${TMPDIR:?}/dos125/asm-creation-host-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"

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
static mut REC_LEN: u16 = 9
static mut IN_FCB: [u8; 37] = [0; 37]
static mut HEX_FCB: [u8; 37] = [0; 37]
static mut PRN_FCB: [u8; 37] = [0; 37]
static mut MSG_ERRORS: [u8; 17] = [65,115,115,101,109,98,108,121,32,101,114,114,111,114,115,36,0]
static mut MSG_CREATE: [u8; 28] = [67,97,110,110,111,116,32,99,114,101,97,116,101,32,111,117,116,112,117,116,32,102,105,108,101,36,0,0]
static mut MSG_WRITE: [u8; 24] = [69,114,114,111,114,32,119,114,105,116,105,110,103,32,111,117,116,112,117,116,36,0,0,0]
static mut MSG_COMPLETE: [u8; 20] = [65,115,115,101,109,98,108,121,32,99,111,109,112,108,101,116,101,36,0,0]
static mut FAIL_CREATE: u8 = 0
static mut CREATE_HEX: u16 = 0
static mut CREATE_PRN: u16 = 0
static mut DELETE_HEX: u16 = 0
static mut DELETE_PRN: u16 = 0
static mut WRITE_HEX: u16 = 0
static mut WRITE_PRN: u16 = 0
static mut PASS_TWO: u16 = 0
static mut ERROR_REPORTS: u16 = 0
static mut MESSAGE: u8 = 0
static mut MESSAGE_TEXT: [u8; 32] = [0; 32]
static mut MESSAGE_LEN: u8 = 0

@unchecked
fn reset_source(_fcb: *mut u8, _reclen: u16) {}
@unchecked
fn prepare_output_fcbs(_source: *mut u8) {}
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        const is_hex = fcb == HEX_FCB.as_mut_ptr()
        if ah == 0x16 {
            if is_hex { CREATE_HEX = CREATE_HEX + 1 } else { CREATE_PRN = CREATE_PRN + 1 }
            if (is_hex && FAIL_CREATE == 1) || (!is_hex && FAIL_CREATE == 2) { return 0xFF }
            return 0
        }
        if ah == 0x13 {
            if is_hex { DELETE_HEX = DELETE_HEX + 1 } else { DELETE_PRN = DELETE_PRN + 1 }
            return 0
        }
        if ah == 0x15 {
            if is_hex { WRITE_HEX = WRITE_HEX + 1 } else { WRITE_PRN = WRITE_PRN + 1 }
            return 0
        }
    }
    0
}
@unchecked
fn report_error_count() { unsafe { ERROR_REPORTS = ERROR_REPORTS + 1 } }
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if p == MSG_ERRORS.as_mut_ptr() { MESSAGE = 1 }
        if p == MSG_CREATE.as_mut_ptr() { MESSAGE = 2 }
        if p == MSG_WRITE.as_mut_ptr() { MESSAGE = 3 }
        if p == MSG_COMPLETE.as_mut_ptr() { MESSAGE = 4 }
        MESSAGE_LEN = 0
        while std.ptr.read(p.offset(MESSAGE_LEN as! isize)) != 36 {
            std.ptr.write(MESSAGE_TEXT.as_mut_ptr().offset(MESSAGE_LEN as! isize), std.ptr.read(p.offset(MESSAGE_LEN as! isize)))
            MESSAGE_LEN = MESSAGE_LEN + 1
        }
    }
}
fn message_is(expected: *mut u8, len: u8) -> bool {
    unsafe {
        if MESSAGE_LEN != len { return false }
        var i: u8 = 0
        while i < len {
            if std.ptr.read(MESSAGE_TEXT.as_mut_ptr().offset(i as! isize)) != std.ptr.read(expected.offset(i as! isize)) { return false }
            i = i + 1
        }
        true
    }
}
@unchecked
fn print_crlf() {}
@unchecked
fn run_pass(pass: u16) { if pass == 2 { unsafe { PASS_TWO = PASS_TWO + 1 } } }
@unchecked
fn finalize_outputs() {}

EOF
extract_function create_output
if grep -q '^fn run_output_passes(' "$source"; then
    extract_function run_output_passes
else
    {
        printf '@unchecked
fn run_output_passes() {
    unsafe {
'
        awk '
            !copying && /^[[:space:]]*prepare_output_fcbs\(IN_FCB\.as_mut_ptr\(\)\)/ { copying=1 }
            copying { print }
            copying && /^[[:space:]]*finalize_outputs\(\)$/ { exit }
        ' "$source"
        printf '    }
}

'
    } >>"$work/harness.and"
fi
cat >>"$work/harness.and" <<'EOF'
fn check(ok: bool, code: u8) { if !ok { std.process.exit(code as! i32) } }
fn reset(failure: u8) {
    unsafe {
        FAIL_CREATE = failure
        CREATE_HEX = 0
        CREATE_PRN = 0
        DELETE_HEX = 0
        DELETE_PRN = 0
        WRITE_HEX = 0
        WRITE_PRN = 0
        PASS_TWO = 0
        ERROR_REPORTS = 0
        MESSAGE = 0
        ERR_COUNT = 0
        HEX_ENABLED = 1
        PRN_MODE = 1
        REC_LEN = 9
    }
}
fn main() {
    unsafe {
        reset(0)
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 1 && DELETE_HEX == 0 && DELETE_PRN == 0, 1)
        check(PASS_TWO == 1 && REC_LEN == 0 && MESSAGE == 0, 2)

        reset(1)
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 0 && DELETE_HEX == 0 && DELETE_PRN == 0, 3)
        check(PASS_TWO == 0 && WRITE_HEX == 0 && WRITE_PRN == 0 && REC_LEN == 9 && MESSAGE == 2 && message_is("Cannot create output file".as_ptr() as *mut u8, 25), 4)

        reset(2)
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 1 && DELETE_HEX == 1 && DELETE_PRN == 0, 5)
        check(PASS_TWO == 0 && WRITE_HEX == 0 && WRITE_PRN == 0 && REC_LEN == 9 && MESSAGE == 2 && message_is("Cannot create output file".as_ptr() as *mut u8, 25), 6)

        reset(0)
        HEX_ENABLED = 0
        PRN_MODE = 0
        run_output_passes()
        check(CREATE_HEX == 0 && CREATE_PRN == 0 && PASS_TWO == 1, 7)

        reset(0)
        PRN_MODE = 2
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 0 && PASS_TWO == 1, 8)
        reset(0)
        PRN_MODE = 3
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 0 && PASS_TWO == 1, 9)
        reset(0)
        PRN_MODE = 4
        run_output_passes()
        check(CREATE_HEX == 1 && CREATE_PRN == 0 && PASS_TWO == 1, 10)

        reset(0)
        ERR_COUNT = 2
        run_output_passes()
        check(CREATE_HEX == 0 && CREATE_PRN == 0 && DELETE_HEX == 0 && DELETE_PRN == 0, 11)
        check(PASS_TWO == 0 && REC_LEN == 9 && ERROR_REPORTS == 1 && MESSAGE == 1 && PRN_MODE == 1 && message_is("Assembly errors".as_ptr() as *mut u8, 15), 12)
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: production ASM output-pass sequence; independent HEX/PRN create failures; successful-output-only cleanup; suppressed/device routes; pass-one rejection; no pass two on failure\n'
