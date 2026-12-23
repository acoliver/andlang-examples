#!/bin/bash
# The only keyboard input after STARTUP is a check that EOF restored the prompt.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/batch-test
docker run --rm -i --platform linux/amd64 -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/batch-test:/results" -w /tmp qemutest:x86 bash -eu <<'EOF'
{
    sleep 4
    # No AUTOEXEC.BAT is present on the base image, so COMMAND runs
    # the reference DATINIT DATE and TIME prompts before accepting commands.
    echo 'sendkey ret'; sleep .2
    echo 'sendkey ret'; sleep .2
    for key in s t a r t u p spc h e l l o spc c o n f i g dot s y s ret; do
        echo "sendkey $key"; sleep .2
    done
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 eof-$attempt.bin"
        sleep .3
        if [[ -s eof-$attempt.bin ]] && od -An -v -tu1 eof-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' | tail -1 | grep -Fxq 'A>'; then
            break
        fi
    done
    for key in d i r spc c o n f i g ret; do echo "sendkey $key"; sleep .2; done
    sleep 3
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 30 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >/results/monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >screen.txt
cp screen.txt /results/
cat screen.txt
# Ignore the date/time banner preceding the command stream; values depend on the RTC.
sed -n '/^A>startup /,$p' screen.txt >shell.txt
cat >expected <<'OUT'
A>startup hello config.sys
A>REM startup %
A>HELLO
!A>DIR hello
HELLO.COM 8
1 File(s)
A>TYPE config.sys
DEVICE=
SHELL=A:\COMMAND.COM
FILES=20
BUFFERS=20
A>dir config
CONFIG.SYS 53
1 File(s)
A>
OUT
diff -u expected shell.txt
echo 'PASS: no-AUTOEXEC DATE/TIME startup; batch arguments, literal percent, REM, child return, DIR, TYPE and interactive input after EOF'

# Reuse STARTUP's cluster on a disposable copy. The only key releases PAUSE.
cp /disk.img auto.img
entry=$((19*512 + 3*32))
[[ $(dd if=auto.img bs=1 skip=$entry count=11 status=none) == 'STARTUP BAT' ]]
read -r cluster < <(od -An -tu2 -j$((entry+26)) -N2 auto.img)
printf AUTOEXEC | dd of=auto.img bs=1 seek=$entry conv=notrunc status=none
printf 'HELLO\r\nPAUSE\r\nDIR HELLO\r\n\x1aBAD\r\n' | dd of=auto.img bs=1 seek=$(((33+(cluster-2)*2)*512)) conv=notrunc status=none
{
    sleep 5
    echo 'pmemsave 0xb8000 4000 paused.bin'
    echo 'sendkey x'
    sleep 2
    echo 'pmemsave 0xb8000 4000 auto.bin'
    echo quit
} | timeout 20 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=auto.img,if=floppy,format=raw,snapshot=on -monitor stdio >/results/auto-monitor.log
od -An -v -tu1 auto.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >auto.txt
cp auto.txt /results/
od -An -v -tu1 paused.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//; /^$/d' >paused.txt
[[ $(tail -1 paused.txt) == 'Strike a key when ready . . .' ]]
diff -u - auto.txt <<'OUT'
DOS 1.25 kernel (bare-metal)
AndLang COMMAND
A>HELLO
!A>PAUSE
Strike a key when ready . . . x
A>DIR HELLO
HELLO.COM 8
1 File(s)
A>
OUT
echo 'PASS: AUTOEXEC.BAT ran once, resumed after HELLO and stopped at Ctrl-Z'
EOF
