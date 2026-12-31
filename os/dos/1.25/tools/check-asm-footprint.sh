#!/bin/sh
set -eu

if [ "${1:-}" = "--linked" ]; then
    [ "$#" -eq 3 ] || { echo "usage: $0 --linked COM-file linker-map" >&2; exit 2; }
    artifact=$2
    map=$3
    [ -f "$artifact" ] || { echo "missing linked COM file: $artifact" >&2; exit 2; }
    [ -s "$map" ] || { echo "missing or empty linker map: $map" >&2; exit 2; }
    size=$(wc -c < "$artifact" | tr -d ' ')
    printf 'Linked COM file: %s bytes (cap: 28672 bytes)\n' "$size"
    # A size regression still needs a layout report. Never accept the
    # artifact on the strength of a passing memory check alone.
    over_budget=0
    if [ "$size" -gt 28672 ]; then
        printf 'FAIL: linked COM file exceeds the 28672-byte cap by %s bytes\n' "$((size - 28672))" >&2
        over_budget=1
    fi
    mtime() {
        case $(uname -s) in
            Darwin|*BSD) stat -f %m "$1" ;;
            *) stat -c %Y "$1" ;;
        esac
    }
    [ "$(mtime "$map")" -ge "$(mtime "$artifact")" ] || {
        echo "FAIL: linker map is older than the COM file; freshness is not established" >&2
        exit 1
    }
    awk -v expected_image="$(basename "$artifact")" -v file_bytes="$size" '
        function fail(message) { print "FAIL: " message > "/dev/stderr"; exit 1 }
        function hex(value, label,    i, digit, result, c) {
            if (value !~ /^[0-9A-Fa-f]+$/) fail("invalid " label " in linker map: " value)
            result = 0
            for (i = 1; i <= length(value); i++) {
                c = tolower(substr(value, i, 1))
                digit = index("0123456789abcdef", c) - 1
                result = result * 16 + digit
            }
            return result
        }
        /^Executable Image:/ {
            if ($3 != expected_image) fail("map names " $3 ", expected " expected_image)
            image++
        }
        /^DGROUP[[:space:]]/ {
            if (NF != 3 || $2 != "0000:0000") fail("malformed or nonzero DGROUP row")
            group_size = hex($3, "DGROUP size")
            groups++
        }
        /^[A-Za-z_][A-Za-z_0-9]*[[:space:]]+(CODE|DATA|BSS)[[:space:]]/ {
            name = $1; class = $2; group = $3; address = $4; size_text = $5
            if (NF != 5 || group != "DGROUP") fail("malformed segment row for " name)
            if (address !~ /^[0-9A-Fa-f]+:[0-9A-Fa-f]+$/) fail("invalid address for " name)
            split(address, part, ":")
            start = hex(part[1], name " segment") * 16 + hex(part[2], name " offset")
            seg_size = hex(size_text, name " size")
            if (seen[name]++) fail("duplicate segment " name)
            if (name == "_TEXT" && (class != "CODE" || start != 0)) fail("_TEXT must be CODE at PSP offset 0000")
            if ((name == "_DATA" || name == "CONST" || name == "CONST2") && class != "DATA") fail("unexpected class for " name)
            if (name == "_BSS" && class != "BSS") fail("_BSS must be BSS")
            if (name != "_TEXT" && name != "_DATA" && name != "CONST" && name != "CONST2" && name != "_BSS") fail("unexpected DGROUP segment " name)
            begin[name] = start; end[name] = start + seg_size; segments++
        }
        /^0000:0100[[:space:]]+start$/ { entry++ }
        /^Stack size:/ { stack_row++; stack_size = hex($3, "stack size") }
        END {
            if (image != 1 || groups != 1 || entry != 1 || stack_row != 1) fail("missing or duplicate image, DGROUP, entry, or stack metadata")
            split("_TEXT _DATA CONST CONST2 _BSS", names, " ")
            if (segments != 5) fail("expected exactly five DGROUP segments")
            for (i = 1; i <= 5; i++) if (!(names[i] in seen)) fail("missing segment " names[i])
            for (i = 1; i <= 5; i++) for (j = i + 1; j <= 5; j++) {
                a = names[i]; b = names[j]
                if (begin[a] < end[a] && begin[b] < end[b] && begin[a] < end[b] && begin[b] < end[a]) fail("overlapping segments " a " and " b)
            }
            if (end["_BSS"] != group_size) fail("DGROUP size does not end at _BSS end")
            loaded_end = 256 + file_bytes
            if (loaded_end > 65536 || group_size > 65536) fail("COM image or DGROUP crosses the 64 KiB segment boundary")
            initialized_end = end["_TEXT"]
            for (i = 2; i <= 4; i++) if (end[names[i]] > initialized_end) initialized_end = end[names[i]]
            if (initialized_end > loaded_end || loaded_end != begin["_BSS"]) fail("COM file end does not bound initialized image and match BSS origin")
            if (end["_BSS"] > 65536) fail("BSS extends beyond the 64 KiB segment boundary")
            if (end["_BSS"] >= 65534) fail("BSS reaches or crosses startup stack start at PSP:FFFE")
            if (stack_size != 4096) fail("unexpected WLINK stack allocation; expected 1000h")
            printf "PASS: PSP offset 0100h, image load end %04Xh, BSS %04Xh-%04Xh, stack start FFFEh\n", loaded_end, begin["_BSS"], end["_BSS"]
            printf "Static BSS-to-stack headroom: %u bytes\n", 65534 - end["_BSS"]
            print "Dynamic stack use is unverified; no runtime high-water measurement was made."
        }
    ' "$map"
    if [ "$over_budget" -ne 0 ]; then exit 1; fi
    echo "PASS: linked COM file is within the on-disk cap; map: $map"
    exit 0
fi
[ "$#" -eq 0 ] || { echo "usage: $0 [--linked COM-file linker-map]" >&2; exit 2; }

project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
root=$(CDPATH= cd -- "$project/../../../.." && pwd)
: "${TMPDIR:?Set TMPDIR to an explicit external scratch directory}"
case "$TMPDIR" in
    "$project"/*) echo "TMPDIR must be outside the project" >&2; exit 2 ;;
esac

export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$TMPDIR/dos125/cache}
dos_project=$project
. "$dos_project/tools/compiler.sh"

scratch="$TMPDIR/dos125/asm-footprint-20261227"
mkdir -p "$scratch"
emit_dos_c "$project/asm/src/main.and" "$scratch/asm.c"

storage=$(awk '
    /^static mut [A-Za-z_][A-Za-z0-9_]*: \[[A-Za-z0-9_]+; [0-9]+\]/ {
        line = $0
        type = line
        sub(/^.*: \[/, "", type)
        sub(/;.*/, "", type)
        sub(/^.*; /, "", line)
        sub(/\].*$/, "", line)
        bytes = line + 0
        if (type == "u8") bytes *= 1
        else if (type == "u16") bytes *= 2
        else if (type == "u32") bytes *= 4
        else if (type == "u64") bytes *= 8
        else unknown++
        total += bytes
        count++
        next
    }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u8([ =]|$)/ { total++; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u16([ =]|$)/ { total += 2; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u32([ =]|$)/ { total += 4; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*: u64([ =]|$)/ { total += 8; scalars++; next }
    /^static mut [A-Za-z_][A-Za-z0-9_]*:/ { unknown++ }
    END { printf "%d %d %d %d\n", total, count, scalars, unknown }
' "$project/asm/src/main.and")
set -- $storage
static_bytes=$1
array_count=$2
scalar_count=$3
unknown_count=$4
printf 'Declared static storage estimate: %s bytes (%s recognized arrays, %s recognized scalars)\n' "$static_bytes" "$array_count" "$scalar_count"
printf 'Unrecognized mutable static declarations: %s\n' "$unknown_count"
printf 'Fresh generated C: %s bytes\n' "$(wc -c < "$scratch/asm.c" | tr -d ' ')"
shasum -a 256 "$scratch/asm.c"
printf 'Fresh C: %s\n' "$scratch/asm.c"
echo "Source-only result: emission succeeded; 16-bit link, on-disk COM size, BSS placement, and runtime stack/segment fit are unverified."
