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
mkdir -p "$scratch"
work=$(mktemp -d "$scratch/command-asm-host.XXXXXXXX")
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

# Extract the actual first/second parse statements from COMMAND's COM loader.
awk '
    index($0, "const first = parse29(tail, base.offset(0x5C))") { occurrence++; if (occurrence == 2) { print; found=1 }; next }
    found && index($0, "const second = parse29((first.si as usize) as *mut u8, base.offset(0x6C))") { print; exit }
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
extract_functions "$asm_source" command_requests_symbols rd upper is_ws >>"$work/harness.and"
cat >>"$work/harness.and" <<'EOF'

fn check_case(input: *mut u8, len: u16, expected: bool) {
    unsafe {
        var i: u16 = 0
        while i < len {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(input.offset(i as! isize)))
            i = i + 1
        }
        const tail = (0x1000 as usize) as *mut u8
        const base = (0 as usize) as *mut u8
        const codes = command_parse_pair(tail, base)
        if codes != 0 { std.process.exit(3) }
        var fcb: [u8; 37] = [0; 37]
        i = 0
        while i < 16 {
            fcb[i as usize] = SEGMENT_MEMORY[(0x5C + i) as usize]
            i = i + 1
        }
        if command_requests_symbols(input, len, fcb.as_mut_ptr()) != expected { std.process.exit(1) }
    }
}
fn check_drive_fcb() {
    unsafe {
        var input: [u8; 13] = [66,58,78,65,77,69,46,65,83,77,32,83,0]
        var i: u16 = 0
        while i < 12 {
            std.ptr.write(SEGMENT_MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), input[i as usize])
            i = i + 1
        }
        const tail = (0x1000 as usize) as *mut u8
        const base = (0 as usize) as *mut u8
        if command_parse_pair(tail, base) != 0 { std.process.exit(4) }
        const first = SEGMENT_MEMORY.as_ptr().offset(0x5C)
        const second = SEGMENT_MEMORY.as_mut_ptr().offset(0x6C)
        if std.ptr.read(first) != 2 { std.process.exit(5) }
        const expected_name: [u8; 11] = [78,65,77,69,32,32,32,32,65,83,77]
        i = 0
        while i < 11 {
            if std.ptr.read(first.offset((i + 1) as! isize)) != expected_name[i as usize] { std.process.exit(6) }
            i = i + 1
        }
        if std.ptr.read(second) != 0 || std.ptr.read(second.offset(1)) != 83 { std.process.exit(7) }
        i = 2
        while i < 12 {
            if std.ptr.read(second.offset(i as! isize)) != 32 { std.process.exit(7) }
            i = i + 1
        }
        // Function 29h writes the 16-byte FCB; DOS owns its selector byte.
        if std.ptr.read(second.offset(17)) != 0 { std.process.exit(8) }
        if command_requests_symbols(input.as_mut_ptr(), 12, second) { std.process.exit(9) }
        std.ptr.write(second.offset(17), 83)
        if std.ptr.read(second.offset(17)) != 83 || !command_requests_symbols(input.as_mut_ptr(), 12, second) { std.process.exit(10) }
        std.ptr.write(second.offset(17), 0)
        if std.ptr.read(second.offset(17)) != 0 || command_requests_symbols(input.as_mut_ptr(), 12, second) { std.process.exit(11) }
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
        check_case(with_s.as_mut_ptr(), 6, false)
        check_case(slash_s.as_mut_ptr(), 7, true)
        check_case(slash_sx.as_mut_ptr(), 8, false)
        check_case(slash_lower_space.as_mut_ptr(), 9, true)
        check_case(slash_trailing_space.as_mut_ptr(), 8, true)
        check_case(no_selector.as_mut_ptr(), 4, false)
        check_case(drive_extension.as_mut_ptr(), 12, false)
        check_drive_fcb()
    }
    std.process.exit(0)
}
EOF

"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'COMMAND COM loader / ASM symbol-option host test passed\n'
