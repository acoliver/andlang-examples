#!/bin/bash
# Focused QEMU regression tests for DIR argument handling in the
# standalone AndLang COMMAND.COM. Run from os/dos/1.25.
#
# Boots build/dos125.img (built by build.sh with the standalone
# AndLang COMMAND.COM installed), waits for the shell banner, types
# a scenario's commands, and scrapes the VGA text screen. The
# kernel auto-loads COMMAND.COM; no keys launch the shell.
#
# Each scenario gets its own fresh QEMU boot and its own scrape:
# the container deletes every poll/screen file first, and each
# run writes build/dir-test/<scenario>.txt, so no scrape from an
# earlier run can stand in for this run's VGA memory. Scenarios
# 2-4 keep the screen inside 25 rows, so nothing scrolls off and
# every listing is asserted in full. Scenario 1 deliberately
# overflows the screen: its assertions are the exact counts of
# the rows that survive the scroll, computed from the fixed
# output layout (see the scenario comment below).
#
# The scenarios:
#   filtered-then-bare: DIR *.COM, bare DIR, DIR HELLO, bare DIR,
#     DIR NOPE, bare DIR. The bare DIRs follow longer lines, so
#     they prove the argument start (LINE+5, the CR) does not
#     read stale bytes left in the line buffer by the previous
#     command. DIR NOPE matches nothing.
#   single-star: DIR * then bare DIR. A one-character filter
#     must parse as a name wildcard with a wildcard extension.
#   spaces-one-letter: DIR with four spaces before a one-letter
#     missing filter, DIR with three spaces before HELLO, DIR
#     with three spaces before a one-letter missing filter, and
#     a DIR with only trailing spaces. AH=29h's leading-blank
#     skip must absorb the repeated spaces, and the all-spaces
#     line must behave like a bare DIR.
#   dirx: DIRX and DIRX HELLO are not DIR: both must report
#     "Bad command or file name", and the following bare DIR
#     must still list everything.
#
# The shipped disk holds five files (mkboot.and): DOS125.COM,
# COMMAND.COM, CONFIG.SYS, STARTUP.BAT, HELLO.COM.
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

# Strip wc's leading padding (BSD wc prints it) before passing the
# sizes into the container; a padded number would not match the
# DIR listing's plain decimal.
command_size=$(wc -c < build/command/COMMAND.COM | tr -d ' ')
kernel_size=$(wc -c < build/dos125.com | tr -d ' ')
config_size=$(printf 'DEVICE=\r\nSHELL=A:\\COMMAND.COM\r\nFILES=20\r\nBUFFERS=20\r\n' | wc -c | tr -d ' ')
startup_size=$(printf '%b' 'REM %0 %%\r\nHELLO\r\nDIR %1\r\nTYPE %2\r\n' | wc -c | tr -d ' ')

mkdir -p build/dir-test

# One fresh boot per scenario: poll for the standalone shell
# banner, type the commands encoded in TYPED (commands separated
# by ';', keys separated by spaces), then scrape the screen into
# build/dir-test/<NAME>.txt. QEMU's key name for the space bar
# is 'spc' and for the dot is 'dot'; there is no 'star' key, so
# shift-8 produces '*'.
run_boot() {
    docker run --rm -i --platform linux/amd64 \
        -e COMMAND_SIZE="$command_size" -e KERNEL_SIZE="$kernel_size" \
        -e CONFIG_SIZE="$config_size" -e STARTUP_SIZE="$startup_size" \
        -e NAME="$1" -e TYPED="$2" \
        -v "$PWD/build/dos125.img:/disk.img:ro" \
        -v "$PWD/build/dir-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in for
# this run's VGA memory.
rm -f poll-*.bin startup-*.bin screen.bin screen.txt monitor.log *.txt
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
    # first A> prompt before typing commands.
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
        if [[ -s startup-prompt-$attempt.bin ]] && od -An -v -tu1 "startup-prompt-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' | grep -q '^A>$'; then break; fi
    done

    IFS=';' read -ra commands <<< "$TYPED"
    for cmd in "${commands[@]}"; do
        for key in $cmd; do echo "sendkey $key"; sleep .2; done
        sleep 1
    done
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
mv screen.txt "$NAME.txt"
cat "$NAME.txt"
EOF
}

# expect_count <file> <pattern> <expected> <message>: exact line
# count for a case-sensitive pattern. expect_count_i is the
# case-insensitive form for the AH=0A echoes, which print the
# typed line as-is (lowercase d/i/r). The file names themselves
# are printed uppercase by print_dta_name.
expect_count() {
    local n
    n=$(grep -c -- "$2" "$1" || true)
    [[ "$n" == "$3" ]] || { echo "$4: expected $3, got $n" >&2; exit 1; }
}
expect_count_i() {
    local n
    n=$(grep -ci -- "$2" "$1" || true)
    [[ "$n" == "$3" ]] || { echo "$4: expected $3, got $n" >&2; exit 1; }
}

# --- Scenario 1: filtered DIR, then bare DIRs after longer lines ---
# Rows: banner(1) + DIR *.COM(5) + DIR(7) + DIR HELLO(3) + DIR(7)
# + DIR NOPE(2) + DIR(7) + final prompt = 33 rows. The 25-row
# screen keeps rows 9..33: the banner, the DIR *.COM echo, its
# three entries and its 3 File(s) count, and the first bare DIR's
# echo and DOS125.COM line scroll off. The surviving rows show
# the first bare DIR's last four entries and count, the HELLO
# listing, both later bare DIRs in full, and the File not found.
# The two fully visible bare DIRs follow "dir hello" and
# "dir nope": if the argument start read stale bytes past the CR
# they would filter instead of listing all five files.
echo '=== filtered-then-bare ==='
run_boot filtered-then-bare \
    'd i r spc shift-8 dot c o m ret;d i r ret;d i r spc h e l l o ret;d i r ret;d i r spc n o p e ret;d i r ret'
screen=build/dir-test/filtered-then-bare.txt

# The scrolled-off first listing leaves no trace.
expect_count_i "$screen" '^A>DIR \*\.COM$' 0 'DIR *.COM echo should have scrolled off'
expect_count "$screen" '^3 File(s)$' 0 '3 File(s) count should have scrolled off'

# Visible echoes: two bare DIRs (the first bare echo scrolled
# off), one HELLO, one NOPE.
expect_count_i "$screen" '^A>DIR$' 2 'bare DIR echoes'
expect_count_i "$screen" '^A>DIR HELLO$' 1 'DIR HELLO echo'
expect_count_i "$screen" '^A>DIR NOPE$' 1 'DIR NOPE echo'

# File lines: DOS125.COM survives only in the last two bare
# listings; the other four files appear in all three surviving
# bare listings; HELLO.COM adds the single-file listing.
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 2 'DOS125.COM lines'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 3 'COMMAND.COM lines'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 3 'CONFIG.SYS lines'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 3 'STARTUP.BAT lines'
expect_count "$screen" '^HELLO\.COM 8$' 4 'HELLO.COM lines'

# Counts: three 5 File(s) (the two full bare DIRs plus the first
# bare DIR's surviving count), one 1 File(s), one File not found.
expect_count "$screen" '^5 File(s)$' 3 '5 File(s) counts'
expect_count "$screen" '^1 File(s)$' 1 '1 File(s) counts'
expect_count "$screen" '^File not found$' 1 'File not found'

# Order: 5 File(s), then 1 File(s), then 5 File(s), then File
# not found, then the final 5 File(s).
awk '/^5 File\(s\)$/ {n5[++c5]=NR} /^1 File\(s\)$/ {n1=NR} /^File not found$/ {fn=NR}
     END {exit !(c5 == 3 && n1 > n5[1] && n5[2] > n1 && fn > n5[2] && n5[3] > fn)}' "$screen" || { echo 'DIR counts out of order' >&2; exit 1; }

# The HELLO block contains exactly one HELLO.COM line.
awk 'BEGIN { IGNORECASE=1 } /^A>dir hello$/ {inblock=1; next} /^1 File\(s\)$/ && inblock {inblock=0}
     inblock && /^HELLO\.COM 8$/ {n++} END {exit !(n == 1)}' "$screen" || { echo 'DIR HELLO did not list exactly one HELLO.COM line' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: filtered-then-bare: bare DIRs after longer lines list all five files, DIR NOPE reports File not found, prompt returned'

# --- Scenario 2: single-character '*' filter, then bare DIR ---
# 15 rows total, no scroll: banner, DIR *(7), DIR(7), prompt.
# DIR * must list all five files, like a bare DIR.
echo '=== single-star ==='
run_boot single-star 'd i r spc shift-8 ret;d i r ret'
screen=build/dir-test/single-star.txt

expect_count "$screen" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A>DIR \*$' 1 'DIR * echo'
expect_count_i "$screen" '^A>DIR$' 1 'bare DIR echo'
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 2 'DOS125.COM lines'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 2 'COMMAND.COM lines'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 2 'CONFIG.SYS lines'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 2 'STARTUP.BAT lines'
expect_count "$screen" '^HELLO\.COM 8$' 2 'HELLO.COM lines'
expect_count "$screen" '^5 File(s)$' 2 '5 File(s) counts'
expect_count "$screen" '^File not found$' 0 'unexpected File not found'

# The DIR * block lists exactly the five files, each once.
awk 'BEGIN { IGNORECASE=1 } /^A>dir \*$/ {inblock=1; next} /^5 File\(s\)$/ && inblock {inblock=0}
     inblock && /^DOS125\.COM / {n++} inblock && /^COMMAND\.COM / {n++}
     inblock && /^CONFIG\.SYS / {n++} inblock && /^STARTUP\.BAT / {n++}
     inblock && /^HELLO\.COM 8$/ {n++} END {exit !(n == 5)}' "$screen" || { echo 'DIR * block did not list exactly the five files' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: single-star: DIR * lists all five files and the following bare DIR lists them again'

# --- Scenario 3: repeated spaces and one-letter filters ---
# 15 rows total, no scroll: banner, DIR<4 spaces>Z(2), DIR<3
# spaces>HELLO(3), DIR<3 spaces>D(2), DIR<4 spaces>(7), prompt.
# The echoes print trailing spaces, which the scrape strips, so
# the all-spaces line shows as a bare DIR echo; its full
# five-file listing is what proves AH=29h skipped the blanks
# and stopped at the CR. The one-letter filters Z and D match
# nothing and report File not found; D is a valid drive-letter
# prefix shape but has no colon, so it parses as a name.
echo '=== spaces-one-letter ==='
run_boot spaces-one-letter \
    'd i r spc spc spc spc z ret;d i r spc spc spc h e l l o ret;d i r spc spc spc d ret;d i r spc spc spc spc ret'
screen=build/dir-test/spaces-one-letter.txt

expect_count "$screen" '^AndLang COMMAND$' 1 'shell banner'
# BRE: ' *' matches one or more spaces; the echoes print the
# typed line as-is, so the gaps show as literal spaces.
expect_count_i "$screen" '^A>DIR *Z$' 1 'DIR<spaces>Z echo'
expect_count_i "$screen" '^A>DIR *HELLO$' 1 'DIR<spaces>HELLO echo'
expect_count_i "$screen" '^A>DIR *D$' 1 'DIR<spaces>D echo'
expect_count_i "$screen" '^A>DIR$' 1 'all-spaces DIR echo'
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 1 'DOS125.COM line'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 1 'COMMAND.COM line'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 1 'CONFIG.SYS line'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 1 'STARTUP.BAT line'
expect_count "$screen" '^HELLO\.COM 8$' 2 'HELLO.COM lines'
expect_count "$screen" '^File not found$' 2 'File not found for Z and D'
expect_count "$screen" '^1 File(s)$' 1 '1 File(s) count'
expect_count "$screen" '^5 File(s)$' 1 '5 File(s) count'

# Order: File not found (Z), then 1 File(s) (HELLO), then File
# not found (D), then 5 File(s) (all-spaces).
awk '/^File not found$/ {fn[++c]=NR} /^1 File\(s\)$/ {n1=NR} /^5 File\(s\)$/ {n5=NR}
     END {exit !(c == 2 && n1 > fn[1] && fn[2] > n1 && n5 > fn[2])}' "$screen" || { echo 'spaces-one-letter output out of order' >&2; exit 1; }

# The spaced HELLO block contains exactly one HELLO.COM line.
awk 'BEGIN { IGNORECASE=1 } /^A>dir *hello$/ {inblock=1; next} /^1 File\(s\)$/ && inblock {inblock=0}
     inblock && /^HELLO\.COM 8$/ {n++} END {exit !(n == 1)}' "$screen" || { echo 'spaced DIR HELLO did not list exactly one HELLO.COM line' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: spaces-one-letter: repeated spaces parse, one-letter filters report File not found, all-spaces DIR lists all five files'

# --- Scenario 4: DIRX is not DIR ---
# 12 rows total, no scroll: banner, DIRX(2), DIRX HELLO(2),
# DIR(7), prompt. Both DIRX lines must report Bad command and
# the following bare DIR must still list all five files.
echo '=== dirx ==='
run_boot dirx 'd i r x ret;d i r x spc h e l l o ret;d i r ret'
screen=build/dir-test/dirx.txt

expect_count "$screen" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A>DIRX$' 1 'DIRX echo'
expect_count_i "$screen" '^A>DIRX HELLO$' 1 'DIRX HELLO echo'
expect_count_i "$screen" '^A>DIR$' 1 'bare DIR echo'
expect_count "$screen" '^Bad command or file name$' 2 'Bad command for DIRX lines'
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 1 'DOS125.COM line'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 1 'COMMAND.COM line'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 1 'CONFIG.SYS line'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 1 'STARTUP.BAT line'
expect_count "$screen" '^HELLO\.COM 8$' 1 'HELLO.COM line'
expect_count "$screen" '^5 File(s)$' 1 '5 File(s) count'

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: dirx: DIRX and DIRX HELLO report Bad command, the following bare DIR lists all five files'
