#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch="${TMPDIR:?}/dos125"
work="${ASM_MAIN_HOST_WORK:-$scratch/asm-main-host-volume-integration-20261228}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM main host evidence: %s\n' "$work"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"

awk '
    entry {
        print
        entry_depth += gsub(/\{/, "{")
        entry_depth -= gsub(/\}/, "}")
        if (entry_depth == 0) entry=0
        next
    }
    skip {
        depth += gsub(/\{/, "{")
        depth -= gsub(/\}/, "}")
        if (depth == 0) skip=0
        next
    }
    /^@unchecked$/ { annotation=$0; next }
    /^fn main\(/ {
        print "@unchecked"
        print "fn guest_main() {"
        entry=1
        entry_depth=1
        next
    }
    /^fn / {
        excluded = $0 ~ /^fn (interrupt21|con_out|print_str|print_crlf|set_dta|fcb_call|fcb_open|parse29)\(/
        if (excluded) {
            annotation=""
            depth = gsub(/\{/, "{") - gsub(/\}/, "}")
            skip = depth > 0
            next
        }
        if (annotation != "") print annotation
        annotation=""
        print
        next
    }
    !skip { if (annotation != "") { print annotation; annotation="" }; print }
' "$source" | sed -e 's/const base = (0 as usize) as \*mut u8/const base = PSP.as_mut_ptr()/' \
    -e 's/std.x86.get_ds()/(0 as u16)/g' \
    -e 's/std.x86.far_copy_from_seg(/asm_far_from_seg(/g' \
    -e 's/std.x86.far_copy_to_seg(/asm_far_to_seg(/g' >"$work/harness.and"

extract_functions() {
    source=$1
    shift
    awk -v wanted=" $* " '
        /^fn [[:alnum:]_]+\(/ {
            name = $2; sub(/\(.*/, "", name)
            keep = index(wanted, " " name " ") != 0
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth = opens - closes
            if (keep) print
            next
        }
        depth > 0 {
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth += opens - closes
            if (keep) print
        }
    ' "$source"
}
. "$script_dir/host-transfer.sh"

cat >>"$work/harness.and" <<'EOF'

const DEV_AUX: u8 = 0xFE
const DEV_CON: u8 = 0xFF
static mut DIRDIRTY: u8 = 0
static mut DIRDRV: u8 = 0
static mut DIRSECNUM: u16 = 0
static mut PSP: [u8; 65536] = [0; 65536]
static mut HEX_OUT: [u8; 4096] = [0; 4096]
static mut HEX_LEN: u16 = 0
static mut PRN_OUT: [u8; 4096] = [0; 4096]
static mut PRN_LEN: u16 = 0
static mut PRINTER_OUT: [u8; 4096] = [0; 4096]
static mut PRINTER_LEN: u16 = 0
static mut INPUT_BYTES: [u8; 2048] = [0; 2048]
static mut INPUT_LEN: u16 = 0
static mut INPUT_FAIL: u8 = 0
static mut DISK: [u8; 66048] = [0; 66048]
static mut LARGE_VOLUME: u8 = 0
static mut DRIVE_DISK: [u8; 245760] = [0; 245760]
static mut DRIVE_FATMEDIA: [u8; 6144] = [0; 6144]
static mut DRIVE_DIRMEDIA: [u8; 3072] = [0; 3072]
static mut MULTI_VOLUME: u8 = 0
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut CON_CTRLZ: bool = false
static mut BLOCK28_DS: u16 = 0
static mut BLOCK28_DX: u16 = 0
static mut BLOCK28_CX: u16 = 0
static mut BLOCK27_DS: u16 = 0
static mut BLOCK27_DX: u16 = 0
static mut BLOCK27_CX: u16 = 0
static mut BLOCK27_STATUS: u8 = 0
static mut BLOCK27_ACTUAL: u16 = 0
static mut DMA_SEG: u16 = 0
static mut DMA_OFF: u16 = 0
static mut USER_SS: u16 = 0
static mut USER_BP: u16 = 0
static mut BLOCK28_STATUS: u8 = 0
static mut BLOCK28_ACTUAL: u16 = 0
static mut DEVICE_BLOCK_WRITE: bool = false
static mut DEVICE_BLOCK_STOPPED: bool = false
static mut SECTBUF: [u8; 512] = [0; 512]
static mut DIRMEDIA: [u8; 512] = [0; 512]
static mut READ_SECTORS: [u16; 256] = [0; 256]
static mut READ_DRIVES: [u8; 256] = [0; 256]
static mut READ_COUNT: u16 = 0
static mut FAT_READ_SECTORS: [u16; 256] = [0; 256]
static mut FAT_READ_COUNT: u16 = 0
static mut FAT_WRITE_SECTORS: [u16; 64] = [0; 64]
static mut FAT_WRITE_COUNT: u16 = 0
static mut LAST_RECORD: u8 = 0
static mut FATIMG: [u8; 512] = [0; 512]
static mut FATMEDIA: [u8; 1024] = [0; 1024]
static mut FCBDATA: [u8; 3002] = [0; 3002]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut OPEN15_DS: u16 = 0
static mut OPEN15_DX: u16 = 0
static mut OPEN15_STATUS: u8 = 0
static mut FCBSEQ_DS: u16 = 0
static mut FCBSEQ_DX: u16 = 0
static mut FCBSEQ_FN: u16 = 0
static mut FCBSEQ_STATUS: u8 = 0
static mut FATDRV: u8 = 0
static mut COM_PSP: u16 = 0
static mut FATDIRTY0: u8 = 0
static mut FATDIRTY1: u8 = 0
static mut FATDIRTY2: u8 = 0
static mut FATDIRTY3: u8 = 0
static mut BUFDIRTY: u8 = 0
static mut BUFSECDRV: u8 = 0
static mut BUFSECNUM: u16 = 0
static mut WRITE_COUNT: u16 = 0
static mut DRIVE_WRITE0: u16 = 0
static mut DRIVE_WRITE1: u16 = 0
static mut DRIVE_WRITE2: u16 = 0
static mut DRIVE_WRITE3: u16 = 0
static mut DRIVE_WRITE4: u16 = 0
static mut OUTPUT_WRITE_ACTIVE: u8 = 0
static mut OUTPUT_CREATE_ACTIVE: u8 = 0
static mut CREATE_COUNT: u16 = 0
static mut CLOSE_COUNT: u16 = 0
static mut OPEN_COUNT: u16 = 0
static mut OPEN_DRIVE: u8 = 0
static mut OPEN_NAME: [u8; 8] = [0; 8]
static mut OPEN_EXT: [u8; 3] = [0; 3]
static mut CREATE_DRIVES: [u8; 2] = [0; 2]
static mut CREATE_STATUSES: [u8; 2] = [0; 2]
static mut DELETE_DRIVES: [u8; 2] = [0; 2]
static mut CREATE_ERROR_SEEN: u8 = 0
static mut CREATE_NAMES: [u8; 16] = [0; 16]
static mut CREATE_EXTS: [u8; 6] = [0; 6]
static mut FAIL_CLOSE: u8 = 0
static mut DISK_FULL: u8 = 0
static mut FAILED_WRITE_COUNT: u16 = 0
static mut WRITE_ERROR_SEEN: u8 = 0
static mut OUTPUT_WRITE_CALLS: u16 = 0
static mut POST_FAILURE_WRITE_COUNT: u16 = 0
static mut FIRST_FAILURE_STATUS: u8 = 0
static mut FIRST_FAILURE_FILE: u8 = 0
static mut PREDELETE_HEX_CLUSTER: u16 = 0
static mut PREDELETE_HEX_SIZE: u32 = 0
static mut PREDELETE_HEX_NAME_OK: u8 = 0
static mut PREDELETE_PRN_CLUSTER: u16 = 0
static mut PREDELETE_PRN_SIZE: u32 = 0
static mut PREDELETE_PRN_NAME_OK: u8 = 0
static mut BCD_PREDELETE_HEX_SIZE: u32 = 0
static mut BCD_PREDELETE_PRN_SIZE: u32 = 0
static mut BCD_PREDELETE_HEX_CLUSTER: u16 = 0
static mut BCD_PREDELETE_PRN_CLUSTER: u16 = 0
static mut BCD_PREDELETE_HEX_NAME_OK: u8 = 0
static mut BCD_PREDELETE_PRN_NAME_OK: u8 = 0
static mut BCD_PREDELETE_PRN_DATA_OK: u8 = 0
static mut PREFAIL_DELETE_COUNT: u16 = 0
static mut CLEANUP_DELETE_COUNT: u16 = 0
static mut DELETE_COUNT: u16 = 0
static mut DELETE_BEFORE_CLOSE: u8 = 0
static mut DELETED_HEX_AFTER_CLOSE: u8 = 0
static mut DELETED_PRN_AFTER_CLOSE: u8 = 0
static mut FCB_OP_TRACE: [u8; 8] = [0; 8]
static mut FCB_OP_TRACE_LEN: u8 = 0
static mut FCB_OP_TRACE_ACTIVE: u8 = 0
static mut FULL_CD_FAT_BEFORE: [u8; 2048] = [0; 2048]
static mut PREFAIL_FAT: [u8; 512] = [0; 512]
static mut CLEANUP_ORDER: [u8; 8] = [0; 8]
static mut CLEANUP_ORDER_LEN: u8 = 0
static mut CONSOLE: [u8; 4096] = [0; 4096]
static mut CONSOLE_LEN: u16 = 0
static mut SUMMARY: u8 = 0
static mut NOFILE_SEEN: u8 = 0
static mut DIRSECT: [u8; 512] = [0; 512]
static mut OPEN_ENTRY: u16 = 0xFFFF
static mut OPEN_ENT: [u8; 32] = [0; 32]
static mut SOURCE_OVERRIDE: u8 = 0
static mut READBACK_OPEN: u8 = 0
static mut KEEP_VOLUME: u8 = 0
static mut SELECTOR_ONLY: u8 = 0
static mut LASTENT: u16 = 0
struct Intpack { gs: u16, fs: u16, es: u16, ds: u16, di: u16, si: u16, bp: u16, sp: u16, bx: u16, dx: u16, cx: u16, ax: u16, ip: u16, cs: u16, flags: u32 }
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut TEST_DPB0: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 0, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 0, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 0, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut TEST_DPB1: Dpb = Dpb { devnum: 0, drvnum: 1, secsize: 0, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 0, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 0, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut TEST_DPB2: Dpb = Dpb { devnum: 0, drvnum: 2, secsize: 0, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 0, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 0, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut TEST_DPB3: Dpb = Dpb { devnum: 0, drvnum: 3, secsize: 0, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 0, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 0, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut FATSEEN0: u8 = 0
static mut FATSEEN1: u8 = 0
static mut FATSEEN2: u8 = 0
static mut FATSEEN3: u8 = 0
static mut FATMEDIA0: u8 = 0
static mut FATMEDIA1: u8 = 0
static mut FATMEDIA2: u8 = 0
static mut FATMEDIA3: u8 = 0
const ERR_RETRY: u8 = 1

fn fatal_error(_drv: u8, _class: u8, _lba: u16, _code: u16) -> u8 { 0xFF }
@unchecked
fn search_dpb(drv: u8) -> *mut Dpb { get_dpb(drv) }
@unchecked
fn park_fat() { unsafe { FATDRV = 0xFF } }
fn fetch_fat(_drv: u8) {}
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb {
    unsafe {
        const dpb = if drv == 0 { std.ptr.addr_of_mut(mut TEST_DPB0) } else if drv == 1 { std.ptr.addr_of_mut(mut TEST_DPB1) } else if drv == 2 { std.ptr.addr_of_mut(mut TEST_DPB2) } else if drv == 3 { std.ptr.addr_of_mut(mut TEST_DPB3) } else { return 0 as *mut Dpb }
        if (*dpb).secsize == 0 {
            (*dpb).devnum = drv
            (*dpb).drvnum = drv
            (*dpb).secsize = 512
            (*dpb).clumask = 0
            (*dpb).clushft = 0
            (*dpb).firfat = 10
            (*dpb).fatcnt = 2
            (*dpb).maxent = 16
            (*dpb).firrec = 20
            (*dpb).maxclus = 80
            (*dpb).fatsiz = 1
            (*dpb).firdir = 4
            (*dpb).fat = 0
            (*dpb).spt = 8
            (*dpb).heads = 1
            (*dpb).sectors = 100
        }
        dpb
    }
}
static mut CURRENT_DRIVE: u8 = 0
@unchecked
fn get_current_drive() -> u8 { unsafe { CURRENT_DRIVE } }
@unchecked
fn off(p: *mut u8) -> u16 {
    if p == std.ptr.addr_of_mut(mut TEST_DPB0) as *mut u8 { 0x1000 } else if p == std.ptr.addr_of_mut(mut TEST_DPB1) as *mut u8 { 0x1020 } else if p == std.ptr.addr_of_mut(mut TEST_DPB2) as *mut u8 { 0x1040 } else { 0x1060 }
}
@unchecked
fn read_dir_sector(drv: u8, sec: u16) -> u8 {
    if sec != 4 { return 1 }
    unsafe {
        if DIRDIRTY != 0 && DIRDRV == drv && DIRSECNUM == sec { return 0 }
        const flush_status = flush_dir()
        if flush_status != 0 { return flush_status }
        var i: u16 = 0
        while i < 512 {
            const byte = if MULTI_VOLUME != 0 { DRIVE_DIRMEDIA[(drv as! usize * 512 + i as! usize) as usize] } else { DIRMEDIA[i as usize] }
            std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), byte)
            i = i + 1
        }
    }
    0
}
@unchecked
fn interrupt21(ax: u16, _bx: u16, _cx: u16, dx: u16, _si: u16, _di: u16) -> u16 {
    unsafe {
        if ax == 0x0500 {
            std.ptr.write(PRINTER_OUT.as_mut_ptr().offset(PRINTER_LEN as! isize), dx as! u8)
            PRINTER_LEN = PRINTER_LEN + 1
        }
    }
    0
}
@unchecked
fn con_out(c: u8) {
    unsafe {
        std.ptr.write(CONSOLE.as_mut_ptr().offset(CONSOLE_LEN as! isize), c)
        CONSOLE_LEN = CONSOLE_LEN + 1
    }
}
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if p == MSG_COMPLETE.as_mut_ptr() { SUMMARY = 1 }
        if p == MSG_NOFILE.as_mut_ptr() { NOFILE_SEEN = 1 }
        if p == MSG_CREATE.as_mut_ptr() {
            CREATE_ERROR_SEEN = 1
            const message = "Cannot create output file$"
            var i: u16 = 0
            while i < 25 { con_out(std.ptr.read(message.as_ptr().offset(i as! isize))); i = i + 1 }
        }
        if p == ERR_UNDEF.as_mut_ptr() {
            const message = "Undefined label"
            var i: u16 = 0
            while i < 15 { con_out(std.ptr.read(message.as_ptr().offset(i as! isize))); i = i + 1 }
        }
        if p == MSG_WRITE.as_mut_ptr() {
            WRITE_ERROR_SEEN = 1
            const message = "Error writing output$"
            var i: u16 = 0
            while i < 20 { con_out(std.ptr.read(message.as_ptr().offset(i as! isize))); i = i + 1 }
        }
    }
}
@unchecked
fn device_id(_name: *mut u8) -> u8 { 0 }
@unchecked
fn open_device(_fcb: *mut u8, _id: u8) {}
@unchecked
fn read_device(_id: u8, _dta: *mut u8, _len: u16) -> (u16, bool) { (0, false) }
@unchecked
fn open_ent(drv: u8, fcb: *mut u8, ent: u16) -> u8 {
    unsafe {
        if READBACK_OPEN != 0 || OUTPUT_CREATE_ACTIVE != 0 { return kernel_open_ent(drv, fcb, ent) }
        if KEEP_VOLUME != 0 {
            const status = kernel_open_ent(drv, fcb, ent)
            if status == 0 { INPUT_LEN = (std.ptr.read(fcb.offset(16)) as! u16) | ((std.ptr.read(fcb.offset(17)) as! u16) << 8) }
            return status
        }
        OPEN_ENTRY = ent
        OPEN_DRIVE = std.ptr.read(fcb)
        var i: u8 = 0
        while i < 8 { std.ptr.write(OPEN_NAME.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((1 + i) as! isize))); i = i + 1 }
        i = 0
        while i < 3 { std.ptr.write(OPEN_EXT.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((9 + i) as! isize))); i = i + 1 }
        if SOURCE_OVERRIDE == 0 {
            var source = "ORG 100H\r\nSTART: DB 01H,02H\r\nEND\r\n".as_ptr()
            if ent == 2 { source = "ORG 100H\r\nSTART: DB 0A5H,05AH\r\nEND\r\n".as_ptr() }
            var len: u16 = 0
            while std.ptr.read(source.offset(len as! isize)) != 0 {
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(len as! isize), std.ptr.read(source.offset(len as! isize)))
                len = len + 1
            }
            INPUT_LEN = len
        }
        var i: u16 = 0
        while i < 256 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 40960 { std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), 0xA5); i = i + 1 }
        BUFSECDRV = 0xFF
        // Synthetic FAT12 chain: 2 -> 5 -> 7 -> EOC. Packed entries 2 and 5
        // exercise both parity paths; intervening sectors remain decoys.
        std.ptr.write(FATIMG.as_mut_ptr(), 0xF0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(1), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(2), 0xFF)
        std.ptr.write(FATIMG.as_mut_ptr().offset(3), 5)
        std.ptr.write(FATIMG.as_mut_ptr().offset(4), 0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(7), 0x70)
        std.ptr.write(FATIMG.as_mut_ptr().offset(8), 0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(10), 0xF0)
        std.ptr.write(FATIMG.as_mut_ptr().offset(11), 0xFF)
        if DISK_FULL == 1 {
            var cluster: u16 = 6
            while cluster <= 80 {
                if cluster != 6 && cluster != 7 && (cluster < 8 || cluster > 15) {
                    fat_set(FATIMG.as_mut_ptr(), cluster, 0xFFF)
                }
                cluster = cluster + 1
            }
        } else if DISK_FULL == 2 {
            var cluster: u16 = 3
            while cluster <= 80 {
                if cluster != 3 && cluster != 4 && cluster != 5 && cluster != 7 {
                    fat_set(FATIMG.as_mut_ptr(), cluster, 0xFFF)
                }
                cluster = cluster + 1
            }
        }
        i = 0
        while i < 256 { std.ptr.write(FATMEDIA.as_mut_ptr().offset(i as! isize), FATIMG[i as usize]); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(FATMEDIA.as_mut_ptr().offset((512 + i) as! isize), FATIMG[i as usize]); i = i + 1 }
        const source_entry = DIRMEDIA.as_mut_ptr().offset(32)
        std.ptr.write(source_entry.offset(11), 0x20)
        std.ptr.write(source_entry.offset(26), 2); std.ptr.write(source_entry.offset(27), 0)
        std.ptr.write(source_entry.offset(28), INPUT_LEN as! u8); std.ptr.write(source_entry.offset(29), (INPUT_LEN >> 8) as! u8)
        if DISK_FULL != 0 {
            const unrelated = DIRMEDIA.as_mut_ptr()
            std.ptr.write(unrelated, 85); std.ptr.write(unrelated.offset(1), 78); std.ptr.write(unrelated.offset(2), 82); std.ptr.write(unrelated.offset(3), 76); std.ptr.write(unrelated.offset(4), 84); std.ptr.write(unrelated.offset(5), 32); std.ptr.write(unrelated.offset(6), 32); std.ptr.write(unrelated.offset(7), 32); std.ptr.write(unrelated.offset(8), 84); std.ptr.write(unrelated.offset(9), 88); std.ptr.write(unrelated.offset(10), 84)
            std.ptr.write(unrelated.offset(11), 0x20)
            std.ptr.write(unrelated.offset(26), 18); std.ptr.write(unrelated.offset(27), 0)
            std.ptr.write(unrelated.offset(28), 1); std.ptr.write(unrelated.offset(29), 0)
        }
        var cluster: u16 = 2
        var offset: u16 = 0
        i = 0
        while i < INPUT_LEN {
            const sector = cluster_sector(get_dpb(0), cluster)
            std.ptr.write(DISK.as_mut_ptr().offset(((sector - 20) * 512 + offset) as! isize), INPUT_BYTES[i as usize])
            i = i + 1
            offset = offset + 1
            if offset == 512 && i < INPUT_LEN {
                cluster = fat_get(FATIMG.as_mut_ptr(), cluster)
                offset = 0
            }
        }
        READ_COUNT = 0
        std.ptr.write(fcb.offset(14), 0)
        std.ptr.write(fcb.offset(15), 4)
        std.ptr.write(fcb.offset(16), INPUT_LEN as! u8)
        std.ptr.write(fcb.offset(17), (INPUT_LEN >> 8) as! u8)
        std.ptr.write(fcb.offset(18), 0)
        std.ptr.write(fcb.offset(19), 0)
        std.ptr.write(fcb.offset(25), 2)
        std.ptr.write(fcb.offset(27), 2)
        std.ptr.write(fcb.offset(26), 0)
        FATDRV = 0
    }
    0
}
@unchecked
fn critical_error(_drv: u8, _lba: u16, _writing: bool, _status: u8) -> u8 { 0xFF }
@unchecked
fn try_read_lba(drv: u8, lba: u16, count: u8, buf: *mut u8) -> (u8, u16) {
    unsafe {
        var i: u8 = 0
        while i < count {
            const sector = lba + i as! u16
            if FAT_READ_COUNT >= 256 { print("FAIL FAT read trace overflow"); std.process.exit(250) }
            std.ptr.write(FAT_READ_SECTORS.as_mut_ptr().offset(FAT_READ_COUNT as! isize), sector)
            FAT_READ_COUNT = FAT_READ_COUNT + 1
            var j: u16 = 0
            while j < 512 {
                const byte = if MULTI_VOLUME != 0 { DRIVE_FATMEDIA[(drv as! usize * 1024 + (sector - 10) as! usize * 512 + j as! usize)] } else { FATMEDIA[((sector - 10) * 512 + j) as usize] }
                std.ptr.write(buf.offset(((i as! u16) * 512 + j) as! isize), byte)
                j = j + 1
            }
            i = i + 1
        }
    }
    (0, 0)
}
@unchecked
fn date16() -> u32 { 0 }
@unchecked
fn write_device(_id: u8, _buf: *mut u8, _count: u16) -> u8 { 0 }
fn drop_changed_disk(_drv: u8) {}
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
fn disk_read_lba(drv: u8, lba: u16, count: u16, dst: *mut u8) -> u8 {
    unsafe {
        if count == 1 && lba >= 10 && lba < 12 {
            var i: u16 = 0
            while i < 512 {
                const byte = if MULTI_VOLUME != 0 { DRIVE_FATMEDIA[(drv as! usize * 1024 + (lba - 10) as! usize * 512 + i as! usize) as usize] } else { FATMEDIA[((lba - 10) * 512 + i) as usize] }
                std.ptr.write(dst.offset(i as! isize), byte)
                i = i + 1
            }
            return 0
        }
        if count != 1 || lba < 20 || (LARGE_VOLUME == 0 && lba >= 100) || (LARGE_VOLUME != 0 && lba >= 149) { return 1 }
        if OUTPUT_WRITE_ACTIVE == 0 {
            if READ_COUNT >= 256 { print("FAIL data read trace overflow"); std.process.exit(250) }
            std.ptr.write(READ_SECTORS.as_mut_ptr().offset(READ_COUNT as! isize), lba)
            std.ptr.write(READ_DRIVES.as_mut_ptr().offset(READ_COUNT as! isize), drv)
            READ_COUNT = READ_COUNT + 1
        }
        var i: u16 = 0
        while i < 512 {
            const byte = if MULTI_VOLUME != 0 { DRIVE_DISK[(drv as! usize * 40960 + (lba - 20) as! usize * 512 + i as! usize) as usize] } else { DISK[(lba - 20) as! usize * 512 + i as! usize] }
            std.ptr.write(dst.offset(i as! isize), byte)
            i = i + 1
        }
    }
    0
}
@unchecked
fn disk_write_lba(drv: u8, lba: u16, count: u16, src: *mut u8) -> u8 {
    unsafe {
        if drv >= 4 || count != 1 { return 1 }
        if lba == 4 {
            var i: u16 = 0
            while i < 512 {
                if MULTI_VOLUME != 0 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset((drv as! usize * 512 + i as! usize) as! isize), std.ptr.read(src.offset(i as! isize))) }
                else { std.ptr.write(DIRMEDIA.as_mut_ptr().offset(i as! isize), std.ptr.read(src.offset(i as! isize))) }
                i = i + 1
            }
            WRITE_COUNT = WRITE_COUNT + 1
            if drv == 0 { DRIVE_WRITE0 = DRIVE_WRITE0 + 1 } else if drv == 1 { DRIVE_WRITE1 = DRIVE_WRITE1 + 1 } else if drv == 2 { DRIVE_WRITE2 = DRIVE_WRITE2 + 1 } else if drv == 3 { DRIVE_WRITE3 = DRIVE_WRITE3 + 1 } else { DRIVE_WRITE4 = DRIVE_WRITE4 + 1 }
            return 0
        }
        if lba >= 10 && lba < 12 {
            if FAT_WRITE_COUNT >= 64 { print("FAIL FAT write trace overflow"); std.process.exit(250) }
            std.ptr.write(FAT_WRITE_SECTORS.as_mut_ptr().offset(FAT_WRITE_COUNT as! isize), lba)
            FAT_WRITE_COUNT = FAT_WRITE_COUNT + 1
            var i: u16 = 0
            while i < 512 {
                if MULTI_VOLUME != 0 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((drv as! usize * 1024 + (lba - 10) as! usize * 512 + i as! usize) as! isize), std.ptr.read(src.offset(i as! isize))) }
                else { std.ptr.write(FATMEDIA.as_mut_ptr().offset(((lba - 10) * 512 + i) as! isize), std.ptr.read(src.offset(i as! isize))) }
                i = i + 1
            }
            WRITE_COUNT = WRITE_COUNT + 1
            if drv == 0 { DRIVE_WRITE0 = DRIVE_WRITE0 + 1 } else if drv == 1 { DRIVE_WRITE1 = DRIVE_WRITE1 + 1 } else if drv == 2 { DRIVE_WRITE2 = DRIVE_WRITE2 + 1 } else if drv == 3 { DRIVE_WRITE3 = DRIVE_WRITE3 + 1 } else { DRIVE_WRITE4 = DRIVE_WRITE4 + 1 }
            return 0
        }
        if lba < 20 || (LARGE_VOLUME == 0 && lba >= 100) || (LARGE_VOLUME != 0 && lba >= 149) { return 1 }
        var i: u16 = 0
        while i < 512 {
            if MULTI_VOLUME != 0 { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((drv as! usize * 40960 + (lba - 20) as! usize * 512 + i as! usize) as! isize), std.ptr.read(src.offset(i as! isize))) }
            else { std.ptr.write(DISK.as_mut_ptr().offset(((lba - 20) as! usize * 512 + i as! usize) as! isize), std.ptr.read(src.offset(i as! isize))) }
            i = i + 1
        }
        WRITE_COUNT = WRITE_COUNT + 1
        if drv == 0 { DRIVE_WRITE0 = DRIVE_WRITE0 + 1 } else if drv == 1 { DRIVE_WRITE1 = DRIVE_WRITE1 + 1 } else if drv == 2 { DRIVE_WRITE2 = DRIVE_WRITE2 + 1 } else if drv == 3 { DRIVE_WRITE3 = DRIVE_WRITE3 + 1 } else { DRIVE_WRITE4 = DRIVE_WRITE4 + 1 }
    }
    0
}
@unchecked
fn fcb_open(fcb: *mut u8) -> u8 {
    unsafe {
        OPEN_COUNT = OPEN_COUNT + 1
        OPEN_DRIVE = std.ptr.read(fcb)
        var i: u8 = 0
        while i < 8 { std.ptr.write(OPEN_NAME.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((i + 1) as! isize))); i = i + 1 }
        i = 0
        while i < 3 { std.ptr.write(OPEN_EXT.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((i + 9) as! isize))); i = i + 1 }
        const drive = std.ptr.read(fcb)
        return kernel_fcb_open(if drive == 0 { 0 } else { drive - 1 }, fcb)
    }
}
@unchecked
fn print_crlf() { con_out(13); con_out(10) }
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        if FCB_OP_TRACE_ACTIVE != 0 && (ah == 0x10 || ah == 0x13) {
            if FCB_OP_TRACE_LEN >= 8 { print("FAIL FCB operation trace overflow"); std.process.exit(250) }
            const file_id = if fcb == IN_FCB.as_mut_ptr() { 1 } else if fcb == HEX_FCB.as_mut_ptr() { 2 } else if fcb == PRN_FCB.as_mut_ptr() { 3 } else { 0 }
            const op_id = if ah == 0x10 { file_id } else { file_id + 3 }
            std.ptr.write(FCB_OP_TRACE.as_mut_ptr().offset(FCB_OP_TRACE_LEN as! isize), op_id)
            FCB_OP_TRACE_LEN = FCB_OP_TRACE_LEN + 1
        }
        if ah == 0x14 {
            if INPUT_FAIL != 0 { return 0xFF }
            const drive = std.ptr.read(fcb)
            const index = if drive == 0 { 0 } else { drive - 1 }
            const status = fcb_read_seq_far(index, fcb, 0, 0)
            LAST_RECORD = std.ptr.read(fcb.offset(32))
            return status
        }
        if ah == 0x16 {
            const slot = CREATE_COUNT
            if slot >= 2 { print("FAIL create trace overflow"); std.process.exit(250) }
            std.ptr.write(CREATE_DRIVES.as_mut_ptr().offset(slot as! isize), std.ptr.read(fcb))
            var i: u8 = 0
            while i < 8 { std.ptr.write(CREATE_NAMES.as_mut_ptr().offset((slot * 8 + i as u16) as! isize), std.ptr.read(fcb.offset((1 + i) as! isize))); i = i + 1 }
            i = 0
            while i < 3 { std.ptr.write(CREATE_EXTS.as_mut_ptr().offset((slot * 3 + i as u16) as! isize), std.ptr.read(fcb.offset((9 + i) as! isize))); i = i + 1 }
            CREATE_COUNT = CREATE_COUNT + 1
            if SELECTOR_ONLY != 0 { return 0 }
            const drive = std.ptr.read(fcb)
            OUTPUT_CREATE_ACTIVE = 1
            const status = kernel_fcb_create(if drive == 0 { 0 } else { drive - 1 }, fcb, 0)
            OUTPUT_CREATE_ACTIVE = 0
            std.ptr.write(CREATE_STATUSES.as_mut_ptr().offset(slot as! isize), status)
            return status
        }
        if ah == 0x15 {
            OUTPUT_WRITE_CALLS = OUTPUT_WRITE_CALLS + 1
            if FAILED_WRITE_COUNT != 0 { POST_FAILURE_WRITE_COUNT = POST_FAILURE_WRITE_COUNT + 1 }
            std.ptr.write(DTA.as_mut_ptr(), OUTB[0])
            OUTPUT_WRITE_ACTIVE = 1
            const drive = std.ptr.read(fcb)
            const status = if SELECTOR_ONLY != 0 { 0 } else { fcb_write_seq_far(if drive == 0 { 0 } else { drive - 1 }, fcb, 0, 0) }
            OUTPUT_WRITE_ACTIVE = 0
            if status != 0 {
                FAILED_WRITE_COUNT = FAILED_WRITE_COUNT + 1
                if FAILED_WRITE_COUNT == 1 {
                    FIRST_FAILURE_STATUS = status
                    FIRST_FAILURE_FILE = if fcb == HEX_FCB.as_mut_ptr() { 1 } else { 2 }
                    var snapshot: u16 = 0
                    while snapshot < 512 {
                        std.ptr.write(PREFAIL_FAT.as_mut_ptr().offset(snapshot as! isize), FATIMG[snapshot as usize])
                        snapshot = snapshot + 1
                    }
                }
                return status
            }
            if fcb == HEX_FCB.as_mut_ptr() {
                std.ptr.write(HEX_OUT.as_mut_ptr().offset(HEX_LEN as! isize), OUTB[0])
                HEX_LEN = HEX_LEN + 1
            } else {
                std.ptr.write(PRN_OUT.as_mut_ptr().offset(PRN_LEN as! isize), OUTB[0])
                PRN_LEN = PRN_LEN + 1
            }
            return 0
        }
        if ah == 0x10 {
            CLOSE_COUNT = CLOSE_COUNT + 1
            if FAILED_WRITE_COUNT != 0 && fcb == HEX_FCB.as_mut_ptr() {
                std.ptr.write(CLEANUP_ORDER.as_mut_ptr().offset(CLEANUP_ORDER_LEN as! isize), 1)
                CLEANUP_ORDER_LEN = CLEANUP_ORDER_LEN + 1
            }
            if FAILED_WRITE_COUNT != 0 && fcb == PRN_FCB.as_mut_ptr() {
                std.ptr.write(CLEANUP_ORDER.as_mut_ptr().offset(CLEANUP_ORDER_LEN as! isize), 2)
                CLEANUP_ORDER_LEN = CLEANUP_ORDER_LEN + 1
            }
            if FAIL_CLOSE != 0 { return 0xFF }
            if SELECTOR_ONLY != 0 { return 0 }
            const drive = std.ptr.read(fcb)
            return fcb_close(if drive == 0 { 0 } else { drive - 1 }, fcb)
        }
        if ah == 0x13 {
            if DELETE_COUNT < 2 { std.ptr.write(DELETE_DRIVES.as_mut_ptr().offset(DELETE_COUNT as! isize), std.ptr.read(fcb)) }
            DELETE_COUNT = DELETE_COUNT + 1
            if FAILED_WRITE_COUNT == 0 {
                PREFAIL_DELETE_COUNT = PREFAIL_DELETE_COUNT + 1
            } else {
                if CLEANUP_DELETE_COUNT == 0 {
                    const delete_dir = if MULTI_VOLUME != 0 { DRIVE_DIRMEDIA.as_mut_ptr().offset(1024) } else { DIRMEDIA.as_mut_ptr() }
                    var slot: u16 = 0
                    while slot < 16 {
                        const entry = delete_dir.offset((slot * 32) as! isize)
                        const is_hex = if MULTI_VOLUME != 0 { std.ptr.read(entry) == 77 && std.ptr.read(entry.offset(1)) == 73 && std.ptr.read(entry.offset(2)) == 88 && std.ptr.read(entry.offset(3)) == 69 && std.ptr.read(entry.offset(4)) == 68 && std.ptr.read(entry.offset(8)) == 72 && std.ptr.read(entry.offset(9)) == 69 && std.ptr.read(entry.offset(10)) == 88 } else { std.ptr.read(entry) == 84 && std.ptr.read(entry.offset(1)) == 69 && std.ptr.read(entry.offset(2)) == 83 && std.ptr.read(entry.offset(3)) == 84 && std.ptr.read(entry.offset(8)) == 72 && std.ptr.read(entry.offset(9)) == 69 && std.ptr.read(entry.offset(10)) == 88 }
                        const is_prn = if MULTI_VOLUME != 0 { std.ptr.read(entry) == 77 && std.ptr.read(entry.offset(1)) == 73 && std.ptr.read(entry.offset(2)) == 88 && std.ptr.read(entry.offset(3)) == 69 && std.ptr.read(entry.offset(4)) == 68 && std.ptr.read(entry.offset(8)) == 80 && std.ptr.read(entry.offset(9)) == 82 && std.ptr.read(entry.offset(10)) == 78 } else { std.ptr.read(entry) == 84 && std.ptr.read(entry.offset(1)) == 69 && std.ptr.read(entry.offset(2)) == 83 && std.ptr.read(entry.offset(3)) == 84 && std.ptr.read(entry.offset(8)) == 80 && std.ptr.read(entry.offset(9)) == 82 && std.ptr.read(entry.offset(10)) == 78 }
                        if is_hex {
                            PREDELETE_HEX_NAME_OK = 1
                            PREDELETE_HEX_CLUSTER = (std.ptr.read(entry.offset(26)) as! u16) | ((std.ptr.read(entry.offset(27)) as! u16) << 8)
                            PREDELETE_HEX_SIZE = (std.ptr.read(entry.offset(28)) as! u32) | ((std.ptr.read(entry.offset(29)) as! u32) << 8) | ((std.ptr.read(entry.offset(30)) as! u32) << 16) | ((std.ptr.read(entry.offset(31)) as! u32) << 24)
                            if MULTI_VOLUME != 0 { BCD_PREDELETE_HEX_NAME_OK = 1; BCD_PREDELETE_HEX_CLUSTER = PREDELETE_HEX_CLUSTER; BCD_PREDELETE_HEX_SIZE = PREDELETE_HEX_SIZE }
                        }
                        if is_prn {
                            PREDELETE_PRN_NAME_OK = 1
                            PREDELETE_PRN_CLUSTER = (std.ptr.read(entry.offset(26)) as! u16) | ((std.ptr.read(entry.offset(27)) as! u16) << 8)
                            PREDELETE_PRN_SIZE = (std.ptr.read(entry.offset(28)) as! u32) | ((std.ptr.read(entry.offset(29)) as! u32) << 8) | ((std.ptr.read(entry.offset(30)) as! u32) << 16) | ((std.ptr.read(entry.offset(31)) as! u32) << 24)
                            if MULTI_VOLUME != 0 { BCD_PREDELETE_PRN_NAME_OK = 1; BCD_PREDELETE_PRN_CLUSTER = PREDELETE_PRN_CLUSTER; BCD_PREDELETE_PRN_SIZE = PREDELETE_PRN_SIZE }
                        }
                        slot = slot + 1
                    }
                }
                CLEANUP_DELETE_COUNT = CLEANUP_DELETE_COUNT + 1
                if CLOSE_COUNT != 3 { DELETE_BEFORE_CLOSE = 1 }
                if fcb == HEX_FCB.as_mut_ptr() {
                    DELETED_HEX_AFTER_CLOSE = 1
                    if MULTI_VOLUME != 0 {
                        const d_dir = DRIVE_DIRMEDIA.as_mut_ptr().offset(1536)
                        var d_slot: u16 = 0
                        while d_slot < 16 {
                            const entry = d_dir.offset((d_slot * 32) as! isize)
                            const is_prn = std.ptr.read(entry) == 77 && std.ptr.read(entry.offset(1)) == 73 && std.ptr.read(entry.offset(2)) == 88 && std.ptr.read(entry.offset(3)) == 69 && std.ptr.read(entry.offset(4)) == 68 && std.ptr.read(entry.offset(8)) == 80 && std.ptr.read(entry.offset(9)) == 82 && std.ptr.read(entry.offset(10)) == 78
                            if is_prn {
                                BCD_PREDELETE_PRN_NAME_OK = 1
                                BCD_PREDELETE_PRN_CLUSTER = (std.ptr.read(entry.offset(26)) as! u16) | ((std.ptr.read(entry.offset(27)) as! u16) << 8)
                                BCD_PREDELETE_PRN_SIZE = (std.ptr.read(entry.offset(28)) as! u32) | ((std.ptr.read(entry.offset(29)) as! u32) << 8) | ((std.ptr.read(entry.offset(30)) as! u32) << 16) | ((std.ptr.read(entry.offset(31)) as! u32) << 24)
                                if BCD_PREDELETE_PRN_SIZE <= 512 && BCD_PREDELETE_PRN_CLUSTER >= 2 {
                                    BCD_PREDELETE_PRN_DATA_OK = 1
                                    var data_byte: u16 = 0
                                    const data_sector = cluster_sector(get_dpb(3), BCD_PREDELETE_PRN_CLUSTER)
                                    while data_byte < BCD_PREDELETE_PRN_SIZE as! u16 {
                                        const disk_offset = 122880 as! usize + ((data_sector - 20) as! usize) * 512 + data_byte as! usize
                                        if DRIVE_DISK[disk_offset] != PRN_OUT[data_byte as usize] { BCD_PREDELETE_PRN_DATA_OK = 0 }
                                        data_byte = data_byte + 1
                                    }
                                }
                            }
                            d_slot = d_slot + 1
                        }
                    }
                    std.ptr.write(CLEANUP_ORDER.as_mut_ptr().offset(CLEANUP_ORDER_LEN as! isize), 3)
                    CLEANUP_ORDER_LEN = CLEANUP_ORDER_LEN + 1
                }
                if fcb == PRN_FCB.as_mut_ptr() {
                    DELETED_PRN_AFTER_CLOSE = 1
                    std.ptr.write(CLEANUP_ORDER.as_mut_ptr().offset(CLEANUP_ORDER_LEN as! isize), 4)
                    CLEANUP_ORDER_LEN = CLEANUP_ORDER_LEN + 1
                }
            }
            const drive = std.ptr.read(fcb)
            return kernel_fcb_delete(if drive == 0 { 0 } else { drive - 1 }, fcb, 0)
        }
    }
    0
}

EOF

# Reuse the kernel AH=29 parser and segmented-memory adapters.
awk '/^static mut PARSE29_DS:/ { copy=1 } copy { print } /^static mut PARSE29_FCB:/ { exit }' "$kernel_source" >>"$work/harness.and"
extract_functions "$kernel_source" parse29 parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse \
    | sed -e 's/^fn parse29(/fn kernel_parse29(/' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

// The assembler keeps its source one segment above DS and reads the
// memory top from PSP:2.
static mut SRCBUF: [u8; 28672] = [0; 28672]
@unchecked
fn asm_far_from_seg(seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe {
            const byte: u8 = if seg != 0 { SRCBUF[(off + i) as usize] } else if off + i == 3 { 0xA0 } else { 0 }
            std.ptr.write(dst.offset(i as! isize), byte)
        }
        i = i + 1
    }
}
@unchecked
fn asm_far_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe { std.ptr.write(SRCBUF.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }
        i = i + 1
    }
}

static mut NUMDRV: u8 = 4
@unchecked
fn drive_count() -> u8 { unsafe { NUMDRV } }
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe {
            const byte = if off < 1024 { DTA[(off + i) as usize] } else { PSP[(off + i) as usize] }
            std.ptr.write(dst.offset(i as! isize), byte)
        }
        i = i + 1
    }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe {
            if off < 1024 {
                std.ptr.write(DTA.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize)))
            } else {
                std.ptr.write(PSP.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize)))
            }
        }
        i = i + 1
    }
}
@unchecked
fn parse29(input: *mut u8, fcb: *mut u8) -> Parse29Result {
    unsafe {
        var i: u16 = 0
        while i < 128 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(input.offset(i as! isize)))
            i = i + 1
        }
        i = 0
        while i < 16 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x2000 + i) as! isize), std.ptr.read(fcb.offset(i as! isize)))
            i = i + 1
        }
        PARSE29_DS = 0
        PARSE29_ES = 0
        PARSE29_SI = 0x1000
        PARSE29_DI = 0x2000
        PARSE29_AL = 1
        kernel_parse29()
        far_copy_to_seg(0, PARSE29_DI, PARSE29_FCB.as_mut_ptr(), 16)
        i = 0
        while i < 16 {
            std.ptr.write(fcb.offset(i as! isize), PARSE29_FCB[i as usize])
            i = i + 1
        }
        Parse29Result { code: PARSE29_RESULT, si: PARSE29_POS - 0x1000 }
    }
}

@unchecked
fn set_entry(slot: u16, first: u8, name: [u8; 11]) {
    unsafe {
        const base = slot * 32
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(base as! isize), first)
        var i: u16 = 1
        while i < 11 { std.ptr.write(DIRMEDIA.as_mut_ptr().offset((base + i) as! isize), name[i as usize]); i = i + 1 }
    }
}

fn check(value: bool, code: u16) { if !value { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn reset() {
    unsafe {
        var dpb_index: u8 = 0
        while dpb_index < 4 {
            const dpb = get_dpb(dpb_index)
            (*dpb).devnum = dpb_index
            (*dpb).drvnum = dpb_index
            (*dpb).secsize = 512
            (*dpb).clushft = 0
            (*dpb).firfat = 10
            (*dpb).fatcnt = 2
            (*dpb).maxent = 16
            (*dpb).firrec = 20
            (*dpb).maxclus = 80
            (*dpb).fatsiz = 1
            (*dpb).firdir = 4
            dpb_index = dpb_index + 1
        }
        var z: u16 = 0
        while z < 512 { std.ptr.write(DIRMEDIA.as_mut_ptr().offset(z as! isize), 0); z = z + 1 }
        set_entry(0, 0xE5, [84,69,83,84,32,32,32,32,65,83,77])
        set_entry(1, 0x54, [84,69,83,84,32,32,32,32,65,83,77])
        set_entry(2, 0x54, [84,69,83,84,49,50,51,52,65,83,77])
        set_entry(3, 0x54, [84,69,83,84,32,32,32,32,84,88,84])
        set_entry(4, 0x4D, [77,73,88,69,68,32,32,32,65,83,77])
        set_entry(5, 0x4F, [79,84,72,69,82,32,32,32,84,88,84])
        set_entry(7, 0xE5, [84,69,83,84,32,32,32,32,84,88,84])
        OPEN_ENTRY = 0xFFFF
        SOURCE_OVERRIDE = 0
        HEX_LEN = 0
        PRN_LEN = 0
        PRINTER_LEN = 0
        INPUT_FAIL = 0
        CREATE_COUNT = 0
        std.ptr.write(CREATE_STATUSES.as_mut_ptr(), 0)
        std.ptr.write(CREATE_STATUSES.as_mut_ptr().offset(1), 0)
        std.ptr.write(DELETE_DRIVES.as_mut_ptr(), 0)
        std.ptr.write(DELETE_DRIVES.as_mut_ptr().offset(1), 0)
        CREATE_ERROR_SEEN = 0
        CLOSE_COUNT = 0

        WRITE_COUNT = 0
        FAILED_WRITE_COUNT = 0
        OUTPUT_WRITE_CALLS = 0
        POST_FAILURE_WRITE_COUNT = 0
        FIRST_FAILURE_STATUS = 0
        FIRST_FAILURE_FILE = 0
        PREFAIL_DELETE_COUNT = 0
        CLEANUP_DELETE_COUNT = 0
        DELETE_COUNT = 0
        DELETE_BEFORE_CLOSE = 0
        DELETED_HEX_AFTER_CLOSE = 0
        DELETED_PRN_AFTER_CLOSE = 0
        CLEANUP_ORDER_LEN = 0
        var cleanup_i: u8 = 0
        while cleanup_i < 8 { std.ptr.write(CLEANUP_ORDER.as_mut_ptr().offset(cleanup_i as! isize), 0); cleanup_i = cleanup_i + 1 }
        var snapshot_i: u16 = 0
        while snapshot_i < 512 { std.ptr.write(PREFAIL_FAT.as_mut_ptr().offset(snapshot_i as! isize), 0); snapshot_i = snapshot_i + 1 }
        WRITE_ERROR_SEEN = 0
        OUTPUT_WRITE_ACTIVE = 0
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        OPEN_COUNT = 0
        OPEN_DRIVE = 0
        FAIL_CLOSE = 0
        CONSOLE_LEN = 0
        SUMMARY = 0
        NOFILE_SEEN = 0
        var p: u16 = 0
        while p < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x80 + p) as! isize), 0); p = p + 1 }
        const tail = "TEST.ASM"
        std.ptr.write(PSP.as_mut_ptr().offset(0x80), 8)
        p = 0
        while p < 8 { std.ptr.write(PSP.as_mut_ptr().offset((0x81 + p) as! isize), std.ptr.read(tail.as_ptr().offset(p as! isize))); p = p + 1 }
        INPUT_LEN = 36
        const text = "ORG 100H\r\nSTART: DB 01H,02H\r\nEND\r\n"
        var i: u16 = 0
        while i < INPUT_LEN {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(i as! isize), std.ptr.read(text.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        HEX_ENABLED = 1
        PRN_MODE = 1
        SYM_REQUEST = 0
        ERR_COUNT = 0
    }
}
fn set_tail(text: *mut u8, len: u8) {
    unsafe {
        var i: u16 = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x80 + i) as! isize), 0); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x80), len)
        i = 0
        while i < len as! u16 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x81 + i) as! isize), std.ptr.read(text.offset(i as! isize)))
            i = i + 1
        }
    }
}
fn verify_volume_file(drive: u8, name: *mut u8, ext: *mut u8, expected: *mut u8, len: u16, code: u16) {
    unsafe {
        var fcb: [u8; 37] = [0; 37]
        fcb[0] = drive
        var i: u8 = 0
        while i < 8 { fcb[(i + 1) as usize] = std.ptr.read(name.offset(i as! isize)); i = i + 1 }
        i = 0
        while i < 3 { fcb[(i + 9) as usize] = std.ptr.read(ext.offset(i as! isize)); i = i + 1 }
        const index = drive - 1
        check(kernel_fcb_open(index, fcb.as_mut_ptr()) == 0, code)
        var pos: u16 = 0
        var status: u8 = 0
        while pos < len {
            status = fcb_read_seq_far(index, fcb.as_mut_ptr(), 0, 0)
            var i: u16 = 0
            const count = if len - pos < 128 { len - pos } else { 128 }
            while i < count {
                check(DTA[i as usize] == std.ptr.read(expected.offset((pos + i) as! isize)), code)
                i = i + 1
            }
            pos = pos + count
            check(status == 0 || status == 3, code)
        }
        check(status == 3, code)
    }
}
fn main() {
    unsafe {
        var full_i: u16 = 0
        reset()
        guest_main()
        const expected_hex = ":020100000102FA\r\n:0000000000\r\n"
        var expected_len: u16 = 0
        while std.ptr.read(expected_hex.as_ptr().offset(expected_len as! isize)) != 0 { expected_len = expected_len + 1 }
        check(HEX_LEN == expected_len + 1 && HEX_OUT[expected_len as usize] == 0x1A, 1)
        var i: u16 = 0
        while i < expected_len {
            check(HEX_OUT[i as usize] == std.ptr.read(expected_hex.as_ptr().offset(i as! isize)), 2)
            i = i + 1
        }
        const expected_prn = "\r\n\r\nError Count = 0000\r\n"
        var prn_len: u16 = 0
        while std.ptr.read(expected_prn.as_ptr().offset(prn_len as! isize)) != 0 { prn_len = prn_len + 1 }
        check(PRN_LEN >= prn_len + 1 && PRN_OUT[(PRN_LEN - 1) as usize] == 0x1A, 3)
        i = 0
        while i < prn_len {
            check(PRN_OUT[(PRN_LEN - prn_len - 1 + i) as usize] == std.ptr.read(expected_prn.as_ptr().offset(i as! isize)), 4)
            i = i + 1
        }
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && OPEN_COUNT == 1 && ERR_COUNT == 0 && SUMMARY == 1, 5)
        check(OPEN_DRIVE == 0 && OPEN_NAME[0] == 84 && OPEN_NAME[1] == 69 && OPEN_NAME[2] == 83 && OPEN_NAME[3] == 84 && OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 6)
        check(CREATE_DRIVES[0] == 0 && CREATE_DRIVES[1] == 0, 7)
        check(CREATE_NAMES[0] == 84 && CREATE_NAMES[1] == 69 && CREATE_NAMES[2] == 83 && CREATE_NAMES[3] == 84 && CREATE_NAMES[8] == 84 && CREATE_NAMES[9] == 69 && CREATE_NAMES[10] == 83 && CREATE_NAMES[11] == 84, 8)

        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 9)
        check(HEX_FCB[16] == HEX_LEN as! u8 && HEX_FCB[17] == (HEX_LEN >> 8) as! u8, 63)
        check(PRN_FCB[16] == PRN_LEN as! u8 && PRN_FCB[17] == (PRN_LEN >> 8) as! u8, 64)
        check(HEX_FCB[25] == 4 && PRN_FCB[25] == 3, 65)
        check(HEX_FCB[25] != PRN_FCB[25], 66)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 70)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 4) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 6) == 0, 71)
        const fat_copy0 = FATMEDIA.as_mut_ptr()
        const fat_copy1 = FATMEDIA.as_mut_ptr().offset(512)

        check(fat_get(fat_copy0, 2) == 5 && fat_get(fat_copy0, 5) == 7 && fat_get(fat_copy0, 7) == 0xFFF, 88)
        check(fat_get(fat_copy1, 2) == 5 && fat_get(fat_copy1, 5) == 7 && fat_get(fat_copy1, 7) == 0xFFF, 89)
        check(fat_get(fat_copy0, 3) == 0xFFF && fat_get(fat_copy0, 4) == 0xFFF && fat_get(fat_copy1, 3) == 0xFFF && fat_get(fat_copy1, 4) == 0xFFF, 90)
        // One OPEN and two CREATEs, each reading the FAT once in FINDNAME.
        check(FAT_READ_COUNT == 3, 91)
        check(FAT_READ_SECTORS[0] == 10 && FAT_READ_SECTORS[1] == 10 && FAT_READ_SECTORS[2] == 10, 91)
        check(FAT_WRITE_COUNT == 2 && FAT_WRITE_SECTORS[0] == 10 && FAT_WRITE_SECTORS[1] == 11, 94)
        check(WRITE_COUNT == 12 && BUFDIRTY == 0, 67)
        const hex_entry = DIRMEDIA.as_mut_ptr()
        const prn_entry = DIRMEDIA.as_mut_ptr().offset(6 * 32)
        check(std.ptr.read(hex_entry) == 84 && std.ptr.read(hex_entry.offset(1)) == 69 && std.ptr.read(hex_entry.offset(2)) == 83 && std.ptr.read(hex_entry.offset(3)) == 84 && std.ptr.read(hex_entry.offset(8)) == 72 && std.ptr.read(hex_entry.offset(9)) == 69 && std.ptr.read(hex_entry.offset(10)) == 88, 72)
        check(std.ptr.read(prn_entry) == 84 && std.ptr.read(prn_entry.offset(1)) == 69 && std.ptr.read(prn_entry.offset(2)) == 83 && std.ptr.read(prn_entry.offset(3)) == 84 && std.ptr.read(prn_entry.offset(8)) == 80 && std.ptr.read(prn_entry.offset(9)) == 82 && std.ptr.read(prn_entry.offset(10)) == 78, 73)
        check(std.ptr.read(hex_entry.offset(26)) == HEX_FCB[25] && std.ptr.read(hex_entry.offset(27)) == HEX_FCB[26], 74)
        check(std.ptr.read(prn_entry.offset(26)) == PRN_FCB[25] && std.ptr.read(prn_entry.offset(27)) == PRN_FCB[26], 75)
        check(std.ptr.read(hex_entry.offset(28)) == HEX_LEN as! u8 && std.ptr.read(hex_entry.offset(29)) == (HEX_LEN >> 8) as! u8 && std.ptr.read(hex_entry.offset(30)) == 0 && std.ptr.read(hex_entry.offset(31)) == 0, 76)
        check(std.ptr.read(prn_entry.offset(28)) == PRN_LEN as! u8 && std.ptr.read(prn_entry.offset(29)) == (PRN_LEN >> 8) as! u8 && std.ptr.read(prn_entry.offset(30)) == 0 && std.ptr.read(prn_entry.offset(31)) == 0, 77)
        var hex_sector = cluster_sector(get_dpb(0), HEX_FCB[25] as! u16)
        i = 0
        while i < HEX_LEN { check(DISK[((hex_sector - 20) * 512 + i) as usize] == HEX_OUT[i as usize], 68); i = i + 1 }
        var prn_sector = cluster_sector(get_dpb(0), PRN_FCB[25] as! u16)
        i = 0
        while i < PRN_LEN { check(DISK[((prn_sector - 20) * 512 + i) as usize] == PRN_OUT[i as usize], 69); i = i + 1 }

        // Drop every in-memory copy before reopening through production load_fat.
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 2048 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 32 { std.ptr.write(OPEN_ENT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        FAT_READ_COUNT = 0
        i = 0
        while i < 37 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(HEX_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(HEX_FCB.as_mut_ptr().offset(4), 84)
        i = 5
        while i < 9 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(i as! isize), 32); i = i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(9), 72); std.ptr.write(HEX_FCB.as_mut_ptr().offset(10), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(11), 88)
        READBACK_OPEN = 1
        check(kernel_fcb_open(0, HEX_FCB.as_mut_ptr()) == 0, 78)
        check(FATDRV == 0 && FAT_READ_COUNT == 1 && FAT_READ_SECTORS[0] == 10, 92)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 4) == 0xFFF, 93)
        check(HEX_FCB[25] == std.ptr.read(hex_entry.offset(26)) && HEX_FCB[26] == std.ptr.read(hex_entry.offset(27)), 79)
        check(fcb_read_seq_far(0, HEX_FCB.as_mut_ptr(), 0, 0) == 3, 80)
        i = 0
        while i < HEX_LEN { check(DTA[i as usize] == HEX_OUT[i as usize], 81); i = i + 1 }

        i = 0
        while i < 37 { std.ptr.write(PRN_FCB.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(PRN_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(PRN_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(PRN_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(PRN_FCB.as_mut_ptr().offset(4), 84)
        i = 5
        while i < 9 { std.ptr.write(PRN_FCB.as_mut_ptr().offset(i as! isize), 32); i = i + 1 }
        std.ptr.write(PRN_FCB.as_mut_ptr().offset(9), 80); std.ptr.write(PRN_FCB.as_mut_ptr().offset(10), 82); std.ptr.write(PRN_FCB.as_mut_ptr().offset(11), 78)
        check(kernel_fcb_open(0, PRN_FCB.as_mut_ptr()) == 0, 82)
        check(PRN_FCB[25] == std.ptr.read(prn_entry.offset(26)) && PRN_FCB[26] == std.ptr.read(prn_entry.offset(27)), 83)
        check(PRN_LEN > 128 && fcb_read_seq_far(0, PRN_FCB.as_mut_ptr(), 0, 0) == 0, 84)
        i = 0
        while i < 128 { check(DTA[i as usize] == PRN_OUT[i as usize], 85); i = i + 1 }
        check(fcb_read_seq_far(0, PRN_FCB.as_mut_ptr(), 0, 0) == 3, 86)
        i = 0
        while i < PRN_LEN - 128 { check(DTA[i as usize] == PRN_OUT[(128 + i) as usize], 87); i = i + 1 }
        READBACK_OPEN = 0
        println("Directory close/readback HEX bytes: {HEX_LEN}; PRN bytes: {PRN_LEN}; clusters: {HEX_FCB[25]}, {PRN_FCB[25]}; sector writes: {WRITE_COUNT}; FAT writes: {FAT_WRITE_SECTORS[0]}, {FAT_WRITE_SECTORS[1]}; FAT reload: {FAT_READ_SECTORS[0]}")

        reset()
        SOURCE_OVERRIDE = 1
        INPUT_LEN = 0
        while INPUT_LEN < 127 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), 32)
            INPUT_LEN = INPUT_LEN + 1
        }
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(127), 13)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(128), 10)
        INPUT_LEN = 129
        const split_source = "ORG 100H\r\nDB 01H\r\nEND\r\n"
        var j: u16 = 0
        while std.ptr.read(split_source.as_ptr().offset(j as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + j) as! isize), std.ptr.read(split_source.as_ptr().offset(j as! isize)))
            j = j + 1
        }
        INPUT_LEN = INPUT_LEN + j
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), 26)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 1) as! isize), 68)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 2) as! isize), 66)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 3) as! isize), 32)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 4) as! isize), 48)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 5) as! isize), 50)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 6) as! isize), 72)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 7) as! isize), 13)
        std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + 8) as! isize), 10)
        INPUT_LEN = INPUT_LEN + 9
        guest_main()
        const split_expected = ":0101000001FD\r\n:0000000000\r\n"
        var split_len: u16 = 0
        while std.ptr.read(split_expected.as_ptr().offset(split_len as! isize)) != 0 { split_len = split_len + 1 }
        check(HEX_LEN == split_len + 1 && HEX_OUT[split_len as usize] == 0x1A, 52)
        j = 0
        while j < split_len {
            check(HEX_OUT[j as usize] == std.ptr.read(split_expected.as_ptr().offset(j as! isize)), 53)
            j = j + 1
        }
        check(DTA[INPUT_LEN as usize - 9] == 26 && DTA[200] == 0, 54)
        check(IN_FCB[32] == 1 && IN_FCB[12] == 0 && IN_FCB[13] == 0, 55)

        reset()
        var console_tail: [u8; 8] = [84,69,83,84,46,65,65,88]
        set_tail(console_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 2 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRINTER_LEN == 0 && CONSOLE_LEN > 0, 16)
        var x_len = CONSOLE_LEN
        var x_bytes: [u8; 4096] = [0; 4096]
        i = 0
        while i < x_len { x_bytes[i as usize] = CONSOLE[i as usize]; i = i + 1 }

        reset()
        var printer_tail: [u8; 8] = [84,69,83,84,46,65,65,80]
        set_tail(printer_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 3, 17)
        check(CREATE_COUNT == 1 && CLOSE_COUNT == 2, 20)
        check(DIRMEDIA[0] == 84 && DIRMEDIA[1] == 69 && DIRMEDIA[2] == 83 && DIRMEDIA[3] == 84 && DIRMEDIA[4] == 32 && DIRMEDIA[5] == 32 && DIRMEDIA[6] == 32 && DIRMEDIA[7] == 32 && DIRMEDIA[8] == 72 && DIRMEDIA[9] == 69 && DIRMEDIA[10] == 88, 187)
        check(CONSOLE_LEN == 28, 21)
        const expected_console = "\r\n\r\n\r\nError Count = 0000\r\n\r\n"
        i = 0
        while i < CONSOLE_LEN { check(CONSOLE[i as usize] == std.ptr.read(expected_console.as_ptr().offset(i as! isize)), 24); i = i + 1 }
        check(PRINTER_LEN + 4 == x_len, 22)
        i = 0
        while i < PRINTER_LEN { check(PRINTER_OUT[i as usize] == x_bytes[(i + 2) as usize], 18); i = i + 1 }

        reset()
        var errors_tail: [u8; 8] = [84,69,83,84,46,65,65,89]
        set_tail(errors_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 4 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRN_LEN == 0 && PRINTER_LEN == 0, 27)
        check(ERR_COUNT == 0 && CONSOLE_LEN == 28 && SUMMARY == 1, 28)

        reset()
        set_tail(errors_tail.as_mut_ptr(), 8)
        const undefined_source = "ORG 100H\r\nDB MISSING\r\nEND\r\n"
        INPUT_LEN = 0
        while std.ptr.read(undefined_source.as_ptr().offset(INPUT_LEN as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(undefined_source.as_ptr().offset(INPUT_LEN as! isize)))
            INPUT_LEN = INPUT_LEN + 1
        }
        SOURCE_OVERRIDE = 1
        guest_main()
        check(PRN_MODE == 4 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRN_LEN == 0 && PRINTER_LEN == 0, 19)
        check(ERR_COUNT == 1 && HEX_LEN > 0 && HEX_OUT[(HEX_LEN - 1) as usize] == 0x1A, 25)
        const undefined_diagnostic = "***** ERROR:  Undefined label\r\n"
        var diagnostic_found = false
        var scan: u16 = 0
        while scan + 31 <= CONSOLE_LEN {
            var matched = true
            var d: u16 = 0
            while d < 31 {
                if CONSOLE[(scan + d) as usize] != std.ptr.read(undefined_diagnostic.as_ptr().offset(d as! isize)) { matched = false }
                d = d + 1
            }
            if matched { diagnostic_found = true }
            scan = scan + 1
        }
        check(diagnostic_found, 26)

        reset()
        var routed: [u8; 8] = [84,69,83,84,46,66,68,69]
        set_tail(routed.as_mut_ptr(), 8)
        SELECTOR_ONLY = 1
        guest_main()
        SELECTOR_ONLY = 0
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 10)
        check(CREATE_COUNT == 2 && CREATE_DRIVES[0] == 4 && CREATE_DRIVES[1] == 5 && CLOSE_COUNT == 3, 11)
        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 12)
        check(DRIVE_WRITE4 == 0 && DRIVE_WRITE3 == 0, 207)
        println("TEST.BDE selector metadata: HEX FCB drive 4 (D:), PRN FCB drive 5 (unsupported E:); no destination disk writes")

        reset()
        var suppressed: [u8; 8] = [84,69,83,84,46,65,90,90]
        set_tail(suppressed.as_mut_ptr(), 8)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 1, 13)

        reset()
        var invalid: [u8; 8] = [84,69,83,84,46,65,81,65]
        set_tail(invalid.as_mut_ptr(), 8)
        guest_main()
        check(OPEN_COUNT == 0 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 14)

        reset()
        INPUT_FAIL = 1
        guest_main()
        check(CREATE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0 && CLOSE_COUNT == 1, 15)

        reset()
        var mixed_drive_tail: [u8; 12] = [98,58,77,105,88,101,68,46,98,67,100,0]
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        var volume_byte: u16 = 0
        while volume_byte < 40960 {
            var drive_index: u16 = 0
            while drive_index < 4 {
                std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((drive_index as! usize * 40960 + volume_byte as! usize) as! isize), 0)
                drive_index = drive_index + 1
            }
            volume_byte = volume_byte + 1
        }
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        var bank: u16 = 0
        while bank < 4 {
            const fat_base = bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(fat_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 514) as! isize), 0xFF)
            bank = bank + 1
        }
        const b_dir = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(b_dir, 77); std.ptr.write(b_dir.offset(1), 73); std.ptr.write(b_dir.offset(2), 88); std.ptr.write(b_dir.offset(3), 69); std.ptr.write(b_dir.offset(4), 68)
        var b_copy: u16 = 5
        while b_copy < 8 { std.ptr.write(b_dir.offset(b_copy as! isize), 32); b_copy = b_copy + 1 }
        std.ptr.write(b_dir.offset(8), 65); std.ptr.write(b_dir.offset(9), 83); std.ptr.write(b_dir.offset(10), 77)
        std.ptr.write(b_dir.offset(11), 0x20); std.ptr.write(b_dir.offset(26), 2); std.ptr.write(b_dir.offset(27), 0)
        std.ptr.write(b_dir.offset(28), INPUT_LEN as! u8); std.ptr.write(b_dir.offset(29), (INPUT_LEN >> 8) as! u8)
        b_copy = 0
        while b_copy < INPUT_LEN { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + b_copy as! usize) as! isize), INPUT_BYTES[b_copy as usize]); b_copy = b_copy + 1 }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        KEEP_VOLUME = 1
        MULTI_VOLUME = 1
        check(get_dpb(0) != get_dpb(1) && get_dpb(1) != get_dpb(2) && get_dpb(2) != get_dpb(3), 208)
        check((*get_dpb(0)).drvnum == 0 && (*get_dpb(1)).drvnum == 1 && (*get_dpb(2)).drvnum == 2 && (*get_dpb(3)).drvnum == 3, 209)
        check((*get_dpb(0)).secsize == 512 && (*get_dpb(1)).secsize == 512 && (*get_dpb(2)).secsize == 512 && (*get_dpb(3)).secsize == 512, 210)
        println("DPB evidence: A/B/C/D drive codes {(*get_dpb(0)).drvnum}/{(*get_dpb(1)).drvnum}/{(*get_dpb(2)).drvnum}/{(*get_dpb(3)).drvnum}; secsize {(*get_dpb(0)).secsize}/{(*get_dpb(1)).secsize}/{(*get_dpb(2)).secsize}/{(*get_dpb(3)).secsize}")
        guest_main()
        check(DRIVE_WRITE1 == 0 && DRIVE_WRITE2 > 0 && DRIVE_WRITE3 > 0, 196)
        const b_entry = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        const c_entry = DRIVE_DIRMEDIA.as_mut_ptr().offset(1024)
        const d_entry = DRIVE_DIRMEDIA.as_mut_ptr().offset(1536)
        check(std.ptr.read(b_entry) == 77 && std.ptr.read(b_entry.offset(8)) == 65 && std.ptr.read(b_entry.offset(9)) == 83 && std.ptr.read(b_entry.offset(10)) == 77, 197)
        check(std.ptr.read(b_entry.offset(26)) == 2 && std.ptr.read(b_entry.offset(28)) == INPUT_LEN as! u8, 198)
        var b_verify: u16 = 0
        while b_verify < INPUT_LEN { check(DRIVE_DISK[(40960 + b_verify as! usize)] == INPUT_BYTES[b_verify as usize], 199); b_verify = b_verify + 1 }
        check(std.ptr.read(c_entry) == 77 && std.ptr.read(c_entry.offset(8)) == 72 && std.ptr.read(c_entry.offset(9)) == 69 && std.ptr.read(c_entry.offset(10)) == 88, 200)
        check(std.ptr.read(d_entry) == 77 && std.ptr.read(d_entry.offset(8)) == 80 && std.ptr.read(d_entry.offset(9)) == 82 && std.ptr.read(d_entry.offset(10)) == 78, 201)
        check(std.ptr.read(b_entry.offset(32)) == 0 && std.ptr.read(c_entry.offset(32)) == 0 && std.ptr.read(d_entry.offset(32)) == 0, 217)
        var output_verify: u16 = 0
        while output_verify < HEX_LEN { check(DRIVE_DISK[(81920 + output_verify as! usize)] == HEX_OUT[output_verify as usize], 202); output_verify = output_verify + 1 }
        output_verify = 0
        while output_verify < PRN_LEN { check(DRIVE_DISK[(122880 + output_verify as! usize)] == PRN_OUT[output_verify as usize], 203); output_verify = output_verify + 1 }
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_NAME[0] == 77 && OPEN_NAME[1] == 73 && OPEN_NAME[2] == 88 && OPEN_NAME[3] == 69 && OPEN_NAME[4] == 68, 29)
        check(OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 32)
        check(CREATE_COUNT == 2 && CREATE_DRIVES[0] == 3 && CREATE_DRIVES[1] == 4 && CLOSE_COUNT == 3, 30)
        check(CREATE_NAMES[0] == 77 && CREATE_NAMES[1] == 73 && CREATE_NAMES[2] == 88 && CREATE_NAMES[3] == 69 && CREATE_NAMES[4] == 68 && CREATE_NAMES[8] == 77 && CREATE_NAMES[9] == 73 && CREATE_NAMES[10] == 88 && CREATE_NAMES[11] == 69 && CREATE_NAMES[12] == 68, 31)
        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 34)
        check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 2) != 0 && fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), 2) != 0, 204)
        check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 2) == fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), 2), 205)
        println("DPB evidence: B/C/D secsize {(*get_dpb(1)).secsize}/{(*get_dpb(2)).secsize}/{(*get_dpb(3)).secsize}; shifts {(*get_dpb(1)).clushft}/{(*get_dpb(2)).clushft}/{(*get_dpb(3)).clushft}")
        check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), 2) == fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3584), 2), 206)
        var fat_cluster: u16 = 2
        while fat_cluster <= 80 {
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), fat_cluster) == fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), fat_cluster), 211)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), fat_cluster) == fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3584), fat_cluster), 212)
            fat_cluster = fat_cluster + 1
        }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        READBACK_OPEN = 1
        var clear_cache: u16 = 0
        while clear_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(clear_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(clear_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(clear_cache as! isize), 0)
            clear_cache = clear_cache + 1
        }
        var mixed_name: [u8; 8] = [77,73,88,69,68,32,32,32]
        var asm_ext: [u8; 3] = [65,83,77]
        var hex_ext: [u8; 3] = [72,69,88]
        var prn_ext: [u8; 3] = [80,82,78]
        verify_volume_file(2, mixed_name.as_mut_ptr(), asm_ext.as_mut_ptr(), INPUT_BYTES.as_mut_ptr(), INPUT_LEN, 213)
        verify_volume_file(3, mixed_name.as_mut_ptr(), hex_ext.as_mut_ptr(), HEX_OUT.as_mut_ptr(), HEX_LEN, 214)
        verify_volume_file(4, mixed_name.as_mut_ptr(), prn_ext.as_mut_ptr(), PRN_OUT.as_mut_ptr(), PRN_LEN, 215)
        var wrong_volume: [u8; 37] = [0; 37]
        wrong_volume[0] = 2
        wrong_volume[1] = 77; wrong_volume[2] = 73; wrong_volume[3] = 88; wrong_volume[4] = 69; wrong_volume[5] = 68
        wrong_volume[9] = 72; wrong_volume[10] = 69; wrong_volume[11] = 88
        check(kernel_fcb_open(1, wrong_volume.as_mut_ptr()) != 0, 216)
        READBACK_OPEN = 0
        KEEP_VOLUME = 0
        MULTI_VOLUME = 0
        println("BCD FCB readback: cache-cleared B:MIXED.ASM, C:MIXED.HEX and D:MIXED.PRN reopened and matched; B:MIXED.HEX rejected; both output FAT mirrors agree")
        println("BCD evidence: B: source preserved with no writes; C: MIXED.HEX and D: MIXED.PRN have distinct entries and bytes; FAT mirrors match on both output drives")

        // Repeat the mixed-case BCD volume run with D: prefilled in both FATs.
        reset()
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        bank = 0
        while bank < 4 {
            const fat_base = bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(fat_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 514) as! isize), 0xFF)
            bank = bank + 1
        }
        var full_d_cluster: u16 = 2
        while full_d_cluster <= 80 {
            fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), full_d_cluster, 0xFFF)
            fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(3584), full_d_cluster, 0xFFF)
            full_d_cluster = full_d_cluster + 1
        }
        const full_d_source = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(full_d_source, 77); std.ptr.write(full_d_source.offset(1), 73); std.ptr.write(full_d_source.offset(2), 88); std.ptr.write(full_d_source.offset(3), 69); std.ptr.write(full_d_source.offset(4), 68)
        var full_d_name: u16 = 5
        while full_d_name < 8 { std.ptr.write(full_d_source.offset(full_d_name as! isize), 32); full_d_name = full_d_name + 1 }
        std.ptr.write(full_d_source.offset(8), 65); std.ptr.write(full_d_source.offset(9), 83); std.ptr.write(full_d_source.offset(10), 77)
        std.ptr.write(full_d_source.offset(11), 0x20); std.ptr.write(full_d_source.offset(26), 2); std.ptr.write(full_d_source.offset(27), 0)
        std.ptr.write(full_d_source.offset(28), INPUT_LEN as! u8); std.ptr.write(full_d_source.offset(29), (INPUT_LEN >> 8) as! u8)
        full_d_name = 0
        while full_d_name < INPUT_LEN { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + full_d_name as! usize) as! isize), INPUT_BYTES[full_d_name as usize]); full_d_name = full_d_name + 1 }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        KEEP_VOLUME = 1
        MULTI_VOLUME = 1
        guest_main()
        check(FAILED_WRITE_COUNT == 1 && FIRST_FAILURE_FILE == 2 && FIRST_FAILURE_STATUS == 1, 218)
        check(POST_FAILURE_WRITE_COUNT == 0 && OUTPUT_WRITE_CALLS == HEX_LEN + PRN_LEN + 1, 219)
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && DELETE_COUNT == 2, 220)
        check(CREATE_DRIVES[0] == 3 && CREATE_DRIVES[1] == 4, 227)
        check(DELETED_HEX_AFTER_CLOSE == 1 && DELETED_PRN_AFTER_CLOSE == 1 && DELETE_BEFORE_CLOSE == 0, 221)
        check(DRIVE_WRITE1 == 0 && DRIVE_WRITE2 > 0 && DRIVE_WRITE3 > 0, 222)
        check(DRIVE_DIRMEDIA[512] == 77 && DRIVE_DIRMEDIA[512 + 8] == 65 && DRIVE_DIRMEDIA[512 + 9] == 83 && DRIVE_DIRMEDIA[512 + 10] == 77, 223)
        check(DRIVE_DIRMEDIA[1024] == 0xE5 && DRIVE_DIRMEDIA[1536] == 0xE5, 224)
        check(HEX_LEN == 0 && PRN_LEN == 0, 228)
        check(DRIVE_DIRMEDIA[1024 + 28] == 0 && DRIVE_DIRMEDIA[1024 + 29] == 0 && DRIVE_DIRMEDIA[1536 + 28] == 0 && DRIVE_DIRMEDIA[1536 + 29] == 0, 236)
        check(OUTPUT_WRITE_CALLS == 1 && FAILED_WRITE_COUNT == 1 && POST_FAILURE_WRITE_COUNT == 0, 229)
        check(DRIVE_WRITE1 == 0, 230)
        full_d_cluster = 2
        while full_d_cluster <= 80 {
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), full_d_cluster) == 0, 231)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), full_d_cluster) == 0, 232)
            full_d_cluster = full_d_cluster + 1
        }
        var source_check: u16 = 0
        while source_check < INPUT_LEN {
            check(DRIVE_DISK[(40960 + source_check as! usize)] == INPUT_BYTES[source_check as usize], 233)
            source_check = source_check + 1
        }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        var cache_byte: u16 = 0
        while cache_byte < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(cache_byte as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(cache_byte as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(cache_byte as! isize), 0)
            cache_byte = cache_byte + 1
        }
        full_d_cluster = 2
        while full_d_cluster <= 80 {
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), full_d_cluster) == 0xFFF, 225)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3584), full_d_cluster) == 0xFFF, 226)
            full_d_cluster = full_d_cluster + 1
        }
        println("BCD full-D ASM output: first failure PRN/status {FIRST_FAILURE_FILE}/{FIRST_FAILURE_STATUS}; C HEX payload {HEX_LEN} bytes before cleanup; PRN has no payload on full D; no writes after failure; both entries deleted after close; cache-cleared opens fail; C allocations and B source preserved")
        READBACK_OPEN = 1
        var deleted_hex_fcb: [u8; 37] = [0; 37]
        deleted_hex_fcb[0] = 3
        deleted_hex_fcb[1] = 77; deleted_hex_fcb[2] = 73; deleted_hex_fcb[3] = 88; deleted_hex_fcb[4] = 69; deleted_hex_fcb[5] = 68
        deleted_hex_fcb[9] = 72; deleted_hex_fcb[10] = 69; deleted_hex_fcb[11] = 88
        var deleted_prn_fcb: [u8; 37] = [0; 37]
        deleted_prn_fcb[0] = 4
        deleted_prn_fcb[1] = 77; deleted_prn_fcb[2] = 73; deleted_prn_fcb[3] = 88; deleted_prn_fcb[4] = 69; deleted_prn_fcb[5] = 68
        deleted_prn_fcb[9] = 80; deleted_prn_fcb[10] = 82; deleted_prn_fcb[11] = 78
        check(kernel_fcb_open(2, deleted_hex_fcb.as_mut_ptr()) != 0, 234)
        check(kernel_fcb_open(3, deleted_prn_fcb.as_mut_ptr()) != 0, 235)
        READBACK_OPEN = 0
        KEEP_VOLUME = 0
        MULTI_VOLUME = 0

        // Fail HEX on full C: after production ASM has written PRN data to D:.
        reset()
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        volume_byte = 0
        while volume_byte < 40960 {
            var drive_index: u16 = 0
            while drive_index < 4 {
                std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((drive_index as! usize * 40960 + volume_byte as! usize) as! isize), 0)
                drive_index = drive_index + 1
            }
            volume_byte = volume_byte + 1
        }
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        bank = 0
        while bank < 4 {
            const fat_base = bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(fat_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 514) as! isize), 0xFF)
            bank = bank + 1
        }
        full_d_cluster = 2
        while full_d_cluster <= 80 {
            fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), full_d_cluster, 0xFFF)
            fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), full_d_cluster, 0xFFF)
            full_d_cluster = full_d_cluster + 1
        }
        const opposite_source = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(opposite_source, 77); std.ptr.write(opposite_source.offset(1), 73); std.ptr.write(opposite_source.offset(2), 88); std.ptr.write(opposite_source.offset(3), 69); std.ptr.write(opposite_source.offset(4), 68)
        full_d_name = 5
        while full_d_name < 8 { std.ptr.write(opposite_source.offset(full_d_name as! isize), 32); full_d_name = full_d_name + 1 }
        std.ptr.write(opposite_source.offset(8), 65); std.ptr.write(opposite_source.offset(9), 83); std.ptr.write(opposite_source.offset(10), 77)
        std.ptr.write(opposite_source.offset(11), 0x20); std.ptr.write(opposite_source.offset(26), 2); std.ptr.write(opposite_source.offset(27), 0)
        std.ptr.write(opposite_source.offset(28), INPUT_LEN as! u8); std.ptr.write(opposite_source.offset(29), (INPUT_LEN >> 8) as! u8)
        full_d_name = 0
        while full_d_name < INPUT_LEN { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + full_d_name as! usize) as! isize), INPUT_BYTES[full_d_name as usize]); full_d_name = full_d_name + 1 }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        KEEP_VOLUME = 1
        MULTI_VOLUME = 1
        BCD_PREDELETE_PRN_DATA_OK = 0
        guest_main()
        check(FAILED_WRITE_COUNT == 1 && FIRST_FAILURE_FILE == 1 && FIRST_FAILURE_STATUS == 1, 237)
        check(WRITE_ERROR_SEEN == 1 && POST_FAILURE_WRITE_COUNT == 0 && OUTPUT_WRITE_CALLS == HEX_LEN + PRN_LEN + 1, 238)
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && DELETE_COUNT == 2 && DELETE_BEFORE_CLOSE == 0, 239)
        check(DELETED_HEX_AFTER_CLOSE == 1 && DELETED_PRN_AFTER_CLOSE == 1, 240)
        check(DRIVE_WRITE1 == 0 && DRIVE_WRITE2 > 0 && DRIVE_WRITE3 > 0, 241)
        check(BCD_PREDELETE_HEX_NAME_OK == 1 && BCD_PREDELETE_HEX_SIZE == 0, 242)
        check(BCD_PREDELETE_PRN_DATA_OK == 1, 255)
        check(BCD_PREDELETE_PRN_NAME_OK == 1 && BCD_PREDELETE_PRN_SIZE == PRN_LEN as! u32 && PRN_LEN > 0, 243)
        check(BCD_PREDELETE_HEX_CLUSTER == 0 && BCD_PREDELETE_PRN_CLUSTER >= 2, 244)
        var bcd_byte: u16 = 0
        while bcd_byte < PRN_LEN {
            check(DRIVE_DISK[(122880 + bcd_byte as! usize)] == PRN_OUT[bcd_byte as usize], 245)
            bcd_byte = bcd_byte + 1
        }
        check(DRIVE_DIRMEDIA[1024] == 0xE5 && DRIVE_DIRMEDIA[1536] == 0xE5, 246)
        full_d_cluster = 2
        while full_d_cluster <= 80 {
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), full_d_cluster) == 0xFFF, 248)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), full_d_cluster) == 0xFFF, 249)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), full_d_cluster) == 0, 250)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3584), full_d_cluster) == 0, 251)
            full_d_cluster = full_d_cluster + 1
        }
        var bcd_source_check: u16 = 0
        while bcd_source_check < INPUT_LEN {
            check(DRIVE_DISK[(40960 + bcd_source_check as! usize)] == INPUT_BYTES[bcd_source_check as usize], 252)
            bcd_source_check = bcd_source_check + 1
        }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        var bcd_cache: u16 = 0
        while bcd_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(bcd_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(bcd_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(bcd_cache as! isize), 0)
            bcd_cache = bcd_cache + 1
        }
        READBACK_OPEN = 1
        var failed_c_hex: [u8; 37] = [0; 37]
        failed_c_hex[0] = 3
        failed_c_hex[1] = 77; failed_c_hex[2] = 73; failed_c_hex[3] = 88; failed_c_hex[4] = 69; failed_c_hex[5] = 68
        failed_c_hex[9] = 72; failed_c_hex[10] = 69; failed_c_hex[11] = 88
        var deleted_d_prn: [u8; 37] = [0; 37]
        deleted_d_prn[0] = 4
        deleted_d_prn[1] = 77; deleted_d_prn[2] = 73; deleted_d_prn[3] = 88; deleted_d_prn[4] = 69; deleted_d_prn[5] = 68
        deleted_d_prn[9] = 80; deleted_d_prn[10] = 82; deleted_d_prn[11] = 78
        check(kernel_fcb_open(2, failed_c_hex.as_mut_ptr()) != 0, 253)
        check(kernel_fcb_open(3, deleted_d_prn.as_mut_ptr()) != 0, 254)
        READBACK_OPEN = 0
        println("BCD full-C ASM output: HEX write status {FIRST_FAILURE_STATUS}; MIXED.PRN preceded failure with {BCD_PREDELETE_PRN_SIZE} bytes on D; payload verified in sectors before E5 cleanup; C remained full, D output clusters reclaimed in both FATs, B unchanged")
        KEEP_VOLUME = 0
        // Existing MIXED.HEX must be replaced in place even when C: has no free root slot.
        reset()
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        INPUT_LEN = 0
        const replace_header = "ORG 100H\r\n"
        var replace_text_i: u16 = 0
        while std.ptr.read(replace_header.as_ptr().offset(replace_text_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(replace_header.as_ptr().offset(replace_text_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            replace_text_i = replace_text_i + 1
        }
        const replace_line = "DB \"ABCDEFGHIJKLMNOP\"\r\n"
        var replace_repeat: u16 = 0
        while replace_repeat < 40 {
            replace_text_i = 0
            while std.ptr.read(replace_line.as_ptr().offset(replace_text_i as! isize)) != 0 {
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(replace_line.as_ptr().offset(replace_text_i as! isize)))
                INPUT_LEN = INPUT_LEN + 1
                replace_text_i = replace_text_i + 1
            }
            replace_repeat = replace_repeat + 1
        }
        const replace_end = "END\r\n"
        replace_text_i = 0
        while std.ptr.read(replace_end.as_ptr().offset(replace_text_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(replace_end.as_ptr().offset(replace_text_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            replace_text_i = replace_text_i + 1
        }
        check(INPUT_LEN == 935, 230)
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        var replace_bank: u16 = 0
        while replace_bank < 4 {
            const replace_base = replace_bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(replace_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((replace_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((replace_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((replace_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((replace_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((replace_base + 514) as! isize), 0xFF)
            replace_bank = replace_bank + 1
        }
        var replace_cluster: u16 = 2
        while replace_cluster <= 80 {
            if replace_cluster < 20 || replace_cluster > 27 {
                fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), replace_cluster, 0xFFF)
                fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), replace_cluster, 0xFFF)
            }
            replace_cluster = replace_cluster + 1
        }
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 2, 3)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 3, 4)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 4, 0xFFF)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1536), 2, 3)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1536), 3, 4)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(1536), 4, 0xFFF)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 20, 21)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 21, 22)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 22, 23)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 23, 24)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 24, 25)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 25, 26)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 26, 27)
        fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), 27, 0xFFF)
        var replace_copy: u16 = 20
        while replace_copy <= 27 {
            fat_set(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), replace_copy, fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), replace_copy))
            replace_copy = replace_copy + 1
        }
        const replace_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(1024)
        var replace_slot: u16 = 0
        while replace_slot < 16 {
            var replace_byte: u16 = 0
            while replace_byte < 32 {
                std.ptr.write(replace_root.offset((replace_slot * 32 + replace_byte) as! isize), (0x41 + replace_slot + replace_byte) as! u8)
                replace_byte = replace_byte + 1
            }
            replace_slot = replace_slot + 1
        }
        const old_hex = replace_root.offset(5 * 32)
        std.ptr.write(old_hex, 77); std.ptr.write(old_hex.offset(1), 73); std.ptr.write(old_hex.offset(2), 88); std.ptr.write(old_hex.offset(3), 69); std.ptr.write(old_hex.offset(4), 68)
        std.ptr.write(old_hex.offset(5), 32); std.ptr.write(old_hex.offset(6), 32); std.ptr.write(old_hex.offset(7), 32)
        std.ptr.write(old_hex.offset(8), 72); std.ptr.write(old_hex.offset(9), 69); std.ptr.write(old_hex.offset(10), 88)
        std.ptr.write(old_hex.offset(11), 0x21); std.ptr.write(old_hex.offset(26), 20); std.ptr.write(old_hex.offset(27), 0)
        std.ptr.write(old_hex.offset(28), 0); std.ptr.write(old_hex.offset(29), 16)
        const replace_source = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(replace_source, 77); std.ptr.write(replace_source.offset(1), 73); std.ptr.write(replace_source.offset(2), 88); std.ptr.write(replace_source.offset(3), 69); std.ptr.write(replace_source.offset(4), 68)
        std.ptr.write(replace_source.offset(5), 32); std.ptr.write(replace_source.offset(6), 32); std.ptr.write(replace_source.offset(7), 32)
        std.ptr.write(replace_source.offset(8), 65); std.ptr.write(replace_source.offset(9), 83); std.ptr.write(replace_source.offset(10), 77)
        std.ptr.write(replace_source.offset(11), 0x20); std.ptr.write(replace_source.offset(26), 2); std.ptr.write(replace_source.offset(27), 0)
        std.ptr.write(replace_source.offset(28), 0xA7); std.ptr.write(replace_source.offset(29), 3)
        var replace_input: u16 = 0
        while replace_input < 935 {
            std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + replace_input as! usize) as! isize), INPUT_BYTES[replace_input as usize])
            replace_input = replace_input + 1
        }
        var replace_sector: u16 = 0
        while replace_sector < 40960 {
            std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((81920 + replace_sector as! usize) as! isize), 0)
            replace_sector = replace_sector + 1
        }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        KEEP_VOLUME = 1
        SOURCE_OVERRIDE = 1
        MULTI_VOLUME = 1
        READ_COUNT = 0
        FAT_READ_COUNT = 0
        FAT_WRITE_COUNT = 0
        WRITE_COUNT = 0
        guest_main()
        check(FAILED_WRITE_COUNT == 0 && CREATE_COUNT == 2 && CLOSE_COUNT == 3, 231)
        check(DRIVE_DIRMEDIA[1024 + 5 * 32] == 77 && DRIVE_DIRMEDIA[1024 + 5 * 32 + 8] == 72 && DRIVE_DIRMEDIA[1024 + 5 * 32 + 9] == 69 && DRIVE_DIRMEDIA[1024 + 5 * 32 + 10] == 88, 232)
        check(DRIVE_DIRMEDIA[1024 + 5 * 32 + 26] == 20 && DRIVE_DIRMEDIA[1024 + 5 * 32 + 28] == 83 && DRIVE_DIRMEDIA[1024 + 5 * 32 + 29] == 6, 233)
        replace_cluster = 20
        while replace_cluster <= 27 {
            const expected_next = if replace_cluster < 23 { replace_cluster + 1 } else if replace_cluster == 23 { 0xFFF } else { 0 }
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), replace_cluster) == expected_next, 234)
            check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), replace_cluster) == expected_next, 235)
            replace_cluster = replace_cluster + 1
        }
        replace_cluster = 2
        while replace_cluster <= 80 {
            if replace_cluster < 20 || replace_cluster > 27 {
                check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2048), replace_cluster) == 0xFFF, 236)
                check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(2560), replace_cluster) == 0xFFF, 237)
            }
            replace_cluster = replace_cluster + 1
        }
        replace_slot = 0
        while replace_slot < 16 {
            if replace_slot != 5 {
                var replace_byte: u16 = 0
                while replace_byte < 32 {
                    check(std.ptr.read(replace_root.offset((replace_slot * 32 + replace_byte) as! isize)) == (0x41 + replace_slot + replace_byte) as! u8, 238)
                    replace_byte = replace_byte + 1
                }
            }
            replace_slot = replace_slot + 1
        }
        var attr_test_fcb: [u8; 37] = [0; 37]
        attr_test_fcb[0] = 3
        attr_test_fcb[1] = 77; attr_test_fcb[2] = 73; attr_test_fcb[3] = 88; attr_test_fcb[4] = 69; attr_test_fcb[5] = 68
        attr_test_fcb[6] = 32; attr_test_fcb[7] = 32; attr_test_fcb[8] = 32
        attr_test_fcb[9] = 72; attr_test_fcb[10] = 69; attr_test_fcb[11] = 88
        var attr_test_entry: [u8; 32] = [0; 32]
        var attr_test_fat: [u8; 1024] = [0; 1024]
        var attr_test_payload: [u8; 1619] = [0; 1619]
        var attr_case: u8 = 0
        while attr_case < 2 {
            const protected_entry = DRIVE_DIRMEDIA.as_mut_ptr().offset(1024 + 5 * 32)
            std.ptr.write(protected_entry.offset(11), if attr_case == 0 { 0x22 } else { 0x24 })
            var attr_byte: u16 = 0
            while attr_byte < 32 {
                attr_test_entry[attr_byte as usize] = std.ptr.read(protected_entry.offset(attr_byte as! isize))
                attr_byte = attr_byte + 1
            }
            attr_byte = 0
            while attr_byte < 1024 {
                attr_test_fat[attr_byte as usize] = DRIVE_FATMEDIA[(2048 + attr_byte as! usize)]
                attr_byte = attr_byte + 1
            }
            attr_byte = 0
            while attr_byte < 1619 {
                attr_test_payload[attr_byte as usize] = DRIVE_DISK[(81920 + attr_byte as! usize)]
                attr_byte = attr_byte + 1
            }
            if attr_case == 0 {
                CREATE_COUNT = 0
                CLOSE_COUNT = 0
                DELETE_COUNT = 0
                CREATE_ERROR_SEEN = 0
                OUTPUT_WRITE_CALLS = 0
                CONSOLE_LEN = 0
                FATDRV = 0xFF
                BUFDIRTY = 0; BUFSECDRV = 0xFF
                KEEP_VOLUME = 1
                SOURCE_OVERRIDE = 1
                guest_main()
                check(CREATE_COUNT == 1 && CREATE_STATUSES[0] == 0xFF, 247)
                check(CREATE_ERROR_SEEN == 1 && OUTPUT_WRITE_CALLS == 0, 248)
                const attr_diagnostic = "Cannot create output file"
                check(CONSOLE_LEN >= 27, 249)
                var diagnostic_byte: u16 = 0
                while diagnostic_byte < 25 {
                    check(CONSOLE[(CONSOLE_LEN - 27 + diagnostic_byte) as usize] == std.ptr.read(attr_diagnostic.as_ptr().offset(diagnostic_byte as! isize)), 250)
                    diagnostic_byte = diagnostic_byte + 1
                }
                check(CONSOLE[(CONSOLE_LEN - 2) as usize] == 13 && CONSOLE[(CONSOLE_LEN - 1) as usize] == 10, 251)
            } else {
                check(kernel_fcb_create(2, attr_test_fcb.as_mut_ptr(), 0x20) == 0xFF, 252)
            }
            attr_byte = 0
            while attr_byte < 32 {
                check(std.ptr.read(protected_entry.offset(attr_byte as! isize)) == attr_test_entry[attr_byte as usize], 248)
                attr_byte = attr_byte + 1
            }
            attr_byte = 0
            while attr_byte < 1024 {
                check(DRIVE_FATMEDIA[(2048 + attr_byte as! usize)] == attr_test_fat[attr_byte as usize], 249)
                attr_byte = attr_byte + 1
            }
            attr_byte = 0
            while attr_byte < 1619 {
                check(DRIVE_DISK[(81920 + attr_byte as! usize)] == attr_test_payload[attr_byte as usize], 250)
                attr_byte = attr_byte + 1
            }
            attr_case = attr_case + 1
        }
        std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(1024 + 5 * 32 + 11), 0)
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        READBACK_OPEN = 1
        replace_sector = 0
        while replace_sector < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(replace_sector as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(replace_sector as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(replace_sector as! isize), 0)
            replace_sector = replace_sector + 1
        }
        var replace_fcb: [u8; 37] = [0; 37]
        replace_fcb[0] = 3
        replace_fcb[1] = 77; replace_fcb[2] = 73; replace_fcb[3] = 88; replace_fcb[4] = 69; replace_fcb[5] = 68
        replace_fcb[6] = 32; replace_fcb[7] = 32; replace_fcb[8] = 32
        replace_fcb[9] = 72; replace_fcb[10] = 69; replace_fcb[11] = 88
        check(kernel_fcb_open(2, replace_fcb.as_mut_ptr()) == 0, 239)
        check(replace_fcb[16] == 83 && replace_fcb[17] == 6 && replace_fcb[25] == 20, 240)
        replace_input = 0
        var replace_status: u8 = 0
        while replace_input < 1619 {
            replace_status = fcb_read_seq_far(2, replace_fcb.as_mut_ptr(), 0, 0)
            var replace_chunk: u16 = 0
            const replace_count = if 1619 - replace_input < 128 { 1619 - replace_input } else { 128 }
            while replace_chunk < replace_count {
                check(DTA[replace_chunk as usize] == EXPECTED_HEX[(replace_input + replace_chunk) as usize], 241)
                replace_chunk = replace_chunk + 1
            }
            replace_input = replace_input + replace_count
            check(replace_status == 0 || replace_status == 3, 242)
        }
        check(replace_status == 3, 243)
        READBACK_OPEN = 0
        MULTI_VOLUME = 0
        KEEP_VOLUME = 0
        SOURCE_OVERRIDE = 0
        println("Full-root overwrite: production ASM main and FCB create/close replaced C:MIXED.HEX in slot 5; old chain 20-27 released except reused 20-23; 24-27 free; exact 1619-byte HEX reopened after cache clear; both FAT mirrors and 15 unrelated root entries preserved")
        // A full C: root must fail the production create before any output or D: create.
        reset()
        READ_COUNT = 0
        FAT_READ_COUNT = 0
        FAT_WRITE_COUNT = 0
        WRITE_COUNT = 0
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        bank = 0
        while bank < 4 {
            const fat_base = bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(fat_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 514) as! isize), 0xFF)
            bank = bank + 1
        }
        const full_c_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(1024)
        var root_slot: u16 = 0
        while root_slot < 16 {
            var root_byte: u16 = 0
            while root_byte < 32 {
                std.ptr.write(full_c_root.offset((root_slot * 32 + root_byte) as! isize), (0x41 + root_slot + root_byte) as! u8)
                root_byte = root_byte + 1
            }
            root_slot = root_slot + 1
        }
        const full_c_source = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(full_c_source, 77); std.ptr.write(full_c_source.offset(1), 73); std.ptr.write(full_c_source.offset(2), 88); std.ptr.write(full_c_source.offset(3), 69); std.ptr.write(full_c_source.offset(4), 68)
        full_d_name = 5
        while full_d_name < 8 { std.ptr.write(full_c_source.offset(full_d_name as! isize), 32); full_d_name = full_d_name + 1 }
        std.ptr.write(full_c_source.offset(8), 65); std.ptr.write(full_c_source.offset(9), 83); std.ptr.write(full_c_source.offset(10), 77)
        std.ptr.write(full_c_source.offset(11), 0x20); std.ptr.write(full_c_source.offset(26), 2); std.ptr.write(full_c_source.offset(27), 0)
        std.ptr.write(full_c_source.offset(28), INPUT_LEN as! u8); std.ptr.write(full_c_source.offset(29), (INPUT_LEN >> 8) as! u8)
        full_d_name = 0
        while full_d_name < INPUT_LEN { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + full_d_name as! usize) as! isize), INPUT_BYTES[full_d_name as usize]); full_d_name = full_d_name + 1 }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        KEEP_VOLUME = 1
        std.ptr.write(CREATE_DRIVES.as_mut_ptr().offset(1), 0)
        MULTI_VOLUME = 1
        guest_main()
        check(CREATE_COUNT == 1 && CREATE_DRIVES[0] == 3 && CREATE_STATUSES[0] == 0xFF, 240)
        check(CREATE_ERROR_SEEN == 1 && OUTPUT_WRITE_CALLS == 0 && HEX_LEN == 0 && PRN_LEN == 0, 241)
        const create_diagnostic = "Cannot create output file"
        check(CONSOLE_LEN >= 27, 17)
        var diagnostic_i: u16 = 0
        const diagnostic_start = CONSOLE_LEN - 27
        while diagnostic_i < 25 { check(CONSOLE[(diagnostic_start + diagnostic_i) as usize] == std.ptr.read(create_diagnostic.as_ptr().offset(diagnostic_i as! isize)), 18); diagnostic_i = diagnostic_i + 1 }
        check(CONSOLE[(diagnostic_start + 25) as usize] == 13 && CONSOLE[(diagnostic_start + 26) as usize] == 10, 19)
        check(CLOSE_COUNT == 1 && DELETE_COUNT == 0 && CREATE_DRIVES[1] == 0, 242)
        check(DRIVE_WRITE2 == 0 && DRIVE_WRITE3 == 0 && DRIVE_WRITE1 == 0, 243)
        root_slot = 0
        while root_slot < 16 {
            var root_byte: u16 = 0
            while root_byte < 32 {
                check(std.ptr.read(full_c_root.offset((root_slot * 32 + root_byte) as! isize)) == (0x41 + root_slot + root_byte) as! u8, 244)
                root_byte = root_byte + 1
            }
            root_slot = root_slot + 1
        }
        full_d_name = 0
        while full_d_name < INPUT_LEN { check(DRIVE_DISK[(40960 + full_d_name as! usize)] == INPUT_BYTES[full_d_name as usize], 245); full_d_name = full_d_name + 1 }

        // A full D: root fails its create after C: succeeds, so cleanup deletes only C:.
        reset()
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        volume_byte = 0
        while volume_byte < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        volume_byte = 0
        while volume_byte < 2048 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(volume_byte as! isize), 0); volume_byte = volume_byte + 1 }
        bank = 0
        while bank < 4 {
            const fat_base = bank * 1024
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(fat_base as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 1) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 2) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 512) as! isize), 0xF0)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 513) as! isize), 0xFF)
            std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset((fat_base + 514) as! isize), 0xFF)
            bank = bank + 1
        }
        const full_d_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(1536)
        root_slot = 0
        while root_slot < 16 {
            var root_byte: u16 = 0
            while root_byte < 32 {
                std.ptr.write(full_d_root.offset((root_slot * 32 + root_byte) as! isize), (0x61 + root_slot + root_byte) as! u8)
                root_byte = root_byte + 1
            }
            root_slot = root_slot + 1
        }
        var fat_snapshot: u16 = 0
        while fat_snapshot < 2048 {
            std.ptr.write(FULL_CD_FAT_BEFORE.as_mut_ptr().offset(fat_snapshot as! isize), DRIVE_FATMEDIA[(2048 + fat_snapshot as! usize)])
            fat_snapshot = fat_snapshot + 1
        }
        const full_d_b_source = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        std.ptr.write(full_d_b_source, 77); std.ptr.write(full_d_b_source.offset(1), 73); std.ptr.write(full_d_b_source.offset(2), 88); std.ptr.write(full_d_b_source.offset(3), 69); std.ptr.write(full_d_b_source.offset(4), 68)
        full_d_name = 5
        while full_d_name < 8 { std.ptr.write(full_d_b_source.offset(full_d_name as! isize), 32); full_d_name = full_d_name + 1 }
        std.ptr.write(full_d_b_source.offset(8), 65); std.ptr.write(full_d_b_source.offset(9), 83); std.ptr.write(full_d_b_source.offset(10), 77)
        std.ptr.write(full_d_b_source.offset(11), 0x20); std.ptr.write(full_d_b_source.offset(26), 2); std.ptr.write(full_d_b_source.offset(27), 0)
        std.ptr.write(full_d_b_source.offset(28), INPUT_LEN as! u8); std.ptr.write(full_d_b_source.offset(29), (INPUT_LEN >> 8) as! u8)
        full_d_name = 0
        while full_d_name < INPUT_LEN { std.ptr.write(DRIVE_DISK.as_mut_ptr().offset((40960 + full_d_name as! usize) as! isize), INPUT_BYTES[full_d_name as usize]); full_d_name = full_d_name + 1 }
        DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0; DRIVE_WRITE4 = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        FCB_OP_TRACE_LEN = 0
        FCB_OP_TRACE_ACTIVE = 1
        KEEP_VOLUME = 1
        MULTI_VOLUME = 1
        guest_main()
        FCB_OP_TRACE_ACTIVE = 0
        check(CREATE_COUNT == 2 && CREATE_DRIVES[0] == 3 && CREATE_DRIVES[1] == 4, 246)
        check(CREATE_STATUSES[0] == 0 && CREATE_STATUSES[1] == 0xFF && CREATE_ERROR_SEEN == 1, 247)
        check(CONSOLE_LEN >= 27, 20)
        diagnostic_i = 0
        const failed_diagnostic_start = CONSOLE_LEN - 27
        while diagnostic_i < 25 { check(CONSOLE[(failed_diagnostic_start + diagnostic_i) as usize] == std.ptr.read(create_diagnostic.as_ptr().offset(diagnostic_i as! isize)), 21); diagnostic_i = diagnostic_i + 1 }
        check(CONSOLE[(failed_diagnostic_start + 25) as usize] == 13 && CONSOLE[(failed_diagnostic_start + 26) as usize] == 10, 22)
        check(OUTPUT_WRITE_CALLS == 0 && HEX_LEN == 0 && PRN_LEN == 0, 248)
        check(DELETE_COUNT == 1 && DELETE_DRIVES[0] == 3 && DELETE_DRIVES[1] == 0, 249)
        check(CLOSE_COUNT == 1 && FCB_OP_TRACE_LEN == 2 && FCB_OP_TRACE[0] == 1 && FCB_OP_TRACE[1] == 5, 250)
        check(DRIVE_WRITE1 == 0 && DRIVE_WRITE2 > 0 && DRIVE_WRITE3 == 0 && DRIVE_WRITE4 == 0, 253)
        println("Full-D root create trace: source close, C HEX delete; failed D PRN create not opened; C/D writes {DRIVE_WRITE2}/{DRIVE_WRITE3}")
        root_slot = 0
        while root_slot < 16 {
            var root_byte: u16 = 0
            while root_byte < 32 {
                check(std.ptr.read(full_d_root.offset((root_slot * 32 + root_byte) as! isize)) == (0x61 + root_slot + root_byte) as! u8, 251)
                root_byte = root_byte + 1
            }
            root_slot = root_slot + 1
        }
        full_d_name = 0
        while full_d_name < INPUT_LEN { check(DRIVE_DISK[(40960 + full_d_name as! usize)] == INPUT_BYTES[full_d_name as usize], 252); full_d_name = full_d_name + 1 }
        fat_snapshot = 0
        while fat_snapshot < 2048 {
            check(DRIVE_FATMEDIA[(2048 + fat_snapshot as! usize)] == FULL_CD_FAT_BEFORE[fat_snapshot as usize], 254)
            fat_snapshot = fat_snapshot + 1
        }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        var full_d_cache: u16 = 0
        while full_d_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(full_d_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(full_d_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(full_d_cache as! isize), 0)
            full_d_cache = full_d_cache + 1
        }
        READBACK_OPEN = 1
        var deleted_c_hex: [u8; 37] = [0; 37]
        deleted_c_hex[0] = 3
        deleted_c_hex[1] = 77; deleted_c_hex[2] = 73; deleted_c_hex[3] = 88; deleted_c_hex[4] = 69; deleted_c_hex[5] = 68
        deleted_c_hex[9] = 72; deleted_c_hex[10] = 69; deleted_c_hex[11] = 88
        var absent_d_prn: [u8; 37] = [0; 37]
        absent_d_prn[0] = 4
        absent_d_prn[1] = 77; absent_d_prn[2] = 73; absent_d_prn[3] = 88; absent_d_prn[4] = 69; absent_d_prn[5] = 68
        absent_d_prn[9] = 80; absent_d_prn[10] = 82; absent_d_prn[11] = 78
        check(kernel_fcb_open(2, deleted_c_hex.as_mut_ptr()) != 0, 255)
        check(kernel_fcb_open(3, absent_d_prn.as_mut_ptr()) != 0, 254)
        READBACK_OPEN = 0
        println("Full-D root failure: source close + C HEX delete only; failed D PRN never opened; occupied D root and both FAT mirrors unchanged; no payload writes; B source preserved")
        KEEP_VOLUME = 0
        MULTI_VOLUME = 0

        MULTI_VOLUME = 0
        MULTI_VOLUME = 0

        var star_input: [u8; 3] = [42,0,0]
        var wildcard_fcb: [u8; 16] = [0; 16]
        var parsed = parse29(star_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        FAT_READ_COUNT = 0
        FAT_WRITE_COUNT = 0
        WRITE_COUNT = 0
        check(parsed.code == 1 && wildcard_fcb[1] == 63 && wildcard_fcb[8] == 63 && wildcard_fcb[9] == 32, 35)
        var question_input: [u8; 4] = [65,63,0,0]
        wildcard_fcb = [0; 16]
        parsed = parse29(question_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        check(parsed.code == 1 && wildcard_fcb[1] == 65 && wildcard_fcb[2] == 63 && wildcard_fcb[3] == 32, 36)
        var star_ext_input: [u8; 8] = [78,65,77,69,46,42,0,0]
        wildcard_fcb = [0; 16]
        parsed = parse29(star_ext_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        check(parsed.code == 1 && wildcard_fcb[1] == 78 && wildcard_fcb[9] == 63 && wildcard_fcb[11] == 63, 37)

        reset()
        var wildcard_tail: [u8; 9] = [84,69,83,84,42,46,65,83,77]
        set_tail(wildcard_tail.as_mut_ptr(), 9)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_ENTRY == 1 && OPEN_NAME[0] == 84 && OPEN_NAME[3] == 84 && OPEN_NAME[4] == 63 && OPEN_NAME[7] == 63, 38)
        check(OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 39)
        // open_ent fills metadata but, like DOOPEN, preserves the wildcard name.
        check(CREATE_COUNT == 1 && CLOSE_COUNT == 1 && HEX_LEN == 0 && PRN_LEN == 0, 194)

        reset()
        set_tail(wildcard_tail.as_mut_ptr(), 0)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 0 && OPEN_NAME[0] == 32 && OPEN_EXT[0] == 65, 40)
        check(NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 41)

        reset()
        var drive_only_tail: [u8; 2] = [66,58]
        set_tail(drive_only_tail.as_mut_ptr(), 2)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_NAME[0] == 32 && OPEN_EXT[0] == 65, 42)
        check(NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 43)

        reset()
        var wildcard_file: [u8; 10] = [84,69,83,84,42,46,65,83,77,0]
        set_tail(wildcard_file.as_mut_ptr(), 9)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_ENTRY == 1 && CREATE_COUNT == 1 && CLOSE_COUNT == 1 && HEX_LEN == 0 && PRN_LEN == 0, 44)

        reset()
        var exact_file: [u8; 13] = [84,69,83,84,49,50,51,52,46,65,83,77,0]
        set_tail(exact_file.as_mut_ptr(), 12)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_ENTRY == 2 && HEX_OUT[9] == 65 && HEX_OUT[10] == 53 && HEX_OUT[11] == 53 && HEX_OUT[12] == 65, 45)

        reset()
        var wrong_ext_file: [u8; 10] = [79,84,72,69,82,46,65,83,77,0]
        set_tail(wrong_ext_file.as_mut_ptr(), 9)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_ENTRY == 0xFFFF && NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 48)

        reset()
        var missing_file: [u8; 12] = [78,79,78,69,45,84,72,69,82,69,0,0]
        set_tail(missing_file.as_mut_ptr(), 10)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_ENTRY == 0xFFFF && NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 49)

        reset()
        SOURCE_OVERRIDE = 1
        INPUT_LEN = 0
        while INPUT_LEN < 1024 {
            const pos = INPUT_LEN % 128
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), if pos == 126 { 13 } else if pos == 127 { 10 } else { 32 })
            INPUT_LEN = INPUT_LEN + 1
        }
        const fragmented_source = "ORG 100H\r\nDB 0A5H,5AH\r\nEND\r\n"
        var frag_i: u16 = 0
        while std.ptr.read(fragmented_source.as_ptr().offset(frag_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset((INPUT_LEN + frag_i) as! isize), std.ptr.read(fragmented_source.as_ptr().offset(frag_i as! isize)))
            frag_i = frag_i + 1
        }
        INPUT_LEN = INPUT_LEN + frag_i
        check(INPUT_LEN == 1052, 62)
        guest_main()
        const fragmented_hex = ":02010000A55AFE\r\n:0000000000\r\n"
        var fragmented_hex_len: u16 = 0
        while std.ptr.read(fragmented_hex.as_ptr().offset(fragmented_hex_len as! isize)) != 0 { fragmented_hex_len = fragmented_hex_len + 1 }
        check(HEX_LEN == fragmented_hex_len + 1 && HEX_OUT[fragmented_hex_len as usize] == 0x1A, 56)
        frag_i = 0
        while frag_i < fragmented_hex_len {
            check(HEX_OUT[frag_i as usize] == std.ptr.read(fragmented_hex.as_ptr().offset(frag_i as! isize)), 57)
            frag_i = frag_i + 1
        }
        check(READ_COUNT == 3 && READ_SECTORS[0] == 20 && READ_SECTORS[1] == 23 && READ_SECTORS[2] == 25, 58)
        println("Fragmented source final FCB record cursor: {LAST_RECORD}")
        // 1052 bytes take two full 512-byte records and a short one.
        check(LAST_RECORD == 3, 59)
        // Exercise production WRTEOF on the fragmented 1052-byte source.
        var eof_fcb: [u8; 37] = [0; 37]
        eof_fcb[1] = 84; eof_fcb[2] = 69; eof_fcb[3] = 83; eof_fcb[4] = 84
        eof_fcb[5] = 32; eof_fcb[6] = 32; eof_fcb[7] = 32; eof_fcb[8] = 32
        eof_fcb[9] = 65; eof_fcb[10] = 83; eof_fcb[11] = 77
        check(kernel_fcb_open_prod(0, eof_fcb.as_mut_ptr(), 0) == 0, 256)
        eof_fcb[14] = 1; eof_fcb[15] = 0
        eof_fcb[33] = 1; eof_fcb[34] = 2; eof_fcb[35] = 0; eof_fcb[36] = 0
        var eof_stage: u16 = 0
        while eof_stage < 37 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), eof_fcb[eof_stage as usize])
            eof_stage = eof_stage + 1
        }
        eof_stage = 0
        while eof_stage < 513 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + eof_stage) as! isize), INPUT_BYTES[eof_stage as usize])
            eof_stage = eof_stage + 1
        }
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 0
        DMA_SEG = 0
        DMA_OFF = 0x8000
        USER_SS = 0
        USER_BP = 0x7000
        std.ptr.write(DTA.as_mut_ptr(), 0xCC)
        const dispatch_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
        check(dispatch_status == BLOCK28_STATUS as! u16, 278)
        check(BLOCK28_STATUS == 0, 257)
        check(BLOCK28_ACTUAL == 0, 258)
        check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0, 279)
        check(DTA[0] == 0xCC, 280)
        check(PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 2 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 277)
        eof_stage = 0
        while eof_stage < 37 {
            eof_fcb[eof_stage as usize] = PSP[(0x4000 + eof_stage) as usize]
            eof_stage = eof_stage + 1
        }
        check(fcb_close(0, eof_fcb.as_mut_ptr()) == 0, 259)
        const truncated_entry = DIRMEDIA.as_mut_ptr().offset(32)
        check(std.ptr.read(truncated_entry.offset(26)) == 2 && std.ptr.read(truncated_entry.offset(27)) == 0, 260)
        check(std.ptr.read(truncated_entry.offset(28)) == 1 && std.ptr.read(truncated_entry.offset(29)) == 2 && std.ptr.read(truncated_entry.offset(30)) == 0 && std.ptr.read(truncated_entry.offset(31)) == 0, 261)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 7) == 0, 262)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0, 263)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0, 264)
        var eof_cache: u16 = 0
        while eof_cache < 3002 {
            std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0)
            eof_cache = eof_cache + 1
        }
        eof_cache = 0
        while eof_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0)
            eof_cache = eof_cache + 1
        }
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        var reopened_fcb: [u8; 37] = [0; 37]
        reopened_fcb[1] = 84; reopened_fcb[2] = 69; reopened_fcb[3] = 83; reopened_fcb[4] = 84
        reopened_fcb[5] = 32; reopened_fcb[6] = 32; reopened_fcb[7] = 32; reopened_fcb[8] = 32
        reopened_fcb[9] = 65; reopened_fcb[10] = 83; reopened_fcb[11] = 77
        const reopen_status = kernel_fcb_open_prod(0, reopened_fcb.as_mut_ptr(), 0)
        check(reopen_status == 0, 265)
        check(reopened_fcb[16] == 1 && reopened_fcb[17] == 2 && reopened_fcb[18] == 0 && reopened_fcb[19] == 0, 266)
        check(fcb_read_seq_far(0, reopened_fcb.as_mut_ptr(), 0, 0) == 0, 267)
        var eof_read: u16 = 0
        while eof_read < 128 { check(DTA[eof_read as usize] == INPUT_BYTES[eof_read as usize], 268); eof_read = eof_read + 1 }
        check(fcb_read_seq_far(0, reopened_fcb.as_mut_ptr(), 0, 0) == 0, 269)
        eof_read = 0
        while eof_read < 128 { check(DTA[eof_read as usize] == INPUT_BYTES[(128 + eof_read) as usize], 270); eof_read = eof_read + 1 }
        check(fcb_read_seq_far(0, reopened_fcb.as_mut_ptr(), 0, 0) == 0, 271)
        eof_read = 0
        while eof_read < 128 { check(DTA[eof_read as usize] == INPUT_BYTES[(256 + eof_read) as usize], 272); eof_read = eof_read + 1 }
        check(fcb_read_seq_far(0, reopened_fcb.as_mut_ptr(), 0, 0) == 0, 273)
        eof_read = 0
        while eof_read < 128 { check(DTA[eof_read as usize] == INPUT_BYTES[(384 + eof_read) as usize], 274); eof_read = eof_read + 1 }
        check(fcb_read_seq_far(0, reopened_fcb.as_mut_ptr(), 0, 0) == 3, 275)
        check(DTA[0] == INPUT_BYTES[512] && DTA[1] == 0, 276)
        println("WRTEOF 513-byte truncate passed: production random-block write, close, FAT mirrors, cache-cleared reopen and EOF")

        // Restore the original fragmented file and truncate exactly at one
        // cluster boundary through the extracted AH=28h dispatch branch.
        fat_set(FATIMG.as_mut_ptr(), 2, 5)
        fat_set(FATIMG.as_mut_ptr(), 5, 7)
        fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr(), 2, 5)
        fat_set(FATMEDIA.as_mut_ptr(), 5, 7)
        fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 26), 2)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 27), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 28), 28)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 29), 4)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 30), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 31), 0)
        eof_cache = 0
        while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        eof_cache = 0
        while eof_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0)
            eof_cache = eof_cache + 1
        }
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        var boundary_fcb: [u8; 37] = [0; 37]
        boundary_fcb[1] = 84; boundary_fcb[2] = 69; boundary_fcb[3] = 83; boundary_fcb[4] = 84
        boundary_fcb[5] = 32; boundary_fcb[6] = 32; boundary_fcb[7] = 32; boundary_fcb[8] = 32
        boundary_fcb[9] = 65; boundary_fcb[10] = 83; boundary_fcb[11] = 77
        check(kernel_fcb_open_prod(0, boundary_fcb.as_mut_ptr(), 0) == 0, 296)
        const boundary_neighbor3_before = fat_get(FATIMG.as_mut_ptr(), 3)
        const boundary_neighbor4_before = fat_get(FATIMG.as_mut_ptr(), 4)
        const boundary_neighbor6_before = fat_get(FATIMG.as_mut_ptr(), 6)
        boundary_fcb[14] = 1; boundary_fcb[15] = 0
        boundary_fcb[33] = 0; boundary_fcb[34] = 2; boundary_fcb[35] = 0; boundary_fcb[36] = 0
        eof_stage = 0
        while eof_stage < 37 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), boundary_fcb[eof_stage as usize])
            eof_stage = eof_stage + 1
        }
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 0
        DMA_SEG = 0
        DMA_OFF = 0x8000
        USER_SS = 0
        USER_BP = 0x7000
        std.ptr.write(DTA.as_mut_ptr(), 0xB6)
        const boundary_dispatch_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
        check(boundary_dispatch_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 297)
        check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xB6, 298)
        check(PSP[0x4000 + 12] == 4 && PSP[0x4000 + 13] == 0 && PSP[0x4000 + 32] == 0, 299)
        check(PSP[0x4000 + 33] == 0 && PSP[0x4000 + 34] == 2 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 300)
        eof_stage = 0
        while eof_stage < 37 {
            boundary_fcb[eof_stage as usize] = PSP[(0x4000 + eof_stage) as usize]
            eof_stage = eof_stage + 1
        }
        check(fcb_close(0, boundary_fcb.as_mut_ptr()) == 0, 301)
        const boundary_entry = DIRMEDIA.as_mut_ptr().offset(32)
        check(std.ptr.read(boundary_entry.offset(26)) == 2 && std.ptr.read(boundary_entry.offset(27)) == 0, 302)
        check(std.ptr.read(boundary_entry.offset(28)) == 0 && std.ptr.read(boundary_entry.offset(29)) == 2 && std.ptr.read(boundary_entry.offset(30)) == 0 && std.ptr.read(boundary_entry.offset(31)) == 0, 303)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0, 304)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr(), 5) == 0 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0, 305)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0, 306)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == boundary_neighbor3_before && fat_get(FATIMG.as_mut_ptr(), 4) == boundary_neighbor4_before && fat_get(FATIMG.as_mut_ptr(), 6) == boundary_neighbor6_before, 307)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == boundary_neighbor3_before && fat_get(FATMEDIA.as_mut_ptr(), 4) == boundary_neighbor4_before && fat_get(FATMEDIA.as_mut_ptr(), 6) == boundary_neighbor6_before, 308)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == boundary_neighbor3_before && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == boundary_neighbor4_before && fat_get(FATMEDIA.as_mut_ptr().offset(512), 6) == boundary_neighbor6_before, 314)
        eof_cache = 0
        while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        eof_cache = 0
        while eof_cache < 512 {
            std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0)
            std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0)
            eof_cache = eof_cache + 1
        }
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        var boundary_reopen: [u8; 37] = [0; 37]
        boundary_reopen[1] = 84; boundary_reopen[2] = 69; boundary_reopen[3] = 83; boundary_reopen[4] = 84
        boundary_reopen[5] = 32; boundary_reopen[6] = 32; boundary_reopen[7] = 32; boundary_reopen[8] = 32
        boundary_reopen[9] = 65; boundary_reopen[10] = 83; boundary_reopen[11] = 77
        check(kernel_fcb_open_prod(0, boundary_reopen.as_mut_ptr(), 0) == 0, 309)
        check(boundary_reopen[16] == 0 && boundary_reopen[17] == 2 && boundary_reopen[18] == 0 && boundary_reopen[19] == 0, 310)
        eof_read = 0
        while eof_read < 4 {
            std.ptr.write(DTA.as_mut_ptr(), 0xE9)
            check(fcb_read_seq_far(0, boundary_reopen.as_mut_ptr(), 0, 0) == 0, 311)
            var boundary_byte: u16 = 0
            while boundary_byte < 128 {
                check(DTA[boundary_byte as usize] == INPUT_BYTES[(eof_read * 128 + boundary_byte) as usize], 312)
                boundary_byte = boundary_byte + 1
            }
            eof_read = eof_read + 1
        }
        std.ptr.write(DTA.as_mut_ptr(), 0xE9)
        check(fcb_read_seq_far(0, boundary_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xE9, 313)
        println("WRTEOF 512-byte truncate passed: production AH=28 dispatch, close, both FAT mirrors, packed neighbors, cache-cleared independent readback and immediate EOF")

        // Restore the original fragmented file, then exercise WRTEOF at RR=0.
        // The earlier 513-byte case remains an independent regression fixture.
        fat_set(FATIMG.as_mut_ptr(), 2, 5)
        fat_set(FATIMG.as_mut_ptr(), 5, 7)
        fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr(), 2, 5)
        fat_set(FATMEDIA.as_mut_ptr(), 5, 7)
        fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
        const zero_neighbor3 = fat_get(FATIMG.as_mut_ptr(), 3)
        const zero_neighbor4 = fat_get(FATIMG.as_mut_ptr(), 4)
        const zero_neighbor6 = fat_get(FATIMG.as_mut_ptr(), 6)
        check(zero_neighbor3 == fat_get(FATMEDIA.as_mut_ptr(), 3) && zero_neighbor4 == fat_get(FATMEDIA.as_mut_ptr(), 4) && zero_neighbor6 == fat_get(FATMEDIA.as_mut_ptr(), 6), 294)
        check(zero_neighbor3 == fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) && zero_neighbor4 == fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) && zero_neighbor6 == fat_get(FATMEDIA.as_mut_ptr().offset(512), 6), 295)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 26), 2)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 27), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 28), 28)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 29), 4)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 30), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(32 + 31), 0)
        eof_fcb[14] = 1; eof_fcb[15] = 0
        eof_fcb[16] = 28; eof_fcb[17] = 4; eof_fcb[18] = 0; eof_fcb[19] = 0
        eof_fcb[25] = 2; eof_fcb[26] = 0
        eof_fcb[12] = 0x34; eof_fcb[13] = 0x12; eof_fcb[32] = 0x56
        eof_fcb[33] = 0; eof_fcb[34] = 0; eof_fcb[35] = 0; eof_fcb[36] = 0
        eof_stage = 0
        while eof_stage < 37 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), eof_fcb[eof_stage as usize])
            eof_stage = eof_stage + 1
        }
        BLOCK28_DS = 0
        BLOCK28_DX = 0x4000
        BLOCK28_CX = 0
        DMA_SEG = 0
        DMA_OFF = 0x8000
        USER_SS = 0
        USER_BP = 0x7000
        std.ptr.write(DTA.as_mut_ptr(), 0xD7)
        const zero_dispatch_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
        check(zero_dispatch_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 281)
        check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xD7, 282)
        check(PSP[0x4000 + 12] == 0 && PSP[0x4000 + 13] == 0 && PSP[0x4000 + 32] == 0, 283)
        check(PSP[0x4000 + 33] == 0 && PSP[0x4000 + 34] == 0 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 284)
        eof_stage = 0
        while eof_stage < 37 {
            eof_fcb[eof_stage as usize] = PSP[(0x4000 + eof_stage) as usize]
            eof_stage = eof_stage + 1
        }
        check(fcb_close(0, eof_fcb.as_mut_ptr()) == 0, 285)
        const zero_entry = DIRMEDIA.as_mut_ptr().offset(32)
        check(std.ptr.read(zero_entry.offset(26)) == 0 && std.ptr.read(zero_entry.offset(27)) == 0, 286)
        check(std.ptr.read(zero_entry.offset(28)) == 0 && std.ptr.read(zero_entry.offset(29)) == 0 && std.ptr.read(zero_entry.offset(30)) == 0 && std.ptr.read(zero_entry.offset(31)) == 0, 287)
        var zero_fat: u16 = 2
        while zero_fat <= 7 {
            if zero_fat != 3 && zero_fat != 4 && zero_fat != 6 {
                check(fat_get(FATIMG.as_mut_ptr(), zero_fat) == 0, 288)
                check(fat_get(FATMEDIA.as_mut_ptr(), zero_fat) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), zero_fat) == 0, 289)
            }
            zero_fat = zero_fat + 1
        }
        check(fat_get(FATIMG.as_mut_ptr(), 3) == zero_neighbor3 && fat_get(FATIMG.as_mut_ptr(), 4) == zero_neighbor4 && fat_get(FATIMG.as_mut_ptr(), 6) == zero_neighbor6, 290)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == zero_neighbor3 && fat_get(FATMEDIA.as_mut_ptr(), 4) == zero_neighbor4 && fat_get(FATMEDIA.as_mut_ptr(), 6) == zero_neighbor6 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == zero_neighbor3 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == zero_neighbor4 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 6) == zero_neighbor6, 293)
        eof_cache = 0
        while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        eof_cache = 0
        while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        var zero_reopen: [u8; 37] = [0; 37]
        zero_reopen[1] = 84; zero_reopen[2] = 69; zero_reopen[3] = 83; zero_reopen[4] = 84
        zero_reopen[5] = 32; zero_reopen[6] = 32; zero_reopen[7] = 32; zero_reopen[8] = 32
        zero_reopen[9] = 65; zero_reopen[10] = 83; zero_reopen[11] = 77
        check(kernel_fcb_open_prod(0, zero_reopen.as_mut_ptr(), 0) == 0, 291)
        std.ptr.write(DTA.as_mut_ptr(), 0xD7)
        check(fcb_read_seq_far(0, zero_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xD7, 292)
        println("WRTEOF zero-byte truncate passed: fragmented chain released in both FAT mirrors, close and cache-cleared immediate EOF")
        var extension_case: u8 = 0
        while extension_case < 2 {
            fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 2)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), INPUT_LEN as! u8)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), (INPUT_LEN >> 8) as! u8)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
            eof_cache = 0
            while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            eof_cache = 0
            while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var extension_fcb: [u8; 37] = [0; 37]
            extension_fcb[1] = 84; extension_fcb[2] = 69; extension_fcb[3] = 83; extension_fcb[4] = 84
            extension_fcb[5] = 32; extension_fcb[6] = 32; extension_fcb[7] = 32; extension_fcb[8] = 32
            extension_fcb[9] = 65; extension_fcb[10] = 83; extension_fcb[11] = 77
            check(kernel_fcb_open_prod(0, extension_fcb.as_mut_ptr(), 0) == 0, 315)
            const extension_target: u16 = if extension_case == 0 { 1100 } else { 1537 }
            extension_fcb[14] = 1; extension_fcb[15] = 0
            extension_fcb[33] = extension_target as! u8; extension_fcb[34] = (extension_target >> 8) as! u8
            eof_stage = 0
            while eof_stage < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), extension_fcb[eof_stage as usize]); eof_stage = eof_stage + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
            DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            std.ptr.write(DTA.as_mut_ptr(), 0xA7)
            const extension_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(extension_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 316)
            check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xA7, 317)
            check(PSP[0x4000 + 12] == (extension_target / 128) as! u8 && PSP[0x4000 + 32] == (extension_target % 128) as! u8, 318)
            check(PSP[0x4000 + 33] == extension_target as! u8 && PSP[0x4000 + 34] == (extension_target >> 8) as! u8 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 319)
            eof_stage = 0
            while eof_stage < 37 { extension_fcb[eof_stage as! usize] = PSP[(0x4000 + eof_stage) as! usize]; eof_stage = eof_stage + 1 }
            check(fcb_close(0, extension_fcb.as_mut_ptr()) == 0, 320)
            const extension_entry = DIRMEDIA.as_mut_ptr().offset(32)
            check(std.ptr.read(extension_entry.offset(26)) == 2 && std.ptr.read(extension_entry.offset(27)) == 0, 321)
            check(std.ptr.read(extension_entry.offset(28)) == extension_target as! u8 && std.ptr.read(extension_entry.offset(29)) == (extension_target >> 8) as! u8 && std.ptr.read(extension_entry.offset(30)) == 0 && std.ptr.read(extension_entry.offset(31)) == 0, 322)
            const extension_last = fat_get(FATIMG.as_mut_ptr(), 7)
            if extension_case == 0 { check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && extension_last == 0xFFF, 323) }
            else { check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && extension_last >= 2 && extension_last <= 80 && fat_get(FATIMG.as_mut_ptr(), extension_last) == 0xFFF, 323) }
            check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == extension_last && fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == extension_last, 324)
            if extension_case != 0 { check(fat_get(FATMEDIA.as_mut_ptr(), extension_last) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), extension_last) == 0xFFF, 325) }
            eof_cache = 0
            while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            READ_COUNT = 0
            eof_cache = 0
            while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var extension_reopen: [u8; 37] = [0; 37]
            extension_reopen[1] = 84; extension_reopen[2] = 69; extension_reopen[3] = 83; extension_reopen[4] = 84
            extension_reopen[5] = 32; extension_reopen[6] = 32; extension_reopen[7] = 32; extension_reopen[8] = 32
            extension_reopen[9] = 65; extension_reopen[10] = 83; extension_reopen[11] = 77
            check(kernel_fcb_open_prod(0, extension_reopen.as_mut_ptr(), 0) == 0, 326)
            check(extension_reopen[16] == extension_target as! u8 && extension_reopen[17] == (extension_target >> 8) as! u8, 327)
            var extension_read: u16 = 0
            while extension_read < INPUT_LEN {
                const read_status = fcb_read_seq_far(0, extension_reopen.as_mut_ptr(), 0, 0)
                var check_byte: u16 = 0
                while check_byte < 128 && extension_read + check_byte < INPUT_LEN {
                    check(DTA[check_byte as! usize] == INPUT_BYTES[(extension_read + check_byte) as! usize], 328)
                    check_byte = check_byte + 1
                }
                extension_read = extension_read + 128
                if extension_read < extension_target { check(read_status == 0, 329) }
            }
            while extension_read < extension_target {
                const read_status = fcb_read_seq_far(0, extension_reopen.as_mut_ptr(), 0, 0)
                extension_read = extension_read + (if extension_target - extension_read < 128 { extension_target - extension_read } else { 128 as! u16 })
                if extension_read == extension_target { check(read_status == 3, 330) } else { check(read_status == 0, 331) }
            }
            std.ptr.write(DTA.as_mut_ptr(), 0xA7)
            check(fcb_read_seq_far(0, extension_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xA7, 332)
            println("WRTEOF extension passed: target {extension_target}, production AH=28 dispatch, close, mirrored allocation, cache-cleared prefix and EOF")
            extension_case = extension_case + 1
        }
        // Extend a zero-length file whose directory entry has no first cluster.
        var empty_init: u16 = 2
        while empty_init <= 80 {
            fat_set(FATIMG.as_mut_ptr(), empty_init, 0)
            fat_set(FATMEDIA.as_mut_ptr(), empty_init, 0)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), empty_init, 0)
            empty_init = empty_init + 1
        }
        fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
        fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
        var empty_extension_fcb: [u8; 37] = [0; 37]
        empty_extension_fcb[1] = 84; empty_extension_fcb[2] = 69; empty_extension_fcb[3] = 83; empty_extension_fcb[4] = 84
        empty_extension_fcb[5] = 32; empty_extension_fcb[6] = 32; empty_extension_fcb[7] = 32; empty_extension_fcb[8] = 32
        empty_extension_fcb[9] = 65; empty_extension_fcb[10] = 83; empty_extension_fcb[11] = 77
        check(kernel_fcb_open_prod(0, empty_extension_fcb.as_mut_ptr(), 0) == 0, 367)
        check(empty_extension_fcb[25] == 0 && empty_extension_fcb[26] == 0 && empty_extension_fcb[16] == 0 && empty_extension_fcb[17] == 0, 368)
        empty_extension_fcb[14] = 1; empty_extension_fcb[15] = 0
        empty_extension_fcb[33] = 1; empty_extension_fcb[34] = 6
        eof_stage = 0
        while eof_stage < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), empty_extension_fcb[eof_stage as usize]); eof_stage = eof_stage + 1 }
        BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
        DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
        std.ptr.write(DTA.as_mut_ptr(), 0xA9)
        const empty_extension_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
        check(empty_extension_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 369)
        check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xA9, 370)
        check(PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 6 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 371)
        eof_stage = 0
        while eof_stage < 37 { empty_extension_fcb[eof_stage as! usize] = PSP[(0x4000 + eof_stage) as! usize]; eof_stage = eof_stage + 1 }
        check(fcb_close(0, empty_extension_fcb.as_mut_ptr()) == 0, 372)
        const empty_extension_entry = DIRMEDIA.as_mut_ptr().offset(32)
        const empty_allocated = (std.ptr.read(empty_extension_entry.offset(26)) as! u16) | ((std.ptr.read(empty_extension_entry.offset(27)) as! u16) << 8)
        check(empty_allocated >= 2 && empty_allocated <= 80, 373)
        check(std.ptr.read(empty_extension_entry.offset(28)) == 1 && std.ptr.read(empty_extension_entry.offset(29)) == 6 && std.ptr.read(empty_extension_entry.offset(30)) == 0 && std.ptr.read(empty_extension_entry.offset(31)) == 0, 374)
        check(empty_allocated == 3, 375)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 376)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0xFFF, 392)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0xFFF, 393)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 4 && fat_get(FATIMG.as_mut_ptr(), 4) == 6 && fat_get(FATIMG.as_mut_ptr(), 6) == 8 && fat_get(FATIMG.as_mut_ptr(), 8) == 0xFFF, 377)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == 4 && fat_get(FATMEDIA.as_mut_ptr(), 4) == 6 && fat_get(FATMEDIA.as_mut_ptr(), 6) == 8 && fat_get(FATMEDIA.as_mut_ptr(), 8) == 0xFFF, 394)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == 4 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == 6 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 6) == 8 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 8) == 0xFFF, 395)
        var empty_neighbor: u16 = 9
        while empty_neighbor <= 80 {
            check(fat_get(FATIMG.as_mut_ptr(), empty_neighbor) == 0 && fat_get(FATMEDIA.as_mut_ptr(), empty_neighbor) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), empty_neighbor) == 0, 396)
            empty_neighbor = empty_neighbor + 1
        }
        eof_cache = 0
        while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        eof_cache = 0
        while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var empty_reopen: [u8; 37] = [0; 37]
        empty_reopen[1] = 84; empty_reopen[2] = 69; empty_reopen[3] = 83; empty_reopen[4] = 84
        empty_reopen[5] = 32; empty_reopen[6] = 32; empty_reopen[7] = 32; empty_reopen[8] = 32
        empty_reopen[9] = 65; empty_reopen[10] = 83; empty_reopen[11] = 77
        check(kernel_fcb_open_prod(0, empty_reopen.as_mut_ptr(), 0) == 0, 378)
        check(empty_reopen[16] == 1 && empty_reopen[17] == 6 && empty_reopen[25] == empty_allocated as! u8, 379)
        var empty_read: u16 = 0
        var empty_read_records: u16 = 0
        var empty_read_status: u8 = 0
        while empty_read < 1537 {
            empty_read_status = fcb_read_seq_far(0, empty_reopen.as_mut_ptr(), 0, 0)
            empty_read_records = empty_read_records + 1
            empty_read = empty_read + 128
            if empty_read < 1537 { check(empty_read_status == 0, 380) } else { check(empty_read_status == 3, 381) }
        }
        check(empty_read_records == 13 && empty_read == 1664, 382)
        var empty_padding: u16 = 1
        while empty_padding < 128 {
            check(DTA[empty_padding as usize] == 0, 383)
            empty_padding = empty_padding + 1
        }
        std.ptr.write(DTA.as_mut_ptr(), 0xA9)
        check(fcb_read_seq_far(0, empty_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xA9, 383)
        println("WRTEOF empty-file extension passed: first cluster allocated, production close/mirrors, cache-cleared prefix and EOF; gap bytes unchecked")

        // With every FAT cluster occupied, extending a zero-length file fails atomically.
        var empty_full_cluster: u16 = 2
        while empty_full_cluster <= 80 {
            fat_set(FATIMG.as_mut_ptr(), empty_full_cluster, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), empty_full_cluster, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), empty_full_cluster, 0xFFF)
            empty_full_cluster = empty_full_cluster + 1
        }
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 0); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), 0); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), 0)
        std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
        eof_cache = 0
        while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
        FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var empty_full_fcb: [u8; 37] = [0; 37]
        empty_full_fcb[1] = 84; empty_full_fcb[2] = 69; empty_full_fcb[3] = 83; empty_full_fcb[4] = 84
        empty_full_fcb[5] = 32; empty_full_fcb[6] = 32; empty_full_fcb[7] = 32; empty_full_fcb[8] = 32
        empty_full_fcb[9] = 65; empty_full_fcb[10] = 83; empty_full_fcb[11] = 77
        check(kernel_fcb_open_prod(0, empty_full_fcb.as_mut_ptr(), 0) == 0, 384)
        empty_full_fcb[14] = 1; empty_full_fcb[15] = 0; empty_full_fcb[33] = 1; empty_full_fcb[34] = 6
        eof_stage = 0
        while eof_stage < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), empty_full_fcb[eof_stage as usize]); eof_stage = eof_stage + 1 }
        BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
        DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
        std.ptr.write(DTA.as_mut_ptr(), 0xB8)
        const empty_full_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
        check(empty_full_status == 1 && BLOCK28_STATUS == 1 && BLOCK28_ACTUAL == 0, 385)
        check(PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 6 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 386)
        eof_stage = 0
        while eof_stage < 37 { empty_full_fcb[eof_stage as! usize] = PSP[(0x4000 + eof_stage) as! usize]; eof_stage = eof_stage + 1 }
        check(fcb_close(0, empty_full_fcb.as_mut_ptr()) == 0, 387)
        const empty_full_entry = DIRMEDIA.as_mut_ptr().offset(32)
        check(std.ptr.read(empty_full_entry.offset(26)) == 0 && std.ptr.read(empty_full_entry.offset(27)) == 0, 388)
        check(std.ptr.read(empty_full_entry.offset(28)) == 0 && std.ptr.read(empty_full_entry.offset(29)) == 0 && std.ptr.read(empty_full_entry.offset(30)) == 0 && std.ptr.read(empty_full_entry.offset(31)) == 0, 389)
        empty_full_cluster = 2
        while empty_full_cluster <= 80 {
            check(fat_get(FATIMG.as_mut_ptr(), empty_full_cluster) == 0xFFF, 390)
            check(fat_get(FATMEDIA.as_mut_ptr(), empty_full_cluster) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), empty_full_cluster) == 0xFFF, 391)
            empty_full_cluster = empty_full_cluster + 1
        }
        println("WRTEOF empty-file full-disk failure passed: zero first cluster/size retained and no FAT allocation")
        var failed_extension_case: u8 = 0
        while failed_extension_case < 2 {
            var full_cluster: u16 = 2
            while full_cluster <= 80 {
                fat_set(FATIMG.as_mut_ptr(), full_cluster, 0xFFF)
                fat_set(FATMEDIA.as_mut_ptr(), full_cluster, 0xFFF)
                fat_set(FATMEDIA.as_mut_ptr().offset(512), full_cluster, 0xFFF)
                full_cluster = full_cluster + 1
            }
            fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
            if failed_extension_case == 1 {
                fat_set(FATIMG.as_mut_ptr(), 8, 0)
                fat_set(FATMEDIA.as_mut_ptr(), 8, 0)
                fat_set(FATMEDIA.as_mut_ptr().offset(512), 8, 0)
            }
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 2)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), INPUT_LEN as! u8)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), (INPUT_LEN >> 8) as! u8)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
            eof_cache = 0
            while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            eof_cache = 0
            while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var failed_extension_fcb: [u8; 37] = [0; 37]
            failed_extension_fcb[1] = 84; failed_extension_fcb[2] = 69; failed_extension_fcb[3] = 83; failed_extension_fcb[4] = 84
            failed_extension_fcb[5] = 32; failed_extension_fcb[6] = 32; failed_extension_fcb[7] = 32; failed_extension_fcb[8] = 32
            failed_extension_fcb[9] = 65; failed_extension_fcb[10] = 83; failed_extension_fcb[11] = 77
            check(kernel_fcb_open_prod(0, failed_extension_fcb.as_mut_ptr(), 0) == 0, 333)
            failed_extension_fcb[14] = 1; failed_extension_fcb[15] = 0
            failed_extension_fcb[33] = 0x01; failed_extension_fcb[34] = 0x08
            failed_extension_fcb[35] = 0; failed_extension_fcb[36] = 0
            eof_stage = 0
            while eof_stage < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), failed_extension_fcb[eof_stage as usize]); eof_stage = eof_stage + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
            DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            std.ptr.write(DTA.as_mut_ptr(), 0xB9)
            const failed_extension_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(failed_extension_status == 1 && BLOCK28_STATUS == 1, 334)
            check(BLOCK28_ACTUAL == 0 && PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xB9, 335)
            check(PSP[0x4000 + 12] == 16 && PSP[0x4000 + 13] == 0 && PSP[0x4000 + 32] == 1, 336)
            check(PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 8 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 347)
            eof_stage = 0
            while eof_stage < 37 { failed_extension_fcb[eof_stage as! usize] = PSP[(0x4000 + eof_stage) as! usize]; eof_stage = eof_stage + 1 }
            check(fcb_close(0, failed_extension_fcb.as_mut_ptr()) == 0, 337)
            const failed_extension_entry = DIRMEDIA.as_mut_ptr().offset(32)
            check(std.ptr.read(failed_extension_entry.offset(26)) == 2 && std.ptr.read(failed_extension_entry.offset(27)) == 0, 338)
            check(std.ptr.read(failed_extension_entry.offset(28)) == INPUT_LEN as! u8 && std.ptr.read(failed_extension_entry.offset(29)) == (INPUT_LEN >> 8) as! u8 && std.ptr.read(failed_extension_entry.offset(30)) == 0 && std.ptr.read(failed_extension_entry.offset(31)) == 0, 339)
            full_cluster = 2
            while full_cluster <= 80 {
                const expected = if full_cluster == 2 { 5 } else if full_cluster == 5 { 7 } else if full_cluster == 7 { 0xFFF } else if full_cluster == 8 && failed_extension_case == 1 { 0 } else { 0xFFF }
                check(fat_get(FATIMG.as_mut_ptr(), full_cluster) == expected, 340)
                check(fat_get(FATMEDIA.as_mut_ptr(), full_cluster) == expected && fat_get(FATMEDIA.as_mut_ptr().offset(512), full_cluster) == expected, 341)
                full_cluster = full_cluster + 1
            }
            eof_cache = 0
            while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            eof_cache = 0
            while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var failed_extension_reopen: [u8; 37] = [0; 37]
            failed_extension_reopen[1] = 84; failed_extension_reopen[2] = 69; failed_extension_reopen[3] = 83; failed_extension_reopen[4] = 84
            failed_extension_reopen[5] = 32; failed_extension_reopen[6] = 32; failed_extension_reopen[7] = 32; failed_extension_reopen[8] = 32
            failed_extension_reopen[9] = 65; failed_extension_reopen[10] = 83; failed_extension_reopen[11] = 77
            check(kernel_fcb_open_prod(0, failed_extension_reopen.as_mut_ptr(), 0) == 0, 342)
            check(failed_extension_reopen[16] == INPUT_LEN as! u8 && failed_extension_reopen[17] == (INPUT_LEN >> 8) as! u8 && failed_extension_reopen[18] == 0 && failed_extension_reopen[19] == 0, 343)
            eof_read = 0
            while eof_read < INPUT_LEN {
                const failed_read_status = fcb_read_seq_far(0, failed_extension_reopen.as_mut_ptr(), 0, 0)
                var failed_read_byte: u16 = 0
                while failed_read_byte < 128 && eof_read + failed_read_byte < INPUT_LEN {
                    check(DTA[failed_read_byte as! usize] == INPUT_BYTES[(eof_read + failed_read_byte) as! usize], 344)
                    failed_read_byte = failed_read_byte + 1
                }
                eof_read = eof_read + 128
                if eof_read < INPUT_LEN { check(failed_read_status == 0, 345) }
            }
            std.ptr.write(DTA.as_mut_ptr(), 0xB9)
            check(fcb_read_seq_far(0, failed_extension_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xB9, 346)
            if failed_extension_case == 1 {
                var retry_free: u16 = 0
                full_cluster = 2
                while full_cluster <= 80 {
                    if fat_get(FATMEDIA.as_mut_ptr(), full_cluster) == 0 { retry_free = retry_free + 1 }
                    full_cluster = full_cluster + 1
                }
                check(retry_free == 1, 362)
                var retry_dir_before: [u8; 512] = [0; 512]
                eof_cache = 0
                while eof_cache < 512 { retry_dir_before[eof_cache as usize] = DIRMEDIA[eof_cache as usize]; eof_cache = eof_cache + 1 }
                failed_extension_reopen[33] = 1537 as! u8
                failed_extension_reopen[34] = (1537 >> 8) as! u8
                failed_extension_reopen[14] = 1
                failed_extension_reopen[15] = 0
                failed_extension_reopen[35] = 0
                failed_extension_reopen[36] = 0
                eof_stage = 0
                while eof_stage < 37 {
                    std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + eof_stage) as! isize), failed_extension_reopen[eof_stage as usize])
                    eof_stage = eof_stage + 1
                }
                check(PSP[0x4000 + 14] == 1 && PSP[0x4000 + 15] == 0 && PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 6 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0, 364)
                BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
                DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
                const retry_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
                eof_stage = 0
                while eof_stage < 37 {
                    failed_extension_reopen[eof_stage as! usize] = PSP[(0x4000 + eof_stage) as usize]
                    eof_stage = eof_stage + 1
                }
                check(retry_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 348)
                check(failed_extension_reopen[33] == 1 && failed_extension_reopen[34] == 6 && failed_extension_reopen[35] == 0 && failed_extension_reopen[36] == 0, 363)
                check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xB9, 365)
                check(fcb_close(0, failed_extension_reopen.as_mut_ptr()) == 0, 349)
                eof_cache = 0
                while eof_cache < 512 {
                    if eof_cache < 32 || eof_cache >= 64 { check(DIRMEDIA[eof_cache as usize] == retry_dir_before[eof_cache as usize], 366) }
                    eof_cache = eof_cache + 1
                }
                check(std.ptr.read(failed_extension_entry.offset(26)) == 2 && std.ptr.read(failed_extension_entry.offset(27)) == 0, 350)
                check(std.ptr.read(failed_extension_entry.offset(28)) == 1 && std.ptr.read(failed_extension_entry.offset(29)) == 6 && std.ptr.read(failed_extension_entry.offset(30)) == 0 && std.ptr.read(failed_extension_entry.offset(31)) == 0, 351)
                full_cluster = 2
                while full_cluster <= 80 {
                    const expected = if full_cluster == 2 { 5 } else if full_cluster == 5 { 7 } else if full_cluster == 7 { 8 } else { 0xFFF }
                    check(fat_get(FATIMG.as_mut_ptr(), full_cluster) == expected, 352)
                    check(fat_get(FATMEDIA.as_mut_ptr(), full_cluster) == expected && fat_get(FATMEDIA.as_mut_ptr().offset(512), full_cluster) == expected, 353)
                    full_cluster = full_cluster + 1
                }
                eof_cache = 0
                while eof_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
                eof_cache = 0
                while eof_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(eof_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(eof_cache as! isize), 0); eof_cache = eof_cache + 1 }
                FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
                var retry_reopen: [u8; 37] = [0; 37]
                retry_reopen[1] = 84; retry_reopen[2] = 69; retry_reopen[3] = 83; retry_reopen[4] = 84
                retry_reopen[5] = 32; retry_reopen[6] = 32; retry_reopen[7] = 32; retry_reopen[8] = 32
                retry_reopen[9] = 65; retry_reopen[10] = 83; retry_reopen[11] = 77
                check(kernel_fcb_open_prod(0, retry_reopen.as_mut_ptr(), 0) == 0, 355)
                check(retry_reopen[16] == 1 && retry_reopen[17] == 6 && retry_reopen[18] == 0 && retry_reopen[19] == 0, 356)
                eof_read = 0
                while eof_read < 1052 {
                    const retry_read_status = fcb_read_seq_far(0, retry_reopen.as_mut_ptr(), 0, 0)
                    var retry_byte: u16 = 0
                    while retry_byte < 128 && eof_read + retry_byte < 1052 {
                        check(DTA[retry_byte as! usize] == INPUT_BYTES[(eof_read + retry_byte) as! usize], 357)
                        retry_byte = retry_byte + 1
                    }
                    eof_read = eof_read + 128
                    if eof_read < 1052 { check(retry_read_status == 0, 358) }
                }
                eof_read = 1052
                while eof_read < 1537 {
                    const retry_read_status = fcb_read_seq_far(0, retry_reopen.as_mut_ptr(), 0, 0)
                    eof_read = eof_read + 128
                    if eof_read < 1537 { check(retry_read_status == 0, 359) } else { check(retry_read_status == 3, 360) }
                }
                std.ptr.write(DTA.as_mut_ptr(), 0xB9)
                check(fcb_read_seq_far(0, retry_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xB9, 361)
            }
            println("WRTEOF failed extension passed: insufficient space with {failed_extension_case} available clusters, cursor and original 1052-byte file retained after cache-cleared reopen")
            failed_extension_case = failed_extension_case + 1
        }
        frag_i = 0
        while frag_i < INPUT_LEN {
            check(SRCBUF[frag_i as usize] == INPUT_BYTES[frag_i as usize], 60)

            frag_i = frag_i + 1
        }
        var reserved_cluster: u16 = 0
        reset()
        SOURCE_OVERRIDE = 1
        DISK_FULL = 0
        INPUT_LEN = 0
        const large_header = "ORG 100H\r\n"
        var large_i: u16 = 0
        while std.ptr.read(large_header.as_ptr().offset(large_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(large_header.as_ptr().offset(large_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            large_i = large_i + 1
        }
        const large_line = "DB \"ABCDEFGHIJKLMNOP\"\r\n"
        var line_no: u16 = 0
        while line_no < 40 {
            large_i = 0
            while std.ptr.read(large_line.as_ptr().offset(large_i as! isize)) != 0 {
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(large_line.as_ptr().offset(large_i as! isize)))
                INPUT_LEN = INPUT_LEN + 1
                large_i = large_i + 1
            }
            line_no = line_no + 1
        }
        const large_end = "END\r\n"
        large_i = 0
        while std.ptr.read(large_end.as_ptr().offset(large_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(large_end.as_ptr().offset(large_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            large_i = large_i + 1
        }
        check(INPUT_LEN == 935, 95)
        guest_main()
        check(HEX_LEN == 1619 && PRN_LEN == 3944, 96)
        check(HEX_FCB[25] != PRN_FCB[25], 97)
        check(fat_get(FATIMG.as_mut_ptr(), HEX_FCB[25] as! u16) != 0xFFF, 98)
        check(fat_get(FATIMG.as_mut_ptr(), PRN_FCB[25] as! u16) != 0xFFF, 99)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 116)
        check(SRCBUF[0] == 79 && SRCBUF[1] == 82 && SRCBUF[2] == 71 && SRCBUF[3] == 32, 100)
        large_i = 0
        while large_i < INPUT_LEN {
            check(SRCBUF[large_i as usize] == INPUT_BYTES[large_i as usize], 101)
            large_i = large_i + 1
        }
        const hex_start = HEX_FCB[25] as! u16
        const prn_start = PRN_FCB[25] as! u16
        var hex_next = fat_get(FATIMG.as_mut_ptr(), hex_start)
        var prn_next = fat_get(FATIMG.as_mut_ptr(), prn_start)
        check(hex_next != 0xFFF && prn_next != 0xFFF && hex_next != prn_next, 102)
        var hex_clusters: u16 = 2
        var prn_clusters: u16 = 2
        while fat_get(FATIMG.as_mut_ptr(), hex_next) != 0xFFF {
            hex_next = fat_get(FATIMG.as_mut_ptr(), hex_next)
            hex_clusters = hex_clusters + 1
        }
        while fat_get(FATIMG.as_mut_ptr(), prn_next) != 0xFFF {
            prn_next = fat_get(FATIMG.as_mut_ptr(), prn_next)
            prn_clusters = prn_clusters + 1
        }
        check(hex_start == 4 && hex_next == 16 && hex_clusters == 4, 117)
        check(prn_start == 3 && prn_next == 15 && prn_clusters == 8, 118)
        check(fat_get(FATIMG.as_mut_ptr(), 4) == 9 && fat_get(FATIMG.as_mut_ptr(), 9) == 12 && fat_get(FATIMG.as_mut_ptr(), 12) == 16, 119)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 6 && fat_get(FATIMG.as_mut_ptr(), 6) == 8 && fat_get(FATIMG.as_mut_ptr(), 8) == 10 && fat_get(FATIMG.as_mut_ptr(), 10) == 11 && fat_get(FATIMG.as_mut_ptr(), 11) == 13 && fat_get(FATIMG.as_mut_ptr(), 13) == 14 && fat_get(FATIMG.as_mut_ptr(), 14) == 15, 120)
        check(hex_start != prn_start && hex_start != 2 && prn_start != 2, 121)
        check(hex_next != 2 && hex_next != 5 && hex_next != 7 && prn_next != 2 && prn_next != 5 && prn_next != 7, 122)
        check(hex_clusters >= 2 && prn_clusters >= 2, 103)
        var chain_cluster = hex_start
        while chain_cluster != 0xFFF {
            check(fat_get(FATMEDIA.as_mut_ptr(), chain_cluster) == fat_get(FATIMG.as_mut_ptr(), chain_cluster), 104)
            check(fat_get(FATMEDIA.as_mut_ptr().offset(512), chain_cluster) == fat_get(FATIMG.as_mut_ptr(), chain_cluster), 105)
            chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
        }
        chain_cluster = prn_start
        while chain_cluster != 0xFFF {
            check(fat_get(FATMEDIA.as_mut_ptr(), chain_cluster) == fat_get(FATIMG.as_mut_ptr(), chain_cluster), 106)
            check(fat_get(FATMEDIA.as_mut_ptr().offset(512), chain_cluster) == fat_get(FATIMG.as_mut_ptr(), chain_cluster), 107)
            chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
        }
        var source_cluster: u16 = 2
        while source_cluster != 0xFFF {
            chain_cluster = hex_start
            while chain_cluster != 0xFFF {
                check(source_cluster != chain_cluster, 123)
                chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
            }
            chain_cluster = prn_start
            while chain_cluster != 0xFFF {
                check(source_cluster != chain_cluster, 124)
                chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
            }
            source_cluster = fat_get(FATIMG.as_mut_ptr(), source_cluster)
        }
        chain_cluster = hex_start
        while chain_cluster != 0xFFF {
            var other_cluster = prn_start
            while other_cluster != 0xFFF {
                check(chain_cluster != other_cluster, 125)
                other_cluster = fat_get(FATIMG.as_mut_ptr(), other_cluster)
            }
            chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
        }
        println("Large ASM outputs: source {INPUT_LEN} bytes; HEX {HEX_LEN} bytes/{hex_clusters} clusters from {hex_start}; PRN {PRN_LEN} bytes/{prn_clusters} clusters from {prn_start}")
        chain_cluster = hex_start
        while chain_cluster != 0xFFF {
            const next_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
            println("HEX FAT cluster {chain_cluster} -> {next_cluster}")
            chain_cluster = next_cluster
        }
        chain_cluster = prn_start
        while chain_cluster != 0xFFF {
            const next_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster)
            println("PRN FAT cluster {chain_cluster} -> {next_cluster}")
            chain_cluster = next_cluster
        }

        // Reopen both files only after discarding the FAT, directory, and FCB caches.
        large_i = 0
        while large_i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(large_i as! isize), 0); large_i = large_i + 1 }
        large_i = 0
        while large_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(large_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(large_i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(large_i as! isize), 0); large_i = large_i + 1 }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        large_i = 0
        while large_i < 37 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(large_i as! isize), 0); large_i = large_i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(HEX_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(HEX_FCB.as_mut_ptr().offset(4), 84)
        large_i = 5
        while large_i < 9 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(large_i as! isize), 32); large_i = large_i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(9), 72); std.ptr.write(HEX_FCB.as_mut_ptr().offset(10), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(11), 88)
        READBACK_OPEN = 1
        check(kernel_fcb_open(0, HEX_FCB.as_mut_ptr()) == 0, 108)
        check(fat_get(FATIMG.as_mut_ptr(), hex_start) != 0xFFF, 109)
        var read_status = 0
        var read_pos: u16 = 0
        while read_pos < HEX_LEN {
            read_status = fcb_read_seq_far(0, HEX_FCB.as_mut_ptr(), 0, 0)
            const chunk = if HEX_LEN - read_pos < 128 { HEX_LEN - read_pos } else { 128 }
            var byte_i: u16 = 0
            while byte_i < chunk {
                if DTA[byte_i as usize] != HEX_OUT[(read_pos + byte_i) as usize] { println("HEX read mismatch at {read_pos}+{byte_i}: got {DTA[byte_i as usize]} expected {HEX_OUT[(read_pos + byte_i) as usize]}") }
                check(DTA[byte_i as usize] == EXPECTED_HEX[(read_pos + byte_i) as usize], 110)
                byte_i = byte_i + 1
            }
            read_pos = read_pos + chunk
            check(read_status == 0 || read_status == 3, 111)
        }
        check(read_status == 3, 115)
        large_i = 0
        while large_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(large_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(large_i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(large_i as! isize), 0); large_i = large_i + 1 }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        large_i = 0
        while large_i < 37 { std.ptr.write(PRN_FCB.as_mut_ptr().offset(large_i as! isize), 0); large_i = large_i + 1 }
        std.ptr.write(PRN_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(PRN_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(PRN_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(PRN_FCB.as_mut_ptr().offset(4), 84)
        large_i = 5
        while large_i < 9 { std.ptr.write(PRN_FCB.as_mut_ptr().offset(large_i as! isize), 32); large_i = large_i + 1 }
        std.ptr.write(PRN_FCB.as_mut_ptr().offset(9), 80); std.ptr.write(PRN_FCB.as_mut_ptr().offset(10), 82); std.ptr.write(PRN_FCB.as_mut_ptr().offset(11), 78)
        check(kernel_fcb_open(0, PRN_FCB.as_mut_ptr()) == 0, 112)
        read_status = 0
        read_pos = 0
        check(PRN_LEN == 3944, 126)
        while read_pos < PRN_LEN {
            read_status = fcb_read_seq_far(0, PRN_FCB.as_mut_ptr(), 0, 0)
            const chunk = if PRN_LEN - read_pos < 128 { PRN_LEN - read_pos } else { 128 }
            var byte_i: u16 = 0
            while byte_i < chunk {
                check(DTA[byte_i as usize] == PRN_OUT[(read_pos + byte_i) as usize], 113)
                if DTA[byte_i as usize] != EXPECTED_PRN[(read_pos + byte_i) as usize] {
                    println("PRN oracle mismatch at {read_pos}+{byte_i}: actual {DTA[byte_i as usize]} expected {EXPECTED_PRN[(read_pos + byte_i) as usize]}")
                }
                check(DTA[byte_i as usize] == EXPECTED_PRN[(read_pos + byte_i) as usize], 127)
                byte_i = byte_i + 1
            }
            read_pos = read_pos + chunk
            check(read_status == 0 || read_status == 3, 114)
        }
        check(read_status == 3, 115)
        READBACK_OPEN = 0

        // Reuse the 40-line input while exposing only the two initial output clusters.
        reset()
        DISK_FULL = 1
        FAT_READ_COUNT = 0
        FAT_WRITE_COUNT = 0
        SOURCE_OVERRIDE = 1
        INPUT_LEN = 0
        const full_header = "ORG 100H\r\n"
        var full_i: u16 = 0
        while std.ptr.read(full_header.as_ptr().offset(full_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(full_header.as_ptr().offset(full_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            full_i = full_i + 1
        }
        const full_line = "DB \"ABCDEFGHIJKLMNOP\"\r\n"
        var full_line_no: u16 = 0
        while full_line_no < 40 {
            full_i = 0
            while std.ptr.read(full_line.as_ptr().offset(full_i as! isize)) != 0 {
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(full_line.as_ptr().offset(full_i as! isize)))
                INPUT_LEN = INPUT_LEN + 1
                full_i = full_i + 1
            }
            full_line_no = full_line_no + 1
        }
        const full_end = "END\r\n"
        full_i = 0
        while std.ptr.read(full_end.as_ptr().offset(full_i as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(full_end.as_ptr().offset(full_i as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            full_i = full_i + 1
        }
        check(INPUT_LEN == 935, 128)
        guest_main()
        check(FAILED_WRITE_COUNT == 1 && WRITE_ERROR_SEEN == 1, 129)
        println("Disk-full events observed: creates {CREATE_COUNT}; closes {CLOSE_COUNT}; output writes {OUTPUT_WRITE_CALLS}; post-failure writes {POST_FAILURE_WRITE_COUNT}; first failure file/status {FIRST_FAILURE_FILE}/{FIRST_FAILURE_STATUS}; delete calls pre-failure/cleanup {PREFAIL_DELETE_COUNT}/{CLEANUP_DELETE_COUNT}; console {CONSOLE_LEN}")
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && DELETE_COUNT == 2, 130)
        check(PREFAIL_DELETE_COUNT == 0 && CLEANUP_DELETE_COUNT == 2, 138)
        check(DELETE_BEFORE_CLOSE == 0 && DELETED_HEX_AFTER_CLOSE == 1 && DELETED_PRN_AFTER_CLOSE == 1, 153)
        check(POST_FAILURE_WRITE_COUNT == 0, 139)
        check(FIRST_FAILURE_STATUS == 1 && FIRST_FAILURE_FILE == 1, 140)
        println("Before first cleanup delete: TEST.HEX name {PREDELETE_HEX_NAME_OK} first cluster {PREDELETE_HEX_CLUSTER} size {PREDELETE_HEX_SIZE}; TEST.PRN name {PREDELETE_PRN_NAME_OK} first cluster {PREDELETE_PRN_CLUSTER} size {PREDELETE_PRN_SIZE}")
        check(PREDELETE_HEX_NAME_OK == 1 && PREDELETE_HEX_CLUSTER == 4 && PREDELETE_HEX_SIZE == 1536, 194)
        check(PREDELETE_PRN_NAME_OK == 1 && PREDELETE_PRN_CLUSTER == 3 && PREDELETE_PRN_SIZE == 3786, 195)
        check(CLEANUP_ORDER_LEN == 4 && CLEANUP_ORDER[0] == 1 && CLEANUP_ORDER[1] == 2 && CLEANUP_ORDER[2] == 3 && CLEANUP_ORDER[3] == 4, 158)
        var probe_cluster: u16 = 3
        while probe_cluster <= 15 {
            println("Pre-delete FAT {probe_cluster} -> {fat_get(PREFAIL_FAT.as_mut_ptr(), probe_cluster)}")
            probe_cluster = probe_cluster + 1
        }
        check(fat_get(PREFAIL_FAT.as_mut_ptr(), 4) == 9 && fat_get(PREFAIL_FAT.as_mut_ptr(), 9) == 12 && fat_get(PREFAIL_FAT.as_mut_ptr(), 12) == 0xFFF, 159)
        check(fat_get(PREFAIL_FAT.as_mut_ptr(), 3) == 6 && fat_get(PREFAIL_FAT.as_mut_ptr(), 6) == 8 && fat_get(PREFAIL_FAT.as_mut_ptr(), 8) == 10 && fat_get(PREFAIL_FAT.as_mut_ptr(), 10) == 11 && fat_get(PREFAIL_FAT.as_mut_ptr(), 11) == 13 && fat_get(PREFAIL_FAT.as_mut_ptr(), 13) == 14 && fat_get(PREFAIL_FAT.as_mut_ptr(), 14) == 15 && fat_get(PREFAIL_FAT.as_mut_ptr(), 15) == 0xFFF, 160)
        check(fat_get(PREFAIL_FAT.as_mut_ptr(), 2) == 5 && fat_get(PREFAIL_FAT.as_mut_ptr(), 5) == 7 && fat_get(PREFAIL_FAT.as_mut_ptr(), 7) == 0xFFF, 161)
        check(fat_get(PREFAIL_FAT.as_mut_ptr(), 16) == 0xFFF && fat_get(PREFAIL_FAT.as_mut_ptr(), 17) == 0xFFF && fat_get(PREFAIL_FAT.as_mut_ptr(), 18) == 0xFFF, 162)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0xFFF, 169)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0xFFF, 170)
        check(fat_get(FATMEDIA.as_mut_ptr(), 16) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr(), 17) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr(), 18) == 0xFFF, 171)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 16) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), 17) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), 18) == 0xFFF, 172)
        const write_error = "Error writing output$"
        check(CONSOLE_LEN >= 22 && CONSOLE[CONSOLE_LEN as usize - 22] == 69, 131)
        full_i = 0
        while full_i < 20 {
            check(CONSOLE[(CONSOLE_LEN as usize - 22 + full_i as usize)] == std.ptr.read(write_error.as_ptr().offset(full_i as! isize)), 132)
            full_i = full_i + 1
        }
        check(CONSOLE[CONSOLE_LEN as usize - 2] == 13 && CONSOLE[CONSOLE_LEN as usize - 1] == 10, 141)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 133)
        println("Disk-full FAT values: image 3={fat_get(FATIMG.as_mut_ptr(), 3)} 4={fat_get(FATIMG.as_mut_ptr(), 4)}; mirror0 3={fat_get(FATMEDIA.as_mut_ptr(), 3)} 4={fat_get(FATMEDIA.as_mut_ptr(), 4)}; mirror1 3={fat_get(FATMEDIA.as_mut_ptr().offset(512), 3)} 4={fat_get(FATMEDIA.as_mut_ptr().offset(512), 4)}")
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0 && fat_get(FATIMG.as_mut_ptr(), 4) == 0, 134)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr(), 4) == 0, 135)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == 0, 136)
        var released_cluster: u16 = 3
        while released_cluster <= 15 {
            if released_cluster != 5 && released_cluster != 7 {
                check(fat_get(FATIMG.as_mut_ptr(), released_cluster) == 0, 163)
                check(fat_get(FATMEDIA.as_mut_ptr(), released_cluster) == 0, 164)
                check(fat_get(FATMEDIA.as_mut_ptr().offset(512), released_cluster) == 0, 165)
            }
            released_cluster = released_cluster + 1
        }
        var reserved_cluster: u16 = 16
        while reserved_cluster <= 80 {
            check(fat_get(FATIMG.as_mut_ptr(), reserved_cluster) == 0xFFF, 166)
            check(fat_get(FATMEDIA.as_mut_ptr(), reserved_cluster) == 0xFFF, 167)
            check(fat_get(FATMEDIA.as_mut_ptr().offset(512), reserved_cluster) == 0xFFF, 168)
            reserved_cluster = reserved_cluster + 1
        }
        check(DIRMEDIA[0] == 85 && DIRMEDIA[(6 * 32) as usize] == 0xE5 && DIRMEDIA[(7 * 32) as usize] == 0xE5, 154)
        full_i = 0
        while full_i < INPUT_LEN { check(SRCBUF[full_i as usize] == INPUT_BYTES[full_i as usize], 137); full_i = full_i + 1 }
        full_i = 0
        while full_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        FAT_READ_COUNT = 0
        check(load_fat(0) == 0 && FAT_READ_COUNT == 1 && FAT_READ_SECTORS[0] == 10, 142)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 143)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0 && fat_get(FATIMG.as_mut_ptr(), 4) == 0, 144)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0xFFF, 145)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr(), 4) == 0, 146)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0xFFF, 147)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == 0, 148)
        check(DIRMEDIA[0] == 85 && DIRMEDIA[(6 * 32) as usize] == 0xE5 && DIRMEDIA[(7 * 32) as usize] == 0xE5, 155)
        const source_entry = DIRMEDIA.as_mut_ptr().offset(32)
        std.ptr.write(source_entry.offset(26), 2)
        std.ptr.write(source_entry.offset(27), 0)
        std.ptr.write(source_entry.offset(28), INPUT_LEN as! u8)
        std.ptr.write(source_entry.offset(29), (INPUT_LEN >> 8) as! u8)
        std.ptr.write(source_entry.offset(30), 0)
        std.ptr.write(source_entry.offset(31), 0)
        full_i = 0
        while full_i < 37 { std.ptr.write(IN_FCB.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        std.ptr.write(IN_FCB.as_mut_ptr().offset(1), 84)
        std.ptr.write(IN_FCB.as_mut_ptr().offset(2), 69)
        std.ptr.write(IN_FCB.as_mut_ptr().offset(3), 83)
        std.ptr.write(IN_FCB.as_mut_ptr().offset(4), 84)
        full_i = 5
        while full_i < 9 { std.ptr.write(IN_FCB.as_mut_ptr().offset(full_i as! isize), 32); full_i = full_i + 1 }
        std.ptr.write(IN_FCB.as_mut_ptr().offset(9), 65)
        std.ptr.write(IN_FCB.as_mut_ptr().offset(10), 83)
        std.ptr.write(IN_FCB.as_mut_ptr().offset(11), 77)
        READBACK_OPEN = 1
        check(kernel_fcb_open(0, HEX_FCB.as_mut_ptr()) != 0, 156)
        check(kernel_fcb_open(0, PRN_FCB.as_mut_ptr()) != 0, 157)
        check(kernel_fcb_open(0, IN_FCB.as_mut_ptr()) == 0, 149)
        full_i = 0
        var source_read_status: u8 = 0
        while full_i < INPUT_LEN {
            source_read_status = fcb_read_seq_far(0, IN_FCB.as_mut_ptr(), 0, 0)
            var source_byte: u16 = 0
            while source_byte < 128 && full_i + source_byte < INPUT_LEN {
                check(DTA[source_byte as usize] == INPUT_BYTES[(full_i + source_byte) as usize], 151)
                source_byte = source_byte + 1
            }
            while source_byte < 128 {
                check(DTA[source_byte as usize] == 0, 152)
                source_byte = source_byte + 1
            }
            full_i = full_i + source_byte
        }
        check(source_read_status == 3, 150)
        READBACK_OPEN = 0
        // Run again on the same sectors: only process state and volatile caches reset.
        KEEP_VOLUME = 1
        SOURCE_OVERRIDE = 1
        FATDRV = 0xFF
        FATDIRTY0 = 0
        BUFDIRTY = 0; BUFSECDRV = 0xFF
        READ_COUNT = 0
        FAT_READ_COUNT = 0
        FAT_WRITE_COUNT = 0
        WRITE_COUNT = 0
        FAILED_WRITE_COUNT = 0
        POST_FAILURE_WRITE_COUNT = 0
        OUTPUT_WRITE_CALLS = 0
        FIRST_FAILURE_STATUS = 0
        FIRST_FAILURE_FILE = 0
        WRITE_ERROR_SEEN = 0
        CREATE_COUNT = 0
        CLOSE_COUNT = 0
        OPEN_COUNT = 0
        DELETE_COUNT = 0
        HEX_LEN = 0
        PRN_LEN = 0
        PRINTER_LEN = 0
        SUMMARY = 0
        ERR_COUNT = 0
        CONSOLE_LEN = 0
        READBACK_OPEN = 0
        full_i = 0
        while full_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        full_i = 0
        while full_i < 37 { std.ptr.write(IN_FCB.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(HEX_FCB.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(PRN_FCB.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        var suppressed_tail: [u8; 8] = [84,69,83,84,46,65,65,90]
        set_tail(suppressed_tail.as_mut_ptr(), 8)
        guest_main()
        check(FAILED_WRITE_COUNT == 0 && WRITE_ERROR_SEEN == 0, 173)
        check(CREATE_COUNT == 1 && CLOSE_COUNT == 2 && DELETE_COUNT == 0, 174)
        check(HEX_LEN == 1619 && PRN_LEN == 0 && PRINTER_LEN == 0, 175)
        check(DIRMEDIA[0] == 85 && DIRMEDIA[1] == 78 && DIRMEDIA[2] == 82 && DIRMEDIA[8] == 84, 176)
        check(DIRMEDIA[32] == 84 && DIRMEDIA[33] == 69 && DIRMEDIA[34] == 83 && DIRMEDIA[35] == 84 && DIRMEDIA[58] == 2 && DIRMEDIA[60] == (INPUT_LEN as! u8), 177)
        const reused_hex_entry = DIRMEDIA.as_mut_ptr().offset(6 * 32)
        check(std.ptr.read(reused_hex_entry) == 84 && std.ptr.read(reused_hex_entry.offset(8)) == 72 && std.ptr.read(reused_hex_entry.offset(9)) == 69 && std.ptr.read(reused_hex_entry.offset(10)) == 88, 178)
        check(DIRMEDIA[(7 * 32) as usize] == 0xE5, 179)
        reserved_cluster = 16
        while reserved_cluster <= 80 {
            check(fat_get(FATIMG.as_mut_ptr(), reserved_cluster) == 0xFFF, 180)
            check(fat_get(FATMEDIA.as_mut_ptr(), reserved_cluster) == 0xFFF, 180)
            check(fat_get(FATMEDIA.as_mut_ptr().offset(512), reserved_cluster) == 0xFFF, 180)
            reserved_cluster = reserved_cluster + 1
        }
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 181)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0xFFF, 182)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0xFFF, 183)
        check(fat_get(FATIMG.as_mut_ptr(), 3) != 0 && fat_get(FATIMG.as_mut_ptr(), 4) != 0, 184)
        check(fat_get(FATMEDIA.as_mut_ptr(), 3) == fat_get(FATIMG.as_mut_ptr(), 3) && fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == fat_get(FATIMG.as_mut_ptr(), 3), 185)
        full_i = 0
        while full_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        READBACK_OPEN = 1
        full_i = 0
        while full_i < 37 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(HEX_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(HEX_FCB.as_mut_ptr().offset(4), 84)
        full_i = 5
        while full_i < 9 { std.ptr.write(HEX_FCB.as_mut_ptr().offset(full_i as! isize), 32); full_i = full_i + 1 }
        std.ptr.write(HEX_FCB.as_mut_ptr().offset(9), 72); std.ptr.write(HEX_FCB.as_mut_ptr().offset(10), 69); std.ptr.write(HEX_FCB.as_mut_ptr().offset(11), 88)
        check(kernel_fcb_open(0, HEX_FCB.as_mut_ptr()) == 0, 186)
        var reused_cluster: u16 = 3
        var reused_clusters: u16 = 0
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 4 && fat_get(FATIMG.as_mut_ptr(), 4) == 6 && fat_get(FATIMG.as_mut_ptr(), 6) == 8 && fat_get(FATIMG.as_mut_ptr(), 8) == 0xFFF, 193)
        while reused_cluster < 0xFF8 {
            const next0 = fat_get(FATIMG.as_mut_ptr(), reused_cluster)
            check(fat_get(FATMEDIA.as_mut_ptr(), reused_cluster) == next0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), reused_cluster) == next0, 190)
            check(reused_cluster != 2 && reused_cluster != 5 && reused_cluster != 7 && reused_cluster != 18, 191)
            reused_clusters = reused_clusters + 1
            reused_cluster = next0
        }
        check(reused_clusters == 4 && reused_cluster == 0xFFF, 192)
        full_i = 0
        var reuse_status: u8 = 0
        while full_i < 1619 {
            reuse_status = fcb_read_seq_far(0, HEX_FCB.as_mut_ptr(), 0, 0)
            var reuse_byte: u16 = 0
            const reuse_chunk = if 1619 - full_i < 128 { 1619 - full_i } else { 128 }
            while reuse_byte < reuse_chunk {
                check(DTA[reuse_byte as usize] == EXPECTED_HEX[(full_i + reuse_byte) as usize], 187)
                reuse_byte = reuse_byte + 1
            }
            full_i = full_i + reuse_chunk
            check(reuse_status == 0 || reuse_status == 3, 188)
        }
        check(reuse_status == 3, 189)
        READBACK_OPEN = 0
        println("Same-volume ASM reuse: production fcb_create reused deleted directory entry 6; HEX chain 3 -> 4 -> 6 -> 8 -> FFF; HEX 1619 bytes reopened against the independent oracle; PRN suppressed; source, unrelated cluster 18, reserved clusters 16-80 and both FAT mirrors preserved")
        println("Disk-full ASM output: one failed HEX write/status 1, no later writes; both outputs closed before deletion; every allocated output cluster free in both FAT mirrors; deleted outputs fail production open after cache-cleared reload; source FCB readback {INPUT_LEN} bytes; source chain 2 -> 5 -> 7 retained")
        READBACK_OPEN = 0

        // Fail PRN early with only one cluster per output while HEX still fits.
        reset()
        KEEP_VOLUME = 0
        DISK_FULL = 2
        SOURCE_OVERRIDE = 1
        INPUT_LEN = 0
        const early_header = "ORG 100H\r\n"
        var early_header_pos: u16 = 0
        while std.ptr.read(early_header.as_ptr().offset(early_header_pos as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(early_header.as_ptr().offset(early_header_pos as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            early_header_pos = early_header_pos + 1
        }
        const early_comment = "DB \"ABCDEFGHIJKLMNOP\"\r\n"
        var early_repeat: u16 = 0
        var early_pos: u16 = 0
        while early_repeat < 10 {
            early_pos = 0
            while std.ptr.read(early_comment.as_ptr().offset(early_pos as! isize)) != 0 {
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(early_comment.as_ptr().offset(early_pos as! isize)))
                INPUT_LEN = INPUT_LEN + 1
                early_pos = early_pos + 1
            }
            early_repeat = early_repeat + 1
        }
        const early_end = "END\r\n"
        early_pos = 0
        while std.ptr.read(early_end.as_ptr().offset(early_pos as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(early_end.as_ptr().offset(early_pos as! isize)))
            INPUT_LEN = INPUT_LEN + 1
            early_pos = early_pos + 1
        }
        guest_main()
        println("Early PRN failure: source {INPUT_LEN} bytes; HEX {HEX_LEN} bytes first cluster {PREDELETE_HEX_CLUSTER}; PRN {PRN_LEN} bytes first cluster {PREDELETE_PRN_CLUSTER}; failure status {FIRST_FAILURE_STATUS}; closes {CLOSE_COUNT}; deletes {DELETE_COUNT}")
        check(FAILED_WRITE_COUNT == 1 && FIRST_FAILURE_FILE == 2 && FIRST_FAILURE_STATUS == 1, 196)
        check(POST_FAILURE_WRITE_COUNT == 0 && OUTPUT_WRITE_CALLS == HEX_LEN + PRN_LEN + 1, 197)
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && DELETE_COUNT == 2, 198)
        check(CLEANUP_ORDER_LEN == 4 && CLEANUP_ORDER[0] == 1 && CLEANUP_ORDER[1] == 2 && CLEANUP_ORDER[2] == 3 && CLEANUP_ORDER[3] == 4, 199)
        check(PREDELETE_HEX_NAME_OK == 1 && PREDELETE_HEX_CLUSTER == 4 && PREDELETE_HEX_SIZE == HEX_LEN as! u32, 200)
        check(PREDELETE_PRN_NAME_OK == 1 && PREDELETE_PRN_CLUSTER == 3 && PREDELETE_PRN_SIZE == 512, 201)
        check(HEX_LEN < 512 && PRN_LEN == 512, 202)
        check(fat_get(PREFAIL_FAT.as_mut_ptr(), 3) == 0xFFF && fat_get(PREFAIL_FAT.as_mut_ptr(), 4) == 0xFFF, 203)
        check(DIRMEDIA[0] == 85 && DIRMEDIA[(6 * 32) as usize] == 0xE5 && DIRMEDIA[(7 * 32) as usize] == 0xE5, 204)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 205)
        full_i = 0
        while full_i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(full_i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        check(load_fat(0) == 0 && fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) == 0xFFF, 206)
        check(fat_get(FATIMG.as_mut_ptr(), 3) == 0 && fat_get(FATIMG.as_mut_ptr(), 4) == 0, 207)
        check(fat_get(FATMEDIA.as_mut_ptr(), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr(), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr(), 7) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr(), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr(), 4) == 0, 208)
        check(fat_get(FATMEDIA.as_mut_ptr().offset(512), 2) == 5 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 5) == 7 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 7) == 0xFFF && fat_get(FATMEDIA.as_mut_ptr().offset(512), 3) == 0 && fat_get(FATMEDIA.as_mut_ptr().offset(512), 4) == 0, 209)
        full_i = 0
        while full_i < 37 { std.ptr.write(IN_FCB.as_mut_ptr().offset(full_i as! isize), 0); full_i = full_i + 1 }
        std.ptr.write(IN_FCB.as_mut_ptr().offset(1), 84); std.ptr.write(IN_FCB.as_mut_ptr().offset(2), 69); std.ptr.write(IN_FCB.as_mut_ptr().offset(3), 83); std.ptr.write(IN_FCB.as_mut_ptr().offset(4), 84)
        full_i = 5
        while full_i < 9 { std.ptr.write(IN_FCB.as_mut_ptr().offset(full_i as! isize), 32); full_i = full_i + 1 }
        std.ptr.write(IN_FCB.as_mut_ptr().offset(9), 65); std.ptr.write(IN_FCB.as_mut_ptr().offset(10), 83); std.ptr.write(IN_FCB.as_mut_ptr().offset(11), 77)
        READBACK_OPEN = 1
        check(kernel_fcb_open(0, IN_FCB.as_mut_ptr()) == 0, 211)
        full_i = 0
        var early_read_status: u8 = 0
        while full_i < INPUT_LEN {
            early_read_status = fcb_read_seq_far(0, IN_FCB.as_mut_ptr(), 0, 0)
            var early_read_byte: u16 = 0
            while early_read_byte < 128 && full_i + early_read_byte < INPUT_LEN {
                check(DTA[early_read_byte as usize] == INPUT_BYTES[(full_i + early_read_byte) as usize], 212)
                early_read_byte = early_read_byte + 1
            }
            full_i = full_i + early_read_byte
        }
        check(early_read_status == 3, 213)
        full_i = 0
        while full_i < INPUT_LEN { check(SRCBUF[full_i as usize] == INPUT_BYTES[full_i as usize], 210); full_i = full_i + 1 }
        println("Early PRN disk-full: TEST.HEX {HEX_LEN} bytes/cluster 4; TEST.PRN {PRN_LEN} bytes/cluster 3; one failed PRN write; closes before both deletes; source {INPUT_LEN} bytes and FAT mirrors preserved after cache reload")
        READBACK_OPEN = 0
    }
        unsafe {
        var record_stage: u16 = 0
        var record_case: u8 = 0
        while record_case < 3 {
            fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7)
            fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 2); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), 28); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), 4)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
            var record_cache: u16 = 0
            while record_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(record_cache as! isize), 0); record_cache = record_cache + 1 }
            record_cache = 0
            while record_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(record_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(record_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(record_cache as! isize), 0); record_cache = record_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var record_fcb: [u8; 37] = [0; 37]
            record_fcb[1] = 84; record_fcb[2] = 69; record_fcb[3] = 83; record_fcb[4] = 84
            record_fcb[5] = 32; record_fcb[6] = 32; record_fcb[7] = 32; record_fcb[8] = 32
            record_fcb[9] = 65; record_fcb[10] = 83; record_fcb[11] = 77
            check(kernel_fcb_open_prod(0, record_fcb.as_mut_ptr(), 0) == 0, 401)
            const record_rr: u16 = if record_case == 0 { 4 } else if record_case == 1 { 5 } else { 13 }
            record_fcb[14] = 128; record_fcb[15] = 0
            record_fcb[33] = record_rr as! u8; record_fcb[34] = 0; record_fcb[35] = 0; record_fcb[36] = 0xA5
            record_stage = 0
            while record_stage < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + record_stage) as! isize), record_fcb[record_stage as! usize]); record_stage = record_stage + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
            DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            std.ptr.write(DTA.as_mut_ptr(), 0xC7)
            const record_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(record_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 402)
            check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xC7, 403)
            check(PSP[0x4000 + 33] == record_rr as! u8 && PSP[0x4000 + 34] == 0 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0xA5, 404)
            record_stage = 0
            while record_stage < 37 { record_fcb[record_stage as! usize] = PSP[(0x4000 + record_stage) as! usize]; record_stage = record_stage + 1 }
            check(fcb_close(0, record_fcb.as_mut_ptr()) == 0, 405)
            const record_bytes: u16 = record_rr * 128
            const record_entry = DIRMEDIA.as_mut_ptr().offset(32)
            check(std.ptr.read(record_entry.offset(28)) == record_bytes as! u8 && std.ptr.read(record_entry.offset(29)) == (record_bytes >> 8) as! u8 && std.ptr.read(record_entry.offset(30)) == 0 && std.ptr.read(record_entry.offset(31)) == 0, 406)
            if record_rr == 4 { check(fat_get(FATIMG.as_mut_ptr(), 2) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 5) == 0 && fat_get(FATIMG.as_mut_ptr(), 7) == 0, 407) }
            else if record_rr == 5 { check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 0xFFF && fat_get(FATIMG.as_mut_ptr(), 7) == 0, 408) }
            else { check(fat_get(FATIMG.as_mut_ptr(), 2) == 5 && fat_get(FATIMG.as_mut_ptr(), 5) == 7 && fat_get(FATIMG.as_mut_ptr(), 7) != 0xFFF && fat_get(FATIMG.as_mut_ptr(), fat_get(FATIMG.as_mut_ptr(), 7)) == 0xFFF, 409) }
            var mirror_entry: u16 = 2
            while mirror_entry <= 8 {
                check(fat_get(FATIMG.as_mut_ptr(), mirror_entry) == fat_get(FATMEDIA.as_mut_ptr(), mirror_entry) && fat_get(FATIMG.as_mut_ptr(), mirror_entry) == fat_get(FATMEDIA.as_mut_ptr().offset(512), mirror_entry), 410)
                mirror_entry = mirror_entry + 1
            }
            record_cache = 0
            while record_cache < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(record_cache as! isize), 0); record_cache = record_cache + 1 }
            record_cache = 0
            while record_cache < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(record_cache as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(record_cache as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(record_cache as! isize), 0); record_cache = record_cache + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var record_reopen: [u8; 37] = [0; 37]
            record_reopen[1] = 84; record_reopen[2] = 69; record_reopen[3] = 83; record_reopen[4] = 84
            record_reopen[5] = 32; record_reopen[6] = 32; record_reopen[7] = 32; record_reopen[8] = 32
            record_reopen[9] = 65; record_reopen[10] = 83; record_reopen[11] = 77
            check(kernel_fcb_open_prod(0, record_reopen.as_mut_ptr(), 0) == 0, 411)
            var record_read: u16 = 0
            while record_read < record_rr {
                const read_status = fcb_read_seq_far(0, record_reopen.as_mut_ptr(), 0, 0)
                var record_byte: u16 = 0
                while record_byte < 128 {
                    if record_read * 128 + record_byte < INPUT_LEN { check(DTA[record_byte as! usize] == INPUT_BYTES[(record_read * 128 + record_byte) as! usize], 412) }
                    record_byte = record_byte + 1
                }
                record_read = record_read + 1
                if record_read < record_rr { check(read_status == 0 || (record_rr == 13 && record_read == 9 && read_status == 3), 413) }
            }
            std.ptr.write(DTA.as_mut_ptr(), 0xC7)
            check(fcb_read_seq_far(0, record_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xC7, 414)
            println("WRTEOF record cursor {record_rr} x 128 -> {record_bytes} bytes passed: close, FAT mirrors and cache-cleared prefix/EOF")
            record_case = record_case + 1
        }
        }
        unsafe {
        var wide_case: u8 = 0
        while wide_case < 2 {
            fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(58), 2); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(59), 0)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(60), 28); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(61), 4)
            std.ptr.write(DIRMEDIA.as_mut_ptr().offset(62), 0); std.ptr.write(DIRMEDIA.as_mut_ptr().offset(63), 0)
            var wi: u16 = 0
            while wi < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(wi as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(wi as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(wi as! isize), 0); wi = wi + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var wf: [u8; 37] = [0; 37]
            wf[1] = 84; wf[2] = 69; wf[3] = 83; wf[4] = 84; wf[5] = 32; wf[6] = 32; wf[7] = 32; wf[8] = 32; wf[9] = 65; wf[10] = 83; wf[11] = 77
            check(kernel_fcb_open_prod(0, wf.as_mut_ptr(), 0) == 0, 421)
            var prefix_snapshot: [u8; 1052] = [0; 1052]
            var snap_pos: u16 = 0
            while snap_pos < 1052 { const snap_status = fcb_read_seq_far(0, wf.as_mut_ptr(), 0, 0); var snap_byte: u16 = 0; while snap_byte < 128 && snap_pos + snap_byte < 1052 { prefix_snapshot[(snap_pos + snap_byte) as! usize] = DTA[snap_byte as! usize]; snap_byte = snap_byte + 1 }; snap_pos = snap_pos + snap_byte; if snap_pos < 1052 { check(snap_status == 0, 432) } }
            wf[14] = 128; wf[15] = 0; wf[33] = if wide_case == 0 { 0 } else { 1 }; wf[34] = 2; wf[35] = 0; wf[36] = 0xA5
            wi = 0
            while wi < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + wi) as! isize), wf[wi as! usize]); wi = wi + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0; DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            std.ptr.write(DTA.as_mut_ptr(), 0xD3)
            const wide_rr: u16 = if wide_case == 0 { 512 } else { 513 }
            const wide_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(wide_status == 1 && BLOCK28_STATUS == 1 && BLOCK28_ACTUAL == 0, 422)
            check(PSP[0x4000 + 33] == wide_rr as! u8 && PSP[0x4000 + 34] == 2 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0xA5, 423)
            check(PSP[0x7000 + 20] == 0 && PSP[0x7000 + 21] == 0 && DTA[0] == 0xD3, 424)
            wi = 0; while wi < 37 { wf[wi as! usize] = PSP[(0x4000 + wi) as! usize]; wi = wi + 1 }
            check(fcb_close(0, wf.as_mut_ptr()) == 0, 425)
            const ent = DIRMEDIA.as_mut_ptr().offset(32)
            check(std.ptr.read(ent.offset(28)) == 28 && std.ptr.read(ent.offset(29)) == 4 && std.ptr.read(ent.offset(30)) == 0 && std.ptr.read(ent.offset(31)) == 0, 426)
            wi = 2; while wi <= 8 { check(fat_get(FATIMG.as_mut_ptr(), wi) == fat_get(FATMEDIA.as_mut_ptr(), wi) && fat_get(FATIMG.as_mut_ptr(), wi) == fat_get(FATMEDIA.as_mut_ptr().offset(512), wi), 427); wi = wi + 1 }
            wi = 0; while wi < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(wi as! isize), 0); wi = wi + 1 }
            wi = 0; while wi < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(wi as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(wi as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(wi as! isize), 0); wi = wi + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var wr: [u8; 37] = [0; 37]
            wr[1] = 84; wr[2] = 69; wr[3] = 83; wr[4] = 84; wr[5] = 32; wr[6] = 32; wr[7] = 32; wr[8] = 32; wr[9] = 65; wr[10] = 83; wr[11] = 77
            check(kernel_fcb_open_prod(0, wr.as_mut_ptr(), 0) == 0, 428)
            var pos: u16 = 0
            while pos < 1052 { const rs = fcb_read_seq_far(0, wr.as_mut_ptr(), 0, 0); var b: u16 = 0; while b < 128 && pos + b < 1052 { check(DTA[b as! usize] == prefix_snapshot[(pos + b) as! usize], 429); b = b + 1 }; pos = pos + b; if pos < 1052 { check(rs == 0, 430) } }
            std.ptr.write(DTA.as_mut_ptr(), 0xD3); check(fcb_read_seq_far(0, wr.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xD3, 431)
            println("AH=28h RR {wide_rr} RECSIZ=128 target {(wide_rr as u32 * 128)}: insufficient-space status, prefix and EOF preserved")
            wide_case = wide_case + 1
        }
        }
        unsafe {
            LARGE_VOLUME = 1
            MULTI_VOLUME = 0
            const large_dpb = std.ptr.addr_of_mut(mut TEST_DPB0)
            (*large_dpb).maxclus = 130
            var init: usize = 0
            while init < 66048 { std.ptr.write(DISK.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            init = 0
            while init < 512 { std.ptr.write(DIRMEDIA.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(FATMEDIA.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(FATMEDIA.as_mut_ptr().offset((512 + init) as! isize), 0); init = init + 1 }
            // Keep the media descriptor, or the kernel sees a changed disk.
            fat_set(FATIMG.as_mut_ptr(), 0, 0xFF0); fat_set(FATIMG.as_mut_ptr(), 1, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 0, 0xFF0); fat_set(FATMEDIA.as_mut_ptr(), 1, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr().offset(512), 0, 0xFF0); fat_set(FATMEDIA.as_mut_ptr().offset(512), 1, 0xFFF)
            std.ptr.write(DIRMEDIA.as_mut_ptr(), 0xE5)
            const large_entry = DIRMEDIA.as_mut_ptr().offset(32)
            std.ptr.write(large_entry, 84); std.ptr.write(large_entry.offset(1), 69); std.ptr.write(large_entry.offset(2), 83); std.ptr.write(large_entry.offset(3), 84)
            std.ptr.write(large_entry.offset(4), 32); std.ptr.write(large_entry.offset(5), 32); std.ptr.write(large_entry.offset(6), 32); std.ptr.write(large_entry.offset(7), 32)
            std.ptr.write(large_entry.offset(8), 65); std.ptr.write(large_entry.offset(9), 83); std.ptr.write(large_entry.offset(10), 77)
            std.ptr.write(large_entry.offset(26), 2); std.ptr.write(large_entry.offset(27), 0)
            std.ptr.write(large_entry.offset(28), 28); std.ptr.write(large_entry.offset(29), 4); std.ptr.write(large_entry.offset(30), 0); std.ptr.write(large_entry.offset(31), 0)
            const wildcard_entry = DIRMEDIA.as_mut_ptr().offset(64)
            std.ptr.write(wildcard_entry, 84); std.ptr.write(wildcard_entry.offset(1), 69); std.ptr.write(wildcard_entry.offset(2), 83); std.ptr.write(wildcard_entry.offset(3), 84)
            std.ptr.write(wildcard_entry.offset(4), 49); std.ptr.write(wildcard_entry.offset(5), 50); std.ptr.write(wildcard_entry.offset(6), 51); std.ptr.write(wildcard_entry.offset(7), 52)
            std.ptr.write(wildcard_entry.offset(8), 65); std.ptr.write(wildcard_entry.offset(9), 83); std.ptr.write(wildcard_entry.offset(10), 77)
            std.ptr.write(wildcard_entry.offset(11), 0x20); std.ptr.write(wildcard_entry.offset(26), 42); std.ptr.write(wildcard_entry.offset(27), 0)
            std.ptr.write(wildcard_entry.offset(28), 0x21); std.ptr.write(wildcard_entry.offset(29), 0x43); std.ptr.write(wildcard_entry.offset(30), 0x65); std.ptr.write(wildcard_entry.offset(31), 0x87)
            const extension_decoy = DIRMEDIA.as_mut_ptr().offset(96)
            std.ptr.write(extension_decoy, 84); std.ptr.write(extension_decoy.offset(1), 69); std.ptr.write(extension_decoy.offset(2), 83); std.ptr.write(extension_decoy.offset(3), 84)
            std.ptr.write(extension_decoy.offset(4), 32); std.ptr.write(extension_decoy.offset(5), 32); std.ptr.write(extension_decoy.offset(6), 32); std.ptr.write(extension_decoy.offset(7), 32)
            std.ptr.write(extension_decoy.offset(8), 84); std.ptr.write(extension_decoy.offset(9), 88); std.ptr.write(extension_decoy.offset(10), 84)
            std.ptr.write(extension_decoy.offset(11), 0x20)
            const basename_decoy = DIRMEDIA.as_mut_ptr().offset(128)
            std.ptr.write(basename_decoy, 79); std.ptr.write(basename_decoy.offset(1), 84); std.ptr.write(basename_decoy.offset(2), 72); std.ptr.write(basename_decoy.offset(3), 69); std.ptr.write(basename_decoy.offset(4), 82)
            std.ptr.write(basename_decoy.offset(5), 32); std.ptr.write(basename_decoy.offset(6), 32); std.ptr.write(basename_decoy.offset(7), 32)
            std.ptr.write(basename_decoy.offset(8), 65); std.ptr.write(basename_decoy.offset(9), 83); std.ptr.write(basename_decoy.offset(10), 77)
            std.ptr.write(basename_decoy.offset(11), 0x20)
            fat_set(FATIMG.as_mut_ptr(), 2, 5); fat_set(FATIMG.as_mut_ptr(), 5, 7); fat_set(FATIMG.as_mut_ptr(), 7, 0xFFF)
            fat_set(FATMEDIA.as_mut_ptr(), 2, 5); fat_set(FATMEDIA.as_mut_ptr(), 5, 7); fat_set(FATMEDIA.as_mut_ptr().offset(512), 2, 5); fat_set(FATMEDIA.as_mut_ptr().offset(512), 5, 7)
            fat_set(FATMEDIA.as_mut_ptr(), 7, 0xFFF); fat_set(FATMEDIA.as_mut_ptr().offset(512), 7, 0xFFF)
            var prefix_i: u16 = 0
            INPUT_LEN = 1052
            while prefix_i < INPUT_LEN {
                const value = ((prefix_i * 37 + 11) & 0xFF) as! u8
                std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(prefix_i as! isize), value)
                if prefix_i < 512 { std.ptr.write(DISK.as_mut_ptr().offset(prefix_i as! isize), value) }
                else if prefix_i < 1024 { std.ptr.write(DISK.as_mut_ptr().offset((1536 + (prefix_i - 512)) as! isize), value) }
                else { std.ptr.write(DISK.as_mut_ptr().offset((2560 + (prefix_i - 1024)) as! isize), value) }
                prefix_i = prefix_i + 1
            }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var block_fcb: [u8; 37] = [0; 37]
            block_fcb[1] = 84; block_fcb[2] = 69; block_fcb[3] = 83; block_fcb[4] = 84
            block_fcb[5] = 32; block_fcb[6] = 32; block_fcb[7] = 32; block_fcb[8] = 32
            block_fcb[9] = 65; block_fcb[10] = 83; block_fcb[11] = 77
            check(kernel_fcb_open_prod(0, block_fcb.as_mut_ptr(), 0) == 0, 476)
            block_fcb[14] = 128; block_fcb[15] = 0
            block_fcb[33] = 0xFF; block_fcb[34] = 1; block_fcb[35] = 0; block_fcb[36] = 0xA5
            var block_byte: u16 = 0
            while block_byte < 256 {
                const value: u8 = if block_byte < 128 { (0x31 + block_byte * 3) as! u8 } else { ((0xC7 + 256 - (((block_byte - 128) * 5) % 256)) & 0xFF) as! u8 }
                std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + block_byte) as! isize), value)
                block_byte = block_byte + 1
            }
            var block_i: u16 = 0
            while block_i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + block_i) as! isize), block_fcb[block_i as! usize]); block_i = block_i + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 2
            DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            const block_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 2, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(block_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2, 477)
            block_i = 0; while block_i < 37 { block_fcb[block_i as! usize] = PSP[(0x4000 + block_i) as! usize]; block_i = block_i + 1 }
            check(block_fcb[33] == 1 && block_fcb[34] == 2 && block_fcb[35] == 0 && block_fcb[36] == 0xA5, 478)
            check(fcb_close(0, block_fcb.as_mut_ptr()) == 0, 479)
            check(std.ptr.read(large_entry.offset(28)) == 0x80 && std.ptr.read(large_entry.offset(29)) == 0 && std.ptr.read(large_entry.offset(30)) == 1 && std.ptr.read(large_entry.offset(31)) == 0, 480)
            var block_chain_len: u16 = 0; var block_cluster: u16 = 2
            while block_cluster < 0xFF8 && block_chain_len < 130 { block_chain_len = block_chain_len + 1; block_cluster = fat_get(FATIMG.as_mut_ptr(), block_cluster) }
            check(block_chain_len == 129 && block_cluster == 0xFFF, 481)
            block_i = 2
            while block_i <= 130 { check(fat_get(FATIMG.as_mut_ptr(), block_i) == fat_get(FATMEDIA.as_mut_ptr(), block_i) && fat_get(FATIMG.as_mut_ptr(), block_i) == fat_get(FATMEDIA.as_mut_ptr().offset(512), block_i), 482); block_i = block_i + 1 }
            init = 0; while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            init = 0; while init < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var block_reopen: [u8; 37] = [0; 37]
            block_reopen[1] = 84; block_reopen[2] = 69; block_reopen[3] = 83; block_reopen[4] = 84
            block_reopen[5] = 32; block_reopen[6] = 32; block_reopen[7] = 32; block_reopen[8] = 32
            block_reopen[9] = 65; block_reopen[10] = 83; block_reopen[11] = 77
            check(kernel_fcb_open_prod(0, block_reopen.as_mut_ptr(), 0) == 0, 483)
            check(block_reopen[16] == 0x80 && block_reopen[17] == 0 && block_reopen[18] == 1 && block_reopen[19] == 0, 484)
            var block_pos: u16 = 0
            while block_pos < 1052 {
                const block_read_status = fcb_read_seq_far(0, block_reopen.as_mut_ptr(), 0, 0)
                var block_off: u16 = 0
                while block_off < 128 && block_pos + block_off < 1052 { check(DTA[block_off as! usize] == INPUT_BYTES[(block_pos + block_off) as! usize], 485); block_off = block_off + 1 }
                block_pos = block_pos + 128
                if block_pos < 1052 { check(block_read_status == 0, 486) }
            }
            block_reopen[12] = 3; block_reopen[13] = 0; block_reopen[32] = 127
            check(fcb_read_seq_far(0, block_reopen.as_mut_ptr(), 0, 0) == 0, 487)
            block_byte = 0; while block_byte < 128 { check(DTA[block_byte as! usize] == (0x31 + block_byte * 3) as! u8, 488); block_byte = block_byte + 1 }
            check(fcb_read_seq_far(0, block_reopen.as_mut_ptr(), 0, 0) == 0, 489)
            block_byte = 0; while block_byte < 128 { check(DTA[block_byte as! usize] == ((0xC7 + 256 - ((block_byte * 5) % 256)) & 0xFF) as! u8, 490); block_byte = block_byte + 1 }
            std.ptr.write(DTA.as_mut_ptr(), 0xD9)
            check(fcb_read_seq_far(0, block_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xD9, 492)
            check(fcb_close(0, block_reopen.as_mut_ptr()) == 0, 491)
            println("AH=28h CX=2 RR=511 RECSIZ=128: distinct records persisted at 65408..65663; prefix, 129-cluster FAT mirrors and cache-cleared readback passed")
            var large_fcb: [u8; 37] = [0; 37]
            large_fcb[1] = 84; large_fcb[2] = 69; large_fcb[3] = 83; large_fcb[4] = 84
            large_fcb[5] = 32; large_fcb[6] = 32; large_fcb[7] = 32; large_fcb[8] = 32
            large_fcb[9] = 65; large_fcb[10] = 83; large_fcb[11] = 77
            check(kernel_fcb_open_prod(0, large_fcb.as_mut_ptr(), 0) == 0, 441)
            large_fcb[14] = 128; large_fcb[15] = 0
            large_fcb[33] = 1; large_fcb[34] = 2; large_fcb[35] = 0; large_fcb[36] = 0xA5
            init = 0
            while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init as! u16) as! isize), large_fcb[init]); init = init + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
            DMA_SEG = 0; DMA_OFF = 0x8000; USER_SS = 0; USER_BP = 0x7000
            const large_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(large_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 442)
            init = 0
            while init < 37 { large_fcb[init] = PSP[(0x4000 + init as! u16) as! usize]; init = init + 1 }
            check(large_fcb[33] == 1 && large_fcb[34] == 2 && large_fcb[35] == 0 && large_fcb[36] == 0xA5, 443)
            check(fcb_close(0, large_fcb.as_mut_ptr()) == 0, 444)
            check(std.ptr.read(large_entry.offset(28)) == 0x80 && std.ptr.read(large_entry.offset(29)) == 0 && std.ptr.read(large_entry.offset(30)) == 1 && std.ptr.read(large_entry.offset(31)) == 0, 445)
            var chain_len: u16 = 0
            var chain_cluster: u16 = 2
            while chain_cluster < 0xFF8 && chain_len < 130 { chain_len = chain_len + 1; chain_cluster = fat_get(FATIMG.as_mut_ptr(), chain_cluster) }
            check(chain_len == 129 && chain_cluster == 0xFFF, 446)
            var mirror_cluster: u16 = 2
            while mirror_cluster <= 130 {
                check(fat_get(FATIMG.as_mut_ptr(), mirror_cluster) == fat_get(FATMEDIA.as_mut_ptr(), mirror_cluster), 447)
                check(fat_get(FATIMG.as_mut_ptr(), mirror_cluster) == fat_get(FATMEDIA.as_mut_ptr().offset(512), mirror_cluster), 448)
                mirror_cluster = mirror_cluster + 1
            }
            init = 0
            while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            init = 0
            while init < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var large_reopen: [u8; 37] = [0; 37]
            large_reopen[1] = 84; large_reopen[2] = 69; large_reopen[3] = 83; large_reopen[4] = 84
            large_reopen[5] = 32; large_reopen[6] = 32; large_reopen[7] = 32; large_reopen[8] = 32
            large_reopen[9] = 65; large_reopen[10] = 83; large_reopen[11] = 77
            check(kernel_fcb_open_prod(0, large_reopen.as_mut_ptr(), 0) == 0, 449)
            check(large_reopen[16] == 0x80 && large_reopen[17] == 0 && large_reopen[18] == 1 && large_reopen[19] == 0, 450)
            var verify_fcb: [u8; 37] = [0; 37]
            verify_fcb[1] = 84; verify_fcb[2] = 69; verify_fcb[3] = 83; verify_fcb[4] = 84
            verify_fcb[5] = 32; verify_fcb[6] = 32; verify_fcb[7] = 32; verify_fcb[8] = 32
            verify_fcb[9] = 65; verify_fcb[10] = 83; verify_fcb[11] = 77
            check(kernel_fcb_open_prod(0, verify_fcb.as_mut_ptr(), 0) == 0, 497)
            verify_fcb[14] = 128; verify_fcb[33] = 0xFF; verify_fcb[34] = 1; verify_fcb[36] = 0xA5
            init = 0
            while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init) as! isize), verify_fcb[init]); init = init + 1 }
            init = 0; while init < 256 { std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + init) as! isize), 0xCC); init = init + 1 }
            BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
            DMA_SEG = 0; DMA_OFF = 0x8000
            const read_status = dispatch21_27(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 2, ax: 0x2700, ip: 0, cs: 0, flags: 0 })
            check(read_status == 0 && BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2 && PSP[0x7000 + 20] == 2, 493)
            init = 0
            while init < 256 {
                const expected: u8 = if init < 128 { (0x31 + init * 3) as! u8 } else { ((0xC7 + 256 - (((init - 128) * 5) % 256)) & 0xFF) as! u8 }
                check(PSP[(0x8000 + init) as! usize] == expected, 494)
                init = init + 1
            }
            check(PSP[0x4000 + 12] == 4 && PSP[0x4000 + 13] == 0 && PSP[0x4000 + 32] == 1 && PSP[0x4000 + 33] == 1 && PSP[0x4000 + 34] == 2 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0xA5, 495)
            check(fcb_close(0, verify_fcb.as_mut_ptr()) == 0, 496)
            OUTPUT_WRITE_ACTIVE = 1
            var verify_pos: u16 = 0
            while verify_pos < 1052 {
                const read_status = fcb_read_seq_far(0, large_reopen.as_mut_ptr(), 0, 0)
                var verify_byte: u16 = 0
                while verify_byte < 128 && verify_pos + verify_byte < 1052 {
                    check(DTA[verify_byte as! usize] == INPUT_BYTES[(verify_pos + verify_byte) as! usize], 451)
                    verify_byte = verify_byte + 1
                }
                verify_pos = verify_pos + 128
                if verify_pos < 1052 { check(read_status == 0, 452) }
            }
            var final_record: u16 = 9
            while final_record < 512 { check(fcb_read_seq_far(0, large_reopen.as_mut_ptr(), 0, 0) == 0, 453); final_record = final_record + 1 }
            check(fcb_read_seq_far(0, large_reopen.as_mut_ptr(), 0, 0) == 0, 454)
            std.ptr.write(DTA.as_mut_ptr(), 0xD9)
            check(fcb_read_seq_far(0, large_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xD9, 455)
            OUTPUT_WRITE_ACTIVE = 0
            verify_filesize(1, 65664, 530)
            verify_filesize(128, 513, 534)
            println("AH=23h dispatch FILESIZE at 65,664 bytes: exact one-byte RR and 513 rounded 128-byte records passed")
            println("AH=28h CX=0 RR=513 RECSIZ=128 passed: 65664-byte size, 129-cluster mirrored chain, original prefix and final-record/EOF access")
            var original_chain: [u16; 129] = [0; 129]
            var original_chain_len: u16 = 0
            var original_cluster: u16 = 2
            while original_chain_len < 129 {
                original_chain[original_chain_len as! usize] = original_cluster
                original_cluster = fat_get(FATIMG.as_mut_ptr(), original_cluster)
                original_chain_len = original_chain_len + 1
            }
            check(original_cluster == 0xFFF, 475)
            // Truncate across the 64 KiB boundary by one byte. The cluster
            // containing byte 65,536 must remain allocated and readable.
            check(fcb_close(0, large_reopen.as_mut_ptr()) == 0, 505)
            init = 0
            while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            init = 0
            while init < 512 {
                std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0)
                std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0)
                std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0)
                init = init + 1
            }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var boundary_fcb: [u8; 37] = [0; 37]
            boundary_fcb[1] = 84; boundary_fcb[2] = 69; boundary_fcb[3] = 83; boundary_fcb[4] = 84
            boundary_fcb[5] = 32; boundary_fcb[6] = 32; boundary_fcb[7] = 32; boundary_fcb[8] = 32
            boundary_fcb[9] = 65; boundary_fcb[10] = 83; boundary_fcb[11] = 77
            check(kernel_fcb_open_prod(0, boundary_fcb.as_mut_ptr(), 0) == 0, 506)
            check(boundary_fcb[16] == 0x80 && boundary_fcb[17] == 0 && boundary_fcb[18] == 1 && boundary_fcb[19] == 0, 507)
            boundary_fcb[14] = 1; boundary_fcb[15] = 0
            boundary_fcb[33] = 1; boundary_fcb[34] = 0; boundary_fcb[35] = 1; boundary_fcb[36] = 0
            init = 0
            while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init as! u16) as! isize), boundary_fcb[init]); init = init + 1 }
            BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
            DMA_SEG = 0; DMA_OFF = 0x8000
            std.ptr.write(DTA.as_mut_ptr(), 0xC8)
            const boundary_write_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
            check(boundary_write_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 508)
            check(DTA[0] == 0xC8, 509)
            init = 0
            while init < 37 { boundary_fcb[init] = PSP[(0x4000 + init as! u16) as! usize]; init = init + 1 }
            check(boundary_fcb[33] == 1 && boundary_fcb[34] == 0 && boundary_fcb[35] == 1 && boundary_fcb[36] == 0, 510)
            check(fcb_close(0, boundary_fcb.as_mut_ptr()) == 0, 511)
            check(std.ptr.read(large_entry.offset(28)) == 1 && std.ptr.read(large_entry.offset(29)) == 0 && std.ptr.read(large_entry.offset(30)) == 1 && std.ptr.read(large_entry.offset(31)) == 0, 512)
            var boundary_cluster: u16 = 0
            while boundary_cluster < 129 {
                const cluster = original_chain[boundary_cluster as! usize]
                const expected_link: u16 = if boundary_cluster == 128 { 0xFFF } else { original_chain[(boundary_cluster + 1) as! usize] }
                check(fat_get(FATIMG.as_mut_ptr(), cluster) == expected_link, 513)
                boundary_cluster = boundary_cluster + 1
            }
            boundary_cluster = 2
            while boundary_cluster <= 130 {
                check(fat_get(FATIMG.as_mut_ptr(), boundary_cluster) == fat_get(FATMEDIA.as_mut_ptr(), boundary_cluster) && fat_get(FATIMG.as_mut_ptr(), boundary_cluster) == fat_get(FATMEDIA.as_mut_ptr().offset(512), boundary_cluster), 514)
                boundary_cluster = boundary_cluster + 1
            }
            init = 0
            while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
            init = 0
            while init < 512 {
                std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0)
                std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0)
                std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0)
                init = init + 1
            }
            FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
            var boundary_reopen: [u8; 37] = [0; 37]
            boundary_reopen[1] = 84; boundary_reopen[2] = 69; boundary_reopen[3] = 83; boundary_reopen[4] = 84
            boundary_reopen[5] = 32; boundary_reopen[6] = 32; boundary_reopen[7] = 32; boundary_reopen[8] = 32
            boundary_reopen[9] = 65; boundary_reopen[10] = 83; boundary_reopen[11] = 77
            check(kernel_fcb_open_prod(0, boundary_reopen.as_mut_ptr(), 0) == 0, 515)
            check(boundary_reopen[16] == 1 && boundary_reopen[17] == 0 && boundary_reopen[18] == 1 && boundary_reopen[19] == 0, 516)
            boundary_reopen[14] = 128; boundary_reopen[15] = 0
            boundary_reopen[33] = 0xFF; boundary_reopen[34] = 1; boundary_reopen[35] = 0; boundary_reopen[36] = 0xA5
            init = 0
            while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init as! u16) as! isize), boundary_reopen[init]); init = init + 1 }
            var boundary_dta: u16 = 0
            while boundary_dta < 512 { std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + boundary_dta) as! isize), 0xC9); boundary_dta = boundary_dta + 1 }
            BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
            DMA_SEG = 0; DMA_OFF = 0x8000
            const boundary_read_status = dispatch21_27(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 2, ax: 0x2700, ip: 0, cs: 0, flags: 0 })
            check(boundary_read_status == 3 && BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 2, 517)
            init = 0
            while init < 128 { check(PSP[(0x8000 + init) as! usize] == (0x31 + init * 3) as! u8, 518); init = init + 1 }
            check(PSP[0x8000 + 128] == 0xC7, 519)
            boundary_dta = 129
            while boundary_dta < 256 { check(PSP[(0x8000 + boundary_dta) as! usize] == 0, 520); boundary_dta = boundary_dta + 1 }
            boundary_dta = 256
            while boundary_dta < 512 { check(PSP[(0x8000 + boundary_dta) as! usize] == 0xC9, 521); boundary_dta = boundary_dta + 1 }
            init = 0
            while init < 37 { boundary_reopen[init] = PSP[(0x4000 + init as! u16) as! usize]; init = init + 1 }
            check(boundary_reopen[33] == 1 && boundary_reopen[34] == 2 && boundary_reopen[35] == 0 && boundary_reopen[36] == 0xA5, 522)
            check(boundary_reopen[32] == 1 && boundary_reopen[12] == 4 && boundary_reopen[13] == 0, 523)
            boundary_dta = 0
            while boundary_dta < 512 { std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + boundary_dta) as! isize), 0xCA); boundary_dta = boundary_dta + 1 }
            const boundary_eof_status = dispatch21_27(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 2, ax: 0x2700, ip: 0, cs: 0, flags: 0 })
            check(boundary_eof_status == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 524)
            boundary_dta = 0
            while boundary_dta < 512 { check(PSP[(0x8000 + boundary_dta) as! usize] == 0xCA, 525); boundary_dta = boundary_dta + 1 }
            init = 0
            while init < 37 { boundary_reopen[init] = PSP[(0x4000 + init as! u16) as! usize]; init = init + 1 }
            check(boundary_reopen[33] == 1 && boundary_reopen[34] == 2 && boundary_reopen[35] == 0 && boundary_reopen[36] == 0xA5, 526)
            check(boundary_reopen[32] == 1 && boundary_reopen[12] == 4 && boundary_reopen[13] == 0, 527)
            check(fcb_close(0, boundary_reopen.as_mut_ptr()) == 0, 528)
            verify_filesize(1, 65537, 538)
            verify_filesize(128, 513, 542)
            println("AH=23h dispatch FILESIZE at 65,537 bytes: exact one-byte RR and 513 rounded 128-byte records passed")
            println("AH=28h RR=65537 RECSIZ=1 retained byte 65536 and cluster 129; cache-cleared AH=27h RR=511 returned one full and one padded partial record, then EOF")
            var truncate_case: u8 = 0
            while truncate_case < 2 {
                check(fcb_close(0, large_reopen.as_mut_ptr()) == 0, 456)
                init = 0
                while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
                init = 0
                while init < 512 {
                    std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0)
                    std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0)
                    std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0)
                    init = init + 1
                }
                FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
                var truncate_fcb: [u8; 37] = [0; 37]
                truncate_fcb[1] = 84; truncate_fcb[2] = 69; truncate_fcb[3] = 83; truncate_fcb[4] = 84
                truncate_fcb[5] = 32; truncate_fcb[6] = 32; truncate_fcb[7] = 32; truncate_fcb[8] = 32
                truncate_fcb[9] = 65; truncate_fcb[10] = 83; truncate_fcb[11] = 77
                check(kernel_fcb_open_prod(0, truncate_fcb.as_mut_ptr(), 0) == 0, 457)
                const prior_size_low: u8 = if truncate_case == 0 { 1 } else { 0 }
                check(truncate_fcb[16] == prior_size_low && truncate_fcb[17] == 0 && truncate_fcb[18] == 1 && truncate_fcb[19] == 0, 458)
                truncate_fcb[14] = 128; truncate_fcb[15] = 0
                const truncate_rr: u16 = if truncate_case == 0 { 512 } else { 511 }
                truncate_fcb[33] = truncate_rr as! u8; truncate_fcb[34] = (truncate_rr >> 8) as! u8; truncate_fcb[35] = 0; truncate_fcb[36] = 0xA5
                init = 0
                while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init as! u16) as! isize), truncate_fcb[init]); init = init + 1 }
                var dta_check: u16 = 0
                while dta_check < 1024 { std.ptr.write(DTA.as_mut_ptr().offset(dta_check as! isize), 0xC4); dta_check = dta_check + 1 }
                BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 0
                const truncate_status = dispatch21_28(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 0, ax: 0x2800, ip: 0, cs: 0, flags: 0 })
                check(truncate_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 459)
                dta_check = 0
                while dta_check < 1024 { check(DTA[dta_check as! usize] == 0xC4, 460); dta_check = dta_check + 1 }
                init = 0
                while init < 37 { truncate_fcb[init] = PSP[(0x4000 + init as! u16) as! usize]; init = init + 1 }
                check(truncate_fcb[33] == truncate_rr as! u8 && truncate_fcb[34] == (truncate_rr >> 8) as! u8 && truncate_fcb[35] == 0 && truncate_fcb[36] == 0xA5, 461)
                check(fcb_close(0, truncate_fcb.as_mut_ptr()) == 0, 462)
                const retained_clusters: u16 = (truncate_rr + 3) / 4
                const target_low: u8 = if truncate_case == 0 { 0 } else { 0x80 }
                const target_high: u8 = if truncate_case == 0 { 0 } else { 0xFF }
                const target_word1: u8 = if truncate_case == 0 { 1 } else { 0 }
                check(std.ptr.read(large_entry.offset(28)) == target_low && std.ptr.read(large_entry.offset(29)) == target_high && std.ptr.read(large_entry.offset(30)) == target_word1 && std.ptr.read(large_entry.offset(31)) == 0, 463)
                check(std.ptr.read(large_entry.offset(26)) == 2 && std.ptr.read(large_entry.offset(27)) == 0, 464)
                var retained: u16 = 0
                while retained < retained_clusters {
                    const cluster = original_chain[retained as! usize]
                    const expected_link: u16 = if retained + 1 == retained_clusters { 0xFFF } else { original_chain[(retained + 1) as! usize] }
                    check(fat_get(FATIMG.as_mut_ptr(), cluster) == expected_link, 465)
                    retained = retained + 1
                }
                while retained < 129 {
                    const released_cluster = original_chain[retained as! usize]
                    check(fat_get(FATIMG.as_mut_ptr(), released_cluster) == 0, 467)
                    retained = retained + 1
                }
                retained = 2
                while retained <= 130 {
                    check(fat_get(FATIMG.as_mut_ptr(), retained) == fat_get(FATMEDIA.as_mut_ptr(), retained) && fat_get(FATIMG.as_mut_ptr(), retained) == fat_get(FATMEDIA.as_mut_ptr().offset(512), retained), 468)
                    retained = retained + 1
                }
                init = 0
                while init < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(init as! isize), 0); init = init + 1 }
                init = 0
                while init < 512 {
                    std.ptr.write(FATIMG.as_mut_ptr().offset(init as! isize), 0)
                    std.ptr.write(SECTBUF.as_mut_ptr().offset(init as! isize), 0)
                    std.ptr.write(DIRSECT.as_mut_ptr().offset(init as! isize), 0)
                    init = init + 1
                }
                FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
                var truncate_reopen: [u8; 37] = [0; 37]
                truncate_reopen[1] = 84; truncate_reopen[2] = 69; truncate_reopen[3] = 83; truncate_reopen[4] = 84
                truncate_reopen[5] = 32; truncate_reopen[6] = 32; truncate_reopen[7] = 32; truncate_reopen[8] = 32
                truncate_reopen[9] = 65; truncate_reopen[10] = 83; truncate_reopen[11] = 77
                check(kernel_fcb_open_prod(0, truncate_reopen.as_mut_ptr(), 0) == 0, 469)
                check(truncate_reopen[16] == target_low && truncate_reopen[17] == target_high && truncate_reopen[18] == target_word1 && truncate_reopen[19] == 0, 470)
                var eof_fcb: [u8; 37] = [0; 37]
                eof_fcb[1] = 84; eof_fcb[2] = 69; eof_fcb[3] = 83; eof_fcb[4] = 84
                eof_fcb[5] = 32; eof_fcb[6] = 32; eof_fcb[7] = 32; eof_fcb[8] = 32
                eof_fcb[9] = 65; eof_fcb[10] = 83; eof_fcb[11] = 77
                check(kernel_fcb_open_prod(0, eof_fcb.as_mut_ptr(), 0) == 0, 504)
                eof_fcb[14] = 128; eof_fcb[33] = 0xFF; eof_fcb[34] = 1; eof_fcb[36] = 0xA5
                init = 0; while init < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x4000 + init as! u16) as! isize), eof_fcb[init]); init = init + 1 }
                init = 0; while init < 256 { std.ptr.write(PSP.as_mut_ptr().offset((0x8000 + init as! u16) as! isize), 0xCC); init = init + 1 }
                BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
                DMA_SEG = 0; DMA_OFF = 0x8000
                const block_eof_status = dispatch21_27(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4000, cx: 2, ax: 0x2700, ip: 0, cs: 0, flags: 0 })
                const expected_records: u16 = if truncate_case == 0 { 1 } else { 0 }
                check(block_eof_status == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == expected_records && PSP[0x7000 + 20] == expected_records as! u8, 498)
                const expected_rr: u16 = if truncate_case == 0 { 512 } else { 511 }
                check(PSP[0x4000 + 12] == (if truncate_case == 0 { 4 } else { 3 }) && PSP[0x4000 + 13] == 0 && PSP[0x4000 + 32] == (if truncate_case == 0 { 0 } else { 127 }) && PSP[0x4000 + 33] == expected_rr as! u8 && PSP[0x4000 + 34] == (expected_rr >> 8) as! u8 && PSP[0x4000 + 35] == 0 && PSP[0x4000 + 36] == 0xA5, 499)
                var eof_byte: u16 = 0
                while eof_byte < 256 {
                    if truncate_case == 0 && eof_byte < 128 { check(PSP[(0x8000 + eof_byte) as! usize] == (0x31 + eof_byte * 3) as! u8, 500) }
                    else { check(PSP[(0x8000 + eof_byte) as! usize] == 0xCC, 501) }
                    eof_byte = eof_byte + 1
                }
                check(fcb_close(0, eof_fcb.as_mut_ptr()) == 0, 502)
                var read_record: u16 = 0
                while read_record < 9 {
                    check(fcb_read_seq_far(0, truncate_reopen.as_mut_ptr(), 0, 0) == 0, 471)
                    var prefix_byte: u16 = 0
                    while prefix_byte < 128 && read_record * 128 + prefix_byte < 1052 {
                        check(DTA[prefix_byte as! usize] == INPUT_BYTES[(read_record * 128 + prefix_byte) as! usize], 472)
                        prefix_byte = prefix_byte + 1
                    }
                    read_record = read_record + 1
                }
                READ_COUNT = 0
                fcb_store_rr(truncate_reopen.as_mut_ptr(), (truncate_rr - 1) as! u32, 128)
                check(fcb_read_seq_far(0, truncate_reopen.as_mut_ptr(), 0, 0) == 0, 471)
                dta_check = 0
                while dta_check < 1024 { std.ptr.write(DTA.as_mut_ptr().offset(dta_check as! isize), 0xC5); dta_check = dta_check + 1 }
                check(fcb_read_seq_far(0, truncate_reopen.as_mut_ptr(), 0, 0) == 1, 473)
                dta_check = 0
                while dta_check < 1024 { check(DTA[dta_check as! usize] == 0xC5, 473); dta_check = dta_check + 1 }
                check(fcb_close(0, truncate_reopen.as_mut_ptr()) == 0, 474)
                const exact_size: u32 = if truncate_case == 0 { 65536 } else { 65408 }
                const rounded_records: u32 = if truncate_case == 0 { 512 } else { 511 }
                const verify_code: u16 = 546 + truncate_case as! u16 * 8
                verify_filesize(1, exact_size, verify_code)
                verify_filesize(128, rounded_records, verify_code + 4)
                println("AH=23h dispatch FILESIZE after same-volume truncation RR={truncate_rr}: exact one-byte RR, rounded count and caller preservation passed")
                println("AH=28h same-volume truncate RR={truncate_rr}: size and {retained_clusters}-cluster chain, prefix, final record and cache-cleared EOF passed")
                truncate_case = truncate_case + 1
            }
            LARGE_VOLUME = 0
        }
    test_default_drive_open_sequential_read()
    test_default_drive_random_read_write()
    test_default_drive_random_block_cross_volume()
    test_default_drive_close()
    test_default_drive_create_extend_close()
    test_default_drive_create_sequential_write_close()
    test_extended_default_drive_create_masks()
    println("Guest ASM main host test passed")
}
EOF

# Extract the production AH=0Fh and AH=14h branch bodies with caller staging.
{
    printf '\n@unchecked\nfn dispatch21_open_seq(r: Intpack) -> u16 {\n    unsafe {\n        const fn_num = ((r.ax >> 8) & 0xFF) as! u8\n'
    awk '
        /^        } else if fn_num == 0x0F \{/ { print "        if fn_num == 0x0F {"; active=1; next }
        active && /^        } else if fn_num == 0x13/ { active=0; next }
        active { print }
    ' "$kernel_source"
    awk '
        /^        } else if fn_num == 0x10 \|\| fn_num == 0x14 \|\| fn_num == 0x15 \|\| fn_num == 0x16 \{/ { print "        } else if fn_num == 0x10 || fn_num == 0x14 || fn_num == 0x15 || fn_num == 0x16 {"; active=1; next }
        active && /^        } else if fn_num == 0x21/ { active=0; next }
        active { sub(/FCBSEQ_FN = fn_num$/, "FCBSEQ_FN = fn_num as! u16"); print }
    ' "$kernel_source"
    printf '        } else { return 0xFFFF }\n    }\n}\n'
} >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
fn test_default_drive_open_sequential_read() {
    unsafe {
        MULTI_VOLUME = 1; CURRENT_DRIVE = 0; FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; KEEP_VOLUME = 1
        const fats_ptr = DRIVE_FATMEDIA.as_mut_ptr()
        const dirs_ptr = DRIVE_DIRMEDIA.as_mut_ptr()
        const data_ptr = DRIVE_DISK.as_mut_ptr()
        const mem = MEMORY.as_mut_ptr()
        const psp = PSP.as_mut_ptr()
        var i: u16 = 0
        while i < 4096 { std.ptr.write(fats_ptr.offset(i as! isize), 0); i = i + 1 }
        // Entries 0 and 1 are reserved; blank ones would look free to ALLOCATE.
        i = 0
        while i < 8 { fat_set(fats_ptr.offset((i * 512) as! isize), 0, 0xFF8); fat_set(fats_ptr.offset((i * 512) as! isize), 1, 0xFFF); i = i + 1 }
        i = 0
        while i < 1536 { std.ptr.write(dirs_ptr.offset(i as! isize), 0); i = i + 1 }
        const name = [83,65,77,69,32,32,32,32,68,65,84]
        i = 0
        while i < 11 { std.ptr.write(dirs_ptr.offset(i as! isize), name[i as usize]); std.ptr.write(dirs_ptr.offset((512 + i) as! isize), name[i as usize]); i = i + 1 }
        std.ptr.write(dirs_ptr.offset(11), 0x20); std.ptr.write(dirs_ptr.offset(26), 2); std.ptr.write(dirs_ptr.offset(28), 131)
        std.ptr.write(dirs_ptr.offset(523), 0x20); std.ptr.write(dirs_ptr.offset(538), 2); std.ptr.write(dirs_ptr.offset(540), 129)
        fat_set(fats_ptr, 2, 0xFFF); fat_set(fats_ptr.offset(1024), 2, 0xFFF)
        fat_set(fats_ptr.offset(2048), 2, 0xFFF); fat_set(fats_ptr.offset(3072), 2, 0xFFF)
        i = 0
        while i < 131 { std.ptr.write(data_ptr.offset(i as! isize), (0x10 + i) as! u8); i = i + 1 }
        i = 0
        while i < 129 { std.ptr.write(data_ptr.offset((40960 + i) as! isize), (0x80 + i) as! u8); i = i + 1 }
        var roots: [u8; 64] = [0; 64]
        i = 0
        while i < 32 { roots[i as usize] = std.ptr.read(dirs_ptr.offset(i as! isize)); roots[(32 + i) as usize] = std.ptr.read(dirs_ptr.offset((512 + i) as! isize)); i = i + 1 }
        var fats: [u8; 4096] = [0; 4096]
        i = 0
        while i < 4096 { fats[i as usize] = std.ptr.read(fats_ptr.offset(i as! isize)); i = i + 1 }
        std.ptr.write(mem.offset(0x4FFF), 0xA7); std.ptr.write(mem.offset(0x5025), 0xA7); std.ptr.write(mem.offset(0x5000), 0)
        i = 0
        while i < 11 { std.ptr.write(mem.offset((0x5001 + i) as! isize), name[i as usize]); i = i + 1 }
        i = 0
        while i < 260 { std.ptr.write(psp.offset((0x5FFF + i) as! isize), 0xD6); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0x6000, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5000, cx: 0, ax: 0x0F00, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open_seq(regs) == 0, 710)
        check(std.ptr.read(mem.offset(0x5000)) == 1 && std.ptr.read(mem.offset(0x5010)) == 131 && std.ptr.read(mem.offset(0x5011)) == 0, 711)
        check(std.ptr.read(mem.offset(0x4FFF)) == 0xA7 && std.ptr.read(mem.offset(0x5025)) == 0xA7, 712)
        CURRENT_DRIVE = 1
        DMA_SEG = 0; DMA_OFF = 0x6000; READ_COUNT = 0
        check(dispatch21_open_seq(Intpack { ax: 0x1400, ..regs }) == 0, 713)
        check(READ_COUNT == 1 && READ_DRIVES[0] == 0 && READ_SECTORS[0] == 20 && std.ptr.read(mem.offset(0x5000)) == 1, 726)
        i = 0
        while i < 128 { check(std.ptr.read(psp.offset((0x6000 + i) as! isize)) == (0x10 + i) as! u8, 714); i = i + 1 }
        check(std.ptr.read(mem.offset(0x5020)) == 1 && std.ptr.read(mem.offset(0x5021)) == 0, 715)
        i = 0
        while i < 128 { std.ptr.write(psp.offset((0x6000 + i) as! isize), 0xD6); i = i + 1 }
        check(dispatch21_open_seq(Intpack { ax: 0x1400, ..regs }) == 3, 716)
        // The sector is still buffered, so BUFSEC does not read it again.
        check(READ_COUNT == 1, 727)
        i = 0
        while i < 3 { check(std.ptr.read(psp.offset((0x6000 + i) as! isize)) == (0x90 + i) as! u8, 717); i = i + 1 }
        i = 3
        while i < 128 { check(std.ptr.read(psp.offset((0x6000 + i) as! isize)) == 0, 718); i = i + 1 }
        check(std.ptr.read(mem.offset(0x5020)) == 2 && std.ptr.read(mem.offset(0x5021)) == 0, 719)
        i = 0
        while i < 128 { std.ptr.write(psp.offset((0x6000 + i) as! isize), 0xD6); i = i + 1 }
        check(dispatch21_open_seq(Intpack { ax: 0x1400, ..regs }) == 1, 720)
        check(READ_COUNT == 1 && DRIVE_WRITE0 == 0 && DRIVE_WRITE1 == 0 && DRIVE_WRITE2 == 0 && DRIVE_WRITE3 == 0, 728)
        i = 0
        while i < 128 { check(std.ptr.read(psp.offset((0x6000 + i) as! isize)) == 0xD6, 721); i = i + 1 }
        check(std.ptr.read(mem.offset(0x5020)) == 2 && std.ptr.read(mem.offset(0x5021)) == 0 && std.ptr.read(psp.offset(0x5FFF)) == 0xD6 && std.ptr.read(psp.offset(0x6080)) == 0xD6, 722)
        i = 0
        while i < 32 { check(std.ptr.read(dirs_ptr.offset(i as! isize)) == roots[i as usize] && std.ptr.read(dirs_ptr.offset((512 + i) as! isize)) == roots[(32 + i) as usize], 723); i = i + 1 }
        i = 0
        while i < 4096 { check(std.ptr.read(fats_ptr.offset(i as! isize)) == fats[i as usize], 724); i = i + 1 }
        check(DRIVE_WRITE0 == 0 && DRIVE_WRITE1 == 0 && DRIVE_WRITE2 == 0 && DRIVE_WRITE3 == 0, 725)
        println("AH=0Fh OPEN on default A:, then default B:, AH=14h reads: A binding, exact full and padded partial records, EOF, guards and unchanged volumes passed")
    }
}
EOF
{ transfer_disk_runs read write; transfer_functions both; } >>"$work/harness.and"
extract_functions "$kernel_source" fat_get fat_set cluster_sector >>"$work/harness.and"
extract_functions "$kernel_source" find_file find_file_matching fcb_open fcb_open_matching | sed 's/^fn fcb_open(/fn kernel_fcb_open(/' >>"$work/harness.and"
extract_functions "$kernel_source" fcb_open_matching | sed -e 's/^fn fcb_open_matching(/fn kernel_fcb_open_prod(/' -e 's/open_ent(drv, fcb, ent)/kernel_open_ent(drv, fcb, ent)/' >>"$work/harness.and"
extract_functions "$kernel_source" open_ent | sed 's/^fn open_ent(/fn kernel_open_ent(/' >>"$work/harness.and"
extract_functions "$kernel_source" read_fat load_fat write_fat flush_dir fcb_close fcb_close_matching fcb_search fcb_delete fcb_create \
    | sed -e 's/disk_write_lba(drv, lba, fatsiz, img)/disk_write_lba(drv, lba, fatsiz as! u16, img)/' -e 's/^fn fcb_delete(/fn kernel_fcb_delete(/' -e 's/^fn fcb_create(/fn kernel_fcb_create(/' -e 's/open_ent(drv, fcb, target)/kernel_open_ent(drv, fcb, target)/' >>"$work/harness.and"
extract_functions "$kernel_source"  \
    | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' >>"$work/harness.and"
extract_functions "$kernel_source" fcb_normalize fcb_drive fcb_write_random_block28 fcb_set_random_record \
    | sed -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' -e 's/fcb_stage_in(/block28_stage_in(/g' -e 's/fcb_stage_out(/block28_stage_out(/g' >>"$work/harness.and"
extract_functions "$kernel_source" fcb_open15 fcb_seq_work \
    | sed -e 's/fcb_stage_in(/dispatch_stage_in(/g' -e 's/fcb_stage_out(/dispatch_stage_out(/g' -e 's/fcb_open(0, fcb)/kernel_fcb_open(0, fcb)/g' -e 's/fcb_create(drv, fcb,/kernel_fcb_create(drv, fcb,/g' >>"$work/harness.and"
extract_functions "$kernel_source" fcb_stage_in fcb_stage_out \
    | sed -e 's/^fn fcb_stage_in(/fn dispatch_stage_in(/' -e 's/^fn fcb_stage_out(/fn dispatch_stage_out(/' -e 's/std.x86.far_copy_from_seg(/fcb_memory_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/fcb_memory_to_seg(/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' >>"$work/harness.and"
extract_functions "$kernel_source" fcb_stage_in fcb_stage_out \
    | sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/FCBDATA.as_ptr()/FCBDATA.as_mut_ptr()/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
static mut BLOCK27_MEMORY_CALLER: u8 = 0
@unchecked
fn block27_stage_in(r: Intpack) -> *mut u8 {
    unsafe { if BLOCK27_MEMORY_CALLER != 0 { dispatch_stage_in(r) } else { fcb_stage_in(r) } }
}
@unchecked
fn block27_stage_out(r: Intpack) {
    unsafe { if BLOCK27_MEMORY_CALLER != 0 { dispatch_stage_out(r) } else { fcb_stage_out(r) } }
}
static mut BLOCK28_MEMORY_CALLER: u8 = 0
@unchecked
fn block28_stage_in(r: Intpack) -> *mut u8 {
    unsafe { if BLOCK28_MEMORY_CALLER != 0 { dispatch_stage_in(r) } else { fcb_stage_in(r) } }
}
@unchecked
fn block28_stage_out(r: Intpack) {
    unsafe { if BLOCK28_MEMORY_CALLER != 0 { dispatch_stage_out(r) } else { fcb_stage_out(r) } }
}
EOF
extract_functions "$kernel_source" fcb_read_random_block27 \
    | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/fcb_stage_in(/block27_stage_in(/g' -e 's/fcb_stage_out(/block27_stage_out(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' >>"$work/harness.and"
extract_functions "$kernel_source" rnd_work \
    | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' \
          -e 's/fcb_stage_in(/dispatch_stage_in(/g' -e 's/fcb_stage_out(/dispatch_stage_out(/g' \
          -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
static mut RND_DS: u16 = 0
static mut RND_DX: u16 = 0
static mut RND_FN: u8 = 0
static mut RND_STATUS: u8 = 0
EOF
{
    printf '\n@unchecked\nfn dispatch21_27(r: Intpack) -> u16 {\n    unsafe {\n'
    awk '
        /^        } else if fn_num == 0x27 \{/ { active=1; next }
        /^        } else if fn_num == 0x28 \{/ { exit }
        active { print }
    ' "$kernel_source"
    printf '    }\n}\n'
} >>"$work/harness.and"
# Extract the guest AH=28h dispatch branch so the host case enters through its real register/FCB staging path.
{
    printf '\n@unchecked\nfn dispatch21_28(r: Intpack) -> u16 {\n    unsafe {\n'
    awk '
        /^        } else if fn_num == 0x28 \{/ { active=1; next }
        /^        } else if fn_num == 1 \{/ { exit }
        active { print }
    ' "$kernel_source"
    printf '    }\n}\n'
} >>"$work/harness.and"
{
    printf '\n@unchecked\nfn dispatch21_23(r: Intpack) -> u16 {\n    unsafe {\n        const fn_num = ((r.ax >> 8) & 0xFF) as! u8\n'
    awk '/^            if fn_num == 0x23 \{ return fcb_file_size\(r\) as! u16 \}/ { print; exit }' "$kernel_source"
    printf '        0xFFFF\n    }\n}\n'
} >>"$work/harness.and"
extract_functions "$kernel_source" fcb_file_size >>"$work/harness.and"
extract_functions "$kernel_source" fcb_file_size \
    | sed -e 's/^fn fcb_file_size(/fn fcb_file_size_memory(/' -e 's/fcb_stage_in(/dispatch_stage_in(/g' \
          -e 's/std.x86.far_copy_to_seg(/fcb_memory_to_seg(/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn dispatch21_23_memory(r: Intpack) -> u16 {
    unsafe { if ((r.ax >> 8) & 0xFF) as! u8 == 0x23 { return fcb_file_size_memory(r) as! u16 }; 0xFFFF }
}
EOF
{
    printf '\n@unchecked\nfn dispatch21_24(r: Intpack) -> u16 {\n    unsafe {\n        const fn_num = ((r.ax >> 8) & 0xFF) as! u8\n        if fn_num == 0x24 {\n'
    awk '
        index($0, "fn_num == 0x23 || fn_num == 0x24") { branch=1; next }
        branch && index($0, "fn_num == 0x27") { exit }
        branch && /^            const raw = fcb_stage_in\(r\)/ { active=1 }
        active { print }
        active && /^            return 0$/ { exit }
    ' "$kernel_source" | sed -e 's/fcb_stage_in(/dispatch_stage_in(/g' -e 's/std\.x86\.far_copy_to_seg(/fcb_memory_to_seg(/g'
    printf '        }\n        0xFFFF\n    }\n}\n'
} >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
static mut SEARCH1112_DS: u16 = 0
static mut SEARCH1112_DX: u16 = 0
static mut SEARCH1112_FIRST: u8 = 0
static mut SEARCH1112_STATUS: u8 = 0
static mut SEARCH1112_DTA: [u8; 40] = [0; 40]
static mut SEARCH_DTA_SNAPSHOT: [u8; 35] = [0; 35]
EOF
# Extract the guest AH=21h/AH=22h dispatch branch, including production rnd_work.
{
    printf '\n@unchecked\nfn dispatch21_random(r: Intpack) -> u16 {\n    unsafe {\n        const fn_num = ((r.ax >> 8) & 0xFF) as! u8\n'
    awk '
        /^        } else if fn_num == 0x21 \|\| fn_num == 0x22 \{/ { active=1; next }
        /^        } else if fn_num == 0x23/ { if (active) exit }
        active { print }
    ' "$kernel_source"
    printf '        0xFFFF\n    }\n}\n'
} >>"$work/harness.and"

extract_functions "$kernel_source" fcb_search1112 | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/SEARCH1112_DTA.as_ptr()/SEARCH1112_DTA.as_mut_ptr()/g' >>"$work/harness.and"
{
    printf '
@unchecked
fn dispatch21_search(r: Intpack) -> u16 {
    unsafe {
        const fn_num = ((r.ax >> 8) & 0xFF) as! u8
'
    awk '
        /^        } else if fn_num == 0x11/ { active=1; next }
        /^        } else if fn_num == 0x10 / { exit }
        active { print }
    ' "$kernel_source"
    printf '        0xFFFF
    }
}
'
} >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
@unchecked
fn fcb_memory_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]) }; i = i + 1 }
}
@unchecked
fn fcb_memory_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }; i = i + 1 }
}

@unchecked
fn dispatch21_open(r: Intpack) -> u16 {
    unsafe {
        const fn_num = ((r.ax >> 8) & 0xFF) as! u8
        if fn_num == 0x0F {
            OPEN15_DS = r.ds
            OPEN15_DX = r.dx
            fcb_open15()
            return OPEN15_STATUS as! u16
        }
        if fn_num == 0x10 || fn_num == 0x14 || fn_num == 0x15 || fn_num == 0x16 {
            FCBSEQ_DS = r.ds
            FCBSEQ_DX = r.dx
            FCBSEQ_FN = fn_num as! u16
            DMA_SEG = r.es
            DMA_OFF = r.di
            fcb_seq_work()
            return FCBSEQ_STATUS as! u16
        }
        0xFFFF
    }
}

@unchecked
fn dispatch21_28_create_case(r: Intpack) -> u16 {
    unsafe {
        BLOCK28_DS = r.ds
        BLOCK28_DX = r.dx
        BLOCK28_CX = r.cx
        DMA_SEG = r.es
        DMA_OFF = r.di
        fcb_write_random_block28()
        BLOCK28_STATUS as! u16
    }
}

fn test_default_drive_create_extend_close() {
    unsafe {
        MULTI_VOLUME = 1
        CURRENT_DRIVE = 0
        var i: u16 = 0
        while i < 1536 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        const a_root = DRIVE_DIRMEDIA.as_mut_ptr()
        const b_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        const name = [67,82,79,83,83,32,32,32,68,65,84]
        i = 0
        while i < 11 { std.ptr.write(b_root.offset(i as! isize), name[i as usize]); i = i + 1 }
        std.ptr.write(b_root.offset(11), 0x20)
        std.ptr.write(b_root.offset(26), 3)
        std.ptr.write(b_root.offset(28), 0xB2)
        std.ptr.write(b_root.offset(29), 0xB2)
        i = 0
        while i < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(0), 0xF8); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1), 0xFF); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(2), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 0xF8); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1025), 0xFF); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1026), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(512), 0xF8); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(513), 0xFF); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(514), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 0xF8); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1025), 0xFF); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1026), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1536), 0xF8); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1537), 0xFF); std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1538), 0xFF)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; FATDIRTY0 = 0; FATDIRTY1 = 0
        var b_dir_before: [u8; 32] = [0; 32]
        i = 0
        while i < 32 { b_dir_before[i as usize] = std.ptr.read(b_root.offset(i as! isize)); i = i + 1 }
        var b_fat_before: [u8; 1024] = [0; 1024]
        i = 0
        while i < 1024 { b_fat_before[i as usize] = DRIVE_FATMEDIA[(1024 + i as usize) as usize]; i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5400 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5400), 0)
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5401 + i) as! isize), name[i as usize]); i = i + 1 }
        const create_regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5400, cx: 0, ax: 0x1600, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(create_regs) == 0, 601)
        check(MEMORY[0x5400] == 1, 602)
        check(MEMORY[0x5410] == 0 && MEMORY[0x5411] == 0 && MEMORY[0x5412] == 0 && MEMORY[0x5413] == 0, 603)
        i = 37
        while i < 44 { check(MEMORY[(0x5400 + i) as usize] == 0xA5, 604); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x540E), 1); std.ptr.write(MEMORY.as_mut_ptr().offset(0x540F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5421), 1); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5422), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5423), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5424), 0)
        i = 0
        while i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x5400 + i) as! isize), MEMORY[(0x5400 + i) as usize]); i = i + 1 }
        CURRENT_DRIVE = 1
        check(dispatch21_28_create_case(Intpack { dx: 0x5400, cx: 0, di: 0x5500, es: 0, ax: 0x2800, ..create_regs }) == 0, 605)
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5400 + i) as! isize), PSP[(0x5400 + i) as usize]); i = i + 1 }
        check(MEMORY[0x5400] == 1, 606)
        i = 0
        while i < 32 { check(std.ptr.read(b_root.offset(i as! isize)) == b_dir_before[i as usize], 607); i = i + 1 }
        i = 0
        while i < 1024 { check(DRIVE_FATMEDIA[(1024 + i as usize) as usize] == b_fat_before[i as usize], 608); i = i + 1 }
        check(dispatch21_open(Intpack { ax: 0x1000, ..create_regs }) == 0, 609)
        check(MEMORY[0x5400] == 1, 610)
        i = 0
        while i < 32 { check(std.ptr.read(b_root.offset(i as! isize)) == b_dir_before[i as usize], 617); i = i + 1 }
        i = 0
        while i < 1024 { check(DRIVE_FATMEDIA[(1024 + i as usize) as usize] == b_fat_before[i as usize], 618); i = i + 1 }
        check(std.ptr.read(a_root.offset(26)) == 2 && std.ptr.read(a_root.offset(27)) == 0, 611)
        check(std.ptr.read(a_root.offset(28)) == 1 && std.ptr.read(a_root.offset(29)) == 0, 612)
        check(DRIVE_FATMEDIA[3] == 0xFF && DRIVE_FATMEDIA[4] == 0x0F, 619)
        check(DRIVE_FATMEDIA[515] == 0xFF && DRIVE_FATMEDIA[516] == 0x0F, 620)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var reopen_a: [u8; 37] = [0; 37]
        i = 0
        while i < 12 { reopen_a[i as usize] = MEMORY[(0x5400 + i) as usize]; i = i + 1 }
        check(kernel_fcb_open(0, reopen_a.as_mut_ptr()) == 0, 621)
        check(reopen_a[0] == 1 && reopen_a[16] == 1 && reopen_a[17] == 0 && reopen_a[25] == 2 && reopen_a[26] == 0, 622)
        println("AH=16h CREATE on default A:, AH=28h WRTEOF after switching to B:, then AH=10h CLOSE: FCB drive byte, guards, raw A: size/cluster and both FATs passed; same-name B: directory and FAT unchanged; cache-cleared A: reopen passed")
    }
}

fn test_default_drive_create_sequential_write_close() {
    unsafe {
        MULTI_VOLUME = 1
        CURRENT_DRIVE = 0
        var i: u16 = 0
        while i < 1536 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 4096 { std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr(), 0xF8)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(2), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(512), 0xF8)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(513), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(514), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1024), 0xF8)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1025), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1026), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1536), 0xF8)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1537), 0xFF)
        std.ptr.write(DRIVE_FATMEDIA.as_mut_ptr().offset(1538), 0xFF)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; FATDIRTY0 = 0; FATDIRTY1 = 0
        const b_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        const name = [83,69,81,87,82,32,32,32,68,65,84]
        i = 0
        while i < 11 { std.ptr.write(b_root.offset(i as! isize), name[i as usize]); i = i + 1 }
        std.ptr.write(b_root.offset(11), 0x20)
        std.ptr.write(b_root.offset(26), 3)
        std.ptr.write(b_root.offset(28), 0xB2); std.ptr.write(b_root.offset(29), 0xB2)
        var b_dir_before: [u8; 32] = [0; 32]
        i = 0
        while i < 32 { b_dir_before[i as usize] = std.ptr.read(b_root.offset(i as! isize)); i = i + 1 }
        var b_fat_before: [u8; 1024] = [0; 1024]
        i = 0
        while i < 1024 { b_fat_before[i as usize] = DRIVE_FATMEDIA[(1024 + i as usize) as usize]; i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5400 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5400), 0)
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5401 + i) as! isize), name[i as usize]); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0x1234, ds: 0x1234, di: 0x5600, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5400, cx: 0, ax: 0x1600, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(regs) == 0, 640)
        check(MEMORY[0x5400] == 1, 641)
        check(MEMORY[0x5410] == 0 && MEMORY[0x5411] == 0 && MEMORY[0x5412] == 0 && MEMORY[0x5413] == 0, 642)
        check(MEMORY[0x5425] == 0xA5 && MEMORY[0x5426] == 0xA5, 643)
        check(MEMORY[0x540C] == 0xA5 && MEMORY[0x540D] == 0 && MEMORY[0x5420] == 0xA5, 644)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x540C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x540D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5420), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x5600 + i) as! isize), ((i * 37 + 11) & 0xFF) as! u8); i = i + 1 }
        CURRENT_DRIVE = 1
        const write_status = dispatch21_open(Intpack { ax: 0x1500, ..regs })
        if write_status != 0 {
            println("SEQWRITE TRACE status {write_status}; DMA {DMA_SEG:04X}:{DMA_OFF:04X}; FCB drive {MEMORY[0x5400]}, extent {MEMORY[0x540D]:02X}{MEMORY[0x540C]:02X}, record {MEMORY[0x5420]}, RECSIZ {MEMORY[0x540F]:02X}{MEMORY[0x540E]:02X}, FILSIZ {MEMORY[0x5411]:02X}{MEMORY[0x5410]:02X}, cluster {MEMORY[0x541B]:02X}{MEMORY[0x541A]:02X}")
            check(false, 645)
        }
        check(MEMORY[0x540C] == 0 && MEMORY[0x540D] == 0 && MEMORY[0x5420] == 1, 646)
        check(MEMORY[0x540E] == 128 && MEMORY[0x540F] == 0 && MEMORY[0x5410] == 128 && MEMORY[0x5411] == 0, 647)
        check(MEMORY[0x5425] == 0xA5 && MEMORY[0x5426] == 0xA5, 648)
        check(DMA_SEG == 0x1234 && DMA_OFF == 0x5600, 649)
        check(dispatch21_open(Intpack { ax: 0x1000, ..regs }) == 0, 650)
        i = 37
        while i < 44 { check(MEMORY[(0x5400 + i) as usize] == 0xA5, 651); i = i + 1 }
        i = 0
        while i < 32 { check(std.ptr.read(b_root.offset(i as! isize)) == b_dir_before[i as usize], 652); i = i + 1 }
        i = 0
        while i < 1024 { check(DRIVE_FATMEDIA[(1024 + i as usize) as usize] == b_fat_before[i as usize], 653); i = i + 1 }
        check(DRIVE_FATMEDIA[3] == 0xFF && DRIVE_FATMEDIA[4] == 0x0F, 660)
        check(DRIVE_FATMEDIA[515] == 0xFF && DRIVE_FATMEDIA[516] == 0x0F, 661)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; FATDIRTY0 = 0; FATDIRTY1 = 0
        READBACK_OPEN = 1
        var reopen: [u8; 37] = [0; 37]
        i = 0
        while i < 12 { reopen[i as usize] = MEMORY[(0x5400 + i) as usize]; i = i + 1 }
        check(kernel_fcb_open(0, reopen.as_mut_ptr()) == 0, 654)
        check(reopen[16] == 128 && reopen[17] == 0 && reopen[25] != 0, 655)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x5600 + i) as! isize), 0); i = i + 1 }
        check(fcb_read_seq_far(0, reopen.as_mut_ptr(), 0x1234, 0x5600) == 0, 656)
        i = 0
        while i < 128 { check(PSP[(0x5600 + i) as usize] == ((i * 37 + 11) & 0xFF) as! u8, 657); i = i + 1 }
        check(reopen[12] == 0 && reopen[13] == 0 && reopen[32] == 1, 658)
        check(DMA_SEG == 0x1234 && DMA_OFF == 0x5600, 659)
        check(fcb_read_seq_far(0, reopen.as_mut_ptr(), 0x1234, 0x5600) == 1, 662)
        READBACK_OPEN = 0
        println("AH=16h CREATE A:, default switched to B:, production AH=15h wrote 128 deterministic bytes to DTA 1234:5600, AH=10h close; returned status {write_status}, FCB drive/extent/record/RECSIZ/FILSIZ/cluster {MEMORY[0x5400]}/{MEMORY[0x540D]:02X}{MEMORY[0x540C]:02X}/{MEMORY[0x5420]}/{MEMORY[0x540F]:02X}{MEMORY[0x540E]:02X}/{MEMORY[0x5411]:02X}{MEMORY[0x5410]:02X}/{MEMORY[0x541B]:02X}{MEMORY[0x541A]:02X}; cache-cleared readback and B: unchanged")
    }
}

fn run_extended_default_drive_create_mask(mask: u8, name: [u8; 11], base: u16, code: u16) {
    unsafe {
        MULTI_VOLUME = 1
        KEEP_VOLUME = 1
        CURRENT_DRIVE = 0
        const dirs = DRIVE_DIRMEDIA.as_mut_ptr()
        const fats = DRIVE_FATMEDIA.as_mut_ptr()
        const memory = MEMORY.as_mut_ptr()
        const psp = PSP.as_mut_ptr()
        const fcbdata = FCBDATA.as_mut_ptr()
        const sectors = SECTBUF.as_mut_ptr()
        const dirsect = DIRSECT.as_mut_ptr()
        var i: u16 = 0
        while i < 2048 { std.ptr.write(dirs.offset(i as! isize), 0); i = i + 1 }
        var b_i: u16 = 0
        while b_i < 11 { std.ptr.write(dirs.offset((512 + b_i) as! isize), name[b_i as usize]); b_i = b_i + 1 }
        std.ptr.write(dirs.offset(523), 0x20)
        std.ptr.write(dirs.offset(538), 3)
        std.ptr.write(dirs.offset(540), 0xB2)
        std.ptr.write(dirs.offset(541), 0xB2)
        i = 0
        while i < 4096 { std.ptr.write(fats.offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(fats, 0xF8); std.ptr.write(fats.offset(1), 0xFF); std.ptr.write(fats.offset(2), 0xFF)
        std.ptr.write(fats.offset(512), 0xF8); std.ptr.write(fats.offset(513), 0xFF); std.ptr.write(fats.offset(514), 0xFF)
        std.ptr.write(fats.offset(1024), 0xF8); std.ptr.write(fats.offset(1025), 0xFF); std.ptr.write(fats.offset(1026), 0xFF)
        std.ptr.write(fats.offset(1536), 0xF8); std.ptr.write(fats.offset(1537), 0xFF); std.ptr.write(fats.offset(1538), 0xFF)
        var b_dir_before: [u8; 32] = [0; 32]
        i = 0
        while i < 32 { b_dir_before[i as usize] = DRIVE_DIRMEDIA[(512 + i as usize)]; i = i + 1 }
        var b_fat_before: [u8; 1024] = [0; 1024]
        i = 0
        while i < 1024 { b_fat_before[i as usize] = DRIVE_FATMEDIA[(1024 + i as usize)]; i = i + 1 }
        i = 0
        while i < 48 { std.ptr.write(memory.offset((base + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(memory.offset(base as! isize), 0xFF)
        std.ptr.write(memory.offset((base + 1) as! isize), 0x31); std.ptr.write(memory.offset((base + 2) as! isize), 0x42)
        std.ptr.write(memory.offset((base + 3) as! isize), 0x53); std.ptr.write(memory.offset((base + 4) as! isize), 0x64)
        std.ptr.write(memory.offset((base + 5) as! isize), 0x75); std.ptr.write(memory.offset((base + 6) as! isize), mask)
        std.ptr.write(memory.offset((base + 7) as! isize), 0)
        i = 0
        while i < 11 { std.ptr.write(memory.offset((base + 8 + i) as! isize), name[i as usize]); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: base, cx: 0, ax: 0x1600, ip: 0, cs: 0, flags: 0 }
        i = 0
        while i < 44 { std.ptr.write(psp.offset((base + i) as! isize), MEMORY[(base + i) as usize]); i = i + 1 }
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; FATDIRTY0 = 0; FATDIRTY1 = 0
        check(dispatch21_open(regs) == 0, code)
        check(MEMORY[base as usize] == 0xFF && MEMORY[(base + 6) as usize] == mask, code + 1)
        check(MEMORY[(base + 7) as usize] == 1, code + 2)
        check(MEMORY[(base + 21) as usize] == 128 && MEMORY[(base + 22) as usize] == 0, code + 3)
        i = 0
        while i < 7 { check(MEMORY[(base + i) as usize] == [0xFF,0x31,0x42,0x53,0x64,0x75,mask][i as usize], code + 4); i = i + 1 }
        i = 44
        while i < 48 { check(MEMORY[(base + i) as usize] == 0xA5, code + 5); i = i + 1 }
        std.ptr.write(memory.offset((base + 21) as! isize), 1); std.ptr.write(memory.offset((base + 22) as! isize), 0)
        std.ptr.write(memory.offset((base + 40) as! isize), 1); std.ptr.write(memory.offset((base + 41) as! isize), 0)
        std.ptr.write(memory.offset((base + 42) as! isize), 0); std.ptr.write(memory.offset((base + 43) as! isize), 0)
        i = 0
        while i < 44 { std.ptr.write(psp.offset((base + i) as! isize), MEMORY[(base + i) as usize]); i = i + 1 }
        CURRENT_DRIVE = 1
        check(dispatch21_28_create_case(Intpack { dx: base, cx: 0, di: 0x5500, es: 0, ax: 0x2800, ..regs }) == 0, code + 6)
        i = 0
        while i < 44 { std.ptr.write(memory.offset((base + i) as! isize), PSP[(base + i) as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { dx: base, ax: 0x1000, ..regs }) == 0, code + 7)
        check(MEMORY[(base + 6) as usize] == mask && MEMORY[(base + 7) as usize] == 1, code + 8)
        check(MEMORY[(base + 21) as usize] == 1 && MEMORY[(base + 22) as usize] == 0, code + 9)
        i = 0
        while i < 7 { check(MEMORY[(base + i) as usize] == [0xFF,0x31,0x42,0x53,0x64,0x75,mask][i as usize], code + 10); i = i + 1 }
        i = 44
        while i < 48 { check(MEMORY[(base + i) as usize] == 0xA5, code + 11); i = i + 1 }
        var a_entry: *mut u8 = DRIVE_DIRMEDIA.as_mut_ptr()
        check(std.ptr.read(a_entry.offset(11)) == mask, code + 12)
        check(std.ptr.read(a_entry.offset(28)) == 1 && std.ptr.read(a_entry.offset(29)) == 0, code + 13)
        check(std.ptr.read(a_entry.offset(26)) >= 2, code + 14)
        check(DRIVE_FATMEDIA[3] == 0xFF && DRIVE_FATMEDIA[4] == 0x0F, code + 15)
        check(DRIVE_FATMEDIA[515] == 0xFF && DRIVE_FATMEDIA[516] == 0x0F, code + 16)
        i = 0
        while i < 32 { check(DRIVE_DIRMEDIA[(512 + i as usize)] == b_dir_before[i as usize], code + 17); i = i + 1 }
        i = 0
        while i < 1024 { check(DRIVE_FATMEDIA[(1024 + i as usize)] == b_fat_before[i as usize], code + 18); i = i + 1 }
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; FATDIRTY0 = 0
        i = 0
        while i < 3002 { std.ptr.write(fcbdata.offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(sectors.offset(i as! isize), 0); std.ptr.write(dirsect.offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { dx: base, ax: 0x0F00, ..regs }) == 0, code + 19)
        check(MEMORY[(base + 6) as usize] == mask && MEMORY[(base + 7) as usize] == 1, code + 20)
        check(MEMORY[(base + 21) as usize] == 128 && MEMORY[(base + 22) as usize] == 0, code + 21)
        check(MEMORY[(base + 23) as usize] == 1 && MEMORY[(base + 24) as usize] == 0 && MEMORY[(base + 25) as usize] == 0 && MEMORY[(base + 26) as usize] == 0, code + 24)
        i = 0
        while i < 7 { check(MEMORY[(base + i) as usize] == [0xFF,0x31,0x42,0x53,0x64,0x75,mask][i as usize], code + 22); i = i + 1 }
        i = 44
        while i < 48 { check(MEMORY[(base + i) as usize] == 0xA5, code + 23); i = i + 1 }
        println("AH=16h/28h/10h extended CREATE mask {mask}: default A:, switched B:, attributes/size/FAT mirrors, B unchanged, header/guards and cache-cleared masked reopen passed")
    }
}

fn test_extended_default_drive_create_masks() {
    run_extended_default_drive_create_mask(0x02, [72,73,68,68,69,78,32,32,68,65,84], 0x5600, 630)
    run_extended_default_drive_create_mask(0x04, [83,89,83,84,69,77,32,32,68,65,84], 0x5700, 660)
}

fn test_default_drive_close() {
    unsafe {
        MULTI_VOLUME = 1
        KEEP_VOLUME = 1
        CURRENT_DRIVE = 0
        var dir_i: u16 = 0
        while dir_i < 1024 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(dir_i as! isize), 0); dir_i = dir_i + 1 }
        const a_root = DRIVE_DIRMEDIA.as_mut_ptr()
        const b_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
        var name_i: u16 = 0
        while name_i < 11 {
            const byte = [84,69,83,84,32,32,32,32,68,65,84][name_i as usize]
            std.ptr.write(a_root.offset(name_i as! isize), byte)
            std.ptr.write(b_root.offset(name_i as! isize), byte)
            name_i = name_i + 1
        }
        std.ptr.write(a_root.offset(11), 0x20); std.ptr.write(a_root.offset(26), 2)
        std.ptr.write(a_root.offset(28), 0x11); std.ptr.write(a_root.offset(29), 0x11)
        std.ptr.write(b_root.offset(11), 0x20); std.ptr.write(b_root.offset(26), 3)
        std.ptr.write(b_root.offset(28), 0x22); std.ptr.write(b_root.offset(29), 0x22)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var i: u16 = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5000 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5000), 0)
        name_i = 0
        while name_i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5001 + name_i) as! isize), [84,69,83,84,32,32,32,32,68,65,84][name_i as usize]); name_i = name_i + 1 }
        const open_regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5000, cx: 0, ax: 0x0F00, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(open_regs) == 0, 577)
        check(MEMORY[0x5000] == 1, 578)
        check(MEMORY[0x5010] == 0x11 && MEMORY[0x5011] == 0x11 && MEMORY[0x5012] == 0 && MEMORY[0x5013] == 0, 579)
        i = 37
        while i < 44 { check(MEMORY[(0x5000 + i) as usize] == 0xA5, 587); i = i + 1 }
        CURRENT_DRIVE = 1
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5010), 0xA5); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5011), 0x5A); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5018), 0)
        check(dispatch21_open(Intpack { ax: 0x1000, ..open_regs }) == 0, 580)
        check(std.ptr.read(a_root.offset(28)) == 0xA5 && std.ptr.read(a_root.offset(29)) == 0x5A, 581)
        check(std.ptr.read(b_root.offset(28)) == 0x22 && std.ptr.read(b_root.offset(29)) == 0x22, 582)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var reopen_a: [u8; 37] = [0; 37]
        var reopen_b: [u8; 37] = [0; 37]
        name_i = 1
        while name_i < 12 { reopen_a[name_i as usize] = MEMORY[(0x5000 + name_i) as usize]; reopen_b[name_i as usize] = MEMORY[(0x5000 + name_i) as usize]; name_i = name_i + 1 }
        reopen_a[0] = 1; reopen_b[0] = 2
        check(kernel_fcb_open(0, reopen_a.as_mut_ptr()) == 0, 583)
        check(kernel_fcb_open(1, reopen_b.as_mut_ptr()) == 0, 584)
        check(reopen_a[16] == 0xA5 && reopen_a[17] == 0x5A && reopen_a[18] == 0 && reopen_a[19] == 0, 585)
        check(reopen_b[16] == 0x22 && reopen_b[17] == 0x22 && reopen_b[18] == 0 && reopen_b[19] == 0, 586)
        i = 0
        while i < 48 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5100 + i) as! isize), 0xA5); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5100), 0xFF)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5101), 0x31); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5102), 0x42); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5103), 0x53)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5104), 0x64); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5105), 0x75); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5106), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5107), 1)
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5108 + i) as! isize), [84,69,83,84,32,32,32,32,68,65,84][i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5100, ax: 0x0F00, ..open_regs }) == 0, 588)
        check(MEMORY[0x5100] == 0xFF && MEMORY[0x5101] == 0x31 && MEMORY[0x5106] == 0, 589)
        check(MEMORY[0x5107] == 1 && MEMORY[0x5117] == 0xA5 && MEMORY[0x5118] == 0x5A, 590)
        check(MEMORY[0x511F] == 0x40, 591)
        i = 44
        while i < 48 { check(MEMORY[(0x5100 + i) as usize] == 0xA5, 592); i = i + 1 }
        CURRENT_DRIVE = 1
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5117), 0xB6); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5118), 0x6B)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x511F), 0)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5100, ax: 0x1000, ..open_regs }) == 0, 593)
        check(std.ptr.read(a_root.offset(28)) == 0xB6 && std.ptr.read(a_root.offset(29)) == 0x6B, 594)
        check(std.ptr.read(b_root.offset(28)) == 0x22 && std.ptr.read(b_root.offset(29)) == 0x22, 595)
        i = 0
        while i < 7 { check(MEMORY[(0x5100 + i) as usize] == [0xFF,0x31,0x42,0x53,0x64,0x75,0][i as usize], 596); i = i + 1 }
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        var extended_reopen_a: [u8; 44] = [0; 44]
        name_i = 0
        while name_i < 44 { extended_reopen_a[name_i as usize] = MEMORY[(0x5100 + name_i) as usize]; name_i = name_i + 1 }
        check(kernel_fcb_open(0, extended_reopen_a.as_mut_ptr().offset(7)) == 0, 597)
        check(extended_reopen_a[23] == 0xB6 && extended_reopen_a[24] == 0x6B, 598)
        println("FCB dispatch OPEN/CLOSE drive binding: normal and extended caller FCB staging preserved headers/guards; default A: resolved to 1; after switching to B:, CLOSE updated only A:; cache-cleared A:/B: reopen retained distinct metadata")
    }
}

@unchecked
fn verify_filesize(width: u16, records: u32, code: u16) {
    unsafe {
        const off: u16 = 0x4000
        const p = PSP.as_mut_ptr()
        var i: u16 = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 37 { std.ptr.write(p.offset((off + i) as! isize), 0xA6); i = i + 1 }
        std.ptr.write(p.offset(off as! isize), 0)
        std.ptr.write(p.offset((off + 1) as! isize), 84); std.ptr.write(p.offset((off + 2) as! isize), 69); std.ptr.write(p.offset((off + 3) as! isize), 83); std.ptr.write(p.offset((off + 4) as! isize), 84)
        std.ptr.write(p.offset((off + 5) as! isize), 32); std.ptr.write(p.offset((off + 6) as! isize), 32); std.ptr.write(p.offset((off + 7) as! isize), 32); std.ptr.write(p.offset((off + 8) as! isize), 32)
        std.ptr.write(p.offset((off + 9) as! isize), 65); std.ptr.write(p.offset((off + 10) as! isize), 83); std.ptr.write(p.offset((off + 11) as! isize), 77)
        std.ptr.write(p.offset((off + 14) as! isize), width as! u8); std.ptr.write(p.offset((off + 15) as! isize), (width >> 8) as! u8)
        std.ptr.write(p.offset((off + 12) as! isize), 0x5A); std.ptr.write(p.offset((off + 13) as! isize), 0xC3); std.ptr.write(p.offset((off + 32) as! isize), 0x7E); std.ptr.write(p.offset((off + 36) as! isize), 0xD4)
        READBACK_OPEN = 1
        const status = dispatch21_23(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 })
        READBACK_OPEN = 0
        check(status == 0, code)
        check(PSP[(off + 33) as! usize] == records as! u8 && PSP[(off + 34) as! usize] == (records >> 8) as! u8 && PSP[(off + 35) as! usize] == (records >> 16) as! u8, code + 1)
        if width < 64 { check(PSP[(off + 36) as! usize] == (records >> 24) as! u8, code + 2) } else { check(PSP[(off + 36) as! usize] == 0xD4, code + 2) }
        check(PSP[(off + 12) as! usize] == 0x5A && PSP[(off + 13) as! usize] == 0xC3 && PSP[(off + 14) as! usize] == width as! u8 && PSP[(off + 15) as! usize] == (width >> 8) as! u8 && PSP[(off + 32) as! usize] == 0x7E, code + 3)
        if width == 1 {
            var guard: u16 = 0
            while guard < 35 { std.ptr.write(p.offset((0x5000 + guard) as! isize), 0xC9); guard = guard + 1 }
            DMA_SEG = 0
            DMA_OFF = 0x5001
            const search_status = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 })
            check(search_status == 0, code + 4)
            check(PSP[0x5000] == 0xC9 && PSP[0x5022] == 0xC9, code + 5)
            check(PSP[0x5001] == 1, code + 6)
            check(PSP[0x5002] == 84 && PSP[0x5003] == 69 && PSP[0x5004] == 83 && PSP[0x5005] == 84 && PSP[0x5006] == 32 && PSP[0x5007] == 32 && PSP[0x5008] == 32 && PSP[0x5009] == 32 && PSP[0x500A] == 65 && PSP[0x500B] == 83 && PSP[0x500C] == 77, code + 7)
            check(PSP[0x501C] == 2 && PSP[0x501D] == 0, code + 8)
            check(PSP[0x501E] == records as! u8 && PSP[0x501F] == (records >> 8) as! u8 && PSP[0x5020] == (records >> 16) as! u8 && PSP[0x5021] == (records >> 24) as! u8, code + 9)
            check(PSP[(off + 16) as! usize] == 1 && PSP[(off + 17) as! usize] == 0 && PSP[(off + 18) as! usize] == 0 && PSP[(off + 19) as! usize] == 0x10, code + 10)
            guard = 0
            while guard < 35 { std.ptr.write(SEARCH_DTA_SNAPSHOT.as_mut_ptr().offset(guard as! isize), PSP[(0x5000 + guard) as! usize]); guard = guard + 1 }
            const next_status = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(next_status == 0xFF, code + 11)
            check(PSP[(off + 16) as! usize] == 0xFF && PSP[(off + 17) as! usize] == 0xFF, code + 12)
            guard = 0
            while guard < 35 { check(PSP[(0x5000 + guard) as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 13); guard = guard + 1 }
            const repeat_status = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(repeat_status == 0xFF, code + 14)
            check(PSP[(off + 16) as! usize] == 0xFF && PSP[(off + 17) as! usize] == 0xFF, code + 15)
            guard = 0
            while guard < 35 { check(PSP[(0x5000 + guard) as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 16); guard = guard + 1 }
            const restart_status = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 })
            check(restart_status == 0, code + 17)
            check(PSP[(off + 16) as! usize] == 1 && PSP[(off + 17) as! usize] == 0, code + 18)
            check(PSP[0x5000] == 0xC9 && PSP[0x5001] == 1 && PSP[0x5021] == (records >> 24) as! u8 && PSP[0x5022] == 0xC9, code + 19)
            println("AH=11h/12h SEARCH FIRST/NEXT after close/cache clear: {records} bytes, exhaustion, FFFFh cursor, repeat, DTA guards and restart passed")
            std.ptr.write(p.offset((off + 1) as! isize), 84); std.ptr.write(p.offset((off + 2) as! isize), 69); std.ptr.write(p.offset((off + 3) as! isize), 83); std.ptr.write(p.offset((off + 4) as! isize), 84)
            guard = 5
            while guard < 9 { std.ptr.write(p.offset((off + guard) as! isize), 63); guard = guard + 1 }
            std.ptr.write(p.offset((off + 9) as! isize), 65); std.ptr.write(p.offset((off + 10) as! isize), 83); std.ptr.write(p.offset((off + 11) as! isize), 77)
            std.ptr.write(p.offset((off + 16) as! isize), 0xFF); std.ptr.write(p.offset((off + 17) as! isize), 0xFF)
            guard = 0
            while guard < 35 { std.ptr.write(p.offset((0x5000 + guard) as! isize), 0xB7); guard = guard + 1 }
            const wild_first = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 })
            check(wild_first == 0 && PSP[off as! usize + 16] == 1 && PSP[off as! usize + 17] == 0, code + 20)
            check(PSP[0x5000] == 0xB7 && PSP[0x5001] == 1 && PSP[0x5002] == 84 && PSP[0x5003] == 69 && PSP[0x5004] == 83 && PSP[0x5005] == 84, code + 21)
            check(PSP[0x501C] == 2 && PSP[0x501D] == 0 && PSP[0x501E] == records as! u8 && PSP[0x501F] == (records >> 8) as! u8 && PSP[0x5020] == (records >> 16) as! u8 && PSP[0x5021] == (records >> 24) as! u8 && PSP[0x5022] == 0xB7, code + 22)
            check(PSP[(off + 18) as! usize] == 0 && PSP[(off + 19) as! usize] == 0x10, code + 23)
            var raw_index: u16 = 0
            while raw_index < 32 { check(PSP[(0x5002 + raw_index) as! usize] == DIRMEDIA[(32 + raw_index) as! usize], code + 33); raw_index = raw_index + 1 }
            check(PSP[off as! usize + 1] == 84 && PSP[off as! usize + 2] == 69 && PSP[off as! usize + 3] == 83 && PSP[off as! usize + 4] == 84 && PSP[off as! usize + 5] == 63 && PSP[off as! usize + 6] == 63 && PSP[off as! usize + 7] == 63 && PSP[off as! usize + 8] == 63 && PSP[off as! usize + 9] == 65 && PSP[off as! usize + 10] == 83 && PSP[off as! usize + 11] == 77, code + 23)
            const wild_next = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(wild_next == 0 && PSP[off as! usize + 16] == 2 && PSP[off as! usize + 17] == 0, code + 24)
            check(PSP[0x5000] == 0xB7 && PSP[0x5001] == 1 && PSP[0x5002] == 84 && PSP[0x5003] == 69 && PSP[0x5004] == 83 && PSP[0x5005] == 84 && PSP[0x5006] == 49 && PSP[0x5007] == 50 && PSP[0x5008] == 51 && PSP[0x5009] == 52 && PSP[0x500A] == 65 && PSP[0x500B] == 83 && PSP[0x500C] == 77, code + 25)
            check(PSP[0x501C] == 42 && PSP[0x501D] == 0 && PSP[0x501E] == 0x21 && PSP[0x501F] == 0x43 && PSP[0x5020] == 0x65 && PSP[0x5021] == 0x87 && PSP[0x5022] == 0xB7, code + 26)
            check(PSP[(off + 18) as! usize] == 0 && PSP[(off + 19) as! usize] == 0x10, code + 27)
            raw_index = 0
            while raw_index < 32 { check(PSP[(0x5002 + raw_index) as! usize] == DIRMEDIA[(64 + raw_index) as! usize], code + 34); raw_index = raw_index + 1 }
            check(PSP[off as! usize + 1] == 84 && PSP[off as! usize + 2] == 69 && PSP[off as! usize + 3] == 83 && PSP[off as! usize + 4] == 84 && PSP[off as! usize + 5] == 63 && PSP[off as! usize + 6] == 63 && PSP[off as! usize + 7] == 63 && PSP[off as! usize + 8] == 63 && PSP[off as! usize + 9] == 65 && PSP[off as! usize + 10] == 83 && PSP[off as! usize + 11] == 77, code + 27)
            guard = 0
            while guard < 35 { std.ptr.write(SEARCH_DTA_SNAPSHOT.as_mut_ptr().offset(guard as! isize), PSP[0x5000 + guard as! usize]); guard = guard + 1 }
            const wild_exhausted = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(wild_exhausted == 0xFF && PSP[off as! usize + 16] == 0xFF && PSP[off as! usize + 17] == 0xFF, code + 28)
            guard = 0
            while guard < 35 { check(PSP[0x5000 + guard as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 29); guard = guard + 1 }
            check(PSP[off as! usize + 1] == 84 && PSP[off as! usize + 2] == 69 && PSP[off as! usize + 3] == 83 && PSP[off as! usize + 4] == 84 && PSP[off as! usize + 5] == 63 && PSP[off as! usize + 6] == 63 && PSP[off as! usize + 7] == 63 && PSP[off as! usize + 8] == 63 && PSP[off as! usize + 9] == 65 && PSP[off as! usize + 10] == 83 && PSP[off as! usize + 11] == 77, code + 30)
            const wild_repeat = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(wild_repeat == 0xFF && PSP[off as! usize + 16] == 0xFF && PSP[off as! usize + 17] == 0xFF, code + 31)
            guard = 0
            while guard < 35 { check(PSP[0x5000 + guard as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 32); guard = guard + 1 }
            // Two caller FCBs own independent saved cursors on this unchanged volume.
            std.ptr.write(p.offset((off + 16) as! isize), 0xFF); std.ptr.write(p.offset((off + 17) as! isize), 0xFF)
            guard = 0
            while guard < 35 { std.ptr.write(p.offset((0x5000 + guard) as! isize), 0xD3); guard = guard + 1 }
            DMA_SEG = 0; DMA_OFF = 0x5001
            const interleave_first = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 })
            check(interleave_first == 0 && PSP[off as! usize + 16] == 1 && PSP[off as! usize + 17] == 0, code + 35)
            check(PSP[0x5000] == 0xD3 && PSP[0x5001] == 1 && PSP[0x5002] == 84 && PSP[0x5003] == 69 && PSP[0x5004] == 83 && PSP[0x5005] == 84 && PSP[0x5022] == 0xD3, code + 36)
            std.ptr.write(p.offset(0x4100 as! isize), 0)
            var fcb_index: u16 = 0
            while fcb_index < 11 { std.ptr.write(p.offset((0x4101 + fcb_index) as! isize), 32); fcb_index = fcb_index + 1 }
            std.ptr.write(p.offset(0x4101 as! isize), 84); std.ptr.write(p.offset(0x4102 as! isize), 69); std.ptr.write(p.offset(0x4103 as! isize), 83); std.ptr.write(p.offset(0x4104 as! isize), 84)
            std.ptr.write(p.offset(0x4105 as! isize), 49); std.ptr.write(p.offset(0x4106 as! isize), 50); std.ptr.write(p.offset(0x4107 as! isize), 51); std.ptr.write(p.offset(0x4108 as! isize), 52)
            std.ptr.write(p.offset(0x4109 as! isize), 65); std.ptr.write(p.offset(0x410A as! isize), 83); std.ptr.write(p.offset(0x410B as! isize), 77)
            std.ptr.write(p.offset(0x4110 as! isize), 0xFF); std.ptr.write(p.offset(0x4111 as! isize), 0xFF)
            guard = 0
            while guard < 35 { std.ptr.write(p.offset((0x5100 + guard) as! isize), 0xC7); guard = guard + 1 }
            var first_state: u16 = 0
            while first_state < 20 { std.ptr.write(p.offset((0x5200 + first_state) as! isize), PSP[(off + first_state) as! usize]); first_state = first_state + 1 }
            guard = 0
            while guard < 35 { std.ptr.write(SEARCH_DTA_SNAPSHOT.as_mut_ptr().offset(guard as! isize), PSP[(0x5001 + guard) as! usize]); guard = guard + 1 }
            DMA_SEG = 0; DMA_OFF = 0x5101; SEARCH1112_DS = 0; SEARCH1112_DX = 0x4100; SEARCH1112_FIRST = 1
            const exact_second = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4100, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 })
            check(exact_second == 0 && PSP[0x4110] == 2 && PSP[0x4111] == 0, code + 35)
            check(PSP[0x5101] == 1 && PSP[0x5102] == 84 && PSP[0x5103] == 69 && PSP[0x5104] == 83 && PSP[0x5105] == 84 && PSP[0x5106] == 49 && PSP[0x5107] == 50 && PSP[0x5108] == 51 && PSP[0x5109] == 52 && PSP[0x510A] == 65 && PSP[0x510B] == 83 && PSP[0x510C] == 77, code + 36)
            check(PSP[0x5100] == 0xC7 && PSP[0x5122] == 0xC7, code + 47)
            check(PSP[0x5200] == 0 && PSP[0x5201] == 84 && PSP[0x5205] == 63 && PSP[0x5208] == 63 && PSP[0x5210] == 1 && PSP[0x5211] == 0, code + 37)
            guard = 0
            while guard < 35 { check(PSP[(0x5001 + guard) as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 38); guard = guard + 1 }
            guard = 0
            while guard < 35 { std.ptr.write(p.offset((0x5300 + guard) as! isize), PSP[(0x5101 + guard) as! usize]); guard = guard + 1 }
            SEARCH1112_FIRST = 0
            const exact_exhausted = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4100, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(exact_exhausted == 0xFF && PSP[0x4110] == 0xFF && PSP[0x4111] == 0xFF, code + 39)
            guard = 0
            while guard < 35 { check(PSP[(0x5101 + guard) as! usize] == PSP[(0x5300 + guard) as! usize], code + 40); guard = guard + 1 }
            guard = 0
            while guard < 35 { check(PSP[(0x5001 + guard) as! usize] == SEARCH_DTA_SNAPSHOT[guard as! usize], code + 42); guard = guard + 1 }
            first_state = 0
            while first_state < 20 { check(PSP[(0x5200 + first_state) as! usize] == PSP[(off + first_state) as! usize], code + 41); first_state = first_state + 1 }
            DMA_OFF = 0x5001; SEARCH1112_DX = off; SEARCH1112_FIRST = 0
            const wildcard_resumed = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(wildcard_resumed == 0 && PSP[off as! usize + 16] == 2 && PSP[off as! usize + 17] == 0, code + 43)
            check(PSP[0x5001] == 1 && PSP[0x5002] == 84 && PSP[0x5003] == 69 && PSP[0x5004] == 83 && PSP[0x5005] == 84 && PSP[0x5006] == 49 && PSP[0x5007] == 50 && PSP[0x5008] == 51 && PSP[0x5009] == 52 && PSP[0x500A] == 65 && PSP[0x500B] == 83 && PSP[0x500C] == 77, code + 44)
            first_state = 0
            while first_state < 16 { check(PSP[(0x5200 + first_state) as! usize] == PSP[(off + first_state) as! usize], code + 45); first_state = first_state + 1 }
            check(PSP[(off + 16) as! usize] == 2 && PSP[(off + 17) as! usize] == 0, code + 46)
            println("AH=11h/12h interleaved caller FCBs: exact second search exhausted without changing wildcard state; first resumed at TEST1234.ASM")
            DRIVE_WRITE0 = 0; DRIVE_WRITE1 = 0; DRIVE_WRITE2 = 0; DRIVE_WRITE3 = 0
            MULTI_VOLUME = 1
            var media_i: u16 = 0
            while media_i < 1536 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(media_i as! isize), 0); media_i = media_i + 1 }
            const a0 = DRIVE_DIRMEDIA.as_mut_ptr()
            const a1 = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
            var name_i: u16 = 0
            while name_i < 11 { std.ptr.write(a0.offset(name_i as! isize), 32); std.ptr.write(a0.offset((32 + name_i) as! isize), 32); std.ptr.write(a1.offset(name_i as! isize), 32); name_i = name_i + 1 }
            std.ptr.write(a0, 77); std.ptr.write(a0.offset(1), 73); std.ptr.write(a0.offset(2), 88); std.ptr.write(a0.offset(8), 68); std.ptr.write(a0.offset(9), 65); std.ptr.write(a0.offset(10), 84); std.ptr.write(a0.offset(11), 0x20); std.ptr.write(a0.offset(26), 3); std.ptr.write(a0.offset(28), 0x11)
            std.ptr.write(a0.offset(32), 77); std.ptr.write(a0.offset(33), 73); std.ptr.write(a0.offset(34), 88); std.ptr.write(a0.offset(35), 84); std.ptr.write(a0.offset(36), 87); std.ptr.write(a0.offset(37), 79); std.ptr.write(a0.offset(38), 68); std.ptr.write(a0.offset(40), 68); std.ptr.write(a0.offset(41), 65); std.ptr.write(a0.offset(42), 84); std.ptr.write(a0.offset(43), 0x20); std.ptr.write(a0.offset(58), 4); std.ptr.write(a0.offset(60), 0x22)
            std.ptr.write(a1, 79); std.ptr.write(a1.offset(1), 84); std.ptr.write(a1.offset(2), 72); std.ptr.write(a1.offset(3), 69); std.ptr.write(a1.offset(4), 82); std.ptr.write(a1.offset(8), 68); std.ptr.write(a1.offset(9), 65); std.ptr.write(a1.offset(10), 84); std.ptr.write(a1.offset(11), 0x20); std.ptr.write(a1.offset(26), 9); std.ptr.write(a1.offset(28), 0x33)
            const a_fcb = PSP.as_mut_ptr().offset(0x4400)
            const b_fcb = PSP.as_mut_ptr().offset(0x4500)
            var fcb_byte: u16 = 0
            while fcb_byte < 20 { std.ptr.write(a_fcb.offset(fcb_byte as! isize), 0); std.ptr.write(b_fcb.offset(fcb_byte as! isize), 0); fcb_byte = fcb_byte + 1 }
            fcb_byte = 1
            while fcb_byte < 12 { std.ptr.write(a_fcb.offset(fcb_byte as! isize), 63); fcb_byte = fcb_byte + 1 }
            std.ptr.write(a_fcb.offset(1), 77); std.ptr.write(a_fcb.offset(2), 73); std.ptr.write(a_fcb.offset(3), 88); std.ptr.write(a_fcb.offset(9), 68); std.ptr.write(a_fcb.offset(10), 65); std.ptr.write(a_fcb.offset(11), 84)
            std.ptr.write(b_fcb, 2); std.ptr.write(b_fcb.offset(1), 79); std.ptr.write(b_fcb.offset(2), 84); std.ptr.write(b_fcb.offset(3), 72); std.ptr.write(b_fcb.offset(4), 69); std.ptr.write(b_fcb.offset(5), 82); std.ptr.write(b_fcb.offset(9), 68); std.ptr.write(b_fcb.offset(10), 65); std.ptr.write(b_fcb.offset(11), 84)
            fcb_byte = 6
            while fcb_byte < 9 { std.ptr.write(b_fcb.offset(fcb_byte as! isize), 32); fcb_byte = fcb_byte + 1 }
            var guard_i: u16 = 0
            while guard_i < 35 { std.ptr.write(PSP.as_mut_ptr().offset((0x6000 + guard_i) as! isize), 0xDA); std.ptr.write(PSP.as_mut_ptr().offset((0x6100 + guard_i) as! isize), 0xDB); guard_i = guard_i + 1 }
            DMA_SEG = 0; DMA_OFF = 0x6001; CURRENT_DRIVE = 0
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4400, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0, code + 48)
            check(PSP[0x6001] == 1 && PSP[0x6002] == 77 && PSP[0x601C] == 3 && PSP[0x601E] == 0x11 && PSP[0x6000] == 0xDA && PSP[0x6022] == 0xDA, code + 49)
            DMA_OFF = 0x6101
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4500, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0, code + 50)
            check(PSP[0x6101] == 2 && PSP[0x6102] == 79 && PSP[0x611C] == 9 && PSP[0x611E] == 0x33 && PSP[0x6100] == 0xDB && PSP[0x6122] == 0xDB, code + 51)
            CURRENT_DRIVE = 1; DMA_OFF = 0x6001
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4400, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 }) == 0, code + 52)
            check(PSP[0x6001] == 1 && PSP[0x6002] == 77 && PSP[0x6005] == 84 && PSP[0x6006] == 87 && PSP[0x601C] == 4 && PSP[0x601E] == 0x22, code + 53)
            check(PSP[0x4400] == 0 && PSP[0x4401] == 77 && PSP[0x4402] == 73 && PSP[0x4403] == 88 && PSP[0x4404] == 63 && PSP[0x4410] == 1 && PSP[0x4411] == 0 && PSP[0x4412] == 0 && PSP[0x4413] == 0x10, code + 54)
            check(DRIVE_WRITE0 == 0 && DRIVE_WRITE1 == 0 && DRIVE_WRITE2 == 0 && DRIVE_WRITE3 == 0, code + 55)
            const invalid_fcb = p.offset(0x4600)
            fcb_byte = 0
            while fcb_byte < 20 { std.ptr.write(invalid_fcb.offset(fcb_byte as! isize), 0); fcb_byte = fcb_byte + 1 }
            std.ptr.write(invalid_fcb.offset(1), 63)
            std.ptr.write(invalid_fcb.offset(16), 1)
            std.ptr.write(invalid_fcb.offset(18), 0xAD); std.ptr.write(invalid_fcb.offset(19), 0xDE)
            guard_i = 0
            while guard_i < 35 { std.ptr.write(p.offset((0x6200 + guard_i) as! isize), 0xDC); guard_i = guard_i + 1 }
            DMA_OFF = 0x6201
            const invalid_dpb_status = dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4600, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 })
            check(invalid_dpb_status == 0xFF && PSP[0x4610] == 0xFF && PSP[0x4611] == 0xFF, code + 56)
            guard_i = 0
            while guard_i < 35 { check(PSP[0x6200 + guard_i as! usize] == 0xDC, code + 57); guard_i = guard_i + 1 }
            println("AH=11h/12h across independent A:/B: roots: default-drive wildcard resumed on saved A: after B: became current; invalid saved DPB rejected without touching DTA; guards and no-write counters passed")
            // Extended FCBs use a 7-byte prefix, then the normal FCB. Keep
            // their 44-byte caller images independent while searching A:/B:.
            media_i = 0
            while media_i < 1024 { std.ptr.write(DRIVE_DIRMEDIA.as_mut_ptr().offset(media_i as! isize), 0); media_i = media_i + 1 }
            const a_root = DRIVE_DIRMEDIA.as_mut_ptr()
            const b_root = DRIVE_DIRMEDIA.as_mut_ptr().offset(512)
            var ext_i: u16 = 0
            while ext_i < 11 {
                std.ptr.write(a_root.offset(ext_i as! isize), [70,73,82,83,84,32,32,32,68,65,84][ext_i as usize])
                std.ptr.write(a_root.offset((32 + ext_i) as! isize), [70,73,82,83,84,32,32,32,68,65,84][ext_i as usize])
                std.ptr.write(b_root.offset(ext_i as! isize), [70,73,82,83,84,32,32,32,68,65,84][ext_i as usize])
                std.ptr.write(b_root.offset((32 + ext_i) as! isize), [70,73,82,83,84,32,32,32,68,65,84][ext_i as usize])
                ext_i = ext_i + 1
            }
            std.ptr.write(a_root.offset(11), 2); std.ptr.write(a_root.offset(26), 3); std.ptr.write(a_root.offset(28), 0x11)
            std.ptr.write(a_root.offset(32 + 11), 0); std.ptr.write(a_root.offset(32 + 26), 4); std.ptr.write(a_root.offset(32 + 28), 0x22)
            std.ptr.write(b_root.offset(11), 4); std.ptr.write(b_root.offset(26), 5); std.ptr.write(b_root.offset(28), 0x33)
            std.ptr.write(b_root.offset(32 + 11), 0); std.ptr.write(b_root.offset(32 + 26), 6); std.ptr.write(b_root.offset(32 + 28), 0x44)
            const ext_a = p.offset(0x4700)
            const ext_b = p.offset(0x4800)
            ext_i = 0
            while ext_i < 44 { std.ptr.write(ext_a.offset(ext_i as! isize), 0xA1); std.ptr.write(ext_b.offset(ext_i as! isize), 0xB2); ext_i = ext_i + 1 }
            std.ptr.write(ext_a, 0xFF); std.ptr.write(ext_b, 0xFF)
            ext_i = 1
            while ext_i < 6 { std.ptr.write(ext_a.offset(ext_i as! isize), 0); std.ptr.write(ext_b.offset(ext_i as! isize), 0); ext_i = ext_i + 1 }
            std.ptr.write(ext_a.offset(6), 2); std.ptr.write(ext_b.offset(6), 4)
            std.ptr.write(ext_a.offset(7), 0); std.ptr.write(ext_b.offset(7), 2)
            ext_i = 0
            while ext_i < 11 {
                const pattern = [70,73,82,83,84,32,32,32,68,65,84][ext_i as usize]
                std.ptr.write(ext_a.offset((8 + ext_i) as! isize), pattern)
                std.ptr.write(ext_b.offset((8 + ext_i) as! isize), pattern)
                ext_i = ext_i + 1
            }
            std.ptr.write(ext_a.offset(23), 0xFF); std.ptr.write(ext_a.offset(24), 0xFF)
            std.ptr.write(ext_b.offset(23), 0xFF); std.ptr.write(ext_b.offset(24), 0xFF)
            var ext_save_a: [u8; 44] = [0; 44]
            var ext_save_b: [u8; 44] = [0; 44]
            ext_i = 0
            while ext_i < 44 { ext_save_a[ext_i as usize] = std.ptr.read(ext_a.offset(ext_i as! isize)); ext_save_b[ext_i as usize] = std.ptr.read(ext_b.offset(ext_i as! isize)); ext_i = ext_i + 1 }
            std.ptr.write(p.offset(0x6300), 0xE3); std.ptr.write(p.offset(0x6329), 0xE3)
            DMA_SEG = 0; DMA_OFF = 0x6301; CURRENT_DRIVE = 0
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4700, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0, code + 58)
            check(PSP[0x6300] == 0xE3 && PSP[0x6329] == 0xE3, code + 59)
            check(PSP[0x6301] == 0xFF && PSP[0x6307] == 2 && PSP[0x6308] == 1, code + 60)
            check(PSP[0x6309] == 70 && PSP[0x6314] == 2 && PSP[0x6323] == 3 && PSP[0x6325] == 0x11, code + 61)
            check(PSP[0x4717] == 0 && PSP[0x4718] == 0 && PSP[0x4719] == 0 && PSP[0x471A] == 0x10, code + 62)
            ext_i = 0
            while ext_i < 44 { if ext_i < 23 || ext_i > 26 { check(std.ptr.read(ext_a.offset(ext_i as! isize)) == ext_save_a[ext_i as usize], code + 63) }; ext_i = ext_i + 1 }
            std.ptr.write(p.offset(0x6400), 0xE4); std.ptr.write(p.offset(0x6429), 0xE4)
            DMA_OFF = 0x6401
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4800, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0, code + 64)
            check(PSP[0x6400] == 0xE4 && PSP[0x6429] == 0xE4, code + 65)
            check(PSP[0x6401] == 0xFF && PSP[0x6407] == 4 && PSP[0x6408] == 2 && PSP[0x6409] == 70 && PSP[0x6414] == 4 && PSP[0x6423] == 5 && PSP[0x6425] == 0x33, code + 66)
            check(PSP[0x4817] == 0 && PSP[0x4818] == 0 && PSP[0x4819] == 0x20 && PSP[0x481A] == 0x10, code + 72)
            ext_i = 0
            while ext_i < 44 { ext_save_b[ext_i as usize] = std.ptr.read(ext_b.offset(ext_i as! isize)); ext_i = ext_i + 1 }
            CURRENT_DRIVE = 1; DMA_OFF = 0x6301
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4700, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 }) == 0, code + 67)
            check(PSP[0x6307] == 2 && PSP[0x6314] == 0 && PSP[0x6323] == 4 && PSP[0x6325] == 0x22, code + 68)
            check(PSP[0x4717] == 1 && PSP[0x4718] == 0 && PSP[0x4719] == 0 && PSP[0x471A] == 0x10, code + 69)
            ext_i = 0
            while ext_i < 44 { if ext_i < 23 || ext_i > 26 { check(std.ptr.read(ext_a.offset(ext_i as! isize)) == ext_save_a[ext_i as usize], code + 69) }; ext_i = ext_i + 1 }
            CURRENT_DRIVE = 0; DMA_OFF = 0x6401
            check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x4800, cx: 0, ax: 0x1200, ip: 0, cs: 0, flags: 0 }) == 0, code + 75)
            check(PSP[0x6401] == 0xFF && PSP[0x6407] == 4 && PSP[0x6408] == 2 && PSP[0x6409] == 70 && PSP[0x6414] == 0 && PSP[0x6423] == 6 && PSP[0x6425] == 0x44, code + 73)
            check(PSP[0x4807] == 2 && PSP[0x4808] == 70 && PSP[0x4817] == 1 && PSP[0x4818] == 0 && PSP[0x4819] == 0x20 && PSP[0x481A] == 0x10, code + 74)
            var b_unchanged: u16 = 0
            while b_unchanged < 44 { if b_unchanged < 23 || b_unchanged > 26 { check(std.ptr.read(ext_b.offset(b_unchanged as! isize)) == ext_save_b[b_unchanged as usize], code + 76) }; b_unchanged = b_unchanged + 1 }
            check(PSP[0x6300] == 0xE3 && PSP[0x6329] == 0xE3 && PSP[0x6400] == 0xE4 && PSP[0x6429] == 0xE4, code + 71)
            println("AH=11h/12h extended 44-byte FCBs: A:/B: interleaved with distinct masks and a changed default drive; saved cursors, 40-byte DTA guards, and caller fields passed")
            MULTI_VOLUME = 0
            CURRENT_DRIVE = 0
            println("AH=11h/12h wildcard: TEST*.ASM matched persisted TEST.ASM and TEST1234.ASM across decoys; metadata, cursor, pattern, guards and exhaustion passed")
        }
    }
}
EOF
perl -e '
    use strict;
    use warnings;
    my $payload = "ABCDEFGHIJKLMNOP" x 40;
    die "fixture payload length is not 640 bytes\n" unless length($payload) == 640;
    my @bytes = unpack("C*", $payload);
    my $hex = "";
    my $address = 0x100;
    while (@bytes) {
        my @data = splice(@bytes, 0, 26);
        my @record = (scalar(@data), ($address >> 8) & 0xff, $address & 0xff, 0, @data);
        my $sum = 0;
        $sum += $_ for @record;
        $hex .= ":" . join("", map { sprintf("%02X", $_) } (@record, (-$sum) & 0xff)) . "\r\n";
        $address += @data;
    }
    $hex .= ":0000000000\r\n" . chr(0x1a);
    die "oracle length is not 1619 bytes\n" unless length($hex) == 1619;
    my @oracle = unpack("C*", $hex);
    print "static mut EXPECTED_HEX: [u8; 1619] = [", join(",", @oracle), "];\n";
' >"$work/hex-oracle.and"
cat "$work/hex-oracle.and" >>"$work/harness.and"

perl -e '
    use strict;
    use warnings;
    my $listing = "";
    my $dec5 = sub { $_[0] < 10000 ? sprintf(" %04d", $_[0]) : sprintf("%05d", $_[0]) };
    my $emit_line = sub {
        my ($address, $number, $source, @bytes) = @_;
        if (!@bytes) {
            $listing .= sprintf("%04X %21s%s %s\r\n", $address, "", $dec5->($number), $source);
            return;
        }
        my $position = 0;
        my $first = 1;
        while ($position < @bytes) {
            my $count = @bytes - $position;
            $count = 7 if $count > 7;
            $listing .= $first ? sprintf("%04X ", $address) : "     ";
            for my $i (0 .. $count - 1) {
                $listing .= sprintf("%02X ", $bytes[$position + $i]);
            }
            if ($first) {
                $listing .= "   " x (7 - $count);
                $listing .= $dec5->($number) . " " . $source;
            }
            $listing .= "\r\n";
            $position += $count;
            $first = 0;
        }
    };
    $emit_line->(0, 1, "ORG 100H");
    my @data = unpack("C*", "ABCDEFGHIJKLMNOP");
    for my $repeat (0 .. 39) {
        $emit_line->(0x100 + 16 * $repeat, $repeat + 2, q{DB "ABCDEFGHIJKLMNOP"}, @data);
    }
    $emit_line->(0x380, 42, "END");
    my $expected = $listing . "\r\n\r\nError Count = 0000\r\n" . chr(0x1A);
    die "PRN oracle length is not 3944 bytes (got " . length($expected) . ")\n"
        unless length($expected) == 3944;
    my @oracle = unpack("C*", $expected);
    print "static mut EXPECTED_PRN: [u8; 3944] = [", join(",", @oracle), "];\n";
' >"$work/prn-oracle.and"
cat "$work/prn-oracle.and" >>"$work/harness.and"

cat >>"$work/harness.and" <<'EOF'
fn test_default_drive_random_read_write() {
    unsafe {
        MULTI_VOLUME = 1; CURRENT_DRIVE = 0; FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; KEEP_VOLUME = 1
        const fats_ptr = DRIVE_FATMEDIA.as_mut_ptr()
        const dirs_ptr = DRIVE_DIRMEDIA.as_mut_ptr()
        const data_ptr = DRIVE_DISK.as_mut_ptr()
        const mem = MEMORY.as_mut_ptr()
        const psp = PSP.as_mut_ptr()
        const name = [83,65,77,69,32,32,32,32,68,65,84]
        var i: u16 = 0
        while i < 4096 { std.ptr.write(fats_ptr.offset(i as! isize), 0); i = i + 1 }
        // Entries 0 and 1 are reserved; blank ones would look free to ALLOCATE.
        i = 0
        while i < 8 { fat_set(fats_ptr.offset((i * 512) as! isize), 0, 0xFF8); fat_set(fats_ptr.offset((i * 512) as! isize), 1, 0xFFF); i = i + 1 }
        i = 0
        while i < 1536 { std.ptr.write(dirs_ptr.offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 {
            std.ptr.write(dirs_ptr.offset(i as! isize), name[i as usize])
            std.ptr.write(dirs_ptr.offset((512 + i) as! isize), name[i as usize])
            i = i + 1
        }
        std.ptr.write(dirs_ptr.offset(11), 0x20); std.ptr.write(dirs_ptr.offset(26), 2); std.ptr.write(dirs_ptr.offset(28), 0); std.ptr.write(dirs_ptr.offset(29), 1)
        std.ptr.write(dirs_ptr.offset(523), 0x20); std.ptr.write(dirs_ptr.offset(538), 2); std.ptr.write(dirs_ptr.offset(540), 0); std.ptr.write(dirs_ptr.offset(541), 1)
        i = 0
        while i < 4 { fat_set(fats_ptr.offset((i * 1024) as! isize), 2, 0xFFF); i = i + 1 }
        i = 0
        while i < 256 {
            std.ptr.write(data_ptr.offset(i as! isize), (0x20 + i) as! u8)
            std.ptr.write(data_ptr.offset((40960 + i) as! isize), (0xA0 + i) as! u8)
            i = i + 1
        }
        var fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { fcb[(i + 1) as usize] = name[i as usize]; i = i + 1 }
        while i < 37 { std.ptr.write(mem.offset((0x5000 + i as! u16) as! isize), fcb[i as usize]); i = i + 1 }
        i = 0
        while i < 18 { std.ptr.write(psp.offset((0x5FFF + i as! u16) as! isize), 0xD6); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5000, cx: 0, ax: 0x0F00, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open_seq(regs) == 0 && std.ptr.read(mem.offset(0x5000)) == 1, 730)
        std.ptr.write(mem.offset(0x500E), 16); std.ptr.write(mem.offset(0x500F), 0)
        std.ptr.write(mem.offset(0x5020), 0)
        std.ptr.write(mem.offset(0x5021), 1); std.ptr.write(mem.offset(0x5022), 0); std.ptr.write(mem.offset(0x5023), 0); std.ptr.write(mem.offset(0x5024), 0)
        CURRENT_DRIVE = 1
        DMA_SEG = 0; DMA_OFF = 0x6000; READ_COUNT = 0
        i = 0
        while i < 16 { std.ptr.write(psp.offset((0x6000 + i as! u16) as! isize), 0xD6); i = i + 1 }
        check(dispatch21_random(Intpack { ax: 0x2100, ..regs }) == 0 && READ_COUNT == 1 && READ_DRIVES[0] == 0 && READ_SECTORS[0] == 20, 731)
        i = 0
        while i < 16 { check(std.ptr.read(psp.offset((0x6000 + i as! u16) as! isize)) == (0x30 + i) as! u8, 732); i = i + 1 }
        check(std.ptr.read(mem.offset(0x5020)) == 1 && std.ptr.read(mem.offset(0x5021)) == 1 && std.ptr.read(mem.offset(0x5022)) == 0 && std.ptr.read(psp.offset(0x5FFF)) == 0xD6 && std.ptr.read(psp.offset(0x6010)) == 0xD6, 733)
        check(dispatch21_random(Intpack { ax: 0x2100, ..regs }) == 0 && READ_DRIVES[(READ_COUNT - 1) as! usize] == 0, 734)
        check(READ_COUNT == 1 && std.ptr.read(mem.offset(0x5021)) == 1, 744)
        std.ptr.write(mem.offset(0x500E), 128); std.ptr.write(mem.offset(0x500F), 0)
        i = 0
        while i < 128 { std.ptr.write(psp.offset((0x6000 + i as! u16) as! isize), (0xE0 + i) as! u8); i = i + 1 }
        check(dispatch21_random(Intpack { ax: 0x2200, ..regs }) == 0, 735)
        check(std.ptr.read(mem.offset(0x5020)) == 1 && std.ptr.read(mem.offset(0x5021)) == 1, 737)
        check(dispatch21_open_seq(Intpack { ax: 0x1000, ..regs }) == 0, 738)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        check(dispatch21_open_seq(Intpack { ax: 0x0F00, ..regs }) == 0, 739)
        std.ptr.write(mem.offset(0x500E), 128); std.ptr.write(mem.offset(0x500F), 0)
        std.ptr.write(mem.offset(0x5021), 1); std.ptr.write(mem.offset(0x5022), 0); std.ptr.write(mem.offset(0x5023), 0); std.ptr.write(mem.offset(0x5024), 0)
        check(dispatch21_random(Intpack { ax: 0x2100, ..regs }) == 0, 740)
        i = 0
        while i < 128 { check(std.ptr.read(psp.offset((0x6000 + i as! u16) as! isize)) == (0xE0 + i) as! u8, 741); i = i + 1 }
        i = 0
        while i < 16 { check(std.ptr.read(data_ptr.offset(i as! isize)) == (0x20 + i) as! u8, 742); i = i + 1 }
        i = 0
        while i < 128 { check(std.ptr.read(data_ptr.offset((128 + i as! u16) as! isize)) == (0xE0 + i) as! u8, 745); i = i + 1 }
        i = 0
        while i < 256 { check(std.ptr.read(data_ptr.offset((40960 + i as! u16) as! isize)) == (0xA0 + i) as! u8, 746); i = i + 1 }
        check(std.ptr.read(dirs_ptr.offset(512)) == name[0] && std.ptr.read(dirs_ptr.offset(540)) == 0 && std.ptr.read(dirs_ptr.offset(541)) == 1, 743)
        println("AH=0Fh default A: OPEN, switch to B:, production AH=21h/22h repeated RR=1 access: A data binding, cursor, DTA guards, persisted overwrite after CLOSE/cache clear, and unchanged B: passed")
        FAT_READ_COUNT = 0; FAT_WRITE_COUNT = 0; READ_COUNT = 0
    }
}
EOF
cat >>"$work/harness.and" <<'EOF'
fn test_default_drive_random_block_cross_volume() {
    unsafe {
        MULTI_VOLUME = 1; CURRENT_DRIVE = 0; FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF; KEEP_VOLUME = 1
        const fats_ptr = DRIVE_FATMEDIA.as_mut_ptr()
        const dirs_ptr = DRIVE_DIRMEDIA.as_mut_ptr()
        const data_ptr = DRIVE_DISK.as_mut_ptr()
        const mem = MEMORY.as_mut_ptr()
        const psp = PSP.as_mut_ptr()
        const name = [83,65,77,69,32,32,32,32,68,65,84]
        var i: u16 = 0
        while i < 4096 { std.ptr.write(fats_ptr.offset(i as! isize), 0); i = i + 1 }
        // Entries 0 and 1 are reserved; blank ones would look free to ALLOCATE.
        i = 0
        while i < 8 { fat_set(fats_ptr.offset((i * 512) as! isize), 0, 0xFF8); fat_set(fats_ptr.offset((i * 512) as! isize), 1, 0xFFF); i = i + 1 }
        i = 0
        while i < 1536 { std.ptr.write(dirs_ptr.offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(dirs_ptr.offset(i as! isize), name[i as usize]); std.ptr.write(dirs_ptr.offset((512 + i) as! isize), name[i as usize]); i = i + 1 }
        std.ptr.write(dirs_ptr.offset(11), 0x20); std.ptr.write(dirs_ptr.offset(26), 2); std.ptr.write(dirs_ptr.offset(28), 0); std.ptr.write(dirs_ptr.offset(29), 3)
        std.ptr.write(dirs_ptr.offset(523), 0x20); std.ptr.write(dirs_ptr.offset(538), 2); std.ptr.write(dirs_ptr.offset(540), 0); std.ptr.write(dirs_ptr.offset(541), 3)
        i = 0
        while i < 4 { const fat = fats_ptr.offset((i * 1024) as! isize); fat_set(fat, 2, 3); fat_set(fat, 3, 0xFFF); i = i + 1 }
        fat_set(fats_ptr.offset(1536), 2, 3); fat_set(fats_ptr.offset(1536), 3, 0xFFF)
        i = 0
        while i < 768 {
            std.ptr.write(data_ptr.offset(i as! isize), (0x21 + (i % 191)) as! u8)
            std.ptr.write(data_ptr.offset((40960 + i as! u16) as! isize), (0x91 + (i % 97)) as! u8)
            i = i + 1
        }
        var fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { fcb[(i + 1) as usize] = name[i as usize]; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(mem.offset((0x5000 + i) as! isize), fcb[i as usize]); i = i + 1 }
        i = 0
        while i < 260 { std.ptr.write(psp.offset((0x7FFF + i) as! isize), 0xD6); i = i + 1 }
        const regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5000, cx: 0, ax: 0x0F00, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open_seq(regs) == 0 && std.ptr.read(mem.offset(0x5000)) == 1, 760)
        CURRENT_DRIVE = 1
        i = 0; while i < 37 { std.ptr.write(psp.offset((0x4000 + i) as! isize), if i == 14 { 128 } else if i == 15 { 0 } else if i == 33 { 3 } else if i == 34 { 0 } else if i == 35 { 0 } else if i == 36 { 0xA5 } else { std.ptr.read(mem.offset((0x5000 + i) as! isize)) }); i = i + 1 }
        i = 0; while i < 256 { std.ptr.write(psp.offset((0x8000 + i) as! isize), 0xC9); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x8000; BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
        const read_status = dispatch21_27(Intpack { ax: 0x2700, cx: 2, dx: 0x4000, ..regs })
        check(read_status == 0 && BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 761)
        i = 0
        while i < 256 { check(std.ptr.read(psp.offset((0x8000 + i) as! isize)) == (0x21 + ((384 + i) % 191)) as! u8, 762); i = i + 1 }
        i = 0; while i < 37 { fcb[i as usize] = std.ptr.read(psp.offset((0x4000 + i) as! isize)); i = i + 1 }
        check(fcb[12] == 0 && fcb[13] == 0 && fcb[32] == 5 && fcb[33] == 5 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0xA5, 763)
        fcb[33] = 3; fcb[34] = 0
        i = 0; while i < 37 { std.ptr.write(psp.offset((0x4000 + i) as! isize), fcb[i as usize]); i = i + 1 }
        i = 0
        std.ptr.write(psp.offset(0x8FFF), 0xD6); std.ptr.write(psp.offset(0x9100), 0xD6)
        while i < 256 { std.ptr.write(psp.offset((0x9000 + i) as! isize), (0xE3 + (i % 113)) as! u8); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x9000; BLOCK28_DS = 0; BLOCK28_DX = 0x4000; BLOCK28_CX = 2
        check(dispatch21_28(Intpack { ax: 0x2800, cx: 2, dx: 0x4000, ..regs }) == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2, 764)
        i = 0; while i < 37 { fcb[i as usize] = std.ptr.read(psp.offset((0x4000 + i) as! isize)); i = i + 1 }
        i = 0; while i < 37 { std.ptr.write(mem.offset((0x5000 + i) as! isize), fcb[i as usize]); i = i + 1 }
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 2, 775)
        check(fcb[12] == 0 && fcb[13] == 0 && fcb[32] == 5, 765)
        check(fcb[33] == 5 && fcb[34] == 0 && fcb[35] == 0 && fcb[36] == 0xA5, 783)
        check(std.ptr.read(psp.offset(0x7FFF)) == 0xD6 && std.ptr.read(psp.offset(0x8100)) == 0xD6, 766)
        check(std.ptr.read(psp.offset(0x8FFF)) == 0xD6 && std.ptr.read(psp.offset(0x9100)) == 0xD6, 784)
        check(dispatch21_open_seq(Intpack { ax: 0x1000, ..regs }) == 0, 785)
        check(std.ptr.read(data_ptr.offset(512)) == 0xF2, 786)
        i = 0; while i < 768 { check(std.ptr.read(data_ptr.offset(i as! isize)) == if i >= 384 && i < 640 { (0xE3 + ((i - 384) % 113)) as! u8 } else { (0x21 + (i % 191)) as! u8 }, 767); i = i + 1 }
        i = 0; while i < 768 { check(std.ptr.read(data_ptr.offset((40960 + i) as! isize)) == (0x91 + (i % 97)) as! u8, 768); i = i + 1 }
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        check(dispatch21_open_seq(Intpack { ax: 0x0F00, ..regs }) == 0, 770)
        i = 0; while i < 37 { std.ptr.write(psp.offset((0x4000 + i) as! isize), std.ptr.read(mem.offset((0x5000 + i) as! isize))); i = i + 1 }
        std.ptr.write(psp.offset(0x4000 + 14), 128); std.ptr.write(psp.offset(0x4000 + 15), 0)
        std.ptr.write(psp.offset(0x4000 + 33), 3); std.ptr.write(psp.offset(0x4000 + 34), 0); std.ptr.write(psp.offset(0x4000 + 35), 0)
        DMA_SEG = 0; DMA_OFF = 0xA000; BLOCK27_DS = 0; BLOCK27_DX = 0x4000; BLOCK27_CX = 2
        const reopened_read_status = dispatch21_27(Intpack { ax: 0x2700, cx: 2, dx: 0x4000, ..regs })
        if reopened_read_status != 0 || BLOCK27_STATUS != 0 || BLOCK27_ACTUAL != 2 {
            println("cache-cleared AH=27 status/AL {BLOCK27_STATUS}/{reopened_read_status}, CX {BLOCK27_ACTUAL}, size {std.ptr.read(psp.offset(0x4000 + 16))}/{std.ptr.read(psp.offset(0x4000 + 17))}, cursor {std.ptr.read(psp.offset(0x4000 + 33))}/{std.ptr.read(psp.offset(0x4000 + 34))}/{std.ptr.read(psp.offset(0x4000 + 35))}")
        }
        check(reopened_read_status == 0 && BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 2, 771)
        check(std.ptr.read(psp.offset(0x4000 + 14)) == 128 && std.ptr.read(psp.offset(0x4000 + 15)) == 0, 787)
        check(std.ptr.read(psp.offset(0x4000 + 33)) == 5 && std.ptr.read(psp.offset(0x4000 + 34)) == 0 && std.ptr.read(psp.offset(0x4000 + 35)) == 0, 788)
        i = 0; while i < 37 { std.ptr.write(mem.offset((0x5000 + i as! u16) as! isize), std.ptr.read(psp.offset((0x4000 + i as! u16) as! isize))); i = i + 1 }
        i = 0; while i < 256 { check(std.ptr.read(psp.offset((0xA000 + i) as! isize)) == (0xE3 + (i % 113)) as! u8, 772); i = i + 1 }
        check(dispatch21_open_seq(Intpack { ax: 0x1000, ..regs }) == 0, 773)
        check(std.ptr.read(data_ptr.offset(512)) == 0xF2 && std.ptr.read(data_ptr.offset(384)) == 0xE3 && std.ptr.read(data_ptr.offset(639)) == (0xE3 + (255 % 113)) as! u8, 774)
        check(std.ptr.read(mem.offset(0x500E)) == 128 && std.ptr.read(mem.offset(0x500F)) == 0, 789)
        check(std.ptr.read(mem.offset(0x5010)) == 0 && std.ptr.read(mem.offset(0x5011)) == 3 && std.ptr.read(mem.offset(0x5019)) == 2, 790)
        i = 0
        while i < 512 {
            const expected = if i < 11 { name[i as usize] } else if i == 11 { 0x20 } else if i == 26 { 2 } else if i == 29 { 3 } else { 0 }
            check(std.ptr.read(dirs_ptr.offset((512 + i) as! isize)) == expected, 791)
            i = i + 1
        }
        i = 0
        while i < 80 {
            check(fat_get(fats_ptr.offset(1024), i) == fat_get(fats_ptr.offset(1536), i), 792)
            if i == 0 { check(fat_get(fats_ptr.offset(1024), i) == 0xFF8, 795) }
            else if i == 1 { check(fat_get(fats_ptr.offset(1024), i) == 0xFFF, 795) }
            else if i == 2 { check(fat_get(fats_ptr.offset(1024), i) == 3, 793) }
            else if i == 3 { check(fat_get(fats_ptr.offset(1024), i) == 0xFFF, 794) }
            else { check(fat_get(fats_ptr.offset(1024), i) == 0, 795) }
            i = i + 1
        }
        run_rename_dispatch_fixture()
        println("AH=0Fh A: OPEN then switch to B:, AH=27h/AH=28h CX=2 RR=3 RECSIZ=128: 384..639 cross-sector read/write, cursor/count, guards, close, cache-cleared reopen, and unchanged B data/metadata passed")
    }
}
EOF
cat >>"$work/harness.and" <<'EOF'
static mut USER_CHAR: u8 = 0
EOF
extract_functions "$kernel_source" fcb_rename mutate_fcb dispatch_fcb_mutation \
    | sed -e 's/std.x86.far_copy_from_seg(/fcb_memory_from_seg(/g' -e 's/fcb_delete(drv,/kernel_fcb_delete(drv,/' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

@unchecked
fn run_rename_dispatch_fixture() {
    unsafe {
        MULTI_VOLUME = 1
        CURRENT_DRIVE = 0
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        const fat_media = DRIVE_FATMEDIA.as_mut_ptr()
        const directories = DRIVE_DIRMEDIA.as_mut_ptr()
        const data_media = DRIVE_DISK.as_mut_ptr()
        const caller_memory = PSP.as_mut_ptr()
        var i: u16 = 0
        while i < 2048 { std.ptr.write(fat_media.offset(i as! isize), 0); i = i + 1 }
        // Entries 0 and 1 are reserved; blank ones would look free to ALLOCATE.
        i = 0
        while i < 4 { fat_set(fat_media.offset((i * 512) as! isize), 0, 0xFF8); fat_set(fat_media.offset((i * 512) as! isize), 1, 0xFFF); i = i + 1 }
        var source_name: [u8; 11] = [83,79,85,82,67,69,32,32,68,65,84]
        var destination_name: [u8; 11] = [82,69,78,65,77,69,68,32,68,65,84]
        var neighbor_name: [u8; 11] = [78,69,73,71,72,66,79,82,68,65,84]
        var source_fcb: [u8; 37] = [0; 37]
        source_fcb[0] = 0
        i = 0
        while i < 11 { source_fcb[(i + 1) as usize] = source_name[i as usize]; source_fcb[(i + 17) as usize] = destination_name[i as usize]; i = i + 1 }
        var drive: u8 = 0
        while drive < 2 {
            var entry: u16 = 0
            while entry < 512 { std.ptr.write(directories.offset((drive as! usize * 512 + entry as! usize) as! isize), 0); entry = entry + 1 }
            drive = drive + 1
        }
        // The same source and destination names exist on B:, but AH=17h's drive-zero FCB is bound to current A:.
        i = 0
        while i < 11 {
            std.ptr.write(directories.offset(i as! isize), source_name[i as usize])
            std.ptr.write(directories.offset((32 + i) as! isize), neighbor_name[i as usize])
            std.ptr.write(directories.offset((512 + i) as! isize), destination_name[i as usize])
            std.ptr.write(directories.offset((512 + 32 + i) as! isize), source_name[i as usize])
            i = i + 1
        }
        std.ptr.write(directories.offset(11), 0)
        std.ptr.write(directories.offset(43), 0)
        std.ptr.write(directories.offset(512 + 11), 0)
        std.ptr.write(directories.offset(512 + 43), 0)
        std.ptr.write(directories.offset(512 + 64), 0)
        var fat_a = fat_media
        var fat_b = fat_media.offset(1024)
        fat_set(fat_a, 2, 0xFFF)
        fat_set(fat_b, 2, 0xFFF)
        fat_set(fat_b, 3, 0xFFF)
        i = 0
        while i < 512 { std.ptr.write(fat_media.offset((512 + i) as! isize), std.ptr.read(fat_media.offset(i as! isize))); std.ptr.write(fat_media.offset((1536 + i) as! isize), std.ptr.read(fat_media.offset((1024 + i) as! isize))); i = i + 1 }
        var fat_snapshot: [u8; 2048] = [0; 2048]
        i = 0
        while i < 2048 { fat_snapshot[i as usize] = std.ptr.read(fat_media.offset(i as! isize)); i = i + 1 }
        var dirs_snapshot: [u8; 1024] = [0; 1024]
        i = 0
        while i < 1024 { dirs_snapshot[i as usize] = std.ptr.read(directories.offset(i as! isize)); i = i + 1 }
        var payload: [u8; 19] = [0; 19]
        i = 0
        while i < 19 { payload[i as usize] = (0x51 + (i % 83)) as! u8; std.ptr.write(data_media.offset(i as! isize), payload[i as usize]); i = i + 1 }
        i = 0
        while i < 19 { std.ptr.write(data_media.offset((40960 + i as! u16) as! isize), (0xA1 + (i % 47)) as! u8); i = i + 1 }
        std.ptr.write(directories.offset(26), 2); std.ptr.write(directories.offset(28), 19)
        std.ptr.write(directories.offset(512 + 26), 3); std.ptr.write(directories.offset(512 + 28), 7)
        i = 0
        while i < 1024 { dirs_snapshot[i as usize] = std.ptr.read(directories.offset(i as! isize)); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(caller_memory.offset((0x5000 + i) as! isize), source_fcb[i as usize]); i = i + 1 }
        const rename_ax = dispatch_fcb_mutation(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5000, cx: 0, ax: 0x1700, ip: 0, cs: 0, flags: 0 })
        println("AH=17h dispatch trace: AX {rename_ax:04X}; FCB drive byte {FCBDATA[0]}, current drive {CURRENT_DRIVE}; source bytes @+1..+11 {FCBDATA[1]},{FCBDATA[2]},{FCBDATA[3]},{FCBDATA[4]},{FCBDATA[5]},{FCBDATA[6]},{FCBDATA[7]},{FCBDATA[8]},{FCBDATA[9]},{FCBDATA[10]},{FCBDATA[11]}; destination bytes @+17..+27 {FCBDATA[17]},{FCBDATA[18]},{FCBDATA[19]},{FCBDATA[20]},{FCBDATA[21]},{FCBDATA[22]},{FCBDATA[23]},{FCBDATA[24]},{FCBDATA[25]},{FCBDATA[26]},{FCBDATA[27]}; B: has same-name source/destination, A: source has no destination collision")
        check(rename_ax == 0x1700, 810)
        check(std.ptr.read(directories) == destination_name[0] && std.ptr.read(directories.offset(32)) == neighbor_name[0], 811)
        check(std.ptr.read(directories.offset(512)) == destination_name[0] && std.ptr.read(directories.offset(512 + 32)) == source_name[0], 812)
        i = 0
        while i < 32 { check(std.ptr.read(directories.offset((32 + i) as! isize)) == dirs_snapshot[(32 + i) as usize], 813); check(std.ptr.read(directories.offset((512 + i) as! isize)) == dirs_snapshot[(512 + i) as usize], 814); check(std.ptr.read(directories.offset((512 + 32 + i) as! isize)) == dirs_snapshot[(512 + 32 + i) as usize], 815); i = i + 1 }
        i = 0
        while i < 2048 { check(std.ptr.read(fat_media.offset(i as! isize)) == fat_snapshot[i as usize], 816); i = i + 1 }
        i = 11
        while i < 32 { check(std.ptr.read(directories.offset(i as! isize)) == dirs_snapshot[i as usize], 817); i = i + 1 }
        var source_found = false
        var slot: u16 = 0
        while slot < 16 {
            var same_source = true
            i = 0
            while i < 11 { if std.ptr.read(directories.offset((slot * 32 + i) as! isize)) != source_name[i as usize] { same_source = false }; i = i + 1 }
            if same_source { source_found = true }
            slot = slot + 1
        }
        check(!source_found, 818)
        i = 0
        while i < 19 { check(std.ptr.read(data_media.offset(i as! isize)) == payload[i as usize], 819); check(std.ptr.read(data_media.offset((40960 + i as! u16) as! isize)) == (0xA1 + (i % 47)) as! u8, 820); i = i + 1 }
        READBACK_OPEN = 1
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var reopened: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { reopened[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        check(kernel_fcb_open(0, reopened.as_mut_ptr()) == 0, 821)
        check(reopened[25] == 2 && reopened[16] == 19 && reopened[17] == 0, 822)
        check(fcb_read_seq_far(0, reopened.as_mut_ptr(), 0, 0) == 3, 823)
        i = 0
        while i < 19 { check(DTA[i as usize] == payload[i as usize], 824); i = i + 1 }
        std.ptr.write(DTA.as_mut_ptr(), 0xCC)
        check(fcb_read_seq_far(0, reopened.as_mut_ptr(), 0, 0) == 1, 825)
        check(std.ptr.read(DTA.as_mut_ptr()) == 0xCC, 826)
        READBACK_OPEN = 0
        var delete_fat_before: [u8; 2048] = [0; 2048]
        var delete_dirs_before: [u8; 1024] = [0; 1024]
        i = 0
        while i < 2048 { delete_fat_before[i as usize] = std.ptr.read(fat_media.offset(i as! isize)); i = i + 1 }
        i = 0
        while i < 1024 { delete_dirs_before[i as usize] = std.ptr.read(directories.offset(i as! isize)); i = i + 1 }
        var delete_fcb: [u8; 37] = [0; 37]
        delete_fcb[0] = 0
        i = 0
        while i < 11 { delete_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        delete_fcb[12] = 0xA7
        delete_fcb[13] = 0x5C
        delete_fcb[14] = 0x31
        delete_fcb[15] = 0xD2
        delete_fcb[18] = 0x93
        delete_fcb[19] = 0xE1
        i = 20
        while i < 37 { delete_fcb[i as usize] = (0x40 + i) as! u8; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(caller_memory.offset((0x5100 + i as u16) as! isize), delete_fcb[i as usize]); i = i + 1 }
        std.ptr.write(caller_memory.offset(0x50FF), 0xB6)
        std.ptr.write(caller_memory.offset(0x5125), 0x6B)
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        const delete_ax = dispatch_fcb_mutation(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5100, cx: 0, ax: 0x1300, ip: 0, cs: 0, flags: 0 })
        println("AH=13h dispatch trace: AX {delete_ax:04X}; A: entry marker {DIRMEDIA[0]:02X}; A: FAT copies {fat_get(fat_media, 2):03X}/{fat_get(fat_media.offset(512), 2):03X}; B: entry {DRIVE_DIRMEDIA[512]:02X}; caller FCB name {FCBDATA[1]} {FCBDATA[2]} {FCBDATA[3]} {FCBDATA[4]} {FCBDATA[5]} {FCBDATA[6]} {FCBDATA[7]} {FCBDATA[8]} {FCBDATA[9]} {FCBDATA[10]} {FCBDATA[11]}")
        check(delete_ax == 0x1300, 827)
        check(std.ptr.read(directories) == 0xE5, 828)
        i = 0
        while i < 32 { if i != 0 { check(std.ptr.read(directories.offset(i as! isize)) == delete_dirs_before[i as usize], 829) }; i = i + 1 }
        i = 32
        while i < 512 { check(std.ptr.read(directories.offset(i as! isize)) == delete_dirs_before[i as usize], 830); i = i + 1 }
        i = 512
        while i < 1024 { check(std.ptr.read(directories.offset(i as! isize)) == delete_dirs_before[i as usize], 831); i = i + 1 }
        i = 0
        while i < 37 {
            if i < 16 || i > 17 { check(std.ptr.read(caller_memory.offset((0x5100 + i as u16) as! isize)) == delete_fcb[i as usize], 832) }
            i = i + 1
        }
        check(std.ptr.read(caller_memory.offset(0x50FF)) == 0xB6 && std.ptr.read(caller_memory.offset(0x5125)) == 0x6B, 833)
        check(fat_get(fat_media, 2) == 0 && fat_get(fat_media.offset(512), 2) == 0, 834)
        i = 0
        while i < 512 {
            if i != 3 && i != 4 {
                check(std.ptr.read(fat_media.offset(i as! isize)) == delete_fat_before[i as usize], 835)
                check(std.ptr.read(fat_media.offset((512 + i) as! isize)) == delete_fat_before[(512 + i) as usize], 835)
            }
            check(std.ptr.read(fat_media.offset((1024 + i) as! isize)) == delete_fat_before[(1024 + i) as usize], 835)
            check(std.ptr.read(fat_media.offset((1536 + i) as! isize)) == delete_fat_before[(1536 + i) as usize], 835)
            i = i + 1
        }
        check(fat_get(fat_media, 3) == fat_get(fat_media.offset(512), 3) && fat_get(fat_media, 3) == fat_get(delete_fat_before.as_mut_ptr(), 3), 836)
        check(fat_get(fat_media.offset(1024), 3) == 0xFFF && fat_get(fat_media.offset(1536), 3) == 0xFFF, 836)
        i = 0
        while i < 19 { check(std.ptr.read(data_media.offset(i as! isize)) == payload[i as usize], 837); check(std.ptr.read(data_media.offset((40960 + i as! u16) as! isize)) == (0xA1 + (i % 47)) as! u8, 838); i = i + 1 }
        READBACK_OPEN = 1
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var deleted_open: [u8; 37] = [0; 37]
        var b_open: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { deleted_open[(i + 1) as usize] = destination_name[i as usize]; b_open[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        check(kernel_fcb_open(0, deleted_open.as_mut_ptr()) == 0xFF, 839)
        check(kernel_fcb_open(1, b_open.as_mut_ptr()) == 0, 840)
        check(b_open[25] == 3 && b_open[16] == 7 && b_open[17] == 0, 841)
        var after_fat: [u8; 2048] = [0; 2048]
        var after_dirs: [u8; 1024] = [0; 1024]
        i = 0
        while i < 2048 { after_fat[i as usize] = std.ptr.read(fat_media.offset(i as! isize)); i = i + 1 }
        i = 0
        while i < 1024 { after_dirs[i as usize] = std.ptr.read(directories.offset(i as! isize)); i = i + 1 }
        const repeat_ax = dispatch_fcb_mutation(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5100, cx: 0, ax: 0x1300, ip: 0, cs: 0, flags: 0 })
        check(repeat_ax == 0x13FF, 842)
        i = 0
        while i < 2048 { check(std.ptr.read(fat_media.offset(i as! isize)) == after_fat[i as usize], 843); i = i + 1 }
        i = 0
        while i < 1024 { check(std.ptr.read(directories.offset(i as! isize)) == after_dirs[i as usize], 844); i = i + 1 }
        i = 0
        while i < 19 { check(std.ptr.read(data_media.offset(i as! isize)) == payload[i as usize], 845); check(std.ptr.read(data_media.offset((40960 + i as! u16) as! isize)) == (0xA1 + (i % 47)) as! u8, 846); i = i + 1 }
        var absent_probe: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { absent_probe[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        absent_probe[14] = 1
        absent_probe[33] = 0x34
        absent_probe[34] = 0x12
        i = 0
        while i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x5400 + i as u16) as! isize), absent_probe[i as usize]); i = i + 1 }
        i = 0
        while i < 35 { std.ptr.write(PSP.as_mut_ptr().offset((0x5500 + i as u16) as! isize), (0xD0 + (i % 31)) as! u8); i = i + 1 }
        DMA_SEG = 0
        DMA_OFF = 0x5501
        const absent_search_writes = WRITE_COUNT
        check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5400, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0xFF, 883)
        check(PSP[0x5410] == 0xFF && PSP[0x5411] == 0xFF && WRITE_COUNT == absent_search_writes, 884)
        i = 0
        while i < 35 { check(PSP[(0x5500 + i) as usize] == (0xD0 + (i % 31)) as! u8, 885); i = i + 1 }
        const absent_size_writes = WRITE_COUNT
        check(dispatch21_23(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5400, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }) == 0xFF, 886)
        check(PSP[0x5410] == 0xFF && PSP[0x5411] == 0xFF && PSP[0x5421] == 0x34 && PSP[0x5422] == 0x12 && PSP[0x5423] == 0 && PSP[0x5424] == 0 && PSP[0x540E] == 1 && WRITE_COUNT == absent_size_writes, 887)
        i = 0
        while i < 35 { check(PSP[(0x5500 + i) as usize] == (0xD0 + (i % 31)) as! u8, 900); i = i + 1 }
        println("AH=11h SEARCH FIRST and AH=23h FILESIZE after repeated AH=13h delete: absent RENAMED.DAT returns FFh, preserves DTA and all RR bytes, and performs no media writes")

        var reused_fcb: [u8; 37] = [0; 37]
        reused_fcb[0] = 1
        i = 0
        while i < 11 { reused_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5200 + i as u16) as! isize), 0xA5); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5200 + i as u16) as! isize), reused_fcb[i as usize]); i = i + 1 }
        const create_regs = Intpack { gs: 0, fs: 0, es: 0x1234, ds: 0, di: 0x6000, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5200, cx: 0, ax: 0x1600, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(create_regs) == 0 && MEMORY[0x5200] == 1, 847)
        i = 0
        while i < 11 { check(std.ptr.read(directories.offset(i as! isize)) == destination_name[i as usize], 848); i = i + 1 }
        check(std.ptr.read(directories.offset(26)) == 0 && std.ptr.read(directories.offset(27)) == 0, 849)
        check(MEMORY[0x5220] == 0 && MEMORY[0x5221] == 0 && MEMORY[0x5222] == 0, 850)
        i = 37
        while i < 44 { check(MEMORY[(0x5200 + i) as usize] == 0xA5, 850); i = i + 1 }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x6000 + i as u16) as! isize), (0x35 + ((i * 37 + 11) % 191)) as! u8); i = i + 1 }
        check(dispatch21_open(Intpack { ax: 0x1500, ..create_regs }) == 0, 851)
        check(MEMORY[0x5220] == 1 && MEMORY[0x5221] == 0 && MEMORY[0x5222] == 0, 852)
        check(MEMORY[0x5210] == 128 && MEMORY[0x5211] == 0, 853)
        check(dispatch21_open(Intpack { ax: 0x1000, ..create_regs }) == 0, 859)
        check(MEMORY[0x5220] == 1, 859)
        check(std.ptr.read(directories.offset(28)) == 128 && std.ptr.read(directories.offset(29)) == 0, 860)
        check(std.ptr.read(directories.offset(26)) == 2 && std.ptr.read(directories.offset(27)) == 0, 861)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 854)
        i = 0
        while i < 32 { check(std.ptr.read(directories.offset((32 + i) as! isize)) == after_dirs[(32 + i) as usize], 857); i = i + 1 }
        check(fat_get(fat_media, 3) == fat_get(after_fat.as_mut_ptr(), 3) && fat_get(fat_media.offset(512), 3) == fat_get(after_fat.as_mut_ptr().offset(512), 3), 855)
        check(fat_get(fat_media.offset(1024), 2) == 0xFFF && fat_get(fat_media.offset(1536), 2) == 0xFFF, 856)
        check(std.ptr.read(directories.offset(512)) == destination_name[0] && std.ptr.read(directories.offset(512 + 8)) == destination_name[8] && std.ptr.read(directories.offset(512 + 26)) == 3 && std.ptr.read(directories.offset(512 + 28)) == 7, 857)
        i = 0
        while i < 128 { check(std.ptr.read(data_media.offset(((cluster_sector(get_dpb(0), 2) - 20) * 512 + i) as! isize)) == (0x35 + ((i * 37 + 11) % 191)) as! u8, 858); i = i + 1 }
        check(std.ptr.read(directories.offset(28)) == 128 && std.ptr.read(directories.offset(29)) == 0, 860)
        check(std.ptr.read(directories.offset(26)) == 2 && std.ptr.read(directories.offset(27)) == 0, 861)
        READBACK_OPEN = 1
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var created_reopen: [u8; 37] = [0; 37]
        created_reopen[0] = 1
        i = 0
        while i < 11 { created_reopen[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        check(kernel_fcb_open(0, created_reopen.as_mut_ptr()) == 0, 862)
        check(created_reopen[25] == 2 && created_reopen[16] == 128 && created_reopen[17] == 0, 863)
        check(fcb_read_seq_far(0, created_reopen.as_mut_ptr(), 0, 0) == 0, 864)
        i = 0
        while i < 128 { check(DTA[i as usize] == (0x35 + ((i * 37 + 11) % 191)) as! u8, 865); i = i + 1 }
        std.ptr.write(DTA.as_mut_ptr(), 0xCC)
        check(fcb_read_seq_far(0, created_reopen.as_mut_ptr(), 0, 0) == 1 && DTA[0] == 0xCC, 866)
        check(std.ptr.read(directories.offset(512)) == destination_name[0] && std.ptr.read(directories.offset(512 + 26)) == 3 && std.ptr.read(directories.offset(512 + 28)) == 7, 867)

        var replace_fcb: [u8; 37] = [0; 37]
        replace_fcb[0] = 1
        i = 0
        while i < 11 { replace_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5300 + i as u16) as! isize), 0xA5); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5300 + i as u16) as! isize), replace_fcb[i as usize]); i = i + 1 }
        const replace_regs = Intpack { gs: 0, fs: 0, es: 0x1234, ds: 0, di: 0x6100, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5300, cx: 0, ax: 0x1600, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(replace_regs) == 0 && MEMORY[0x5300] == 1, 868)
        check(dispatch21_open(Intpack { ax: 0x1000, ..replace_regs }) == 0, 870)
        i = 0
        while i < 128 { check(std.ptr.read(data_media.offset(((cluster_sector(get_dpb(0), 2) - 20) * 512 + i) as! isize)) == (0x35 + ((i * 37 + 11) % 191)) as! u8, 882); i = i + 1 }
        check(std.ptr.read(directories.offset(28)) == 0 && std.ptr.read(directories.offset(29)) == 0 && std.ptr.read(directories.offset(26)) == 0 && std.ptr.read(directories.offset(27)) == 0, 869)
        i = 0
        while i < 11 { check(std.ptr.read(directories.offset(i as! isize)) == destination_name[i as usize], 871); i = i + 1 }
        check(std.ptr.read(directories.offset(26)) == 0 && std.ptr.read(directories.offset(27)) == 0 && std.ptr.read(directories.offset(28)) == 0 && std.ptr.read(directories.offset(29)) == 0, 872)
        check(fat_get(fat_media, 2) == 0 && fat_get(fat_media.offset(512), 2) == 0, 873)
        i = 0
        while i < 2048 { check(std.ptr.read(fat_media.offset(i as! isize)) == after_fat[i as usize], 874); i = i + 1 }
        i = 32
        while i < 512 { check(std.ptr.read(directories.offset(i as! isize)) == after_dirs[i as usize], 875); i = i + 1 }
        i = 512
        while i < 1024 { check(std.ptr.read(directories.offset(i as! isize)) == after_dirs[i as usize], 876); i = i + 1 }
        check(std.ptr.read(directories.offset(512)) == destination_name[0] && std.ptr.read(directories.offset(512 + 26)) == 3 && std.ptr.read(directories.offset(512 + 28)) == 7, 877)
        var live_probe: [u8; 37] = [0; 37]
        i = 0
        while i < 11 { live_probe[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        live_probe[14] = 1
        live_probe[33] = 0xA1
        live_probe[34] = 0xB2
        live_probe[35] = 0xC3
        live_probe[36] = 0xD4
        i = 0
        while i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x5600 + i as u16) as! isize), live_probe[i as usize]); i = i + 1 }
        i = 0
        while i < 35 { std.ptr.write(PSP.as_mut_ptr().offset((0x5700 + i as u16) as! isize), (0x80 + (i % 47)) as! u8); i = i + 1 }
        DMA_SEG = 0
        DMA_OFF = 0x5701
        const live_search_writes = WRITE_COUNT
        check(dispatch21_search(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5600, cx: 0, ax: 0x1100, ip: 0, cs: 0, flags: 0 }) == 0, 888)
        check(PSP[0x5701] == 1 && PSP[0x571B] == 0 && PSP[0x571C] == 0 && PSP[0x571D] == 0 && PSP[0x571E] == 0, 889)
        check(PSP[0x571A] == 0 && PSP[0x5719] == 0 && PSP[0x560E] == 1 && PSP[0x5610] == 0 && PSP[0x5611] == 0, 890)
        check(PSP[0x571E] == 0 && PSP[0x571F] == 0 && PSP[0x5720] == 0 && PSP[0x5721] == 0, 891)
        check(WRITE_COUNT == live_search_writes && PSP[0x5700] == 0x80 && PSP[0x5722] == (0x80 + (34 % 47)) as! u8, 899)
        i = 0
        while i < 35 { std.ptr.write(SEARCH_DTA_SNAPSHOT.as_mut_ptr().offset(i as! isize), PSP[(0x5700 + i) as usize]); i = i + 1 }
        const live_size1_writes = WRITE_COUNT
        check(dispatch21_23(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5600, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }) == 0, 892)
        check(PSP[0x5621] == 0 && PSP[0x5622] == 0 && PSP[0x5623] == 0 && PSP[0x5624] == 0, 893)
        check(PSP[0x560E] == 1 && PSP[0x560F] == 0 && PSP[0x5610] == 0 && PSP[0x5611] == 0 && PSP[0x5624] == 0 && WRITE_COUNT == live_size1_writes, 894)
        std.ptr.write(PSP.as_mut_ptr().offset(0x560E), 128)
        std.ptr.write(PSP.as_mut_ptr().offset(0x560F), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0x5621), 0x11)
        std.ptr.write(PSP.as_mut_ptr().offset(0x5622), 0x22)
        std.ptr.write(PSP.as_mut_ptr().offset(0x5623), 0x33)
        std.ptr.write(PSP.as_mut_ptr().offset(0x5624), 0x44)
        const live_size128_writes = WRITE_COUNT
        check(dispatch21_23(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5600, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }) == 0, 895)
        check(PSP[0x5621] == 0 && PSP[0x5622] == 0 && PSP[0x5623] == 0 && PSP[0x5624] == 0x44, 896)
        check(PSP[0x560E] == 128 && PSP[0x560F] == 0 && PSP[0x5610] == 0 && PSP[0x5611] == 0 && WRITE_COUNT == live_size128_writes, 897)
        i = 0
        while i < 35 { check(PSP[(0x5700 + i) as usize] == SEARCH_DTA_SNAPSHOT[i as usize], 898); i = i + 1 }
        println("AH=11h SEARCH FIRST after no-write replacement: live empty RENAMED.DAT returns raw size/cluster zero; AH=23h FILESIZE succeeds with RR zero at sizes 1 and 128, preserving record size, caller sentinels and DTA without media writes")
        READBACK_OPEN = 1
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var empty_reopen: [u8; 37] = [0; 37]
        empty_reopen[0] = 1
        i = 0
        while i < 11 { empty_reopen[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        check(kernel_fcb_open(0, empty_reopen.as_mut_ptr()) == 0, 878)
        check(empty_reopen[25] == 0 && empty_reopen[16] == 0 && empty_reopen[17] == 0, 879)
        i = 0
        while i < 128 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), (0x61 + ((i * 29 + 7) % 83)) as! u8); i = i + 1 }
        check(fcb_read_seq_far(0, empty_reopen.as_mut_ptr(), 0, 0) == 1, 880)
        i = 0
        while i < 128 { check(DTA[i as usize] == (0x61 + ((i * 29 + 7) % 83)) as! u8, 881); i = i + 1 }
        const empty_eof_writes = WRITE_COUNT
        const empty_eof_reads = READ_COUNT
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5800 + i as u16) as! isize), empty_reopen[i as usize]); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x580E), 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x580F), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0x61FF), 0xB7)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6300), 0x7B)
        i = 0
        while i < 256 { std.ptr.write(PSP.as_mut_ptr().offset((0x6200 + i as u16) as! isize), (0x29 + ((i * 17 + 5) % 193)) as! u8); i = i + 1 }
        var eof_rr: u16 = 0
        while eof_rr < 2 {
            const requested_rr = if eof_rr == 0 { 0 as! u32 } else { 130 as! u32 }
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x5821), requested_rr as! u8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x5822), (requested_rr >> 8) as! u8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x5823), (requested_rr >> 16) as! u8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x5824), 0xD4)
            DMA_SEG = 0
            DMA_OFF = 0x6200
            const random_eof = dispatch21_random(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0x6200, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5800, cx: 0, ax: 0x2100, ip: 0, cs: 0, flags: 0 })
            check(random_eof == 1, 901)
            check(MEMORY[0x5821] == requested_rr as! u8 && MEMORY[0x5822] == (requested_rr >> 8) as! u8 && MEMORY[0x5823] == (requested_rr >> 16) as! u8 && MEMORY[0x5824] == 0xD4, 902)
            check(MEMORY[0x580C] == (requested_rr / 128) as! u8 && MEMORY[0x580D] == ((requested_rr / 128) >> 8) as! u8 && MEMORY[0x5820] == (requested_rr % 128) as! u8, 903)
            BLOCK27_DS = 0
            BLOCK27_DX = 0x5800
            BLOCK27_CX = 2
            DMA_SEG = 0
            DMA_OFF = 0x6200
            const block_eof = dispatch21_27(Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0x6200, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5800, cx: 2, ax: 0x2700, ip: 0, cs: 0, flags: 0 })
            check(block_eof == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 904)
            check(MEMORY[0x5821] == requested_rr as! u8 && MEMORY[0x5822] == (requested_rr >> 8) as! u8 && MEMORY[0x5823] == (requested_rr >> 16) as! u8 && MEMORY[0x5824] == 0xD4, 905)
            check(MEMORY[0x580C] == (requested_rr / 128) as! u8 && MEMORY[0x580D] == ((requested_rr / 128) >> 8) as! u8 && MEMORY[0x5820] == (requested_rr % 128) as! u8, 906)
            i = 0
            while i < 256 { check(PSP[(0x6200 + i) as usize] == (0x29 + ((i * 17 + 5) % 193)) as! u8, 907); i = i + 1 }
            check(PSP[0x61FF] == 0xB7 && PSP[0x6300] == 0x7B, 908)
            check(WRITE_COUNT == empty_eof_writes && READ_COUNT == empty_eof_reads, 909)
            eof_rr = eof_rr + 1
        }
        println("Cache-cleared empty RENAMED.DAT: production AH=21h and AH=27h reads at RR=0 and RR=130 return EOF, preserve RR/NR/extent and DTA guards, report block CX=0, perform no media I/O, and return no released-cluster payload")

        var record_fcb: [u8; 37] = [0; 37]
        record_fcb[0] = 1
        i = 0
        while i < 11 { record_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 44 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), 0xA5); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), record_fcb[i as usize]); i = i + 1 }
        const record_regs = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: 0x5900, cx: 0, ax: 0x0F00, ip: 0, cs: 0, flags: 0 }
        check(dispatch21_open(record_regs) == 0, 910)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0, 911)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 0, 912)
        i = 0
        while i < 3 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x590E + i as u16) as! isize), if i == 0 { 3 } else { 0 }); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0x63FF), 0xB8)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6400), 0xD1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6401), 0xE2)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6402), 0xF3)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6403), 0x8B)
        DMA_SEG = 0
        DMA_OFF = 0x6400
        check(dispatch21_open(Intpack { ax: 0x1500, di: 0x6400, ..record_regs }) == 0, 913)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1, 914)
        check(MEMORY[0x590E] == 3 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 3 && MEMORY[0x5911] == 0, 915)
        check(PSP[0x63FF] == 0xB8 && PSP[0x6403] == 0x8B, 916)
        check(dispatch21_open(Intpack { ax: 0x1000, ..record_regs }) == 0, 917)
        check(std.ptr.read(directories.offset(26)) == 2 && std.ptr.read(directories.offset(27)) == 0, 918)
        check(std.ptr.read(directories.offset(28)) == 3 && std.ptr.read(directories.offset(29)) == 0, 919)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 920)
        check(fat_get(fat_media, 3) == fat_get(after_fat.as_mut_ptr(), 3) && fat_get(fat_media.offset(512), 3) == fat_get(after_fat.as_mut_ptr().offset(512), 3), 921)
        check(fat_get(fat_media, 4) == fat_get(after_fat.as_mut_ptr(), 4) && fat_get(fat_media.offset(512), 4) == fat_get(after_fat.as_mut_ptr().offset(512), 4), 922)
        i = 32
        while i < 512 { check(std.ptr.read(directories.offset(i as! isize)) == after_dirs[i as usize], 923); i = i + 1 }
        i = 512
        while i < 1024 { check(std.ptr.read(directories.offset(i as! isize)) == after_dirs[i as usize], 924); i = i + 1 }
        READBACK_OPEN = 1
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var record_reopen: [u8; 37] = [0; 37]
        record_reopen[0] = 1
        i = 0
        while i < 11 { record_reopen[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), record_reopen[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ax: 0x0F00, ..record_regs }) == 0, 925)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 3 && MEMORY[0x5911] == 0, 926)
        check(MEMORY[0x5920] == 0 && MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0, 927)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x6400 + i as u16) as! isize), 0xA6); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x63FF), 0xB9)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6480), 0x8C)
        DMA_SEG = 0
        DMA_OFF = 0x6400
        const short_read = dispatch21_open_seq(Intpack { es: 0, di: 0x6400, dx: 0x5900, ax: 0x1400, ..record_regs })
        check(short_read == 3, 928)
        check(PSP[0x63FF] == 0xB9 && PSP[0x6400] == 0xD1 && PSP[0x6401] == 0xE2 && PSP[0x6402] == 0xF3 && PSP[0x6480] == 0x8C, 929)
        i = 3
        while i < 128 { check(PSP[(0x6400 + i) as usize] == 0, 930); i = i + 1 }
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1 && MEMORY[0x590E] == 128, 931)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x6400 + i as u16) as! isize), 0x5A); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x63FF), 0xB8)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6480), 0x8B)
        const eof_dta: [u8; 128] = [0x5A; 128]
        const eof_nr = MEMORY[0x5920]
        const eof_extent = MEMORY[0x590C]
        const eof_extent_hi = MEMORY[0x590D]
        const next_short_read = dispatch21_open_seq(Intpack { es: 0, di: 0x6400, dx: 0x5900, ax: 0x1400, ..record_regs })
        check(next_short_read == 1, 932)
        i = 0
        while i < 128 { check(PSP[(0x6400 + i) as usize] == eof_dta[i as usize], 933); i = i + 1 }
        check(PSP[0x63FF] == 0xB8 && PSP[0x6480] == 0x8B, 934)
        check(MEMORY[0x590C] == eof_extent && MEMORY[0x590D] == eof_extent_hi && MEMORY[0x5920] == eof_nr, 935)
        println("AH=15h writes one 3-byte record to empty RENAMED.DAT and AH=10h closes: size 3 and FAT/neighbor state persisted; cache-cleared AH=0Fh resets RECSIZ=128; extracted AH=14h returns D1 E2 F3 plus 125 zero padding with status 3 and guards intact, then EOF without DTA or cursor changes")

        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        var random_fcb: [u8; 37] = [0; 37]
        random_fcb[0] = 1
        i = 0
        while i < 11 { random_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), random_fcb[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ax: 0x0F00, ..record_regs }) == 0, 936)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0 && MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 0, 937)
        var random_byte: u16 = 0
        while random_byte < 256 { std.ptr.write(PSP.as_mut_ptr().offset((0x6500 + random_byte) as! isize), 0xA6); random_byte = random_byte + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x64FF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6600), 0x1B)
        const random_writes = WRITE_COUNT
        DMA_SEG = 0
        DMA_OFF = 0x6500
        const random_first = dispatch21_random(Intpack { ds: 0, dx: 0x5900, di: 0x6500, ax: 0x2100, ..record_regs })
        check(random_first == 3, 938)
        check(MEMORY[0x5921] == 0 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 939)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 0, 940)
        check(PSP[0x64FF] == 0xB1 && PSP[0x6500] == 0xD1 && PSP[0x6501] == 0xE2 && PSP[0x6502] == 0xF3 && PSP[0x6600] == 0x1B, 941)
        random_byte = 3
        while random_byte < 128 { check(PSP[(0x6500 + random_byte) as usize] == 0, 942); random_byte = random_byte + 1 }
        random_byte = 128
        while random_byte < 256 { check(PSP[(0x6500 + random_byte) as usize] == 0xA6, 943); random_byte = random_byte + 1 }
        const random_repeat = dispatch21_random(Intpack { ds: 0, dx: 0x5900, di: 0x6500, ax: 0x2100, ..record_regs })
        check(random_repeat == 3 && MEMORY[0x5921] == 0 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 944)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 0, 945)
        check(PSP[0x6500] == 0xD1 && PSP[0x6501] == 0xE2 && PSP[0x6502] == 0xF3 && PSP[0x64FF] == 0xB1 && PSP[0x6600] == 0x1B, 946)
        random_byte = 3
        while random_byte < 128 { check(PSP[(0x6500 + random_byte) as usize] == 0, 947); random_byte = random_byte + 1 }
        BLOCK27_MEMORY_CALLER = 1
        BLOCK27_DS = 0
        BLOCK27_DX = 0x5900
        BLOCK27_CX = 2
        DMA_SEG = 0
        DMA_OFF = 0x6500
        const staged_random = dispatch_stage_in(Intpack { ds: BLOCK27_DS, dx: BLOCK27_DX, ..record_regs })
        const (random_drive_ok, random_drive) = fcb_drive(fcb_normalize(staged_random))
        check(random_drive_ok && random_drive == 0, 948)
        check(std.ptr.read(staged_random.offset(16)) == 3 && std.ptr.read(staged_random.offset(17)) == 0 && std.ptr.read(staged_random.offset(25)) == 2, 948)
        check(std.ptr.read(staged_random.offset(14)) == 128 && std.ptr.read(staged_random.offset(15)) == 0 && std.ptr.read(staged_random.offset(33)) == 0 && std.ptr.read(staged_random.offset(34)) == 0 && std.ptr.read(staged_random.offset(35)) == 0, 948)
        const random_block = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: 2, ax: 0x2700, ..record_regs })
        if random_block != 3 || BLOCK27_STATUS != 3 || BLOCK27_ACTUAL != 1 { println("RANDOM BLOCK TRACE staged DS:DX 0000:5900, DMA 0000:6500, drive {random_drive}, FILSIZ {std.ptr.read(staged_random.offset(16))}, cluster {std.ptr.read(staged_random.offset(25))}, RECSIZ {std.ptr.read(staged_random.offset(14))}, RR {std.ptr.read(staged_random.offset(35)):02X}{std.ptr.read(staged_random.offset(34)):02X}{std.ptr.read(staged_random.offset(33)):02X}, CX 2; return/status/count {random_block}/{BLOCK27_STATUS}/{BLOCK27_ACTUAL}; caller RR {MEMORY[0x5924]:02X}{MEMORY[0x5923]:02X}{MEMORY[0x5922]:02X}{MEMORY[0x5921]:02X}; NR {MEMORY[0x5920]}"); check(false, 948) }
        check(MEMORY[0x5921] == 1 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 949)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1, 950)
        check(PSP[0x64FF] == 0xB1 && PSP[0x6500] == 0xD1 && PSP[0x6501] == 0xE2 && PSP[0x6502] == 0xF3 && PSP[0x6600] == 0x1B, 951)
        random_byte = 3
        while random_byte < 128 { check(PSP[(0x6500 + random_byte) as usize] == 0, 952); random_byte = random_byte + 1 }
        random_byte = 128
        while random_byte < 256 { check(PSP[(0x6500 + random_byte) as usize] == 0xA6, 953); random_byte = random_byte + 1 }
        check(WRITE_COUNT == random_writes, 954)
        var eof_random_buffer: [u8; 128] = [0x5A; 128]
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x6500 + i as u16) as! isize), eof_random_buffer[i as usize]); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        const random_eof_rr = dispatch21_random(Intpack { ds: 0, dx: 0x5900, di: 0x6500, ax: 0x2100, ..record_regs })
        check(random_eof_rr == 1 && MEMORY[0x5921] == 1 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 955)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1, 956)
        i = 0
        while i < 128 { check(PSP[(0x6500 + i as u16) as usize] == 0x5A, 957); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x64FF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6600), 0x1B)
        BLOCK27_DS = 0
        BLOCK27_DX = 0x5900
        BLOCK27_CX = 2
        DMA_SEG = 0
        DMA_OFF = 0x6500
        const random_block_eof = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: 2, ax: 0x2700, ..record_regs })
        check(random_block_eof == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 958)
        check(MEMORY[0x5921] == 1 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 959)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1, 960)
        i = 0
        while i < 128 { check(PSP[(0x6500 + i as u16) as usize] == 0x5A, 961); i = i + 1 }
        check(PSP[0x64FF] == 0xB1 && PSP[0x6600] == 0x1B, 962)
        check(WRITE_COUNT == random_writes, 963)
        // Exercise FILESIZE against the same persisted three-byte file without reseeding it.
        var filesize_widths: [u16; 6] = [1, 2, 3, 63, 64, 128]
        var filesize_case: u16 = 0
        while filesize_case < 6 {
            const filesize_fcb: u16 = 0x5900
            var filesize_i: u16 = 0
            while filesize_i < 37 {
                std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + filesize_i) as! isize), (filesize_i * 29 + 7) as! u8)
                filesize_i = filesize_i + 1
            }
            std.ptr.write(PSP.as_mut_ptr().offset(0x58FF), 0xB6)
            std.ptr.write(PSP.as_mut_ptr().offset(0x5925), 0x6B)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 0) as! isize), 1)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 1) as! isize), 82)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 2) as! isize), 69)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 3) as! isize), 78)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 4) as! isize), 65)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 5) as! isize), 77)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 6) as! isize), 69)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 7) as! isize), 68)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 8) as! isize), 32)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 9) as! isize), 68)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 10) as! isize), 65)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 11) as! isize), 84)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 14) as! isize), filesize_widths[filesize_case as usize] as! u8)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 15) as! isize), (filesize_widths[filesize_case as usize] >> 8) as! u8)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 33) as! isize), 0xA1)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 34) as! isize), 0xB2)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 35) as! isize), 0xC3)
            std.ptr.write(PSP.as_mut_ptr().offset((filesize_fcb + 36) as! isize), 0xD4)
            var filesize_before: [u8; 37] = [0; 37]
            filesize_i = 0
            while filesize_i < 37 {
                filesize_before[filesize_i as usize] = PSP[(filesize_fcb + filesize_i) as usize]
                filesize_i = filesize_i + 1
            }
            const filesize_width = filesize_widths[filesize_case as usize]
            const filesize_records = if filesize_width == 1 { 3 as! u8 } else if filesize_width == 2 { 2 as! u8 } else { 1 as! u8 }
            const filesize_writes = WRITE_COUNT
            const filesize_fat_writes = FAT_WRITE_COUNT
            READBACK_OPEN = 1
            const filesize_status = dispatch21_23(Intpack { ds: 0, dx: filesize_fcb, ax: 0x2300, ..record_regs })
            check(filesize_status == 0, 964 + filesize_case * 10)
            check(PSP[0x58FF] == 0xB6 && PSP[0x5925] == 0x6B, 965 + filesize_case * 10)
            check(PSP[(filesize_fcb + 33) as usize] == filesize_records, 966 + filesize_case * 10)
            check(PSP[(filesize_fcb + 34) as usize] == 0 && PSP[(filesize_fcb + 35) as usize] == 0, 967 + filesize_case * 10)
            check(PSP[(filesize_fcb + 36) as usize] == if filesize_width < 64 { 0 } else { 0xD4 }, 968 + filesize_case * 10)
            filesize_i = 0
            while filesize_i < 37 {
                if filesize_i < 33 || filesize_i > 36 { check(PSP[(filesize_fcb + filesize_i) as usize] == filesize_before[filesize_i as usize], 969 + filesize_case * 10) }
                filesize_i = filesize_i + 1
            }
            check(WRITE_COUNT == filesize_writes && FAT_WRITE_COUNT == filesize_fat_writes, 970 + filesize_case * 10)
            filesize_case = filesize_case + 1
        }
        println("Persisted RENAMED.DAT AH=23h FILESIZE: real guest dispatch on the unchanged three-byte file returned RR counts 3/2/1/1/1/1 for RECSIZ 1/2/3/63/64/128; RR4 overwritten below 64 and preserved at/above 64; caller fields/guards and no-write counters passed")
        var compare_fcb: [u8; 37] = [0; 37]
        compare_fcb[0] = 1
        i = 0
        while i < 11 { compare_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), compare_fcb[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ax: 0x0F00, ..record_regs }) == 0, 971)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0, 972)
        i = 0
        while i < 37 { compare_fcb[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x5900 + i as u16) as! isize), compare_fcb[i as usize]); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(PSP.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0x58FF), 0xB6)
        std.ptr.write(PSP.as_mut_ptr().offset(0x5925), 0x6B)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        i = 0
        while i < 258 { std.ptr.write(PSP.as_mut_ptr().offset((0x64FF + i as u16) as! isize), 0xA6); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x64FF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6506), 0x1B)
        BLOCK27_MEMORY_CALLER = 1
        BLOCK27_DS = 0
        BLOCK27_DX = 0x5900
        BLOCK27_CX = 3
        DMA_SEG = 0
        DMA_OFF = 0x6500
        const compare_writes = WRITE_COUNT
        const compare_fat_writes = FAT_WRITE_COUNT
        const compare_size_status = dispatch21_23(Intpack { ds: 0, dx: 0x5900, ax: 0x2300, ..record_regs })
        check(compare_size_status == 0 && PSP[0x5921] == 2 && PSP[0x5922] == 0 && PSP[0x5923] == 0 && PSP[0x5924] == 0, 973)
        check(PSP[0x590E] == 2 && PSP[0x590F] == 0 && PSP[0x58FF] == 0xB6 && PSP[0x5925] == 0x6B, 974)
        check(PSP[0x64FF] == 0xB1 && PSP[0x6500] == 0xA6 && PSP[0x6503] == 0xA6 && PSP[0x6504] == 0xA6 && PSP[0x6505] == 0xA6 && PSP[0x6506] == 0x1B, 975)
        const compare_block_status = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: 3, ax: 0x2700, ..record_regs })
        check(compare_block_status == 3 && BLOCK27_STATUS == 3 && BLOCK27_ACTUAL == 2, 976)
        check(PSP[0x64FF] == 0xB1 && PSP[0x6500] == 0xD1 && PSP[0x6501] == 0xE2 && PSP[0x6502] == 0xF3 && PSP[0x6503] == 0 && PSP[0x6504] == 0xA6 && PSP[0x6505] == 0xA6 && PSP[0x6506] == 0x1B, 977)
        check(MEMORY[0x5921] == 2 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 978)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 2, 979)
        i = 0
        while i < 37 {
            if i != 12 && i != 13 && i != 14 && i != 15 && i != 32 && i != 33 && i != 34 && i != 35 && i != 36 { check(MEMORY[(0x5900 + i) as usize] == compare_fcb[i as usize], 980) }
            i = i + 1
        }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x6500 + i as u16) as! isize), 0x5A); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x64FF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6580), 0x8C)
        const compare_eof = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: 1, ax: 0x2700, ..record_regs })
        check(compare_eof == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 981)
        i = 0
        while i < 128 { check(PSP[(0x6500 + i as u16) as usize] == 0x5A, 982); i = i + 1 }
        check(PSP[0x64FF] == 0xB1 && PSP[0x6580] == 0x8C, 983)
        check(MEMORY[0x5921] == 2 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 2, 984)
        check(WRITE_COUNT == compare_writes && FAT_WRITE_COUNT == compare_fat_writes, 985)
        var request_case: u16 = 0
        while request_case < 4 {
            const request_width: u16 = if request_case < 2 { 1 } else { 3 }
            const request_count: u16 = if request_case == 0 || request_case == 2 { 3 / request_width } else if request_case == 1 { 4 } else { 2 }
            const expected_count: u16 = if request_width == 1 { 3 } else { 1 }
            const exact_request = request_case == 0 || request_case == 2
            var request_fcb: [u8; 37] = [0; 37]
            request_fcb[0] = 1
            i = 0
            while i < 11 { request_fcb[(i + 1) as usize] = destination_name[i as usize]; i = i + 1 }
            i = 0
            while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), request_fcb[i as usize]); i = i + 1 }
            check(dispatch21_open(Intpack { ax: 0x0F00, ..record_regs }) == 0, 986 + request_case * 20)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), request_width as! u8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), (request_width >> 8) as! u8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
            i = 0
            while i < 4 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5921 + i) as! isize), 0); i = i + 1 }
            std.ptr.write(PSP.as_mut_ptr().offset(0x64FF), 0xB1)
            i = 0
            while i < 8 { std.ptr.write(PSP.as_mut_ptr().offset((0x6500 + i as u16) as! isize), 0xA6); i = i + 1 }
            std.ptr.write(PSP.as_mut_ptr().offset(0x6508), 0x1B)
            DMA_SEG = 0
            DMA_OFF = 0x6500
            BLOCK27_MEMORY_CALLER = 1
            BLOCK27_DS = 0
            BLOCK27_DX = 0x5900
            BLOCK27_CX = request_count
            const request_writes = WRITE_COUNT
            const request_fat_writes = FAT_WRITE_COUNT
            const request_status = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: request_count, ax: 0x2700, ..record_regs })
            check(request_status == if exact_request { 0 } else { 1 } && BLOCK27_STATUS == if exact_request { 0 } else { 1 } && BLOCK27_ACTUAL == expected_count, 987 + request_case * 20)
            check(MEMORY[0x5921] == expected_count as! u8 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 988 + request_case * 20)
            check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == expected_count as! u8, 989 + request_case * 20)
            check(PSP[0x64FF] == 0xB1 && PSP[0x6500] == 0xD1 && PSP[0x6501] == 0xE2 && PSP[0x6502] == 0xF3, 990 + request_case * 20)
            i = 3
            while i < 8 { check(PSP[(0x6500 + i) as usize] == 0xA6, 991 + request_case * 20); i = i + 1 }
            check(PSP[0x6508] == 0x1B, 992 + request_case * 20)
            check(WRITE_COUNT == request_writes && FAT_WRITE_COUNT == request_fat_writes, 993 + request_case * 20)
            const request_rr = MEMORY[0x5921] as u16 | ((MEMORY[0x5922] as u16) << 8) | ((MEMORY[0x5923] as u16) << 16) | ((MEMORY[0x5924] as u16) << 24)
            check(request_rr == expected_count, 994 + request_case * 20)
            i = 0
            while i < 8 { std.ptr.write(PSP.as_mut_ptr().offset((0x6500 + i as u16) as! isize), 0x5A); i = i + 1 }
            const request_eof = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x6500, cx: 1, ax: 0x2700, ..record_regs })
            check(request_eof == 1 && BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0, 995 + request_case * 20)
            i = 0
            while i < 8 { check(PSP[(0x6500 + i as u16) as usize] == 0x5A, 996 + request_case * 20); i = i + 1 }
            check(PSP[0x64FF] == 0xB1 && PSP[0x6508] == 0x1B, 997 + request_case * 20)
            check(MEMORY[0x5921] == expected_count as! u8 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == expected_count as! u8, 998 + request_case * 20)
            check(WRITE_COUNT == request_writes && FAT_WRITE_COUNT == request_fat_writes, 999 + request_case * 20)
            request_case = request_case + 1
        }
        var boundary_case: u16 = 0
        while boundary_case < 4 {
            var boundary_off: u16 = 0xFFFB
            var expected_status: u8 = 3
            var expected_records: u16 = 2
            if boundary_case == 1 { boundary_off = 0xFFFC }
            if boundary_case == 2 { boundary_off = 0xFFFD; expected_status = 2; expected_records = 1 }
            if boundary_case == 3 { boundary_off = 0xFFFF; expected_status = 2; expected_records = 0 }
            std.ptr.write(PSP.as_mut_ptr().offset(0xFFFB), 0x5A)
            std.ptr.write(PSP.as_mut_ptr().offset(0xFFFC), 0x5A)
            std.ptr.write(PSP.as_mut_ptr().offset(0xFFFD), 0x5A)
            std.ptr.write(PSP.as_mut_ptr().offset(0xFFFE), 0x5A)
            std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0x5A)
            std.ptr.write(MEMORY.as_mut_ptr(), 0xC7)
            std.ptr.write(MEMORY.as_mut_ptr().offset(1), 0xD8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(2), 0xE9)
            std.ptr.write(MEMORY.as_mut_ptr().offset(3), 0xFA)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
            std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
            i = 0
            while i < 4 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5921 + i) as! isize), 0); i = i + 1 }
            DMA_SEG = 0
            DMA_OFF = boundary_off
            BLOCK27_DS = 0
            BLOCK27_DX = 0x5900
            BLOCK27_CX = 2
            const boundary_writes = WRITE_COUNT
            const boundary_fat_writes = FAT_WRITE_COUNT
            const boundary_status = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: boundary_off, cx: 2, ax: 0x2700, ..record_regs })
            check(boundary_status == expected_status as! u16 && BLOCK27_STATUS == expected_status && BLOCK27_ACTUAL == expected_records, 1000 + boundary_case * 10)
            if boundary_case == 0 {
                check(PSP[0xFFFB] == 0xD1 && PSP[0xFFFC] == 0xE2 && PSP[0xFFFD] == 0xF3 && PSP[0xFFFE] == 0 && PSP[0xFFFF] == 0x5A, 1001)
            } else if boundary_case == 1 {
                check(PSP[0xFFFC] == 0xD1 && PSP[0xFFFD] == 0xE2 && PSP[0xFFFE] == 0xF3 && PSP[0xFFFF] == 0, 1011)
            } else if boundary_case == 2 {
                check(PSP[0xFFFD] == 0xD1 && PSP[0xFFFE] == 0xE2 && PSP[0xFFFF] == 0x5A, 1021)
            } else {
                check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1031)
            }
            const expected_rr = expected_records as! u8
            check(MEMORY[0x5921] == expected_rr && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && MEMORY[0x5920] == expected_rr, 1003 + boundary_case * 10)
            check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && WRITE_COUNT == boundary_writes && FAT_WRITE_COUNT == boundary_fat_writes, 1004 + boundary_case * 10)
            boundary_case = boundary_case + 1
        }
        println("Persisted RENAMED.DAT AH=27h RECSIZ=2 CX=2 at DMA offsets FFFBh/FFFCh/FFFDh/FFFFh: AL/CX 3/2, 3/2, 2/1, 2/0; payload, padding, segment-end and offset-zero guards, RR/NR/extent, and no-write counters passed")
        var write_boundary_case: u16 = 0
        var write_boundary_offsets: [u16; 4] = [0xFFFF, 0xFFFD, 0xFFFC, 0xFFFB]
        var write_boundary_sizes: [u16; 4] = [1, 3, 4, 5]
        var write_boundary_expected: [u16; 4] = [0, 1, 2, 2]
        var write_boundary_statuses: [u8; 4] = [2, 2, 2, 0]
        var write_boundary_payloads: [u8; 20] = [0xA1,0,0,0,0, 0xB1,0xB2,0xB3,0,0, 0xC1,0xC2,0xC3,0xC4,0, 0xD1,0xD2,0xD3,0xD4,0xD5]
        while write_boundary_case < 4 {
            const write_offset = write_boundary_offsets[write_boundary_case as usize]
            const write_size = write_boundary_sizes[write_boundary_case as usize]
            const write_payload_base = write_boundary_case * 5
            check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1100 + write_boundary_case * 40)
            i = 0
            while i < 37 {
                std.ptr.write(PSP.as_mut_ptr().offset((0x5900 + i) as! isize), MEMORY[(0x5900 + i) as usize])
                i = i + 1
            }
            std.ptr.write(PSP.as_mut_ptr().offset(0x590E), 2)
            std.ptr.write(PSP.as_mut_ptr().offset(0x590F), 0)
            std.ptr.write(PSP.as_mut_ptr().offset(0x590C), 0)
            std.ptr.write(PSP.as_mut_ptr().offset(0x590D), 0)
            std.ptr.write(PSP.as_mut_ptr().offset(0x5920), 0)
            i = 0
            while i < 4 { std.ptr.write(PSP.as_mut_ptr().offset((0x5921 + i) as! isize), 0); i = i + 1 }
            i = 0
            while i < write_size {
                std.ptr.write(PSP.as_mut_ptr().offset((write_offset + i) as! isize), write_boundary_payloads[(write_payload_base + i) as usize])
                i = i + 1
            }
            std.ptr.write(MEMORY.as_mut_ptr(), 0xC7)
            std.ptr.write(MEMORY.as_mut_ptr().offset(1), 0xD8)
            std.ptr.write(MEMORY.as_mut_ptr().offset(2), 0xE9)
            std.ptr.write(MEMORY.as_mut_ptr().offset(3), 0xFA)
            DMA_SEG = 0
            DMA_OFF = write_offset
            BLOCK28_DS = 0
            BLOCK28_DX = 0x5900
            BLOCK28_CX = 2
            const write_boundary_writes = WRITE_COUNT
            const write_boundary_fat_writes = FAT_WRITE_COUNT
            const write_boundary_result = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: write_offset, cx: 2, ax: 0x2800, ..record_regs })
            check(write_boundary_result == write_boundary_statuses[write_boundary_case as usize] as! u16 && BLOCK28_STATUS == write_boundary_statuses[write_boundary_case as usize] && BLOCK28_ACTUAL == write_boundary_expected[write_boundary_case as usize], 1101 + write_boundary_case * 40)
            check(PSP[write_offset as usize] == write_boundary_payloads[write_payload_base as usize], 1102 + write_boundary_case * 40)
            if write_size > 1 { check(PSP[(write_offset + 1) as usize] == write_boundary_payloads[(write_payload_base + 1) as usize], 1103 + write_boundary_case * 40) }
            if write_size > 2 { check(PSP[(write_offset + 2) as usize] == write_boundary_payloads[(write_payload_base + 2) as usize], 1104 + write_boundary_case * 40) }
            if write_size > 3 { check(PSP[(write_offset + 3) as usize] == write_boundary_payloads[(write_payload_base + 3) as usize], 1105 + write_boundary_case * 40) }
            if write_offset == 0xFFFF { check(MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1106) }
            check(PSP[0x590C] == 0 && PSP[0x590D] == 0 && PSP[0x5920] == write_boundary_expected[write_boundary_case as usize] as! u8, 1107 + write_boundary_case * 40)
            check(PSP[0x5921] == write_boundary_expected[write_boundary_case as usize] as! u8 && PSP[0x5922] == 0 && PSP[0x5923] == 0 && PSP[0x5924] == 0, 1108 + write_boundary_case * 40)
            check(WRITE_COUNT >= write_boundary_writes && FAT_WRITE_COUNT >= write_boundary_fat_writes, 1109 + write_boundary_case * 40)
            i = 0
            while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i) as! isize), PSP[(0x5900 + i) as usize]); i = i + 1 }
            check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1110 + write_boundary_case * 40)
            const write_size_expected: u16 = if write_boundary_case < 2 { 3 } else { 4 }
            check(std.ptr.read(directories.offset(28)) == write_size_expected as! u8 && std.ptr.read(directories.offset(29)) == 0, 1111 + write_boundary_case * 40)
            i = 0
            while i < 256 {
                check(FATMEDIA[i as usize] == FATMEDIA[(512 + i) as usize], 1118 + write_boundary_case * 40)
                i = i + 1
            }
            FATDRV = 0xFF
            BUFDIRTY = 0; BUFSECDRV = 0xFF
            i = 0
            while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
            i = 0
            while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i) as! isize), 0); i = i + 1 }
            i = 0
            while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i) as! isize), destination_name[i as usize]); i = i + 1 }
            check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1112 + write_boundary_case * 40)
            check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == write_size_expected as! u8, 1113 + write_boundary_case * 40)
            DMA_SEG = 0
            DMA_OFF = 0x7000
            std.ptr.write(PSP.as_mut_ptr().offset(0x6FFF), 0xB1)
            std.ptr.write(PSP.as_mut_ptr().offset(0x7080), 0x1B)
            i = 0
            while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i) as! isize), 0x5A); i = i + 1 }
            const readback_guard_low = PSP[0x6FFF]
            const readback_guard_high = PSP[0x7080]
            const readback_status = dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs })
            check(readback_status == 3, 1114 + write_boundary_case * 40)
            var payload_index: u16 = 0
            while payload_index < write_size_expected {
                var expected_byte: u8 = 0
                if write_boundary_case == 0 { expected_byte = if payload_index == 0 { 0xD1 } else if payload_index == 1 { 0xE2 } else { 0xF3 } }
                else if write_boundary_case == 1 { expected_byte = if payload_index == 0 { 0xB1 } else if payload_index == 1 { 0xB2 } else { 0xF3 } }
                else if write_boundary_case == 2 { expected_byte = write_boundary_payloads[(10 + payload_index) as usize] }
                else { expected_byte = write_boundary_payloads[(15 + payload_index) as usize] }
                check(PSP[(0x7000 + payload_index) as usize] == expected_byte, 1115 + write_boundary_case * 40)
                payload_index = payload_index + 1
            }
            i = write_size_expected
            while i < 128 { check(PSP[(0x7000 + i) as usize] == 0, 1116 + write_boundary_case * 40); i = i + 1 }
            check(PSP[0x6FFF] == readback_guard_low && PSP[0x7080] == readback_guard_high && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1117 + write_boundary_case * 40)
            write_boundary_case = write_boundary_case + 1
        }
        // Continue on the four-byte file left by the final segment-end write.
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0x5A)
        std.ptr.write(MEMORY.as_mut_ptr(), 0xC7)
        std.ptr.write(MEMORY.as_mut_ptr().offset(1), 0xD8)
        std.ptr.write(MEMORY.as_mut_ptr().offset(2), 0xE9)
        std.ptr.write(MEMORY.as_mut_ptr().offset(3), 0xFA)
        DMA_SEG = 0
        DMA_OFF = 0xFFFF
        BLOCK28_DS = 0
        BLOCK28_DX = 0x5900
        BLOCK28_CX = 1
        BLOCK28_MEMORY_CALLER = 1
        const trim_writes = WRITE_COUNT
        const trim_fat_writes = FAT_WRITE_COUNT
        const trim_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 1, ax: 0x2800, ..record_regs })
        check(trim_status == 2 && BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 1200)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1201)
        check(MEMORY[0x5921] == 0 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && MEMORY[0x5920] == 0, 1202)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && WRITE_COUNT == trim_writes && FAT_WRITE_COUNT == trim_fat_writes, 1203)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1204)
        check(std.ptr.read(directories.offset(28)) == 4 && std.ptr.read(directories.offset(29)) == 0 && std.ptr.read(directories.offset(26)) == 2, 1205)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 1206)
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1225)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        DMA_SEG = 0
        DMA_OFF = 0x7000
        check(dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs }) == 0, 1226)
        check(PSP[0x7000] == 0xD1 && PSP[0x7001] == 0xD2, 1227)
        check(dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7002, es: 0, ax: 0x1400, ..record_regs }) == 0, 1228)
        check(PSP[0x7002] == 0xD3 && PSP[0x7003] == 0xD4, 1229)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 1206)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        BLOCK28_DS = 0
        BLOCK28_DX = 0x5900
        BLOCK28_CX = 0
        println("WRTEOF entry: FCB RECSIZ {MEMORY[0x590E]}/{MEMORY[0x590F]}, RR {MEMORY[0x5921]}/{MEMORY[0x5922]}/{MEMORY[0x5923]}/{MEMORY[0x5924]}, CX {BLOCK28_CX}")
        const wrteof_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 0, ax: 0x2800, ..record_regs })
        println("WRTEOF trace after dispatch: caller size {MEMORY[0x5910]}/{MEMORY[0x5911]} RR {MEMORY[0x5921]}/{MEMORY[0x5922]}; staged size {FCBDATA[16]}/{FCBDATA[17]} RR {FCBDATA[33]}/{FCBDATA[34]}; status/actual {BLOCK28_STATUS}/{BLOCK28_ACTUAL}")
        check(wrteof_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 1207)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1208)
        check(MEMORY[0x5921] == 1 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && MEMORY[0x5920] == 1, 1209)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0, 1210)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1211)
        println("WRTEOF CLOSE: directory size {std.ptr.read(directories.offset(28))}/{std.ptr.read(directories.offset(29))}, cluster {std.ptr.read(directories.offset(26))}; FAT2 mirrors {fat_get(fat_media, 2)}/{fat_get(fat_media.offset(512), 2)}")
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 0 && std.ptr.read(directories.offset(26)) == 2, 1212)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 1213)
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i) as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i as! u16) as! isize), destination_name[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1214)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 2 && MEMORY[0x5911] == 0, 1215)
        check(MEMORY[0x5919] == 2 && fat_get(FATIMG.as_mut_ptr(), 2) == 0xFFF, 1216)
        DMA_SEG = 0
        DMA_OFF = 0x7000
        std.ptr.write(PSP.as_mut_ptr().offset(0x6FFF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7000), 0x5A)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7080), 0x1B)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        const short_read_status = dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs })
        println("WRTEOF reopen read: status {short_read_status}; DTA {PSP[0x7000]}/{PSP[0x7001]}/{PSP[0x7002]}; RR {MEMORY[0x5921]}; NR {MEMORY[0x5920]}")
        check(short_read_status == 3, 1217)
        check(PSP[0x7000] == 0xD1 && PSP[0x7001] == 0xD2, 1218)
        i = 2
        while i < 128 { check(PSP[(0x7000 + i as u16) as usize] == 0, 1219); i = i + 1 }
        check(PSP[0x6FFF] == 0xB1 && PSP[0x7080] == 0x1B && MEMORY[0x5920] == 1, 1220)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i as u16) as! isize), 0xA6); i = i + 1 }
        const trunc_eof = dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs })
        check(trunc_eof == 1, 1221)
        i = 0
        while i < 128 { check(PSP[(0x7000 + i as u16) as usize] == 0xA6, 1222); i = i + 1 }
        check(MEMORY[0x5920] == 1 && PSP[0x6FFF] == 0xB1 && PSP[0x7080] == 0x1B, 1223)
        check(FAT_READ_COUNT > 0 && FAT_WRITE_COUNT >= trim_fat_writes && WRITE_COUNT > trim_writes, 1224)
        // Distinguish a segment-trimmed zero from explicit CX=0 on the same two-byte file.
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1300)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        const packed_before_1 = fat_get(fat_media, 1)
        const packed_before_4 = fat_get(fat_media, 4)
        const packed_before_5 = fat_get(fat_media, 5)
        const packed_before_6 = fat_get(fat_media, 6)
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 0, 1301)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 1302)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0x5A)
        std.ptr.write(MEMORY.as_mut_ptr(), 0xC7)
        std.ptr.write(MEMORY.as_mut_ptr().offset(1), 0xD8)
        std.ptr.write(MEMORY.as_mut_ptr().offset(2), 0xE9)
        std.ptr.write(MEMORY.as_mut_ptr().offset(3), 0xFA)
        DMA_SEG = 0
        DMA_OFF = 0xFFFF
        BLOCK28_DS = 0
        BLOCK28_DX = 0x5900
        BLOCK28_CX = 1
        BLOCK28_MEMORY_CALLER = 1
        const nofit_writes = WRITE_COUNT
        const nofit_fat_writes = FAT_WRITE_COUNT
        const nofit_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 1, ax: 0x2800, ..record_regs })
        check(nofit_status == 2 && BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 1303)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1304)
        check(MEMORY[0x5921] == 0 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1305)
        check(MEMORY[0x5920] == 0 && MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0, 1306)
        check(WRITE_COUNT == nofit_writes && FAT_WRITE_COUNT == nofit_fat_writes, 1307)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1308)
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 0 && std.ptr.read(directories.offset(26)) == 2, 1309)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media.offset(512), 2) == 0xFFF, 1310)
        check(fat_get(fat_media, 1) == packed_before_1 && fat_get(fat_media, 4) == packed_before_4 && fat_get(fat_media, 5) == packed_before_5 && fat_get(fat_media, 6) == packed_before_6, 1311)
        check(fat_get(fat_media.offset(512), 1) == packed_before_1 && fat_get(fat_media.offset(512), 4) == packed_before_4 && fat_get(fat_media.offset(512), 5) == packed_before_5 && fat_get(fat_media.offset(512), 6) == packed_before_6, 1312)

        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        BLOCK28_CX = 0
        const extend_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 0, ax: 0x2800, ..record_regs })
        check(extend_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 1313)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8 && MEMORY[2] == 0xE9 && MEMORY[3] == 0xFA, 1314)
        check(MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1315)
        check(MEMORY[0x5920] == 1 && MEMORY[0x590C] == 2 && MEMORY[0x590D] == 0, 1316)
        i = 0
        while i < 37 { std.ptr.write(PSP.as_mut_ptr().offset((0x5900 + i as u16) as! isize), MEMORY[(0x5900 + i) as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1317)
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1318)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF, 1319)
        check(fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1320)
        check(fat_get(fat_media, 1) == packed_before_1 && fat_get(fat_media, 4) == packed_before_4 && fat_get(fat_media, 5) == packed_before_5 && fat_get(fat_media, 6) == packed_before_6, 1321)
        check(fat_get(fat_media.offset(512), 1) == packed_before_1 && fat_get(fat_media.offset(512), 4) == packed_before_4 && fat_get(fat_media.offset(512), 5) == packed_before_5 && fat_get(fat_media.offset(512), 6) == packed_before_6, 1322)
        FATDRV = 0xFF
        BUFDIRTY = 0
        BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i as u16) as! isize), destination_name[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1323)
        check(MEMORY[0x590E] == 128 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 2 && MEMORY[0x5911] == 2 && MEMORY[0x5919] == 2, 1324)
        DMA_SEG = 0
        DMA_OFF = 0x7000
        std.ptr.write(PSP.as_mut_ptr().offset(0x6FFF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7080), 0x1B)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        var extension_read: u16 = 0
        var extension_read_status: u8 = 0
        while extension_read < 5 {
            i = 0
            while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i as u16) as! isize), 0xA6); i = i + 1 }
            extension_read_status = dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs }) as! u8
            check(extension_read_status == if extension_read == 4 { 3 } else { 0 }, 1325 + extension_read * 3)
            if extension_read == 0 { check(PSP[0x7000] == 0xD1 && PSP[0x7001] == 0xD2, 1340) }
            extension_read = extension_read + 1
        }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i as u16) as! isize), 0xA6); i = i + 1 }
        const extension_eof = dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs })
        check(extension_eof == 1 && MEMORY[0x5920] == 5, 1341)
        i = 0
        while i < 128 { check(PSP[(0x7000 + i as u16) as usize] == 0xA6, 1342); i = i + 1 }
        check(PSP[0x6FFF] == 0xB1 && PSP[0x7080] == 0x1B, 1343)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1344)
        BLOCK28_MEMORY_CALLER = 0
        println("RENAMED.DAT AH=28h RR=257 RECSIZ=2 DMA=FFFFh: trimmed CX=1 returned AL=2/CX=0 with size 2 and chain intact; explicit CX=0 extended to 514 bytes on 2->3->FFFh; CLOSE, cache-cleared OPEN, prefix, packed FAT neighbors, mirrors and EOF passed")
        // Compare a segment-trimmed zero with explicit WRTEOF on this persisted 514-byte file.
        BLOCK28_MEMORY_CALLER = 1
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        BLOCK28_DS = 0; BLOCK28_DX = 0x5900; BLOCK28_CX = 1
        DMA_SEG = 0; DMA_OFF = 0xFFFF
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0x5A)
        std.ptr.write(MEMORY.as_mut_ptr(), 0xC7)
        std.ptr.write(MEMORY.as_mut_ptr().offset(1), 0xD8)
        const trim_514_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 1, ax: 0x2800, ..record_regs })
        check(trim_514_status == 2 && BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 0, 1345)
        check(MEMORY[0x5920] == 0 && MEMORY[0x5921] == 0 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1346)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8, 1347)
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 2, 1348)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1349)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1350)
        check(std.ptr.read(directories.offset(28)) == 2 && std.ptr.read(directories.offset(29)) == 2 && fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF, 1351)

        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        BLOCK28_DS = 0; BLOCK28_DX = 0x5900; BLOCK28_CX = 0
        const truncate_514_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFF, cx: 0, ax: 0x2800, ..record_regs })
        check(truncate_514_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 1352)
        check(MEMORY[0x5920] == 0 && MEMORY[0x5921] == 0 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1353)
        check(PSP[0xFFFF] == 0x5A && MEMORY[0] == 0xC7 && MEMORY[1] == 0xD8, 1354)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1355)
        check(std.ptr.read(directories.offset(28)) == 0 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1356)
        check(fat_get(fat_media, 2) == 0xFFF && fat_get(fat_media, 3) == 0 && fat_get(fat_media.offset(512), 2) == 0xFFF && fat_get(fat_media.offset(512), 3) == 0, 1357)
        check(fat_get(fat_media, 1) == packed_before_1 && fat_get(fat_media, 4) == packed_before_4 && fat_get(fat_media, 5) == packed_before_5 && fat_get(fat_media, 6) == packed_before_6, 1358)
        check(fat_get(fat_media.offset(512), 1) == packed_before_1 && fat_get(fat_media.offset(512), 4) == packed_before_4 && fat_get(fat_media.offset(512), 5) == packed_before_5 && fat_get(fat_media.offset(512), 6) == packed_before_6, 1359)

        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i as u16) as! isize), destination_name[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1360)
        check(MEMORY[0x5910] == 0 && MEMORY[0x5911] == 2 && MEMORY[0x5919] == 2, 1361)
        DMA_SEG = 0; DMA_OFF = 0x7000
        std.ptr.write(PSP.as_mut_ptr().offset(0x6FFF), 0xB1)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7080), 0x1B)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        var truncate_read: u16 = 0
        while truncate_read < 4 {
            i = 0
            while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i as u16) as! isize), 0xA6); i = i + 1 }
            check(dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs }) == 0, 1362 + truncate_read)
            if truncate_read == 0 { check(PSP[0x7000] == 0xD1 && PSP[0x7001] == 0xD2, 1366) }
            check(PSP[0x6FFF] == 0xB1 && PSP[0x7080] == 0x1B, 1367)
            truncate_read = truncate_read + 1
        }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7000 + i as u16) as! isize), 0xA6); i = i + 1 }
        check(dispatch21_open_seq(Intpack { ds: 0, dx: 0x5900, di: 0x7000, es: 0, ax: 0x1400, ..record_regs }) == 1, 1368)
        i = 0
        while i < 128 { check(PSP[(0x7000 + i as u16) as usize] == 0xA6, 1369); i = i + 1 }
        check(PSP[0x6FFF] == 0xB1 && PSP[0x7080] == 0x1B, 1370)

        // Append two records to the persisted 512-byte file. The first
        // dispatch is trimmed by the segment boundary; retry from the
        // returned FCB cursor rather than restoring RR=256.
        BLOCK28_MEMORY_CALLER = 1
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFC), 0xB7)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0xC8)
        std.ptr.write(PSP.as_mut_ptr().offset(0), 0xD9)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFD), 0xA1)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFE), 0xB2)
        BLOCK28_DS = 0; BLOCK28_DX = 0x5900; BLOCK28_CX = 2
        DMA_SEG = 0; DMA_OFF = 0xFFFD
        const append_trim_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0xFFFD, cx: 2, ax: 0x2800, ..record_regs })
        check(append_trim_status == 2 && BLOCK28_STATUS == 2 && BLOCK28_ACTUAL == 1, 1371)
        check(MEMORY[0x5920] == 1 && MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1372)
        check(MEMORY[0x590E] == 2 && MEMORY[0x590F] == 0 && PSP[0xFFFD] == 0xA1 && PSP[0xFFFE] == 0xB2, 1373)
        check(PSP[0xFFFC] == 0xB7 && PSP[0xFFFF] == 0xC8 && PSP[0] == 0xD9, 1374)
        check(MEMORY[0x5910] == 2 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0, 1375)

        // Retry using the staged-out FCB cursor at RR=257; do not restage RR.
        std.ptr.write(PSP.as_mut_ptr().offset(0x7000), 0xC3)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7001), 0xD4)
        std.ptr.write(PSP.as_mut_ptr().offset(0x6FFF), 0xE5)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7002), 0xF6)
        BLOCK28_DS = 0; BLOCK28_DX = 0x5900; BLOCK28_CX = 1
        DMA_SEG = 0; DMA_OFF = 0x7000
        const append_retry_status = dispatch21_28(Intpack { ds: 0, dx: 0x5900, di: 0x7000, cx: 1, ax: 0x2800, ..record_regs })
        check(append_retry_status == 0 && BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 1, 1376)
        check(MEMORY[0x5920] == 2 && MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1377)
        check(MEMORY[0x590E] == 2 && MEMORY[0x590F] == 0 && PSP[0x7000] == 0xC3 && PSP[0x7001] == 0xD4, 1378)
        check(PSP[0x6FFF] == 0xE5 && PSP[0x7002] == 0xF6, 1379)
        check(MEMORY[0x5910] == 4 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0, 1380)
        check(fcb_close(0, MEMORY.as_mut_ptr().offset(0x5900)) == 0, 1381)
        check(std.ptr.read(directories.offset(28)) == 4 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1382)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF, 1383)
        check(fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1384)
        check(fat_get(fat_media, 1) == packed_before_1 && fat_get(fat_media, 4) == packed_before_4 && fat_get(fat_media, 5) == packed_before_5 && fat_get(fat_media, 6) == packed_before_6, 1385)
        check(fat_get(fat_media.offset(512), 1) == packed_before_1 && fat_get(fat_media.offset(512), 4) == packed_before_4 && fat_get(fat_media.offset(512), 5) == packed_before_5 && fat_get(fat_media.offset(512), 6) == packed_before_6, 1386)

        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i as u16) as! isize), destination_name[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1387)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFC), 0x91)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFF), 0x92)
        std.ptr.write(PSP.as_mut_ptr(), 0x93)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFD), 0xA6)
        std.ptr.write(PSP.as_mut_ptr().offset(0xFFFE), 0xA7)
        var read_writes = WRITE_COUNT
        BLOCK27_MEMORY_CALLER = 1
        DMA_SEG = 0; DMA_OFF = 0xFFFD
        const read_trim_status = dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0xFFFD, cx: 2, ax: 0x2700, ..record_regs })
        check(read_trim_status == 2 && BLOCK27_STATUS == 2 && BLOCK27_ACTUAL == 1, 1388)
        check(PSP[0xFFFD] == 0xA1 && PSP[0xFFFE] == 0xB2, 1389)
        check(PSP[0xFFFC] == 0x91 && PSP[0xFFFF] == 0x92 && PSP[0] == 0x93, 1390)
        check(MEMORY[0x590C] == 2 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 1 && MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1391)
        DMA_SEG = 0; DMA_OFF = 0x7100
        std.ptr.write(PSP.as_mut_ptr().offset(0x70FF), 0xC9)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7102), 0xDA)
        check(dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x7100, cx: 1, ax: 0x2700, ..record_regs }) == 0, 1392)
        check(BLOCK27_STATUS == 0 && BLOCK27_ACTUAL == 1, 1393)
        check(MEMORY[0x590C] == 2 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 2 && MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1394)
        // Exercise the extracted production AH=24h bridge on the persisted 516-byte file.
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0xEF); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0xBE); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0xAD); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0xDE)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x58FF), 0x71); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5925), 0x72)
        var rnd_caller_before: [u8; 37] = [0; 37]
        i = 0
        while i < 37 { rnd_caller_before[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i) as! isize), 0xA9); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x71FF), 0x87); std.ptr.write(PSP.as_mut_ptr().offset(0x7280), 0x98)
        const setrr_writes = WRITE_COUNT
        DMA_SEG = 0; DMA_OFF = 0x7200
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1400)
        check(MEMORY[0x5921] == 0 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1401)
        i = 0
        while i < 37 {
            if i < 33 || i > 36 { check(MEMORY[(0x5900 + i) as usize] == rnd_caller_before[i as usize], 1402) }
            i = i + 1
        }
        check(MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1403)
        i = 0
        while i < 128 { check(PSP[(0x7200 + i) as usize] == 0xA9, 1404); i = i + 1 }
        check(PSP[0x71FF] == 0x87 && PSP[0x7280] == 0x98 && WRITE_COUNT == setrr_writes, 1405)
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2100, ..record_regs }) == 0, 1406)
        check(PSP[0x7200] == 0xA1 && PSP[0x7201] == 0xB2 && MEMORY[0x5921] == 0 && MEMORY[0x5922] == 1 && MEMORY[0x5920] == 0, 1407)
        i = 0
        while i < 126 { check(PSP[(0x7202 + i) as usize] == 0xA9, 1408); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, di: 0x7200, ax: 0x1400, ..record_regs }) == 0, 1409)
        check(PSP[0x7200] == 0xA1 && PSP[0x7201] == 0xB2 && MEMORY[0x5920] == 1, 1410)
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1411)
        check(MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1412)
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2100, ..record_regs }) == 0, 1413)
        check(PSP[0x7200] == 0xC3 && PSP[0x7201] == 0xD4 && MEMORY[0x5920] == 1, 1414)
        i = 2
        while i < 128 { check(PSP[(0x7200 + i) as usize] == 0xA9, 1415); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, di: 0x7200, ax: 0x1400, ..record_regs }) == 0, 1416)
        check(PSP[0x7200] == 0xC3 && PSP[0x7201] == 0xD4 && MEMORY[0x5920] == 2, 1417)
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1418)
        check(MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1419)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i) as! isize), 0x5A); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, di: 0x7200, ax: 0x1400, ..record_regs }) == 1, 1420)
        check(MEMORY[0x5920] == 2 && MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1421)
        i = 0
        while i < 128 { check(PSP[(0x7200 + i) as usize] == 0x5A, 1422); i = i + 1 }
        check(PSP[0x71FF] == 0x87 && PSP[0x7280] == 0x98 && WRITE_COUNT == setrr_writes, 1423)
        println("Persisted 516-byte RENAMED.DAT AH=24h: production SETRNDREC maps EXTENT=2/NR=0,1,2 to RR=256,257,258; AH=21h returns A1 B2/C3 D4 without cursor advance; AH=14h advances twice then EOF; RR/FCB/DTA guards and no-write count passed")
        // Use the production SETRNDREC result as the caller FCB for AH=22h.
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x58FF), 0x71); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5925), 0x72)
        const setrr_write_status = dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs })
        check(setrr_write_status == 0 && MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1424)
        var random_write_fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 37 { random_write_fcb[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i) as! isize), 0xA9); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x71FF), 0x87); std.ptr.write(PSP.as_mut_ptr().offset(0x7280), 0x98)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7200), 0xE7); std.ptr.write(PSP.as_mut_ptr().offset(0x7201), 0xF8)
        const random_write_status = dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2200, ..record_regs })
        check(random_write_status == 0 && RND_STATUS == 0, 1425)
        check(MEMORY[0x5920] == 1 && MEMORY[0x5921] == 1 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1426)
        check(MEMORY[0x590C] == random_write_fcb[12] && MEMORY[0x590D] == random_write_fcb[13] && MEMORY[0x590E] == random_write_fcb[14] && MEMORY[0x590F] == random_write_fcb[15], 1427)
        check(MEMORY[0x5920] == random_write_fcb[32] && MEMORY[0x5921] == random_write_fcb[33] && MEMORY[0x5922] == random_write_fcb[34] && MEMORY[0x5923] == random_write_fcb[35] && MEMORY[0x5924] == random_write_fcb[36], 1450)
        check(MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1428)
        check(PSP[0x71FF] == 0x87 && PSP[0x7280] == 0x98 && PSP[0x7200] == 0xE7 && PSP[0x7201] == 0xF8, 1429)
        i = 2
        while i < 128 { check(PSP[(0x7200 + i) as usize] == 0xA9, 1430); i = i + 1 }
        check(std.ptr.read(directories.offset(28)) == 4 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1431)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1432)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1433)
        read_writes = WRITE_COUNT
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 37 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5900 + i as u16) as! isize), 0); i = i + 1 }
        i = 0
        while i < 11 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x5901 + i as u16) as! isize), destination_name[i as usize]); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1434)
        check(std.ptr.read(directories.offset(28)) == 4 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1435)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 3 && fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF, 1436)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1437)
        DMA_SEG = 0; DMA_OFF = 0x7200
        std.ptr.write(PSP.as_mut_ptr().offset(0x71FF), 0x87); std.ptr.write(PSP.as_mut_ptr().offset(0x7280), 0x98)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590C), 2); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590D), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0)
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1451)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i as u16) as! isize), 0xA9); i = i + 1 }
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2100, ..record_regs }) == 0, 1438)
        check(PSP[0x7200] == 0xA1 && PSP[0x7201] == 0xB2 && MEMORY[0x5920] == 0, 1439)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 1)
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1452)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i as u16) as! isize), 0xA9); i = i + 1 }
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2100, ..record_regs }) == 0, 1442)
        check(PSP[0x7200] == 0xE7 && PSP[0x7201] == 0xF8 && MEMORY[0x5920] == 1, 1443)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 2)
        check(dispatch21_24(Intpack { ds: 0, dx: 0x5900, ax: 0x2400, ..record_regs }) == 0, 1453)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i as u16) as! isize), 0x5A); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, di: 0x7200, ax: 0x1400, ..record_regs }) == 1, 1444)
        check(MEMORY[0x5920] == 2 && PSP[0x7200] == 0x5A && PSP[0x7201] == 0x5A, 1445)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i as u16) as! isize), 0x5A); i = i + 1 }
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2100, ..record_regs }) == 1, 1446)
        check(MEMORY[0x5920] == 2 && MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1447)
        i = 0
        while i < 128 { check(PSP[(0x7200 + i as u16) as usize] == 0x5A, 1448); i = i + 1 }
        check(PSP[0x71FF] == 0x87 && PSP[0x7280] == 0x98 && MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1449)
        println("Persisted RENAMED.DAT AH=22h from production AH=24h RR=257: wrote E7 F8 without changing the FCB cursor; CLOSE preserved size 516 and chain; cache-cleared random/sequential reads retained A1 B2 at RR=256, returned E7 F8 at 257 and EOF at 258; B and guards stayed unchanged")
        check(PSP[0x7100] == 0xC3 && PSP[0x7101] == 0xD4 && PSP[0x70FF] == 0xC9 && PSP[0x7102] == 0xDA, 1395)
        i = 0
        while i < 4 { std.ptr.write(PSP.as_mut_ptr().offset((0x7300 + i) as! isize), 0x5A); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x72FF), 0xE9)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7304), 0xFA)
        check(dispatch21_27(Intpack { ds: 0, dx: 0x5900, di: 0x7300, cx: 1, ax: 0x2700, ..record_regs }) == 1, 1396)
        check(BLOCK27_STATUS == 1 && BLOCK27_ACTUAL == 0 && MEMORY[0x5920] == 2 && MEMORY[0x5921] == 2 && MEMORY[0x5922] == 1 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1397)
        i = 0
        while i < 4 { check(PSP[(0x7300 + i) as usize] == 0x5A, 1398); i = i + 1 }
        check(PSP[0x72FF] == 0xE9 && PSP[0x7304] == 0xFA && WRITE_COUNT == read_writes, 1399)
        println("Persisted 516-byte RENAMED.DAT AH=27h RR=256 RECSIZ=2: FFFDh trim returned AL=2/CX=1, A1 B2, RR=257/NR=1/EXTENT=2; safe-DMA retry used returned cursor for C3 D4, RR=258/NR=2/EXTENT=2; following EOF preserved cursor/DTA and reads made no writes")
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1399)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1454)
        check(std.ptr.read(directories.offset(28)) == 4 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(26)) == 2, 1455)
        check(fat_get(FATIMG.as_mut_ptr(), 2) == 3 && fat_get(FATIMG.as_mut_ptr(), 3) == 0xFFF, 1456)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1457)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 5)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5920), 0x31)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 0x32)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0x33)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0x34)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0x35)
        const five_file_size = dispatch21_23_memory(Intpack { ds: 0, dx: 0x5900, ax: 0x2300, ..record_regs })
        check(five_file_size == 0, 1458)
        check(MEMORY[0x5920] == 0x31 && MEMORY[0x5921] == 104 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1459)
        check(MEMORY[0x590E] == 5 && MEMORY[0x590F] == 0, 1460)
        var five_record_fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 37 { five_record_fcb[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        i = 0
        while i < 5 { std.ptr.write(PSP.as_mut_ptr().offset((0x7200 + i as u16) as! isize), (0xC1 + i) as! u8); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x71FF), 0x87)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7205), 0x98)
        DMA_SEG = 0; DMA_OFF = 0x7200
        const five_write_status = dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7200, ax: 0x2200, ..record_regs })
        check(five_write_status == 0 && RND_STATUS == 0, 1461)
        i = 0
        while i < 37 { if i != 12 && i != 13 && (i < 16 || i > 19) && i != 24 && (i < 27 || i > 30) && i != 32 { check(MEMORY[(0x5900 + i) as usize] == five_record_fcb[i as usize], 1462) }; i = i + 1 }
        // The record lies in the file's second cluster, now the last one accessed.
        check(MEMORY[0x591B] == 3 && MEMORY[0x591C] == 0 && MEMORY[0x591D] == 1 && MEMORY[0x591E] == 0, 1462)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5910] == 13 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0 && MEMORY[0x5918] == 0 && MEMORY[0x5920] == 104 && MEMORY[0x5921] == 104 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1485)
        check((MEMORY[0x5918] & 0x40) == 0 && MEMORY[0x5919] == five_record_fcb[25], 1486)
        check(MEMORY[0x590C] == 0 && MEMORY[0x590D] == 0 && MEMORY[0x5920] == 104 && MEMORY[0x5921] == 104 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1484)
        check(MEMORY[0x5910] == 13 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0, 1483)
        check(PSP[0x71FF] == 0x87 && PSP[0x7205] == 0x98, 1463)
        i = 0
        while i < 5 { check(PSP[(0x7200 + i) as usize] == (0xC1 + i) as! u8, 1464); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1465)
        check(std.ptr.read(directories.offset(28)) == 13 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(30)) == 0 && std.ptr.read(directories.offset(31)) == 0 && std.ptr.read(directories.offset(26)) == 2, 1466)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1467)
        check(std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 28)) == 7 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 29)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 30)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 31)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 26)) == 3 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 27)) == 0 && fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), 3) == 0xFFF, 1468)
        FATDRV = 0xFF; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1469)
        check(std.ptr.read(directories.offset(28)) == 13 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(30)) == 0 && std.ptr.read(directories.offset(31)) == 0 && std.ptr.read(directories.offset(26)) == 2, 1470)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 5)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 4)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 128)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i as u16) as! isize), 0x5A); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x73FF), 0xA7)
        std.ptr.write(PSP.as_mut_ptr().offset(0x7480), 0xB8)
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 0, 1471)
        check(PSP[0x7400] == 0xA1 && PSP[0x7401] == 0xB2 && PSP[0x7402] == 0xE7 && PSP[0x7403] == 0xF8, 1472)
        check(PSP[0x73FF] == 0xA7 && PSP[0x7480] == 0xB8, 1473)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 5)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 104)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i as u16) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 0, 1474)
        i = 0
        while i < 5 { check(PSP[(0x7400 + i as u16) as usize] == (0xC1 + i) as! u8, 1475); i = i + 1 }
        check(PSP[0x73FF] == 0xA7 && PSP[0x7480] == 0xB8, 1476)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921), 105)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i as u16) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 1, 1477)
        i = 0
        while i < 128 { check(PSP[(0x7400 + i as u16) as usize] == 0x5A, 1478); i = i + 1 }
        check(std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 28)) == 7 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 29)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 30)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 31)) == 0 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 26)) == 3 && std.ptr.read(DRIVE_DIRMEDIA.as_mut_ptr().offset(512 + 27)) == 0, 1479)
        check(fat_get(DRIVE_FATMEDIA.as_mut_ptr().offset(3072), 3) == 0xFFF, 1480)
        check(dispatch21_23_memory(Intpack { ds: 0, dx: 0x5900, ax: 0x2300, ..record_regs }) == 0, 1481)
        check(MEMORY[0x5920] == 105 && MEMORY[0x5921] == 105 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1482)
        println("Persisted RENAMED.DAT: AH=23h at RECSIZ=5 returned RR=104; returned open caller FCB drove AH=22h writing C1 C2 C3 C4 C5 at offset 520; production AH=10h CLOSE and cache-cleared OPEN persisted size 525, metadata and both FAT mirrors; AH=21h verified A1 B2 E7 F8 at offset 512, payload and EOF, and FILESIZE returned 105. B same-name file and FAT survived; bytes 516..519 unchecked.")
        var eof_fcb_snapshot: [u8; 37] = [0; 37]
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E), 4)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F), 0)
        check(dispatch21_23_memory(Intpack { ds: 0, dx: 0x5900, ax: 0x2300, ..record_regs }) == 0, 1487)
        i = 0
        while i < 37 { eof_fcb_snapshot[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        check(MEMORY[0x5920] == eof_fcb_snapshot[32] && MEMORY[0x5921] == 132 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1488)
        check(MEMORY[0x590E] == 4 && MEMORY[0x590F] == 0 && MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1489)
        i = 0
        while i < 37 {
            if i != 14 && i != 15 && (i < 33 || i > 36) { check(MEMORY[(0x5900 + i) as usize] == eof_fcb_snapshot[i as usize], 1490) }
            i = i + 1
        }
        const extend_before_writes = WRITE_COUNT
        const extend_before_fat_writes = FAT_WRITE_COUNT
        BLOCK28_MEMORY_CALLER = 1
        check(dispatch21_28(Intpack { ds: 0, dx: 0x5900, cx: 0, ax: 0x2800, ..record_regs }) == 0, 1491)
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0, 1492)
        check(MEMORY[0x5921] == 132 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1493)
        check(MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1494)
        i = 0
        while i < 37 {
            if i != 12 && i != 13 && (i < 16 || i > 23) && i != 24 && i != 32 {
                check(MEMORY[(0x5900 + i) as usize] == eof_fcb_snapshot[i as usize], 1495)
            }
            i = i + 1
        }
        check(MEMORY[0x590E] == 4 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 16 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0 && MEMORY[0x5918] == 0 && MEMORY[0x5919] == 2 && MEMORY[0x5920] == 4 && MEMORY[0x5921] == 132 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1525)
        check(MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1526)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1496)
        BLOCK28_MEMORY_CALLER = 0
        check(std.ptr.read(directories.offset(28)) == 16 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(30)) == 0 && std.ptr.read(directories.offset(31)) == 0, 1497)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1498)
        check(WRITE_COUNT > extend_before_writes && FAT_WRITE_COUNT > extend_before_fat_writes, 1499)
        FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1500)
        check(MEMORY[0x5910] == 16 && MEMORY[0x5911] == 2 && MEMORY[0x5912] == 0 && MEMORY[0x5913] == 0 && MEMORY[0x5918] == 0x40 && MEMORY[0x5919] == 2, 1501)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E as! isize), 4); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F as! isize), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 130); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924 as! isize), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i) as! isize), 0x5A); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x73FF as! isize), 0xA7); std.ptr.write(PSP.as_mut_ptr().offset(0x7480 as! isize), 0xB8)
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 0, 1502)
        i = 0
        while i < 4 { check(PSP[(0x7400 + i) as usize] == (0xC1 + i) as! u8, 1503); i = i + 1 }
        check(MEMORY[0x5921] == 130 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1504)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 131)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i as! u16) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 0, 1519)
        check(PSP[0x7400] == 0xC5 && MEMORY[0x5921] == 131 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0, 1520)
        check(PSP[0x73FF] == 0xA7 && PSP[0x7480] == 0xB8, 1521)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 132)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i as! u16) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 1, 1522)
        i = 0
        while i < 128 { check(PSP[(0x7400 + i) as usize] == 0x5A, 1523); i = i + 1 }
        check(MEMORY[0x5921] == 132 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x5924] == 0 && PSP[0x73FF] == 0xA7 && PSP[0x7480] == 0xB8, 1524)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E as! isize), 4); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F as! isize), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 131); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924 as! isize), 0)
        eof_fcb_snapshot = [0; 37]
        i = 0
        while i < 37 { eof_fcb_snapshot[i as usize] = MEMORY[(0x5900 + i) as usize]; i = i + 1 }
        const truncate_before_writes = WRITE_COUNT
        const truncate_before_fat_writes = FAT_WRITE_COUNT
        BLOCK28_MEMORY_CALLER = 1
        check(dispatch21_28(Intpack { ds: 0, dx: 0x5900, cx: 0, ax: 0x2800, ..record_regs }) == 0, 1505)
        check(BLOCK28_STATUS == 0 && BLOCK28_ACTUAL == 0 && MEMORY[0x590E] == 4 && MEMORY[0x590F] == 0 && MEMORY[0x5910] == 12 && MEMORY[0x5911] == 2 && MEMORY[0x5918] == 0 && MEMORY[0x5919] == 2 && MEMORY[0x5920] == 3 && MEMORY[0x5921] == 131 && MEMORY[0x5922] == 0 && MEMORY[0x5923] == 0 && MEMORY[0x590C] == 1 && MEMORY[0x590D] == 0, 1506)
        check(MEMORY[0x58FF] == 0x71 && MEMORY[0x5925] == 0x72, 1507)
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x1000, ..record_regs }) == 0, 1508)
        BLOCK28_MEMORY_CALLER = 0
        check(std.ptr.read(directories.offset(28)) == 12 && std.ptr.read(directories.offset(29)) == 2 && std.ptr.read(directories.offset(30)) == 0 && std.ptr.read(directories.offset(31)) == 0, 1509)
        check(fat_get(fat_media, 2) == 3 && fat_get(fat_media, 3) == 0xFFF && fat_get(fat_media.offset(512), 2) == 3 && fat_get(fat_media.offset(512), 3) == 0xFFF, 1510)
        check(WRITE_COUNT > truncate_before_writes && FAT_WRITE_COUNT > truncate_before_fat_writes, 1511)
        FATDRV = 0xFF; FATDIRTY0 = 0; BUFDIRTY = 0; BUFSECDRV = 0xFF
        i = 0
        while i < 3002 { std.ptr.write(FCBDATA.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        while i < 512 { std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(FATIMG.as_mut_ptr().offset(i as! isize), 0); std.ptr.write(SECTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        check(dispatch21_open(Intpack { ds: 0, dx: 0x5900, ax: 0x0F00, ..record_regs }) == 0, 1512)
        check(MEMORY[0x5910] == 12 && MEMORY[0x5911] == 2 && MEMORY[0x5918] == 0x40 && MEMORY[0x5919] == 2, 1513)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x590E as! isize), 4); std.ptr.write(MEMORY.as_mut_ptr().offset(0x590F as! isize), 0)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 130); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5922 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5923 as! isize), 0); std.ptr.write(MEMORY.as_mut_ptr().offset(0x5924 as! isize), 0)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 0, 1514)
        i = 0
        while i < 4 { check(PSP[(0x7400 + i) as usize] == (0xC1 + i) as! u8, 1515); i = i + 1 }
        check(PSP[0x7404] == 0x5A, 1516)
        std.ptr.write(MEMORY.as_mut_ptr().offset(0x5921 as! isize), 131)
        i = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x7400 + i) as! isize), 0x5A); i = i + 1 }
        DMA_SEG = 0; DMA_OFF = 0x7400
        check(dispatch21_random(Intpack { ds: 0, dx: 0x5900, es: 0, di: 0x7400, ax: 0x2100, ..record_regs }) == 1, 1517)
        i = 0
        while i < 128 { check(PSP[(0x7400 + i) as usize] == 0x5A, 1518); i = i + 1 }
        println("Persisted 525-byte RENAMED.DAT: AH=23h RECSIZ=4 returned RR=132; unchanged returned FCB drove AH=28h CX=0 to 528, then CLOSE/cache-clear OPEN verified C1-C5 and EOF. AH=28h CX=0 at RR=131 truncated to 524; CLOSE/cache-clear OPEN verified C1-C4 and exact EOF. Cursor, status, guards, both FATs, and B isolation passed; extension gap unchecked.")
        println("Persisted RENAMED.DAT AH=28h append RR=256 RECSIZ=2: DMA FFFDh returned AL=2/CX=1 and RR=257; retry at safe DMA used returned cursor, persisted 514 then 516 bytes, allocated cluster 3 in both FATs, and cache-cleared reopen verified D1 D2, appended A1 B2 C3 D4, EOF and guards")
        BLOCK28_MEMORY_CALLER = 0
        println("RENAMED.DAT AH=28h RR=256 RECSIZ=2 DMA=FFFFh on persisted 514-byte file: trimmed CX=1 preserved size and 2->3->FFFh; explicit CX=0 WRTEOF truncated to 512, retained cluster 2, freed cluster 3 in both FAT mirrors; CLOSE, cache-cleared OPEN, D1 D2 prefix, exact EOF, packed neighbors and guards passed")
        BLOCK28_MEMORY_CALLER = 0
        println("Persisted RENAMED.DAT AH=28h RR=1 RECSIZ=2: segment-end CX=1 returned AL=2/CX=0 and preserved 4 bytes; explicit CX=0 returned AL=0/CX=0 and truncated to 2; production CLOSE, both FAT mirrors, cache-cleared reopen, D1 D2 plus zero padding, EOF and guards passed")
        println("Persisted RENAMED.DAT AH=28h RECSIZ=2 CX=2 at DMA offsets FFFFh/FFFDh/FFFCh/FFFBh: AL/CX 2/0, 2/1, 2/2, 0/2; safe segment-end staging, zero-wrap guards, cursor/status, close sizes 3/3/4/4, cache-cleared explicit reopen and exact payload checks passed")
        BLOCK27_MEMORY_CALLER = 0
        println("Persisted RENAMED.DAT AH=27h exact/excess requests: RECSIZ=1 CX=3/4 and RECSIZ=3 CX=1/2 at RR=0 return exact AL=0/CX=3 or 1 and excess AL=1 with CX=3 or 1; RR bytes, NR/extent, D1 E2 F3, untouched surplus/guards and following EOF remain correct without writes")
        println("Persisted RENAMED.DAT RECSIZ=2 comparison: AH=23h reports RR=2; AH=27h RR=0 CX=3 returns AL=3/CX=2 and D1 E2 F3 00, leaves record three and guards intact, and sets RR=2/NR=2/extent=0; following EOF preserves the four-byte RR, cursor and poisoned buffer")
        println("Persisted RENAMED.DAT random reads: two AH=21h RR=0 reads return the padded D1 E2 F3 record without cursor advance; AH=27h RR=0 CX=2 returns status 3/CX=1, leaves record two and guards unchanged; subsequent AH=21h and AH=27h EOF preserve RR, cursor, DTA and media-write count")
        READBACK_OPEN = 0
        println("AH=13h then AH=16h/15h/10h: deleted A: slot 0 and freed cluster 2 were reused; AH=16h replaced the 128-byte file with an empty entry and freed both FAT copies; cache-cleared reopen reached EOF without changing the 128-byte DTA; B: same-name file stayed unchanged")
        READBACK_OPEN = 0
        println("AH=13h default-drive FCB DELETE: AX=1300h, caller fields/guards preserved, E5h entry, A: chain freed in both FAT mirrors with packed neighbors intact; B: same-name file/FAT and surrounding entries unchanged; cache-cleared A: open failed/B: open passed; repeat returned 13FFh without persistent changes")
        println("AH=17h default-drive FCB RENAME: A: source renamed despite B: same-name destination; cache-cleared metadata/payload reopen and EOF, B: and neighboring entries/FAT mirrors unchanged")
    }
}
EOF
sed -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' \
    -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' "$work/harness.and" >"$work/harness-adapted.and"
mv "$work/harness-adapted.and" "$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: production ASM routing, AH=29 wildcard status, empty and drive-only rejection, source loading, two passes, and no-output failure paths\n'
