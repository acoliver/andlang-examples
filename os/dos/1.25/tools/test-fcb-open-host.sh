#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_OPEN_HOST_WORK:-${TMPDIR:?}/dos125/fcb-open-host-20261227}"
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
@repr(C)
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
static mut BUFSECDRV: u8 = 0
static mut FCBDATA: [u8; 3002] = [0; 3002]
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 16, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut LASTENT: u16 = 0
static mut OPENED: u16 = 0xFFFF
static mut FAT_LOADS: u16 = 0
static mut DIR_READS: u16 = 0
static mut DIR_WRITES: u16 = 0
static mut FATDIRTY0: u8 = 0
static mut FATDIRTY1: u8 = 0
static mut FATDIRTY2: u8 = 0
static mut FATDIRTY3: u8 = 0
static mut TESTCASE: u8 = 0
static mut SKIPPED_BEFORE: [u8; 64] = [0; 64]
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { get_dpb(drv) }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    unsafe { DIR_READS = DIR_READS + 1 }
    if sec != 4 { return 1 }
    0
}
const DEV_PRN: u8 = 0xFB
const DEV_LST: u8 = 0xFC
const DEV_NUL: u8 = 0xFD
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
@unchecked
fn date16() -> u32 { 0x12345678 }
@unchecked
fn set_ext(fcb: *mut u8, a: u8, b: u8, c: u8) {
    unsafe {
        std.ptr.write(fcb.offset(9), a)
        std.ptr.write(fcb.offset(10), b)
        std.ptr.write(fcb.offset(11), c)
    }
}
@unchecked
fn open_ent(_drv: u8, fcb: *mut u8, ent: u16) -> u8 {
    unsafe {
        OPENED = ent
        std.ptr.write(fcb.offset(16), 0x34)
        std.ptr.write(fcb.offset(17), 0x12)
        std.ptr.write(fcb.offset(18), 0)
        std.ptr.write(fcb.offset(19), 0)
        std.ptr.write(fcb.offset(20), 0x78)
        std.ptr.write(fcb.offset(21), 0x56)
        std.ptr.write(fcb.offset(22), 0x34)
        std.ptr.write(fcb.offset(23), 0x12)
        std.ptr.write(fcb.offset(24), 0x40)
        std.ptr.write(fcb.offset(25), ent as! u8)
        std.ptr.write(fcb.offset(26), 0)
    }
    0
}
@unchecked
fn load_fat(_drv: u8) -> u8 { unsafe { FAT_LOADS = FAT_LOADS + 1 }; 0 }
@unchecked
fn flush_dirty() -> u8 { 0 }
@unchecked
fn write_fat(_drv: u8) -> u8 { 0 }
@unchecked
fn disk_write_lba(_drv: u8, _sec: u16, _count: u16, _src: *mut u8) -> u8 { unsafe { DIR_WRITES = DIR_WRITES + 1 }; 0 }
static mut PARSE29_DS: u16 = 0
static mut PARSE29_SI: u16 = 0
static mut PARSE29_ES: u16 = 0
static mut PARSE29_DI: u16 = 0
static mut PARSE29_AL: u8 = 0
static mut PARSE29_RESULT: u8 = 0
static mut PARSE29_POS: u16 = 0
static mut PARSE29_LEN: u16 = 0
static mut PARSE29_FPOS: u16 = 0
static mut PARSE29_AMB: u8 = 0
static mut PARSE29_INBUF: [u8; 128] = [0; 128]
static mut PARSE29_FCB: [u8; 16] = [0; 16]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut OPEN15_DS: u16 = 0
static mut OPEN15_DX: u16 = 0
static mut OPEN15_STATUS: u8 = 0
static mut FCBSEQ_DS: u16 = 0
static mut FCBSEQ_DX: u16 = 0
static mut FCBSEQ_FN: u16 = 0
static mut FCBSEQ_STATUS: u8 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
@unchecked
fn drive_count() -> u8 { 2 }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]) }; i = i + 1 }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }; i = i + 1 }
}
@unchecked
fn parse_input(text: *mut u8, fcb: *mut u8) -> u8 {
    unsafe {
        var i: u16 = 0
        while std.ptr.read(text.offset(i as! isize)) != 0 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(text.offset(i as! isize))); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), 0)
        i = 0
        while i < 16 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x2000 + i) as! isize), 0); i = i + 1 }
        PARSE29_DS = 0
        PARSE29_SI = 0x1000
        PARSE29_ES = 0
        PARSE29_DI = 0x2000
        PARSE29_AL = 1
        parse29()
        far_copy_to_seg(0, PARSE29_DI, PARSE29_FCB.as_mut_ptr(), 16)
        i = 0
        while i < 16 { std.ptr.write(fcb.offset(i as! isize), PARSE29_FCB[i as usize]); i = i + 1 }
        PARSE29_RESULT
    }
}
fn set_entry(slot: u16, first: u8, name: *mut u8, len: u8) {
    unsafe {
        const base = slot * 32
        std.ptr.write(DIRSECT.as_mut_ptr().offset(base as! isize), first)
        var i: u16 = 1
        while i < len as u16 { std.ptr.write(DIRSECT.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        while i < 11 { std.ptr.write(DIRSECT.as_mut_ptr().offset((base + i) as! isize), 32); i = i + 1 }
    }
}
fn set_attr(slot: u16, attr: u8) {
    unsafe { std.ptr.write(DIRSECT.as_mut_ptr().offset((slot * 32 + 11) as! isize), attr) }
}
@unchecked
fn fcb_read_seq_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
@unchecked
fn fcb_write_seq_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
@unchecked
fn fcb_create(_drv: u8, _fcb: *mut u8, _attr: u8) -> u8 { 0 }
fn check_extended_open(name: *mut u8, attr: u8, expected: u16, result: u8) {
    unsafe {
        var normal: [u8; 37] = [0; 37]
        const parse_status = parse_input(name, normal.as_mut_ptr())
        check(parse_status == 0 || parse_status == 1, 83)
        var i: u16 = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x3000 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3000), 0xFF)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3001), 0x91)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3002), 0x82)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3003), 0x73)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3004), 0x64)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3005), 0x55)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3006), attr)
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x3007 + i) as! isize), normal[i as usize]); i = i + 1 }
        OPEN15_DS = 0
        OPEN15_DX = 0x3000
        OPENED = 0xFFFF
        fcb_open15()
        check(OPEN15_STATUS == result, 84)
        check(OPENED == expected, 85)
        check(MEMORY[0x3000] == 0xFF && MEMORY[0x3001] == 0x91 && MEMORY[0x3002] == 0x82, 86)
        check(MEMORY[0x3003] == 0x73 && MEMORY[0x3004] == 0x64 && MEMORY[0x3005] == 0x55, 87)
        check(MEMORY[0x3006] == attr, 88)
    }
}
fn check_extended_close(name: *mut u8, attr: u8, expected: u16) {
    unsafe {
        var normal: [u8; 37] = [0; 37]
        const parse_status = parse_input(name, normal.as_mut_ptr())
        check(parse_status == 0 || parse_status == 1, 89)
        var i: u16 = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x3000 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3000), 0xFF)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3001), 0x31)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3002), 0x42)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3003), 0x53)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3004), 0x64)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3005), 0x75)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3006), attr)
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x3007 + i) as! isize), normal[i as usize]); i = i + 1 }
        OPEN15_DS = 0
        OPEN15_DX = 0x3000
        fcb_open15()
        check(OPEN15_STATUS == 0 && OPENED == expected, 90)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3007 + 24), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3007 + 16), 0xAA)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x3007 + 17), 0xBB)
        FCBSEQ_DS = 0
        FCBSEQ_DX = 0x3000
        FCBSEQ_FN = 0x10
        fcb_seq_work()
        check(FCBSEQ_STATUS == 0, 91)
        check(DIRSECT[expected as usize * 32 + 28] == 0xAA, 92)
        check(DIRSECT[expected as usize * 32 + 29] == 0xBB, 93)
        check(MEMORY[0x3000] == 0xFF && MEMORY[0x3001] == 0x31, 94)
        check(MEMORY[0x3002] == 0x42 && MEMORY[0x3003] == 0x53, 95)
        check(MEMORY[0x3004] == 0x64 && MEMORY[0x3005] == 0x75, 96)
        check(MEMORY[0x3006] == attr, 97)
    }
}
fn check_nul_open_close() {
    unsafe {
        var name: [u8; 12] = [78,85,76,32,32,32,32,32,84,88,84,0]
        var near: [u8; 12] = [78,85,76,49,32,32,32,32,84,88,84,0]
        set_entry(9, 0x4E, name.as_mut_ptr(), 11)
        set_entry(10, 0x4E, near.as_mut_ptr(), 11)
        std.ptr.write(DIRSECT.as_mut_ptr().offset((9 * 32 + 28) as! isize), 73)
        std.ptr.write(DIRSECT.as_mut_ptr().offset((10 * 32 + 28) as! isize), 91)
        set_entry(11, 0, name.as_mut_ptr(), 11)
        var nul: [u8; 9] = [78,85,76,46,84,88,84,0,0]
        var wildcard: [u8; 9] = [78,85,63,46,84,88,84,0,0]
        var near_text: [u8; 10] = [78,85,76,49,46,84,88,84,0,0]
        check_open(wildcard.as_mut_ptr(), 9, 0)
        check_open(near_text.as_mut_ptr(), 10, 0)

        var fcb: [u8; 37] = [0; 37]
        check(parse_input(nul.as_mut_ptr(), fcb.as_mut_ptr()) == 0, 98)
        fcb[12] = 0x5A
        fcb[25] = 0xA1
        fcb[26] = 0xB2
        fcb[27] = 0xC3
        fcb[28] = 0xD4
        fcb[29] = 0xE5
        fcb[30] = 0xF6
        fcb[31] = 0x17
        fcb[32] = 0x28
        fcb[33] = 0x39
        fcb[34] = 0x4A
        fcb[35] = 0x5B
        fcb[36] = 0x6C
        const reads_before = DIR_READS
        const writes_before = DIR_WRITES
        const fat_before = FAT_LOADS
        var i: u16 = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x3F00 + i) as! isize), fcb[i as usize]); i = i + 1 }
        OPEN15_DS = 0
        OPEN15_DX = 0x3F00
        fcb_open15()
        check(OPEN15_STATUS == 0, 99)
        i = 0
        while i < 37 { fcb[i as usize] = MEMORY[(0x3F00 + i) as usize]; i = i + 1 }
        check(fcb[13] == 0 && fcb[14] == 128 && fcb[15] == 0, 100)
        check(fcb[16] == 0 && fcb[17] == 0 && fcb[18] == 0 && fcb[19] == 0, 101)
        check(fcb[20] == 0x34 && fcb[21] == 0x12 && fcb[22] == 0x78 && fcb[23] == 0x56, 102)
        check(fcb[24] == DEV_NUL, 103)
        check(fcb[12] == 0x5A && fcb[25] == 0xA1 && fcb[26] == 0xB2 && fcb[27] == 0xC3 && fcb[28] == 0xD4, 104)
        check(fcb[29] == 0xE5 && fcb[30] == 0xF6 && fcb[31] == 0x17 && fcb[32] == 0x28, 105)
        check(fcb[33] == 0x39 && fcb[34] == 0x4A && fcb[35] == 0x5B && fcb[36] == 0x6C, 106)
        check(DIR_READS == reads_before && DIR_WRITES == writes_before && FAT_LOADS == fat_before, 107)
        FCBSEQ_DS = 0
        FCBSEQ_DX = 0x3F00
        FCBSEQ_FN = 0x10
        fcb_seq_work()
        check(FCBSEQ_STATUS == 0, 108)
        check(DIR_READS == reads_before && DIR_WRITES == writes_before, 109)

        var extended: [u8; 44] = [0xA5; 44]
        extended[0] = 0xFF
        extended[1] = 0x81
        extended[2] = 0x72
        extended[3] = 0x63
        extended[4] = 0x54
        extended[5] = 0x45
        extended[6] = 0
        i = 0
        while i < 37 { extended[(7 + i) as usize] = fcb[i as usize]; i = i + 1 }
        extended[7] = 0
        extended[7 + 12] = 0x5A
        extended[7 + 25] = 0x91
        extended[7 + 26] = 0x82
        extended[7 + 27] = 0x73
        extended[7 + 28] = 0x64
        extended[7 + 29] = 0x55
        extended[7 + 30] = 0x46
        extended[7 + 31] = 0x37
        extended[7 + 32] = 0x28
        extended[7 + 33] = 0x19
        extended[7 + 34] = 0x2A
        extended[7 + 35] = 0x3B
        extended[7 + 36] = 0x4C
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x4000 + i) as! isize), extended[i as usize]); i = i + 1 }
        OPEN15_DS = 0
        OPEN15_DX = 0x4000
        fcb_open15()
        check(OPEN15_STATUS == 0, 110)
        i = 0
        while i < 44 { extended[i as usize] = MEMORY[(0x4000 + i) as usize]; i = i + 1 }
        check(extended[7 + 13] == 0 && extended[7 + 14] == 128 && extended[7 + 24] == DEV_NUL, 111)
        check(extended[7 + 12] == 0x5A && extended[7 + 25] == 0x91 && extended[7 + 36] == 0x4C, 112)
        check(extended[1] == 0x81 && extended[2] == 0x72 && extended[3] == 0x63 && extended[4] == 0x54 && extended[5] == 0x45, 113)
        check(DIR_READS == reads_before && DIR_WRITES == writes_before && FAT_LOADS == fat_before, 114)
        FCBSEQ_DS = 0
        FCBSEQ_DX = 0x4000
        FCBSEQ_FN = 0x10
        fcb_seq_work()
        check(FCBSEQ_STATUS == 0, 115)
        check(DIR_READS == reads_before && DIR_WRITES == writes_before, 116)
    }
}
fn check_open(text: *mut u8, expected: u16, result: u8) {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        const parse_result = parse_input(text, fcb.as_mut_ptr())
        check(parse_result == 0 || parse_result == 1, 50)
        check(fcb[0] == 0, 51)
        TESTCASE = TESTCASE + 1
        OPENED = 0xFFFF
        check(fcb_open(0, fcb.as_mut_ptr()) == result, 60 + TESTCASE)
        check(OPENED == expected, 4)
        if result == 0 { check(FAT_LOADS > 0, 5) }
    }
}
fn check_name_close(text: *mut u8) {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        const parse_result = parse_input(text, fcb.as_mut_ptr())
        check(parse_result == 0 || parse_result == 1, 70)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && OPENED == 3, 71)
        const writes_before = DIR_WRITES
        var i: u16 = 0
        while i < 64 { std.ptr.write(SKIPPED_BEFORE.as_mut_ptr().offset(i as! isize), DIRSECT[i as usize]); i = i + 1 }
        std.ptr.write(fcb.as_mut_ptr().offset(24), 0)
        std.ptr.write(fcb.as_mut_ptr().offset(16), 0xAA)
        std.ptr.write(fcb.as_mut_ptr().offset(17), 0xBB)
        std.ptr.write(fcb.as_mut_ptr().offset(18), 0xCC)
        std.ptr.write(fcb.as_mut_ptr().offset(19), 0xDD)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 72)
        check(DIR_WRITES == writes_before + 1, 73)
        i = 0
        while i < 64 {
            check(DIRSECT[i as usize] == SKIPPED_BEFORE[i as usize], 74)
            i = i + 1
        }
        check(DIRSECT[3 * 32 + 28] == 0xAA && DIRSECT[3 * 32 + 29] == 0xBB, 75)
        check(DIRSECT[3 * 32 + 30] == 0xCC && DIRSECT[3 * 32 + 31] == 0xDD, 76)
        check(DIRSECT[3 * 32 + 26] == 3 && DIRSECT[3 * 32 + 27] == 0, 77)
        check(fcb[24] == 0, 78)
        fcb[24] = 0x40
        // A clean close is a no-op. A dirty close rejects another drive and a missing name.
        check(fcb_close(0, fcb.as_mut_ptr()) == 0 && DIR_WRITES == writes_before + 1, 79)
        std.ptr.write(fcb.as_mut_ptr(), 2)
        std.ptr.write(fcb.as_mut_ptr().offset(24), 0)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0xFF && DIR_WRITES == writes_before + 1, 80)
        std.ptr.write(fcb.as_mut_ptr(), 0)
        var missing: [u8; 12] = [78,79,84,72,69,82,32,32,65,83,77,0]
        check(parse_input(missing.as_mut_ptr(), fcb.as_mut_ptr()) == 0, 81)
        std.ptr.write(fcb.as_mut_ptr().offset(24), 0)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0xFF && DIR_WRITES == writes_before + 1, 82)
    }
}
fn check_selector_open(text: *mut u8, expected: u16) {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        check(parse_input(text, fcb.as_mut_ptr()) == 0, 58)
        set_ext(fcb.as_mut_ptr(), 65, 83, 77)
        check(fcb[1] == 84 && fcb[2] == 69 && fcb[3] == 83 && fcb[4] == 84, 59)
        check(fcb[9] == 65 && fcb[10] == 83 && fcb[11] == 77, 60)
        OPENED = 0xFFFF
        check(fcb_open(0, fcb.as_mut_ptr()) == 0, 61)
        check(OPENED == expected, 62)
    }
}
@unchecked
fn check(value: bool, code: u8) { if !value { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn main() {
    unsafe {
        var first: [u8; 11] = [84,69,83,84,32,32,32,32,65,83,77]
        var next: [u8; 11] = [84,69,83,84,49,50,51,52,65,83,77]
        var other_ext: [u8; 11] = [84,69,83,84,32,32,32,32,66,73,78]
        var other: [u8; 11] = [79,84,72,69,82,32,32,32,65,83,77]
        var hidden_name: [u8; 11] = [72,73,68,68,69,78,32,32,65,83,77]
        var system_name: [u8; 11] = [83,89,83,84,69,77,32,32,65,83,77]
        var after_end: [u8; 11] = [65,70,84,69,82,32,32,32,65,83,77]
        set_entry(0, 0xE5, first.as_mut_ptr(), 11)
        set_entry(1, 0x54, first.as_mut_ptr(), 11)
        set_attr(1, 2)
        set_entry(2, 0x54, first.as_mut_ptr(), 11)
        set_attr(2, 4)
        set_entry(3, 0x54, first.as_mut_ptr(), 11)
        set_entry(4, 0x54, next.as_mut_ptr(), 11)
        set_attr(4, 1)
        set_entry(5, 0x54, other_ext.as_mut_ptr(), 11)
        set_entry(6, 0x48, hidden_name.as_mut_ptr(), 11)
        set_attr(6, 2)
        set_entry(7, 0x53, system_name.as_mut_ptr(), 11)
        set_attr(7, 4)
        set_entry(8, 0x4F, other.as_mut_ptr(), 11)
        set_entry(9, 0, first.as_mut_ptr(), 11)
        set_entry(10, 0x41, after_end.as_mut_ptr(), 11)
        var exact: [u8; 9] = [84,69,83,84,46,65,83,77,0]
        check_open(exact.as_mut_ptr(), 3, 0)
        var wildcard: [u8; 10] = [84,69,83,84,42,46,65,83,77,0]
        check_open(wildcard.as_mut_ptr(), 3, 0)
        var all: [u8; 4] = [42,46,42,0]
        check_open(all.as_mut_ptr(), 3, 0)
        var hidden: [u8; 11] = [72,73,68,68,69,78,46,65,83,77,0]
        check_open(hidden.as_mut_ptr(), 0xFFFF, 0xFF)
        var system: [u8; 11] = [83,89,83,84,69,77,46,65,83,77,0]
        check_open(system.as_mut_ptr(), 0xFFFF, 0xFF)
        var readonly: [u8; 13] = [84,69,83,84,49,50,51,52,46,65,83,77,0]
        check_open(readonly.as_mut_ptr(), 4, 0)
        var missing: [u8; 8] = [77,73,83,83,73,78,71,0]
        check_open(missing.as_mut_ptr(), 0xFFFF, 0xFF)
        var blank: [u8; 1] = [0]
        check_open(blank.as_mut_ptr(), 0xFFFF, 0xFF)
        var wrong_ext: [u8; 9] = [84,69,83,84,46,84,88,84,0]
        check_open(wrong_ext.as_mut_ptr(), 0xFFFF, 0xFF)
        var wildcard_after_end: [u8; 11] = [65,70,84,69,82,42,46,65,83,77,0]
        check_open(wildcard_after_end.as_mut_ptr(), 0xFFFF, 0xFF)
        var selector: [u8; 9] = [84,69,83,84,46,66,68,69,0]
        check_selector_open(selector.as_mut_ptr(), 3)
        check_extended_open(exact.as_mut_ptr(), 0, 3, 0)
        check_extended_open(exact.as_mut_ptr(), 2, 1, 0)
        check_extended_open(exact.as_mut_ptr(), 4, 2, 0)
        check_extended_open(exact.as_mut_ptr(), 6, 1, 0)
        check_extended_open(wildcard.as_mut_ptr(), 2, 1, 0)
        check_extended_open(wildcard.as_mut_ptr(), 0, 3, 0)
        check_extended_open(hidden.as_mut_ptr(), 0, 0xFFFF, 0xFF)
        check_extended_open(hidden.as_mut_ptr(), 2, 6, 0)
        check_extended_close(exact.as_mut_ptr(), 2, 1)
        check_extended_close(exact.as_mut_ptr(), 4, 2)
        check_name_close(exact.as_mut_ptr())
        check_name_close(wildcard.as_mut_ptr())
        check_nul_open_close()
        print("FCB open/close directory host test passed")
    }
}
EOF

# Extract the actual kernel parser and directory-open routines.
awk '/^fn parse29\(/ { copy=1 } copy { print } copy && /^}$/ { exit }' "$kernel_source" | sed 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
extract_functions "$kernel_source" parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse find_file find_file_matching fcb_open fcb_open_matching fcb_close fcb_close_matching fcb_stage_in fcb_stage_out fcb_normalize fcb_drive fcb_open15 fcb_seq_work device_id open_device \
    | sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: parsed FCBs exercise production OPEN and CLOSE against in-memory directory sectors\n'
