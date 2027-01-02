#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
source=${COMMAND_SOURCE:-$script_dir/../command/src/main.and}
kernel_source=${KERNEL_SOURCE:-$script_dir/../src/main.and}
work="${COMMAND_DIR_HOST_WORK:-${TMPDIR:?}/dos125/command-dir-host-20261229}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"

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
static mut DTA: [u8; 64] = [0; 64]
static mut DIR_NAME_SEP: [u8; 2] = [46,36]
static mut OUTPUT: [u8; 128] = [0; 128]
static mut OUTPUT_LEN: u8 = 0
@unchecked
fn con_out(c: u8) {
    unsafe {
        std.ptr.write(OUTPUT.as_mut_ptr().offset(OUTPUT_LEN as! isize), c)
        OUTPUT_LEN = OUTPUT_LEN + 1
    }
}
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        var i: u8 = 0
        while std.ptr.read(p.offset(i as! isize)) != 0x24 {
            con_out(std.ptr.read(p.offset(i as! isize)))
            i = i + 1
        }
    }
}
EOF

extract_functions "$source" print_u32 print_dir_size print_dta_name print_dta_name_wide >>"$work/harness.and"
if ! grep -q '^fn print_dir_size(' "$source"; then
    cat >>"$work/harness.and" <<'EOF'
@unchecked
fn print_dir_size(v: u32) { print_u32(v) }
EOF
fi

cat >>"$work/harness.and" <<'EOF'
fn reset_name(name: [u8; 8], ext: [u8; 3]) {
    unsafe {
        var i: u8 = 0
        while i < 8 { std.ptr.write(DTA.as_mut_ptr().offset((i + 1) as! isize), name[i as usize]); i = i + 1 }
        i = 0
        while i < 3 { std.ptr.write(DTA.as_mut_ptr().offset((i + 9) as! isize), ext[i as usize]); i = i + 1 }
        OUTPUT_LEN = 0
    }
}
fn check_output(expected: *u8, expected_len: u8, code: u8) {
    unsafe {
        if OUTPUT_LEN != expected_len { print("FAIL case {code}: length {OUTPUT_LEN}, expected {expected_len}"); std.process.exit(code as! i32) }
        var i: u8 = 0
        while i < expected_len {
            if OUTPUT[i as usize] != std.ptr.read(expected.offset(i as! isize)) {
                print("FAIL case {code} at {i}: got {OUTPUT[i as usize]}, expected {std.ptr.read(expected.offset(i as! isize))}")
                std.process.exit(code as! i32)
            }
            i = i + 1
        }
    }
}
fn line(size: u32) {
    print_dta_name_wide()
    print_dir_size(size)
    con_out(32)
    con_out(32)
}
fn main() {
    reset_name([70,79,79,32,32,32,32,32], [66,65,82])
    line(0)
    check_output("FOO      BAR        0  ".as_ptr(), 23, 1)

    reset_name([65,66,67,68,69,70,71,72], [88,89,90])
    line(7)
    check_output("ABCDEFGH XYZ        7  ".as_ptr(), 23, 2)

    reset_name([78,79,69,88,84,32,32,32], [32,32,32])
    line(123456789)
    check_output("NOEXT       123456789  ".as_ptr(), 23, 3)

    reset_name([72,73,71,72,32,32,32,32], [68,65,84])
    line(16777216)
    check_output("HIGH     DAT 16777216  ".as_ptr(), 23, 4)

    reset_name([78,73,78,69,32,32,32,32], [68,73,71])
    line(999999999)
    check_output("NINE     DIG299999999  ".as_ptr(), 23, 5)

    reset_name([84,87,79,32,32,32,32,32], [66,73,71])
    line(200000000)
    check_output("TWO      BIG100000000  ".as_ptr(), 23, 6)

    reset_name([77,65,88,32,32,32,32,32], [66,73,78])
    line(4294967295)
    check_output("MAX      BIN394967295  ".as_ptr(), 23, 7)
    println("DIR formatter exact-byte cases passed: short/full/extensionless names; sizes 0, 7, 16777216, 123456789, 200000000, 999999999, 4294967295")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
perl -e 'alarm 5; exec @ARGV' -- "$work/check"

cat >"$work/production.and" <<'EOF'
static mut DTA: [u8; 64] = [0; 64]
static mut DIR_FCB: [u8; 37] = [0; 37]
static mut OUTPUT: [u8; 4096] = [0; 4096]
static mut OUTPUT_LEN: u16 = 0
static mut FIXTURE_DATE: u16 = 0
static mut DT_DIGIT: u8 = 0
static mut FIXTURE_TIME: u16 = 0
static mut DIR_WIDE: u8 = 0
static mut DIR_PAUSE: u8 = 0
static mut PARSE_CALLS: u8 = 0
static mut DTA_CALLS: u8 = 0
static mut FIRST_CALLS: u8 = 0
static mut NEXT_CALLS: u8 = 0
static mut RESULT_COUNT: u8 = 1
static mut RESULT_INDEX: u8 = 0
static mut PAUSE_CALLS: u8 = 0
static mut NOT_FND: [u8; 16] = [70,105,108,101,32,110,111,116,32,102,111,117,110,100,36,0]
static mut BADDRV: [u8; 29] = [73,110,118,97,108,105,100,32,100,114,105,118,101,32,115,112,101,99,105,102,105,99,97,116,105,111,110,36,0]
static mut FILE_COUNT_TAIL: [u8; 10] = [32,70,105,108,101,40,115,41,36,0]
static mut DIR_TWO_SP: [u8; 3] = [32,32,36]
static mut DIR_NAME_SEP: [u8; 2] = [46,36]
static mut DIR_SIZE_SEP: [u8; 2] = [32,36]
static mut PAUSE_MSG: [u8; 31] = [83,116,114,105,107,101,32,97,32,107,101,121,32,119,104,101,110,32,114,101,97,100,121,32,46,32,46,32,46,32,36]
struct Regs { ax: u16, bx: u16, cx: u16, dx: u16, si: u16, di: u16, bp: u16, sp: u16 }
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
struct Parse29Result { code: u8, si: u16 }
static mut PARSE29_SOURCE: [u8; 128] = [0; 128]
static mut PARSE29_DEST: [u8; 16] = [0; 16]
static mut SEARCH_PATTERN: [u8; 12] = [0; 12]

@unchecked
fn con_out(c: u8) {
    unsafe {
        std.ptr.write(OUTPUT.as_mut_ptr().offset(OUTPUT_LEN as! isize), c)
        OUTPUT_LEN = OUTPUT_LEN + 1
    }
}
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        var i: u8 = 0
        while std.ptr.read(p.offset(i as! isize)) != 36 {
            con_out(std.ptr.read(p.offset(i as! isize)))
            i = i + 1
        }
    }
}
fn print_msg(p: *mut u8) { print_str(p); print_crlf() }
fn print_crlf() { con_out(13); con_out(10) }
@unchecked
fn parse29_dir(input: *mut u8, fcb: *mut u8) -> Parse29Result {
    unsafe {
        PARSE_CALLS = PARSE_CALLS + 1
        var i: u16 = 0
        while i < 128 {
            const c = std.ptr.read(input.offset(i as! isize))
            std.ptr.write(PARSE29_SOURCE.as_mut_ptr().offset(i as! isize), c)
            if c == 0 || c == 13 { break }
            i = i + 1
        }
        i = 0
        while i < 16 { std.ptr.write(PARSE29_DEST.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset(i as! isize))); i = i + 1 }
        PARSE29_DS = 0
        PARSE29_SI = 0x1000
        PARSE29_ES = 0
        PARSE29_DI = 0x2000
        PARSE29_AL = 0x0D
        kernel_parse29()
        i = 0
        while i < 16 { std.ptr.write(fcb.offset(i as! isize), PARSE29_FCB[i as usize]); i = i + 1 }
        Parse29Result { code: PARSE29_RESULT, si: PARSE29_POS - 0x1000 }
    }
}
@unchecked
fn set_dta(p: *mut u8) { unsafe { DTA_CALLS = DTA_CALLS + 1 } }
fn pause_key() { unsafe { PAUSE_CALLS = PAUSE_CALLS + 1; con_out(75) } }
// Independent in-memory roots exercise production drive selection and search.
struct Dpb { secsize: u16, maxent: u16, firdir: u16 }
static mut DPB_A: Dpb = Dpb { secsize: 512, maxent: 32, firdir: 4 }
static mut DPB_B: Dpb = Dpb { secsize: 512, maxent: 16, firdir: 10 }
static mut DIR_ROOT_A: [u8; 1024] = [0; 1024]
static mut DIR_ROOT_B: [u8; 512] = [0; 512]
static mut DIRSECT: [u8; 512] = [0; 512]
static mut SEARCH_ROOT: bool = false
static mut CURRENT_DRIVE: u8 = 0
static mut ROOT_CURSOR_TRACE: [u16; 8] = [0; 8]
static mut ROOT_CURSOR_COUNT: u8 = 0
static mut SEARCH1112_DS: u16 = 0
static mut SEARCH1112_DX: u16 = 0
static mut SEARCH1112_FIRST: u8 = 0
static mut SEARCH1112_STATUS: u8 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
static mut SEARCH1112_DTA: [u8; 40] = [0; 40]
static mut HARNESS_FCB: [u8; 37] = [0; 37]
static mut SWITCH_TO_B: u8 = 0
static mut AH12_CALLS: u8 = 0
static mut ROOT_READ_COUNT: u8 = 0
fn off(p: *mut u8) -> u16 {
    unsafe {
        if p == std.ptr.addr_of_mut(mut DPB_A) as *mut u8 { 0x1234 }
        else if p == std.ptr.addr_of_mut(mut DPB_B) as *mut u8 { 0x5678 }
        else { std.process.exit(89) }
    }
}
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { get_dpb(drv) }
fn get_dpb(drv: u8) -> *mut Dpb {
    unsafe {
        if drv == 0 { std.ptr.addr_of_mut(mut DPB_A) }
        else if drv == 1 { std.ptr.addr_of_mut(mut DPB_B) }
        else { std.process.exit(140 + drv as! i32) }
    }
}
fn get_current_drive() -> u8 { unsafe { CURRENT_DRIVE } }
fn read_dir_sector(drv: u8, sector: u16) -> u8 {
    const base = if drv == 0 { 4 } else if drv == 1 { 10 } else { std.process.exit(91); 0 }
    const limit = if drv == 0 { 6 } else { 11 }
    if sector < base || sector >= limit { print("out-of-bounds directory sector {sector}"); std.process.exit(91) }
    unsafe {
        if drv == 0 { ROOT_READ_COUNT = ROOT_READ_COUNT + 1 }
        var i: u16 = 0
        while i < 512 {
            const source = if drv == 0 { DIR_ROOT_A.as_mut_ptr().offset(((sector - base) * 512 + i) as! isize) }
                else { DIR_ROOT_B.as_mut_ptr().offset(((sector - base) * 512 + i) as! isize) }
            std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(source))
            i = i + 1
        }
    }
    0
}
@unchecked
fn find_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        if SEARCH_ROOT {
            if ah != 0x11 && ah != 0x12 { std.process.exit(92) }
            if ah == 0x12 {
                AH12_CALLS = AH12_CALLS + 1
                if SWITCH_TO_B != 0 && AH12_CALLS == 1 { CURRENT_DRIVE = 1 }
            }
            var i: u8 = 0
            while i < 37 { std.ptr.write(HARNESS_FCB.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset(i as! isize))); i = i + 1 }
            SEARCH1112_DS = 0
            SEARCH1112_DX = 0x4100
            SEARCH1112_FIRST = if ah == 0x11 { 1 } else { 0 }
            DMA_SEG = 0
            DMA_OFF = 0
            fcb_search1112()
            if ROOT_CURSOR_COUNT < 8 {
                std.ptr.write(ROOT_CURSOR_TRACE.as_mut_ptr().offset(ROOT_CURSOR_COUNT as! isize),
                    (std.ptr.read(HARNESS_FCB.as_mut_ptr().offset(16)) as! u16) | ((std.ptr.read(HARNESS_FCB.as_mut_ptr().offset(17)) as! u16) << 8))
                ROOT_CURSOR_COUNT = ROOT_CURSOR_COUNT + 1
            }
            i = 0
            while i < 37 { std.ptr.write(fcb.offset(i as! isize), std.ptr.read(HARNESS_FCB.as_mut_ptr().offset(i as! isize))); i = i + 1 }
            return SEARCH1112_STATUS
        }
        if ah == 0x11 {
            FIRST_CALLS = FIRST_CALLS + 1
            var pattern_i: u8 = 0
            while pattern_i < 12 { std.ptr.write(SEARCH_PATTERN.as_mut_ptr().offset(pattern_i as! isize), std.ptr.read(fcb.offset(pattern_i as! isize))); pattern_i = pattern_i + 1 }
            RESULT_INDEX = 0
            if RESULT_COUNT == 0 { return 0xFF }
            var i: u8 = 0
            while i < 33 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
            std.ptr.write(DTA.as_mut_ptr().offset(1), 70); std.ptr.write(DTA.as_mut_ptr().offset(2), 79); std.ptr.write(DTA.as_mut_ptr().offset(3), 79)
            i = 4
            while i < 9 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 32); i = i + 1 }
            std.ptr.write(DTA.as_mut_ptr().offset(9), 66); std.ptr.write(DTA.as_mut_ptr().offset(10), 65); std.ptr.write(DTA.as_mut_ptr().offset(11), 82)
            std.ptr.write(DTA.as_mut_ptr().offset(23), FIXTURE_TIME as! u8)
            std.ptr.write(DTA.as_mut_ptr().offset(24), (FIXTURE_TIME >> 8) as! u8)
            std.ptr.write(DTA.as_mut_ptr().offset(25), FIXTURE_DATE as! u8)
            std.ptr.write(DTA.as_mut_ptr().offset(26), (FIXTURE_DATE >> 8) as! u8)
            std.ptr.write(DTA.as_mut_ptr().offset(29), 120); std.ptr.write(DTA.as_mut_ptr().offset(30), 86); std.ptr.write(DTA.as_mut_ptr().offset(31), 52); std.ptr.write(DTA.as_mut_ptr().offset(32), 18)
            return 0
        }
        NEXT_CALLS = NEXT_CALLS + 1
        RESULT_INDEX = RESULT_INDEX + 1
        if RESULT_INDEX < RESULT_COUNT { return 0 }
        0xFF
    }
}
fn delim(c: u8) -> bool { c == 32 || c == 9 }
EOF

extract_functions "$source" scan_dir_switches print_u32 print_dta_name print_dta_name_wide print_dir_size print_dir_num print_2digit do_dir >>"$work/production.and"
# Keep do_dir's production control flow; replace only its BIOS keyboard boundary.
sed -i '' 's/var r: Regs = Regs { ax: 0x0C08, bx: 0, cx: 0, dx: 0, si: 0, di: 0, bp: 0, sp: 0 }/pause_key()/; /std.x86.interrupt(0x21, std.ptr.addr_of_mut(mut r))/d' "$work/production.and"

awk '/^static mut PARSE29_DS:/ { copy=1 } copy { print } /^static mut PARSE29_FCB:/ { exit }' "$kernel_source" >>"$work/production.and"
extract_functions "$kernel_source" device_id fcb_drive fcb_search fcb_search1112 parse29 parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse \
    | sed -e 's/^fn parse29(/fn kernel_parse29(/' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/SEARCH1112_DTA.as_ptr()/SEARCH1112_DTA.as_mut_ptr()/g' >>"$work/production.and"
sed -n '/^const DEV_[A-Z]*: u8 = /p' "$kernel_source" >>"$work/production.and"
cat >>"$work/production.and" <<'EOF'
@unchecked
fn fcb_stage_in(_regs: Intpack) -> *mut u8 { HARNESS_FCB.as_mut_ptr() }
@unchecked
fn fcb_stage_out(_regs: Intpack) {}
@unchecked
fn far_copy_to_seg(_seg: u16, _off: u16, src: *mut u8, len: u16) {
    unsafe {
        var i: u16 = 0
        while i < len {
            std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize)))
            i = i + 1
        }
    }
}
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        const value = unsafe { if off >= 0x2000 { PARSE29_DEST[(off - 0x2000 + i) as usize] } else { PARSE29_SOURCE[(off - 0x1000 + i) as usize] } }
        unsafe { std.ptr.write(dst.offset(i as! isize), value) }
        i = i + 1
    }
}
@unchecked
fn drive_count() -> u8 { 2 }
EOF

cat >>"$work/production.and" <<'EOF'
fn check_prefix(expected: *u8, expected_len: u16, code: u8) {
    unsafe {
        if OUTPUT_LEN < expected_len as! u16 { print("FAIL case {code}: length {OUTPUT_LEN}, expected at least {expected_len}"); std.process.exit(code as! i32) }
        var i: u16 = 0
        while i < expected_len {
            if OUTPUT[i as usize] != std.ptr.read(expected.offset(i as! isize)) {
                print("FAIL case {code} at {i}: got {OUTPUT[i as usize]}, expected {std.ptr.read(expected.offset(i as! isize))}")
                std.process.exit(code as! i32)
            }
            i = i + 1
        }
    }
}
fn check_exact(expected: *u8, expected_len: u16, code: u8) {
    unsafe {
        if OUTPUT_LEN != expected_len { print("FAIL case {code}: length {OUTPUT_LEN}, expected {expected_len}"); std.process.exit(code as! i32) }
        var i: u16 = 0
        while i < expected_len {
            if OUTPUT[i as usize] != std.ptr.read(expected.offset(i as! isize)) { print("FAIL case {code} at {i}: got {OUTPUT[i as usize]}, expected {std.ptr.read(expected.offset(i as! isize))}"); std.process.exit(code as! i32) }
            i = i + 1
        }
    }
}
fn reset() {
    unsafe {
        OUTPUT_LEN = 0
        RESULT_COUNT = 1
        RESULT_INDEX = 0
        FIXTURE_DATE = 0
        FIXTURE_TIME = 0
        PARSE_CALLS = 0
        DTA_CALLS = 0
        FIRST_CALLS = 0
        NEXT_CALLS = 0
        PAUSE_CALLS = 0
        ROOT_CURSOR_COUNT = 0
    }
}
fn count_byte(value: u8) -> u16 {
    unsafe {
        var found: u16 = 0
        var i: u16 = 0
        while i < OUTPUT_LEN { if OUTPUT[i as usize] == value { found = found + 1 }; i = i + 1 }
        found
    }
}
fn check_pause(at: u16, code: u8) {
    unsafe {
        var i: u8 = 0
        while i < 30 {
            if OUTPUT[(at + i as u16) as usize] != PAUSE_MSG[i as usize] { std.process.exit(code as! i32) }
            i = i + 1
        }
        if OUTPUT[(at + 30) as usize] != 75 || OUTPUT[(at + 31) as usize] != 13 || OUTPUT[(at + 32) as usize] != 10 { std.process.exit((code + 1) as! i32) }
    }
}
fn check_wide_rows(entries: u8, expected_len: u16, expected_crlf: u16, expected_tabs: u16, code: u8) {
    reset()
    unsafe { RESULT_COUNT = entries }
    do_dir("/W\\r".as_ptr() as *mut u8)
    unsafe {
        if OUTPUT_LEN != expected_len || count_byte(13) != expected_crlf || count_byte(9) != expected_tabs { std.process.exit(code as! i32) }
        if OUTPUT[(OUTPUT_LEN - 17) as usize] != 32 || OUTPUT[(OUTPUT_LEN - 9) as usize] != entries + 48 { std.process.exit((code + 1) as! i32) }
    }
}
fn check_pattern(expected: *u8, code: u8) {
    unsafe {
        var i: u8 = 0
        while i < 12 {
            if SEARCH_PATTERN[i as usize] != std.ptr.read(expected.offset(i as! isize)) {
                print("FAIL parser case {code} byte {i}: got {SEARCH_PATTERN[i as usize]}, expected {std.ptr.read(expected.offset(i as! isize))}")
                std.process.exit(code as! i32)
            }
            i = i + 1
        }
    }
}
fn root_entry(slot: u16, name: *u8, attr: u8, size: u8) {
    unsafe {
        const entry = DIR_ROOT_A.as_mut_ptr().offset((slot * 32) as! isize)
        var i: isize = 0
        while i < 11 {
            std.ptr.write(entry.offset(i), std.ptr.read(name.offset(i)))
            i = i + 1
        }
        std.ptr.write(entry.offset(11), attr)
        std.ptr.write(entry.offset(28), size)
    }
}

fn root_entry_b(slot: u16, name: *u8, size: u8) {
    unsafe {
        const entry = DIR_ROOT_B.as_mut_ptr().offset((slot * 32) as! isize)
        var i: isize = 0
        while i < 11 { std.ptr.write(entry.offset(i), std.ptr.read(name.offset(i))); i = i + 1 }
        std.ptr.write(entry.offset(28), size)
    }
}

fn check_selection() {
    root_entry_b(0, "FOO     TXT".as_ptr(), 29)
    root_entry_b(1, "BAR     TXT".as_ptr(), 31)
    unsafe { std.ptr.write(DIR_ROOT_B.as_mut_ptr().offset(64), 0) }
    root_entry(0, "FOO        ".as_ptr(), 0, 1)
    root_entry(1, "FOO     HID".as_ptr(), 2, 2)
    root_entry(2, "OTHER   BIN".as_ptr(), 0, 3)
    root_entry(3, "FOO     TXT".as_ptr(), 0, 17)
    root_entry(4, "GONE    TXT".as_ptr(), 0, 5)
    root_entry(5, "OTHER   TXT".as_ptr(), 0, 6)
    root_entry(6, "FILLER  TMP".as_ptr(), 0, 7)
    root_entry(7, "FILLER2 TMP".as_ptr(), 0, 8)
    root_entry(8, "NUL     TXT".as_ptr(), 0, 73)
    root_entry(9, "NUL1    TXT".as_ptr(), 0, 91)
    root_entry(18, "FOO     END".as_ptr(), 0, 9)
    unsafe {
        std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(128), 0xE5)
        std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(17 * 32), 0)
        SEARCH_ROOT = true
        CURRENT_DRIVE = 0
    }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0 }
    reset()
    do_dir("NUL\r".as_ptr() as *mut u8)
    check_exact("NUL                 0  \r\n        1 File(s)".as_ptr(), 42, 100)
    unsafe {
        if ROOT_READ_COUNT != 0 || AH12_CALLS != 1 || HARNESS_FCB[16] != 0xFF || HARNESS_FCB[17] != 0xFF { std.process.exit(94) }
        if SEARCH1112_DTA[0] != 0 || SEARCH1112_DTA[1] != 78 || SEARCH1112_DTA[2] != 85 || SEARCH1112_DTA[3] != 76 || SEARCH1112_DTA[4] != 32 { std.process.exit(101) }
        var i: u8 = 5
        while i < 12 { if SEARCH1112_DTA[i as usize] != 32 { std.process.exit(92) }; i = i + 1 }
        i = 12
        while i < 33 { if SEARCH1112_DTA[i as usize] != 0 { std.process.exit(93) }; i = i + 1 }
    }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0 }
    reset()
    do_dir("CON.TXT\r".as_ptr() as *mut u8)
    check_exact("CON                 0  \r\n        1 File(s)".as_ptr(), 42, 110)
    unsafe { if ROOT_READ_COUNT != 0 || AH12_CALLS != 1 { std.process.exit(111) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0 }
    reset()
    do_dir("NUL.*\r".as_ptr() as *mut u8)
    check_exact("NUL                 0  \r\n        1 File(s)".as_ptr(), 42, 120)
    unsafe { if ROOT_READ_COUNT != 0 || AH12_CALLS != 1 { std.process.exit(121) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("NUL.TXT\r".as_ptr() as *mut u8)
    check_exact("NUL                 0  \r\n        1 File(s)".as_ptr(), 42, 122)
    unsafe { if ROOT_READ_COUNT != 0 || AH12_CALLS != 1 { std.process.exit(123) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("NUL1.TXT\r".as_ptr() as *mut u8)
    check_exact("NUL1     TXT       91  \r\n        1 File(s)".as_ptr(), 42, 130)
    unsafe { if ROOT_READ_COUNT == 0 || AH12_CALLS != 1 || ROOT_CURSOR_COUNT != 2 || ROOT_CURSOR_TRACE[0] != 9 || ROOT_CURSOR_TRACE[1] != 0xFFFF { std.process.exit(131) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("NU?.TXT\r".as_ptr() as *mut u8)
    check_exact("NUL      TXT       73  \r\n        1 File(s)".as_ptr(), 42, 132)
    unsafe { if ROOT_READ_COUNT == 0 || AH12_CALLS != 1 || ROOT_CURSOR_COUNT != 2 || ROOT_CURSOR_TRACE[0] != 8 || ROOT_CURSOR_TRACE[1] != 0xFFFF { std.process.exit(133) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("*.TXT\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\nOTHER    TXT        6  \r\nNUL      TXT       73  \r\nNUL1     TXT       91  \r\n        4 File(s)".as_ptr(), 117, 134)
    unsafe { if ROOT_READ_COUNT == 0 || AH12_CALLS != 4 || ROOT_CURSOR_COUNT != 5 || ROOT_CURSOR_TRACE[0] != 3 || ROOT_CURSOR_TRACE[1] != 5 || ROOT_CURSOR_TRACE[2] != 8 || ROOT_CURSOR_TRACE[3] != 9 || ROOT_CURSOR_TRACE[4] != 0xFFFF { std.process.exit(135) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("NUL?.TXT\r".as_ptr() as *mut u8)
    check_exact("NUL      TXT       73  \r\nNUL1     TXT       91  \r\n        2 File(s)".as_ptr(), 67, 136)
    unsafe { if ROOT_READ_COUNT == 0 || AH12_CALLS != 2 || ROOT_CURSOR_COUNT != 3 || ROOT_CURSOR_TRACE[0] != 8 || ROOT_CURSOR_TRACE[1] != 9 || ROOT_CURSOR_TRACE[2] != 0xFFFF { std.process.exit(137) } }
    unsafe { ROOT_READ_COUNT = 0; AH12_CALLS = 0; ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("foo.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\n        1 File(s)".as_ptr(), 42, 90)
    reset()
    do_dir("B:foo.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       29  \r\n        1 File(s)".as_ptr(), 42, 91)
    reset()
    do_dir("b:foo.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       29  \r\n        1 File(s)".as_ptr(), 42, 92)
    reset()
    do_dir("B:\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       29  \r\nBAR      TXT       31  \r\n        2 File(s)".as_ptr(), 67, 93)
    root_entry(0, "FOO        ".as_ptr(), 0, 1)
    root_entry(1, "FOO     HID".as_ptr(), 2, 2)
    root_entry(2, "OTHER   BIN".as_ptr(), 0, 3)
    root_entry(3, "FOO     TXT".as_ptr(), 0, 17)
    root_entry(4, "GONE    TXT".as_ptr(), 0, 5)
    root_entry(5, "OTHER   TXT".as_ptr(), 0, 6)
    // Slot 6 is the end marker. A later matching record must not leak out.
    unsafe { std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(6 * 32), 0) }
    root_entry(7, "FOO     END".as_ptr(), 0, 7)
    unsafe {
        std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(128), 0xE5)
        SEARCH_ROOT = true
        ROOT_CURSOR_COUNT = 0
    }
    reset()
    do_dir("foo\r".as_ptr() as *mut u8)
    check_exact("FOO                 1  \r\nFOO      TXT       17  \r\n        2 File(s)".as_ptr(), 67, 94)
    reset()
    do_dir("foo.\r".as_ptr() as *mut u8)
    check_exact("FOO                 1  \r\n        1 File(s)".as_ptr(), 42, 94)
    reset()
    do_dir("*.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\nOTHER    TXT        6  \r\n        2 File(s)".as_ptr(), 67, 95)
    unsafe {
        CURRENT_DRIVE = 0
        SWITCH_TO_B = 1
        AH12_CALLS = 0
        ROOT_CURSOR_COUNT = 0
    }
    reset()
    do_dir("*.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\nOTHER    TXT        6  \r\n        2 File(s)".as_ptr(), 67, 96)
    unsafe {
        if CURRENT_DRIVE != 1 || AH12_CALLS != 2 || ROOT_CURSOR_COUNT != 3 || ROOT_CURSOR_TRACE[0] != 3 || ROOT_CURSOR_TRACE[1] != 5 || ROOT_CURSOR_TRACE[2] != 0xFFFF { std.process.exit(97) }
        if HARNESS_FCB[0] != 0 || HARNESS_FCB[16] != 0xFF || HARNESS_FCB[17] != 0xFF || HARNESS_FCB[18] != 0x34 || HARNESS_FCB[19] != 0x12 { std.process.exit(98) }
        SWITCH_TO_B = 0
    }
    reset()
    do_dir("*.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       29  \r\nBAR      TXT       31  \r\n        2 File(s)".as_ptr(), 67, 99)
    unsafe {
        if HARNESS_FCB[0] != 0 || HARNESS_FCB[18] != 0x78 || HARNESS_FCB[19] != 0x56 { std.process.exit(100) }
        CURRENT_DRIVE = 0
    }
    reset()
    do_dir("missing\r".as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 96)

    // FINDNAME ignores read-only/archive bits but excludes hidden/system files for a normal FCB.
    root_entry(0, "A0      BIN".as_ptr(), 0x00, 10)
    root_entry(1, "A1      BIN".as_ptr(), 0x01, 11)
    root_entry(2, "A2      BIN".as_ptr(), 0x20, 12)
    root_entry(3, "A3      BIN".as_ptr(), 0x21, 13)
    root_entry(4, "HID     BIN".as_ptr(), 0x02, 14)
    root_entry(5, "SYS     BIN".as_ptr(), 0x04, 15)
    root_entry(6, "BOTH    BIN".as_ptr(), 0x06, 16)
    unsafe { std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(7 * 32), 0) }
    reset()
    unsafe { ROOT_CURSOR_COUNT = 0 }
    do_dir("*.bin\r".as_ptr() as *mut u8)
    check_exact("A0       BIN       10  \r\nA1       BIN       11  \r\nA2       BIN       12  \r\nA3       BIN       13  \r\n        4 File(s)".as_ptr(), 117, 125)
    unsafe {
        if ROOT_CURSOR_COUNT != 5 || ROOT_CURSOR_TRACE[0] != 0 || ROOT_CURSOR_TRACE[1] != 1 || ROOT_CURSOR_TRACE[2] != 2 || ROOT_CURSOR_TRACE[3] != 3 || ROOT_CURSOR_TRACE[4] != 0xFFFF { std.process.exit(126) }
    }
    reset()
    do_dir("*.bin /W\r".as_ptr() as *mut u8)
    check_exact("A0       BIN\tA1       BIN\tA2       BIN\tA3       BIN\t\r\n        4 File(s)".as_ptr(), 71, 127)
    unsafe { if ROOT_CURSOR_COUNT != 5 || ROOT_CURSOR_TRACE[0] != 0 || ROOT_CURSOR_TRACE[1] != 1 || ROOT_CURSOR_TRACE[2] != 2 || ROOT_CURSOR_TRACE[3] != 3 || ROOT_CURSOR_TRACE[4] != 0xFFFF { std.process.exit(141) } }
    reset()
    do_dir("hid.bin\r".as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 128)
    unsafe { if ROOT_CURSOR_COUNT != 1 || ROOT_CURSOR_TRACE[0] != 0xFFFF { std.process.exit(129) } }
    reset()
    do_dir("sys.bin\r".as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 130)
    unsafe { if ROOT_CURSOR_COUNT != 1 || ROOT_CURSOR_TRACE[0] != 0xFFFF { std.process.exit(131) } }
    // An extended FCB with both search bits set must admit both hidden/system records.
    unsafe {
        std.ptr.write(HARNESS_FCB.as_mut_ptr(), 0xFF)
        std.ptr.write(HARNESS_FCB.as_mut_ptr().offset(6), 0x06)
        std.ptr.write(HARNESS_FCB.as_mut_ptr().offset(7), 0)
        var i: u8 = 0
        while i < 11 { std.ptr.write(HARNESS_FCB.as_mut_ptr().offset((i + 8) as! isize), [63,63,63,63,63,63,63,63,66,73,78][i as usize]); i = i + 1 }
        SEARCH1112_FIRST = 1
        SEARCH1112_STATUS = 0
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[6] != 0x06 || SEARCH1112_DTA[19] != 0x00 { std.process.exit(132) }
        if HARNESS_FCB[23] != 0 || HARNESS_FCB[24] != 0 { std.process.exit(133) }
        SEARCH1112_FIRST = 0
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x01 || HARNESS_FCB[23] != 1 { std.process.exit(134) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x20 || HARNESS_FCB[23] != 2 { std.process.exit(135) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x21 || HARNESS_FCB[23] != 3 { std.process.exit(136) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x02 || HARNESS_FCB[23] != 4 { std.process.exit(137) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x04 || HARNESS_FCB[23] != 5 { std.process.exit(138) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || SEARCH1112_DTA[19] != 0x06 || HARNESS_FCB[23] != 6 { std.process.exit(139) }
        fcb_search1112()
        if SEARCH1112_STATUS != 0xFF || HARNESS_FCB[23] != 0xFF || HARNESS_FCB[24] != 0xFF { std.process.exit(140) }
        std.ptr.write(HARNESS_FCB.as_mut_ptr(), 0)
    }

    // A full two-sector root has no end marker; slot 31 is still searchable.
    var slot: u16 = 0
    while slot < 31 {
        root_entry(slot, "FILLER  BIN".as_ptr(), 0, slot as! u8)
        slot = slot + 1
    }
    root_entry(31, "LAST    BIN".as_ptr(), 0, 31)
    unsafe {
        std.ptr.write((std.ptr.addr_of_mut(mut DPB_A) as *mut u16).offset(1), 32)
        ROOT_CURSOR_COUNT = 0
        ROOT_READ_COUNT = 0
        CURRENT_DRIVE = 0
    }
    reset()
    do_dir("last.bin\r".as_ptr() as *mut u8)
    check_exact("LAST     BIN       31  \r\n        1 File(s)".as_ptr(), 42, 116)
    unsafe {
        if ROOT_CURSOR_COUNT != 2 || ROOT_CURSOR_TRACE[0] != 31 || ROOT_CURSOR_TRACE[1] != 0xFFFF { std.process.exit(117) }
        if ROOT_READ_COUNT != 32 { std.process.exit(118) }
        std.ptr.write((std.ptr.addr_of_mut(mut DPB_A) as *mut u16).offset(1), 31)
        ROOT_CURSOR_COUNT = 0
        ROOT_READ_COUNT = 0
    }
    reset()
    do_dir("last.bin\r".as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 119)
    unsafe {
        if ROOT_CURSOR_COUNT != 1 || ROOT_CURSOR_TRACE[0] != 0xFFFF { std.process.exit(120) }
        if ROOT_READ_COUNT != 31 { std.process.exit(121) }
        std.ptr.write((std.ptr.addr_of_mut(mut DPB_A) as *mut u16).offset(1), 32)
        ROOT_CURSOR_COUNT = 0
        ROOT_READ_COUNT = 0
    }
    reset()
    do_dir("absent.bin\r".as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 122)
    unsafe {
        if ROOT_CURSOR_COUNT != 1 || ROOT_CURSOR_TRACE[0] != 0xFFFF { std.process.exit(123) }
        if ROOT_READ_COUNT != 32 { std.process.exit(124) }
    }
    root_entry(3, "OTHER   TXT".as_ptr(), 0, 4)
    var slot: u16 = 6
    while slot < 15 {
        root_entry(slot, "UNRELATED  ".as_ptr(), 0, slot as! u8)
        slot = slot + 1
    }
    root_entry(15, "FOO1    TXT".as_ptr(), 0, 8)
    root_entry(16, "FOO2    TXT".as_ptr(), 0, 9)
    unsafe { std.ptr.write(DIR_ROOT_A.as_mut_ptr().offset(17 * 32), 0) }
    root_entry(18, "FOO3    TXT".as_ptr(), 0, 10)
    unsafe { ROOT_CURSOR_COUNT = 0 }
    reset()
    do_dir("foo?.txt\r".as_ptr() as *mut u8)
    check_exact("FOO1     TXT        8  \r\nFOO2     TXT        9  \r\n        2 File(s)".as_ptr(), 67, 97)
    unsafe {
        if ROOT_CURSOR_COUNT != 3 || ROOT_CURSOR_TRACE[0] != 15 || ROOT_CURSOR_TRACE[1] != 16 || ROOT_CURSOR_TRACE[2] != 0xFFFF { std.process.exit(98) }
    }
    root_entry(3, "FOO     TXT".as_ptr(), 0, 17)
    reset()
    do_dir("foo.txt /W\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT\t\r\n        1 File(s)".as_ptr(), 32, 103)
    unsafe { if DIR_WIDE != 1 || DIR_PAUSE != 0 { std.process.exit(104) } }

    reset()
    do_dir("foo.txt/w\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT\t\r\n        1 File(s)".as_ptr(), 32, 105)

    reset()
    do_dir("foo.txt /P\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\n        1 File(s)".as_ptr(), 42, 112)
    unsafe { if DIR_PAUSE != 1 || PAUSE_CALLS != 0 { std.process.exit(113) } }

    reset()
    do_dir("foo.txt/p\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\n        1 File(s)".as_ptr(), 42, 114)
    unsafe { if DIR_PAUSE != 1 || PAUSE_CALLS != 0 { std.process.exit(115) } }

    reset()
    do_dir("foo.txt/Q/W\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT\t\r\n        1 File(s)".as_ptr(), 32, 106)
    unsafe { if DIR_WIDE != 1 { std.process.exit(107) } }

    reset()
    do_dir("b:fOo.TxT /p /w\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT\t\r\n        1 File(s)".as_ptr(), 32, 108)
    unsafe { if DIR_WIDE != 1 || DIR_PAUSE != 1 { std.process.exit(109) } }

    // Switch state belongs to one command only.
    reset()
    do_dir("foo.txt\r".as_ptr() as *mut u8)
    check_exact("FOO      TXT       17  \r\n        1 File(s)".as_ptr(), 42, 110)
    unsafe { if DIR_WIDE != 0 || DIR_PAUSE != 0 { std.process.exit(111) } }

    unsafe { SEARCH_ROOT = false }
}

fn main() {
    check_selection()
    reset()
    do_dir("\r".as_ptr() as *mut u8)
    check_prefix("FOO      BAR205419896  \r\n".as_ptr(), 25, 11)
    unsafe {
        if PARSE_CALLS != 1 || DTA_CALLS != 1 || FIRST_CALLS != 1 || NEXT_CALLS != 1 { std.process.exit(12) }
        if OUTPUT[8] != 32 || OUTPUT[9] != 66 || OUTPUT[10] != 65 || OUTPUT[11] != 82 { std.process.exit(13) }
        if OUTPUT[12] != 50 || OUTPUT[20] != 54 || OUTPUT[21] != 32 || OUTPUT[22] != 32 || OUTPUT[23] != 13 || OUTPUT[24] != 10 { std.process.exit(14) }
    }
    reset()
    do_dir("/W\r".as_ptr() as *mut u8)
    check_prefix("FOO      BAR\t\r\n".as_ptr(), 15, 15)
    unsafe {
        if DIR_WIDE != 1 || PARSE_CALLS != 1 || DTA_CALLS != 1 || FIRST_CALLS != 1 || NEXT_CALLS != 1 { std.process.exit(16) }
    }
    reset()
    unsafe { RESULT_COUNT = 0 }
    do_dir([13].as_ptr() as *mut u8)
    check_exact("File not found".as_ptr(), 14, 17)
    unsafe { if FIRST_CALLS != 1 || NEXT_CALLS != 0 { std.process.exit(18) } }

    reset()
    do_dir([13].as_ptr() as *mut u8)
    check_exact("FOO      BAR205419896  \r\n        1 File(s)".as_ptr(), 42, 19)

    reset()
    unsafe { RESULT_COUNT = 2 }
    do_dir([13].as_ptr() as *mut u8)
    check_exact("FOO      BAR205419896  \r\nFOO      BAR205419896  \r\n        2 File(s)".as_ptr(), 67, 20)

    reset()
    unsafe { FIXTURE_DATE = (44 << 9) | (6 << 5) | 7; FIXTURE_TIME = (1 << 11) | (5 << 5) }
    do_dir([13].as_ptr() as *mut u8)
    check_exact([70,79,79,32,32,32,32,32,32,66,65,82,50,48,53,52,49,57,56,57,54,32,32,32,54,45,48,55,45,50,52,32,32,32,49,58,48,53,97,13,10,32,32,32,32,32,32,32,32,49,32,70,105,108,101,40,115,41].as_ptr(), 58, 21)

    reset()
    unsafe { FIXTURE_DATE = (44 << 9) | (6 << 5) | 7; FIXTURE_TIME = (12 << 11) }
    do_dir([13].as_ptr() as *mut u8)
    check_exact([70,79,79,32,32,32,32,32,32,66,65,82,50,48,53,52,49,57,56,57,54,32,32,32,54,45,48,55,45,50,52,32,32,49,50,58,48,48,112,13,10,32,32,32,32,32,32,32,32,49,32,70,105,108,101,40,115,41].as_ptr(), 58, 22)

    reset()
    unsafe { FIXTURE_DATE = (44 << 9) | (6 << 5) | 7; FIXTURE_TIME = (13 << 11) | (5 << 5) }
    do_dir([13].as_ptr() as *mut u8)
    check_exact([70,79,79,32,32,32,32,32,32,66,65,82,50,48,53,52,49,57,56,57,54,32,32,32,54,45,48,55,45,50,52,32,32,32,49,58,48,53,112,13,10,32,32,32,32,32,32,32,32,49,32,70,105,108,101,40,115,41].as_ptr(), 58, 23)
    reset()
    unsafe { FIXTURE_DATE = (44 << 9) | (6 << 5) | 7 }
    do_dir([13].as_ptr() as *mut u8)
    check_exact([70,79,79,32,32,32,32,32,32,66,65,82,50,48,53,52,49,57,56,57,54,32,32,32,54,45,48,55,45,50,52,13,10,32,32,32,32,32,32,32,32,49,32,70,105,108,101,40,115,41].as_ptr(), 50, 24)


    check_wide_rows(4, 71, 1, 4, 25)
    check_wide_rows(5, 83, 1, 4, 27)
    check_wide_rows(6, 98, 2, 5, 29)

    reset()
    unsafe { RESULT_COUNT = 22 }
    do_dir("/P\\r".as_ptr() as *mut u8)
    unsafe { if PAUSE_CALLS != 0 { std.process.exit(31) } }

    reset()
    unsafe { RESULT_COUNT = 23 }
    do_dir("/P\\r".as_ptr() as *mut u8)
    unsafe { if PAUSE_CALLS != 1 { std.process.exit(32) } }
    check_pause(23 * 25, 33)

    reset()
    unsafe { RESULT_COUNT = 110 }
    do_dir("/W /P\\r".as_ptr() as *mut u8)
    unsafe { if PAUSE_CALLS != 0 { std.process.exit(35) } }

    reset()
    unsafe { RESULT_COUNT = 115 }
    do_dir("/W /P\\r".as_ptr() as *mut u8)
    unsafe { if PAUSE_CALLS != 1 { std.process.exit(36) } }
    check_pause(23 * 66, 37)

    reset()
    unsafe { RESULT_COUNT = 116 }
    do_dir("/W /P\\r".as_ptr() as *mut u8)
    unsafe { if PAUSE_CALLS != 1 { std.process.exit(39) } }
    reset()
    do_dir([13].as_ptr() as *mut u8)
    check_pattern([0,63,63,63,63,63,63,63,63,63,63,63].as_ptr(), 41)

    reset()
    do_dir("B:\r".as_ptr() as *mut u8)
    check_pattern([2,63,63,63,63,63,63,63,63,63,63,63].as_ptr(), 42)

    reset()
    do_dir("foo\r".as_ptr() as *mut u8)
    check_pattern([0,70,79,79,32,32,32,32,32,63,63,63].as_ptr(), 43)

    reset()
    do_dir("foo.\r".as_ptr() as *mut u8)
    check_pattern([0,70,79,79,32,32,32,32,32,32,32,32].as_ptr(), 44)

    reset()
    do_dir("*.TXT\r".as_ptr() as *mut u8)
    check_pattern([0,63,63,63,63,63,63,63,63,84,88,84].as_ptr(), 45)

    reset()
    do_dir("ab?c.??t\r".as_ptr() as *mut u8)
    check_pattern([0,65,66,63,67,32,32,32,32,63,63,84].as_ptr(), 46)

    reset()
    do_dir("foo.txt\r".as_ptr() as *mut u8)
    check_pattern([0,70,79,79,32,32,32,32,32,84,88,84].as_ptr(), 47)
    println("DIR AH=29h first-search drive/name/extension bytes passed: empty, B:, name, trailing dot, *.TXT, question marks, lowercase")
    println("DIR production do_dir exact /W 4/5/6-entry rows and normal/combined /P pause boundaries passed")
}

EOF

"$ANDLANG" build "$work/production.and" -o "$work/production-check"
perl -e 'alarm 5; exec @ARGV' -- "$work/production-check"
