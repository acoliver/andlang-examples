#!/bin/bash
# Compile and link the two parts of COMMAND.COM. build-command.sh runs this in
# build/command with the Watcom tools on PATH; the argument is the library
# directory. Writes COMMAND.COM and command.layout.
#
# Each part is linked twice: the first link measures it, the second has the
# final sizes. The transient part starts on a 128-byte record in the file.
set -eu
lib=$1
stack=2048
flags='-0 -ox -os -ms -s -zl -zq'
wcc $flags -fo=command.obj command.c
wcc $flags -fo=resident.obj resident.c

assemble() { wasm -0 -zcm=masm -zq "${@:2}" -fo="$1.obj" "$1.asm"; }
link() {
    wlink format dos com name "$1.com" file "$2.obj,$3.obj" \
        libpath "$lib" lib clibs option start=start,map="$1.map",quiet
}
memory_end() {
    local hex
    hex=$(awk '$1 == "DGROUP" { print $3; exit }' "$1.map")
    echo $((16#$hex))
}
round() { echo $((($1 + $2 - 1) / $2 * $2)); }

assemble startup -dTRANS_SIZE=32768
link trans startup command
trans_size=$(round $(($(memory_end trans) + stack)) 16)
assemble startup -dTRANS_SIZE=$trans_size
link trans startup command
trans_len=$(round $(wc -c <trans.com) 128)
truncate -s "$trans_len" trans.com

resident() {
    assemble entry -dRES_SIZE=$1 -dTRANS_SIZE=$trans_size -dTRANS_OFF=$2 -dTRANS_LEN=$trans_len
    link res entry resident
}
resident 8192 8192
res_size=$(round $(($(memory_end res) + 1024)) 16)
image=$(wc -c <res.com)
trans_off=$(round "$image" 128)
resident "$res_size" "$trans_off"
if [ $(wc -c <res.com) -ne "$image" ]; then
    echo 'error: the resident part changed size between links' >&2
    exit 1
fi
truncate -s "$trans_off" res.com
cat res.com trans.com >COMMAND.COM
printf 'RES_SIZE=%s\nTRANS_SIZE=%s\nTRANS_OFF=%s\nTRANS_LEN=%s\n' \
    "$res_size" "$trans_size" "$trans_off" "$trans_len" >command.layout
