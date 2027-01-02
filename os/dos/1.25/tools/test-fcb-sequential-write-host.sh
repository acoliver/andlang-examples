#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_WRITE_HOST_WORK:-${TMPDIR:?}/dos125/fcb-sequential-write-host-20261227}"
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
copy struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 1, maxent: 16, firrec: 20, maxclus: 5, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 8 }
static mut DISK: [u8; 4096] = [0; 4096]
static mut DTA: [u8; 16] = [0; 16]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut SECTBUF: [u8; 512] = [0; 512]
static mut FATIMG: [u8; 256] = [0; 256]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut FATDRV: u8 = 0xFF
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut DEVICE_BLOCK_WRITE: bool = false
static mut DEVICE_BLOCK_STOPPED: bool = false
static mut BUFSECNUM: u16 = 0
static mut LOAD_COUNT: u8 = 0
static mut WRITE_COUNT: u16 = 0

fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn find_file(_drv: u8, _name: *mut u8) -> u16 { 3 }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 { if sec == 4 { 0 } else { 1 } }
@unchecked
fn load_fat(drv: u8) -> u8 { unsafe { LOAD_COUNT = LOAD_COUNT + 1; FATDRV = drv }; 0 }
@unchecked
fn date16() -> u32 { 0x12345678 }
@unchecked
fn write_device(_id: u8, _buf: *mut u8, _count: u16) -> u8 { 1 }
@unchecked
fn disk_read_lba(drv: u8, lba: u16, count: u8, dst: *mut u8) -> u8 {
    unsafe {
        if drv != 0 || count != 1 || lba < 20 || lba >= 28 { return 1 }
        var i: u16 = 0
        while i < 512 {
            std.ptr.write(dst.offset(i as! isize), DISK[((lba - 20) * 512 + i) as usize])
            i = i + 1
        }
    }
    0
}
@unchecked
fn disk_write_lba(drv: u8, lba: u16, count: u8, src: *mut u8) -> u8 {
    unsafe {
        if drv != 0 || count != 1 || lba < 20 || lba >= 28 { return 1 }
        var i: u16 = 0
        while i < 512 {
            std.ptr.write(DISK.as_mut_ptr().offset(((lba - 20) * 512 + i) as! isize), std.ptr.read(src.offset(i as! isize)))
            i = i + 1
        }
        WRITE_COUNT = WRITE_COUNT + 1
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
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, count: u16) {
    unsafe {
        var i: u16 = 0
        while i < count {
            const value = if off + i < 16 { DTA[(off + i) as usize] } else { MEMORY[(off + i) as usize] }
            std.ptr.write(dst.offset(i as! isize), value)
            i = i + 1
        }
    }
}
fn expected_old(pos: u16) -> u8 { ((pos * 13 + 37) % 251) as! u8 }
fn fail(code: u8) { print("FCB sequential write failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn main() {
    unsafe {
        var i: u16 = 0
        while i < 4096 { std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), 0xD7); i = i + 1 }
        i = 0
        while i < 512 {
            std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), expected_old(i))
            i = i + 1
        }
        std.ptr.write(FATIMG.as_mut_ptr(), 0xFE)
        std.ptr.write(FATIMG.as_mut_ptr().offset(1), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(2), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(3), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(4), 0x0F)
        var fcb: [u8; 37] = [0; 37]
        fcb[0] = 0
        fcb[1] = 70
        fcb[2] = 73
        fcb[3] = 76
        fcb[4] = 69
        fcb[9] = 68
        fcb[10] = 65
        fcb[11] = 84
        fcb[14] = 1
        fcb[16] = 0xFF
        fcb[17] = 1
        fcb[25] = 2
        fcb[27] = 2
        fcb[32] = 127
        fcb[12] = 3
        check(fcb_write_seq_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 1)
        check(fcb[32] == 0 && fcb[12] == 4 && fcb[16] == 0 && fcb[17] == 2, 2)
        std.ptr.write(DTA.as_mut_ptr(), 0xA1)
        check(fcb_write_seq_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 3)
        check(fcb[32] == 1 && fcb[12] == 4 && fcb[16] == 1 && fcb[17] == 2, 4)
        std.ptr.write(DTA.as_mut_ptr(), 0xB2)
        check(fcb_write_seq_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 5)
        check(fcb[32] == 2 && fcb[12] == 4 && fcb[16] == 2 && fcb[17] == 2, 6)
        check(flush_dirty() == 0, 7)
        check(WRITE_COUNT >= 2, 8)
        check(DISK[510] == expected_old(510), 9)
        check(DISK[511] == 0, 10)
        check(DISK[512] == 0xA1 && DISK[513] == 0xB2, 11)
        check(DISK[514] == expected_old(2), 12)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 3, 17)
        check(fat_get(FATIMG.as_mut_ptr(), 3) >= 0xFF8, 18)
        i = 0
        while i < 510 {
            check(DISK[i as usize] == expected_old(i), 13)
            i = i + 1
        }
        var readback: [u8; 3] = [0; 3]
        i = 0
        while i < 3 {
            const bytepos = 511 + i
            const lba = 20 + bytepos / 512
            check(disk_read_lba(0, lba, 1, SECTBUF.as_mut_ptr()) == 0, 14)
            readback[i as usize] = SECTBUF[(bytepos % 512) as usize]
            i = i + 1
        }
        check(readback[0] == 0 && readback[1] == 0xA1 && readback[2] == 0xB2, 15)
        check(LOAD_COUNT == 1, 16)
        var offsets: [u16; 3] = [0xFF7F, 0xFF80, 0xFF81]
        var boundary: u16 = 0
        while boundary < 3 {
            const off = offsets[boundary as usize]
            i = 0
            while i < 256 { std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), 0xD7); i = i + 1 }
            i = 0
            while i < 256 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
            std.ptr.write(FATIMG.as_mut_ptr(), 0xFE)
            std.ptr.write(FATIMG.as_mut_ptr().offset(1), 0xFF)
            std.ptr.write(FATIMG.as_mut_ptr().offset(2), 0xFF)
            BUFDIRTY = 0
            var boundary_fcb: [u8; 37] = [0; 37]
            boundary_fcb[1] = 70
            boundary_fcb[2] = 73
            boundary_fcb[3] = 76
            boundary_fcb[4] = 69
            boundary_fcb[9] = 68
            boundary_fcb[10] = 65
            boundary_fcb[11] = 84
            boundary_fcb[14] = 128
            i = 0
            const input_len = if boundary == 2 { 127 } else { 128 }
            while i < input_len {
                const value = ((boundary as u32 * 53 + i as u32 * 11 + 7) % 251) as! u8
                std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), value)
                i = i + 1
            }
            std.ptr.write(MEMORY.as_mut_ptr(), 0xCC)
            const buffered = SECTBUF[128]
            const status = fcb_write_seq_far(0, boundary_fcb.as_mut_ptr(), 0x2345, off)
            check(status == if boundary == 0 { 0 } else { 2 }, 19)
            if boundary < 2 {
                check(boundary_fcb[32] == 1 && boundary_fcb[12] == 0 && boundary_fcb[13] == 0, 20)
                check(boundary_fcb[16] == 128 && boundary_fcb[17] == 0 && boundary_fcb[25] == 2, 21)
                check(flush_dirty() == 0, 22)
                i = 0
                while i < 128 {
                    const value = ((boundary as u32 * 53 + i as u32 * 11 + 7) % 251) as! u8
                    check(DISK[i as usize] == value, 23)
                    i = i + 1
                }
                check(DISK[128] == buffered && MEMORY[0] == 0xCC, 24)
            } else {
                check(boundary_fcb[32] == 0 && boundary_fcb[12] == 0 && boundary_fcb[13] == 0, 25)
                check(boundary_fcb[16] == 0 && boundary_fcb[17] == 0 && boundary_fcb[25] == 0, 26)
                check(fat_get(FATIMG.as_mut_ptr(), 2) == 0 && BUFDIRTY == 0, 27)
                check(DISK[0] == 0xD7 && MEMORY[0] == 0xCC && MEMORY[0xFF81] != 0xCC, 28)
            }
            boundary = boundary + 1
        }
        print("PASS: sequential FCB writes preserve partial sectors, cross LBA 20/21, update size/cursor, and read back one-byte records; 128-byte DTA boundaries FF7Fh/FF80h/FF81h verified")
    }
}
EOF
sed -n -f "$script_dir/tests/drives.sed" "$kernel_source" >>"$work/harness.and"

{ transfer_disk_runs write; transfer_functions store; } >>"$work/harness.and"
extract_functions "$kernel_source" fat_get fat_set cluster_sector | sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
