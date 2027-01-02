#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_RANDOM_WRITE_HOST_WORK:-${TMPDIR:?}/dos125/fcb-random-write-host-20261228}"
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
const DEV_CON: u8 = 0xFF
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
copy struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 10, fatcnt: 1, maxent: 64, firrec: 20, maxclus: 40, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 128 }
static mut FATIMG: [u8; 256] = [0; 256]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut SECTBUF: [u8; 512] = [0; 512]
static mut DISK: [u8; 65536] = [0; 65536]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut FCBDATA: [u8; 44] = [0; 44]
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut DIRSECT: [u8; 512] = [0; 512]
static mut FATDRV: u8 = 0xFF
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut BUFSECNUM: u16 = 0
static mut RND_DS: u16 = 0
static mut RND_DX: u16 = 0
static mut RND_FN: u8 = 0
static mut RND_STATUS: u8 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
static mut FLUSHES: u16 = 0
static mut FLUSH_LBA: u16 = 0
static mut BLOCK28_DS: u16 = 0
static mut BLOCK28_DX: u16 = 0
static mut BLOCK28_CX: u16 = 0
static mut BLOCK28_STATUS: u8 = 0
static mut BLOCK28_ACTUAL: u16 = 0
static mut DEVICE_BLOCK_WRITE: bool = false
static mut DEVICE_BLOCK_STOPPED: bool = false

fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn find_file(_drv: u8, _name: *mut u8) -> u16 { 0 }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 { if sec == 4 { 0 } else { 1 } }
@unchecked
fn load_fat(drv: u8) -> u8 { unsafe { FATDRV = drv }; 0 }
@unchecked
fn date16() -> u32 { 0x12345678 }
@unchecked
fn write_device(_id: u8, _buf: *mut u8, _count: u16) -> u8 { 1 }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn drive_count() -> u8 { 4 }
@unchecked
fn fcb_read_random_far(_drv: u8, _fcb: *mut u8, _seg: u16, _off: u16) -> u8 { 0 }
@unchecked
fn disk_read_lba(drv: u8, lba: u16, count: u8, dst: *mut u8) -> u8 {
    unsafe {
        if drv != 0 || count != 1 || lba < 20 || lba >= 148 { return 1 }
        var i: u16 = 0
        while i < 512 { std.ptr.write(dst.offset(i as! isize), DISK[((lba - 20) * 512 + i) as usize]); i = i + 1 }
    }
    0
}
@unchecked
fn disk_write_lba(drv: u8, lba: u16, count: u8, src: *mut u8) -> u8 {
    unsafe {
        if drv != 0 || count != 1 || lba < 20 || lba >= 148 { return 1 }
        var i: u16 = 0
        while i < 512 { std.ptr.write(DISK.as_mut_ptr().offset(((lba - 20) * 512 + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
        FLUSHES = FLUSHES + 1
        FLUSH_LBA = lba
    }
    0
}
@unchecked
fn flush_dirty() -> u8 {
    unsafe {
        if BUFDIRTY == 0 { return 0 }
        const status = disk_write_lba(BUFSECDRV, BUFSECNUM, 1, SECTBUF.as_mut_ptr())
        if status == 0 { BUFDIRTY = 0 }
        status
    }
}
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]); i = i + 1 } }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 } }
}
fn fail(code: u8) { print("FCB random write failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn put32(fcb: *mut u8, off: u16, value: u32) {
    unsafe { std.ptr.write(fcb.offset(off as! isize), value as! u8); std.ptr.write(fcb.offset((off + 1) as! isize), (value >> 8) as! u8); std.ptr.write(fcb.offset((off + 2) as! isize), (value >> 16) as! u8); std.ptr.write(fcb.offset((off + 3) as! isize), (value >> 24) as! u8) }
}
fn get32(fcb: *mut u8, off: u16) -> u32 {
    unsafe { (std.ptr.read(fcb.offset(off as! isize)) as! u32) | ((std.ptr.read(fcb.offset((off + 1) as! isize)) as! u32) << 8) | ((std.ptr.read(fcb.offset((off + 2) as! isize)) as! u32) << 16) | ((std.ptr.read(fcb.offset((off + 3) as! isize)) as! u32) << 24) }
}
fn init_fcb(fcb: *mut u8, rr: u32, size: u32, first: u16) {
    unsafe {
        var i: u16 = 0
        while i < 37 { std.ptr.write(fcb.offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(fcb.offset(14), 4); std.ptr.write(fcb.offset(15), 0)
        put32(fcb, 16, size)
        std.ptr.write(fcb.offset(25), first as! u8); std.ptr.write(fcb.offset(26), (first >> 8) as! u8)
        std.ptr.write(fcb.offset(27), first as! u8); std.ptr.write(fcb.offset(28), (first >> 8) as! u8)
        put32(fcb, 33, rr)
        std.ptr.write(fcb.offset(1), 70); std.ptr.write(fcb.offset(2), 73); std.ptr.write(fcb.offset(3), 76); std.ptr.write(fcb.offset(4), 69)
    }
}
fn payload(off: u16) -> u8 { (0xA0 + off) as! u8 }
fn main() {
    unsafe {
        var i: u16 = 0
        while i < 65535 { std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), 0xEE); i = i + 1 }
        std.ptr.write(FATIMG.as_mut_ptr(), 0xFE)
        std.ptr.write(FATIMG.as_mut_ptr().offset(1), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(2), 0xFF)
        // Start with an empty file. Random writes at RR 0, 127 and 128
        // exercise allocation, repeated positioning, and extent rollover.
        var fcb: [u8; 37] = [0; 37]
        init_fcb(fcb.as_mut_ptr(), 0, 0, 0)
        i = 0
        while i < 4 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8000 + i) as! isize), payload(i)); i = i + 1 }
        RND_DS = 0; RND_DX = 0x4000; RND_FN = 0x22; DMA_SEG = 0; DMA_OFF = 0x8000
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x4000 + i) as! isize), fcb[i as usize]); i = i + 1 }
        rnd_work()
        check(RND_STATUS == 0, 1)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 4, 2)
        check(MEMORY[0x4000 + 25] == 2 && MEMORY[0x4000 + 26] == 0, 30)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF, 31)
        check(flush_dirty() == 0, 20)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 3)
        check(MEMORY[0x4000 + 32] == 0, 4)
        check(FLUSHES == 1 && FLUSH_LBA == 20, 5)
        check(DISK[0] == payload(0) && DISK[1] == payload(1) && DISK[2] == payload(2) && DISK[3] == payload(3), 6)
        // Same RR replaces the same record and does not extend FILSIZ.
        i = 0
        while i < 4 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8100 + i) as! isize), (0xD0 + i) as! u8); i = i + 1 }
        DMA_OFF = 0x8100
        rnd_work()
        check(RND_STATUS == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 4, 7)
        check(flush_dirty() == 0, 21)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 8)
        check(DISK[0] == 0xD0 && DISK[1] == 0xD1 && DISK[2] == 0xD2 && DISK[3] == 0xD3, 9)
        // A compact record size lets RR 127 and RR 128 fit on this test disk.
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 127)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8200), 0x7F)
        DMA_OFF = 0x8200
        rnd_work()
        check(RND_STATUS == 0, 24)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 128, 10)
        check(flush_dirty() == 0, 22)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 127, 11)
        check(DISK[127] == 0x7F, 12)
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8300), 0x80)
        DMA_OFF = 0x8300
        rnd_work()
        check(RND_STATUS == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 129, 13)
        check(flush_dirty() == 0, 23)
        check(MEMORY[0x4000 + 12] == 1 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0, 14)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF && fat_get(FATIMG.as_mut_ptr(), 3) == 0, 32)
        check(DISK[128] == 0x80, 15)
        check(flush_dirty() == 0, 16)
        check(FLUSHES >= 2, 17)
        // Flush every dirty sector, then verify the exact stored bytes.
        check(DISK[0] == 0xD0 && DISK[1] == 0xD1 && DISK[2] == 0xD2 && DISK[3] == 0xD3, 18)
        check(DISK[127] == 0x7F && DISK[128] == 0x80, 19)
        // Single-record random writes at DTA boundaries retain their input
        // RR. FF80h transfers one whole record with trim status; FF81h fits
        // none, resets RR to zero, and leaves the file, FAT, sector and DTA.
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 1)
        i = 0
        while i < 128 { std.ptr.write(MEMORY.as_mut_ptr().offset((0xFF7F + i) as! isize), payload(i)); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr(), 0xCC)
        DMA_OFF = 0xFF7F
        RND_DS = 0; RND_DX = 0x4000; RND_FN = 0x22
        rnd_work()
        check(RND_STATUS == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 256, 69)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 1 && MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 1 && MEMORY[0] == 0xCC, 70)
        check(flush_dirty() == 0 && fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF, 71)
        i = 0
        while i < 128 { check(DISK[(128 + i) as usize] == payload(i), 72); i = i + 1 }
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 2)
        i = 0
        while i < 128 { std.ptr.write(MEMORY.as_mut_ptr().offset((0xFF80 + i) as! isize), (0x40 + i) as! u8); i = i + 1 }
        DMA_OFF = 0xFF80
        rnd_work()
        check(RND_STATUS == 2 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 384, 73)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 2 && MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 2 && MEMORY[0] == 0xCC, 74)
        check(flush_dirty() == 0 && fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF, 75)
        i = 0
        while i < 128 { check(DISK[(256 + i) as usize] == (0x40 + i) as! u8, 76); i = i + 1 }
        const writes_before_no_fit = FLUSHES
        const byte_before_no_fit = DISK[384]
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 3)
        i = 0
        while i < 127 { std.ptr.write(MEMORY.as_mut_ptr().offset((0xFF81 + i) as! isize), 0x66); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF81), 0xCC)
        DMA_OFF = 0xFF81
        rnd_work()
        check(RND_STATUS == 2 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 384, 77)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0 && MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0 && MEMORY[0] == 0xCC, 78)
        check(FLUSHES == writes_before_no_fit && BUFDIRTY == 0, 79)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF && DISK[384] == byte_before_no_fit, 80)
        check(MEMORY[0xFF81] == 0xCC, 81)
        // A nonzero AH=28h request with no complete record fitting the DTA
        // reports CX=0, resets RR to zero, and does not touch disk or DTA.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 130, 1024, 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        fat_set(FATIMG.as_mut_ptr(), 2, 0x0FFF)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 12), 0x55)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 13), 0xAA)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 32), 9)
        DMA_OFF = 0xFF81
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFF81), 0xCC)
        const flushes_before_no_fit = FLUSHES
        const dirty_before_no_fit = BUFDIRTY
        const sector_byte_before_no_fit = DISK[0]
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 2
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 33)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 1024, 34)
        check(MEMORY[0x4000 + 25] == 2 && MEMORY[0x4000 + 26] == 0, 35)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 36)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0, 37)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF && BUFDIRTY == dirty_before_no_fit, 38)
        check(FLUSHES == flushes_before_no_fit && DISK[0] == sector_byte_before_no_fit && MEMORY[0xFF81] == 0xCC && MEMORY[0] == 0xCC, 82)
        // AH=28h CX=0 is WRTEOF, not an empty block transfer. It truncates
        // to RR*RECSIZ, reports zero completed records, and retains RR.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 129, 2)
        fat_set(FATIMG.as_mut_ptr(), 2, 0x0FFF)
        put32(MEMORY.as_mut_ptr().offset(0x4000), 33, 0)
        BLOCK28_CX = 0
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 83)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0, 84)
        check(MEMORY[0x4000 + 25] == 0 && MEMORY[0x4000 + 26] == 0, 85)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 86)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0, 87)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0 && drive_dirty(0) == 1, 88)
        // A successful three-record AH=28h call uses the production block
        // helper, allocates a three-cluster chain, flushes all bytes, and
        // advances RR and the FCB cursor by the completed record count.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 0, 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 2)
        i = 2
        while i <= 40 { fat_set(FATIMG.as_mut_ptr(), i, 0x0FFF); i = i + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 0)
        fat_set(FATIMG.as_mut_ptr(), 3, 0)
        fat_set(FATIMG.as_mut_ptr(), 4, 0)
        i = 0
        while i < 1536 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8600 + i) as! isize), (i & 0xFF) as! u8); i = i + 1 }
        DMA_OFF = 0x8600
        BLOCK28_CX = 3
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 3, 51)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 1536, 52)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 3, 53)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 3, 54)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 3 && fat_get(FATIMG.as_mut_ptr(), 3) == 4 && fat_get(FATIMG.as_mut_ptr(), 4) == 0x0FFF, 55)
        check(flush_dirty() == 0, 56)
        i = 0
        while i < 1536 { check(DISK[i as usize] == (i & 0xFF) as! u8, 57); i = i + 1 }
        // ALLOCATE runs before any transfer, so a full disk writes nothing.
        // CX returns the one record that would fit, AL is disk-full, and
        // FINBLK advances RR by one.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 0, 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 2)
        i = 3
        while i <= 40 { fat_set(FATIMG.as_mut_ptr(), i, 0x0FFF); i = i + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 0)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0, 46)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 47)
        i = 0
        while i < 512 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x8500 + i) as! isize), 0); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8500), 0x5A)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8501), 0xA5)
        DMA_OFF = 0x8500
        BLOCK28_CX = 2
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 1, 39)
        check(BLOCK28_ACTUAL == 1, 45)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0, 40)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 1, 41)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 1, 42)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0, 43)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0x0FFF && fat_get(FATIMG.as_mut_ptr(), 40) == 0x0FFF, 48)
        check(flush_dirty() == 0, 44)
        check(DISK[0] == 0 && DISK[1] == 1, 49)
        i = 2
        while i < 512 { check(DISK[i as usize] == (i & 0xFF) as! u8, 50); i = i + 1 }
        // With no free cluster, STORE reports disk full without extending
        // FILSIZ or advancing the random cursor.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 0, 0)
        i = 2
        while i <= 40 { fat_set(FATIMG.as_mut_ptr(), i, 0x0FFF); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x8400), 0x44)
        DMA_OFF = 0x8400
        rnd_work()
        check(RND_STATUS == 1, 25)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0, 26)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 27)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0, 28)
        check(BUFDIRTY == 0 && FLUSHES >= 2, 29)
        // AH=28h fits one 128-byte record exactly through FFFFh and
        // rejects the second requested record without wrapping DTA reads.
        i = 2
        while i <= 40 { fat_set(FATIMG.as_mut_ptr(), i, 0); i = i + 1 }
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 0, 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        i = 0
        while i < 128 { std.ptr.write(MEMORY.as_mut_ptr().offset((0xFF80 + i) as! isize), payload(i)); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr(), 0xCC)
        DMA_OFF = 0xFF80
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 2
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1, 58)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 128 && get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 1, 59)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 1, 66)
        check(MEMORY[0] == 0xCC && fat_get(FATIMG.as_mut_ptr(), 2) == 0x0FFF && fat_get(FATIMG.as_mut_ptr(), 3) == 0, 60)
        check(flush_dirty() == 0, 61)
        i = 0
        while i < 128 { check(DISK[i as usize] == payload(i), 62); i = i + 1 }
        // With 63 bytes available, one 64-byte record fits only as a
        // whole-record trim to zero; data, FAT and cursor stay unchanged.
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 0, 0)
        DMA_OFF = 0xFFC1
        BLOCK28_CX = 1
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 64)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFFC1), 0xCC)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0xFFFF), 0xDD)
        const fat_before_reject = fat_get(FATIMG.as_mut_ptr(), 2)
        const data_before_reject = DISK[0]
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 63)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 33) == 0, 64)
        check(MEMORY[0x4000 + 12] == 0 && MEMORY[0x4000 + 13] == 0 && MEMORY[0x4000 + 32] == 0, 67)
        check(MEMORY[0xFFC1] == 0xCC && MEMORY[0xFFFF] == 0xDD, 68)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == fat_before_reject && DISK[0] == data_before_reject, 65)
        // AH=28h CX=0 truncates a fragmented chain to the cluster holding
        // RR*RECSIZ, preserving that cluster and unlinking every later link.
        // Use both odd and even entries around the shared FAT12 byte.
        i = 0
        while i < 256 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 5)
        fat_set(FATIMG.as_mut_ptr(), 5, 7)
        fat_set(FATIMG.as_mut_ptr(), 7, 8)
        fat_set(FATIMG.as_mut_ptr(), 8, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 3, 0x456)
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 1, 2048, 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 4)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 0
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 89)
        check(get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 4, 90)
        check(MEMORY[0x4000 + 25] == 2 && MEMORY[0x4000 + 26] == 0, 91)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0 && fat_get(FATIMG.as_mut_ptr(), 8) == 0, 92)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0x456, 93)
        // Exact cluster boundary keeps RR*RECSIZ's final byte in cluster 2.
        i = 0
        while i < 256 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 5)
        fat_set(FATIMG.as_mut_ptr(), 5, 7)
        fat_set(FATIMG.as_mut_ptr(), 7, 8)
        fat_set(FATIMG.as_mut_ptr(), 8, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 3, 0x456)
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 128, 2048, 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 4)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 512, 94)
        check(MEMORY[0x4000 + 25] == 2 && fat_get(FATIMG.as_mut_ptr(), 2) == 0xFFF, 95)
        check(fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0 && fat_get(FATIMG.as_mut_ptr(), 8) == 0 && fat_get(FATIMG.as_mut_ptr(), 3) == 0x456, 96)
        // RR zero frees the entire fragmented chain and clears FIRCLUS.
        i = 0
        while i < 256 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        fat_set(FATIMG.as_mut_ptr(), 2, 5)
        fat_set(FATIMG.as_mut_ptr(), 5, 7)
        fat_set(FATIMG.as_mut_ptr(), 7, 8)
        fat_set(FATIMG.as_mut_ptr(), 8, 0xFFF)
        fat_set(FATIMG.as_mut_ptr(), 3, 0x456)
        init_fcb(MEMORY.as_mut_ptr().offset(0x4000), 0, 2048, 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 14), 4)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x4000 + 15), 0)
        fcb_write_random_block28()
        check(BLOCK28_STATUS == 0 && get32(MEMORY.as_mut_ptr().offset(0x4000), 16) == 0, 97)
        check(MEMORY[0x4000 + 25] == 0 && MEMORY[0x4000 + 26] == 0, 98)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0 && fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0 && fat_get(FATIMG.as_mut_ptr(), 8) == 0 && fat_get(FATIMG.as_mut_ptr(), 3) == 0x456, 99)
        print("PASS: AH=22h and AH=28h random FCB writes verify payload, FAT12 fragmented-chain truncation at in-cluster, boundary and zero positions")
    }
}
EOF
sed -n -f "$script_dir/tests/drives.sed" "$kernel_source" >>"$work/harness.and"

{ transfer_disk_runs write; transfer_functions store; } >>"$work/harness.and"
extract_functions "$kernel_source" fcb_write_random_block28 fcb_stage_in fcb_stage_out fcb_normalize fcb_drive rnd_work fat_get fat_set cluster_sector | \
    sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
