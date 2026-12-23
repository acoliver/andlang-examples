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
"$ANDLANG" build "$script_dir/scp/trans.and" -o "$work/trans"

# Exercises representative Z80 input forms that TRANS handles: labels,
# register and indirect operands, conditional branches, comments, and EOF.
cat >"$work/sample.z80" <<'EOF'
; SCP TRANS input-style program
START:  LD A,(HL) ; fetch byte
        LD BC,1234H
        ADD A,B
        JR NZ,START
        RET
EOF
cp "$work/sample.z80" "$work/original.z80"
"$work/trans" "$work/sample.z80"
cmp "$work/original.z80" "$work/sample.z80"
printf '; SCP TRANS input-style program\r\nSTART:\tMOV\tAL,[BX] \t; fetch byte\r\nMOV\tCX,1234H\r\nADD\tAL,CH\r\nJNZ\tSTART\r\nRET\t\r\n\r\n' >"$work/expected.asm"
cmp "$work/expected.asm" "$work/sample.ASM"

# Register-pair and IX/IY operands follow TRANS.ASM's TOKTAB and
# GETID/BYTCHK: BC/DE/HL map to CX/DX/BX, B=CH, C=CL, D=DH,
# E=DL, H=BH, L=BL, (BC)/(DE) become [CX]/[DX], and (IX+d)/
# (IY+d) keep their displacement.
cat >"$work/pairs.z80" <<'EOF'
        LD HL,(1234H)
        LD (HL),DE
        LD A,(BC)
        LD (DE),A
        LD SP,(HL)
        LD (HL),BC
        ADD A,(HL)
        LD (IX+5),A
        LD A,(IY-3)
        LD (IX),B
        LD E,1
        LD D,2
        LD A,'Z'
        LD (HL),1
        LD SP,HL
        LD B,3
        LD C,4
        LD H,5
        LD L,6
        JP (HL)
        JP (IX)
        JP (IY)
EOF
cp "$work/pairs.z80" "$work/pairs-original.z80"
"$work/trans" "$work/pairs.z80"
cmp "$work/pairs-original.z80" "$work/pairs.z80"
cat >"$work/pairs-expected.asm" <<'EOF'
MOV	BX,[1234H]
MOV	[BX],DX
MOV	AL,[CX]
MOV	[DX],AL
MOV	SP,[BX]
MOV	[BX],CX
ADD	AL,[BX]
MOV	[SI+5],AL
MOV	AL,[DI-3]
MOV	[SI],CH
MOV	DL,1
MOV	DH,2
MOV	AL,'Z'
MOV	B,[BX],1
MOV	SP,BX
MOV	CH,3
MOV	CL,4
MOV	BH,5
MOV	BL,6
JMP	BX
JMP	SI
JMP	DI
EOF
sed -i.bak 's/$/\r/' "$work/pairs-expected.asm"
printf '\r\n' >>"$work/pairs-expected.asm"
rm -f "$work/pairs-expected.asm.bak"
cmp "$work/pairs-expected.asm" "$work/pairs.ASM"

# Bit operations, 16-bit INC/DEC and DAD, PUSH/POP AF, EX forms and
# block instructions follow the special handlers in TRANS.ASM.
cat >"$work/special.z80" <<'EOF'
        BIT 3,(HL)
        BIT 7,A
        BIT 0,(IX+1)
        SET 5,(HL)
        RES 2,B
        ADD HL,BC
        ADD HL,SP
        INC BC
        INC SP
        DEC DE
        PUSH AF
        POP AF
        EX AF,AF
        EX (SP),HL
        LDDR
        CPDR
EOF
cp "$work/special.z80" "$work/special-original.z80"
"$work/trans" "$work/special.z80"
cmp "$work/special-original.z80" "$work/special.z80"
cat >"$work/special-expected.asm" <<'EOF'
RCR	AH
	TEST	B,[BX],08H
	RCL	AH
RCR	AH
	TEST	AL,80H
	RCL	AH
RCR	AH
	TEST	B,[SI+1],01H
	RCL	AH
LAHF
	OR	B,[BX],20H
	SAHF
LAHF
	AND	CH,FBH
	SAHF
LAHF
	ADD	BX,CX
	RCR	SI
	SAHF
	RCL	SI
LAHF
	ADD	BX,SP
	RCR	SI
	SAHF
	RCL	SI
LAHF
	INC	CX
	SAHF
LAHF
	INC	SP
	SAHF
LAHF
	DEC	DX
	SAHF
LAHF
	XCHG	AH,AL
	PUSH	AX
	XCHG	AH,AL
POP	AX
	XCHG	AH,AL
	SAHF
LAHF
	XCHG	AX,BP
	SAHF
POP	SI
	XCHG	SI,BX
	PUSH	SI
MOV	SI,BX
	MOV	DI,DX
	REP
	MOVB
	MOV	DX,DI
	MOV	BX,SI
MOV	DI,BX
	REPNZ
	SCAB
	MOV	BX,DI
EOF
sed -i.bak 's/$/\r/' "$work/special-expected.asm"
printf '\r\n' >>"$work/special-expected.asm"
rm -f "$work/special-expected.asm.bak"
cmp "$work/special-expected.asm" "$work/special.ASM"

# Port I/O preserves DX around the (C) port transfer, and conditional
# CALL/RET and DJNZ expand with generated labels. Label numbers start
# at L0000 for every run, so they are stable across invocations.
cat >"$work/io.z80" <<'EOF'
        IN A,(C)
        IN B,(C)
        IN A,(80H)
        OUT (C),A
        OUT (C),D
        OUT (80H),A
        CALL NZ,SUB
        CALL Z,SUB
        CALL PO,SUB
        RET NZ
        RET C
        RET PO
        DJNZ LOOP
        RLA
        RLCA
        NEG
        CPL
        RL A
        RL (HL)
        INC A
        INC (HL)
        INC B
        INC C
        INC D
        INC E
        INC H
        INC L
        DEC C
        CALL NZ ,SUB
EOF
cp "$work/io.z80" "$work/io-original.z80"
"$work/trans" "$work/io.z80"
cmp "$work/io-original.z80" "$work/io.z80"
cat >"$work/io-expected.asm" <<'EOF'
MOV	DI,DX
	MOV	DL,CL
	XOR	DH,DH
	INB	DX
	MOV	DX,DI
XCHG	AX,SI
	MOV	DI,DX
	MOV	DL,CL
	XOR	DH,DH
	INB	DX
	MOV	CH,AL
	MOV	DX,DI
	XCHG	AX,SI
INB	80H
MOV	DI,DX
	MOV	DL,CL
	XOR	DH,DH
	OUTB	DX
	MOV	DX,DI
XCHG	AX,SI
	MOV	AL,DH
	MOV	DI,DX
	MOV	DL,CL
	XOR	DH,DH
	OUTB	DX
	MOV	DX,DI
	XCHG	AX,SI
OUTB	80H
JNZ	L0000
	JMP	L0001
	L0000:	CALL	SUB
	L0001:
JZ	L0002
	JMP	L0003
	L0002:	CALL	SUB
	L0003:
JPO	L0004
	JMP	L0005
	L0004:	CALL	SUB
	L0005:
	; *** WARNING: Parity flag not always same as Z80.
JNZ	L0006
	RET
	L0006:
JC	L0007
	RET
	L0007:
JPO	L0008
	RET
	L0008:
	; *** WARNING: Parity flag not always same as Z80.
DEC	CH
	; *** WARNING: DJNZ does not affect flags - DEC does.
	JNZ	LOOP
RCL	AL
ROL	AL
NEG	AL
NOT	AL
RCL	AL
RCL	B,[BX]
INC	AL
INC	B,[BX]
INC	CH
LAHF
	INC	CL
	SAHF
LAHF
	INC	DH
	SAHF
LAHF
	INC	DL
	SAHF
LAHF
	INC	BH
	SAHF
LAHF
	INC	BL
	SAHF
LAHF
	DEC	CL
	SAHF
JNZ	L0009
	JMP	L0010
	L0009:	CALL	SUB
	L0010:
EOF
sed -i.bak 's/$/\r/' "$work/io-expected.asm"
printf '\r\n' >>"$work/io-expected.asm"
rm -f "$work/io-expected.asm.bak"
cmp "$work/io-expected.asm" "$work/io.ASM"

# Directives, EXX, block direction pseudos and LD immediate-to-memory
# B, prefixes follow TRANS.ASM: DW/DB/DS/ORG/EQU/END pass through,
# EXX expands to three XCHGs, LDIR/CPIR/LDI/CPI emit UP, LDD emits
# DOWN, and LD (HL)/(1234H),imm gets B, while (IX+d) does not.
cat >"$work/direct.z80" <<'EOF'
        DW 1234H,5678H
        DB 1,2,3
        DS 10
        ORG 100H
        VAL EQU 42
        END
        EXX
        LDIR
        CPIR
        LDI
        CPI
        LDD
        LD (HL),1
        LD (1234H),1
        LD (IX+5),1
        LD A,1
        JR PO,LOOP
        JP PE,TARGET
EOF
cp "$work/direct.z80" "$work/direct-original.z80"
"$work/trans" "$work/direct.z80"
cmp "$work/direct-original.z80" "$work/direct.z80"
cat >"$work/direct-expected.asm" <<'EOF'
DW	1234H,5678H
DB	1,2,3
DS	10
ORG	100H
VAL:	EQU	42
END
XCHG	BX,[HL]
	XCHG	DX,[DE]
	XCHG	CX,[BC]
UP
UP
UP
UP
DOWN
MOV	B,[BX],1
MOV	B,[1234H],1
MOV	[SI+5],1
MOV	AL,1
JPO	LOOP
	; *** WARNING: Parity flag not always same as Z80.
JPE	TARGET
	; *** WARNING: Parity flag not always same as Z80.
EOF
sed -i.bak 's/$/\r/' "$work/direct-expected.asm"
printf '\r\n' >>"$work/direct-expected.asm"
rm -f "$work/direct-expected.asm.bak"
cmp "$work/direct-expected.asm" "$work/direct.ASM"

# TRANS prints its opcode diagnostic in the generated listing and continues.
# The original's OPERR echoes the opcode and its operands before the
# diagnostic line; a single operand is echoed without a comma.
cat >"$work/bad.z80" <<'EOF'
        LD A,1
        BOGUS A
        RET
EOF
"$work/trans" "$work/bad.z80" >"$work/stdout"
grep -F '*** Opcode Error ' "$work/bad.ASM" >/dev/null
grep -F 'TRANS: wrote ' "$work/stdout" >/dev/null
cat >"$work/bad2.z80" <<'EOF'
        BOGUS A,1
        RET
EOF
"$work/trans" "$work/bad2.z80" >"$work/stdout"
printf 'BOGUS\tA,1\r\n*** Opcode Error \r\nRET\t\r\n\r\n' >"$work/bad2-expected.asm"
cmp "$work/bad2-expected.asm" "$work/bad2.ASM"

# Missing input is a process error and must not create the derived output.
if "$work/trans" "$work/missing.z80" >"$work/stdout" 2>"$work/stderr"; then
    echo 'error: accepted a missing input file' >&2
    exit 1
fi
[[ ! -e $work/missing.ASM ]]
grep -F 'TRANS: cannot read input:' "$work/stderr" >/dev/null

printf 'PASS: TRANS file workflow, register pairs, IX/IY, bit ops, port I/O, conditional CALL/RET, DJNZ, block ops, accumulator ops, directives, EXX, UP/DOWN, LD B, prefixes, parity warnings, source preservation, opcode diagnostics, and missing-input handling\n'
