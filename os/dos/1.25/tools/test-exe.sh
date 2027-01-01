#!/bin/bash
# MZ EXE loader test: a real relocated MZ, an invalid MZ, a COM
# launch, and a BAT launch through the standalone AndLang shell.
#
# Boots build/dos125.img with TEST.EXE and BAD.EXE injected into
# a disposable copy, waits for the shell banner, then types
# `test`, `hello`, `bad.exe`, `dir`, and `startup hello`:
#   - `test` runs TEST.EXE, which checks DS==CS, the PSP stub,
#     the relocation of the 0x1234 word, SS==CS, and SP in
#     [0xFFC, 0x1000], prints E, X, R, and terminates with a far
#     return to the INT 20h at PSP:0, where CS is the PSP as
#     ABORT requires.
#   - `hello` runs HELLO.COM and prints '!', proving COM still
#     loads after an EXE.
#   - `bad.exe` prints "Error in EXE file" and returns to the
#     prompt without starting a child.
#   - `dir` lists TEST.EXE 1000 and BAD.EXE 64.
#   - `startup hello` starts STARTUP.BAT; its first line
#     (`REM %0 %`) echoes through the prompt, proving BAT still
#     starts, and `hello` then runs from the batch file.
#
# The screen holds 25 rows: banner + five launches + DIR (7 rows)
# + final prompt, so nothing scrolls off. The kernel banner and
# shell banner stay visible. The disposable copy is made inside
# the container; the shipped build/dos125.img is opened read-only.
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

mkdir -p build/exe-test
docker run --rm -i --platform linux/amd64 \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/dos125.img:/disk.img:ro" \
    -v "$PWD/build/exe-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
bash /tools/inject-exe.sh /disk.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f poll-*.bin startup-*.bin screen.bin screen.txt monitor.log
{
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 poll-$attempt.bin"
        sleep .3
        if [[ -s poll-$attempt.bin ]] && od -An -v -tu1 poll-$attempt.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | grep -q 'AndLang COMMAND'; then
            found=1
            break
        fi
    done
    [[ $found == 1 ]] || { echo 'shell banner never appeared' >&2; exit 1; }
    # Startup DATE/TIME prompts: the banner prints before the
    # prompts, so polling for the banner alone races the input.
    # Answer each prompt with an empty line, then wait for the
    # first A: prompt before typing commands.
    answer_startup() {
        local phase=$1 prompt=$2 attempt
        for attempt in {1..30}; do
            echo "pmemsave 0xb8000 4000 startup-$phase-$attempt.bin"
            sleep .3
            if [[ -s startup-$phase-$attempt.bin ]] && od -An -v -tu1 "startup-$phase-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q "$prompt"; then
                echo 'sendkey ret'
                return 0
            fi
        done
        echo "startup prompt missing: $prompt" >&2
        exit 1
    }
    answer_startup date 'Enter new date:'
    answer_startup time 'Enter new time:'
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 startup-prompt-$attempt.bin"
        sleep .3
        if [[ -s startup-prompt-$attempt.bin ]] && od -An -v -tu1 "startup-prompt-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q '^A:$'; then break; fi
    done

    for key in t e s t ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in h e l l o ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in b a d dot e x e ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    # The later commands scroll the TEST.EXE output off the screen.
    echo 'pmemsave 0xb8000 4000 launch.bin'
    sleep .3
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    for key in s t a r t u p spc h e l l o ret; do echo "sendkey $key"; sleep .2; done
    sleep 1
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 40 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
od -An -v -tu1 launch.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >launch.txt

# The startup DATE/TIME prompts add four rows, so the kernel and
# shell banners scroll off the 25-row screen. Assert both on the
# first banner poll instead; the final scrape still proves the
# commands ran.
startup_file=$(ls -t poll-*.bin | head -1)
od -An -v -tu1 "$startup_file" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >startup.txt
grep -Fq 'DOS 1.25 kernel (bare-metal)' startup.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -q '^AndLang COMMAND$' startup.txt || { echo 'Missing shell banner' >&2; exit 1; }

# TEST.EXE: entry state checks passed, E/X/R printed, then the
# next prompt on its own row. A failed check prints F
# instead of E.
grep -Fxq 'A:test' launch.txt || { echo 'TEST.EXE did not launch' >&2; exit 1; }
awk '/^EXR$/ {mark=1} mark && /^A:hello$/ {found=1} END {exit !found}' launch.txt || { echo 'TEST.EXE entry/relocation check failed or did not return' >&2; exit 1; }
grep -q '^F' launch.txt && { echo 'TEST.EXE printed fail marker' >&2; exit 1; }
grep -Fq 'Error in EXE file' screen.txt || { echo 'BAD.EXE did not print EXE error' >&2; exit 1; }
[[ $(grep -c '^HELLO    COM        8$' screen.txt) -eq 2 ]] || { echo 'HELLO.COM not listed twice' >&2; exit 1; }
grep -Fxq 'TEST     EXE     1000' screen.txt || { echo 'TEST.EXE size line missing' >&2; exit 1; }
grep -Fxq 'BAD      EXE       64' screen.txt || { echo 'BAD.EXE size line missing' >&2; exit 1; }
grep -q '^A:REM startup %$' screen.txt || { echo 'BAT did not run after EXE' >&2; exit 1; }
grep -Fxq '!' screen.txt || { echo 'BAT hello did not print' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: TEST.EXE loaded (relocation, SS:SP/CS:IP/PSP entry, INT 20h return); BAD.EXE rejected; HELLO.COM and STARTUP.BAT still run'
EOF
