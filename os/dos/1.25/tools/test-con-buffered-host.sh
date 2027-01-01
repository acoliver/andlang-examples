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
static mut OBSERVE_TEMPLATE: bool = false
static mut OBSERVE_AT: u16 = 4
static mut OBSERVED_TEMPLATE: bool = false
static mut OBSERVED_LENGTH: u8 = 0
static mut OBSERVED_FIRST: u8 = 0
static mut OBSERVED_SECOND: u8 = 0
static mut OBSERVED_THIRD: u8 = 0
static mut CON_LINE_LEN: u16 = 0
static mut CON_LINE_POS: u16 = 0
static mut CON_CTRLZ: bool = false
static mut CARPOS: u8 = 0
static mut PFLAG: u8 = 0
static mut IN_ABORT_FLAG: u8 = 0
static mut KEYBOARD: [u8; 32] = [0; 32]
static mut KEYBOARD_LEN: u16 = 0
static mut KEYBOARD_POS: u16 = 0
static mut BIOS_POLL_COUNT: u16 = 0
static mut BIOS_READ_COUNT: u16 = 0
static mut TRACE_ACTIVE: bool = false
static mut TRACE_LEN: u16 = 0
static mut TRACE: [u8; 32] = [0; 32]
static mut REARM_KEYBOARD: u8 = 0
static mut REARM_CHAR: u8 = 0
static mut READ_COL: [u8; 32] = [0; 32]
static mut OUTPUT: [u8; 64] = [0xA5; 64]
static mut PRINTER_OUTPUT: [u8; 16] = [0xA5; 16]
static mut PRINTER_LEN: u16 = 0
static mut PRINTER_READ_AT: u16 = 0
static mut AUX_OUTPUT: [u8; 16] = [0xA5; 16]
static mut AUX_LEN: u16 = 0
static mut AUX_READ_AT: u16 = 0
static mut AUX_INPUT: [u16; 16] = [0xA5A5; 16]
static mut AUX_INPUT_LEN: u16 = 0
static mut AUX_INPUT_POS: u16 = 0
static mut AUX_BIOS_REQUESTS: u16 = 0
static mut AUX_LAST_PORT: u16 = 0xA5A5
static mut CALLER: [u8; 32] = [0xA5; 32]
static mut CALLER_DS: u16 = 0x1234
static mut CALLER_OFF: u16 = 0x0080
static mut USER_SS: u16 = 0x1234
static mut USER_BP: u16 = 0x0064
static mut BLOCK27_DS: u16 = 0
static mut BLOCK27_DX: u16 = 0
static mut USER_CHAR: u8 = 0
static mut OUTPUT_LEN: u16 = 0
struct Regs { ax: u16, bx: u16, cx: u16, dx: u16, si: u16, di: u16, bp: u16, sp: u16 }
@unchecked
fn bios_aux_interrupt(r: *mut Regs) -> u16 {
    unsafe {
        if ((std.ptr.read(r).ax >> 8) & 0xFF) == 2 {
            if std.ptr.read(r).dx != 0 { std.process.exit(97) }
            AUX_BIOS_REQUESTS = AUX_BIOS_REQUESTS + 1
            AUX_LAST_PORT = std.ptr.read(r).dx
            if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 6); TRACE_LEN = TRACE_LEN + 1 }
            if AUX_INPUT_POS >= AUX_INPUT_LEN { std.process.exit(98) }
            const response = AUX_INPUT[AUX_INPUT_POS as usize]
            AUX_INPUT_POS = AUX_INPUT_POS + 1
            std.ptr.write(r, Regs { ax: response, bx: 0, cx: 0, dx: 0, si: 0, di: 0, bp: 0, sp: 0 })
            return 0
        }
        if ((std.ptr.read(r).ax >> 8) & 0xFF) != 1 { std.process.exit(97) }
        AUX_READ_AT = BIOS_READ_COUNT
        if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 5); TRACE_LEN = TRACE_LEN + 1 }
        std.ptr.write(AUX_OUTPUT.as_mut_ptr().offset(AUX_LEN as! isize), (std.ptr.read(r).ax & 0xFF) as! u8)
        AUX_LEN = AUX_LEN + 1
        0
    }
}
@unchecked
fn bios_in() -> u8 {
    unsafe {
        BIOS_READ_COUNT = BIOS_READ_COUNT + 1
        if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 2); TRACE_LEN = TRACE_LEN + 1 }
        if KEYBOARD_POS >= KEYBOARD_LEN {
            if REARM_KEYBOARD == 2 {
                KEYBOARD_POS = 0
                KEYBOARD_LEN = 3
                std.ptr.write(KEYBOARD.as_mut_ptr(), 27)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13)
                REARM_KEYBOARD = 0
            } else if REARM_KEYBOARD == 4 {
                KEYBOARD_POS = 0
                KEYBOARD_LEN = 1
                std.ptr.write(KEYBOARD.as_mut_ptr(), REARM_CHAR)
                REARM_KEYBOARD = 0
            } else { std.process.exit(99) }
        }
        std.ptr.write(READ_COL.as_mut_ptr().offset(KEYBOARD_POS as! isize), CARPOS)
        const c = KEYBOARD[KEYBOARD_POS as usize]
        if OBSERVE_TEMPLATE && KEYBOARD_POS == OBSERVE_AT {
            OBSERVED_TEMPLATE = true
            OBSERVED_LENGTH = CONBUF[1]
            OBSERVED_FIRST = CONBUF[2]
            OBSERVED_SECOND = CONBUF[3]
            OBSERVED_THIRD = CONBUF[4]
        }
        KEYBOARD_POS = KEYBOARD_POS + 1
        c
    }
}
@unchecked
fn bios_stat() -> u8 {
    unsafe {
        BIOS_POLL_COUNT = BIOS_POLL_COUNT + 1
        if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 1); TRACE_LEN = TRACE_LEN + 1 }
        if KEYBOARD_POS < KEYBOARD_LEN { return 0xFF }
        if REARM_KEYBOARD == 4 { return 0xFF }
        if REARM_KEYBOARD == 1 { REARM_KEYBOARD = 2 }
        if REARM_KEYBOARD == 3 { REARM_KEYBOARD = 4 }
        0
    }
}
@unchecked
fn bios_peek() -> u8 {
    unsafe {
        if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 4); TRACE_LEN = TRACE_LEN + 1 }
        if KEYBOARD_POS < KEYBOARD_LEN { KEYBOARD[KEYBOARD_POS as usize] } else { 0 }
    }
}
@unchecked
fn bios_out(c: u8) { unsafe { if TRACE_ACTIVE { std.ptr.write(TRACE.as_mut_ptr().offset(TRACE_LEN as! isize), 3); TRACE_LEN = TRACE_LEN + 1 }; std.ptr.write(OUTPUT.as_mut_ptr().offset(OUTPUT_LEN as! isize), c); OUTPUT_LEN = OUTPUT_LEN + 1 } }
@unchecked
fn bios_print(c: u8) { unsafe { PRINTER_READ_AT = BIOS_READ_COUNT; std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(PRINTER_LEN as! isize), c); PRINTER_LEN = PRINTER_LEN + 1 } }
@unchecked
fn far_copy_from_seg(seg: u16, off: u16, dst: *mut u8, count: u16) {
    unsafe {
        var i: u16 = 0
        while i < count {
            const c = if seg == CALLER_DS { CALLER[(off - CALLER_OFF + i) as usize] } else { CONBUF[(off + i) as usize] }
            std.ptr.write(dst.offset(i as! isize), c)
            i = i + 1
        }
    }
}
@unchecked
fn far_copy_to_seg(seg: u16, off: u16, src: *mut u8, count: u16) {
    unsafe {
        var i: u16 = 0
        while i < count {
            const c = std.ptr.read(src.offset(i as! isize))
            if seg == CALLER_DS { std.ptr.write(CALLER.as_mut_ptr().offset((off - CALLER_OFF + i) as! isize), c) }
            else { std.ptr.write(CONBUF.as_mut_ptr().offset((off + i) as! isize), c) }
            i = i + 1
        }
    }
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
        check(read_con_record(record.as_mut_ptr(), 4) == 4, 1)
        check(record[0] == 65 && record[1] == 66 && record[2] == 67 && record[3] == 13, 2)
        check(KEYBOARD_POS == 4, 4)
        var lf: [u8; 1] = [0; 1]
        check(read_con_record(lf.as_mut_ptr(), 1) == 1 && lf[0] == 10 && KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5, 3)
        check(OUTPUT_LEN == 5, 5)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 13 && OUTPUT[4] == 10, 6)
        check(OUTPUT[5] == 0xA5, 11)

        CON_LINE_LEN = 0; CON_LINE_POS = 0; OUTPUT_LEN = 0; KEYBOARD_POS = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 0x1A); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 13); KEYBOARD_LEN = 2
        var eof_record: [u8; 4] = [9; 4]
        check(read_con_record(eof_record.as_mut_ptr(), 4) == 1, 7)
        check(eof_record[0] == 0x1A && eof_record[1] == 9 && eof_record[2] == 9 && eof_record[3] == 9, 8)
        check(CON_CTRLZ && OUTPUT_LEN == 4, 9)
        check(OUTPUT[0] == 94 && OUTPUT[1] == 90 && OUTPUT[2] == 13 && OUTPUT[3] == 10, 10)
        check(KEYBOARD_POS == 2 && OUTPUT[4] == 0xA5 && OUTPUT[5] == 0xA5, 12)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 4
        var start_backspace: [u8; 4] = [9; 4]
        check(read_con_record(start_backspace.as_mut_ptr(), 3) == 3, 13)
        check(start_backspace[0] == 65 && start_backspace[1] == 13 && start_backspace[2] == 10 && start_backspace[3] == 9, 14)
        check(KEYBOARD_POS == 3 && OUTPUT_LEN == 3 && CON_LINE_LEN == 1 && !CON_CTRLZ, 15)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 10 && OUTPUT[3] == 0xA5, 16)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(6), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(7), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 6
        var corrected: [u8; 4] = [9; 4]
        check(read_con_record(corrected.as_mut_ptr(), 4) == 4, 17)
        check(corrected[0] == 65 && corrected[1] == 67 && corrected[2] == 13 && corrected[3] == 10, 18)
        check(KEYBOARD_POS == 5 && OUTPUT_LEN == 8 && CON_LINE_LEN == 2 && !CON_CTRLZ, 19)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 8 && OUTPUT[3] == 32 && OUTPUT[4] == 8 && OUTPUT[5] == 67 && OUTPUT[6] == 13 && OUTPUT[7] == 10 && OUTPUT[8] == 0xA5, 20)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(4), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(5), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(6), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(7), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 0x1A); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 5
        var control_corrected: [u8; 4] = [9; 4]
        check(read_con_record(control_corrected.as_mut_ptr(), 3) == 3, 21)
        check(control_corrected[0] == 88 && control_corrected[1] == 13 && control_corrected[2] == 10 && control_corrected[3] == 9, 22)
        check(KEYBOARD_POS == 4 && OUTPUT_LEN == 11 && CON_LINE_LEN == 1 && !CON_CTRLZ, 23)
        check(OUTPUT[0] == 94 && OUTPUT[1] == 90 && OUTPUT[2] == 8 && OUTPUT[3] == 32 && OUTPUT[4] == 8 && OUTPUT[5] == 8 && OUTPUT[6] == 32 && OUTPUT[7] == 8 && OUTPUT[8] == 88 && OUTPUT[9] == 13 && OUTPUT[10] == 10 && OUTPUT[11] == 0xA5, 24)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0
        var tab_i: u16 = 0
        while tab_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(tab_i as! isize), 0xA5); tab_i = tab_i + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 5
        var tab_removed: [u8; 4] = [9; 4]
        check(read_con_record(tab_removed.as_mut_ptr(), 3) == 3, 25)
        check(tab_removed[0] == 88 && tab_removed[1] == 13 && tab_removed[2] == 10 && tab_removed[3] == 9, 26)
        check(KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5 && CON_LINE_LEN == 1 && CARPOS == 0, 27)
        check(OUTPUT_LEN == 35 && OUTPUT[0] == 32 && OUTPUT[7] == 32 && OUTPUT[8] == 8 && OUTPUT[9] == 32 && OUTPUT[10] == 8 && OUTPUT[11] == 8 && OUTPUT[12] == 32 && OUTPUT[13] == 8 && OUTPUT[31] == 8 && OUTPUT[32] == 88 && OUTPUT[33] == 13 && OUTPUT[34] == 10 && OUTPUT[35] == 0xA5, 28)

        var col_case: u8 = 3
        while col_case <= 7 {
            KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = col_case
            var oi: u16 = 0
            while oi < 40 { std.ptr.write(OUTPUT.as_mut_ptr().offset(oi as! isize), 0xA5); oi = oi + 1 }
            std.ptr.write(KEYBOARD.as_mut_ptr(), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); KEYBOARD_LEN = 4
            var col_record: [u8; 3] = [0; 3]
            check(read_con_record(col_record.as_mut_ptr(), 3) == 3, 29)
            check(col_record[0] == 88 && col_record[1] == 13 && col_record[2] == 10, 30)
            const width = (8 - col_case) as! u16
            check(KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5 && OUTPUT_LEN == width * 4 + 3 && CARPOS == 0, 31)
            oi = 0
            while oi < width { check(OUTPUT[oi as usize] == 32, 32); oi = oi + 1 }
            while oi < width * 4 {
                const phase = (oi - width) % 3
                check(OUTPUT[oi as usize] == if phase == 0 { 8 } else if phase == 1 { 32 } else { 8 }, 33)
                oi = oi + 1
            }
            check(OUTPUT[oi as usize] == 88 && OUTPUT[(oi + 1) as usize] == 13 && OUTPUT[(oi + 2) as usize] == 10 && OUTPUT[(oi + 3) as usize] == 0xA5, 34)
            col_case = col_case + 4
        }

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0
        var oi2: u16 = 0
        while oi2 < 48 { std.ptr.write(OUTPUT.as_mut_ptr().offset(oi2 as! isize), 0xA5); oi2 = oi2 + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 5
        var prior_tab_record: [u8; 4] = [0; 4]
        check(read_con_record(prior_tab_record.as_mut_ptr(), 4) == 4, 35)
        check(prior_tab_record[0] == 9 && prior_tab_record[1] == 88 && prior_tab_record[2] == 13 && prior_tab_record[3] == 10, 36)
        check(KEYBOARD_POS == 5 && KEYBOARD[5] == 0xA5 && OUTPUT_LEN == 43 && CARPOS == 0, 37)
        oi2 = 0
        while oi2 < 16 { check(OUTPUT[oi2 as usize] == 32, 38); oi2 = oi2 + 1 }
        while oi2 < 40 {
            const phase2 = (oi2 - 16) % 3
            check(OUTPUT[oi2 as usize] == if phase2 == 0 { 8 } else if phase2 == 1 { 32 } else { 8 }, 39)
            oi2 = oi2 + 1
        }
        check(OUTPUT[40] == 88 && OUTPUT[41] == 13 && OUTPUT[42] == 10 && OUTPUT[43] == 0xA5, 40)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0
        oi2 = 0
        while oi2 < 40 { std.ptr.write(OUTPUT.as_mut_ptr().offset(oi2 as! isize), 0xA5); oi2 = oi2 + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 1); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 6
        var control_tab_record: [u8; 4] = [0; 4]
        check(read_con_record(control_tab_record.as_mut_ptr(), 4) == 4, 41)
        check(control_tab_record[0] == 1, 55)
        check(control_tab_record[1] == 88, 56)
        check(control_tab_record[2] == 13, 57)
        check(control_tab_record[3] == 10, 58)
        check(KEYBOARD_POS == 5 && KEYBOARD[5] == 0xA5 && OUTPUT_LEN == 29 && CARPOS == 0, 43)
        check(OUTPUT[0] == 94 && OUTPUT[1] == 65 && OUTPUT[2] == 32, 44)
        oi2 = 3
        while oi2 < 8 { check(OUTPUT[oi2 as usize] == 32, 45); oi2 = oi2 + 1 }
        while oi2 < 26 {
            const phase3 = (oi2 - 8) % 3
            check(OUTPUT[oi2 as usize] == if phase3 == 0 { 8 } else if phase3 == 1 { 32 } else { 8 }, 46)
            oi2 = oi2 + 1
        }
        check(OUTPUT[26] == 88 && OUTPUT[27] == 13 && OUTPUT[28] == 10 && OUTPUT[29] == 0xA5, 47)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0
        oi2 = 0
        while oi2 < 40 { std.ptr.write(OUTPUT.as_mut_ptr().offset(oi2 as! isize), 0xA5); oi2 = oi2 + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 0x1A); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 0xA5); KEYBOARD_LEN = 7
        var embedded_control_tab: [u8; 4] = [0; 4]
        check(read_con_record(embedded_control_tab.as_mut_ptr(), 4) == 4, 48)
        check(embedded_control_tab[0] == 65 && embedded_control_tab[1] == 0x1A && embedded_control_tab[2] == 88 && embedded_control_tab[3] == 13, 49)
        check(KEYBOARD_POS == 6 && KEYBOARD[6] == 0xA5, 55)
        check(OUTPUT_LEN == 25, 56)
        var embedded_lf: [u8; 1] = [0; 1]
        check(read_con_record(embedded_lf.as_mut_ptr(), 1) == 1 && embedded_lf[0] == 10, 57)
        check(KEYBOARD_POS == 6 && OUTPUT_LEN == 26 && CARPOS == 0, 58)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 94 && OUTPUT[2] == 90, 51)
        oi2 = 3
        while oi2 < 8 { check(OUTPUT[oi2 as usize] == 32, 52); oi2 = oi2 + 1 }
        while oi2 < 23 {
            const phase4 = (oi2 - 8) % 3
            check(OUTPUT[oi2 as usize] == if phase4 == 0 { 8 } else if phase4 == 1 { 32 } else { 8 }, 53)
            oi2 = oi2 + 1
        }
        check(OUTPUT[23] == 88 && OUTPUT[24] == 13 && OUTPUT[25] == 10 && OUTPUT[26] == 0xA5, 54)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 6; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var small_i: u16 = 0
        while small_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(small_i as! isize), 0xA5); small_i = small_i + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 0xA5); KEYBOARD_LEN = 6
        std.ptr.write(CONBUF.as_mut_ptr(), 3); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(5), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5)
        buffered_input(0, 0)
        check(CONBUF[0] == 3 && CONBUF[1] == 2 && CONBUF[2] == 65 && CONBUF[3] == 68 && CONBUF[4] == 13, 81)
        check(CON_LINE_LEN == 0 && CON_LINE_POS == 0 && CONBUF[5] == 0xA5 && CONBUF[6] == 0xA5, 82)
        check(KEYBOARD_POS == 6 && KEYBOARD[6] == 0xA5 && OUTPUT_LEN == 8 && CARPOS == 0, 83)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 7 && OUTPUT[3] == 8 && OUTPUT[4] == 32 && OUTPUT[5] == 8 && OUTPUT[6] == 68 && OUTPUT[7] == 13 && OUTPUT[8] == 0xA5, 84)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(3), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 0xA5); KEYBOARD_LEN = 2
        std.ptr.write(CONBUF.as_mut_ptr(), 1); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 0xA5)
        buffered_input(0, 0)
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 0xA5, 86)
        check(CONBUF[0] == 1 && CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 0xA5, 87)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 7 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 88)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(2), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 0xA5); KEYBOARD_LEN = 1
        CON_LINE_LEN = 0; CON_LINE_POS = 0; std.ptr.write(CONBUF.as_mut_ptr(), 0)
        buffered_input(0, 0)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 4, 89)
        check(CONBUF[0] == 0 && CONBUF[1] == 0 && CONBUF[2] == 13, 90)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var edit_i: u16 = 0
        while edit_i < 24 { std.ptr.write(OUTPUT.as_mut_ptr().offset(edit_i as! isize), 0xA5); edit_i = edit_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 79); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 76); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 74); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 78); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 87); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 0xA5); KEYBOARD_LEN = 11
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 78 && CONBUF[3] == 69 && CONBUF[4] == 87 && CONBUF[5] == 13, 91)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 11 && KEYBOARD[11] == 0xA5, 92)
        check(OUTPUT_LEN == 23 && CARPOS == 0, 93)
        check(READ_COL[5] == 5, 99)
        check(OUTPUT[0] == 79 && OUTPUT[1] == 76 && OUTPUT[2] == 68 && OUTPUT[3] == 92 && OUTPUT[4] == 13 && OUTPUT[5] == 10, 94)
        edit_i = 6
        while edit_i < 11 { check(OUTPUT[edit_i as usize] == 32, 95); edit_i = edit_i + 1 }
        check(OUTPUT[11] == 64 && OUTPUT[12] == 13 && OUTPUT[13] == 10, 96)
        edit_i = 14
        while edit_i < 19 { check(OUTPUT[edit_i as usize] == 32, 97); edit_i = edit_i + 1 }
        check(OUTPUT[19] == 78 && OUTPUT[20] == 69 && OUTPUT[21] == 87 && OUTPUT[22] == 13 && OUTPUT[23] == 0xA5, 98)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var escape_i: u16 = 0
        while escape_i < 32 { std.ptr.write(OUTPUT.as_mut_ptr().offset(escape_i as! isize), 0xA5); escape_i = escape_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 79); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 76); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 74); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 0xA5); KEYBOARD_LEN = 10
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 79 && CONBUF[3] == 76 && CONBUF[4] == 68 && CONBUF[5] == 13, 100)
        check(KEYBOARD_POS == 10 && KEYBOARD[10] == 0xA5 && OUTPUT_LEN == 23 && CARPOS == 0, 101)
        check(READ_COL[5] == 5 && READ_COL[7] == 5, 102)
        check(OUTPUT[0] == 79 && OUTPUT[1] == 76 && OUTPUT[2] == 68 && OUTPUT[3] == 64, 103)
        escape_i = 4
        while escape_i < 11 { check(OUTPUT[escape_i as usize] == if escape_i == 4 { 13 } else if escape_i == 5 { 10 } else { 32 }, 104); escape_i = escape_i + 1 }
        check(OUTPUT[11] == 92 && OUTPUT[12] == 13 && OUTPUT[13] == 10, 105)
        escape_i = 14
        while escape_i < 19 { check(OUTPUT[escape_i as usize] == 32, 106); escape_i = escape_i + 1 }
        check(OUTPUT[19] == 79 && OUTPUT[20] == 76 && OUTPUT[21] == 68 && OUTPUT[22] == 13 && OUTPUT[23] == 0xA5, 107)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        escape_i = 0
        while escape_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(escape_i as! isize), 0xA5); escape_i = escape_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 24); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 88 && CONBUF[3] == 13 && CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5, 108)
        check(KEYBOARD_POS == 3 && KEYBOARD[3] == 0xA5 && READ_COL[1] == 5 && OUTPUT_LEN == 10 && CARPOS == 0, 109)
        check(OUTPUT[0] == 92 && OUTPUT[1] == 13 && OUTPUT[2] == 10, 110)
        escape_i = 3
        while escape_i < 8 { check(OUTPUT[escape_i as usize] == 32, 111); escape_i = escape_i + 1 }
        check(OUTPUT[8] == 88 && OUTPUT[9] == 13 && OUTPUT[10] == 0xA5, 112)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        escape_i = 0
        while escape_i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(escape_i as! isize), 0xA5); escape_i = escape_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 82); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 27 && CONBUF[3] == 13, 113)
        check(KEYBOARD_POS == 3 && KEYBOARD[3] == 0xA5 && OUTPUT_LEN == 3 && OUTPUT[0] == 94 && OUTPUT[1] == 91 && OUTPUT[2] == 13 && OUTPUT[3] == 0xA5 && CARPOS == 0, 114)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var copy_i: u16 = 0
        while copy_i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(copy_i as! isize), 0xA5); copy_i = copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 84); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 0xA5); KEYBOARD_LEN = 6
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 65 && CONBUF[5] == 67 && CONBUF[6] == 13, 115)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5, 116)
        check(KEYBOARD_POS == 6 && KEYBOARD[6] == 0xA5 && OUTPUT_LEN == 5 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 65 && OUTPUT[3] == 67 && OUTPUT[4] == 13 && OUTPUT[5] == 0xA5 && CARPOS == 0, 117)
        check(READ_COL[5] == 7, 118)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        copy_i = 0
        while copy_i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(copy_i as! isize), 0xA5); copy_i = copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 87); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 0xA5); KEYBOARD_LEN = 6
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 66 && CONBUF[3] == 67 && CONBUF[4] == 66 && CONBUF[5] == 68 && CONBUF[6] == 13, 119)
        check(CONBUF[7] == 13 && CONBUF[8] == 0xA5 && CONBUF[9] == 0xA5, 120)
        check(KEYBOARD_POS == 6 && KEYBOARD[6] == 0xA5 && OUTPUT_LEN == 5 && OUTPUT[0] == 66 && OUTPUT[1] == 67 && OUTPUT[2] == 66 && OUTPUT[3] == 68 && OUTPUT[4] == 13 && OUTPUT[5] == 0xA5 && CARPOS == 0, 121)
        check(READ_COL[5] == 6, 122)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        copy_i = 0
        while copy_i < 6 { std.ptr.write(OUTPUT.as_mut_ptr().offset(copy_i as! isize), 0xA5); copy_i = copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 84); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 4
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 13, 123)
        check(CONBUF[6] == 0xA5 && CONBUF[7] == 0xA5 && KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5, 124)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 125)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        copy_i = 0
        while copy_i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(copy_i as! isize), 0xA5); copy_i = copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 84); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 4
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 2, 126)
        check(CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 13, 130)
        check(CONBUF[6] == 13 && CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5, 127)
        check(KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5 && OUTPUT_LEN == 3 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 13 && OUTPUT[3] == 0xA5, 128)
        check(READ_COL[2] == 3 && CARPOS == 0, 129)

        unsafe {
            var mode_i: u16 = 0
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0

        mode_i = 0
        while mode_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(mode_i as! isize), 0xA5); mode_i = mode_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 81)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 0xA5); KEYBOARD_LEN = 13
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 5 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 88 && CONBUF[6] == 68 && CONBUF[7] == 13, 131)
        check(CONBUF[8] == 0xA5 && CONBUF[9] == 0xA5 && KEYBOARD_POS == 13 && KEYBOARD[13] == 0xA5, 132)
        check(OUTPUT_LEN == 10 && CARPOS == 0, 133)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 8 && OUTPUT[5] == 32 && OUTPUT[6] == 8 && OUTPUT[7] == 88 && OUTPUT[8] == 68 && OUTPUT[9] == 13 && OUTPUT[10] == 0xA5, 134)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        mode_i = 0
        while mode_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(mode_i as! isize), 0xA5); mode_i = mode_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 0xA5); KEYBOARD_LEN = 7
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 88 && CONBUF[6] == 13, 135)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 7 && KEYBOARD[7] == 0xA5, 136)
        check(OUTPUT_LEN == 9 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 8 && OUTPUT[5] == 32 && OUTPUT[6] == 8 && OUTPUT[7] == 88 && OUTPUT[8] == 13 && OUTPUT[9] == 0xA5 && CARPOS == 0, 137)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        mode_i = 0
        while mode_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(mode_i as! isize), 0xA5); mode_i = mode_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 81)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 0xA5); KEYBOARD_LEN = 10
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 13, 138)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 10 && KEYBOARD[10] == 0xA5, 139)
        check(OUTPUT_LEN == 5 && OUTPUT[0] == 88 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 13 && OUTPUT[5] == 0xA5 && CARPOS == 0, 140)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        mode_i = 0
        while mode_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(mode_i as! isize), 0xA5); mode_i = mode_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 81)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 0xA5); KEYBOARD_LEN = 9
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 88 && CONBUF[6] == 13, 141)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 9 && KEYBOARD[9] == 0xA5, 142)
        check(OUTPUT_LEN == 9 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 8 && OUTPUT[5] == 32 && OUTPUT[6] == 8 && OUTPUT[7] == 88 && OUTPUT[8] == 13 && OUTPUT[9] == 0xA5 && CARPOS == 0, 143)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var template_i: u16 = 0
        while template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 7)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 70); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 71); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 7 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 69 && CONBUF[7] == 70 && CONBUF[8] == 71 && CONBUF[9] == 13, 150)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 3 && KEYBOARD[3] == 0xA5, 151)
        check(OUTPUT_LEN == 8 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 69 && OUTPUT[5] == 70 && OUTPUT[6] == 71 && OUTPUT[7] == 13 && OUTPUT[8] == 0xA5 && CARPOS == 0, 152)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        template_i = 0
        while template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 0); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 68)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5, 153)
        check(KEYBOARD_POS == 3 && OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 154)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        template_i = 0
        while template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 0); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 66 && CONBUF[4] == 67 && KEYBOARD_POS == 3, 155)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 156)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        template_i = 0
        while template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 8)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 70); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 71); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 66 && CONBUF[9] == 13 && KEYBOARD_POS == 3, 157)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 158)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 255)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 0 && CONBUF[2] == 13 && KEYBOARD_POS == 3, 159)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && CARPOS == 0, 160)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 13); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5); KEYBOARD_LEN = 3
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 0 && CONBUF[2] == 13 && CONBUF[3] == 0xA5 && KEYBOARD_POS == 3, 161)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 162)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        std.ptr.write(CONBUF.as_mut_ptr(), 0); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 0xA5); KEYBOARD_LEN = 1
        buffered_input(0, 0)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && OUTPUT_LEN == 0 && CONBUF[0] == 0 && CARPOS == 4, 163)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var break_i: u16 = 0
        while break_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(break_i as! isize), 0xA5); break_i = break_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 80); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 10); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 89); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 0xA5); KEYBOARD_LEN = 12
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 89 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 13, 164)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5, 165)
        check(KEYBOARD_POS == 12 && KEYBOARD[12] == 0xA5 && READ_COL[7] == 6 && READ_COL[8] == 0, 166)
        check(OUTPUT_LEN == 7 && OUTPUT[0] == 88 && OUTPUT[1] == 13 && OUTPUT[2] == 10 && OUTPUT[3] == 89 && OUTPUT[4] == 67 && OUTPUT[5] == 68 && OUTPUT[6] == 13 && OUTPUT[7] == 0xA5, 167)
        check(CARPOS == 0, 168)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var tight_i: u16 = 0
        while tight_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(tight_i as! isize), 0xA5); tight_i = tight_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 5); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 0xA5); KEYBOARD_LEN = 11
        buffered_input(0, 0)
        check(CONBUF[0] == 5 && CONBUF[1] == 4, 169)
        check(CONBUF[2] == 88, 178)
        check(CONBUF[3] == 65, 179)
        check(CONBUF[4] == 66, 180)
        check(CONBUF[5] == 67, 181)
        check(CONBUF[6] == 13, 182)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 11 && KEYBOARD[11] == 0xA5, 170)
        check(READ_COL[2] == 2 && OUTPUT_LEN == 9 && CARPOS == 0, 171)
        check(OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 67, 172)
        check(OUTPUT[4] == 8 && OUTPUT[5] == 32 && OUTPUT[6] == 8 && OUTPUT[7] == 67 && OUTPUT[8] == 13 && OUTPUT[9] == 0xA5, 173)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0
        tight_i = 0
        while tight_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(tight_i as! isize), 0xA5); tight_i = tight_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 4); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 89)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 0xA5); KEYBOARD_LEN = 7
        buffered_input(0, 0)
        check(CONBUF[0] == 4 && CONBUF[1] == 3 && CONBUF[2] == 88 && CONBUF[3] == 89 && CONBUF[4] == 65, 174)
        check(CONBUF[5] == 13 && CONBUF[6] == 0xA5 && CONBUF[7] == 0xA5, 175)
        check(KEYBOARD_POS == 7 && KEYBOARD[7] == 0xA5 && OUTPUT_LEN == 4 && CARPOS == 0, 176)
        check(OUTPUT[0] == 88 && OUTPUT[1] == 89 && OUTPUT[2] == 65 && OUTPUT[3] == 13 && OUTPUT[4] == 0xA5, 177)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        template_i = 0
        while template_i < 32 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 79); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 76); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 74)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 90); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 0xA5); KEYBOARD_LEN = 13
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 79 && CONBUF[4] == 76 && CONBUF[5] == 68 && CONBUF[6] == 13, 183)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5, 184)
        check(KEYBOARD_POS == 13 && KEYBOARD[13] == 0xA5 && READ_COL[7] == 5 && READ_COL[10] == 5, 185)
        check(OUTPUT_LEN == 26 && CARPOS == 0, 186)
        check(OUTPUT[0] == 88 && OUTPUT[1] == 79 && OUTPUT[2] == 76 && OUTPUT[3] == 68 && OUTPUT[4] == 64 && OUTPUT[5] == 13 && OUTPUT[6] == 10, 187)
        template_i = 7
        while template_i < 12 { check(OUTPUT[template_i as usize] == 32, 188); template_i = template_i + 1 }
        check(OUTPUT[12] == 90 && OUTPUT[13] == 92 && OUTPUT[14] == 13 && OUTPUT[15] == 10, 189)
        template_i = 16
        while template_i < 21 { check(OUTPUT[template_i as usize] == 32, 190); template_i = template_i + 1 }
        check(OUTPUT[21] == 88 && OUTPUT[22] == 79 && OUTPUT[23] == 76 && OUTPUT[24] == 68 && OUTPUT[25] == 13 && OUTPUT[26] == 0xA5, 191)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        template_i = 0
        while template_i < 32 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_i as! isize), 0xA5); template_i = template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 74)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 90); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 0xA5); KEYBOARD_LEN = 11
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 13, 192)
        check(CONBUF[7] == 13 && CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 11 && KEYBOARD[11] == 0xA5, 193)
        check(OUTPUT_LEN == 26 && READ_COL[5] == 3 && READ_COL[8] == 3 && CARPOS == 0, 194)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 68 && OUTPUT[4] == 69 && OUTPUT[5] == 8 && OUTPUT[6] == 32 && OUTPUT[7] == 8, 195)
        check(OUTPUT[8] == 64 && OUTPUT[9] == 13 && OUTPUT[10] == 10, 196)
        template_i = 11
        while template_i < 14 { check(OUTPUT[template_i as usize] == 32, 197); template_i = template_i + 1 }
        check(OUTPUT[14] == 90 && OUTPUT[15] == 92 && OUTPUT[16] == 13 && OUTPUT[17] == 10, 198)
        template_i = 18
        while template_i < 21 { check(OUTPUT[template_i as usize] == 32, 199); template_i = template_i + 1 }
        check(OUTPUT[21] == 65 && OUTPUT[22] == 66 && OUTPUT[23] == 67 && OUTPUT[24] == 68 && OUTPUT[25] == 13 && OUTPUT[26] == 0xA5, 200)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var unmatched_i: u16 = 0
        while unmatched_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(unmatched_i as! isize), 0xA5); unmatched_i = unmatched_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 63)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 115)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 0xA5); KEYBOARD_LEN = 7
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 65 && CONBUF[3] == 13, 201)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 7 && KEYBOARD[7] == 0xA5, 202)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 203)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        unmatched_i = 0
        while unmatched_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(unmatched_i as! isize), 0xA5); unmatched_i = unmatched_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 27)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 5
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 65 && CONBUF[3] == 13, 204)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 5 && KEYBOARD[5] == 0xA5, 205)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 206)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        unmatched_i = 0
        while unmatched_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(unmatched_i as! isize), 0xA5); unmatched_i = unmatched_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 82)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 0xA5); KEYBOARD_LEN = 5
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 2 && CONBUF[2] == 27 && CONBUF[3] == 66 && CONBUF[4] == 13, 207)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 5 && KEYBOARD[5] == 0xA5, 208)
        check(OUTPUT_LEN == 4 && OUTPUT[0] == 94 && OUTPUT[1] == 91 && OUTPUT[2] == 66 && OUTPUT[3] == 13 && OUTPUT[4] == 0xA5 && CARPOS == 0, 209)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        unmatched_i = 0
        while unmatched_i < 12 { std.ptr.write(OUTPUT.as_mut_ptr().offset(unmatched_i as! isize), 0xA5); unmatched_i = unmatched_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 82)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 81)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 0xA5); KEYBOARD_LEN = 9
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 27 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 67 && CONBUF[6] == 13, 214)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 9 && KEYBOARD[9] == 0xA5, 215)
        check(OUTPUT_LEN == 6 && OUTPUT[0] == 94 && OUTPUT[1] == 91 && OUTPUT[2] == 65 && OUTPUT[3] == 66 && OUTPUT[4] == 67 && OUTPUT[5] == 13 && OUTPUT[6] == 0xA5 && CARPOS == 0, 216)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        unmatched_i = 0
        while unmatched_i < 14 { std.ptr.write(OUTPUT.as_mut_ptr().offset(unmatched_i as! isize), 0xA5); unmatched_i = unmatched_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 4); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 89)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 82)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 82)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 27)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 0xA5); KEYBOARD_LEN = 10
        buffered_input(0, 0)
        check(CONBUF[0] == 4 && CONBUF[1] == 3 && CONBUF[2] == 88 && CONBUF[3] == 89 && CONBUF[4] == 67 && CONBUF[5] == 13, 217)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 10 && KEYBOARD[10] == 0xA5, 218)
        check(OUTPUT_LEN == 13 && OUTPUT[0] == 88 && OUTPUT[1] == 89 && OUTPUT[2] == 94 && OUTPUT[3] == 91 && OUTPUT[4] == 7 && OUTPUT[5] == 8 && OUTPUT[6] == 32 && OUTPUT[7] == 8 && OUTPUT[8] == 8 && OUTPUT[9] == 32 && OUTPUT[10] == 8 && OUTPUT[11] == 67 && OUTPUT[12] == 13 && OUTPUT[13] == 0xA5 && CARPOS == 0, 219)

        var erase_kind: u8 = 0
        while erase_kind < 3 {
            KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
            var erase_i: u16 = 0
            while erase_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(erase_i as! isize), 0xA5); erase_i = erase_i + 1 }
            std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
            std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
            std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
            std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88)
            if erase_kind == 0 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 127)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); KEYBOARD_LEN = 7
            } else if erase_kind == 1 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 8)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); KEYBOARD_LEN = 7
            } else {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 68)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13); KEYBOARD_LEN = 8
            }
            buffered_input(0, 0)
            check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 66 && CONBUF[3] == 67 && CONBUF[4] == 68 && CONBUF[5] == 13, 210)
            check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == KEYBOARD_LEN, 211)
            check(OUTPUT_LEN == 8 && OUTPUT[0] == 88 && OUTPUT[1] == 8 && OUTPUT[2] == 32 && OUTPUT[3] == 8 && OUTPUT[4] == 66 && OUTPUT[5] == 67 && OUTPUT[6] == 68 && OUTPUT[7] == 13 && OUTPUT[8] == 0xA5, 212)
            check(READ_COL[if erase_kind == 2 { 6 } else { 5 }] == 3 && CARPOS == 0, 213)
            erase_kind = erase_kind + 1
        }

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var edge_i: u16 = 0
        while edge_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(edge_i as! isize), 0xA5); edge_i = edge_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 84)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 67)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 0xA5); KEYBOARD_LEN = 10
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 67 && CONBUF[3] == 13, 220)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 10 && KEYBOARD[10] == 0xA5, 221)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 67 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 222)
        check(READ_COL[6] == 4 && READ_COL[8] == 4, 223)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 6; CON_LINE_LEN = 0; CON_LINE_POS = 0
        edge_i = 0
        while edge_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(edge_i as! isize), 0xA5); edge_i = edge_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 87)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 89)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 0xA5); KEYBOARD_LEN = 13
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 1 && CONBUF[2] == 89 && CONBUF[3] == 13, 224)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 13 && KEYBOARD[13] == 0xA5, 225)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 89 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 226)
        check(READ_COL[8] == 6 && READ_COL[9] == 6 && READ_COL[12] == 7, 227)
        var mode_case: u8 = 0
        while mode_case < 5 {
            KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
            var mode_i: u16 = 0
            while mode_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(mode_i as! isize), 0xA5); mode_i = mode_i + 1 }
            std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
            std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
            std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
            std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80)
            if mode_case == 0 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 83)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13); KEYBOARD_LEN = 8
            } else if mode_case == 1 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13); KEYBOARD_LEN = 8
            } else {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), if mode_case == 2 { 84 } else { 87 })
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), if mode_case == 4 { 90 } else { 66 })
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 13); KEYBOARD_LEN = 9
            }
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(KEYBOARD_LEN as! isize), 0xA5)
            buffered_input(0, 0)
            if mode_case == 0 || mode_case == 2 {
                check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 65 && CONBUF[3] == 88 && CONBUF[4] == 65 && CONBUF[5] == 67 && CONBUF[6] == 13, 230)
                check(OUTPUT_LEN == 5 && OUTPUT[0] == 65 && OUTPUT[1] == 88 && OUTPUT[2] == 65 && OUTPUT[3] == 67 && OUTPUT[4] == 13, 231)
            } else if mode_case == 1 || mode_case == 3 {
                check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 66 && CONBUF[4] == 65 && CONBUF[5] == 67 && CONBUF[6] == 13, 232)
                check(OUTPUT_LEN == 5 && OUTPUT[0] == 88 && OUTPUT[1] == 66 && OUTPUT[2] == 65 && OUTPUT[3] == 67 && OUTPUT[4] == 13, 233)
            } else {
                check(CONBUF[0] == 8 && CONBUF[1] == 5 && CONBUF[2] == 88 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 65 && CONBUF[6] == 67 && CONBUF[7] == 13, 234)
                check(OUTPUT_LEN == 6 && OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 65 && OUTPUT[4] == 67 && OUTPUT[5] == 13, 235)
            }
            check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == KEYBOARD_LEN && KEYBOARD[KEYBOARD_LEN as usize] == 0xA5, 236)
            check(CARPOS == 0 && OUTPUT[OUTPUT_LEN as usize] == 0xA5, 237)
            if mode_case == 0 { check(READ_COL[4] == 4, 238) }
            if mode_case == 1 { check(READ_COL[4] == 3, 239) }
            if mode_case == 2 { check(READ_COL[4] == 3 && READ_COL[5] == 4, 240) }
            if mode_case == 3 || mode_case == 4 { check(READ_COL[4] == 3 && READ_COL[5] == 3, 241) }
            mode_case = mode_case + 1
        }


        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var zero_copy_i: u16 = 0
        while zero_copy_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(zero_copy_i as! isize), 0xA5); zero_copy_i = zero_copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 7); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(15), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(16), 0xA5); KEYBOARD_LEN = 16
        buffered_input(0, 0)
        check(CONBUF[0] == 7 && CONBUF[1] == 6 && CONBUF[2] == 88 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 67 && CONBUF[6] == 68 && CONBUF[7] == 65 && CONBUF[8] == 13, 242)
        check(CONBUF[9] == 0xA5 && KEYBOARD_POS == 16 && KEYBOARD[16] == 0xA5, 243)
        check(OUTPUT_LEN == 11 && OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 67 && OUTPUT[4] == 68 && OUTPUT[5] == 69 && OUTPUT[6] == 8 && OUTPUT[7] == 32 && OUTPUT[8] == 8 && OUTPUT[9] == 65 && OUTPUT[10] == 13 && OUTPUT[11] == 0xA5, 244)
        check(READ_COL[4] == 3 && READ_COL[10] == 9 && CARPOS == 0, 245)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        zero_copy_i = 0
        while zero_copy_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(zero_copy_i as! isize), 0xA5); zero_copy_i = zero_copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 7); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 86); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(15), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(16), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(17), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(18), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(19), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(20), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(21), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(22), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(23), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(24), 0xA5); KEYBOARD_LEN = 24
        buffered_input(0, 0)
        check(CONBUF[0] == 7 && CONBUF[1] == 6 && CONBUF[2] == 88 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 67 && CONBUF[6] == 68 && CONBUF[7] == 69 && CONBUF[8] == 13, 246)
        check(CONBUF[9] == 0xA5 && KEYBOARD_POS == 24 && KEYBOARD[24] == 0xA5, 247)
        check(OUTPUT_LEN == 11 && OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 67 && OUTPUT[4] == 68 && OUTPUT[5] == 69 && OUTPUT[6] == 8 && OUTPUT[7] == 32 && OUTPUT[8] == 8 && OUTPUT[9] == 69 && OUTPUT[10] == 13 && OUTPUT[11] == 0xA5, 248)
        check(READ_COL[10] == 3 && READ_COL[18] == 9 && CARPOS == 0, 249)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        zero_copy_i = 0
        while zero_copy_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(zero_copy_i as! isize), 0xA5); zero_copy_i = zero_copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 7); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(15), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(16), 0xA5); KEYBOARD_LEN = 16
        buffered_input(0, 0)
        check(CONBUF[0] == 7 && CONBUF[1] == 6 && CONBUF[2] == 88 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 67 && CONBUF[6] == 68 && CONBUF[7] == 67 && CONBUF[8] == 13, 250)
        check(CONBUF[9] == 0xA5 && KEYBOARD_POS == 16 && KEYBOARD[16] == 0xA5, 251)
        check(OUTPUT_LEN == 11 && OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 67 && OUTPUT[4] == 68 && OUTPUT[5] == 69 && OUTPUT[6] == 8 && OUTPUT[7] == 32 && OUTPUT[8] == 8 && OUTPUT[9] == 67 && OUTPUT[10] == 13 && OUTPUT[11] == 0xA5, 252)
        check(READ_COL[4] == 3 && READ_COL[10] == 9 && CARPOS == 0, 253)

        var restart_case: u8 = 0
        while restart_case < 3 {
            KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
            var restart_i: u16 = 0
            while restart_i < 32 { std.ptr.write(OUTPUT.as_mut_ptr().offset(restart_i as! isize), 0xA5); restart_i = restart_i + 1 }
            std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
            std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
            std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
            std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
            std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 80)
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 88)
            if restart_case == 0 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 69)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 13); KEYBOARD_LEN = 9
            } else if restart_case == 1 {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 24)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13); KEYBOARD_LEN = 8
            } else {
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 78); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 87)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 74)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 85)
                std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); KEYBOARD_LEN = 11
            }
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(KEYBOARD_LEN as! isize), 0xA5)
            buffered_input(0, 0)
            check(KEYBOARD_POS == KEYBOARD_LEN && KEYBOARD[KEYBOARD_LEN as usize] == 0xA5, 254)
            check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && CARPOS == 0, 255)
            if restart_case < 2 {
                check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 13, 250)
                check(OUTPUT_LEN == 11 && OUTPUT[0] == 88 && OUTPUT[1] == 92 && OUTPUT[2] == 13 && OUTPUT[3] == 10 && OUTPUT[4] == 32 && OUTPUT[5] == 32 && OUTPUT[6] == 88 && OUTPUT[7] == 66 && OUTPUT[8] == 67 && OUTPUT[9] == 68 && OUTPUT[10] == 13 && OUTPUT[11] == 0xA5, 251)
                check(READ_COL[if restart_case == 0 { 5 } else { 4 }] == 2, 252)
            } else {
                check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 88 && CONBUF[3] == 69 && CONBUF[4] == 87 && CONBUF[5] == 13, 253)
                check(OUTPUT_LEN == 12 && OUTPUT[0] == 78 && OUTPUT[1] == 69 && OUTPUT[2] == 87 && OUTPUT[3] == 64 && OUTPUT[4] == 13 && OUTPUT[5] == 10 && OUTPUT[6] == 32 && OUTPUT[7] == 32 && OUTPUT[8] == 88 && OUTPUT[9] == 69 && OUTPUT[10] == 87 && OUTPUT[11] == 13 && OUTPUT[12] == 0xA5, 254)
                check(READ_COL[7] == 2, 255)
            }
            restart_case = restart_case + 1
        }
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var ctrl_f_i: u16 = 0
        while ctrl_f_i < 20 { std.ptr.write(OUTPUT.as_mut_ptr().offset(ctrl_f_i as! isize), 0xA5); ctrl_f_i = ctrl_f_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 6); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 80); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 6); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 0xA5); KEYBOARD_LEN = 8
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 65 && CONBUF[4] == 66 && CONBUF[5] == 67 && CONBUF[6] == 13, 200)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 8 && KEYBOARD[8] == 0xA5 && READ_COL[0] == 4 && READ_COL[3] == 4, 201)
        check(OUTPUT_LEN == 5 && OUTPUT[0] == 88 && OUTPUT[1] == 65 && OUTPUT[2] == 66 && OUTPUT[3] == 67 && OUTPUT[4] == 13 && OUTPUT[5] == 0xA5 && CARPOS == 0, 202)
        check(CON_LINE_LEN == 0 && CON_LINE_POS == 0, 203)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var full_i: u16 = 0
        while full_i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(full_i as! isize), 0xA5); full_i = full_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 2); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 0)
        std.ptr.write(CONBUF.as_mut_ptr().offset(4), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 6); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 6); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 4
        buffered_input(0, 0)
        check(CONBUF[0] == 2 && CONBUF[1] == 1 && CONBUF[2] == 65 && CONBUF[3] == 13, 204)
        check(CONBUF[4] == 0xA5 && CONBUF[5] == 0xA5 && KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5 && READ_COL[0] == 5 && READ_COL[2] == 6, 205)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 0xA5 && CARPOS == 0, 206)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 2; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var delimiter_i: u16 = 0
        while delimiter_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(delimiter_i as! isize), 0xA5); delimiter_i = delimiter_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 5)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 6); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 84); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 6); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 0xA5); KEYBOARD_LEN = 4
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 2, 207)
        check(CONBUF[2] == 65 && CONBUF[3] == 66 && CONBUF[4] == 13, 211)
        check(CONBUF[5] == 67 && CONBUF[6] == 68 && CONBUF[7] == 13 && CONBUF[8] == 0xA5, 208)
        check(KEYBOARD_POS == 4 && KEYBOARD[4] == 0xA5 && READ_COL[2] == 2, 209)
        check(OUTPUT_LEN == 3 && OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 13 && OUTPUT[3] == 0xA5 && CARPOS == 0, 210)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var newline_cancel_i: u16 = 0
        while newline_cancel_i < 32 { std.ptr.write(OUTPUT.as_mut_ptr().offset(newline_cancel_i as! isize), 0xA5); newline_cancel_i = newline_cancel_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 79); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 76); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 10); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 9); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 8); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 88)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 0xA5); KEYBOARD_LEN = 11
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 88 && CONBUF[3] == 76 && CONBUF[4] == 68 && CONBUF[5] == 13, 110)
        check(CONBUF[6] == 0xA5 && CONBUF[9] == 0xA5 && CONBUF[10] == 0xA5, 111)
        check(KEYBOARD_POS == 11 && KEYBOARD[11] == 0xA5 && OUTPUT_LEN == 28 && CARPOS == 0, 112)
        check(READ_COL[0] == 5 && READ_COL[1] == 6 && READ_COL[2] == 0 && READ_COL[5] == 5 && READ_COL[6] == 8 && READ_COL[7] == 5, 113)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 13 && OUTPUT[2] == 10 && OUTPUT[3] == 66 && OUTPUT[4] == 92 && OUTPUT[5] == 13 && OUTPUT[6] == 10, 114)
        newline_cancel_i = 7
        while newline_cancel_i < 15 { check(OUTPUT[newline_cancel_i as usize] == 32, 115); newline_cancel_i = newline_cancel_i + 1 }
        newline_cancel_i = 15
        while newline_cancel_i < 24 {
            const erase_phase = (newline_cancel_i - 15) % 3
            check(OUTPUT[newline_cancel_i as usize] == if erase_phase == 0 { 8 } else if erase_phase == 1 { 32 } else { 8 }, 116)
            newline_cancel_i = newline_cancel_i + 1
        }
        check(OUTPUT[24] == 88 && OUTPUT[25] == 76 && OUTPUT[26] == 68 && OUTPUT[27] == 13 && OUTPUT[28] == 0xA5, 117)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var full_template_i: u16 = 0
        while full_template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(full_template_i as! isize), 0xA5); full_template_i = full_template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 7)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 70); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 71); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 49); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 50); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 51); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 52); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 53); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 54); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 55)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(15), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(16), 0xA5); KEYBOARD_LEN = 16
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 7 && CONBUF[2] == 49 && CONBUF[3] == 50 && CONBUF[4] == 51 && CONBUF[5] == 52 && CONBUF[6] == 53 && CONBUF[7] == 54 && CONBUF[8] == 66 && CONBUF[9] == 13, 212)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 16 && KEYBOARD[16] == 0xA5, 213)
        check(OUTPUT_LEN == 13 && OUTPUT[0] == 49 && OUTPUT[1] == 50 && OUTPUT[2] == 51 && OUTPUT[3] == 52 && OUTPUT[4] == 53 && OUTPUT[5] == 54 && OUTPUT[6] == 55 && OUTPUT[7] == 7 && OUTPUT[8] == 8 && OUTPUT[9] == 32 && OUTPUT[10] == 8 && OUTPUT[11] == 66 && OUTPUT[12] == 13 && OUTPUT[13] == 0xA5 && CARPOS == 0, 214)
        check(READ_COL[11] == 11, 215)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        full_template_i = 0
        while full_template_i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(full_template_i as! isize), 0xA5); full_template_i = full_template_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 7)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 69); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 70); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 71); std.ptr.write(CONBUF.as_mut_ptr().offset(9), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(10), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(11), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 49); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 50); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 51); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 52); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 53); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 54); std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 55)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 81)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(15), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(16), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(17), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(18), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(19), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(20), 0xA5); KEYBOARD_LEN = 20
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 7 && CONBUF[2] == 49 && CONBUF[3] == 50 && CONBUF[4] == 51 && CONBUF[5] == 52 && CONBUF[6] == 53 && CONBUF[7] == 54 && CONBUF[8] == 66 && CONBUF[9] == 13, 216)
        check(CONBUF[10] == 0xA5 && CONBUF[11] == 0xA5 && KEYBOARD_POS == 20 && KEYBOARD[20] == 0xA5, 217)
        check(OUTPUT_LEN == 13 && OUTPUT[0] == 49 && OUTPUT[1] == 50 && OUTPUT[2] == 51 && OUTPUT[3] == 52 && OUTPUT[4] == 53 && OUTPUT[5] == 54 && OUTPUT[6] == 55 && OUTPUT[7] == 7 && OUTPUT[8] == 8 && OUTPUT[9] == 32 && OUTPUT[10] == 8 && OUTPUT[11] == 66 && OUTPUT[12] == 13 && OUTPUT[13] == 0xA5 && CARPOS == 0, 218)
        check(READ_COL[15] == 11 && READ_COL[16] == 11, 219)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var template_copy_i: u16 = 0
        while template_copy_i < 20 { std.ptr.write(OUTPUT.as_mut_ptr().offset(template_copy_i as! isize), 0xA5); template_copy_i = template_copy_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 9); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 6); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 83)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 0xA5); KEYBOARD_LEN = 13
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 3, 220)
        check(CONBUF[2] == 9 && CONBUF[3] == 6 && CONBUF[4] == 66 && CONBUF[5] == 13, 221)
        check(CONBUF[6] == 13 && CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5, 222)
        check(KEYBOARD_POS == 13 && KEYBOARD[13] == 0xA5 && CARPOS == 0, 223)
        check(READ_COL[0] == 3 && READ_COL[1] == 3 && READ_COL[2] == 3 && READ_COL[3] == 3, 224)
        check(READ_COL[4] == 8 && READ_COL[5] == 3 && READ_COL[6] == 3, 225)
        check(READ_COL[7] == 8 && READ_COL[8] == 8 && READ_COL[9] == 10, 226)
        check(READ_COL[10] == 8 && READ_COL[11] == 8 && READ_COL[12] == 11, 227)
        check(OUTPUT_LEN == 37, 228)
        template_copy_i = 0
        while template_copy_i < 5 { check(OUTPUT[template_copy_i as usize] == 32, 229); template_copy_i = template_copy_i + 1 }
        template_copy_i = 5
        while template_copy_i < 20 {
            const tab_erase_phase = (template_copy_i - 5) % 3
            check(OUTPUT[template_copy_i as usize] == if tab_erase_phase == 0 { 8 } else if tab_erase_phase == 1 { 32 } else { 8 }, 230)
            template_copy_i = template_copy_i + 1
        }
        template_copy_i = 20
        while template_copy_i < 25 { check(OUTPUT[template_copy_i as usize] == 32, 231); template_copy_i = template_copy_i + 1 }
        check(OUTPUT[25] == 94 && OUTPUT[26] == 70, 232)
        check(OUTPUT[27] == 8 && OUTPUT[28] == 32 && OUTPUT[29] == 8 && OUTPUT[30] == 8 && OUTPUT[31] == 32 && OUTPUT[32] == 8, 233)
        check(OUTPUT[33] == 94 && OUTPUT[34] == 70 && OUTPUT[35] == 66 && OUTPUT[36] == 13 && OUTPUT[37] == 0xA5, 234)


        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 3; CON_LINE_LEN = 0; CON_LINE_POS = 0
        var full_cancel_i: u16 = 0
        while full_cancel_i < 24 { std.ptr.write(OUTPUT.as_mut_ptr().offset(full_cancel_i as! isize), 0xA5); full_cancel_i = full_cancel_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 5); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 4)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 65); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 66); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 67); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(6), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(8), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 86)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 80)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 87); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 89); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 90)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(12), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(13), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(14), 0xA5); KEYBOARD_LEN = 14
        buffered_input(0, 0)
        check(CONBUF[0] == 5 && CONBUF[1] == 4 && CONBUF[2] == 88 && CONBUF[3] == 66 && CONBUF[4] == 67 && CONBUF[5] == 68 && CONBUF[6] == 13, 186)
        check(CONBUF[7] == 0xA5 && CONBUF[8] == 0xA5 && KEYBOARD_POS == 14 && KEYBOARD[14] == 0xA5, 187)
        check(OUTPUT_LEN == 15 && OUTPUT[0] == 87 && OUTPUT[1] == 88 && OUTPUT[2] == 89 && OUTPUT[3] == 90 && OUTPUT[4] == 92 && OUTPUT[5] == 13 && OUTPUT[6] == 10, 188)
        full_cancel_i = 7
        while full_cancel_i < 10 { check(OUTPUT[full_cancel_i as usize] == 32, 189); full_cancel_i = full_cancel_i + 1 }
        check(OUTPUT[10] == 88 && OUTPUT[11] == 66 && OUTPUT[12] == 67 && OUTPUT[13] == 68 && OUTPUT[14] == 13 && OUTPUT[15] == 0xA5, 190)
        check(READ_COL[9] == 7 && READ_COL[10] == 3 && READ_COL[13] == 7 && CARPOS == 0, 191)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        OBSERVE_TEMPLATE = true; OBSERVED_TEMPLATE = false
        var empty_edit_i: u16 = 0
        while empty_edit_i < 24 { std.ptr.write(OUTPUT.as_mut_ptr().offset(empty_edit_i as! isize), 0xA5); empty_edit_i = empty_edit_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 79); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 76); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 74)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 78); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 87); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 0xA5); KEYBOARD_LEN = 10
        buffered_input(0, 0)
        check(OBSERVED_TEMPLATE, 192)
        check(OBSERVED_LENGTH == 0, 205)
        check(OBSERVED_FIRST == 13, 206)
        check(OBSERVED_SECOND == 76, 207)
        check(OBSERVED_THIRD == 68, 208)
        check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 78 && CONBUF[3] == 69 && CONBUF[4] == 87 && CONBUF[5] == 13, 193)
        check(CONBUF[6] == 0xA5 && CONBUF[7] == 0xA5 && KEYBOARD_POS == 10 && KEYBOARD[10] == 0xA5, 194)
        check(OUTPUT_LEN == 15 && CARPOS == 0 && READ_COL[4] == 4, 195)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 8 && OUTPUT[2] == 32 && OUTPUT[3] == 8 && OUTPUT[4] == 64 && OUTPUT[5] == 13 && OUTPUT[6] == 10, 196)
        empty_edit_i = 7
        while empty_edit_i < 11 { check(OUTPUT[empty_edit_i as usize] == 32, 197); empty_edit_i = empty_edit_i + 1 }
        check(OUTPUT[11] == 78 && OUTPUT[12] == 69 && OUTPUT[13] == 87 && OUTPUT[14] == 13 && OUTPUT[15] == 0xA5, 198)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 4; CON_LINE_LEN = 0; CON_LINE_POS = 0
        OBSERVE_TEMPLATE = false; OBSERVED_TEMPLATE = false
        empty_edit_i = 0
        while empty_edit_i < 24 { std.ptr.write(OUTPUT.as_mut_ptr().offset(empty_edit_i as! isize), 0xA5); empty_edit_i = empty_edit_i + 1 }
        std.ptr.write(CONBUF.as_mut_ptr(), 8); std.ptr.write(CONBUF.as_mut_ptr().offset(1), 3)
        std.ptr.write(CONBUF.as_mut_ptr().offset(2), 79); std.ptr.write(CONBUF.as_mut_ptr().offset(3), 76); std.ptr.write(CONBUF.as_mut_ptr().offset(4), 68); std.ptr.write(CONBUF.as_mut_ptr().offset(5), 13)
        std.ptr.write(CONBUF.as_mut_ptr().offset(6), 0xA5); std.ptr.write(CONBUF.as_mut_ptr().offset(7), 0xA5)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 8)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 69)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 0xA5); KEYBOARD_LEN = 7
        buffered_input(0, 0)
        check(CONBUF[0] == 8 && CONBUF[1] == 3 && CONBUF[2] == 79 && CONBUF[3] == 76 && CONBUF[4] == 68 && CONBUF[5] == 13, 199)
        check(CONBUF[6] == 0xA5 && CONBUF[7] == 0xA5 && KEYBOARD_POS == 7 && KEYBOARD[7] == 0xA5, 200)
        check(OUTPUT_LEN == 15 && CARPOS == 0 && READ_COL[4] == 4, 201)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 8 && OUTPUT[2] == 32 && OUTPUT[3] == 8 && OUTPUT[4] == 92 && OUTPUT[5] == 13 && OUTPUT[6] == 10, 202)
        empty_edit_i = 7
        while empty_edit_i < 11 { check(OUTPUT[empty_edit_i as usize] == 32, 203); empty_edit_i = empty_edit_i + 1 }
        check(OUTPUT[11] == 79 && OUTPUT[12] == 76 && OUTPUT[13] == 68 && OUTPUT[14] == 13 && OUTPUT[15] == 0xA5, 204)
        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0
        OBSERVE_TEMPLATE = true; OBSERVE_AT = 4; OBSERVED_TEMPLATE = false
        var reuse_i: u16 = 0
        while reuse_i < 24 { std.ptr.write(OUTPUT.as_mut_ptr().offset(reuse_i as! isize), 0xA5); reuse_i = reuse_i + 1 }
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(5), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(6), 68); std.ptr.write(KEYBOARD.as_mut_ptr().offset(7), 13)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(8), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(9), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(10), 13); std.ptr.write(KEYBOARD.as_mut_ptr().offset(11), 0xA5); KEYBOARD_LEN = 11
        var first_record: [u8; 6] = [0xA5; 6]
        check(read_con_record(first_record.as_mut_ptr(), 4) == 4, 242)
        check(first_record[0] == 65 && first_record[1] == 66 && first_record[2] == 67 && first_record[3] == 13 && first_record[4] == 0xA5 && first_record[5] == 0xA5, 243)
        check(KEYBOARD_POS == 4 && CON_LINE_LEN == 3 && CON_LINE_POS == 4 && OUTPUT_LEN == 4, 244)
        var split_lf: [u8; 3] = [0xA5; 3]
        check(read_con_record(split_lf.as_mut_ptr(), 1) == 1 && split_lf[0] == 10 && split_lf[1] == 0xA5 && split_lf[2] == 0xA5, 245)
        check(KEYBOARD_POS == 4 && CON_LINE_POS == 5 && OUTPUT_LEN == 5 && OUTPUT[4] == 10, 246)
        OBSERVE_AT = 4; OBSERVED_TEMPLATE = false
        var edited_record: [u8; 6] = [0xA5; 6]
        check(read_con_record(edited_record.as_mut_ptr(), 5) == 5, 247)
        check(OBSERVED_TEMPLATE && OBSERVED_LENGTH == 3 && OBSERVED_FIRST == 65 && OBSERVED_SECOND == 66 && OBSERVED_THIRD == 67, 248)
        check(edited_record[0] == 65 && edited_record[1] == 66 && edited_record[2] == 67 && edited_record[3] == 68 && edited_record[4] == 13 && edited_record[5] == 0xA5, 249)
        check(KEYBOARD_POS == 8 && CON_LINE_LEN == 4 && CON_LINE_POS == 5 && OUTPUT_LEN == 10, 250)
        check(read_con_record(split_lf.as_mut_ptr(), 1) == 1 && split_lf[0] == 10 && KEYBOARD_POS == 8 && CON_LINE_POS == 6 && OUTPUT_LEN == 11, 251)
        OBSERVE_AT = 8; OBSERVED_TEMPLATE = false
        var recalled_record: [u8; 6] = [0xA5; 6]
        check(read_con_record(recalled_record.as_mut_ptr(), 5) == 5, 252)
        check(OBSERVED_TEMPLATE && OBSERVED_LENGTH == 4 && OBSERVED_FIRST == 65 && OBSERVED_SECOND == 66 && OBSERVED_THIRD == 67, 253)
        check(recalled_record[0] == 65 && recalled_record[1] == 66 && recalled_record[2] == 67 && recalled_record[3] == 68 && recalled_record[4] == 13 && recalled_record[5] == 0xA5, 254)
        check(KEYBOARD_POS == 11 && CON_LINE_LEN == 4 && CON_LINE_POS == 5 && OUTPUT_LEN == 16 && KEYBOARD[11] == 0xA5, 255)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 13 && OUTPUT[4] == 10, 241)
        check(OUTPUT[5] == 65 && OUTPUT[6] == 66 && OUTPUT[7] == 67 && OUTPUT[8] == 68 && OUTPUT[9] == 13 && OUTPUT[10] == 10, 242)
        check(OUTPUT[11] == 65 && OUTPUT[12] == 66 && OUTPUT[13] == 67 && OUTPUT[14] == 68 && OUTPUT[15] == 13 && OUTPUT[16] == 0xA5, 243)


    }
        dispatch_buffered_check()
        punch_output_checks()
        aux_input_checks()
        string_output_checks()
    }

    print("PASS: buffered CON boundaries, physical Ctrl-F ignore in overwrite/insert mode and at full capacity, literal Ctrl-F ESC/T delimiter through FINDOLD, zero-byte ESC/S and ESC/U insert-mode reset at full capacity and exhausted template, ESC/V no-copy mode control, ESC/R overwrite/insert template position and ESC/U copies, ESC/S and ESC/T reset insert mode, ESC/V and ESC/W preserve it, missing-delimiter insert mode, capacity BEL and backspace, full-capacity rejected-byte cursor preservation in insert/overwrite modes, prior-template copy at capacity, ESC/S tab and Ctrl-F template copy, BAKTAB/control Backspace and ESC/U recall, Escape copy/skip and insert/overwrite transitions, physical newline retention, raw DEL, BS and ESC/D template backspace, cancel/re-edit, saved edited template recall and shortening, empty ESC/J zero-length template versus ESC/E preservation with ESC/U, insert-mode reset across ESC/E, Ctrl-X and ESC/J restart, full-buffer ESC/E cancellation with template preservation and no BEL, caret-control tab deletion, embedded Ctrl-Z data, unknown and lowercase Escape suffixes, repeated Escape, zero/one-remaining ESC/T and ESC/W delimiter consumption, EOF, guards, and BIOS echo, consecutive read_con_record template persistence across split CR/LF, ESC/U recall without reseeding, changed-template recall, DTA and output guards, AH=06h direct and AH=0Ch redispatched printable/tab byte output, AH=02h printable/TAB/CR/LF/BS exact output and AL/column/keyboard/guard checks, Ctrl-S status polling and output pause/resume with exact AX, BIOS event order, Ctrl-P set and Ctrl-N disable behavior across AH=01h/08h versus raw AH=07h, repeated Ctrl-P, exact AX, key sentinels, display/printer output and persistence, Ctrl-P status resume, queued ordinary sentinel and guards, AH=03h AUX input for printable, NUL and high-bit bytes with exact AX, ordinary-key retention, Ctrl-S/P/N resume ordering, scripted BIOS timeouts with ignored payload, two AH=2 retries, exact STATCHK/AUX counts, bounded response exhaustion, PFLAG and untouched output/cursor; AH=04h raw AUX output for printable, TAB and high-bit bytes with PFLAG clear/set, exact AX and AUX bytes, pending-key retention, Ctrl-S/P/N resume order and untouched display/cursor/printer; AH=05h direct printer output of printable and TAB bytes regardless of PFLAG, exact BIOSPRINT bytes, unchanged display/cursor and pending keyboard, status-poll/read counts, and AH=02h display/TAB equivalence with printer echo on/off; AH=09h dollar-terminated output with DS:DX, controls, TAB, CR/LF, printer echo, AX and guards")
}
EOF

# Compile the production functions and helpers they call. BIOS status, peek,
# read and output plus segmented-memory copies are the adapters; the console
# dispatch and Ctrl-S logic remain production code.
extract_functions "$kernel_source" buffered_input read_con_record in_chk in_ statchk con_out str_out raw_console buf_out back_mes backstep copy_each find_old esc_copy nl_pad store_line aux_out aux_in | \
    sed -e 's/std\.x86\.far_copy_from_seg(/far_copy_from_seg(/g' \
        -e 's/std\.x86\.far_copy_to_seg(/far_copy_to_seg(/g' \
        -e 's/std\.x86\.get_ds()/get_ds()/g' \
        -e 's/std\.x86\.interrupt(0x14, rp)/bios_aux_interrupt(rp)/g' \
        -e 's/\.as_ptr()/\.as_mut_ptr()/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
struct Intpack {
    ds: u16
    dx: u16
    ax: u16
}
@unchecked
fn production_raw_output(r: Intpack, fn_num: u8) -> u16 {
EOF
awk '
    /^fn dispatch21/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 6 {") {
        print "if fn_num == 6 {"
        getline
        print
        print "}"
        exit
    }
' "$kernel_source" >>"$work/harness.and"
printf '    0
}
' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_con_output(r: Intpack) -> u16 {
EOF
awk '
    index($0, "} else if fn_num == 2 {") { active = 1; next }
    active && index($0, "} else if fn_num == 3 {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_string_dispatch(r: Intpack, fn_num: u8) -> u16 {
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 9 || fn_num == 10 {") {
        print "if fn_num == 9 || fn_num == 10 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 0x0F {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_console_status(fn_num: u8) -> u16 {
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 0x0B {") {
        print "if fn_num == 0x0B {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 7 || fn_num == 8 {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_conin(fn_num: u8) -> u16 {
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 1 {") {
        print "if fn_num == 1 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 6 {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_direct_input(fn_num: u8) -> u16 {
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 7 || fn_num == 8 {") {
        print "if fn_num == 7 || fn_num == 8 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 0x0D {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_list_output(r: Intpack) -> u16 {
    const fn_num: u8 = 5
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 5 {") {
        print "if fn_num == 5 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 0x2E {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_aux_input(r: Intpack) -> u16 {
    const fn_num: u8 = 3
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 3 {") {
        print "if fn_num == 3 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 4 {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn production_punch_output(r: Intpack) -> u16 {
    const fn_num: u8 = 4
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "} else if fn_num == 4 {") {
        print "if fn_num == 4 {"
        active = 1
        next
    }
    active && index($0, "} else if fn_num == 5 {") { print "}"; exit }
    active { print }
' "$kernel_source" >>"$work/harness.and"
printf '    0\n}\n' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn dispatch_buffered(r: Intpack) -> u16 {

    var fn_num = ((r.ax >> 8) & 0xFF) as! u8
EOF
awk '
    /^fn dispatch21\(/ { in_dispatch = 1 }
    in_dispatch && index($0, "if fn_num == 0x0C {") { active = 1 }
    active {
        print
        line = $0
        depth += gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
        if (depth == 0) exit
    }
' "$kernel_source" >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
    if fn_num == 1 {
        return (r.ax & 0xFF00) | (production_conin(fn_num) & 0xFF)
    } else if fn_num == 2 {
        return (r.ax & 0xFF00) | production_con_output(r)
    } else if fn_num == 3 {
        return (r.ax & 0xFF00) | production_aux_input(r)
    } else if fn_num == 4 {
        return (r.ax & 0xFF00) | production_punch_output(r)
    } else if fn_num == 5 {
        return (r.ax & 0xFF00) | production_list_output(r)
    } else if fn_num == 6 {
        return (r.ax & 0xFF00) | production_raw_output(r, fn_num)
    } else if fn_num == 0x0B {
        return (r.ax & 0xFF00) | production_console_status(fn_num)
    } else if fn_num == 7 || fn_num == 8 {
        return (r.ax & 0xFF00) | (production_direct_input(fn_num) & 0xFF)
    } else if fn_num == 9 || fn_num == 10 {
        return production_string_dispatch(r, fn_num)
    }
    0
}
EOF
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn aux_input_checks() {
    unsafe {
        var byte_case: u8 = 0
        while byte_case < 3 {
            KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; PRINTER_LEN = 0; AUX_INPUT_POS = 0; AUX_INPUT_LEN = 1
            BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
            CARPOS = 6; PFLAG = 1
            std.ptr.write(AUX_INPUT.as_mut_ptr(), 0x6000 | (if byte_case == 0 { 65 } else if byte_case == 1 { 0 } else { 0xE1 }) as! u16)
            std.ptr.write(KEYBOARD.as_mut_ptr(), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 67)
            std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
            const byte = AUX_INPUT[0] & 0xFF
            check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00A7, ax: 0x03C5 }) == (0x0300 | byte), 140)
            TRACE_ACTIVE = false
            check(AUX_INPUT_POS == 1 && AUX_INPUT[1] == 0xA5A5, 141)
            check(BIOS_POLL_COUNT == 1, 142)
            check(BIOS_READ_COUNT == 0, 151)
            check(TRACE_LEN == 3, 152)
            check(TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 6, 153)
            check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5, 143)
            check(CARPOS == 6 && PFLAG == 1 && KEYBOARD_POS == 0 && KEYBOARD[0] == 66 && KEYBOARD[1] == 67, 144)
            byte_case = byte_case + 1
        }
        var timeout_case: u8 = 0
        while timeout_case < 2 {
            KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0; PRINTER_LEN = 0; AUX_INPUT_POS = 0; AUX_INPUT_LEN = 2
            BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
            CARPOS = 6; PFLAG = 1
            std.ptr.write(AUX_INPUT.as_mut_ptr(), if timeout_case == 0 { 0x8041 } else { 0xE000 })
            std.ptr.write(AUX_INPUT.as_mut_ptr().offset(1), if timeout_case == 0 { 0x6000 } else { 0x60E1 })
            std.ptr.write(KEYBOARD.as_mut_ptr(), 66)
            std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
            const byte = AUX_INPUT[1] & 0xFF
            check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00A7, ax: 0x03C5 }) == (0x0300 | byte), 154)
            TRACE_ACTIVE = false
            check(AUX_INPUT_POS == 2 && AUX_INPUT[2] == 0xA5A5, 155)
            check(BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 0, 156)
            check(TRACE_LEN == 4 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 6 && TRACE[3] == 6, 157)
            check(KEYBOARD_POS == 0 && KEYBOARD[0] == 66, 158)
            check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5, 159)
            check(CARPOS == 6 && PFLAG == 1, 160)
            timeout_case = timeout_case + 1
        }
        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; PRINTER_LEN = 0
        AUX_INPUT_POS = 0; AUX_INPUT_LEN = 4; AUX_BIOS_REQUESTS = 0
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
        CARPOS = 6; PFLAG = 1
        std.ptr.write(AUX_INPUT.as_mut_ptr(), 0x8041)
        std.ptr.write(AUX_INPUT.as_mut_ptr().offset(1), 0xE000)
        std.ptr.write(AUX_INPUT.as_mut_ptr().offset(2), 0x60E1)
        std.ptr.write(AUX_INPUT.as_mut_ptr().offset(3), 0x605A)
        std.ptr.write(KEYBOARD.as_mut_ptr(), 66); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 67)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00A7, ax: 0x03C5 }) == 0x03E1, 163)
        check(AUX_INPUT_POS == 3 && AUX_BIOS_REQUESTS == 3 && AUX_LAST_PORT == 0, 164)
        check(TRACE_LEN == 5 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 6 && TRACE[3] == 6 && TRACE[4] == 6, 165)
        check(BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 0, 166)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 66 && KEYBOARD[1] == 67, 167)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5 && CARPOS == 6 && PFLAG == 1, 168)
        TRACE_LEN = 0; TRACE_ACTIVE = true
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00A7, ax: 0x03D9 }) == 0x035A, 169)
        TRACE_ACTIVE = false
        check(AUX_INPUT_POS == 4 && AUX_INPUT[4] == 0xA5A5 && AUX_BIOS_REQUESTS == 4 && AUX_LAST_PORT == 0, 170)
        check(TRACE_LEN == 3 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 6, 171)
        check(BIOS_POLL_COUNT == 2 && BIOS_READ_COUNT == 0, 172)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 66 && KEYBOARD[1] == 67, 173)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5 && CARPOS == 6 && PFLAG == 1, 174)
        var resume_case: u8 = 0
        while resume_case < 2 {
            KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; AUX_INPUT_POS = 0; AUX_INPUT_LEN = 1
            BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
            CARPOS = 6; PFLAG = if resume_case == 0 { 0 } else { 1 }
            std.ptr.write(KEYBOARD.as_mut_ptr(), 19)
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), if resume_case == 0 { 16 } else { 14 })
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
            std.ptr.write(AUX_INPUT.as_mut_ptr(), 0x0100 | (if resume_case == 0 { 0 } else { 0xE2 }) as! u16)
            std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
            check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x03A7 }) == (0x0300 | (AUX_INPUT[0] & 0xFF)), 145)
            TRACE_ACTIVE = false
            check(AUX_INPUT_POS == 1 && BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 2, 146)
            check(TRACE_LEN == 5 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 2 && TRACE[3] == 2 && TRACE[4] == 6, 147)
            check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 148)
            check(PFLAG == if resume_case == 0 { 1 } else { 0 }, 149)
            check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5 && CARPOS == 6, 150)
            resume_case = resume_case + 1
        }
    }
}
EOF
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn punch_output_checks() {
    unsafe {
        var byte_case: u8 = 0
        while byte_case < 3 {
            var echo_case: u8 = 0
            while echo_case < 2 {
                KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; PRINTER_LEN = 0; AUX_LEN = 0
                BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
                CARPOS = 6; PFLAG = echo_case
                std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66)
                std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
                std.ptr.write(AUX_OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(AUX_OUTPUT.as_mut_ptr().offset(1), 0xA5)
                const byte: u8 = if byte_case == 0 { 65 } else if byte_case == 1 { 9 } else { 0xE1 }
                check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: byte as! u16, ax: 0x04A7 }) == (0x0400 | byte as! u16), 180)
                TRACE_ACTIVE = false
                check(AUX_LEN == 1 && AUX_OUTPUT[0] == byte && AUX_OUTPUT[1] == 0xA5, 181)
                check(AUX_READ_AT == 0 && BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 0, 182)
                check(TRACE_LEN == 3 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 5, 183)
                check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5, 184)
                check(CARPOS == 6 && PFLAG == echo_case && KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 66, 185)
                echo_case = echo_case + 1
            }
            byte_case = byte_case + 1
        }

        var resume_case: u8 = 0
        while resume_case < 2 {
            KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; AUX_LEN = 0
            BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
            CARPOS = 6; PFLAG = if resume_case == 0 { 0 } else { 1 }
            std.ptr.write(KEYBOARD.as_mut_ptr(), 19)
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), if resume_case == 0 { 16 } else { 14 })
            std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
            std.ptr.write(AUX_OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(AUX_OUTPUT.as_mut_ptr().offset(1), 0xA5)
            check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00E2, ax: 0x04A7 }) == 0x04E2, 186)
            TRACE_ACTIVE = false
            check(AUX_LEN == 1 && AUX_OUTPUT[0] == 0xE2 && AUX_OUTPUT[1] == 0xA5 && AUX_READ_AT == 2, 187)
            check(BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 2 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 188)
            check(TRACE_LEN == 5 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 2 && TRACE[3] == 2 && TRACE[4] == 5, 189)
            check(PFLAG == if resume_case == 0 { 1 } else { 0 }, 190)
            check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5 && CARPOS == 6, 191)
            resume_case = resume_case + 1
        }
    }
}
@unchecked
fn dispatch_buffered_check() {
    unsafe {
        var i: u16 = 0
        while i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        while i < 16 { std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset((i - 8) as! isize), 0xA5); i = i + 1 }
        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 6; PFLAG = 0
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66)
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 65, ax: 0x05A7 }) & 0xFF00) == 0x0500, 56)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0xA5, 57)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6, 58)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 66, 59)
        check(BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 0 && PFLAG == 0, 60)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 1
        i = 0
        while i < 2 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x05FF }) & 0xFF00) == 0x0500, 61)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 9 && PRINTER_OUTPUT[1] == 0xA5, 62)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6, 63)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 66, 64)
        check(BIOS_POLL_COUNT == 2 && BIOS_READ_COUNT == 0 && PFLAG == 1, 65)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 0
        i = 0
        while i < 2 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x05FF }) & 0xFF00) == 0x0500, 66)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 9 && PRINTER_OUTPUT[1] == 0xA5, 67)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6 && PFLAG == 0, 68)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 1
        i = 0
        while i < 4 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x02FF }) == 0x0220, 69)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 32 && OUTPUT[1] == 32 && OUTPUT[2] == 0xA5 && CARPOS == 8, 70)
        check(PRINTER_LEN == 2 && PRINTER_OUTPUT[0] == 32 && PRINTER_OUTPUT[1] == 32 && PRINTER_OUTPUT[2] == 0xA5, 71)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && BIOS_READ_COUNT == 0 && PFLAG == 1, 72)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 0
        i = 0
        while i < 2 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 65, ax: 0x02FF }) == 0x0241, 73)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 7, 74)
        check(PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5 && KEYBOARD_POS == 0, 75)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 1
        i = 0
        while i < 2 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 65, ax: 0x05FF }) & 0xFF00) == 0x0500, 76)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0xA5, 77)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6 && KEYBOARD_POS == 0, 78)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 6; PFLAG = 0
        BIOS_READ_COUNT = 0; PRINTER_READ_AT = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00E1, ax: 0x05A7 }) & 0xFF00) == 0x0500, 251)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 0xE1 && PRINTER_OUTPUT[1] == 0xA5 && PRINTER_READ_AT == 2, 252)
        check(PFLAG == 1 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66 && BIOS_READ_COUNT == 2, 253)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6, 254)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 90, ax: 0x02A7 }) == 0x025A, 255)
        check(PRINTER_LEN == 2 && PRINTER_OUTPUT[1] == 90 && PRINTER_READ_AT == 2, 156)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 90 && OUTPUT[1] == 0xA5 && CARPOS == 7, 157)
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 158)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 6; PFLAG = 1
        BIOS_READ_COUNT = 0; PRINTER_READ_AT = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 14); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check((dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00E2, ax: 0x05A7 }) & 0xFF00) == 0x0500, 159)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 0xE2 && PRINTER_OUTPUT[1] == 0xA5 && PRINTER_READ_AT == 2, 160)
        check(PFLAG == 0 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66 && BIOS_READ_COUNT == 2, 161)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && CARPOS == 6, 162)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 90, ax: 0x02A7 }) == 0x025A, 163)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 0xE2 && PRINTER_OUTPUT[1] == 0xA5, 164)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 90 && OUTPUT[1] == 0xA5 && CARPOS == 7, 165)
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 166)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 0; KEYBOARD_POS = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65)
        i = 0
        while i < 4 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x02A7 }) == 0x0220, 150)
        check(OUTPUT_LEN == 2 && OUTPUT[0] == 32 && OUTPUT[1] == 32 && OUTPUT[2] == 0xA5 && CARPOS == 8, 151)
        check(PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5 && KEYBOARD_POS == 0, 152)

        PRINTER_LEN = 0; OUTPUT_LEN = 0; CARPOS = 6; PFLAG = 1
        i = 0
        while i < 2 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 65, ax: 0x02A7 }) == 0x0241, 153)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 7, 154)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0xA5 && KEYBOARD_POS == 0, 155)


        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0; CARPOS = 6
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 0xA5)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B37 }) == 0x0BFF, 240)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B12 }) == 0x0BFF, 241)
        check(BIOS_POLL_COUNT == 2 && BIOS_READ_COUNT == 0, 242)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 0xA5, 243)
        check(OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && OUTPUT[1] == 0xA5 && CARPOS == 6, 244)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0800 }) == 0x0841, 245)
        check(BIOS_READ_COUNT == 1 && BIOS_POLL_COUNT == 2, 246)
        check(KEYBOARD_POS == 1 && KEYBOARD[1] == 0xA5, 247)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B00 }) == 0x0B00, 248)
        check(BIOS_POLL_COUNT == 3 && BIOS_READ_COUNT == 1, 249)
        check(KEYBOARD_POS == 1 && OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && OUTPUT[1] == 0xA5 && CARPOS == 6, 250)

        var i: u16 = 0
        while i < 16 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 8); std.ptr.write(CALLER.as_mut_ptr().offset(1), 3)
        std.ptr.write(CALLER.as_mut_ptr().offset(2), 65); std.ptr.write(CALLER.as_mut_ptr().offset(3), 66); std.ptr.write(CALLER.as_mut_ptr().offset(4), 67); std.ptr.write(CALLER.as_mut_ptr().offset(5), 13)
        i = 0
        while i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        KEYBOARD_POS = 0; KEYBOARD_LEN = 5; OUTPUT_LEN = 0; CARPOS = 0; REARM_KEYBOARD = 1
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 27); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 85); std.ptr.write(KEYBOARD.as_mut_ptr().offset(4), 13)
        // A disk call interrupted by INT 24h still needs these.
        BLOCK27_DS = 0x5A5A; BLOCK27_DX = 0xA5A5; USER_CHAR = 0x5A
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x0C0A }) == 0x0C24, 60)
        check(BLOCK27_DS == 0x5A5A && BLOCK27_DX == 0xA5A5 && USER_CHAR == 0x5A, 61)
        check(CALLER[0] == 8 && CALLER[1] == 3 && CALLER[2] == 65 && CALLER[3] == 66 && CALLER[4] == 67 && CALLER[5] == 13, 62)
        check(CALLER[6] == 0xA5 && CALLER[7] == 0xA5 && CALLER[8] == 0xA5, 63)
        check(KEYBOARD_POS == 3 && REARM_KEYBOARD == 0, 64)
        check(OUTPUT_LEN == 4, 72)
        check(OUTPUT[0] == 65 && OUTPUT[1] == 66 && OUTPUT[2] == 67 && OUTPUT[3] == 13 && OUTPUT[4] == 0xA5, 73)

        std.ptr.write(CALLER.as_mut_ptr(), 8); std.ptr.write(CALLER.as_mut_ptr().offset(1), 3)
        std.ptr.write(CALLER.as_mut_ptr().offset(2), 65); std.ptr.write(CALLER.as_mut_ptr().offset(3), 66); std.ptr.write(CALLER.as_mut_ptr().offset(4), 67); std.ptr.write(CALLER.as_mut_ptr().offset(5), 13)
        i = 0
        while i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 88); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 89); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 13)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x0A00 }) == 0x0A24, 65)
        check(CALLER[0] == 8 && CALLER[1] == 2 && CALLER[2] == 88 && CALLER[3] == 89 && CALLER[4] == 13, 66)
        check(CALLER[5] == 13 && CALLER[6] == 0xA5 && CALLER[7] == 0xA5, 67)
        check(KEYBOARD_POS == 3 && OUTPUT_LEN == 3 && OUTPUT[0] == 88 && OUTPUT[1] == 89 && OUTPUT[2] == 13 && OUTPUT[3] == 0xA5, 68)

        std.ptr.write(CALLER.as_mut_ptr(), 0); std.ptr.write(CALLER.as_mut_ptr().offset(1), 7)
        i = 0
        while i < 8 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 2) as! isize), 0xA5); i = i + 1 }
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; std.ptr.write(KEYBOARD.as_mut_ptr(), 90)
        OUTPUT_LEN = 0; CARPOS = 4
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x0A00 }) == 0x0A24, 69)
        check(KEYBOARD_POS == 0 && OUTPUT_LEN == 0 && CARPOS == 4, 70)
        check(OUTPUT[0] == 88 && OUTPUT[1] == 89 && OUTPUT[2] == 13 && OUTPUT[3] == 0xA5, 74)
        check(CALLER[0] == 0 && CALLER[1] == 7 && CALLER[2] == 0xA5 && CALLER[3] == 0xA5 && CALLER[8] == 0xA5 && CALLER[9] == 0xA5, 71)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 4
        std.ptr.write(KEYBOARD.as_mut_ptr(), 81); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 82); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 83); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 0xA5)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x0C02 }) == 0x0C00, 75)
        check(KEYBOARD_POS == 3 && KEYBOARD[3] == 0xA5 && OUTPUT_LEN == 0 && OUTPUT[0] == 0xA5 && OUTPUT[1] == 0xA5 && CARPOS == 4, 76)
        check(CALLER[0] == 0 && CALLER[1] == 7 && CALLER[2] == 0xA5 && CALLER[3] == 0xA5, 77)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; REARM_KEYBOARD = 3; REARM_CHAR = 81
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0C01 }) == 0x0C51, 78)
        check(KEYBOARD_POS == 1 && REARM_KEYBOARD == 0 && OUTPUT_LEN == 1 && OUTPUT[0] == 81 && OUTPUT[1] == 0xA5, 79)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 81)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0100 }) == 0x0151, 80)
        check(KEYBOARD_POS == 1 && OUTPUT_LEN == 1 && OUTPUT[0] == 81, 81)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0; REARM_KEYBOARD = 3; REARM_CHAR = 82
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00FF, ax: 0x0C06 }) == 0x0C52, 82)
        check(KEYBOARD_POS == 1 && REARM_KEYBOARD == 0 && OUTPUT_LEN == 0, 83)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 82)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00FF, ax: 0x0600 }) == 0x0652, 84)
        check(KEYBOARD_POS == 1 && OUTPUT_LEN == 0, 85)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0x00FF, ax: 0x0600 }) == 0x0600, 86)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0; REARM_KEYBOARD = 3; REARM_CHAR = 83
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0C07 }) == 0x0C53, 87)
        check(KEYBOARD_POS == 1 && REARM_KEYBOARD == 0 && OUTPUT_LEN == 0, 88)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 83)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0700 }) == 0x0753, 93)
        check(KEYBOARD_POS == 1 && OUTPUT_LEN == 0, 94)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0; REARM_KEYBOARD = 3; REARM_CHAR = 84
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0C08 }) == 0x0C54, 89)
        check(KEYBOARD_POS == 1 && REARM_KEYBOARD == 0 && OUTPUT_LEN == 0, 90)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 1; OUTPUT_LEN = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 84)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0800 }) == 0x0854, 91)
        check(KEYBOARD_POS == 1 && OUTPUT_LEN == 0, 92)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; CARPOS = 5; REARM_KEYBOARD = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 65, ax: 0x0600 }) == 0x0641, 120)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 5, 121)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 66, 122)

        OUTPUT_LEN = 0; CARPOS = 5
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x0600 }) == 0x0609, 123)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 9 && OUTPUT[1] == 0xA5 && CARPOS == 5, 124)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 65 && KEYBOARD[1] == 66, 125)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; CARPOS = 5
        std.ptr.write(KEYBOARD.as_mut_ptr(), 67); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 68)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 90, ax: 0x0C06 }) == 0x0C5A, 126)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 90 && OUTPUT[1] == 0xA5 && CARPOS == 5, 127)
        check(KEYBOARD_POS == 2 && REARM_KEYBOARD == 0 && KEYBOARD[0] == 67 && KEYBOARD[1] == 68, 128)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; CARPOS = 5
        std.ptr.write(KEYBOARD.as_mut_ptr(), 69); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 70)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x0C06 }) == 0x0C09, 129)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 9 && OUTPUT[1] == 0xA5 && CARPOS == 5, 130)
        check(KEYBOARD_POS == 2 && REARM_KEYBOARD == 0 && KEYBOARD[0] == 69 && KEYBOARD[1] == 70, 131)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 2; OUTPUT_LEN = 0; CARPOS = 4
        std.ptr.write(KEYBOARD.as_mut_ptr(), 71); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 72)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 71, ax: 0x0233 }) == 0x0247, 132)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 71 && OUTPUT[1] == 0xA5 && CARPOS == 5, 133)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 71 && KEYBOARD[1] == 72, 134)

        KEYBOARD_POS = 0; OUTPUT_LEN = 0; CARPOS = 5; PFLAG = 1; PRINTER_LEN = 0
        var con_i: u16 = 0
        while con_i < 4 { std.ptr.write(OUTPUT.as_mut_ptr().offset(con_i as! isize), 0xA5); con_i = con_i + 1 }
        con_i = 0
        while con_i < 4 { std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(con_i as! isize), 0xA5); con_i = con_i + 1 }
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 9, ax: 0x02AA }) == 0x0220, 135)
        check(OUTPUT_LEN == 3 && OUTPUT[0] == 32 && OUTPUT[1] == 32 && OUTPUT[2] == 32 && OUTPUT[3] == 0xA5 && CARPOS == 8, 136)
        check(PRINTER_LEN == 3 && PRINTER_OUTPUT[0] == 32 && PRINTER_OUTPUT[1] == 32 && PRINTER_OUTPUT[2] == 32 && PRINTER_OUTPUT[3] == 0xA5, 147)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 71 && KEYBOARD[1] == 72, 137)
        PFLAG = 0

        OUTPUT_LEN = 0; CARPOS = 6
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 13, ax: 0x02AA }) == 0x020D, 138)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 13 && OUTPUT[1] == 0xA5 && CARPOS == 0, 139)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 71 && KEYBOARD[1] == 72, 140)

        OUTPUT_LEN = 0; CARPOS = 4
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 10, ax: 0x02AA }) == 0x020A, 141)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 10 && OUTPUT[1] == 0xA5 && CARPOS == 4, 142)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 71 && KEYBOARD[1] == 72, 143)

        OUTPUT_LEN = 0; CARPOS = 4
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 8, ax: 0x02AA }) == 0x0208, 144)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 8 && OUTPUT[1] == 0xA5 && CARPOS == 3, 145)
        check(KEYBOARD_POS == 0 && KEYBOARD[0] == 71 && KEYBOARD[1] == 72, 146)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 3; PFLAG = 0
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B37 }) == 0x0BFF, 30)
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66 && BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 2, 31)
        check(TRACE_LEN == 4 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 2 && TRACE[3] == 2, 32)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 90, ax: 0x0255 }) == 0x025A, 33)
        TRACE_ACTIVE = false
        check(KEYBOARD_POS == 2 && BIOS_POLL_COUNT == 2 && BIOS_READ_COUNT == 2, 34)
        check(TRACE_LEN == 7 && TRACE[4] == 1 && TRACE[5] == 4 && TRACE[6] == 3, 35)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 90 && OUTPUT[1] == 0xA5 && CARPOS == 4, 36)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 4
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 89, ax: 0x0255 }) == 0x0259, 37)
        TRACE_ACTIVE = false
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66 && BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 2, 38)
        check(TRACE_LEN == 5 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 2 && TRACE[3] == 2 && TRACE[4] == 3, 39)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 89 && OUTPUT[1] == 0xA5 && CARPOS == 5, 40)

        KEYBOARD_POS = 2; OUTPUT_LEN = 0; CARPOS = 5
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0; TRACE_LEN = 0; TRACE_ACTIVE = true
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B12 }) == 0x0BFF, 41)
        check(KEYBOARD_POS == 2 && KEYBOARD[2] == 66 && BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 0, 42)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 82, ax: 0x0255 }) == 0x0252, 43)
        TRACE_ACTIVE = false
        check(KEYBOARD_POS == 2 && BIOS_POLL_COUNT == 2 && BIOS_READ_COUNT == 0, 44)
        check(TRACE_LEN == 5 && TRACE[0] == 1 && TRACE[1] == 4 && TRACE[2] == 1 && TRACE[3] == 4 && TRACE[4] == 3, 45)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 82 && OUTPUT[1] == 0xA5 && CARPOS == 6, 46)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 2; PFLAG = 0
        BIOS_POLL_COUNT = 0; BIOS_READ_COUNT = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 16)
        std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)

        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x0B00 }) == 0x0BFF, 47)
        check(PFLAG == 1 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 48)
        check(BIOS_POLL_COUNT == 1 && BIOS_READ_COUNT == 2 && OUTPUT_LEN == 0 && CARPOS == 2 && OUTPUT[0] == 0xA5, 49)


        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; CARPOS = 2; PFLAG = 1; PRINTER_LEN = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 19); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 14); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 90, ax: 0x0255 }) == 0x025A, 50)
        check(PFLAG == 0 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 51)
        check(BIOS_READ_COUNT == 4 && OUTPUT_LEN == 1 && OUTPUT[0] == 90 && OUTPUT[1] == 0xA5, 52)
        check(PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5 && CARPOS == 3, 53)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 0; PFLAG = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(1), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x01A7 }) == 0x0141, 210)
        check(PFLAG == 1 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 211)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 1, 212)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0xA5, 213)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 4; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 0; PFLAG = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(3), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x01A7 }) == 0x0141, 214)
        check(PFLAG == 1 && KEYBOARD_POS == 3 && KEYBOARD[3] == 66, 215)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 1, 216)
        check(PRINTER_LEN == 1 && PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0xA5, 217)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 0; PFLAG = 1
        std.ptr.write(KEYBOARD.as_mut_ptr(), 14); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(OUTPUT.as_mut_ptr().offset(1), 0xA5)
        std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x01A7 }) == 0x0141, 218)
        check(PFLAG == 0 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 219)
        check(OUTPUT_LEN == 1 && OUTPUT[0] == 65 && OUTPUT[1] == 0xA5 && CARPOS == 1, 220)
        check(PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5, 221)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; PFLAG = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x08A7 }) == 0x0841, 222)
        check(PFLAG == 1 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 223)
        check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5, 224)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; PFLAG = 1
        std.ptr.write(KEYBOARD.as_mut_ptr(), 14); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x08A7 }) == 0x0841, 225)
        check(PFLAG == 0 && KEYBOARD_POS == 2 && KEYBOARD[2] == 66, 226)
        check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5, 227)

        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; OUTPUT_LEN = 0; PRINTER_LEN = 0; PFLAG = 0
        std.ptr.write(KEYBOARD.as_mut_ptr(), 16); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        std.ptr.write(OUTPUT.as_mut_ptr(), 0xA5); std.ptr.write(PRINTER_OUTPUT.as_mut_ptr(), 0xA5)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x07A7 }) == 0x0710, 228)
        check(PFLAG == 0 && KEYBOARD_POS == 1 && KEYBOARD[1] == 65, 229)
        check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5, 230)
        KEYBOARD_POS = 0; KEYBOARD_LEN = 3; PFLAG = 1
        std.ptr.write(KEYBOARD.as_mut_ptr(), 14); std.ptr.write(KEYBOARD.as_mut_ptr().offset(1), 65); std.ptr.write(KEYBOARD.as_mut_ptr().offset(2), 66)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: 0, ax: 0x07A7 }) == 0x070E, 231)
        check(PFLAG == 1 && KEYBOARD_POS == 1 && KEYBOARD[1] == 65 && OUTPUT_LEN == 0 && PRINTER_LEN == 0, 232)
        check(OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5, 233)
    }
}
EOF
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn string_output_checks() {
    unsafe {
        var i: u16 = 0
        while i < 16 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 65)
        std.ptr.write(CALLER.as_mut_ptr().offset(1), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(2), 9)
        std.ptr.write(CALLER.as_mut_ptr().offset(3), 13)
        std.ptr.write(CALLER.as_mut_ptr().offset(4), 10)
        std.ptr.write(CALLER.as_mut_ptr().offset(5), 66)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 0x24)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 67)
        var pass: u8 = 0
        while pass < 2 {
            i = 0
            while i < 16 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
            i = 0
            while i < 12 { std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
            OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 5
            PFLAG = pass
            // A disk call interrupted by INT 24h still needs these.
            BLOCK27_DS = 0x5A5A; BLOCK27_DX = 0xA5A5; USER_CHAR = 0x5A
            check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x09A7 }) == 0x0924, 150)
            check(BLOCK27_DS == 0x5A5A && BLOCK27_DX == 0xA5A5 && USER_CHAR == 0x5A, 151)
            check(OUTPUT_LEN == 7, 152)
            check(OUTPUT[0] == 65 && OUTPUT[1] == 0 && OUTPUT[2] == 32 && OUTPUT[3] == 32 && OUTPUT[4] == 13 && OUTPUT[5] == 10 && OUTPUT[6] == 66 && OUTPUT[7] == 0xA5, 153)
            check(CARPOS == 1, 154)
            if pass == 0 {
                check(PRINTER_LEN == 0 && PRINTER_OUTPUT[0] == 0xA5, 155)
            } else {
                check(PRINTER_LEN == 7, 156)
                check(PRINTER_OUTPUT[0] == 65 && PRINTER_OUTPUT[1] == 0 && PRINTER_OUTPUT[2] == 32 && PRINTER_OUTPUT[3] == 32 && PRINTER_OUTPUT[4] == 13 && PRINTER_OUTPUT[5] == 10 && PRINTER_OUTPUT[6] == 66 && PRINTER_OUTPUT[7] == 0xA5, 157)
            }
            check(CALLER[0] == 65 && CALLER[1] == 0 && CALLER[2] == 9 && CALLER[3] == 13 && CALLER[4] == 10 && CALLER[5] == 66 && CALLER[6] == 0x24 && CALLER[7] == 67, 158)
            check(CALLER[8] == 0xA5 && CALLER[9] == 0xA5 && CALLER[10] == 0xA5 && CALLER[15] == 0xA5, 159)
            pass = pass + 1
        }
        OUTPUT_LEN = 0; PRINTER_LEN = 0; CARPOS = 6; PFLAG = 1
        i = 0
        while i < 8 { std.ptr.write(OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        i = 0
        while i < 8 { std.ptr.write(PRINTER_OUTPUT.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0x24)
        check(dispatch_buffered(Intpack { ds: CALLER_DS, dx: CALLER_OFF, ax: 0x09FF }) == 0x0924, 160)
        check(OUTPUT_LEN == 0 && PRINTER_LEN == 0 && CARPOS == 6, 161)
        check(OUTPUT[0] == 0xA5 && PRINTER_OUTPUT[0] == 0xA5, 162)
        check(CALLER[0] == 0x24 && CALLER[1] == 0 && CALLER[2] == 9 && CALLER[3] == 13 && CALLER[4] == 10 && CALLER[5] == 66 && CALLER[6] == 0x24 && CALLER[7] == 67 && CALLER[8] == 0xA5, 163)
    }
}
EOF
nice -n 10 "$ANDLANG" build "$work/harness.and" -o "$work/check"
if [[ ${CON_BUFFERED_HOST_COMPILE_ONLY:-0} == 1 ]]; then exit 0; fi
perl -e 'alarm 5; exec @ARGV' -- "$work/check"
