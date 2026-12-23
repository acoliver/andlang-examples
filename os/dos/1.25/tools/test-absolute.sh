#!/bin/bash
# Focused QEMU regression test for the DOS 1.25 INT 25h (absolute
# read) and INT 26h (absolute write) entries installed by
# src/kernel_startup.asm. Run from os/dos/1.25.
#
# The test builds a temporary copy of build/dos125.img,
# injects the test-only NASM fixture (tools/tests/absolute.asm),
# boots the copy in QEMU without snapshot=on so the fixture's writes
# persist in the copy, drives the shell with sendkey, and asserts on
# the VGA text screen. After the run it reopens the copy on the host
# and checks the persisted bytes: LBA 2842..2844 hold the fixture's
# pattern, the guard sectors LBA 2841 and LBA 2845 hold 0xAA, and
# LBA 2879 (the invalid-range probe) is still all zero. The original
# image is opened read-only and is never modified.
#
# Fixture coverage:
#   - INT 26h writes and INT 25h reads at DS:BX with DS = PSP+0x100
#     and ES = PSP (DS different from ES), checking both segments
#     survive every call.
#   - The FLAGS word left on the stack by RETF still shows the CF the
#     fixture set (1) before each call, while the live CF reports
#     success (clear) or failure (set).
#   - A 3-sector write at LBA 2842 crosses a track boundary
#     (sector 14..17 then 0..1 at 18 sectors per track) and is read
#     back and compared byte for byte.
#   - A 2-sector write at LBA 2879 runs past the last sector and
#     must fail with CF set and leave the sector untouched.
set -eu
cd "$(dirname "$0")/.."

if [[ ! -f build/dos125.img ]]; then
    echo 'error: build/dos125.img missing; run sh build.sh first' >&2
    exit 1
fi

mkdir -p build/absolute-test

before_hash=$(sha256sum build/dos125.img | cut -d' ' -f1)

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/build/dos125.img:/source.img:ro" \
    -v "$PWD/tools:/tools:ro" \
    -v "$PWD/build/absolute-test:/results" -w /results qemutest:x86 bash -eu <<'EOF'
# Build the temporary test image inside the container.
bash /tools/tests/inject-absolute.sh /source.img /tmp/test.img
cp /tmp/test.img ./test.img
rm -f screen.bin screen.txt monitor.log

# Drive the shell: ABSOLUTE, then DIR to prove the shell regained
# control after the fixture terminated.
{
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 date-$attempt.bin"
        sleep .3
        if [[ -s date-$attempt.bin ]] && od -An -v -tu1 date-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new date:'; then break; fi
    done
    echo 'sendkey ret'
    for attempt in {1..30}; do
        echo "pmemsave 0xb8000 4000 time-$attempt.bin"
        sleep .3
        if [[ -s time-$attempt.bin ]] && od -An -v -tu1 time-$attempt.bin | awk '{for(i=1;i<=NF;i+=2)printf "%c",$i?$i:32}' | grep -q 'Enter new time:'; then break; fi
    done
    echo 'sendkey ret'
    sleep 1
    for key in a b s o l u t e ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    for key in d i r ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    echo stop
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 25 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log

od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt

grep -Fq 'DOS 1.25 kernel (bare-metal)' screen.txt || { echo 'Missing kernel banner' >&2; exit 1; }
grep -Fxq 'A>absolute' screen.txt || { echo 'ABSOLUTE did not run' >&2; exit 1; }
# The fixture prints its success marker on the prompt line, then the
# shell re-prompts for DIR.
grep -Fxq 'ABS OKA>dir' screen.txt || { echo 'ABS OK marker missing' >&2; exit 1; }
grep -Fq 'ABSOLUTE.COM' screen.txt || { echo 'DIR after ABSOLUTE missing fixture' >&2; exit 1; }
awk 'NF {last=$0} END {exit !(last == "A>")}' screen.txt || { echo 'Final prompt is not A>' >&2; exit 1; }
echo 'SCREEN: INT 25h/26h fixture printed ABS OK and the shell regained control'
EOF

after_hash=$(sha256sum build/dos125.img | cut -d' ' -f1)
if [[ $before_hash != "$after_hash" ]]; then
    echo 'error: build/dos125.img changed during the test' >&2
    exit 1
fi
echo "source image unchanged: sha256 $after_hash"

# Persisted bytes in the disposable copy: 3 sectors of pattern,
# 0xAA guards, and an untouched invalid-range sector.
perl -e '
use strict; use warnings;
open my $fh, "<:raw", "build/absolute-test/test.img" or die "$!";
local $/;
my $img = <$fh>;
die "unexpected image size\n" unless length($img) == 1474560;
sub check_sector {
    my ($lba, $want) = @_;
    my $got = substr($img, $lba * 512, 512);
    die "LBA $lba: expected $want, got length " . length($got) . "\n"
        unless length($got) == 512;
    return $got;
}
# Guards: LBA 2841 and LBA 2845 must be all 0xAA.
for my $lba (2841, 2845) {
    my $got = check_sector($lba, "0xAA");
    die "LBA $lba: not all 0xAA\n" unless $got eq ("\xAA" x 512);
    print "PASS: guard LBA $lba persisted as 512 bytes of 0xAA\n";
}
# Invalid range: LBA 2879 must still be all zero.
my $last = check_sector(2879, "zero");
die "LBA 2879: not all zero after invalid-range write\n"
    unless $last eq ("\0" x 512);
print "PASS: LBA 2879 (invalid-range probe) still all zero\n";
# Written range: LBA 2842..2844 hold pattern byte[k] = (17 + 31*k) & 0xFF.
for my $lba (2842, 2843, 2844) {
    my $got = check_sector($lba, "pattern");
    my $base = ($lba - 2842) * 512;
    for my $j (0..511) {
        my $want = (17 + 31 * ($base + $j)) & 0xFF;
        die "LBA $lba byte $j: expected $want, got " . ord(substr($got, $j, 1)) . "\n"
            unless ord(substr($got, $j, 1)) == $want;
    }
    print "PASS: LBA $lba persisted with pattern bytes\n";
}
'
echo 'PASS: INT 26h writes and INT 25h reads use DS:BX with DS != ES, preserve stack FLAGS and report CF; 3-sector cross-track transfer persisted; guards and invalid range intact'
