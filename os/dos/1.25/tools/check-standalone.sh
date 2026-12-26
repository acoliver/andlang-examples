#!/bin/bash
# Explicit list: local reference and OEM test scripts must never run here.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
logs=$(mktemp -d "$PWD/build/standalone.XXXXXXXX")
echo "Logs: $logs"
sh build.sh >"$logs/build.log" 2>&1 || { tail -25 "$logs/build.log"; exit 1; }
sha256sum build/{dos125.com,command/COMMAND.COM,dos125.img,dos125_qemu.img,work.img} >"$logs/inputs.sha256"
failed=0
for name in image-layout asm trans hex2bin boot startup hello loader interrupts \
    absolute auxprn call5 clockset diskpt drive drive-geometry devices boundary rndwrt xfcb \
    critical crit-media shell-critical fat-recovery tsr exe batch batch-reopen batch-args datetime dir \
    dir-switches type mutate copy copy-concat copy-modes copy-omitted copy-wild \
    copy-full copy-many copy-con editor hex2bin-guest work scp-guest; do
    if bash "tools/test-$name.sh" >"$logs/$name.log" 2>&1; then
        echo "PASS $name" | tee -a "$logs/results"
    else
        echo "FAIL $name" | tee -a "$logs/results"
        tail -10 "$logs/$name.log" >&2
        failed=1
    fi
done
sha256sum -c "$logs/inputs.sha256"
exit "$failed"
