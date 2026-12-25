#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/dos125-asm-driver.XXXXXXXX")
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM source-line host evidence: %s\n' "$work"
source="$script_dir/../asm/src/main.and"

awk '
    /^static mut / { if (!in_fn) print; next }
    /^@unchecked$/ { if (!in_fn) annotation = $0; next }
    /^fn [[:alnum:]_]+\(/ {
        name = $2
        sub(/\(.*/, "", name)
        if (name == "main") exit
        excluded = name == "interrupt21" || name == "con_out" || name == "print_str" ||
                   name == "print_crlf" || name == "set_dta" || name == "fcb_call" ||
                   name == "fcb_open" || name == "parse29" || name == "reset_source" ||
                   name == "hex_putc" || name == "prn_putc" || name == "hex_put_hex2" ||
                   name == "hex_put_hex4" || name == "prn_put_hex2" || name == "prn_put_hex4" ||
                   name == "write_eof" || name == "write_prn_line" ||
                   name == "seed_fcb" || name == "set_ext" || name == "load_source" ||
                   name == "create_output"
        keep = !excluded
        in_fn = 1
        if (keep) { print annotation; print $0 }
        annotation = ""
        next
    }
    in_fn {
        if (keep) print
        if ($0 == "}") in_fn = 0
        next
    }
    /^\/\// { next }
' "$source" >"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

@unchecked
fn con_out(_c: u8) {}
@unchecked
fn print_str(_p: *mut u8) {}
@unchecked
fn print_crlf() {}
@unchecked
fn prn_put_hex4(_n: u16) {}
@unchecked
fn prn_put_hex2(_n: u8) {}
@unchecked
fn prn_putc(_c: u8) {}
@unchecked
fn write_prn_line() {}

@unchecked
fn hex_putc(_c: u8) {}
@unchecked
fn hex_put_hex2(_v: u8) {}
@unchecked
fn hex_put_hex4(_v: u16) {}
fn fail(code: u8) { std.process.exit(code as! i32) }

fn main() {
    unsafe {
        const source_text = "ORG 100H\r\nJP FORWARD\r\nBACK: JMPS FORWARD\r\nJPE BACK\r\nFORWARD: DB 0AAH\r\nEND\r\n"
        var source_len: u16 = 0
        while std.ptr.read(source_text.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        var i: u16 = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(source_text.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        run_pass(1)
        if ERR_COUNT != 0 || SYM_CNT != 2 || DONE_FLAG == 0 { fail(1) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0102 { fail(2) }
        if find_sym("FORWARD".as_ptr() as *mut u8, 7) != 0x0106 { fail(3) }
        if LC != 0x0107 { fail(4) }
        REC_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0107 || REC_LEN != 7 { fail(5) }
        if std.ptr.read(REC.as_mut_ptr()) != 0xEB { fail(20) }
        if std.ptr.read(REC.as_mut_ptr().offset(1)) != 4 { fail(21) }
        if std.ptr.read(REC.as_mut_ptr().offset(2)) != 0xEB { fail(22) }
        if std.ptr.read(REC.as_mut_ptr().offset(3)) != 2 { fail(23) }
        if std.ptr.read(REC.as_mut_ptr().offset(4)) != 0x7A { fail(24) }
        if std.ptr.read(REC.as_mut_ptr().offset(5)) != 0xFC { fail(25) }
        if std.ptr.read(REC.as_mut_ptr().offset(6)) != 0xAA { fail(26) }

        const unresolved = "ORG 200H\r\nJP MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unresolved.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unresolved.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0202 { fail(7) }
        REC_LEN = 0
        run_pass(2)
        if ERR_COUNT == 0 { fail(31) }
        if LC != 0x0202 { fail(32) }
        if REC_LEN != 2 { fail(33) }
        if std.ptr.read(REC.as_mut_ptr()) != 0xEB || std.ptr.read(REC.as_mut_ptr().offset(1)) != 0xFE { fail(34) }
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'Guest ASM full source-line driver host test passed\n'
