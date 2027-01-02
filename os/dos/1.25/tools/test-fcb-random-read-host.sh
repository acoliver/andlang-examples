#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_RANDOM_READ_HOST_WORK:-${TMPDIR:?}/dos125/fcb-random-read-host-20261228}"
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
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 10, fatcnt: 2, maxent: 64, firrec: 20, maxclus: 80, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 80 }
static mut FATIMG: [u8; 256] = [0; 256]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut SECTBUF: [u8; 512] = [0; 512]
static mut DISK: [u8; 40960] = [0; 40960]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut FCBDATA: [u8; 44] = [0; 44]
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut CON_CTRLZ: bool = false
static mut FATDRV: u8 = 0
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut BUFSECNUM: u16 = 0
static mut RND_DS: u16 = 0
static mut RND_DX: u16 = 0
static mut RND_FN: u8 = 0
static mut RND_STATUS: u8 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
static mut BLOCK27_DS: u16 = 0
static mut BLOCK27_DX: u16 = 0
static mut BLOCK27_CX: u16 = 0
static mut BLOCK27_STATUS: u8 = 0
static mut BLOCK27_ACTUAL: u16 = 0
static mut READS: u16 = 0
static mut LAST_LBA: u16 = 0
static mut READ_LBAS: [u16; 64] = [0; 64]
fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn load_fat(drv: u8) -> u8 { unsafe { FATDRV = drv }; 0 }
@unchecked
fn flush_dirty() -> u8 { unsafe { BUFDIRTY = 0 }; 0 }
@unchecked
fn disk_read_lba(drv: u8, lba: u16, count: u16, dst: *mut u8) -> u8 {
    unsafe {
        if drv != 0 || count != 1 || lba < 20 || lba >= 100 { return 1 }
        std.ptr.write(READ_LBAS.as_mut_ptr().offset(READS as! isize), lba)
        READS = READS + 1
        LAST_LBA = lba
        var i: u16 = 0
        while i < 512 { std.ptr.write(dst.offset(i as! isize), DISK[((lba - 20) * 512 + i) as usize]); i = i + 1 }
    }
    0
}
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]); i = i + 1 } }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 } }
}
@unchecked
fn read_device(_id: u8, _dta: *mut u8, _len: u16) -> (u16, bool) { (0, false) }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn drive_count() -> u8 { 4 }
@unchecked
fn fcb_write_random_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
fn fail(code: u8) { print("FCB random read failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn fixture() {
    unsafe {
        // FAT12 links 2 -> 5 -> 7 -> EOC. Their data sectors are 20, 23, 25.
        std.ptr.write(FATIMG.as_mut_ptr().offset(3), 5); std.ptr.write(FATIMG.as_mut_ptr().offset(4), 0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(7), 0x70); std.ptr.write(FATIMG.as_mut_ptr().offset(8), 0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(10), 0xFF); std.ptr.write(FATIMG.as_mut_ptr().offset(11), 0x0F)
        var ordinal: u16 = 0
        while ordinal < 33 {
            const cluster = if ordinal == 0 { 2 as! u16 } else if ordinal == 1 { 5 as! u16 } else if ordinal == 2 { 7 as! u16 } else { ordinal * 2 + 3 }
            const next = if ordinal == 32 { 0xFFF as! u16 } else if ordinal == 0 { 5 as! u16 } else if ordinal == 1 { 7 as! u16 } else if ordinal == 2 { 9 as! u16 } else { (ordinal + 1) * 2 + 3 }
            fat_set(FATIMG.as_mut_ptr(), cluster, next)
            const lba = cluster_sector(std.ptr.addr_of_mut(mut DPB), cluster)
            var j: u16 = 0
            while j < 512 { std.ptr.write(DISK.as_mut_ptr().offset(((lba - 20) * 512 + j) as! isize), ((ordinal as u32 * 512 + j as u32) * 7 + 3) as! u8); j = j + 1 }
            ordinal = ordinal + 1
        }
        // Decoys prove that the chain, not adjacent sectors, supplied data.
        var lba: u16 = 20
        while lba < 90 { if lba != 20 && lba != 23 && lba != 25 && lba != 29 && lba != 31 && lba != 33 && lba != 35 && lba != 37 && lba != 39 && lba != 41 && lba != 43 && lba != 45 && lba != 47 && lba != 49 && lba != 51 && lba != 53 && lba != 55 && lba != 57 && lba != 59 && lba != 61 && lba != 63 && lba != 65 && lba != 67 && lba != 69 && lba != 71 && lba != 73 && lba != 75 && lba != 77 && lba != 79 && lba != 81 && lba != 83 && lba != 85 { std.ptr.write(DISK.as_mut_ptr().offset(((lba - 20) * 512) as! isize), 0xEE) }; lba = lba + 1 }
    }
}
fn fcb_init(fcb: *mut u8, rr: u32, size: u32, recsize: u16) {
    unsafe {
        var i: u16 = 0
        while i < 37 { std.ptr.write(fcb.offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(fcb.offset(14), recsize as! u8); std.ptr.write(fcb.offset(15), (recsize >> 8) as! u8)
        std.ptr.write(fcb.offset(16), size as! u8); std.ptr.write(fcb.offset(17), (size >> 8) as! u8)
        std.ptr.write(fcb.offset(18), (size >> 16) as! u8); std.ptr.write(fcb.offset(19), (size >> 24) as! u8)
        std.ptr.write(fcb.offset(24), 0x40); std.ptr.write(fcb.offset(25), 2); std.ptr.write(fcb.offset(27), 2)
        std.ptr.write(fcb.offset(33), rr as! u8); std.ptr.write(fcb.offset(34), (rr >> 8) as! u8)
        std.ptr.write(fcb.offset(35), (rr >> 16) as! u8); std.ptr.write(fcb.offset(36), (rr >> 24) as! u8)
    }
}
fn byte_at(pos: u32) -> u8 { ((pos * 7 + 3) % 256) as! u8 }
fn main() {
    unsafe {
        fixture()
        // Production single-record path through fragmented FAT: RR 1 uses
        // cluster 2; RR 4 starts at byte 512 on cluster 5.
        var fcb: [u8; 37] = [0; 37]
        fcb_init(fcb.as_mut_ptr(), 1, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 0, 1)
        var i: u16 = 0
        while i < 128 { check(MEMORY[(0x8000 + i) as usize] == byte_at(128 + i as u32), 2); i = i + 1 }
        check(READS == 1 && LAST_LBA == 20, 3)
        check(fcb[33] == 1 && fcb[32] == 1 && fcb[12] == 0, 4)
        const before = READS
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 0, 5)
        check(READS == before && fcb[33] == 1 && fcb[32] == 1, 6)
        i = 0
        while i < 128 { check(MEMORY[(0x8000 + i) as usize] == byte_at(128 + i as u32), 7); i = i + 1 }
        fcb_init(fcb.as_mut_ptr(), 4, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 0, 8)
        i = 0
        while i < 128 { check(MEMORY[(0x8000 + i) as usize] == byte_at(512 + i as u32), 9); i = i + 1 }
        check(READS == 2 && READ_LBAS[0] == 20 && READ_LBAS[1] == 23, 10)
        // Partial record is zero-padded; EOF returns 1 and leaves caller DTA.
        fcb_init(fcb.as_mut_ptr(), 10, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 3, 11)
        i = 0
        while i < 20 { check(MEMORY[(0x8000 + i) as usize] == byte_at(1280 + i as u32), 12); i = i + 1 }
        while i < 128 { check(MEMORY[(0x8000 + i) as usize] == 0, 13); i = i + 1 }
        check(fcb[33] == 10 && fcb[32] == 10, 14)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8000), 0xCC)
        fcb_init(fcb.as_mut_ptr(), 11, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 1, 15)
        check(MEMORY[0x8000] == 0xCC && fcb[33] == 11 && fcb[32] == 11, 16)
        // Preserve the small-record SETUP/RNDRD control at RR 127/128.
        fcb_init(fcb.as_mut_ptr(), 127, 257, 2)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 0, 29)
        check(MEMORY[0x8000] == byte_at(254) && MEMORY[0x8001] == byte_at(255), 30)
        check(fcb[12] == 0 && fcb[32] == 127, 31)
        fcb_init(fcb.as_mut_ptr(), 128, 257, 2)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0x8000) == 3, 32)
        check(MEMORY[0x8000] == byte_at(256) && MEMORY[0x8001] == 0, 33)
        check(fcb[12] == 1 && fcb[32] == 0, 34)
        // Segment boundary trims whole records; no partial transfer.
        fcb_init(fcb.as_mut_ptr(), 0, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0xFF80) == 2, 17)
        fcb_init(fcb.as_mut_ptr(), 1, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0xFF80) == 2, 18)
        check(fcb[33] == 1 && fcb[34] == 0 && fcb[35] == 0, 19)
        // Random reads use one-record SETUP fitting. Exact and near-exact
        // boundaries preserve the requested RR; NOROOM returns record zero.
        fcb_init(fcb.as_mut_ptr(), 4, 1300, 128)
        std.ptr.write(MEMORY.as_mut_ptr(), 0xCC)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0xFF7F) == 0, 65)
        check(fcb[33] == 4 && fcb[32] == 4 && MEMORY[0] == 0xCC, 66)
        i = 0
        while i < 128 { check(MEMORY[(0xFF7F + i) as usize] == byte_at(512 + i as u32), 67); i = i + 1 }
        fcb_init(fcb.as_mut_ptr(), 5, 1300, 128)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0xFF80) == 2, 68)
        check(fcb[33] == 5 && fcb[32] == 5 && MEMORY[0] == 0xCC, 69)
        i = 0
        while i < 128 { check(MEMORY[(0xFF80 + i) as usize] == byte_at(640 + i as u32), 70); i = i + 1 }
        fcb_init(fcb.as_mut_ptr(), 6, 1300, 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF81), 0xCC)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0xFF81) == 2, 71)
        check(fcb[33] == 0 && fcb[34] == 0 && fcb[35] == 0 && fcb[32] == 0 && fcb[12] == 0 && fcb[13] == 0, 72)
        check(MEMORY[0xFF81] == 0xCC && MEMORY[0] == 0xCC, 73)
        // Actual rnd_work, stage bridges, extended FCB offset and AH=21 selector.
        var ext: [u8; 44] = [0; 44]
        ext[0] = 0xFF
        fcb_init(ext.as_mut_ptr().offset(7), 4, 1300, 128)
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x4000 + i) as! isize), ext[i as usize]); i = i + 1 }
        RND_DS = 0; RND_DX = 0x4000; RND_FN = 0x21; DMA_SEG = 0; DMA_OFF = 0x8100
        rnd_work()
        check(RND_STATUS == 0 && MEMORY[0x4000 + 7 + 33] == 4 && MEMORY[0x4000 + 7 + 32] == 4, 20)
        i = 0
        // Exercise the extracted AH=27h workhorse over the same fragmented FAT12 fixture.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 4, 1300, 128)
        BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
        DMA_SEG = 0; DMA_OFF = 0x8200
        i = 0
        while i < 260 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8200 + i) as! isize), 0xCC); i = i + 1 }
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 35)
        check(MEMORY[0x4000 + 33] == 6 && MEMORY[0x4000 + 32] == 6, 36)
        i = 0
        while i < 256 { check(MEMORY[(0x8200 + i) as usize] == byte_at(512 + i as u32), 37); i = i + 1 }
        check(MEMORY[0x8200 + 256] == 0xCC && MEMORY[0x8200 + 257] == 0xCC, 38)
        // Partial last record counts, is zero-padded, and leaves later DTA bytes intact.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 10, 1300, 128)
        BLOCK27_CX = 2
        i = 0
        while i < 260 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8300 + i) as! isize), 0xCC); i = i + 1 }
        DMA_OFF = 0x8300
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 1, 39)
        check(MEMORY[0x4000 + 33] == 11 && MEMORY[0x4000 + 32] == 11, 40)
        i = 0
        while i < 20 { check(MEMORY[(0x8300 + i) as usize] == byte_at(1280 + i as u32), 41); i = i + 1 }
        while i < 128 { check(MEMORY[(0x8300 + i) as usize] == 0, 42); i = i + 1 }
        check(MEMORY[0x8300 + 128] == 0xCC && MEMORY[0x8300 + 255] == 0xCC, 43)
        // The last complete record is full; the following partial record is padded.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 9, 1300, 128)
        BLOCK27_CX = 2
        DMA_OFF = 0x8310
        i = 0
        while i < 256 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8310 + i) as! isize), 0xCC); i = i + 1 }
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 2, 52)
        check(MEMORY[0x4000 + 33] == 11 && MEMORY[0x4000 + 32] == 11, 53)
        i = 0
        while i < 128 { check(MEMORY[(0x8310 + i) as usize] == byte_at(1152 + i as u32), 54); i = i + 1 }
        while i < 148 { check(MEMORY[(0x8310 + i) as usize] == byte_at(1280 + (i - 128) as u32), 55); i = i + 1 }
        while i < 256 { check(MEMORY[(0x8310 + i) as usize] == 0, 56); i = i + 1 }
        // CX=0 does not touch disk, returns zero records, and derives the same cursor.
        const reads_before_zero = READS
        // Starting at EOF returns AL=1, CX=0, and leaves caller DTA untouched.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 11, 1300, 128)
        BLOCK27_CX = 2
        DMA_OFF = 0x8350
        i = 0
        while i < 256 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8350 + i) as! isize), 0xCC); i = i + 1 }
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 49)
        check(MEMORY[0x4000 + 33] == 11 && MEMORY[0x4000 + 32] == 11, 50)
        check(MEMORY[0x8350] == 0xCC && MEMORY[0x8350 + 255] == 0xCC, 51)
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 128, 257, 2)
        BLOCK27_CX = 0
        DMA_OFF = 0x8400
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 0 && READS == reads_before_zero, 44)
        check(MEMORY[0x4000 + 33] == 128 && MEMORY[0x4000 + 32] == 0 && MEMORY[0x4000 + 12] == 1, 45)
        // Two records cross RR 127/128 and advance NR/extent by two.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 127, 258, 2)
        BLOCK27_CX = 2
        DMA_OFF = 0x8500
        i = 0
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 46)
        check(MEMORY[0x4000 + 33] == 129 && MEMORY[0x4000 + 32] == 1 && MEMORY[0x4000 + 12] == 1, 47)
        check(MEMORY[0x8500] == byte_at(254) && MEMORY[0x8501] == byte_at(255) && MEMORY[0x8502] == byte_at(256) && MEMORY[0x8503] == byte_at(257), 48)
        while i < 128 { check(MEMORY[(0x8100 + i) as usize] == byte_at(512 + i as u32), 21); i = i + 1 }
        // One record ending at FFFFh fits. A second requested record
        // cannot wrap into offset zero and must remain untouched.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 4, 1300, 128)
        BLOCK27_CX = 2
        DMA_OFF = 0xFF80
        std.ptr.write(MEMORY.as_mut_ptr(), 0xCC)
        i = 0
        while i < 128 { std.ptr.write(MEMORY.as_mut_ptr().offset((0xFF80 + i) as! isize), 0xCC); i = i + 1 }
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 58)
        check(MEMORY[0x4000 + 33] == 5 && MEMORY[0x4000 + 32] == 5, 59)
        i = 0
        while i < 128 { check(MEMORY[(0xFF80 + i) as usize] == byte_at(512 + i as u32), 60); i = i + 1 }
        check(MEMORY[0] == 0xCC, 61)
        // One byte short of a 64-byte record boundary still transfers
        // exactly one full record, not a partial record.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 4, 1300, 64)
        BLOCK27_CX = 2
        DMA_OFF = 0xFF81
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 62)
        check(MEMORY[0x4000 + 33] == 5 && MEMORY[0x4000 + 32] == 5, 63)
        i = 0
        while i < 64 { check(MEMORY[(0xFF81 + i) as usize] == byte_at(256 + i as u32), 64); i = i + 1 }
        // PARTSEG's MUL leaves DX:AX zero when no record fits the DTA, so
        // FINBLK reports CX=0 and FINRND stores RR, NR and extent zero.
        const reads_before_no_fit = READS
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 130, 1300, 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 12), 0x55)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 13), 0xAA)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 32), 9)
        DMA_OFF = 0xFF81
        BLOCK27_CX = 2
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF81), 0xCC)
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 0, 74)
        check(READS == reads_before_no_fit, 75)
        check(MEMORY[0x4000 + 33] == 0 && MEMORY[0x4000 + 34] == 0 && MEMORY[0x4000 + 35] == 0, 76)
        check(MEMORY[0x4000 + 32] == 0 && MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0, 77)
        check(MEMORY[0xFF81] == 0xCC && MEMORY[0] == 0xCC, 78)
        // SETUP's one-record trim at RR 127 completes RR 127, then FINBLK
        // advances to RR 128 and derives extent 1 / next-record 0.
        fcb_init(MEMORY.as_mut_ptr().offset(0x4000), 127, 16896, 128)
        BLOCK27_CX = 2
        DMA_OFF = 0xFF80
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF80), 0xCC)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFFFF), 0xDD)
        fcb_read_random_block27()
        check(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 82)
        check(MEMORY[0x4000 + 33] == 128 && MEMORY[0x4000 + 32] == 0 && MEMORY[0x4000 + 12] == 1, 83)
        i = 0
        while i < 128 { check(MEMORY[(0xFF80 + i) as usize] == byte_at(16256 + i as u32), 84); i = i + 1 }
        check(MEMORY[0] == 0xCC && MEMORY[0xFFFF] == byte_at(16383), 85)
        print("PASS: AH=27h exact count/status, fragmented FAT12, DTA suffix, partial EOF, zero count, RR 127/128 trim and 130 no-fit; AH=21h regression also passes")
    }
}
EOF

{ transfer_disk_runs read; transfer_functions load; } >>"$work/harness.and"
extract_functions "$kernel_source" fat_get fat_set cluster_sector fcb_read_random_block27 fcb_stage_in fcb_stage_out fcb_normalize fcb_drive rnd_work | \
    sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
