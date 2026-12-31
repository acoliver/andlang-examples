#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
ANDLANG=${ANDLANG:-$root/andlang/target/debug/andlang}
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${ASM_HEX2BIN_WORK:-${TMPDIR:?}/dos125/asm-hex2bin-roundtrip-expression-20261227}"
mkdir -p "$work"
printf 'ASM to guest HEX2BIN host roundtrip evidence: %s\n' "$work"

# Run the real ASM source-line formatter and collect its emitted bytes.
bash "$script_dir/test-asm-driver-host.sh" >"$work/asm-driver.log"
awk '/^ASM_HEX_STREAM_BEGIN$/ { capture=1; next } /^ASM_HEX_STREAM_END$/ { capture=0 } capture { printf "%s%s", separator, $0; separator="," }' "$work/asm-driver.log" >"$work/asm-bytes"
if [[ ! -s $work/asm-bytes ]]; then
    echo 'error: ASM driver did not export its generated HEX stream' >&2
    exit 1
fi

# Keep the guest parser and conversion loop verbatim. Only DOS FCB/DTA
# operations and console output are replaced by this deterministic host shim.
awk '
    /^static mut (OUTBUF|DTA|IN_FCB|OUT_FCB|SRC_LEN|SRC_POS|SRC_PARTIAL|ADJUSTMENT|MAX_WRITTEN|ERR_FLAG|MSG_ERR|MSG_ADDR|MSG_NOFILE|MSG_DIRFUL):/ { print; next }
    /^@unchecked$/ { if (!in_fn) annotation = $0; next }
    /^fn (hexchk|getch|getbyt|reset_source|convert)\(/ {
        name=$2; sub(/\(.*/, "", name)
        keep=1; in_fn=1; print annotation; print; annotation=""; next
    }
    /^fn [[:alnum:]_]+\(/ { annotation=""; next }
    in_fn { print; if ($0 == "}") in_fn=0; next }
    /^\/\// { next }
' "$script_dir/../hex2bin/src/main.and" >"$work/harness.and"

stream=$(cat "$work/asm-bytes")
cat >>"$work/harness.and" <<EOF

static mut ASM_STREAM: [u8; 108] = [$stream, 58,48,49,48,49,48,48,48,48,48,70,69,13,10]
static mut STREAM_POS: u16 = 1
static mut CAPTURE: [u8; 32768] = [0; 32768]
static mut CAPTURE_LEN: u16 = 0
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_open(_fcb: *mut u8) -> u8 { 0 }
@unchecked
fn fcb_call(ah: u16, _fcb: *mut u8) -> u8 {
    unsafe {
        if ah == 0x14 {
            var i: u16 = 0
            while i < 1024 {
                if STREAM_POS < 108 {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), ASM_STREAM[STREAM_POS as usize])
                    STREAM_POS = STREAM_POS + 1
                } else {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0)
                }
                i = i + 1
            }
            return 3
        }
        if ah == 0x15 {
            std.ptr.write(CAPTURE.as_mut_ptr().offset(CAPTURE_LEN as! isize), std.ptr.read(DTA.as_mut_ptr()))
            CAPTURE_LEN = CAPTURE_LEN + 1
        }
        0
    }
}
@unchecked
fn print_msg(_p: *mut u8) {}

fn main() {
    unsafe {
        std.ptr.write(DTA.as_mut_ptr(), ASM_STREAM[0])
        convert()
        if ERR_FLAG != 0 || MAX_WRITTEN != 27 || CAPTURE_LEN != 27 { std.process.exit(1) }
        var i: u16 = 0
        while i < 26 {
            if CAPTURE[i as usize] != (65 + i) as! u8 { std.process.exit(2) }
            i = i + 1
        }
        if CAPTURE[26] != 90 { std.process.exit(3) }

        // The same produced records with a +0010h adjustment must land
        // at 0110h, leaving the preceding output bytes zero-filled.
        STREAM_POS = 1
        CAPTURE_LEN = 0
        MAX_WRITTEN = 0
        i = 0
        while i < 32768 { std.ptr.write(OUTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        i = 0
        SRC_POS = 0
        SRC_LEN = 0
        SRC_PARTIAL = 0
        ADJUSTMENT = 16
        ERR_FLAG = 0
        std.ptr.write(DTA.as_mut_ptr(), ASM_STREAM[0])
        convert()
        if ERR_FLAG != 0 || MAX_WRITTEN != 299 || CAPTURE_LEN != 299 { std.process.exit(4) }
        i = 0
        while i < 272 {
            if CAPTURE[i as usize] != 0 { std.process.exit(5) }
            i = i + 1
        }
        i = 0
        while i < 26 {
            if CAPTURE[(272 + i) as usize] != (65 + i) as! u8 { std.process.exit(6) }
            i = i + 1
        }
        if CAPTURE[298] != 90 { std.process.exit(7) }

        // Negative control: type 02 on the zero-count record and a
        // valid data record after it must still terminate at the count.
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(88), 50)
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(93), 58)
        STREAM_POS = 1
        CAPTURE_LEN = 0
        MAX_WRITTEN = 0
        i = 0
        while i < 32768 { std.ptr.write(OUTBUF.as_mut_ptr().offset(i as! isize), 0); i = i + 1 }
        SRC_POS = 0
        SRC_LEN = 0
        SRC_PARTIAL = 0
        ADJUSTMENT = -256
        ERR_FLAG = 0
        std.ptr.write(DTA.as_mut_ptr(), ASM_STREAM[0])
        convert()
        if ERR_FLAG != 0 || MAX_WRITTEN != 27 || CAPTURE_LEN != 27 { std.process.exit(8) }
        i = 0
        while i < 26 {
            if CAPTURE[i as usize] != (65 + i) as! u8 { std.process.exit(9) }
            i = i + 1
        }
        if CAPTURE[26] != 90 { std.process.exit(10) }

        // HEXCHK rejects a malformed data nibble instead of emitting it.
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(9), 71)
        STREAM_POS = 1
        CAPTURE_LEN = 0
        MAX_WRITTEN = 0
        SRC_POS = 0
        SRC_LEN = 0
        SRC_PARTIAL = 0
        ERR_FLAG = 0
        std.ptr.write(DTA.as_mut_ptr(), ASM_STREAM[0])
        convert()
        if ERR_FLAG == 0 || MAX_WRITTEN != 0 || CAPTURE_LEN != 0 { std.process.exit(11) }
    }
    println("PASS: generated 26+1 ASM HEX records and zero-count EOF round-trip through guest HEX2BIN parser; exact payload, +0010h offset, type-02/after-EOF and malformed-digit controls")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: ASM formatter to actual guest HEX2BIN parser host roundtrip\n'
