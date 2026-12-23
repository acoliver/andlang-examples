#!/bin/bash
# Focused QEMU tests for DIR /W, /P and file timestamps in the
# standalone AndLang COMMAND.COM. Run from os/dos/1.25.
#
# Boots build/dos125.img (built by build.sh with the standalone
# AndLang COMMAND.COM installed), waits for the shell banner, types
# a scenario's commands, and scrapes the VGA text screen. Each
# scenario gets its own fresh QEMU boot and its own scrape: the
# container deletes every poll/screen file first, and each run
# writes build/dir-switch-test/<scenario>.txt, so no scrape from
# an earlier run can stand in for this run's VGA memory. The
# original image is opened read-only and QEMU runs with
# snapshot=on.
#
# Scenarios:
#   wide: DIR /W, DIR *.COM /W, DIR /w (lowercase), then DIR /W
#     again after a plain DIR. All shipped files have zero
#     timestamps, so /W must print only the raw 8.3 fields, five
#     across, tab-separated, on one row for five files (the
#     scrape turns tabs into the tab stops the VGA shows, so the
#     row holds all five names). DIR *.COM /W lists three
#     files (the /W switch is the leading switch here, so the
#     filter is parsed after it), and DIR *.COM /W /P lists
#     them wide with a trailing /P switch, which must be
#     collected even after the pattern token.
#   filtered: DIR *.COM /P then bare DIR. With only five files
#     neither listing reaches 23 lines, so /P must never pause:
#     no "Strike a key" line may appear and both counts print.
#   dated: DIR, DIR HELLO, DIR /W, then a bare DIR. A fixture
#     (DATEFIX.TXT, injected into a private copy of the image
#     with the shipped dd-based injection layout) carries a
#     non-zero packed FAT date (12-25-89) and time (3:07 PM).
#     The detailed listing must print the date and time after
#     the size; the zero-timestamp shipped files must stay
#     size-only; /W must print no date or time at all.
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

mkdir -p build/dir-switch-test

# expect_count <file> <pattern> <expected> <message>: exact line
# count for a case-sensitive pattern. expect_count_i is the
# case-insensitive form for the AH=0A echoes.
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

# One fresh boot per scenario: poll for the standalone shell
# banner, type the commands encoded in TYPED (commands separated
# by ';', keys separated by spaces), then scrape the screen into
# build/dir-switch-test/<NAME>.txt. QEMU's key name for the space
# bar is 'spc', for the slash is 'slash', and for the dot is
# 'dot'. INJECT=1 builds a private test image with a dated
# fixture first (the source image stays read-only).
run_boot() {
    docker run --rm -i --platform linux/amd64 \
        -e COMMAND_SIZE="$command_size" -e KERNEL_SIZE="$kernel_size" \
        -e CONFIG_SIZE="$config_size" -e STARTUP_SIZE="$startup_size" \
        -e NAME="$1" -e TYPED="$2" -e INJECT="${3:-0}" \
        -v "$PWD/build/dos125.img:/disk.img:ro" \
        -v "$PWD/build/dir-switch-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in for
# this run's VGA memory.
rm -f poll-*.bin screen.bin screen.txt monitor.log *.txt test.img
if [[ $INJECT == 1 ]]; then
    cp /disk.img ./test.img
    # Dated fixture: DATEFIX.TXT at cluster 80 (first free even
    # cluster), 5 bytes. Pack FAT date 12-25-89 as
    # ((89 << 9) | (12 << 5) | 25) = 45977 = 0xB399 and time
    # 3:07 PM as (15 << 11) | (7 << 5) | 0 = 30944 = 0x78E0.
    # Entry bytes 22..23 hold the time word, 24..25 the date
    # word, both little-endian; cluster 80 and size 5 follow.
    printf 'DATED' > /tmp/DATEFIX.TXT
    printf '\xff\x0f' | dd of=./test.img bs=1 seek=$((512 + 120)) conv=notrunc status=none
    printf '\xff\x0f' | dd of=./test.img bs=1 seek=$((5120 + 120)) conv=notrunc status=none
    dd if=/tmp/DATEFIX.TXT of=./test.img bs=512 seek=189 conv=notrunc status=none
    {
        printf '%-8s%-3s\x20' DATEFIX TXT
        printf '\0%.0s' {1..10}
        printf '\xe0\x78\x99\xb3'
        printf '\x50\x00'
        printf '\x05\x00\x00\x00'
    } | dd of=./test.img bs=1 seek=$((19 * 512 + 160)) conv=notrunc status=none
    disk=./test.img
else
    disk=/disk.img
fi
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
    od -An -v -tu1 "poll-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >startup.txt
    # The shipped image has no AUTOEXEC.BAT; wait for and answer DATINIT's prompts.
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 date-$attempt.bin"
        sleep .3
        if [[ -s date-$attempt.bin ]] && od -An -v -tu1 date-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new date:'; then found=1; break; fi
    done
    [[ $found == 1 ]] || { echo 'DATE startup prompt did not appear' >&2; exit 1; }
    echo 'sendkey ret'
    found=0
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 time-$attempt.bin"
        sleep .3
        if [[ -s time-$attempt.bin ]] && od -An -v -tu1 time-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new time:'; then found=1; break; fi
    done
    [[ $found == 1 ]] || { echo 'TIME startup prompt did not appear' >&2; exit 1; }
    echo 'sendkey ret'
    IFS=';' read -ra commands <<< "$TYPED"
    for cmd in "${commands[@]}"; do
        for key in $cmd; do echo "sendkey $key"; sleep .2; done
        sleep 1
    done
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 45 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=$disk,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
mv screen.txt "$NAME.txt"
cp startup.txt "$NAME-startup.txt"
cat "$NAME.txt"
EOF
}

# --- Scenario 1: /W layout ---
# 25 rows: banner, DIR /W(3), DIR /W *.COM(3), DIR /w(3),
# DIR *.COM /W /P(3), DIR(7), prompt. Each /W listing puts
# five names on one tab-separated row followed by the count;
# the /W *.COM listing puts three names on one row. The
# scrape renders tabs at the VGA tab stops, so a /W row
# contains the five file names in directory order. The
# switch is the first token after DIR (as in CATALOG, where
# SWITCH runs before the file-name parse), so "DIR /W *.COM"
# is the filtered wide form. The trailing "/W /P" form
# collects both switches after the pattern token: the /W
# must make the row wide and the /P must not pause under
# 23 lines.
echo '=== wide ==='
run_boot wide \
    'd i r spc slash w ret;d i r spc slash w spc shift-8 dot c o m ret;d i r spc slash w ret;d i r spc shift-8 dot c o m spc slash w spc slash p ret;d i r ret'
screen=build/dir-switch-test/wide.txt

expect_count "${screen%.txt}-startup.txt" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A>DIR /W$' 2 'DIR /W echoes'
expect_count_i "$screen" '^A>DIR /W \*\.COM$' 1 'DIR /W *.COM echo'
expect_count_i "$screen" '^A>DIR \*\.COM /W /P$' 1 'DIR *.COM /W /P echo'
expect_count_i "$screen" '^A>DIR$' 1 'bare DIR echo'
expect_count "$screen" '^5 File(s)$' 3 '5 File(s) counts'
expect_count "$screen" '^3 File(s)$' 2 '3 File(s) counts (leading and trailing /W)'
expect_count "$screen" 'Strike a key when ready' 0 'trailing /P must not pause under 23 lines'

# Each full /W listing prints all five names on a single row:
# the VGA renders the five raw 8.3 fields separated by tabs, so
# grep matches the five names in order on one row. BSD grep
# rejects a bare space run in some patterns, so each gap is
# written as a space followed by one-or-more of a space-dot
# alternative (the rendered gaps are three spaces after a
# 6-letter name, four after a 5-letter name, three after
# COMMAND and STARTUP).
wide_row='^DOS125   COM    COMMAND  COM    CONFIG   SYS    STARTUP  BAT    HELLO    COM$'
expect_count "$screen" "$wide_row" 2 'full /W rows (tab-separated, raw fields)'
# /W prints no sizes, dates or times.
expect_count "$screen" '^DOS125\.COM ' 1 'only the plain DIR prints DOS125.COM with a size'
expect_count "$screen" '12-25-89' 0 'no timestamps in /W'
# The plain DIR still lists the five files with sizes.
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 1 'DOS125.COM line'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 1 'COMMAND.COM line'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 1 'CONFIG.SYS line'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 1 'STARTUP.BAT line'
expect_count "$screen" '^HELLO\.COM 8$' 1 'HELLO.COM line'
# The /W *.COM listing puts the three .COM names on one row,
# with no sizes: the row is the three raw fields in order.
expect_count "$screen" '^DOS125   COM    COMMAND  COM    HELLO    COM$' 2 '/W *.COM rows (leading and trailing switches)'
expect_count "$screen" '^3 File(s)$' 2 '3 File(s) counts'
expect_count "$screen" '^File not found$' 0 'no File not found in wide scenario'

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: wide: DIR /W lists five tab-separated raw names per row, *.COM /W lists three, lowercase /w works, trailing /W /P after the pattern works, plain DIR unchanged'

# --- Scenario 2: /P under the page limit ---
# 15 rows: banner, DIR *.COM /P(5), DIR(7), prompt. Three files
# never reach 23 lines, so /P must never pause; both counts
# print and no pause prompt appears.
echo '=== filtered ==='
run_boot filtered 'd i r spc shift-8 dot c o m spc slash p ret;d i r ret'
screen=build/dir-switch-test/filtered.txt

expect_count "${screen%.txt}-startup.txt" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A>DIR \*\.COM /P$' 1 'DIR *.COM /P echo'
expect_count_i "$screen" '^A>DIR$' 1 'bare DIR echo'
expect_count "$screen" 'Strike a key when ready' 0 '/P must not pause under 23 lines'
expect_count "$screen" '^3 File(s)$' 1 '3 File(s) count'
expect_count "$screen" '^5 File(s)$' 1 '5 File(s) count'
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 2 'DOS125.COM lines'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 2 'COMMAND.COM lines'
expect_count "$screen" '^HELLO\.COM 8$' 2 'HELLO.COM lines'

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: filtered: DIR *.COM /P prints three files without pausing and bare DIR lists all five'

# --- Scenario 3: dated fixture vs zero timestamps ---
# 24 rows: banner, DIR(7), DIR HELLO(3), DIR /W(3), DIR(7),
# prompt -- 24 rows, no scroll. The fixture DATEFIX.TXT (5
# bytes, date 12-25-89, time 3:07 PM) must print its date and
# time after the size in the detailed listing; the shipped
# files keep the size-only form; /W prints no date or time.
echo '=== dated ==='
run_boot dated 'd i r ret;d i r spc h e l l o ret;d i r spc slash w ret;d i r ret' 1
screen=build/dir-switch-test/dated.txt

expect_count "${screen%.txt}-startup.txt" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A>DIR$' 2 'bare DIR echoes'
expect_count_i "$screen" '^A>DIR HELLO$' 1 'DIR HELLO echo'
expect_count_i "$screen" '^A>DIR /W$' 1 'DIR /W echo'
expect_count "$screen" '^6 File(s)$' 3 '6 File(s) counts'
expect_count "$screen" '^1 File(s)$' 1 '1 File(s) count'
# The dated fixture: size, then "  12-25-69  3:07p" in both
# bare DIRs, exactly once each. The month and hour print with
# a leading zero suppressed (CATALOG's OUT2 with BH preset):
# month 12 and hour 3. The year is CATALOG's exact sequence:
# the years-since-1980 field (89) plus 80, minus 100 when
# the result reaches 100, so 89 prints as 69, not 89.
expect_count "$screen" '^DATEFIX\.TXT 5  12-25-69  3:07p$' 2 'DATEFIX.TXT dated lines'
# Zero-timestamp files stay size-only (no date, no time).
expect_count "$screen" "^DOS125\.COM $kernel_size\$" 2 'DOS125.COM lines'
expect_count "$screen" "^COMMAND\.COM $command_size\$" 2 'COMMAND.COM lines'
expect_count "$screen" "^CONFIG\.SYS $config_size\$" 2 'CONFIG.SYS lines'
expect_count "$screen" "^STARTUP\.BAT $startup_size\$" 2 'STARTUP.BAT lines'
expect_count "$screen" '^HELLO\.COM 8$' 3 'HELLO.COM lines'
expect_count "$screen" '12-25-69' 2 'date only on the fixture lines'
expect_count "$screen" '3:07p' 2 'time only on the fixture lines'
expect_count "$screen" '^File not found$' 0 'no File not found in dated scenario'
# /W lists the fixture as raw fields with no date or time:
# the raw name is "DATEFIX " (one trailing space) plus the
# separator space, then the extension "TXT", on its own row
# (sixth entry, after the five-entry first row).
expect_count "$screen" '^DATEFIX  TXT$' 1 '/W fixture row'

awk 'NF {last=$0} END {exit !(last == "A>")}' "$screen" || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'PASS: dated: non-zero date/time print after the size, zero timestamps stay size-only, /W shows no date or time'
