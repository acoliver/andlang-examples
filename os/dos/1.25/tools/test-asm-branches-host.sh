#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch=${TMPDIR:-$root/.andlang-tmp}/dos125
work="${ASM_BRANCHES_HOST_WORK:-$scratch/asm-branches-host-expression-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM branch host evidence: %s\n' "$work"
source="$script_dir/../asm/src/main.and"

extract_function() {
    local name="$1"
    awk -v name="$name" '
        index($0, "fn " name "(") { copying=1 }
        copying { print; opens += gsub(/\{/, "{"); closes += gsub(/\}/, "}") }
        copying && opens > 0 && opens == closes { exit }
    ' "$source" >>"$work/harness.and"
}

sed -n '/^copy struct Operand {/,/^}/p; /^static mut OP1: Operand/p' "$source" >"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
static mut TOKBUF: [u8; 32] = [0; 32]
static mut TLEN: u16 = 0
static mut LC: u16 = 0
static mut PASS: u16 = 2
static mut EXPR_UNDEFINED: u8 = 0
static mut EXPR_FORWARD: u8 = 0
static mut ERR_RANGE: [u8; 16] = [0; 16]
static mut ERR_RANGE_FORWARD: [u8; 32] = [0; 32]
static mut ERROR_COUNT: u16 = 0
static mut OUTPUT: [u8; 8] = [0; 8]
static mut OUT_POS: u16 = 0
static mut ERR_OP: [u8; 16] = [0; 16]
static mut PARSE_OK: bool = true

@unchecked
fn rd(p: *mut u8, index: isize) -> u8 {
    unsafe { std.ptr.read(p.offset(index)) }
}

@unchecked
fn wr(p: *mut u8, index: isize, value: u8) {
    unsafe { std.ptr.write(p.offset(index), value) }
}

@unchecked
fn emit_byte(value: u8) {
    unsafe {
        std.ptr.write(OUTPUT.as_mut_ptr().offset(OUT_POS as! isize), value)
        OUT_POS = OUT_POS + 1
        LC = LC + 1
    }
}

@unchecked
fn report_error(_message: *mut u8) {
    unsafe { ERROR_COUNT = ERROR_COUNT + 1 }
}

@unchecked
fn parse_one() -> bool { unsafe { PARSE_OK } }

@unchecked
fn report_op_error() { unsafe { report_error(ERR_OP.as_mut_ptr()) } }

EOF

awk '/^static mut MNEMONIC_TABLE:/ { copying=1 } copying { print } copying && /^\]$/ { exit }' "$source" >>"$work/harness.and"
for name in token_is mnemonic_id emit_rel8 do_rel8; do
    extract_function "$name"
done

cat >>"$work/harness.and" <<'EOF'

fn check_mnemonic(text: *mut u8, length: u16, expected: u16, failure: u8) {
    unsafe {
        var i: u16 = 0
        while i < length {
            std.ptr.write(TOKBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(text.offset(i as! isize)))
            i = i + 1
        }
        TLEN = length
        if mnemonic_id() != expected { std.process.exit(failure as! i32) }
    }
}

fn check_rel8(target: u16, lc: u16, expected: u8, expected_errors: u16, failure: u8) {
    unsafe {
        LC = lc
        ERROR_COUNT = 0
        OUT_POS = 0
        emit_rel8(target, 0x70)
        if OUT_POS != 1 || std.ptr.read(OUTPUT.as_mut_ptr()) != expected || ERROR_COUNT != expected_errors {
            std.process.exit(failure as! i32)
        }
    }
}

fn check_jp(target: u16, lc: u16, displacement: u8, expected_errors: u16, failure: u8) {
    unsafe {
        LC = lc
        var operand = OP1
        operand.kind = 4
        operand.value = target
        OP1 = operand
        ERROR_COUNT = 0
        OUT_POS = 0
        do_rel8(0xEB)
        if OUT_POS != 2 || std.ptr.read(OUTPUT.as_mut_ptr()) != 0xEB ||
            std.ptr.read(OUTPUT.as_mut_ptr().offset(1)) != displacement || ERROR_COUNT != expected_errors {
            std.process.exit(failure as! i32)
        }
    }
}

fn main() {
    check_mnemonic("JMPS".as_ptr() as *mut u8, 4, 116, 1)
    check_mnemonic("JP".as_ptr() as *mut u8, 2, 116, 2)
    check_mnemonic("JPE".as_ptr() as *mut u8, 3, 110, 3)
    check_mnemonic("JNC".as_ptr() as *mut u8, 3, 103, 4)
    check_mnemonic("JMPSX".as_ptr() as *mut u8, 5, 0, 5)
    check_mnemonic("JMPSS".as_ptr() as *mut u8, 5, 0, 6)
    check_rel8(0x0105, 0x0100, 4, 0, 7)
    check_rel8(0x0081, 0x0100, 0x80, 0, 8)
    check_rel8(0x0082, 0x0100, 0x81, 0, 9)
    check_rel8(0x0180, 0x0100, 0x7f, 0, 10)
    check_rel8(0x0181, 0x0100, 0x80, 1, 11)
    check_rel8(0x0080, 0x0100, 0x7f, 1, 12)
    check_jp(0x0105, 0x0100, 3, 0, 13)
    check_jp(0x0182, 0x0100, 0x80, 1, 14)
    check_jp(0x0000, 0xFFFE, 0, 0, 15)
    check_jp(0xFFFF, 0x0000, 0xFD, 0, 16)
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'Guest ASM mnemonic lookup and rel8 host test passed\n'
