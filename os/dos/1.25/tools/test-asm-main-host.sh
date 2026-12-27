#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

scratch="${TMPDIR:?}/dos125"
work="$scratch/asm-main-host-20261227"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
printf 'Guest ASM main host evidence: %s\n' "$work"
source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"
kernel_source="$script_dir/../src/main.and"

awk '
    entry {
        print
        entry_depth += gsub(/\{/, "{")
        entry_depth -= gsub(/\}/, "}")
        if (entry_depth == 0) entry=0
        next
    }
    skip {
        depth += gsub(/\{/, "{")
        depth -= gsub(/\}/, "}")
        if (depth == 0) skip=0
        next
    }
    /^@unchecked$/ { annotation=$0; next }
    /^fn main\(/ {
        print "@unchecked"
        print "fn guest_main() {"
        entry=1
        entry_depth=1
        next
    }
    /^fn / {
        excluded = $0 ~ /^fn (interrupt21|con_out|print_str|print_crlf|set_dta|fcb_call|fcb_open|parse29)\(/
        if (excluded) {
            annotation=""
            depth = gsub(/\{/, "{") - gsub(/\}/, "}")
            skip = depth > 0
            next
        }
        if (annotation != "") print annotation
        annotation=""
        print
        next
    }
    !skip { if (annotation != "") { print annotation; annotation="" }; print }
' "$source" | sed 's/const base = (0 as usize) as \*mut u8/const base = PSP.as_mut_ptr()/' >"$work/harness.and"

extract_functions() {
    source=$1
    shift
    awk -v wanted=" $* " '
        /^fn [[:alnum:]_]+\(/ {
            name = $2; sub(/\(.*/, "", name)
            keep = index(wanted, " " name " ") != 0
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth = opens - closes
            if (keep) print
            next
        }
        depth > 0 {
            line = $0
            opens = gsub(/\{/, "{", line)
            closes = gsub(/\}/, "}", line)
            depth += opens - closes
            if (keep) print
        }
    ' "$source"
}

cat >>"$work/harness.and" <<'EOF'

static mut PSP: [u8; 65536] = [0; 65536]
static mut HEX_OUT: [u8; 512] = [0; 512]
static mut HEX_LEN: u16 = 0
static mut PRN_OUT: [u8; 4096] = [0; 4096]
static mut PRN_LEN: u16 = 0
static mut PRINTER_OUT: [u8; 4096] = [0; 4096]
static mut PRINTER_LEN: u16 = 0
static mut INPUT_BYTES: [u8; 256] = [0; 256]
static mut INPUT_LEN: u16 = 0
static mut INPUT_POS: u16 = 0
static mut INPUT_FAIL: u8 = 0
static mut CREATE_COUNT: u16 = 0
static mut CLOSE_COUNT: u16 = 0
static mut OPEN_COUNT: u16 = 0
static mut OPEN_DRIVE: u8 = 0
static mut OPEN_NAME: [u8; 8] = [0; 8]
static mut OPEN_EXT: [u8; 3] = [0; 3]
static mut CREATE_DRIVES: [u8; 2] = [0; 2]
static mut CREATE_NAMES: [u8; 16] = [0; 16]
static mut CREATE_EXTS: [u8; 6] = [0; 6]
static mut FAIL_CLOSE: u8 = 0
static mut CONSOLE: [u8; 4096] = [0; 4096]
static mut CONSOLE_LEN: u16 = 0
static mut SUMMARY: u8 = 0
static mut NOFILE_SEEN: u8 = 0

@unchecked
fn interrupt21(ax: u16, _bx: u16, _cx: u16, dx: u16, _si: u16, _di: u16) -> u16 {
    unsafe {
        if ax == 0x0500 {
            std.ptr.write(PRINTER_OUT.as_mut_ptr().offset(PRINTER_LEN as! isize), dx as! u8)
            PRINTER_LEN = PRINTER_LEN + 1
        }
    }
    0
}
@unchecked
fn con_out(c: u8) {
    unsafe {
        std.ptr.write(CONSOLE.as_mut_ptr().offset(CONSOLE_LEN as! isize), c)
        CONSOLE_LEN = CONSOLE_LEN + 1
    }
}
@unchecked
fn print_str(p: *mut u8) {
    unsafe {
        if p == MSG_COMPLETE.as_mut_ptr() { SUMMARY = 1 }
        if p == MSG_NOFILE.as_mut_ptr() { NOFILE_SEEN = 1 }
        if p == ERR_UNDEF.as_mut_ptr() {
            const message = "Undefined label"
            var i: u16 = 0
            while i < 15 { con_out(std.ptr.read(message.as_ptr().offset(i as! isize))); i = i + 1 }
        }
    }
}
@unchecked
fn print_crlf() { con_out(13); con_out(10) }
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_open(fcb: *mut u8) -> u8 {
    unsafe {
        OPEN_COUNT = OPEN_COUNT + 1
        OPEN_DRIVE = std.ptr.read(fcb)
        var i: u8 = 0
        while i < 8 { std.ptr.write(OPEN_NAME.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((1 + i) as! isize))); i = i + 1 }
        i = 0
        while i < 3 { std.ptr.write(OPEN_EXT.as_mut_ptr().offset(i as! isize), std.ptr.read(fcb.offset((9 + i) as! isize))); i = i + 1 }
        i = 0
        while i < 8 {
            if std.ptr.read(fcb.offset((1 + i) as! isize)) != 32 { return 0 }
            i = i + 1
        }
        return 0xFF
    }
}
@unchecked
fn fcb_call(ah: u16, fcb: *mut u8) -> u8 {
    unsafe {
        if ah == 0x14 {
            if INPUT_FAIL != 0 { return 0xFF }
            if INPUT_POS >= INPUT_LEN { return 1 }
            var i: u16 = 0
            while i < 1024 {
                if INPUT_POS + i < INPUT_LEN {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), INPUT_BYTES[(INPUT_POS + i) as usize])
                } else {
                    std.ptr.write(DTA.as_mut_ptr().offset(i as! isize), 0)
                }
                i = i + 1
            }
            const remaining = INPUT_LEN - INPUT_POS
            INPUT_POS = INPUT_LEN
            if remaining < 1024 { return 3 }
            return 0
        }
        if ah == 0x16 {
            const slot = CREATE_COUNT
            std.ptr.write(CREATE_DRIVES.as_mut_ptr().offset(slot as! isize), std.ptr.read(fcb))
            var i: u8 = 0
            while i < 8 { std.ptr.write(CREATE_NAMES.as_mut_ptr().offset((slot * 8 + i as u16) as! isize), std.ptr.read(fcb.offset((1 + i) as! isize))); i = i + 1 }
            i = 0
            while i < 3 { std.ptr.write(CREATE_EXTS.as_mut_ptr().offset((slot * 3 + i as u16) as! isize), std.ptr.read(fcb.offset((9 + i) as! isize))); i = i + 1 }
            CREATE_COUNT = CREATE_COUNT + 1
            return 0
        }
        if ah == 0x15 {
            if fcb == HEX_FCB.as_mut_ptr() {
                std.ptr.write(HEX_OUT.as_mut_ptr().offset(HEX_LEN as! isize), OUTB[0])
                HEX_LEN = HEX_LEN + 1
            } else {
                std.ptr.write(PRN_OUT.as_mut_ptr().offset(PRN_LEN as! isize), OUTB[0])
                PRN_LEN = PRN_LEN + 1
            }
            return 0
        }
        if ah == 0x10 { CLOSE_COUNT = CLOSE_COUNT + 1; if FAIL_CLOSE != 0 { return 0xFF }; return 0 }
        if ah == 0x13 { return 0 }
    }
    0
}

EOF

# Reuse the kernel AH=29 parser and segmented-memory adapters.
awk '/^static mut PARSE29_DS:/ { copy=1 } copy { print } /^static mut PARSE29_FCB:/ { exit }' "$kernel_source" >>"$work/harness.and"
extract_functions "$kernel_source" parse29 parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse \
    | sed -e 's/^fn parse29(/fn kernel_parse29(/' -e 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

static mut NUMDRV: u8 = 2
@unchecked
fn drive_count() -> u8 { unsafe { NUMDRV } }
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe { std.ptr.write(dst.offset(i as! isize), PSP[(off + i) as usize]) }
        i = i + 1
    }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe { std.ptr.write(PSP.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }
        i = i + 1
    }
}
@unchecked
fn parse29(input: *mut u8, fcb: *mut u8) -> Parse29Result {
    unsafe {
        var i: u16 = 0
        while i < 128 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(input.offset(i as! isize)))
            i = i + 1
        }
        i = 0
        while i < 16 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x2000 + i) as! isize), std.ptr.read(fcb.offset(i as! isize)))
            i = i + 1
        }
        PARSE29_DS = 0
        PARSE29_ES = 0
        PARSE29_SI = 0x1000
        PARSE29_DI = 0x2000
        PARSE29_AL = 1
        kernel_parse29()
        far_copy_to_seg(0, PARSE29_DI, PARSE29_FCB.as_mut_ptr(), 16)
        i = 0
        while i < 16 {
            std.ptr.write(fcb.offset(i as! isize), PARSE29_FCB[i as usize])
            i = i + 1
        }
        Parse29Result { code: PARSE29_RESULT, si: PARSE29_POS - 0x1000 }
    }
}

@unchecked
fn check(value: bool, code: u8) { if !value { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn reset() {
    unsafe {
        HEX_LEN = 0
        PRN_LEN = 0
        PRINTER_LEN = 0
        INPUT_POS = 0
        INPUT_FAIL = 0
        CREATE_COUNT = 0
        CLOSE_COUNT = 0
        OPEN_COUNT = 0
        OPEN_DRIVE = 0
        FAIL_CLOSE = 0
        CONSOLE_LEN = 0
        SUMMARY = 0
        NOFILE_SEEN = 0
        var p: u16 = 0
        while p < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x80 + p) as! isize), 0); p = p + 1 }
        const tail = "TEST.ASM"
        std.ptr.write(PSP.as_mut_ptr().offset(0x80), 8)
        p = 0
        while p < 8 { std.ptr.write(PSP.as_mut_ptr().offset((0x81 + p) as! isize), std.ptr.read(tail.as_ptr().offset(p as! isize))); p = p + 1 }
        INPUT_LEN = 36
        const text = "ORG 100H\r\nSTART: DB 01H,02H\r\nEND\r\n"
        var i: u16 = 0
        while i < INPUT_LEN {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(i as! isize), std.ptr.read(text.as_ptr().offset(i as! isize)))
            i = i + 1
        }
        HEX_ENABLED = 1
        PRN_MODE = 1
        SYM_REQUEST = 0
        ERR_COUNT = 0
    }
}
fn set_tail(text: *mut u8, len: u8) {
    unsafe {
        var i: u16 = 0
        while i < 128 { std.ptr.write(PSP.as_mut_ptr().offset((0x80 + i) as! isize), 0); i = i + 1 }
        std.ptr.write(PSP.as_mut_ptr().offset(0x80), len)
        i = 0
        while i < len as! u16 {
            std.ptr.write(PSP.as_mut_ptr().offset((0x81 + i) as! isize), std.ptr.read(text.offset(i as! isize)))
            i = i + 1
        }
    }
}
fn main() {
    unsafe {
        reset()
        guest_main()
        const expected_hex = ":020100000102FA\r\n:0000000000\r\n"
        var expected_len: u16 = 0
        while std.ptr.read(expected_hex.as_ptr().offset(expected_len as! isize)) != 0 { expected_len = expected_len + 1 }
        check(HEX_LEN == expected_len + 1 && HEX_OUT[expected_len as usize] == 0x1A, 1)
        var i: u16 = 0
        while i < expected_len {
            check(HEX_OUT[i as usize] == std.ptr.read(expected_hex.as_ptr().offset(i as! isize)), 2)
            i = i + 1
        }
        const expected_prn = "\r\n\r\nError Count = 0000\r\n"
        var prn_len: u16 = 0
        while std.ptr.read(expected_prn.as_ptr().offset(prn_len as! isize)) != 0 { prn_len = prn_len + 1 }
        check(PRN_LEN >= prn_len + 1 && PRN_OUT[(PRN_LEN - 1) as usize] == 0x1A, 3)
        i = 0
        while i < prn_len {
            check(PRN_OUT[(PRN_LEN - prn_len - 1 + i) as usize] == std.ptr.read(expected_prn.as_ptr().offset(i as! isize)), 4)
            i = i + 1
        }
        check(CREATE_COUNT == 2 && CLOSE_COUNT == 3 && OPEN_COUNT == 1 && ERR_COUNT == 0 && SUMMARY == 1, 5)
        check(OPEN_DRIVE == 0 && OPEN_NAME[0] == 84 && OPEN_NAME[1] == 69 && OPEN_NAME[2] == 83 && OPEN_NAME[3] == 84 && OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 6)
        check(CREATE_DRIVES[0] == 0 && CREATE_DRIVES[1] == 0, 7)
        check(CREATE_NAMES[0] == 84 && CREATE_NAMES[1] == 69 && CREATE_NAMES[2] == 83 && CREATE_NAMES[3] == 84 && CREATE_NAMES[8] == 84 && CREATE_NAMES[9] == 69 && CREATE_NAMES[10] == 83 && CREATE_NAMES[11] == 84, 8)
        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 9)

        reset()
        var console_tail: [u8; 8] = [84,69,83,84,46,65,65,88]
        set_tail(console_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 2 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRINTER_LEN == 0 && CONSOLE_LEN > 0, 16)
        var x_len = CONSOLE_LEN
        var x_bytes: [u8; 4096] = [0; 4096]
        i = 0
        while i < x_len { x_bytes[i as usize] = CONSOLE[i as usize]; i = i + 1 }

        reset()
        var printer_tail: [u8; 8] = [84,69,83,84,46,65,65,80]
        set_tail(printer_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 3, 17)
        check(CREATE_COUNT == 1 && CLOSE_COUNT == 2, 20)
        check(CONSOLE_LEN == 28, 21)
        const expected_console = "\r\n\r\n\r\nError Count = 0000\r\n\r\n"
        i = 0
        while i < CONSOLE_LEN { check(CONSOLE[i as usize] == std.ptr.read(expected_console.as_ptr().offset(i as! isize)), 24); i = i + 1 }
        check(PRINTER_LEN + 4 == x_len, 22)
        i = 0
        while i < PRINTER_LEN { check(PRINTER_OUT[i as usize] == x_bytes[(i + 2) as usize], 18); i = i + 1 }

        reset()
        var errors_tail: [u8; 8] = [84,69,83,84,46,65,65,89]
        set_tail(errors_tail.as_mut_ptr(), 8)
        guest_main()
        check(PRN_MODE == 4 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRN_LEN == 0 && PRINTER_LEN == 0, 27)
        check(ERR_COUNT == 0 && CONSOLE_LEN == 28 && SUMMARY == 1, 28)

        reset()
        set_tail(errors_tail.as_mut_ptr(), 8)
        const undefined_source = "ORG 100H\r\nDB MISSING\r\nEND\r\n"
        INPUT_LEN = 0
        while std.ptr.read(undefined_source.as_ptr().offset(INPUT_LEN as! isize)) != 0 {
            std.ptr.write(INPUT_BYTES.as_mut_ptr().offset(INPUT_LEN as! isize), std.ptr.read(undefined_source.as_ptr().offset(INPUT_LEN as! isize)))
            INPUT_LEN = INPUT_LEN + 1
        }
        guest_main()
        check(PRN_MODE == 4 && CREATE_COUNT == 1 && CLOSE_COUNT == 2 && PRN_LEN == 0 && PRINTER_LEN == 0, 19)
        check(ERR_COUNT == 1 && HEX_LEN > 0 && HEX_OUT[(HEX_LEN - 1) as usize] == 0x1A, 25)
        const undefined_diagnostic = "***** ERROR:  Undefined label\r\n"
        var diagnostic_found = false
        var scan: u16 = 0
        while scan + 31 <= CONSOLE_LEN {
            var matched = true
            var d: u16 = 0
            while d < 31 {
                if CONSOLE[(scan + d) as usize] != std.ptr.read(undefined_diagnostic.as_ptr().offset(d as! isize)) { matched = false }
                d = d + 1
            }
            if matched { diagnostic_found = true }
            scan = scan + 1
        }
        check(diagnostic_found, 26)

        reset()
        var routed: [u8; 8] = [84,69,83,84,46,66,68,69]
        set_tail(routed.as_mut_ptr(), 8)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 10)
        check(CREATE_COUNT == 2 && CREATE_DRIVES[0] == 4 && CREATE_DRIVES[1] == 5 && CLOSE_COUNT == 3, 11)
        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 12)

        reset()
        var suppressed: [u8; 8] = [84,69,83,84,46,65,90,90]
        set_tail(suppressed.as_mut_ptr(), 8)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 1, 13)

        reset()
        var invalid: [u8; 8] = [84,69,83,84,46,65,81,65]
        set_tail(invalid.as_mut_ptr(), 8)
        guest_main()
        check(OPEN_COUNT == 0 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 14)

        reset()
        INPUT_FAIL = 1
        guest_main()
        check(CREATE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0 && CLOSE_COUNT == 1, 15)

        reset()
        var mixed_drive_tail: [u8; 12] = [98,58,77,105,88,101,68,46,98,68,101,0]
        set_tail(mixed_drive_tail.as_mut_ptr(), 11)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_NAME[0] == 77 && OPEN_NAME[1] == 73 && OPEN_NAME[2] == 88 && OPEN_NAME[3] == 69 && OPEN_NAME[4] == 68 && OPEN_NAME[5] == 32 && OPEN_NAME[6] == 32 && OPEN_NAME[7] == 32, 29)
        check(OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77, 32)
        check(CREATE_COUNT == 2 && CREATE_DRIVES[0] == 4 && CREATE_DRIVES[1] == 5 && CLOSE_COUNT == 3, 30)
        check(CREATE_NAMES[0] == 77 && CREATE_NAMES[1] == 73 && CREATE_NAMES[2] == 88 && CREATE_NAMES[3] == 69 && CREATE_NAMES[4] == 68 && CREATE_NAMES[5] == 32 && CREATE_NAMES[6] == 32 && CREATE_NAMES[7] == 32, 31)
        check(CREATE_NAMES[8] == 77 && CREATE_NAMES[9] == 73 && CREATE_NAMES[10] == 88 && CREATE_NAMES[11] == 69 && CREATE_NAMES[12] == 68 && CREATE_NAMES[13] == 32 && CREATE_NAMES[14] == 32 && CREATE_NAMES[15] == 32, 33)
        check(CREATE_EXTS[0] == 72 && CREATE_EXTS[1] == 69 && CREATE_EXTS[2] == 88 && CREATE_EXTS[3] == 80 && CREATE_EXTS[4] == 82 && CREATE_EXTS[5] == 78, 34)

        var star_input: [u8; 3] = [42,0,0]
        var wildcard_fcb: [u8; 16] = [0; 16]
        var parsed = parse29(star_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        check(parsed.code == 1 && wildcard_fcb[1] == 63 && wildcard_fcb[8] == 63 && wildcard_fcb[9] == 32, 35)
        var question_input: [u8; 4] = [65,63,0,0]
        wildcard_fcb = [0; 16]
        parsed = parse29(question_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        check(parsed.code == 1 && wildcard_fcb[1] == 65 && wildcard_fcb[2] == 63 && wildcard_fcb[3] == 32, 36)
        var star_ext_input: [u8; 8] = [78,65,77,69,46,42,0,0]
        wildcard_fcb = [0; 16]
        parsed = parse29(star_ext_input.as_mut_ptr(), wildcard_fcb.as_mut_ptr())
        check(parsed.code == 1 && wildcard_fcb[1] == 78 && wildcard_fcb[9] == 63 && wildcard_fcb[11] == 63, 37)

        reset()
        var wildcard_tail: [u8; 9] = [84,69,83,84,42,46,65,83,77]
        set_tail(wildcard_tail.as_mut_ptr(), 9)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_NAME[0] == 84 && OPEN_NAME[3] == 84 && OPEN_NAME[4] == 63 && OPEN_NAME[7] == 63, 38)
        check(OPEN_EXT[0] == 65 && OPEN_EXT[1] == 83 && OPEN_EXT[2] == 77 && CREATE_COUNT == 2, 39)

        reset()
        set_tail(wildcard_tail.as_mut_ptr(), 0)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 0 && OPEN_NAME[0] == 32 && OPEN_EXT[0] == 65, 40)
        check(NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 41)

        reset()
        var drive_only_tail: [u8; 2] = [66,58]
        set_tail(drive_only_tail.as_mut_ptr(), 2)
        guest_main()
        check(OPEN_COUNT == 1 && OPEN_DRIVE == 2 && OPEN_NAME[0] == 32 && OPEN_EXT[0] == 65, 42)
        check(NOFILE_SEEN == 1 && CREATE_COUNT == 0 && CLOSE_COUNT == 0 && HEX_LEN == 0 && PRN_LEN == 0, 43)
    }
    println("Guest ASM main host test passed")
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: production ASM routing, AH=29 wildcard status, empty and drive-only rejection, source loading, two passes, and no-output failure paths\n'
