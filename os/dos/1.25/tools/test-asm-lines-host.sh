#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch=${ASM_LINES_HOST_WORK:-${TMPDIR:-$root/.andlang-tmp}/dos125/asm-lines-host}
mkdir -p "$scratch"
work="${ASM_LINES_HOST_RUN:-$scratch/run-20261227}"
mkdir -p "$work"
: >"$work/harness.and"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'ASM line host harness: %s\n' "$work"
source="$script_dir/../asm/src/main.and"

extract_lines() {
    sed -n "$1" "$source" >>"$work/harness.and"
}

extract_function() {
    local name="$1"
    awk -v name="$name" '
        !copying && $0 ~ "^fn " name "\\(" { copying=1 }
        copying {
            print
            depth += gsub(/\{/, "{")
            depth -= gsub(/\}/, "}")
            if (depth == 0) exit
        }
    ' "$source" >>"$work/harness.and"
    printf '\n' >>"$work/harness.and"
}

# Compile the guest's own state, tokenizer, operand parser, symbol table,
# expression parser and branch encoders. Replace only console diagnostics.
awk '/^\/\/ Buffers and FCBs\./ { copying=1 } copying && /^(@unchecked|fn )/ { exit } copying { print }' "$source" >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'
static mut ERROR_COUNT: u16 = 0
static mut NLEN: u16 = 0
static mut NUM_ERROR: u8 = 0
static mut SYM_FOUND: u8 = 0
static mut OUTPUT: [u8; 32] = [0; 32]
static mut OUT_POS: u16 = 0

@unchecked
fn report_error(_message: *mut u8) {
    unsafe { ERROR_COUNT = ERROR_COUNT + 1 }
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
fn emit_word(value: u16) {
    emit_byte((value & 0xFF) as! u8)
    emit_byte((value >> 8) as! u8)
}

EOF

awk '/^static mut MNEMONIC_TABLE:/ { copying=1 } copying { print } copying && /^\]$/ { exit }' "$source" >>"$work/harness.and"
for name in report_syntax_error report_op_error rd wr upper is_ws is_alpha is_digit hex_digit_val div16 mul16 skip_ws at_eol peek_ch read_ident tok_eq2 tok_eq3 tok_eq4 tok_eq5 tok_eq6 tok_eq7 tok_eq8 mnemonic_id register_id reg8_id reg16_id seg_id base_reg_id find_sym symbol_is_forward add_sym parse_number parse_factor parse_term parse_expr expect_comma parse_operand copy_op1 parse_one emit_rel8 do_rel8; do
    extract_function "$name"
done

cat >>"$work/harness.and" <<'EOF'
fn check(value: bool, code: u8) {
    if !value { std.process.exit(code as! i32) }
}

fn set_line(text: *mut u8, len: u16) {
    unsafe {
        var i: u16 = 0
        while i < len {
            std.ptr.write(LINEBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(text.offset(i as! isize)))
            i = i + 1
        }
        LINE_LEN = len
        P = 0
        EXPR_OK = 1
    }
}

fn assemble_branch(text: *mut u8, len: u16, expected_start: u16, expected_opcode: u8, expected_disp: u8, expected_errors: u16, code: u8, conditional: bool) {
    unsafe {
        set_line(text, len)
        check(read_ident() > 0, code)
        check(if conditional { mnemonic_id() == 110 } else { mnemonic_id() == 116 }, code + 1)
        skip_ws()
        LC = expected_start
        LINE_BYTES_LEN = 0
        OUT_POS = 0
        ERROR_COUNT = 0
        do_rel8(if conditional { expected_opcode } else { 0xEB })
        check(ERROR_COUNT == expected_errors, code + 2)
        check(OP1_KIND == 4, code + 3)
        check(OUT_POS == 2, code + 4)
        check(std.ptr.read(OUTPUT.as_mut_ptr()) == expected_opcode, code + 5)
        check(std.ptr.read(OUTPUT.as_mut_ptr().offset(1)) == expected_disp, code + 6)
    }
}

fn main() {
    unsafe {
        PASS = 1
        SYM_CNT = 0
        ERROR_COUNT = 0
        add_sym("FWD".as_ptr() as *mut u8, 3, 0x0102)
        add_sym("BWD".as_ptr() as *mut u8, 3, 0x0100)
        add_sym("FAR".as_ptr() as *mut u8, 3, 0x0182)
        check(ERROR_COUNT == 0, 1)
        PASS = 2
        check(find_sym("FWD".as_ptr() as *mut u8, 3) == 0x0102, 2)
        check(find_sym("BWD".as_ptr() as *mut u8, 3) == 0x0100, 3)
    }
    assemble_branch("JP FWD".as_ptr() as *mut u8, 6, 0x0100, 0xEB, 0x00, 0, 10, false)
    assemble_branch("JP BWD".as_ptr() as *mut u8, 6, 0x0102, 0xEB, 0xFC, 0, 20, false)
    assemble_branch("JMPS FWD".as_ptr() as *mut u8, 9, 0x0100, 0xEB, 0x00, 0, 30, false)
    assemble_branch("JMPS BWD".as_ptr() as *mut u8, 9, 0x0102, 0xEB, 0xFC, 0, 40, false)
    assemble_branch("JPE FWD".as_ptr() as *mut u8, 7, 0x0100, 0x7A, 0x00, 0, 50, true)
    assemble_branch("JPE BWD".as_ptr() as *mut u8, 7, 0x0102, 0x7A, 0xFC, 0, 60, true)

    // Negative controls exercise lookup boundaries and the actual parser's
    // rejection of an unknown target and an out-of-range short branch.
    unsafe {
        set_line("JMPSX FWD".as_ptr() as *mut u8, 10)
        check(read_ident() == 5 && mnemonic_id() == 0, 70)
        set_line("JP MISSING".as_ptr() as *mut u8, 10)
        check(read_ident() == 2 && mnemonic_id() == 116, 71)
        skip_ws()
        check(parse_one(), 72)
        check(EXPR_OK == 0 && ERROR_COUNT > 0, 73)
        PASS = 2
    }
    assemble_branch("JP FAR".as_ptr() as *mut u8, 6, 0x0100, 0xEB, 0x80, 1, 80, false)
    unsafe { check(ERROR_COUNT == 1, 87) }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: guest operand parser, symbol resolution, forward/backward JP/JMPS/JPE bytes and negative controls\n'
