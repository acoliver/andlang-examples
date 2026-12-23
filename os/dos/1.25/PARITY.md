# DOS 1.25 source comparison

**Partial parity.** The [work disk](README.md#build-and-boot) boots its own
kernel and COMMAND. The recorded run created a source
file, built and executed a COM program, copied the source, then reopened
the copy and ran the program after a cold boot. The remaining comparisons
come from reading the source. Results for console changes, INT 24h and
the full standalone suite are pending.

## What survived a cold boot

[tools/test-work.sh](tools/test-work.sh) copies `build/work.img` to
`saved.img` in a fresh `build/work-test.*` directory. It starts QEMU twice
on that copy with a fixed clock. Each boot starts a new process. The
harness sends keystrokes and reads the text screen from video memory.
It supplies neither a source file nor a compiled `PROOF.COM`.

The initial directory lists seven files. EDLIN
writes `PROOF.Z80`. TRANS emits `MOV DL,41H` for `LD E,41H`. The `DB` line
already supplies the other six machine-code bytes. ASM writes the listing
and Intel HEX, and HEX2BIN creates the executable. The first run
prints `A` immediately before `A>`. COMMAND copies the source to `SAVED.TXT`.
After the restart, `TYPE SAVED.TXT` displays
the source and `PROOF` produces `AA>` again.

The [disk reader](tools/test-work.sh#L74-L105) compares both FATs and
walks the root files. It rejects duplicate names, invalid or reused
clusters and incorrect chain endings. It checks the exact 57 source bytes
including CRLFs and Ctrl-Z, the identical copy, a translated instruction,
a nonempty listing and the eight bytes `B2 41 B4 02 CD 21 CD 20`. It does
not compare the full translation, listing or HEX against the SCP sources.
This run establishes persistence for this example. It gives no result for
other programs, error recovery or later edits to the source.

## Which DOS to compare

[Tim Paterson's description of the files](../../../../msdos-ref/v1.25/Tim_Paterson_16Dec2013_email.txt)
separates the OEM kernel and command processor from Seattle Computer
Products (SCP) hardware support and development tools. The distinction
matters when deciding whether a difference belongs in the PC port.

| Reference source | Project counterpart and scope |
| --- | --- |
| [STDDOS.ASM](../../../../msdos-ref/v1.25/source/STDDOS.ASM) | Selects `MSVER`, clears `IBM`, `HIGHMEM` and `DSKTEST`, then includes `MSDOS.ASM`. Use these settings for the kernel comparison. [build.sh](build.sh) builds a fixed PC target. |
| [MSDOS.ASM](../../../../msdos-ref/v1.25/source/MSDOS.ASM) | [Kernel](src/main.and) and [entry code](src/kernel_startup.asm). Compare the caller's registers, memory and disk changes. |
| [COMMAND.ASM](../../../../msdos-ref/v1.25/source/COMMAND.ASM) | [COMMAND](command/src/main.and) and [return stub](command/src/startup.asm). Version 1.17 has its own `MSVER` and `HIGHMEM` settings. Compare shell behavior and child memory separately. |
| [IO.ASM](../../../../msdos-ref/v1.25/source/IO.ASM) | [Boot sector](boot/boot.asm) and BIOS calls in [the kernel](src/main.and) replace the SCP hardware layer. No SCP controller implementation ships on the disk. |
| [TRANS.ASM](../../../../msdos-ref/v1.25/source/TRANS.ASM), [ASM.ASM](../../../../msdos-ref/v1.25/source/ASM.ASM), [HEX2BIN.ASM](../../../../msdos-ref/v1.25/source/HEX2BIN.ASM) | [TRANS](trans/src/main.and), [ASM](asm/src/main.and) and [HEX2BIN](hex2bin/src/main.and) are guest COM programs. Each implements part of the corresponding tool. |

[EDLIN](edlin/src/main.and) is an additional AndLang program. The source
set has no EDLIN, FORMAT, CHKDSK, DEBUG or BASIC listing to port. DOS 2.x
handles, subdirectories, `EXEC` and a `CONFIG.SYS` interpreter are outside
the [1.25 dispatch table](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L349-L405)
and [shell startup](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L534-L590).
The [sample CONFIG.SYS](tools/mkboot.and#L156-L165) on the development
image has no role in loading COMMAND.

## Kernel and PC hardware

[Kernel startup](src/kernel_startup.asm) installs the CALL 5 bridge and
INT 25h/26h absolute disk entries. CALL 5 takes the function in CL through
24h inclusive. The disk entries return with `RETF`, leaving the saved
flags on the caller's stack. [The kernel](src/main.and) installs INT 00h,
20h through 24h and 27h. `setmem` and `newbase26` construct a program
segment prefix (PSP). `abort_to_shell` handles the return to the parent.

[dispatch21](src/main.and#L4165-L4395) implements character and device I/O,
drive and allocation queries, file control blocks (FCBs), vector and PSP
setup, filename parsing, date/time and write verification. The four unused
slots 18h, 1Dh, 1Eh and 20h return zero in AL in the [reference](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L398-L405).
The port falls through to zero. FEh and FFh are private selectors for the
absolute disk stubs when CS is 1000h. A zero return for another unknown
function does not mean the function exists.

### File transfers at segment boundaries

The interrupt paths stage standard and extended FCBs and use a segmented
disk transfer area (DTA). They cover search, create, open, close, rename,
delete and sequential, random and block transfers. [Block I/O](src/main.and#L4426-L4622)
moves data through a 2,048-byte buffer in pieces. AH=28h with CX=0 calls
[`fcb_write_block_eof`](src/main.and#L3458-L3563) to set the file length
at the random record position. The buffer size limits each piece rather
than the record size.

Start with transfer boundaries and disk changes. A mistake in either path
can change file data even when a program returns to the prompt. Use the
same cases for ordinary and extended FCBs.

There is a concrete difference in [SETUP/PARTSEG](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L1557-L1586).
The reference divides the remaining space by record size, then multiplies
back to whole records. At offset zero it limits a transfer that fills the
segment to 65,535 bytes before dividing. [`fcb_fit_count`](src/main.and#L2878-L2902)
starts with 65,536 bytes at offset zero. The [sequential paths](src/main.and#L2944-L3015)
can transfer a fraction of a record at the end of a segment. With a
128-byte record at `FFC0h`, the reference fits zero records. The port can
copy 64 bytes before returning status 2.

Extend [boundary.asm](tools/tests/boundary.asm) with that case, an exact
segment end and a request for 512 records of 128 bytes at offset zero.
Use one whole-record calculation in the sequential, random and block
paths. Keep an explicit zero-count write distinct from a request trimmed
to zero. Check AL, CX, random record, extent, next record and untouched
DTA bytes. For a partial final record larger than the staging buffer,
check zero padding through the end of the record, including pieces after
the first short read. Reopen the file to check what the write changed.

### Disk changes, reset and verification

The [boot sector](boot/boot.asm#L59-L100) assumes the layout produced by
[mkboot.and](tools/mkboot.and). It compares eight basename bytes in the
root. If the disk builder ever allows a second `DOS125` stem, compare all
eleven name bytes and reject the wrong extension before loading. The
[kernel data disk path](src/main.and#L1772-L1899) accepts 512-byte sectors
and FATs up to nine sectors. Its BPB-less fallback requires 40 cylinders,
one head and eight sectors per track, or 160 KiB. A double-sided 320 KiB
disk needs its own geometry and directory rules. Check a generated disk
of each layout before extending `init_drive_nobpb`.

[load_fat](src/main.and#L1989-L2097) flushes a dirty owner before switching
drives, tries alternate FAT copies on read failure and tracks the media
byte. AH=0Dh calls `flush_all_fats`, which flushes the sector buffer and
the owner of the shared `FATIMG`. [FATREAD](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L936-L966)
consults the hardware disk-change service and [WRTFATS](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L2656-L2679)
walks the drive table. Two disks can have the same media byte. A cached
FAT or pending sector can then belong to the previous disk.

Extend [the drive harness](tools/test-drive.sh) with two writable drives
and a same-format replacement. Alternate dirty writes, reset while the
other drive is selected and replace one disk. In `get_dpb`, `load_fat`
and `flush_dirty`, tie cached geometry, sectors and FAT data to the medium
that supplied them. Invalidate stale state on change and prevent writeback
to the replacement. Check both mirrors and unrelated files on every disk.
Exercise [verify_lba](src/main.and#L1649-L1726) with a readback mismatch
as well as an ordinary `COPY /V`. Toggling AH=2Eh alone cannot check it.

The [SCP I/O switches](../../../../msdos-ref/v1.25/source/IO.ASM#L1-L72)
select a CPU Support card, controller, drive configuration and optional
old-format mapping. Reproducing that machine would require a separate
backend for `INIT`, `DSKCHG`, `READ`, `WRITE`, clock and character devices,
plus a controller model and generated media for each selected geometry.
Keep those checks separate from PC BIOS behavior.

### Interrupt and device comparisons still needed

The [device table](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L3638-L3644)
uses `PRN`, `LST`, `NUL`, `AUX` and `CON` for MSVER. [device_id](src/main.and#L3664-L3696)
also reserves IBM's `COM1` and `LPT1`. That changes which names can be
ordinary files. Select the table by target or document the combined table
as a PC extension. Check open, create and search against identical names
in [devices.asm](tools/tests/devices.asm).

For INT 24h, the [COMMAND response loop](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L398-L419)
defines **0 ignore, 1 retry, 2 abort**. Compare `critical_error` with
[HARDERR/FATAL1](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L1239-L1288).
Use [crit24.asm](tools/tests/crit24.asm) and [critmedia.asm](tools/tests/critmedia.asm)
to distinguish a direct handler call from an actual disk fault. Capture
drive, operation, disk region, error, retry position and return to the
caller or shell. Check that retry resumes at the failed sector.

For console work, derive input sequences from [ESCTAB](../../../../msdos-ref/v1.25/source/MSDOS.ASM#L219-L250)
for the selected build. Compare `buffered_input`, `ctrlc`, `divov_handler`
and COMMAND's `ctrlc_restore` against `BUFIN`, `DIVOV` and `CONTC`.
Check the edited buffer and length, printer echo, batch quit and continue
responses, restored vectors and next command. These are acceptance cases,
not results for either change.

## COMMAND and child programs

[The command loop](command/src/main.and#L2732-L2818) covers the
[COMTAB](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L181-L203) names.
See the [command examples](README.md#commands-at-a) for syntax. Startup
selects `AUTOEXEC.BAT` or prompts for date and time. The port displays
`A>` where the [MSVER switch](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L21-L38)
selects `A:`. Compare prompt text under the appropriate target.

**Batch and switches.** [batch_byte](command/src/main.and#L1035-L1119)
uses one open FCB and ends the job on a failed read. [READBAT](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L709-L746)
reopens the batch file for each line and prompts for its disk. Preserve
the byte position across reopen, distinguish EOF from missing media and
check that reinsertion resumes without repeating the previous command.
[scan_dir_switches](command/src/main.and#L819-L880) scans before and after
the pattern. Use more than 23 matching rows in [test-dir-switches.sh](tools/test-dir-switches.sh)
to check the pause and continuation for `DIR *.COM /P`. Compare invalid
switches with [SWITCH](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L814-L845)
before changing the separate DIR and COPY scanners.

**COPY.** [do_copy](command/src/main.and#L2404-L2553) parses up to 16
sources and handles omitted destinations, `+`, `/A`, `/B` and `/V`.
[expand_wildcard](command/src/main.and#L1832-L1857) collects up to 224
matches. Compare fixed and wildcard destinations with [the reference copy loop](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L1327-L1559).
Use [copy-concat](tools/test-copy-concat.sh) and [copy-omitted](tools/test-copy-omitted.sh)
for self-append, empty inputs and overlapping matches. Check byte counts,
Ctrl-Z placement, timestamps and the destination after a late failure.
For larger roots, report overflow or process the remaining matches rather
than silently ending the list.

**Memory and loading.** [do_launch and load_mz](command/src/main.and#L1132-L1398)
load COM and relocated MZ programs. COMMAND sets the tail and default
FCBs, then uses AH=26h to make the child PSP. [main](command/src/main.and#L3173-L3213)
places the child above the shell and adjusts the next launch after INT 27h.
The COM check rejects sizes at or above `BYTCNT - 100h` and requires
`BYTCNT >= 1100h`. The [original COMMAND](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L1-L15)
lets a child overwrite the transient part, checksums it and reloads it if
needed. Matching its available memory requires separating resident return
code and state from reloadable command processing in [startup.asm](command/src/startup.asm)
and `main`. Check the last fitting COM, the next byte, a child overwriting
the transient area and another launch above a resident program.

[EXELOAD](../../../../msdos-ref/v1.25/source/COMMAND.ASM#L2028-L2098)
rounds the header up to a page before reading the body. `load_mz` uses
the exact paragraph offset and final byte count. Extend [testexe.asm](tools/tests/testexe.asm)
with a non-page-aligned header, high and low loads, a partial final page
and relocations across 64 KiB. Compare the relocated words, CS:IP, SS:SP,
PSP and return path before changing the offset and size calculations.

## Guest tools

[build-work.sh](tools/build-work.sh) builds the programs below from their
own directories. [test-trans.sh](tools/test-trans.sh) and [test-asm.sh](tools/test-asm.sh)
compile separate host sources in `tools/scp/`. Host output alone cannot
establish what the guest wrote to the floppy.

**TRANS.** [translate_line](trans/src/main.and) handles labels, register
and memory operands, branches, bit operations, block instructions and
warnings. `load_input` and `out_put` retain at most 8,191 and 16,383 bytes
respectively. The guest reports overflow rather than writing a truncated translation.
[TRANS.ASM](../../../../msdos-ref/v1.25/source/TRANS.ASM#L1-L115) opens the
supplied FCB through CALL 5 and pads the final output record with Ctrl-Z.
The guest defaults a bare stem to `.Z80` and writes its buffered bytes
through INT 21h. Stream records through `load_input` and `write_output`
for larger files. Compare each [OPTAB](../../../../msdos-ref/v1.25/source/TRANS.ASM#L918-L1094)
family with source-derived examples. Include conditional calls, `DJNZ`,
quoted delimiters, invalid bit numbers and unknown opcodes. Compare the
complete `.ASM`, including warnings, line endings and final padding.

**ASM.** [The guest assembler](asm/src/main.and) has two passes, labels,
expressions, data directives, conditional assembly and 8086 instruction
encoders. It writes Intel HEX and a line listing. `load_source` limits
source to 28,671 bytes and `add_sym` has 512 slots. `dispatch` assigns
both `ORG` and `PUT` to `LC`. [SCP ASM 2.44](../../../../msdos-ref/v1.25/source/ASM.ASM)
has separate object placement, SCP instruction spellings, 8087 tables,
listing controls and a symbol dump. Its [extension fields](../../../../msdos-ref/v1.25/source/ASM.ASM#L77-L114)
select drives or suppress and redirect output. The guest treats an
extension as part of the input filename.

Start with a source where `ORG` and `PUT` differ. Track the logical PC
and output address separately in `run_pass`, `dispatch` and `emit_byte`.
Add SCP forms used by [HEX2BIN.ASM](../../../../msdos-ref/v1.25/source/HEX2BIN.ASM),
including `LODB`, `STOW` and `SEG ES`, then cover the 8087 table in
`mnemonic_id` and the operand encoders. Compare object addresses, bytes,
record checksums, the whole `.PRN`, symbol output and diagnostics. Include
bad operands, branch range errors and a full symbol table. Treat each
unimplemented spelling as an error until its encoding is defined.

**HEX2BIN.** [The guest converter](hex2bin/src/main.and#L368-L514) uses
`input [output [adjustment]]`. [The reference](../../../../msdos-ref/v1.25/source/HEX2BIN.ASM#L18-L75)
reads the adjustment from the second FCB and always writes the input stem
with `.COM`. Both default to `-100h`. The guest rejects adjusted positions
outside 0 through 32,766. The reference uses the available segment size.
Both skip the type byte and do not validate record checksums. The
[reference error path](../../../../msdos-ref/v1.25/source/HEX2BIN.ASM#L146-L192)
can still write partial output.

Give the second argument its reference meaning in `main` and move any
alternate output name to an explicit extension of the syntax. Use the
available segment in `convert` and check the written count and close
status. Extend [test-hex2bin-guest.sh](tools/test-hex2bin-guest.sh) with
signed offsets, gaps, overlapping records, zero counts, Ctrl-Z, malformed
digits and the last legal address. Compare diagnostics and actual output
length even on error.

**EDLIN.** [The editor](edlin/src/main.and) adds insert, replace, list,
search, global replacement, copy, move, transfer and backup on save.
`load_file` can discard text when `insert_text` refuses a line. Propagate
that failure before allowing a save. Align the input length requested by
`insert_lines` with the size of `INBUF`. Extend [test-editor.sh](tools/test-editor.sh)
with a full buffer, existing `.BAK` and interrupted save. Reopen both
files after reboot and check which copy contains the original bytes.

## Recording further results

For each gap, write the expected result from the named assembly path and
switches first. Build the probe from source and use disposable media.
Record the inputs, clock, image identity and observed output with the
case. For interrupts, include defined flags, registers, stack and changed
memory. For disk operations, repeat the [cold boot and chain checks](tools/test-work.sh)
and compare directory metadata as well as contents. Report the OEM core,
PC-specific choices and SCP utilities separately so a successful program
run cannot stand in for a source-set comparison.
