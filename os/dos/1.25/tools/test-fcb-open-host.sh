#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work="${FCB_OPEN_HOST_WORK:-${TMPDIR:?}/dos125/fcb-open-host-20261227}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"
asm_source="$script_dir/../asm/src/main.and"

extract_functions() {
    source=$1
    shift
    awk -v wanted=" $* " '
        /^fn [[:alnum:]_]+\(/ {
            name = $2; sub(/\(.*/, "", name)
            keep = index(wanted, " " name " ") != 0
            line = $0
            depth = gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
            if (keep) print
            next
        }
        depth > 0 {
            line = $0
            depth += gsub(/\{/, "{", line) - gsub(/\}/, "}", line)
            if (keep) print
        }
    ' "$source"
}

cat >"$work/harness.and" <<'EOF'
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 0, maxent: 16, firrec: 0, maxclus: 0, fatsiz: 0, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut LASTENT: u16 = 0
static mut OPENED: u16 = 0xFFFF
static mut FAT_LOADS: u16 = 0
static mut TESTCASE: u8 = 0
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    if sec != 4 { return 1 }
    0
}
@unchecked
fn device_id(_name: *mut u8) -> u8 { 0 }
@unchecked
fn open_device(_fcb: *mut u8, _id: u8) {}
@unchecked
fn open_ent(_drv: u8, _fcb: *mut u8, ent: u16) -> u8 { unsafe { OPENED = ent }; 0 }
@unchecked
fn load_fat(_drv: u8) -> u8 { unsafe { FAT_LOADS = FAT_LOADS + 1 }; 0 }
static mut PARSE29_DS: u16 = 0
static mut PARSE29_SI: u16 = 0
static mut PARSE29_ES: u16 = 0
static mut PARSE29_DI: u16 = 0
static mut PARSE29_AL: u8 = 0
static mut PARSE29_RESULT: u8 = 0
static mut PARSE29_POS: u16 = 0
static mut PARSE29_LEN: u16 = 0
static mut PARSE29_FPOS: u16 = 0
static mut PARSE29_AMB: u8 = 0
static mut PARSE29_INBUF: [u8; 128] = [0; 128]
static mut PARSE29_FCB: [u8; 16] = [0; 16]
static mut MEMORY: [u8; 65536] = [0; 65536]
@unchecked
fn drive_count() -> u8 { 2 }
@unchecked
fn far_copy_from_seg(_seg: u16, off: u16, dst: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(dst.offset(i as! isize), MEMORY[(off + i) as usize]) }; i = i + 1 }
}
@unchecked
fn far_copy_to_seg(_seg: u16, off: u16, src: *mut u8, len: u16) {
    var i: u16 = 0
    while i < len { unsafe { std.ptr.write(MEMORY.as_mut_ptr().offset((off + i) as! isize), std.ptr.read(src.offset(i as! isize))) }; i = i + 1 }
}
@unchecked
fn parse_input(text: *mut u8, fcb: *mut u8) -> u8 {
    unsafe {
        var i: u16 = 0
        while std.ptr.read(text.offset(i as! isize)) != 0 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), std.ptr.read(text.offset(i as! isize))); i = i + 1 }
        std.ptr.write(MEMORY.as_mut_ptr().offset((0x1000 + i) as! isize), 0)
        i = 0
        while i < 16 { std.ptr.write(MEMORY.as_mut_ptr().offset((0x2000 + i) as! isize), 0); i = i + 1 }
        PARSE29_DS = 0
        PARSE29_SI = 0x1000
        PARSE29_ES = 0
        PARSE29_DI = 0x2000
        PARSE29_AL = 1
        parse29()
        far_copy_to_seg(0, PARSE29_DI, PARSE29_FCB.as_mut_ptr(), 16)
        i = 0
        while i < 16 { std.ptr.write(fcb.offset(i as! isize), PARSE29_FCB[i as usize]); i = i + 1 }
        PARSE29_RESULT
    }
}
fn set_entry(slot: u16, first: u8, name: *mut u8, len: u8) {
    unsafe {
        const base = slot * 32
        std.ptr.write(DIRSECT.as_mut_ptr().offset(base as! isize), first)
        var i: u16 = 1
        while i < len as u16 { std.ptr.write(DIRSECT.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        while i < 11 { std.ptr.write(DIRSECT.as_mut_ptr().offset((base + i) as! isize), 32); i = i + 1 }
    }
}
fn set_attr(slot: u16, attr: u8) {
    unsafe { std.ptr.write(DIRSECT.as_mut_ptr().offset((slot * 32 + 11) as! isize), attr) }
}
fn check_open(text: *mut u8, expected: u16, result: u8) {
    unsafe {
        var fcb: [u8; 16] = [0; 16]
        const parse_result = parse_input(text, fcb.as_mut_ptr())
        check(parse_result == 0 || parse_result == 1, 50)
        check(fcb[0] == 0, 51)
        TESTCASE = TESTCASE + 1
        OPENED = 0xFFFF
        check(fcb_open(0, fcb.as_mut_ptr()) == result, 60 + TESTCASE)
        check(OPENED == expected, 4)
        if result == 0 { check(FAT_LOADS > 0, 5) }
    }
}
fn check_selector_open(text: *mut u8, expected: u16) {
    unsafe {
        var fcb: [u8; 16] = [0; 16]
        check(parse_input(text, fcb.as_mut_ptr()) == 0, 58)
        set_ext(fcb.as_mut_ptr(), 65, 83, 77)
        check(fcb[1] == 84 && fcb[2] == 69 && fcb[3] == 83 && fcb[4] == 84, 59)
        check(fcb[9] == 65 && fcb[10] == 83 && fcb[11] == 77, 60)
        OPENED = 0xFFFF
        check(fcb_open(0, fcb.as_mut_ptr()) == 0, 61)
        check(OPENED == expected, 62)
    }
}
@unchecked
fn check(value: bool, code: u8) { if !value { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn main() {
    unsafe {
        var first: [u8; 11] = [84,69,83,84,32,32,32,32,65,83,77]
        var next: [u8; 11] = [84,69,83,84,49,50,51,52,65,83,77]
        var other_ext: [u8; 11] = [84,69,83,84,32,32,32,32,66,73,78]
        var other: [u8; 11] = [79,84,72,69,82,32,32,32,65,83,77]
        var hidden_name: [u8; 11] = [72,73,68,68,69,78,32,32,65,83,77]
        var system_name: [u8; 11] = [83,89,83,84,69,77,32,32,65,83,77]
        var after_end: [u8; 11] = [65,70,84,69,82,32,32,32,65,83,77]
        set_entry(0, 0xE5, first.as_mut_ptr(), 11)
        set_entry(1, 0x54, first.as_mut_ptr(), 11)
        set_attr(1, 2)
        set_entry(2, 0x54, first.as_mut_ptr(), 11)
        set_attr(2, 4)
        set_entry(3, 0x54, first.as_mut_ptr(), 11)
        set_entry(4, 0x54, next.as_mut_ptr(), 11)
        set_attr(4, 1)
        set_entry(5, 0x54, other_ext.as_mut_ptr(), 11)
        set_entry(6, 0x48, hidden_name.as_mut_ptr(), 11)
        set_attr(6, 2)
        set_entry(7, 0x53, system_name.as_mut_ptr(), 11)
        set_attr(7, 4)
        set_entry(8, 0x4F, other.as_mut_ptr(), 11)
        set_entry(9, 0, first.as_mut_ptr(), 11)
        set_entry(10, 0x41, after_end.as_mut_ptr(), 11)
        var exact: [u8; 9] = [84,69,83,84,46,65,83,77,0]
        check_open(exact.as_mut_ptr(), 3, 0)
        var wildcard: [u8; 10] = [84,69,83,84,42,46,65,83,77,0]
        check_open(wildcard.as_mut_ptr(), 3, 0)
        var all: [u8; 4] = [42,46,42,0]
        check_open(all.as_mut_ptr(), 3, 0)
        var hidden: [u8; 11] = [72,73,68,68,69,78,46,65,83,77,0]
        check_open(hidden.as_mut_ptr(), 0xFFFF, 0xFF)
        var system: [u8; 11] = [83,89,83,84,69,77,46,65,83,77,0]
        check_open(system.as_mut_ptr(), 0xFFFF, 0xFF)
        var readonly: [u8; 13] = [84,69,83,84,49,50,51,52,46,65,83,77,0]
        check_open(readonly.as_mut_ptr(), 4, 0)
        var missing: [u8; 8] = [77,73,83,83,73,78,71,0]
        check_open(missing.as_mut_ptr(), 0xFFFF, 0xFF)
        var blank: [u8; 1] = [0]
        check_open(blank.as_mut_ptr(), 0xFFFF, 0xFF)
        var wrong_ext: [u8; 9] = [84,69,83,84,46,84,88,84,0]
        check_open(wrong_ext.as_mut_ptr(), 0xFFFF, 0xFF)
        var wildcard_after_end: [u8; 11] = [65,70,84,69,82,42,46,65,83,77,0]
        check_open(wildcard_after_end.as_mut_ptr(), 0xFFFF, 0xFF)
        var selector: [u8; 9] = [84,69,83,84,46,66,68,69,0]
        check_selector_open(selector.as_mut_ptr(), 3)
        print("FCB open directory host test passed")
    }
}
EOF

# Extract the actual kernel parser and directory-open routines.
awk '/^fn parse29\(/ { copy=1 } copy { print } copy && /^}$/ { exit }' "$kernel_source" | sed 's/std.x86.far_copy_from_seg(/far_copy_from_seg(/g' >>"$work/harness.and"
extract_functions "$kernel_source" parse29_field is_parse_skip_delim is_parse_delim is_parse_ctrl upper_parse find_file find_file_matching fcb_open >>"$work/harness.and"
extract_functions "$asm_source" set_ext >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'PASS: parsed FCBs exercise production find_file and fcb_open against in-memory directory sectors\n'
