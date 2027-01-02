#!/bin/bash
# Exercise the DOS wire values and the resident shell without a BIOS.
set -eu
cd "$(dirname "$0")/.."
: "${ANDLANG:?set ANDLANG to the host compiler}"
work=$(mktemp -d "${TMPDIR:?}/kernel-types.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export ANDLANG_CACHE_DIR="$work/cache"
sed -n '/^enum DosError {/,/^}/p; /^fn dos_error(/,/^}/p;
    /^fn error_code(/,/^}/p; /^fn abs_error(/,/^}/p;
    /^fn shell_dispatch(/,/^}/p' src/main.and >"$work/check.and"
cat >>"$work/check.and" <<'AND'
static mut DIR_CALLS: u8 = 0
static mut LOAD_CALLS: u8 = 0
fn shell_dir() { unsafe { DIR_CALLS += 1 } }
static mut PRINTED: usize = 0
fn con_out(c: u8) {
    unsafe {
        var i: usize = 0
        for expected in "Bad command or file name not found\r\n".bytes() {
            if i == PRINTED {
                if c != expected { std.process.exit(1) }
                PRINTED += 1
                return
            }
            i += 1
        }
        std.process.exit(5)
    }
}
fn load_com(name: *mut u8) -> u16 {
    unsafe {
        const expected = if LOAD_CALLS == 0 { "DIR     COM" } else { "ABCDEFGHXYZ" }
        var i: isize = 0
        for c in expected.bytes() {
            if std.ptr.read(name.offset(i)) != c { std.process.exit(2) }
            i += 1
        }
        LOAD_CALLS += 1
        if LOAD_CALLS == 2 { return 1 }
    }
    0
}

fn main() {
    // INT 25h and 26h preserve the BIOS status in AH, including unknown codes.
    var i: u16 = 0
    while i < 256 {
        var code: u16 = 12
        if i == 3 { code = 0 }
        if i == 0x31 || i == 0x80 || i == 0xAA { code = 2 }
        if i == 0x10 || i == 0x11 { code = 4 }
        if i == 0x40 { code = 6 }
        if i == 2 || i == 4 { code = 8 }
        if i == 0xCC { code = 10 }
        if abs_error(i as! u8) != i * 256 + code { std.process.exit(3) }
        i += 1
    }
    var line: [u8; 24] = [0; 24]
    var n: usize = 0
    for c in "DIR.COM ABCDEFGHI.XYZZ".bytes() {
        line[n] = c
        n += 1
    }
    shell_dispatch(line[..0])
    shell_dispatch(line[..3])
    shell_dispatch(line[..n])
    shell_dispatch(line[8..n])
    unsafe { if DIR_CALLS != 1 || LOAD_CALLS != 2 || PRINTED != 36 { std.process.exit(4) } }
}
AND
"$ANDLANG" build "$work/check.and" -o "$work/check"
"$work/check"
echo 'PASS: all 256 disk status codes and bounded resident DIR and COM names'
