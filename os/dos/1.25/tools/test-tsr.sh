#!/bin/bash
# INT 27h stay-resident test. Boots build/dos125.img with the TSR
# fixtures injected, then:
#
#   1. types TSR, which writes the magic 'TSRK' at PSP:200h, prints
#      'R' and stays resident through INT 27h (DX=0x210);
#   2. pmemsave after the prompt returns: the magic must be present;
#   3. types CHECK, a second program that prints 'C' and terminates;
#   4. pmemsave again: the magic must be at the SAME linear address,
#      intact, and the shell must be back at a fresh prompt.
#
# The address comparison is the proof: if the shell reused the
# resident block for CHECK, CHECK would overwrite PSP:200h and the
# magic would vanish or move. The final DIR proves the prompt loop
# still works after both launches.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/tsr-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools/tests:/fixtures:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/tsr-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or memory dump from an earlier run stand in for
# this run's.
rm -f poll-*.bin tsr-after.bin check-after.bin screen.bin screen.txt monitor.log
source /fixtures/qemu-vga.sh
bash /fixtures/inject-tsr.sh /disk.img tsr.img
{
    vga_wait 'AndLang COMMAND' shell-banner
    # No AUTOEXEC.BAT on the base image: DATINIT asks for DATE then TIME.
    vga_wait 'Enter new date:' date-prompt 20 present
    vga_keys ret
    vga_wait 'Enter new time:' time-prompt 20 present
    vga_keys ret
    vga_wait 'A:' command-prompt 20 present
    # Launch TSR.COM: writes the resident magic, prints 'R', INT 27h.
    vga_line t s r
    # Wait for the prompt to return, then dump conventional memory.
    vga_wait_prompt tsr-return
    echo 'pmemsave 0 655360 tsr-after.bin'
    # Launch CHECK.COM: must load above the resident block.
    vga_line c h e c k
    vga_wait_prompt check-return
    echo 'pmemsave 0 655360 check-after.bin'
    vga_line d i r
    vga_wait 'File(s)' dir-output
    vga_wait_prompt dir-return
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 45 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=tsr.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
awk '/^A:tsr$/ {n=1} n==1 && /^R$/ {n=2} n==2 && /^A:check$/ {n=3} n==3 && /^C$/ {n=4} n==4 && /^A:dir$/ {n=5} END {exit n != 5}' screen.txt || { echo 'TSR/CHECK/DIR echo sequence broken' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }

# The resident magic: byte offset of 'TSRK' (54 53 52 4B) in each
# conventional-memory dump. The two addresses must be identical and
# the magic present in both.
find_magic() {
    od -An -v -tu1 "$1" | awk '
        { for (i = 1; i <= NF; i++) { buf = buf " " $i } }
        END {
            n = split(buf, a, " ")
            for (i = 1; i <= n - 3; i++) {
                if (a[i] == 84 && a[i+1] == 83 && a[i+2] == 82 && a[i+3] == 75) {
                    print i - 1
                    exit
                }
            }
        }'
}
addr_tsr=$(find_magic tsr-after.bin)
addr_check=$(find_magic check-after.bin)
[[ -n $addr_tsr ]] || { echo 'Resident magic TSRK not found after TSR' >&2; exit 1; }
[[ -n $addr_check ]] || { echo 'Resident magic TSRK not found after CHECK' >&2; exit 1; }
[[ $addr_tsr == "$addr_check" ]] || { echo "Resident magic moved: $addr_tsr -> $addr_check (CHECK overwrote the resident block)" >&2; exit 1; }
printf 'Resident magic TSRK at linear %s after TSR and after CHECK\n' "$addr_tsr"
echo 'PASS: INT 27h retained TSR.COM (magic TSRK intact at the same linear address); CHECK.COM ran above the resident block; prompt and DIR still work'
EOF
