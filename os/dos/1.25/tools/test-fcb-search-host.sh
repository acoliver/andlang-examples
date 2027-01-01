#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_SEARCH_HOST_WORK:-${TMPDIR:?}/dos125/fcb-search-host-20261228}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"

awk -v wanted=" device_id fcb_search fcb_find_first fcb_find_next fcb_drive fcb_search1112 " '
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
' "$kernel_source" >"$work/extracted.and"
sed -i '' 's/std\.x86\.far_copy_to_seg(DMA_SEG, DMA_OFF, SEARCH1112_DTA\.as_ptr(), 40)/host_dta_copy(SEARCH1112_DTA.as_ptr(), 40)/; s/std\.x86\.far_copy_to_seg(DMA_SEG, DMA_OFF, SEARCH1112_DTA\.as_ptr(), 33)/host_dta_copy(SEARCH1112_DTA.as_ptr(), 33)/' "$work/extracted.and"

cat >"$work/harness.and" <<'EOF'
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
const DEV_PRN: u8 = 0xFB
const DEV_LST: u8 = 0xFC
const DEV_NUL: u8 = 0xFD
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 2, maxent: 32, firrec: 20, maxclus: 20, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut MEDIA: [u8; 1024] = [0; 1024]
static mut READS: u16 = 0
static mut SEARCH_DPBS: u16 = 0
static mut GET_DPBS: u16 = 0
static mut FCBDATA: [u8; 44] = [0; 44]
static mut INPUT_FCB: [u8; 44] = [0; 44]
static mut DMA_RESULT: [u8; 40] = [0; 40]
static mut DEVICE_DTA: [u8; 42] = [0xA5; 42]
static mut DEVICE_DTA_LENGTH: u16 = 0
static mut DEVICE_DTA_MODE: bool = false
static mut SEARCH1112_DS: u16 = 0
static mut SEARCH1112_DX: u16 = 0
static mut SEARCH1112_FIRST: u8 = 0
static mut SEARCH1112_STATUS: u8 = 0
static mut SEARCH1112_DTA: [u8; 40] = [0; 40]
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { unsafe { SEARCH_DPBS = SEARCH_DPBS + 1 }; host_dpb(drv) }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { unsafe { GET_DPBS = GET_DPBS + 1 }; host_dpb(drv) }
@unchecked
fn host_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn off(_p: *mut u8) -> u16 { 0x1234 }
@unchecked
fn drive_count() -> u8 { 4 }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn fcb_stage_in(_r: Intpack) -> *mut u8 {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), INPUT_FCB[i as usize]); i = i + 1 }
        FCBDATA.as_mut_ptr()
    }
}
@unchecked
fn fcb_stage_out(_r: Intpack) {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(INPUT_FCB.as_mut_ptr().offset(i as! isize), FCBDATA[i as usize]); i = i + 1 }
    }
}
@unchecked
fn host_dta_copy(src: *u8, len: u16) {
    unsafe {
        if DEVICE_DTA_MODE {
            DEVICE_DTA_LENGTH = len
            var i: u16 = 0
            while i < len { std.ptr.write(DEVICE_DTA.as_mut_ptr().offset((i + 1) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        } else {
            var i: u16 = 0
            while i < len { std.ptr.write(DMA_RESULT.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        }
    }
}
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    unsafe {
        if sec < 4 || sec > 5 { return 1 }
        READS = READS + 1
        var i: u16 = 0
        const base = (sec - 4) * 512
        while i < 512 {
            std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(MEDIA.as_mut_ptr().offset((base + i) as! isize)))
            i = i + 1
        }
    }
    0
}
fn check(ok: bool, code: u8) { if !ok { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn entry(slot: u16, name: *mut u8, attr: u8, size: u32, date: u16, cluster: u16) {
    unsafe {
        const base = slot * 32
        var i: u16 = 0
        while i < 11 { std.ptr.write(MEDIA.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 11) as! isize), attr)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 22) as! isize), date as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 23) as! isize), (date >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 26) as! isize), cluster as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 27) as! isize), (cluster >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 28) as! isize), size as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 29) as! isize), (size >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 30) as! isize), (size >> 16) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 31) as! isize), (size >> 24) as! u8)
    }
}
fn main() {
    unsafe {
        const input = INPUT_FCB.as_mut_ptr()
        var exact: [u8; 37] = [0; 37]
        var wildcard: [u8; 37] = [0; 37]
        var dta: [u8; 33] = [0xCC; 33]
        var deleted: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var hidden: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var system: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var readonly: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var alpha: [u8; 11] = [65,76,80,72,65,32,32,32,68,65,84]
        var omega: [u8; 11] = [79,77,69,71,65,32,32,32,68,65,84]
        var filler: [u8; 11] = [70,73,76,76,69,82,32,32,68,65,84]
        entry(0, deleted.as_mut_ptr(), 0, 0xDEADBEEF, 0x1111, 3)
        std.ptr.write(MEDIA.as_mut_ptr(), 0xE5)
        std.ptr.write(MEDIA.as_mut_ptr().offset(32), 0xE5)
        entry(2, hidden.as_mut_ptr(), 2, 0x01020304, 0x2222, 4)
        entry(3, system.as_mut_ptr(), 4, 0x05060708, 0x3333, 5)
        entry(4, readonly.as_mut_ptr(), 1, 0x12345678, 0x4321, 7)
        var i: u16 = 5
        while i < 14 { entry(i, filler.as_mut_ptr(), 2, 0, 0, 0); i = i + 1 }
        entry(14, alpha.as_mut_ptr(), 0, 0x11223344, 0x2345, 12)
        std.ptr.write(MEDIA.as_mut_ptr().offset(15 * 32), 0xE5)
        entry(16, hidden.as_mut_ptr(), 2, 0, 0, 0)
        entry(17, system.as_mut_ptr(), 4, 0, 0, 0)
        entry(18, omega.as_mut_ptr(), 1, 0x55667788, 0x3456, 13)
        std.ptr.write(MEDIA.as_mut_ptr().offset(19 * 32), 0)
        i = 0
        while i < 11 { std.ptr.write(exact.as_mut_ptr().offset((i + 1) as! isize), readonly[i as usize]); i = i + 1 }
        check(fcb_find_first(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 1)
        // Only a first search may reread the disk parameters.
        check(SEARCH_DPBS == 1 && GET_DPBS == 0, 95)
        check(exact[16] == 4 && exact[17] == 0, 2)
        check(exact[18] == 0x34 && exact[19] == 0x12, 16)
        check(dta[0] == 1 && dta[1] == 84 && dta[11] == 84 && dta[12] == 1, 3)
        check(dta[23] == 0x21 && dta[24] == 0x43 && dta[27] == 7, 4)
        check(dta[29] == 0x78 && dta[30] == 0x56 && dta[31] == 0x34 && dta[32] == 0x12, 5)
        i = 0
        while i < 32 { check(dta[(i + 1) as usize] == DIRSECT[(4 * 32 + i) as usize], (17 + i) as! u8); i = i + 1 }
        check(fcb_find_next(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 6)
        check(SEARCH_DPBS == 1 && GET_DPBS == 1, 96)
        check(exact[16] == 0xFF && exact[17] == 0xFF, 7)

        i = 0
        while i < 11 {
            const value = if i < 5 { 0x3F } else if i < 8 { 0x20 } else { [68,65,84][(i - 8) as usize] }
            std.ptr.write(wildcard.as_mut_ptr().offset((i + 1) as! isize), value)
            i = i + 1
        }
        check(fcb_find_first(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 8)
        check(wildcard[16] == 14 && dta[1] == 65 && dta[23] == 0x45 && dta[24] == 0x23 && dta[27] == 12, 9)
        check(fcb_find_next(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 10)
        check(wildcard[16] == 18 && dta[1] == 79 && dta[23] == 0x56 && dta[24] == 0x34 && dta[27] == 13, 11)
        check(fcb_find_next(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 12)
        check(SEARCH_DPBS == 2 && GET_DPBS == 3, 97)
        check(wildcard[16] == 0xFF && wildcard[17] == 0xFF, 13)

        i = 0
        while i < 11 { std.ptr.write(exact.as_mut_ptr().offset((i + 1) as! isize), 78); i = i + 1 }
        check(fcb_find_first(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 14)
        check(exact[16] == 0xFF && exact[17] == 0xFF, 15)

        var j: u16 = 0
        while j < 44 { std.ptr.write(input.offset(j as! isize), 0); j = j + 1 }
        std.ptr.write(input, 0xFF)
        std.ptr.write(input.offset(6), 2)
        std.ptr.write(input.offset(7), 1)
        j = 0
        while j < 11 {
            const pattern = [84,65,63,71,69,84,32,32,68,65,84][j as usize]
            std.ptr.write(input.offset((j + 8) as! isize), pattern)
            j = j + 1
        }
        j = 0
        while j < 40 { std.ptr.write(DMA_RESULT.as_mut_ptr().offset(j as! isize), 0xA5); j = j + 1 }
        SEARCH1112_FIRST = 1
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && INPUT_FCB[7 + 16] == 2, 30)
        check(DMA_RESULT[0] == 0xFF && DMA_RESULT[1] == 0 && DMA_RESULT[2] == 0 && DMA_RESULT[3] == 0 && DMA_RESULT[4] == 0 && DMA_RESULT[5] == 0 && DMA_RESULT[6] == 2, 31)
        check(DMA_RESULT[7] == 1, 41)
        check(DMA_RESULT[8] == 84, 42)
        check(DMA_RESULT[19] == 2, 43)
        check(DMA_RESULT[36] == 0x04 && DMA_RESULT[37] == 0x03, 33)
        j = 0
        while j < 32 { check(DMA_RESULT[(j + 8) as usize] == DIRSECT[(2 * 32 + j) as usize], (50 + j) as! u8); j = j + 1 }
        SEARCH1112_FIRST = 0
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && INPUT_FCB[23] == 4, 44)
        check(DMA_RESULT[6] == 2 && DMA_RESULT[8] == 84 && DMA_RESULT[19] == 1, 35)
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && INPUT_FCB[23] == 16, 45)
        check(DMA_RESULT[19] == 2, 46)
        std.ptr.write(input.offset(6), 4)
        SEARCH1112_FIRST = 1
        j = 0
        while j < 11 {
            const pattern = [84,65,63,71,69,84,32,32,68,65,84][j as usize]
            std.ptr.write(input.offset((j + 8) as! isize), pattern)
            j = j + 1
        }
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && INPUT_FCB[23] == 3 && DMA_RESULT[19] == 4, 47)
        std.ptr.write(input.offset(6), 0)
        SEARCH1112_FIRST = 1
        j = 0
        while j < 11 { std.ptr.write(input.offset((j + 8) as! isize), 78); j = j + 1 }
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[23] == 0xFF && INPUT_FCB[24] == 0xFF, 36)
        SEARCH1112_FIRST = 0
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF, 37)
        std.ptr.write(input.offset(6), 0)
        std.ptr.write(input.offset(7), 1)
        SEARCH1112_FIRST = 1
        j = 0
        while j < 11 { std.ptr.write(input.offset((j + 8) as! isize), 78); j = j + 1 }
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF, 40)
        std.ptr.write(input.offset(23), 0x34)
        std.ptr.write(input.offset(24), 0x12)
        std.ptr.write(input.offset(7), 5)
        const reads_before_invalid = READS
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[23] == 0xFF && INPUT_FCB[24] == 0xFF, 38)
        check(READS == reads_before_invalid, 48)
        std.ptr.write(input.offset(23), 0x78)
        std.ptr.write(input.offset(24), 0x56)
        std.ptr.write(input.offset(7), 0x11)
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[23] == 0xFF && INPUT_FCB[24] == 0xFF, 39)
        check(READS == reads_before_invalid, 49)
        std.ptr.write(input, 5)
        std.ptr.write(input.offset(16), 0x34)
        std.ptr.write(input.offset(17), 0x12)
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[16] == 0xFF && INPUT_FCB[17] == 0xFF, 60)
        check(READS == reads_before_invalid, 61)
        std.ptr.write(input, 0x11)
        std.ptr.write(input.offset(16), 0x78)
        std.ptr.write(input.offset(17), 0x56)
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[16] == 0xFF && INPUT_FCB[17] == 0xFF, 62)
        check(READS == reads_before_invalid, 63)

        // Reserved-device SRCHDEV: normal FCB stores the device cursor in FILSIZ,
        // returns its synthetic 33-byte record, and leaves the caller's name intact.
        j = 0
        while j < 44 { std.ptr.write(input.offset(j as! isize), 0xA7); j = j + 1 }
        std.ptr.write(input, 0)
        std.ptr.write(input.offset(1), 78); std.ptr.write(input.offset(2), 85); std.ptr.write(input.offset(3), 76)
        j = 4
        while j < 9 { std.ptr.write(input.offset(j as! isize), 32); j = j + 1 }
        std.ptr.write(input.offset(9), 84); std.ptr.write(input.offset(10), 88); std.ptr.write(input.offset(11), 84)
        DEVICE_DTA_MODE = true
        j = 0
        while j < 42 { std.ptr.write(DEVICE_DTA.as_mut_ptr().offset(j as! isize), 0xA5); j = j + 1 }
        SEARCH1112_FIRST = 1
        fcb_search1112()
        if SEARCH1112_STATUS != 0 || DEVICE_DTA_LENGTH != 33 { print("device normal status {SEARCH1112_STATUS} length {DEVICE_DTA_LENGTH}"); std.process.exit(70) }
        check(INPUT_FCB[1] == 78 && INPUT_FCB[2] == 85 && INPUT_FCB[3] == 76 && INPUT_FCB[9] == 84 && INPUT_FCB[10] == 88 && INPUT_FCB[11] == 84, 71)
        check(INPUT_FCB[16] == 0 && INPUT_FCB[17] == DEV_NUL && INPUT_FCB[18] == 0 && INPUT_FCB[19] == 0, 72)
        check(DEVICE_DTA[0] == 0xA5 && DEVICE_DTA[34] == 0xA5 && DEVICE_DTA[35] == 0xA5, 73)
        check(DEVICE_DTA[1] == 0 && DEVICE_DTA[2] == 78 && DEVICE_DTA[3] == 85 && DEVICE_DTA[4] == 76, 74)
        j = 5
        while j < 13 { check(DEVICE_DTA[j as usize] == 32, 75); j = j + 1 }
        j = 13
        while j < 34 { check(DEVICE_DTA[j as usize] == 0, 76); j = j + 1 }
        var device_reads = READS
        j = 1
        while j < 4 {
            // Keep a snapshot of the complete DTA result across exhausted NEXT calls.
            var k: u16 = 0
            while k < 33 { std.ptr.write(DMA_RESULT.as_mut_ptr().offset(k as! isize), DEVICE_DTA[(k + 1) as usize]); k = k + 1 }
            SEARCH1112_FIRST = 0
            fcb_search1112()
            check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[16] == 0xFF && INPUT_FCB[17] == 0xFF, 77)
            check(READS == device_reads, 78)
            k = 0
            while k < 33 { check(DEVICE_DTA[(k + 1) as usize] == DMA_RESULT[k as usize], 79); k = k + 1 }
            j = j + 1
        }
        // Restart recognizes the same device; a near-name with an extension does not.
        SEARCH1112_FIRST = 1
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && INPUT_FCB[16] == 0 && INPUT_FCB[17] == DEV_NUL, 80)
        std.ptr.write(input.offset(3), 88)
        SEARCH1112_FIRST = 1
        const reads_before_near = READS
        fcb_search1112()
        check(SEARCH1112_STATUS == 0xFF && READS > reads_before_near, 81)
        check(INPUT_FCB[1] == 78 && INPUT_FCB[2] == 85 && INPUT_FCB[3] == 88 && INPUT_FCB[9] == 84 && INPUT_FCB[10] == 88 && INPUT_FCB[11] == 84, 82)

        // Extended-FCB AH=11h/12h adds the seven-byte header and copies 40 bytes.
        j = 0
        while j < 44 { std.ptr.write(input.offset(j as! isize), 0xA7); j = j + 1 }
        std.ptr.write(input, 0xFF)
        std.ptr.write(input.offset(6), 2)
        std.ptr.write(input.offset(7), 0)
        std.ptr.write(input.offset(8), 78); std.ptr.write(input.offset(9), 85); std.ptr.write(input.offset(10), 76)
        j = 11
        while j < 16 { std.ptr.write(input.offset(j as! isize), 32); j = j + 1 }
        std.ptr.write(input.offset(16), 84); std.ptr.write(input.offset(17), 88); std.ptr.write(input.offset(18), 84)
        j = 0
        while j < 42 { std.ptr.write(DEVICE_DTA.as_mut_ptr().offset(j as! isize), 0x5A); j = j + 1 }
        SEARCH1112_FIRST = 1
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && DEVICE_DTA_LENGTH == 40, 83)
        check(INPUT_FCB[8] == 78 && INPUT_FCB[9] == 85 && INPUT_FCB[10] == 76 && INPUT_FCB[16] == 84 && INPUT_FCB[17] == 88 && INPUT_FCB[18] == 84, 84)
        check(INPUT_FCB[23] == 0 && INPUT_FCB[24] == DEV_NUL && INPUT_FCB[25] == 0 && INPUT_FCB[26] == 0, 85)
        check(DEVICE_DTA[0] == 0x5A && DEVICE_DTA[41] == 0x5A, 86)
        check(DEVICE_DTA[1] == 0xFF && DEVICE_DTA[2] == 0 && DEVICE_DTA[3] == 0 && DEVICE_DTA[4] == 0 && DEVICE_DTA[5] == 0 && DEVICE_DTA[6] == 0 && DEVICE_DTA[7] == 2, 87)
        check(DEVICE_DTA[8] == 0 && DEVICE_DTA[9] == 78 && DEVICE_DTA[10] == 85 && DEVICE_DTA[11] == 76, 88)
        j = 12
        while j < 20 { check(DEVICE_DTA[j as usize] == 32, 89); j = j + 1 }
        j = 20
        while j < 41 { check(DEVICE_DTA[j as usize] == 0, 90); j = j + 1 }
        device_reads = READS
        j = 0
        while j < 3 {
            var k: u16 = 0
            while k < 40 { std.ptr.write(DMA_RESULT.as_mut_ptr().offset(k as! isize), DEVICE_DTA[(k + 1) as usize]); k = k + 1 }
            SEARCH1112_FIRST = 0
            fcb_search1112()
            check(SEARCH1112_STATUS == 0xFF && INPUT_FCB[23] == 0xFF && INPUT_FCB[24] == 0xFF, 91)
            check(READS == device_reads, 92)
            k = 0
            while k < 40 { check(DEVICE_DTA[(k + 1) as usize] == DMA_RESULT[k as usize], 93); k = k + 1 }
            j = j + 1
        }
        SEARCH1112_FIRST = 1
        fcb_search1112()
        check(SEARCH1112_STATUS == 0 && DEVICE_DTA_LENGTH == 40, 94)
        print("PASS: FCB exact/wildcard and reserved-device normal/extended searches, exact guarded DTA lengths, cursor exhaustion, restart and near-name controls")
    }
}
EOF
cat "$work/extracted.and" >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
