#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_FILE_SIZE_HOST_WORK:-${TMPDIR:?}/dos125/fcb-file-size-host-20261228}"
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
static mut FCBDATA: [u8; 44] = [0; 44]
static mut MEMORY: [u8; 65536] = [0; 65536]
static mut SIZE: u32 = 0
static mut OPEN_STATUS: u8 = 0
static mut OPEN_COUNT: u16 = 0
static mut FIND_COUNT: u16 = 0
static mut FILE_ATTR: u8 = 0
static mut DEVICE_COUNT: u16 = 0
static mut DRIVE_COUNT: u8 = 2
static mut CURRENT_DRIVE: u8 = 0
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]); i = i + 1 } }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    unsafe { var i: u16 = 0; while i < len { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 } }
}
@unchecked
fn get_current_drive() -> u8 { unsafe { CURRENT_DRIVE } }
@unchecked
fn drive_count() -> u8 { unsafe { DRIVE_COUNT } }
@unchecked
fn device_id(name: *mut u8) -> u8 {
    unsafe {
        if std.ptr.read(name) == 67 && std.ptr.read(name.offset(1)) == 79 && std.ptr.read(name.offset(2)) == 78 { DEVICE_COUNT = DEVICE_COUNT + 1; return 0xFF }
        0
    }
}
@unchecked
fn find_file_matching(_drv: u8, _name: *mut u8, attr: u8) -> u16 {
    unsafe {
        FIND_COUNT = FIND_COUNT + 1
        if FILE_ATTR == 2 && (attr & 2) == 0 { return 0xFFFF }
        if FILE_ATTR == 4 && (attr & 4) == 0 { return 0xFFFF }
        3
    }
}
@unchecked
fn open_ent(_drv: u8, fcb: *mut u8, _ent: u16) -> u8 {
    unsafe {
        OPEN_COUNT = OPEN_COUNT + 1
        if OPEN_STATUS != 0 { return OPEN_STATUS }
        var i: u16 = 0
        while i < 4 { std.ptr.write(fcb.offset((16 + i) as! isize), (SIZE >> (i * 8)) as! u8); i = i + 1 }
        0
    }
}
@unchecked
fn load_fat(_drv: u8) -> u8 { 0 }
@unchecked
fn open_device(_fcb: *mut u8, _id: u8) {}
fn fail(code: u8) { print("FAIL {code}"); std.process.exit(code as! i32) }
fn check(ok: bool, code: u8) { if !ok { fail(code) } }
fn mem_write(off: u16, value: u8) { unsafe { std.ptr.write(MEMORY.as_mut_ptr().offset(off as! isize), value) } }
fn put32(off: u16, value: u32) {
    unsafe { var i: u16 = 0; while i < 4 { mem_write(off + 16 + i, (value >> (i * 8)) as! u8); i = i + 1 } }
}
fn rr(off: u16) -> u32 {
    unsafe { (MEMORY[(off + 33) as usize] as! u32) | ((MEMORY[(off + 34) as usize] as! u32) << 8) | ((MEMORY[(off + 35) as usize] as! u32) << 16) | ((MEMORY[(off + 36) as usize] as! u32) << 24) }
}
fn run_case(ext: bool, width: u16, size: u32, expect: u32, code: u8) {
    unsafe {
        const off: u16 = 0x2000
        var i: u16 = 0
        while i < 44 { mem_write(off + i, (i * 19 + 7) as! u8); i = i + 1 }
        const f = if ext { off + 7 } else { off }
        mem_write(f, 0)
        if ext {
            mem_write(off, 0xFF)
            mem_write(off + 6, 0x16)
        }
        mem_write(f + 14, width as! u8)
        mem_write(f + 15, (width >> 8) as! u8)
        put32(f, size)
        // Existing RR, cursor and record size must not be replaced by OPEN's private FCB.
        mem_write(f + 12, 0x35)
        mem_write(f + 13, 0x12)
        mem_write(f + 32, 0xA7)
        SIZE = size
        OPEN_STATUS = 0
        const opens = OPEN_COUNT
        const r = Intpack { gs: 0, fs: 0, es: 0, ds: 0x1234, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }
        check(fcb_file_size(r) == 0, code)
        const effective_width = if width == 0 { 128 as! u16 } else { width }
        const sentinel = if ext { (43 * 19 + 7) & 0xFF } else { (36 * 19 + 7) & 0xFF }
        const expected_rr = if effective_width < 64 { expect } else { (expect & 0x00FFFFFF) | (sentinel as! u32 << 24) }
        if rr(f) != expected_rr { print("RR got {rr(f)} expected {expected_rr} width {width} size {size}"); fail(code + 1) }
        check(OPEN_COUNT == opens + 1, code + 2)
        check(MEMORY[(f + 14) as usize] == width as! u8 && MEMORY[(f + 15) as usize] == (width >> 8) as! u8, code + 3)
        check(MEMORY[(f + 12) as usize] == 0x35 && MEMORY[(f + 13) as usize] == 0x12 && MEMORY[(f + 32) as usize] == 0xA7, code + 4)
    }
}
fn run_attr_case(ext: bool, requested: u8, file_attr: u8, status: u8, code: u8) {
    unsafe {
        const off: u16 = 0x2400
        var i: u16 = 0
        while i < 44 { mem_write(off + i, (i * 11 + 9) as! u8); i = i + 1 }
        const f = if ext { off + 7 } else { off }
        mem_write(f, 0)
        if ext { mem_write(off, 0xFF); mem_write(off + 6, requested) }
        mem_write(f + 14, 128)
        mem_write(f + 15, 0)
        mem_write(f + 16, 100)
        mem_write(f + 17, 0)
        mem_write(f + 18, 0)
        mem_write(f + 19, 0)
        mem_write(f + 33, 0xD3)
        mem_write(f + 36, 0xD3)
        SIZE = 100
        FILE_ATTR = file_attr
        OPEN_STATUS = 0
        const searches = FIND_COUNT
        const r = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }
        check(fcb_file_size(r) == status, code)
        check(FIND_COUNT == searches + 1, code + 1)
        if status == 0 { check(rr(f) == 0xD3000001, code + 2) }
        else { check(MEMORY[(f + 33) as usize] == 0xD3, code + 3) }
    }
}

fn main() {
    unsafe {
        run_case(false, 0, 0, 0, 10)
        run_case(false, 0, 129, 2, 20)
        run_case(false, 1, 0xFFFFFFFF, 0xFFFFFFFF, 30)
        run_case(false, 63, 63, 1, 40)
        run_case(false, 63, 64, 2, 50)
        run_case(false, 64, 63, 1, 60)
        run_case(false, 64, 64, 1, 70)
        run_case(false, 64, 65, 2, 80)
        run_case(true, 63, 0x01020304, 0x0004186E, 90)
        run_case(true, 64, 0xFFFFFFFF, 0x04000000, 100)
        run_attr_case(false, 0, 2, 0xFF, 110)
        run_attr_case(true, 0, 2, 0xFF, 114)
        run_attr_case(true, 2, 2, 0, 118)
        run_attr_case(false, 0, 4, 0xFF, 122)
        run_attr_case(true, 4, 4, 0, 126)
        const off: u16 = 0x2000
        var i: u16 = 0
        while i < 44 { mem_write(off + i, 0xCC); i = i + 1 }
        mem_write(off, 0xFF)
        mem_write(off + 8, 67)
        mem_write(off + 9, 79)
        mem_write(off + 10, 78)
        mem_write(off + 21, 63)
        mem_write(off + 22, 0)
        mem_write(off + 40, 0xEE)
        SIZE = 0
        const before_opens = OPEN_COUNT
        const before_devices = DEVICE_COUNT
        const r = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }
        const device_status = fcb_file_size(r)
        if device_status != 0 || rr(off + 7) != 0 { print("device status {device_status} RR {rr(off + 7)}"); fail(120) }
        check(OPEN_COUNT == before_opens && DEVICE_COUNT == before_devices + 1, 121)
        check(MEMORY[(off + 8) as usize] == 67 && MEMORY[(off + 40) as usize] == 0 && MEMORY[(off + 43) as usize] == 0, 122)
        // Missing/invalid drive must return FFh without copying RR over the caller's sentinel.
        mem_write(off, 3)
        mem_write(off + 33, 0xD1)
        OPEN_STATUS = 0xFF
        const fail_r = Intpack { gs: 0, fs: 0, es: 0, ds: 0, di: 0, si: 0, bp: 0, sp: 0, bx: 0, dx: off, cx: 0, ax: 0x2300, ip: 0, cs: 0, flags: 0 }
        check(fcb_file_size(fail_r) == 0xFF && MEMORY[(off + 33) as usize] == 0xD1, 123)
        mem_write(off, 0xFF)
        mem_write(off + 6, 0)
        mem_write(off + 7, 3)
        mem_write(off + 8, 88)
        mem_write(off + 40, 0xCC)
        const invalid_status = fcb_file_size(fail_r)
        if invalid_status != 0xFF || MEMORY[(off + 40) as usize] != 0xCC { print("invalid drive status {invalid_status} RR {MEMORY[(off + 40) as usize]}"); fail(124) }
        print("PASS: extracted AH=23h FILESIZE handles empty/partial records, 63/64 widths, 32-bit sizes, FCB variants, device/missing-file status and caller preservation")
    }
}
EOF

extract_functions "$kernel_source" fcb_file_size fcb_stage_in fcb_drive fcb_open_matching fcb_open | sed -e 's/std\.x86\.far_copy_from_seg(/far_copy_from_seg(/g' -e 's/std\.x86\.far_copy_to_seg(/far_copy_to_seg(/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
