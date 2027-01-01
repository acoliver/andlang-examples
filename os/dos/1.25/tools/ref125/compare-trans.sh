#!/bin/bash
# Run TRANS assembled from Microsoft's TRANS.ASM and the AndLang TRANS on the
# same kernel and inputs, then compare every output file in full, including
# the Ctrl-Z bytes that fill the last record.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(cd ../../../.. && pwd)
ref_source=${DOS125_SRC:-$root/msdos-ref/v1.25/source}
[[ $(shasum -a 256 "$ref_source/TRANS.ASM" | awk '{print $1}') == 669e3181cf17c9be7120942f005bfdc094ee45b2ddcde5dd7489c7b51801bc5c ]]
[[ -n ${SKIP_BUILD:-} ]] || sh build.sh
bash trans/build.sh
if [[ -z "${ANDLANG:-}" ]]; then
    ANDLANG=andlang
    [[ ! -x "$root/andlang/target/debug/andlang" ]] || ANDLANG=$root/andlang/target/debug/andlang
fi
export ANDLANG_STD_DIR=${ANDLANG_STD_DIR:-$root/andlang/stage0/std}
export ANDLANG_RUNTIME_DIR=${ANDLANG_RUNTIME_DIR:-$root/andlang/stage0/runtime}
export ANDLANG_CACHE_DIR=${ANDLANG_CACHE_DIR:-$PWD/build/andlang-cache}
out=$PWD/build/compare-trans
rm -rf "$out"
mkdir -p "$out"
perl tools/ref125/trans2nasm.pl "$ref_source/TRANS.ASM" >"$out/reference.nasm"
# TRANS.ASM reserves 50 bytes of stack just above its output FCB. A hardware
# interrupt under QEMU's BIOS takes 62, so it can overwrite the FCB and damage
# the output disk. Move only the stack, into free memory above the program.
sed -i.bak 's/^L_STACK equ \$$/L_STACK equ 4000H/' "$out/reference.nasm"
grep -qx 'L_STACK equ 4000H' "$out/reference.nasm"
docker run --rm --platform linux/amd64 -v "$out:/w" -w /w qemutest:x86 \
    nasm -f bin -w-all -o reference.com reference.nasm
cp build/trans/TRANS.COM "$out/port.com"
"$ANDLANG" run tools/mkboot.and build/dos125.com build/boot.bin "$out/boot.img" build/command/COMMAND.COM

docker run --rm -i --platform linux/amd64 -v "$PWD/tools:/tools:ro" -v "$out:/results" \
    -w /results qemutest:x86 bash -euo pipefail <<'EOF'
. /tools/tests/copy-lib.sh
disk() { perl /tools/tests/fatdisk.pl "$@"; }
nasm -f bin -DSPT=18 -DHEADS=2 -DTOTAL=2880 -DSPC=1 -DFATSIZ=9 -DROOT=512 -DMEDIA=0xF0 \
    -o inputs.img /tools/tests/blankfat.asm
: >RUN.BAT
input() { # name; the text is on stdin
    sed 's/$/\r/' >"$1.Z80"
    disk add inputs.img "$1.Z80" "$1.Z80"
    printf 'TRANS B:%s.Z80\r\n' "$1" >>RUN.BAT
}
# Output lengths on both sides of a record boundary.
for n in {110..130}; do printf ';%*s\n' "$n" '' | tr ' ' x | input "L$n"; done
input EMPTY </dev/null
for ((i = 0; i < 60; i++)); do echo "L$i:  LD A,(HL) ; line $i"; done | input LONG
input MIXED <<'Z80'
; comment
START:  LD A,(HL) ; fetch byte
        LD BC,1234H
        ADD A,B
        JR NZ,START
        PUSH AF
        POP AF
        LDIR
        DJNZ START
        BOG A
        RET
Z80
input OPS <<'Z80'
        ADD A,B
        ADD HL,BC
        ADD HL,SP
        ADD 5
        ADC A,(HL)
        ADC HL,DE
        AND 0FH
        AND A,C
        CP B
        CPL
        CPIR
        CPDR
        CCF
        DAA
        DI
        EI
        EX AF,AF'
        EX DE,HL
        EX (SP),HL
        EX (SP),IX
        EXX
        HALT
        INC A
        INC (HL)
        INC BC
        INC IX
        DEC SP
        DEC (IY+2)
        LDIR
        LDDR
        NEG
        OR (HL)
        POP BC
        POP AF
        PUSH IX
        PUSH AF
        RLA
        RRA
        RLCA
        RRCA
        RL C
        RR (HL)
        RLC D
        RRC (IX+1)
        SLA A
        SRA B
        SRL H
        RETI
        RETN
        RST 8
        SCF
        SUB 3
        SBC A,1
        SBC HL,DE
        XOR A
Z80
input LOADS <<'Z80'
        LD A,(BC)
        LD A,(DE)
        LD (BC),A
        LD (DE),A
        LD A,(1234H)
        LD (1234H),A
        LD (HL),1
        LD (HL),B
        LD (IX+5),1
        LD (IY-3),A
        LD A,(IX+5)
        LD IX,1234H
        LD IX,(1234H)
        LD SP,IY
        LD SP,HL
        LD HL,(TABLE+2)
        LD A,'Z'
        LD A,';'
        LD E,L
        LD A
        LD  B , C ; spaces
        ld a,(hl) ; lower case
        LD A,X{1}_@
Z80
input FLOW <<'Z80'
        JP START
        JP (HL)
        JP (IX)
        JP NZ,A1
        JP Z,A1
        JP NC,A1
        JP C,A1
        JP PO,A1
        JP PE,A1
        JP P,A1
        JP M,A1
        JR C,A1
        JR A1
        DJNZ A1
        CALL SUB
        CALL NZ,SUB
        CALL C,SUB ; comment
        CALL PO,SUB
        CALL P,SUB
        CALL M,SUB
        CALL NC,SUB
        CALL Z,SUB
        CALL PE,SUB
        CALL NZ,SUB
        CALL NZ,SUB
        CALL NZ,SUB
        RET
        RET NZ
        RET C
        RET PE
Z80
input PORTS <<'Z80'
        IN A,(C)
        IN A,(80H)
        IN B,(C)
        IN C,(80H)
        OUT (C),A
        OUT (80H),A
        OUT (C),D
        OUT (80H),5
Z80
{
    for op in BIT SET RES; do
        for bit in {0..8}; do printf '        %s %d,(HL)\n        %s %d,A\n' $op $bit $op $bit; done
        printf '        %s 1,(IX+2)\n        %s N,B\n        %s 12,B\n' $op $op $op
    done
} | input BITS
input TEXT <<'Z80'
NAME    EQU 42
LABEL
COLON:
  INNER: LD A,B
  ONE: TWO: XOR A
        ORG 100H
        DB 1,2,3,'A,B',4
        DB 'A;B',0 ; text
        DB (HL)
        DW NAME,LABEL,COLON
        DM 'it''s'
        DS 10
        IF NAME
        ; indented comment

        LD A,1
        *bad character
        NOP
        END
        LDI
        IM 1
        QQ A,B
        1AB C
mixedCase: ld a,b
Z80
printf '\tLD\tA,B\n\tLD\tC,D\n' >NOCR.Z80
disk add inputs.img NOCR.Z80 NOCR.Z80
printf 'TRANS B:NOCR.Z80\r\n' >>RUN.BAT
printf '\tLD\tA,B\r\n\032\tLD\tC,D\r\n' >CTRLZ.Z80
disk add inputs.img CTRLZ.Z80 CTRLZ.Z80
printf 'TRANS B:CTRLZ.Z80\r\n' >>RUN.BAT
for ((i = 0; i < 900; i++)); do echo "        LD (IX+$i),1 ; $i"; done | input BIG
printf 'PAUSE\r\n' >>RUN.BAT
disk add inputs.img RUN.BAT RUN.BAT

translate() {
    type_keys b:run; enter
    WAIT_POLLS=900 wait_text 'Strike a key'
}
for tag in reference port; do
    cp boot.img "$tag.img"
    fat "$tag.img" put TRANS.COM "$tag.com"
    cp inputs.img "$tag-b.img"
    export QEMU_EXTRA="-drive file=$tag-b.img,if=floppy,index=1,format=raw"
    session "$tag.img" translate
    cp screen.txt "$tag-screen.txt"
    disk fats "$tag-b.img"
    disk list "$tag-b.img" >"$tag.list"
    awk '$3 == "ASM" {print $2, $4}' "$tag.list" >"$tag.sizes"
done
inputs=$(grep -c '^TRANS' RUN.BAT)
[[ $(wc -l <reference.sizes) -eq $inputs ]] || { cat reference-screen.txt reference.sizes; die "the reference did not write $inputs files"; }
diff -u reference-screen.txt port-screen.txt
diff -u reference.sizes port.sizes || true
diff -u reference.list port.list >list.diff || {
    cut -c1-400 list.diff | head -60
    die 'TRANS output differs'
}
echo "PASS: TRANS writes the same $inputs files as TRANS.ASM, byte for byte"
EOF
