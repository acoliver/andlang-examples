#!/bin/bash
# Durable QEMU regression for extended FCB staging, attributes, search output,
# sequential I/O, deletion, and the caller's post-result guard byte.
set -eu
cd "$(dirname "$0")/.."
image=build/dos125.img
[[ -f "$image" ]] || { echo 'error: build/dos125.img missing; run sh build.sh first' >&2; exit 1; }
mkdir -p build/xfcb-test

docker run --rm -i --platform linux/amd64 \
    -v "$PWD/$image:/source.img:ro" -v "$PWD/build/xfcb-test:/out" \
    -w /out qemutest:x86 bash -eu <<'EOF'
cat >XFCB.ASM <<'ASM'
bits 16
org 100h
start:
    mov dx, msg
    mov ah, 09h
    int 21h
    ; Extended create with hidden attribute, then write one record.
    mov byte [stage], '1'
    mov dx, extfcb
    mov ah, 16h
    int 21h
    cmp al, 0
    jne fail
    mov byte [stage], '2'
    mov byte [payload], 'Z'
    mov dx, payload
    mov ah, 1Ah
    int 21h
    mov dx, extfcb
    mov ah, 15h
    int 21h
    cmp al, 0
    jne fail
    mov byte [stage], '3'
    mov dx, extfcb
    mov ah, 10h
    int 21h
    cmp al, 0
    jne fail
    mov byte [stage], '4'
    ; DOOPEN preserves caller-owned NR and RR, even on extended FCBs.
    mov word [extfcb+7+33], 1234h
    mov dx, extfcb
    mov ah, 0Fh
    int 21h
    cmp al, 0
    jne fail
    cmp byte [extfcb+7+32], 1
    jne fail
    cmp word [extfcb+7+33], 1234h
    jne fail
    mov byte [stage], '5'
    mov byte [extfcb+7+32], 0
    mov byte [payload], 0
    mov dx, payload
    mov ah, 1Ah
    int 21h
    mov dx, extfcb
    mov ah, 14h
    int 21h
    cmp al, 0
    jne fail
    cmp byte [payload], 'Z'
    jne fail
    ; Extended search must return FF + 6-byte header + normal 33-byte DTA.
    mov byte [extfcb+7+16], 0
    mov byte [extfcb+7+17], 0
    mov byte [extfcb+7+18], 0
    mov byte [extfcb+7+19], 0
    mov dx, dta
    mov ah, 1Ah
    int 21h
    ; Invalid extended drive bytes fail without indexing a drive table.
    mov byte [extfcb+7], 5
    mov dx, extfcb
    mov ah, 11h
    int 21h
    cmp al, 0FFh
    jne fail
    mov byte [extfcb+7], 0
    ; A normal-attribute query must not see the hidden file.
    mov byte [extfcb+6], 0
    mov dx, extfcb
    mov ah, 11h
    int 21h
    cmp al, 0FFh
    jne fail
    mov byte [extfcb+6], 2
    mov dx, extfcb
    mov ah, 11h
    int 21h
    cmp al, 0
    jne fail
    cmp byte [dta], 0FFh
    jne fail
    cmp byte [dta+6], 2
    jne fail
    cmp byte [dta+7], 1
    jne fail
    cmp byte [dta+8], 'H'
    jne fail
    cmp byte [dta+40], 0A5h
    jne fail
    cmp byte [extfcb+44], 0A5h
    jne fail
    mov dx, extfcb
    mov ah, 12h
    int 21h
    cmp al, 0FFh
    jne fail
    ; Rename an extended FCB, then delete the renamed hidden file.
    mov byte [stage], '6'
    push ds
    pop es
    mov byte [extfcb+23], 0
    mov si, newname
    mov di, extfcb+24
    mov cx, 11
    rep movsb
    mov dx, extfcb
    mov ah, 17h
    int 21h
    cmp al, 0
    jne fail
    mov si, newname
    mov di, extfcb+8
    mov cx, 11
    rep movsb
    mov dx, extfcb
    mov ah, 13h
    int 21h
    cmp al, 0
    jne fail
    mov dx, normalfcb
    mov ah, 16h
    int 21h
    cmp al, 0
    jne fail
    mov dx, normalfcb
    mov ah, 10h
    int 21h
    cmp al, 0
    jne fail
    mov dx, systemfcb
    mov ah, 16h
    int 21h
    cmp al, 0
    jne fail
    mov dx, systemfcb
    mov ah, 10h
    int 21h
    cmp al, 0
    jne fail
    mov dx, pass
    mov ah, 09h
    int 21h
    int 20h
fail:
    mov dl, [stage]
    mov ah, 02h
    int 21h
    mov dx, bad
    mov ah, 09h
    int 21h
    int 20h
stage db '0'
msg db 'XFCB-RUN$'
pass db 'XFCB-PASS$'
bad db 'XFCB-FAIL$'
extfcb db 0FFh,0,0,0,0,0,2,0
       db 'HIDDEN  DAT'
       times 25 db 0
       db 0A5h
normalfcb db 0,'NORMAL  DAT'
       times 25 db 0
systemfcb db 0FFh,0,0,0,0,0,4,0
       db 'SYSTEM  DAT'
       times 25 db 0
newname db 'RENAMED DAT'
payload times 128 db 0
       db 0A5h
dta times 41 db 0A5h
ASM
nasm -f bin -o XFCB.COM XFCB.ASM
cp /source.img test.img
rm -f date-*.bin time-*.bin screen.bin screen.txt
size=$(wc -c <XFCB.COM)
((size <= 1024))
# Clusters 80 and 81 are free. Terminate cluster 80 in both FATs.
for base in 512 5120; do
    printf '\xff\x0f' | dd of=test.img bs=1 seek=$((base+80*3/2)) conv=notrunc status=none
done
dd if=XFCB.COM of=test.img bs=512 seek=189 conv=notrunc status=none
printf 'XFCB    COM\x20' | dd of=test.img bs=1 seek=$((19*512+160)) conv=notrunc status=none
# Clear metadata and set first cluster=80, size=COM length.
printf '\0%.0s' {1..14} | dd of=test.img bs=1 seek=$((19*512+160+12)) conv=notrunc status=none
printf '\x50\x00' | dd of=test.img bs=1 seek=$((19*512+160+26)) conv=notrunc status=none
printf "$(printf '\\x%02x\\x%02x' $((size & 255)) $((size >> 8)))" | dd of=test.img bs=1 seek=$((19*512+160+28)) conv=notrunc status=none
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
    for key in x f c b ret; do echo "sendkey $key"; sleep .2; done
    sleep 2
    echo 'pmemsave 0xb8000 4000 screen.bin'
    echo quit
} | timeout 30 qemu-system-i386 -m 4 -nic none -boot a -no-reboot -display none \
    -drive file=test.img,if=floppy,format=raw -monitor stdio >monitor.log
od -An -v -tu1 screen.bin | awk '{for(i=1;i<=NF;i+=2){printf "%c",$i?$i:32;if(++n%80==0)print ""}}' | sed 's/ *$//' >screen.txt
cat screen.txt
grep -Fq 'XFCB-PASS' screen.txt || { echo 'extended FCB fixture did not pass' >&2; grep -Fq 'XFCB-FAIL' screen.txt && exit 1; exit 1; }
# The ordinary create reuses the just-deleted directory slot. Verify its
# name and the reference's zero default attribute directly on disk.
name=$(dd if=test.img bs=1 skip=$((19*512+192)) count=11 status=none)
[[ $name == 'NORMAL  DAT' ]] || { echo "reused directory entry is '$name', expected NORMAL  DAT" >&2; exit 1; }
read -r normal_attr < <(od -An -tu1 -j$((19*512+192+11)) -N1 test.img)
[[ $normal_attr == 0 ]] || { echo "ordinary create attribute is $normal_attr, expected 0" >&2; exit 1; }
read -r system_attr < <(od -An -tu1 -j$((19*512+224+11)) -N1 test.img)
[[ $system_attr == 4 ]] || { echo "extended system create attribute is $system_attr, expected 4" >&2; exit 1; }
echo 'PASS: extended hidden/system create, open/read/write/close, first/next search, rename/delete, 40-byte result guard; ordinary create attribute 00h'
EOF
