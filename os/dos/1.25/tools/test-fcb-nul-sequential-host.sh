#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_NUL_SEQ_HOST_WORK:-${TMPDIR:?}/dos125/fcb-nul-sequential-host-20261230}"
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
const DEV_PRN: u8 = 0xFB
const DEV_LST: u8 = 0xFC
const DEV_NUL: u8 = 0xFD
const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut FAR_MEMORY: [u8; 65536] = [0; 65536]
static mut DISK_READS: u16 = 0
static mut DISK_WRITES: u16 = 0
static mut FAT_LOADS: u16 = 0
static mut DIR_READS: u16 = 0
static mut CONSOLE_WRITES: u16 = 0
static mut PRN_OUTBUF: [u8; 2050] = [0; 2050]
static mut PRN_OUT_LEN: u16 = 0
static mut CON_OUTBUF: [u8; 2050] = [0; 2050]
static mut CON_OUT_LEN: u16 = 0
static mut CARPOS: u8 = 0
static mut PFLAG: u8 = 0
static mut BIOS_READ_COUNT: u16 = 0
static mut BIOS_POLL_COUNT: u16 = 0
static mut CON_LINE_LEN: u16 = 0
static mut CON_LINE_POS: u16 = 0
static mut CON_CTRLZ: bool = false
static mut CONBUF: [u8; 131] = [0; 131]
static mut CON_INPUT_CALLS: u8 = 0
static mut CON_TEST_MODE: u8 = 0
static mut CON_TEST_DATA: [u8; 48] = [0; 48]
static mut CON_TEST_LENGTHS: [u8; 6] = [0; 6]
static mut AUX_RESPONSES: [u16; 32] = [0; 32]
static mut AUX_RESPONSE_COUNT: u16 = 0
static mut AUX_RESPONSE_POS: u16 = 0
static mut AUX_REQUESTS: u16 = 0
static mut AUX_LAST_AH: u8 = 0
static mut AUX_LAST_PORT: u16 = 0xFFFF
static mut AUX_OUTBUF: [u8; 2050] = [0; 2050]
static mut AUX_OUT_LEN: u16 = 0
struct Regs { ax: u16, bx: u16, cx: u16, dx: u16, si: u16, di: u16, bp: u16, sp: u16 }
@unchecked
fn bios_aux_interrupt(r: *mut Regs) -> u16 { unsafe { AUX_LAST_AH = (std.ptr.read(r).ax >> 8) as! u8; AUX_LAST_PORT = std.ptr.read(r).dx; AUX_REQUESTS = AUX_REQUESTS + 1; if AUX_LAST_AH != 2 || AUX_LAST_PORT != 0 || AUX_RESPONSE_POS >= AUX_RESPONSE_COUNT { std.process.exit(249) }; const response = AUX_RESPONSES[AUX_RESPONSE_POS as usize]; AUX_RESPONSE_POS = AUX_RESPONSE_POS + 1; std.ptr.write(r, Regs { ax: response, bx: 0, cx: 0, dx: 0, si: 0, di: 0, bp: 0, sp: 0 }); 0 }
}
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
static mut RND_DS: u16 = 0
static mut RND_DX: u16 = 0
static mut RND_FN: u8 = 0
static mut RND_STATUS: u8 = 0
static mut BLOCK27_DS: u16 = 0
static mut BLOCK27_DX: u16 = 0
static mut BLOCK27_CX: u16 = 0
static mut BLOCK27_STATUS: u8 = 0
static mut BLOCK27_ACTUAL: u16 = 0
static mut BLOCK28_DS: u16 = 0
static mut BLOCK28_DX: u16 = 0
static mut BLOCK28_CX: u16 = 0
static mut BLOCK28_STATUS: u8 = 0
static mut BLOCK28_ACTUAL: u16 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
static mut FCBDATA: [u8; 44] = [0; 44]
copy struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 16, firrec: 4, maxclus: 40, fatsiz: 1, firdir: 2, fat: 0, spt: 0, heads: 0, sectors: 40 }
fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn date16() -> u32 { 0x12345678 }
@unchecked
fn get_current_drive() -> u8 { 0 }
@unchecked
fn drive_count() -> u8 { 4 }
@unchecked
fn buffered_input(_seg: u16, _off: u16) {
    unsafe {
        CON_INPUT_CALLS = CON_INPUT_CALLS + 1
        if CON_TEST_MODE != 0 {
            if CON_INPUT_CALLS > 6 {
                print("CON test input exhausted at call {CON_INPUT_CALLS}, line length {CON_LINE_LEN}, position {CON_LINE_POS}")
                std.process.exit(250)
            }
            const index = (CON_INPUT_CALLS - 1) as usize
            const len = CON_TEST_LENGTHS[index]
            std.ptr.write(CONBUF.as_mut_ptr().offset(1), len)
            var i: u16 = 0
            while i < len as u16 {
                std.ptr.write(CONBUF.as_mut_ptr().offset((i + 2) as! isize), CON_TEST_DATA[(index * 8) + i as usize])
                i = i + 1
            }
            std.ptr.write(CONBUF.as_mut_ptr().offset((len + 2) as! isize), 13)
        } else if CON_INPUT_CALLS == 1 {
            std.ptr.write(CONBUF.as_mut_ptr().offset(1), 1)
            std.ptr.write(CONBUF.as_mut_ptr().offset(2), 0x1A)
        } else {
            std.ptr.write(CONBUF.as_mut_ptr().offset(1), 1)
            std.ptr.write(CONBUF.as_mut_ptr().offset(2), 0x53)
        }
        const len = std.ptr.read(CONBUF.as_mut_ptr().offset(1)) as u16
        var i: u16 = 0
        while i < len {
            const ch = std.ptr.read(CONBUF.as_mut_ptr().offset((i + 2) as! isize))
            if ch < 32 {
                std.ptr.write(CON_OUTBUF.as_mut_ptr().offset(CON_OUT_LEN as! isize), 94)
                CON_OUT_LEN = CON_OUT_LEN + 1
                std.ptr.write(CON_OUTBUF.as_mut_ptr().offset(CON_OUT_LEN as! isize), ch + 64)
            } else {
                std.ptr.write(CON_OUTBUF.as_mut_ptr().offset(CON_OUT_LEN as! isize), ch)
            }
            CON_OUT_LEN = CON_OUT_LEN + 1
            i = i + 1
        }
        std.ptr.write(CON_OUTBUF.as_mut_ptr().offset(CON_OUT_LEN as! isize), 13)
        CON_OUT_LEN = CON_OUT_LEN + 1
    }
}
@unchecked
fn off(_ptr: *mut u8) -> u16 { 0 }
@unchecked
fn open_ent(_drv: u8, _fcb: *mut u8, _ent: u16) -> u8 { 0 }
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, size: u16) {
    unsafe {
        var i: u16 = 0
        while i < size { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 }
    }
}
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, size: u16) {
    unsafe {
        var i: u16 = 0
        while i < size { std.ptr.write(dst.offset(i as! isize), FAR_MEMORY[(off + i) as usize]); i = i + 1 }
    }
}
@unchecked
fn flush_dirty() -> u8 { 0 }
@unchecked
fn write_fat(_drv: u8) -> u8 { unsafe { DISK_WRITES = DISK_WRITES + 1 }; 0 }
@unchecked
fn find_file_matching(_drv: u8, _name: *mut u8, _attr: u8) -> u16 { unsafe { DIR_READS = DIR_READS + 1 }; 3 }
@unchecked
fn load_fat(_drv: u8) -> u8 { unsafe { FAT_LOADS = FAT_LOADS + 1 }; 0 }
@unchecked
fn disk_read_lba(_drv: u8, _lba: u16, _count: u16, _dst: *mut u8) -> u8 { unsafe { DISK_READS = DISK_READS + 1 }; 1 }
@unchecked
fn disk_write_lba(_drv: u8, _lba: u16, _count: u16, _src: *mut u8) -> u8 { unsafe { DISK_WRITES = DISK_WRITES + 1 }; 1 }
@unchecked
fn read_dir_sector(_drv: u8, _sec: u16) -> u8 { unsafe { DIR_READS = DIR_READS + 1 }; 1 }
@unchecked
fn fat_get(_fat: *mut u8, _cluster: u16) -> u16 { 0xFFF }
@unchecked
fn cluster_sector(_dpb: *mut Dpb, _cluster: u16) -> u16 { 4 }
@unchecked
fn find_file(_drv: u8, _name: *mut u8) -> u16 { 0xFFFF }
@unchecked
@unchecked
fn fat_set(_fat: *mut u8, _cluster: u16, _value: u16) {}
@unchecked
fn bios_stat() -> u8 { unsafe { BIOS_POLL_COUNT = BIOS_POLL_COUNT + 1 }; 0 }
@unchecked
fn bios_peek() -> u8 { 0 }
@unchecked
fn bios_in() -> u8 { unsafe { BIOS_READ_COUNT = BIOS_READ_COUNT + 1 }; 0 }
@unchecked
fn bios_out(c: u8) {
    unsafe {
        CONSOLE_WRITES = CONSOLE_WRITES + 1
        std.ptr.write(CON_OUTBUF.as_mut_ptr().offset(CON_OUT_LEN as! isize), c)
        CON_OUT_LEN = CON_OUT_LEN + 1
    }
}
@unchecked
fn aux_out(c: u8) { unsafe { std.ptr.write(AUX_OUTBUF.as_mut_ptr().offset(AUX_OUT_LEN as! isize), c); AUX_OUT_LEN = AUX_OUT_LEN + 1 } }
@unchecked
fn bios_print(c: u8) {
    unsafe {
        std.ptr.write(PRN_OUTBUF.as_mut_ptr().offset(PRN_OUT_LEN as! isize), c)
        PRN_OUT_LEN = PRN_OUT_LEN + 1
    }
}
@unchecked
fn ctrlc() {}
static mut FATIMG: [u8; 64] = [0; 64]
fn fat_image(_drv: u8) -> *mut u8 { unsafe { FATIMG.as_mut_ptr() } }
static mut SECTBUF: [u8; 512] = [0; 512]
static mut FATDRV: u8 = 0
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut BUFSECNUM: u16 = 0
static mut DIRSECT: [u8; 512] = [0; 512]
fn check(value: bool, code: u16) { if !value { print("NUL sequential failure {code}"); std.process.exit(1) } }
fn check_block(value: bool, code: u16, status: u8, cx: u16) { if !value { print("NUL block failure {code} status {status} CX {cx}"); std.process.exit(1) } }

EOF
sed -n -f "$script_dir/tests/drives.sed" "$kernel_source" >>"$work/harness.and"

{ transfer_disk_runs read write; transfer_functions both; } >>"$work/harness.and"
sed -n '/^enum Device {/,/^}/p' "$kernel_source" >>"$work/harness.and"
extract_functions "$kernel_source" statchk con_out device device_id open_device aux_in read_device read_con_record write_device fcb_open fcb_open_matching fcb_close_matching fcb_close fcb_read_random_block27 fcb_write_random_block28 fcb_stage_in fcb_stage_out fcb_normalize fcb_drive rnd_work | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' -e 's/std.x86.get_ds()/0/g' -e 's/std.x86.interrupt(0x14, rp)/bios_aux_interrupt(rp)/g' >>"$work/harness.and"

cat >>"$work/harness.and" <<'EOF'
// Exercise both sides of a staging boundary with one-byte records.
fn stop_at(id: u8, stop: u16) {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        fcb[14] = 1
        fcb[24] = id
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 2050
        DMA_SEG = 0; DMA_OFF = 0x7000
        far_copy_to_seg(0, BLOCK28_DX, fcb.as_mut_ptr(), 37)
        var data: [u8; 2050] = [65; 2050]
        data[stop as usize] = 0x1A
        far_copy_to_seg(0, DMA_OFF, data.as_mut_ptr(), 2050)
        CON_OUT_LEN = 0; AUX_OUT_LEN = 0; PRN_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2050, 390, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(CON_OUT_LEN == (if id == DEV_CON { stop } else { 0 }), 391)
        check(PRN_OUT_LEN == (if id == DEV_PRN { stop } else { 0 }), 392)
        check(AUX_OUT_LEN == (if id == DEV_AUX { stop + 1 } else { 0 }), 393)
        if id == DEV_AUX { check(AUX_OUTBUF[stop as usize] == 0x1A, 394) }
    }
}

fn main() {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        fcb[0] = 0
        fcb[1] = 78; fcb[2] = 85; fcb[3] = 76; fcb[4] = 32
        fcb[5] = 32; fcb[6] = 32; fcb[7] = 32; fcb[8] = 32
        fcb[9] = 84; fcb[10] = 88; fcb[11] = 84
        fcb[12] = 0x5A
        fcb[14] = 128
        fcb[24] = 0
        fcb[25] = 0xA1; fcb[26] = 0xB2; fcb[27] = 0xC3; fcb[28] = 0xD4
        fcb[29] = 0xE5; fcb[30] = 0xF6; fcb[31] = 0x17; fcb[32] = 0x28
        fcb[33] = 0x39; fcb[34] = 0x4A; fcb[35] = 0x5B; fcb[36] = 0x6C
        check(device_id(fcb.as_mut_ptr().offset(1)) == DEV_NUL, 1)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0, 23)
        check(fcb[13] == 0 && fcb[14] == 128 && fcb[15] == 0, 2)
        check(fcb[16] == 0 && fcb[17] == 0 && fcb[18] == 0 && fcb[19] == 0, 3)
        check(fcb[20] == 0x34 && fcb[21] == 0x12 && fcb[22] == 0x78 && fcb[23] == 0x56, 4)
        check(fcb[24] == DEV_NUL && fcb[12] == 0x5A, 5)
        check(fcb[25] == 0xA1 && fcb[26] == 0xB2 && fcb[27] == 0xC3 && fcb[28] == 0xD4, 6)
        check(fcb[29] == 0xE5 && fcb[30] == 0xF6 && fcb[31] == 0x17 && fcb[32] == 0x28, 7)
        check(fcb[33] == 0x39 && fcb[34] == 0x4A && fcb[35] == 0x5B && fcb[36] == 0x6C, 8)
        var i: u16 = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6100 + i) as! isize), 0xCC); i = i + 1 }
        var attempt: u8 = 0
        while attempt < 3 {
            check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0x1234, 0x6100) == 1, 9)
            check(fcb[24] == DEV_NUL, 10)
            check(fcb[12] == 0x5A && fcb[32] == 0x28, 11)
            check(fcb[25] == 0xA1 && fcb[26] == 0xB2 && fcb[27] == 0xC3 && fcb[28] == 0xD4, 12)
            check(fcb[29] == 0xE5 && fcb[30] == 0xF6 && fcb[31] == 0x17, 13)
            check(fcb[33] == 0x39 && fcb[34] == 0x4A && fcb[35] == 0x5B && fcb[36] == 0x6C, 14)
            i = 0
            while i < 128 { check(FAR_MEMORY[(0x6100 + i) as usize] == 0xCC, 15); i = i + 1 }
            attempt = attempt + 1
        }
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6100 + i) as! isize), (i ^ 0xA5) as! u8); i = i + 1 }
        check(fcb_write_seq_far(0, fcb.as_mut_ptr(), 0x1234, 0x6100) == 0, 25)
        check(fcb[24] == DEV_NUL && fcb[12] == 0x5A && fcb[13] == 0 && fcb[32] == 0x29, 26)
        check(fcb_write_seq_far(0, fcb.as_mut_ptr(), 0x1234, 0x6100) == 0, 27)
        check(fcb[24] == DEV_NUL && fcb[12] == 0x5A && fcb[13] == 0 && fcb[32] == 0x2A, 28)
        check(FAR_MEMORY[0x60FF] == 0 && FAR_MEMORY[0x6180] == 0, 29)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0x1234, 0x6100) == 1, 30)
        check(fcb[24] == DEV_NUL && fcb[12] == 0x5A && fcb[13] == 0 && fcb[32] == 0x2A, 31)
        i = 0
        while i < 128 { check(FAR_MEMORY[(0x6100 + i) as usize] == ((i ^ 0xA5) as! u8), 32); i = i + 1 }
        check(FAR_MEMORY[0x60FF] == 0 && FAR_MEMORY[0x6180] == 0, 33)
        // Run the actual INT 21h AH=21h/22h workhorse on this same NUL FCB.
        // Device reads report EOF and writes succeed without disk or console I/O.
        i = 0
        while i < 130 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6200 + i) as! isize), 0xCC); i = i + 1 }
        var rr: u16 = 127
        while rr < 129 {
            fcb[33] = rr as! u8; fcb[34] = (rr >> 8) as! u8; fcb[35] = 0
            fcb[12] = 0xEE; fcb[13] = 0xDD; fcb[32] = 0xAA
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            RND_DS = 0; RND_DX = 0x6000; DMA_SEG = 0; DMA_OFF = 0x6201
            RND_FN = 0x21
            var repeat: u8 = 0
            while repeat < 2 {
                rnd_work()
                check(RND_STATUS == 1, 34)
                far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
                check(fcb[24] == DEV_NUL && fcb[33] == rr as! u8 && fcb[34] == 0 && fcb[35] == 0, 35)
                check(fcb[32] == (rr % 128) as! u8 && fcb[12] == (rr / 128) as! u8 && fcb[13] == 0, 36)
                check(FAR_MEMORY[0x6200] == 0xCC && FAR_MEMORY[0x6281] == 0xCC, 37)
                i = 0
                while i < 128 { check(FAR_MEMORY[(0x6201 + i) as usize] == 0xCC, 43); i = i + 1 }
                repeat = repeat + 1
            }
            RND_FN = 0x22
            rnd_work()
            check(RND_STATUS == 0, 38)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check(fcb[24] == DEV_NUL && fcb[33] == rr as! u8 && fcb[34] == 0 && fcb[35] == 0, 39)
            check(fcb[32] == (rr % 128) as! u8 && fcb[12] == (rr / 128) as! u8 && fcb[13] == 0, 40)
            check(FAR_MEMORY[0x6200] == 0xCC && FAR_MEMORY[0x6281] == 0xCC, 41)
            i = 0
            while i < 128 { check(FAR_MEMORY[(0x6201 + i) as usize] == 0xCC, 44); i = i + 1 }
            rr = rr + 1
        }
        // Run the actual INT 21h AH=27h/28h workhorses on this same opened NUL FCB.
        // BLKRD/BLKWRT operate at the normal DMA position and keep device I/O off disk.
        i = 0
        while i < 256 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6200 + i) as! isize), 0xCC); i = i + 1 }
        fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
        DMA_SEG = 0; DMA_OFF = 0x6200
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 45, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 127 && fcb[34] == 0 && fcb[35] == 0, 46, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 127 && fcb[12] == 0 && fcb[13] == 0, 47, BLOCK27_STATUS, BLOCK27_ACTUAL)
        i = 0
        while i < 256 { check_block(FAR_MEMORY[(0x6200 + i) as usize] == 0xCC, 48, BLOCK27_STATUS, BLOCK27_ACTUAL); i = i + 1 }
        fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 2
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2, 49, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0, 50, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 51, BLOCK28_STATUS, BLOCK28_ACTUAL)
        i = 0
        while i < 256 { check_block(FAR_MEMORY[(0x6200 + i) as usize] == 0xCC, 52, BLOCK28_STATUS, BLOCK28_ACTUAL); i = i + 1 }
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 53, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0, 54, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 55, BLOCK27_STATUS, BLOCK27_ACTUAL)
        i = 0
        while i < 256 { check_block(FAR_MEMORY[(0x6200 + i) as usize] == 0xCC, 56, BLOCK27_STATUS, BLOCK27_ACTUAL); i = i + 1 }
        // A partial block write at FF80h accepts one of two records. Retry
        // through the returned FCB, not the original RR, with safe DMA.
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0xFF80 + i) as! isize), 0xCC); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFF7F as! isize), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 2
        DMA_SEG = 0; DMA_OFF = 0xFF80
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1, 103, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 128 && fcb[34] == 0 && fcb[35] == 0, 104, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 105, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(FAR_MEMORY[0xFF7F] == 0xA5 && FAR_MEMORY[0] == 0x5A, 86, BLOCK28_STATUS, BLOCK28_ACTUAL)
        i = 0
        while i < 128 { check_block(FAR_MEMORY[(0xFF80 + i) as usize] == 0xCC, 100, BLOCK28_STATUS, BLOCK28_ACTUAL); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x62FF as! isize), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6380 as! isize), 0x5A)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6300 + i) as! isize), (i ^ 0x5A) as! u8); i = i + 1 }
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 1
        DMA_SEG = 0; DMA_OFF = 0x6300
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1, 87, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0, 88, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 89, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(fcb[14] == 128 && fcb[15] == 0 && fcb[16] == 0 && fcb[17] == 0 && fcb[18] == 0 && fcb[19] == 0, 90, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(fcb[20] == 0x34 && fcb[21] == 0x12 && fcb[22] == 0x78 && fcb[23] == 0x56 && fcb[25] == 0xA1 && fcb[26] == 0xB2 && fcb[27] == 0xC3 && fcb[28] == 0xD4, 91, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(FAR_MEMORY[0x62FF] == 0xA5 && FAR_MEMORY[0x6380] == 0x5A, 92, BLOCK28_STATUS, BLOCK28_ACTUAL)
        i = 0
        // Scratch-only caller regression: resetting RR to the original value
        // before retry leaves the cursor at 128 instead of the correct 129.
        fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 1
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1, 101, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[33] == 128 && fcb[32] == 0 && fcb[12] == 1, 102, BLOCK28_STATUS, BLOCK28_ACTUAL)
        fcb[33] = 129; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        while i < 128 { check_block(FAR_MEMORY[(0x6300 + i) as usize] == ((i ^ 0x5A) as! u8), 93, BLOCK28_STATUS, BLOCK28_ACTUAL); i = i + 1 }
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1
        DMA_SEG = 0; DMA_OFF = 0x6400
        i = 0
        while i < 130 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6400 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 94, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_NUL && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0, 95, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 96, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x63FF] == 0 && FAR_MEMORY[0x6482] == 0, 97, BLOCK27_STATUS, BLOCK27_ACTUAL)
        i = 0
        while i < 130 { check_block(FAR_MEMORY[(0x6400 + i) as usize] == 0xCC, 98, BLOCK27_STATUS, BLOCK27_ACTUAL); i = i + 1 }
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 99)
        // SETUP/PARTSEG must count whole 128-byte records at each DMA boundary.
        // FEFFh fits both with one spare byte; FF00h is exact-end; FF80h fits one; FF81h fits none.
        var boundary_index: u8 = 0
        while boundary_index < 4 {
            const offsets: [u16; 4] = [0xFEFF, 0xFF00, 0xFF80, 0xFF81]
            const dma = offsets[boundary_index as usize]
            i = 0
            while i < 256 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((((dma as u32 + i as u32) as! u16) as usize) as! isize), 0xCC); i = i + 1 }
            const before_dma = (((dma as u32 - 1) as! u16) as usize)
            const after_dma = (((dma as u32 + 256) as! u16) as usize)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(before_dma as! isize), 0xA5)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(after_dma as! isize), 0x5A)
            fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
            DMA_SEG = 0; DMA_OFF = dma
            fcb_read_random_block27()
            const read_status: u8 = if dma == 0xFF81 { 2 } else { 1 }
            check_block(BLOCK27_STATUS == read_status && BLOCK27_ACTUAL == 0, 57, BLOCK27_STATUS, BLOCK27_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            // NOROOM returns record zero when nothing fits.
            const read_rr: u8 = if dma == 0xFF81 { 0 } else { 127 }
            check_block(fcb[24] == DEV_NUL && fcb[33] == read_rr && fcb[34] == 0 && fcb[35] == 0, 58, BLOCK27_STATUS, BLOCK27_ACTUAL)
            check_block(fcb[32] == read_rr && fcb[12] == 0 && fcb[13] == 0, 59, BLOCK27_STATUS, BLOCK27_ACTUAL)
            i = 0
            while i < 256 { check_block(FAR_MEMORY[(((dma as u32 + i as u32) as! u16) as usize)] == 0xCC, 60, BLOCK27_STATUS, BLOCK27_ACTUAL); i = i + 1 }
            check_block(FAR_MEMORY[before_dma] == 0xA5 && FAR_MEMORY[after_dma] == 0x5A, 65, BLOCK27_STATUS, BLOCK27_ACTUAL)
            fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 2
            fcb_write_random_block28()
            const write_status: u8 = if dma == 0xFEFF { 0 } else { 2 }
            const write_actual: u16 = if dma == 0xFF81 { 0 } else if dma == 0xFF80 { 1 } else { 2 }
            check_block(BLOCK28_STATUS == write_status && BLOCK28_ACTUAL == write_actual, 61, BLOCK28_STATUS, BLOCK28_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            const next_rr: u16 = if write_actual == 0 { 0 } else { 127 + write_actual }
            check_block(fcb[24] == DEV_NUL && fcb[33] == next_rr as! u8 && fcb[34] == 0 && fcb[35] == 0, 62, BLOCK28_STATUS, BLOCK28_ACTUAL)
            check_block(fcb[32] == (next_rr % 128) as! u8 && fcb[12] == (next_rr / 128) as! u8 && fcb[13] == 0, 63, BLOCK28_STATUS, BLOCK28_ACTUAL)
            i = 0
            while i < 256 { check_block(FAR_MEMORY[(((dma as u32 + i as u32) as! u16) as usize)] == 0xCC, 64, BLOCK28_STATUS, BLOCK28_ACTUAL); i = i + 1 }
            check_block(FAR_MEMORY[before_dma] == 0xA5 && FAR_MEMORY[after_dma] == 0x5A, 66, BLOCK28_STATUS, BLOCK28_ACTUAL)
            boundary_index = boundary_index + 1
        }
        // LOAD routes every request through SETUP before READDEV. A zero
        // request bypasses segment trimming; a positive request at FF81h
        // trims to zero and retains DSKERR=2. Keep RR nonzero and NR/extent
        // stale to check FINBLK's cursor derivation in both paths.
        var read_dma_case: u8 = 0
        while read_dma_case < 2 {
            const read_dma: u16 = if read_dma_case == 0 { 0x6200 } else { 0xFF81 }
            var read_request_case: u8 = 0
            while read_request_case < 2 {
                fcb[33] = 129; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
                fcb[12] = 0x55; fcb[13] = 0x66; fcb[32] = 0x77
                fcb[16] = 0x34; fcb[17] = 0x12; fcb[18] = 0x78; fcb[19] = 0x56
                fcb[20] = 0x78; fcb[21] = 0x56; fcb[22] = 0x34; fcb[23] = 0x12
                fcb[25] = 0; fcb[26] = 0
                var read_i: u16 = 0
                while read_i < 130 {
                    std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((((read_dma as u32 + read_i as u32) as! u16) as usize) as! isize), 0xCC)
                    read_i = read_i + 1
                }
                std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((((read_dma as u32 - 1) as! u16) as usize) as! isize), 0xA5)
                std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((((read_dma as u32 + 130) as! u16) as usize) as! isize), 0x5A)
                far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
                BLOCK27_DS = 0; BLOCK27_DX = 0x6000
                BLOCK27_CX = if read_request_case == 0 { 0 } else { 2 }
                DMA_SEG = 0; DMA_OFF = read_dma
                fcb_read_random_block27()
                const expected_status: u8 = if read_request_case == 0 { 0 } else if read_dma_case == 0 { 1 } else { 2 }
                check_block(BLOCK27_STATUS == expected_status && BLOCK27_ACTUAL == 0, 75, BLOCK27_STATUS, BLOCK27_ACTUAL)
                far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
                const no_room = read_request_case == 1 && read_dma_case == 1
                const expected_rr: u8 = if no_room { 0 } else { 129 }
                const expected_cursor: u8 = if no_room { 0 } else { 1 }
                check_block(fcb[24] == DEV_NUL && fcb[33] == expected_rr && fcb[34] == 0 && fcb[35] == 0, 76, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check_block(fcb[32] == expected_cursor && fcb[12] == expected_cursor && fcb[13] == 0, 77, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check_block(fcb[16] == 0x34 && fcb[17] == 0x12 && fcb[18] == 0x78 && fcb[19] == 0x56, 78, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check_block(fcb[20] == 0x78 && fcb[21] == 0x56 && fcb[22] == 0x34 && fcb[23] == 0x12, 79, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check_block(fcb[25] == 0 && fcb[26] == 0, 80, BLOCK27_STATUS, BLOCK27_ACTUAL)
                read_i = 0
                while read_i < 130 {
                    check_block(FAR_MEMORY[(((read_dma as u32 + read_i as u32) as! u16) as usize)] == 0xCC, 81, BLOCK27_STATUS, BLOCK27_ACTUAL)
                    read_i = read_i + 1
                }
                check_block(FAR_MEMORY[(((read_dma as u32 - 1) as! u16) as usize)] == 0xA5 && FAR_MEMORY[(((read_dma as u32 + 130) as! u16) as usize)] == 0x5A, 82, BLOCK27_STATUS, BLOCK27_ACTUAL)
                read_request_case = read_request_case + 1
            }
            read_dma_case = read_dma_case + 1
        }
        // Explicit CX=0 is STORE's WRTEOF form, but SETUP routes device
        // FCBs to WRTDEV before STORE's disk-file WRTEOF branch. Compare
        // ordinary DMA and FF81h against the nonzero request trimmed to 0.
        var dma_case: u8 = 0
        while dma_case < 2 {
            fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
            fcb[12] = 0; fcb[13] = 0; fcb[32] = 127
            fcb[16] = 0x34; fcb[17] = 0x12; fcb[18] = 0x78; fcb[19] = 0x56
            fcb[20] = 0x78; fcb[21] = 0x56; fcb[22] = 0x34; fcb[23] = 0x12
            fcb[25] = 0; fcb[26] = 0
            var dma_index: u16 = 0
            DMA_SEG = 0; DMA_OFF = if dma_case == 0 { 0x6200 } else { 0xFF81 }
            while dma_index < 256 {
                std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((((DMA_OFF as u32 + dma_index as u32) as! u16) as usize) as! isize), 0xCC)
                dma_index = dma_index + 1
            }
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK28_DS = 0; BLOCK28_DX = 0x6000; BLOCK28_CX = 0
            fcb_write_random_block28()
            check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 67, BLOCK28_STATUS, BLOCK28_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check_block(fcb[24] == DEV_NUL && fcb[12] == 0 && fcb[13] == 0 && fcb[32] == 127, 68, BLOCK28_STATUS, BLOCK28_ACTUAL)
            check_block(fcb[33] == 127 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 69, BLOCK28_STATUS, BLOCK28_ACTUAL)
            check_block(fcb[16] == 0x34 && fcb[17] == 0x12 && fcb[18] == 0x78 && fcb[19] == 0x56, 70, BLOCK28_STATUS, BLOCK28_ACTUAL)
            check_block(fcb[20] == 0x34 && fcb[21] == 0x12 && fcb[22] == 0x78 && fcb[23] == 0x56, 71, BLOCK28_STATUS, BLOCK28_ACTUAL)
            check_block(fcb[25] == 0 && fcb[26] == 0 && fcb[14] == 128 && fcb[15] == 0, 72, BLOCK28_STATUS, BLOCK28_ACTUAL)
            dma_index = 0
            while dma_index < 256 {
                check_block(FAR_MEMORY[(((DMA_OFF as u32 + dma_index as u32) as! u16) as usize)] == 0xCC, 73, BLOCK28_STATUS, BLOCK28_ACTUAL)
                dma_index = dma_index + 1
            }
            dma_case = dma_case + 1
        }
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 74)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 42)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 18)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 19)
        var near: [u8; 11] = [78,85,76,49,32,32,32,32,84,88,84]
        check(device_id(near.as_mut_ptr()) == 0, 20)
        var ordinary: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { ordinary[(i + 1) as usize] = near[i as usize]; i = i + 1 }
        const before = DIR_READS
        const fat_before = FAT_LOADS
        check(fcb_open(0, ordinary.as_mut_ptr()) == 0, 21)
        check(ordinary[24] == 0, 24)
        check(DIR_READS == before + 1 && FAT_LOADS == fat_before + 1 && DISK_READS == 0, 22)

        // OPENDEV/LOAD comparison: a leading CON Ctrl-Z is one final byte,
        // then latches EOF on that FCB. NUL reports EOF without consuming input.
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        fcb[1] = 67; fcb[2] = 79; fcb[3] = 78; fcb[4] = 32
        fcb[5] = 32; fcb[6] = 32; fcb[7] = 32; fcb[8] = 32
        fcb[9] = 84; fcb[10] = 88; fcb[11] = 84
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false; CON_INPUT_CALLS = 0; CON_OUT_LEN = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 106)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 3, 107)
        check(CON_INPUT_CALLS == 1 && fcb[24] == 0xBF && fcb[32] == 1, 108)
        check(FAR_MEMORY[0x6500] == 0x1A && FAR_MEMORY[0x6501] == 0 && FAR_MEMORY[0x657F] == 0, 109)
        check(CON_OUT_LEN == 4 && CON_OUTBUF[0] == 94 && CON_OUTBUF[1] == 90 && CON_OUTBUF[2] == 13 && CON_OUTBUF[3] == 10, 203)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 1, 110)
        check(CON_INPUT_CALLS == 1 && fcb[24] == 0xBF && fcb[32] == 1, 111)
        check(CON_OUT_LEN == 4, 204)
        i = 0
        while i < 128 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 112); i = i + 1 }
        CON_TEST_MODE = 1; CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 0x1A)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 1)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 113)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 3, 114)
        check(CON_INPUT_CALLS == 1 && fcb[24] == 0xBF && fcb[32] == 1, 115)
        check(FAR_MEMORY[0x6500] == 0x1A && FAR_MEMORY[0x6501] == 0 && FAR_MEMORY[0x657F] == 0, 116)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == fat_before + 1 && DIR_READS == before + 1 && CONSOLE_WRITES == 2, 117)

        // Random writes to a CON FCB retain console routing after Ctrl-Z
        // marks DEVID's EOF bit. The single-record bridge must preserve RR
        // and derive NR/extent for records 127 and 128.
        var con_rr: u16 = 127
        while con_rr < 129 {
            fcb[33] = con_rr as! u8; fcb[34] = (con_rr >> 8) as! u8; fcb[35] = 0; fcb[36] = 0
            i = 0
            while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6600 + i) as! isize), 0xCC); i = i + 1 }
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6600), 0x41)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6601), 0x09)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6602), 0x42)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6603), 0x1A)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6604), 0x59)
            far_copy_to_seg(0, 0x6800, fcb.as_mut_ptr(), 37)
            RND_DS = 0; RND_DX = 0x6800; DMA_SEG = 0; DMA_OFF = 0x6600; RND_FN = 0x22
            CON_OUT_LEN = 0; CARPOS = 0; const input_before_write = CON_INPUT_CALLS
            rnd_work()
            check(RND_STATUS == 0, 353)
            far_copy_from_seg(0, 0x6800, fcb.as_mut_ptr(), 37)
            check(fcb[24] == 0xBF && fcb[33] == con_rr as! u8 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 354)
            check(fcb[32] == (con_rr % 128) as! u8 && fcb[12] == (con_rr / 128) as! u8 && fcb[13] == 0, 355)
            check(CON_OUT_LEN == 9 && CON_OUTBUF[0] == 0x41 && CON_OUTBUF[1] == 0x20 && CON_OUTBUF[2] == 0x20 && CON_OUTBUF[3] == 0x20 && CON_OUTBUF[4] == 0x20 && CON_OUTBUF[5] == 0x20 && CON_OUTBUF[6] == 0x20 && CON_OUTBUF[7] == 0x20 && CON_OUTBUF[8] == 0x42, 356)
            check(CON_INPUT_CALLS == input_before_write && DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == fat_before + 1 && DIR_READS == before + 1, 357)
            check(FAR_MEMORY[0x65FF] == 0 && FAR_MEMORY[0x6680] == 0, 358)
            con_rr = con_rr + 1
        }
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6800, fcb.as_mut_ptr(), 37)
        RND_DS = 0; RND_DX = 0x6800; DMA_SEG = 0; DMA_OFF = 0x6500; RND_FN = 0x21
        rnd_work()
        check(RND_STATUS == 1, 359)
        far_copy_from_seg(0, 0x6800, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 1, 360)
        check(fcb[24] == 0xBF && fcb[33] == 128 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 361)
        i = 0
        while i < 128 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 362); i = i + 1 }
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 363)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 364)

        // CR and LF can be returned by separate FCB records. BUFIN has
        // already echoed CR; READCON must wait to output LF until consumed.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_OUT_LEN = 0; CONSOLE_WRITES = 0
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 67)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 3)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0; fcb[14] = 4; fcb[15] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 206)
        fcb[14] = 4; fcb[15] = 0
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 207)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 67 && FAR_MEMORY[0x6503] == 13, 208)
        check(CON_OUT_LEN == 4 && CON_OUTBUF[0] == 65 && CON_OUTBUF[1] == 66 && CON_OUTBUF[2] == 67 && CON_OUTBUF[3] == 13 && CONSOLE_WRITES == 0, 209)
        fcb[14] = 1; fcb[15] = 0
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6504) == 0, 210)
        check(FAR_MEMORY[0x6504] == 10 && CON_OUT_LEN == 5 && CON_OUTBUF[4] == 10 && CONSOLE_WRITES == 1, 211)

        // READCON checks Ctrl-Z only in the first input position. Embedded
        // Ctrl-Z bytes remain in the record; a leading Ctrl-Z is one EOF record.
        CON_TEST_MODE = 1
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 0x1A); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 66)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 3)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 78); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 69); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(10), 88); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(11), 84)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 4)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 0x1A)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 1)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(24), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(25), 70); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(26), 84); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(27), 69); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(28), 82)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(3), 5)
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false; CON_OUT_LEN = 0; CONSOLE_WRITES = 0
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 118)
        fcb[14] = 5; fcb[15] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5); std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6581), 0x5A)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 119)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 0x1A && FAR_MEMORY[0x6502] == 66 && FAR_MEMORY[0x6503] == 13 && FAR_MEMORY[0x6504] == 10, 120)
        check(CON_OUT_LEN == 6 && CON_OUTBUF[0] == 65 && CON_OUTBUF[1] == 94 && CON_OUTBUF[2] == 90 && CON_OUTBUF[3] == 66 && CON_OUTBUF[4] == 13 && CON_OUTBUF[5] == 10, 205)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6581] == 0x5A && fcb[24] == DEV_CON && fcb[32] == 1, 122)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 123)
        check(FAR_MEMORY[0x6500] == 78 && FAR_MEMORY[0x6501] == 69 && FAR_MEMORY[0x6502] == 88 && FAR_MEMORY[0x6503] == 84 && FAR_MEMORY[0x6504] == 13, 124)
        check(fcb[24] == DEV_CON && fcb[32] == 2 && CON_INPUT_CALLS == 2, 126)
        check(CON_OUT_LEN == 11 && CON_OUTBUF[6] == 78 && CON_OUTBUF[7] == 69 && CON_OUTBUF[8] == 88 && CON_OUTBUF[9] == 84 && CON_OUTBUF[10] == 13, 212)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 3, 127)
        check(FAR_MEMORY[0x6500] == 10 && FAR_MEMORY[0x6501] == 0x1A && FAR_MEMORY[0x6502] == 0 && fcb[24] == 0xBF && fcb[32] == 3 && CON_INPUT_CALLS == 3, 128)
        check(CON_OUT_LEN == 16 && CON_OUTBUF[11] == 10 && CON_OUTBUF[12] == 94 && CON_OUTBUF[13] == 90 && CON_OUTBUF[14] == 13 && CON_OUTBUF[15] == 10, 213)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 1, 129)
        check(fcb[32] == 3 && CON_INPUT_CALLS == 3, 130)
        check(CON_OUT_LEN == 16, 214)
        i = 0
        while i < 128 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 131); i = i + 1 }
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 132)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 133)
        fcb[14] = 7; fcb[15] = 0
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 134)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 70 && FAR_MEMORY[0x6502] == 84 && FAR_MEMORY[0x6503] == 69 && FAR_MEMORY[0x6504] == 82 && FAR_MEMORY[0x6505] == 13 && FAR_MEMORY[0x6506] == 10, 135)
        check(fcb[24] == DEV_CON && fcb[32] == 1 && CON_INPUT_CALLS == 4, 136)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6581] == 0x5A, 137)
        // A short record boundary inside one buffered line must not treat
        // Ctrl-Z at the start of the second record as EOF. The next fresh
        // line starts with Ctrl-Z and does latch EOF for this open FCB.
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 67)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(3), 68)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(4), 0x1A)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(5), 69)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(6), 70)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 7)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 0x1A)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 1)
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 138)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 139)
        fcb[14] = 4; fcb[15] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6504), 0x5A)
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 140)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 67 && FAR_MEMORY[0x6503] == 68, 141)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 142)
        check(fcb[24] == DEV_CON && fcb[32] == 1 && CON_INPUT_CALLS == 1, 143)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 144)
        check(FAR_MEMORY[0x6500] == 0x1A && FAR_MEMORY[0x6501] == 69 && FAR_MEMORY[0x6502] == 70 && FAR_MEMORY[0x6503] == 13, 145)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 146)
        check(fcb[24] == DEV_CON && fcb[32] == 2 && CON_INPUT_CALLS == 1, 147)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 3, 148)
        check(FAR_MEMORY[0x6500] == 10 && FAR_MEMORY[0x6501] == 0x1A && FAR_MEMORY[0x6502] == 0 && FAR_MEMORY[0x6503] == 0, 149)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 150)
        check(fcb[24] == 0xBF && fcb[32] == 3 && CON_INPUT_CALLS == 2, 151)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 1, 152)
        i = 0
        while i < 4 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 153); i = i + 1 }
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 154)
        check(fcb[24] == 0xBF && fcb[32] == 3 && CON_INPUT_CALLS == 2, 155)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 1, 157)
        i = 0
        while i < 4 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 158); i = i + 1 }
        check(fcb[24] == 0xBF && fcb[32] == 3 && CON_INPUT_CALLS == 2, 159)
        // Empty input is CR LF, not EOF. Then verify an exact-fit CRLF,
        // a CR/LF split across records, and a fresh buffered line afterward.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 0)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 65)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 66)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 2)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 65)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(17), 66)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(18), 67)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 3)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(24), 81)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(3), 1)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 160)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 161)
        fcb[14] = 4; fcb[15] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6504), 0x5A)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 162)
        check(FAR_MEMORY[0x6500] == 13 && FAR_MEMORY[0x6501] == 10 && FAR_MEMORY[0x6502] == 65 && FAR_MEMORY[0x6503] == 66, 163)
        check(fcb[24] == DEV_CON && fcb[32] == 1 && CON_INPUT_CALLS == 2, 164)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 165)
        check(FAR_MEMORY[0x6500] == 13 && FAR_MEMORY[0x6501] == 10 && FAR_MEMORY[0x6502] == 65 && FAR_MEMORY[0x6503] == 66, 166)
        check(fcb[24] == DEV_CON && fcb[32] == 2 && CON_INPUT_CALLS == 3, 167)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 168)
        check(FAR_MEMORY[0x6500] == 67 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10 && FAR_MEMORY[0x6503] == 81, 169)
        check(fcb[24] == DEV_CON && fcb[32] == 3 && CON_INPUT_CALLS == 4, 170)
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 177)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == fat_before + 1 && DIR_READS == before + 1, 178)
        // Segment trimming must not fetch a CON line that cannot fit, and
        // a partial block must resume from its returned RR with safe DMA.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 2)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 67); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 68)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 2)
        fcb[14] = 4; fcb[15] = 0; fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 127
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6500), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6504), 0x5A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFB), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFC), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFD), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFE), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFF), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2; DMA_SEG = 0; DMA_OFF = 0xFFFD
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 0, 210, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 0, 402)
        check_block(fcb[24] == DEV_CON && fcb[33] == 0 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 211, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 0 && fcb[12] == 0 && fcb[13] == 0, 212, BLOCK27_STATUS, BLOCK27_ACTUAL)
        fcb[33] = 127
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 0xCC && FAR_MEMORY[0xFFFD] == 0xCC && FAR_MEMORY[0xFFFE] == 0xCC && FAR_MEMORY[0] == 0x5A, 213, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6500] == 0xCC && FAR_MEMORY[0x6504] == 0x5A, 224, BLOCK27_STATUS, BLOCK27_ACTUAL)
        // Exactly one four-byte record fits at FFFCh. The first line is
        // consumed; retry with the returned FCB and safe DMA consumes the
        // second line without resetting the input adapter or CON cursor.
        BLOCK27_CX = 2; DMA_OFF = 0xFFFC
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 214, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 1, 407)
        check_block(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6500] == 0xCC && FAR_MEMORY[0x6504] == 0x5A, 225, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[24] == DEV_CON && fcb[33] == 128 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 215, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 216, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 65 && FAR_MEMORY[0xFFFD] == 66 && FAR_MEMORY[0xFFFE] == 13 && FAR_MEMORY[0xFFFF] == 10 && FAR_MEMORY[0] == 0x5A, 217, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 218, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 2, 412)
        check_block(fcb[24] == DEV_CON && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 219, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 220, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x6500] == 67 && FAR_MEMORY[0x6501] == 68 && FAR_MEMORY[0x6502] == 13 && FAR_MEMORY[0x6503] == 10, 221, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0x5A, 223, BLOCK27_STATUS, BLOCK27_ACTUAL)
        // A no-fit request must preserve earlier DMA bytes and buffered CON input.
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 413)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 67); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(3), 68)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(4), 69); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(5), 70)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 6)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 81)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 82)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(10), 83)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(11), 84)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 4)
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 414)
        fcb[14] = 4; fcb[15] = 0; fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 127
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFB), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFC), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFD), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFE), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFF), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6504), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2; DMA_SEG = 0; DMA_OFF = 0xFFFC
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 415, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 1, 416)
        check_block(fcb[24] == DEV_CON && fcb[33] == 128 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 417, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 418, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 65 && FAR_MEMORY[0xFFFD] == 66 && FAR_MEMORY[0xFFFE] == 67 && FAR_MEMORY[0xFFFF] == 68 && FAR_MEMORY[0] == 0x5A, 419, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_CX = 2; DMA_OFF = 0xFFFD
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 0, 420, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 1, 421)
        check_block(fcb[24] == DEV_CON && fcb[33] == 0 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 0 && fcb[12] == 0 && fcb[13] == 0, 422, BLOCK27_STATUS, BLOCK27_ACTUAL)
        fcb[33] = 128
        check_block(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 65 && FAR_MEMORY[0xFFFD] == 66 && FAR_MEMORY[0xFFFE] == 67 && FAR_MEMORY[0xFFFF] == 68 && FAR_MEMORY[0] == 0x5A, 423, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_CX = 1; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 425, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_CON && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 427, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x6500] == 69 && FAR_MEMORY[0x6501] == 70 && FAR_MEMORY[0x6502] == 13 && FAR_MEMORY[0x6503] == 10, 428, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(CON_INPUT_CALLS == 1, 426)
        check_block(FAR_MEMORY[0xFFFB] == 0xA5, 429, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x6504] == 0xCC, 439, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0] == 0x5A, 440, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_CX = 1
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 430, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check_block(fcb[24] == DEV_CON && fcb[33] == 130 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 2 && fcb[12] == 1 && fcb[13] == 0, 432, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x6500] == 81 && FAR_MEMORY[0x6501] == 82 && FAR_MEMORY[0x6502] == 83 && FAR_MEMORY[0x6503] == 84, 433, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(CON_INPUT_CALLS == 2, 431)
        check_block(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0] == 0x5A, 434, BLOCK27_STATUS, BLOCK27_ACTUAL)
        // AH=27h continues when a CON line ends exactly at a record boundary.
        // A later partial line ends the block and leaves the following line buffered.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 2)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 67); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 68)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 2)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 81)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 1)
        fcb[14] = 4; fcb[15] = 0; fcb[33] = 0; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
        i = 0
        while i < 12 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6508), 0x5A)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 179, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 2, 180)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 13 && FAR_MEMORY[0x6503] == 10, 196)
        check(FAR_MEMORY[0x6504] == 67 && FAR_MEMORY[0x6505] == 68 && FAR_MEMORY[0x6506] == 13 && FAR_MEMORY[0x6507] == 10, 181)
        check_block(FAR_MEMORY[0x64FF] == 0xA5, 199, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(FAR_MEMORY[0x6508] == 0x5A, 200, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[33] == 2, 197, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check_block(fcb[32] == 2, 198, BLOCK27_STATUS, BLOCK27_ACTUAL)
        // A partial record stops the requested block before reading line two.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 1)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 81)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 1)
        fcb[33] = 0; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        i = 0
        while i < 12 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5); std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6508), 0x5A)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 183, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 2 && FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10 && FAR_MEMORY[0x6503] == 81, 184)
        i = 4
        while i < 8 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 185); i = i + 1 }
        i = 9
        while i < 12 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 201); i = i + 1 }
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6508] == 0x5A && fcb[33] == 1 && fcb[32] == 1, 186)
        // An empty line is the same partial-record boundary, not EOF.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 0)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 81)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 1)
        fcb[33] = 0; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        i = 0
        while i < 12 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 187, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 2 && FAR_MEMORY[0x6500] == 13 && FAR_MEMORY[0x6501] == 10 && FAR_MEMORY[0x6502] == 81 && FAR_MEMORY[0x6503] == 13, 188)
        check(FAR_MEMORY[0x6504] == 0xCC && fcb[33] == 1 && fcb[32] == 1, 189)
        // A line longer than the block preserves its LF for the next call.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 67); std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(3), 68)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(4), 69)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 5)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 81)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 1)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 82)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 1)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(24), 83)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(3), 1)
        fcb[33] = 0; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 190, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(CON_INPUT_CALLS == 2 && FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 67 && FAR_MEMORY[0x6503] == 68, 191)
        check(FAR_MEMORY[0x6504] == 69 && FAR_MEMORY[0x6505] == 13 && FAR_MEMORY[0x6506] == 10 && FAR_MEMORY[0x6507] == 81, 192)
        check(fcb[33] == 2 && fcb[32] == 2, 195)
        // The next AH=27h call finishes line two and begins line three.
        fcb[33] = 2; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 193, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(CON_INPUT_CALLS == 3 && FAR_MEMORY[0x6500] == 13 && FAR_MEMORY[0x6501] == 10 && FAR_MEMORY[0x6502] == 82 && FAR_MEMORY[0x6503] == 13, 194)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(fcb[33] == 3 && fcb[32] == 3, 202)
        // A complete CON record is followed by a line whose first byte is
        // Ctrl-Z. AH=27h must count the first record, return the padded EOF
        // record, latch the device, and leave the next line for CLOSE/OPEN.
        CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 2)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 0x1A)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 88)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(10), 89)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 3)
        std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 80)
        std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 1)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 250)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 251)
        fcb[14] = 4; fcb[15] = 0; fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
        fcb[12] = 0x55; fcb[13] = 0x66; fcb[32] = 0x77
        i = 0
        while i < 260 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6604), 0x5A)
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2; DMA_SEG = 0; DMA_OFF = 0x6500
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 2, 252, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 13 && FAR_MEMORY[0x6503] == 10, 253)
        check(FAR_MEMORY[0x6504] == 0x1A && FAR_MEMORY[0x6505] == 0 && FAR_MEMORY[0x6506] == 0 && FAR_MEMORY[0x6507] == 0, 254)
        i = 8
        while i < 16 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 265); i = i + 1 }
        check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6604] == 0x5A, 255)
        check(fcb[24] == 0xBF && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0 && CON_INPUT_CALLS == 2, 256)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
        BLOCK27_CX = 1
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 255, BLOCK27_STATUS, BLOCK27_ACTUAL)
        i = 0
        while i < 4 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 258); i = i + 1 }
        check(fcb[24] == 0xBF && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0 && CON_INPUT_CALLS == 2, 259)
        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 260)
        fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
        check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 261)
        fcb[14] = 3; fcb[15] = 0
        check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 262)
        check(FAR_MEMORY[0x6500] == 80 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10, 263)
        check(fcb[24] == DEV_CON && fcb[32] == 1 && CON_INPUT_CALLS == 3, 264)
        // A buffered line with only A contributes A/CR/LF. The next line's
        // leading Ctrl-Z is therefore the final byte of a four-byte record.
        // Test one-record and two-record requests from independent OPENs.
        var con_block_request: u8 = 0
        while con_block_request < 2 {
            check(fcb_close(0, fcb.as_mut_ptr()) == 0, 365)
            fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
            CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
            std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 1)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 0x1A)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(9), 88)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(10), 89)
            std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 3)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(16), 80)
            std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(2), 1)
            check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 366)
            fcb[14] = 4; fcb[15] = 0
            fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
            fcb[12] = 0x55; fcb[13] = 0x66; fcb[32] = 0x77
            i = 0
            while i < 10 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6508), 0x5A)
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK27_DS = 0; BLOCK27_DX = 0x6000
            BLOCK27_CX = if con_block_request == 0 { 1 } else { 2 }
            DMA_SEG = 0; DMA_OFF = 0x6500
            fcb_read_random_block27()
            check_block(BLOCK27_STATUS == con_block_request && BLOCK27_ACTUAL == 1, 140, BLOCK27_STATUS, BLOCK27_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check(fcb[24] == 0xBF && fcb[33] == 128 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0, 368)
            check(fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 369)
            check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10 && FAR_MEMORY[0x6503] == 0x1A, 370)
            check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6504] == 0xCC && FAR_MEMORY[0x6507] == 0xCC && FAR_MEMORY[0x6508] == 0x5A, 371)
            check(CON_INPUT_CALLS == 2, 372)
            i = 0
            while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK27_CX = 1
            fcb_read_random_block27()
            check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 141, BLOCK27_STATUS, BLOCK27_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check(fcb[24] == 0xBF && fcb[33] == 128 && fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 374)
            i = 0
            while i < 4 { check(FAR_MEMORY[(0x6500 + i) as usize] == 0xCC, 375); i = i + 1 }
            check(CON_INPUT_CALLS == 2 && FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6508] == 0x5A, 376)
            check(fcb_close(0, fcb.as_mut_ptr()) == 0, 377)
            fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
            check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 378)
            fcb[14] = 3; fcb[15] = 0
            check(fcb_read_seq_far(0, fcb.as_mut_ptr(), 0, 0x6500) == 0, 379)
            check(FAR_MEMORY[0x6500] == 80 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10 && FAR_MEMORY[0x6503] == 0xCC, 380)
            check(fcb[24] == DEV_CON && fcb[32] == 1 && CON_INPUT_CALLS == 3, 381)
            con_block_request = con_block_request + 1
        }
        // One edited line crosses two records. Ctrl-Z is the first byte of
        // record two, but READCON only tests the first byte of a fresh line.
        var edited_line_case: u8 = 0
        while edited_line_case < 2 {
            check(fcb_close(0, fcb.as_mut_ptr()) == 0, 382)
            fcb[12] = 0; fcb[13] = 0; fcb[32] = 0
            CON_INPUT_CALLS = 0; CON_LINE_LEN = 0; CON_LINE_POS = 0; CON_CTRLZ = false
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(0), 65)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(1), 66)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(2), 67)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(3), 68)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(4), 0x1A)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(5), 88)
            std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(0), 6)
            std.ptr.write(CON_TEST_DATA.as_mut_ptr().offset(8), 81)
            std.ptr.write(CON_TEST_LENGTHS.as_mut_ptr().offset(1), 1)
            check(fcb_open(0, fcb.as_mut_ptr()) == 0 && fcb[24] == DEV_CON, 383)
            fcb[14] = 4; fcb[15] = 0
            fcb[33] = 127; fcb[34] = 0; fcb[35] = 0; fcb[36] = 0
            i = 0
            while i < 10 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6500 + i) as! isize), 0xCC); i = i + 1 }
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x64FF), 0xA5)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6508), 0x5A)
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK27_DS = 0; BLOCK27_DX = 0x6000; DMA_SEG = 0; DMA_OFF = 0x6500
            if edited_line_case == 0 {
                BLOCK27_CX = 2
                fcb_read_random_block27()
                check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 238, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check(CON_INPUT_CALLS == 1, 385)
            } else {
                BLOCK27_CX = 1
                fcb_read_random_block27()
                check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 239, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check(CON_INPUT_CALLS == 1, 387)
                far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
                check(fcb[33] == 128 && fcb[32] == 0 && fcb[12] == 1 && fcb[13] == 0, 388)
                far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
                BLOCK27_CX = 1; DMA_OFF = 0x6504
                fcb_read_random_block27()
                check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 240, BLOCK27_STATUS, BLOCK27_ACTUAL)
                check(CON_INPUT_CALLS == 1, 390)
            }
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check(FAR_MEMORY[0x6500] == 65 && FAR_MEMORY[0x6501] == 66 && FAR_MEMORY[0x6502] == 67 && FAR_MEMORY[0x6503] == 68, 391)
            check(FAR_MEMORY[0x6504] == 0x1A && FAR_MEMORY[0x6505] == 88 && FAR_MEMORY[0x6506] == 13 && FAR_MEMORY[0x6507] == 10, 392)
            check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6508] == 0x5A && FAR_MEMORY[0x6509] == 0xCC, 393)
            check(fcb[24] == DEV_CON && fcb[33] == 129 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0 && fcb[32] == 1 && fcb[12] == 1 && fcb[13] == 0, 394)
            check(CON_INPUT_CALLS == 1, 395)
            fcb[14] = 3; fcb[15] = 0
            far_copy_to_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            BLOCK27_CX = 1; DMA_OFF = 0x6500
            fcb_read_random_block27()
            check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 241, BLOCK27_STATUS, BLOCK27_ACTUAL)
            far_copy_from_seg(0, 0x6000, fcb.as_mut_ptr(), 37)
            check(FAR_MEMORY[0x6500] == 81 && FAR_MEMORY[0x6501] == 13 && FAR_MEMORY[0x6502] == 10, 397)
            check(fcb[24] == DEV_CON && fcb[33] == 130 && fcb[32] == 2 && fcb[12] == 1 && fcb[13] == 0 && CON_INPUT_CALLS == 2, 398)
            check(FAR_MEMORY[0x64FF] == 0xA5 && FAR_MEMORY[0x6508] == 0x5A && FAR_MEMORY[0x6509] == 0xCC, 399)
            edited_line_case = edited_line_case + 1
        }
        // OPEN and sequential reads use production AUX device routines. BIOS
        // timeout payload 41h is discarded; later bytes, including NUL and
        // high-bit values, are preserved. The second record uses the same queue.
        var aux_fcb: [u8; 37] = [0; 37]
        aux_fcb[1] = 65; aux_fcb[2] = 85; aux_fcb[3] = 88; aux_fcb[4] = 32
        aux_fcb[5] = 32; aux_fcb[6] = 32; aux_fcb[7] = 32; aux_fcb[8] = 32
        aux_fcb[9] = 84; aux_fcb[10] = 88; aux_fcb[11] = 84
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x8041); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x6000)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(2), 0x60E1); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(3), 0x60F2)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(4), 0x6080); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(5), 0x60B7)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(6), 0x60D1); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(7), 0x60C3)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(8), 0x6044)
        AUX_RESPONSE_COUNT = 9; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
        DISK_READS = 0; DISK_WRITES = 0; FAT_LOADS = 0; DIR_READS = 0; CONSOLE_WRITES = 0
        check(fcb_open(0, aux_fcb.as_mut_ptr()) == 0 && aux_fcb[24] == DEV_AUX, 205)
        check(AUX_REQUESTS == 0 && AUX_RESPONSE_POS == 0, 206)
        check(aux_fcb[14] == 128 && aux_fcb[15] == 0 && aux_fcb[12] == 0 && aux_fcb[13] == 0 && aux_fcb[32] == 0, 207)
        aux_fcb[14] = 4
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x65FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6604), 0x5A)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6600 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, aux_fcb.as_mut_ptr(), 0, 0x6600) == 0, 208)
        check(FAR_MEMORY[0x6600] == 0 && FAR_MEMORY[0x6601] == 0xE1 && FAR_MEMORY[0x6602] == 0xF2 && FAR_MEMORY[0x6603] == 0x80, 209)
        check(FAR_MEMORY[0x65FF] == 0xA5 && FAR_MEMORY[0x6604] == 0x5A, 210)
        check(aux_fcb[24] == DEV_AUX && aux_fcb[32] == 1 && aux_fcb[12] == 0 && aux_fcb[13] == 0, 211)
        check(AUX_REQUESTS == 5 && AUX_RESPONSE_POS == 5 && AUX_LAST_AH == 2 && AUX_LAST_PORT == 0, 212)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6600 + i) as! isize), 0xCC); i = i + 1 }
        check(fcb_read_seq_far(0, aux_fcb.as_mut_ptr(), 0, 0x6600) == 0, 213)
        check(FAR_MEMORY[0x6600] == 0xB7 && FAR_MEMORY[0x6601] == 0xD1 && FAR_MEMORY[0x6602] == 0xC3 && FAR_MEMORY[0x6603] == 0x44, 214)
        check(FAR_MEMORY[0x65FF] == 0xA5 && FAR_MEMORY[0x6604] == 0x5A, 215)
        check(aux_fcb[24] == DEV_AUX && aux_fcb[32] == 2 && aux_fcb[12] == 0 && aux_fcb[13] == 0, 216)
        check(AUX_REQUESTS == 9 && AUX_RESPONSE_POS == 9 && AUX_LAST_AH == 2 && AUX_LAST_PORT == 0, 217)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 218)

        // READDEV stops on Ctrl-Z, SETFCB pads short records, and AUX DEVID latches EOF before later reads.
        var marker_case: u8 = 0
        while marker_case < 3 {
            const marker_pos = if marker_case == 0 { 0 } else if marker_case == 1 { 1 } else { 3 }
            check(fcb_close(0, aux_fcb.as_mut_ptr()) == 0, 219)
            aux_fcb[32] = 0
            var queued: u16 = 0
            var before_marker: u8 = 0
            while before_marker < marker_pos {
                std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(queued as! isize), 0x6041 + before_marker as u16)
                queued = queued + 1
                before_marker = before_marker + 1
            }
            std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(queued as! isize), 0x601A)
            queued = queued + 1
            std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(queued as! isize), 0x6058); queued = queued + 1
            std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(queued as! isize), 0x6059); queued = queued + 1
            std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(queued as! isize), 0x605A); queued = queued + 1
            AUX_RESPONSE_COUNT = queued; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
            check(fcb_open(0, aux_fcb.as_mut_ptr()) == 0 && aux_fcb[24] == DEV_AUX, 220)
            check(AUX_REQUESTS == 0 && aux_fcb[32] == 0, 221)
            aux_fcb[14] = 4; aux_fcb[15] = 0
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x66FF), 0xA5)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6704), 0x5A)
            i = 0
            while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6700 + i) as! isize), 0xCC); i = i + 1 }
            const first_status = fcb_read_seq_far(0, aux_fcb.as_mut_ptr(), 0, 0x6700)
            check_block(first_status == (if marker_case == 2 { 0 } else { 3 }), 222, first_status, marker_pos as u16)
            check(FAR_MEMORY[0x6700] == (if marker_pos == 0 { 0x1A } else { 0x41 }), 223)
            check(FAR_MEMORY[0x6701] == (if marker_pos == 0 { 0 } else if marker_pos == 1 { 0x1A } else { 0x42 }), 224)
            check(FAR_MEMORY[0x6702] == (if marker_pos < 2 { 0 } else if marker_pos == 2 { 0x1A } else { 0x43 }), 225)
            check(FAR_MEMORY[0x6703] == (if marker_pos == 3 { 0x1A } else { 0 }), 226)
            check(FAR_MEMORY[0x66FF] == 0xA5 && FAR_MEMORY[0x6704] == 0x5A, 227)
            check(aux_fcb[24] == 0xBE && aux_fcb[32] == 1 && aux_fcb[12] == 0 && aux_fcb[13] == 0, 228)
            check(AUX_REQUESTS == marker_pos as u16 + 1 && AUX_RESPONSE_POS == marker_pos as u16 + 1, 229)
            i = 0
            while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6700 + i) as! isize), 0xCC); i = i + 1 }
            check(fcb_read_seq_far(0, aux_fcb.as_mut_ptr(), 0, 0x6700) == 1, 230)
            i = 0
            while i < 4 { check(FAR_MEMORY[(0x6700 + i) as usize] == 0xCC, 231); i = i + 1 }
            check(FAR_MEMORY[0x66FF] == 0xA5 && FAR_MEMORY[0x6704] == 0x5A, 232)
            check(aux_fcb[24] == 0xBE && aux_fcb[32] == 1 && AUX_REQUESTS == marker_pos as u16 + 1 && AUX_RESPONSE_POS == marker_pos as u16 + 1, 233)
            marker_case = marker_case + 1
        }
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 234)
        // A final-slot Ctrl-Z keeps its record full, then AH=27h reports EOF
        // for the unfilled request. A fresh FCB covers the partial-record path.
        var block_aux_fcb: [u8; 37] = [0; 37]
        block_aux_fcb[1] = 65; block_aux_fcb[2] = 85; block_aux_fcb[3] = 88; block_aux_fcb[4] = 32
        block_aux_fcb[5] = 32; block_aux_fcb[6] = 32; block_aux_fcb[7] = 32; block_aux_fcb[8] = 32
        block_aux_fcb[9] = 84; block_aux_fcb[10] = 88; block_aux_fcb[11] = 84
        check(fcb_open(0, block_aux_fcb.as_mut_ptr()) == 0 && block_aux_fcb[24] == DEV_AUX, 249)
        block_aux_fcb[14] = 4; block_aux_fcb[33] = 127
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x6041)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x6042)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(2), 0x6043)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(3), 0x601A)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(4), 0x6044)
        AUX_RESPONSE_COUNT = 5; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
        i = 0
        while i < 8 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x67FF + i) as! isize), 0xCC); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x67FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6804), 0x5A)
        far_copy_to_seg(0, 0x6000, block_aux_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
        DMA_SEG = 0; DMA_OFF = 0x6800
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 1, 236, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, block_aux_fcb.as_mut_ptr(), 37)
        check_block(block_aux_fcb[24] == 0xBE && block_aux_fcb[33] == 128 && block_aux_fcb[32] == 0, 237, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(FAR_MEMORY[0x6800] == 65 && FAR_MEMORY[0x6801] == 66 && FAR_MEMORY[0x6802] == 67 && FAR_MEMORY[0x6803] == 0x1A, 239)
        check(FAR_MEMORY[0x6804] == 0x5A && FAR_MEMORY[0x67FF] == 0xA5 && FAR_MEMORY[0x6805] == 0xCC && AUX_REQUESTS == 4, 241)
        check(fcb_close(0, block_aux_fcb.as_mut_ptr()) == 0, 250)
        check(fcb_open(0, block_aux_fcb.as_mut_ptr()) == 0 && block_aux_fcb[24] == DEV_AUX, 251)
        block_aux_fcb[14] = 4; block_aux_fcb[33] = 127
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x6041)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x601A)
        AUX_RESPONSE_COUNT = 2; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6810 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6000, block_aux_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1; DMA_OFF = 0x6810
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 1, 252, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, block_aux_fcb.as_mut_ptr(), 37)
        check_block(block_aux_fcb[24] == 0xBE && block_aux_fcb[33] == 128 && block_aux_fcb[32] == 0, 253, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(FAR_MEMORY[0x6810] == 65 && FAR_MEMORY[0x6811] == 0x1A && FAR_MEMORY[0x6812] == 0 && FAR_MEMORY[0x6813] == 0, 254)
        check(AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 255)
        far_copy_to_seg(0, 0x6000, block_aux_fcb.as_mut_ptr(), 37)
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 252, BLOCK27_STATUS, BLOCK27_ACTUAL)
        check(AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 253)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CONSOLE_WRITES == 0, 254)
        check(fcb_close(0, block_aux_fcb.as_mut_ptr()) == 0 && block_aux_fcb[24] == 0xBE, 255)

        // AH=27h SETUP/PARTSEG must trim by whole records at the DMA
        // segment boundary before READDEV can consume AUX input. The
        // returned FCB is then the cursor for the safe-DMA retry.
        var aux_boundary_fcb: [u8; 37] = [0; 37]
        aux_boundary_fcb[1] = 65; aux_boundary_fcb[2] = 85; aux_boundary_fcb[3] = 88
        aux_boundary_fcb[4] = 32; aux_boundary_fcb[5] = 32; aux_boundary_fcb[6] = 32
        aux_boundary_fcb[7] = 32; aux_boundary_fcb[8] = 32; aux_boundary_fcb[9] = 84
        aux_boundary_fcb[10] = 88; aux_boundary_fcb[11] = 84
        check(fcb_open(0, aux_boundary_fcb.as_mut_ptr()) == 0 && aux_boundary_fcb[24] == DEV_AUX, 401)
        aux_boundary_fcb[14] = 4; aux_boundary_fcb[15] = 0
        aux_boundary_fcb[33] = 127; aux_boundary_fcb[34] = 0; aux_boundary_fcb[35] = 0; aux_boundary_fcb[36] = 0
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x6041)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x6042)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(2), 0x6043)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(3), 0x6044)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(4), 0x60E1)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(5), 0x60F2)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(6), 0x6017)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(7), 0x6028)
        AUX_RESPONSE_COUNT = 8; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFB), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFC), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFD), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFE), 0xCC)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFF), 0xCC)
        far_copy_to_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
        DMA_SEG = 0x1234; DMA_OFF = 0xFFFD
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 0, 402, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        check(aux_boundary_fcb[24] == DEV_AUX && aux_boundary_fcb[33] == 0 && aux_boundary_fcb[34] == 0 && aux_boundary_fcb[35] == 0, 403)
        check(aux_boundary_fcb[32] == 0 && aux_boundary_fcb[12] == 0 && aux_boundary_fcb[13] == 0, 404)
        aux_boundary_fcb[33] = 127
        check(AUX_REQUESTS == 0 && AUX_RESPONSE_POS == 0, 405)
        check(FAR_MEMORY[0] == 0x5A && FAR_MEMORY[0xFFFB] == 0xCC && FAR_MEMORY[0xFFFC] == 0xCC && FAR_MEMORY[0xFFFD] == 0xCC && FAR_MEMORY[0xFFFE] == 0xCC && FAR_MEMORY[0xFFFF] == 0xCC, 406)

        // FFFCh fits one 4-byte record. The second call uses the returned
        // FCB and safe DMA without resetting the AUX response position.
        far_copy_to_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 2
        DMA_SEG = 0x1234; DMA_OFF = 0xFFFC
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 407, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        check(aux_boundary_fcb[24] == DEV_AUX && aux_boundary_fcb[33] == 128 && aux_boundary_fcb[34] == 0 && aux_boundary_fcb[35] == 0, 408)
        check(aux_boundary_fcb[32] == 0 && aux_boundary_fcb[12] == 1 && aux_boundary_fcb[13] == 0, 409)
        check(FAR_MEMORY[0] == 0x5A && FAR_MEMORY[0xFFFB] == 0xCC, 410)
        check(FAR_MEMORY[0xFFFC] == 0x41 && FAR_MEMORY[0xFFFD] == 0x42 && FAR_MEMORY[0xFFFE] == 0x43 && FAR_MEMORY[0xFFFF] == 0x44, 419)
        check(AUX_REQUESTS == 4 && AUX_RESPONSE_POS == 4, 411)

        far_copy_to_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6000; BLOCK27_CX = 1
        DMA_SEG = 0x1234; DMA_OFF = 0x7000
        i = 0
        while i < 8 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7000 + i) as! isize), 0xCC); i = i + 1 }
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 412, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6000, aux_boundary_fcb.as_mut_ptr(), 37)
        check(aux_boundary_fcb[24] == DEV_AUX && aux_boundary_fcb[33] == 129 && aux_boundary_fcb[34] == 0 && aux_boundary_fcb[35] == 0, 413)
        check(aux_boundary_fcb[32] == 1 && aux_boundary_fcb[12] == 1 && aux_boundary_fcb[13] == 0, 414)
        check(FAR_MEMORY[0x7000] == 0xE1 && FAR_MEMORY[0x7001] == 0xF2 && FAR_MEMORY[0x7002] == 0x17 && FAR_MEMORY[0x7003] == 0x28, 415)
        check(FAR_MEMORY[0x7004] == 0xCC && FAR_MEMORY[0x7005] == 0xCC && FAR_MEMORY[0x7006] == 0xCC && FAR_MEMORY[0x7007] == 0xCC, 416)
        check(AUX_REQUESTS == 8 && AUX_RESPONSE_POS == 8, 417)
        check(fcb_close(0, aux_boundary_fcb.as_mut_ptr()) == 0, 418)

        check(fcb_close(0, fcb.as_mut_ptr()) == 0, 156)
        // AH=21h uses production OPEN and rnd_work staging for AUX. A partial
        // Ctrl-Z record latches FEh to BEh while RNDRD preserves RR and derives
        // NR/extent from it rather than the sequential cursor.
        var random_aux_fcb: [u8; 37] = [0; 37]
        random_aux_fcb[1] = 65; random_aux_fcb[2] = 85; random_aux_fcb[3] = 88
        random_aux_fcb[4] = 32; random_aux_fcb[5] = 32; random_aux_fcb[6] = 32
        random_aux_fcb[7] = 32; random_aux_fcb[8] = 32; random_aux_fcb[9] = 84
        random_aux_fcb[10] = 88; random_aux_fcb[11] = 84
        check(fcb_open(0, random_aux_fcb.as_mut_ptr()) == 0 && random_aux_fcb[24] == DEV_AUX, 256)
        random_aux_fcb[14] = 4; random_aux_fcb[15] = 0
        random_aux_fcb[12] = 0xEE; random_aux_fcb[13] = 0xDD; random_aux_fcb[32] = 0xAA
        random_aux_fcb[33] = 127; random_aux_fcb[34] = 0; random_aux_fcb[35] = 0; random_aux_fcb[36] = 0
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x6041); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x601A); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(2), 0x6042)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(3), 0x6043); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(4), 0x6044); std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(5), 0x6045)
        AUX_RESPONSE_COUNT = 6; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6A00), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6A05), 0x5A)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6A01 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        RND_DS = 0; RND_DX = 0x6900; RND_FN = 0x21; DMA_SEG = 0; DMA_OFF = 0x6A01
        rnd_work()
        check(RND_STATUS == 3 && AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 257)
        far_copy_from_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        check(FAR_MEMORY[0x6A00] == 0xA5 && FAR_MEMORY[0x6A01] == 0x41 && FAR_MEMORY[0x6A02] == 0x1A && FAR_MEMORY[0x6A03] == 0 && FAR_MEMORY[0x6A04] == 0 && FAR_MEMORY[0x6A05] == 0x5A, 258)
        check(random_aux_fcb[24] == 0xBE && random_aux_fcb[33] == 127 && random_aux_fcb[34] == 0 && random_aux_fcb[35] == 0 && random_aux_fcb[36] == 0, 259)
        check(random_aux_fcb[12] == 0 && random_aux_fcb[13] == 0 && random_aux_fcb[32] == 127, 260)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6A01 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        rnd_work()
        check(RND_STATUS == 1 && AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 261)
        check(FAR_MEMORY[0x6A00] == 0xA5 && FAR_MEMORY[0x6A01] == 0xCC && FAR_MEMORY[0x6A04] == 0xCC && FAR_MEMORY[0x6A05] == 0x5A, 262)
        far_copy_from_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        check(random_aux_fcb[24] == 0xBE && random_aux_fcb[33] == 127 && random_aux_fcb[12] == 0 && random_aux_fcb[32] == 127, 263)
        check(fcb_close(0, random_aux_fcb.as_mut_ptr()) == 0, 264)
        check(fcb_open(0, random_aux_fcb.as_mut_ptr()) == 0 && random_aux_fcb[24] == DEV_AUX, 265)
        random_aux_fcb[14] = 4; random_aux_fcb[15] = 0
        random_aux_fcb[12] = 0xEE; random_aux_fcb[13] = 0xDD; random_aux_fcb[32] = 0xAA
        random_aux_fcb[33] = 128; random_aux_fcb[34] = 0; random_aux_fcb[35] = 0; random_aux_fcb[36] = 0
        AUX_RESPONSE_POS = 2; AUX_REQUESTS = 0
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6A01 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        rnd_work()
        check(RND_STATUS == 0 && AUX_REQUESTS == 4 && AUX_RESPONSE_POS == 6, 266)
        far_copy_from_seg(0, 0x6900, random_aux_fcb.as_mut_ptr(), 37)
        check(FAR_MEMORY[0x6A00] == 0xA5 && FAR_MEMORY[0x6A01] == 0x42 && FAR_MEMORY[0x6A02] == 0x43 && FAR_MEMORY[0x6A03] == 0x44 && FAR_MEMORY[0x6A04] == 0x45 && FAR_MEMORY[0x6A05] == 0x5A, 267)
        check(random_aux_fcb[24] == DEV_AUX && random_aux_fcb[33] == 128 && random_aux_fcb[34] == 0 && random_aux_fcb[35] == 0 && random_aux_fcb[36] == 0, 268)
        check(random_aux_fcb[12] == 1 && random_aux_fcb[13] == 0 && random_aux_fcb[32] == 0, 269)
        check(fcb_close(0, random_aux_fcb.as_mut_ptr()) == 0, 270)
        // AH=22h must route the random record through WRTDEV. AUX sends
        // bytes through Ctrl-Z inclusive, then stops; RR remains the caller's
        // random record while NR/extent are derived from it.
        var write_aux_fcb: [u8; 37] = [0; 37]
        const aux_disk_reads = DISK_READS
        const aux_disk_writes = DISK_WRITES
        const aux_fat_loads = FAT_LOADS
        const aux_dir_reads = DIR_READS
        const aux_console_writes = CONSOLE_WRITES
        write_aux_fcb[1] = 65; write_aux_fcb[2] = 85; write_aux_fcb[3] = 88
        write_aux_fcb[4] = 32; write_aux_fcb[5] = 32; write_aux_fcb[6] = 32
        write_aux_fcb[7] = 32; write_aux_fcb[8] = 32; write_aux_fcb[9] = 84
        write_aux_fcb[10] = 88; write_aux_fcb[11] = 84
        check(fcb_open(0, write_aux_fcb.as_mut_ptr()) == 0 && write_aux_fcb[24] == DEV_AUX, 271)
        write_aux_fcb[14] = 4; write_aux_fcb[15] = 0
        write_aux_fcb[25] = 0xA1; write_aux_fcb[26] = 0xB2; write_aux_fcb[27] = 0xC3
        write_aux_fcb[28] = 0xD4; write_aux_fcb[29] = 0xE5; write_aux_fcb[30] = 0xF6; write_aux_fcb[31] = 0x17
        write_aux_fcb[33] = 127; write_aux_fcb[34] = 0; write_aux_fcb[35] = 0; write_aux_fcb[36] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6AFF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B04), 0x5A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B00), 0x00)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B01), 0x80)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B02), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B03), 0x99)
        far_copy_to_seg(0, 0x6900, write_aux_fcb.as_mut_ptr(), 37)
        RND_DS = 0; RND_DX = 0x6900; RND_FN = 0x22; DMA_SEG = 0; DMA_OFF = 0x6B00
        AUX_OUT_LEN = 0
        rnd_work()
        check(RND_STATUS == 0 && AUX_OUT_LEN == 3, 272)
        check(AUX_OUTBUF[0] == 0x00 && AUX_OUTBUF[1] == 0x80 && AUX_OUTBUF[2] == 0x1A, 273)
        far_copy_from_seg(0, 0x6900, write_aux_fcb.as_mut_ptr(), 37)
        check(write_aux_fcb[24] == DEV_AUX && write_aux_fcb[33] == 127 && write_aux_fcb[34] == 0 && write_aux_fcb[35] == 0 && write_aux_fcb[36] == 0, 274)
        check(write_aux_fcb[32] == 127 && write_aux_fcb[12] == 0 && write_aux_fcb[13] == 0, 275)
        check(write_aux_fcb[14] == 4 && write_aux_fcb[15] == 0 && write_aux_fcb[25] == 0xA1 && write_aux_fcb[26] == 0xB2 && write_aux_fcb[27] == 0xC3 && write_aux_fcb[28] == 0xD4 && write_aux_fcb[29] == 0xE5 && write_aux_fcb[30] == 0xF6 && write_aux_fcb[31] == 0x17, 285)
        check(FAR_MEMORY[0x6AFF] == 0xA5 && FAR_MEMORY[0x6B04] == 0x5A, 276)
        check(FAR_MEMORY[0x6B00] == 0x00 && FAR_MEMORY[0x6B01] == 0x80 && FAR_MEMORY[0x6B02] == 0x1A && FAR_MEMORY[0x6B03] == 0x99, 277)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B00), 0xFF)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B01), 0x00)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B02), 0x81)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6B03), 0x7F)
        write_aux_fcb[33] = 128; write_aux_fcb[34] = 0; write_aux_fcb[35] = 0; write_aux_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, write_aux_fcb.as_mut_ptr(), 37)
        AUX_OUT_LEN = 0
        rnd_work()
        check(RND_STATUS == 0 && AUX_OUT_LEN == 4, 278)
        check(AUX_OUTBUF[0] == 0xFF && AUX_OUTBUF[1] == 0x00 && AUX_OUTBUF[2] == 0x81 && AUX_OUTBUF[3] == 0x7F, 279)
        far_copy_from_seg(0, 0x6900, write_aux_fcb.as_mut_ptr(), 37)
        check(write_aux_fcb[24] == DEV_AUX && write_aux_fcb[33] == 128 && write_aux_fcb[34] == 0 && write_aux_fcb[35] == 0 && write_aux_fcb[36] == 0, 280)
        check(write_aux_fcb[32] == 0 && write_aux_fcb[12] == 1 && write_aux_fcb[13] == 0, 281)
        check(write_aux_fcb[14] == 4 && write_aux_fcb[15] == 0 && write_aux_fcb[25] == 0xA1 && write_aux_fcb[26] == 0xB2 && write_aux_fcb[27] == 0xC3 && write_aux_fcb[28] == 0xD4 && write_aux_fcb[29] == 0xE5 && write_aux_fcb[30] == 0xF6 && write_aux_fcb[31] == 0x17, 286)
        check(FAR_MEMORY[0x6AFF] == 0xA5 && FAR_MEMORY[0x6B04] == 0x5A, 282)
        check(DISK_READS == aux_disk_reads && DISK_WRITES == aux_disk_writes && FAT_LOADS == aux_fat_loads && DIR_READS == aux_dir_reads && CONSOLE_WRITES == aux_console_writes, 283)
        check(fcb_close(0, write_aux_fcb.as_mut_ptr()) == 0, 284)
        // Keep one opened AUX FCB across AH=21h EOF, AH=15h sequential
        // output and a two-record AH=28h block write. WRTDEV must route
        // around the latched EOF bit without changing the stored DEVID.
        var eof_aux_fcb: [u8; 37] = [0; 37]
        eof_aux_fcb[1] = 65; eof_aux_fcb[2] = 85; eof_aux_fcb[3] = 88
        eof_aux_fcb[4] = 32; eof_aux_fcb[5] = 32; eof_aux_fcb[6] = 32
        eof_aux_fcb[7] = 32; eof_aux_fcb[8] = 32; eof_aux_fcb[9] = 84
        eof_aux_fcb[10] = 88; eof_aux_fcb[11] = 84
        check(fcb_open(0, eof_aux_fcb.as_mut_ptr()) == 0 && eof_aux_fcb[24] == DEV_AUX, 287)
        eof_aux_fcb[14] = 4; eof_aux_fcb[15] = 0
        eof_aux_fcb[33] = 127; eof_aux_fcb[34] = 0; eof_aux_fcb[35] = 0; eof_aux_fcb[36] = 0
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(0), 0x6041)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(1), 0x601A)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(2), 0x6042)
        std.ptr.write(AUX_RESPONSES.as_mut_ptr().offset(3), 0x601A)
        AUX_RESPONSE_COUNT = 4; AUX_RESPONSE_POS = 0; AUX_REQUESTS = 0; AUX_OUT_LEN = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6C00), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6C05), 0x5A)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6C01 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        RND_DS = 0; RND_DX = 0x6900; RND_FN = 0x21; DMA_SEG = 0; DMA_OFF = 0x6C01
        rnd_work()
        check(RND_STATUS == 3 && AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 288)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 127 && eof_aux_fcb[34] == 0 && eof_aux_fcb[35] == 0 && eof_aux_fcb[36] == 0, 289)
        check(eof_aux_fcb[32] == 127 && eof_aux_fcb[12] == 0 && eof_aux_fcb[13] == 0, 290)
        check(FAR_MEMORY[0x6C00] == 0xA5 && FAR_MEMORY[0x6C01] == 0x41 && FAR_MEMORY[0x6C02] == 0x1A && FAR_MEMORY[0x6C03] == 0 && FAR_MEMORY[0x6C04] == 0 && FAR_MEMORY[0x6C05] == 0x5A, 291)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D00), 0x61)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D01), 0x62)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D02), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D03), 0x63)
        AUX_OUT_LEN = 0
        check(fcb_write_seq_far(0, eof_aux_fcb.as_mut_ptr(), 0, 0x6D00) == 0, 306)
        check(AUX_OUT_LEN == 3 && AUX_OUTBUF[0] == 0x61 && AUX_OUTBUF[1] == 0x62 && AUX_OUTBUF[2] == 0x1A, 307)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[32] == 0 && eof_aux_fcb[12] == 1 && eof_aux_fcb[13] == 0 && eof_aux_fcb[33] == 127, 308)
        check(CONSOLE_WRITES == aux_console_writes, 309)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D00), 0x50)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D01), 0x51)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D02), 0x53)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D03), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D04), 0x53)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D05), 0x54)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D06), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D07), 0x55)
        eof_aux_fcb[33] = 127; eof_aux_fcb[34] = 0; eof_aux_fcb[35] = 0; eof_aux_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; DMA_SEG = 0; DMA_OFF = 0x6D00
        BLOCK28_CX = 2; AUX_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2 && AUX_OUT_LEN == 4, 250, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(AUX_OUTBUF[0] == 0x50 && AUX_OUTBUF[1] == 0x51 && AUX_OUTBUF[2] == 0x53 && AUX_OUTBUF[3] == 0x1A, 293)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 129 && eof_aux_fcb[34] == 0 && eof_aux_fcb[35] == 0 && eof_aux_fcb[36] == 0, 294)
        check(eof_aux_fcb[32] == 1 && eof_aux_fcb[12] == 1 && eof_aux_fcb[13] == 0, 295)
        check(FAR_MEMORY[0x6C00] == 0xA5 && FAR_MEMORY[0x6C05] == 0x5A && FAR_MEMORY[0x6D00] == 0x50 && FAR_MEMORY[0x6D01] == 0x51 && FAR_MEMORY[0x6D02] == 0x53 && FAR_MEMORY[0x6D03] == 0x1A && FAR_MEMORY[0x6D04] == 0x53 && FAR_MEMORY[0x6D05] == 0x54 && FAR_MEMORY[0x6D06] == 0x1A && FAR_MEMORY[0x6D07] == 0x55, 296)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D00), 0x58)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D01), 0x59)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D02), 0x5A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6D03), 0x57)
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        BLOCK28_CX = 1; AUX_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1 && AUX_OUT_LEN == 4, 245, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(AUX_OUTBUF[0] == 0x58 && AUX_OUTBUF[1] == 0x59 && AUX_OUTBUF[2] == 0x5A && AUX_OUTBUF[3] == 0x57, 246)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        // SETUP/PARTSEG boundaries for an AUX block write: FFFDh has no
        // complete four-byte record, while FFFCh fits exactly one. The
        // returned FCB cursor is the only retry position and output capture
        // remains continuous across the safe-DMA retry.
        eof_aux_fcb[33] = 127; eof_aux_fcb[34] = 0; eof_aux_fcb[35] = 0; eof_aux_fcb[36] = 0
        i = 0
        while i < 8 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(((0xFFFCu32 + i as u32) as! u16) as! isize), (0x41 + i) as! u8); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        AUX_OUT_LEN = 0
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; DMA_SEG = 0; DMA_OFF = 0xFFFD; BLOCK28_CX = 2
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0 && AUX_OUT_LEN == 0, 421, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check_block(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 0 && eof_aux_fcb[34] == 0 && eof_aux_fcb[35] == 0 && eof_aux_fcb[36] == 0, 422, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(eof_aux_fcb[32] == 0 && eof_aux_fcb[12] == 0 && eof_aux_fcb[13] == 0, 423, BLOCK28_STATUS, BLOCK28_ACTUAL)
        eof_aux_fcb[33] = 127
        check(FAR_MEMORY[0] == 0x5A && FAR_MEMORY[0xFFFC] == 0x41 && FAR_MEMORY[0xFFFD] == 0x42 && FAR_MEMORY[0xFFFE] == 0x43 && FAR_MEMORY[0xFFFF] == 0x44 && FAR_MEMORY[1] == 0x46 && FAR_MEMORY[2] == 0x47 && FAR_MEMORY[3] == 0x48 && AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 424)
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; DMA_OFF = 0xFFFC; BLOCK28_CX = 2
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1 && AUX_OUT_LEN == 4, 425, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(AUX_OUTBUF[0] == 0x41 && AUX_OUTBUF[1] == 0x42 && AUX_OUTBUF[2] == 0x43 && AUX_OUTBUF[3] == 0x44, 426)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check_block(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 128 && eof_aux_fcb[34] == 0 && eof_aux_fcb[35] == 0 && eof_aux_fcb[36] == 0, 427, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check_block(eof_aux_fcb[32] == 0 && eof_aux_fcb[12] == 1 && eof_aux_fcb[13] == 0, 428, BLOCK28_STATUS, BLOCK28_ACTUAL)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6E00), 0x45)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6E01), 0x46)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6E02), 0x47)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6E03), 0x48)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; DMA_OFF = 0x6E00; BLOCK28_CX = 1
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1 && AUX_OUT_LEN == 8, 429, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(AUX_OUTBUF[0] == 0x41 && AUX_OUTBUF[1] == 0x42 && AUX_OUTBUF[2] == 0x43 && AUX_OUTBUF[3] == 0x44 && AUX_OUTBUF[4] == 0x45 && AUX_OUTBUF[5] == 0x46 && AUX_OUTBUF[6] == 0x47 && AUX_OUTBUF[7] == 0x48, 430)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 129 && eof_aux_fcb[34] == 0 && eof_aux_fcb[35] == 0 && eof_aux_fcb[36] == 0, 431)
        check(eof_aux_fcb[32] == 1 && eof_aux_fcb[12] == 1 && eof_aux_fcb[13] == 0, 432)
        check(FAR_MEMORY[0xFFFC] == 0x41 && FAR_MEMORY[0xFFFD] == 0x42 && FAR_MEMORY[0xFFFE] == 0x43 && FAR_MEMORY[0xFFFF] == 0x44 && FAR_MEMORY[0] == 0x5A, 433)
        check(AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2 && DISK_READS == aux_disk_reads && DISK_WRITES == aux_disk_writes && FAT_LOADS == aux_fat_loads && DIR_READS == aux_dir_reads && CONSOLE_WRITES == aux_console_writes, 434)
        eof_aux_fcb[33] = 130; eof_aux_fcb[34] = 0; eof_aux_fcb[35] = 0; eof_aux_fcb[36] = 0
        eof_aux_fcb[32] = 2; eof_aux_fcb[12] = 1; eof_aux_fcb[13] = 0
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 130 && eof_aux_fcb[32] == 2 && eof_aux_fcb[12] == 1, 247)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6C01 + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        RND_FN = 0x21; DMA_OFF = 0x6C01
        rnd_work()
        check(RND_STATUS == 1 && AUX_REQUESTS == 2 && AUX_RESPONSE_POS == 2, 297)
        check(FAR_MEMORY[0x6C00] == 0xA5 && FAR_MEMORY[0x6C01] == 0xCC && FAR_MEMORY[0x6C04] == 0xCC && FAR_MEMORY[0x6C05] == 0x5A, 298)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 130 && eof_aux_fcb[32] == 2 && eof_aux_fcb[12] == 1, 299)
        check(fcb_close(0, eof_aux_fcb.as_mut_ptr()) == 0 && eof_aux_fcb[24] == 0xBE, 300)
        check(fcb_open(0, eof_aux_fcb.as_mut_ptr()) == 0 && eof_aux_fcb[24] == DEV_AUX, 301)
        eof_aux_fcb[14] = 4; eof_aux_fcb[15] = 0
        eof_aux_fcb[33] = 128; eof_aux_fcb[34] = 0; eof_aux_fcb[35] = 0; eof_aux_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        RND_FN = 0x21; DMA_OFF = 0x6C01
        rnd_work()
        check(RND_STATUS == 3 && AUX_REQUESTS == 4 && AUX_RESPONSE_POS == 4, 302)
        far_copy_from_seg(0, 0x6900, eof_aux_fcb.as_mut_ptr(), 37)
        check(eof_aux_fcb[24] == 0xBE && eof_aux_fcb[33] == 128 && eof_aux_fcb[32] == 0 && eof_aux_fcb[12] == 1, 303)
        check(FAR_MEMORY[0x6C00] == 0xA5 && FAR_MEMORY[0x6C01] == 0x42 && FAR_MEMORY[0x6C02] == 0x1A && FAR_MEMORY[0x6C03] == 0 && FAR_MEMORY[0x6C04] == 0 && FAR_MEMORY[0x6C05] == 0x5A, 304)
        check(fcb_close(0, eof_aux_fcb.as_mut_ptr()) == 0 && DISK_READS == aux_disk_reads && DISK_WRITES == aux_disk_writes && FAT_LOADS == aux_fat_loads && DIR_READS == aux_dir_reads && CONSOLE_WRITES == aux_console_writes, 305)
        var con_fcb: [u8; 37] = [0; 37]
        con_fcb[1] = 67; con_fcb[2] = 79; con_fcb[3] = 78; con_fcb[4] = 32
        con_fcb[5] = 32; con_fcb[6] = 32; con_fcb[7] = 32; con_fcb[8] = 32
        con_fcb[9] = 84; con_fcb[10] = 88; con_fcb[11] = 84
        check(fcb_open(0, con_fcb.as_mut_ptr()) == 0 && con_fcb[24] == DEV_CON, 248)
        con_fcb[14] = 4; con_fcb[15] = 0
        const con_guard_before = CONSOLE_WRITES
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6EFF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6F08), 0x5A)
        const con_bytes: [u8; 8] = [0x41, 0x1A, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47]
        i = 0
        while i < 8 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6F00 + i) as! isize), con_bytes[i as usize]); i = i + 1 }
        far_copy_to_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; DMA_SEG = 0; DMA_OFF = 0x6F00; BLOCK28_CX = 2; CON_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2 && CON_OUT_LEN == 1, 249, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(CON_OUTBUF[0] == 0x41 && CONSOLE_WRITES == con_guard_before + 1, 250)
        far_copy_from_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        check(con_fcb[24] == DEV_CON && con_fcb[33] == 2 && con_fcb[32] == 2 && con_fcb[12] == 0, 251)
        check(FAR_MEMORY[0x6EFF] == 0xA5 && FAR_MEMORY[0x6F08] == 0x5A && FAR_MEMORY[0x6F00] == 0x41 && FAR_MEMORY[0x6F01] == 0x1A && FAR_MEMORY[0x6F07] == 0x47, 252)
        const next_con: [u8; 4] = [0x48, 0x49, 0x4A, 0x4B]
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6F00 + i) as! isize), next_con[i as usize]); i = i + 1 }
        far_copy_to_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        BLOCK28_CX = 1; CON_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1 && CON_OUT_LEN == 4, 253, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(CON_OUTBUF[0] == 0x48 && CON_OUTBUF[1] == 0x49 && CON_OUTBUF[2] == 0x4A && CON_OUTBUF[3] == 0x4B, 254)
        far_copy_from_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        check(con_fcb[24] == DEV_CON && con_fcb[33] == 3 && con_fcb[32] == 3 && con_fcb[12] == 0, 255)
        check(FAR_MEMORY[0x6EFF] == 0xA5 && FAR_MEMORY[0x6F08] == 0x5A, 256)
        // The real con_out path expands TAB from a nonzero cursor column.
        // Ctrl-Z ends this AH=28h request before any later record bytes.
        const tab_bytes: [u8; 8] = [0x41, 0x09, 0x42, 0x1A, 0x58, 0x59, 0x5A, 0x57]
        i = 0
        while i < 8 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6F00 + i) as! isize), tab_bytes[i as usize]); i = i + 1 }
        con_fcb[12] = 0; con_fcb[13] = 0; con_fcb[32] = 0
        con_fcb[33] = 0; con_fcb[34] = 0; con_fcb[35] = 0; con_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        BLOCK28_CX = 2; DMA_OFF = 0x6F00; CON_OUT_LEN = 0; PRN_OUT_LEN = 0
        CARPOS = 5; PFLAG = 0; BIOS_POLL_COUNT = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2 && CON_OUT_LEN == 4 && PRN_OUT_LEN == 0, 201, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(CON_OUTBUF[0] == 0x41 && CON_OUTBUF[1] == 0x20 && CON_OUTBUF[2] == 0x20 && CON_OUTBUF[3] == 0x42, 258)
        check(CARPOS == 9 && BIOS_POLL_COUNT == 4 && BIOS_READ_COUNT == 0, 259)
        far_copy_from_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        check(con_fcb[24] == DEV_CON && con_fcb[33] == 2 && con_fcb[32] == 2 && con_fcb[12] == 0, 260)
        check(FAR_MEMORY[0x6F00] == 0x41 && FAR_MEMORY[0x6F01] == 0x09 && FAR_MEMORY[0x6F02] == 0x42 && FAR_MEMORY[0x6F03] == 0x1A && FAR_MEMORY[0x6F04] == 0x58 && FAR_MEMORY[0x6F07] == 0x57, 261)
        con_fcb[12] = 0; con_fcb[13] = 0; con_fcb[32] = 0
        con_fcb[33] = 0; con_fcb[34] = 0; con_fcb[35] = 0; con_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        CON_OUT_LEN = 0; PRN_OUT_LEN = 0; CARPOS = 5; PFLAG = 1; BIOS_POLL_COUNT = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2 && CON_OUT_LEN == 4 && PRN_OUT_LEN == 4, 202, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(CON_OUTBUF[0] == 0x41 && CON_OUTBUF[1] == 0x20 && CON_OUTBUF[2] == 0x20 && CON_OUTBUF[3] == 0x42, 263)
        check(PRN_OUTBUF[0] == 0x41 && PRN_OUTBUF[1] == 0x20 && PRN_OUTBUF[2] == 0x20 && PRN_OUTBUF[3] == 0x42, 264)
        check(CARPOS == 9 && BIOS_POLL_COUNT == 4 && BIOS_READ_COUNT == 0, 265)
        far_copy_from_seg(0, 0x6900, con_fcb.as_mut_ptr(), 37)
        check(con_fcb[24] == DEV_CON && con_fcb[33] == 2 && con_fcb[32] == 2 && con_fcb[12] == 0, 266)
        var prn_fcb: [u8; 37] = [0; 37]
        prn_fcb[1] = 80; prn_fcb[2] = 82; prn_fcb[3] = 78; prn_fcb[4] = 32
        prn_fcb[5] = 32; prn_fcb[6] = 32; prn_fcb[7] = 32; prn_fcb[8] = 32
        prn_fcb[9] = 84; prn_fcb[10] = 88; prn_fcb[11] = 84
        check(device_id(prn_fcb.as_mut_ptr().offset(1)) == DEV_PRN, 310)
        check(fcb_open(0, prn_fcb.as_mut_ptr()) == 0 && prn_fcb[24] == DEV_PRN, 311)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0, 312)
        const prn_aux_before = AUX_OUT_LEN
        const prn_con_before = CON_OUT_LEN
        PRN_OUT_LEN = 0
        // READDEV treats PRN as immediate EOF. Repeated sequential reads
        // leave the 128-byte DTA and FCB cursor untouched, and do not call
        // a disk, console, AUX, or printer endpoint.
        i = 0
        while i < 130 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x6F00 + i) as! isize), 0xCC); i = i + 1 }
        prn_fcb[12] = 0x34; prn_fcb[13] = 0x02; prn_fcb[32] = 0x7E
        var prn_read: u8 = 0
        while prn_read < 3 {
            check(fcb_read_seq_far(0, prn_fcb.as_mut_ptr(), 0, 0x6F01) == 1, 333)
            check(prn_fcb[24] == DEV_PRN && prn_fcb[12] == 0x34 && prn_fcb[13] == 0x02 && prn_fcb[32] == 0x7E, 334)
            check(FAR_MEMORY[0x6F00] == 0xCC && FAR_MEMORY[0x6F81] == 0xCC, 335)
            i = 0
            while i < 128 { check(FAR_MEMORY[(0x6F01 + i) as usize] == 0xCC, 336); i = i + 1 }
            prn_read = prn_read + 1
        }
        prn_fcb[33] = 0x7E; prn_fcb[34] = 0; prn_fcb[35] = 0; prn_fcb[36] = 0
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK27_DS = 0; BLOCK27_DX = 0x6900; BLOCK27_CX = 2
        DMA_SEG = 0; DMA_OFF = 0x6F01
        fcb_read_random_block27()
        check_block(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 180, BLOCK27_STATUS, BLOCK27_ACTUAL)
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN, 184)
        check(prn_fcb[12] == 0 && prn_fcb[13] == 0 && prn_fcb[32] == 0x7E, 185)
        check(prn_fcb[33] == 0x7E && prn_fcb[34] == 0 && prn_fcb[35] == 0, 186)
        check_block(FAR_MEMORY[0x6F00] == 0xCC && FAR_MEMORY[0x6F81] == 0xCC, 182, BLOCK27_STATUS, BLOCK27_ACTUAL)
        i = 0
        while i < 128 { check_block(FAR_MEMORY[(0x6F01 + i) as usize] == 0xCC, 183, BLOCK27_STATUS, BLOCK27_ACTUAL); i = i + 1 }
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before && PRN_OUT_LEN == 0, 341)
        // AH=21h on the same opened PRN FCB returns EOF at RR 127 and 128.
        // Then AH=22h writes records without resetting between read and write;
        // PRN emits TAB as a raw byte and excludes Ctrl-Z and later bytes.
        var prn_rr: u16 = 127
        while prn_rr < 129 {
            prn_fcb[12] = 0xEE; prn_fcb[13] = 0xDD; prn_fcb[32] = 0xAA
            prn_fcb[33] = prn_rr as! u8; prn_fcb[34] = (prn_rr >> 8) as! u8
            prn_fcb[35] = 0; prn_fcb[36] = 0
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7000), 0xA5)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7081), 0x5A)
            i = 0
            while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7001 + i) as! isize), 0xCC); i = i + 1 }
            far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
            RND_DS = 0; RND_DX = 0x6900; RND_FN = 0x21
            DMA_SEG = 0; DMA_OFF = 0x7001
            rnd_work()
            check(RND_STATUS == 1, 342)
            far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
            check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == prn_rr as! u8 && prn_fcb[34] == 0 && prn_fcb[35] == 0 && prn_fcb[36] == 0, 343)
            check(prn_fcb[32] == (prn_rr % 128) as! u8 && prn_fcb[12] == (prn_rr / 128) as! u8 && prn_fcb[13] == 0, 344)
            check(FAR_MEMORY[0x7000] == 0xA5 && FAR_MEMORY[0x7081] == 0x5A, 345)
            i = 0
            while i < 128 { check(FAR_MEMORY[(0x7001 + i) as usize] == 0xCC, 346); i = i + 1 }
            i = 0
            while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7001 + i) as! isize), 0x58); i = i + 1 }
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7001), 0x41)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7002), 0x09)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7003), 0x42)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7004), 0x1A)
            std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7005), 0x59)
            far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
            RND_FN = 0x22; PRN_OUT_LEN = 0
            rnd_work()
            check(RND_STATUS == 0 && PRN_OUT_LEN == 3, 347)
            check(PRN_OUTBUF[0] == 0x41 && PRN_OUTBUF[1] == 0x09 && PRN_OUTBUF[2] == 0x42, 348)
            far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
            check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == prn_rr as! u8 && prn_fcb[34] == 0 && prn_fcb[35] == 0 && prn_fcb[36] == 0, 349)
            check(prn_fcb[32] == (prn_rr % 128) as! u8 && prn_fcb[12] == (prn_rr / 128) as! u8 && prn_fcb[13] == 0, 350)
            check(FAR_MEMORY[0x7000] == 0xA5 && FAR_MEMORY[0x7081] == 0x5A, 351)
            check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 352)
            prn_rr = prn_rr + 1
        }
        // The same opened PRN FCB proceeds into the existing write cases below.
        prn_fcb[12] = 0; prn_fcb[13] = 0; prn_fcb[32] = 0
        prn_fcb[33] = 0; prn_fcb[34] = 0; prn_fcb[35] = 0; prn_fcb[36] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6FFF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7080), 0x5A)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7000 + i) as! isize), (i % 23 + 0x41) as! u8); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7001), 0x09)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7003), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7004), 0x58)
        PRN_OUT_LEN = 0
        check(fcb_write_seq_far(0, prn_fcb.as_mut_ptr(), 0, 0x7000) == 0, 313)
        check(PRN_OUT_LEN == 3 && PRN_OUTBUF[0] == 0x41 && PRN_OUTBUF[1] == 0x09 && PRN_OUTBUF[2] == 0x43, 314)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[32] == 1 && prn_fcb[12] == 0, 315)
        check(CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 316)
        check(FAR_MEMORY[0x6FFF] == 0xA5 && FAR_MEMORY[0x7080] == 0x5A, 317)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7000 + i) as! isize), (i % 31 + 0x30) as! u8); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7002), 0x09)
        PRN_OUT_LEN = 0
        check(fcb_write_seq_far(0, prn_fcb.as_mut_ptr(), 0, 0x7000) == 0, 318)
        check(PRN_OUT_LEN == 128 && PRN_OUTBUF[2] == 0x09 && PRN_OUTBUF[127] == ((127 % 31 + 0x30) as! u8), 319)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[32] == 2 && prn_fcb[12] == 0, 320)
        check(CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 321)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x71FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7380), 0x5A)
        i = 0
        while i < 384 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7200 + i) as! isize), (i % 29 + 0x40) as! u8); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7201), 0x09)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7280), 0x1A)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7281), 0x58)
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 3
        DMA_SEG = 0; DMA_OFF = 0x7200; PRN_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 3 && PRN_OUT_LEN == 128, 222, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(PRN_OUTBUF[0] == 0x40 && PRN_OUTBUF[1] == 0x09 && PRN_OUTBUF[127] == ((127 % 29 + 0x40) as! u8), 323)
        i = 0
        while i < 128 {
            const expected = if i == 1 { 0x09 } else { (i % 29 + 0x40) as! u8 }
            check(PRN_OUTBUF[i as usize] == expected, 267)
            i = i + 1
        }
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == 3 && prn_fcb[32] == 3 && prn_fcb[12] == 0, 324)
        check(CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 325)
        check(FAR_MEMORY[0x71FF] == 0xA5 && FAR_MEMORY[0x7380] == 0x5A, 326)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x73FF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7480), 0x5A)
        i = 0
        while i < 128 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7400 + i) as! isize), (i % 17 + 0x50) as! u8); i = i + 1 }
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7402), 0x09)
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 1
        DMA_SEG = 0; DMA_OFF = 0x7400; PRN_OUT_LEN = 0
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1 && PRN_OUT_LEN == 128, 227, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(PRN_OUTBUF[0] == 0x50 && PRN_OUTBUF[2] == 0x09 && PRN_OUTBUF[127] == ((127 % 17 + 0x50) as! u8), 328)
        i = 0
        while i < 128 {
            const expected = if i == 2 { 0x09 } else { (i % 17 + 0x50) as! u8 }
            check(PRN_OUTBUF[i as usize] == expected, 268)
            i = i + 1
        }
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == 4 && prn_fcb[32] == 4 && prn_fcb[12] == 0, 329)
        check(CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 330)
        check(FAR_MEMORY[0x73FF] == 0xA5 && FAR_MEMORY[0x7480] == 0x5A, 331)

        // PRN block writes follow SETUP's whole-record DMA trim, then
        // emit raw bytes through LISTOUT without CON/AUX side effects.
        prn_fcb[14] = 4; prn_fcb[15] = 0
        prn_fcb[33] = 127; prn_fcb[34] = 0; prn_fcb[35] = 0; prn_fcb[36] = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFB), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFC), 0xA6)
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        i = 0
        while i < 3 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0xFFFD + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 2
        DMA_SEG = 0; DMA_OFF = 0xFFFD; PRN_OUT_LEN = 0
        const prn_disk_reads = DISK_READS; const prn_disk_writes = DISK_WRITES
        const prn_fat_loads = FAT_LOADS; const prn_dir_reads = DIR_READS
        const prn_aux_requests = AUX_REQUESTS; const prn_con_writes = CONSOLE_WRITES
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0 && PRN_OUT_LEN == 0, 384, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == 0 && prn_fcb[34] == 0 && prn_fcb[35] == 0 && prn_fcb[36] == 0, 385)
        check(prn_fcb[32] == 0 && prn_fcb[12] == 0 && prn_fcb[13] == 0 && prn_fcb[14] == 4 && prn_fcb[15] == 0, 386)
        prn_fcb[33] = 127
        check(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 0xA6 && FAR_MEMORY[0] == 0x5A && FAR_MEMORY[0xFFFD] == 0xCC && FAR_MEMORY[0xFFFE] == 0xCC && FAR_MEMORY[0xFFFF] == 0xCC, 387)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0xFFFC + i) as! isize), [65, 9, 66, 9][i as usize]); i = i + 1 }
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 2; DMA_OFF = 0xFFFC
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1 && PRN_OUT_LEN == 4, 388, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(PRN_OUTBUF[0] == 65 && PRN_OUTBUF[1] == 9 && PRN_OUTBUF[2] == 66 && PRN_OUTBUF[3] == 9, 389)
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == 128 && prn_fcb[34] == 0 && prn_fcb[35] == 0 && prn_fcb[36] == 0, 390)
        check(prn_fcb[32] == 0 && prn_fcb[12] == 1 && prn_fcb[13] == 0 && prn_fcb[14] == 4 && prn_fcb[15] == 0, 391)
        check(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0] == 0x5A, 392)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0x7000 + i) as! isize), [67, 9, 68, 9][i as usize]); i = i + 1 }
        far_copy_to_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 1
        DMA_OFF = 0x7000
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1 && PRN_OUT_LEN == 8, 393, BLOCK28_STATUS, BLOCK28_ACTUAL)
        check(PRN_OUTBUF[4] == 67 && PRN_OUTBUF[5] == 9 && PRN_OUTBUF[6] == 68 && PRN_OUTBUF[7] == 9, 394)
        far_copy_from_seg(0, 0x6900, prn_fcb.as_mut_ptr(), 37)
        check(prn_fcb[24] == DEV_PRN && prn_fcb[33] == 129 && prn_fcb[34] == 0 && prn_fcb[35] == 0 && prn_fcb[36] == 0, 395)
        check(prn_fcb[32] == 1 && prn_fcb[12] == 1 && prn_fcb[13] == 0 && prn_fcb[14] == 4 && prn_fcb[15] == 0, 396)
        check(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0] == 0x5A, 397)
        check(CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before && AUX_REQUESTS == prn_aux_requests && CONSOLE_WRITES == prn_con_writes, 398)
        check(DISK_READS == prn_disk_reads && DISK_WRITES == prn_disk_writes && FAT_LOADS == prn_fat_loads && DIR_READS == prn_dir_reads, 399)
        check(DISK_READS == 0 && DISK_WRITES == 0 && FAT_LOADS == 0 && DIR_READS == 0 && CON_OUT_LEN == prn_con_before && AUX_OUT_LEN == prn_aux_before, 332)

        // CON AH=28h must trim at the DMA boundary before WRTCON/OUT. A
        // no-room request has no output side effects; a partial transfer
        // retains the FCB cursor for a safe-DMA retry and tab expansion.
        var con_write_fcb: [u8; 37] = [0; 37]
        con_write_fcb[1] = 67; con_write_fcb[2] = 79; con_write_fcb[3] = 78; con_write_fcb[4] = 32
        con_write_fcb[5] = 32; con_write_fcb[6] = 32; con_write_fcb[7] = 32; con_write_fcb[8] = 32
        con_write_fcb[9] = 84; con_write_fcb[10] = 88; con_write_fcb[11] = 84
        check(fcb_open(0, con_write_fcb.as_mut_ptr()) == 0 && con_write_fcb[24] == DEV_CON, 365)
        con_write_fcb[14] = 4; con_write_fcb[15] = 0
        con_write_fcb[24] = 0xBF
        con_write_fcb[33] = 127; con_write_fcb[34] = 0; con_write_fcb[35] = 0; con_write_fcb[36] = 0
        PFLAG = 1; CARPOS = 5; CON_OUT_LEN = 0; PRN_OUT_LEN = 0; CONSOLE_WRITES = 0
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFB), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0xFFFC), 0xA6)
        std.ptr.write(FAR_MEMORY.as_mut_ptr(), 0x5A)
        i = 0
        while i < 3 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0xFFFD + i) as! isize), 0xCC); i = i + 1 }
        far_copy_to_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 2
        DMA_SEG = 0; DMA_OFF = 0xFFFD
        const con_disk_reads = DISK_READS; const con_disk_writes = DISK_WRITES
        const con_fat_loads = FAT_LOADS; const con_dir_reads = DIR_READS; const con_aux_requests = AUX_REQUESTS
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 366, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        check(con_write_fcb[24] == 0xBF && con_write_fcb[33] == 0 && con_write_fcb[34] == 0 && con_write_fcb[35] == 0 && con_write_fcb[36] == 0, 367)
        check(con_write_fcb[32] == 0 && con_write_fcb[12] == 0 && con_write_fcb[13] == 0 && con_write_fcb[14] == 4 && con_write_fcb[15] == 0, 368)
        con_write_fcb[33] = 127
        check(CON_OUT_LEN == 0 && PRN_OUT_LEN == 0 && CONSOLE_WRITES == 0 && CARPOS == 5, 369)
        check(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0xFFFC] == 0xA6 && FAR_MEMORY[0] == 0x5A && FAR_MEMORY[0xFFFD] == 0xCC && FAR_MEMORY[0xFFFE] == 0xCC && FAR_MEMORY[0xFFFF] == 0xCC, 370)
        i = 0
        while i < 4 { std.ptr.write(FAR_MEMORY.as_mut_ptr().offset((0xFFFC + i) as! isize), [65, 66, 67, 68][i as usize]); i = i + 1 }
        far_copy_to_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 2
        DMA_OFF = 0xFFFC
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1, 371, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        check(con_write_fcb[24] == 0xBF && con_write_fcb[33] == 128 && con_write_fcb[34] == 0 && con_write_fcb[35] == 0 && con_write_fcb[36] == 0, 372)
        check(con_write_fcb[32] == 0 && con_write_fcb[12] == 1 && con_write_fcb[13] == 0 && con_write_fcb[14] == 4 && con_write_fcb[15] == 0, 373)
        check(CON_OUT_LEN == 4 && CON_OUTBUF[0] == 65 && CON_OUTBUF[1] == 66 && CON_OUTBUF[2] == 67 && CON_OUTBUF[3] == 68, 374)
        check(PRN_OUT_LEN == 4 && PRN_OUTBUF[0] == 65 && PRN_OUTBUF[1] == 66 && PRN_OUTBUF[2] == 67 && PRN_OUTBUF[3] == 68 && CARPOS == 9, 375)
        check(FAR_MEMORY[0xFFFB] == 0xA5 && FAR_MEMORY[0] == 0x5A, 376)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x6FFF), 0xA5)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7000), 9)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7001), 90)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7002), 67)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7003), 68)
        std.ptr.write(FAR_MEMORY.as_mut_ptr().offset(0x7004), 0x5A)
        far_copy_to_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        BLOCK28_DS = 0; BLOCK28_DX = 0x6900; BLOCK28_CX = 1
        DMA_OFF = 0x7000
        fcb_write_random_block28()
        check_block(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1, 377, BLOCK28_STATUS, BLOCK28_ACTUAL)
        far_copy_from_seg(0, 0x6900, con_write_fcb.as_mut_ptr(), 37)
        check(con_write_fcb[24] == 0xBF && con_write_fcb[33] == 129 && con_write_fcb[34] == 0 && con_write_fcb[35] == 0 && con_write_fcb[36] == 0, 378)
        check(con_write_fcb[32] == 1 && con_write_fcb[12] == 1 && con_write_fcb[13] == 0 && con_write_fcb[14] == 4 && con_write_fcb[15] == 0, 379)
        check(CON_OUT_LEN == 14 && CON_OUTBUF[4] == 32 && CON_OUTBUF[5] == 32 && CON_OUTBUF[6] == 32 && CON_OUTBUF[7] == 32 && CON_OUTBUF[8] == 32 && CON_OUTBUF[9] == 32 && CON_OUTBUF[10] == 32 && CON_OUTBUF[11] == 90 && CON_OUTBUF[12] == 67 && CON_OUTBUF[13] == 68, 380)
        check(PRN_OUT_LEN == 14 && PRN_OUTBUF[4] == 32 && PRN_OUTBUF[5] == 32 && PRN_OUTBUF[6] == 32 && PRN_OUTBUF[7] == 32 && PRN_OUTBUF[8] == 32 && PRN_OUTBUF[9] == 32 && PRN_OUTBUF[10] == 32 && PRN_OUTBUF[11] == 90 && PRN_OUTBUF[12] == 67 && PRN_OUTBUF[13] == 68 && CARPOS == 19, 381)
        check(FAR_MEMORY[0x6FFF] == 0xA5 && FAR_MEMORY[0x7004] == 0x5A, 382)
        check(DISK_READS == con_disk_reads && DISK_WRITES == con_disk_writes && FAT_LOADS == con_fat_loads && DIR_READS == con_dir_reads && AUX_REQUESTS == con_aux_requests, 383)
        PFLAG = 0
        stop_at(DEV_CON, 2047); stop_at(DEV_CON, 2048)
        stop_at(DEV_PRN, 2047); stop_at(DEV_PRN, 2048)
        stop_at(DEV_AUX, 2047); stop_at(DEV_AUX, 2048)
        print("PASS: NUL/AUX/CON/PRN FCB routing, DMA bounds, CON echo, counts, cursors and guards")
    }
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
