#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_CREATE_EXTENDED_HOST_WORK:-${TMPDIR:?}/dos125/fcb-create-extended-host-20261228}"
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
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 10, fatcnt: 2, maxent: 16, firrec: 20, maxclus: 20, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut FCBDATA: [u8; 44] = [0; 44]
static mut CALLER: [u8; 44] = [0; 44]
static mut DIRSECT: [u8; 512] = [0; 512]
static mut MEDIA_DIR: [u8; 512] = [0; 512]
static mut DIR_BEFORE: [u8; 512] = [0; 512]
static mut FATIMG: [u8; 64] = [0; 64]
static mut FAT_COPY: [u8; 64] = [0; 64]
static mut FCBSEQ_DS: u16 = 0
static mut FCBSEQ_DX: u16 = 0
static mut FCBSEQ_FN: u16 = 0
static mut FCBSEQ_STATUS: u8 = 0
static mut FATDIRTY0: u8 = 0
static mut FATDIRTY1: u8 = 0
static mut FATDIRTY2: u8 = 0
static mut FATDIRTY3: u8 = 0
static mut FAT_WRITES: u16 = 0
static mut DIR_WRITES: u16 = 0
static mut OPENED: u16 = 0xFFFF
static mut CLOCK: u32 = 0x12345678
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
@unchecked
fn fcb_close_matching(_drv: u8, _fcb: *mut u8, _attr: u8) -> u8 { 0 }
@unchecked
fn open_device(_fcb: *mut u8, _id: u8) {}

@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn drive_count() -> u8 { 2 }
@unchecked
fn device_id(_name: *mut u8) -> u8 { 0 }
@unchecked
fn load_fat(_drv: u8) -> u8 { 0 }
@unchecked
fn write_fat(_drv: u8) -> u8 {
    unsafe {
        var i: u16 = 0
        while i < 64 { std.ptr.write(FAT_COPY.as_mut_ptr().offset(i as! isize), std.ptr.read(FATIMG.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        FAT_WRITES = FAT_WRITES + 1
    }
    0
}
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    unsafe {
        if sec != 4 { return 1 }
        var i: u16 = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(MEDIA_DIR.as_mut_ptr().offset(i as! isize))); i = i + 1 }
    }
    0
}
@unchecked
fn disk_write_lba(_drv: u8, sec: u16, _count: u16, src: *mut u8) -> u8 {
    unsafe {
        if sec != 4 { return 1 }
        var i: u16 = 0
        while i < 512 { std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        DIR_WRITES = DIR_WRITES + 1
    }
    0
}
@unchecked
fn open_ent(_drv: u8, fcb: *mut u8, ent: u16) -> u8 {
    unsafe {
        OPENED = ent
        std.ptr.write(fcb.offset(24), 0x40)
        std.ptr.write(fcb.offset(25), ent as! u8)
    }
    0
}
@unchecked
fn date16() -> u32 { CLOCK }
@unchecked
fn fcb_stage_in(_r: Intpack) -> *mut u8 {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), std.ptr.read(CALLER.as_mut_ptr().offset(i as! isize))); i = i + 1 }
        FCBDATA.as_mut_ptr()
    }
}
@unchecked
fn fcb_stage_out(_r: Intpack) {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), std.ptr.read(FCBDATA.as_mut_ptr().offset(i as! isize))); i = i + 1 }
    }
}
@unchecked
fn fcb_read_seq_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
@unchecked
fn fcb_write_seq_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
fn check(ok: bool, code: u8) { if !ok { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn fixture(attr: u8, requested: u8) {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(CALLER.as_mut_ptr().offset(i as! isize), (0xA0 + (i as! u8)) as! u8); i = i + 1 }
        std.ptr.write(CALLER.as_mut_ptr(), 0xFF); std.ptr.write(CALLER.as_mut_ptr().offset(1), 0x91); std.ptr.write(CALLER.as_mut_ptr().offset(2), 0x82); std.ptr.write(CALLER.as_mut_ptr().offset(3), 0x73); std.ptr.write(CALLER.as_mut_ptr().offset(4), 0x64); std.ptr.write(CALLER.as_mut_ptr().offset(5), 0x55); std.ptr.write(CALLER.as_mut_ptr().offset(6), requested)
        std.ptr.write(CALLER.as_mut_ptr().offset(7), 1)
        var j: u16 = 0
        while j < 11 { std.ptr.write(CALLER.as_mut_ptr().offset((8 + j) as! isize), [69,88,84,32,32,32,32,32,68,65,84][j as usize]); j = j + 1 }
        var k: u16 = 0
        while k < 512 { std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(k as! isize), 0xCC); k = k + 1 }
        var names: [u8; 11] = [69,88,84,32,32,32,32,32,68,65,84]
        var q: u16 = 0
        while q < 11 { std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(q as! isize), names[q as usize]); q = q + 1 }
        std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(11), attr)
        std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(26), 2); std.ptr.write(MEDIA_DIR.as_mut_ptr().offset(27), 0)
        var m: u16 = 0
        while m < 64 { std.ptr.write(FATIMG.as_mut_ptr().offset(m as! isize), 0xA5); m = m + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 3)
        fat_set(FATIMG.as_mut_ptr(), 3, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 4, 0x456)
        fat_set(FATIMG.as_mut_ptr(), 5, 0x789)
        var n: u16 = 0
        while n < 64 { std.ptr.write(FAT_COPY.as_mut_ptr().offset(n as! isize), std.ptr.read(FATIMG.as_mut_ptr().offset(n as! isize))); n = n + 1 }
        var p: u16 = 0
        while p < 512 { std.ptr.write(DIR_BEFORE.as_mut_ptr().offset(p as! isize), std.ptr.read(MEDIA_DIR.as_mut_ptr().offset(p as! isize))); p = p + 1 }
        FCBSEQ_DS = 0; FCBSEQ_DX = 0x3000; FCBSEQ_FN = 0x16; OPENED = 0xFFFF; FAT_WRITES = 0; DIR_WRITES = 0
    }
}
fn run_create(attr: u8, requested: u8, status: u8, out_attr: u8, release: bool) {
    unsafe {
        fixture(attr, requested)
        fcb_seq_work()
        check(FCBSEQ_STATUS == status, 1)
        check(CALLER[0] == 0xFF && CALLER[1] == 0x91 && CALLER[2] == 0x82 && CALLER[3] == 0x73 && CALLER[4] == 0x64 && CALLER[5] == 0x55 && CALLER[6] == requested, 2)
        if status == 0 {
            check(OPENED == 0, 3)
            var d: u16 = 0
            while d < 32 {
                const expected = if d < 11 { [69,88,84,32,32,32,32,32,68,65,84][d as usize] } else if d == 11 { out_attr } else if d == 22 { 0x78 } else if d == 23 { 0x56 } else if d == 24 { 0x34 } else if d == 25 { 0x12 } else { 0 }
                check(std.ptr.read(MEDIA_DIR.as_mut_ptr().offset(d as! isize)) == expected, 12)
                d = d + 1
            }
            while d < 512 { check(std.ptr.read(MEDIA_DIR.as_mut_ptr().offset(d as! isize)) == std.ptr.read(DIR_BEFORE.as_mut_ptr().offset(d as! isize)), 13); d = d + 1 }
            check(fat_get(FATIMG.as_mut_ptr(), 2) == 0 && fat_get(FATIMG.as_mut_ptr(), 3) == 0, 5)
            check(fat_get(FAT_COPY.as_mut_ptr(), 2) == 0 && fat_get(FAT_COPY.as_mut_ptr(), 3) == 0, 6)
            check(fat_get(FATIMG.as_mut_ptr(), 4) == 0x456 && fat_get(FATIMG.as_mut_ptr(), 5) == 0x789, 7)
            check(FAT_WRITES == 1 && DIR_WRITES == 1, 8)
        } else {
            var d: u16 = 0
            while d < 512 { check(std.ptr.read(MEDIA_DIR.as_mut_ptr().offset(d as! isize)) == std.ptr.read(DIR_BEFORE.as_mut_ptr().offset(d as! isize)), 14); d = d + 1 }
            check(MEDIA_DIR[11] == attr && MEDIA_DIR[26] == 2 && MEDIA_DIR[27] == 0, 9)
            check(fat_get(FATIMG.as_mut_ptr(), 2) == 3 && fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF, 10)
            check(FAT_WRITES == 0 && DIR_WRITES == 0, 11)
        }
    }
}
fn main() {
    run_create(0, 0, 0, 0, true)
    run_create(1, 0x20, 0, 0x20, true)
    run_create(0x20, 1, 0, 1, true)
    run_create(2, 0, 0xFF, 0, false)
    run_create(4, 2, 0xFF, 0, false)
    run_create(6, 2, 0xFF, 0, false)
    run_create(2, 2, 0, 2, true)
    run_create(4, 4, 0, 4, true)
    run_create(6, 6, 0, 6, true)
    print("PASS: extended AH=16h dispatch, caller prefix preservation, exact attribute eligibility, directory bytes and released/preserved FAT chains")
}
EOF

extract_functions "$kernel_source" fcb_drive fcb_normalize fcb_seq_work fcb_create fat_get fat_set >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
