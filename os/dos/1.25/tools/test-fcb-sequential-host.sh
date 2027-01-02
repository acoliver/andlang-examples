#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_HOST_WORK:-${TMPDIR:?}/dos125/fcb-sequential-host-20261227}"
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
. "$script_dir/host-transfer.sh"

cat >"$work/harness.and" <<'EOF'
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
const FILE_SIZE: u32 = 129 * 128 + 5
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 64, firrec: 20, maxclus: 80, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 80 }
static mut DISK: [u8; 40960] = [0; 40960]
static mut DTA: [u8; 128] = [0; 128]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut CON_CTRLZ: bool = false
static mut SECTBUF: [u8; 512] = [0; 512]
static mut FATIMG: [u8; 256] = [0; 256]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut FATDRV: u8 = 0
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut BUFSECNUM: u16 = 0
static mut OPEN_COUNT: u8 = 0
static mut LOAD_COUNT: u8 = 0
fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn device_id(_name: *mut u8) -> u8 { 0 }
@unchecked
fn open_device(_fcb: *mut u8, _id: u8) {}
@unchecked
fn read_device(_id: u8, _dta: *mut u8, _len: u16) -> (u16, bool) { (0, false) }
@unchecked
fn find_file_matching(_drv: u8, _name: *mut u8, _attr: u8) -> u16 { 3 }
@unchecked
fn load_fat(drv: u8) -> u8 { unsafe { LOAD_COUNT = LOAD_COUNT + 1; FATDRV = drv }; 0 }
@unchecked
fn open_ent(_drv: u8, fcb: *mut u8, ent: u16) -> u8 {
    unsafe {
        if ent != 3 { return 0xFF }
        OPEN_COUNT = OPEN_COUNT + 1
        std.ptr.write(fcb.offset(14), 128)
        std.ptr.write(fcb.offset(15), 0)
        std.ptr.write(fcb.offset(16), FILE_SIZE as! u8)
        std.ptr.write(fcb.offset(17), (FILE_SIZE >> 8) as! u8)
        std.ptr.write(fcb.offset(18), (FILE_SIZE >> 16) as! u8)
        std.ptr.write(fcb.offset(19), (FILE_SIZE >> 24) as! u8)
        std.ptr.write(fcb.offset(24), 0x40)
        std.ptr.write(fcb.offset(25), 2)
        std.ptr.write(fcb.offset(26), 0)
        std.ptr.write(fcb.offset(27), 2)
        std.ptr.write(fcb.offset(28), 0)
        std.ptr.write(fcb.offset(29), 0)
        std.ptr.write(fcb.offset(30), 0)
    }
    0
}
@unchecked
fn fat_get(_fat: *mut u8, cluster: u16) -> u16 { if cluster < 80 { cluster + 1 } else { 0xFFF } }
@unchecked
fn cluster_sector(_dpb: *mut Dpb, cluster: u16) -> u16 { 20 + cluster - 2 }
@unchecked
fn flush_dirty() -> u8 { 0 }
@unchecked
fn disk_read_lba(_drv: u8, lba: u16, count: u16, dst: *mut u8) -> u8 {
    unsafe {
        if count != 1 || lba < 20 || lba >= 100 { return 1 }
        var i: u16 = 0
        while i < 512 {
            std.ptr.write(dst.offset(i as! isize), DISK[((lba - 20) * 512 + i) as usize])
            i = i + 1
        }
    }
    0
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, size: u16) {
    unsafe {
        var i: u16 = 0
        while i < size {
            std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize)))
            if off + i < 128 { std.ptr.write(DTA.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }
            i = i + 1
        }
    }
}
fn expected_byte(pos: u32) -> u8 { ((pos * 7 + 3) % 251) as! u8 }
fn fail(code: u8) { print("FCB sequential failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn main() {
    unsafe {
        var pos: u32 = 0
        while pos < FILE_SIZE {
            const sector = (pos / 512) as! u16
            const within = (pos % 512) as! u16
            std.ptr.write(DISK.as_mut_ptr().offset((sector * 512 + within) as! isize), expected_byte(pos))
            pos = pos + 1
        }
        var fcb: [u8; 37] = [0; 37]
        fcb[0] = 0
        fcb[1] = 70
        fcb[2] = 73
        fcb[3] = 76
        fcb[4] = 69
        fcb[9] = 68
        fcb[10] = 65
        fcb[11] = 84
        check(fcb_open(0, fcb.as_mut_ptr()) == 0, 1)
        check(OPEN_COUNT == 1 && LOAD_COUNT == 1, 2)
        check(fcb[14] == 128 && fcb[16] == FILE_SIZE as! u8 && fcb[25] == 2, 3)
        var record: u16 = 0
        while record < 129 {
            var i: u16 = 0
            while i < 128 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0xCC); i = i + 1 }
            const status = fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0)
            check(status == 0, 4)
            i = 0
            while i < 128 {
                check(DTA[i as usize] == expected_byte(record as u32 * 128 + i as u32), 5)
                i = i + 1
            }
            const nr = fcb[32] as u16
            const extent = (fcb[12] as u16) | ((fcb[13] as u16) << 8)
            check(extent * 128 + nr == record + 1, 6)
            record = record + 1
        }
        check(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 7)
        var i: u16 = 0
        while i < 128 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0) == 3, 8)
        i = 0
        while i < 5 {
            check(DTA[i as usize] == expected_byte(129 * 128 + i as u32), 9)
            i = i + 1
        }
        while i < 128 { check(DTA[i as usize] == 0, 10); i = i + 1 }
        check(fcb[32] == 2 && fcb[12] == 1 && fcb[13] == 0, 11)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0) == 1, 12)
        check(fcb[32] == 2 && fcb[12] == 1, 13)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0, 14)
        fcb_set_sequential(fcb.as_mut_ptr(), 0)
        var offsets: [u16; 3] = [0xFF7F, 0xFF80, 0xFF81]
        var boundary: u16 = 0
        while boundary < 3 {
            const off = offsets[boundary as usize]
            i = 0
            const init_len = if boundary == 2 { 127 } else { 128 }
            while i < init_len { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), 0xCC); i = i + 1 }
            if boundary == 0 { std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF7E), 0xCC) }
            if boundary == 2 { std.ptr.write(MEMORY.as_mut_ptr(), 0xCC) }
            fcb_set_sequential(fcb.as_mut_ptr(), 0)
            const status = fcb_read_seq_far(0, fcb.as_mut_ptr(), 0x1234, off)
            if boundary < 2 {
                check(status == if boundary == 0 { 0 } else { 2 }, 15)
                i = 0
                while i < 128 { check(MEMORY[(off + i) as usize] == expected_byte(i as u32), 16); i = i + 1 }
                check(fcb[32] == 1 && fcb[12] == 0 && fcb[13] == 0, 17)
                if boundary == 0 { check(MEMORY[0xFF7E] == 0xCC, 18) }
            } else {
                check(status == 2, 19)
                check(fcb[32] == 0 && fcb[12] == 0 && fcb[13] == 0, 20)
                check(MEMORY[0xFF81] == 0xCC && MEMORY[0xFFFF] == 0xCC && MEMORY[0] == 0xCC, 21)
            }
            boundary = boundary + 1
        }
        print("PASS: production FCB open/read transfers complete and padded records, advances across record 127, returns physical EOF, and enforces 128-byte DTA segment limits at FF7Fh/FF80h/FF81h")
    }
}
EOF

{ transfer_disk_runs read; transfer_functions load; } >>"$work/harness.and"
extract_functions "$kernel_source" fcb_open fcb_open_matching | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
