#!/bin/bash
# Run from size-report.sh. Build from an exact local revision, including the
# project's MIT-licensed BIOS, without generating files in the source tree.
set -euo pipefail
revision=11635c6d5fa1b3797768d4ee392ae805511fa399
out=$1
mkdir "$out/vxt"
git -C "$VIRTUALXT_ROOT" archive "$revision" include src/vxt.c src/bios.bin.h | tar -xf - -C "$out/vxt"
printf '#define VERSION_STRING "%s"\n' "$revision" >"$out/vxt/src/version.h"
"${CC:-cc}" -std=gnu99 -O2 -fno-strict-aliasing -Wno-unused-value -Wno-unused-result \
    -I"$out/vxt/include" -I"$out/vxt/src" tools/tests/virtualxt.c -o "$out/virtualxt"
# VirtualXT supports 9 or 18 sectors per track. Both the reference boot
# sector and its BIOS issue 8-sector CHS addresses. Preserve every CHS tuple.
perl -e '
    die "expected 320 KiB reference image\n" unless -s STDIN == 327680;
    for (1..80) {
        read(STDIN, my $track, 4096) == 4096 or die "short track\n";
        print $track, "\0" x 5120;
    }
    print "\0" x 737280;
' <"$out/ref.img" >"$out/xt-ref.img"
cp "$out/port.img" "$out/xt-port.img"
for system in ref port; do
    "$out/virtualxt" "$system" "$out/xt-$system.img" >"$out/xt-$system.mem"
done
