#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_DELETE_HOST_WORK:-${TMPDIR:?}/dos125/fcb-delete-host-20261228}"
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
copy struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DIRDIRTY: u8 = 0
static mut DIRDRV: u8 = 0
static mut DIRSECNUM: u16 = 0
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 2, maxent: 16, firrec: 20, maxclus: 20, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut FATIMG: [u8; 64] = [0; 64]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut FATMIRROR: [u8; 64] = [0; 64]
static mut LASTENT: u16 = 0
static mut FAT_WRITES: u16 = 0
static mut DIR_WRITES: u16 = 0
static mut LOADS: u16 = 0
static mut SKIPPED_ENTRIES: [u8; 64] = [0; 64]
static mut FAIL_CODE: u8 = 0
const DEV_PRN: u8 = 0xFB
const DEV_LST: u8 = 0xFC
const DEV_NUL: u8 = 0xFD
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF

fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { get_dpb(drv) }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
fn off(_ptr: *mut u8) -> u16 { 1 }
@unchecked
fn load_fat(_drv: u8) -> u8 { unsafe { LOADS = LOADS + 1 }; 0 }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 { if sec == 4 { 0 } else { 1 } }
@unchecked
fn disk_write_lba(_drv: u8, sec: u16, _count: u16, src: *mut u8) -> u8 {
    unsafe {
        if sec != 4 { return 1 }
        var i: u16 = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        DIR_WRITES = DIR_WRITES + 1
    }
    0
}
@unchecked
fn write_fat(_drv: u8) -> u8 {
    unsafe {
        var i: u16 = 0
        while i < 64 { std.ptr.write(FATMIRROR.as_mut_ptr().offset(i as! isize), FATIMG[i as usize]); i = i + 1 }
        FAT_WRITES = FAT_WRITES + 1
    }
    0
}
fn check(ok: bool, code: u8) { if !ok { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn name_entry(slot: u16, name: *mut u8, attr: u8, cluster: u16) {
    unsafe {
        const base = slot * 32
        var i: u16 = 0
        while i < 11 { std.ptr.write(DIRSECT.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        std.ptr.write(DIRSECT.as_mut_ptr().offset((base + 11) as! isize), attr)
        std.ptr.write(DIRSECT.as_mut_ptr().offset((base + 26) as! isize), cluster as! u8)
        std.ptr.write(DIRSECT.as_mut_ptr().offset((base + 27) as! isize), (cluster >> 8) as! u8)
    }
}
struct Intpack { ax: u16 }
static mut FCBDATA: [u8; 44] = [0; 44]
static mut CALLER: [u8; 44] = [0; 44]
static mut USER_CHAR: u8 = 0

@unchecked
fn fcb_stage_in(_r: Intpack) -> *mut u8 {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        FCBDATA.as_mut_ptr()
    }
}
@unchecked
@unchecked
fn fcb_normalize(fcb: *mut u8) -> *mut u8 { unsafe { if std.ptr.read(fcb) == 0xFF { fcb.offset(7) } else { fcb } } }
fn get_current_drive() -> u8 { 0 }
@unchecked
fn fcb_rename(_drv: u8, _source: *mut u8, _dest: *mut u8, _attr: u8) -> u8 { 0xFF }

fn main() {
    unsafe {
        var names: [u8; 55] = [65,76,80,72,65,32,32,32,68,65,84, 66,69,84,65,32,32,32,32,68,65,84, 72,73,68,68,69,78,32,32,68,65,84, 82,79,32,32,32,32,32,32,68,65,84, 83,89,83,84,69,77,32,32,68,65,84]
        name_entry(0, names.as_mut_ptr(), 0, 2)
        name_entry(1, names.as_mut_ptr().offset(11), 1, 3)
        name_entry(2, names.as_mut_ptr().offset(22), 2, 4)
        name_entry(3, names.as_mut_ptr().offset(33), 0, 5)
        name_entry(4, names.as_mut_ptr().offset(44), 4, 8)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(5 * 32), 0)
        fat_set(FATIMG.as_mut_ptr(), 2, 7)
        fat_set(FATIMG.as_mut_ptr(), 3, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 4, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 5, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 6, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 8, 0xFFF)
        var fcb: [u8; 37] = [0; 37]
        fcb[1] = 65; fcb[2] = 76; fcb[3] = 80; fcb[4] = 72; fcb[5] = 65
        fcb[6] = 32; fcb[7] = 32; fcb[8] = 32
        fcb[9] = 68; fcb[10] = 65; fcb[11] = 84
        check(fcb_delete(0, fcb.as_mut_ptr(), 0) == 0, 1)
        check(DIRSECT[0] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 2) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0, 2)
        check(DIRSECT[32] == 66 && fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF, 3)
        check(DIR_WRITES == 1 && FAT_WRITES == 1, 4)

        // Wildcard search includes hidden entries only when bit 1 is supplied.
        var wildcard: [u8; 37] = [0; 37]
        var i: u16 = 0
        while i < 11 { wildcard[(i + 1) as usize] = 0x3F; i = i + 1 }
        check(fcb_delete(0, wildcard.as_mut_ptr(), 0) == 0, 5)
        check(DIRSECT[0] == 0xE5 && DIRSECT[32] == 0xE5 && DIRSECT[64] == 0x48, 6)
        check(DIRSECT[96] == 0xE5 && DIRSECT[128] == 83, 7)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0 && fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 8) == 0xFFF, 8)

        var hidden: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { hidden[(i + 1) as usize] = 0x3F; i = i + 1 }
        check(fcb_delete(0, hidden.as_mut_ptr(), 2) == 0, 9)
        check(DIRSECT[64] == 0xE5 && DIRSECT[128] == 83 && fat_get(FATIMG.as_mut_ptr(), 4) == 0, 10)
        check(fcb_delete(0, hidden.as_mut_ptr(), 4) == 0, 15)
        check(DIRSECT[128] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 8) == 0, 16)

        var missing: [u8; 37] = [0; 37]
        missing[1] = 90; missing[2] = 90; missing[3] = 90; missing[4] = 32; missing[5] = 32; missing[6] = 32; missing[7] = 32; missing[8] = 32; missing[9] = 68; missing[10] = 65; missing[11] = 84
        check(fcb_delete(0, missing.as_mut_ptr(), 0) == 0xFF, 11)
        name_entry(5, names.as_mut_ptr(), 0, 9)
        name_entry(6, names.as_mut_ptr().offset(11), 4, 10)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(7 * 32), 0)
        fat_set(FATIMG.as_mut_ptr(), 9, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 10, 0xFFF)
        check(fcb_delete(0, wildcard.as_mut_ptr(), 6) == 0, 17)
        check(DIRSECT[5 * 32] == 0 && DIRSECT[6 * 32] == 0, 18)
        check(fat_get(FATIMG.as_mut_ptr(), 9) == 0 && fat_get(FATIMG.as_mut_ptr(), 10) == 0, 19)
        check(DIR_WRITES == 5 && FAT_WRITES == 5, 12)
        check(fat_get(FATIMG.as_mut_ptr(), 6) == 0xFFF, 13)
        check(LOADS == 6, 14)

        // Volume-label and directory attribute bits do not filter DELETE.
        // This is attribute-bit coverage only, not volume or subdirectory I/O.
        name_entry(0, names.as_mut_ptr(), 0x08, 11)
        name_entry(1, names.as_mut_ptr().offset(11), 0x10, 12)
        name_entry(2, names.as_mut_ptr().offset(22), 0x0A, 13)
        name_entry(3, names.as_mut_ptr().offset(33), 0x14, 14)
        name_entry(4, names.as_mut_ptr().offset(44), 0, 15)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(5 * 32), 0)
        fat_set(FATIMG.as_mut_ptr(), 11, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 12, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 13, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 14, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 15, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 16, 0xFFF)
        fcb[2] = 76; fcb[3] = 80; fcb[4] = 72; fcb[5] = 65
        check(fcb_delete(0, fcb.as_mut_ptr(), 0) == 0, 20)
        check(DIRSECT[0] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 11) == 0, 21)
        check(DIRSECT[32] == 66 && DIRSECT[64] == 72 && DIRSECT[96] == 82, 22)
        fcb[1] = 66; fcb[2] = 69; fcb[3] = 84; fcb[4] = 65; fcb[5] = 32
        check(fcb_delete(0, fcb.as_mut_ptr(), 0) == 0, 23)
        check(DIRSECT[32] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 12) == 0, 24)

        name_entry(0, names.as_mut_ptr(), 0x08, 11)
        name_entry(1, names.as_mut_ptr().offset(11), 0x10, 12)
        name_entry(2, names.as_mut_ptr().offset(22), 0x0A, 13)
        name_entry(3, names.as_mut_ptr().offset(33), 0x14, 14)
        name_entry(4, names.as_mut_ptr().offset(44), 0, 15)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(5 * 32), 0)
        fat_set(FATIMG.as_mut_ptr(), 11, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 12, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 13, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 14, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 15, 0xFFF)

        var attr_wild: [u8; 37] = [0; 37]
        i = 0
        while i < 8 { attr_wild[(i + 1) as usize] = 0x3F; i = i + 1 }
        attr_wild[9] = 68; attr_wild[10] = 65; attr_wild[11] = 84
        i = 0
        while i < 64 { std.ptr.write(SKIPPED_ENTRIES.as_mut_ptr().offset(i as! isize), DIRSECT[64 + i as usize]); i = i + 1 }
        check(fcb_delete(0, attr_wild.as_mut_ptr(), 0) == 0, 25)
        check(DIRSECT[0] == 0xE5 && DIRSECT[32] == 0xE5 && DIRSECT[128] == 0xE5, 26)
        i = 0
        while i < 64 { check(DIRSECT[64 + i as usize] == std.ptr.read(SKIPPED_ENTRIES.as_ptr().offset(i as! isize)), 35); i = i + 1 }
        check(fat_get(FATIMG.as_mut_ptr(), 11) == 0 && fat_get(FATIMG.as_mut_ptr(), 12) == 0, 28)
        check(fat_get(FATIMG.as_mut_ptr(), 13) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 14) == 0xFFF, 33)
        check(fat_get(FATIMG.as_mut_ptr(), 15) == 0 && fat_get(FATIMG.as_mut_ptr(), 16) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 6) == 0xFFF, 34)
        check(fcb_delete(0, attr_wild.as_mut_ptr(), 6) == 0, 29)
        check(DIRSECT[64] == 0xE5 && DIRSECT[96] == 0xE5, 30)
        check(fat_get(FATIMG.as_mut_ptr(), 13) == 0 && fat_get(FATIMG.as_mut_ptr(), 14) == 0, 31)
        check(DIR_WRITES == 9 && FAT_WRITES == 9 && LOADS == 10, 32)

        // Exercise the production AH=13 dispatcher and mutation wrapper with
        // a 44-byte caller buffer; fcb_stage_in is the segment-copy adapter.
        var snapshot: [u8; 44] = [0; 44]
        i = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), (0x80 + i) as! u8); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0xFF)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(8), 65); std.ptr.write(CALLER.as_mut_ptr().offset(9), 76); std.ptr.write(CALLER.as_mut_ptr().offset(10), 80); std.ptr.write(CALLER.as_mut_ptr().offset(11), 72); std.ptr.write(CALLER.as_mut_ptr().offset(12), 65)
        std.ptr.write(CALLER.as_mut_ptr().offset(13), 32); std.ptr.write(CALLER.as_mut_ptr().offset(14), 32); std.ptr.write(CALLER.as_mut_ptr().offset(15), 32)
        std.ptr.write(CALLER.as_mut_ptr().offset(16), 68); std.ptr.write(CALLER.as_mut_ptr().offset(17), 65); std.ptr.write(CALLER.as_mut_ptr().offset(18), 84)
        i = 0
        while i < 44 { std.ptr.write(snapshot.as_mut_ptr().offset(i as! isize), std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        name_entry(0, names.as_mut_ptr(), 0, 17)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(32), 0)
        fat_set(FATIMG.as_mut_ptr(), 17, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 18, 0xFFF)
        const regs = Intpack { ax: 0x1300 }
        check(dispatch_fcb_mutation(regs) == 0x1300, 36)
        check(DIRSECT[0] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 17) == 0, 37)
        i = 0
        while i < 44 { check(std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize)) == std.ptr.read(snapshot.as_ptr().offset(i as! isize)), 38); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr().offset(8), 90); std.ptr.write(CALLER.as_mut_ptr().offset(9), 90); std.ptr.write(CALLER.as_mut_ptr().offset(10), 90)
        check(dispatch_fcb_mutation(regs) == 0x13FF, 39)
        i = 0
        while i < 44 { check(std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize)) == std.ptr.read(snapshot.as_ptr().offset(i as! isize)) || i == 8 || i == 9 || i == 10, 40); i = i + 1 }

        // Exact NUL.TXT is a device even when a live root entry collides.
        // Both normal and extended AH=13 calls must fail before disk work.
        var nul_names: [u8; 22] = [78,85,76,32,32,32,32,32,84,88,84, 78,85,76,49,32,32,32,32,84,88,84]
        name_entry(0, nul_names.as_mut_ptr(), 0, 19)
        name_entry(1, nul_names.as_mut_ptr().offset(11), 0, 20)
        std.ptr.write(DIRSECT.as_mut_ptr().offset(64), 0)
        fat_set(FATIMG.as_mut_ptr(), 18, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 19, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 20, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 21, 0xFFF)
        i = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(1), 78); std.ptr.write(CALLER.as_mut_ptr().offset(2), 85); std.ptr.write(CALLER.as_mut_ptr().offset(3), 76)
        std.ptr.write(CALLER.as_mut_ptr().offset(4), 32); std.ptr.write(CALLER.as_mut_ptr().offset(5), 32); std.ptr.write(CALLER.as_mut_ptr().offset(6), 32); std.ptr.write(CALLER.as_mut_ptr().offset(7), 32); std.ptr.write(CALLER.as_mut_ptr().offset(8), 32)
        std.ptr.write(CALLER.as_mut_ptr().offset(9), 84); std.ptr.write(CALLER.as_mut_ptr().offset(10), 88); std.ptr.write(CALLER.as_mut_ptr().offset(11), 84)
        i = 0
        while i < 44 { std.ptr.write(snapshot.as_mut_ptr().offset(i as! isize), std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        const device_loads = LOADS
        const device_dir_writes = DIR_WRITES
        const device_fat_writes = FAT_WRITES
        check(dispatch_fcb_mutation(Intpack { ax: 0x1300 }) == 0x13FF, 41)
        i = 0
        while i < 44 { check(std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize)) == std.ptr.read(snapshot.as_ptr().offset(i as! isize)), 42); i = i + 1 }
        check(DIRSECT[0] == 78 && fat_get(FATIMG.as_mut_ptr(), 19) == 0xFFF, 43)
        std.ptr.write(CALLER.as_mut_ptr(), 0xFF)
        std.ptr.write(CALLER.as_mut_ptr().offset(6), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 0)
        i = 0
        while i < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((8 + i) as! isize), std.ptr.read(nul_names.as_ptr().offset(i as! isize))); i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(snapshot.as_mut_ptr().offset(i as! isize), std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        check(dispatch_fcb_mutation(Intpack { ax: 0x1300 }) == 0x13FF, 44)
        i = 0
        while i < 44 { check(std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize)) == std.ptr.read(snapshot.as_ptr().offset(i as! isize)), 45); i = i + 1 }
        check(DIRSECT[0] == 78 && fat_get(FATIMG.as_mut_ptr(), 19) == 0xFFF, 46)
        check(LOADS == device_loads && DIR_WRITES == device_dir_writes && FAT_WRITES == device_fat_writes, 51)

        // NU?.TXT and NUL1.TXT are not reserved device names; they use disk.
        std.ptr.write(CALLER.as_mut_ptr(), 0)
        std.ptr.write(CALLER.as_mut_ptr().offset(1), 78); std.ptr.write(CALLER.as_mut_ptr().offset(2), 85); std.ptr.write(CALLER.as_mut_ptr().offset(3), 0x3F)
        std.ptr.write(CALLER.as_mut_ptr().offset(4), 32); std.ptr.write(CALLER.as_mut_ptr().offset(5), 32); std.ptr.write(CALLER.as_mut_ptr().offset(6), 32); std.ptr.write(CALLER.as_mut_ptr().offset(7), 32); std.ptr.write(CALLER.as_mut_ptr().offset(8), 32)
        std.ptr.write(CALLER.as_mut_ptr().offset(9), 84); std.ptr.write(CALLER.as_mut_ptr().offset(10), 88); std.ptr.write(CALLER.as_mut_ptr().offset(11), 84)
        check(dispatch_fcb_mutation(Intpack { ax: 0x1300 }) == 0x1300, 47)
        check(DIRSECT[0] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 19) == 0 && fat_get(FATMIRROR.as_mut_ptr(), 19) == 0, 48)
        check(fat_get(FATMIRROR.as_mut_ptr(), 18) == 0xFFF && fat_get(FATMIRROR.as_mut_ptr(), 20) == 0xFFF, 52)
        std.ptr.write(CALLER.as_mut_ptr().offset(1), 78); std.ptr.write(CALLER.as_mut_ptr().offset(2), 85); std.ptr.write(CALLER.as_mut_ptr().offset(3), 76); std.ptr.write(CALLER.as_mut_ptr().offset(4), 49)
        check(dispatch_fcb_mutation(Intpack { ax: 0x1300 }) == 0x1300, 49)
        check(DIRSECT[32] == 0xE5 && fat_get(FATIMG.as_mut_ptr(), 20) == 0 && fat_get(FATMIRROR.as_mut_ptr(), 20) == 0, 50)
        check(fat_get(FATMIRROR.as_mut_ptr(), 18) == 0xFFF && fat_get(FATMIRROR.as_mut_ptr(), 21) == 0xFFF, 53)
        print("PASS: FCB DELETE dispatcher/direct exact, wildcard 08h/10h, hidden/system masks, markers, no-match, device collision, disk controls, release and packed FAT preservation")
    }
}
EOF
sed -n -f "$script_dir/tests/drives.sed" "$kernel_source" >>"$work/harness.and"

extract_functions "$kernel_source" device_id fcb_search release_chain flush_dir fcb_delete fat_get fat_set mutate_fcb dispatch_fcb_mutation | sed 's/const fat = FATIMG.as_mut_ptr()/const fat = FATIMG.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
