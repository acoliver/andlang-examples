#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch="${TMPDIR:-/tmp}/dos125"
work="${ASM_HOST_WORK:-$scratch/asm-driver-host-expression-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM source-line host evidence: %s\n' "$work"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"

awk '
    /^copy struct Operand \{/ , /^}/ { print; next }
    in_table { print; if ($0 == "]") in_table = 0; next }
    /^static mut .*= \[$/ { in_table = 1 }
    /^static mut / { if (!in_fn && $3 != "ORIG_LEN:" && $3 != "LISTING_REPLAY:" && $3 != "Y_DATA_LINE:") print; next }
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
                   name == "write_prn_line" || name == "write_prn_chunk" ||
                   name == "seed_fcb" || name == "set_ext" || name == "load_source" || name == "src_byte" ||
                   name == "create_output" || name == "prepare_output_fcbs" || name == "run_output_passes"
        keep = !excluded
        in_fn = $0 !~ /\}$/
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
echo 'static mut ORIG_LEN: u16 = 0' >>"$work/harness.and"
echo 'static mut LISTING_REPLAY: u8 = 0' >>"$work/harness.and"
echo 'static mut Y_DATA_LINE: u8 = 0' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

static mut SRCBUF: [u8; 28672] = [0; 28672]
@unchecked
fn src_byte(pos: u16) -> u8 { unsafe { rd(SRCBUF.as_mut_ptr(), pos as! isize) } }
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
static mut INPUT: [u8; 2048] = [0; 2048]
static mut INPUT_LEN: u16 = 0
static mut INPUT_POS: u16 = 0
static mut READS: u16 = 0
static mut CLOSES: u16 = 0
static mut FAIL_AT: u16 = 0xFFFF
@unchecked
fn reset_source(_fcb: *mut u8, _reclen: u16) {}
@unchecked
fn fcb_open(_fcb: *mut u8) -> u8 { unsafe { std.ptr.write(IN_FCB.as_mut_ptr().offset(16) as *mut u32, INPUT_LEN as u32) }; 0 }
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_call(ah: u16, _fcb: *mut u8) -> u8 {
    unsafe {
        if ah == 0x10 { CLOSES = CLOSES + 1; return 0 }
        if ah != 0x14 { return 0xFF }
        if READS == FAIL_AT {
            READS = READS + 1
            return 0xFF
        }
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

static mut CON_CAPTURE_ACTIVE: u8 = 0
static mut CON_CAPTURE: [u8; 512] = [0; 512]
static mut CON_CAPTURE_LEN: u16 = 0
@unchecked
fn con_out(c: u8) {
    unsafe {
        if CON_CAPTURE_ACTIVE != 0 {
            std.ptr.write(CON_CAPTURE.as_mut_ptr().offset(CON_CAPTURE_LEN as! isize), c)
            CON_CAPTURE_LEN = CON_CAPTURE_LEN + 1
        }
    }
}
@unchecked
fn prn_put_hex2(v: u8) {
    prn_putc(hex_char((v >> 4) as! u16))
    prn_putc(hex_char((v & 15) as! u16))
}
@unchecked
fn prn_put_hex4(v: u16) {
    prn_put_hex2(((v >> 8) & 0xFF) as! u8)
    prn_put_hex2((v & 0xFF) as! u8)
}
static mut LISTING_CAPTURE: [u8; 8192] = [0; 8192]
static mut LISTING_LEN: u16 = 0
static mut LISTING_ACTIVE: u8 = 0
static mut ROUTE_CAPTURE_ACTIVE: u8 = 0
static mut DIAG_CAPTURE_ACTIVE: u8 = 0
static mut DIAG_CAPTURE: [u8; 256] = [0; 256]
static mut DIAG_LEN: u16 = 0
static mut DIAG_LINE_CAPTURE: [u16; 64] = [0; 64]
static mut DIAG_EVENT_COUNT: u16 = 0
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if DIAG_CAPTURE_ACTIVE != 0 {
            std.ptr.write(DIAG_LINE_CAPTURE.as_mut_ptr().offset(DIAG_EVENT_COUNT as! isize), LINE_NO)
            DIAG_EVENT_COUNT = DIAG_EVENT_COUNT + 1
            var i: u16 = 0
            while std.ptr.read(p.offset(i as! isize)) != 0 && std.ptr.read(p.offset(i as! isize)) != 36 {
                if CON_CAPTURE_ACTIVE != 0 {
                    std.ptr.write(CON_CAPTURE.as_mut_ptr().offset(CON_CAPTURE_LEN as! isize), std.ptr.read(p.offset(i as! isize)))
                    CON_CAPTURE_LEN = CON_CAPTURE_LEN + 1
                }
                std.ptr.write(DIAG_CAPTURE.as_mut_ptr().offset(DIAG_LEN as! isize), std.ptr.read(p.offset(i as! isize)))
                DIAG_LEN = DIAG_LEN + 1
                i = i + 1
            }
        }
    }
}
@unchecked
fn print_crlf() {
    unsafe {
        if DIAG_CAPTURE_ACTIVE != 0 {
            if CON_CAPTURE_ACTIVE != 0 {
                std.ptr.write(CON_CAPTURE.as_mut_ptr().offset(CON_CAPTURE_LEN as! isize), 13)
                std.ptr.write(CON_CAPTURE.as_mut_ptr().offset((CON_CAPTURE_LEN + 1) as! isize), 10)
                CON_CAPTURE_LEN = CON_CAPTURE_LEN + 2
            }
            std.ptr.write(DIAG_CAPTURE.as_mut_ptr().offset(DIAG_LEN as! isize), 13)
            std.ptr.write(DIAG_CAPTURE.as_mut_ptr().offset((DIAG_LEN + 1) as! isize), 10)
            DIAG_LEN = DIAG_LEN + 2
        }
    }
}
@unchecked
fn prn_putc(c: u8) {
    unsafe {
        if LISTING_ACTIVE != 0 && (ROUTE_CAPTURE_ACTIVE == 0 || PRN_MODE != 4 || (SYM_CONSOLE != 0 && (LISTING_REPLAY != 0 || Y_DATA_LINE == 0))) {
            std.ptr.write(LISTING_CAPTURE.as_mut_ptr().offset(LISTING_LEN as! isize), c)
            LISTING_LEN = LISTING_LEN + 1
            if ROUTE_CAPTURE_ACTIVE != 0 && PRN_MODE == 4 && SYM_CONSOLE != 0 && (LISTING_REPLAY != 0 || Y_DATA_LINE == 0) && CON_CAPTURE_ACTIVE != 0 {
                std.ptr.write(CON_CAPTURE.as_mut_ptr().offset(CON_CAPTURE_LEN as! isize), c)
                CON_CAPTURE_LEN = CON_CAPTURE_LEN + 1
            }
        }
    }
}
static mut CAPTURE: [u8; 128] = [0; 128]
static mut CAPTURE_LEN: u16 = 0
static mut CAPTURE_ADDR: [u16; 128] = [0; 128]
static mut CAPTURE_ADDR_LEN: u16 = 0
static mut CAPTURE_LOCATIONS: u8 = 0

@unchecked
fn write_prn_chunk() {
    unsafe {
        const first_chunk = LINE_BYTES_TOTAL == LINE_BYTES_LEN
        if first_chunk {
            prn_put_hex4(LINE_START)
            prn_putc(32)
        } else {
            var spaces: u16 = 0
            while spaces < 5 {
                prn_putc(32)
                spaces = spaces + 1
            }
        }
        var i: u16 = 0
        while i < LINE_BYTES_LEN {
            const b = LINE_BYTES[i as usize]
            prn_put_hex2(b)
            prn_putc(32)
            if LISTING_REPLAY == 0 {
                std.ptr.write(CAPTURE.as_mut_ptr().offset(CAPTURE_LEN as! isize), b)
                CAPTURE_LEN = CAPTURE_LEN + 1
            }
            i = i + 1
        }
        if first_chunk {
            while i < 7 {
                prn_putc(32)
                prn_putc(32)
                prn_putc(32)
                i = i + 1
            }
            prn_put_dec5(LINE_NO)
            prn_putc(32)
            var j: u16 = 0
            while j < ORIG_LEN && j < 255 {
                prn_putc(ORIGBUF[j as usize])
                j = j + 1
            }
        }
        prn_putc(13)
        prn_putc(10)
        if CAPTURE_LOCATIONS != 0 && LINE_BYTES_LEN > 0 && first_chunk && LISTING_REPLAY == 0 {
            std.ptr.write(CAPTURE_ADDR.as_mut_ptr().offset(CAPTURE_ADDR_LEN as! isize), LINE_START)
            CAPTURE_ADDR_LEN = CAPTURE_ADDR_LEN + 1
        }
        LINE_BYTES_LEN = 0
    }
}

@unchecked
fn write_prn_line() {
    unsafe {
        if ROUTE_CAPTURE_ACTIVE != 0 && PRN_MODE == 4 {
            SYM_CONSOLE = LINE_ERROR
        }
        if LINE_BYTES_LEN > 0 {
            write_prn_chunk()
        } else if LINE_BYTES_TOTAL == 0 {
            prn_put_hex4(LINE_START)
            prn_putc(32)
            var spaces: u16 = 0
            while spaces < 21 {
                prn_putc(32)
                spaces = spaces + 1
            }
            prn_put_dec5(LINE_NO)
            prn_putc(32)
            var j: u16 = 0
            while j < ORIG_LEN && j < 255 {
                prn_putc(ORIGBUF[j as usize])
                j = j + 1
            }
            prn_putc(13)
            prn_putc(10)
        }
        if ROUTE_CAPTURE_ACTIVE != 0 && PRN_MODE == 4 {
            SYM_CONSOLE = 0
        }
    }
}

static mut HEX_CAPTURE: [u8; 256] = [0; 256]
static mut HEX_CAPTURE_LEN: u16 = 0
static mut HEX_CAPTURE_ACTIVE: u8 = 0
@unchecked
fn hex_putc(c: u8) {
    unsafe {
        if HEX_CAPTURE_ACTIVE != 0 {
            std.ptr.write(HEX_CAPTURE.as_mut_ptr().offset(HEX_CAPTURE_LEN as! isize), c)
            HEX_CAPTURE_LEN = HEX_CAPTURE_LEN + 1
        }
    }
}
@unchecked
fn hex_put_hex2(v: u8) {
    hex_putc(hex_char((v >> 4) as! u16))
    hex_putc(hex_char((v & 15) as! u16))
}
@unchecked
fn hex_put_hex4(v: u16) {
    hex_put_hex2(((v >> 8) & 0xFF) as! u8)
    hex_put_hex2((v & 0xFF) as! u8)
}
fn fail(code: u8) {
    print("FAIL code={code} LC={LC} LINE_NO={LINE_NO} ERR_COUNT={ERR_COUNT} REC_LEN={REC_LEN} HEX_CAPTURE_LEN={HEX_CAPTURE_LEN} CAPTURE_LEN={CAPTURE_LEN} DIAG_LEN={DIAG_LEN} LISTING_LEN={LISTING_LEN} CAPTURE_ADDR_LEN={CAPTURE_ADDR_LEN}")
    var i: u16 = 0
    while i < CAPTURE_LEN {
        print(" {CAPTURE[i as usize]}")
        i = i + 1
    }
    println("")
    i = 0
    while i < CAPTURE_ADDR_LEN {
        print(" {CAPTURE_ADDR[i as usize]}")
        i = i + 1
    }
    println("")
    i = 0
    while i < LISTING_LEN {
        print(" L{LISTING_CAPTURE[i as usize]}")
        i = i + 1
    }
    println("")
    i = 0
    while i < CON_CAPTURE_LEN {
        print(" C{CON_CAPTURE[i as usize]}")
        i = i + 1
    }
    println("")
    std.process.exit(code as! i32)
}

fn check_forward_int(source: *mut u8, expected_vector: u16, expected_byte: u8, expected_errors: u16, code: u8) {
    unsafe {
        var source_len: u16 = 0
        while std.ptr.read(source.offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        var i: u16 = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(source.offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 2 { fail(code) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != expected_errors || LC != 2 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 1 { fail(code + 1) }
        if CAPTURE[0] != 0xCD || CAPTURE[1] != expected_byte || CAPTURE_ADDR[0] != 0 { fail(code + 2) }
        if SYM_CNT != 1 || find_sym("QZX".as_ptr() as *mut u8, 3) != expected_vector || SYM_FOUND == 0 { fail(code + 3) }
        if expected_errors == 0 {
            if DIAG_LEN != 0 { fail(code + 4) }
        } else {
            const diagnostic = "Value out of range (forward)\r\n"
            if DIAG_LEN != 30 { fail(code + 5) }
            i = 0
            while i < 30 {
                if DIAG_CAPTURE[i as usize] != std.ptr.read(diagnostic.as_ptr().offset(i as! isize)) { fail(code + 6) }
                i = i + 1
            }
        }
    }
}

fn check_equ_case(source: *mut u8, source_len: u16, name: *mut u8, name_len: u16, expected: u16, expect_symbol: bool, pass1_errors: u16, pass2_errors: u16, pass1_diag: *mut u8, pass1_diag_len: u16, pass2_diag: *mut u8, pass2_diag_len: u16, expected_bytes: u16, expected_byte: u8, code: u8) {
    unsafe {
        var i: u16 = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(source.offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != pass1_errors || DONE_FLAG == 0 || DIAG_LEN != pass1_diag_len { fail(code) }
        i = 0
        while i < pass1_diag_len {
            if DIAG_CAPTURE[i as usize] != std.ptr.read(pass1_diag.offset(i as! isize)) { fail(code + 1) }
            i = i + 1
        }
        ERR_COUNT = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != pass2_errors || DIAG_LEN != pass2_diag_len || CAPTURE_LEN != expected_bytes { fail(code + 2) }
        if expected_bytes != 0 && CAPTURE[0] != expected_byte { fail(code + 3) }
        i = 0
        while i < pass2_diag_len {
            if DIAG_CAPTURE[i as usize] != std.ptr.read(pass2_diag.offset(i as! isize)) { fail(code + 3) }
            i = i + 1
        }
        const actual = find_sym(name, name_len)
        if (SYM_FOUND != 0) != expect_symbol || (expect_symbol && actual != expected) { fail(code + 4) }
    }
}

fn test_data_fixup_errors() {
    const undefined = "Undefined label\r\n"
    const range = "Value out of range (forward)\r\n"
    const forward_last = "ORG 500H\r\nDB MISSING,FWD\r\nDB 11H\r\nFWD EQU 257\r\nEND\r\n"
    check_equ_case(forward_last.as_ptr() as *mut u8, 52, "FWD".as_ptr() as *mut u8, 3, 257, true, 0, 1, "".as_ptr() as *mut u8, 0, range.as_ptr() as *mut u8, 30, 3, 0, 180)
    if CAPTURE[0] != 0 || CAPTURE[1] != 1 || CAPTURE[2] != 0x11 { fail(181) }
    const undefined_last = "ORG 500H\r\nDB FWD,MISSING\r\nDB 11H\r\nFWD EQU 257\r\nEND\r\n"
    check_equ_case(undefined_last.as_ptr() as *mut u8, 52, "FWD".as_ptr() as *mut u8, 3, 257, true, 0, 1, "".as_ptr() as *mut u8, 0, undefined.as_ptr() as *mut u8, 17, 3, 1, 184)
    if CAPTURE[0] != 1 || CAPTURE[1] != 0 || CAPTURE[2] != 0x11 { fail(185) }
    const repeated = "ORG 500H\r\nDB MISSING,MISSING,FWD,FWD\r\nDB 11H\r\nFWD EQU 257\r\nEND\r\n"
    check_equ_case(repeated.as_ptr() as *mut u8, 64, "FWD".as_ptr() as *mut u8, 3, 257, true, 0, 1, "".as_ptr() as *mut u8, 0, range.as_ptr() as *mut u8, 30, 5, 0, 188)
    if CAPTURE[0] != 0 || CAPTURE[1] != 0 || CAPTURE[2] != 1 || CAPTURE[3] != 1 || CAPTURE[4] != 0x11 { fail(189) }
    const words = "ORG 500H\r\nDW MISSING,OTHER\r\nDW 1234H\r\nFWD EQU 257\r\nEND\r\n"
    check_equ_case(words.as_ptr() as *mut u8, 56, "FWD".as_ptr() as *mut u8, 3, 257, true, 0, 1, "".as_ptr() as *mut u8, 0, undefined.as_ptr() as *mut u8, 17, 6, 0, 192)
    if CAPTURE[0] != 0 || CAPTURE[1] != 0 || CAPTURE[2] != 0 || CAPTURE[3] != 0 || CAPTURE[4] != 0x34 || CAPTURE[5] != 0x12 { fail(193) }
    const dm = "ORG 500H\r\nDM MISSING,FWD\r\nDB 11H\r\nFWD EQU 257\r\nEND\r\n"
    check_equ_case(dm.as_ptr() as *mut u8, 52, "FWD".as_ptr() as *mut u8, 3, 257, true, 0, 1, "".as_ptr() as *mut u8, 0, range.as_ptr() as *mut u8, 30, 3, 0, 196)
    if CAPTURE[0] != 0 || CAPTURE[1] != 0x81 || CAPTURE[2] != 0x11 { fail(197) }
}

fn test_equ_forms() {
    const none = ""
    const undefined = "Undefined label\r\n"
    const duplicate = "Duplicate symbol\r\n"
    const bare = "BASE EQU 1234H\r\nEND\r\n"
    check_equ_case(bare.as_ptr() as *mut u8, 21, "BASE".as_ptr() as *mut u8, 4, 0x1234, true, 0, 0, none.as_ptr() as *mut u8, 0, none.as_ptr() as *mut u8, 0, 0, 0, 210)
    const colon = "COLON: EQU 2345H\r\nEND\r\n"
    check_equ_case(colon.as_ptr() as *mut u8, 22, "COLON".as_ptr() as *mut u8, 5, 0x2345, true, 0, 0, none.as_ptr() as *mut u8, 0, none.as_ptr() as *mut u8, 0, 0, 0, 220)
    const prior = "BASE EQU 1234H\r\nALIAS EQU BASE+1\r\nEND\r\n"
    check_equ_case(prior.as_ptr() as *mut u8, 39, "ALIAS".as_ptr() as *mut u8, 5, 0x1235, true, 0, 0, none.as_ptr() as *mut u8, 0, none.as_ptr() as *mut u8, 0, 0, 0, 230)
    const forward = "ALIAS EQU LATER\r\nLATER: DB 0\r\nEND\r\n"
    check_equ_case(forward.as_ptr() as *mut u8, 35, "ALIAS".as_ptr() as *mut u8, 5, 0, false, 1, 0, undefined.as_ptr() as *mut u8, 17, none.as_ptr() as *mut u8, 0, 1, 0, 240)
    const missing = "ALIAS EQU MISSING\r\nEND\r\n"
    check_equ_case(missing.as_ptr() as *mut u8, 24, "ALIAS".as_ptr() as *mut u8, 5, 0, false, 1, 1, undefined.as_ptr() as *mut u8, 17, undefined.as_ptr() as *mut u8, 17, 0, 0, 250)
    const duplicate_equ = "SAME EQU 1\r\nSAME EQU 2\r\nEND\r\n"
    check_equ_case(duplicate_equ.as_ptr() as *mut u8, 29, "SAME".as_ptr() as *mut u8, 4, 1, true, 1, 0, duplicate.as_ptr() as *mut u8, 18, none.as_ptr() as *mut u8, 0, 0, 0, 250)
    unsafe {
        SYM_CNT = 0
        ERR_COUNT = 0
        LINE_NO = 3
        add_sym("CODE".as_ptr() as *mut u8, 4, 0x0100)
        add_equ("CODE".as_ptr() as *mut u8, 4, 0x1234)
        find_sym("CODE".as_ptr() as *mut u8, 4)
        if ERR_COUNT != 1 || SYM_FOUND == 0 { fail(254) }
    }
}

fn test_forward_arithmetic() {
    unsafe {
        const rejected: [*mut u8; 4] = [
            "ORG 500H\r\nDW 1-FWD\r\nFWD: DB 0\r\nEND\r\n".as_ptr() as *mut u8,
            "ORG 500H\r\nDW FWD*2\r\nFWD: DB 0\r\nEND\r\n".as_ptr() as *mut u8,
            "ORG 500H\r\nDW FWD/2\r\nFWD: DB 0\r\nEND\r\n".as_ptr() as *mut u8,
            "ORG 500H\r\nDW FWD+ALT\r\nFWD: DB 0\r\nALT: DB 0\r\nEND\r\n".as_ptr() as *mut u8
        ]
        var case: u16 = 0
        while case < 4 {
            var len: u16 = 0
            while std.ptr.read(rejected[case as usize].offset(len as! isize)) != 0 { len = len + 1 }
            var i: u16 = 0
            while i < len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(rejected[case as usize].offset(i as! isize))); i = i + 1 }
            SRC_LEN = len
            ERR_COUNT = 0
            DONE_FLAG = 0
            SYM_CNT = 0
            EXPR_PAREN_DEPTH = 0
            EXPR_FORWARD_COUNT = 0
            DIAG_LEN = 0
            DIAG_CAPTURE_ACTIVE = 1
            CAPTURE_LEN = 0
            CAPTURE_ADDR_LEN = 0
            REC_LEN = 0
            LC = 0
            run_pass(1)
            if ERR_COUNT != 1 || DONE_FLAG == 0 || DIAG_LEN != 14 { fail(80 + case as! u8) }
            const syntax_diag = "Syntax error\r\n"
            i = 0
            while i < 14 { if DIAG_CAPTURE[i as usize] != std.ptr.read(syntax_diag.as_ptr().offset(i as! isize)) { fail(88 + case as! u8) }; i = i + 1 }
            ERR_COUNT = 0
            DIAG_LEN = 0
            CAPTURE_LEN = 0
            CAPTURE_ADDR_LEN = 0
            REC_LEN = 0
            CAPTURE_LOCATIONS = 1
            LC = 0
            run_pass(2)
            const expected_lc: [u16; 4] = [0x0503,0x0503,0x0503,0x0504]
            const expected_capture: [u16; 4] = [3,3,3,4]
            const expected_addresses: [u16; 4] = [2,2,2,3]
            if ERR_COUNT != 1 || DIAG_LEN != 14 || LC != expected_lc[case as usize] || CAPTURE_LEN != expected_capture[case as usize] || CAPTURE_ADDR_LEN != expected_addresses[case as usize] { fail(100 + case as! u8) }
            i = 0
            while i < 14 { if DIAG_CAPTURE[i as usize] != std.ptr.read(syntax_diag.as_ptr().offset(i as! isize)) { fail(104 + case as! u8) }; i = i + 1 }
            const expected: [[u8; 2]; 4] = [[0xFF,0xFA],[0x04,0x0A],[0x81,0x02],[0x05,0x0A]]
            if CAPTURE[0] != expected[case as usize][0] || CAPTURE[1] != expected[case as usize][1] { fail(108 + case as! u8) }
            if CAPTURE_ADDR[0] != 0x0500 || CAPTURE_ADDR[1] != 0x0502 { fail(112 + case as! u8) }
            if case == 3 && (CAPTURE[2] != 0 || CAPTURE[3] != 0 || CAPTURE_ADDR[2] != 0x0503) { fail(116) }
            CAPTURE_LOCATIONS = 0
            DIAG_CAPTURE_ACTIVE = 0
            case = case + 1
        }

        const accepted = "ORG 500H\r\nDW FWD-1,FWD+2*3,ALT-1,ALT+2*3\r\nFWD: DB 0\r\nALT: DB 0\r\nEND\r\n"
        var len: u16 = 0
        while std.ptr.read(accepted.as_ptr().offset(len as! isize)) != 0 { len = len + 1 }
        var i: u16 = 0
        while i < len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(accepted.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        EXPR_PAREN_DEPTH = 0
        EXPR_FORWARD_COUNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x050A { fail(84) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x050A || CAPTURE_LEN != 10 { fail(85) }
        const expected: [u8; 10] = [0x07,0x05,0x0E,0x05,0x08,0x05,0x0F,0x05,0,0]
        i = 0
        while i < 10 { if CAPTURE[i as usize] != expected[i as usize] { fail(86) }; i = i + 1 }
        const resolved = "ORG 600H\r\nBASE: DB 0\r\nDW BASE-1,BASE+2*3\r\nEND\r\n"
        len = 0
        while std.ptr.read(resolved.as_ptr().offset(len as! isize)) != 0 { len = len + 1 }
        i = 0
        while i < len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(resolved.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        REC_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0605 { fail(117) }
        ERR_COUNT = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || DIAG_LEN != 0 || LC != 0x0605 || CAPTURE_LEN != 5 || CAPTURE_ADDR_LEN != 2 { fail(118) }
        const resolved_bytes: [u8; 5] = [0,0xFF,0x05,0x06,0x06]
        i = 0
        while i < 5 { if CAPTURE[i as usize] != resolved_bytes[i as usize] { fail(119) }; i = i + 1 }
        if CAPTURE_ADDR[0] != 0x0600 || CAPTURE_ADDR[1] != 0x0601 { fail(120) }
    }
}

fn append_fixture_line(start: u16, text: *mut u8) -> u16 {
    unsafe {
        var len: u16 = 0
        while std.ptr.read(text.offset(len as! isize)) != 0 {
            std.ptr.write(SRCBUF.as_mut_ptr().offset((start + len) as! isize), std.ptr.read(text.offset(len as! isize)))
            len = len + 1
        }
        start + len
    }
}

fn listing_has(text: *mut u8) -> bool {
    unsafe {
        var len: u16 = 0
        while std.ptr.read(text.offset(len as! isize)) != 0 { len = len + 1 }
        var start: u16 = 0
        while start + len <= LISTING_LEN {
            var i: u16 = 0
            while i < len && LISTING_CAPTURE[(start + i) as usize] == std.ptr.read(text.offset(i as! isize)) { i = i + 1 }
            if i == len { return true }
            start = start + 1
        }
        false
    }
}

fn check_late_y_error(source: *mut u8, expected_console: *mut u8, expected_console_len: u16, expected_rows: *mut u8, expected_rows_len: u16, expected_bytes: *mut u8, expected_bytes_len: u16, code: u8) {
    unsafe {
        var source_len: u16 = 0
        while std.ptr.read(source.offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        var i: u16 = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(source.offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        PRN_MODE = 4
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        CON_CAPTURE_ACTIVE = 1
        DIAG_CAPTURE_ACTIVE = 1
        DIAG_LEN = 0
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 { fail(code) }
        ERR_COUNT = 0
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || CON_CAPTURE_LEN != expected_console_len || LISTING_LEN != expected_rows_len || CAPTURE_LEN != expected_bytes_len { fail(code + 1) }
        i = 0
        while i < expected_console_len {
            if CON_CAPTURE[i as usize] != std.ptr.read(expected_console.offset(i as! isize)) { fail(code + 2) }
            i = i + 1
        }
        i = 0
        while i < expected_rows_len {
            if LISTING_CAPTURE[i as usize] != std.ptr.read(expected_rows.offset(i as! isize)) { fail(code + 3) }
            i = i + 1
        }
        i = 0
        while i < expected_bytes_len {
            if CAPTURE[i as usize] != std.ptr.read(expected_bytes.offset(i as! isize)) { fail(code + 4) }
            i = i + 1
        }
        PRN_MODE = 1
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        CON_CAPTURE_ACTIVE = 0
        DIAG_CAPTURE_ACTIVE = 0
    }
}

// Exercise the production record writer and both location counters at wrap.
fn check_rollover() {
    unsafe {
        PASS = 2
        LC = 0xFFFD
        OUT_LC = LC
        emit_byte(0xE9)
        emit_rel16(0, 0)
        if LC != 0 || OUT_LC != 0 || REC_LEN != 3 || REC_ADDR != 0xFFFD { fail(221) }
        if REC[0] != 0xE9 || REC[1] != 0 || REC[2] != 0 { fail(222) }
        LC = 0xFFFF
        OUT_LC = LC
        P = 0
        LINE_LEN = 1
        wr(LINEBUF.as_mut_ptr(), 0, b'2')
        wr(LINEBUF.as_mut_ptr(), 1, 0)
        do_ds()
        if LC != 1 || OUT_LC != 1 { fail(223) }
        REC_LEN = 0
        LINE_BYTES_LEN = 0
        LINE_BYTES_TOTAL = 0
    }
}

fn main() {
    check_rollover()
    unsafe {
        var default_fcb: [u8; 37] = [0; 37]
        var selected_tail: [u8; 6] = [65, 32, 47, 115, 32, 0]
        var unselected_tail: [u8; 6] = [65, 47, 83, 88, 32, 0]
        if !command_requests_symbols(selected_tail.as_mut_ptr(), 5, default_fcb.as_mut_ptr()) { fail(193) }
        if command_requests_symbols(unselected_tail.as_mut_ptr(), 5, default_fcb.as_mut_ptr()) { fail(194) }
        const symbols = "ORG 100H\r\nBETA EQU 1234H\r\nSTART: DB 0\r\nALPHA EQU 2\r\nEND\r\n"
        var symbol_len: u16 = 0
        while std.ptr.read(symbols.as_ptr().offset(symbol_len as! isize)) != 0 { symbol_len = symbol_len + 1 }
        var symbol_pos: u16 = 0
        while symbol_pos < symbol_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(symbol_pos as! isize), std.ptr.read(symbols.as_ptr().offset(symbol_pos as! isize)))
            symbol_pos = symbol_pos + 1
        }
        SRC_LEN = symbol_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        run_pass(1)
        if ERR_COUNT != 0 || SYM_CNT != 3 { fail(200) }
        run_pass(2)
        SYM_REQUEST = if command_requests_symbols(selected_tail.as_mut_ptr(), 5, default_fcb.as_mut_ptr()) { 83 } else { 0 }
        LISTING_ACTIVE = 1
        LISTING_LEN = 0
        write_symbol_table()
        LISTING_ACTIVE = 0
        const expected_symbols = "\r\nSymbol Table\r\n\r\nALPHA\t0002\tBETA\t1234\tSTART\t0100\t"
        var expected_symbol_len: u16 = 0
        while std.ptr.read(expected_symbols.as_ptr().offset(expected_symbol_len as! isize)) != 0 { expected_symbol_len = expected_symbol_len + 1 }
        if LISTING_LEN != expected_symbol_len { fail(201) }
        symbol_pos = 0
        while symbol_pos < expected_symbol_len {
            if LISTING_CAPTURE[symbol_pos as usize] != std.ptr.read(expected_symbols.as_ptr().offset(symbol_pos as! isize)) { fail(202) }
            symbol_pos = symbol_pos + 1
        }
        SYM_REQUEST = 0
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        write_symbol_table()
        LISTING_ACTIVE = 0
        if LISTING_LEN != 0 { fail(203) }
        SYM_CNT = 0
        LINE_NO = 1
        add_sym("E".as_ptr() as *mut u8, 1, 5)
        add_sym("A".as_ptr() as *mut u8, 1, 1)
        add_sym("D".as_ptr() as *mut u8, 1, 4)
        add_sym("B".as_ptr() as *mut u8, 1, 2)
        add_sym("C".as_ptr() as *mut u8, 1, 3)
        add_sym("F".as_ptr() as *mut u8, 1, 6)
        SYM_REQUEST = if command_requests_symbols(selected_tail.as_mut_ptr(), 5, default_fcb.as_mut_ptr()) { 83 } else { 0 }
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        write_symbol_table()
        LISTING_ACTIVE = 0
        const wrapped_symbols = "\r\nSymbol Table\r\n\r\nA\t0001\tB\t0002\tC\t0003\tD\t0004\tE\t0005\r\nF\t0006\t"
        var wrapped_len: u16 = 0
        while std.ptr.read(wrapped_symbols.as_ptr().offset(wrapped_len as! isize)) != 0 { wrapped_len = wrapped_len + 1 }
        if LISTING_LEN != wrapped_len { fail(206) }
        symbol_pos = 0
        while symbol_pos < wrapped_len { if LISTING_CAPTURE[symbol_pos as usize] != std.ptr.read(wrapped_symbols.as_ptr().offset(symbol_pos as! isize)) { fail(207) }; symbol_pos = symbol_pos + 1 }

        std.ptr.write(SRCBUF.as_mut_ptr(), 69)
        std.ptr.write(SRCBUF.as_mut_ptr().offset(1), 78)
        std.ptr.write(SRCBUF.as_mut_ptr().offset(2), 68)
        std.ptr.write(SRCBUF.as_mut_ptr().offset(3), 13)
        std.ptr.write(SRCBUF.as_mut_ptr().offset(4), 10)
        SRC_LEN = 5
        SYM_CNT = 0
        DONE_FLAG = 0
        run_pass(1)
        run_pass(2)
        SYM_REQUEST = if command_requests_symbols(selected_tail.as_mut_ptr(), 5, default_fcb.as_mut_ptr()) { 83 } else { 0 }
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        write_symbol_table()
        LISTING_ACTIVE = 0
        if LISTING_LEN != 18 { fail(204) }
        const empty_expected = "\r\nSymbol Table\r\n\r\n"
        var empty_pos: u16 = 0
        while empty_pos < LISTING_LEN {
            if LISTING_CAPTURE[empty_pos as usize] != std.ptr.read(empty_expected.as_ptr().offset(empty_pos as! isize)) { fail(205) }
            empty_pos = empty_pos + 1
        }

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

        const aliases = "ORG 180H\r\nCMPB\r\nCMPW\r\nCMPSB\r\nCMPSW\r\nLODB\r\nLODW\r\nLODSB\r\nLODSW\r\nMOVB\r\nMOVW\r\nMOVSB\r\nMOVSW\r\nSCAB\r\nSCAW\r\nSCASB\r\nSCASW\r\nSTOB\r\nSTOW\r\nSTOSB\r\nSTOSW\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(aliases.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(aliases.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0194 { fail(8) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0194 || CAPTURE_LEN != 20 { fail(9) }
        const expected: [u8; 20] = [0xA6, 0xA7, 0xA6, 0xA7, 0xAC, 0xAD, 0xAC, 0xAD, 0xA4, 0xA5, 0xA4, 0xA5, 0xAE, 0xAF, 0xAE, 0xAF, 0xAA, 0xAB, 0xAA, 0xAB]
        i = 0
        while i < 20 {
            if CAPTURE[i as usize] != expected[i as usize] { fail(40 + i as! u8) }
            i = i + 1
        }

        const repeats = "ORG 280H\r\nREP\r\nREPZ\r\nREPE\r\nREPNZ\r\nREPNE\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(repeats.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(repeats.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0285 { fail(11) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0285 || CAPTURE_LEN != 5 { fail(12) }
        if CAPTURE[0] != 0xF3 || CAPTURE[1] != 0xF3 || CAPTURE[2] != 0xF3 || CAPTURE[3] != 0xF2 || CAPTURE[4] != 0xF2 { fail(13) }

        const no_operand = "ORG 2A0H\r\nDI\r\nDOWN\r\nEI\r\nHALT\r\nLOCK\r\nUP\r\nWAIT\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(no_operand.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(no_operand.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x02A7 { fail(14) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x02A7 || CAPTURE_LEN != 7 { fail(15) }
        const no_operand_expected: [u8; 7] = [0xFA, 0xFD, 0xFB, 0xF4, 0xF0, 0xFC, 0x9B]
        i = 0
        while i < 7 {
            if CAPTURE[i as usize] != no_operand_expected[i as usize] { fail(60 + i as! u8) }
            i = i + 1
        }

        const io_aliases = "ORG 2B0H\r\nINB 80H\r\nINB DX\r\nINW 81H\r\nINW DX\r\nOUTB 82H\r\nOUTB DX\r\nOUTW 83H\r\nOUTW DX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(io_aliases.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(io_aliases.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x02BC { fail(70) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x02BC || CAPTURE_LEN != 12 { fail(71) }
        const io_expected: [u8; 12] = [0xE4, 0x80, 0xEC, 0xE5, 0x81, 0xED, 0xE6, 0x82, 0xEE, 0xE7, 0x83, 0xEF]
        i = 0
        while i < 12 {
            if CAPTURE[i as usize] != io_expected[i as usize] { fail(72 + i as! u8) }
            i = i + 1
        }

        const io_port_ranges = "ORG 2C0H\r\nINB 100H\r\nINW 101H\r\nINB -101H\r\nINB -100H\r\nINW 0FFH\r\nINB PORT+1\r\nINB MISSING+3\r\nNEXT: NOP\r\nPORT EQU 100H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(io_port_ranges.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(io_port_ranges.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x02CC || DIAG_LEN != 60 { fail(86) }
        const io_known_range_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\n"
        i = 0
        while i < 60 { if DIAG_CAPTURE[i as usize] != std.ptr.read(io_known_range_diag.as_ptr().offset(i as! isize)) { fail(87) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 5 || LC != 0x02CC || CAPTURE_LEN != 12 || CAPTURE_ADDR_LEN != 8 || DIAG_LEN != 107 { fail(88) }
        const io_range_bytes: [u8; 12] = [0xE4,0xE5,0xE4,0xE4,0x00,0xE5,0xFF,0xE4,0x01,0xE4,0x00,0x90]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != io_range_bytes[i as usize] { fail(89 + i as! u8) }; i = i + 1 }
        const io_range_addrs: [u16; 8] = [0x02C0,0x02C1,0x02C2,0x02C3,0x02C5,0x02C7,0x02C9,0x02CB]
        i = 0
        while i < 8 { if CAPTURE_ADDR[i as usize] != io_range_addrs[i as usize] { fail(100) }; i = i + 1 }
        const io_pass2_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\nValue out of range (forward)\r\nUndefined label\r\n"
        i = 0
        while i < 107 { if DIAG_CAPTURE[i as usize] != std.ptr.read(io_pass2_diag.as_ptr().offset(i as! isize)) { fail(101) }; i = i + 1 }
        if find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x02CB || find_sym("PORT".as_ptr() as *mut u8, 4) != 0x0100 { fail(102) }

        const io_invalid_operands = "ORG 2D0H\r\nINB BX\r\nINW AL\r\nOUTB [BX]\r\nOUTW CL\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(io_invalid_operands.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(io_invalid_operands.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        REC_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x02D0 || REC_LEN != 0 { fail(103) }
        ERR_COUNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 4 || LC != 0x02D0 || REC_LEN != 0 || DIAG_LEN != 72 { fail(104) }
        const io_invalid_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < 72 { if DIAG_CAPTURE[i as usize] != std.ptr.read(io_invalid_diag.as_ptr().offset(i as! isize)) { fail(105) }; i = i + 1 }

        const io_near_misses = "ORG 2D0H\r\nINBX 80H\r\nINWX 80H\r\nOUTBX 80H\r\nOUTWX 80H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(io_near_misses.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(io_near_misses.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x02D0 { fail(84) }
        ERR_COUNT = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 4 || LC != 0x02D0 || REC_LEN != 0 { fail(85) }

        const near_misses = "ORG 2B0H\r\nDIX AX\r\nDOWNX AX\r\nEIX AX\r\nHALTX AX\r\nLOCKX AX\r\nUPX AX\r\nWAITX AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(near_misses.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(near_misses.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 7 || DONE_FLAG == 0 || LC != 0x02B0 { fail(16) }
        ERR_COUNT = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 7 || LC != 0x02B0 || REC_LEN != 0 { fail(17) }

        const x87_constants = "ORG 320H\r\nFLDZ\r\nFLD1\r\nFLDPI\r\nFLDL2T\r\nFLDL2E\r\nFLDLG2\r\nFLDLN2\r\nFNLDZ\r\nFNLD1\r\nFNLDPI\r\nFNLDL2T\r\nFNLDL2E\r\nFNLDLG2\r\nFNLDLN2\r\nFN2XM1\r\nFWAIT\r\nFNOP\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_constants.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_constants.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(180) }
        if DONE_FLAG == 0 { fail(179) }
        if LC != 0x0349 { fail(178) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0349 || CAPTURE_LEN != 41 { fail(181) }
        const x87_expected: [u8; 41] = [0x9B,0xD9,0xEE, 0x9B,0xD9,0xE8, 0x9B,0xD9,0xEB, 0x9B,0xD9,0xE9, 0x9B,0xD9,0xEA, 0x9B,0xD9,0xEC, 0x9B,0xD9,0xED, 0xD9,0xEE, 0xD9,0xE8, 0xD9,0xEB, 0xD9,0xE9, 0xD9,0xEA, 0xD9,0xEC, 0xD9,0xED, 0xD9,0xF0, 0x9B, 0x9B,0xD9,0xD0]
        i = 0
        while i < 41 {
            if CAPTURE[i as usize] != x87_expected[i as usize] { fail(182 + i as! u8) }
            i = i + 1
        }

        const x87_bad = "FLD1 AX\r\nFNWAIT\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_bad.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_bad.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT < 2 { fail(218) }
        if DONE_FLAG == 0 { fail(219) }
        if LC != 0 { fail(220) }

        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT < 2 || REC_LEN != 0 || CAPTURE_LEN != 0 || LC != 0 { fail(221) }
        const fixed_x87 = "ORG 340H\r\nFCHS\r\nFABS\r\nFPREM\r\nFPTAN\r\nFPATAN\r\nFXTRACT\r\nFYL2X\r\nFYL2XP1\r\nFSQRT\r\nFSCALE\r\nFRNDINT\r\nFCLEX\r\nFTST\r\nFDECSTP\r\nFINCSTP\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(fixed_x87.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(fixed_x87.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(222) }
        if DONE_FLAG == 0 { fail(220) }
        if LC != 0x036D { fail(245) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x036D || CAPTURE_LEN != 45 { fail(223) }
        const fixed_expected: [u8; 45] = [0x9B,0xD9,0xE0, 0x9B,0xD9,0xE1, 0x9B,0xD9,0xF8, 0x9B,0xD9,0xF2, 0x9B,0xD9,0xF3, 0x9B,0xD9,0xF4, 0x9B,0xD9,0xF1, 0x9B,0xD9,0xF9, 0x9B,0xD9,0xFA, 0x9B,0xD9,0xFD, 0x9B,0xD9,0xFC, 0x9B,0xD9,0xE2, 0x9B,0xD9,0xE4, 0x9B,0xD9,0xF6, 0x9B,0xD9,0xF7]
        i = 0
        while i < 45 { if CAPTURE[i as usize] != fixed_expected[i as usize] { fail(224 + i as! u8) }; i = i + 1 }

        const x87_stack = "ORG 400H\r\nFXCH ST\r\nFXCH ST(7)\r\nFFREE ST(0)\r\nFLD ST(1)\r\nFST ST\r\nFSTP ST(7)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_stack.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_stack.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(ERR_COUNT as! u8) }
        if DONE_FLAG == 0 { fail(231) }
        if LC != 0x0412 { fail(232) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0412 || CAPTURE_LEN != 18 || CAPTURE_ADDR_LEN != 6 { fail(251) }
        const stack_locations: [u16; 6] = [0x0400,0x0403,0x0406,0x0409,0x040C,0x040F]
        i = 0
        while i < 6 { if CAPTURE_ADDR[i as usize] != stack_locations[i as usize] { fail(247 + i as! u8) }; i = i + 1 }
        const stack_expected: [u8; 18] = [0x9B,0xD9,0xC8, 0x9B,0xD9,0xCF, 0x9B,0xDD,0xC0, 0x9B,0xD9,0xC1, 0x9B,0xDD,0xD0, 0x9B,0xDD,0xDF]
        i = 0
        while i < 18 { if CAPTURE[i as usize] != stack_expected[i as usize] { fail(30 + i as! u8) }; i = i + 1 }

        const x87_memory = "ORG 440H\r\nFLD S [BX]\r\nFLD L [BP+1234H]\r\nFLD T [1234H]\r\nFST S [BX+4]\r\nFST L [DI]\r\nFSTP S [BP+4]\r\nFSTP L [1234H]\r\nFSTP T [BX+SI]\r\nFLD S [BX-128]\r\nFLD S [BX+127]\r\nFLD S [BX-129]\r\nFLD S [BX+128]\r\nFLD S [BP]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(247) }
        if DONE_FLAG == 0 { fail(246) }
        if LC != 0x0476 { fail(245) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0476 || CAPTURE_ADDR_LEN != 13 { fail(248) }
        const x87_memory_expected: [u8; 54] = [0x9B,0xD9,0x07, 0x9B,0xDD,0x86,0x34,0x12, 0x9B,0xDB,0x2E,0x34,0x12, 0x9B,0xD9,0x57,0x04, 0x9B,0xDD,0x15, 0x9B,0xD9,0x5E,0x04, 0x9B,0xDD,0x1E,0x34,0x12, 0x9B,0xDB,0x38, 0x9B,0xD9,0x47,0x80, 0x9B,0xD9,0x47,0x7F, 0x9B,0xD9,0x87,0x7F,0xFF, 0x9B,0xD9,0x87,0x80,0x00, 0x9B,0xD9,0x46,0x00]
        i = 0
        while i < 54 { if CAPTURE[i as usize] != x87_memory_expected[i as usize] { fail(30 + i as! u8) }; i = i + 1 }
        if CAPTURE_LEN != 54 { fail(249) }

        const symbolic_memory = "ORG 0\r\nZERO: DB 0\r\nFLD S [BX+ZERO]\r\nFLD S [BP+ZERO]\r\nFLD S [BX+FORWARD]\r\nFORWARD: DB 0\r\nORG 7FH\r\nPLUS127: DB 0\r\nFLD S [BX+PLUS127]\r\nORG 80H\r\nPLUS128: DB 0\r\nFLD S [BX+PLUS128]\r\nORG 0FF80H\r\nMINUS128: DB 0\r\nFLD S [BX+MINUS128]\r\nORG 0FF7FH\r\nMINUS129: DB 0\r\nFLD S [BX+MINUS129]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(symbolic_memory.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(symbolic_memory.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LINE_NO = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(210) }
        if DONE_FLAG == 0 { fail(253) }
        if LC != 0xFF85 { fail(254) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LINE_NO = 0
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 { fail(250) }
        if LC != 0xFF85 { fail(251) }
        if CAPTURE_ADDR_LEN != 13 { fail(252) }
        if CAPTURE_LEN != 36 { fail(253) }
        const symbolic_locations: [u16; 13] = [0x0000,0x0001,0x0004,0x0008,0x000D,0x007F,0x0080,0x0080,0x0081,0xFF80,0xFF81,0xFF7F,0xFF80]
        i = 0
        while i < 13 { if CAPTURE_ADDR[i as usize] != symbolic_locations[i as usize] { fail(254) }; i = i + 1 }
        const symbolic_expected: [u8; 36] = [0x00, 0x9B,0xD9,0x07, 0x9B,0xD9,0x46,0x00, 0x9B,0xD9,0x87,0x0D,0x00, 0x00, 0x00, 0x9B,0xD9,0x47,0x7F, 0x00, 0x9B,0xD9,0x87,0x80,0x00, 0x00, 0x9B,0xD9,0x47,0x80, 0x00, 0x9B,0xD9,0x87,0x7F,0xFF]
        i = 0
        while i < 36 { if CAPTURE[i as usize] != symbolic_expected[i as usize] { fail(30 + i as! u8) }; i = i + 1 }

        const x87_memory_bad = "FLD X [BX]\r\nFLD W [BX]\r\nFST W [BX]\r\nFST T [BX]\r\nFSTP W [BX]\r\nFSTP X [BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 6 || DONE_FLAG == 0 || LC != 0 { fail(244) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 6 || REC_LEN != 0 || CAPTURE_LEN != 0 || LC != 0 { fail(245) }

        const x87_stack_bad = "ORG 420H\r\nFXCH ST(8)\r\nFFREE [BX]\r\nFLD ST(-1)\r\nFSTP ST(0), ST(1)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_stack_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_stack_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x0420 { fail(245) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 4 || LC != 0x0420 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(246) }

        const x87_arith = "ORG 480H\r\nFADD ST, ST(3)\r\nFADD ST(4), ST\r\nFMUL ST, ST(2)\r\nFMUL ST(6), ST\r\nFSUB ST, ST(1)\r\nFSUB ST(7), ST\r\nFSUBR ST, ST(2)\r\nFSUBR ST(5), ST\r\nFDIV ST, ST(3)\r\nFDIV ST(4), ST\r\nFDIVR ST, ST(4)\r\nFDIVR ST(2), ST\r\nFADDP ST(1), ST\r\nFMULP ST(2), ST\r\nFSUBP ST(3), ST\r\nFSUBRP ST(4), ST\r\nFDIVP ST(5), ST\r\nFDIVRP ST(6), ST\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_arith.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_arith.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x04B6 { fail(140) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x04B6 || CAPTURE_LEN != 54 || CAPTURE_ADDR_LEN != 18 { fail(141) }
        const arithmetic_locations: [u16; 18] = [0x0480,0x0483,0x0486,0x0489,0x048C,0x048F,0x0492,0x0495,0x0498,0x049B,0x049E,0x04A1,0x04A4,0x04A7,0x04AA,0x04AD,0x04B0,0x04B3]
        const arithmetic_expected: [u8; 54] = [0x9B,0xD8,0xC3, 0x9B,0xDC,0xC4, 0x9B,0xD8,0xCA, 0x9B,0xDC,0xCE, 0x9B,0xD8,0xE1, 0x9B,0xDC,0xEF, 0x9B,0xD8,0xEA, 0x9B,0xDC,0xE5, 0x9B,0xD8,0xF3, 0x9B,0xDC,0xFC, 0x9B,0xD8,0xFC, 0x9B,0xDC,0xF2, 0x9B,0xDE,0xC1, 0x9B,0xDE,0xCA, 0x9B,0xDE,0xEB, 0x9B,0xDE,0xE4, 0x9B,0xDE,0xFD, 0x9B,0xDE,0xF6]
        i = 0
        while i < 18 { if CAPTURE_ADDR[i as usize] != arithmetic_locations[i as usize] { fail(142 + i as! u8) }; i = i + 1 }
        i = 0
        while i < 54 { if CAPTURE[i as usize] != arithmetic_expected[i as usize] { fail(160 + i as! u8) }; i = i + 1 }

        const x87_arith_bad = "FADD ST\r\nFMUL ST(8), ST\r\nFSUB ST(1), ST(2)\r\nFDIVP ST, ST(1)\r\nFADDP ST(1), ST(2)\r\nFADD ST, ST, ST(1)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_arith_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_arith_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 6 || DONE_FLAG == 0 || LC != 0 { fail(220) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 6 || REC_LEN != 0 || CAPTURE_LEN != 0 || LC != 0 { fail(221) }

        const fn_arith = "ORG 4C0H\r\nFNADD ST, ST(1)\r\nFNDIVR ST(2), ST\r\nFNSUBRP ST(3), ST\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(fn_arith.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(fn_arith.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x04C6 { fail(222) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x04C6 || CAPTURE_LEN != 6 || CAPTURE_ADDR_LEN != 3 { fail(223) }
        if CAPTURE_ADDR[0] != 0x04C0 || CAPTURE_ADDR[1] != 0x04C2 || CAPTURE_ADDR[2] != 0x04C4 { fail(224) }
        if CAPTURE[0] != 0xD8 || CAPTURE[1] != 0xC1 || CAPTURE[2] != 0xDC || CAPTURE[3] != 0xF2 || CAPTURE[4] != 0xDE || CAPTURE[5] != 0xE3 { fail(225) }

        const x87_memory_forms = "ORG 500H\r\nFADD S [BX]\r\nFMUL L [BP+4]\r\nFSUB S [DI]\r\nFSUBR S [1234H]\r\nFDIV L [SI]\r\nFDIVR S [BP]\r\nFNDIV S [BX+SI]\r\nFNDIVR S [BP+DI]\r\nFNFLD S [BX]\r\nFNFST L [DI]\r\nFNFSTP T [BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory_forms.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory_forms.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0520 { fail(230) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0520 || CAPTURE_LEN != 32 || CAPTURE_ADDR_LEN != 11 { fail(231) }
        const memory_arith_locations: [u16; 11] = [0x0500,0x0503,0x0507,0x050A,0x050F,0x0512,0x0516,0x0518,0x051A,0x051C,0x051E]
        const memory_arith_expected: [u8; 32] = [0x9B,0xD8,0x07, 0x9B,0xDC,0x4E,0x04, 0x9B,0xD8,0x25, 0x9B,0xD8,0x2E,0x34,0x12, 0x9B,0xDC,0x34, 0x9B,0xD8,0x7E,0x00, 0xD8,0x30, 0xD8,0x3B, 0xD9,0x07, 0xDD,0x15, 0xDB,0x3F]
        i = 0
        while i < 11 { if CAPTURE_ADDR[i as usize] != memory_arith_locations[i as usize] { fail(232) }; i = i + 1 }
        i = 0
        while i < 32 { if CAPTURE[i as usize] != memory_arith_expected[i as usize] { fail(233 + i as! u8) }; i = i + 1 }
        const x87_memory_forms_bad = "FADD W [BX]\r\nFMUL T [BX]\r\nFNFST W [BX]\r\nFNFST T [BX]\r\nFNFLD X [BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory_forms_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory_forms_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 5 || DONE_FLAG == 0 || LC != 0 { fail(234) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 5 || REC_LEN != 0 || CAPTURE_LEN != 0 || LC != 0 { fail(235) }

        const no_wait_x87 = "ORG 380H\r\nFNCHS\r\nFNABS\r\nFNPREM\r\nFNPTAN\r\nFNPATAN\r\nFNXTRACT\r\nFNYL2X\r\nFNYL2XP1\r\nFNSQRT\r\nFNSCALE\r\nFNRNDINT\r\nFNFCLEX\r\nFNFTST\r\nFNDECSTP\r\nFNINCSTP\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(no_wait_x87.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(no_wait_x87.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x039E { fail(240) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x039E || CAPTURE_LEN != 30 { fail(241) }
        const no_wait_expected: [u8; 30] = [0xD9,0xE0, 0xD9,0xE1, 0xD9,0xF8, 0xD9,0xF2, 0xD9,0xF3, 0xD9,0xF4, 0xD9,0xF1, 0xD9,0xF9, 0xD9,0xFA, 0xD9,0xFD, 0xD9,0xFC, 0xD9,0xE2, 0xD9,0xE4, 0xD9,0xF6, 0xD9,0xF7]
        i = 0
        while i < 30 { if CAPTURE[i as usize] != no_wait_expected[i as usize] { fail(242 + i as! u8) }; i = i + 1 }

        const no_wait_stack = "ORG 3C0H\r\nFNFLD ST(1)\r\nFNFST ST(2)\r\nFNFSTP ST(3)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(no_wait_stack.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(no_wait_stack.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x03C6 { fail(180) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x03C6 || CAPTURE_LEN != 6 { fail(181) }
        const no_wait_stack_expected: [u8; 6] = [0xD9,0xC1,0xDD,0xD2,0xDD,0xDB]
        i = 0
        while i < 6 { if CAPTURE[i as usize] != no_wait_stack_expected[i as usize] { fail(182 + i as! u8) }; i = i + 1 }

        const fn_spellings = "ORG 800H\r\nFNCOMPP\r\nFNCLEX\r\nFNLD ST(2)\r\nFNLDCW [BX]\r\nFNLDENV [DI]\r\nFNNOP\r\nFNRSTOR [SI]\r\nFNST ST(3)\r\nFNSTP ST(4)\r\nFNTST\r\nFXCH\r\nFNXCH\r\nFXCH ST(0)\r\nFNXCH ST(7)\r\nFNFREE ST(2)\r\nFNFCLEX\r\nFNFLD ST(1)\r\nFNFST ST(0)\r\nFNFSTP ST(1)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(fn_spellings.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(fn_spellings.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x828 { fail(248) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x828 || CAPTURE_LEN != 40 || CAPTURE_ADDR_LEN != 19 { fail(249) }
        const fn_locations: [u16; 19] = [0x800,0x802,0x804,0x806,0x808,0x80A,0x80C,0x80E,0x810,0x812,0x814,0x817,0x819,0x81C,0x81E,0x820,0x822,0x824,0x826]
        const fn_expected: [u8; 40] = [0xDE,0xD9, 0xD9,0xE2, 0xD9,0xC2, 0xD9,0x2F, 0xD9,0x25, 0xD9,0xD0, 0xDD,0x24, 0xDD,0xD3, 0xDD,0xDC, 0xD9,0xE4, 0x9B,0xD9,0xC9, 0xD9,0xC9, 0x9B,0xD9,0xC8, 0xD9,0xCF, 0xDD,0xC2, 0xD9,0xE2, 0xD9,0xC1, 0xDD,0xD0, 0xDD,0xD9]
        i = 0
        while i < 19 { if CAPTURE_ADDR[i as usize] != fn_locations[i as usize] { fail(250) }; i = i + 1 }
        i = 0
        while i < 40 { if CAPTURE[i as usize] != fn_expected[i as usize] { fail(251) }; i = i + 1 }

        const fn_bad = "FNCOMPPX AX\r\nFNNOPX AX\r\nFNLDENVX [BX]\r\nFNTST ST\r\nFNFREE\r\nFXCH ST(8)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(fn_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(fn_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 6 || DONE_FLAG == 0 || LC != 0 { fail(252) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 6 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(253) }

        const x87_negative = "FCHS AX\r\nFNABS AX\r\nFCHSX\r\nFNCHSX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_negative.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_negative.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT < 2 || DONE_FLAG == 0 || LC != 0 { fail(180) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT < 2 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(181) }

        const x87_integer = "ORG 600H\r\nFILD W [BX]\r\nFILD S [BP+4]\r\nFILD L [1234H]\r\nFIST W [DI]\r\nFIST S [BX+SI]\r\nFISTP W [BX]\r\nFISTP S [SI]\r\nFISTP L [BP]\r\nFIADD W [BX]\r\nFIADD S [BX+2]\r\nFIMUL W [DI]\r\nFIMUL S [BP+4]\r\nFISUB W [SI]\r\nFISUB S [1234H]\r\nFISUBR W [BX]\r\nFISUBR S [DI]\r\nFIDIV W [BX]\r\nFIDIV S [SI]\r\nFIDIVR W [BP]\r\nFIDIVR S [BX+DI]\r\nFICOM W [BX]\r\nFICOM S [BP]\r\nFICOMP W [BX]\r\nFICOMP S [DI]\r\nFNILD W [BX]\r\nFNILD L [DI]\r\nFNIST W [SI]\r\nFNISTP S [BX]\r\nFNISTP L [BP+8]\r\nFNIADD W [BX]\r\nFNIMUL S [SI]\r\nFNISUB W [DI]\r\nFNISUBR S [BX+SI]\r\nFNIDIV W [BP]\r\nFNIDIVR S [BX+DI]\r\nFNICOM W [BX]\r\nFNICOMP S [DI]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_integer.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_integer.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(240) }
        if DONE_FLAG == 0 { fail(238) }
        if LC != 0x066E { fail(241) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 { fail(240) }
        if LC != 0x066E { fail(242) }
        if CAPTURE_LEN != 110 { fail(243) }
        if CAPTURE_ADDR_LEN != 37 { fail(244) }
        const integer_addresses: [u16; 37] = [0x0600,0x0603,0x0607,0x060C,0x060F,0x0612,0x0615,0x0618,0x061C,0x061F,0x0623,0x0626,0x062A,0x062D,0x0632,0x0635,0x0638,0x063B,0x063E,0x0642,0x0645,0x0648,0x064C,0x064F,0x0652,0x0654,0x0656,0x0658,0x065A,0x065D,0x065F,0x0661,0x0663,0x0665,0x0668,0x066A,0x066C]
        const integer_expected: [u8; 110] = [0x9B,0xDF,0x07, 0x9B,0xDB,0x46,0x04, 0x9B,0xDF,0x2E,0x34,0x12, 0x9B,0xDF,0x15, 0x9B,0xDB,0x10, 0x9B,0xDF,0x1F, 0x9B,0xDB,0x1C, 0x9B,0xDF,0x7E,0x00, 0x9B,0xDE,0x07, 0x9B,0xDA,0x47,0x02, 0x9B,0xDE,0x0D, 0x9B,0xDA,0x4E,0x04, 0x9B,0xDE,0x24, 0x9B,0xDA,0x26,0x34,0x12, 0x9B,0xDE,0x2F, 0x9B,0xDA,0x2D, 0x9B,0xDE,0x37, 0x9B,0xDA,0x34, 0x9B,0xDE,0x7E,0x00, 0x9B,0xDA,0x39, 0x9B,0xDE,0x17, 0x9B,0xDA,0x56,0x00, 0x9B,0xDE,0x1F, 0x9B,0xDA,0x1D, 0xDF,0x07, 0xDF,0x2D, 0xDF,0x14, 0xDB,0x1F, 0xDF,0x7E,0x08, 0xDE,0x07, 0xDA,0x0C, 0xDE,0x25, 0xDA,0x28, 0xDE,0x76,0x00, 0xDA,0x39, 0xDE,0x17, 0xDA,0x1D]
        i = 0
        while i < 37 {
            if CAPTURE_ADDR[i as usize] != integer_addresses[i as usize] {
                print("address mismatch index={i} actual={CAPTURE_ADDR[i as usize]} expected={integer_addresses[i as usize]}")
                fail(242)
            }
            i = i + 1
        }
        i = 0
        while i < 110 {
            if CAPTURE[i as usize] != integer_expected[i as usize] {
                print("byte mismatch index={i} actual={CAPTURE[i as usize]} expected={integer_expected[i as usize]}")
                fail(240)
            }
            i = i + 1
        }

        const x87_integer_bad = "FILD T [BX]\r\nFIST L [BX]\r\nFIADD L [BX]\r\nFICOMP L [BX]\r\nFISTP T [BX]\r\nFIADD W BX\r\nFILD W [BX], [SI]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_integer_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_integer_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 7 || DONE_FLAG == 0 || LC != 0 { fail(244) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 7 || REC_LEN != 0 || CAPTURE_LEN != 0 || LC != 0 { fail(245) }

        const rejected = "ORG 300H\r\nREPZAX\r\nNOPE AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(rejected.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(rejected.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT == 0 || DONE_FLAG == 0 { fail(10) }

        const alu_immediates = "ORG 900H\r\nADD AL,1\r\nADD AX,1\r\nADD BX,-128\r\nADD BX,127\r\nADD BX,128\r\nADD BX,-129\r\nADD BL,127\r\nADD BL,128\r\nADD B,[BX],-128\r\nADD B,[BX],128\r\nADD B,[BX],-129\r\nADD W,[BX],-128\r\nADD W,[BX],127\r\nADD W,[BX],128\r\nADD W,[BX],-129\r\nADD W,[BX],1\r\nCMP W,[BX],1\r\nADD CX,LATER\r\nLATER: DB 0\r\nADD DX,SMALL\r\nSMALL EQU 1\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(alu_immediates.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(alu_immediates.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x093F { fail(230) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x093F { fail(231) }
        const alu_expected: [u8; 63] = [0x04,1, 0x05,1,0, 0x83,0xC3,0x80, 0x83,0xC3,0x7F, 0x81,0xC3,0x80,0, 0x81,0xC3,0x7F,0xFF, 0x82,0xC3,0x7F, 0x80,0xC3,0x80, 0x82,0x07,0x80, 0x80,0x07,0x80, 0x80,0x07,0x7F, 0x83,0x07,0x80, 0x83,0x07,0x7F, 0x81,0x07,0x80,0, 0x81,0x07,0x7F,0xFF, 0x83,0x07,1, 0x83,0x3F,1, 0x81,0xC1,0x3A,0x09,0, 0x81,0xC2,1,0]
        if CAPTURE_LEN != 63 { fail(232) }
        i = 0
        while i < 63 { if CAPTURE[i as usize] != alu_expected[i as usize] { fail(233) }; i = i + 1 }

        const alu_groups = "ORG 700H\r\nADD AL,1\r\nADD AX,1\r\nADC AL,1\r\nADC AX,1\r\nSUB AL,1\r\nSUB AX,1\r\nSBC AL,1\r\nSBC AX,1\r\nSBB AL,1\r\nSBB AX,1\r\nCMP AL,1\r\nCMP AX,1\r\nAND AL,1\r\nAND AX,1\r\nAND BX,-128\r\nOR W,[BX],-128\r\nXOR CX,127\r\nOR AL,1\r\nOR AX,1\r\nXOR AL,1\r\nXOR AX,1\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(alu_groups.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(alu_groups.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0739 { fail(237) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        const alu_group_expected: [u8; 57] = [0x04,1,0x05,1,0, 0x14,1,0x15,1,0, 0x2C,1,0x2D,1,0, 0x1C,1,0x1D,1,0, 0x1C,1,0x1D,1,0, 0x3C,1,0x3D,1,0, 0x24,1,0x25,1,0, 0x81,0xE3,0x80,0xFF, 0x81,0x0F,0x80,0xFF, 0x81,0xF1,0x7F,0, 0x0C,1,0x0D,1,0, 0x34,1,0x35,1,0]
        if ERR_COUNT != 0 || LC != 0x0739 || CAPTURE_LEN != 57 { fail(238) }
        i = 0
        while i < 57 { if CAPTURE[i as usize] != alu_group_expected[i as usize] { fail(239) }; i = i + 1 }

        const alu_registers = "ORG 740H\r\nADD AL,BL\r\nADD BX,CX\r\nADC AL,BL\r\nADC BX,CX\r\nSUB AL,BL\r\nSUB BX,CX\r\nSBB AL,BL\r\nSBB BX,CX\r\nSBC AL,BL\r\nSBC BX,CX\r\nAND AL,BL\r\nAND BX,CX\r\nOR AL,BL\r\nOR BX,CX\r\nXOR AL,BL\r\nXOR BX,CX\r\nCMP AL,BL\r\nCMP BX,CX\r\nADD BL,AL\r\nADD CX,BX\r\nADD AL,[BX]\r\nADD [BX],AL\r\nADC CX,[BP+4]\r\nSUB [BP+4],DX\r\nADD AX,[BX+SI+4]\r\nSUB [BP+SI-128],CX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(alu_registers.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(alu_registers.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0778 { fail(240) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        const alu_register_expected: [u8; 56] = [0x02,0xC3,0x03,0xD9,0x12,0xC3,0x13,0xD9,0x2A,0xC3,0x2B,0xD9,0x1A,0xC3,0x1B,0xD9,0x1A,0xC3,0x1B,0xD9,0x22,0xC3,0x23,0xD9,0x0A,0xC3,0x0B,0xD9,0x32,0xC3,0x33,0xD9,0x3A,0xC3,0x3B,0xD9,0x02,0xD8,0x03,0xCB,0x02,0x07,0x00,0x07,0x13,0x4E,0x04,0x29,0x56,0x04,0x03,0x40,0x04,0x29,0x4A,0x80]
        const alu_register_locations: [u16; 26] = [0x0740,0x0742,0x0744,0x0746,0x0748,0x074A,0x074C,0x074E,0x0750,0x0752,0x0754,0x0756,0x0758,0x075A,0x075C,0x075E,0x0760,0x0762,0x0764,0x0766,0x0768,0x076A,0x076C,0x076F,0x0772,0x0775]
        if ERR_COUNT != 0 || LC != 0x0778 || CAPTURE_LEN != 56 || CAPTURE_ADDR_LEN != 26 { fail(241) }
        i = 0
        while i < 56 { if CAPTURE[i as usize] != alu_register_expected[i as usize] { fail(242) }; i = i + 1 }
        i = 0
        while i < 26 { if CAPTURE_ADDR[i as usize] != alu_register_locations[i as usize] { fail(243) }; i = i + 1 }

        const alu_bad = "ORG 780H\r\nADD 1,2\r\nADD [BX],1\r\nADD AX,BL\r\nADD [BX],[BP]\r\nADD DS,AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(alu_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(alu_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 5 || DONE_FLAG == 0 || LC != 0x0780 { fail(235) }
        ERR_COUNT = 0
        REC_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 5 || LC != 0x0780 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(236) }
        const alu_bad_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        if DIAG_LEN != 90 { fail(244) }
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(alu_bad_diag.as_ptr().offset(i as! isize)) { fail(245) }; i = i + 1 }

        const missing_8086 = "ORG 110H\r\nSBC AL, 1\r\nSEG ES\r\nSEG DS\r\nESC 17, 0\r\nESC 17, [BX+SI+4]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(missing_8086.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(missing_8086.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(100) }
        if LC != 0x0110 + 2 + 1 + 1 + 2 + 3 { fail(111) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0110 + 9 || REC_LEN != 9 || CAPTURE_LEN != 9 { fail(101) }
        const esc_expected: [u8; 9] = [0x1C, 0x01, 0x26, 0x3E, 0xDA, 0xC8, 0xDA, 0x48, 0x04]
        i = 0
        while i < 9 {
            if CAPTURE[i as usize] != esc_expected[i as usize] { fail(102 + i as! u8) }
            i = i + 1
        }

        const seg_forms = "ORG 180H\r\nSEG ES\r\nSEG B CS\r\nSEG W,SS\r\nSEG DS\r\nSEG ES,DS\r\nNEXT: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(seg_forms.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(seg_forms.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        CAPTURE_LOCATIONS = 1
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0186 { fail(124) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0186 || REC_LEN != 6 || CAPTURE_LEN != 6 || CAPTURE_ADDR_LEN != 6 { fail(125) }
        const seg_expected: [u8; 6] = [0x26,0x2E,0x36,0x3E,0x26,0]
        const seg_locations: [u16; 6] = [0x0180,0x0181,0x0182,0x0183,0x0184,0x0185]
        i = 0
        while i < 6 { if CAPTURE[i as usize] != seg_expected[i as usize] { fail(126) }; i = i + 1 }
        i = 0
        while i < 6 { if CAPTURE_ADDR[i as usize] != seg_locations[i as usize] { fail(127) }; i = i + 1 }
        if find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x0185 || SYM_FOUND == 0 { fail(128) }

        const seg_invalid = "ORG 190H\r\nSEG AX\r\nSEG 1234H\r\nSEG [BX]\r\nSEG\r\nNEXT: DB 7\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(seg_invalid.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(seg_invalid.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x0191 { fail(129) }
        ERR_COUNT = 0
        REC_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 4 || LC != 0x0191 || REC_LEN != 1 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 { fail(130) }
        if CAPTURE[0] != 7 || CAPTURE_ADDR[0] != 0x0190 || find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x0190 || SYM_FOUND == 0 { fail(131) }
        const seg_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        if DIAG_LEN != 72 { fail(132) }
        i = 0
        while i < 72 { if DIAG_CAPTURE[i as usize] != std.ptr.read(seg_diag.as_ptr().offset(i as! isize)) { fail(133) }; i = i + 1 }

        const esc_forward = "ORG 200H\r\nESC 0,0\r\nESC 63,7\r\nESC 8,[BX+SI+4]\r\nESC 17,[BP+4]\r\nESC 1,[BX+SI+FORWARD]\r\nFORWARD: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(esc_forward.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_forward.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        CAPTURE_LOCATIONS = 1
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x020F { fail(130) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x020F || REC_LEN != 15 || CAPTURE_LEN != 15 || CAPTURE_ADDR_LEN != 6 { fail(131) }
        const esc_forward_expected: [u8; 15] = [0xD8,0xC0,0xDF,0xFF,0xD9,0x40,0x04,0xDA,0x4E,0x04,0xD8,0x88,0x0E,0x02,0x00]
        const esc_forward_locations: [u16; 6] = [0x0200,0x0202,0x0204,0x0207,0x020A,0x020E]
        i = 0
        while i < 15 { if CAPTURE[i as usize] != esc_forward_expected[i as usize] { fail(132) }; i = i + 1 }
        i = 0
        while i < 6 { if CAPTURE_ADDR[i as usize] != esc_forward_locations[i as usize] { fail(133) }; i = i + 1 }
        if find_sym("FORWARD".as_ptr() as *mut u8, 7) != 0x020E || SYM_FOUND == 0 { fail(134) }

        const esc_forward_labels = "ORG 400H\r\nESC FSEL,0\r\nESC 1,FIMM\r\nORG 8\r\nFSEL: DB 0\r\nORG 7\r\nFIMM: DB 0\r\nORG 406H\r\nNEXT: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(esc_forward_labels.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_forward_labels.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_EVENT_COUNT = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0407 || DIAG_LEN != 34 || DIAG_EVENT_COUNT != 2 || DIAG_LINE_CAPTURE[0] != 2 || DIAG_LINE_CAPTURE[1] != 3 { fail(140) }
        const esc_forward_diag = "Undefined label\r\nUndefined label\r\n"
        i = 0
        while i < 34 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_forward_diag.as_ptr().offset(i as! isize)) { fail(141) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_EVENT_COUNT = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0x0407 || DIAG_LEN != 34 || DIAG_EVENT_COUNT != 2 || DIAG_LINE_CAPTURE[0] != 2 || DIAG_LINE_CAPTURE[1] != 3 || CAPTURE_LEN != 3 || CAPTURE_ADDR_LEN != 3 { fail(141) }
        i = 0
        while i < 34 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_forward_diag.as_ptr().offset(i as! isize)) { fail(142) }; i = i + 1 }
        const esc_forward_label_bytes: [u8; 3] = [0,0,0]
        const esc_forward_label_addresses: [u16; 3] = [8,7,0x0406]
        i = 0
        while i < 3 { if CAPTURE[i as usize] != esc_forward_label_bytes[i as usize] { fail(143) }; i = i + 1 }
        i = 0
        while i < 3 { if CAPTURE_ADDR[i as usize] != esc_forward_label_addresses[i as usize] { fail(144) }; i = i + 1 }
        if find_sym("FSEL".as_ptr() as *mut u8, 4) != 8 || SYM_FOUND == 0 || find_sym("FIMM".as_ptr() as *mut u8, 4) != 7 || SYM_FOUND == 0 || find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x0406 || SYM_FOUND == 0 { fail(144) }

        const esc_prior_equ = "SEL EQU 8\r\nIMM EQU 7\r\nORG 410H\r\nESC SEL,IMM\r\nNEXT: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(esc_prior_equ.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_prior_equ.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0413 { fail(145) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0413 || DIAG_LEN != 0 || CAPTURE_LEN != 3 || CAPTURE_ADDR_LEN != 2 { fail(146) }
        if CAPTURE[0] != 0xD9 || CAPTURE[1] != 0xC7 || CAPTURE[2] != 0 || CAPTURE_ADDR[0] != 0x0410 || CAPTURE_ADDR[1] != 0x0412 { fail(147) }

        const esc_missing_selector = "ORG 420H\r\nESC MISSING,0\r\nNEXT: DB 0\r\nEND\r\n"
        const esc_undefined_diag = "Undefined label\r\n"
        source_len = 0
        while std.ptr.read(esc_missing_selector.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_missing_selector.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0421 || DIAG_LEN != 17 { fail(148) }
        i = 0
        while i < 17 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_undefined_diag.as_ptr().offset(i as! isize)) { fail(149) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_EVENT_COUNT = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0421 || DIAG_LEN != 17 || DIAG_EVENT_COUNT != 1 || DIAG_LINE_CAPTURE[0] != 2 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 { fail(149) }
        if CAPTURE[0] != 0 || CAPTURE_ADDR[0] != 0x0420 { fail(150) }
        i = 0
        while i < 17 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_undefined_diag.as_ptr().offset(i as! isize)) { fail(151) }; i = i + 1 }

        const esc_missing_immediate = "ORG 430H\r\nESC 1,MISSING\r\nNEXT: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(esc_missing_immediate.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_missing_immediate.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0432 || DIAG_LEN != 17 { fail(152) }
        i = 0
        while i < 17 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_undefined_diag.as_ptr().offset(i as! isize)) { fail(153) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_EVENT_COUNT = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0432 || DIAG_LEN != 17 || DIAG_EVENT_COUNT != 1 || DIAG_LINE_CAPTURE[0] != 2 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 { fail(153) }
        if CAPTURE[0] != 0xD8 || CAPTURE[1] != 0 || CAPTURE_ADDR[0] != 0x0430 || CAPTURE_ADDR[1] != 0x0431 { fail(154) }
        i = 0
        while i < 17 { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_undefined_diag.as_ptr().offset(i as! isize)) { fail(155) }; i = i + 1 }

        const esc_bad = "ORG 300H\r\nESC 64,0\r\nESC -1,0\r\nESC 0,8\r\nESC 0,AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(esc_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(esc_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x0302 { fail(135) }
        ERR_COUNT = 0
        REC_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 4 || LC != 0x0302 || REC_LEN != 2 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 { fail(136) }
        if CAPTURE[0] != 0xD8 || CAPTURE[1] != 0xD8 || CAPTURE_ADDR[0] != 0x0300 || CAPTURE_ADDR[1] != 0x0301 { fail(137) }
        const esc_bad_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\nInvalid operands\r\n"
        if DIAG_LEN != 78 { fail(138) }
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(esc_bad_diag.as_ptr().offset(i as! isize)) { fail(139) }; i = i + 1 }

        const bad_8086: [*mut u8; 3] = ["SBC AL, AX".as_ptr() as *mut u8, "SEG AX".as_ptr() as *mut u8, "ESC 64, AX".as_ptr() as *mut u8]
        const bad_end: [u8; 7] = [13, 10, 69, 78, 68, 13, 10]

        i = 0
        while i < 3 {
            SRC_LEN = 0
            while std.ptr.read(bad_8086[i as usize].offset(SRC_LEN as! isize)) != 0 {
                SRC_LEN = SRC_LEN + 1
            }
            var j: u16 = 0
            while j < SRC_LEN {
                std.ptr.write(SRCBUF.as_mut_ptr().offset(j as! isize), std.ptr.read(bad_8086[i as usize].offset(j as! isize)))
                j = j + 1
            }
            var k: u16 = 0
            while k < 7 {
                std.ptr.write(SRCBUF.as_mut_ptr().offset((SRC_LEN + k) as! isize), bad_end[k as usize])
                k = k + 1
            }
            SRC_LEN = SRC_LEN + 7
            ERR_COUNT = 0
            DONE_FLAG = 0
            SYM_CNT = 0
            LC = 0
            run_pass(1)
            if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0 { fail(120 + i as! u8) }
            ERR_COUNT = 0
            REC_LEN = 0
            CAPTURE_LEN = 0
            LC = 0
            run_pass(2)
            if ERR_COUNT != 1 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(124 + i as! u8) }
            i = i + 1
        }

        const dm_forward = "ORG 7FH\r\nDM 1+FORWARD\r\nFORWARD: DB 0\r\nDM 1+FORWARD\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_forward.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_forward.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0082 { fail(110) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0082 || CAPTURE_LEN != 3 { fail(111) }
        if CAPTURE[0] != 1 || CAPTURE[1] != 0 || CAPTURE[2] != 0x81 { fail(112) }

        const dm_unresolved = "ORG 200H\r\nDM 1+MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_unresolved.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_unresolved.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0201 { fail(113) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LC != 0x0201 || CAPTURE_LEN != 1 { fail(114) }
        if CAPTURE[0] != 0 { fail(115) }

        const unresolved_data = "ORG 200H\r\nDB MISSING,1+MISSING,11H\r\nDW MISSING,MISSING+1234H,5678H\r\nDM MISSING+2,3\r\nDM 4,1+MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unresolved_data.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unresolved_data.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x020D { fail(127) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 4 || LC != 0x020D || CAPTURE_LEN != 13 { fail(128) }
        const unresolved_data_expected: [u8; 13] = [0,0,0x11,0,0,0,0,0x78,0x56,0,0x83,4,0]
        i = 0
        while i < 13 { if CAPTURE[i as usize] != unresolved_data_expected[i as usize] { fail(129) }; i = i + 1 }

        const dm_unresolved_large_addend = "ORG 220H\r\nDM MISSING+1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_unresolved_large_addend.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_unresolved_large_addend.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0221 { fail(132) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LC != 0x0221 || CAPTURE_LEN != 1 || CAPTURE[0] != 0 { fail(133) }

        const unresolved = "ORG 200H\r\nJP MISSING\r\nEND\r\n"
        const near_fixups = "ORG 120H\r\nBACK: DB 0\r\nJMP BACK\r\nCALL BACK\r\nJMP BX\r\nCALL BX\r\nJMP FORWARD\r\nCALL FORWARD\r\nFORWARD: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(near_fixups.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(near_fixups.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0132 { fail(116) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0120 || find_sym("FORWARD".as_ptr() as *mut u8, 7) != 0x0131 { fail(117) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0132 || CAPTURE_LEN != 18 { fail(118) }
        const near_fixup_expected: [u8; 18] = [0x00, 0xE9,0xFC,0xFF, 0xE8,0xF9,0xFF, 0xFF,0xE3, 0xFF,0xD3, 0xE9,0x03,0x00, 0xE8,0x00,0x00, 0x00]
        i = 0
        while i < 18 { if CAPTURE[i as usize] != near_fixup_expected[i as usize] { fail(119) }; i = i + 1 }

        const unresolved_near = "ORG 130H\r\nJMP MISSING\r\nCALL MISSING\r\nJMP MISSING+3\r\nCALL 3+MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unresolved_near.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unresolved_near.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x013C { fail(120) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        LISTING_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        ROUTE_CAPTURE_ACTIVE = 1
        PRN_MODE = 4
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 4 || LC != 0x013C || CAPTURE_LEN != 12 { fail(121) }
        if DIAG_LEN != 68 { fail(130) }
        const unresolved_near_listing = "0130 E9 00 00              0002 JMP MISSING\r\n0133 E8 00 00              0003 CALL MISSING\r\n0136 E9 00 00              0004 JMP MISSING+3\r\n0139 E8 00 00              0005 CALL 3+MISSING\r\n"
        var unresolved_listing_len: u16 = 0
        while std.ptr.read(unresolved_near_listing.as_ptr().offset(unresolved_listing_len as! isize)) != 0 { unresolved_listing_len = unresolved_listing_len + 1 }
        if LISTING_LEN != unresolved_listing_len { fail(131) }
        const unresolved_near_expected: [u8; 12] = [0xE9,0,0, 0xE8,0,0, 0xE9,0,0, 0xE8,0,0]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != unresolved_near_expected[i as usize] { fail(122) }; i = i + 1 }
        const unresolved_near_diag = "Undefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(unresolved_near_diag.as_ptr().offset(i as! isize)) { fail(123) }; i = i + 1 }
        i = 0
        while i < LISTING_LEN { if LISTING_CAPTURE[i as usize] != std.ptr.read(unresolved_near_listing.as_ptr().offset(i as! isize)) { fail(124) }; i = i + 1 }

        const invalid_near = "ORG 140H\r\nJMP ES\r\nCALL DS\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(invalid_near.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(invalid_near.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0140 { fail(125) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 2 || LC != 0x0140 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(126) }

        const align_dm = "ORG 100H\r\nDB 0AAH\r\nALIGN\r\nDM \"XY\", 34H\r\nALIGN\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(align_dm.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(align_dm.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0106 { fail(90) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0106 || CAPTURE_LEN != 4 { fail(91) }
        const align_dm_expected: [u8; 4] = [0xAA,0x58,0x59,0xB4]
        i = 0
        while i < 4 { if CAPTURE[i as usize] != align_dm_expected[i as usize] { fail(92) }; i = i + 1 }

        const bad_align_dm = "ORG 100H\r\nDB 0AAH\r\nALIGN\r\nDM \"XY\", 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(bad_align_dm.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(bad_align_dm.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0104 { fail(102) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LC != 0x0104 || CAPTURE_LEN != 3 || CAPTURE[0] != 0xAA || CAPTURE[1] != 0x58 || CAPTURE[2] != 0x59 { fail(103) }

        const dm_limits = "ORG 500H\r\nDM -256,-1,0,255,2 DUP(34H)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_limits.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_limits.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0506 { fail(95) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0506 || CAPTURE_LEN != 6 { fail(96) }
        const dm_limits_expected: [u8; 6] = [0x00,0xFF,0x00,0xFF,0x34,0xB4]
        i = 0
        while i < 6 { if CAPTURE[i as usize] != dm_limits_expected[i as usize] { fail(97) }; i = i + 1 }

        const dm_oversize = "DM 1234H,-257\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_oversize.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_oversize.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0 { fail(98) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LC != 0 || CAPTURE_LEN != 0 { fail(99) }

        const empty_dm_lists = "DB\r\nDM\r\nDB 1,\r\nDM 2,\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(empty_dm_lists.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(empty_dm_lists.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 2 { fail(100) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 4 || LC != 2 || REC_LEN != 2 || CAPTURE_LEN != 2 || CAPTURE[0] != 1 || CAPTURE[1] != 2 { fail(101) }

        const bad_align = "ALIGN 2\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(bad_align.as_ptr().offset(source_len as! isize)) != 0 {
            source_len = source_len + 1
        }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(bad_align.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0 { fail(93) }
        ERR_COUNT = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || REC_LEN != 0 || LC != 0 { fail(94) }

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
        if std.ptr.read(REC.as_mut_ptr()) != 0xEB || std.ptr.read(REC.as_mut_ptr().offset(1)) != 0 { fail(34) }

        const ea = "ORG 500H\r\nMOV AX,[BX]\r\nMOV AX,[BX+4]\r\nMOV AX,[BX+127]\r\nMOV AX,[BX+128]\r\nMOV AX,[BX-128]\r\nMOV AX,[BX-129]\r\nMOV AX,[1234H]\r\nMOV AX,[BX+TARGET-500H]\r\nTARGET: DB 0\r\nFLD S [BX]\r\nFLD S [BX+4]\r\nFLD S [BX+127]\r\nFLD S [BX+128]\r\nFLD S [BX-128]\r\nFLD S [BX-129]\r\nFLD S [1234H]\r\nFLD S [BX+TARGET-500H]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(ea.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(ea.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x053D { fail(252) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 { fail(253) }
        if LC != 0x053D { fail(254) }
        if CAPTURE_LEN != 61 { fail(255) }
        if CAPTURE_ADDR_LEN != 17 { fail(249) }
        const ea_expected: [u8; 61] = [0x8B,0x07, 0x8B,0x47,0x04, 0x8B,0x47,0x7F, 0x8B,0x87,0x80,0x00, 0x8B,0x47,0x80, 0x8B,0x87,0x7F,0xFF, 0xA1,0x34,0x12, 0x8B,0x87,0x1A,0x00, 0x00, 0x9B,0xD9,0x07, 0x9B,0xD9,0x47,0x04, 0x9B,0xD9,0x47,0x7F, 0x9B,0xD9,0x87,0x80,0x00, 0x9B,0xD9,0x47,0x80, 0x9B,0xD9,0x87,0x7F,0xFF, 0x9B,0xD9,0x06,0x34,0x12, 0x9B,0xD9,0x47,0x1A]
        i = 0
        while i < 61 { if CAPTURE[i as usize] != ea_expected[i as usize] { fail(30 + i as! u8) }; i = i + 1 }
        const ea_locations: [u16; 17] = [0x0500,0x0502,0x0505,0x0508,0x050C,0x050F,0x0513,0x0516,0x051A,0x051B,0x051E,0x0522,0x0526,0x052B,0x052F,0x0534,0x0539]
        i = 0
        while i < 17 { if CAPTURE_ADDR[i as usize] != ea_locations[i as usize] { fail(100 + i as! u8) }; i = i + 1 }

        const x87_compare_control = "ORG 700H\r\nFCOM ST(3)\r\nFCOMP ST(2)\r\nFCOM S [BX]\r\nFCOMP L [BP+4]\r\nFCOMPP\r\nFDISI\r\nFENI\r\nFINIT\r\nFXAM\r\nFNCOM ST(1)\r\nFNCOMP S [DI]\r\nFNDISI\r\nFNENI\r\nFNINIT\r\nFNXAM\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_compare_control.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_compare_control.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0728 { fail(90) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0728 || CAPTURE_LEN != 40 || CAPTURE_ADDR_LEN != 15 { fail(91) }
        const compare_control_expected: [u8; 40] = [0x9B,0xD8,0xD3, 0x9B,0xD8,0xDA, 0x9B,0xD8,0x17, 0x9B,0xDC,0x5E,0x04, 0x9B,0xDE,0xD9, 0x9B,0xDB,0xE1, 0x9B,0xDB,0xE0, 0x9B,0xDB,0xE3, 0x9B,0xD9,0xE5, 0xD8,0xD1, 0xD8,0x1D, 0xDB,0xE1, 0xDB,0xE0, 0xDB,0xE3, 0xD9,0xE5]
        i = 0
        while i < 40 { if CAPTURE[i as usize] != compare_control_expected[i as usize] { fail(92) }; i = i + 1 }

        const x87_compare_bad = "ORG 700H\r\nFCOMP T [BX]\r\nFCOMP W [BX]\r\nFCOM AX\r\nFCOMPP ST(0)\r\nFINIT AX\r\nFXAM [BX]\r\nFOP\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_compare_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_compare_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 7 || DONE_FLAG == 0 || LC != 0x0700 { fail(93) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 7 || LC != 0x0700 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(94) }

        const x87_memory_control = "ORG 740H\r\nFBLD T [BX]\r\nFBSTP [BP+4]\r\nFLDCW W,[DI]\r\nFLDENV [BX+SI]\r\nFRSTOR [1234H]\r\nFSAVE [BX]\r\nFSTCW [SI]\r\nFSTENV [BP]\r\nFSTSW B [DI]\r\nFNBLD [SI]\r\nFNBSTP [BX]\r\nFNSAVE [DI]\r\nFNSTCW [BX+4]\r\nFNSTENV [DI]\r\nFNSTSW [SI]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory_control.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory_control.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x076C { fail(95) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x076C || CAPTURE_LEN != 44 || CAPTURE_ADDR_LEN != 15 { fail(96) }
        const memory_control_locations: [u16; 15] = [0x0740,0x0743,0x0747,0x074A,0x074D,0x0752,0x0755,0x0758,0x075C,0x075F,0x0761,0x0763,0x0765,0x0768,0x076A]
        const memory_control_expected: [u8; 44] = [0x9B,0xDF,0x27, 0x9B,0xDF,0x76,0x04, 0x9B,0xD9,0x2D, 0x9B,0xD9,0x20, 0x9B,0xDD,0x26,0x34,0x12, 0x9B,0xDD,0x37, 0x9B,0xD9,0x3C, 0x9B,0xD9,0x76,0x00, 0x9B,0xDD,0x3D, 0xDF,0x24, 0xDF,0x37, 0xDD,0x35, 0xD9,0x7F,0x04, 0xD9,0x35, 0xDD,0x3C]
        i = 0
        while i < 15 { if CAPTURE_ADDR[i as usize] != memory_control_locations[i as usize] { fail(97) }; i = i + 1 }
        i = 0
        while i < 44 {
            if CAPTURE[i as usize] != memory_control_expected[i as usize] {
                print("memory control byte mismatch index={i} actual={CAPTURE[i as usize]} expected={memory_control_expected[i as usize]}")
                fail(98)
            }
            i = i + 1
        }

        const x87_memory_control_bad = "FSTCW AX\r\nFNSTSW AX\r\nFBLD W AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_memory_control_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_memory_control_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0 { fail(99) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 3 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(100) }
    }

    unsafe {
        const x87_defaults = "ORG 700H\r\nFXCH\r\nFXCH ST\r\nFXCH ST(0)\r\nFXCH ST(7)\r\nFNXCH\r\nFNXCH ST(0)\r\nFNXCH ST(7)\r\nFFREE ST\r\nFNFREE ST\r\nFNFREE ST(7)\r\nEND\r\n"
        var source_len: u16 = 0
        while std.ptr.read(x87_defaults.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        var i: u16 = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_defaults.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0719 { fail(101) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0719 || CAPTURE_LEN != 25 || CAPTURE_ADDR_LEN != 10 { fail(102) }
        const x87_default_addresses: [u16; 10] = [0x0700,0x0703,0x0706,0x0709,0x070C,0x070E,0x0710,0x0712,0x0715,0x0717]
        const x87_default_expected: [u8; 25] = [0x9B,0xD9,0xC9, 0x9B,0xD9,0xC8, 0x9B,0xD9,0xC8, 0x9B,0xD9,0xCF, 0xD9,0xC9, 0xD9,0xC8, 0xD9,0xCF, 0x9B,0xDD,0xC0, 0xDD,0xC0, 0xDD,0xC7]
        i = 0
        while i < 10 { if CAPTURE_ADDR[i as usize] != x87_default_addresses[i as usize] { fail(103) }; i = i + 1 }
        i = 0
        while i < 25 { if CAPTURE[i as usize] != x87_default_expected[i as usize] { fail(104) }; i = i + 1 }

        const x87_defaults_bad = "FNFREE\r\nFXCH ST(8)\r\nFNXCH ST(-1)\r\nFXCH ST(0), ST(1)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(x87_defaults_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_defaults_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0 { fail(105) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 4 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(106) }
    }
    unsafe {
        const x87_omitted = "ORG 800H\r\nFADD\r\nFMUL\r\nFSUB\r\nFSUBR\r\nFDIV\r\nFDIVR\r\nFNADD\r\nFNSUB\r\nFNDIVR\r\nFCOM\r\nFCOMP\r\nFNCOM\r\nFNCOMP\r\nEND\r\n"
        var source_len: u16 = 0
        while std.ptr.read(x87_omitted.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        var i: u16 = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(x87_omitted.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0822 { fail(107) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0822 || CAPTURE_LEN != 34 || CAPTURE_ADDR_LEN != 13 { fail(108) }
        const omitted_locations: [u16; 13] = [0x0800,0x0803,0x0806,0x0809,0x080C,0x080F,0x0812,0x0814,0x0816,0x0818,0x081B,0x081E,0x0820]
        const omitted_expected: [u8; 34] = [0x9B,0xD8,0xC1, 0x9B,0xD8,0xC9, 0x9B,0xD8,0xE9, 0x9B,0xD8,0xE1, 0x9B,0xD8,0xF9, 0x9B,0xD8,0xF1, 0xD8,0xC1, 0xD8,0xE9, 0xD8,0xF1, 0x9B,0xD8,0xD1, 0x9B,0xD8,0xD9, 0xD8,0xD1, 0xD8,0xD9]
        i = 0
        while i < 13 { if CAPTURE_ADDR[i as usize] != omitted_locations[i as usize] { fail(109) }; i = i + 1 }
        i = 0
        while i < 34 { if CAPTURE[i as usize] != omitted_expected[i as usize] { fail(110) }; i = i + 1 }

        const locations = "BASE EQU 100H\r\nRES EQU 0\r\nORG BASE+0\r\nBACK: DB 11H\r\nPUT 200H+100H\r\nDS RES+0\r\nDB 22H\r\nORG 102H\r\nDB 33H\r\nPUT 201H\r\nDB 44H\r\nJMP BACK\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(locations.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(locations.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0107 { fail(120) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0100 { fail(121) }
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0107 || CAPTURE_LEN != 7 || CAPTURE_ADDR_LEN != 5 { fail(122) }
        const location_bytes: [u8; 7] = [0x11,0x22,0x33,0x44,0xE9,0xF9,0xFF]
        const location_lines: [u16; 5] = [0x0100,0x0101,0x0102,0x0103,0x0104]
        i = 0
        while i < 7 { if CAPTURE[i as usize] != location_bytes[i as usize] { fail(123) }; i = i + 1 }
        i = 0
        while i < 5 { if CAPTURE_ADDR[i as usize] != location_lines[i as usize] { fail(124) }; i = i + 1 }
        if REC_LEN != 0 || HEX_CAPTURE_LEN != 53 { fail(125) }
        const hex_records = ":0101000011ED\r\n:020300002233A6\r\n:0402010044E9F9FFD4\r\n"
        i = 0
        while i < 53 {
            if HEX_CAPTURE[i as usize] != std.ptr.read(hex_records.as_ptr().offset(i as! isize)) { fail(126) }
            i = i + 1
        }

        const org_without_put = "ORG 100H\r\nSTART: DB 11H\r\nORG 110H\r\nFUTURE: DB 22H\r\nJMP START\r\nJMP FUTURE\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(org_without_put.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(org_without_put.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0117 { fail(127) }
        if find_sym("START".as_ptr() as *mut u8, 5) != 0x0100 || find_sym("FUTURE".as_ptr() as *mut u8, 6) != 0x0110 { fail(128) }
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0117 || OUT_LC != 0x0108 || CAPTURE_LEN != 8 || CAPTURE_ADDR_LEN != 4 { fail(129) }
        const no_put_bytes: [u8; 8] = [0x11,0x22,0xE9,0xEC,0xFF,0xE9,0xF9,0xFF]
        const no_put_locations: [u16; 4] = [0x0100,0x0110,0x0111,0x0114]
        i = 0
        while i < 8 { if CAPTURE[i as usize] != no_put_bytes[i as usize] { fail(130) }; i = i + 1 }
        i = 0
        while i < 4 { if CAPTURE_ADDR[i as usize] != no_put_locations[i as usize] { fail(131) }; i = i + 1 }
        const no_put_records = ":080100001122E9ECFFE9F9FF0F\r\n"
        if HEX_CAPTURE_LEN != 29 { fail(132) }
        i = 0
        while i < 29 { if HEX_CAPTURE[i as usize] != std.ptr.read(no_put_records.as_ptr().offset(i as! isize)) { fail(133) }; i = i + 1 }

        const forward_across_locations = "ORG 100H\r\nJMP FUTURE\r\nPUT 300H\r\nDB 33H\r\nORG 110H\r\nFUTURE: DB 44H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(forward_across_locations.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(forward_across_locations.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0111 { fail(134) }
        if find_sym("FUTURE".as_ptr() as *mut u8, 6) != 0x0110 { fail(135) }
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0111 || OUT_LC != 0x0302 || CAPTURE_LEN != 5 || CAPTURE_ADDR_LEN != 3 { fail(136) }
        const forward_bytes: [u8; 5] = [0xE9,0x0D,0x00,0x33,0x44]
        const forward_locations: [u16; 3] = [0x0100,0x0103,0x0110]
        i = 0
        while i < 5 { if CAPTURE[i as usize] != forward_bytes[i as usize] { fail(137) }; i = i + 1 }
        i = 0
        while i < 3 { if CAPTURE_ADDR[i as usize] != forward_locations[i as usize] { fail(138) }; i = i + 1 }
        const forward_records = ":03010000E90D0006\r\n:02030000334484\r\n"
        if HEX_CAPTURE_LEN != 36 { fail(139) }
        i = 0
        while i < 36 { if HEX_CAPTURE[i as usize] != std.ptr.read(forward_records.as_ptr().offset(i as! isize)) { fail(140) }; i = i + 1 }

        const missing_location_operands = "ORG\r\nPUT\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(missing_location_operands.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(missing_location_operands.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0 { fail(141) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(142) }

        const bad_location_symbols = "ORG 100H\r\nORG LATER\r\nPUT MISSING\r\nDS LATER\r\nLATER: DB 11H\r\nORG LATER\r\nTAIL: DB 22H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(bad_location_symbols.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(bad_location_symbols.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        OUT_LC = 0x100
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0101 { fail(145) }
        if find_sym("LATER".as_ptr() as *mut u8, 5) != 0x0100 || SYM_FOUND == 0 { fail(146) }
        if find_sym("TAIL".as_ptr() as *mut u8, 4) != 0x0100 || SYM_FOUND == 0 { fail(152) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        OUT_LC = 0x100
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 3 || LC != 0x0101 || OUT_LC != 0x0102 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 { fail(147) }
        if CAPTURE[0] != 0x11 || CAPTURE[1] != 0x22 || CAPTURE_ADDR[0] != 0x0100 || CAPTURE_ADDR[1] != 0x0100 { fail(148) }
        const location_diag = "Invalid operands\r\nUndefined label\r\nInvalid operands\r\n"
        if DIAG_LEN != 53 || HEX_CAPTURE_LEN != 17 { fail(149) }
        i = 0
        while i < 53 { if DIAG_CAPTURE[i as usize] != std.ptr.read(location_diag.as_ptr().offset(i as! isize)) { fail(150) }; i = i + 1 }
        const location_hex = ":020100001122CA\r\n"
        i = 0
        while i < 17 { if HEX_CAPTURE[i as usize] != std.ptr.read(location_hex.as_ptr().offset(i as! isize)) { fail(151) }; i = i + 1 }

        const defined_location_symbols = "ORG 100H\r\nBACK: DB 11H\r\nDS $-BACK\r\nORG BACK+4\r\nPUT BACK\r\nDB 22H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(defined_location_symbols.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(defined_location_symbols.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        OUT_LC = 0x0100
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0105 || OUT_LC != 0x0101 { fail(153) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0100 || SYM_FOUND == 0 { fail(154) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        OUT_LC = 0x0100
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0105 || OUT_LC != 0x0101 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 { fail(155) }
        if CAPTURE[0] != 0x11 || CAPTURE[1] != 0x22 || CAPTURE_ADDR[0] != 0x0100 || CAPTURE_ADDR[1] != 0x0104 { fail(156) }
        const defined_location_hex = ":0101000011ED\r\n:0101000022DC\r\n"
        if HEX_CAPTURE_LEN != 30 { fail(157) }
        i = 0
        while i < 30 { if HEX_CAPTURE[i as usize] != std.ptr.read(defined_location_hex.as_ptr().offset(i as! isize)) { fail(158) }; i = i + 1 }

        const malformed_location_operands = "ORG 12QH\r\nPUT 12QH\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(malformed_location_operands.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(malformed_location_operands.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0 { fail(143) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(144) }

        const quoted_data = "ORG 900H\r\nDB \"A;B\"\"C\" ; comment\r\nDW \"XY\"\r\nDM 'M;N'\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(quoted_data.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(quoted_data.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x090C { fail(145) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x090C || CAPTURE_LEN != 12 || CAPTURE_ADDR_LEN != 3 { fail(146) }
        const quoted_bytes: [u8; 12] = [0x41,0x3B,0x42,0x22,0x43, 0x58,0x00,0x59,0x00, 0x4D,0x3B,0xCE]
        const quoted_locations: [u16; 3] = [0x0900,0x0905,0x0909]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != quoted_bytes[i as usize] { fail(147) }; i = i + 1 }
        i = 0
        while i < 3 { if CAPTURE_ADDR[i as usize] != quoted_locations[i as usize] { fail(148) }; i = i + 1 }
        const quoted_record = ":0C010000413B422243580059004D3BCEC9\r\n"
        if HEX_CAPTURE_LEN != 37 { fail(151) }
        i = 0
        while i < 37 { if HEX_CAPTURE[i as usize] != std.ptr.read(quoted_record.as_ptr().offset(i as! isize)) { fail(152) }; i = i + 1 }

        const dm_split_records = "ORG 910H\r\nDM '1234567890123456',34H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(dm_split_records.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(dm_split_records.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0921 { fail(153) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 0 || LC != 0x0921 || CAPTURE_LEN != 17 { fail(154) }
        const dm_split_bytes: [u8; 17] = [0x31,0x32,0x33,0x34,0x35,0x36,0x37,0x38,0x39,0x30,0x31,0x32,0x33,0x34,0x35,0x36,0xB4]
        i = 0
        while i < 17 { if CAPTURE[i as usize] != dm_split_bytes[i as usize] { fail(155) }; i = i + 1 }
        const dm_split_hex = ":1101000031323334353637383930313233343536B4F8\r\n"
        if HEX_CAPTURE_LEN != 47 { fail(156) }
        i = 0
        while i < 47 { if HEX_CAPTURE[i as usize] != std.ptr.read(dm_split_hex.as_ptr().offset(i as! isize)) { fail(157) }; i = i + 1 }

        const address_and_quotes = "ORG 100H\r\nDW $, $\r\nDB \"AB\"+1\r\nDW \"AB\"+1\r\nDM \"AB\"+1\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(address_and_quotes.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(address_and_quotes.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x010C { fail(158) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x010C || CAPTURE_LEN != 12 || CAPTURE_ADDR_LEN != 4 { fail(159) }
        const address_quote_bytes: [u8; 12] = [0x00,0x01,0x00,0x01,0x41,0x43,0x41,0x00,0x43,0x00,0x41,0xC3]
        const address_quote_locations: [u16; 4] = [0x0100,0x0104,0x0106,0x010A]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != address_quote_bytes[i as usize] { fail(160) }; i = i + 1 }
        i = 0
        while i < 4 { if CAPTURE_ADDR[i as usize] != address_quote_locations[i as usize] { fail(161) }; i = i + 1 }
        const address_quote_hex = ":0C0100000001000141434100430041C3E5\r\n"
        if HEX_CAPTURE_LEN != 37 { fail(162) }
        i = 0
        while i < 37 { if HEX_CAPTURE[i as usize] != std.ptr.read(address_quote_hex.as_ptr().offset(i as! isize)) { fail(163) }; i = i + 1 }

        const malformed_factors = "ORG 200H\r\nDB 'A\r\nDB \"A\r\nDB 'AB'\r\nDB -'AB'\r\nDB 4/0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(malformed_factors.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(malformed_factors.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 5 || DONE_FLAG == 0 { fail(164) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 5 { fail(165) }

        const malformed_strings = "DB \"\"\r\nDW 'A\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(malformed_strings.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(malformed_strings.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        const malformed_string_diag = "Zero-length string illegal\r\nEnd of string not found\r\n"
        if ERR_COUNT != 2 || DONE_FLAG == 0 || DIAG_LEN != 53 { fail(149) }
        i = 0
        while i < 53 { if DIAG_CAPTURE[i as usize] != std.ptr.read(malformed_string_diag.as_ptr().offset(i as! isize)) { fail(150) }; i = i + 1 }
        ERR_COUNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || DIAG_LEN != 53 { fail(173) }
        i = 0
        while i < 53 { if DIAG_CAPTURE[i as usize] != std.ptr.read(malformed_string_diag.as_ptr().offset(i as! isize)) { fail(174) }; i = i + 1 }

        const quoted_limits = "ORG 0A00H\r\nDB \"\"\r\nDB \"A\"+190\r\nDB \"A\"-321\r\nDM \"A\"+190\r\nDM \"A\"-321\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(quoted_limits.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(quoted_limits.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0A04 { fail(166) }
        const quoted_limit_diag = "Zero-length string illegal\r\n"
        if DIAG_LEN != 28 { fail(167) }
        i = 0
        while i < 28 { if DIAG_CAPTURE[i as usize] != std.ptr.read(quoted_limit_diag.as_ptr().offset(i as! isize)) { fail(168) }; i = i + 1 }
        ERR_COUNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0A04 || CAPTURE_LEN != 4 || CAPTURE_ADDR_LEN != 4 || DIAG_LEN != 28 { fail(169) }
        const quoted_limit_bytes: [u8; 4] = [0xFF,0x00,0xFF,0x80]
        const quoted_limit_locations: [u16; 4] = [0x0A00,0x0A01,0x0A02,0x0A03]
        i = 0
        while i < 4 { if CAPTURE[i as usize] != quoted_limit_bytes[i as usize] { fail(170) }; i = i + 1 }
        i = 0
        while i < 4 { if CAPTURE_ADDR[i as usize] != quoted_limit_locations[i as usize] { fail(171) }; i = i + 1 }
        i = 0
        while i < 28 { if DIAG_CAPTURE[i as usize] != std.ptr.read(quoted_limit_diag.as_ptr().offset(i as! isize)) { fail(172) }; i = i + 1 }

        const long_numbers = "ORG 1200H\r\nDB 00000000000000000000000000000001\r\nDW 65537\r\nDB 00000000000000000000000000000001H\r\nDB 0x00000000000000000000000000010001\r\nDW 11111111111111111B\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(long_numbers.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(long_numbers.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x1207 { fail(166) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x1207 || CAPTURE_LEN != 7 || CAPTURE_ADDR_LEN != 5 { fail(167) }
        const long_number_bytes: [u8; 7] = [0x01,0x01,0x00,0x01,0x01,0xFF,0xFF]
        const long_number_locations: [u16; 5] = [0x1200,0x1201,0x1203,0x1204,0x1205]
        i = 0
        while i < 7 { if CAPTURE[i as usize] != long_number_bytes[i as usize] { fail(168) }; i = i + 1 }
        i = 0
        while i < 5 { if CAPTURE_ADDR[i as usize] != long_number_locations[i as usize] { fail(169) }; i = i + 1 }

        const bad_numbers = "ORG 1300H\r\nDB 0x\r\nDB 000000000000000QH\r\nDB 000000000000000000000000000000000000000G\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(bad_numbers.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(bad_numbers.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x1300 { fail(170) }
        ERR_COUNT = 0
        DIAG_LEN = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x1300 || REC_LEN != 0 || CAPTURE_LEN != 0 || CAPTURE_ADDR_LEN != 0 || DIAG_LEN != 36 { fail(171) }
        const bad_number_diag = "Bad number\r\nBad number\r\nBad number\r\n"
        i = 0
        while i < 36 {
            if DIAG_CAPTURE[i as usize] != std.ptr.read(bad_number_diag.as_ptr().offset(i as! isize)) { fail(174) }

        const malformed_data = "ORG 1300H\r\nDB 12QH,7\r\nFIRST: DB 1,102B,2\r\nSECOND: DW 3,0xG,4\r\nAFTER: DB 65535,65536,10000B,0x10001\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(malformed_data.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(malformed_data.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(1)
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x1307 { fail(175) }
        if find_sym("FIRST".as_ptr() as *mut u8, 5) != 0x1300 || SYM_FOUND == 0 { fail(176) }
        if find_sym("SECOND".as_ptr() as *mut u8, 6) != 0x1301 || SYM_FOUND == 0 { fail(177) }
        if find_sym("AFTER".as_ptr() as *mut u8, 5) != 0x1303 || SYM_FOUND == 0 { fail(178) }
        ERR_COUNT = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x1307 || CAPTURE_LEN != 7 || CAPTURE_ADDR_LEN != 3 || DIAG_LEN != 36 { fail(179) }
        const malformed_bytes: [u8; 7] = [1,3,0,0xFF,0,16,1]
        const malformed_addresses: [u16; 3] = [0x1300,0x1301,0x1303]
        i = 0
        while i < 7 { if CAPTURE[i as usize] != malformed_bytes[i as usize] { fail(180) }; i = i + 1 }
        i = 0
        while i < 3 { if CAPTURE_ADDR[i as usize] != malformed_addresses[i as usize] { fail(181) }; i = i + 1 }
        i = 0
        while i < 36 { if DIAG_CAPTURE[i as usize] != std.ptr.read(bad_number_diag.as_ptr().offset(i as! isize)) { fail(182) }; i = i + 1 }
            i = i + 1
        }

        const record_source = "ORG 100H\r\nDB \"ABCDEFGHIJKLMNOPQRSTUVWXYZ\"\r\nDB \"Z\"\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(record_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(record_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x011B { fail(174) }
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        flush_rec()
        write_eof()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x011B || CAPTURE_LEN != 27 || CAPTURE_ADDR_LEN != 2 || HEX_CAPTURE_LEN != 94 { fail(175) }
        if CAPTURE_ADDR[0] != 0x0100 || CAPTURE_ADDR[1] != 0x011A { fail(176) }
        i = 0
        while i < 26 {
            if CAPTURE[i as usize] != (65 + i) as! u8 { fail(177) }
            i = i + 1
        }
        if CAPTURE[26] != 0x5A { fail(178) }
        if HEX_CAPTURE[0] != 58 || HEX_CAPTURE[1] != 0x31 || HEX_CAPTURE[2] != 0x41 ||
            HEX_CAPTURE[3] != 0x30 || HEX_CAPTURE[4] != 0x31 || HEX_CAPTURE[5] != 0x30 || HEX_CAPTURE[6] != 0x30 ||
            HEX_CAPTURE[7] != 0x30 || HEX_CAPTURE[8] != 0x30 { fail(179) }
        i = 0
        while i < 26 {
            const value = ((hex_digit_val(HEX_CAPTURE[(9 + i * 2) as usize]) as! u16) << 4) |
                (hex_digit_val(HEX_CAPTURE[(10 + i * 2) as usize]) as! u16)
            if value != 65 + i { fail(180) }
            i = i + 1
        }
        if HEX_CAPTURE[61] != 0x30 || HEX_CAPTURE[62] != 0x36 || HEX_CAPTURE[63] != 13 || HEX_CAPTURE[64] != 10 { fail(181) }
        if HEX_CAPTURE[65] != 58 || HEX_CAPTURE[66] != 0x30 || HEX_CAPTURE[67] != 0x31 ||
            HEX_CAPTURE[68] != 0x30 || HEX_CAPTURE[69] != 0x31 || HEX_CAPTURE[70] != 0x31 || HEX_CAPTURE[71] != 0x41 ||
            HEX_CAPTURE[72] != 0x30 || HEX_CAPTURE[73] != 0x30 || HEX_CAPTURE[74] != 0x35 || HEX_CAPTURE[75] != 0x41 ||
            HEX_CAPTURE[76] != 0x38 || HEX_CAPTURE[77] != 0x41 || HEX_CAPTURE[78] != 13 || HEX_CAPTURE[79] != 10 { fail(182) }
        if HEX_CAPTURE[80] != 58 { fail(183) }
        i = 81
        while i < 91 { if HEX_CAPTURE[i as usize] != 48 { fail(184) }; i = i + 1 }
        if HEX_CAPTURE[91] != 13 || HEX_CAPTURE[92] != 10 || HEX_CAPTURE[93] != 0x1A { fail(185) }
        println("ASM_HEX_STREAM_BEGIN")
        i = 0
        while i < HEX_CAPTURE_LEN {
            println("{HEX_CAPTURE[i as usize]}")
            i = i + 1
        }
        println("ASM_HEX_STREAM_END")

        const boundary_gaps = "ORG 100H\r\nDB \"ABCDEFGHIJKLMNOPQRSTUVWXY\"\r\nDB \"Z!\"\r\nORG 200H\r\nDB 0AAH,0BBH\r\nDS 2\r\nDB 0CCH\r\nPUT 300H\r\nDB 0DDH\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(boundary_gaps.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(boundary_gaps.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0206 { fail(230) }
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        flush_rec()
        write_eof()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0206 || CAPTURE_LEN != 31 || CAPTURE_ADDR_LEN != 5 { fail(231) }
        const boundary_addresses: [u16; 5] = [0x0100,0x0119,0x0200,0x0204,0x0205]
        i = 0
        while i < 5 {
            if CAPTURE_ADDR[i as usize] != boundary_addresses[i as usize] { fail(232) }
            i = i + 1
        }
        const boundary_hex = ":1A0100004142434445464748494A4B4C4D4E4F505152535455565758595A06\r\n:03011A0021AABB5C\r\n:01011F00CC13\r\n:01030000DD1F\r\n:0000000000\r\n"
        var boundary_hex_len: u16 = 0
        while std.ptr.read(boundary_hex.as_ptr().offset(boundary_hex_len as! isize)) != 0 { boundary_hex_len = boundary_hex_len + 1 }
        if boundary_hex_len != HEX_CAPTURE_LEN - 1 { fail(233) }
        i = 0
        while i < boundary_hex_len {
            if HEX_CAPTURE[i as usize] != std.ptr.read(boundary_hex.as_ptr().offset(i as! isize)) { fail(234) }
            i = i + 1
        }
        if HEX_CAPTURE[(HEX_CAPTURE_LEN - 1) as usize] != 0x1A { fail(235) }

        const listing_source = "DB \"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ\""
        source_len = 0
        while std.ptr.read(listing_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len {
            std.ptr.write(LINEBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(listing_source.as_ptr().offset(i as! isize)))
            std.ptr.write(ORIGBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(listing_source.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        LINE_LEN = source_len
        ORIG_LEN = source_len
        LINE_TOO_LONG = 0
        P = 0
        COND_ACTIVE = 1
        PASS = 2
        LINE_NO = 0
        LC = 0x0123
        OUT_LC = 0x0500
        REC_LEN = 0
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        process_line()
        flush_rec()
        write_eof()
        HEX_CAPTURE_ACTIVE = 0
        if LC != 0x0147 || OUT_LC != 0x0524 { fail(186) }
        const expected_listing = "0123 30 31 32 33 34 35 36  0000 DB \"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ\"\r\n     37 38 39 41 42 43 44 \r\n     45 46 47 48 49 4A 4B \r\n     4C 4D 4E 4F 50 51 52 \r\n     53 54 55 56 57 58 59 \r\n     5A \r\n"
        var expected_len: u16 = 0
        while std.ptr.read(expected_listing.as_ptr().offset(expected_len as! isize)) != 0 { expected_len = expected_len + 1 }
        if LISTING_LEN != expected_len {
            print("listing actual length={LISTING_LEN} expected={expected_len}")
            i = 0
            while i < LISTING_LEN { print(" {LISTING_CAPTURE[i as usize]}"); i = i + 1 }
            println("")
            fail(187)
        }
        i = 0
        while i < expected_len {
            if LISTING_CAPTURE[i as usize] != std.ptr.read(expected_listing.as_ptr().offset(i as! isize)) {
                print("listing mismatch index={i} actual={LISTING_CAPTURE[i as usize]} expected={std.ptr.read(expected_listing.as_ptr().offset(i as! isize))}")
                var k: u16 = 0
                while k < LISTING_LEN { print(" {LISTING_CAPTURE[k as usize]}"); k = k + 1 }
                println("")
                fail(188)
            }
            i = i + 1
        }
        const empty_source = "NOTE"
        i = 0
        while i < 4 {
            std.ptr.write(ORIGBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(empty_source.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        LINE_START = 0x0147

        LINE_LEN = 4; ORIG_LEN = 4
        LINE_BYTES_LEN = 0
        LINE_BYTES_TOTAL = 0
        write_prn_line()
        const expected_empty = "0147                       0000 NOTE\r\n"
        i = 0
        while std.ptr.read(expected_empty.as_ptr().offset(i as! isize)) != 0 {
            if LISTING_CAPTURE[(LISTING_LEN - 38 + i) as usize] != std.ptr.read(expected_empty.as_ptr().offset(i as! isize)) { fail(189) }
            i = i + 1
        }
        if i != 38 || LISTING_LEN != expected_len + 38 || HEX_CAPTURE_LEN != 112 { fail(190) }
        const expected_hex = ":1A050000303132333435363738394142434445464748494A4B4C4D4E4F504C\r\n:0A051A005152535455565758595A80\r\n:0000000000\r\n"
        i = 0
        while std.ptr.read(expected_hex.as_ptr().offset(i as! isize)) != 0 {
            if HEX_CAPTURE[i as usize] != std.ptr.read(expected_hex.as_ptr().offset(i as! isize)) {
                print("HEX mismatch index={i} actual={HEX_CAPTURE[i as usize]} expected={std.ptr.read(expected_hex.as_ptr().offset(i as! isize))}")
                fail(191)
            }
            i = i + 1
        }
        if i + 1 != HEX_CAPTURE_LEN || HEX_CAPTURE[i as usize] != 0x1A { fail(192) }

        const listing_boundary_source = "ORG 123H\r\nBYTES: DB 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16\r\nWORDS: DW 1234H,5678H,9ABCH,0DEF0H,1357H\r\nNEXT: DB 0AAH\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(listing_boundary_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(listing_boundary_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        LINE_NO = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x013E || find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x013D { fail(251) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        PRN_MODE = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        LINE_NO = 0
        run_pass(2)
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 0 || LC != 0x013E || CAPTURE_LEN != 27 || CAPTURE_ADDR_LEN != 3 || HEX_CAPTURE_LEN == 0 { fail(252) }
        const listing_boundary_bytes: [u8; 27] = [1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,0x34,0x12,0x78,0x56,0xBC,0x9A,0xF0,0xDE,0x57,0x13,0xAA]
        i = 0
        while i < 27 { if CAPTURE[i as usize] != listing_boundary_bytes[i as usize] { fail(253) }; i = i + 1 }
        if CAPTURE_ADDR[0] != 0x0123 || CAPTURE_ADDR[1] != 0x0133 || CAPTURE_ADDR[2] != 0x013D { fail(254) }
        const listing_boundary_expected = "0000                       0001 ORG 123H\r\n0123 01 02 03 04 05 06 07  0002 BYTES: DB 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16\r\n     08 09 0A 0B 0C 0D 0E \r\n     0F 10 \r\n0133 34 12 78 56 BC 9A F0  0003 WORDS: DW 1234H,5678H,9ABCH,0DEF0H,1357H\r\n     DE 57 13 \r\n013D AA                    0004 NEXT: DB 0AAH\r\n013E                       0005 END\r\n"
        var listing_boundary_len: u16 = 0
        while std.ptr.read(listing_boundary_expected.as_ptr().offset(listing_boundary_len as! isize)) != 0 { listing_boundary_len = listing_boundary_len + 1 }
        if LISTING_LEN != listing_boundary_len {
            print("listing boundary actual={LISTING_LEN} expected={listing_boundary_len}")
            i = 0
            while i < LISTING_LEN { print(" {LISTING_CAPTURE[i as usize]}"); i = i + 1 }
            println("")
            fail(255)
        }
        i = 0
        while i < listing_boundary_len { if LISTING_CAPTURE[i as usize] != std.ptr.read(listing_boundary_expected.as_ptr().offset(i as! isize)) { fail(255) }; i = i + 1 }

        var listing_source_pos: u16 = 0
        const directive_listing_source = "BASE EQU 1234H\r\nRES EQU 2\r\nORG 120H\r\nORIGIN:\r\nPUT 300H\r\nDS RES\r\nVALUE: DB 0AAH\r\nORG 140H\r\nTAIL:\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(directive_listing_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(directive_listing_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0140 { fail(241) }
        if find_sym("ORIGIN".as_ptr() as *mut u8, 6) != 0x0120 || find_sym("VALUE".as_ptr() as *mut u8, 5) != 0x0122 || find_sym("TAIL".as_ptr() as *mut u8, 4) != 0x0140 { fail(242) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        PRN_MODE = 1
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        HEX_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 0 || LC != 0x0140 || OUT_LC != 0x0303 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 { fail(243) }
        if CAPTURE[0] != 0xAA || CAPTURE_ADDR[0] != 0x0122 { fail(244) }
        const directive_listing_expected = "0000                       0001 BASE EQU 1234H\r\n0000                       0002 RES EQU 2\r\n0000                       0003 ORG 120H\r\n0120                       0004 ORIGIN:\r\n0120                       0005 PUT 300H\r\n0120                       0006 DS RES\r\n0122 AA                    0007 VALUE: DB 0AAH\r\n0123                       0008 ORG 140H\r\n0140                       0009 TAIL:\r\n0140                       0010 END\r\n"
        var directive_listing_len: u16 = 0
        while std.ptr.read(directive_listing_expected.as_ptr().offset(directive_listing_len as! isize)) != 0 { directive_listing_len = directive_listing_len + 1 }
        if LISTING_LEN != directive_listing_len { fail(245) }
        i = 0
        while i < directive_listing_len { if LISTING_CAPTURE[i as usize] != std.ptr.read(directive_listing_expected.as_ptr().offset(i as! isize)) { fail(246) }; i = i + 1 }
        const directive_hex_expected = ":01030200AA50\r\n"
        var directive_hex_len: u16 = 0
        while std.ptr.read(directive_hex_expected.as_ptr().offset(directive_hex_len as! isize)) != 0 { directive_hex_len = directive_hex_len + 1 }
        if HEX_CAPTURE_LEN != directive_hex_len { fail(247) }
        i = 0
        while i < directive_hex_len { if HEX_CAPTURE[i as usize] != std.ptr.read(directive_hex_expected.as_ptr().offset(i as! isize)) { fail(248) }; i = i + 1 }

        listing_source_pos = append_fixture_line(listing_source_pos, "ORG 100H\r\n".as_ptr() as *mut u8)
        listing_source_pos = append_fixture_line(listing_source_pos, "\r\n".as_ptr() as *mut u8)
        listing_source_pos = append_fixture_line(listing_source_pos, "\t; TAB COMMENT\r\n".as_ptr() as *mut u8)
        var listing_pad: u16 = 0
        while listing_pad < 5 {
            listing_source_pos = append_fixture_line(listing_source_pos, "; PAD\r\n".as_ptr() as *mut u8)
            listing_pad = listing_pad + 1
        }
        listing_source_pos = append_fixture_line(listing_source_pos, "DB 9\r\n".as_ptr() as *mut u8)
        listing_source_pos = append_fixture_line(listing_source_pos, "; TEN\r\n".as_ptr() as *mut u8)
        listing_pad = 0
        while listing_pad < 88 {
            listing_source_pos = append_fixture_line(listing_source_pos, "; PAD\r\n".as_ptr() as *mut u8)
            listing_pad = listing_pad + 1
        }
        listing_source_pos = append_fixture_line(listing_source_pos, "\r\n".as_ptr() as *mut u8)
        listing_source_pos = append_fixture_line(listing_source_pos, "DB 100\r\n".as_ptr() as *mut u8)
        listing_source_pos = append_fixture_line(listing_source_pos, "END\r\n".as_ptr() as *mut u8)
        SRC_LEN = listing_source_pos
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        LINE_NO = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0102 { fail(250) }
        ERR_COUNT = 0
        LINE_NO = 0
        LC = 0
        LISTING_LEN = 0
        LISTING_ACTIVE = 1
        PRN_MODE = 1
        run_pass(2)
        LISTING_ACTIVE = 0
        if ERR_COUNT != 0 || LC != 0x0102 || LINE_NO != 101 { fail(251) }
        if !listing_has("0100 09                    0009 DB 9\r\n".as_ptr() as *mut u8) { fail(252) }
        if !listing_has("0101                       0010 ; TEN\r\n".as_ptr() as *mut u8) { fail(253) }
        if !listing_has("0101                       0099 \r\n".as_ptr() as *mut u8) { fail(254) }
        if !listing_has("0101 64                    0100 DB 100\r\n".as_ptr() as *mut u8) { fail(255) }
        if !listing_has("0100                       0003 \t; TAB COMMENT\r\n".as_ptr() as *mut u8) { fail(249) }

        const y_error_source = "ORG 100H\r\nDB 11H\r\nJP MISSING\r\nJPE MISSING\r\nLOOP MISSING\r\nDB 22H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(y_error_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(y_error_source.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        REC_LEN = 0
        LISTING_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        PRN_MODE = 4
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 { fail(193) }
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 3 || DIAG_LEN != 51 { fail(194) }
        const expected_diag = "Undefined label\r\nUndefined label\r\nUndefined label\r\n"
        i = 0
        while i < DIAG_LEN {
            if DIAG_CAPTURE[i as usize] != std.ptr.read(expected_diag.as_ptr().offset(i as! isize)) { fail(195) }
            i = i + 1
        }
        const expected_y_listing = "0101 EB 00                 0003 JP MISSING\r\n0103 7A 00                 0004 JPE MISSING\r\n0105 E2 00                 0005 LOOP MISSING\r\n"
        var expected_y_len: u16 = 0
        while std.ptr.read(expected_y_listing.as_ptr().offset(expected_y_len as! isize)) != 0 { expected_y_len = expected_y_len + 1 }
        if LISTING_LEN != expected_y_len { fail(194) }
        i = 0
        while i < LISTING_LEN {
            if LISTING_CAPTURE[i as usize] != std.ptr.read(expected_y_listing.as_ptr().offset(i as! isize)) { fail(196) }
            i = i + 1
        }

        const range_source = "ORG 100H\r\nJP FAR\r\nJPE FAR\r\nLOOP FAR\r\nDS 172\r\nFAR: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(range_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len {
            std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(range_source.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x01B3 { fail(197) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x01B3 || REC_LEN != 1 || CAPTURE_LEN != 7 || DIAG_LEN != 90 { fail(198) }
        const range_expected: [u8; 7] = [0xEB,0xEB,0x7A,0xAE,0xE2,0xE0,0]
        i = 0
        while i < 7 {
            if CAPTURE[i as usize] != range_expected[i as usize] { fail(199) }
            i = i + 1
        }
        const range_diag = "Value out of range (forward)\r\nValue out of range (forward)\r\nValue out of range (forward)\r\n"
        i = 0
        while i < DIAG_LEN {
            if DIAG_CAPTURE[i as usize] != std.ptr.read(range_diag.as_ptr().offset(i as! isize)) { fail(200) }
            i = i + 1
        }
        const boundary_source = "ORG 200H\r\nJP P127\r\nDS 127\r\nP127: DB 0\r\nJP P128\r\nDS 128\r\nP128: DB 0\r\nJPE P255\r\nDS 255\r\nP255: DB 0\r\nLOOP P256\r\nDS 256\r\nP256: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(boundary_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(boundary_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x050A { fail(208) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        LISTING_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        PRN_MODE = 4
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x050A || CAPTURE_LEN != 12 || DIAG_LEN != 90 { fail(209) }
        const boundary_expected: [u8; 12] = [0xEB,0x7F,0, 0xEB,0xEB,0, 0x7A,0xFF,0, 0xE2,0,0]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != boundary_expected[i as usize] { fail(210 + i as! u8) }; i = i + 1 }
        const boundary_diag = "Value out of range (forward)\r\nValue out of range (forward)\r\nValue out of range (forward)\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(boundary_diag.as_ptr().offset(i as! isize)) { fail(222) }; i = i + 1 }
        const boundary_listing = "0282 EB EB                 0005 JP P128\r\n0305 7A FF                 0008 JPE P255\r\n0407 E2 00                 0011 LOOP P256\r\n"
        var boundary_listing_len: u16 = 0
        while std.ptr.read(boundary_listing.as_ptr().offset(boundary_listing_len as! isize)) != 0 { boundary_listing_len = boundary_listing_len + 1 }
        var listing_pos: u16 = 0
        while listing_pos < LISTING_LEN { if LISTING_CAPTURE[listing_pos as usize] != std.ptr.read(boundary_listing.as_ptr().offset(listing_pos as! isize)) { print("boundary listing mismatch at {listing_pos}: {LISTING_CAPTURE[listing_pos as usize]} vs {std.ptr.read(boundary_listing.as_ptr().offset(listing_pos as! isize))}"); fail(223) }; listing_pos = listing_pos + 1 }
        if LISTING_LEN != boundary_listing_len { fail(224) }

        const backward_source = "ORG 600H\r\nBACK128: DB 0\r\nORG 67EH\r\nJP BACK128\r\nORG 700H\r\nBACK129: DB 0\r\nORG 77FH\r\nJPE BACK129\r\nORG 900H\r\nBACK256: DB 0\r\nORG 9FEH\r\nLOOP BACK256\r\nORG 9FFH\r\nJP BACK256\r\nORG 0B00H\r\nJPE 0B82H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(backward_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(backward_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0B02 { fail(225) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        LISTING_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        PRN_MODE = 4
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 4 || LC != 0x0B02 || CAPTURE_LEN != 13 || DIAG_LEN != 80 { fail(226) }
        const backward_expected: [u8; 13] = [0,0xEB,0x80,0, 0x7A,0x7F,0, 0xE2,0,0xEB,0xFF, 0x7A,0x80]
        i = 0
        while i < 13 { if CAPTURE[i as usize] != backward_expected[i as usize] { fail(227 + i as! u8) }; i = i + 1 }
        const backward_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\nValue out of range\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(backward_diag.as_ptr().offset(i as! isize)) { fail(234) }; i = i + 1 }
        const backward_listing = "077F 7A 7F                 0008 JPE BACK129\r\n09FE E2 00                 0012 LOOP BACK256\r\n09FF EB FF                 0014 JP BACK256\r\n0B00 7A 80                 0016 JPE 0B82H\r\n"
        var backward_listing_len: u16 = 0
        while std.ptr.read(backward_listing.as_ptr().offset(backward_listing_len as! isize)) != 0 { backward_listing_len = backward_listing_len + 1 }
        listing_pos = 0
        while listing_pos < LISTING_LEN { if LISTING_CAPTURE[listing_pos as usize] != std.ptr.read(backward_listing.as_ptr().offset(listing_pos as! isize)) { fail(235) }; listing_pos = listing_pos + 1 }
        if LISTING_LEN != backward_listing_len { fail(236) }
        const negative_forward_source = "ORG 800H\r\nJPE N129\r\nORG 900H\r\nLOOP N256\r\nORG 0A00H\r\nJP N257\r\nORG 0B00H\r\nJP N128\r\nORG 781H\r\nN129: DB 0\r\nORG 802H\r\nN256: DB 0\r\nORG 901H\r\nN257: DB 0\r\nORG 0A82H\r\nN128: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(negative_forward_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(negative_forward_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0A83 { fail(237) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        LISTING_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        PRN_MODE = 4
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x0A83 || CAPTURE_LEN != 12 || DIAG_LEN != 90 { fail(238) }
        const negative_forward_expected: [u8; 12] = [0x7A,0x7F,0xE2,0xE0,0xEB,0xFF,0xEB,0x80,0,0,0,0]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != negative_forward_expected[i as usize] { fail(239 + i as! u8) }; i = i + 1 }
        const negative_forward_diag = "Value out of range (forward)\r\nValue out of range (forward)\r\nValue out of range (forward)\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(negative_forward_diag.as_ptr().offset(i as! isize)) { fail(248) }; i = i + 1 }
        const negative_forward_listing = "0800 7A 7F                 0002 JPE N129\r\n0900 E2 E0                 0004 LOOP N256\r\n0A00 EB FF                 0006 JP N257\r\n"
        var negative_forward_listing_len: u16 = 0
        while std.ptr.read(negative_forward_listing.as_ptr().offset(negative_forward_listing_len as! isize)) != 0 { negative_forward_listing_len = negative_forward_listing_len + 1 }
        listing_pos = 0
        while listing_pos < LISTING_LEN { if LISTING_CAPTURE[listing_pos as usize] != std.ptr.read(negative_forward_listing.as_ptr().offset(listing_pos as! isize)) { fail(249) }; listing_pos = listing_pos + 1 }
        if LISTING_LEN != negative_forward_listing_len { fail(250) }
        const pop_source = "ORG 500H\r\nPOP [1234H]\r\nPOP [BX+4]\r\nPOP [BP]\r\nPOP AX\r\nPOP CX\r\nPOP DX\r\nPOP BX\r\nPOP SP\r\nPOP BP\r\nPOP SI\r\nPOP DI\r\nPOP ES\r\nPOP CS\r\nPOP SS\r\nPOP DS\r\nPOP B[BX]\r\nPOP W [BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(pop_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(pop_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x051A { fail(40) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x051A || CAPTURE_LEN != 26 || CAPTURE_ADDR_LEN != 17 { fail(41) }
        const pop_locations: [u16; 17] = [0x0500,0x0504,0x0507,0x050A,0x050B,0x050C,0x050D,0x050E,0x050F,0x0510,0x0511,0x0512,0x0513,0x0514,0x0515,0x0516,0x0518]
        i = 0
        while i < 17 { if CAPTURE_ADDR[i as usize] != pop_locations[i as usize] { fail(42 + i as! u8) }; i = i + 1 }
        const pop_expected: [u8; 26] = [0x8F,0x06,0x34,0x12, 0x8F,0x47,0x04, 0x8F,0x46,0x00, 0x58,0x59,0x5A,0x5B,0x5C,0x5D,0x5E,0x5F, 0x07,0x0F,0x17,0x1F, 0x8F,0x07,0x8F,0x07]
        i = 0
        while i < 26 { if CAPTURE[i as usize] != pop_expected[i as usize] { fail(60 + i as! u8) }; i = i + 1 }

        const push_source = "ORG 530H\r\nPUSH AX\r\nPUSH CX\r\nPUSH DX\r\nPUSH BX\r\nPUSH SP\r\nPUSH BP\r\nPUSH SI\r\nPUSH DI\r\nPUSH ES\r\nPUSH CS\r\nPUSH SS\r\nPUSH DS\r\nPUSH [1234H]\r\nPUSH [BX+4]\r\nPUSH [BP]\r\nPUSH B[BX]\r\nPUSH W [BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(push_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(push_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x054A { fail(84) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x054A || CAPTURE_LEN != 26 || CAPTURE_ADDR_LEN != 17 { fail(85) }
        const push_expected: [u8; 26] = [0x50,0x51,0x52,0x53,0x54,0x55,0x56,0x57,0x06,0x0E,0x16,0x1E,0xFF,0x36,0x34,0x12,0xFF,0x77,0x04,0xFF,0x76,0x00,0xFF,0x37,0xFF,0x37]
        const push_locations: [u16; 17] = [0x0530,0x0531,0x0532,0x0533,0x0534,0x0535,0x0536,0x0537,0x0538,0x0539,0x053A,0x053B,0x053C,0x0540,0x0543,0x0546,0x0548]
        i = 0
        while i < 26 { if CAPTURE[i as usize] != push_expected[i as usize] { fail(86 + i as! u8) }; i = i + 1 }
        i = 0
        while i < 17 { if CAPTURE_ADDR[i as usize] != push_locations[i as usize] { fail(112 + i as! u8) }; i = i + 1 }

        const push_bad = "ORG 540H\r\nPUSH 1234H\r\nPUSH AL\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(push_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(push_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0540 { fail(99) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || LC != 0x0540 || REC_LEN != 0 || CAPTURE_LEN != 0 || DIAG_LEN != 36 { fail(100) }
        const push_bad_diag = "Invalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(push_bad_diag.as_ptr().offset(i as! isize)) { fail(101) }; i = i + 1 }

        const pop_bad = "ORG 520H\r\nPOP AL\r\nPOP 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(pop_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(pop_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0520 { fail(82) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 2 || LC != 0x0520 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(83) }

        const inc_dec_source = "ORG 600H\r\nINC AL\r\nINC CL\r\nINC DL\r\nINC BL\r\nINC AH\r\nINC CH\r\nINC DH\r\nINC BH\r\nDEC AL\r\nDEC CL\r\nDEC DL\r\nDEC BL\r\nDEC AH\r\nDEC CH\r\nDEC DH\r\nDEC BH\r\nINC AX\r\nINC CX\r\nINC DX\r\nINC BX\r\nINC SP\r\nINC BP\r\nINC SI\r\nINC DI\r\nDEC AX\r\nDEC CX\r\nDEC DX\r\nDEC BX\r\nDEC SP\r\nDEC BP\r\nDEC SI\r\nDEC DI\r\nINC B,AL\r\nDEC W,AX\r\nINC [1234H]\r\nINC [BX]\r\nINC B,[BX+4]\r\nDEC [BP]\r\nDEC W,[BP]\r\nINC W,[BX]\r\nDEC B,[BX]\r\nINC DS\r\nDEC 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(inc_dec_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(inc_dec_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0646 { fail(120) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0x0646 || CAPTURE_LEN != 70 || CAPTURE_ADDR_LEN != 41 || DIAG_LEN != 36 { fail(121) }

        const inc_dec_expected: [u8; 70] = [0xFE,0xC0,0xFE,0xC1,0xFE,0xC2,0xFE,0xC3,0xFE,0xC4,0xFE,0xC5,0xFE,0xC6,0xFE,0xC7, 0xFE,0xC8,0xFE,0xC9,0xFE,0xCA,0xFE,0xCB,0xFE,0xCC,0xFE,0xCD,0xFE,0xCE,0xFE,0xCF, 0x40,0x41,0x42,0x43,0x44,0x45,0x46,0x47, 0x48,0x49,0x4A,0x4B,0x4C,0x4D,0x4E,0x4F, 0xFE,0xC0,0x48, 0xFF,0x06,0x34,0x12,0xFF,0x07,0xFE,0x47,0x04,0xFF,0x4E,0x00,0xFF,0x4E,0x00,0xFF,0x07,0xFE,0x0F]
        const inc_dec_locations: [u16; 41] = [0x0600,0x0602,0x0604,0x0606,0x0608,0x060A,0x060C,0x060E, 0x0610,0x0612,0x0614,0x0616,0x0618,0x061A,0x061C,0x061E, 0x0620,0x0621,0x0622,0x0623,0x0624,0x0625,0x0626,0x0627, 0x0628,0x0629,0x062A,0x062B,0x062C,0x062D,0x062E,0x062F, 0x0630,0x0632,0x0633,0x0637,0x0639,0x063C,0x063F,0x0642,0x0644]
        i = 0
        while i < 70 { if CAPTURE[i as usize] != inc_dec_expected[i as usize] { fail(122) }; i = i + 1 }
        i = 0
        while i < 7 { if CAPTURE_ADDR[i as usize] != inc_dec_locations[i as usize] { fail(123) }; i = i + 1 }
        const inc_dec_diag = "Invalid operands\r\nInvalid operands\r\n"
        i = 0

        const unary_source = "ORG 700H\r\nNOT AL\r\nNOT AX\r\nNEG BL\r\nNEG DX\r\nMUL CL\r\nMUL CX\r\nIMUL DL\r\nIMUL DX\r\nDIV BH\r\nDIV BX\r\nIDIV CH\r\nIDIV CX\r\nNOT B,AL\r\nNOT W,AX\r\nNOT [1234H]\r\nNOT B [BX+4]\r\nNEG W [BP]\r\nMUL [BP+4]\r\nIMUL B [1234H]\r\nDIV W [BX]\r\nIDIV B [BP]\r\nNOT DS\r\nNEG 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unary_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unary_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0732 { fail(125) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0x0732 || CAPTURE_LEN != 50 || CAPTURE_ADDR_LEN != 21 || DIAG_LEN != 36 { fail(126) }
        const unary_expected: [u8; 50] = [0xF6,0xD0,0xF7,0xD0,0xF6,0xDB,0xF7,0xDA,0xF6,0xE1,0xF7,0xE1,0xF6,0xEA,0xF7,0xEA,0xF6,0xF7,0xF7,0xF3,0xF6,0xFD,0xF7,0xF9,0xF6,0xD0,0xF7,0xD0,0xF7,0x16,0x34,0x12,0xF6,0x57,0x04,0xF7,0x5E,0x00,0xF7,0x66,0x04,0xF6,0x2E,0x34,0x12,0xF7,0x37,0xF6,0x7E,0x00]
        const unary_locations: [u16; 21] = [0x0700,0x0702,0x0704,0x0706,0x0708,0x070A,0x070C,0x070E,0x0710,0x0712,0x0714,0x0716,0x0718,0x071A,0x071C,0x0720,0x0723,0x0726,0x0729,0x072D,0x072F]
        i = 0
        while i < 50 { if CAPTURE[i as usize] != unary_expected[i as usize] { fail(127 + i as! u8) }; i = i + 1 }
        i = 0
        while i < 21 { if CAPTURE_ADDR[i as usize] != unary_locations[i as usize] { fail(128) }; i = i + 1 }
        const unary_diag = "Invalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(unary_diag.as_ptr().offset(i as! isize)) { fail(129) }; i = i + 1 }
        const mul_div_two = "ORG 800H\r\nMUL AL,CL\r\nIMUL AX,CX\r\nDIV AL,[BP+4]\r\nIDIV AX,[1234H]\r\nMUL BX,CX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(mul_div_two.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(mul_div_two.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x080B { fail(130) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x080B || CAPTURE_LEN != 11 || CAPTURE_ADDR_LEN != 4 || DIAG_LEN != 18 { fail(131) }
        const mul_div_two_expected: [u8; 11] = [0xF6,0xE1,0xF7,0xE9,0xF6,0x76,0x04,0xF7,0x3E,0x34,0x12]
        const mul_div_two_locations: [u16; 4] = [0x0800,0x0802,0x0804,0x0807]
        i = 0
        while i < 11 { if CAPTURE[i as usize] != mul_div_two_expected[i as usize] { fail(132 + i as! u8) }; i = i + 1 }
        i = 0
        while i < 4 { if CAPTURE_ADDR[i as usize] != mul_div_two_locations[i as usize] { fail(144 + i as! u8) }; i = i + 1 }
        const mul_div_two_diag = "Invalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(mul_div_two_diag.as_ptr().offset(i as! isize)) { fail(148) }; i = i + 1 }
        const shift_forms = "ORG 900H\r\nROL AX\r\nROR BX,1\r\nRCL CX,CL\r\nRCR DX,2\r\nSHL B [1234H]\r\nSAL W [BP],1\r\nSHR B [BP+4],CL\r\nSAR W [BP+SI+8]\r\nSHL B AX\r\nSAR W AL,CL\r\nROL W [BX],DX\r\nSHL AX,[BX]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(shift_forms.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(shift_forms.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x0917 { fail(160) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 3 || LC != 0x0917 || CAPTURE_LEN != 23 || CAPTURE_ADDR_LEN != 9 || DIAG_LEN != 59 { fail(161) }
        const shift_expected: [u8; 23] = [0xD1,0xC0,0xD1,0xCB,0xD3,0xD1,0xD0,0x26,0x34,0x12,0xD1,0x66,0x00,0xD2,0x6E,0x04,0xD1,0x7A,0x08,0xD1,0xE0,0xD2,0xF8]
        const shift_locations: [u16; 9] = [0x0900,0x0902,0x0904,0x0906,0x090A,0x090D,0x0910,0x0913,0x0915]
        i = 0
        while i < 23 { if CAPTURE[i as usize] != shift_expected[i as usize] { fail(162) }; i = i + 1 }
        i = 0
        while i < 9 { if CAPTURE_ADDR[i as usize] != shift_locations[i as usize] { fail(163) }; i = i + 1 }
        const shift_diag = "Shift count must be 1\r\nInvalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(shift_diag.as_ptr().offset(i as! isize)) { fail(164) }; i = i + 1 }

        const lea_lds_les = "ORG 0A00H\r\nLEA AX, [BX+SI]\r\nLDS DX, [1234H]\r\nLES CX, [BP-128]\r\nLEA DI, [BP]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(lea_lds_les.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(lea_lds_les.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0A0C { fail(165) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0A0C || CAPTURE_LEN != 12 || CAPTURE_ADDR_LEN != 4 { fail(166) }
        const lea_lds_les_expected: [u8; 12] = [0x8D,0x00, 0xC5,0x16,0x34,0x12, 0xC4,0x4E,0x80, 0x8D,0x7E,0x00]
        const lea_lds_les_locations: [u16; 4] = [0x0A00,0x0A02,0x0A06,0x0A09]
        i = 0
        while i < 12 { if CAPTURE[i as usize] != lea_lds_les_expected[i as usize] { fail(167) }; i = i + 1 }
        i = 0
        while i < 4 { if CAPTURE_ADDR[i as usize] != lea_lds_les_locations[i as usize] { fail(168) }; i = i + 1 }

        const lea_lds_les_fixups = "ORG 0A40H\r\nBACK: DB 0\r\nLEA W BX, [BX+127]\r\nLDS B SI, [BP+SI-128]\r\nLES AX, [BX+128]\r\nLEA CX, [FORWARD]\r\nLEA DX, [BACK]\r\nFORWARD: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(lea_lds_les_fixups.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(lea_lds_les_fixups.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0A54 { fail(172) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0A54 || CAPTURE_LEN != 20 || CAPTURE_ADDR_LEN != 7 { fail(173) }
        const lea_lds_les_fixups_expected: [u8; 20] = [0x00, 0x8D,0x5F,0x7F, 0xC5,0x72,0x80, 0xC4,0x87,0x80,0x00, 0x8D,0x0E,0x53,0x0A, 0x8D,0x16,0x40,0x0A, 0x00]
        const lea_lds_les_fixups_locations: [u16; 7] = [0x0A40,0x0A41,0x0A44,0x0A47,0x0A4B,0x0A4F,0x0A53]
        i = 0
        while i < 20 { if CAPTURE[i as usize] != lea_lds_les_fixups_expected[i as usize] { fail(174 + i as! u8) }; i = i + 1 }
        i = 0
        while i < 7 { if CAPTURE_ADDR[i as usize] != lea_lds_les_fixups_locations[i as usize] { fail(194 + i as! u8) }; i = i + 1 }

        const lea_lds_les_bad = "ORG 0A20H\r\nLEA AL, [BX]\r\nLDS AX, 1234H\r\nLDS AX, BX\r\nLES [BX], AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(lea_lds_les_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(lea_lds_les_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x0A20 { fail(169) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 4 || LC != 0x0A20 || REC_LEN != 0 || CAPTURE_LEN != 0 || CAPTURE_ADDR_LEN != 0 || DIAG_LEN != 72 { fail(170) }
        const lea_lds_les_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(lea_lds_les_diag.as_ptr().offset(i as! isize)) { fail(171) }; i = i + 1 }

        const xchg_forms = "ORG 0B00H\r\nXCHG AX,BX\r\nXCHG BX,AX\r\nXCHG AX,AX\r\nXCHG AL,CL\r\nXCHG CL,AL\r\nXCHG BX,CX\r\nXCHG CX,BX\r\nXCHG [1234H],AX\r\nXCHG AX,[1234H]\r\nXCHG [BP],AX\r\nXCHG W [BP],AX\r\nXCHG B [BX],AL\r\nXCHG [BX+SI+4],AX\r\nXCHG AL,AX\r\nXCHG ES,AX\r\nXCHG AX,ES\r\nXCHG 1234H,AX\r\nXCHG AX,1234H\r\nXCHG [BX],[SI]\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(xchg_forms.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(xchg_forms.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 6 || DONE_FLAG == 0 || LC != 0x0B1E { fail(210) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 6 || LC != 0x0B1E || CAPTURE_LEN != 30 || CAPTURE_ADDR_LEN != 13 || DIAG_LEN != 108 { fail(211) }
        const xchg_expected: [u8; 30] = [0x93, 0x93, 0x90, 0x86,0xC1, 0x86,0xC8, 0x87,0xD9, 0x87,0xCB, 0x87,0x06,0x34,0x12, 0x87,0x06,0x34,0x12, 0x87,0x46,0x00, 0x87,0x46,0x00, 0x86,0x07, 0x87,0x40,0x04]
        const xchg_locations: [u16; 13] = [0x0B00,0x0B01,0x0B02,0x0B03,0x0B05,0x0B07,0x0B09,0x0B0B,0x0B0F,0x0B13,0x0B16,0x0B19,0x0B1B]
        i = 0
        while i < 30 { if CAPTURE[i as usize] != xchg_expected[i as usize] { fail(212) }; i = i + 1 }
        i = 0
        while i < 13 { if CAPTURE_ADDR[i as usize] != xchg_locations[i as usize] { fail(213) }; i = i + 1 }
        const xchg_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(xchg_diag.as_ptr().offset(i as! isize)) { fail(214) }; i = i + 1 }

        const test_forms = "ORG 0C00H\r\nTEST B,AL,CL\r\nTEST CL,AL\r\nTEST AX,CX\r\nTEST [1234H],AL\r\nTEST AL,[BP]\r\nTEST W [BX+SI+4],CX\r\nTEST B [BP+4],AL\r\nTEST AL,12H\r\nTEST AX,1234H\r\nTEST CL,12H\r\nTEST CX,1234H\r\nTEST B [BX],12H\r\nTEST [BP+4],1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(test_forms.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(test_forms.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0C27 { fail(215) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0C27 || CAPTURE_LEN != 39 || CAPTURE_ADDR_LEN != 13 { fail(216) }
        const test_expected: [u8; 39] = [0x84,0xC8, 0x84,0xC1, 0x85,0xC8, 0x84,0x06,0x34,0x12, 0x84,0x46,0x00, 0x85,0x48,0x04, 0x84,0x46,0x04, 0xA8,0x12, 0xA9,0x34,0x12, 0xF6,0xC1,0x12, 0xF7,0xC1,0x34,0x12, 0xF6,0x07,0x12, 0xF7,0x46,0x04,0x34,0x12]
        const test_locations: [u16; 13] = [0x0C00,0x0C02,0x0C04,0x0C06,0x0C0A,0x0C0D,0x0C10,0x0C13,0x0C15,0x0C18,0x0C1B,0x0C1F,0x0C22]
        i = 0
        while i < 39 { if CAPTURE[i as usize] != test_expected[i as usize] { fail(217) }; i = i + 1 }
        i = 0
        while i < 13 { if CAPTURE_ADDR[i as usize] != test_locations[i as usize] { fail(218) }; i = i + 1 }

        const test_bad = "ORG 0C40H\r\nTEST AL,CX\r\nTEST B AX,1\r\nTEST DS,1\r\nTEST [BX],[SI]\r\nTEST AX,MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(test_bad.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(test_bad.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 4 || DONE_FLAG == 0 || LC != 0x0C43 { fail(219) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 5 || LC != 0x0C43 || CAPTURE_LEN != 3 || DIAG_LEN != 89 { fail(220) }
        if CAPTURE[0] != 0xA9 || CAPTURE[1] != 0 || CAPTURE[2] != 0 { fail(222) }
        const test_diagnostics = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\nUndefined label\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(test_diagnostics.as_ptr().offset(i as! isize)) { fail(221) }; i = i + 1 }


        const immediate_ranges = "ORG 0D00H\r\nADD AL,256\r\nA1: DB 0\r\nADD BL,-257\r\nA2: DB 0\r\nADD B [BX+4],256\r\nA3: DB 0\r\nADD AL,FWD\r\nTEST AL,256\r\nT1: DB 0\r\nTEST B [BX+4],-257\r\nT2: DB 0\r\nTEST B [BX],FWD\r\nTEST AL,MISSING+3\r\nADD AX,256\r\nADD B [BX],255\r\nTEST AX,256\r\nTEST W [BX],256\r\nADD AL,-256\r\nTEST AL,255\r\nFWD EQU 257\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(immediate_ranges.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(immediate_ranges.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 5 || DONE_FLAG == 0 || LC != 0x0D27 { fail(223) }
        if find_sym("A1".as_ptr() as *mut u8, 2) != 0x0D01 || SYM_FOUND == 0 ||
            find_sym("A2".as_ptr() as *mut u8, 2) != 0x0D04 || SYM_FOUND == 0 ||
            find_sym("A3".as_ptr() as *mut u8, 2) != 0x0D08 || SYM_FOUND == 0 ||
            find_sym("T1".as_ptr() as *mut u8, 2) != 0x0D0C || SYM_FOUND == 0 ||
            find_sym("T2".as_ptr() as *mut u8, 2) != 0x0D10 || SYM_FOUND == 0 { fail(224) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 8 || LC != 0x0D27 || CAPTURE_LEN != 39 || CAPTURE_ADDR_LEN != 19 || DIAG_LEN != 177 { fail(225) }
        const immediate_expected: [u8; 39] = [0x04,0, 0x80,0xC3,0, 0x80,0x47,0x04,0, 0x04,0x01, 0xA8,0, 0xF6,0x47,0x04,0, 0xF6,0x07,0x01, 0xA8,0, 0x05,0,0x01, 0x80,0x07,0xFF, 0xA9,0,0x01, 0xF7,0x07,0,0x01, 0x04,0, 0xA8,0xFF]
        const immediate_locations: [u16; 19] = [0x0D00,0x0D01,0x0D02,0x0D04,0x0D05,0x0D08,0x0D09,0x0D0B,0x0D0C,0x0D0D,0x0D10,0x0D11,0x0D14,0x0D16,0x0D19,0x0D1C,0x0D1F,0x0D23,0x0D25]
        i = 0
        while i < 39 { if CAPTURE[i as usize] != immediate_expected[i as usize] { fail(226) }; i = i + 1 }
        i = 0
        while i < 19 { if CAPTURE_ADDR[i as usize] != immediate_locations[i as usize] { fail(227) }; i = i + 1 }
        const immediate_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\nValue out of range (forward)\r\nValue out of range\r\nValue out of range\r\nValue out of range (forward)\r\nUndefined label\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(immediate_diag.as_ptr().offset(i as! isize)) { fail(228) }; i = i + 1 }
        const unresolved_addends = "ORG 0E00H\r\nMOV AX,MISSING+3\r\nMOV AL,1+MISSING\r\nMOV AX,[MISSING+4]\r\nMOV AX,[BX+MISSING+4]\r\nMOV W [MISSING+4],7\r\nMOV W [KNOWN+4],MISSING+7\r\nADD AX,MISSING+3\r\nTEST AX,1+MISSING\r\nMOV AX,KNOWN+3\r\nMOV AX,[BX+KNOWN+4]\r\nKNOWN EQU 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unresolved_addends.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unresolved_addends.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0E25 { fail(223) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 8 || LC != 0x0E25 || CAPTURE_LEN != 37 || CAPTURE_ADDR_LEN != 10 || DIAG_LEN != 136 { fail(224) }
        const unresolved_addend_bytes: [u8; 37] = [0xB8,0,0, 0xB0,0, 0xA1,0,0, 0x8B,0x87,0,0, 0xC7,0x06,0,0,7,0, 0xC7,0x06,0x38,0x12,0,0, 0x05,0,0, 0xA9,0,0, 0xB8,0x37,0x12, 0x8B,0x87,0x38,0x12]
        const unresolved_addend_locations: [u16; 10] = [0x0E00,0x0E03,0x0E05,0x0E08,0x0E0C,0x0E12,0x0E18,0x0E1B,0x0E1E,0x0E21]
        i = 0
        while i < 37 { if CAPTURE[i as usize] != unresolved_addend_bytes[i as usize] { fail(225) }; i = i + 1 }
        i = 0
        while i < 10 { if CAPTURE_ADDR[i as usize] != unresolved_addend_locations[i as usize] { fail(226) }; i = i + 1 }
        const unresolved_addend_diags = "Undefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\nUndefined label\r\n"
        i = 0
        while i < DIAG_LEN { if DIAG_CAPTURE[i as usize] != std.ptr.read(unresolved_addend_diags.as_ptr().offset(i as! isize)) { fail(227) }; i = i + 1 }

        const mov_source = "ORG 0D00H\r\nMOV AL,BL\r\nMOV DX,BX\r\nMOV AL,[1234H]\r\nMOV AX,[1234H]\r\nMOV [1234H],AL\r\nMOV [1234H],AX\r\nMOV BL,[1234H]\r\nMOV [1234H],CL\r\nMOV DS,AX\r\nMOV AX,CS\r\nMOV ES,[BX+4]\r\nMOV [BP],SS\r\nMOV CS,AX\r\nMOV DS,AL\r\nMOV [BX],CS\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(mov_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(mov_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        const mov_diagnostics = "Invalid operands\r\nInvalid operands\r\n"
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x0D24 || DIAG_LEN != 36 { fail(230) }
        i = 0
        while i < 36 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_diagnostics.as_ptr().offset(i as! isize)) { fail(229) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0x0D24 || CAPTURE_LEN != 36 || CAPTURE_ADDR_LEN != 13 || DIAG_LEN != 36 { fail(231) }
        const mov_expected: [u8; 36] = [0x88,0xD8, 0x89,0xDA, 0xA0,0x34,0x12, 0xA1,0x34,0x12, 0xA2,0x34,0x12, 0xA3,0x34,0x12, 0x8A,0x1E,0x34,0x12, 0x88,0x0E,0x34,0x12, 0x8E,0xD8, 0x8C,0xC8, 0x8E,0x47,0x04, 0x8C,0x56,0x00, 0x8C,0x0F]
        i = 0
        while i < 36 { if CAPTURE[i as usize] != mov_expected[i as usize] { fail(150 + i as! u8) }; i = i + 1 }
        const mov_locations: [u16; 13] = [0x0D00,0x0D02,0x0D04,0x0D07,0x0D0A,0x0D0D,0x0D10,0x0D14,0x0D18,0x0D1A,0x0D1C,0x0D1F,0x0D22]
        i = 0
        while i < 13 { if CAPTURE_ADDR[i as usize] != mov_locations[i as usize] { fail(248) }; i = i + 1 }
        i = 0
        while i < 36 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_diagnostics.as_ptr().offset(i as! isize)) { fail(249) }; i = i + 1 }

        const mov_immediate_source = "ORG 0D24H\r\nMOV AL,12H\r\nMOV AX,1234H\r\nMOV [BX],1234H\r\nMOV B [BX],12H\r\nMOV W [BP],1234H\r\nMOV B [BX],AX\r\nMOV W [BX],AL\r\nMOV B AX,1\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(mov_immediate_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(mov_immediate_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        const mov_immediate_diagnostics = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        ERR_COUNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x0D35 || DIAG_LEN != 54 { fail(250) }
        i = 0
        while i < 54 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_immediate_diagnostics.as_ptr().offset(i as! isize)) { fail(249) }; i = i + 1 }
        ERR_COUNT = 0
        const mov_byte_range = "ORG 0E20H\r\nMOV AL,-256\r\nMOV AL,255\r\nMOV AH,256\r\nBAD1: DB 0\r\nMOV CL,-257\r\nBAD2: DB 0\r\nMOV B [BX+4],256\r\nBAD3: DB 0\r\nMOV DL,LATE\r\nMOV DH,MISSING+3\r\nMOV AX,256\r\nMOV W [BX],257\r\nLATE EQU 257\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(mov_byte_range.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(mov_byte_range.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || DONE_FLAG == 0 || LC != 0x0E37 || DIAG_LEN != 60 { fail(230) }
        const mov_byte_range_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\n"
        i = 0
        while i < 60 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_byte_range_diag.as_ptr().offset(i as! isize)) { fail(231) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 5 || LC != 0x0E37 || CAPTURE_LEN != 23 || CAPTURE_ADDR_LEN != 12 || DIAG_LEN != 107 { fail(232) }
        const mov_byte_range_bytes: [u8; 23] = [0xB0,0,0xB0,0xFF,0xB4,0,0xB1,0,0xC6,0x47,0x04,0,0xB2,1,0xB6,0,0xB8,0,1,0xC7,0x07,1,1]
        i = 0
        while i < 23 { if CAPTURE[i as usize] != mov_byte_range_bytes[i as usize] { fail(233 + i as! u8) }; i = i + 1 }
        const mov_byte_range_addrs: [u16; 12] = [0x0E20,0x0E22,0x0E24,0x0E25,0x0E26,0x0E27,0x0E28,0x0E2B,0x0E2C,0x0E2E,0x0E30,0x0E33]
        i = 0
        while i < 12 { if CAPTURE_ADDR[i as usize] != mov_byte_range_addrs[i as usize] { fail(255) }; i = i + 1 }

        const mov_byte_range_pass2_diag = "Value out of range\r\nValue out of range\r\nValue out of range\r\nValue out of range (forward)\r\nUndefined label\r\n"
        i = 0
        while i < 107 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_byte_range_pass2_diag.as_ptr().offset(i as! isize)) { fail(252) }; i = i + 1 }
        if find_sym("BAD1".as_ptr() as *mut u8, 4) != 0x0E25 || find_sym("BAD2".as_ptr() as *mut u8, 4) != 0x0E27 || find_sym("BAD3".as_ptr() as *mut u8, 4) != 0x0E2B { fail(253) }
        source_len = 0
        while std.ptr.read(mov_immediate_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(mov_immediate_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 3 || LC != 0x0D35 || CAPTURE_LEN != 17 || CAPTURE_ADDR_LEN != 5 || DIAG_LEN != 54 { fail(251) }
        const mov_immediate_expected: [u8; 17] = [0xB0,0x12, 0xB8,0x34,0x12, 0xC7,0x07,0x34,0x12, 0xC6,0x07,0x12, 0xC7,0x46,0x00,0x34,0x12]
        i = 0
        while i < 17 { if CAPTURE[i as usize] != mov_immediate_expected[i as usize] { fail(210 + i as! u8) }; i = i + 1 }
        const mov_immediate_locations: [u16; 5] = [0x0D24,0x0D26,0x0D29,0x0D2D,0x0D30]
        i = 0
        while i < 5 { if CAPTURE_ADDR[i as usize] != mov_immediate_locations[i as usize] { fail(222) }; i = i + 1 }
        i = 0
        while i < 54 { if DIAG_CAPTURE[i as usize] != std.ptr.read(mov_immediate_diagnostics.as_ptr().offset(i as! isize)) { fail(223) }; i = i + 1 }
        const control_returns = "ORG 600H\r\nINT 3\r\nINT 4\r\nINT 255\r\nINTO\r\nIRET\r\nRET\r\nRET 0\r\nRET 1234H\r\nRETF\r\nRETF 0\r\nEND\r\n"
        var control_i: u16 = 0
        source_len = 0
        while std.ptr.read(control_returns.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(control_returns.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0612 { fail(230) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0612 || CAPTURE_LEN != 18 || CAPTURE_ADDR_LEN != 10 { fail(231) }
        const control_locations: [u16; 10] = [0x0600,0x0601,0x0603,0x0605,0x0606,0x0607,0x0608,0x060B,0x060E,0x060F]
        control_i = 0
        while control_i < 10 { if CAPTURE_ADDR[control_i as usize] != control_locations[control_i as usize] { fail(232) }; control_i = control_i + 1 }
        const control_expected: [u8; 18] = [0xCC,0xCD,0x04,0xCD,0xFF,0xCE,0xCF,0xC3,0xC2,0x00,0x00,0xC2,0x34,0x12,0xCB,0xCA,0x00,0x00]
        control_i = 0
        while control_i < 18 { if CAPTURE[control_i as usize] != control_expected[control_i as usize] { fail(233) }; control_i = control_i + 1 }

        const int_three_expressions = "ORG 610H\r\nTHREE EQU 3\r\nINT THREE\r\nINT 1+2\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(int_three_expressions.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(int_three_expressions.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0612 { fail(252) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0612 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 { fail(253) }
        if CAPTURE[0] != 0xCC || CAPTURE[1] != 0xCC || CAPTURE_ADDR[0] != 0x0610 || CAPTURE_ADDR[1] != 0x0611 { fail(254) }

        const forward_int_range = "INT LATE\r\nLATE EQU 256\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(forward_int_range.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(forward_int_range.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 2 { fail(255) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || LC != 2 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 1 || DIAG_LEN != 30 { fail(251) }
        if CAPTURE[0] != 0xCD || CAPTURE[1] != 0 || CAPTURE_ADDR[0] != 0 { fail(252) }
        const forward_range_text = "Value out of range (forward)\r\n"
        control_i = 0
        while control_i < 30 { if DIAG_CAPTURE[control_i as usize] != std.ptr.read(forward_range_text.as_ptr().offset(control_i as! isize)) { fail(253) }; control_i = control_i + 1 }

        const int_byte_ranges = "ORG 630H\r\nINT -256\r\nINT -1\r\nINT 255\r\nINT 0FF03H\r\nINT 256\r\nINT -257\r\nPRIOR EQU 3\r\nINT PRIOR\r\nINT MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(int_byte_ranges.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(int_byte_ranges.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x063D { fail(238) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 3 || LC != 0x063D || CAPTURE_LEN != 13 || CAPTURE_ADDR_LEN != 8 { fail(239) }
        const int_byte_expected: [u8; 13] = [0xCD,0x00, 0xCD,0xFF, 0xCD,0xFF, 0xCD,0x03, 0xCD, 0xCD, 0xCC, 0xCD,0x00]
        const int_byte_locations: [u16; 8] = [0x0630,0x0632,0x0634,0x0636,0x0638,0x0639,0x063A,0x063B]
        control_i = 0
        while control_i < 13 { if CAPTURE[control_i as usize] != int_byte_expected[control_i as usize] { fail(240 + control_i as! u8) }; control_i = control_i + 1 }
        control_i = 0
        while control_i < 8 { if CAPTURE_ADDR[control_i as usize] != int_byte_locations[control_i as usize] { fail(223) }; control_i = control_i + 1 }
        const int_byte_diagnostics = "Value out of range\r\nValue out of range\r\nUndefined label\r\n"
        var int_diag_len: u16 = 0
        while std.ptr.read(int_byte_diagnostics.as_ptr().offset(int_diag_len as! isize)) != 0 { int_diag_len = int_diag_len + 1 }
        if DIAG_LEN != int_diag_len { fail(243) }
        control_i = 0
        while control_i < int_diag_len { if DIAG_CAPTURE[control_i as usize] != std.ptr.read(int_byte_diagnostics.as_ptr().offset(control_i as! isize)) { fail(244) }; control_i = control_i + 1 }

        check_forward_int("INT QZX\r\nQZX EQU -256\r\nEND\r\n".as_ptr() as *mut u8, 0xFF00, 0x00, 0, 160)
        check_forward_int("INT QZX\r\nQZX EQU -1\r\nEND\r\n".as_ptr() as *mut u8, 0xFFFF, 0xFF, 0, 170)
        check_forward_int("INT QZX\r\nQZX EQU 255\r\nEND\r\n".as_ptr() as *mut u8, 0x00FF, 0xFF, 0, 180)
        check_forward_int("INT QZX\r\nQZX EQU -257\r\nEND\r\n".as_ptr() as *mut u8, 0xFEFF, 0xFF, 1, 190)
        check_forward_int("INT QZX\r\nQZX EQU 257\r\nEND\r\n".as_ptr() as *mut u8, 0x0101, 0x01, 1, 200)

        const bad_control_returns = "ORG 620H\r\nINT\r\nINT AX\r\nINT 256\r\nRET AX\r\nRET 1,2\r\nRETF AX\r\nRET L,AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(bad_control_returns.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(bad_control_returns.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        run_pass(1)
        if ERR_COUNT != 7 || DONE_FLAG == 0 || LC != 0x0621 { fail(234) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 7 || LC != 0x0621 || REC_LEN != 1 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 || CAPTURE[0] != 0xCD || CAPTURE_ADDR[0] != 0x0620 { fail(235) }
        const invalid_text = "Invalid operands\r\n"
        if DIAG_LEN != 256 { fail(236) }
        const range_text = "Value out of range\r\n"
        var diagnostic_pass: u16 = 0
        while diagnostic_pass < 2 {
            var diagnostic_pos: u16 = 0
            while diagnostic_pos < 36 {
                const index = diagnostic_pass * 128 + diagnostic_pos
                if DIAG_CAPTURE[index as usize] != std.ptr.read(invalid_text.as_ptr().offset((diagnostic_pos % 18) as! isize)) { fail(237) }
                diagnostic_pos = diagnostic_pos + 1
            }
            diagnostic_pos = 0
            while diagnostic_pos < 20 {
                const index = diagnostic_pass * 128 + 36 + diagnostic_pos
                if DIAG_CAPTURE[index as usize] != std.ptr.read(range_text.as_ptr().offset(diagnostic_pos as! isize)) { fail(238) }
                diagnostic_pos = diagnostic_pos + 1
            }
            diagnostic_pos = 0
            while diagnostic_pos < 72 {
                const index = diagnostic_pass * 128 + 56 + diagnostic_pos
                if DIAG_CAPTURE[index as usize] != std.ptr.read(invalid_text.as_ptr().offset((diagnostic_pos % 18) as! isize)) { fail(239) }
                diagnostic_pos = diagnostic_pos + 1
            }
            diagnostic_pass = diagnostic_pass + 1
        }
        const fixup_control_returns = "INT TARGET\r\nORG 3\r\nTARGET: DB 0\r\nINT MISSING\r\nRET MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(fixup_control_returns.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(fixup_control_returns.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 9 { fail(240) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || LC != 9 || CAPTURE_LEN != 8 || CAPTURE_ADDR_LEN != 4 { fail(241) }
        const fixup_locations: [u16; 4] = [0,3,4,6]
        control_i = 0
        while control_i < 4 { if CAPTURE_ADDR[control_i as usize] != fixup_locations[control_i as usize] { fail(242) }; control_i = control_i + 1 }
        const fixup_bytes: [u8; 8] = [0xCD,0x03,0x00,0xCD,0x00,0xC2,0x00,0x00]
        control_i = 0
        while control_i < 8 { if CAPTURE[control_i as usize] != fixup_bytes[control_i as usize] { fail(243) }; control_i = control_i + 1 }
        const undefined_text = "Undefined label\r\n"
        if DIAG_LEN != 34 { fail(244) }
        control_i = 0
        while control_i < DIAG_LEN { if DIAG_CAPTURE[control_i as usize] != std.ptr.read(undefined_text.as_ptr().offset((control_i % 17) as! isize)) { fail(245) }; control_i = control_i + 1 }
        const far_direct = "ORG 600H\r\nBACK: DB 0\r\nCALL BACK, FUTURE\r\nJMP FUTURE, BACK\r\nFUTURE: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_direct.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_direct.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x060C { fail(250) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0600 || find_sym("FUTURE".as_ptr() as *mut u8, 6) != 0x060B { fail(251) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x060C || CAPTURE_LEN != 12 || CAPTURE_ADDR_LEN != 4 { fail(252) }
        const far_direct_locations: [u16; 4] = [0x0600,0x0601,0x0606,0x060B]
        control_i = 0
        while control_i < 4 { if CAPTURE_ADDR[control_i as usize] != far_direct_locations[control_i as usize] { fail(253) }; control_i = control_i + 1 }
        const far_direct_expected: [u8; 12] = [0,0x9A,0x00,0x06,0x0B,0x06,0xEA,0x0B,0x06,0x00,0x06,0]
        control_i = 0
        while control_i < 12 { if CAPTURE[control_i as usize] != far_direct_expected[control_i as usize] { fail(254) }; control_i = control_i + 1 }
        const far_unresolved = "ORG 620H\r\nCALL MISSING,1234H\r\nJMP 5678H,MISSING\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_unresolved.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_unresolved.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x062A { fail(255) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || LC != 0x062A || CAPTURE_LEN != 10 { fail(150) }
        const far_unresolved_expected: [u8; 10] = [0x9A,0,0,0x34,0x12,0xEA,0x78,0x56,0,0]
        control_i = 0
        while control_i < 10 { if CAPTURE[control_i as usize] != far_unresolved_expected[control_i as usize] { fail(151) }; control_i = control_i + 1 }
        const far_unresolved_diag = "Undefined label\r\nUndefined label\r\n"
        if DIAG_LEN != 34 { fail(152) }
        control_i = 0
        while control_i < DIAG_LEN { if DIAG_CAPTURE[control_i as usize] != std.ptr.read(far_unresolved_diag.as_ptr().offset(control_i as! isize)) { fail(153) }; control_i = control_i + 1 }
        const far_invalid_second = "ORG 630H\r\nJMP 1234H,AX\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_invalid_second.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_invalid_second.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0630 { fail(154) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LC != 0x0630 || REC_LEN != 0 || CAPTURE_LEN != 0 { fail(155) }
        const far_indirect = "ORG 680H\r\nBACK: DB 0\r\nCALL [BX]\r\nJMP [BP+SI+4]\r\nCALL L [BP+BACK]\r\nJMP L [BX+FUTURE]\r\nFUTURE: DB 0\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_indirect.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_indirect.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x068F { fail(156) }
        if find_sym("BACK".as_ptr() as *mut u8, 4) != 0x0680 || find_sym("FUTURE".as_ptr() as *mut u8, 6) != 0x068E { fail(157) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x068F || CAPTURE_LEN != 15 || CAPTURE_ADDR_LEN != 6 { fail(158) }
        const far_indirect_locations: [u16; 6] = [0x0680,0x0681,0x0683,0x0686,0x068A,0x068E]
        control_i = 0
        while control_i < 6 { if CAPTURE_ADDR[control_i as usize] != far_indirect_locations[control_i as usize] { fail(159) }; control_i = control_i + 1 }
        const far_indirect_expected: [u8; 15] = [0,0xFF,0x17,0xFF,0x62,0x04,0xFF,0x9E,0x80,0x06,0xFF,0xAF,0x8E,0x06,0]
        control_i = 0
        while control_i < 15 { if CAPTURE[control_i as usize] != far_indirect_expected[control_i as usize] { fail(160) }; control_i = control_i + 1 }
        const far_indirect_invalid = "ORG 690H\r\nCALL L BX\r\nJMP L AL\r\nCALL ES\r\nCALL L 1234H\r\nJMP L 1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_indirect_invalid.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_indirect_invalid.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 5 || DONE_FLAG == 0 || LC != 0x0690 { fail(161) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 5 || LC != 0x0690 || CAPTURE_LEN != 0 { fail(162) }
        const far_indirect_invalid_diag = "Invalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\nInvalid operands\r\n"
        if DIAG_LEN != 90 { fail(163) }
        control_i = 0
        while control_i < DIAG_LEN { if DIAG_CAPTURE[control_i as usize] != std.ptr.read(far_indirect_invalid_diag.as_ptr().offset(control_i as! isize)) { fail(164) }; control_i = control_i + 1 }
        const far_flag_returns = "ORG 640H\r\nRET L\r\nRET L,0\r\nRET L,1234H\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(far_flag_returns.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        control_i = 0
        while control_i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(control_i as! isize), std.ptr.read(far_flag_returns.as_ptr().offset(control_i as! isize))); control_i = control_i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0647 { fail(246) }
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0647 || CAPTURE_LEN != 7 || CAPTURE_ADDR_LEN != 3 { fail(247) }
        const far_flag_locations: [u16; 3] = [0x0640,0x0641,0x0644]
        control_i = 0
        while control_i < 3 { if CAPTURE_ADDR[control_i as usize] != far_flag_locations[control_i as usize] { fail(248) }; control_i = control_i + 1 }
        const far_flag_expected: [u8; 7] = [0xCB,0xCA,0x00,0x00,0xCA,0x34,0x12]
        control_i = 0
        while control_i < 7 { if CAPTURE[control_i as usize] != far_flag_expected[control_i as usize] { fail(249) }; control_i = control_i + 1 }

        // The pinned assembler supports IF and ENDIF, not ELSE. A zero
        // condition skips nested source without defining labels or parsing
        // expressions in that text; nonzero expressions select their block.
        const conditionals = "ORG 100H\r\nIF 1\r\nVISIBLE: DB 11H\r\nIF 0\r\nHIDDEN: DB MISSING\r\nIF MISSING+1\r\nDB 33H\r\nENDIF\r\nENDIF\r\nENDIF\r\nIF 1-1\r\nDB 44H\r\nENDIF\r\nEND\r\nTAIL: DB 22H\r\n"
        source_len = 0
        while std.ptr.read(conditionals.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(conditionals.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0101 || SYM_CNT != 1 { fail(252) }
        if find_sym("VISIBLE".as_ptr() as *mut u8, 7) != 0x0100 || SYM_FOUND == 0 { fail(253) }
        if find_sym("HIDDEN".as_ptr() as *mut u8, 6) != 0xFFFF || SYM_FOUND != 0 { fail(254) }
        if find_sym("TAIL".as_ptr() as *mut u8, 4) != 0xFFFF || SYM_FOUND != 0 { fail(255) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0101 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 { fail(216) }
        if CAPTURE[0] != 0x11 || CAPTURE_ADDR[0] != 0x0100 { fail(217) }

        // A missing ENDIF does not diagnose at EOF. False IF scans to EOF.
        const open_if = "ORG 120H\r\nIF 1\r\nDB 22H\r\n"
        source_len = 0
        while std.ptr.read(open_if.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(open_if.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || LC != 0x0121 { fail(218) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0121 || CAPTURE_LEN != 1 || CAPTURE[0] != 0x22 { fail(219) }
        const open_false = "ORG 130H\r\nIF 0\r\nDB MISSING\r\n"
        source_len = 0
        while std.ptr.read(open_false.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(open_false.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        LC = 0
        run_pass(1)
        ERR_COUNT = 0
        REC_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0130 || REC_LEN != 0 { fail(220) }

        // ENDIF without IF is the reference's error 36 path in each pass.
        const unmatched_endif = "ENDIF\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unmatched_endif.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unmatched_endif.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        run_pass(1)
        if ERR_COUNT != 1 { fail(241) }
        ERR_COUNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DIAG_LEN != 19 { fail(242) }
        const cond_diag = "Conditional error\r\n"
        i = 0
        while i < 19 { if DIAG_CAPTURE[i as usize] != std.ptr.read(cond_diag.as_ptr().offset(i as! isize)) { fail(243) }; i = i + 1 }

        // ELSE is not a directive in SCP ASM; as a bare identifier it
        // follows the ordinary label path.
        const else_label = "ELSE\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(else_label.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(else_label.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || SYM_CNT != 1 || find_sym("ELSE".as_ptr() as *mut u8, 4) != 0 || SYM_FOUND == 0 { fail(244) }
        ERR_COUNT = 0
        run_pass(2)
        if ERR_COUNT != 0 { fail(245) }

        const arithmetic = "ORG 400H\r\nDB 1+2*3,(1+2)*3,20/3*2,-1+2,2*(-3)\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(arithmetic.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(arithmetic.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || LC != 0x0405 { fail(246) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0405 || CAPTURE_LEN != 5 || CAPTURE_ADDR_LEN != 1 { fail(247) }
        const arithmetic_expected: [u8; 5] = [7, 9, 12, 1, 250]
        i = 0
        while i < 5 { if CAPTURE[i as usize] != arithmetic_expected[i as usize] { fail(248) }; i = i + 1 }
        if CAPTURE_ADDR[0] != 0x0400 { fail(249) }

        const division_errors = "ORG 520H\r\nDB 8/0,8/2/2,-1,(0-3),1+1,-1/256,(-1)/256\r\nAFTER: DB 9\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(division_errors.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(division_errors.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0521 || DIAG_LEN != 16 || find_sym("AFTER".as_ptr() as *mut u8, 5) != 0x0520 || SYM_FOUND == 0 { fail(254) }
        const divide_diag = "Divide by zero\r\n"
        i = 0
        while i < 16 { if DIAG_CAPTURE[i as usize] != std.ptr.read(divide_diag.as_ptr().offset(i as! isize)) { fail(255) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0521 || CAPTURE_LEN != 1 || CAPTURE_ADDR_LEN != 1 || DIAG_LEN != 16 { fail(180) }
        if CAPTURE[0] != 9 || CAPTURE_ADDR[0] != 0x0520 { fail(181) }
        i = 0
        while i < 16 { if DIAG_CAPTURE[i as usize] != std.ptr.read(divide_diag.as_ptr().offset(i as! isize)) { fail(183) }; i = i + 1 }

        const division_words = "ORG 540H\r\nDW -1/256\r\nDW (-1)/256\r\nDW -7/2\r\nDW (-7)/2\r\nDW 8/2/2\r\nDW 8/MISSING\r\nDW 8/0\r\nAFTER: DB 9\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(division_words.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(division_words.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 2 || DONE_FLAG == 0 || LC != 0x054D || find_sym("AFTER".as_ptr() as *mut u8, 5) != 0x054C || SYM_FOUND == 0 { fail(32) }
        const division_words_pass1_diags = "Syntax error\r\nDivide by zero\r\n"
        if DIAG_LEN != 30 { fail(33) }
        i = 0
        while i < 30 { if DIAG_CAPTURE[i as usize] != std.ptr.read(division_words_pass1_diags.as_ptr().offset(i as! isize)) { fail(34) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 2 || LC != 0x054D || CAPTURE_LEN != 13 || CAPTURE_ADDR_LEN != 7 || DIAG_LEN != 33 { fail(35) }
        const division_words_expected: [u8; 13] = [0,0,0xFF,0,0xFD,0xFF,0xFC,0x7F,2,0,0,0,9]
        i = 0
        while i < 13 { if CAPTURE[i as usize] != division_words_expected[i as usize] { fail(36) }; i = i + 1 }
        const division_words_addresses: [u16; 7] = [0x0540,0x0542,0x0544,0x0546,0x0548,0x054A,0x054C]
        i = 0
        while i < 7 { if CAPTURE_ADDR[i as usize] != division_words_addresses[i as usize] { fail(37) }; i = i + 1 }
        const division_words_pass2_diags = "Undefined label\r\nDivide by zero\r\n"
        i = 0
        while i < 33 { if DIAG_CAPTURE[i as usize] != std.ptr.read(division_words_pass2_diags.as_ptr().offset(i as! isize)) { fail(38) }; i = i + 1 }

        const unresolved_divisor = "ORG 530H\r\nDB 8/MISSING\r\nDB 7\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(unresolved_divisor.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(unresolved_divisor.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || DONE_FLAG == 0 || LC != 0x0532 || DIAG_LEN != 14 { fail(184) }
        const unresolved_pass1_diag = "Syntax error\r\n"
        i = 0
        while i < 14 { if DIAG_CAPTURE[i as usize] != std.ptr.read(unresolved_pass1_diag.as_ptr().offset(i as! isize)) { fail(188) }; i = i + 1 }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0532 || CAPTURE_LEN != 2 || CAPTURE_ADDR_LEN != 2 || DIAG_LEN != 17 { fail(185) }
        if CAPTURE[0] != 0 || CAPTURE[1] != 7 || CAPTURE_ADDR[0] != 0x0530 || CAPTURE_ADDR[1] != 0x0531 { fail(186) }
        const unresolved_divisor_diag = "Undefined label\r\n"
        i = 0
        while i < 17 { if DIAG_CAPTURE[i as usize] != std.ptr.read(unresolved_divisor_diag.as_ptr().offset(i as! isize)) { fail(187) }; i = i + 1 }

        const signed_product = "ORG 500H\r\nDB 2*-3\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(signed_product.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(signed_product.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 1 || LC != 0x0501 || DIAG_LEN != 14 { fail(250) }
        const syntax_diag = "Syntax error\r\n"
        i = 0
        while i < 14 { if DIAG_CAPTURE[i as usize] != std.ptr.read(syntax_diag.as_ptr().offset(i as! isize)) { fail(251) }; i = i + 1 }
        ERR_COUNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 1 || LC != 0x0501 || DIAG_LEN != 14 || CAPTURE_LEN != 1 || CAPTURE[0] != 253 || CAPTURE_ADDR_LEN != 1 || CAPTURE_ADDR[0] != 0x0500 { fail(252) }
        i = 0
        while i < 14 { if DIAG_CAPTURE[i as usize] != std.ptr.read(syntax_diag.as_ptr().offset(i as! isize)) { fail(253) }; i = i + 1 }
        const data_byte_ranges = "ORG 700H\r\nDB -256,-1,0,255\r\nDM -256,-1,0,255\r\nNEXT: DB 7\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(data_byte_ranges.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(data_byte_ranges.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0709 || find_sym("NEXT".as_ptr() as *mut u8, 4) != 0x0708 { fail(39) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0709 || CAPTURE_LEN != 9 || CAPTURE_ADDR_LEN != 3 || DIAG_LEN != 0 { fail(40) }
        const data_byte_expected: [u8; 9] = [0x00,0xFF,0x00,0xFF,0x00,0xFF,0x00,0xFF,0x07]
        const data_byte_locations: [u16; 3] = [0x0700,0x0704,0x0708]
        i = 0
        while i < 9 { if CAPTURE[i as usize] != data_byte_expected[i as usize] { fail(41) }; i = i + 1 }
        i = 0
        while i < 3 { if CAPTURE_ADDR[i as usize] != data_byte_locations[i as usize] { fail(42) }; i = i + 1 }

        const known_forward_data = "ORG 720H\r\nDB 17,256,34\r\nKNOWNNEXT: DB 7\r\nDB 17,FWD,34\r\nFWD EQU 257\r\nDM 1+DMFWD\r\nDMFWD EQU 257\r\nAFTERNEXT: DB 9\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(known_forward_data.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(known_forward_data.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if DONE_FLAG == 0 || find_sym("KNOWNNEXT".as_ptr() as *mut u8, 9) != 0x0721 || find_sym("AFTERNEXT".as_ptr() as *mut u8, 9) != 0x0726 { fail(254) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 3 || LC != 0x0727 || CAPTURE_LEN != 7 || CAPTURE_ADDR_LEN != 5 { fail(255) }
        const known_forward_expected: [u8; 7] = [0x11,0x07,0x11,0x01,0x22,0x82,0x09]
        const known_forward_locations: [u16; 5] = [0x0720,0x0721,0x0722,0x0725,0x0726]
        i = 0
        while i < 7 { if CAPTURE[i as usize] != known_forward_expected[i as usize] { fail(250) }; i = i + 1 }
        i = 0
        while i < 5 { if CAPTURE_ADDR[i as usize] != known_forward_locations[i as usize] { fail(251) }; i = i + 1 }
        if find_sym("KNOWNNEXT".as_ptr() as *mut u8, 9) != 0x0721 || find_sym("AFTERNEXT".as_ptr() as *mut u8, 9) != 0x0726 { fail(252) }
        const known_forward_diags = "Value out of range\r\nValue out of range (forward)\r\nValue out of range (forward)\r\n"
        if DIAG_LEN != 80 { fail(253) }
        i = 0
        while i < 80 { if DIAG_CAPTURE[i as usize] != std.ptr.read(known_forward_diags.as_ptr().offset(i as! isize)) { fail(254) }; i = i + 1 }

        const end_operand_source = "ORG 100H\r\nDB 11H\r\nEND MISSING + BAD\r\nTAIL: DB 22H\r\n"
        source_len = 0
        while std.ptr.read(end_operand_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(end_operand_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        DIAG_LEN = 0
        CAPTURE_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0101 || DIAG_LEN != 0 { fail(226) }
        if SYM_CNT != 0 { fail(227) }
        ERR_COUNT = 0
        DONE_FLAG = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        HEX_CAPTURE_LEN = 0
        CAPTURE_LOCATIONS = 1
        HEX_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        flush_rec()
        write_eof()
        DIAG_CAPTURE_ACTIVE = 0
        HEX_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0101 || CAPTURE_LEN != 1 || CAPTURE[0] != 0x11 || DIAG_LEN != 0 || HEX_CAPTURE_LEN != 29 { fail(227) }
        const end_hex = ":0101000011ED\r\n:0000000000\r\n"
        i = 0
        while i < 28 { if HEX_CAPTURE[i as usize] != std.ptr.read(end_hex.as_ptr().offset(i as! isize)) { fail(228) }; i = i + 1 }
        if HEX_CAPTURE[28] != 0x1A { fail(229) }


        // Capture actual report_error and Y-listing output, not reconstructed messages.
        const routed_errors = "ORG 800H\r\nDB MISSING\r\nDB 7\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(routed_errors.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(routed_errors.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        PRN_MODE = 4
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        CON_CAPTURE_ACTIVE = 1
        DIAG_CAPTURE_ACTIVE = 1
        DIAG_LEN = 0
        DIAG_EVENT_COUNT = 0
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 { fail(230) }
        ERR_COUNT = 0
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        CON_CAPTURE_ACTIVE = 0
        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0
        if ERR_COUNT != 1 || LISTING_LEN == 0 { fail(231) }
        const actual_error = "***** ERROR:  Undefined label\r\n0800 00                    0002 DB MISSING\r\n"
        var actual_error_len: u16 = 0
        while std.ptr.read(actual_error.as_ptr().offset(actual_error_len as! isize)) != 0 { actual_error_len = actual_error_len + 1 }
        if CON_CAPTURE_LEN != actual_error_len { fail(232) }
        i = 0
        while i < actual_error_len {
            if CON_CAPTURE[i as usize] != std.ptr.read(actual_error.as_ptr().offset(i as! isize)) { fail(233) }
            i = i + 1
        }
        const y_rows = "0800 00                    0002 DB MISSING\r\n"
        var y_rows_len: u16 = 0
        while std.ptr.read(y_rows.as_ptr().offset(y_rows_len as! isize)) != 0 { y_rows_len = y_rows_len + 1 }
        if LISTING_LEN != y_rows_len { fail(234) }
        i = 0
        while i < y_rows_len {
            if LISTING_CAPTURE[i as usize] != std.ptr.read(y_rows.as_ptr().offset(i as! isize)) { fail(235) }
            i = i + 1
        }

        const forward_listing_source = "ORG 800H\r\nDB FWD,1,2,3,4,5,6,7,8\r\nFWD EQU 257\r\nEND\r\n"
        source_len = 0
        while std.ptr.read(forward_listing_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(forward_listing_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        PRN_MODE = 4
        ROUTE_CAPTURE_ACTIVE = 1
        LISTING_ACTIVE = 1
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        CON_CAPTURE_ACTIVE = 1
        DIAG_CAPTURE_ACTIVE = 1
        DIAG_LEN = 0
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 { fail(236) }
        ERR_COUNT = 0
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        DIAG_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 { fail(237) }
        const forward_error_y = "***** ERROR:  Value out of range (forward)\r\n0800 01 01 02 03 04 05 06  0002 DB FWD,1,2,3,4,5,6,7,8\r\n     07 08 \r\n"
        var forward_error_y_len: u16 = 0
        while std.ptr.read(forward_error_y.as_ptr().offset(forward_error_y_len as! isize)) != 0 { forward_error_y_len = forward_error_y_len + 1 }
        if CON_CAPTURE_LEN != forward_error_y_len { fail(238) }
        i = 0
        while i < forward_error_y_len {
            if CON_CAPTURE[i as usize] != std.ptr.read(forward_error_y.as_ptr().offset(i as! isize)) { fail(239) }
            i = i + 1
        }
        const forward_y_rows = "0800 01 01 02 03 04 05 06  0002 DB FWD,1,2,3,4,5,6,7,8\r\n     07 08 \r\n"
        var forward_y_len: u16 = 0
        while std.ptr.read(forward_y_rows.as_ptr().offset(forward_y_len as! isize)) != 0 { forward_y_len = forward_y_len + 1 }
        if LISTING_LEN != forward_y_len { fail(240) }
        i = 0
        while i < forward_y_len {
            if LISTING_CAPTURE[i as usize] != std.ptr.read(forward_y_rows.as_ptr().offset(i as! isize)) { fail(241) }
            i = i + 1
        }
        PRN_MODE = 1
        LISTING_LEN = 0
        CON_CAPTURE_LEN = 0
        DIAG_LEN = 0
        ERR_COUNT = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 1 || LISTING_LEN <= forward_y_len { fail(242) }
        if !listing_has("ORG 800H".as_ptr() as *mut u8) || !listing_has("FWD EQU 257".as_ptr() as *mut u8) || !listing_has("END".as_ptr() as *mut u8) { fail(243) }
        CON_CAPTURE_ACTIVE = 0
        DIAG_CAPTURE_ACTIVE = 0
        const late_undefined = "ORG 800H\r\nDB 55H\r\nDB 1,2,3,4,5,6,7,MISSING\r\nDB 66H\r\nEND\r\n"
        const late_undefined_rows = "0801 01 02 03 04 05 06 07  0003 DB 1,2,3,4,5,6,7,MISSING\r\n     00 \r\n"
        const late_undefined_console = "***** ERROR:  Undefined label\r\n0801 01 02 03 04 05 06 07  0003 DB 1,2,3,4,5,6,7,MISSING\r\n     00 \r\n"
        var late_undefined_bytes: [u8; 10] = [0x55,1,2,3,4,5,6,7,0,0x66]
        var late_undefined_source_len: u16 = 0
        var late_undefined_rows_len: u16 = 0
        var late_undefined_console_len: u16 = 0
        while std.ptr.read(late_undefined.as_ptr().offset(late_undefined_source_len as! isize)) != 0 { late_undefined_source_len = late_undefined_source_len + 1 }
        while std.ptr.read(late_undefined_rows.as_ptr().offset(late_undefined_rows_len as! isize)) != 0 { late_undefined_rows_len = late_undefined_rows_len + 1 }
        while std.ptr.read(late_undefined_console.as_ptr().offset(late_undefined_console_len as! isize)) != 0 { late_undefined_console_len = late_undefined_console_len + 1 }
        check_late_y_error(late_undefined.as_ptr() as *mut u8, late_undefined_console.as_ptr() as *mut u8, late_undefined_console_len, late_undefined_rows.as_ptr() as *mut u8, late_undefined_rows_len, late_undefined_bytes.as_mut_ptr(), 10, 244)

        const late_forward = "ORG 900H\r\nDB 66H\r\nDB 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\nDB 77H\r\nFWD EQU 257\r\nEND\r\n"
        const late_forward_rows = "0901 01 02 03 04 05 06 07  0003 DB 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\n     08 09 0A 0B 0C 0D 0E \r\n     01 \r\n"
        const late_forward_console = "***** ERROR:  Value out of range (forward)\r\n0901 01 02 03 04 05 06 07  0003 DB 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\n     08 09 0A 0B 0C 0D 0E \r\n     01 \r\n"
        var late_forward_bytes: [u8; 17] = [0x66,1,2,3,4,5,6,7,8,9,10,11,12,13,14,1,0x77]
        var late_forward_source_len: u16 = 0
        var late_forward_rows_len: u16 = 0
        var late_forward_console_len: u16 = 0
        while std.ptr.read(late_forward.as_ptr().offset(late_forward_source_len as! isize)) != 0 { late_forward_source_len = late_forward_source_len + 1 }
        while std.ptr.read(late_forward_rows.as_ptr().offset(late_forward_rows_len as! isize)) != 0 { late_forward_rows_len = late_forward_rows_len + 1 }
        while std.ptr.read(late_forward_console.as_ptr().offset(late_forward_console_len as! isize)) != 0 { late_forward_console_len = late_forward_console_len + 1 }
        check_late_y_error(late_forward.as_ptr() as *mut u8, late_forward_console.as_ptr() as *mut u8, late_forward_console_len, late_forward_rows.as_ptr() as *mut u8, late_forward_rows_len, late_forward_bytes.as_mut_ptr(), 17, 250)

        const late_dw = "ORG 0A00H\r\nDWL: DW 1,2,3,4,5,6,7,MISSING\r\nJPE AFTER\r\nAFTER: DB 77H\r\nEND\r\n"
        const late_dw_rows = "0A00 01 00 02 00 03 00 04  0002 DWL: DW 1,2,3,4,5,6,7,MISSING\r\n     00 05 00 06 00 07 00 \r\n     00 00 \r\n"
        const late_dw_console = "***** ERROR:  Undefined label\r\n0A00 01 00 02 00 03 00 04  0002 DWL: DW 1,2,3,4,5,6,7,MISSING\r\n     00 05 00 06 00 07 00 \r\n     00 00 \r\n"
        var late_dw_bytes: [u8; 19] = [1,0,2,0,3,0,4,0,5,0,6,0,7,0,0,0,0x7A,0,0x77]
        var late_dw_source_len: u16 = 0
        var late_dw_rows_len: u16 = 0
        var late_dw_console_len: u16 = 0
        while std.ptr.read(late_dw.as_ptr().offset(late_dw_source_len as! isize)) != 0 { late_dw_source_len = late_dw_source_len + 1 }
        while std.ptr.read(late_dw_rows.as_ptr().offset(late_dw_rows_len as! isize)) != 0 { late_dw_rows_len = late_dw_rows_len + 1 }
        while std.ptr.read(late_dw_console.as_ptr().offset(late_dw_console_len as! isize)) != 0 { late_dw_console_len = late_dw_console_len + 1 }
        check_late_y_error(late_dw.as_ptr() as *mut u8, late_dw_console.as_ptr() as *mut u8, late_dw_console_len, late_dw_rows.as_ptr() as *mut u8, late_dw_rows_len, late_dw_bytes.as_mut_ptr(), 19, 240)

        const late_dm = "ORG 0B00H\r\nDML: DM 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\nJPE AFTER\r\nAFTER: DB 77H\r\nFWD EQU 257\r\nEND\r\n"
        const late_dm_rows = "0B00 01 02 03 04 05 06 07  0002 DML: DM 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\n     08 09 0A 0B 0C 0D 0E \r\n     81 \r\n"
        const late_dm_console = "***** ERROR:  Value out of range (forward)\r\n0B00 01 02 03 04 05 06 07  0002 DML: DM 1,2,3,4,5,6,7,8,9,10,11,12,13,14,FWD\r\n     08 09 0A 0B 0C 0D 0E \r\n     81 \r\n"
        var late_dm_bytes: [u8; 18] = [1,2,3,4,5,6,7,8,9,10,11,12,13,14,0x81,0x7A,0,0x77]
        var late_dm_source_len: u16 = 0
        var late_dm_rows_len: u16 = 0
        var late_dm_console_len: u16 = 0
        while std.ptr.read(late_dm.as_ptr().offset(late_dm_source_len as! isize)) != 0 { late_dm_source_len = late_dm_source_len + 1 }
        while std.ptr.read(late_dm_rows.as_ptr().offset(late_dm_rows_len as! isize)) != 0 { late_dm_rows_len = late_dm_rows_len + 1 }
        while std.ptr.read(late_dm_console.as_ptr().offset(late_dm_console_len as! isize)) != 0 { late_dm_console_len = late_dm_console_len + 1 }
        check_late_y_error(late_dm.as_ptr() as *mut u8, late_dm_console.as_ptr() as *mut u8, late_dm_console_len, late_dm_rows.as_ptr() as *mut u8, late_dm_rows_len, late_dm_bytes.as_mut_ptr(), 18, 220)

        ROUTE_CAPTURE_ACTIVE = 0
        LISTING_ACTIVE = 0

        const physical_eof_source = "ORG 200H\r\nLAST: DB 22H"
        source_len = 0
        while std.ptr.read(physical_eof_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(physical_eof_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(1)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 0 || DONE_FLAG != 0 || LC != 0x0201 || find_sym("LAST".as_ptr() as *mut u8, 4) != 0x0200 { fail(230) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        LISTING_ACTIVE = 0

        DIAG_LEN = 0
        DIAG_CAPTURE_ACTIVE = 1
        LC = 0
        run_pass(2)
        DIAG_CAPTURE_ACTIVE = 0
        if ERR_COUNT != 0 || LC != 0x0201 || CAPTURE_LEN != 1 || CAPTURE[0] != 0x22 || DIAG_LEN != 0 { fail(231) }

        // load_source removes Ctrl-Z and everything after it before these passes.
        const ctrl_z_prefix = "ORG 300H\r\nBEFORE: DB 33H\r\n"
        source_len = 0
        while std.ptr.read(ctrl_z_prefix.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(ctrl_z_prefix.as_ptr().offset(i as! isize))); i = i + 1 }
        std.ptr.write(SRCBUF.as_mut_ptr().offset(source_len as! isize), 26)
        std.ptr.write(SRCBUF.as_mut_ptr().offset((source_len + 1) as! isize), 13)
        std.ptr.write(SRCBUF.as_mut_ptr().offset((source_len + 2) as! isize), 10)
        const ctrl_z_tail = "AFTER: DB 44H\r\n"
        var tail_len: u16 = 0
        while std.ptr.read(ctrl_z_tail.as_ptr().offset(tail_len as! isize)) != 0 { tail_len = tail_len + 1 }
        i = 0
        while i < tail_len { std.ptr.write(SRCBUF.as_mut_ptr().offset((source_len + 3 + i) as! isize), std.ptr.read(ctrl_z_tail.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len
        ERR_COUNT = 0
        DONE_FLAG = 0
        SYM_CNT = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG != 0 || LC != 0x0301 || SYM_CNT != 1 || find_sym("BEFORE".as_ptr() as *mut u8, 6) != 0x0300 || SYM_FOUND == 0 { fail(232) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0301 || CAPTURE_LEN != 1 || CAPTURE[0] != 0x33 || CAPTURE_ADDR_LEN != 1 || CAPTURE_ADDR[0] != 0x0300 { fail(233) }

        const zero_error_source = "NOP\r\n"
        source_len = 0
        while std.ptr.read(zero_error_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(zero_error_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len; ERR_COUNT = 0; LC = 0; REC_LEN = 0; CAPTURE_LEN = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(234) }
        run_pass(2)
        if ERR_COUNT != 0 { fail(235) }

        const one_error_source = "JP MISSING\r\n"
        source_len = 0
        while std.ptr.read(one_error_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(one_error_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len; ERR_COUNT = 0; LC = 0; REC_LEN = 0; CAPTURE_LEN = 0; SYM_CNT = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(236) }
        run_pass(2)
        if ERR_COUNT != 1 { fail(237) }

        const multiple_error_source = "JP MISSING\r\nJPE LOST\r\n"
        source_len = 0
        while std.ptr.read(multiple_error_source.as_ptr().offset(source_len as! isize)) != 0 { source_len = source_len + 1 }
        i = 0
        while i < source_len { std.ptr.write(SRCBUF.as_mut_ptr().offset(i as! isize), std.ptr.read(multiple_error_source.as_ptr().offset(i as! isize))); i = i + 1 }
        SRC_LEN = source_len; ERR_COUNT = 0; LC = 0; REC_LEN = 0; CAPTURE_LEN = 0; SYM_CNT = 0
        run_pass(1)
        if ERR_COUNT != 0 { fail(238) }
        run_pass(2)
        if ERR_COUNT != 2 { fail(239) }

        test_data_fixup_errors()
        test_equ_forms()
        test_forward_arithmetic()

        INPUT_LEN = 0
        INPUT_POS = 0
        READS = 0
        CLOSES = 0
        var input_i: u16 = 0
        std.ptr.write(INPUT.as_mut_ptr().offset(input_i as! isize), 59)
        input_i = 1
        while input_i < 127 {
            std.ptr.write(INPUT.as_mut_ptr().offset(input_i as! isize), 88)
            input_i = input_i + 1
        }
        std.ptr.write(INPUT.as_mut_ptr().offset(127), 13)
        std.ptr.write(INPUT.as_mut_ptr().offset(128), 10)
        const loaded_tail = "ORG 100H\r\nJP TARGET\r\nNOP\r\nTARGET: NOP\r\nEND\r\n"
        var tail_i: u16 = 0
        while std.ptr.read(loaded_tail.as_ptr().offset(tail_i as! isize)) != 0 {
            std.ptr.write(INPUT.as_mut_ptr().offset(129 + tail_i as! isize), std.ptr.read(loaded_tail.as_ptr().offset(tail_i as! isize)))
            tail_i = tail_i + 1
        }
        INPUT_LEN = 129 + tail_i
        if !load_source() || LOAD_ERROR != 0 || SRC_LEN != INPUT_LEN || READS != 1 || CLOSES != 1 { fail(240) }
        if SRCBUF[127] != 13 || SRCBUF[128] != 10 { fail(241) }
        input_i = 0
        while input_i < INPUT_LEN {
            if SRCBUF[input_i as usize] != INPUT[input_i as usize] { fail(242) }
            input_i = input_i + 1
        }
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || SYM_CNT != 1 || LC != 0x0104 { fail(243) }
        if find_sym("TARGET".as_ptr() as *mut u8, 6) != 0x0103 || SYM_FOUND == 0 { fail(244) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        CAPTURE_ADDR_LEN = 0
        CAPTURE_LOCATIONS = 1
        LC = 0
        run_pass(2)
        CAPTURE_LOCATIONS = 0
        if ERR_COUNT != 0 || LC != 0x0104 || CAPTURE_LEN != 4 || CAPTURE_ADDR_LEN != 3 { fail(245) }
        if CAPTURE[0] != 0xEB || CAPTURE[1] != 1 || CAPTURE[2] != 0x90 || CAPTURE[3] != 0x90 { fail(246) }
        if CAPTURE_ADDR[0] != 0x0100 || CAPTURE_ADDR[1] != 0x0102 || CAPTURE_ADDR[2] != 0x0103 { fail(247) }
        if find_sym("TARGET".as_ptr() as *mut u8, 6) != 0x0103 || SYM_FOUND == 0 { fail(248) }
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        flush_rec()
        write_eof()
        HEX_CAPTURE_ACTIVE = 0
        const expected_hex = ":04010000EB019090EF\r\n:0000000000\r\n"
        var expected_hex_len: u16 = 0
        while std.ptr.read(expected_hex.as_ptr().offset(expected_hex_len as! isize)) != 0 { expected_hex_len = expected_hex_len + 1 }
        if HEX_CAPTURE_LEN != expected_hex_len + 1 || HEX_CAPTURE[(HEX_CAPTURE_LEN - 1) as usize] != 0x1A { fail(249) }
        input_i = 0
        while input_i < expected_hex_len {
            if HEX_CAPTURE[input_i as usize] != std.ptr.read(expected_hex.as_ptr().offset(input_i as! isize)) { fail(250) }
            input_i = input_i + 1
        }

        const ctrl_z_source = "ORG 300H\r\nBEFORE: DB 33H\r\nEND\r\n"
        var ctrl_z_len: u16 = 0
        while std.ptr.read(ctrl_z_source.as_ptr().offset(ctrl_z_len as! isize)) != 0 { ctrl_z_len = ctrl_z_len + 1 }
        input_i = 0
        while input_i < ctrl_z_len {
            std.ptr.write(INPUT.as_mut_ptr().offset(input_i as! isize), std.ptr.read(ctrl_z_source.as_ptr().offset(input_i as! isize)))
            input_i = input_i + 1
        }
        std.ptr.write(INPUT.as_mut_ptr().offset(ctrl_z_len as! isize), 26)
        const ignored_tail = "AFTER: DB 44H\r\n"
        var ignored_tail_len: u16 = 0
        while std.ptr.read(ignored_tail.as_ptr().offset(ignored_tail_len as! isize)) != 0 { ignored_tail_len = ignored_tail_len + 1 }
        input_i = 0
        while input_i < ignored_tail_len {
            std.ptr.write(INPUT.as_mut_ptr().offset((ctrl_z_len + 1 + input_i) as! isize), std.ptr.read(ignored_tail.as_ptr().offset(input_i as! isize)))
            input_i = input_i + 1
        }
        INPUT_LEN = ctrl_z_len + 1 + ignored_tail_len
        INPUT_POS = 0
        READS = 0
        CLOSES = 0
        FAIL_AT = 0xFFFF
        if !load_source() || LOAD_ERROR != 0 || SRC_LEN != ctrl_z_len || CLOSES != 1 { fail(251) }
        ERR_COUNT = 0
        SYM_CNT = 0
        DONE_FLAG = 0
        LC = 0
        run_pass(1)
        if ERR_COUNT != 0 || DONE_FLAG == 0 || LC != 0x0301 || SYM_CNT != 1 || find_sym("BEFORE".as_ptr() as *mut u8, 6) != 0x0300 || SYM_FOUND == 0 { fail(252) }
        ERR_COUNT = 0
        REC_LEN = 0
        CAPTURE_LEN = 0
        LC = 0
        run_pass(2)
        if ERR_COUNT != 0 || LC != 0x0301 || CAPTURE_LEN != 1 || CAPTURE[0] != 0x33 { fail(253) }
        HEX_CAPTURE_LEN = 0
        HEX_CAPTURE_ACTIVE = 1
        flush_rec()
        write_eof()
        HEX_CAPTURE_ACTIVE = 0
        const ctrl_z_hex = ":0101000033CB\r\n:0000000000\r\n"
        var ctrl_z_hex_len: u16 = 0
        while std.ptr.read(ctrl_z_hex.as_ptr().offset(ctrl_z_hex_len as! isize)) != 0 { ctrl_z_hex_len = ctrl_z_hex_len + 1 }
        if HEX_CAPTURE_LEN != ctrl_z_hex_len + 1 || HEX_CAPTURE[(HEX_CAPTURE_LEN - 1) as usize] != 0x1A { fail(254) }
        input_i = 0
        while input_i < ctrl_z_hex_len {
            if HEX_CAPTURE[input_i as usize] != std.ptr.read(ctrl_z_hex.as_ptr().offset(input_i as! isize)) { fail(255) }
            input_i = input_i + 1
        }

        // A late FCB failure is rejected before production pass and output work.
        input_i = 0
        while input_i < 1024 {
            if input_i < ctrl_z_len {
                std.ptr.write(INPUT.as_mut_ptr().offset(input_i as! isize), std.ptr.read(ctrl_z_source.as_ptr().offset(input_i as! isize)))
            } else {
                std.ptr.write(INPUT.as_mut_ptr().offset(input_i as! isize), 88)
            }
            input_i = input_i + 1
        }
        INPUT_LEN = 1500
        INPUT_POS = 0
        READS = 0
        CLOSES = 0
        FAIL_AT = 1
        HEX_CAPTURE_LEN = 0
        PASS = 0
        if !load_source() || LOAD_ERROR != 2 || SRC_LEN != 512 || READS != 2 || CLOSES != 1 { fail(240) }
        if HEX_CAPTURE_LEN != 0 || PASS != 0 { fail(241) }
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"

"$work/check"

# Exercise the production PRN routing and line writer with only DOS endpoints replaced.
cat >"$work/routing.and" <<'EOF'
static mut PRN_MODE: u8 = 1
static mut ERR_COUNT: u16 = 0
static mut SYM_CONSOLE: u8 = 0
static mut LINE_ERROR: u8 = 0
static mut LISTING_REPLAY: u8 = 0
static mut Y_DATA_LINE: u8 = 0
static mut LINE_NO: u16 = 7
static mut LINE_START: u16 = 0
static mut LINE_LEN: u16 = 0
static mut ORIG_LEN: u16 = 0
static mut LINE_BYTES_LEN: u16 = 0
static mut LINE_BYTES_TOTAL: u16 = 0
static mut LINE_BYTES: [u8; 7] = [0; 7]
static mut ORIGBUF: [u8; 32] = [0; 32]
static mut OUTB: [u8; 1] = [0; 1]
static mut PRN_FCB: [u8; 37] = [0; 37]
static mut OUT_ERROR: u8 = 0
static mut FILE_BYTES: [u8; 512] = [0; 512]
static mut FILE_LEN: u16 = 0
static mut FILE_WRITES: u16 = 0
static mut CON_BYTES: [u8; 512] = [0; 512]
static mut CON_LEN: u16 = 0
static mut PRINTER_BYTES: [u8; 512] = [0; 512]
static mut PRINTER_LEN: u16 = 0
@unchecked
fn rd(p: *mut u8, i: isize) -> u8 { unsafe { std.ptr.read(p.offset(i)) } }
@unchecked
fn wr(p: *mut u8, i: isize, v: u8) { unsafe { std.ptr.write(p.offset(i), v) } }
@unchecked
fn con_out(c: u8) { unsafe { std.ptr.write(CON_BYTES.as_mut_ptr().offset(CON_LEN as! isize), c); CON_LEN = CON_LEN + 1 } }
@unchecked
fn interrupt21(_ax: u16, _bx: u16, _cx: u16, dx: u16, _si: u16, _di: u16) -> u16 {
    unsafe { std.ptr.write(PRINTER_BYTES.as_mut_ptr().offset(PRINTER_LEN as! isize), dx as! u8); PRINTER_LEN = PRINTER_LEN + 1 }; 0
}
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_call(_ah: u16, _fcb: *mut u8) -> u8 {
    unsafe { std.ptr.write(FILE_BYTES.as_mut_ptr().offset(FILE_LEN as! isize), OUTB[0]); FILE_LEN = FILE_LEN + 1; FILE_WRITES = FILE_WRITES + 1 }; 0
}
EOF
awk '
    /^static mut / { next }
    /^@unchecked$/ { annotation = $0; next }
    /^fn [[:alnum:]_]+\(/ {
        name = $2; sub(/\(.*/, "", name)
        keep = name == "prn_putc" || name == "prn_put_hex2" || name == "prn_put_hex4" || name == "prn_put_dec5" || name == "write_prn_chunk" || name == "write_prn_line" || name == "hex_char" || name == "final_count_char" || name == "report_error_count"
        if (keep) print annotation; annotation = ""
        if (keep) print
        next
    }
    keep { print }
' "$source" >>"$work/routing.and"
cat >>"$work/routing.and" <<'EOF'
fn reset_capture() {
    unsafe { FILE_LEN = 0; FILE_WRITES = 0; CON_LEN = 0; PRINTER_LEN = 0 }
}
fn main() {
    unsafe {
        LINE_START = 0x1234
        LINE_LEN = 3; ORIG_LEN = 3
        LINE_BYTES_LEN = 0
        LINE_BYTES_TOTAL = 0
        std.ptr.write(ORIGBUF.as_mut_ptr(), 65); std.ptr.write(ORIGBUF.as_mut_ptr().offset(1), 66); std.ptr.write(ORIGBUF.as_mut_ptr().offset(2), 67)
        PRN_MODE = 1; SYM_CONSOLE = 0; LINE_ERROR = 0
        reset_capture(); write_prn_line()
        const expected = "1234                       0007 ABC\r\n"
        var expected_len: u16 = 0
        while std.ptr.read(expected.as_ptr().offset(expected_len as! isize)) != 0 { expected_len = expected_len + 1 }
        var i: u16 = 0
        while i < expected_len { if FILE_BYTES[i as usize] != std.ptr.read(expected.as_ptr().offset(i as! isize)) { print("mismatch={i} actual={FILE_BYTES[i as usize]} expected={std.ptr.read(expected.as_ptr().offset(i as! isize))}"); std.process.exit(1) }; i = i + 1 }
        if FILE_LEN != expected_len || CON_LEN != 0 || PRINTER_LEN != 0 { std.process.exit(2) }
        PRN_MODE = 2; reset_capture(); write_prn_line()
        if CON_LEN != expected_len || FILE_WRITES != 0 || PRINTER_LEN != 0 { std.process.exit(3) }
        var j: u16 = 0
        while j < expected_len { if CON_BYTES[j as usize] != std.ptr.read(expected.as_ptr().offset(j as! isize)) { std.process.exit(12) }; j = j + 1 }
        PRN_MODE = 3; reset_capture(); write_prn_line()
        if PRINTER_LEN != expected_len || FILE_WRITES != 0 || CON_LEN != 0 { std.process.exit(4) }
        j = 0
        while j < expected_len { if PRINTER_BYTES[j as usize] != std.ptr.read(expected.as_ptr().offset(j as! isize)) { std.process.exit(13) }; j = j + 1 }
        PRN_MODE = 0; reset_capture(); write_prn_line()
        if FILE_WRITES != 0 || CON_LEN != 0 || PRINTER_LEN != 0 { std.process.exit(5) }
        PRN_MODE = 4
        LINE_ERROR = 0; reset_capture(); write_prn_line()
        if FILE_WRITES != 0 || CON_LEN != 0 || PRINTER_LEN != 0 { std.process.exit(6) }
        LINE_ERROR = 1; reset_capture(); write_prn_line()
        if CON_LEN != expected_len || FILE_WRITES != 0 || PRINTER_LEN != 0 { std.process.exit(7) }
        i = 0
        while i < expected_len { if CON_BYTES[i as usize] != std.ptr.read(expected.as_ptr().offset(i as! isize)) { std.process.exit(8) }; i = i + 1 }
        // Production process_line sets LINE_ERROR only around report_error and clears it before the next line.
        LINE_ERROR = 0; LINE_START = 0x1235; LINE_LEN = 4; ORIG_LEN = 4
        std.ptr.write(ORIGBUF.as_mut_ptr(), 71); std.ptr.write(ORIGBUF.as_mut_ptr().offset(1), 79); std.ptr.write(ORIGBUF.as_mut_ptr().offset(2), 79); std.ptr.write(ORIGBUF.as_mut_ptr().offset(3), 68)
        reset_capture(); write_prn_line()
        LINE_ERROR = 1; LINE_START = 0x1236; LINE_LEN = 5; ORIG_LEN = 5
        std.ptr.write(ORIGBUF.as_mut_ptr(), 66); std.ptr.write(ORIGBUF.as_mut_ptr().offset(1), 65); std.ptr.write(ORIGBUF.as_mut_ptr().offset(2), 68); std.ptr.write(ORIGBUF.as_mut_ptr().offset(3), 33); std.ptr.write(ORIGBUF.as_mut_ptr().offset(4), 33)
        write_prn_line()
        LINE_ERROR = 0; LINE_START = 0x1237; LINE_LEN = 4; ORIG_LEN = 4
        std.ptr.write(ORIGBUF.as_mut_ptr(), 78); std.ptr.write(ORIGBUF.as_mut_ptr().offset(1), 69); std.ptr.write(ORIGBUF.as_mut_ptr().offset(2), 88); std.ptr.write(ORIGBUF.as_mut_ptr().offset(3), 84)
        write_prn_line()
        const error_listing = "1236                       0007 BAD!!\r\n"
        var error_listing_len: u16 = 0
        while std.ptr.read(error_listing.as_ptr().offset(error_listing_len as! isize)) != 0 { error_listing_len = error_listing_len + 1 }
        if CON_LEN != error_listing_len { std.process.exit(9) }
        i = 0
        while i < error_listing_len { if CON_BYTES[i as usize] != std.ptr.read(error_listing.as_ptr().offset(i as! isize)) { std.process.exit(10) }; i = i + 1 }
        if FILE_WRITES != 0 || PRINTER_LEN != 0 { std.process.exit(11) }
        PRN_MODE = 2; reset_capture(); prn_put_dec5(10000)
        if CON_LEN != 5 || CON_BYTES[0] != 49 || CON_BYTES[1] != 48 || CON_BYTES[2] != 48 || CON_BYTES[3] != 48 || CON_BYTES[4] != 48 { std.process.exit(12) }
        reset_capture(); prn_put_dec5(65535)
        if CON_LEN != 5 || CON_BYTES[0] != 54 || CON_BYTES[1] != 53 || CON_BYTES[2] != 53 || CON_BYTES[3] != 51 || CON_BYTES[4] != 53 { std.process.exit(13) }
        const summary_zero = "\r\n\r\nError Count = 0000\r\n"
        const summary_one = "\r\n\r\nError Count = 0001\r\n"
        const summary_many = "\r\n\r\nError Count = 0002\r\n"
        var expected_summary = summary_zero.as_ptr()
        var expected_summary_len: u16 = 0
        while std.ptr.read(expected_summary.offset(expected_summary_len as! isize)) != 0 { expected_summary_len = expected_summary_len + 1 }
        PRN_MODE = 1; ERR_COUNT = 0; reset_capture(); report_error_count()
        if CON_LEN != expected_summary_len || FILE_LEN != expected_summary_len || PRINTER_LEN != 0 { std.process.exit(14) }
        i = 0
        while i < expected_summary_len {
            const expected_byte = std.ptr.read(expected_summary.offset(i as! isize))
            if CON_BYTES[i as usize] != expected_byte || FILE_BYTES[i as usize] != expected_byte { std.process.exit(15) }
            i = i + 1
        }
        expected_summary = summary_one.as_ptr()
        expected_summary_len = 0
        while std.ptr.read(expected_summary.offset(expected_summary_len as! isize)) != 0 { expected_summary_len = expected_summary_len + 1 }
        PRN_MODE = 2; ERR_COUNT = 1; reset_capture(); report_error_count()
        if CON_LEN != expected_summary_len || FILE_WRITES != 0 || PRINTER_LEN != 0 { std.process.exit(16) }
        i = 0
        while i < expected_summary_len { if CON_BYTES[i as usize] != std.ptr.read(expected_summary.offset(i as! isize)) { std.process.exit(17) }; i = i + 1 }
        expected_summary = summary_many.as_ptr()
        expected_summary_len = 0
        while std.ptr.read(expected_summary.offset(expected_summary_len as! isize)) != 0 { expected_summary_len = expected_summary_len + 1 }
        PRN_MODE = 3; ERR_COUNT = 2; reset_capture(); report_error_count()
        if CON_LEN != expected_summary_len || PRINTER_LEN != expected_summary_len || FILE_WRITES != 0 { std.process.exit(18) }
        i = 0
        while i < expected_summary_len { if CON_BYTES[i as usize] != std.ptr.read(expected_summary.offset(i as! isize)) || PRINTER_BYTES[i as usize] != std.ptr.read(expected_summary.offset(i as! isize)) { std.process.exit(19) }; i = i + 1 }
        var boundary: u16 = 127
        while boundary <= 129 {
            PRN_MODE = 1
            reset_capture()
            i = 0
            while i < boundary {
                prn_putc((i & 0xFF) as! u8)
                i = i + 1
            }
            if FILE_WRITES != boundary || FILE_LEN != boundary || CON_LEN != 0 || PRINTER_LEN != 0 { std.process.exit(20) }
            i = 0
            while i < boundary {
                if FILE_BYTES[i as usize] != (i & 0xFF) as! u8 { std.process.exit(21) }
                i = i + 1
            }
            boundary = boundary + 1
        }
        PRN_MODE = 0
        reset_capture()
        prn_putc(65)
        if FILE_WRITES != 0 || FILE_LEN != 0 || CON_LEN != 0 || PRINTER_LEN != 0 { std.process.exit(22) }
    }
    std.process.exit(0)
}
EOF
"$ANDLANG" build "$work/routing.and" -o "$work/routing-check"
"$work/routing-check"
if ! grep -Fq 'LINE_ERROR = 1' "$source" || ! grep -Fq 'if PASS == 2 { write_prn_line() }' "$source" || ! grep -Fq 'if PRN_MODE == 4 {' "$source"; then
    echo 'error: production Y error-line path is not wired through pass 2' >&2
    exit 1
fi
echo 'Production PRN routing byte-capture regression passed'
printf 'Guest ASM full source-line driver host test passed\n'
