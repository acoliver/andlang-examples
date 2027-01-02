#!/bin/bash
# Report source structure, program sizes and memory use, with Microsoft's
# originals beside the port. Run sh build.sh first. The memory figures come
# from the same program run on both kernels in QEMU: it prints its own segment
# and the end of memory.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(cd ../../../.. && pwd)
ref_source=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
OW=${OW:-$root/dos-port}
[[ -f build/dos125.img ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
[[ $(shasum -a 256 "$ref_source/COMMAND.ASM" | awk '{print $1}') == 9f72c977dc3a3f8d34b0ea51d91617de72a3266a5cbe9661ba86c0fc68243617 ]]
bash tools/ref125/build.sh >/dev/null 2>&1
. build/command/command.layout
out=$PWD/build/size-report
rm -rf "$out"
mkdir -p "$out"
for p in ASM HEX2BIN TRANS; do
    perl tools/ref125/trans2nasm.pl "$ref_source/$p.ASM" >"$out/$p.nasm"
done
# OUT and PAUSE are reserved words to OpenWatcom's assembler.
perl -pe 's/[\r\x1a]//g; s/\b(CALL|JMP)(\s+)OUT\b/$1$2ref_OUT/; s/^OUT:/ref_OUT:/;
    s/TRANGROUP:PAUSE\b/TRANGROUP:ref_PAUSE/; s/^PAUSE:/ref_PAUSE:/' "$ref_source/COMMAND.ASM" >"$out/COMMAND.ASM"
docker run --rm --platform linux/amd64 -v "$out:/b" -v "$OW:/ow:ro" -w /b ubuntu:22.04 bash -ec '
    export WATCOM=/ow PATH=/ow/binl:$PATH
    wasm -0 -zcm=masm -zq -fo=command.obj COMMAND.ASM
    wlink format dos name command.exe file command.obj option map=command.map,quiet' >"$out/command.log" 2>&1 ||
    { cat "$out/command.log" >&2; exit 1; }
cp build/dos125.img "$out/port.img"
docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$PWD/build/ref125:/ref:ro" \
    -v "$out:/r" -w /r qemutest:x86 bash -euo pipefail <<'GUEST'
t=/tools/tests
for p in ASM HEX2BIN TRANS; do nasm -f bin -w-all -o $p.ref $p.nasm; done
nasm -f bin -o boot.bin /tools/ref125/boot.asm
nasm -f bin -DBIOS_MEMORY -o bios.bin /tools/ref125/bios.asm
nasm -f bin -DPROBE -DCEILING -o PROBE.COM $t/bigprog.asm
printf 'PROBE\r\n' >AUTOEXEC.BAT
perl $t/fatorder.pl system ref.img boot.bin bios.bin /ref/MSDOS.SYS PROBE.COM
perl $t/fatdisk.pl add port.img PROBE.COM PROBE.COM
perl $t/fatdisk.pl add port.img AUTOEXEC.BAT AUTOEXEC.BAT
# wait_for FILE: until it holds the two segments, or 60 seconds pass.
wait_for() {
    local n
    for ((n = 0; n < 120; n++)); do
        [[ $1 != screen.txt ]] || { echo 'pmemsave 0xb8000 4000 poll.bin'; echo 'pmemsave 0xb8000 2 flush.bin'; }
        sleep .5
        [[ $1 != screen.txt || ! -s poll.bin ]] || od -An -v -tu1 poll.bin |
            awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' >screen.txt
        if grep -aEq '^[0-9A-F]{4} [0-9A-F]{4}' $1 2>/dev/null; then break; fi
    done
    echo quit
}
qemu='qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none -monitor stdio'
wait_for ref.log | $qemu -drive file=ref.img,if=floppy,format=raw -debugcon file:ref.log >/dev/null
wait_for screen.txt | $qemu -drive file=port.img,if=floppy,index=0,format=raw >/dev/null
for k in ref:ref.log port:screen.txt; do
    grep -aEo '^[0-9A-F]{4} [0-9A-F]{4}' ${k#*:} >${k%:*}.mem ||
        { echo "FAIL: no memory probe output from ${k%:*}" >&2; exit 1; }
done
GUEST

echo 'Source structure (comments excluded; kernel without its hosted probes)'
perl - kernel=build/bare.and command=command/src/main.and resident=command/src/resident.and \
    asm=asm/src/main.and edlin=edlin/src/main.and trans=trans/src/main.and hex2bin=hex2bin/src/main.and <<'PERL'
my @want = (
    ['lines', qr/^.*\S.*$/m], ['fn', qr/\bfn \w+/], ['@unchecked', qr/\@unchecked\b/],
    ['unsafe', qr/\bunsafe\b/], ['ptr r/w', qr/\bstd\.ptr\.(?:read|write)\b/],
    ['static mut', qr/\bstatic mut\b/], ['struct', qr/^\s*(?:pub )?(?:copy )?struct \w/m],
    ['enum', qr/^\s*(?:pub )?(?:copy )?enum \w/m], ['impl', qr/^\s*impl\b/m], ['match', qr/\bmatch\b/],
    ['[u8] lines', qr/^.*\[u8\].*$/m]);
printf '%-9s' . '%11s' x @want . "\n", 'program', map { $_->[0] } @want;
for (@ARGV) {
    my ($name, $file) = split /=/;
    open my $in, '<', $file or die "$file: $!\n";
    my $s = do { local $/; <$in> };
    $s =~ s{//.*}{}g;
    printf '%-9s' . '%11d' x @want . "\n", $name, map { my $n = () = $s =~ /$_->[1]/g; $n } @want;
}
PERL

# seg MAP NAME: linear start and size of a segment, in decimal.
seg() { awk -v n="$2" '$1 == n {print $(NF-1), $NF}' "$1" | { read -r a s; echo $((16#${a%:*} * 16 + 16#${a#*:})) $((16#$s)); }; }
bytes() { wc -c <"$1" | tr -d ' '; }
map=$out/command.map
read -r _ rescode < <(seg "$map" CODERES)
read -r _ resdata < <(seg "$map" DATARES)
read -r at size < <(seg "$map" TRANDATA)
ref_command=$((at + size - 256))
ref_res=$(((rescode + resdata + 15) / 16 * 16))
printf '\nFile sizes in bytes\n%-12s%10s%10s\n' program original port
row() { printf '%-12s%10s%10s\n' "$@"; }
row kernel "$(bytes build/ref125/MSDOS.SYS)" "$(bytes build/dos125.com)"
row COMMAND "$ref_command" "$(bytes build/command/COMMAND.COM)"
for p in ASM HEX2BIN TRANS; do
    d=$(tr A-Z a-z <<<"$p")
    row $p "$(bytes "$out/$p.ref")" "$(bytes "build/$d/$p.COM")"
done
row EDLIN 'no source' "$(bytes build/edlin/EDLIN.COM)"
printf '\nKernel segments in the port\n'
for s in _TEXT _DATA _BSS; do read -r _ size < <(seg build/dos125_bm.map $s); printf '%-12s%20d\n' $s "$size"; done

memory_report() {
    read -r ref_prog ref_end <"$out/${1}ref.mem"
    read -r port_prog port_end <"$out/${1}port.mem"
    printf '\nProbe PSP and memory limit (segments): original %s %s, port %s %s\n' "$ref_prog" "$ref_end" "$port_prog" "$port_end"
    [[ $ref_end == "$port_end" ]] || { echo "BIOS memory limits differ" >&2; exit 1; }
    end=$port_end
    ref_prog=$((16#$ref_prog * 16)) port_prog=$((16#$port_prog * 16)) end=$((16#$end * 16))
    # tools/ref125/boot.asm and boot/boot.asm load the kernels here.
    ref_load=$((0x1000)) port_load=$((0x600))
    port_kernel=$((port_prog - RES_SIZE - port_load))
    ref_free=$((end - ref_prog - ref_res)) port_free=$((end - port_prog))
    printf '\nMemory in bytes, for a machine whose memory ends at %d\n%-28s%10s%10s\n' $end '' original port
    row() { printf '%-28s%10s%10s\n' "$@"; }
    row 'below the kernel' $ref_load $port_load
    row 'kernel, buffers and FATs' $((ref_prog - ref_load)) $port_kernel
    row 'resident COMMAND' $ref_res "$RES_SIZE"
    row 'left for a program' $ref_free $port_free
    row 'after PSP' $((ref_free - 256)) $((port_free - 256))
    # EXELOAD needs the transient loader and counts whole 512-byte pages.
    row 'EXE load module limit' 'untested' $(((port_free - 256 - TRANS_SIZE) / 512 * 512))
    echo "The port leaves $((ref_free - port_free)) bytes less for a program."
    echo 'Original COMMAND residency is calculated from CODERES and DATARES; the test BIOS loads the probe directly.'
    echo 'The reference BIOS sizes FAT buffers for small test disks. Program space includes the 256-byte PSP.'
}

echo 'QEMU (SeaBIOS)'
memory_report ''
if [[ -n ${VIRTUALXT_ROOT:-} ]]; then
    bash tools/virtualxt.sh "$out"
    echo 'VirtualXT (8088, 640 KiB)'
    memory_report xt-
fi
