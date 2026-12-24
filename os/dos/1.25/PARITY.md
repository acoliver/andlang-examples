# DOS 1.25 source comparison

**Partial parity.** The guest boots its own kernel and `COMMAND.COM`, and
files written on the guest disk survive a cold boot. The source audit remains
open; the status below records the checks run for this change, not full DOS
1.25 equivalence.

## Test status

On 2026-12-24, `bash tools/check-standalone.sh` passed all 45 checks,
including `copy`, `copy-concat`, `copy-modes`, `copy-omitted`, `copy-wild`,
`copy-full`, `copy-many`, and `copy-con`. The run built the standalone media
and verified its recorded output checksums. The generated standalone
`COMMAND.COM` was 16,744 bytes, SHA-256
`f2c2073cd59de3d2277dabd91abfba1e0675a5628f82d5e4d0ee5931bc1803fa`.

`bash tools/ref125/compare.sh` also passed. It builds `COMMAND.ASM` from the
pinned MSVER source, then compares source-built and AndLang kernels on shared
FCB boundary/reopen and AH=29h fixtures. A separate disposable-disk shell
comparison ran the source-built COMMAND on the generated AndLang kernel. It
observed `ALPHA.BAK` (5 bytes) for a literal source and wildcard destination,
`JOIN.TXT` (10 bytes) and `1 File(s) copied` for a two-source `+` command, and
the first wildcard self-copy name followed by refusal and zero copies. The
reference COMMAND was 4,858 bytes, SHA-256
`96b237d0f3248fbea91189cfd6dd94e2da9236468cfdd91b7575dc606ee2e01c`.

These checks establish the listed behaviors on generated AndLang-kernel
disks. They do not establish full kernel parity or compare all COMMAND paths.

The suite uses generated media. Some tests install source-built probes
on disposable copies. The cold boot test starts with the seven-file work
disk and types the program into the guest. No test in this suite requires
a historical DOS image or a hosted DOSBox session.

Earlier runs exposed timing failures in `rndwrt`, `absolute` and `copy-wild`.
Those scripts now wait for screen output between commands. The `xfcb` probe
now checks that reopening preserves NR and RR before explicitly rewinding
for readback.

### What the suite covers

| Area | Scripts in `tools/`, named `test-*.sh` |
| --- | --- |
| Boot and loading | `image-layout`, `boot`, `startup`, `hello`, `loader`, `exe`, `tsr` |
| Kernel interfaces | `interrupts`, `absolute`, `call5`, `clockset`, `diskpt`, `drive`, `devices`, `auxprn` |
| File control blocks (FCBs) | `boundary`, `rndwrt`, `xfcb`, `mutate` |
| Disk formats and errors | `drive-geometry`, `fat-recovery`, `critical`, `crit-media`, `shell-critical` |
| COPY limits and failures | `copy-full`, `copy-many`, `copy-con` |
| Shell | `batch`, `batch-args`, `datetime`, `dir`, `dir-switches`, `type`, `copy`, `copy-concat`, `copy-modes`, `copy-omitted`, `copy-wild` |
| Guest programs | `editor`, `hex2bin-guest`, `work`, `scp-guest` |
| Host builds of `tools/scp/` | `asm`, `trans`, `hex2bin` |

The last row compiles separate host programs. It says nothing about the
guest `ASM.COM`, `TRANS.COM` or `HEX2BIN.COM`. In this list, guest `ASM`
and `TRANS` run on the small example in `work` and on the focused probes in
`scp-guest`.

### Cold boot proof

[test-work.sh](tools/test-work.sh) copies `work.img` and starts QEMU twice
on the copy with a fixed clock. It sends keystrokes and reads the screen
from video memory. It supplies neither source nor a compiled program.

The recorded run passed with a 52,201-byte `DOS125.COM` and a 16,862-byte
`COMMAND.COM`:

1. `EDLIN` wrote `PROOF.Z80`.
2. `TRANS` translated the two `LD` instructions to `MOV DL,41H` and
   `MOV CL,2`. `ASM` generated a listing and Intel HEX. `HEX2BIN` wrote
   `PROOF.COM`. The input contains no machine code or `DB` directives.
3. `PROOF` printed `A` through CALL 5, and `COPY` saved the source as `SAVED.TXT`.
4. After a cold boot, `DIR` listed 13 files, `TYPE SAVED.TXT` showed the
   source and `PROOF` ran again.

The host disk check then compared both FAT copies and checked each root
file's cluster chain. It verified the 47 source bytes, the identical copy,
the translated instructions, a nonempty listing and the eight program bytes
`B2 41 B1 02 E8 FE FE C3`. It did not compare the full translation, listing
or HEX file against the reference tools.

### Storage and COPY checks

[drive-geometry](tools/test-drive-geometry.sh) alternates writes between A:
and B: and verifies them after a cold boot. The kernel keeps separate drive
geometry for each disk. The B: tests cover 160, 360, 720, 1200 and 2880 KiB
images, plus raw sector I/O on a blank 1440 KiB disk.

[fat-recovery](tools/test-fat-recovery.sh) uses a source-built INT 13h probe
to simulate unreadable FAT sectors. The kernel tries the other copies and
then the first copy once more before calling INT 24h. Retry restarts that
sequence. The test checks file contents and matching FATs after recovery.
It does not simulate a readable FAT containing incorrect entries.

[copy-full](tools/test-copy-full.sh) checks full disks, a full directory and
protected files. Recreating a file frees the old chain in both FATs. A failed
overwrite removes the incomplete destination, including the old contents.
A failed disk-space check before an append preserves the original.
[copy-many](tools/test-copy-many.sh) compares joined bytes for 20 and 218
inputs. [copy-con](tools/test-copy-con.sh) checks typed text, CR/LF, Ctrl-Z,
ASCII and binary modes, and cancellation with Ctrl-C.

### Paths with no test

- `DIR /P` with enough files to pause
- A `/V` write whose read-back does not match
- A dirty write followed by a same-format disk swap

## Reference target

[Tim Paterson's note](../../../../msdos-ref/v1.25/Tim_Paterson_16Dec2013_email.txt)
says an OEM other than Seattle Computer Products (SCP) used only the kernel
and command processor. `IO.ASM` and the development tools were SCP's.

| Reference | Port | Scope |
| --- | --- | --- |
| [STDDOS.ASM](../../../../msdos-ref/v1.25/source/STDDOS.ASM), [MSDOS.ASM](../../../../msdos-ref/v1.25/source/MSDOS.ASM) | [kernel](src/main.and), [startup](src/kernel_startup.asm) | `MSVER` build. Some PC extensions are noted below. |
| [COMMAND.ASM](../../../../msdos-ref/v1.25/source/COMMAND.ASM) | [shell](command/src/main.and), [startup](command/src/startup.asm) | `COMMAND` has its own `MSVER` and `HIGHMEM` switches. |
| [IO.ASM](../../../../msdos-ref/v1.25/source/IO.ASM) | [boot sector](boot/boot.asm) and PC BIOS calls | SCP disk controllers and CPU cards are not supported. |
| [TRANS.ASM](../../../../msdos-ref/v1.25/source/TRANS.ASM), [ASM.ASM](../../../../msdos-ref/v1.25/source/ASM.ASM), [HEX2BIN.ASM](../../../../msdos-ref/v1.25/source/HEX2BIN.ASM) | [trans](trans/src/main.and), [asm](asm/src/main.and), [hex2bin](hex2bin/src/main.and) | Partial implementations. |

## Behaviour that follows the reference

### FCB transfers at the end of a segment

The disk transfer area (DTA) receives only whole records, as in `SETUP` and
`PARTSEG`. `fcb_fit_count` allows 65,535 bytes at DTA offset zero and
`65536 - offset` elsewhere, then divides by the record size.

| Case | Result |
| --- | --- |
| No whole record fits | Nothing moves, status 2. Sequential calls reset the cursor to record 0. Random calls set the random record (RR) to 0. |
| A record ends exactly at the segment end | It moves, status 2. |
| 512 records of 128 bytes at offset 0 | 511 move, status 2. |

EOF and disk status take precedence over the trim status. A block call that
starts with `CX=0` remains a separate case: a write with `CX=0` sets the
file length. [boundary.asm](tools/tests/boundary.asm) is the fixture for
these rules.

### Open keeps the caller's record position

`open_ent` follows the `MSVER` `DOOPEN` path. It keeps the low byte of the
current block, the next record (NR) and RR. It clears the high block byte
and sets the record size to 128. A program that reopens an FCB and wants to
start at the beginning must reset these fields itself.

### INT 24h return values

| `AL` | Action |
| --- | --- |
| 0 | Ignore |
| 1 | Retry |
| 2 | Abort |

The kernel passes region and read/write bits in `AH` and the drive in `AL`.
Its default handler returns 2. The shell installs `crit24_handler`, which
prompts through INT 10h and INT 16h so that it does not re-enter INT 21h. A
program can install its own handler.

On a write-protected floppy, [the shell test](tools/test-shell-critical.sh)
retries the failed directory write, aborts on the second prompt and runs
`DIR`. [The child probe](tools/tests/critmedia.asm) retries twice, ignores
with carry clear and aborts on another write. Interactive Ignore and nested
recovery still need separate tests.

## Remaining differences

### Disk errors and media

| Difference | How to address it |
| --- | --- |
| The PC status mapping is limited. `DI` carries the raw INT 13h status (write protect is 3). The reference's `COMMAND` expects even codes from 0 (write protect) to 12. INT 25h/26h also return BIOS codes. | Translate BIOS status to DOS codes in one place, used by `critical_error` and `abs_disk_work`. Update [critmedia.asm](tools/tests/critmedia.asm), which expects 3. |
| The shell prompt omits the error type and uses its own wording (`Critical A: Data area write`). | After mapping codes, print the reference's type, operation and drive messages. |
| Retry and ignore act on a whole multi-sector chunk. The reference resumes at the failed sector. | Transfer and report sector by sector, or use the count completed by the BIOS. Test a fault in the middle of a chunk. |
| If every FAT read fails, Ignore fails the operation rather than using stale bytes as the reference can. | Keep the failed cache unowned and test callers that issue another operation after Ignore. |
| The kernel never raises the bad-FAT flag (`AH` bit 7), although the shell has text for it. | Add the reference's `HURTFAT` check for out-of-range cluster numbers. |
| A disk change is noticed only if the media byte differs. | Use the BIOS change line and discard cached FAT and sector data. Swap two same-format disks in [test-drive.sh](tools/test-drive.sh). |

Data disks need 512-byte sectors and FATs of at most nine sectors. The only
format accepted without a BIOS parameter block is 160 KiB (one head, 40
cylinders, eight sectors). Other old formats need their own geometry tables.
The [boot sector](boot/boot.asm) matches only the eight-character name
`DOS125` and assumes the layout made by [mkboot.and](tools/mkboot.and).
Compare all eleven name bytes before supporting other disk builders.

### Devices and interrupts

`device_id` recognizes the `MSVER` names `CON`, `AUX`, `PRN`, `LST` and
`NUL`, plus the IBM names `COM1` and `LPT1`. The extra two cannot be used
as ordinary filenames. Remove them for strict `MSVER` behaviour, or keep
them as a documented PC extension.

The shell's Ctrl-C, stay-resident and INT 24h handlers each carry one
compiler-generated prologue relocation that a COM file cannot apply
(Watcom `W1019`). Each handler sets `DS=CS` before touching data, which
mitigates the fault. The warnings remain until the compiler can omit that
prologue load for tiny-model builds. [build-command.sh](tools/build-command.sh)
fails on any count other than three.

Console line editing has not been compared key by key with `BUFIN` and
`ESCTAB`. Derive input sequences from those tables and check the edited
buffer, length and printer echo.

### COPY

`BUILDNAME` substitutes a literal source into a wildcard destination before
ambiguity is decided. `copy_matches` prints each source in the `SHONAME` layout,
stops after the first self-copy, and prints the completed destination count,
including zero. A fixed destination reports one copy for a `+` list or wildcard
source rather than counting source operands. A source-built COMMAND comparison
runs literal, repeated-source, wildcard and missing-source commands on separate
disks generated with the same AndLang kernel and fixtures. The tested outcomes
and copy-count messages match. In particular, a missing literal source reports
zero copies without `File not found`; the port's earlier extra message was
removed after the differential exposed it.

| Remaining difference | Evidence needed |
| --- | --- |
| A wildcard search snapshots at most 224 root entries and does not include destinations created during the command. | Compare find-next behavior for an output pattern matching later inputs; test roots beyond the snapshot capacity. |
| `COPY CON` uses buffered keyboard input because reading `CON` through an FCB drops CR. | Test CR/LF across record boundaries in the kernel, then compare both paths. |
| A source read failure midway through an append has no regression test. | Force a read error after the first write and check the original bytes and directory entry. |

The durable QEMU checks are [test-copy-wild.sh](tools/test-copy-wild.sh) and
[test-copy-concat.sh](tools/test-copy-concat.sh). They check screen messages,
counts and destination bytes on disposable copies of the generated image.

### Batch files and the rest of the shell

| Difference | How to address it |
| --- | --- |
| A batch file is opened once. The reference reopens it for every line and prompts for the disk if it is missing. | Save the byte position in RR, reopen in `batch_line`, prompt on failure and resume without repeating a command. |
| The prompt is `A>`. `MSVER` uses `A:`. | Change `PROMPT_TAIL` and update tests that match the prompt. |
| `DIR` prints `NAME.EXT size`. The reference pads name and extension into columns. | Match `SHONAME` and the reference's size alignment. |
| `COMMAND` stays in memory whole. The reference lets a child overwrite its transient part and reloads it. | Split resident return code from reloadable commands, then test the largest fitting program. |
| The EXE loader starts the image at the exact header size. `EXELOAD` rounds the header up to a 512-byte page. | Match the rounding and size arithmetic. Extend [testexe.asm](tools/tests/testexe.asm) with an unaligned header. |

### Guest tools

The source programs named here are SCP tools. Each guest version covers a
subset of its original.

| Tool | Difference | How to address it |
| --- | --- | --- |
| `TRANS` | Buffers at most 8,191 input and 16,383 output bytes. The instruction set has not been compared family by family. | Stream input and output. Compare each `OPTAB` family, including warnings and final padding. |
| `TRANS` | Writes the exact output length. The reference pads the last record with Ctrl-Z. | Pad in `write_output` and compare whole files. |
| `ASM` | No 8087 instructions. `HEX2BIN.ASM` also uses `SEG`, `LODB` and `STOW`, which are not recognised. | Add them with expected encodings taken from `ASM.ASM`. |
| `ASM` | `ORG` and `PUT` both set one location counter. | Track logical address and output address separately. |
| `ASM` | No drive or output selection through the extension, and no symbol dump. Source is limited to 28,671 bytes and symbols to 512. Symbols past 512 are not recorded. | Follow the reference's extension fields, enlarge or stream the buffers and report symbol overflow. |
| `HEX2BIN` | The second word names the output and the third is the adjustment. The reference's second word is the adjustment, and output is always `NAME.COM`. Output positions stop at 32,766. | Restore the reference syntax and use the available segment as the limit. |

`EDLIN` is an additional AndLang editor. [test-editor.sh](tools/test-editor.sh)
checks edits and backups, a 254-character insert, exact-limit loads, and
rejection of oversized files and a short cluster chain. A failed `T` keeps
the previous text and save target. Successful transfers replace unsaved
edits without confirmation. Test existing `.BAK` collisions and replacements
that fill the buffer before relying on them.

### Utilities that are not ported

The released source has no listing for external utilities such as `FORMAT`,
`CHKDSK`, `DEBUG`, `SYS`, `DISKCOPY`, `LINK` or `BASIC`, and this port
provides none of them. Prepare disks on the host with
[mkboot.and](tools/mkboot.and) for now. Each utility would need its own
specification from documentation or observed behaviour, plus tests on
disposable disks. A kernel comparison gives no result for them.

## Kernel coverage notes

The kernel provides INT 00h, 20h through 27h and the CALL 5 entry, which
accepts functions up to 24h in `CL`. INT 21h covers character and device
I/O, drive queries, FCB operations, vectors, program segment prefix setup,
filename parsing, date, time and write verification. Functions 18h, 1Dh,
1Eh and 20h return zero in `AL`, as the reference does. FEh and FFh are
private selectors for the absolute disk entries. A zero return for an
unknown function does not show that it exists.

DOS 2.x handles, subdirectories, `EXEC` and `CONFIG.SYS` processing are not
part of 1.25.

## Recording a new result

Write the expected result from the assembly and build switches first. Build
the probe from source and use disposable media. Record inputs, clock, image
hash and observed output. For interrupts, include flags, registers, stack
and changed memory. For disk operations, cold boot and compare directory
entries, both FATs and file bytes.
