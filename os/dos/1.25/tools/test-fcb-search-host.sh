#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi
work="${FCB_SEARCH_HOST_WORK:-${TMPDIR:?}/dos125/fcb-search-host-20261228}"
mkdir -p "$work"
export ANDLANG_CACHE_DIR="$work/cache"
kernel_source="${KERNEL_SOURCE:-$script_dir/../src/main.and}"

awk -v wanted=" fcb_search fcb_find_first fcb_find_next " '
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
' "$kernel_source" >"$work/extracted.and"

cat >"$work/harness.and" <<'EOF'
struct Dpb { devnum: u8, drvnum: u8, secsize: u16, clumask: u8, clushft: u8, firfat: u16, fatcnt: u8, maxent: u16, firrec: u16, maxclus: u16, fatsiz: u8, firdir: u16, fat: u16, spt: u8, heads: u8, sectors: u16 }
static mut DPB: Dpb = Dpb { devnum: 0, drvnum: 0, secsize: 512, clumask: 0, clushft: 0, firfat: 0, fatcnt: 2, maxent: 32, firrec: 20, maxclus: 20, fatsiz: 1, firdir: 4, fat: 0, spt: 0, heads: 0, sectors: 0 }
static mut DIRSECT: [u8; 512] = [0; 512]
static mut MEDIA: [u8; 1024] = [0; 1024]
static mut READS: u16 = 0
@unchecked
fn get_dpb(drv: u8) -> *mut Dpb { if drv == 0 { unsafe { std.ptr.addr_of_mut(mut DPB) } } else { unsafe { 0 as *mut Dpb } } }
@unchecked
fn off(_p: *mut u8) -> u16 { 0x1234 }
@unchecked
fn device_id(_name: *mut u8) -> u8 { 0 }
@unchecked
fn read_dir_sector(_drv: u8, sec: u16) -> u8 {
    unsafe {
        if sec < 4 || sec > 5 { return 1 }
        READS = READS + 1
        var i: u16 = 0
        const base = (sec - 4) * 512
        while i < 512 {
            std.ptr.write(DIRSECT.as_mut_ptr().offset(i as! isize), std.ptr.read(MEDIA.as_mut_ptr().offset((base + i) as! isize)))
            i = i + 1
        }
    }
    0
}
fn check(ok: bool, code: u8) { if !ok { print("FAIL {code}"); std.process.exit(code as! i32) } }
fn entry(slot: u16, name: *mut u8, attr: u8, size: u32, date: u16, cluster: u16) {
    unsafe {
        const base = slot * 32
        var i: u16 = 0
        while i < 11 { std.ptr.write(MEDIA.as_mut_ptr().offset((base + i) as! isize), std.ptr.read(name.offset(i as! isize))); i = i + 1 }
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 11) as! isize), attr)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 22) as! isize), date as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 23) as! isize), (date >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 26) as! isize), cluster as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 27) as! isize), (cluster >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 28) as! isize), size as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 29) as! isize), (size >> 8) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 30) as! isize), (size >> 16) as! u8)
        std.ptr.write(MEDIA.as_mut_ptr().offset((base + 31) as! isize), (size >> 24) as! u8)
    }
}
fn main() {
    unsafe {
        var exact: [u8; 37] = [0; 37]
        var wildcard: [u8; 37] = [0; 37]
        var dta: [u8; 33] = [0xCC; 33]
        var deleted: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var hidden: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var system: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var readonly: [u8; 11] = [84,65,82,71,69,84,32,32,68,65,84]
        var alpha: [u8; 11] = [65,76,80,72,65,32,32,32,68,65,84]
        var omega: [u8; 11] = [79,77,69,71,65,32,32,32,68,65,84]
        var filler: [u8; 11] = [70,73,76,76,69,82,32,32,68,65,84]
        entry(0, deleted.as_mut_ptr(), 0, 0xDEADBEEF, 0x1111, 3)
        std.ptr.write(MEDIA.as_mut_ptr(), 0xE5)
        std.ptr.write(MEDIA.as_mut_ptr().offset(32), 0xE5)
        entry(2, hidden.as_mut_ptr(), 2, 0x01020304, 0x2222, 4)
        entry(3, system.as_mut_ptr(), 4, 0x05060708, 0x3333, 5)
        entry(4, readonly.as_mut_ptr(), 1, 0x12345678, 0x4321, 7)
        var i: u16 = 5
        while i < 14 { entry(i, filler.as_mut_ptr(), 2, 0, 0, 0); i = i + 1 }
        entry(14, alpha.as_mut_ptr(), 0, 0x11223344, 0x2345, 12)
        std.ptr.write(MEDIA.as_mut_ptr().offset(15 * 32), 0xE5)
        entry(16, hidden.as_mut_ptr(), 2, 0, 0, 0)
        entry(17, system.as_mut_ptr(), 4, 0, 0, 0)
        entry(18, omega.as_mut_ptr(), 1, 0x55667788, 0x3456, 13)
        std.ptr.write(MEDIA.as_mut_ptr().offset(19 * 32), 0)
        i = 0
        while i < 11 { std.ptr.write(exact.as_mut_ptr().offset((i + 1) as! isize), readonly[i as usize]); i = i + 1 }
        check(fcb_find_first(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 1)
        check(exact[16] == 4 && exact[17] == 0, 2)
        check(exact[18] == 0x34 && exact[19] == 0x12, 16)
        check(dta[0] == 1 && dta[1] == 84 && dta[11] == 84 && dta[12] == 1, 3)
        check(dta[23] == 0x21 && dta[24] == 0x43 && dta[27] == 7, 4)
        check(dta[29] == 0x78 && dta[30] == 0x56 && dta[31] == 0x34 && dta[32] == 0x12, 5)
        i = 0
        while i < 32 { check(dta[(i + 1) as usize] == DIRSECT[(4 * 32 + i) as usize], (17 + i) as! u8); i = i + 1 }
        check(fcb_find_next(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 6)
        check(exact[16] == 0xFF && exact[17] == 0xFF, 7)

        i = 0
        while i < 11 {
            const value = if i < 5 { 0x3F } else if i < 8 { 0x20 } else { [68,65,84][(i - 8) as usize] }
            std.ptr.write(wildcard.as_mut_ptr().offset((i + 1) as! isize), value)
            i = i + 1
        }
        check(fcb_find_first(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 8)
        check(wildcard[16] == 14 && dta[1] == 65 && dta[23] == 0x45 && dta[24] == 0x23 && dta[27] == 12, 9)
        check(fcb_find_next(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0, 10)
        check(wildcard[16] == 18 && dta[1] == 79 && dta[23] == 0x56 && dta[24] == 0x34 && dta[27] == 13, 11)
        check(fcb_find_next(0, wildcard.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 12)
        check(wildcard[16] == 0xFF && wildcard[17] == 0xFF, 13)

        i = 0
        while i < 11 { std.ptr.write(exact.as_mut_ptr().offset((i + 1) as! isize), 78); i = i + 1 }
        check(fcb_find_first(0, exact.as_mut_ptr(), dta.as_mut_ptr(), 0) == 0xFF, 14)
        check(exact[16] == 0xFF && exact[17] == 0xFF, 15)
        print("PASS: FCB search exact and wildcard matches, deleted/hidden/system skips, read-only match, cross-sector continuation, saved cursor, DTA bytes and exhaustion status")
    }
}
EOF
cat "$work/extracted.and" >>"$work/harness.and"
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
