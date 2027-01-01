#!/bin/bash
# Explicit list: local reference and OEM test scripts must never run here.
set -eu
cd "$(dirname "$0")/.."
inputs=(build/{dos125.com,command/COMMAND.COM,dos125.img,dos125_qemu.img})
if [[ $# == 1 && $1 == --core ]]; then
    suite=core
    tests=(image-layout boot startup hello exe batch dir type copy mutate reboot)
elif [[ $# == 0 ]]; then
    suite=full
    inputs+=(build/work.img)
    tests=(image-layout asm trans hex2bin boot startup hello loader interrupts
           absolute auxprn call5 clockset diskpt drive drive-geometry devices boundary rndwrt xfcb
           critical crit-media shell-critical disk-errors fat-recovery message-bounds
           tsr exe largest-program batch batch-reopen batch-args datetime dir
           dir-switches type mutate copy copy-concat copy-modes copy-omitted copy-wild
           copy-full copy-many copy-con reboot editor hex2bin-guest work scp-guest)
else
    echo "usage: $0 [--core]" >&2
    exit 2
fi

# Exports from the build subprocess cannot reach the native tests or
# the image builder in scp-guest. Select the toolchain in their parent.
root=$(cd ../../../.. && pwd)
dos_project=$PWD
. "$dos_project/tools/compiler.sh"
mkdir -p build
logs=$(mktemp -d "$PWD/build/standalone.XXXXXXXX")
echo "Suite: $suite (${#tests[@]} checks). Logs: $logs"
sh build.sh "$@" >"$logs/build.log" 2>&1 || { tail -25 "$logs/build.log"; exit 1; }
sha256sum "${inputs[@]}" >"$logs/inputs.sha256"
failed=0
for name in "${tests[@]}"; do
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
