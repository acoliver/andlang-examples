#!/bin/bash
# Run the assembler built from ASM.ASM and the AndLang ASM on the same kernel
# and compare what they print for 8087 memory operands with a wrong or missing
# size.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(cd ../../../.. && pwd)
ref_source=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
[[ $(shasum -a 256 "$ref_source/ASM.ASM" | awk '{print $1}') == 095d6b830a8ee016c2636296971e461857b114297536b69a16eae606fef04e47 ]]
[[ -n ${SKIP_BUILD:-} ]] || sh build.sh
bash asm/build.sh
out=$PWD/build/compare-asm
rm -rf "$out"
mkdir -p "$out"
perl tools/ref125/trans2nasm.pl "$ref_source/ASM.ASM" >"$out/reference.nasm"
docker run --rm --platform linux/amd64 -v "$out:/w" -w /w qemutest:x86 \
    nasm -f bin -w-all -o reference.com reference.nasm
cp build/asm/ASM.COM "$out/port.com"
cp build/dos125.img "$out/boot.img"

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" \
    -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
disk() { perl /tools/tests/fatdisk.pl "$@"; }
# ASM.ASM needs the Ctrl-Z that ends a DOS text file.
input() { { sed 's/$/\r/'; printf '\032'; } >"$1.ASM"; disk add boot.img "$1.ASM" "$1.ASM"; }
input LOADW <<<$'\tFLD\tW,[BX]'
input STOREW <<<$'\tFSTP\tW,[BX]'
input DIRECT <<<$'\tFLD\tW,[1234H]\n\tFSTP\tW,[SI+4]\n\tFNLD\tW,[BX]\n\tFNSTP\tW,[BX]'
input STORE <<<$'\tFST\tW,[BX]\n\tFST\tT,[BX]\n\tFST\tB,[BX]'
input NOSIZE <<<$'\tFLD\t[BX]\n\tFST\t[BX]\n\tFSTP\t[BX]\n\tFLD\tB,[BX]'
input OTHER <<<$'\tFLD\tAX\n\tFLD\n\tFLD\tW'
input GOOD <<<$'\tFLD\tS,[BX]\n\tFLD\tL,[BX]\n\tFLD\tT,[BX]\n\tFSTP\tT,[BX]\n\tFILD\tW,[BX]\n\tFISTP\tW,[BX]'
input MORE <<<$'\tFADD\tW,[BX]\n\tFADDP\tS,[BX]\n\tFIADD\tL,[BX]\n\tFIST\tL,[BX]'
input REST <<<$'\tFILD\t[BX]\n\tFCOM\tT,[BX]\n\tFFREE\t[BX]\n\tFLD\tX,[BX]'
input CONTROL <<<$'\tFLDCW\tW,[BX]\n\tFSTSW\t[BX]'
names='loadw storew direct store nosize other more rest control good'
# The listing, banner and totals are laid out differently, so compare the
# messages in order. The port says "operands" for error 20.
messages() { sed -n 's/^\*\*\*\*\* ERROR:  //p' "$1" | sed 's/^Invalid operands$/Invalid operand/'; }
assemble() {
    local name
    for name in $names; do
        type_keys "asm $name.azy"; enter
        wait_prompt_after "asm $name.azy"
        cp screen.txt "$tag-$name.screen"
        output_of "asm $name.azy" >"$tag-$name.out"
    done
}
for tag in reference port; do
    cp boot.img "$tag.img"
    disk add "$tag.img" ASM.COM "$tag.com"
    session "$tag.img" assemble
done
bad=0
for name in $names; do
    echo "== $name"
    messages "reference-$name.out" | tee reference.messages
    messages "port-$name.out" >port.messages
    grep -q '^Error Count' "reference-$name.out" && grep -Eq '^(Error Count|Assembly complete)' "port-$name.out" ||
        die "$name did not finish"
    diff -u reference.messages port.messages || bad=$((bad + 1))
done
[[ $bad -eq 0 ]] || die "$bad sources differ"
EOF
echo 'PASS: 8087 operand size diagnostics match ASM.ASM'
