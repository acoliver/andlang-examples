#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${CON_BUFFERED_HOST_WORK:-${TMPDIR:?}/dos125/con-buffered-host-20261230}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"

extract_functions() {
    source=$1
    shift
    awk -v wanted=" $* " '
        /^fn [[:alnum:]_]+\(/ {
            name = $2; sub(/\(.*/, "", name)
            keep = index(wanted, " " name " ") != 0
            line = $0
            depth = gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
            if (keep) print
            next
        }
        depth > 0 {
            line = $0
            depth += gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
            if (keep) print
        }
    ' "$source"
}

cat >"$work/harness.and" <<'EOF'
const DEV_CON: u8 = 0xFF
const ESCCHR: u8 = 27
const CANCEL: u8 = 24
static mut INBUF: [u8; 255] = [0; 255]
static mut CONBUF: [u8; 131] = [0; 131]
static mut CON_LINE_LEN: u16 = 0
static mut CON_LINE_POS: u16 = 0
static mut CON_CTRLZ: bool = false
static mut CARPOS: u8 = 0
static mut PFLAG: u8 = 0
static mut IN_ABORT_FLAG: u8 = 0
static mut KEYBOARD: [u8; 16] = [0; 16]
static mut KEYBOARD_LEN: u16 = 0
static mut KEYBOARD_POS: u16 = 0
static mut OUTPUT: [u8; 64] = [0xA5; 64]
static mut OUTPUT_LEN: u16 = 0
@unchecked
fn bios_in() -> u8 {
    unsafe {
        if KEYBOARD_POS >= KEYBOARD_LEN { return 0 }
        const c = KEYBOARD[KEYBOARD_POS as usize]
        KEYBOARD_POS = KEYBOARD_POS + 1
        c
    }
}
@unchecked
fn bios_out(c: u8) { unsafe { std.ptr.write(OUTPUT.as_mut_ptr().offset(OUTPUT_LEN as! isize), c); OUTPUT_LEN = OUTPUT_LEN + 1 } }
@unchecked
fn bios_print(_c: u8) {}
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, count: u16) {
    unsafe { var i: u16 = 0; while i < count { std.ptr.write(dst.offset(i as! isize), CONBUF[(off + i) as usize]); i = i + 1 } }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, count: u16) {
    unsafe { var i: u16 = 0; while i < count { std.ptr.write(CONBUF.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 } }
}
@unchecked
fn get_ds() -> u16 { 0 }
@unchecked
fn ctrlc() {}
@unchecked
fn off(_p: *mut u8) -> u16 { 0 }
@unchecked
fn check(value: bool, code: u8) {
    if !value { print("FAIL: con buffered input case {code}"); std.process.exit(code as! i32) }
}
@unchecked
fn main() {
    unsafe {
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5)
        KEYBOARD_LEN = 5
        var record: [u8; 4] = [0; 4]
        check(read_con_record(record.as_mut_ptr(), 4) == 0, 1)
        check(record[0] == 65 && record[1] == 66 && record[2] == 67 && record[3] == 13, 2)
        check(KEYBOARD_POS == 4, 4)
        var lf: [u8; 1] = [0; 1]
        check(read_con_record(lf.as_mut_ptr(), 1) == 0 && lf[0] == 10 && KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5, 3)
        check(OUTPUT_LEN == 5, 5)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 13 && OUTPUT[4] == 10, 6)
        check(OUTPUT[5] == 0xA5, 11)

        CON_LINE_LEN = 0; CON_LINE_POS = 0; OUTPUT_LEN = 0; KEYBOARD_POS = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 0x1A); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 13); KEYBOARD_LEN = 2
        var eof_record: [u8; 4] = [9; 4]
        check(read_con_record(eof_record.as_mut_ptr(), 4) == 3, 7)
        check(eof_record[0] == 0x1A && eof_record[1] == 0 && eof_record[2] == 0 && eof_record[3] == 0, 8)
        check(CON_CTRLZ && OUTPUT_LEN == 4, 9)
        check(OUTPUT[0] == 94 && OUTPUT[1] == 90 && OUTPUT[2] == 13 && OUTPUT[3] == 10, 10)
        check(KEYBOARD_POS == 2 && OUTPUT[4] == 0xA5 && OUTPUT[5] == 0xA5, 12)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 4
        var start_backspace: [u8; 4] = [9; 4]
        check(read_con_record(start_backspace.as_mut_ptr(), 3) == 0, 13)
        check(start_backspace[0] == 65 && start_backspace[1] == 13 && start_backspace[2] == 10 && start_backspace[3] == 9, 14)
        check(KEYBOARD_POS == 3 && OUTPUT_LEN == 3 && CON_LINE_LEN == 1 && !CON_CTRLZ, 15)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 10 && OUTPUT[3] == 0xA5, 16)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(6), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(7), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 6
        var corrected: [u8; 4] = [9; 4]
        check(read_con_record(corrected.as_mut_ptr(), 4) == 0, 17)
        check(corrected[0] == 65 && corrected[1] == 67 && corrected[2] == 13 && corrected[3] == 10, 18)
        check(KEYBOARD_POS == 5 && OUTPUT_LEN == 8 && CON_LINE_LEN == 2 && !CON_CTRLZ, 19)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 8 && OUTPUT[3] == 32 && OUTPUT[4] == 8 && OUTPUT[5] == 67 && OUTPUT[6] == 13 && OUTPUT[7] == 10 && OUTPUT[8] == 0xA5, 20)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(6), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(7), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 0x1A); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 5
        var control_corrected: [u8; 4] = [9; 4]
        check(read_con_record(control_corrected.as_mut_ptr(), 3) == 0, 21)
        check(control_corrected[0] == 88 && control_corrected[1] == 13 && control_corrected[2] == 10 && control_corrected[3] == 9, 22)
        check(KEYBOARD_POS == 4 && OUTPUT_LEN == 11 && CON_LINE_LEN == 1 && !CON_CTRLZ, 23)
        check(OUTPUT[0] == 94 && OUTPUT[1] == 90 && OUTPUT[2] == 8 && OUTPUT[3] == 32 && OUTPUT[4] == 8 && OUTPUT[5] == 8 && OUTPUT[6] == 32 && OUTPUT[7] == 8 && OUTPUT[8] == 88 && OUTPUT[9] == 13 && OUTPUT[10] == 10 && OUTPUT[11] == 0xA5, 24)
    }
    print("PASS: buffered CON boundaries, backspace at start, correction, caret-control deletion, EOF, guards, and BIOS echo")
}
EOF

# Compile the production functions and the helpers they call. In particular,
# BIOS input and output are the only substituted endpoints: keyboard bytes are
# scripted at bios_in, and bios_out records the actual production echo path.
extract_functions "$kernel_source" buffered_input read_con_record in_chk in_ con_out buf_out back_mes backstep copy_each find_old esc_copy nl_pad store_line | \
    sed -e 's/std\.x86\.far_copy_from_seg(/far_copy_from_seg(/g' \
        -e 's/std\.x86\.far_copy_to_seg(/far_copy_to_seg(/g' \
        -e 's/std\.x86\.get_ds()/get_ds()/g' \
        -e 's/\.as_ptr()/\.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
