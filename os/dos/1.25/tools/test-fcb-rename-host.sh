#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_RENAME_HOST_WORK:-${TMPDIR:?}/dos125/fcb-rename-host-20261228}"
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
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 2, maxent: 16, firrec: 20, maxclus: 20, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut MEDIA: [u8; 1024] = [0; 1024]
static mut MULTI_SECTOR: u8 = 0
static mut FAT: [u8; 64] = [0; 64]
static mut WRITES: u16 = 0
static mut READS: u16 = 0
static mut FAIL_CODE: u8 = 0
static mut FCBDATA: [u8; 44] = [0; 44]
static mut CALLER: [u8; 44] = [0; 44]
static mut USER_CHAR: u8 = 0
const DEV_PRN: u8 = 0xFB
const DEV_LST: u8 = 0xFC
const DEV_NUL: u8 = 0xFD
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { get_dpb(drv) }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn fcb_delete(_drv: u8, _fcb: *mut u8, _attr: u8) -> u8 { 0xFF }
@unchecked
fn fcb_stage_in(_r: Intpack) -> *mut u8 {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), CALLER[i as usize]); i = i + 1 }
        FCBDATA.as_mut_ptr()
    }
}
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    unsafe {
        if MULTI_SECTOR == 0 { if sec != 4 { return 1 }; READS = READS + 1; return 0 }
        if sec < 4 || sec > 5 { return 1 }
        READS = READS + 1
        var i: u16 = 0
        const base = (sec - 4) * 512
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(MEDIA.as_mut_ptr().offset((base + i) as! isize))); i = i + 1 }
    }
    0
}
@unchecked
fn disk_write_lba(_drv: u8, sec: u16, _count: u16, src: *mut u8) -> u8 {
    unsafe {
        if MULTI_SECTOR == 0 {
            if sec != 4 { return 1 }
            var i: u16 = 0
            while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        } else {
            if sec < 4 || sec > 5 { return 1 }
            var i: u16 = 0
            const base = (sec - 4) * 512
            while i < 512 { std.ptr.write(MEDIA.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        }
        WRITES = WRITES + 1
    }
    0
}
fn check(ok: bool, code: u8) { if !ok { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn entry(slot: u16, name: *mut u8, attr: u8, size: u32, date: u16, cluster: u16) {
    unsafe {
        const base = slot * 32
        const dir = if MULTI_SECTOR == 0 { DIRSECT.as_mut_ptr() } else { MEDIA.as_mut_ptr() }
        var i: u16 = 0
        while i < 11 { std.ptr.write(dir.offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        std.ptr.write(dir.offset((base + 11) as! isize), attr)
        std.ptr.write(dir.offset((base + 22) as! isize), date as! u8)
        std.ptr.write(dir.offset((base + 23) as! isize), (date >> 8) as! u8)
        std.ptr.write(dir.offset((base + 26) as! isize), cluster as! u8)
        std.ptr.write(dir.offset((base + 27) as! isize), (cluster >> 8) as! u8)
        std.ptr.write(dir.offset((base + 28) as! isize), size as! u8)
        std.ptr.write(dir.offset((base + 29) as! isize), (size >> 8) as! u8)
        std.ptr.write(dir.offset((base + 30) as! isize), (size >> 16) as! u8)
        std.ptr.write(dir.offset((base + 31) as! isize), (size >> 24) as! u8)
    }
}
fn main() {
    unsafe {
        var source: [u8; 16] = [0; 16]
        var dest: [u8; 16] = [0; 16]
        var alpha: [u8; 11] = [65,76,80,72,65,32,32,32,68,65,84]
        var beta: [u8; 11] = [84,72,69,84,65,32,32,32,68,65,84]
        var delta: [u8; 11] = [68,69,76,84,65,32,32,32,68,65,84]
        var gamma: [u8; 11] = [71,65,77,77,65,32,32,32,68,65,84]
        var omega: [u8; 11] = [79,77,69,71,65,32,32,32,68,65,84]
        entry(0, alpha.as_mut_ptr(), 0, 0x12345678, 0x4321, 7)
        entry(1, beta.as_mut_ptr(), 2, 0x87654321, 0x1234, 8)
        entry(2, gamma.as_mut_ptr(), 0x10, 0x10203040, 0x5678, 9)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(96), 0)
        var fat_before: [u8; 64] = [0; 64]
        var i: u16 = 0
        while i < 64 { const value = (i * 37 + 11) as! u8; std.ptr.write(FAT.as_mut_ptr().offset(i as! isize), value); fat_before[i as usize] = value; i = i + 1 }
        source[0] = 0
        i = 0
        while i < 11 { source[(i + 1) as usize] = alpha[i as usize]; i = i + 1 }
        i = 0
        while i < 11 { dest[(i + 1) as usize] = delta[i as usize]; i = i + 1 }
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0, 1)
        check(DIRSECT[0] == 68 && DIRSECT[32] == 84 && DIRSECT[64] == 71, 2)
        check(DIRSECT[22] == 0x21 && DIRSECT[23] == 0x43 && DIRSECT[26] == 7 && DIRSECT[28] == 0x78, 3)
        check(WRITES == 1, 4)

        // A wildcard source renames every matching entry and destination '?' copies each matched byte.
        i = 0
        while i < 11 { source[(i + 1) as usize] = 0x3F; i = i + 1 }
        i = 0
        while i < 11 { dest[(i + 1) as usize] = 0x3F; i = i + 1 }
        dest[1] = 90
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0, 5)
        check(DIRSECT[0] == 90 && DIRSECT[32] == 84 && DIRSECT[64] == 90, 6)
        check(WRITES == 3, 7)

        // RENAME's FINDNAME filters hidden/system, but not volume/directory bits.
        // Hidden slot is skipped, directory slot is renamed, and its metadata stays byte-identical.
        i = 0
        while i < 11 { source[(i + 1) as usize] = 0x3F; dest[(i + 1) as usize] = 0x3F; i = i + 1 }
        source[1] = 90
        dest[1] = 88
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0, 8)
        check(DIRSECT[0] == 88 && DIRSECT[32] == 84 && DIRSECT[64] == 88, 9)
        check(DIRSECT[75] == 0x10 && DIRSECT[86] == 0x78 && DIRSECT[87] == 0x56 && DIRSECT[90] == 9 && DIRSECT[91] == 0 && DIRSECT[92] == 0x40 && DIRSECT[93] == 0x30 && DIRSECT[94] == 0x20 && DIRSECT[95] == 0x10, 10)
        check(WRITES == 5, 11)

        // A matching source cannot be renamed onto an existing hidden entry.
        i = 0
        while i < 11 { source[(i + 1) as usize] = 0x3F; dest[(i + 1) as usize] = beta[i as usize]; i = i + 1 }
        source[1] = 88
        source[2] = 69
        source[3] = 76
        source[4] = 84
        source[5] = 65
        source[9] = 68
        source[10] = 65
        source[11] = 84
        var before: [u8; 512] = [0; 512]
        i = 0
        while i < 512 { before[i as usize] = DIRSECT[i as usize]; i = i + 1 }
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0xFF, 12)
        check(WRITES == 5, 13)
        i = 0
        while i < 512 { check(DIRSECT[i as usize] == before[i as usize], 14); i = i + 1 }

        // A missing source also fails without writes; rename never changes FAT bytes.
        source[1] = 81
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0xFF, 15)
        check(WRITES == 5, 16)
        i = 0
        while i < 64 { check(FAT[i as usize] == fat_before[i as usize], 17); i = i + 1 }

        // An extended FCB carries the source-search mask at byte 6 and a
        // second normal FCB at byte 23. Reserved caller bytes stay untouched.
        i = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), (i * 13 + 7) as! u8); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0xFF)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 2)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(23), 0)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((8 + i) as! isize), beta[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((24 + i) as! isize), omega[i as usize]); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0x2222, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x0100, cx: 0, ax: 0x1700, ip: 0, cs: 0x1000, flags: 0 }
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 0)
        check(dispatch_fcb_mutation(regs) == 0x17FF, 32)
        check(WRITES == 5 && DIRSECT[32] == 84, 33)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 2)
        check(dispatch_fcb_mutation(regs) == 0x1700, 26)
        check(DIRSECT[32] == 79 && DIRSECT[33] == 77 && DIRSECT[43] == 2, 27)
        check(DIRSECT[54] == 0x34 && DIRSECT[55] == 0x12 && DIRSECT[60] == 0x21 && DIRSECT[63] == 0x87, 28)
        i = 1
        while i < 6 { check(CALLER[i as usize] == (i * 13 + 7) as! u8, 29); i = i + 1 }
        i = 37
        while i < 44 { check(CALLER[i as usize] == (i * 13 + 7) as! u8, 30); i = i + 1 }
        check(WRITES == 6, 31)
        var kappa: [u8; 11] = [75,65,80,80,65,32,32,32,68,65,84]
        var renamed_gamma: [u8; 11] = [88,65,77,77,65,32,32,32,68,65,84]
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 4)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((8 + i) as! isize), renamed_gamma[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((24 + i) as! isize), kappa[i as usize]); i = i + 1 }
        check(dispatch_fcb_mutation(regs) == 0x1700, 34)
        check(DIRSECT[64] == 75 && DIRSECT[75] == 0x10 && DIRSECT[86] == 0x78, 35)
        check(WRITES == 7, 36)

        // A wildcard collision across sector 4/5 must retain the sector-4
        // rename and leave the collision and later records in sector 5 intact.
        i = 0
        while i < 1024 { std.ptr.write(MEDIA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        MULTI_SECTOR = 1
        const dpb = get_dpb(0)
        (*dpb).maxent = 32
        var filler: [u8; 11] = [70,73,76,76,69,82,32,32,68,65,84]
        var alpha2: [u8; 11] = [65,76,80,72,65,32,32,32,68,65,84]
        var beta2: [u8; 11] = [66,69,84,65,32,32,32,32,68,65,84]
        var zeta2: [u8; 11] = [90,69,84,65,32,32,32,32,68,65,84]
        var later2: [u8; 11] = [76,65,84,69,82,32,32,32,68,65,84]
        i = 0
        while i < 14 { entry(i, filler.as_mut_ptr(), 2, 0, 0, 0); i = i + 1 }
        entry(14, alpha2.as_mut_ptr(), 0, 0x11223344, 0x2345, 12)
        entry(15, filler.as_mut_ptr(), 2, 0, 0, 0)
        entry(16, beta2.as_mut_ptr(), 0, 0x55667788, 0x3456, 13)
        entry(17, zeta2.as_mut_ptr(), 0x20, 0x99AABBCC, 0x4567, 14)
        entry(18, later2.as_mut_ptr(), 0, 0xDDEEFF00, 0x5678, 15)
        std.ptr.write(MEDIA.as_mut_ptr().offset(19 * 32), 0)
        i = 0
        while i < 11 { source[(i + 1) as usize] = 0x3F; dest[(i + 1) as usize] = 0x3F; i = i + 1 }
        dest[1] = 90
        WRITES = 0
        check(fcb_rename(0, source.as_mut_ptr(), dest.as_mut_ptr(), 0) == 0xFF, 18)
        check(WRITES == 1, 19)
        check(MEDIA[14 * 32] == 90 && MEDIA[14 * 32 + 1] == 76 && MEDIA[14 * 32 + 2] == 80 && MEDIA[14 * 32 + 3] == 72 && MEDIA[14 * 32 + 4] == 65, 20)
        check(MEDIA[16 * 32] == 66 && MEDIA[16 * 32 + 1] == 69 && MEDIA[16 * 32 + 2] == 84 && MEDIA[16 * 32 + 3] == 65, 21)
        check(MEDIA[17 * 32] == 90 && MEDIA[17 * 32 + 1] == 69 && MEDIA[17 * 32 + 2] == 84 && MEDIA[17 * 32 + 3] == 65, 22)
        check(MEDIA[18 * 32] == 76 && MEDIA[18 * 32 + 1] == 65 && MEDIA[18 * 32 + 2] == 84 && MEDIA[18 * 32 + 3] == 69, 23)
        check(MEDIA[14 * 32 + 22] == 0x45 && MEDIA[14 * 32 + 23] == 0x23 && MEDIA[14 * 32 + 26] == 12 && MEDIA[14 * 32 + 28] == 0x44 && MEDIA[14 * 32 + 31] == 0x11, 24)
        check(FAT[0] == fat_before[0] && FAT[63] == fat_before[63], 25)

        // RENAME's initial FINDNAME recognizes NUL.TXT as a device before
        // searching the colliding disk entry, for normal and extended FCBs.
        MULTI_SECTOR = 0
        (*dpb).maxent = 16
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var nul_txt: [u8; 11] = [78,85,76,32,32,32,32,32,84,88,84]
        var nul1_txt: [u8; 11] = [78,85,76,49,32,32,32,32,84,88,84]
        var alpha_txt: [u8; 11] = [65,76,80,72,65,32,32,32,84,88,84]
        entry(0, nul_txt.as_mut_ptr(), 0, 0x12345678, 0x4321, 7)
        entry(1, nul1_txt.as_mut_ptr(), 0, 0x87654321, 0x1234, 8)
        entry(2, alpha_txt.as_mut_ptr(), 0, 0x10203040, 0x5678, 9)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(96), 0)
        i = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), (i * 17 + 3) as! u8); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(16), 0)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 1) as! isize), nul_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 17) as! isize), delta[i as usize]); i = i + 1 }
        READS = 0
        WRITES = 0
        check(dispatch_fcb_mutation(regs) == 0x17FF, 37)
        check(READS == 0 && WRITES == 0 && DIRSECT[0] == 78 && DIRSECT[28] == 0x78, 38)
        i = 12
        while i < 16 { check(CALLER[i as usize] == (i * 17 + 3) as! u8, 39); i = i + 1 }
        i = 28
        while i < 37 { check(CALLER[i as usize] == (i * 17 + 3) as! u8, 54); i = i + 1 }
        i = 37
        while i < 44 { check(CALLER[i as usize] == (i * 17 + 3) as! u8, 40); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0xFF)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 0)
        i = 1
        while i < 6 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), 0xA0 + i as! u8); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 8) as! isize), nul_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 24) as! isize), delta[i as usize]); i = i + 1 }
        check(dispatch_fcb_mutation(regs) == 0x17FF, 41)
        check(READS == 0 && WRITES == 0 && DIRSECT[0] == 78 && DIRSECT[28] == 0x78, 42)
        i = 1
        while i < 6 { check(CALLER[i as usize] == (0xA0 + i) as! u8, 43); i = i + 1 }
        i = 37
        while i < 44 { check(CALLER[i as usize] == (i * 17 + 3) as! u8, 44); i = i + 1 }

        // A wildcard source bypasses the exact DEVNAME match and searches
        // the colliding disk name; NUL1.TXT is an ordinary near-name.
        std.ptr.write(CALLER.as_mut_ptr(), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(16), 0)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 1) as! isize), nul_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 17) as! isize), delta[i as usize]); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr().offset(3), 0x3F)
        READS = 0
        const wildcard_status = dispatch_fcb_mutation(regs)
        if wildcard_status != 0x1700 { print("WILDCARD STATUS {wildcard_status}"); check(false, 45) }
        check(DIRSECT[0] == 68 && DIRSECT[32] == 78 && READS > 0 && WRITES == 1, 46)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 1) as! isize), nul1_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 17) as! isize), omega[i as usize]); i = i + 1 }
        READS = 0
        check(dispatch_fcb_mutation(regs) == 0x1700, 47)
        check(DIRSECT[32] == 79 && DIRSECT[64] == 65 && READS > 0 && WRITES == 2, 48)

        // A literal reserved destination is rejected without a destination
        // collision. Wildcard substitution that forms NUL.TXT is rejected too.
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        entry(0, alpha_txt.as_mut_ptr(), 0, 0x10203040, 0x5678, 9)
        entry(1, nul_txt.as_mut_ptr(), 0, 0x87654321, 0x1234, 8)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(64), 0)
        std.ptr.write(CALLER.as_mut_ptr(), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(16), 0)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 1) as! isize), alpha_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 17) as! isize), nul_txt[i as usize]); i = i + 1 }
        READS = 0
        WRITES = 0
        check(dispatch_fcb_mutation(regs) == 0x17FF, 49)
        check(READS == 1 && WRITES == 0 && DIRSECT[0] == 65 && DIRSECT[32] == 78, 50)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((i + 1) as! isize), nul_txt[i as usize]); std.ptr.write(CALLER.as_mut_ptr().offset((i + 17) as! isize), nul_txt[i as usize]); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr().offset(3), 0x3F)
        std.ptr.write(CALLER.as_mut_ptr().offset(19), 0x3F)
        READS = 0
        check(dispatch_fcb_mutation(regs) == 0x17FF, 51)
        check(READS > 0 && WRITES == 0 && DIRSECT[0] == 65 && DIRSECT[32] == 78, 52)
        i = 0
        while i < 64 { check(FAT[i as usize] == fat_before[i as usize], 53); i = i + 1 }
        print("PASS: FCB RENAME exact, wildcard substitution/multiple matches, device collisions, near-name, reserved destinations, metadata and FAT preservation")
    }
}
EOF

extract_functions "$kernel_source" device_id fcb_rename fcb_normalize mutate_fcb dispatch_fcb_mutation >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
