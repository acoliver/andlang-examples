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
mkdir -p "$scratch"
work=$(mktemp -d "$scratch/trans-directives.XXXXXXXX")
export ANDLANG_CACHE_DIR="$work/cache"
echo "Guest TRANS host evidence: $work"
source=${TRANS_SOURCE:-"$script_dir/../trans/src/main.and"}
cat >"$work/harness.and" <<'EOF'
static mut INPUT: [u8; 8192] = [0; 8192]
EOF
for name in inb upper word_is is_directive; do
    awk -v name="$name" '
        $0 ~ "^fn " name "\\(" { copying = 1; depth = 0 }
        copying {
            print
            opens = gsub(/{/, "{")
            closes = gsub(/}/, "}")
            depth += opens - closes
            if (depth == 0) exit
        }
    ' "$source" >>"$work/harness.and"
done
cat >>"$work/harness.and" <<'EOF'

fn main() {
    unsafe {
        std.ptr.write(INPUT.as_mut_ptr().offset(0), 73)
        std.ptr.write(INPUT.as_mut_ptr().offset(1), 70)
        std.ptr.write(INPUT.as_mut_ptr().offset(2), 32)
        std.ptr.write(INPUT.as_mut_ptr().offset(3), 69)
        std.ptr.write(INPUT.as_mut_ptr().offset(4), 78)
        std.ptr.write(INPUT.as_mut_ptr().offset(5), 68)
        std.ptr.write(INPUT.as_mut_ptr().offset(6), 73)
        std.ptr.write(INPUT.as_mut_ptr().offset(7), 70)
        std.ptr.write(INPUT.as_mut_ptr().offset(8), 88)
        std.ptr.write(INPUT.as_mut_ptr().offset(9), 73)
        std.ptr.write(INPUT.as_mut_ptr().offset(10), 70)
        std.ptr.write(INPUT.as_mut_ptr().offset(11), 88)
        std.ptr.write(INPUT.as_mut_ptr().offset(12), 101)
        std.ptr.write(INPUT.as_mut_ptr().offset(13), 110)
        std.ptr.write(INPUT.as_mut_ptr().offset(14), 100)
        std.ptr.write(INPUT.as_mut_ptr().offset(15), 105)
        std.ptr.write(INPUT.as_mut_ptr().offset(16), 102)
        std.ptr.write(INPUT.as_mut_ptr().offset(17), 68)
        std.ptr.write(INPUT.as_mut_ptr().offset(18), 77)
        std.ptr.write(INPUT.as_mut_ptr().offset(19), 68)
        std.ptr.write(INPUT.as_mut_ptr().offset(20), 77)
        std.ptr.write(INPUT.as_mut_ptr().offset(21), 88)
    }
    if !is_directive(0, 2) { std.process.exit(1) }
    if !is_directive(3, 8) { std.process.exit(2) }
    if is_directive(3, 7) { std.process.exit(3) }
    if is_directive(3, 9) { std.process.exit(4) }
    if is_directive(9, 12) { std.process.exit(5) }
    if !is_directive(12, 17) { std.process.exit(6) }
    if !is_directive(17, 19) { std.process.exit(7) }
    if is_directive(19, 22) { std.process.exit(8) }
    std.process.exit(0)
}
EOF
"$ANDLANG" build "$work/harness.and" -o "$work/check"
"$work/check"
printf 'TRANS directive host test passed\n'
