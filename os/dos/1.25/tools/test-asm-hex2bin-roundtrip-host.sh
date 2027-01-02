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

# Keep the guest parser and conversion loop verbatim. Only the DOS call that
# reads the file and the write to the output segment are replaced by this shim.
awk '
    /^const (BUFSIZ|FCB):/ { print; next }
    /^(enum Stop|struct Input|struct Output) / { print; next }
    /^static mut BUFFER:/ { print; next }
    /^@unchecked$/ { if (!in_item) annotation = $0; next }
    /^(fn (hex_digit|convert_record)\(|impl Input )/ {
        in_item=1; if (annotation != "") print annotation; print; annotation=""; next
    }
    /^fn [[:alnum:]_]+\(/ { annotation=""; next }
    in_item { print; if ($0 == "}") in_item=0; next }
' "$script_dir/../hex2bin/src/main.and" >"$work/harness.and"

stream=$(cat "$work/asm-bytes")
cat >>"$work/harness.and" <<EOF

// The ASM output, then a data record that only a missed end would reach.
static mut ASM_STREAM: [u8; 108] = [$stream, 58,48,49,48,49,48,48,48,48,48,70,69,13,10]
static mut STREAM_POS: u16 = 0
static mut CAPTURE: [u8; 32768] = [0; 32768]
@unchecked
fn dos(_ah: u8, _cx: u16, _dx: u16) -> u8 {
    unsafe {
        if STREAM_POS >= 108 { return 1 }
        var i: u16 = 0
        while i < 1024 {
            var b: u8 = 0
            if STREAM_POS < 108 {
                b = ASM_STREAM[STREAM_POS as usize]
                STREAM_POS = STREAM_POS + 1
            }
            std.ptr.write(BUFFER.as_mut_ptr().offset(i as! isize), b)
            i = i + 1
        }
        0
    }
}
fn put_byte(_segment: u16, position: u16, value: u8) {
    unsafe { std.ptr.write(CAPTURE.as_mut_ptr().offset(position as! isize), value) }
}
fn same(a: Stop, b: Stop) -> bool {
    match a {
        .BadHex => b is .BadHex,
        .BadAddress => b is .BadAddress,
        .End => b is .End,
    }
}
// Zeros before "start", then as much of A to Z and Z as fits in the length.
@unchecked
fn check(adjustment: u16, size: u16, stop: Stop, length: u16, start: u16, code: i32) {
    unsafe {
        var i: u16 = 0
        while i < 32768 {
            std.ptr.write(CAPTURE.as_mut_ptr().offset(i as! isize), 0)
            i = i + 1
        }
        STREAM_POS = 0
        var input = Input { next: 0, stop: Stop.BadHex }
        var output = Output { segment: 0, size: size, length: 0 }
        while convert_record(mut input, mut output, adjustment) {}
        if !same(input.stop, stop) || output.length != length { std.process.exit(code) }
        i = 0
        while i < length {
            var want: u8 = 0
            if i >= start { want = (if i - start == 26 { 90 } else { 65 + i - start }) as! u8 }
            if CAPTURE[i as usize] != want { std.process.exit(code + 1) }
            i = i + 1
        }
        if CAPTURE[length as usize] != 0 { std.process.exit(code + 2) }
    }
}

fn main() {
    unsafe {
        check(0xFF00, 32767, Stop.End, 27, 0, 10)
        // +0010h loads at 0110h and leaves zeros before it.
        check(16, 32767, Stop.End, 299, 272, 20)
        // The segment size ends the output. What fitted stays.
        check(0xFF00, 10, Stop.BadAddress, 10, 0, 30)
        // A zero count ends the input even with type 02 and more data after it.
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(88), 50)
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(93), 58)
        check(0xFF00, 32767, Stop.End, 27, 0, 40)
        // G is not a hexadecimal digit.
        std.ptr.write(ASM_STREAM.as_mut_ptr().offset(9), 71)
        check(0xFF00, 32767, Stop.BadHex, 0, 0, 50)
    }
    println("PASS: generated 26+1 ASM HEX records and zero-count EOF round-trip through guest HEX2BIN parser; exact payload, +0010h offset, segment limit, type-02/after-EOF and malformed-digit controls")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: ASM formatter to actual guest HEX2BIN parser host roundtrip\n'
