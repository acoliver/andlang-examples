#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch="${TMPDIR:-$root/.andlang-tmp}/dos125"
work="${ASM_SOURCE_LOAD_HOST_WORK:-$scratch/asm-source-load-host-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM source loader host evidence: %s\n' "$work"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"

cat >"$work/harness.and" <<'EOF'
static mut SRCBUF: [u8; 28672] = [0; 28672]
static mut DTA: [u8; 1024] = [0; 1024]
static mut IN_FCB: [u8; 37] = [0; 37]
static mut SRC_LEN: u16 = 0
static mut SRC_CACHE_BASE: u16 = 0xFFFF
static mut LOAD_ERROR: u8 = 0
static mut INPUT: [u8; 28673] = [0; 28673]
static mut INPUT_LEN: u16 = 0
static mut INPUT_POS: u16 = 0
// Bytes the directory size counts beyond the end of the cluster chain.
static mut MISSING: u16 = 0
static mut FAIL_AT: u16 = 0xFFFF
static mut FAIL_STATUS: u8 = 0xFF
static mut READS: u16 = 0
static mut CLOSES: u16 = 0
static mut OPENS: u16 = 0
static mut OPEN_STATUS: u8 = 0
static mut CLOSE_STATUS: u8 = 0

@unchecked
fn rd(p: *mut u8, index: isize) -> u8 { unsafe { std.ptr.read(p.offset(index)) } }
@unchecked
fn wr(p: *mut u8, index: isize, value: u8) { unsafe { std.ptr.write(p.offset(index), value) } }
// The guest keeps its source in the 64 KB above DS; the host keeps it in SRCBUF.
// The one far read is of the PSP word holding the top of memory.
@unchecked
fn asm_far_from_seg(_seg: u16, _offset: u16, dst: *mut u8, _count: u16) {
    unsafe {
        std.ptr.write(dst, 0)
        std.ptr.write(dst.offset(1), 0xA0)
    }
}
@unchecked
fn asm_far_to_seg(_seg: u16, offset: u16, src: *mut u8, count: u16) {
    unsafe {
        var i: u16 = 0
        while i < count {
            std.ptr.write(SRCBUF.as_mut_ptr().offset((offset + i) as! isize), std.ptr.read(src.offset(i as! isize)))
            i = i + 1
        }
    }
}
fn reset_source(_fcb: *mut u8, _reclen: u16) {}
fn fcb_open(_fcb: *mut u8) -> u8 { unsafe { OPENS = OPENS + 1; std.ptr.write(IN_FCB.as_mut_ptr().offset(16) as *mut u32, (INPUT_LEN + MISSING) as u32); OPEN_STATUS } }
fn set_dta(_p: *mut u8) {}
fn fcb_call(ah: u16, _fcb: *mut u8) -> u8 {
    unsafe {
        if ah == 0x10 { CLOSES = CLOSES + 1; return CLOSE_STATUS }
        if ah != 0x14 { return 0xFF }
        if READS == FAIL_AT { READS = READS + 1; return FAIL_STATUS }
        READS = READS + 1
        if INPUT_POS >= INPUT_LEN { return 1 }
        var count: u16 = 0
        while count < 512 {
            if INPUT_POS + count < INPUT_LEN {
                std.ptr.write(DTA.as_mut_ptr().offset(count as! isize), INPUT[(INPUT_POS + count) as usize])
            } else {
                std.ptr.write(DTA.as_mut_ptr().offset(count as! isize), 0)
            }
            count = count + 1
        }
        const remaining = INPUT_LEN - INPUT_POS
        if remaining >= 512 {
            INPUT_POS = INPUT_POS + 512
            0
        } else {
            INPUT_POS = INPUT_LEN
            3
        }
    }
}
EOF
awk '
    /^fn load_source\(\) -> bool \{/ { copying=1 }
    copying { print; opens += gsub(/\{/, "{"); closes += gsub(/\}/, "}") }
    copying && opens > 0 && opens == closes { exit }
' "$source" | sed -e 's/std.x86.get_ds()/(0 as u16)/g' -e 's/std.x86.far_copy_from_seg(/asm_far_from_seg(/g' \
    -e 's/std.x86.far_copy_to_seg(/asm_far_to_seg(/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

fn reset_input(len: u16, fail_at: u16) {
    unsafe {
        INPUT_LEN = len
        INPUT_POS = 0
        FAIL_AT = fail_at
        FAIL_STATUS = 0xFF
        READS = 0
        CLOSES = 0
        OPENS = 0
        OPEN_STATUS = 0
        CLOSE_STATUS = 0
        MISSING = 0
        SRC_LEN = 0
        LOAD_ERROR = 0
        var i: u16 = 0
        while i < len {
            std.ptr.write(INPUT.as_mut_ptr().offset(i as! isize), 65)
            i = i + 1
        }
    }
}

fn assert_ok(len: u16, code: u8) {
    unsafe {
        reset_input(len, 0xFFFF)
        if !load_source() || LOAD_ERROR != 0 || SRC_LEN != len || CLOSES != 1 { std.process.exit(code as! i32) }
        var i: u16 = 0
        while i < len {
            if SRCBUF[i as usize] != INPUT[i as usize] { std.process.exit((code + 1) as! i32) }
            i = i + 1
        }
    }
}

fn main() {
    unsafe {
        reset_input(100, 0xFFFF)
        OPEN_STATUS = 1
        if load_source() || OPENS != 1 || READS != 0 || CLOSES != 0 { std.process.exit(8) }
        assert_ok(28671, 1)
        reset_input(28672, 0xFFFF)
        if !load_source() || LOAD_ERROR != 1 || SRC_LEN != 28671 || CLOSES != 1 { std.process.exit(3) }
        reset_input(1400, 0xFFFF)
        std.ptr.write(INPUT.as_mut_ptr().offset(127), 13)
        std.ptr.write(INPUT.as_mut_ptr().offset(128), 10)
        std.ptr.write(INPUT.as_mut_ptr().offset(255), 13)
        std.ptr.write(INPUT.as_mut_ptr().offset(256), 10)
        if !load_source() || LOAD_ERROR != 0 || SRC_LEN != 1400 || SRCBUF[127] != 13 || SRCBUF[128] != 10 || SRCBUF[255] != 13 || SRCBUF[256] != 10 { std.process.exit(4) }
        reset_input(1200, 0xFFFF)
        std.ptr.write(INPUT.as_mut_ptr().offset(1199), 26)
        if !load_source() || LOAD_ERROR != 0 || SRC_LEN != 1199 { std.process.exit(5) }
        reset_input(1500, 1)
        if !load_source() || LOAD_ERROR != 2 || SRC_LEN != 512 || CLOSES != 1 { std.process.exit(6) }
        reset_input(1500, 0)
        FAIL_STATUS = 2
        if !load_source() || LOAD_ERROR != 2 || SRC_LEN != 0 || CLOSES != 1 { std.process.exit(7) }
        reset_input(1400, 0xFFFF)
        CLOSE_STATUS = 1
        if !load_source() || LOAD_ERROR != 2 || SRC_LEN != 1400 || CLOSES != 1 { std.process.exit(9) }
        assert_ok(1024, 10)
        reset_input(1024, 0xFFFF)
        MISSING = 376
        if !load_source() || LOAD_ERROR != 2 || SRC_LEN != 1024 || CLOSES != 1 { std.process.exit(12) }
    }
    println("Guest ASM source loader host test passed")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
