#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_SET_RANDOM_RECORD_HOST_WORK:-${TMPDIR:?}/dos125/fcb-set-random-record-host-20261228}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"

awk '
    /^fn fcb_set_random_record\(/ { keep = 1 }
    keep {
        line = $0
        depth += gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
        print
        if (depth == 0) exit
    }
' "$kernel_source" >"$work/production.and"

cat >"$work/harness.and" <<'EOF'
fn fail(code: u8) { print("FCB SETRNDREC failure {code}"); std.process.exit(code as! i32) }
fn check(value: bool, code: u8) { if !value { fail(code) } }
fn put_word(fcb: *mut u8, offset: u16, value: u16) {
    unsafe {
        std.ptr.write(fcb.offset(offset as! isize), value as! u8)
        std.ptr.write(fcb.offset((offset + 1) as! isize), (value >> 8) as! u8)
    }
}
fn get_u32(fcb: *mut u8, offset: u16) -> u32 {
    unsafe {
        (std.ptr.read(fcb.offset(offset as! isize)) as! u32)
            | ((std.ptr.read(fcb.offset((offset + 1) as! isize)) as! u32) << 8)
            | ((std.ptr.read(fcb.offset((offset + 2) as! isize)) as! u32) << 16)
    }
}
fn record_for(extent: u16, nr: u8) -> u32 { extent as! u32 * 128 + nr as! u32 }
fn run_case(base: *mut u8, extended: bool, extent: u16, nr: u8, recsize: u16, sentinel: u8, code: u8) {
    unsafe {
        var i: u16 = 0
        while i < 44 { std.ptr.write(base.offset(i as! isize), (i * 13 + 0x51) as! u8); i = i + 1 }
        const fcb = if extended { base.offset(7) } else { base }
        put_word(fcb, 12, extent)
        put_word(fcb, 14, recsize)
        std.ptr.write(fcb.offset(32), nr)
        std.ptr.write(fcb.offset(33), 0xA5)
        std.ptr.write(fcb.offset(34), 0x5A)
        std.ptr.write(fcb.offset(35), 0xC3)
        std.ptr.write(fcb.offset(36), sentinel)
        var before: [u8; 44] = [0; 44]
        i = 0
        while i < 44 { before[i as usize] = std.ptr.read(base.offset(i as! isize)); i = i + 1 }
        fcb_set_random_record(fcb)
        const record = record_for(extent, nr)
        check(get_u32(fcb, 33) == record, code)
        i = 0
        while i < 44 {
            const absolute = i as! u16
            const base_offset = if extended { 7 as! u16 } else { 0 as! u16 }
            const limit = if extended { 44 as! u16 } else { 37 as! u16 }
            var relative: u16 = 0
            if absolute >= base_offset { relative = absolute - base_offset }
            const inside = absolute >= base_offset && absolute < limit
            const is_rr = inside && relative >= 33 && relative <= 36
            if !is_rr { check(std.ptr.read(base.offset(i as! isize)) == before[i as usize], code + 1) }
            i = i + 1
        }
        check(std.ptr.read(fcb.offset(33)) == record as! u8, code + 2)
        check(std.ptr.read(fcb.offset(34)) == (record >> 8) as! u8, code + 3)
        check(std.ptr.read(fcb.offset(35)) == (record >> 16) as! u8, code + 4)
        if recsize < 64 {
            check(std.ptr.read(fcb.offset(36)) == (record >> 24) as! u8, code + 5)
        } else {
            check(std.ptr.read(fcb.offset(36)) == sentinel, code + 6)
        }
    }
}
fn main() {
    unsafe {
        var normal: [u8; 44] = [0; 44]
        var extended: [u8; 44] = [0; 44]
        // Largest 16-bit extent and NR exercise the upper supported cursor.
        run_case(normal.as_mut_ptr(), false, 0xFFFF, 127, 63, 0xD7, 10)
        run_case(normal.as_mut_ptr(), false, 0xFFFF, 127, 64, 0xD7, 20)
        run_case(normal.as_mut_ptr(), false, 0x8123, 0x80, 127, 0xB6, 30)
        run_case(normal.as_mut_ptr(), false, 0x8123, 0xFF, 128, 0xE9, 40)
        run_case(extended.as_mut_ptr(), true, 0xFFFF, 127, 63, 0xA7, 50)
        run_case(extended.as_mut_ptr(), true, 0xFFFF, 127, 64, 0xA7, 60)
        run_case(extended.as_mut_ptr(), true, 0x8123, 0x80, 127, 0x96, 70)
        run_case(extended.as_mut_ptr(), true, 0x8123, 0xFF, 128, 0xC9, 80)
        print("PASS: production SETRNDREC conversion, 63/64 and 127/128 widths, normal/extended FCB offsets, RR3 sentinel and all other bytes preserved")
    }
}
EOF

cat "$work/production.and" "$work/harness.and" >"$work/check.and"
"$ANDLANG" build "$work/check.and" -o "$work/check"
"$work/check"
