#!/bin/bash
# Run from os/dos/1.25 against the flattened AndLang kernel image.
set -eu
mkdir -p build/boot-test
rm -f build/boot-test/{poll,screen}.bin
docker run --rm -i --platform linux/amd64 -e TEST_HELLO="${TEST_HELLO:-0}" -v "$PWD/build/dos125_qemu.img:/disk.img:ro" \
    -v "$PWD/build/boot-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
trace=()
if [[ $TEST_HELLO == 1 ]]; then trace=(-d in_asm -D trace.log); fi
{
    sleep 3
    if [[ $TEST_HELLO == 1 ]]; then
        for key in d i r ret h e l l o ret h e l l o ret; do
            echo "sendkey $key"; sleep .2
        done
    fi
    sleep 1
    echo stop
    echo 'info registers'
    echo 'pmemsave 0 1024 vectors.bin'
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 15 qemu-system-i386 "${trace[@]}" -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
head -10 screen.txt
grep -E '^(CS |DS |SS |EIP=)' monitor.log
for nr in 00 20 21 22 23 24; do
    read -r off seg < <(od -An -tx2 -j $((16#$nr * 4)) -N4 vectors.bin)
    echo "INT $nr $seg:$off"
    [[ $seg == 0060 && $off != 0000 ]]
    if [[ $nr == 00 ]]; then abort=$off; fi
    if [[ $nr == 20 ]]; then [[ $off != "$abort" ]]; fi
done
grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
if [[ $TEST_HELLO == 1 ]]; then
    # Distinguish HELLO's INT 20h from an unexpected INT 00h hitting the same vector.
    awk '/mov +\$0x2,%ah/ {a=$1; getline; if ($0 !~ /mov +\$0x21,%dl/) next;
         getline; if ($0 ~ /int +\$0x21$/) {print "HELLO entered at",a; started=1}}
         started && /int +\$0x0$/ {print "Unexpected INT 00h at",$1; exit 1}
         started && /int +\$0x20$/ {ended=1; exit}
         END {if (!ended) {print "HELLO did not reach INT 20h"; exit 1}}' trace.log
    grep -Fxq 'A> dir' screen.txt
    grep -Eq '^DOS125\.COM [1-9][0-9]*$' screen.txt
    grep -Fxq 'HELLO.COM 8' screen.txt
    awk '/^!?A> hello$/ {runs++} /^!A>/ {returns++}
         END {exit !(runs == 2 && returns == 2 && $0 == "!A>")}' < <(sed '/^$/d' screen.txt)
    echo 'DIR listed the disk and HELLO returned twice'
fi
EOF
