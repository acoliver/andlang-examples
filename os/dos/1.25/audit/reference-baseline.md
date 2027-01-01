# Source-built MSVER comparison baseline

## Pinned source and build

The unchanged upstream inputs are from `msdos-ref` commit
`2d04cacc5322951f187bb17e017c12920ac8ebe2`, source-tree revision
`47a0729616c1e9b5280968ca44d657d1e63a8adb`.

| Input | SHA-256 |
| --- | --- |
| `STDDOS.ASM` | `fccc3509ffac1e3bf9d363fc8b33db947fece172ebb2e69f4bcb3c2793424e9f` |
| `MSDOS.ASM` | `a89742e6549854cf64b5d8f4644f076034b7693c7051feb348d5b2d6157fa7ec` |

`STDDOS.ASM` remains on `MSVER=TRUE`, `IBM=FALSE`, and `HIGHMEM=FALSE`.
`tools/ref125/assemble.pl` verifies the pinned hashes and switches before
writing generated inputs under ignored `build/ref125/adapted`. It also verifies
the expected source syntax sites before applying its dialect lowering.

The source declares `BIOSSEG=40H` in the selected MSVER branch. Segment
`0040h` is the PC BIOS data area, so the adapter changes only the generated
copy's absolute `BIOSSEG` definition to `60H`, requiring exactly one matching
source definition. This is a harness relocation: the pinned upstream source
remains unchanged, while `boot.asm` loads `bios.asm` at `0060:0000`, matching
the generated kernel's absolute interface. The BIOS termination vector's
segment is also `0060h`. The original MSVER constant itself is `40H`, not
`60H`.

Other adapter changes are assembler-dialect only: remove the empty
`SEGBIOS SEGMENT` / `SEGBIOS ENDS` pair before its absolute declaration, rename
whole-word `IN`, `OUT`, and `FSAVE`, rename the `IRET` label and qualified
references, add explicit `WORD PTR` for the listed direct-memory operations,
remove unsupported `NEAR PTR` local-branch decoration, strip only terminal
DOS Ctrl-Z, and normalize CRLF. These preserve the original input files.

The generated raw kernel group is `DOSGROUP` at offset zero. The link map
reports `CODE` at `0000:0000` size `1581h`, `CONSTANTS` at `0000:1581` size
`4dh`, `DATA` at `0000:15ce` size `25eh`, and absolute `SEGBIOS` at `0000:0060`
size `2dh`. The generated kernel SHA-256 is
`0bb6892855e4c892144b9bb07e643f05db922f0ef26edca79adee5e6a180438f`.

## Comparison command and evidence

From `andlang-examples/os/dos/1.25`, run:

```sh
bash tools/ref125/compare.sh
```

The command builds the source-derived reference with `tools/ref125/build.sh`,
runs the shared `tools/tests/boundary.asm` fixture against that kernel in a
disposable QEMU disk, then runs `bash tools/test-boundary.sh` against the
existing port build. Each runner fails if the fixture's complete marker is
missing. The comparison script extracts and compares the real marker from
both runs, requiring the exact value:

```text
KABCDEFGHIJKL MNOPQRSTUVWXYZ0123
```

The shared fixture now starts with K07: it opens a NUL FCB twice, with a close
between opens. Each open checks that NR and all three RR bytes survive, while
OPENDEV-written fields reset (high extent byte, RECSIZ, FILSIZ and DEVID). It
also checks representative fields outside OPENDEV's write range remain
unchanged. The ordinary BND.DAT close/reopen cursor check and transfer-boundary
cases then run as before.

The compatibility defect was in the port's prior `open_device` loop, which
zeroed offsets 12 through 36 before filling selected fields. Upstream
The K07 fixture also exercises NUL sequential read/write, random read/write,
and block read/write. NUL reads report EOF without changing the DTA, DEVID, or
sequential cursor. The focused host fixture now exercises three AH=14h EOF
reads, two AH=15h writes and a subsequent EOF read on one opened FCB. Both
writes return success and advance NR; the later EOF preserves that cursor and
the guarded DTA. It requires no disk or console output and closes successfully.
Random EOF still applies FINRND's derived extent/NR cursor, and successful
random writes restore the caller's RR after the sequential device path. Block
reads report zero records at EOF, while block writes accept the requested
record count. The reference and rebuilt port both pass these assertions while
retaining the original marker,
`KABCDEFGHIJKL MNOPQRSTUVWXYZ0123`.

The host fixture also compares leading CON Ctrl-Z with NUL. The extracted
production CON path returns the Ctrl-Z byte once, clears DEVID bit 40h, and
latches the FCB at `BFh`; a repeat does not consume the sentinel input or
modify the DTA. OPENDEV on a reopened CON FCB restores `FFh`, and the next read
consumes the sentinel. NUL remains `FDh` and returns EOF without console input.
The complete parent source fails the DEVID transition assertion. This is
synthetic-host evidence, not guest execution; #80 runtime-stack verification
and C01 remain open.

The same extracted fixture checks AUX Ctrl-Z against pinned `READDEV` and
`ENDRDDEV` (`MSDOS.ASM:1817-1828`). Leading, embedded and final-slot markers
retain the marker byte; short records are zero-padded. The AUX FCB changes from
`FEh` to `BEh`, repeated EOF does not request another byte, and CLOSE/OPEN
restores `FEh` so a newly scripted byte can be consumed. The AH=27h cases check
AL/CX, cursor, DTA and guards for full and partial records. The complete parent
source leaves `FEh` set and fails assertion 228. These are scripted host
observations, not guest execution or physical UART evidence.

The CON/NUL host fixture now captures output separately from the DTA. It models
BUFIN echo as entered text (control-Z rendered `^Z`) and CR, then checks the
production READCON output: LF follows LF consumption, not CR when the pair is
split across records. A leading Ctrl-Z produces one trailing LF and repeated
EOF produces no further output. The complete c5cda5e parent source fails this
capture assertion because its CON read path omits both READCON `CALL OUT` sites.
Pinned source: `TRANBUF`/`READCON` at `MSDOS.ASM:1791-1857`, BUFIN text/CR at
`2705-2790`, Ctrl-Z echo in BUFOUT at `2992-3014`, and OUT at `3017-3040`. The focused
`test-con-buffered-host.sh` also compiles extracted production `buffered_input`
and `read_con_record` with only BIOS input/output adapters. A four-byte request
returns `ABC
` without another keyboard read, then a one-byte request consumes
and emits the buffered LF while the keyboard sentinel remains untouched. Leading
Ctrl-Z produces caret-Z, CR and LF plus a padded record. Added scripted
backspace-at-start, ordinary `AB`/backspace/`C`, and Ctrl-Z/backspace/`X`
cases check exact stored records, echo bytes, input positions and guards.
Backspace at the start emits no erase. Ordinary correction stores `AC\r` and
emits `41 42 08 20 08 43 0D 0A`; Ctrl-Z correction stores `X\r` and emits
`5E 5A 08 20 08 08 20 08 58 0D 0A`. Tab deletion checks starting columns 0,
3 and 7, a prior tab, and caret-echoed Ctrl-Z. It checks exact tab spaces,
every `08 20 08` erase triplet, stored text, final column, consumed keys and
guards. Column 0, 3 and 7 cases erase eight, five and one cells; a prior-tab
case retains the first tab and `X`. The caret-control tab cases distinguish
control width from input-byte count: Ctrl-A at column zero echoes two cells,
then a tab emits six spaces and deletion emits six erase triplets (initial
BACKUP plus five TABBAK iterations).


Ctrl-Z places the tab at column three, so it emits and erases five cells.
Assertions check exact spaces and erase bytes, stored BUFIN control bytes,
input position, record data, deferred LF and guards. Embedded Ctrl-Z remains
stored data; only leading Ctrl-Z takes READCON's `1Ah` EOF path. Pinned
`BACKSP`/`BACKUP`/`BAKTAB`/`BACKMES` (`MSDOS.ASM:2813-2874`) has `BACKUP`
decrement `DH` and `DI` then fall through to `BACKMES`; `BAKTAB` derives the
repeat count from `STARTPOS` and the preceding buffer, with the initial erase
already performed. The production fix computes the visible tab start after
scanning the prefix. The full parent at `d9d2771cd2a1d642cd12d5a5fd68873cbb99e89b`
fails the Ctrl-A tab assertion 43; updated source passes. These checks do not
establish guest execution.



The delimiter boundary cases exercise extracted `buffered_input` with one
prior-template byte remaining and with the cursor already exhausted. In the
first, ESC/T consumes the current final template byte as its suffix even
though `FINDOLD` has no later search candidate; following ESC/U copies that
same byte. In the exhausted case, ESC/W consumes `X`, typed `Y` remains input,
and subsequent ESC/U copies nothing. Exact saved lengths and bytes, BIOS echo,
keyboard consumption, cursor columns and caller/output sentinels are checked.

The focused CON AH=27h fixture also traces one edited input line `ABCD,1Ah,X`
plus CR/LF through two four-byte records at RR=127. A single `CX=2` read
returns `41 42 43 44 1A 58 0D 0A`, `AL/CX=0/2`, and RR/NR/extent `129/1/1`.
Two separate `CX=1` reads with no line-state reset return `0/1` twice and
reach the same cursor with one input fetch; the Ctrl-Z at record two's first
byte remains data. Both paths then read the fresh `Q` line as `51 0D 0A` at
RECSIZ=3, with exactly two input fetches. DEVID stays `FFh`; DTA guards and
unused bytes remain unchanged. This exercises the extracted production
READCON/TRANBUF and BLKRD/FINBLK paths against scripted input, not the source-
built reference guest.
The reference order is `ESC` reading the suffix before table dispatch
(`MSDOS.ASM:2767-2776`), followed by `COPYSTR`/`SKIPSTR` and `FINDOLD`
(`2874-2876,2939-2971`); `FINDOLD` calls `IN` before its zero/one remainder
returns. The extracted guest matches, so this adds comparison coverage without
a production edit. The evidence remains host-extracted, not guest execution or
runtime stack-fit proof; #80 guest verification still needs to connect runtime
stack fit, and C01 remains open.

The new DMA-limit comparison uses the same extracted AH=27h and CON input
routines. With `RECSIZ=4`, RR=127 and two queued lines, `0000:FFFD` trims two records
to zero before READDEV, returning `AL/CX=2/0` with zero input fetches and
resetting `RR/NR/extent` to `0/0/0`. With RR restored to 127, at `0000:FFFC` PARTSEG permits one
record, returning `2/1`, exact `AB CR LF` and `RR/NR/extent=128/0/1`; a retry
through the returned FCB at safe DMA returns `0/1`, exact `CD CR LF` and
`129/1/1`. Input fetch totals are 0, 1 and 2. The
fixture checks the byte before and after the wrapped DTA, offset zero, FCB
DEVID/RR/NR/extent, DTA contents and unused suffix. This matches
`SETUP`/`PARTSEG`'s whole-record division (`MSDOS.ASM:1471-1585`),
`BLKRD`/`FINBLK` (`1420-1451`) and `READCON`/`TRANBUF` (`1791-1857`). The
production source matches the pinned path; this is extracted-host evidence,
not a guest run or runtime stack-fit result.
The focused fixture also invokes extracted `buffered_input` with explicit
capacities 0, 1 and 3. In pinned BUFIN, `AL=0` returns before reading input
(`MSDOS.ASM:2705-2712`); positive `AL` sets `DL=AL-1`, reserving the final
buffer byte for CR (`2713-2723`). `SAVCH` compares `DH` with `DL`; at or above
the limit, `BUFFUL` sends BEL to `OUT` and loops to `GETCH` (`2748-2765`).
`ENDLIN` stores CR and echoes it after the character loop (`2778-2783`). For
capacity 3, `A B C BS D CR` yields stored `A D CR`; the rejected `C` emits
BEL, backspace emits `08 20 08`, and `D` uses the recovered slot. Six scripted
keys are consumed, output is `41 42 07 08 20 08 44 0D`, and column returns to
zero. Capacity 1 stores zero text bytes plus CR after rejecting `A`; capacity
0 leaves `A` pending and emits nothing. Guard bytes are checked around the
CON buffer and captured output. No production edit was needed: the implementation
matches the pinned capacity and full-buffer paths. This is host-extracted
coverage, not guest execution or stack-fit evidence. Physical Ctrl-F now has
scripted controls through production `buffered_input`: ordinary GETCH input is
ignored without echo, BEL, template movement, insert-mode change or cursor
movement, including at full capacity. ESC/T's literal Ctrl-F delimiter is read
by FINDOLD's direct IN call and remains distinct from GETCH filtering. Exact
stored and echoed bytes, keyboard consumption, cursor and guards are asserted
against pinned `MSDOS.ASM:2732-2735,2917-2940`.

Full-buffer ESC/E cancellation is covered separately with capacity 5, a valid `ABCD\r` template and start column 3. Insert mode fills the four text slots with `WXYZ`; ESC/E at the full boundary emits backslash, CR/LF and three spaces without BEL. Typing X after restart then ESC/U stores `XBCD\r`, showing the original template remains and insert mode was reset. The fixture checks the 15 echo bytes, 14 consumed input bytes, cancel/restart columns and guards against pinned `BUFFUL`, `KILNEW`, `PUTNEW` and `NEWLIN` (`MSDOS.ASM:2748-2765,2803-2811,2724-2731`). No source discrepancy was found. This is host-extracted evidence, not guest execution or stack-fit evidence; #80 guest verification and C01 remain open.

`MSDOS.ASM` OPENDEV instead starts at offset 13 and writes through offset 24;
this leaves NR/RR and other later FCB bytes alone. The K07 sentinels make the
previous implementation fail on NR/RR and the unchanged post-DEVID fields.
The fix narrows clearing to offsets 13 through 24, matching OPENDEV's field
range, and the generated code then explicitly supplies the same record size,
file size, date/time, and device id.

A nonzero-column comparison starts with `OLD`, types and erases `A`, and then uses ESC/J versus ESC/E. Before ESC/U in the J case, caller length is 0, byte 2 is CR, and stale `L`,`D` remain beyond the logical template. ESC/U emits no stale bytes; `NEW` is stored with length 3. ESC/E preserves `OLD`, which ESC/U echoes and returns. The J/E cases consume 10/7 keys and emit 15/15 bytes, with exact stored bytes, cursor restoration and guards. Pinned `ENDLIN`/`COPYNEW`, `KILNEW` and `REEDIT` are `MSDOS.ASM:2778-2792,2803-2811,2942-2954`. Host-extracted only; #80 guest verification must connect runtime stack fit, and C01 remains open.

Observed final comparison: the source-built reference printed
`KABCDEFGHIJKL MNOPQRSTUVWXYZ0123`; the AndLang port printed the same marker.
The comparison also requires all five AH=29h probe lines to match exactly.

## AH=29h MAKEFCB boundary observation

`tools/tests/boundary.asm` calls INT 21h AH=29h before the existing FCB
marker sequence. It checks overlong name and extension tokens, wildcard
expansion and ambiguity, AL=0Fh delimiter-skip/default-field behavior, the
returned SI location, drive/name/extension bytes, and bytes beyond the 16-byte
FCB. It also probes AL bit 0 with `.` and `/`, which are GETLET terminators
but are not members of the one-shot DELIM skip set. The fixture is shared by
the source-built MSVER and AndLang runners.

The source evidence is `msdos-ref/v1.25/source/MSDOS.ASM` lines 3189-3335.
MAKEFCB returns AL from DL (0 unambiguous, 1 ambiguous, FFh invalid drive),
updates SI to the terminator position, and writes the selected drive/name/
extension fields plus four zero bytes. GETWORD and MUSTGETWORD continue
calling GETLET after the field count reaches zero, consuming the remainder of
overlong tokens; `*` pads the current field with `?` and marks ambiguity.
MAKEFCB's one-shot DELIM skip after AL bit 0 is narrower than GETLET's field
terminators: it skips `+`, `=`, `;`, `,`, tab, or space, not `.` or `/`.

The fixture prints a shared hex probe immediately after each of five AH=29h
calls, before evaluating its assertions. Each line is the case ID, 16-bit
SI-minus-input displacement, AL, and all 16 FCB bytes. Both source-built MSVER
and AndLang guests produced these exact compact lines:

```text
L00140000414243444546474858595A00000000
W0008010041423F3F3F3F3F3F544F4F00000000
S00010002454D414E4520202054585400000000
D00010000202020202020202020202000000000
R00000000202020202020202020202000000000
```

`L` is `ABCDEFGHIJKL.XYZLONG/`: SI advances 20 bytes to `/`, AL is 0, and
the FCB contains `ABCDEFGH` / `XYZ`. `W` is `AB*.TOOL/`: SI advances 8
bytes to `/`, AL is 1, and the fields are `AB??????` / `TOO`. `S` uses AL
`0Fh` and a leading comma: SI advances one byte past the comma, AL is 0, and
the drive/name/extension defaults remain `2` / `NAME` / `EXT`. `D` starts on
`.` with AL bit 0: SI advances one byte because MAKEFCB recognizes the dot as
the name/extension separator; `R` starts on `/` with AL bit 0 and SI remains
at the slash. Both return AL 0 and blank name/extension fields. The comparison
script checks all five complete SI/AL/FCB lines in both outputs, in addition
to the existing marker. In particular, the original long-token assertion is
correct: SI points at the slash after consuming the overlong extension. The
AndLang implementation matches the source-built reference behavior.

The same fixture also checks numeric, valid and invalid drive prefixes. For
`1:FOO/`, MAKEFCB returns AL `FFh`, leaves SI at the slash (offset 5), stores
drive byte `F1h` (the source byte minus `40h`), and parses `FOO` into the name
field. The `A:FOO/` and `Z:FOO/` cases check drive bytes 1 and 26 and AL values
0 and `FFh`. It then runs all 16 combinations of AL bits 0-3 on empty input,
checking defaulted or preserved drive, name and extension bytes plus the guard
byte after the FCB. Both the source-built reference and port run this shared
fixture; a successful boundary test requires every assertion to pass.

The source was checked directly at `msdos-ref/v1.25/source/MSDOS.ASM` lines
3189-3335: GETWORD/MUSTGETWORD repeatedly call GETLET after CX reaches zero,
so overlong tokens are consumed fully; `*` fills the remainder of its field
with `?`; MAKEFCB returns AL from DL and stores SI through `SPSAVE`. The
one-shot `DELIM` set is `+`, `=`, `;`, `,`, tab, and space. Dot and slash are
GETLET terminators but are not in the one-shot skip set. The AndLang helper
`is_parse_skip_delim` has the same set.

The probes pass against both the source-built reference and the AndLang port.
The port's final VGA capture wraps probe output and can scroll startup banners
out of view, so the comparison removes whitespace before checking each full
probe record. The boundary runner retains startup-banner guards by checking
its earlier VGA poll captures; its marker assertion allows leading screen
padding while anchoring the complete marker and prompt. Final runs of
`bash tools/ref125/compare.sh` and `bash tools/check-standalone.sh` passed.
The standalone run verified its output checksums, including
`build/dos125.img` and `build/dos125.com`. The reference emitted OpenWatcom
warnings W249, W1014, and W1023; QEMU exited by the harness timeout as
expected for its idle BIOS harness. No upstream source was changed and no
historical binary was used.

## Verification limits

This is a focused FCB differential, not proof of complete DOS 1.25 parity. The
shared fixture covers the listed open/reopen cursor-preservation and FCB
transfer boundary cases; it does not exercise every kernel service, device,
disk geometry, or startup/error path. The reference harness uses adapted
assembler syntax and relocates its generated BIOS interface from the upstream
`40H` constant to `60H`; it is not an untouched stock bootable release image.

No assembler listing or QEMU monitor transcript was captured. There are no
source-symbol breakpoints, register snapshots, or data watchpoints for
`FATSIZTAB`/`DRVCNT`, and no initialized-versus-uninitialized runtime
inspection is claimed. The link map establishes raw `DOSGROUP` offsets and the
absolute `SEGBIOS` placement, but not emitted addresses for `BADINIT`,
`FATSIZTAB`, or `DRVCNT`. The marker comparison is evidence for the executed
fixture only.

## COMMAND COPY differential

Source reading and runtime comparison were kept separate. The source reading
used the unchanged `msdos-ref/v1.25/source/COMMAND.ASM`: `COPY`/`GETDEST`
(1322-1418) determines ambiguity after `BUILDNAME` (1563-1581) substitutes
question marks by byte position; `FIRSTSRC`/`COPERRJ` (1428-1461) sends a
self-copy to `COPERR` and then `ENDCOPY`; `SHONAME` (1155-1164) prints eight
name bytes, one space and three extension bytes; `CLOSEFIL` (1682-1725)
increments `FILECNT` once per completed destination. These source facts predict
that a literal `ALPHA.TXT` to `*.BAK` creates `ALPHA.BAK`, a two-source `+`
list reports one destination, and an ambiguous wildcard self-copy prints the
first source name, stops, and reports zero.

For the separate behavioral check, `tools/build-reference-command.sh` built
the MSVER `COMMAND.ASM` as a COM in `build/reference/COMMAND.COM`. It was
4,858 bytes, SHA-256
`96b237d0f3248fbea91189cfd6dd94e2da9236468cfdd91b7575dc606ee2e01c`. A
throwaway copy of generated `build/dos125.img` received that source-built COM
and the same ALPHA/BETA wildcard fixtures; the generated kernel was unchanged.
QEMU produced `ALPHA.BAK` (5 bytes, `41 4C 50 48 41`) and `JOIN.TXT` (10 bytes,
`41 4C 50 48 41 42 45 54 41 1A`). Its screen showed one copy for each
command, then `ALPHA    TXT`, `File cannot be copied onto itself`, and zero
copies for `COPY *.TXT *.TXT`. This is a focused shell comparison using the
AndLang kernel, not an independent-kernel or full-command comparison. The
one-off runner was not added to the standalone suite, and paths outside the
three commands were not compared.

The AndLang `COMMAND.COM` from the earlier focused run was 16,744 bytes,
SHA-256 `f2c2073cd59de3d2277dabd91abfba1e0675a5628f82d5e4d0ee5931bc1803fa`.
The tracked `test-copy-wild.sh` verifies source substitution, joined-output
count, first self-copy name and stop, zero-match output, destination sizes and
bytes, timestamps, directory count, and the fresh prompt on a disposable QEMU
image. `test-copy.sh` retains the binary COPY and failure checks. Both
source-built reference and port runs use the same AndLang-kernel image family;
no OEM or historical executable is used.

The durable [direct COMMAND comparison](../tools/test-command-copy-compare.sh)
builds COMMAND from the pinned MSVER source and uses `mkboot.and` to create two
disposable disks with the same generated AndLang kernel, one source-built shell
and one AndLang shell. The comparison tool and its source-build helper are
tracked. The helper verifies the original source commit and COMMAND.ASM digest,
then adapts only the generated copy for OpenWatcom. It does not use an untracked
build script, an executable, or a historical binary. The run compares literal
`COPY ALPHA.TXT LITERAL.BAK`, repeated-source
`COPY ALPHA.TXT+ALPHA.TXT REPEAT.TXT`, wildcard `COPY B*.TXT C*.BAK`, and
missing-source `COPY GONE.TXT GONE.BAK` against matching ALPHA/BETA fixtures.
It compares normalized copy-count/error messages and checks destination sizes
and bytes on both images. Both shells prompt with `A:`, which is stripped
before the messages are compared.

The fresh differential showed that the AndLang shell printed `File not found`
before `0 File(s) copied`, while the source-built shell printed only the zero
count. The port no longer emits that extra message. The direct comparison then
matched all four commands. Original `READIN` returns directly when the INT 21h
open fails (COMMAND.ASM 1608-1610), and an append is already counted by then, so
the `COPY ALPHA.TXT+NONE.TXT` assertion in `test-copy-omitted.sh` checks a count
of one without a not-found message, and that `ALPHA.TXT` is unchanged.
The independent [wildcard QEMU regression](../tools/test-copy-wild.sh) retains
assertions for command echoes, copy counts, and destination data; each command
echo is checked in its own uniquely named VGA poll capture, so later screen
scrolling cannot invalidate the assertion. This comparison does not cover all
C04 paths, disk-full behavior, source read faults, output patterns that change
the live wildcard search, or every file metadata field. Both disks use one
AndLang-kernel build, so this is not a reference-kernel comparison.

## COMMAND batch reopening comparison

`tools/test-command-batch-reopen-compare.sh` builds both the pinned source
COMMAND and the AndLang COMMAND. The shared image fixture replaces the active
`REOPEN.BAT` while it runs, advances the subsequent batch cursor past 128
bytes, and checks that both shells execute `DIR %1` as `DIR hello`. A second
fixture deletes the active batch. The reference prompts `Insert disk with
batch file` / `and strike any key when ready`; the port now waits for a key and
retries reopening rather than reading stale FCB data. The comparison confirms
both prompt lines on each shell. `tools/test-batch-reopen.sh` independently
checks replacement and `%1` expansion in the standalone suite without using
the reference build.


BUFIN prior-template validation is exercised through extracted production
`buffered_input` with BIOS adapters. A maximum capacity-8 template with seven
text bytes and CR is reused by ESC/U; missing CR, a CR one byte after the
required position, length equal to capacity, length FFh and zero length are
checked for their reuse behavior. The harness asserts exact caller bytes,
echo, keyboard consumption, final cursor and guards. Pinned `MSDOS.ASM:2711-23`
shows zero capacity returns immediately, while a prior template requires
`AL > BL` and CR at `[BX+SI]`; `DL=AL-1` reserves the CR position. Host source
coverage only, not guest execution or stack-fit evidence.

The capacity fixture also enters insert mode before copying a prior template.
A capacity-5 `ABCD\r` template with `X` inserted leaves room for only `ABC`;
ESC/S at the full line has no echo or BEL. ESC/U resets insert mode through
COPYEACH; Backspace then moves the template cursor and ESC/S copies `C`, yielding
exact `XABC\r`. At capacity 4, `XY` plus ESC/S copies exactly `A` into the last
text slot, then CR is stored in the reserved
slot. Exact echo, stored bytes, keyboard consumption, column and guards are
checked. In pinned BUFIN, SI remains the caller template while DI points to
INBUF (`MSDOS.ASM:2711-2747`); COPYEACH stops at DL and advances SI/BH per byte
copied (`2874-2897`). The complete parent source fails case 131 because its
copy source is overwritten in INBUF during insert-mode input. Production now
reads copy and delimiter-search bytes from the original caller buffer. Host
extracted only; this does not establish guest behavior or runtime stack fit.

Zero-copy mode behavior is also covered. For a full seven-byte buffer, ESC/V sets a nonzero template position, ESC/P enables insert mode, and `XABCDE` fills the text area. Zero-byte ESC/S emits no BEL; Backspace followed by ESC/U recalls `A`, producing `XABCDA\r` and proving COPYEACH cleared insert mode before stopping at capacity. With the template cursor exhausted first, zero-byte ESC/U followed by Backspace and ESC/U recalls `E`, producing `XABCDE\r`. A full-buffer ESC/V control preserves insert mode; after Backspace and ESC/U it recalls `C`, producing `XABCDC\r`. The production-extracted fixture checks exact echo, record length and bytes, 16/24/16 consumed keys, column observations and guards. Pinned `COPYONE` and `COPYLIN` enter `COPYEACH`, whose AH reset precedes capacity and template-end tests; `SKIPONE` leaves AH unchanged (`MSDOS.ASM:2874-2906`). A targeted negative mutation that omits the reset on a zero-byte copy fails case 242. Host evidence only; #80 guest verification still must connect runtime stack fit, and C01 remains open.

Template-copy bytes are checked separately from display echo. With caller
template `A<TAB><Ctrl-F>B\\r` and starting column 3, ESC/V positions at the tab;
ESC/S copies tab and Backspace erases it through BAKTAB. ESC/S recopies the tab
and copies Ctrl-F, Backspace removes Ctrl-F, and ESC/U recalls Ctrl-F and `B`.
The stored result is raw `09 06 42 0D` with length 3. BIOS output contains five
spaces, five `08 20 08` tab-erase triplets, five spaces, caret echo `5E 46`,
two `08 20 08` control-erase triplets, then `5E 46 42 0D`. Thirteen keyboard
bytes are consumed; sampled columns are 3/8/3/8/10/8/11, and caller/output/
keyboard guards are preserved. Pinned COPYEACH's LODSB/STOSB precedes BUFOUT,
BAKTAB computes erasure from STARTPOS, and BACKSP calls BACKMES again for a
control byte (`MSDOS.ASM:2813-2906,2992-3014`). This is host-extracted evidence
only. #80 guest verification still needs to connect runtime stack fit, and C01
remains open.

## COMMAND screen comparison

`tools/test-command-screen-compare.sh` types the same session into COMMAND
built from `COMMAND.ASM` and into the AndLang COMMAND, both on the AndLang
kernel, and compares the screen after every step. The sessions have 131
screens. They cover DIR, COPY, TYPE, DEL, REN, PAUSE, DATE, TIME, a batch file
with arguments, invalid drives, reloading the transient part from wrong and damaged
disks, and EXE files that are valid, truncated or too large. They also cover
`DIR /P` over five pages, a source read fault after the first write of an
append, and `COPY /V` when the disk stores a wrong byte. For the last two the
test checks the files left on both disks.

The version banner, the seconds of the running clock and the minute stamped on
the files the sessions create are masked. The January 1, 2027 run matched
on all 131 screens.

Microsoft's COMMAND prints a leading space in place of a leading zero in the
month and the hour, as in `Thu  2-29-2024` and ` 9:05`. The port prints the
same text, and `tools/test-datetime.sh` expects it.

## Write order, allocation and disk faults

`tools/ref125/compare-writes.sh` runs `tools/tests/fatorder.asm` on this kernel
and on the kernel built from `MSDOS.ASM`, each with a copy of the same 320 KB
data disk. The January 1, 2027 run matched on all 313 trace lines and on the
final data disks.

The trace records each sector write, the cluster chain after each FCB call and
the INT 24h arguments. It covers append, create, truncate, extend, delete and
disk-full cases, write faults in the FAT, directory and data areas with replies
0, 1 and 3, failed write checks with VERIFY on, read faults in the directory
and data areas, cluster links past the end of the disk, and CF and saved FLAGS
for INT 25h/26h. It also fails every read of both FATs during open, read,
create, write, close and delete, and compares the calls that follow.

It does not cover the reserved area, other disk formats or
physical drives.
