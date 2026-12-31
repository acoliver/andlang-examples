#!/bin/bash
# Shell INT 24h test: the standalone COMMAND's own critical-error
# handler (crit24_handler), not a child-installed one.
#
# The read-only floppy makes COPY fail when creating the directory entry.
# Retry must reproduce that error; Abort must return to a working prompt.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

source_md5_before=$(md5 -q build/dos125.img)

mkdir -p build/shell-critical-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/shell-critical-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# No injection: the base image already carries HELLO.COM and
# COMMAND.COM. The readonly mount makes every write fail live.
rm -f poll-*.bin screen.bin screen.txt monitor.log

{
    wait_screen() {
        local phase=$1 pattern=$2 f
        for n in {1..60}; do
            f="poll-$phase-$n.bin"
            echo "pmemsave 0xb8000 4000 $f"
            echo 'pmemsave 0xb8000 2 flush.bin'
            sleep .3
            if [[ -s $f ]] && od -An -v -tu1 "$f" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -Eq "$pattern"; then return; fi
        done
        echo "Missing $phase: $pattern" >&2
        echo quit
        exit 1
    }
    wait_screen date 'Enter new date:'
    echo 'sendkey ret'
    wait_screen time 'Enter new time:'
    echo 'sendkey ret'
    wait_screen ready '^A>$'
    # copy hello.com test.com: the create/write fails live.
    for key in c o p y spc h e l l o dot c o m spc t e s t dot c o m ret; do echo "sendkey $key"; sleep .25; done
    wait_screen prompt 'Abort, Retry, Ignore\?'
    echo 'sendkey r'
    wait_screen retry 'Ignore\? r$'
    # 'A' = ABORT (AL=2). The shell must survive the decision.
    echo 'sendkey a'
    wait_screen survived 'Ignore\? a$'
    for key in d i r ret; do echo "sendkey $key"; sleep .3; done
    wait_screen listing '^HELLO    COM        8$'
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 50 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disk.img,if=floppy,format=raw,readonly=on -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' screen.txt || { echo 'Missing shell banner' >&2; exit 1; }
grep -iqFx 'A>copy hello.com test.com' screen.txt || { echo 'COPY did not run' >&2; exit 1; }
grep -Fxq 'Abort, Retry, Ignore? r' screen.txt
[[ $(grep -Fxc 'Write protect error writing drive A' screen.txt) == 2 ]] || { echo 'Retry did not repeat the directory write' >&2; exit 1; }
grep -Fxq 'Abort, Retry, Ignore? a' screen.txt
grep -Eq '^HELLO    COM        8$' screen.txt || { echo 'DIR after the critical error did not list HELLO.COM' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }

echo "PASS: readonly copy hello.com test.com reached the shell's INT 24h handler; 'A' (ABORT, AL=2) returned to a working prompt and DIR listed HELLO.COM"
EOF

[[ $(md5 -q build/dos125.img) == "$source_md5_before" ]] || { echo 'error: build/dos125.img was modified' >&2; exit 1; }
echo 'PASS: production build/dos125.img left unchanged'
