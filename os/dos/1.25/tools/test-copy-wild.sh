#!/bin/bash
# Durable QEMU regression test for wildcard COPY in the standalone
# AndLang COMMAND.COM. Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img (the image
# built by build.sh with the standalone AndLang COMMAND.COM
# installed), injects two wildcard fixtures
# (tools/tests/inject-copy-wild.sh), boots the copy in QEMU with a
# writable drive, and drives the shell with sendkey. The original
# image is opened read-only and is never modified; the run writes
# only to the disposable copy. Re-running never sees a stale
# scrape: poll files and screen files are removed first.
#
# Fixtures:
#   ALPHA.TXT  5 bytes "ALPHA" at cluster 80
#   BETA.TXT   4 bytes "BETA"  at cluster 82
#
#   - The final screen line is a fresh A: prompt.
set -eu

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi
if [[ ! -f build/command/COMMAND.COM ]]; then
    echo 'error: build/command/COMMAND.COM missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/copy-wild-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/copy-wild-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Never let a scrape or poll file from an earlier run stand in for
# this run's VGA memory.
rm -f poll-*.bin date-*.bin time-*.bin prompt-*.bin screen.bin screen.txt monitor.log test.img
# Build the temporary test image inside the container.
bash /tools/tests/inject-copy-wild.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img

# With no AUTOEXEC.BAT, COMMAND runs DATINIT before the first
# prompt: it prints the banner, then asks for a date, then a
# time. The banner is visible while the date prompt is still
# waiting, so polling for the banner alone is not enough: answer
# each prompt with an empty line, then wait for the A: prompt
# before typing commands. The drive is writable (no snapshot=on)
# so the copies persist in test.img for the byte comparison
# below. QEMU key names: 'spc' for the space bar, 'dot' for '.',
# 'shift-8' for '*', 'shift-slash' for '?' (the US layout puts
# '?' on shift-/).
{
    wait_for_screen() {
        local text=$1 label=$2 attempt
        for attempt in {1..40}; do
            echo "pmemsave 0xb8000 4000 $label-$attempt.bin"
            echo "pmemsave 0xb8000 2 flush-$label-$attempt.bin"
            sleep .3
            if [[ -s $label-$attempt.bin ]]; then
                od -An -v -tu1 "$label-$attempt.bin" | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >"$label-$attempt.txt"
                if grep -F "$text" "$label-$attempt.txt" >/dev/null; then
                    cp "$label-$attempt.txt" "$label.txt"
                    return 0
                fi
            fi
        done
        echo "$label prompt did not appear" >&2
        return 1
    }
    wait_for_screen 'Enter new date:' date
    echo 'sendkey ret'
    wait_for_screen 'Enter new time:' time
    echo 'sendkey ret'
    wait_for_screen 'A:' prompt
    for key in d i r spc shift-8 dot t x t ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        2 File(s)' poll-first
    sleep 2
    for key in c o p y spc shift-8 dot t x t spc c shift-8 dot t x t ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        2 File(s) copied' poll-copy
    sleep 2
    for key in c o p y spc a l p h a dot t x t spc shift-8 dot b a k ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        1 File(s) copied' poll-literal
    sleep 2
    for key in c o p y spc a l p h a dot t x t shift-equal b e t a dot t x t spc j o i n dot t x t ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        1 File(s) copied' poll-joined
    sleep 2
    for key in d i r ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '       11 File(s)' poll-listed
    sleep 2
    for key in c o p y spc shift-8 dot t x t spc shift-8 dot t x t ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        0 File(s) copied' poll-self
    sleep 2
    for key in c o p y spc shift-slash dot t x t spc shift-slash shift-slash dot t x t ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        0 File(s) copied' poll-missing
    sleep 2
    for key in c o p y spc g o n e dot t x t spc g o n e dot b a k ret; do echo "sendkey $key"; sleep .3; done
    wait_for_screen '        0 File(s) copied' poll-missing-literal
    sleep 2
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 150 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

# Banner already asserted by polling before the listing scrolls it off screen.

# The wildcard copy count is asserted while it is visible by
# wait_for_screen above. The final VGA scrape may have scrolled it
# off, but retains the later literal and concatenated-copy counts.
[[ $(grep -c '^        1 File(s) copied$' screen.txt) -eq 2 ]] || { echo 'Expected one count each for literal copy and concatenated destination' >&2; exit 1; }
[[ $(grep -c '^        0 File(s) copied$' screen.txt) -eq 3 ]] || { echo 'Expected zero counts for self-copy, empty wildcard, and missing literal source' >&2; exit 1; }
[[ $(grep -c '^File not found$' screen.txt) -eq 0 ]] || { echo 'A missing literal COPY source must match the reference zero-count output' >&2; exit 1; }
[[ $(grep -Ec '^ALPHA    TXT        5  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$' screen.txt) -eq 0 ]] || { echo 'ALPHA.TXT must stay size-only (zero timestamp)' >&2; exit 1; }
[[ $(grep -Ec '^BETA     TXT        4  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$' screen.txt) -eq 0 ]] || { echo 'BETA.TXT must stay size-only (zero timestamp)' >&2; exit 1; }
[[ $(grep -c '^ALPHA    TXT        5$' screen.txt) -eq 1 ]] || { echo 'ALPHA.TXT 5 missing from bare DIR' >&2; exit 1; }
[[ $(grep -c '^BETA     TXT        4$' screen.txt) -eq 1 ]] || { echo 'BETA.TXT 4 missing from bare DIR' >&2; exit 1; }
[[ $(grep -Ec '^CLPHA    TXT        5  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$' screen.txt) -eq 1 ]] || { echo 'CLPHA.TXT 5 with timestamp missing from bare DIR' >&2; exit 1; }
[[ $(grep -Ec '^CETA     TXT        4  (1[0-2]| [1-9])-(3[01]|[12][0-9]|0[1-9])-[0-9][0-9]  (1[0-2]| [1-9]):[0-5][0-9][ap]$' screen.txt) -eq 1 ]] || { echo 'CETA.TXT 4 with timestamp missing from bare DIR' >&2; exit 1; }
[[ $(grep -c '^       11 File(s)$' screen.txt) -eq 1 ]] || { echo 'Expected exactly one "11 File(s)" count for bare DIR' >&2; exit 1; }

# The wildcard self-copy stops at its first match. An empty wildcard
# reports a zero copy count without a literal-source not-found message.
[[ $(grep -c '^ALPHA    TXT$' screen.txt) -eq 1 ]] || { echo 'SHONAME-compatible source name missing before the first self-copy' >&2; exit 1; }
[[ $(grep -c '^File cannot be copied onto itself$' screen.txt) -eq 1 ]] || { echo 'Expected one self-copy refusal before stopping' >&2; exit 1; }
[[ $(grep -c '^File not found$' screen.txt) -eq 0 ]] || { echo 'An empty wildcard must not report a literal-source error' >&2; exit 1; }

# Echoes of the typed commands.
grep -q '^A:copy alpha.txt \*.bak$' poll-literal.txt || { echo 'Literal-source wildcard-destination COPY echo missing' >&2; exit 1; }
grep -q '^A:copy alpha.txt+beta.txt join.txt$' poll-joined.txt || { echo 'Multi-source destination-count COPY echo missing' >&2; exit 1; }
grep -q '^A:dir$' poll-listed.txt || { echo 'DIR echo missing' >&2; exit 1; }
grep -q '^A:copy \*.txt \*.txt$' poll-self.txt || { echo 'Self COPY echo missing' >&2; exit 1; }
grep -q '^A:copy ?.txt ??.txt$' poll-missing.txt || { echo 'Empty COPY echo missing' >&2; exit 1; }
grep -q '^A:copy gone.txt gone.bak$' poll-missing-literal.txt || { echo 'Missing-source COPY echo missing' >&2; exit 1; }

awk 'NF {last=$0} END {exit !(last == "A:")}' screen.txt || { echo 'Final prompt is not A:' >&2; exit 1; }

# Byte-level comparison on the disposable disk. The root
# directory is sector 19; each entry's first cluster is at +26
# and its size at +28. The data sector for cluster c is
# 33 + (c-2)*2. The two sources were injected at clusters 80 and
# 82 with known contents; the destinations were created by the
# guest, so locate them by name.
entry_off() {
    local name=$1
    local i
    for i in $(seq 0 15); do
        local off=$((19*512 + i*32))
        if [[ $(dd if=test.img bs=1 skip=$off count=11 status=none) == "$name" ]]; then
            echo $off
            return 0
        fi
    done
    echo "no directory entry for $name" >&2
    return 1
}
cluster_of() { od -An -tu2 -j$(( $1 + 26 )) -N2 test.img | tr -d ' '; }
size_of() { od -An -tu4 -j$(( $1 + 28 )) -N4 test.img | tr -d ' '; }
time_of() { od -An -tu2 -j$(( $1 + 22 )) -N2 test.img | tr -d ' '; }
date_of() { od -An -tu2 -j$(( $1 + 24 )) -N2 test.img | tr -d ' '; }
check_timestamp() {
    local entry=$1 name=$2
    local t d
    t=$(time_of "$entry"); d=$(date_of "$entry")
    [[ $t -ne 0 && $d -ne 0 ]] || { echo "$name timestamp is zero (time=$t date=$d)" >&2; exit 1; }
    (( (t >> 11) <= 23 && ((t >> 5) & 63) <= 59 && (t & 31) <= 29 )) || { echo "$name time field out of range ($t)" >&2; exit 1; }
    (( ((d >> 9) & 127) <= 119 && ((d >> 5) & 15) >= 1 && ((d >> 5) & 15) <= 12 && (d & 31) >= 1 && (d & 31) <= 31 )) || { echo "$name date field out of range ($d)" >&2; exit 1; }
}

# Sources are untouched by the self-copy: cluster data and sizes
# are exactly as injected. Their timestamps stay zero.
[[ $(size_of $(entry_off 'ALPHA   TXT')) -eq 5 ]] || { echo 'ALPHA.TXT size changed' >&2; exit 1; }
[[ $(size_of $(entry_off 'BETA    TXT')) -eq 4 ]] || { echo 'BETA.TXT size changed' >&2; exit 1; }
[[ $(time_of $(entry_off 'ALPHA   TXT')) -eq 0 && $(date_of $(entry_off 'ALPHA   TXT')) -eq 0 ]] || { echo 'ALPHA.TXT timestamp changed' >&2; exit 1; }
[[ $(time_of $(entry_off 'BETA    TXT')) -eq 0 && $(date_of $(entry_off 'BETA    TXT')) -eq 0 ]] || { echo 'BETA.TXT timestamp changed' >&2; exit 1; }
printf 'ALPHA' | cmp -n 5 - test.img 0 "$(((33+((80-2)*2))*512))" || { echo 'ALPHA.TXT bytes changed' >&2; exit 1; }
printf 'BETA' | cmp -n 4 - test.img 0 "$(((33+((82-2)*2))*512))" || { echo 'BETA.TXT bytes changed' >&2; exit 1; }

# Destinations carry exactly the source bytes and sizes.
alpha_dst=$(entry_off 'CLPHA   TXT')
beta_dst=$(entry_off 'CETA    TXT')
alpha_bak=$(entry_off 'ALPHA   BAK')
joined=$(entry_off 'JOIN    TXT')
[[ $(size_of $alpha_dst) -eq 5 ]] || { echo 'CLPHA.TXT size is not 5' >&2; exit 1; }
[[ $(size_of $beta_dst) -eq 4 ]] || { echo 'CETA.TXT size is not 4' >&2; exit 1; }
[[ $(size_of $alpha_bak) -eq 5 ]] || { echo 'ALPHA.BAK size is not 5' >&2; exit 1; }
[[ $(size_of $joined) -eq 10 ]] || { echo 'JOIN.TXT size is not 10' >&2; exit 1; }
check_timestamp "$alpha_dst" 'CLPHA.TXT'
check_timestamp "$beta_dst" 'CETA.TXT'
check_timestamp "$alpha_bak" 'ALPHA.BAK'
printf 'ALPHA' | cmp -n 5 - test.img 0 "$(((33+(($(cluster_of $alpha_dst)-2)*2))*512))" || { echo 'CLPHA.TXT bytes differ from ALPHA' >&2; exit 1; }
printf 'BETA' | cmp -n 4 - test.img 0 "$(((33+(($(cluster_of $beta_dst)-2)*2))*512))" || { echo 'CETA.TXT bytes differ from BETA' >&2; exit 1; }
printf 'ALPHA' | cmp -n 5 - test.img 0 "$(((33+(($(cluster_of $alpha_bak)-2)*2))*512))" || { echo 'ALPHA.BAK bytes differ from ALPHA' >&2; exit 1; }
printf 'ALPHABETA\032' | cmp -n 10 - test.img 0 "$(((33+(($(cluster_of $joined)-2)*2))*512))" || { echo 'JOIN.TXT bytes or Ctrl-Z differ' >&2; exit 1; }

# The directory holds exactly the five shipped files plus the two
# injected sources and the two destinations: no stray file from
# the empty pattern.
count=0
for i in $(seq 0 15); do
    if (( $(od -An -tu1 -j$((19*512+i*32)) -N1 test.img) != 0 )); then
        count=$((count + 1))
    fi
done
[[ $count -eq 11 ]] || { echo "Expected 11 directory entries, found $count" >&2; exit 1; }

echo 'PASS: literal and wildcard COPY substitution, one-destination counts, first self-copy stop, zero-match count, bytes, timestamps and directory entries'
EOF
