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
work="${COMMAND_ASM_HOST_WORK:-$scratch/command-asm-host-expression-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
command_source="${COMMAND_SOURCE:-$script_dir/../command/src/main.and}"
asm_source="${ASM_SOURCE:-$script_dir/../asm/src/main.and}"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"
printf 'COMMAND/ASM FCB host evidence: %s\n' "$work"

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

cat >"$work/harness.and" <<'EOF'
@repr(C)
struct Parse29Result { code: u8, si: u16 }
static mut SEGMENT_MEMORY: [u8; 65536] = [0; 65536]
static mut NUMDRV: u8 = 2
@unchecked
fn drive_count() -> u8 { unsafe { NUMDRV } }
static mut HEX_FCB: [u8; 37] = [0; 37]
static mut PRN_FCB: [u8; 37] = [0; 37]
static mut OUTB: [u8; 1] = [0; 1]
static mut HEX_ENABLED: u8 = 1
static mut PRN_MODE: u8 = 1
static mut LISTING_REPLAY: u8 = 0
static mut Y_DATA_LINE: u8 = 0
static mut HEX_DRIVE: u8 = 0
static mut PRN_DRIVE: u8 = 0
static mut OUT_ERROR: u8 = 0
static mut SYM_CONSOLE: u8 = 0
static mut FILE_WRITES: u16 = 0
static mut CONSOLE_WRITES: u16 = 0
static mut PRINTER_WRITES: u16 = 0
@unchecked
fn set_dta(_p: *mut u8) {}
@unchecked
fn fcb_call(_ah: u16, _fcb: *mut u8) -> u8 { unsafe { FILE_WRITES = FILE_WRITES + 1 }; 0 }
@unchecked
fn con_out(_c: u8) { unsafe { CONSOLE_WRITES = CONSOLE_WRITES + 1 } }
@unchecked
fn interrupt21(_ax: u16, _bx: u16, _cx: u16, _dx: u16, _si: u16, _di: u16) -> u16 { unsafe { PRINTER_WRITES = PRINTER_WRITES + 1 }; 0 }
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe { std.ptr.write(dst.offset(i as! isize), SEGMENT_MEMORY[(off + i) as usize]) }
        i = i + 1
    }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len {
        unsafe { std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }
        i = i + 1
    }
}
EOF

# Copy the production kernel parser state and parser/helper implementations.
awk '/^static mut PARSE29_DS:/ { copy=1 } copy { print } /^static mut PARSE29_FCB:/ { exit }' "$kernel_source" >>"$work/harness.and"
extract_functions "$kernel_source" parse29 parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse | sed 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

@unchecked
fn parse_command29(input: *mut u8, fcb: *mut u8) -> Parse29Result {
    unsafe {
        PARSE29_DS = 0
        PARSE29_ES = 0
        PARSE29_SI = input as usize as! u16
        PARSE29_DI = fcb as usize as! u16
        PARSE29_AL = 1
        parse29()
        far_copy_to_seg(0, PARSE29_DI, PARSE29_FCB.as_mut_ptr(), 16)
        Parse29Result { code: PARSE29_RESULT, si: PARSE29_POS }
    }
}
EOF

# COM and EXE both use setup_child for the two default FCBs.
awk '
    /^fn setup_child\(/ { setup=1 }
    /^}/ { setup=0 }
    setup && index($0, "const first = parse29(tail, base.offset(0x5C))") { print; found=1; next }
    setup && found && index($0, "const second = parse29((first.si as usize) as *mut u8, base.offset(0x6C))") { print; exit }
' "$command_source" | sed 's/parse29(/parse_command29(/g' >"$work/command-parse.statements"
if [[ $(grep -c 'const first = parse_command29' "$work/command-parse.statements") != 1 || $(grep -c 'const second = parse_command29' "$work/command-parse.statements") != 1 ]]; then
    echo 'error: failed to extract COMMAND COM first/second parse statements' >&2
    exit 1
fi
{
    echo '@unchecked'
    echo 'fn command_parse_pair(tail: *mut u8, base: *mut u8) -> u16 {'
    echo '    unsafe {'
    cat "$work/command-parse.statements"
    echo '        (first.code as! u16) | ((second.code as! u16) << 8)'
    echo '    }'
    echo '}'
} >>"$work/harness.and"

# Use ASM's production symbol-request function, including its own helpers.
extract_functions "$asm_source" command_requests_symbols rd wr upper is_ws set_ext drive_selector select_io prepare_output_fcbs hex_putc prn_putc >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

fn check_case(input: *mut u8, len: u16, expected_drive: u8, expected_name: u8, expected_ext: u8, expected_selector: u8, expected_symbols: bool) {
    unsafe {
        var i: u16 = 0
        while i < len {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(input.offset(i as! isize)))
            i = i + 1
        }
        const tail = (0x1000 as usize) as *mut u8
        const base = (0 as usize) as *mut u8
        if command_parse_pair(tail, base) != 0 { std.process.exit(3) }
        if SEGMENT_MEMORY[0x5C] != expected_drive || SEGMENT_MEMORY[0x5D] != expected_name || SEGMENT_MEMORY[0x65] != expected_ext { std.process.exit(1) }
        if SEGMENT_MEMORY[0x6D] != expected_selector { std.process.exit(2) }
        var fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 18 {
            fcb[i as usize] = SEGMENT_MEMORY[(0x5C + i) as usize]
            i = i + 1
        }
        if command_requests_symbols(input, len, fcb.as_mut_ptr()) != expected_symbols { std.process.exit(1) }
    }
}
fn main() {
    unsafe {
        var with_s: [u8; 7] = [78,65,77,69,32,83,0]
        var slash_s: [u8; 8] = [78,65,77,69,32,47,83,0]
        var slash_sx: [u8; 9] = [78,65,77,69,32,47,83,88,0]
        var slash_lower_space: [u8; 10] = [32,78,65,77,69,9,47,115,32,0]
        var slash_trailing_space: [u8; 9] = [78,65,77,69,32,47,83,32,0]
        var no_selector: [u8; 5] = [78,65,77,69,0]
        var drive_extension: [u8; 13] = [66,58,78,65,77,69,46,65,83,77,32,83,0]
        check_case(with_s.as_mut_ptr(), 6, 0, 78, 32, 83, true)
        check_case(slash_s.as_mut_ptr(), 7, 0, 78, 32, 32, true)
        check_case(slash_sx.as_mut_ptr(), 8, 0, 78, 32, 32, false)
        check_case(slash_lower_space.as_mut_ptr(), 9, 0, 78, 32, 32, true)
        check_case(slash_trailing_space.as_mut_ptr(), 8, 0, 78, 32, 32, true)
        check_case(no_selector.as_mut_ptr(), 4, 0, 78, 32, 32, false)
        check_case(drive_extension.as_mut_ptr(), 12, 2, 78, 65, 83, true)
        if drive_selector(65) != 1 || drive_selector(79) != 15 || drive_selector(80) != 0 || drive_selector(97) != 1 { std.process.exit(26) }
        if drive_selector(64) != 0 || drive_selector(90) != 0 { std.process.exit(27) }
        var selected: [u8; 16] = [78,65,77,69,46,66,67,65,0,0,0,0,0,0,0,0]
        var i: u16 = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), selected[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 { std.process.exit(4) }
        const parsed_fcb = SEGMENT_MEMORY.as_mut_ptr().offset(0x5C)
        if !select_io(parsed_fcb) { std.process.exit(5) }
        if rd(parsed_fcb, 0) != 2 || HEX_DRIVE != 3 || PRN_DRIVE != 1 || HEX_ENABLED != 1 || PRN_MODE != 1 { std.process.exit(6) }
        prepare_output_fcbs(parsed_fcb)
        if rd(HEX_FCB.as_mut_ptr(), 0) != 3 || rd(PRN_FCB.as_mut_ptr(), 0) != 1 { std.process.exit(18) }
        if rd(HEX_FCB.as_mut_ptr(), 1) != 78 || rd(HEX_FCB.as_mut_ptr(), 2) != 65 || rd(HEX_FCB.as_mut_ptr(), 3) != 77 || rd(HEX_FCB.as_mut_ptr(), 4) != 69 { std.process.exit(19) }
        if rd(HEX_FCB.as_mut_ptr(), 9) != 72 || rd(HEX_FCB.as_mut_ptr(), 10) != 69 || rd(HEX_FCB.as_mut_ptr(), 11) != 88 { std.process.exit(20) }
        if rd(PRN_FCB.as_mut_ptr(), 9) != 80 || rd(PRN_FCB.as_mut_ptr(), 10) != 82 || rd(PRN_FCB.as_mut_ptr(), 11) != 78 { std.process.exit(21) }
        wr(parsed_fcb, 0, 2)
        wr(parsed_fcb, 9, 66)
        wr(parsed_fcb, 10, 32)
        wr(parsed_fcb, 11, 32)
        if !select_io(parsed_fcb) || rd(parsed_fcb, 0) != 2 || HEX_DRIVE != 0 || PRN_DRIVE != 0 { std.process.exit(22) }
        prepare_output_fcbs(parsed_fcb)
        if rd(HEX_FCB.as_mut_ptr(), 0) != 0 || rd(PRN_FCB.as_mut_ptr(), 0) != 0 { std.process.exit(23) }
        if rd(HEX_FCB.as_mut_ptr(), 9) != 72 || rd(HEX_FCB.as_mut_ptr(), 10) != 69 || rd(HEX_FCB.as_mut_ptr(), 11) != 88 { std.process.exit(24) }
        if rd(PRN_FCB.as_mut_ptr(), 9) != 80 || rd(PRN_FCB.as_mut_ptr(), 10) != 82 || rd(PRN_FCB.as_mut_ptr(), 11) != 78 { std.process.exit(25) }
        var suppressed: [u8; 16] = [78,65,77,69,46,65,90,90,0,0,0,0,0,0,0,0]
        i = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), suppressed[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 { std.process.exit(7) }
        if !select_io(parsed_fcb) || HEX_ENABLED != 0 || PRN_MODE != 0 { std.process.exit(8) }
        FILE_WRITES = 0
        hex_putc(65)
        prn_putc(66)
        if FILE_WRITES != 0 { std.process.exit(9) }
        var console: [u8; 16] = [78,65,77,69,46,65,66,88,0,0,0,0,0,0,0,0]
        i = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), console[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 || !select_io(parsed_fcb) { std.process.exit(12) }
        CONSOLE_WRITES = 0
        prn_putc(67)
        if PRN_MODE != 2 || CONSOLE_WRITES != 1 { std.process.exit(13) }
        var printer: [u8; 16] = [78,65,77,69,46,65,66,80,0,0,0,0,0,0,0,0]
        i = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), printer[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 || !select_io(parsed_fcb) { std.process.exit(14) }
        PRINTER_WRITES = 0
        prn_putc(68)
        if PRN_MODE != 3 || PRINTER_WRITES != 1 { std.process.exit(15) }
        var errors_only: [u8; 16] = [78,65,77,69,46,65,66,89,0,0,0,0,0,0,0,0]
        i = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), errors_only[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 || !select_io(parsed_fcb) { std.process.exit(16) }
        FILE_WRITES = 0
        prn_putc(69)
        if PRN_MODE != 4 || FILE_WRITES != 0 { std.process.exit(17) }
        var invalid: [u8; 16] = [78,65,77,69,46,65,81,90,0,0,0,0,0,0,0,0]
        i = 0
        while i < 16 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), invalid[i as usize])
            i = i + 1
        }
        if command_parse_pair((0x1000 as usize) as *mut u8, (0 as usize) as *mut u8) != 0 { std.process.exit(10) }
        if select_io(parsed_fcb) { std.process.exit(11) }
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'COMMAND COM loader / ASM symbol-option host test passed\n'
