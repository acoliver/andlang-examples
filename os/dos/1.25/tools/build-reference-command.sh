#!/bin/bash
# Run from os/dos/1.25. The reference checkout is mounted read-only.
set -eu
source_dir=${DOS125_SRC:-$PWD/../../../../msdos-ref/v1.25/source}
[[ $(git -C "$source_dir" rev-parse HEAD) == 2d04cacc5322951f187bb17e017c12920ac8ebe2 ]]
[[ $(shasum -a 256 "$source_dir/COMMAND.ASM" | awk '{print $1}') == 9f72c977dc3a3f8d34b0ea51d91617de72a3266a5cbe9661ba86c0fc68243617 ]]
mkdir -p build/reference
docker run --rm -i --platform linux/amd64 \
    -v "${OW:-$PWD/../../../../dos-port}:/ow:ro" \
    -v "$source_dir:/src:ro" \
    -v "$PWD/build/reference:/out" -w /tmp ubuntu:22.04 bash -eu <<'EOF'
# OUT and PAUSE are instruction names in WASM. Keep the PAUSE command string.
sed -E 's/^(OUT|PAUSE):/ref_\1:/; s/(CALL|JMP)([[:space:]]+)OUT\b/\1\2ref_OUT/; s/TRANGROUP:PAUSE\b/TRANGROUP:ref_PAUSE/; /^\x1a/d' /src/COMMAND.ASM > COMMAND.ASM
/ow/binl/wasm -0 -zcm=masm -zq -fo=command.obj COMMAND.ASM
# COM mode resolves transient offsets relative to TRANGROUP, but inserts
# its 100h ORG twice. LOADCOM seeks to TRANSTART and reads into offset 100h.
/ow/binl/wlink format dos com name linked.com file command.obj option map=command.map,quiet
read -r para < <(awk '$1=="TRANGROUP" {split($2,a,":"); print a[1]}' command.map)
start=$((16#$para * 16))
dd if=linked.com bs=1 skip="$start" count=256 status=none | cmp -n 256 - /dev/zero
dd if=linked.com of=COMMAND.COM bs=1 count="$start" status=none
dd if=linked.com bs=1 skip="$((start+256))" status=none >> COMMAND.COM
test -s COMMAND.COM
grep -aq PAUSE COMMAND.COM
cp COMMAND.COM command.map /out/
sha256sum COMMAND.COM
EOF
