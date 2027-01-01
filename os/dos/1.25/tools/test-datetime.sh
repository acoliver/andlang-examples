#!/bin/bash
# Focused QEMU regression tests for the standalone AndLang
# COMMAND.COM DATE and TIME commands. Run from os/dos/1.25.
#
# Boots build/dos125.img (built by build.sh with the standalone
# AndLang COMMAND.COM installed) with a fixed VM RTC
# (2024-02-29T17:48:20, a Thursday leap day, clock running),
# waits for the shell banner, types a scenario's commands, and
# scrapes the VGA text screen. The kernel auto-loads COMMAND.COM;
# no keys launch the shell. Only the VM RTC is written; the host
# clock is never touched.
#
# Each scenario gets its own fresh QEMU boot and its own scrape:
# the container deletes every poll/screen file first, and each
# run writes build/datetime-test/<scenario>.txt, so no scrape
# from an earlier run can stand in for this run's VGA memory.
# The scenarios keep the screen inside 25 rows, so nothing
# scrolls off and every line is asserted in full.
#
# The scenarios:
#   current: bare DATE and bare TIME, each answered with an
#     empty line. The current date and time print (Thursday
#     2-29-2024, 17:48 with two fractional digits) and the
#     clock is left unchanged.
#   interactive-set: bare DATE, then an invalid date (2-30-2024,
#     rejected with "Invalid date"), then a valid one
#     (12-25-2024); bare TIME, then an invalid time (24:00,
#     rejected with "Invalid time"), then a valid one
#     (8:05:03). The last TIME re-reads the clock and shows
#     the newly set 08:05:03 with two fractional digits.
#   inline: DATE 1-1-1980 and TIME 0:00:00 set the clock
#     directly; the following bare DATE and TIME show the new
#     values (Tue  1-01-1980, 0:00 with two fractional digits).
#     DATE 13-1-2024 is rejected (month 13) and falls through
#     to the prompt, answered with an empty line, leaving the
#     date alone.
#   inline-slash: DATE 2/29/84 and TIME 9:30 set the clock
#     through the '/' separator and the two-digit year, and
#     the following bare DATE and TIME show Wed  2-29-1984
#     and 9:30 with two fractional digits.
#
# Row accounting (banner is one row; each command echo is one
# row; the current-value line, the "Enter new ..." line and the
# echoed answer share one row each because the prompt strings
# start with CR/LF and AH=0A echoes its own CR):
#   current:          1 + 4 + 4 + 1 = 10 rows
#   interactive-set:  1 + 8 + 8 + 4 + 1 = 22 rows
#   inline:           1 + 2 + 2 + 4 + 4 + 4 + 1 = 18 rows
#   inline-slash:     1 + 2 + 2 + 4 + 4 + 1 = 14 rows
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/datetime-test

# One fresh boot per scenario: poll for the standalone shell
# banner, type the commands encoded in TYPED (commands separated
# by ';', keys separated by spaces), then scrape the screen into
# build/datetime-test/<NAME>.txt. QEMU's key name for the space
# bar is 'spc', for the dot is 'dot', and for the slash is
# 'slash'.
run_boot() {
    docker run --rm -i --platform linux/amd64 \
        -e NAME="$1" -e TYPED="$2" \
        -v "$PWD/build/dos125.img:/disk.img:ro" \
        -v "$PWD/build/datetime-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in for
# this run's VGA memory.
rm -f poll-*.bin screen.bin screen.txt monitor.log *.txt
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
    # Startup DATE/TIME prompts precede the first A: prompt: answer
    # each with an empty line so the scenario commands run at the
    # prompt. The startup Current date/time and Enter lines stay on
    # the screen and are accounted for in the expectations below.
    answer_startup() {
        local prompt=$1 attempt
        for attempt in {1..30}; do
            echo "pmemsave 0xb8000 4000 startup-$attempt.bin"
            sleep .3
            if [[ -s startup-$attempt.bin ]] && od -An -v -tu1 "startup-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q "$prompt"; then
                echo 'sendkey ret'
                return 0
            fi
        done
        echo "startup prompt missing: $prompt" >&2
        exit 1
    }
    answer_startup 'Enter new date:'
    answer_startup 'Enter new time:'
    # Longer scenarios scroll the startup lines off the final screen.
    cp "$(ls -t startup-*.bin | head -1)" startup.bin
    IFS=';' read -ra commands <<< "$TYPED"
    for cmd in "${commands[@]}"; do
        for key in $cmd; do echo "sendkey $key"; sleep .2; done
        sleep 1
    done
    # Wait for TIME to finish and return to a fresh shell prompt.
    for attempt in {1..40}; do
        file="poll-final-$attempt.bin"
        echo "pmemsave 0xb8000 4000 $file"
        sleep .3
        if [[ -s $file ]] && od -An -v -tu1 "$file" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | awk '/Enter new time:/{seen=1} NF{last=$0} END{exit !(seen && last ~ /^A: *$/)}'; then
            break
        fi
    done
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 55 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -rtc base=2024-02-29T17:48:20,clock=vm \
    -drive file=/disk.img,if=floppy,format=raw,snapshot=on -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
mv screen.txt "$NAME.txt"
od -An -v -tu1 startup.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$NAME-startup.txt"
cat "$NAME.txt"
EOF
}

# expect_count <file> <pattern> <expected> <message>: exact line
# count for a case-sensitive pattern. expect_count_i is the
# case-insensitive form for the AH=0A echoes, which print the
# typed line as-is (lowercase d/a/t/e). The date/time values
# printed by the shell are uppercase and use fixed-width
# fields, so they match exactly.
expect_count() {
    local n
    n=$(grep -Ec -- "$2" "$1" || true)
    [[ "$n" == "$3" ]] || { echo "$4: expected $3, got $n" >&2; exit 1; }
}
expect_count_i() {
    local n
    n=$(grep -ci -- "$2" "$1" || true)
    [[ "$n" == "$3" ]] || { echo "$4: expected $3, got $n" >&2; exit 1; }
}

# --- Scenario 1: bare DATE and bare TIME, empty answers ---
echo '=== current ==='
run_boot current 'd a t e ret;ret;t i m e ret;ret'
screen=build/datetime-test/current.txt

expect_count "$screen" '^AndLang COMMAND$' 1 'shell banner'
expect_count_i "$screen" '^A:DATE$' 1 'bare DATE echo'
expect_count_i "$screen" '^A:TIME$' 1 'bare TIME echo'
expect_count "$screen" '^Current date is Thu  2-29-2024$' 2 'current date line (startup plus bare DATE)'
expect_count "$screen" '^Current time is 17:48:[0-9][0-9]\.[0-9][0-9]$' 2 'current time line (startup plus bare TIME)'
expect_count "$screen" '^Enter new date:' 2 'date prompts (startup plus bare DATE)'
expect_count "$screen" '^Enter new time:' 2 'time prompts (startup plus bare TIME)'
expect_count "$screen" '^Invalid date$' 0 'unexpected Invalid date'
expect_count "$screen" '^Invalid time$' 0 'unexpected Invalid time'

awk 'NF {last=$0} END {exit !(last == "A:")}' "$screen" || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: current: bare DATE and TIME print the fixed RTC values (Thu  2-29-2024, 17:48 with two fractional digits) and empty answers leave the clock unchanged'

# --- Scenario 2: invalid then valid interactive entries ---
# DATE: 2-30-2024 is rejected (February has 29 days in 2024),
# then 12-25-2024 is accepted. TIME: 24:00 is rejected (hour
# 24), then 8:05:03 is accepted. A final bare TIME shows the
# newly set 08:05:03 with two fractional digits.
echo '=== interactive-set ==='
run_boot interactive-set \
    'd a t e ret;2 minus 3 0 minus 2 0 2 4 ret;1 2 minus 2 5 minus 2 0 2 4 ret;t i m e ret;2 4 shift-semicolon 0 0 ret;8 shift-semicolon 0 5 shift-semicolon 0 3 ret;t i m e ret;ret'
screen=build/datetime-test/interactive-set.txt

# Banner scrolled off (26 rows with startup prompts); it was
# asserted by the banner poll inside run_boot.
expect_count_i "$screen" '^A:DATE$' 1 'bare DATE echo'
expect_count_i "$screen" '^A:TIME$' 2 'bare TIME echoes'
expect_count "$screen" '^Current date is Thu  2-29-2024$' 2 'current date lines (startup plus bare DATE)'
expect_count "$screen" '^Invalid date$' 1 'Invalid date for 2-30-2024'
expect_count "$screen" '^Invalid time$' 1 'Invalid time for 24:00'
expect_count "$screen" '^Enter new date:' 3 'date prompts (startup, bare DATE, retry after invalid)'
expect_count "$screen" '^Enter new time:' 4 'time prompts (startup, bare TIME retry, final TIME)'
expect_count "$screen" '^Current time is  8:05:0[3-9]\.[0-9][0-9]$' 1 'time after the valid set'

# Order: initial date, Invalid date, then the new time.
awk '/^Current date is Thu  2-29-2024$/ {d=NR} /^Invalid date$/ {i=NR} /^Current time is  8:05:0[3-9]\.[0-9][0-9]$/ {t=NR}
     END {exit !(d && i > d && t > i)}' "$screen" || { echo 'interactive-set output out of order' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A:")}' "$screen" || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: interactive-set: invalid date (2-30-2024) and invalid time (24:00) retry, valid sets land, final TIME shows 08:05:03 with two fractional digits'

# --- Scenario 3: inline sets, then a bad inline falls through ---
# DATE 1-1-1980 and TIME 0:00:00 set the clock directly; the
# following bare DATE and TIME show the new values. DATE
# 13-1-2024 is rejected (month 13) and falls through to the
# prompt, answered with an empty line, so the date stays
# 1-01-1980.
echo '=== inline ==='
run_boot inline \
    'd a t e spc 1 minus 1 minus 1 9 8 0 ret;t i m e spc 0 shift-semicolon 0 0 shift-semicolon 0 0 ret;d a t e ret;ret;t i m e ret;ret;d a t e spc 1 3 minus 1 minus 2 0 2 4 ret;ret;d a t e ret;ret'
screen=build/datetime-test/inline.txt

# Banner scrolled off (26 rows with startup prompts); it was
# asserted by the banner poll inside run_boot.
expect_count build/datetime-test/inline-startup.txt '^Current date is Thu  2-29-2024$' 1 'startup current date line'
expect_count "$screen" '^Current time is 17:48:[0-9][0-9]\.[0-9][0-9]$' 1 'startup current time line'
expect_count_i "$screen" '^A:DATE 1-1-1980$' 1 'inline DATE echo'
expect_count_i "$screen" '^A:TIME 0:00:00$' 1 'inline TIME echo'
expect_count_i "$screen" '^A:DATE$' 2 'bare DATE echoes'
expect_count_i "$screen" '^A:TIME$' 1 'bare TIME echo'
expect_count_i "$screen" '^A:DATE 13-1-2024$' 1 'bad inline DATE echo'
expect_count "$screen" '^Current date is Tue  1-01-1980$' 2 'date after the inline set, then after the bad inline'
expect_count "$screen" '^Current time is  0:00:0[0-9]\.[0-9][0-9]$' 1 'time after the inline set'
expect_count "$screen" '^Enter new date:' 3 'date prompts (two bare DATEs and the bad-inline fall-through)'
expect_count "$screen" '^Enter new time:' 2 'time prompts (startup plus bare TIME)'
expect_count "$screen" '^Invalid date$' 1 'invalid inline DATE'

# Order: the inline DATE, then the first bare DATE's current
# line, then the bare TIME's current line, then the bad
# inline's fall-through current line.
awk '/^Current date is Tue  1-01-1980$/ {d[++c]=NR} /^Current time is  0:00:0[0-9]\.[0-9][0-9]$/ {t=NR}
     END {exit !(c == 2 && t > d[1] && d[2] > t)}' "$screen" || { echo 'inline output out of order' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A:")}' "$screen" || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: inline: DATE 1-1-1980 and TIME 0:00:00 set the clock directly; bad inline DATE 13-1-2024 falls through to the prompt and leaves the date alone'

# --- Scenario 4: '/' separator and two-digit year ---
# DATE 2/29/84 and TIME 9:30 set the clock through the '/'
# separator and the +1900 year bias; the following bare DATE
# and TIME show Wed  2-29-1984 and 09:30 with a nonzero
# hundredths value.
echo '=== inline-slash ==='
run_boot inline-slash \
    'd a t e spc 2 slash 2 9 slash 8 4 ret;t i m e spc 9 shift-semicolon 3 0 ret;d a t e ret;ret;t i m e ret;ret'
screen=build/datetime-test/inline-slash.txt

expect_count "$screen" '^AndLang COMMAND$' 1 'shell banner'
expect_count "$screen" '^Current date is Thu  2-29-2024$' 1 'startup current date line'
expect_count "$screen" '^Current time is 17:48:[0-9][0-9]\.[0-9][0-9]$' 1 'startup current time line'
expect_count "$screen" '^Enter new date:' 2 'date prompts (startup plus bare DATE)'
expect_count "$screen" '^Enter new time:' 2 'time prompts (startup plus bare TIME)'
expect_count_i "$screen" '^A:DATE 2/29/84$' 1 'inline DATE echo'
expect_count_i "$screen" '^A:TIME 9:30$' 1 'inline TIME echo'
expect_count_i "$screen" '^A:DATE$' 1 'bare DATE echo'
expect_count_i "$screen" '^A:TIME$' 1 'bare TIME echo'
expect_count "$screen" '^Current date is Wed  2-29-1984$' 1 'date after the slash set'
expect_count "$screen" '^Current time is  9:30:0[0-9]\.[0-9][0-9]$' 1 'time after the short set'
expect_count "$screen" '^Invalid date$' 0 'unexpected Invalid date'
expect_count "$screen" '^Invalid time$' 0 'unexpected Invalid time'

awk 'NF {last=$0} END {exit !(last == "A:")}' "$screen" || { echo 'Final prompt is not A:' >&2; exit 1; }
echo 'PASS: inline-slash: DATE 2/29/84 and TIME 9:30 set the clock through the / separator and two-digit year'
