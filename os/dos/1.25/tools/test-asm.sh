#!/bin/bash
set -eu

script_dir=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$script_dir/../../../../.." && pwd)
if [[ -z ${ANDLANG:-} ]]; then ANDLANG="$root/andlang/target/debug/andlang"; fi
if [[ ! -x $ANDLANG ]]; then
    echo "error: AndLang compiler not executable: $ANDLANG" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"$ANDLANG" build "$script_dir/scp/asm.and" -o "$work/asm"
"$ANDLANG" build "$script_dir/scp/trans.and" -o "$work/trans"

# NASM is the independent opcode oracle: when present (locally or via
# Docker), every checked source is also assembled with NASM and the
# outputs compared byte for byte. Without NASM the hardcoded expected
# bytes below still guard the encodings.
if [[ -n ${NASM:-} && -x $NASM ]]; then
    nasm_bin="$NASM"
elif command -v nasm >/dev/null 2>&1; then
    nasm_bin=nasm
elif command -v docker >/dev/null 2>&1 && docker image inspect ubuntu:22.04 >/dev/null 2>&1; then
    nasm_bin=""
else
    nasm_bin=""
fi
nasm_check() {
    local src="$1" ours="$2" nasm_src="$3"
    if [[ -z $nasm_bin && -z ${DOCKER_NASM:-} ]]; then return 0; fi
    if [[ -n $nasm_bin ]]; then
        "$nasm_bin" -f bin -o "$work/nasm.com" "$nasm_src" 2>"$work/nasm.err" || { cat "$work/nasm.err" >&2; return 1; }
    else
        docker run --rm -v "$work":/w ubuntu:22.04 sh -c 'apt-get update -qq >/dev/null 2>&1 && apt-get install -y -qq nasm >/dev/null 2>&1 && nasm -f bin -o /w/nasm.com /w/nasm_src.asm' 2>"$work/nasm.err" || { cat "$work/nasm.err" >&2; return 1; }
    fi
    cmp "$work/nasm.com" "$ours"
}

# Assemble real Z80 source through SCP TRANS and then the ASM-compatible tool.
cat >"$work/z80.z80" <<'EOF'
START:  LD A,(HL)
        LD BC,1234H
        ADD A,B
        JR NZ,START
        RET
EOF
cp "$work/z80.z80" "$work/source.copy"
"$work/trans" "$work/z80.z80"
cmp "$work/source.copy" "$work/z80.z80"
"$work/asm" asm "$work/z80.ASM" "$work/z80.com"
printf '\212\007\271\064\022\000\350\165\367\303' >"$work/expected.com"
cmp "$work/expected.com" "$work/z80.com"

# DOS INT 21h terminate-with-return-code instruction sequence.
printf 'MOV AX,4C00H\nINT 21H\n' >"$work/exit.asm"
printf '\270\000\114\315\041' >"$work/expected-exit.com"
"$work/asm" asm "$work/exit.asm" "$work/exit.com"
cmp "$work/expected-exit.com" "$work/exit.com"
"$work/asm" disasm "$work/exit.com" 100H >"$work/listing"
grep -F 'MOV AX,19456' "$work/listing" >/dev/null
grep -F 'INT 33' "$work/listing" >/dev/null

printf 'BOGUS AX\n' >"$work/bad.asm"
if "$work/asm" asm "$work/bad.asm" "$work/bad.com" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted unsupported assembly' >&2; exit 1
fi
[[ ! -e "$work/bad.com" ]]
grep -F 'ASM: unsupported instruction' "$work/stderr" >/dev/null
printf '\270' >"$work/truncated.com"
if "$work/asm" disasm "$work/truncated.com" 100H >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted truncated machine code' >&2; exit 1
fi
grep -F 'ASM: truncated immediate instruction' "$work/stderr" >/dev/null

# SCP-style expressions and data directives share the same object stream.
cat >"$work/expr.asm" <<'EOF'
        ORG 100H
FIRST:  MOV AX,2+3*4
        DB 1,2+3,'A'
VALUE:  DW FIRST+2
        RET
EOF
"$work/asm" asm "$work/expr.asm" "$work/expr.com" "$work/expr.lst"
printf '\270\016\000\001\005\101\002\001\303' >"$work/expected-expr.com"
cmp "$work/expected-expr.com" "$work/expr.com"
grep -F 'FIRST' "$work/expr.lst" >/dev/null
grep -F 'VALUE' "$work/expr.lst" >/dev/null

# Forward/backward references must resolve independently for multiple symbols.
cat >"$work/labels.asm" <<'EOF'
START:  JMP NEXT
        NOP
NEXT:   JZ START
        RET
EOF
"$work/asm" asm "$work/labels.asm" "$work/labels.com"
printf '\353\001\220\164\373\303' >"$work/expected-labels.com"
cmp "$work/expected-labels.com" "$work/labels.com"

# Register-register XCHG: XCHG AX,r16 uses the short 90+r form;
# other register-register forms use 87 with a ModR/M byte.
printf 'XCHG AX,BX\nXCHG BX,AX\nXCHG AX,CX\nXCHG BX,CX\n' >"$work/xchg.asm"
"$work/asm" asm "$work/xchg.asm" "$work/xchg.com"
printf '\223\223\221\207\331' >"$work/expected-xchg.com"
cmp "$work/expected-xchg.com" "$work/xchg.com"
printf 'bits 16\norg 100h\nxchg ax,bx\nxchg bx,ax\nxchg ax,cx\nxchg bx,cx\n' >"$work/nasm_src.asm"
nasm_check xchg "$work/xchg.com" "$work/nasm_src.asm"

# Invalid expressions and duplicate symbols are rejected without an object.
printf 'MOV AX,1/0\n' >"$work/bad-expr.asm"
if "$work/asm" asm "$work/bad-expr.asm" "$work/bad-expr.com" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted division by zero' >&2; exit 1
fi
[[ ! -e "$work/bad-expr.com" ]]
grep -F 'ASM:' "$work/stderr" >/dev/null

# 8086 memory addressing: ModR/M base/index combinations, the BP+0
# displacement rule, and direct addresses (reference PUTADD/GRP1).
cat >"$work/mem.asm" <<'EOF'
        ORG 100H
        MOV AX,[BX]
        MOV [BX+SI+10],AX
        MOV AL,[BP]
        MOV [1234H],BL
        MOV CX,[SI-2]
EOF
"$work/asm" asm "$work/mem.asm" "$work/mem.com" "$work/mem.lst"
# MOV [1234H],BL is 88 1E 34 12: rm=6 with mod=0 is a direct address.
printf '\213\007\211@\012\212F\000\210\0364\022\213L\376' >"$work/expected-mem.com"
cmp "$work/expected-mem.com" "$work/mem.com"
grep -F '0100 8B 07' "$work/mem.lst" >/dev/null
grep -F '0102 89 40 0A' "$work/mem.lst" >/dev/null
grep -F '0105 8A 46 00' "$work/mem.lst" >/dev/null
printf 'bits 16\norg 100h\nmov ax,[bx]\nmov [bx+si+10],ax\nmov al,[bp]\nmov [1234h],bl\nmov cx,[si-2]\n' >"$work/nasm_src.asm"
nasm_check mem "$work/mem.com" "$work/nasm_src.asm"

# Segment registers, sized memory INC/DEC, register INC/DEC, shifts,
# accumulator and register-immediate ALU forms (reference GRP2, GRP8,
# GRP12, GRP7/ACCIMM).
cat >"$work/misc.asm" <<'EOF'
        MOV DS,AX
        PUSH DS
        POP ES
        INC WORD PTR [BX]
        INC BYTE PTR [BX]
        DEC AL
        ADD AX,5
        ADD BX,5
        SUB AL,1
        SHL AX,1
        ROL BYTE PTR [BX],CL
EOF
"$work/asm" asm "$work/misc.asm" "$work/misc.com"
# MOV DS,AX is 8E D8 (DS=3); PUSH DS is 1E and POP ES is 07.
printf '\216\330\036\007\377\007\376\007\376\310\203\300\005\203\303\005\054\001\321\340\322\007' >"$work/expected-misc.com"
cmp "$work/expected-misc.com" "$work/misc.com"
printf 'bits 16\norg 100h\nmov ds,ax\npush ds\npop es\ninc word [bx]\ninc byte [bx]\ndec al\nadd ax,5\nadd bx,5\nsub al,1\nshl ax,1\nrol byte [bx],cl\n' >"$work/nasm_src.asm"
nasm_check misc "$work/misc.com" "$work/nasm_src.asm"

# Conditional assembly: IF/ELSE/ENDIF with EQU constants, nested IF
# inside a skipped branch, and a false IF with no ELSE.
cat >"$work/cond.asm" <<'EOF'
VAL EQU 1
        IF VAL
        MOV AX,1
        ELSE
        MOV AX,2
        ENDIF
        IF 0
        MOV AX,3
        ENDIF
        IF 0
        MOV AX,9
        IF 1
        MOV AX,8
        ENDIF
        ELSE
        MOV AX,7
        ENDIF
        MOV AX,4
EOF
"$work/asm" asm "$work/cond.asm" "$work/cond.com"
printf '\270\001\000\270\007\000\270\004\000' >"$work/expected-cond.com"
cmp "$work/expected-cond.com" "$work/cond.com"

# Short conditional and near jumps/calls resolve against label addresses.
cat >"$work/jumps.asm" <<'EOF'
START:  NOP
        JZ START
        JMP START
        CALL START
EOF
"$work/asm" asm "$work/jumps.asm" "$work/jumps.com"
printf '\220\164\375\353\373\350\370\377' >"$work/expected-jumps.com"
cmp "$work/expected-jumps.com" "$work/jumps.com"

# DB string literals and DS zero fill share the object stream.
cat >"$work/data.asm" <<'EOF'
        DB 'AB',1
        DS 3
        RET
EOF
"$work/asm" asm "$work/data.asm" "$work/data.com"
printf 'AB\001\000\000\000\303' >"$work/expected-data.com"
cmp "$work/expected-data.com" "$work/data.com"

# Intel HEX output: exact record bytes and checksum, then a hex2bin
# round-trip back to the raw object.
"$ANDLANG" build "$script_dir/scp/hex2bin.and" -o "$work/hex2bin"
printf 'ORG 100H\nMOV AX,4C00H\nINT 21H\n' >"$work/hexsrc.asm"
"$work/asm" asm "$work/hexsrc.asm" "$work/hexsrc.hex"
printf ':05010000B8004CCD2108\n:00000001FF\n' >"$work/expected.hex"
cmp "$work/expected.hex" "$work/hexsrc.hex"
"$work/asm" asm "$work/hexsrc.asm" "$work/hexsrc.com"
"$work/hex2bin" "$work/hexsrc.hex" "$work/hexsrc-roundtrip.com"
cmp "$work/hexsrc.com" "$work/hexsrc-roundtrip.com"

# A short jump out of range and a size-less memory immediate are errors
# and produce no object file.
cat >"$work/far.asm" <<'EOF'
        JZ END
        DS 200
END:    RET
EOF
if "$work/asm" asm "$work/far.asm" "$work/far.com" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted out-of-range short jump' >&2; exit 1
fi
[[ ! -e "$work/far.com" ]]
grep -F 'ASM: short jump out of range' "$work/stderr" >/dev/null

printf 'MOV [BX],5\n' >"$work/nosize.asm"
if "$work/asm" asm "$work/nosize.asm" "$work/nosize.com" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted memory immediate without size' >&2; exit 1
fi
[[ ! -e "$work/nosize.com" ]]

# Segment-register encodings: ES=0, CS=1, SS=2, DS=3.
cat >"$work/seg.asm" <<'EOF'
        MOV DS,AX
        MOV AX,DS
        MOV ES,AX
        MOV AX,ES
        MOV AX,CS
        MOV AX,SS
        MOV SS,AX
        PUSH DS
        POP ES
        PUSH CS
        POP SS
        PUSH SS
        POP DS
EOF
"$work/asm" asm "$work/seg.asm" "$work/seg.com"
printf '\216\330\214\330\216\300\214\300\214\310\214\320\216\320\036\007\016\027\026\037' >"$work/expected-seg.com"
cmp "$work/expected-seg.com" "$work/seg.com"
printf 'bits 16\norg 100h\nmov ds,ax\nmov ax,ds\nmov es,ax\nmov ax,es\nmov ax,cs\nmov ax,ss\nmov ss,ax\npush ds\npop es\npush cs\npop ss\npush ss\npop ds\n' >"$work/nasm_src.asm"
nasm_check seg "$work/seg.com" "$work/nasm_src.asm"

# Far and near jump/call forms, including segment:offset, indirect
# far/near, and FAR/DWORD keyword forms.
cat >"$work/farforms.asm" <<'EOF'
        JMP 1000H:0
        CALL 2000H:1234H
        JMP DWORD PTR [BX]
        CALL DWORD PTR [BX]
        JMP FAR [BX]
        CALL FAR [BX]
        JMP WORD PTR [BX]
        CALL WORD PTR [BX]
        JMP FAR target
        CALL FAR target
target: RET
        JMP DWORD target
        CALL DWORD target
        JMP SHORT target
        JMP NEAR target
        CALL NEAR target
EOF
"$work/asm" asm "$work/farforms.asm" "$work/farforms.com"
printf '\352\000\000\000\020\232\064\022\000\040\377\057\377\037\377\057\377\037\377\047\377\027\352\041\001\000\000\232\041\001\000\000\303\352\041\001\000\000\232\041\001\000\000\353\364\351\361\377\350\356\377' >"$work/expected-farforms.com"
cmp "$work/expected-farforms.com" "$work/farforms.com"
printf 'bits 16\norg 100h\njmp 1000h:0\ncall 2000h:1234h\njmp dword [bx]\ncall dword [bx]\njmp far [bx]\ncall far [bx]\njmp word [bx]\ncall word [bx]\njmp far target\ncall far target\ntarget: ret\njmp dword target\ncall dword target\njmp short target\njmp near target\ncall near target\n' >"$work/nasm_src.asm"
nasm_check farforms "$work/farforms.com" "$work/nasm_src.asm"

# Forward references in memory displacements, $ and 0x literals,
# local labels scoped by their global, RETF, EVEN/ALIGN padding.
cat >"$work/fwd.asm" <<'EOF'
        ORG 100H
        MOV AX,[forward+10]
        MOV AX,[forward]
        MOV DX,forward
        JMP forward
forward:
        RET
        MOV AX,0x10
        JMP .done
        MOV AX,1
.done:
        RET
        DB 1
        EVEN
        DB 2
        MOV AX,$
        RETF
        RETF 2
EOF
"$work/asm" asm "$work/fwd.asm" "$work/fwd.com"
printf '\241\027\001\241\015\001\272\015\001\353\002\303\270\020\000\353\005\270\001\000\303\001\002\270\027\001\313\312\002\000' >"$work/expected-fwd.com"
cmp "$work/expected-fwd.com" "$work/fwd.com"

printf 'PASS: translated Z80-origin code, expressions, ORG/DB/DW, multiple labels, object/listing output, diagnostic cases, memory addressing, segment/inc/shift/ALU encodings, conditional IF/ELSE/ENDIF, jumps, DS, Intel HEX round-trip, range/size errors, segment-register encodings, far/near jump-call forms, forward displacement references, local labels, 0x literals, $ and RETF/EVEN\n'
