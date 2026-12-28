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

cat >"$work/harness.and" <<'EOF'
static mut DISK: [u8; 1024] = [0; 1024]
static mut DTA: [u8; 128] = [0; 128]
static mut DTASTAGE: [u8; 2048] = [0; 2048]
static mut SECTBUF: [u8; 512] = [0; 512]
static mut FILE_SIZE: u32 = 261
static mut OPEN_COUNT: u8 = 0
@unchecked
fn fcb_read_seq_piece(_drv: u8, fcb: *mut u8, dta: *mut u8, piece_off: u16, recsize: u16, piece_len: u16) -> u8 {
    unsafe {
        const rr = (std.ptr.read(fcb.offset(12)) as! u32) * 128 + std.ptr.read(fcb.offset(32)) as! u32
        const pos = rr * recsize as u32 + piece_off as u32
        if pos >= FILE_SIZE { return 1 }
        var i: u16 = 0
        while i < piece_len {
            if pos + i as u32 < FILE_SIZE {
                std.ptr.write(dta.offset(i as! isize), DISK[(pos + i as u32) as usize])
            } else {
                std.ptr.write(dta.offset(i as! isize), 0)
            }
            i = i + 1
        }
        if pos + piece_len as u32 > FILE_SIZE { 3 } else { 0 }
    }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, size: u16) {
    unsafe { var i: u16 = 0; while i < size { std.ptr.write(DTA.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))); i = i + 1 } }
}
fn fail(code: u8) { print("FCB random read failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn main() {
    unsafe {
        var i: u16 = 0
        while i < 261 { std.ptr.write(DISK.as_mut_ptr().offset(i as! isize), ((i * 7 + 3) % 251) as! u8); i = i + 1 }
        var fcb: [u8; 37] = [0; 37]
        fcb[14] = 2
        fcb[16] = 5
        fcb[17] = 1
        fcb[33] = 127
        fcb[34] = 0
        std.ptr.write(DTA.as_mut_ptr(), 0xCC)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 1)
        check(DTA[0] == DISK[254] && DTA[1] == DISK[255], 2)
        check(fcb[33] == 127 && fcb[34] == 0 && fcb[32] == 127 && fcb[12] == 0, 3)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 13)
        check(DTA[0] == DISK[254] && DTA[1] == DISK[255] && fcb[33] == 127, 14)
        fcb[33] = 128
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0) == 0, 4)
        check(DTA[0] == DISK[256] && DTA[1] == DISK[257], 5)
        check(fcb[33] == 128 && fcb[32] == 0 && fcb[12] == 1, 6)
        fcb[14] = 0
        fcb[15] = 0
        fcb[16] = 5
        fcb[17] = 1
        fcb[33] = 2
        fcb[34] = 0
        i = 0
        while i < 128 { std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0xCC); i = i + 1 }
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0) == 3, 7)
        i = 0
        while i < 5 { check(DTA[i as usize] == DISK[256 + i as usize], 8); i = i + 1 }
        while i < 128 { check(DTA[i as usize] == 0, 9); i = i + 1 }
        check(fcb[14] == 128 && fcb[15] == 0 && fcb[33] == 2 && fcb[32] == 2, 10)
        fcb[33] = 3
        std.ptr.write(DTA.as_mut_ptr(), 0xCC)
        check(fcb_read_random_far(0, fcb.as_mut_ptr(), 0, 0) == 1, 11)
        check(DTA[0] == 0xCC && fcb[33] == 3 && fcb[32] == 3, 12)
        // The helper is the production function called by the AH=21h RND_FN arm.
        print("PASS: AH=21h single random read preserves RR, carries NR at 127/128, pads partial records, and preserves DTA/RR at EOF")
    }
}
EOF

extract_functions "$kernel_source" fcb_read_random_far fcb_read_random_piece fcb_store_rr fcb_fit_count fcb_fit_trims fcb_piece_out | sed -e 's/std.x86.far_copy_to_seg(/far_copy_to_seg(/g' -e 's/DTASTAGE.as_ptr()/DTASTAGE.as_mut_ptr()/g' >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
