## Kernel load address and memory (#100)

The boot sector moves its engine to C000h before reading the kernel at
0060:0000. [The staging test](../tools/test-boot-limit.sh) boots a kernel
padded to 46 clusters and checks that a loop in its FAT chain stops in the
engine before cluster 47 can overwrite it. [The track-end test](../tools/test-boot-track.sh)
keeps its INT 13h hook at 0500h, between the BIOS data area and the kernel.
[The memory comparison](../PARITY.md#command-memory) separates the resident
allocation from the largest executable the loader accepted.

## AH=28h CON DMA-boundary comparison

The focused NUL/CON/AUX/PRN host fixture now covers CON output at the segment boundary. Pinned `MSDOS.ASM` sends AH=28h through `BLKWRT`/`STORE`/`FINBLK` and `SETUP`/`PARTSEG` (`1425-1590`); `WRTCON` calls `OUT`, and `TAB` expands through the next eight-column stop (`2011-2045,3017-3110`). With `RECSIZ=4`, RR 127 and PFLAG enabled, `FFFDh`/CX=2 returns AL/CX 2/0 without changing display, printer or column; `FFFCh` transfers exactly `ABCD`, returning 2/1 at RR 128. The returned FCB retries one record at `7000h`; a leading TAB from column 9 emits seven spaces followed by `ZCD`, and both display and printer captures are exact. The fixture checks cursor/status/extent, DMA guards including offset zero, and no unrelated disk/FAT/directory/AUX I/O. This is extracted host evidence with BIOS and segmented-memory adapters, not guest execution or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

The two-pass CRLF source-line driver compares guest `INB`, `INW`, `OUTB` and
`OUTW` immediate and DX forms with the pinned `GRP4`/`PUTBYT` paths
(`ASM.ASM:1779-1800,1617-1660`). Immediate ports accept -256 through 255.
Known 256, 257 and -257 report `Value out of range` and retain only their
E4/E5 opcode; a forward port resolving to 257 retains its low byte and reports
`Value out of range (forward)` in pass two. An unresolved `MISSING+3` emits
a zero immediate and reports `Undefined symbol`; pinned `FIXUP` clears the
symbol and addend (`ASM.ASM:2391-2430`). The fixture also checks all four DX
bytes (EC/ED/EE/EF), invalid register and memory operands, exact source
locations, and the following `NEXT` label at 02CBH. This is extracted guest
source on the host, not ASM.COM execution; link and runtime stack fit remain
open.

The two-pass CRLF source-line driver also compares DB and DM byte-range
handling with pinned `GRP23`, `PUTBYT` and `ERROR` (`ASM.ASM:224-225,
1617-1660,2263-2288`). `PUTBYT` distinguishes defined values from deferred
fixups. When `DLABEL` is zero, a byte value outside -256..255 jumps through
`ERROR` to `ENDLIN` before `PUTBW` and `OBJBT`, so no byte is written and the
rest of that source line is skipped. With a forward `DLABEL`, the fixup path
stores the low byte and continues; pass two reports `Value out of range
(forward)`. `GRP23` marks only the final DM byte before that path. The guest
now stops a known invalid DB or DM field without emitting it, while retaining
forward low-byte fixups, following fields and DM's marker-before-addition
behavior. The CRLF fixtures check valid -256, -1, 0 and 255 boundaries, known
`DB 17,256,34` stopping after `11`, forward DB and DM values, exact bytes,
both-pass diagnostics, locations and following labels. Existing unresolved
operand cases still verify zeroed fields. These are host-extracted
guest-source checks, not ASM.COM execution.
MOV byte-immediate handling follows the pinned `GRP1`/`PUTBYT` path (`ASM.ASM:1505-1525,1617-1660`): known values outside -256..255 branch to `ERROR` before the immediate byte is written, leaving the opcode and, for memory forms, the ModR/M and displacement, then ending the source line. `FIXUP` clears an unresolved value and its addend at `ASM.ASM:2391-2406`; `DEFBYT` checks resolved byte fixups against the same -256..255 range at 2407-2430. A deferred forward value stores its low byte and reports `Value out of range (forward)` in pass two; unresolved values clear the fixup byte, including a literal addend. The guest uses that behavior for byte-register and byte-memory MOV immediates. Its CRLF two-pass fixture checks exact bytes, locations and following labels for -256, 255, known 256 and -257, forward 257, unresolved `MISSING+3`, and word-immediate controls. The complete parent guest source failed this regression in pass one with zero range errors; the fixed guest reports three. This is extracted host-source evidence, not ASM.COM execution.


## ESC source comparison

The pinned `ASM.ASM` GRP19 block at lines 2178-2233 checks selector kind,
`DLABEL` resolution and the 0..63 range before emitting `D8h | selector>>3`.
It parses operand two only after that emission. A memory operand reaches
`PUTADD`; an immediate requires `DLABEL` clear and a value below 8, then sets
ModR/M mode 11. A register operand is rejected. The guest ESC handler uses the
same operand classes and diagnostic categories, and avoids adding a second
undefined-symbol diagnostic after expression parsing already reported one.

The two-pass CRLF host driver checks selector and immediate endpoints, prior
EQU values, forward and missing selectors, a missing second immediate, -1/64
and 8 overflows, register rejection, indexed/BP memory, forward indexed
displacement, retained bytes, next-label addresses and exact diagnostics. It
asserts each missing selector/immediate emits one undefined-symbol diagnostic
per pass and each forward selector/immediate label reports on its own source
line. Running the expanded driver against the full parent guest source fails at
the missing-selector count: the parent emits two diagnostics where GRP19 has
one `ERROR` path. This is extracted guest-source evidence only, not a linked
ASM.COM test.

# DOS 1.25 source audit

The guest ASM source-line driver now checks location-counter and quoted-data
expressions against SCP ASM 2.44 at the pinned Microsoft/MS-DOS commit
`2d04cacc5322951f187bb17e017c12920ac8ebe2`. `DOLLAR` returns `OLDPC`, set at
the beginning of `ASMLIN` (ASM.ASM:772-775 and 1233-1237), so `$` resolves to
the source-line start. `EXPRESSION`, `TERM` and `FACTOR` give multiplication
and division precedence over addition and subtraction, with left-to-right
evaluation at each level. A unary sign is accepted at the start of an
expression, including a parenthesized expression, but not after a binary
operator or `*`/`/` (ASM.ASM:525-628). The guest now rejects `2*-3`, which its
parent accepted, and retains the established numeric and `OFFSET` extensions.
The two-pass CRLF fixture checks exact bytes for precedence, grouping, integer
division and unary input, plus both exact `Syntax error` diagnostics, output
byte and location for the invalid form. `PLSMNS` stores a leading sign in CL;
`OPERATE` calls `TERM` before negating BX (ASM.ASM:525-627). The guest applies
the sign to the completed first term: `-1/256` is 0, while `(-1)/256` is 255
under unsigned 16-bit division. Exact DW bytes and source-line locations also
cover `-7/2` (FFFDH), `(-7)/2` (7FFCH) and left-associative `8/2/2` (2).
The pinned `TERM` checks a zero divisor after rejecting non-constant factors,
sets error 29H and jumps through `ERR2` to `ERROR` and `ENDLIN`
(ASM.ASM:585-604, 647; `ERROR` at 224). `GRP23` calls `VAL1` for each field
and saves completed comma-separated fields before parsing the next
(ASM.ASM:2263-2280). A zero divisor abandons the rest of the source line:
previously emitted bytes remain, the failing field and later fields on that
line are skipped, and the next line uses the retained location counter. The
guest reports `Divide by zero` and follows that recovery behavior. An
unresolved divisor remains an undefined-symbol case and does not add a
divide-by-zero diagnostic. The two-pass CRLF fixture checks first-field DB
and later-field DW failures, prior output, following labels, valid next-line
bytes, exact diagnostics and locations. These are extracted guest-source
checks, not ASM.COM execution. Its
string-factor path distinguishes single-character factors from data strings
and rejects signed string factors (ASM.ASM:683-732). In data directives, a quoted DB, DW or DM item can adjust
its final character: `DB "AB"+1` emits `41 43`, `DW` emits `41 00 43 00`, and
`DM` emits `41 C3`. Character adjustments retain their full 16-bit result
until the selected data width is applied. DB and DM accept only values whose
high byte is `00` or `FF`, so values from -256 through 255 fit; DW emits the
full word low byte first. Empty and unterminated strings report `Zero-length string illegal` and
`End of string not found`; doubled delimiters become literal quote bytes, and
commas inside quotes remain data. The two-pass CRLF host fixture checks these
rules and a raw oversized DB constant, with exact bytes, listing locations and
diagnostics, alongside quoted separators and mixed items. It checks the Intel HEX checksum as well.
This does not execute ASM.COM.

The numeric-token check follows the pinned `ASM.ASM` GETSY/READID/DEC/HEX
routes at lines 779-890. The original decimal, H-suffixed hexadecimal and
B-suffixed binary accumulators operate in 16-bit registers, so overflow wraps
modulo 65536. The guest retains its `0x` hexadecimal extension, but now
consumes and validates the complete alphanumeric token. Bare `0x` and invalid
characters beyond the former 15-character capture are rejected. The full
source-line host driver covers long leading-zero and nonzero literals, both
hexadecimal spellings, binary, exact bytes and source-line locations in both
passes. In the pinned source, GETSY selects DEC or HEX after READID
(ASM.ASM:779-890); invalid decimal digits jump to ERROR from DEC, and invalid
hex digits reach ERR4 then ERROR. ERROR transfers to ENDLIN (ASM.ASM:224).
GRP23 invokes VAL1, saves each completed comma-separated field with SAVDAT,
and repeats only when the delimiter was a comma (ASM.ASM:2263-2288). This
means earlier fields survive, the failing field and later fields on the line
are skipped, and the next line continues from the retained location counter.
The source does not print the port's literal `Bad number` wording; it routes
the error through the assembler's line-error path. The guest host fixture
checks exact `Bad number` pass diagnostics for malformed decimal, binary and
hex operands in first and later DB/DW fields, emitted bytes, locations and
following labels. Decimal, binary and hexadecimal wrapping controls are also
checked. The check runs on extracted guest code on the host and does not
execute ASM.COM.


The full port remains open. This is a static comparison of the seven published assembly files with [the examples tree at cbfddfd](https://github.com/acoliver/andlang-examples/tree/cbfddfd3f76dfdd29b56c0e39a4b55e03fb7f8c2/os/dos/1.25). Start with the [gap analysis](gaps.md) for differences that can change data or execution. The [implementation and validation plan](plan.md) lists prerequisites and acceptance checks for each ID.


The host source-line driver checks immediate ALU dispatch against the pinned `ASM.ASM` tables. `ADD`, `ADC`, `SUB`, `SBB`, `SBC`, `CMP`, `AND`, `OR` and `XOR` map to the reference operation fields 0, 2, 5, 3, 3, 7, 4, 1 and 6; the source mnemonic table routes ADD/ADC/CMP/SUB/SBB/SBC through `GRP7` and AND/OR/XOR through `GRP13` (`ASM.ASM:1527-1560,1866-1883,1977-1997,2985-2992,3013-3014,3426-3433,3507-3508`). The source test checks accumulator AL and AX forms, byte and word destinations, explicit B/W memory widths, signed word literal boundaries, small forward-symbol immediates, and both-pass CRLF input. GRP7 uses 83h with a signed immediate byte for resolved literals -128 through 127 on non-accumulator word registers and word memory. AL/AX retain their accumulator encodings; out-of-range values and forward symbols retain 81h with a word. GRP13 retains 81h for word immediate forms. Immediate-only destinations and unqualified memory-immediate operands are rejected in both passes. Byte ALU and TEST immediates use the same `PUTBYT` range contract: known values outside -256..255 retain opcode and effective-address bytes but suppress the immediate and end the line; resolved forwards retain the low byte and report the forward range; unresolved symbol fields clear their addend. Two-pass fixtures check register, accumulator and indexed-memory cases, exact bytes, labels, locations and diagnostics. Word immediate controls remain full-width. Reference paths are GRP7/GRP13/GRP20 through `AIMM` and `PUTBYT` (`ASM.ASM:1866-1883,1977-1997,2227-2234,1538-1551,1617-1660`) and `FIXUP`/`DEFBYT` (`2391-2430`). This remains host-driver evidence and does not execute ASM.COM or establish linked size and stack fit.

Focused source-built MS-DOS reference comparisons are recorded in
[reference-baseline.md](reference-baseline.md). The pinned source is adapted
only in generated build copies for the OpenWatcom dialect and harness BIOS
relocation. The shared FCB fixture produced the same marker on both kernels;
the C04 direct COMMAND comparison checks COPY messages and file bytes on two
disks made with the same AndLang kernel. The batch reopening comparison checks
self-replacement after a cursor advance beyond 128 bytes and the reference's
missing-batch disk prompt after self-deletion. These are narrow compatibility
results, not a full DOS parity claim.

## Which release?

I could authenticate **1.25**. I could not locate a distinct **1.26** source release. The outstanding input is a source path, archive with provenance or repository and revision for 1.26.

Microsoft's [2.0 revision history](https://github.com/microsoft/MS-DOS/blob/80ab2fddfdf30f09f0a0a637654cbb3cd5c7baa6/v2.0/source/MSHEAD.ASM#L37-L46) identifies five changes under 1.26. The separate [1.26 history comparison and test plan](1.26-history.md) traces them back to 1.25 and records a delete-all experiment on the AndLang guest. It provides no 1.26 source coverage.

The local `msdos-ref` checkout was clean at [Microsoft/MS-DOS 2d04cacc](https://github.com/microsoft/MS-DOS/tree/2d04cacc5322951f187bb17e017c12920ac8ebe2), also the upstream main head. Its Git tree lists v1.25, v2.0, v4.0-ozzie and v4.0. The remote advertised main and no release tags. The [v1.25/source tree](https://github.com/microsoft/MS-DOS/tree/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source) is `47a0729616c1e9b5280968ca44d657d1e63a8adb`. [Paterson's note](https://github.com/microsoft/MS-DOS/blob/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/Tim_Paterson_16Dec2013_email.txt) identifies the shipment and separates the OEM kernel and COMMAND from the SCP files. STDDOS:1 gives March 3, 1982. MSDOS:1,30-31,254 gives the revision and banner. The last change adds the 00 directory marker. The component headers are COMMAND 1.17, IO for 1.20 and later (revised 8-02-82), TRANS 2.21, ASM 2.44 and HEX2BIN 1.02.

The workspace search included hidden and ignored paths, release names, assembly headers and documentation. It checked `1.26`, `1_26`, `1-26`, DOS126 and source filenames. `andlang/docs/evals/results/v0.07.md` uses 1.26 as a speed ratio. `dos-history-listings/3_source_code/MS-DOS_1.25` has only MSDOS and STDDOS. Their raw hashes differ, but `diff -uw` against the two Microsoft files reported no differences. The adjacent listings include 86-DOS 1.00 and PC-DOS 1.00 development material. The examples and compiler branch checks found `os-dos-125`, `dos-kernel` and `dos-port`, no 1.26 branch. Nearby names checked included the sibling `andlang-examples`, `compiler-2`, `compiler-3` and `dos-port`.

Archive member lists for `dos-port/ow-linux-x64.tar.xz` and `ow-snapshot.tar.xz` contained toolchain examples, no matching DOS source. `dos-port/fdbase11.zip` was HTML. `dos10-image/msdos125.zip` listed a Compaq OEM disk image, no source tree. No disk image or original executable was used. Broader recursive searches across neighbouring trees timed out. This is evidence about the accessible sources, not a claim that 1.26 never existed.

## Reading the inventory

[sources.tsv](sources.tsv) pins raw SHA-256, bytes and counts per file. The seven files have 13,580 LF characters and seven final unterminated Ctrl-Z records. [ledger.tsv](ledger.tsv) partitions all 13,587 records into 9,467 inclusive ranges, with 2,004 definition occurrences and 169 IF openings. **All ranges remain open for review** under 24 IDs. These are inventory counts. They give neither a percentage ported nor a count of distinct behaviours.

Use `(source, first)` to identify a range. `definition` includes repeated labels in different arms, local labels, fields, constants, procedures, groups and segment declarations. `-` in that column means no new definition. `condition` gives the enclosing expressions, with `!` for the other arm. A switch line records the context before the switch. The ledger retains both arms, including variants not built. `detail` gives instruction names in order, individual control transfers with operands, or the data or directive statement. Blank lines, comment runs and EOF have their own rows. Look up operands and comments in the original file by line. Edges include error and indirect paths. They are lexical entries, not a reconstructed runtime call graph.

`area` points to the starting line under the corresponding file in [areas.txt](areas.txt). That file gives the guest source path and behaviour to inspect. `guest_candidates` identifies functions and declaration lines **for that area**, not proof that each label, data byte or exit has an equivalent. A dash means no candidate assigned. The [gaps](gaps.md) distinguish known omissions from unknowns and PC adaptations. `nearby_tests` gives `tools/test-NAME.sh` by stem. A dash means no test assigned. Even a named script leaves that particular path unverified unless its assertion is checked separately.

[tables.tsv](tables.tsv) adds 47 INT 21h slots, 11 COMMAND words, 15 board slots and the original spelling and route for each tool table entry. Exact guest lookup misses are 0 of 149 8086 entries including directives, 0 of 70 original 8087 descriptors and 0 of 59 Z80 entries. Of the 70 8087 descriptors, 69 have supported guest lookups and FOP is recorded separately as an intentional rejection. The supported set includes the earlier fixed, arithmetic and stack-register forms plus FCOM, FCOMP, FCOMPP, FDISI, FENI, FINIT, FXAM and the nine memory-only operations. Accepted FN spellings are aliases, not additional descriptors. The check reads literal comparisons in the guest token functions only. It does not expand prefixes, prove an entry reachable, check operands or count alternate syntax as a match. [services.txt](services.txt) records each AH value, guest branch, test lead and remaining check. For example, to follow a failed disk write from the DOS handler to COMMAND:

```sh
awk -F '\t' '$9 == "K02" && ($5 == "edge" || $4 != "-")' audit/ledger.tsv
awk -F '\t' '$3 == "8086" && $6 == "-"' audit/tables.tsv
```

## Interrupts and build boundaries

The kernel installs vectors at [main](../src/main.and). The [startup assembly](../src/kernel_startup.asm) supplies the absolute disk and CALL 5 entry stubs. The 00h and 20h through 27h vector numbers below are hexadecimal. AH service numbers in [services.txt](services.txt) are a separate namespace.

| Entry | Original | Guest and test lead | Still open |
| --- | --- | --- | --- |
| 00 | MSDOS:3619-3637 | `divov_handler`, interrupts | Message, stack and abort |
| 20 | MSDOS:266-269,1356-1395 | `int20_handler`, loader | Return with restored vectors |
| 21 | MSDOS:270-276,288-405 | `int21_handler`, `dispatch21` | All rows, invalid AH, preservation |
| CALL 5 | MSDOS:63,277-287,3363-3411 | `setmem`, startup:46-62, call5 | CL 00h through 24h, reject above, flags and return order |
| 22 | MSDOS:1356-1395, COMMAND:321-358 | `int22_handler`, interrupts | Child to resident handoff |
| 23 | MSDOS:3040-3075, COMMAND:298-320 | `int23_handler`, resident `ctrlc_handler`, interrupts | Resume versus abort and batch prompt |
| 24 | MSDOS:1239-1289, COMMAND:359-430 | `int24_handler`, resident `crit24_handler`, critical, crit-media, shell-critical, disk-errors | Code, region, retry, ignore and unwind |
| 25, 26 | IO:895-954, MSDOS initial vector setup | startup:63-75, `abs_disk_work`, absolute | Read and write, count, CF and stacked FLAGS |
| 27 | COMMAND:321-358,498-636 | `int27_handler`, resident `tsr_handler`, tsr, largest-program | Retained size, next PSP and reload |

[build.sh](../build.sh#L29) removes HOSTED sections before emitting the bare kernel, links [kernel startup](../src/kernel_startup.asm) first, and compiles the hosted EXE separately. The hosted FCB probes are excluded from guest candidates. The [boot sector](../boot/boot.asm) loads a relocatable kernel. [mkboot.and](../tools/mkboot.and) builds the empty-COMMAND fallback image and the standalone image using [build-command.sh](../tools/build-command.sh). [build-work.sh](../tools/build-work.sh) builds and installs four guest tools. EDLIN is an addition with no original listing here. The binary distribution and utilities without assembly listings are outside this seven-file inventory.

`tools/test-command-dir-host.sh` extracts the production COMMAND DIR formatter and `do_dir` for host execution, plus the kernel AH=29h parser and complete FCB root-search path. The exact integration fixture uses the parser's saved FCB with production `fcb_search` against synthetic root-sector entries and checks FOO/FOO.TXT selection for `foo`, FOO-only selection for `foo.`, FOO.TXT/OTHER.TXT selection for `*.txt`, and no-match output. Hidden and deleted entries, an end marker and a matching entry after it check filtering and stop behavior. Exact-byte formatter cases cover raw 8.3 columns, the eight packed-decimal positions plus DISP32BITS's ninth carry-count digit, zero-date and date/time rows, and `/W`; the DTA fixture uses a nonzero high word. A separate Perl model runs all 32 input bits, doubles the eight decimal positions with carry, and adds only each final carry to the top digit. It yields 100000000 for 200000000, 299999999 for 999999999, 394967295 for FFFFFFFF, and a blanked zero field for 0. The reference trace is `COMMAND.ASM:1178-1237` (`CONVLP`, `CONVWRD`, `ADC AL,0`, `DIGIT`) plus `OUT2` at 2007-2022. `COMMAND.ASM:1082` and `1119-1120` set BH to '0'-' ' before the month and hour calls; OUT2 clears BH, leaving day, year and minute zero-padded. Exact production `do_dir` rows check columns 24-31 for the date, 32-33 for spaces and 34-39 for the time, including 1:05a, noon and 1:05p. Wide-row cases check 4, 5 and 6 entries with exact byte lengths, tab and CR/LF counts, and the final file count; the sixth item starts a second row. Pagination cases check no pause after 22 normal lines or 22 wide rows (110 entries), then the first pause after 23 normal lines or 23 wide rows (115 entries). The pause check compares the full pinned text, a keyboard-boundary marker and following CR/LF, then checks that the next search resumes. Reference flow: `COMMAND.ASM:26-28,1029-1059,1128-1153` (`LINPERPAG`, `WIDEPERLIN`, `CATALOG`, `NEXENT`, `NEXLIN`, `FULLSCR`, `PAUSMES`, `SAMLIN`). No production correction was indicated by the host results. This does not link or execute COMMAND.COM and does not establish guest stack fit.

[inputs.tsv](inputs.tsv) pins the tracked AndLang, assembly, shell and Perl inputs below the project, excluding this audit. [test-asm](../tools/test-asm.sh), [test-trans](../tools/test-trans.sh) and [test-hex2bin](../tools/test-hex2bin.sh) exercise native [ASM](../tools/scp/asm.and), [TRANS](../tools/scp/trans.and) and [HEX2BIN](../tools/scp/hex2bin.and). Their results do not transfer to the guest. [test-asm-branches-host](../tools/test-asm-branches-host.sh) compiles selected guest ASM lookup and emission functions for the host, checking JMPS and JP recognition, short-jump bytes, and signed displacement limits; its operand parser is stubbed, so it does not establish guest line parsing. [test-asm-lines-host](../tools/test-asm-lines-host.sh) compiles the guest tokenizer, operand and expression parsers, symbol-table functions, and branch encoders on the host. It checks JP/JMPS/JPE forward and backward encodings after populating the real symbol table through its two-pass API, unresolved-symbol diagnostics, mnemonic boundary rejection and out-of-range short-branch diagnostics. The harness supplies symbol definitions and controls the pass transition directly; it does not execute the complete source-line driver, collect labels from an assembly file, run a guest COM, or test file I/O. [test-asm-driver-host](../tools/test-asm-driver-host.sh) extracts the guest assembler driver and its dependencies for a host executable, then feeds it CRLF assembly text. Pass 1 must discover `BACK` and `FORWARD` and establish their addresses without a prefilled symbol table; pass 2 checks emitted JP/JMPS/JPE bytes and all 20 byte/word string spellings against the original table routes, including the separate SCAS `AE/AF` opcodes. It also checks unresolved-symbol and unknown-mnemonic rejection and output length. The symbol-table regression assembles labels and EQU definitions in two passes, compares exact PRN bytes in alphabetical order, tests selected and suppressed output, checks the no-symbol header, and retains the exact HEX stream assertion. The command-selection check calls the guest `command_requests_symbols` routine with `/S`, a non-switch suffix `/SX`, and the reference selector in byte 17 of the PSP default FCB. The pinned ASM entry reads `[FCB+17]` into `SYMFLG` (ASM.ASM:77-78), and the listing gate compares that value with `S` (ASM.ASM:2687-2689); `/S` remains supported as a guest-tail extension. A separate exact PRN fixture inserts six names out of order and verifies five entries at the `SYMWID` boundary before the sixth wraps. The existing full-driver forward-JP fixture checks that later-discovered symbols still resolve after the pass-1 table is sorted. A pass-two Y-route fixture brackets unresolved JP, JPE and LOOP targets with valid source lines and asserts their zero displacement bytes, one undefined-symbol diagnostic per line and exact listing rows. Separate X/Y/P/Z endpoint checks assert that non-file routes make no FCB writes. These checks capture through the guest output boundary but do not read an external assembly file, exercise guest file I/O, or establish DOS parser/COM execution. The original assembler's JP/JPE dispatch and encoders are in [ASM.ASM lines 2002-2100](https://github.com/microsoft/MS-DOS/blob/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source/ASM.ASM#L2002-L2100); the source uses JMPS in local short transfers, for example lines 604 and 611. These host harnesses are focused checks, not full guest executable tests. [test-hex2bin-guest](../tools/test-hex2bin-guest.sh) and [test-scp-guest](../tools/test-scp-guest.sh) are focused guest probes; the latter uses the already-built project kernel, boot sector, COMMAND, ASM and TRANS binaries and checks SCP JP/JPE encodings plus selected TRANS output and diagnostics. [test-work](../tools/test-work.sh) starts with the distribution and types input. [test-image-layout](../tools/test-image-layout.sh) checks host-side disk structure. Injected caller and scripted disk checks can isolate a service, but cannot prove independent creation in the guest or equivalence to DOS. The static inventory claims no runtime results. `tools/test-fcb-delete-host.sh` extracts production `device_id`, `fcb_search`, `fcb_delete`, FAT12 accessors, `mutate_fcb` and `dispatch_fcb_mutation` before compiling a host harness. Synthetic sectors cover exact and wildcard deletion, hidden/system masks, read-only matches, the `*.*` zero-marker path, no-match status, multi-cluster release and packed FAT preservation. Normal and extended AH=13h calls reject exact `NUL.TXT` before disk I/O despite a live same-name root entry; `NU?.TXT` and `NUL1.TXT` use the disk delete path, with exact root markers, both FAT copies and packed neighbors checked. A segment-copy adapter stages caller-owned FCB data into the real shared mutation dispatcher; the exact returned AX and normal/extended guard bytes are checked. The adapter is not the production far-copy implementation, and the harness does not execute a complete INT 21h handler, guest COM or physical disk I/O. The pinned `MSDOS.ASM:516-543,619-628,704-742,2452-2474` trace is recorded in [PARITY.md](../PARITY.md#fcb-delete-attributes-and-release). The extended search harness also checks the seven-byte DTA prefix and all result bytes against `MSDOS.ASM:2507-2524`; invalid drive rejection must set the saved FCB cursor to `FFFFh` without reading a directory sector, matching `KILLSRCH` and `KILLSRCH1` at lines 2527-2533 and 2554-2561.

The `fcb-delete-host` area map includes synthetic exact and wildcard cases for
attribute bits `08h` and `10h`, both separately and alongside hidden/system
controls. The assertions cover deleted bytes, skipped records and FAT-chain
preservation. They test attribute filtering only, not actual volume-label or
subdirectory management. See the FCB DELETE section in [PARITY.md](../PARITY.md)
for the pinned `MSDOS.ASM` comparison and limits.

The source-line driver also covers INT's byte-vector boundary from the pinned
ASM.ASM `GRP18` and `PUTBYT` routes (2158-2176 and 1617-1636). Forward EQU
fixtures exercise -256, -1, 255, -257 and 257 independently, checking final
symbol presence, bytes, source locations and range diagnostics. `find_sym`
tracks lookup presence separately from its 16-bit value because `FFFFh` is a
valid symbol value. These checks do not run ASM.COM.

`test-asm-main-host.sh` exercises the production kernel AH=29h parser,
`find_file`, `fcb_open`, `allocate`, `read_fat`/`load_fat`, `write_fat`,
`fcb_close` and sequential FCB read/write routines with ASM's production
`load_source`, both passes and output formatting. Synthetic source sectors
back sequential DTA reads; directory metadata, sector I/O and DOS device
boundaries are adapters. `tools/test-fcb-nul-sequential-host.sh` separately
extracts the production NUL OPEN, sequential read/write and CLOSE paths. On one caller FCB it checks
repeated AH=14h EOF reads, two successful AH=15h writes and a later EOF read,
including status, cursor/DEVID, DTA guards, and no disk or console output.
`NUL1.TXT` remains the disk-name control. The same fixture also extracts
production `read_con_record`, `read_device`, OPEN/CLOSE and sequential FCB
read paths. Its input stream contains `A,1Ah,B`, `NEXT`, a leading `1Ah`, and
`AFTER`. The first DTA record is exactly `A,1Ah,B,LF` with zero padding; the
next is `NEXT,LF`. Embedded Ctrl-Z remains data. The leading Ctrl-Z returns one
partial record, advances NR, latches CON DEVID from `FFh` to `BFh`, and is
consumed. A repeated EOF read preserves all guarded DTA bytes and does not
request input. CLOSE then OPEN restores CON DEVID and the next record is
`AFTER,LF`. The complete parent source fails the embedded-Ctrl-Z data check.
Pinned `MSDOS.ASM:1785-1880` traces READCON/ENDRDDEV and `909-929` traces
OPENDEV; NUL `FDh` does not consume console input or clear its device bit.
Segmented-memory, console-input and physical-I/O endpoints are adapters, not
device read/write logic.
A dedicated AH=27h case feeds one edited line `ABCD,1Ah,X` plus CR/LF into
four-byte records from RR=127. The block `CX=2` read returns exactly
`41 42 43 44 1A 58 0D 0A`, AL/CX `0/2`, RR/NR/extent `129/1/1`, DEVID `FFh`,
and one input fetch. Two successive `CX=1` reads without resetting CON line
state return `0/1` each, with the same bytes/cursor and still one fetch. Both
paths next consume a fresh `Q` line as `51 0D 0A` after setting RECSIZ=3,
with RR=130 and two total input fetches. DTA guards and the unused suffix
remain intact. Pinned `BLKRD`/`FINBLK` (`MSDOS.ASM:1420-1451`) account completed
records and derive cursor fields, while `READCON`/`TRANBUF` (`1791-1857`) keep
Ctrl-Z ordinary when it is the first byte of a later record in the same
buffered line. This is extracted guest code with scripted input and segmented
memory, not guest execution.


A second AH=27h overlap case first reads `ABCD` from an edited `ABCDEF` CON
line with `RECSIZ=4`, `RR=127`, `CX=2`, and DMA offset `FFFC`. The call returns
`AL/CX=2/1` and advances to `RR=128`, `NR=0`, extent 1. A no-fit request at
`FFFD` returns `2/0`, preserves all four prior `ABCD` DMA bytes, resets the FCB
cursor to zero, and does not request input again. With RR restored to 128, a
safe-DMA retry with `CX=1`
returns `EF CR LF` as one complete record, still with one input fetch; the
next call returns fresh line `QRST` and records exactly the second fetch.
Assertions include status, RR/NR/extent, DEVID, the bytes before and after the
segment boundary, offset-zero guard, safe-DMA guard, and untouched suffix.
Pinned `BLKRD`/`FINBLK` (`MSDOS.ASM:1420-1451`), `PARTSEG`/`SETUP`
(`1471-1585`) and `READCON`/`TRANBUF` (`1791-1857`) establish the trim,
record and buffered-line paths. A targeted scratch control that discards the
buffered suffix fails the retry data assertion. This is extracted-host
production evidence, not guest execution or runtime stack-fit proof.

The same fixture now extracts production `aux_in` with only INT 14h replaced by
an adapter that enforces AH=02h and port zero. After production `fcb_open`
opens `AUX.TXT`, the first four-byte sequential read receives `8041h` (timeout
with discarded `41h`), then `6000h`, `60E1h`, `60F2h` and `6080h`; it returns
`00 E1 F2 80`, status zero, and cursor one. A second read, without reseeding,
returns `B7 D1 C3 44`, status zero, and cursor two. Exact DTA bytes/guards,
request and response counts (five then nine), DEVID and no disk/FAT/directory/
console I/O are asserted. `MSDOS.ASM:433-437` routes AUXIN through STATCHK to
BIOSAUXIN; `1817-1828` stores READDEV bytes through Ctrl-Z or record completion.
Bit-7 timeout handling is a port-specific BIOS policy, not a rule established
by DOS assembly. A bounded follow-up queue places Ctrl-Z at the leading,
embedded and final slot of a four-byte AUX record. The sequential cases check
marker retention, partial-record zero padding, status and exact DTA guards.
READDEV clears bit 40h on the AUX FCB when the marker is received (`FEh` to
`BEh`); a repeated read returns EOF without another receive or DTA change.
CLOSE/OPEN restores `FEh`, and a fresh scripted read proves reopened AUX can
consume input. The independent AH=27h case checks exact AL/CX, RR/NR/extent,
DTA, guards and receive count for both a full-record final-slot marker followed
by EOF and a partial record. The complete parent kernel source from
`2f04226202dccd6130b7d8f4793e01773e3aa9ee` fails assertion 228 because it
leaves DEVID at `FEh`. `READDEV` is at `MSDOS.ASM:1817-1828`; `ENDRDDEV` clears
the EOF bit and `SETFCB` classifies status and zero-fills the partial tail at
`1955-1980`. `DEVNAME`/`OPENDEV` (`516-543,909-929`) initialize AUX, and
`SEQRD`/`FINSEQ` (`1396-1451`) advance the record cursor. The port now mirrors
that EOF latch and record padding. This extracted host harness does not
establish physical UART behavior, guest INT 21h execution or runtime stack fit.

The CON fixture captures output separately from returned FCB data. Its input
adapter models BUFIN echo as entered text (control-Z as `^Z`) followed by CR;
production `read_con_record` supplies LF only when it consumes that byte from
TRANBUF's CR/LF pair, including the leading-Ctrl-Z READCON path. Assertions
cover CR and LF split across records, one LF per consumed line, and no output
on repeated EOF. The full c5cda5e parent fails captured-output assertion 203,
which detects its missing READCON LF. This follows pinned `MSDOS.ASM:1791-1857`,
BUFIN text/CR handling at `2705-2790`, Ctrl-Z echo in BUFOUT at `2992-3014`,
and OUT at `3017-3040`. The focused
[`test-con-buffered-host`](../tools/test-con-buffered-host.sh) extracts
production `buffered_input` and `read_con_record` before compilation. It
substitutes only `bios_in` and `bios_out`, retaining production editor echo.
A four-byte `ABC
` result leaves the next keyboard byte unconsumed; the next
one-byte call consumes the buffered LF without another keyboard read. Assertions
check exact captured bytes, keyboard position, and input/output sentinels. A leading Ctrl-Z
returns `1Ah` plus zero padding and captures caret-Z, CR and LF; input position
and output sentinel checked. Additional scripted cases check backspace at the
start with no erase echo, ordinary correction (`AB`, backspace, `C` stores `AC`
and echoes `41 42 08 20 08 43 0D 0A`), and deleting caret-echoed Ctrl-Z before
entering `X`. The latter stores `X\r` and echoes
`5E 5A 08 20 08 08 20 08 58 0D 0A`. Input consumption, output bytes, record
length and guards are checked. Pinned `BACKSP`/`BACKUP`/`BAKTAB`/`BACKMES`
(`MSDOS.ASM:2813-2874`) shows `BACKUP` decrementing `DH` and `DI` before
falling through to `BACKMES`; non-tab control bytes call `BACKMES` a second
time. For a tab after one caret-echoed Ctrl-A at column zero, the prefix uses
two display cells, the tab emits six spaces, and BAKTAB erases six cells total:
BACKUP's initial erase plus five loop calls. The embedded-Ctrl-Z control after
printable `A` emits five tab spaces and erases five cells. Tests assert exact
`08 20 08` repetition, stored BUFIN bytes, input position, CR/LF record
boundary, guards and output. This embedded Ctrl-Z remains data; a leading
Ctrl-Z is separately recognized by READCON as EOF and returns `1Ah`. The
complete parent guest source at `d9d2771cd2a1d642cd12d5a5fd68873cbb99e89b`
fails the new Ctrl-A tab assertion 43; current source passes. This narrow
fixture supplements, but does not replace, the sequential FCB and NUL/CON
checks above. The focused fixture also sends physical Ctrl-F through GETCH
before and after entering insert mode, then through a full input buffer. The
input byte is consumed without changing the template cursor or insert state,
and it produces no echo or BEL. With template `ABC`, subsequent `X` and ESC/U
store `XABC
`. A separate ESC/T test supplies Ctrl-F as FINDOLD's literal
delimiter; pinned `GETCH` filters only the ordinary path (`MSDOS.ASM:2732-2735`),
while `FINDOLD` calls `IN` directly (`2917-2940`). Assertions cover exact
bytes, output, keyboard position, cursor and guards. This is extracted host
evidence, not guest execution or runtime stack-fit proof.
The active MSVER configuration is `NOT IBM`: `ESCCH=1Bh`, `CANCEL='X'-'@'`
(Ctrl-X), and `TOGLINS=FALSE` (`MSDOS.ASM:42-61`). The non-IBM `ESCTAB` maps

ESC/`E` to KILNEW, ESC/`J` to REEDIT and ESC/`R` to TWOESC; plain ESC needs a
following key (`221-252,2767-2776,2874-2876,2939-2971`). Starting at column 5,
`OLD`, ESC/`E`, ESC/`J`, `NEW`, CR stores length 3 and `4E 45 57 0D`, consumes
eleven keys, and emits exactly 23 bytes: `4F 4C 44 5C 0D 0A`, five `20`
bytes, `40 0D 0A`, five `20` bytes, then `4E 45 57 0D`. Guards stay intact.
This corrects the earlier expected output, which omitted the backslash and
counted six padding spaces after `@`. KILNEW outputs `5Ch` before CR/LF and
padding, then restarts at NEWLIN; NEWLIN saves the current `CARPOS` as
`STARTPOS` (`2724-2733,2803-2811`). REEDIT saves the current edit as the new
template, outputs `@`, and restarts through PUTNEW, whose padding uses the
saved STARTPOS (`2942-2954`). Additional extracted production cases check ESC/`U`
template reuse, cancel-on-empty via Ctrl-X, five-cell column restoration at the
next keyboard read, exact output, stored bytes, sentinels and final cursor.
ESC/`R` also verifies the literal-ESC alternative, echoed as `5E 5B 0D`.
This tests host production code only, not a guest run or runtime stack fit.

`BUFIN` sets `CH` to zero before `NEWLIN` (`MSDOS.ASM:2705-2710,2724-2731`),
which copies it into `AH`, `BH` and `DH`. Thus KILNEW's ESC/E and Ctrl-X cancel
restarts and REEDIT's ESC/J restart all clear insert mode. The guest now resets
`AH` on these paths. Scripted cases enter insert mode, then check ESC/E and
Ctrl-X store `XBCD\r` after typing `X` and recalling the template suffix with
ESC/U. The ESC/J case edits the template to `NEW`, restarts, then checks that
`X` plus ESC/U stores `XEW\r`. Exact echo, lengths, consumed keys, next-key
columns and guards are asserted. The complete parent source fails the saved
line assertions because it preserves insert mode across restarts. These remain
host-extracted tests, not guest execution or runtime stack-fit evidence; #80
guest verification must connect runtime stack fit, and C01 remains open.

Template copying also checks raw bytes against echo. With valid caller data
`A<TAB><Ctrl-F>B\\r` at column 3, ESC/V advances to the tab; ESC/S copies the
tab and Backspace erases it through BAKTAB. ESC/S copies the tab and Ctrl-F,
Backspace erases Ctrl-F, and ESC/U recalls Ctrl-F plus `B`. The returned bytes
are `09 06 42 0D` (length 3). Output is five spaces, five `08 20 08` sequences,
five spaces, `5E 46`, two `08 20 08` sequences, then `5E 46 42 0D`. Thirteen
keys are consumed; sampled columns are 3, 8, 3, 8, 10, 8 and 11. Caller,
keyboard and output guards remain intact. Pinned COPYEACH stores source bytes
before BUFOUT handles echo (`MSDOS.ASM:2874-2906,2992-3014`); BAKTAB computes
tab erasure from STARTPOS, and BACKSP's extra erase handles a control byte
(`2813-2874`). This confirms host-extracted reference behavior without a
production change; #80 guest verification still needs to connect runtime stack
fit, and C01 remains open.
The full-buffer cancellation case uses capacity 5, start column 3 and valid template `ABCD\r`. After ESC/V and ESC/P, `WXYZ` fills the four text slots; ESC/E emits `5C 0D 0A 20 20 20`, with no BEL, and restarts at column 3. Typing X and ESC/U then stores `XBCD\r` (length 4), proving the original template survived and ESC/E reset insert mode. The exact echo is 15 bytes, all 14 keyboard bytes are consumed, and caller/output/keyboard guards remain intact. Pinned `SAVCH`/`BUFFUL` and `KILNEW`/`PUTNEW`/`NEWLIN` are at `MSDOS.ASM:2748-2765,2803-2811,2724-2731`. Production matched; this is host-extracted evidence, not guest execution or runtime stack-fit proof. #80 guest verification still must connect runtime stack fit, and C01 remains open.


The fixture also starts with `OLD` at column 5, enables insert mode, types `X`,
copies the original suffix with ESC/U and saves `XOLD` as a replacement template
with ESC/J. It then types `Z`, cancels with ESC/E and recalls `XOLD` with ESC/U;
the caller buffer contains length 4 and `XOLD\r`, with guards intact and all 13
keys consumed. A second case begins with `ABCDE`, copies it, backspaces `E`,
saves the shorter `ABCD` via ESC/J, then cancels `Z` and recalls `ABCD`; the
stored length is 4 and no stale `E` is echoed. It checks the exact 26-byte BIOS
stream, start columns 3 at both restarts, caller/output guards and input count.
Pinned `BUFIN` initializes SI from the caller template and DI to INBUF
(`MSDOS.ASM:2711-2765`). ENDLIN writes the line length, and COPYNEW copies
DH bytes back to the caller (`2778-2800`). REEDIT emits `@`, calls COPYNEW,
sets BL from DH and enters PUTNEW (`2942-2954`). KILNEW emits backslash and
also enters PUTNEW; PUTNEW pads from STARTPOS before NEWLIN saves the new
CARPOS (`2803-2811,2724-2733`). The fixture extracts production editor code
with scripted BIOS endpoints; it does not run a guest or measure stack fit.

A nonzero-column empty-edit comparison uses caller template `OLD`, types `A`,
backspaces to empty, then compares ESC/J with ESC/E. ESC/J publishes length
zero and CR at the first template byte; the adapter observes stale `L`,`D`
bytes still behind it before ESC/U. ESC/U emits no stale text, and replacement
`NEW` finishes at length 3. ESC/E preserves `OLD`; ESC/U echoes and stores
`OLD\r`. The J/E cases consume 10/7 keyboard bytes and emit 15/15 exact echo
bytes, restore the column for the next key, and preserve guards. The source
sequence is `ENDLIN`/`COPYNEW` (`MSDOS.ASM:2778-2792`), `KILNEW`/`PUTNEW`
(`2803-2811`), and `REEDIT` (`2942-2954`). This is host-extracted evidence,
not guest execution or runtime stack-fit proof; #80 guest verification still
needs to connect runtime stack fit, and C01 remains open.

The fixture also exercises explicit production BUFIN capacities 0, 1 and 3.
The pinned maximum sets `DL=AL-1`, reserving one byte for CR; AL zero returns
without reading a key (`MSDOS.ASM:2705-2723`). At `DH >= DL`, BUFFUL emits BEL
and resumes GETCH (`2748-2765`), while ENDLIN stores CR after the editor loop
(`2778-2783`). Capacity 3 with `A B C BS D CR` stores `A D CR`, echoes
`41 42 07 08 20 08 44 0D`, consumes six keys and ends at column zero. Capacity
1 rejects `A` with BEL before storing CR with length zero. Capacity 0 leaves
its scripted key untouched. Buffer and output guards remain intact. These are
direct host calls into extracted `buffered_input`, not guest or stack-fit
verification; `read_con_record` itself always uses capacity 128.

The same fixture checks a physical LF at starting column 5 while insert mode
and a template cursor are active: it stores `X Y C D CR`, emits exactly
`X CR LF Y C D CR`, reads the next key at column zero and preserves guards.
This follows `GETCH`/`PHYCRLF`/`CRLF` (`MSDOS.ASM:2732-2747,2793-2801`) under
pinned `MSVER EQU TRUE` (`STDDOS.ASM:9`); CRLF emits 0Dh/0Ah then resumes
`GETCH` without resetting editor state. These are direct host calls, not guest
or stack-fit verification. #80 guest verification still needs to connect
runtime stack fit, and C01 remains open.
The template-copy capacity case adds `ESC/P`, inserted text and ESC/U/ESC/S
checks against the pinned source offsets above. The caller's template remains
the copy source while `INBUF` is the edit destination. Capacity 5 exercises a
partial ESC/U, a no-room ESC/S, Backspace recovery and copying the final byte;
capacity 4 checks one-byte ESC/S at the last text slot. The capacity-5 result
is `XABC\\r`: ESC/U resets insert mode, then Backspace moves the template cursor
before ESC/S. Capacity 4 yields `XYA\\r`. BEL absence, echo, input consumption,
column and guards are asserted. The branch parent passes case 131; a targeted
scratch regression that reads template bytes from edited `INBUF` fails there.
This does not verify the guest or stack fit.

The same fixture distinguishes mode changes in active MSVER ESC commands.
`ESCTAB` maps S/V/T/W to COPYONE/SKIPONE/COPYSTR/SKIPSTR; COPYONE and
COPYSTR enter COPYEACH, whose first instruction clears AH, while SKIPONE and
SKIPSTR leave AH alone (`MSDOS.ASM:221-252,2874-2971`). A found ESC/T therefore
clears insert mode, but a missing delimiter returns through FINDOLD without
changing it. Production-extracted cases on `ABAC\\r` enter insert mode, run
ESC/S, ESC/V, ESC/T B, ESC/W B, or missing ESC/T Z, then type X and use ESC/U.
They check `AXAC\\r` for S/T, `XBAC\\r` for V/W, and `XABAC\\r` for the miss,
with exact echo, lengths, cursor columns, input count and guards. The guest now
matches this transition: S/U clear mode, T clears only after a match, while V,
W and failed T retain it. This is host-extracted editor evidence, not guest
execution or runtime stack-fit verification. #80 guest verification must link
runtime stack fit, and C01 remains open.

Zero-transfer paths now distinguish COPYEACH from skip commands. With a
seven-byte buffer and valid `ABCDE\r` template, ESC/V advances to a nonzero
template position, ESC/P enters insert mode, and `XABCDE` fills the text area.
ESC/S then transfers zero bytes because DH equals DL. Backspace and ESC/U store
`XABCDA\r`, proving ESC/S cleared insert mode and Backspace moved the template
cursor from B back to A. A second case skips to the exhausted template position
before insert-mode entry; after filling the line, zero-byte ESC/U plus
Backspace and another ESC/U stores `XABCDE\r`, showing the same mode reset at
BL. A no-copy ESC/V control at full capacity preserves insert mode; after
Backspace, ESC/U copies C and stores `XABCDC\r`. The three cases assert
captured echo (including no BEL), lengths, caller bytes, consumed input counts
16/24/16, cursor observations and guards. Pinned `COPYONE`/`COPYLIN` enter
`COPYEACH`, whose initial `MOV AH,0` runs even when the capacity or template
tests immediately branch to `GETCH2`; `SKIPONE` changes BH/SI without touching
AH (`MSDOS.ASM:2874-2906`). A targeted host-source mutation that suppresses the
mode reset for zero-byte copies fails assertion 242. These are extracted
production routines with BIOS endpoints, not guest execution or stack-fit
evidence; #80 guest verification still needs to connect runtime stack fit, and
C01 remains open.



Initial directory
entries are slots 0-5: deleted
`TEST.ASM`, `TEST.ASM`, `TEST1234.ASM`, `TEST.TXT`, `MIXED.ASM`, and
`OTHER.TXT`; slot 6 is the first end marker. In the small success case, HEX
lands in deleted slot 0 with cluster 4 and size 31; PRN lands in slot 6 with
cluster 3 and size 155. The multi-cluster case feeds a 935-byte source through
the production loader and requires 1,619 HEX bytes and 3,944 PRN bytes. The
production HEX writer's 25 records carry 640 data bytes, so its size is
`25 * 13 + 640 * 2 + 14`. HEX uses
`4 -> 9 -> 12 -> 16 -> FFFh`; PRN uses
`3 -> 6 -> 8 -> 10 -> 11 -> 13 -> 14 -> 15 -> FFFh`; source remains
`2 -> 5 -> 7 -> FFFh`. Those exact chains are disjoint. Every output FAT
entry matches in copies at sectors 10 and 11. After FAT, FCB, sector and DTA
caches are cleared, production `load_fat` reloads sector 10 and production
FCB readback checks all 1,619 HEX and 3,944 PRN bytes against independent
fixture-derived expectations. HEX expectations reconstruct each record,
address, checksum, CRLF and EOF from the 640-byte payload; PRN expectations
reconstruct the addresses, seven-byte rows, source text, summary and Ctrl-Z.
The HEX comparison is against the oracle rather than the earlier output
capture, and PRN is checked against both. Ten sector writes are observed in
the small case. In the late disk-full case, output creation leaves clusters 3,
4, 6 and 8-15 available and reserves 16 and up. Immediately before the first
delete, the harness finds the actual directory names and checks `TEST.HEX` at
cluster 4, size 1,536, and `TEST.PRN` at cluster 3, size 3,786. HEX's partial
chain is `4 -> 9 -> 12 -> FFFh`; PRN's is
`3 -> 6 -> 8 -> 10 -> 11 -> 13 -> 14 -> 15 -> FFFh`. The failed HEX write
is the attempt to allocate its fourth cluster. It checks one failed write,
no later output writes, the exact `Error writing output` message, both output
FCB closes before either cleanup delete, and zero pre-failure deletes.
The AH=13 adapter calls extracted production `fcb_delete`, `fcb_search`,
`load_fat` and `write_fat`; it uses only synthetic in-memory directory and
FAT sectors. Both output directory entries become `E5h`, every allocated
output cluster is free in both FAT mirrors, and cache-cleared production opens
reject both deleted names. The source chain remains `2 -> 5 -> 7 -> FFFh`;
production FCB open/read then rereads all 935 source bytes from the synthetic
sectors and compares them with the original. `MSDOS.ASM:704-742` marks
matching entries deleted and writes FAT/directory state; `RELEASE` at
`2452-2474` unlinks each cluster in its chain. After the late disk-full
cleanup, the harness now runs `TEST.AAZ` again on those same directory, FAT and
data sectors. It resets per-process state and volatile caches only. The second
run uses production `fcb_create`, `find_file`, `fcb_open`, FAT allocation,
sequential write, close and reopen/read paths. The creator reuses deleted root
directory slot 6 (`E5h`) and allocates the exact reclaimed HEX chain
`3 -> 4 -> 6 -> 8 -> FFFh`; PRN remains suppressed and its deleted slot stays
unused. The cleanup has freed all four retry clusters, while every cluster
from 16 through 80 remains reserved. After cache-cleared reopen, all 1,619 HEX
bytes match the independent oracle. Source chain `2 -> 5 -> 7` and unrelated
cluster 18 remain allocated, and each new output FAT link agrees in both FAT
mirrors. Focused test output prints the slot and chain. The setup for the
first disk-full run and source sectors, plus root-directory and physical sector
I/O, remain harness adapters. This does not exercise physical media or cold-boot
persistence.

The same production-main fixture now distinguishes an absent deleted name from
an empty replacement without reseeding A:. After repeat AH=13h DELETE, AH=11h
SEARCH FIRST and AH=23h FILESIZE return `FFh`; all 35 DTA bytes and four RR
bytes remain unchanged, and the media-write counter does not advance. After
AH=16h replaces the live file and AH=10h CLOSE persists it, AH=11h finds the
raw directory entry with zero size and cluster. AH=23h succeeds with zero RR
for record sizes 1 and 128, preserving RR byte four for 128-byte records,
caller record-size/cursor fields, DTA guards and the no-write count. The pinned
`MSDOS.ASM:2494-2533` `SRCHFRST`/`SAVPLCE`/`KILLSRCH` and `2573-2604`
`FILESIZE` paths define these outcomes. Search, FILESIZE, directory, DTA and
sector adapters remain synthetic; no complete guest or physical-media behavior
is claimed. The fixture retains deleted,
wildcard-first, exact-second, wrong-extension and end-marker entries. With the
adapter's matched-name mutation removed, wildcard open preserves `TEST????.ASM`
in the FCB, as production `open_ent` and pinned `DOOPEN` do; ASM then attempts
one output create, closes the source and emits no HEX or PRN bytes. The prior
adapter mutation had made the wildcard test falsely pass by changing the FCB
name. The B:C:D case uses four separate synthetic DPBs and backing stores;
production ASM parses `b:MiXeD.bCd`, opens `MIXED.ASM` on B, and creates
`MIXED.HEX` on C and `MIXED.PRN` on D. B has no writes. After clearing the
sector, FAT and directory caches, production FCB open/read verifies the source
and both outputs on their selected drives; opening `MIXED.HEX` on B fails.
Both FAT copies are compared on C and D. DPB objects, geometry values,
directory-sector routing and physical sector storage are harness adapters;
these checks establish routing through production ASM/FCB code, not real disk
I/O. `TEST.BDE` remains selector-only: D is within the four-drive adapter and
E is rejected without destination disk writes. It is not fifth-drive coverage. The
The opposite cross-volume full-destination case seeds both C: FAT copies as full, leaves D: writable, and runs production ASM `main` on `b:MiXeD.bCd`. The failed HEX write returns status 1 after `MIXED.PRN` has persisted 130 bytes on D:. Before cleanup deletion, the adapter captures the PRN directory entry's name, first cluster and size and compares each physical-sector byte with the guest output capture. Both output FCBs close before deletion; the directory entries are `E5h`; every D: allocation is freed in both FAT mirrors, C: remains full, B: remains unchanged with zero writes, and cache-cleared production opens reject both names. The existing full-D case remains covered separately. These assertions use synthetic sector adapters, not physical media or ASM.COM.

early PRN-full case leaves only output clusters 3 and 4 free. A 245-byte source
writes 195 HEX bytes to cluster 4, then fills PRN to 512 bytes on cluster 3
before one failed PRN write. Both outputs close before deletion; after cache
reload the test checks reclaimed clusters in both FAT mirrors and reads the
source through production FCB routines. A second input splits CRLF at byte
offsets 127/128,
ends with a partial record, verifies DTA zero padding and cursor advance, and
places Ctrl-Z before ignored source. Exact HEX bytes are checked for regular
and boundary cases. This remains synthetic I/O: it does not execute ASM.COM,
exercise physical media, establish fresh linking or measure runtime stack fit.
The ASM-main host harness also checks a 513-byte truncation on its original
1,052-byte fragmented source fixture. It extracts and calls the guest
`dispatch21` AH=28h branch and `fcb_write_random_block28` with `CX=0` and
`RR=513` at one-byte record size. This runs the extracted dispatch branch,
not the live interrupt handler. The returned status and zero completed-record
count, unchanged record cursor and DTA sentinel are checked. After close, the
harness checks the 513-byte directory size and both FAT mirrors
(`2 -> 5 -> FFFh`, cluster 7 released), clears cached FCB/FAT/sector state,
then reopens and reads against the unchanged original fixture: the first 512
bytes match, byte 512 is retained as the partial record, its padding byte is
zero, and the following read returns EOF. Sector I/O and segmented memory
remain synthetic adapters; this is not a live guest/media run or runtime
stack-fit result.
The same original fixture now has a separate exact-boundary case through the
extracted AH=28h dispatch branch: `CX=0`, `RR=512`, and `RECSIZ=1`. The caller
gets success with zero completed records, RR remains 512, and the DTA sentinel
is unchanged. Production CLOSE persists size 512 and first cluster 2; both
FAT mirrors retain cluster 2 as EOC and free 5 and 7. Entries 3, 4 and 6 are
compared with values captured before truncation to verify packed neighbors.
After FCB/FAT/sector cache clearing, production open/read matches the first
512 bytes against the unchanged fixture in four full records, then returns
immediate EOF with the DTA sentinel intact. Pinned `WRTEOF` at
`MSDOS.ASM:2189-2225` retains the cluster containing the last requested byte
and releases its suffix through `RELEASE` (`2452-2474`); `CLOSE`
(`1013-1098`) persists metadata and FAT state. The 513-byte partial record and
zero-byte whole-chain release remain separate cases. I/O remains synthetic;
linking and runtime stack fit remain open.
The same ASM-main harness also runs the extracted dispatch branch with
`CX=0` and `RR=0` on the 1,052-byte fixture. The call returns AL=0 and CX=0,
preserves the DTA sentinel, and derives the caller's extent/NR cursor from RR
zero. Production close persists size zero and first cluster zero, with the
complete `2 -> 5 -> 7` chain released in both FAT mirrors and packed neighbors
3, 4 and 6 intact. After FCB/FAT/sector cache clearing, production open
succeeds and read reports immediate EOF without changing the DTA. Pinned
`MSDOS.ASM:2189-2225` `WRTEOF` reaches `KILLFIL` for size zero, clears
`FIRCLUS` and calls `RELEASE` (`2452-2474`); `CLOSE` (`1013-1098`) persists
directory fields and dirty FAT copies. The dispatch branch, close, open and
read code are extracted production routines; sector and segmented-memory
operations remain synthetic adapters. This is not the live interrupt handler,
physical media, or linking/runtime stack-fit evidence.
The extension cases on the same source now cover `RR=1100` within the existing three-cluster chain and `RR=1537` beyond it. Both use extracted production AH=28h dispatch with `CX=0`, verify success, zero count, unchanged DTA and requested FCB cursor, then close and check exact directory size. The second case allocates a fourth cluster after `2 -> 5 -> 7`; the allocation and EOC match in both FAT mirrors. After clearing FCB/FAT/sector caches, production open/read compares the original 1,052-byte prefix and requires EOF at the new size. Gap bytes are not asserted because pinned `WRTEOF` (`MSDOS.ASM:2189-2225`) allocates through the target cluster using `ALLOCATE` (`2362-2440`) but does not initialize the gap. `STORE`'s `CX=0` route is at `2067-2090`; `CLOSE` persists metadata/FAT state at `1013-1098`. Synthetic sectors and segmented-memory adapters remain; this is not live guest I/O or stack-fit evidence.

The ASM-main harness also starts from an empty file with `FIRCLUS=0` and extends to byte 1,537 through the extracted production AH=28h dispatch with `CX=0`, `RECSIZ=1`. It checks success, zero completed records, unchanged DTA and requested FCB cursor, then production close persists the exact size and first cluster. The new chain is `3 -> 4 -> 6 -> 8 -> FFFh`; the independent existing chain `2 -> 5 -> 7 -> FFFh` remains intact in the cached image and both FAT mirrors, including the packed neighbors. After FCB/FAT/sector cache clearing, production open/read returns twelve full 128-byte records and a padded partial thirteenth record, followed by EOF with the DTA sentinel preserved. An all-clusters-occupied control starts at zero size and cluster, returns status 1/CX=0, and retains both directory fields and the two FAT mirrors after production close. The gap's contents are deliberately not asserted: pinned `WRTEOF` (`MSDOS.ASM:2189-2225`) allocates the destination chain but does not initialize those bytes. Sector and segmented-memory operations are adapters, not live guest I/O or runtime stack-fit evidence.
The same ASM-main driver retains its small-volume insufficient-space controls at RR 512 and 513, and adds a separate 66,048-byte bounded backing store for the successful target. The extracted production AH=28h dispatch receives `CX=0`, `RR=513`, `RECSIZ=128`; production CLOSE stores size words `0001:0080h` and a 129-cluster FAT12 chain ending at `FFFh` in both mirrors. Cache-cleared production OPEN returns both size words, and sequential FCB reads verify the original 1,052-byte prefix, return the final record, then report EOF. The harness does not assert newly allocated gap bytes. This follows `STORE` (`MSDOS.ASM:2067-2090`), `WRTEOF` (`2189-2225`), `ALLOCATE` (`2362-2440`), `FINBLK` (`1425-1451`) and `CLOSE` (`1013-1098`); it remains host-extracted guest code with synthetic sector and segment adapters.
The same two-record fixture now enters extracted production AH=27h dispatch
at RR=511 after clearing FCB/FAT/sector caches and reopening. The 65,664-byte
file returns AL=0/CX=2 and exactly matches both independent write records,
then advances RR to 513 (NR/EXTENT 1/2). After production AH=28h `CX=0`
truncations, the identical AH=27h request returns AL=1/CX=1 at 65,536 bytes
and AL=1/CX=0 at 65,408 bytes. It checks RR, NR and current-block fields, exact returned data,
untouched DTA suffixes and full DTA preservation at EOF. The source trace is
pinned `MSDOS.ASM:1420-1451` (`BLKRD`, `LOAD`, `FINBLK`). Production FCB
read/write paths are exercised with synthetic media and segmented-memory
adapters; this does not establish physical I/O or runtime stack fit.

A failed-extension control now targets `RR=2049` with `RECSIZ=1`, beyond the
same file's three-cluster chain. With zero or one free cluster, extracted
production AH=28h returns AL=1 and CX=0; the caller's RR/NR/EXTENT, DTA,
source FCB and directory size remain unchanged. After close and cache-cleared
reopen, all 1,052 original bytes and EOF position match, and all FAT entries
in both mirrors match the seeded state, including the one free cluster. The
pinned `WRTEOF` carry from `ALLOCATE` reaches `WRTERRJ` (`MSDOS.ASM:2189-2225`);
`FINBLK` returns `DSKERR` after saving the completed count and deriving the
cursor (`1425-1451`). The port's former `FFh` response differed from this
disk-full status; it now returns 1 for insufficient extension space. These
are synthetic sectors and host-extracted code, not live DOS media or runtime
stack-fit evidence.

The ASM-main host harness also opens `SAME.DAT` on default A: through the
extracted production AH=0Fh branch, switches the current drive to B:, and
runs AH=27h and AH=28h with `RR=3`, `CX=2`, and `RECSIZ=128`. Both transfers
cover exactly bytes 384..639 across sectors 20 and 21. Read and write checks
assert `AL`, completed `CX`, the caller FCB's updated cursor, DTA guards, and
the full 256-byte payload. The caller FCB copied back after AH=28h is passed
to production AH=10h CLOSE; there is no harness flush call. CLOSE persists
A:'s sector 21 with first byte `F2h`, retains A:'s size and first cluster,
and cache-cleared OPEN plus AH=27h re-reads the written bytes. The complete
B: sector payload, root directory sector, and both FAT copies are checked
unchanged. Pinned `BLKRD`/`BLKWRT`/`FINBLK` (`MSDOS.ASM:1420-1451`) call
`GETRRPOS`, `LOAD` or `STORE`, save completed CX through `SPSAVE`, and derive
the caller's next-record fields; `CLOSE` (`1013-1053`) resolves metadata from
the caller FCB through `GETFILE`. This exercises extracted production
branches and routines, not a live INT 21h handler or DOS guest. Caller
segmentation, DPBs, root/FAT sectors and data-sector I/O are host adapters;
physical media behavior, fresh linking and runtime stack fit remain open.



`tools/test-fcb-sequential-host.sh` extracts production `fcb_open`,
`fcb_read_seq_far` and `fcb_load` into a host harness before
compilation. Synthetic sectors form a sequential cluster chain. It verifies
129 full 128-byte records, a five-byte partial final record with zero padding,
physical EOF, cursor advancement and extent rollover from record 127 to 128.
The open wrapper and read routines are production code; directory lookup,
`open_ent`, FAT lookup, and sector I/O are harness adapters. Pinned
`MSDOS.ASM` comparison covers `SETUP`/`PARTSEG` and `LOAD`
(`1471-1590,1865-1930`). No production discrepancy was found. The harness is
not a guest-kernel or real disk-driver run, and does not establish linked size
or runtime stack fit. The same harness now checks 128-byte AH=14h transfers
with DTA offsets `FF7Fh`, `FF80h` and `FF81h`. At `FF7Fh`, one record is copied
through `FFFEh` with status 0; `FF7Eh` remains untouched and NR advances to 1.
At `FF80h`, the record ends at `FFFFh`, status 2 reports that the two-record
request was trimmed, and NR advances to 1. At `FF81h`, no whole record fits,
status 2 leaves NR and EXTENT at zero, and sentinels at `FF81h`, `FFFFh` and
offset zero remain unchanged. The data at each successful destination is
checked against the synthetic file payload. This follows `SETUP`/`PARTSEG`
whole-record fitting and does not exercise a complete INT 21h handler.

`tools/test-fcb-set-random-record-host.sh` extracts the production
`fcb_set_random_record` before compilation. It checks SETRNDREC's
`extent * 128 + NR` conversion for normal and extended FCB base offsets,
record sizes 63, 64, 127 and 128, the largest extent/NR cursor, RR3 sentinel
write/preservation, and byte-for-byte preservation of every other FCB byte.
The pinned route is `MSDOS.ASM:2688-2695`, with `GETREC` at 2335-2356;
`GETREC` derives the 24-bit record from the 16-bit extent and NR, and
SETRNDREC writes RR3 only below 64. No production discrepancy was found.
The ASM-main host integration now extracts the production AH=24h branch and
conversion helper, then uses the returned caller FCB for AH=21h reads at RR
256 and 257 on the same persisted 516-byte synthetic `RENAMED.DAT`. It checks
`A1 B2` and `C3 D4`, preserves the random-read cursor, follows with AH=14h
sequential reads that advance twice and return EOF at RR 258, and asserts RR,
caller-FCB fields, DTA suffix/guards and no media writes. In the pinned source,
`RNDRD` (`MSDOS.ASM:1410-1413`) calls `GETRRPOS1` and `LOAD`, then reaches
`FINRND` without the block-read increment; `FINRND` writes RR and derives
NR/EXTENT. The FCB-to-memory bridge and dispatcher shell are extracted from
guest source; segmented caller memory, DMA and directory/FAT/sector operations
are adapters. This integration does not run the complete live interrupt
handler, guest COM or physical media, and it does not establish fresh linking
or runtime stack fit.

The ASM-main harness also extracts production `dispatch_fcb_mutation`,
`mutate_fcb` and `fcb_rename` for an AH=17h integration fixture on independent
synthetic A:/B: roots. With the caller's drive byte zero and A: current, the
source is renamed on A: even though B: has the same destination name and a
same-name source. The fixture asserts `AX=1700h`, source absence on A:,
preserved destination metadata and all 19 payload bytes after directory/FAT/
sector-cache clearing, reopen and EOF, plus unchanged neighboring entries,
all A: FAT copies and B: directory/FAT/data. Its DS:DX caller-memory copy,
DPBs and all volume sectors are adapters; it does not run a live INT 21h
handler or physical disk I/O and does not establish runtime stack fit.

The ASM-main harness also calls the extracted production AH=0Fh OPEN and
AH=14h sequential-read dispatch branches. It creates distinct `SAME.DAT`
entries on synthetic A: and B: volumes: A: has 131 payload bytes `10h..92h`,
and B: has 129 bytes beginning at `80h`. A zero-drive FCB opens while A: is
current. After switching current drive to B:, the test sets DMA to `0000:6000`
and calls AH=14h. It reads A:'s full record (`10h..8Fh`, status 0, NR=1),
then the three-byte partial record (`90h..92h`, zero-padded to 128, status 3,
NR=2), then EOF (status 1) without changing DTA or cursor. Guards at `5FFFh`
and `6080h`, both root-directory snapshots and FAT images remain unchanged;
both sector reads are traced to drive A:, sector 20, and no sector writes
occur. Production OPEN/read dispatch, FCB staging, sequential reader, FAT
access and cluster mapping are extracted; DPB geometry, directory lookup and
metadata, disk sectors, current drive, segmented memory and DMA are synthetic
adapters. This is not linked guest execution or physical media. The pinned
trace is `DOOPEN` (`MSDOS.ASM:867-906`), `SEQRD`/`FINSEQ` (`1396-1451`),
`LOAD` (`1865-1930`) and `GETREC` (`2335-2356`); see [PARITY.md](../PARITY.md)
for detailed results and limits.

`tools/test-fcb-sequential-write-host.sh` extracts the production
`fcb_write_seq_far`, `fcb_store`, FAT12 allocation and cluster
mapping code before compilation. Synthetic in-memory sector reads/writes,
directory lookup, FAT loading and date/time are adapters. Starting at byte 511
of a 511-byte file, three one-byte records cross the sector boundary. The
fixture checks partial-sector byte preservation, untouched following bytes,
file-size growth, the FCB cursor after each call, the new FAT link, dirty
sector flush and read-back. One-byte records cover the unit used by ASM's HEX
output writes. The reference comparison follows `SETUP`/`PARTSEG` and the
`STORE`/`WRTEOF` routes (`1471-1590,2067-2280`) in pinned `MSDOS.ASM`. This is
not guest execution or real disk-driver evidence, and does not establish
linking or runtime stack fit. The same harness checks 128-byte AH=15h writes
at DTA offsets `FF7Fh`, `FF80h` and `FF81h`. The first two copy all 128 bytes,
advance NR to 1, grow the file from zero to 128 bytes and report status 0 and
2 respectively; the latter is the `PARTSEG` trim indication. At `FF81h`, only
127 bytes are available, so no record transfers: status 2 leaves cursor, file
size, FAT and dirty-sector state unchanged. Successful cases check the full
payload, the byte after the transfer, and an offset-zero sentinel. The cases
follow `SETUP`/`PARTSEG`'s whole-record rule; disk and far-memory operations
remain synthetic adapters.
`test-command-asm-host.sh` compiles the production COMMAND COM-loader first/second FCB parse statements, the kernel's function-29 parser, and ASM's `command_requests_symbols` routine into one host harness. The raw command tail enters both extracted loader calls. Assertions check first-FCB drive, name and extension fields and the second FCB byte at PSP offset 6Dh, which must come from the second parser call. Cases cover bare `S`, `/S`, `/SX`, no selector, lowercase and whitespace variants, and a drive-qualified name with an extension. Bare `S` in the second argument produces `S` at 6Dh; slash switches leave that byte blank and are handled by ASM's raw-tail check. The `/SX` negative case therefore rejects. The ASM decision consumes the parsed FCB and the same raw tail; the test never writes the expected selector byte. An external scratch negative control replaces COMMAND's second parser call with a no-op result and fails on the missing 6Dh selector as expected. The same harness feeds three-letter drive selectors through COMMAND's real FCB parser, then calls the guest selector routine. It checks source, HEX and PRN drive values, exact output FCB names and extensions, rejects an invalid output selector and instruments the guest output functions to confirm that Z-suppressed HEX/PRN paths make no FCB writes. The harness stubs console and printer calls; it does not establish their guest device behavior. It does not run DOS, the guest COM or guest file I/O. Function extraction balances braces, and the COMMAND statements are selected from their second COM-loader occurrence before renaming the parser call for the harness.

The source-line driver also checks direct near `JMP` and `CALL` fixups against `ASM.ASM:2002-2065` and the second-pass `FIXUP` path at 2391-2411. With resolved forward and backward labels, the two-pass case checks exact rel16 bytes and addresses; register-indirect `JMP BX` and `CALL BX` retain their ModR/M forms. `FIXUP` adds the symbol to the relative addend, then on an undefined symbol sets error 100 and zeroes AX, clearing the complete displacement. The guest emits `E9 00 00` and `E8 00 00` for unresolved near targets regardless of literal terms, including `MISSING+3` and `CALL 3+MISSING`. The data fixture checks unresolved DB/DW/DM fields, deferred DM range checks, exact bytes and one undefined-symbol diagnostic per source line despite repeated missing operands. The pass-2 Y listing checks the unresolved near rows. Invalid segment-register targets are rejected without output bytes. Guest COM behavior remains open.

`test-asm-driver-host.sh` separately checks the ASM tail-only `/S` and `/SX` routes with a zeroed default FCB. It does not seed byte 17. These checks do not establish guest COM execution.

For the PRN selector, pinned `ASM.ASM` maps X to console output, Y to error-only console listing, P to printer output and Z to no listing device (lines 90-108). `EMARK` sets the console bit for an errored source line before `STRTLIN` and `OUTLIN` write it (lines 2438-2470, 2596-2616); `REPERR` emits the error prefix and selected text (2810-2840), and `FIXLINE` routes the source-line record through `EMARK` (2370-2376). Error 100 is `Undefined label` in the message table (3929-3933). The parent guest source at `c25a3a3db8856adb501757829742e81e401f8aac` used `Error line `, inserted the line number and colon, and named this error `Undefined symbol`; the full parent file was extracted with `git show` to external scratch for comparison. The guest now emits `***** ERROR:  Undefined label` with two spaces after the colon and CRLF, and pass-two Y routing retains the source-line listing controls. The two-pass CRLF driver asserts exact console bytes, Y-listing rows and unchanged HEX bytes for undefined-symbol and forward-range cases; mixed DB/DW/DM error selection and suppressed/non-file routes remain covered. Host extraction exercises guest functions but does not establish ASM.COM linking, runtime stack fit, DOS file I/O or guest execution.

The two-pass CRLF source-line driver also checks POP against the pinned GRP22 route at ASM.ASM:2248-2262. Exact bytes and locations cover direct memory, indexed displacement, BP+0, all eight word registers, ES/CS/SS/DS, and B/W-flagged memory. ASMLIN sets `MAXFLG=1`; GRP22 emits word POP encodings for either allowed flag. `POP AL` and bare `POP 1234H` each produce one error per pass and no bytes. The regression exposed bare-constant acceptance as direct memory and B/W flags treated as address expressions; the guest now rejects the former and consumes the flags before parsing the address. This host check does not execute ASM.COM.

The host source-line driver now covers stack-register forms for FXCH, FFREE,
FLD, FST and FSTP. `ST` defaults to ST(0); `ST(n)` accepts only 0 through 7.
Both passes check CRLF guest input, exact bytes and final locations, plus
rejection of out-of-range indexes, memory operands and extra operands. Each
accepted form emits the standard 9B WAIT prefix. In the pinned ASM.ASM,
FPREG at lines 931-963 defines the ST/ST(n) syntax and 0-7 limit; the x87
operand handler at lines 1370-1418 applies the one-register descriptor flag.
The descriptors at FFREE 3579, FLD 3613, FST 3669, FSTP 3671 and FXCH 3706
are all part of the original 70. The host driver implements their stack
register forms only. FLD/FST/FSTP memory forms and all other 8087 memory
operands remain unsupported.
This host evidence does not run the guest COM.

The A03 host driver recognizes the five repeat-prefix spellings in the pinned
ASM table: REP, REPZ, REPE, REPNZ and REPNE. They emit their original F3/F2
prefix byte as a source-line record, so a following string instruction receives
the prefix in the assembled byte stream. It also recognizes DI, DOWN, EI,
HALT, LOCK, UP and WAIT. These emit FA, FD, FB, F4, F0, FC and 9B; the
aliases reuse the existing CLI, STD, STI, HLT and CLD emission routes. INB,
INW, OUTB and OUTW accept the immediate-port and DX-port forms from the pinned
GRP4 routes, emitting E4/E5/E6/E7 plus the immediate byte, or EC/ED/EE/EF for
DX. The full source-line driver checks both passes and exact bytes, rejects
longer near-miss spellings. LOCK is emitted as a standalone F0 byte. Prefix attachment and segment-override syntax
remain unsupported, and this host test does not execute the guest COM. The
same driver checks ALIGN at odd and even locations. At an odd location it
advances the address without adding a data byte, matching ASM.ASM's DS pseudo
operation; at an even location it does nothing. The pinned GRP23 route at
ASM.ASM:2263-2287 assigns DB=1, DW=0 and DM=2. Only DW uses word output.
DB and DM emit bytes; DM ORs bit 7 into only the final value of the full
comma-separated list. Its numeric range requires a high byte of 00 or FF
(-256 through 255). Quoted strings emit bytes at every mode, including doubled
quote delimiters. The driver checks quoted semicolons, multiple list elements,
final numeric values, both DM byte-limit boundaries, oversized scalars, empty
DB/DM lists, trailing commas, exact bytes, listing locations and Intel HEX
checksums in both passes on CRLF input. It emits `41 3B 42 22 43 58 00 59 00
4D 3B CE` and checks `:0C010000413B422243580059004D3BCEC9`. A 17-byte DM fixture
checks the flush into two Intel HEX records without modifying emitted bytes.
The driver now checks SBC's SBB
encoding route, SEG segment-register prefix bytes, and ESC
register-immediate and memory forms with exact bytes and locations in both
passes. Negative cases cover mismatched SBC operands, a non-segment SEG
operand, and an out-of-range ESC first operand. The audit verifier now finds
the guest mnemonic lookup by function boundaries rather than fixed line
numbers, so insertions before the lookup do not create false misses. The
lookup remains textual: it does not prove emission, operand validity,
reachability, or guest COM behavior. These host assertions are not a full
reference comparison or guest executable test.
The same source-line driver checks the 15 added 8087 fixed-operation descriptors in both passes, plus the corresponding 15 FN spellings that omit the 9B wait prefix. These aliases do not increase the original descriptor count. The emitted bytes are checked against ASM.ASM's fixed operation bytes at lines 3534, 3550, 3554, 3567, 3606, 3653-3657, 3662, 3681-3683, 3696, 3710-3717; the wait-prefix behavior is checked separately. The stack-register cases cover FXCH, FFREE, FLD, FST and FSTP, with both passes checking exact bytes and locations. FNFLD, FNFST and FNFSTP register cases also check that the wait prefix is omitted. Together with the earlier matches, guest lookup covers 42 of 70 original descriptors, leaving 28 absent. Operand-bearing FLD1 and invalid FNWAIT remain rejected without bytes. These host assertions do not run a guest COM.


The host source-line driver now covers the pinned 8087 register arithmetic
routes for FADD, FMUL, FSUB, FSUBR, FDIV and FDIVR, plus FADDP, FMULP,
FSUBP, FSUBRP, FDIVP and FDIVRP. It checks both ST, ST(n) and ST(n), ST
operand directions where valid, exact 9B-prefixed bytes, per-line addresses,
CRLF input and both passes. FN-prefixed forms omit 9B; selected regular and
pop variants verify that path. Invalid missing, extra, out-of-range and
non-ST operands, plus invalid pop direction, are rejected in both passes
without bytes. The pinned `ASM.ASM` arithmetic descriptors are at lines
3582-3601; `NDPOP` parses the optional no-wait N at 1292-1303, `HAVNDP`
checks register count and direction at 1366-1418, and the `NOOPS` path applies
the reverse-direction bit at 1434. The source-line driver also checks the
memory forms of FADD, FMUL, FSUB, FSUBR, FDIV and FDIVR with S and L sizes,
including direct, based, indexed and BP-based addressing. Exact encodings and
line addresses are checked in both passes. FNDIV and FNDIVR fixtures verify
that FN arithmetic aliases omit 9B; in particular, `FNDIV S [BX+SI]` emits
`D8 30`. `MEMOP`/`FORMATTAB` at lines 1450-1518 determine format and opcode
fields, and `NOOPS` at lines 1432-1445 handles reversed subtraction and
division register routes. Unsupported sizes remain rejected. This is host
source-line evidence only; it does not run the guest COM.

The source-line driver also checks FLD, FST and FSTP memory operands. The
implemented sizes match `FORMATTAB` and the original descriptors: FLD and FSTP
accept S (real 32), L (real 64) and T (extended 80); FST accepts S and L. W is
invalid for all three, and so is FST T. Waiting forms emit
9B before the escape opcode; `HAVNDP` at lines 1366-1372 emits that prefix
unless the mnemonic is an FN spelling. The guest implements waiting and
FN-prefixed FLD/FST/FSTP memory forms. `MEMOP`/`FORMATTAB` at lines 1450-1518
select the original size/format encoding. `GETVAL` lines 499-514 selects no
displacement, signed disp8 or disp16. A known expression is narrowed when its
value sign-extends from 8 bits; an undefined symbol forces disp16, while a
known BP-based zero uses disp8 zero. The guest stores each pass-1 symbol's
source-line number with its value. That lets both passes recognize a backward
reference as already defined, while forward references retain disp16 after the
symbol table has been fully populated. The guest's shared `emit_mem_op`
narrows based displacements at -128 and 127, preserves direct addresses, and
uses disp8 zero for `[BP]`; a known based zero omits the displacement except
for BP. `test-asm-driver-host` checks exact bytes and line locations for
symbolic zero, BP zero, forward references, and backward symbols at -128,
127, -129 and 128. Its MOV/FLD fixture also checks that the forward symbolic
reference remains wide in both passes while the later backward reference is
narrowed. Numeric based addresses, direct addresses and `[BP]` remain covered.
The branch driver checks forward/backward JP/JMPS/JPE symbol paths, unresolved JP/JPE/LOOP placeholders, and retained range diagnostics for resolved short targets. These host checks do not run the guest COM.
The short-branch source-line fixture follows `FIXUP` and `DEFBYT` at
ASM.ASM:2391-2430. Resolved forward-symbol cases check +127, +128, +255 and
+256, plus -128, -129, -256 and -257, with exact bytes, diagnostics and Y
listing rows. The pinned 8086 path writes its clobbered AL on out-of-range
forward short branches: JP leaves EB, LOOP/JCXZ leaves the masked E0, and
conditional branches restore the displacement from DL. For displacements
Immediate and effective-address expressions now clear the whole encoded field
when pass 2 finds an undefined symbol. This includes a literal addend on
either side of the symbol; the pass-1 width of a forward displacement is
retained, and a defined symbol still contributes its value plus the addend.
The full source-line driver checks both operand orders, direct and indexed
memory, memory destinations with immediate operands, `TEST` and ALU
immediates, resolved-symbol controls, exact bytes and source locations, and
one undefined-symbol diagnostic for each erroneous line. The pinned path is
`GETVAL` at ASM.ASM:473-529, `PUTWOR`/`PUTBYT` at 1607-1660, `PUTADD` at
1674 onward, and `FIXUP` at 2391-2411. `FIXUP` first adds the constant to the
symbol value, then clears all of AX when the symbol is undefined.

outside -256 through +255, the earlier range jump preserves the low byte.
Known backward and numeric targets do not take this forward-fixup path.
Unresolved symbols retain the separate `Undefined symbol` diagnostic and
zero displacement placeholder. This remains host evidence and does not
execute ASM.COM.


## Reproduce the checks

From the [project](../README.md), use an unmodified checkout with LF line endings. Set `ref` to the absolute Microsoft repository path. The verifier needs Git, Perl and Digest::SHA. It does not invoke a compiler or emulator.

```sh
ref=/absolute/path/to/msdos-ref
git -C "$ref" rev-parse HEAD HEAD:v1.25/source
git -C "$ref" status --short -- v1.25/source
perl -c audit/verify.pl
perl audit/verify.pl "$ref/v1.25/source"
```

[verify.pl](verify.pl) checks the source set, EOF, range continuity, switch nesting, definitions, service order, candidate functions outside hosted blocks, script paths, ID references and local document links. It regenerates the four TSVs in memory and compares every byte, including the original and port digests. It prints all open counts by ID. Only use `--write` after reviewing a changed baseline and updating the manual maps. Run without the option afterwards. Textual checks cannot establish functional equivalence or validate a human mapping. Source extracts in the inventories carry the [Microsoft MIT notice](source-notice.txt).


The source-line host driver now checks the 11 integer-memory descriptors from
ASM.ASM: FILD, FIST, FISTP, FIADD, FIMUL, FISUB, FISUBR, FIDIV, FIDIVR,
FICOM and FICOMP. Both passes check 37 instruction locations and 110 emitted
bytes, including the WAIT prefix for waiting forms and its omission for FN
aliases, including FNICOM and FNICOMP. The fixture includes FILD L, encoded as `9B DF /5`, and FISTP L,
encoded as `9B DF /7`; `HAVNDP` lines 1366-1371 controls the prefix, `MEMOP`
and `FORMATTAB` lines 1452-1503 combine the integer format with the
instruction descriptor, and the integer routes are listed at lines 3583-3605.
Invalid extended sizes and non-memory or extra operands are rejected in both
passes without emitted bytes. The capture arrays each hold 128 entries, above
the 110-byte and 37-address fixture totals; the host harness prints the byte
or address index, actual value and expected value on a mismatch. This is host
source-line evidence only and does not run the guest COM.


The comparison/control and memory-only forms add the remaining guest lookups in this table. FCOM, FCOMP and FCOMPP accept their pinned one-register, sized-memory and no-operand routes; FDISI, FENI, FINIT and FXAM use fixed no-operand encodings, with the corresponding FN aliases omitting 9B. The memory-only descriptors FBLD, FBSTP, FLDCW, FLDENV, FRSTOR, FSAVE, FSTCW, FSTENV and FSTSW use `NEEDOP+MEMORY` with a fixed opcode and ModR/M digit, not `REAL`, `INTEGER` or the memory-format bit. ASM.ASM:1452-1487 routes these through `PUTMEM`; only descriptors carrying bit 20h enter `GETFORMAT` and consume W/S/L/T flags. The guest therefore ignores a size flag on these nine operations, and [compare-asm](../tools/ref125/compare-asm.sh) checks that against the original. Its host driver checks all nine regular descriptors and six available FN aliases, with exact bytes and locations in both passes. It rejects non-memory forms. FOP is not an instruction route: ASM.ASM:1348-1359 sends its special descriptor to `OPERR` when no N was parsed, while FNOP emits 9B D9 D0. The verifier records FOP as `intentional rejection`, separate from supported lookup hits. These are host source-line checks, not a guest COM execution result.

The source-line fixture now checks omitted operands against the pinned
`NDPA`/`NDPC` descriptors and `NOOPS`: FADD, FMUL, FSUB, FSUBR, FDIV, FDIVR,
FCOM and FCOMP default to ST(1), with reverse-direction bits for subtraction
and division. Their FN aliases omit 9B; pop arithmetic still needs valid
explicit operands. The real-memory `FORMATTAB` cells reject W for FLD and
FSTP; integer FILD and FISTP W forms remain covered separately. FNNOP remains
the NDPN descriptor's no-wait D9 D0 form, while FNOP uses NDPO's special
route and emits 9B D9 D0. The fixture asserts exact bytes and locations in
both passes and includes invalid controls. It runs the guest source-line
driver on the host, not ASM.COM.

The source-line driver also checks a mixed-location fixture against the pinned
ASM.ASM behavior: ORG changes logical labels and listing addresses, PUT changes
Intel HEX output addresses, and data emission advances both counters. The case
uses ORG 100H, PUT 300H, ORG 102H and PUT 201H, with label BACK at 0100H and a
backward JMP encoded as E9 F9 FF. It compares all three exact Intel HEX records:
`:0101000011ED`, `:020300002233A6` and `:0402010044E9F9FFD4`, each with CRLF.
The harness executes the guest pass driver and HEX record formatter on the host,
not the guest COM.


The location-counter checks now cover the reference's no-PUT initialization
(`HEXADD=OBJECT=100H`, ASM.ASM:34, 2375) as well as PUT and ORG transitions.
With ORG 100H followed by ORG 110H and no PUT, the guest keeps listing and
symbol addresses at 0100H and 0110H while physical output continues from
0100H. The exact record is `:080100001122E9ECFFE9F9FF0F`. A forward JMP from
0100H to the label at 0110H remains E9 0D 00 when PUT moves following output
to 0300H; records are `:03010000E90D0006` and `:02030000334484`. The prior
fixture checks PUT 0300H then ORG 0102H and PUT 0201H, including its backward
JMP and all three checksums. These behaviors follow pass-2 DORG/DPUT at
ASM.ASM:2501-08, relative fixups at 2388-2416 and output initialization at
2375. Guest ORG and PUT reach `parse_expr` through `do_location` in
`asm/src/main.and`;
missing operands and malformed numeric operands are checked in both passes at
`tools/test-asm-driver-host.sh:1233-1275`. The harness runs the guest source
line driver and record formatter on the host; it does not run ASM.COM.

The forward-fixup path for DM marks bit 7 on the constant part before adding
a resolved forward symbol, matching `ENDDAT` at ASM.ASM:2275-2282 followed by
`FIXUP` at 2391-2411. The source-line host fixture checks `DM 1+FORWARD` on
both sides of the forward definition and asserts exact bytes `01 00 81`.
For an unresolved DM symbol, `FIXUP` clears the full field after the DM marker
and addend have been formed, so `DM 1+MISSING` emits `00` with one pass-2
undefined-symbol error. The mixed unresolved DB/DW/DM fixture checks zeroed
fields, followed resolved constants and `DM MISSING+1234H`, which must not
trigger the pass-1 byte-range diagnostic. The existing numeric boundary
fixture checks -256 and 255, with exact output `00 FF 00 FF 34 B4`; oversized
resolved values remain rejected. These tests run the guest source-line driver
on the host and do not execute ASM.COM or DOS.

The host source-line driver now exercises record formatting after both assembly
passes. The pinned ASM buffer is `26*2 + 5*2 + 3 + EXTRA` bytes at ASM.ASM:32;
`CODBYT` starts a record at HEXCNT=-5 and `HEXBYT` flushes at count 26
(lines 2865-2921). The fixture emits 27 bytes from ORG 100H and checks exact
addresses 0100H and 011AH, the 26-byte and one-byte records, both checksums,
CRLF, the ten-zero type-00 terminator and trailing Ctrl-Z. The guest
HEX2BIN parser stops on a zero count before reading the type (HEX2BIN.ASM
lines 103-110, `hex2bin/src/main.and` lines 368-379), so this terminator ends
conversion without changing the consumer. The host test calls the guest
formatter; it does not execute either COM program. The QEMU guest consumer
check remains open.


The additional two-pass CRLF fixture spans a full 26-byte record across two
source lines, then checks the next byte as a partial record. It also traces
`ORG`, `DS` and `PUT` independently: `ORG` changes the logical PC without
moving the output address, `DS` advances both counters and splits the record,
and `PUT` changes the next output address. The exact HEX stream is
`:1A0100004142434445464748494A4B4C4D4E4F505152535455565758595A06`,
`:03011A0021AABB5C`, `:01011F00CC13` and `:01030000DD1F`, followed by
`:0000000000`, CRLF after each record and a final Ctrl-Z. Record data is capped
at 26 bytes: `CODBYT` opens with HEXCNT=-5, the five count/address/type bytes
bring HEXCNT to zero, and `HEXBYT` calls `ENHEXL` when 26 data bytes have been
added (`ASM.ASM:32,2863-2921`). This asserts cross-line accumulation, the full
flush, partial flushes on discontinuity and at end, output record addresses,
checksums and EOF. The reference's `DORG` only writes PC (`ASM.ASM:2492-2505`);
`DPUT` only writes HEXADD (`ASM.ASM:2506-2508`). Extracted guest source runs
on the host; this does not execute ASM.COM or prove linking and runtime stack
fit.

The same driver checks a 36-byte source line across seven-byte listing rows.

It compares all row addresses and bytes, requires the source text on the first
row only, and checks a following source line with no emitted bytes. The
expected listing is byte-for-byte, including CRLF. The 36-byte fixture also
checks both complete Intel HEX records, their checksums, the ten-zero
type-00 terminator and Ctrl-Z. The 27-byte record fixture remains the stream
exported to `test-asm-hex2bin-roundtrip-host.sh`; the larger listing case does
not replace that round-trip input. This is host source-line evidence, not a
guest COM result.


`tools/test-asm-hex2bin-roundtrip-host.sh` now takes the formatter's captured
stream from that source-line driver and compiles the actual guest
`hex2bin/src/main.and` conversion functions for the host. The harness replaces
only FCB/DTA and console operations. It checks the 27 original bytes, the
0100h-to-zero default adjustment, a +0010h adjustment with zero-filled prefix,
a segment limit that ends the output,
a zero-count type-02 record followed by data, and a malformed data nibble.
The data after zero count is ignored and the malformed digit is rejected,
matching the read-only reference's `READHEX`/`HEXCHK` routes in
HEX2BIN.ASM:84-92 and 147-162. This is still a host parser test, not a guest COM run.
Existing guest output expectations were inspected and left unchanged; the
QEMU guest consumer check remains open.


`asm/build.sh` now runs `tools/check-asm-footprint.sh --linked` against the
COM and map from its immediately preceding WLINK invocation, before reporting
or hashing the artifact. `tools/test-asm-footprint-host.sh` checks this build
wiring and exercises the checker with synthetic OpenWatcom map fixtures. This
host regression does not establish that the current ASM source links or that
its guest executable runs; runtime stack use remains unmeasured.


The PUSH source-line fixture checks all eight word registers (`50`-`57`), ES/CS/SS/DS (`06 0E 16 1E`), direct memory (`FF 36 34 12`), indexed memory (`FF 77 04`), BP zero (`FF 76 00`) and B/W-flagged `[BX]` (`FF 37`) in both passes. The pinned `GRP2` route at `ASM.ASM:1700-1713` sends memory through `PMEM` and word registers through `PXREG`; `PUTADD` at 1663-1692 emits the addressing mode and displacement. The guest also accepts the four segment-register push opcodes. Bare constant `PUSH 1234H` and byte-register `PUSH AL` are rejected with exact `Invalid operands` diagnostics and no output. `do_push` now consumes B/W flags before parsing memory and rejects a bare constant rather than treating it as direct memory. This is host evidence only; ASM.COM execution and linking remain open.


The INC/DEC source-line fixture follows GETOP and GRP8 in the pinned
ASM.ASM:391-468 and 1884-1928. The mnemonic table routes INC (`41H`) through
GRP8 at 3128-3132 and DEC (`49H`) through GRP8 at 3071-3074. Its `ONEOP` path
distinguishes byte from word registers; `ROP` emits `40H+reg` for INC and
The GRP10 source comparison is now explicit in the host source-line test. At pinned `ASM.ASM:1929-1950`, the handler calls `GETOP`, checks the first operand's type against `XREG` or `REG`, then calls `GETOP` again for the second operand. The mnemonic table routes `MUL` and `DIV` at 3144-3148 and `IMUL`/`IDIV` at 3075-3076 and 3316-3317. The guest now accepts those accumulator-first pairs: AL selects F6 and byte width; AX selects F7 and word width, including for memory operands. The former one-operand guest forms remain an extension and are not attributed to SCP GRP10. The CRLF two-pass fixture checks exact bytes, addresses and invalid-first-operand diagnostics; this does not run ASM.COM.

`48H+reg` for DEC when the operand is a word register, while byte registers
use `FE C0` through `FE CF`. Thus DEC AX is `48`, not `FF C8`. For memory,
MOP uses `[FLAG] & 1` at 1912-1920: B selects `FE`, W selects `FF`, and GETLAB
initializes the flag to `-1` (no size flag) at 1196-1200, making unflagged
memory word-sized. The two-pass CRLF fixture checks all eight byte registers,
all eight word registers, flag-on-register controls, direct and based memory,
B/W flags and exact source locations. Segment registers and bare constants
produce two-pass `Invalid operands` errors and no bytes. This is host evidence
only; linking and ASM.COM execution remain open.


The unary source-line fixture compares NOT, NEG, MUL, IMUL, DIV and IDIV with
pinned `ASM.ASM`. The mnemonic entries route NOT/NEG to GRP9 at lines
3337-3342, MUL/DIV to GRP10 at 3144-3148, and IMUL/IDIV to GRP10 at
3316-3317 and 3075-3076. GRP9 and ONEOP at 1888-1928 reject constants and
segment registers, select F6/F7 from register width, and take memory width
from `[FLAG] & 1`; GETLAB initializes unflagged memory to word width at
1196-1200. Both CRLF passes check byte/word registers, B/W-flagged register
controls, direct and indexed memory including BP, unflagged and sized memory,
exact bytes and locations, and invalid operand diagnostics. The parent
source fails the new pass-1 assertions: an unflagged memory operation emits
an error and leaves LC short. This is host evidence, not ASM.COM execution.

The shift/rotate source-line fixture compares the eight GRP12 spellings in the
pinned ASM.ASM mnemonic table (`ROL`, `ROR`, `RCL`, `RCR`, `SHL`, `SAL`, `SHR`,
`SAR`; lines 3388-3456) with the handler at 1955-1975. The original accepts an
omitted count as one position and explicit CL, but not an immediate count or
explicit `,1`. The guest now handles omitted counts, correctly classifies CL
as the byte-register operand, retains `,1` as a guest extension, and rejects
other immediate counts. B/W memory flags select byte or word, and unflagged
memory is word-sized. Register width takes precedence over a conflicting B/W
flag. The CRLF two-pass fixture checks every group, omitted, `1`, `CL` and
rejected `2` counts, direct memory and BP-based forms, conflicting register
flags, exact bytes, locations and diagnostics. Its bytes are `D1 C0 D1 CB D3
D1 D0 26 34 12 D1 66 00 D2 6E 04 D1 7A 08 D1 E0 D2 F8` at locations `0900`,
`0902`, `0904`, `0906`, `090A`, `090D`, `0910`, `0913` and `0915`. Invalid
second-register and memory operands produce `Invalid operands`; count 2
produces `Shift count must be 1`. This is host source-line evidence, not
ASM.COM execution.

The source-line driver also checks LEA, LDS and LES against `ASM.ASM`'s
GETOP/GETOP2 operand classes (391-478), GRP6 dispatch (1860), mnemonic routes
(3261-3272, 3740-3755), and PUTADD displacement emission (1674-1700). The
reference treats bracketed addresses as memory and unbracketed expressions as
immediates; GRP6 requires a 16-bit register destination and a memory source.
The guest previously accepted an unbracketed constant as a direct address for
all three instructions. It now rejects that path and consumes the allowed B/W
size flag before the destination. Two-pass CRLF fixtures check direct memory,
register-pair addressing, BP's mandatory zero displacement, signed -128 and
+127 displacements, disp16 at +128, B/W flags, forward and backward direct
address fixups, exact emitted bytes, locations, and errors for byte-register,
register-source and memory-destination forms. This is host execution of
extracted guest code, not ASM.COM execution.

The XCHG source-line check follows the pinned table's GRP3 route at ASM.ASM:3505-3513. RR/RR1 at 291-315 emits register pairs with the first register in ModR/M reg and the second in r/m. If either word operand is AX, the original handler emits 90H+reg in either operand order. The guest previously used ModR/M for those accumulator pairs, reversed register fields, and failed to consume B/W flags. The CRLF two-pass host fixture checks both AX/BX orders (`93`), AX/AX (`90`), non-AX word order (`87 D9`, `87 CB`), byte register order (`86 C1`, `86 C8`), direct memory in both directions, BP and indexed addressing, accepted B/W flags, and invalid mixed-width, segment, bare-constant and memory-memory pairs. Other exact bytes include direct `87 06 34 12` and indexed `87 40 04`. This runs extracted guest functions on the host, not ASM.COM.



The two-pass MOV fixture now compares `do_mov` with the pinned `GETOP` and `GRP1` routes (`ASM.ASM:269-373,1505-1524,3311-3317`). Accumulator direct loads and stores use short `A0`-`A3` forms; other register/memory directions retain `8A`/`8B`/`88`/`89` with the destination in ModR/M `reg`. Segment transfers use `8C`/`8E`, cover CS as source and reject CS as destination. Memory immediates select `C6 /0` for B and `C7 /0` for W or the default word width. CRLF pass fixtures assert exact bytes (including byte/word register directions `88 D8` and `89 DA`), locations, invalid width combinations and the repeated `Invalid operands` diagnostics. This runs extracted guest source on the host only; ASM.COM linking and guest execution remain open.
The TEST comparison follows the pinned T4 mnemonic entry and GRP20 at ASM.ASM:3490-3495 and 1986-1999. MROPS handles matching register/register and register/memory pairs, with the register in ModR/M reg; it accepts either memory/register order. IMMED/AIMM emits A8/A9 for AL/AX immediates and F6/F7 /0 for other registers and memory. Memory defaults to word width and its B/W flag selects byte or word; register width must match any supplied flag. The two-pass CRLF source driver checks accumulator immediates, non-accumulator register immediates, both memory/register orders, memory immediates, B/W selection, direct/indexed/BP addressing, exact bytes and locations. Mismatched register widths, contradictory flags, segment and memory/memory operands report exact `Invalid operands` diagnostics. An undefined immediate emits a zero word and reports `Undefined symbol`. The parent handler fails with five errors and a short location count. This host evidence does not establish linking or ASM.COM execution.


The INT and return fixture compares the guest with the pinned `ASM.ASM` GRP18 and GRP16 routes. GRP18 at `ASM.ASM:2158-2176` checks `DLABEL` before testing the value 3: only a resolved full value of 3 uses `CC`; every other accepted vector emits `CD` and calls `PUTBYT`. `PUTBYT` at `ASM.ASM:1617-1636` accepts values whose high byte is `00` or `FF`, so the inclusive range -256 through 255 is accepted and the low byte is emitted. Known 256 and -257 report error 31 after `CD` has already been emitted. A forward out-of-range value reports error 101 in pass 2 and retains the two-byte form, including the resolved low byte. The CRLF driver checks known -256, -1, 255, `0FF03H`, 256 and -257, along with isolated forward EQU values -256, -1, 255, -257 and 257; each forward fixture checks the resolved symbol, exact bytes, diagnostics and source address. `find_sym` now tracks presence separately from its 16-bit value so `FFFFh` is not confused with an absent symbol. A prior `EQU 3` uses `CC`, and an unresolved operand retains `CD 00` with its pass-2 undefined-symbol diagnostic. INTO and IRET use fixed `CE` and `CF` bytes (ASM.ASM:3138-3154). GRP16 emits omitted near RET as `C3`, immediate near RET as `C2 iw`, and the `L`-flag far forms as `CB`/`CA iw`; the guest accepts both `RET L` and `RETF` spellings. Missing, register and extra operands emit no bytes. This exercises extracted guest code on the host and does not link or run ASM.COM.


The source-line driver now checks control transfers against pinned `ASM.ASM:2001-2054` GRP14 and GETOP's CONST, REG, SREG and XREG classes. CONST with a comma emits direct far `CALL ptr16:16` (`9A 00 06 0B 06` at 0601H) or `JMP ptr16:16` (`EA 0B 06 00 06` at 0606H); unresolved pointer components are independently zeroed and each reports `Undefined symbol`. Without a comma, the existing relative near `E8`/`E9` path remains. XREG accepts near register-indirect forms, while byte REG and SREG are rejected. Memory indirection emits near `CALL /2` and `JMP /4`, and `L`-flagged far `CALL /3` and `JMP /5`. Exact CRLF two-pass bytes include near `CALL [BX]` = `FF 17`, near `JMP [BP+SI+4]` = `FF 62 04`, far `CALL L [BP+BACK]` = `FF 9E 80 06`, and far `JMP L [BX+FUTURE]` = `FF AF 8E 06`; locations and both symbol values are asserted. Far-indirect byte and segment-register operands, and `L` applied to an immediate near target, produce `Invalid operands` in each pass without bytes. The driver also checks the direct far-pointer fixture's labels and locations. This is host execution of extracted source-line code, not ASM.COM; linking, dynamic stack use and guest execution remain open.


The conditional-assembly comparison follows the pinned `ASM.ASM` routing of `IF` through GRP5 (`1814-1823`) into `IF` and the skipped-line scanner (`2288-2332`); `ENDIF` maps to error 36 when `IFFLG` is zero (`2327-2332,3925`). No `ELSE` descriptor appears in the reference table. A nonzero IF expression increments the active nesting count. A zero expression scans lines until the matching ENDIF, counting nested IF tokens without evaluating skipped expressions or entering labels. The reference accepts EOF with an open IF without issuing a conditional error; EOF while scanning a false IF reaches `END`. The host source-line fixture checks these cases in both CRLF passes, including exact emitted bytes and locations, skipped undefined symbols and labels, unmatched-ENDIF diagnostic bytes and END termination. `ELSE` is checked as an ordinary label. This is extracted guest-code evidence and does not execute ASM.COM.

The source-line host driver also checks EQU handling against the pinned
`ASM.ASM` GRP5 sequence (lines 1791-1796, 1838-1845): bare and colon forms,
prior definitions, forward and missing dependencies rejected in pass 1, and
duplicate definitions preserving the earlier value. It asserts exact symbol
values and CRLF diagnostics in both passes. Pass 2 never repairs a rejected
EQU. This does not establish ASM.COM execution.


The guest source now validates the GRP5 `ORG`, `PUT` and `DS` expression before
changing either counter. Pinned `ASM.ASM:1791-1859` routes all three through
`GETOP` and requires a constant operand; `SPCFUN` at `2492-2508` changes PC
for `ORG`, HEXADD for `PUT`, and both for `DS`. The host driver checks prior
`EQU` values and literal arithmetic, and accepts a prior ordinary code label
in `DS $-BACK`, `ORG BACK+4` and `PUT BACK` across both CRLF passes. The
positive case checks `BACK=0100H`, logical location 0104H for the final data
byte, output location 0100H, and exact HEX records `:0101000011ED` and
`:0101000022DC`. Forward-label `ORG`/`DS` and undefined `PUT` report on pass
2. Invalid directives do not move either counter, leave the later label at
0100H, and preserve the exact `:020100001122CA` HEX record and checksum.
This is extracted guest source on the host; ASM.COM execution and linking
remain open.


The guest ASM parser now enforces the pinned unresolved-expression limits:
`NOCON` rejects subtraction of unresolved terms, `GETFACT` rejects unresolved
multiplication or division on either side, and `UVAL` allows no more than one
unresolved name in an expression (`ASM.ASM:525-627,673-680`). The full CRLF
source-line host driver checks accepted `FWD-1` and `FWD+2*3`, resolved names,
and independent comma operands. Rejected `1-FWD`, `FWD*2`, `FWD/2` and
`FWD+ALT` are checked in both passes for exact `Syntax error` bytes, emitted
data and source addresses. This is extracted guest code on the host, not an
ASM.COM execution result.


SEG now follows the pinned GRP21 operand contract at `ASM.ASM:2235-2247`:
GETOP's SREG class is required and the segment number is packed with the
26H base. ASMLIN allows B/W flags (`MAXFLG=1`, lines 1226-1238), so the guest
uses its size-aware operand parser for those forms. Empty SEG operands now
produce the operand diagnostic instead of no output and no error. The
source-line host regression checks all four segment prefixes, flag placement,
extra operands, invalid register/constant/memory forms, exact diagnostics,
retained bytes and the next label in both CRLF passes. It does not run
ASM.COM.

The guest END dispatch now matches the pinned `ASM.ASM` path: the mnemonic
entry points directly to `END` (`ASM.ASM:3103,2343-2352`), so operands are
not parsed and subsequent source is not assembled. A two-pass CRLF fixture
checks `END MISSING + BAD`, zero diagnostics, prior bytes and exact HEX
record/checksum/terminator bytes: `:0101000011ED` (checksum `ED`), `:0000000000`, CRLF after each record, then byte `1A`,
plus an ignored trailing label. Separate fixtures exercise a final physical
line without CRLF and the Ctrl-Z truncation performed by `load_source`.
Running this expanded driver against the full parent guest at
`a4c811c2b664f4453c48385a0f3a9e3ece810537` fails in pass 1 because the old
END parser reports `Bad number` for the operand. These are extracted guest
source checks on the host; the loader's FCB I/O and guest ASM.COM execution
remain unverified.

The ASM host source-line fixture compares PRN layout with pinned `OUTLIN`,
`OUT10`, `STRTLIN` and `LIST` in `ASM.ASM:2511-2537,2554-2585,2587-2618`.
The reference's five-character decimal field leaves its ten-thousands position
blank below 10000 and emits four lower digits with zeroes. The guest now keeps
a separate original source length before `strip_comment` shortens the parser
line, so comment text remains in PRN output. CRLF two-pass fixtures check the
address and seven-byte byte columns, continuation rows, no-byte rows, full-line
and tab-indented comments, exact source columns, and line-number transitions
at 9/10 and 99/100. The existing errors-only fixture checks unresolved JP,
JPE and LOOP rows and unchanged Intel HEX output. A run against the full parent
guest from `git show 835aa61480e252e07a10df8eeb3df4bb398c3781:os/dos/1.25/asm/src/main.and`
fails the updated exact PRN assertion. These checks execute extracted guest
source on the host; they do not establish a linked guest executable or runtime
stack fit.


The two-pass CRLF source-line driver includes a full-row PRN regression for
`EQU`, `ORG`, `PUT`, `DS` and label-only lines. Pinned `ASM.ASM` pass two calls
`STRTLIN` before `OUTLIN`, then dispatches `DORG`, `DDS` or `DPUT`
(`EMARK`/`SPCFUN`/`DORG`/`DDS`/`DPUT`, lines 2443-2508). The listing address
is the logical PC at the start of each line. Thus an `ORG` row contains the
old PC, and the following row contains the new PC; `PUT` and `DS` rows show
the current PC, while a label-only row shows the label value. `DS` advances
both logical and HEX locations. After `PUT 300H` and `DS 2`, the fixture checks
the exact HEX record `:01030200AA50`, plus all CRLF listing bytes, decimal line
fields, spacing and original source text. The current guest already matches
this behavior, so the change is test and audit coverage only. Extracted host
source does not establish COM linking, runtime stack fit or guest execution.


The late-error Y-route fixture now covers `EMARK`, `OUTLIN` and `REPERR`
ordering at the pinned `ASM.ASM:2438-2470,2596-2616,2810-2840` paths. DB
errors after 7 and 14 output bytes, labeled DW undefined-symbol errors, and
labeled DM forward-range errors check that the complete error source row and
every continuation row appear exactly once. DW and DM fixtures put a JPE after
the error line and assert branch bytes plus following data. The replay is
restricted to DB/DW/DM source lines and captures listing output without
re-emitting object bytes or running lines with side effects. Normal PRN and
HEX output remain checked. The full guest source from parent `216e721` fails
the DB late-error check because the first seven-byte listing row is absent.
These are two-pass CRLF host-extracted source checks, not ASM.COM execution;
linking and runtime stack fit remain open.

The 2026-12-27 source-line check adds mixed and repeated pass-two fixups on DB rows. The guest keeps one final pending fixup class per data line, so `DB MISSING,FWD` with `FWD EQU 257` reports the forward range error once, while `DB FWD,MISSING` reports the undefined symbol once. Repeated unresolved and out-of-range fields are counted once in pass two; the valid following DB bytes remain present. This follows pinned `ASM.ASM` `FIXLINE`/`FIXUP`/`RNGERR` (2370-2430) and `REPERR` (2810 onward). Pass-one diagnostics remain a distinct pass result. The check is host execution of extracted guest code, not ASM.COM execution.

### ASM finalization check

The guest ASM final count is compared with pinned `FINI`/`PRTCNT` at
`ASM.ASM:2646-2657`, `OUT10` at `2554-2585`, `LIST` at `2587-2618`, and
`REPERR`/`ERRTAB` at `2810-2840` and `3898-3941`. The source-line
host driver exercises real CRLF input in both passes, checks a 26-byte data
record followed by a one-byte record, and compares the complete Intel HEX
stream, including the ten-zero type-00 terminator, CRLF and Ctrl-Z.

The separate output-boundary harness seeds the production count formatter
with zero, one and two errors, then asserts exact summary bytes and console,
PRN-file and printer routes. It also drives the production PRN byte writer
for 127, 128 and 129 bytes, checking every byte and the one-byte FCB write
count. Suppressed output is checked for zero writes. The pinned listing path
buffers 128 bytes before `FLUSHBUF` (`ASM.ASM:31-32,2596-2630`), while the
guest configures FCB record size 1 and calls sequential write for each output
byte. These host checks validate the guest contract, not DOS's internal
128-byte sector buffering. They do not establish ASM.COM linking, DOS record
behavior or runtime stack fit.


`test-asm-prn-finalization-host.sh` compiles the production `main` output
finalization statements, the guest `report_error_count` and the guest HEX EOF
writer after extracting them from `asm/src/main.and`. A pass-two fixture
produces a nonzero error count. The harness checks the PRN byte stream, HEX
Ctrl-Z, summary/close event order, retained HEX and PRN outputs on ordinary
assembly errors, and that there are no FCB calls after close. Its I/O-failure
case checks the distinct write-error message and cleanup of opened outputs.
A source-order assertion confirms the pass-one error return precedes output
creation, so that path opens no files. The source-line driver separately
checks explicit pass-two diagnostic fixtures. This is host-extracted guest
logic; it does not check DOS record padding, linked ASM.COM stack fit or guest
file I/O. Guest finalization follows the pinned `FINI` ordering
(`ASM.ASM:2646-2717`): summary, HEX terminator, HEX close, file-only PRN
Ctrl-Z, PRN close. The complete parent guest source from `c37032cf` fails the
retention assertion (exit 19); the changed source passes. Console and printer
routes receive no file marker. See [PARITY.md](../PARITY.md).

`test-asm-creation-host.sh` compiles the production `create_output` and
`run_output_passes` functions extracted from `asm/src/main.and`, with DOS FCB
calls stubbed. It injects independent AH=16h failures for HEX and PRN and
checks the returned DOS failure status, exact `Cannot create output file`
diagnostic, deletion only of the output whose create succeeded, and that no
FCB writes, pass two or record reset occur. It also checks success, both-file
suppression, X/Y/P non-file PRN routes, and pass-one rejection with exact
`Assembly errors` output and no file calls. The full parent guest at
`a568e878e579b90c53cdc543559a95c4e68886d7` already had the same creation
failure control flow: after HEX creation failed, the parent still attempted
PRN creation. The parent source was captured in the approved external scratch
path with `git show`; running this test against that full source fails at
assertion 3 because PRN should not be attempted after HEX creation fails. Pinned `ASM.ASM`
`MAKFIL` (`195-208`) calls `PRERR` immediately when AH=16h reports failure;
`PRERR` prints its message and invokes INT 32h to terminate. `MSDOS.ASM`
CREATE (`1123-1175`) returns AL=FFh on failure and reaches `FREESPOT` only on
success. The guest now stops after a failed HEX create and, if PRN creation
fails after HEX succeeded, removes only the successfully created HEX file.
These are host-stubbed checks, not live DOS I/O or ASM.COM execution. Linking
and stack fit remain open.


## ASM source FCB reads

Pinned `ASM.ASM` declares `BUFSIZ=1024` at line 31. `NEXTCHR` sets the DMA
address to `SRCBUF`, calls FCB sequential read at lines 224-253, and substitutes
Ctrl-Z only when DOS returns status 1 (no record read). The kernel's
`fcb_read_seq_far` in `../src/main.and` returns 0 for a complete
record, 1 when already at EOF or when the cluster chain ends before the file
size, 3 for a partially read final record (zero-fills
the rest of the DTA), 2 when the record cannot fit the DTA segment, and `FFh`
for a disk read failure. The ASM guest accepts 0 and 3, scans the padded
partial record for Ctrl-Z, and now marks other statuses as a source read error
rather than treating `FFh` as EOF. It reads 512-byte records, so a read never
spans two clusters, and on status 1 compares the bytes loaded with the FCB file
size. A mismatch is a source read error. `load_source` retains its 28,671-byte
usable capacity in the 28,672-byte buffer, including the terminating zero.
The guest closes the FCB once after every successful open, including EOF,
Ctrl-Z, capacity overflow and read failure. It does not read or close after an
open failure. A nonzero close status sets `LOAD_ERROR` to the source-read-error
state, and `main` checks that state before either pass or output creation. The
pinned assembler does not close its source FCB; checking close failure is an
intentional guest policy, not parity behavior.

`tools/test-asm-source-load-host.sh` extracts the production guest
`load_source` function before compiling its host harness and stubs FCB/DTA
calls. It checks open failure call counts, complete and partial physical EOF,
statuses `02h` and `FFh`, Ctrl-Z, records containing CRLF at offsets 127/128
and 255/256, exactly 28,671 bytes, 28,672 bytes, late read failure and failed
close. The tests check that one-over sets the overflow flag rather than silently truncating. The full source-line driver extracts
production `load_source` and feeds its buffer directly into both production
`run_pass` calls without reseeding `SRCBUF`. Its FCB/DTA shim places CR at byte
127 and LF at 128. It checks `JP TARGET` resolves to 0103H, then verifies the
same pass-two bytes `EB 01 90 90` through the production HEX record formatter
and EOF writer. The exact stream is `:04010000EB019090EF` and
`:0000000000`, each CRLF-terminated, followed by Ctrl-Z. Additional fixtures
check ignored source after Ctrl-Z and an FCB failure after a complete first
record; the failure leaves the pass and HEX output path untouched. The
formatter-to-guest-HEX2BIN roundtrip remains covered by
`tools/test-asm-hex2bin-roundtrip-host.sh`. These are source-extracted host
checks, not guest ASM.COM execution or real DOS file I/O.

For ASM output finalization, the guest checks sequential-write statuses and
both FCB close statuses. The production host harness injects write failures
for HEX and PRN and close failures for HEX and PRN, checks event order and the
`Error writing output` result, then confirms successful close and that ordinary
assembly errors retain output. SCP's corresponding output sequence is at
`ASM.ASM:2669-2685,2704-2714,2924-2955`; the DOS FCB close/write status paths
are at `MSDOS.ASM:1013-1101,1401-1450`. This harness stubs DOS calls and does
not run the guest COM.


`tools/test-asm-main-host.sh` extracts the production ASM `main`, kernel AH=29h
parser and parser state, `find_file`, `fcb_open`, `allocate`,
`read_fat`/`load_fat`, `write_fat`, `fcb_close`, and sequential FCB read/write
routines. Segmented-memory operations, directory metadata, synthetic sector
I/O and output/device endpoints are in-memory adapters. Production output
allocation assigns distinct clusters 3 and 4. Close writes the production FAT
image to both FAT sectors 10 and 11, then commits both directory entries and
32-bit sizes. The fixture checks packed source/output entries in both copies,
the independent chains, free neighboring cluster 6, sizes 31 and 155, and every
persisted HEX/PRN byte against its separate output capture. It clears FAT, FCB
staging, data-sector and DTA caches before reopening through production
`load_fat` and FCB lookup/read; reload reads FAT sector 10, and both output byte
streams match. Ten sector writes are observed. The 1,052-byte source remains
fragmented across clusters 2 -> 5 -> 7 -> FFFh and is byte-for-byte unchanged.
The ordinary `TEST.ASM` case also checks exact HEX bytes and Ctrl-Z, PRN summary
and Ctrl-Z, completion state, and close counts. This uses synthetic I/O; it
does not execute ASM.COM or establish a linked runtime stack fit. `TEST.BDE`
checks source drive B, output drives D and E, and exact FCB names/extensions
in selector-only mode; D and unsupported E trigger no destination disk writes.
`TEST.AZZ` checks suppressed outputs; `TEST.AQA` and source-read failure stop
before output creation.
`TEST.AAX`, `TEST.AAY` and `TEST.AAP` send X, Y and P through production
`main` and `select_io`. A dedicated source fixture places CR at offset 127 and
LF at 128, ends within a 128-byte FCB record, checks zero-padded DTA bytes and
the sequential FCB cursor, then verifies Ctrl-Z suppresses trailing source
with exact HEX bytes. The pinned `BEGIN` selector reads extension fields at
`ASM.ASM:72-108`; `EMARK` selects errors at 2438-2470, `LIST` routes each
output byte at 2587-2618, and `FINI` writes the summary and closes outputs at
2646-2717. The X/Y/P fixture compares X console and P printer bytes, checks
exact P console bytes, confirms clean Y creates no PRN file or printer output,
and sends a pass-two undefined label through Y. That failure checks exact
`***** ERROR:  Undefined label\\r\\n` bytes, one error, retained HEX with
Ctrl-Z, and no PRN FCB or printer writes. The `b:MiXeD.bCd` case checks the parser's case-folded, space-padded name,
source drive B, ASM source extension, output drives C and D, and exact
MIXED.HEX/MIXED.PRN names. Separate synthetic DPBs and backing stores route
production FCB operations. Cache-cleared production reopen/read checks B
source bytes, C HEX bytes and D PRN bytes; opening the HEX on B fails. Both
FAT copies on C and D match. Adapter geometry, directory-sector routing and
low-level sector storage remain synthetic. `b:MiXeD.bDe` is separate
selector-only coverage: D is supported and E is rejected without destination
writes. This is host-extracted source, not ASM.COM or real DOS file I/O,
and does not establish fresh linking or runtime stack fit. See [PARITY](../PARITY.md#asm-production-main-host-harness).


The same harness checks wildcard and missing-basename handling through the
production guest parser and ASM `main`. AH=29h expands `*` to question marks
and returns the ambiguous status for `*`, `?` and `NAME.*`; `TEST*.ASM` reaches
the source-open shim with `TEST????` and `ASM`. The shim deliberately accepts
wildcard FCBs because matching belongs to DOS, not ASM. Empty input and `B:`
reach the open boundary with a blank basename. The guest reports `No file` and
creates no outputs. This matches the pinned `BEGIN` flow, which calls `OPEN`
without first rejecting a blank basename (`ASM.ASM:72-108`); `MAKEFCB` keeps
the name blank when no name token is present (`MSDOS.ASM:3220-3262`). The
reference directory search treats `?` as a one-character wildcard
(`MSDOS.ASM:560-606`). The test does not emulate directory matching or prove a
matching wildcard succeeds on DOS. Existing selector checks verify source and
output drives plus invalid selector rejection before file operations. With
the full parent ASM source supplied through `ASM_SOURCE`, the new missing-name
expectation fails because the parent emits usage before `OPEN`. These tests
execute extracted guest source with in-memory DOS shims, not ASM.COM.


The kernel FCB open/close check compares the source's `GETFILE` path, not just ASM's caller-side FCB. `MSDOS.ASM:580-606` wildcard-compares all eleven bytes, ignores deleted `E5h` entries, stops at `00h` and advances after a name match with an excluded attribute. `MOVNAME` initializes normal-FCB search attributes to zero, but takes them from an extended FCB at `MSDOS.ASM:817-833`; `FOUND` tests hidden/system bits with `(~ATTRIB & entry.attribute) & 06h` and goes to `NEXTENT` for ordinary OPEN at `619-628`. OPEN calls GETFILE and DOOPEN at `865-870`; DOOPEN leaves the input FCB name bytes in place. Its saved fields are record size, file size, date/time, first cluster, last cluster and cluster-position cursor, with no directory index. CLOSE calls GETFILE again at `1013-1041`, so identity is re-established from the FCB name (including wildcards), not a saved slot or cluster comparison. For a normal FCB, MOVNAME again gives search attributes zero. The guest now uses `find_file_matching(..., 0)` for dirty CLOSE; `fcb_create` retains its independent replacement check.

The ASM-main host fixture now separately checks drive binding through the
production `kernel_fcb_open` and `fcb_close` helpers. A normal FCB with drive
byte zero opens against A: and returns drive byte 1. After the current drive
changes to B:, dirty CLOSE updates only A:'s entry. Clearing FAT and buffer
caches before explicit A:/B: opens recovers sizes 23,205 and 8,738 bytes.
This isolates the helpers, not the full INT 21h OPEN/CLOSE dispatch. The
reference is pinned `MOVNAME`/`DOOPEN` (`MSDOS.ASM:804-833,867-906`) and
`CLOSE` (`1013-1041`). Synthetic directory and sector adapters remain. See
[PARITY.md](../PARITY.md#open-keeps-the-callers-record-position).



`tools/test-fcb-search-host.sh` extracts production `device_id`, `fcb_search`, the first/next wrappers, drive selection and AH=11h/AH=12h workhorse before compilation. Existing tests cover exact and wildcard matches, deleted/hidden/system skipping, read-only eligibility, sector continuation, caller cursor and normal/extended FCB DTA records. The reserved-device cases search `NUL.TXT` through the production lookup on both FCB forms, check caller name and extension plus device cursor, compare exact 33-byte and 40-byte DTA records with guards, and repeat SEARCH NEXT after exhaustion while requiring unchanged DTA bytes and zero directory reads. Restart and near-name miss cases are included. Pinned `MSDOS.ASM:516-543` checks only the remaining name bytes after the device stem, not the extension; `2494-2552` sets the device cursor and emits the zeroed DTA record; `2554-2570` rejects the negative cursor on NEXT. The host fixture uses synthetic media and does not establish guest execution, physical media, fresh linking or runtime stack fit.

The integrated `test-command-dir-host.sh` fixture routes production `do_dir` AH=11h/AH=12h calls through the kernel's extracted `fcb_search1112`. Separate A:/B: DPBs and root sectors contain FOO.TXT at sizes 17 and 29 bytes. Existing exact-output controls cover default A:, explicit B:, lowercase `b:foo.txt`, and drive-only `B:` with a second B: file. In the new interleaving case, unqualified A: `*.txt` returns two exact A: rows at sizes 17 and 6; after AH=11h, the harness changes current drive to B: before the first AH=12h. The production routine resolves the saved A: DPB for both NEXT calls, and stores `FFFFh` in the cursor on exhaustion. A fresh unqualified command resolves B: and returns its two exact rows at sizes 29 and 31. A scratch negative control restores the former adapter, which selects the current drive on NEXT and fails the A: row assertion. Pinned `MSDOS.ASM:2494-2524,2554-2570` traces SRCHFRST/SAVPLCE and SRCHNXT restoring `DRVBP`; `COMMAND.ASM:1029-1059,1128-1153` traces CATALOG parsing and its repeated search loop. This is synthetic host evidence, not guest or physical-media execution; fresh linking and runtime stack fit remain open.


The same integration harness extracts the production kernel `device_id` and
constants. It compares exact DIR bytes for `NUL`, `CON.TXT` and `NUL.*`, checks
all 33 bytes of NUL's returned DTA, verifies AH=12h reaches the `FFFFh` cursor
without any root-sector reads, and uses `NUL1.TXT` as a near-name miss that
must read the root. Pinned `MSDOS.ASM:516-543` checks only the remaining four
bytes of the eight-byte name field after a device stem, not the extension;
`2494-2550` saves and materializes the device result, and `2554-2570` exhausts
the negative cursor on the next search. The complete parent kernel source
fails with the old 14-byte `File not found` output for NUL; the changed source
passes. These are synthetic host tests, not guest COMMAND execution, physical
media or runtime stack-fit evidence. C01 and #80 guest verification remain
open.
`tools/test-fcb-open-host.sh` extracts the production AH=29 parser, `find_file_matching`, `fcb_open` and `fcb_close`, plus ASM's `set_ext`; directory reads, open completion, FAT loading, flush and writes are adapters. Hidden and system duplicate `TEST.ASM` entries precede an ordinary entry. Exact `TEST.ASM`, wildcard `TEST*.ASM`, and `*.*` open ordinary slot 3; hidden-only and system-only exact names return not found; read-only `TEST1234.ASM` opens slot 4. The close fixture dirties the wildcard-opened FCB and asserts that only slot 3's metadata is updated, both skipped entries' bytes remain identical, and CLOSE returns success and sets the clean flag. Clean close succeeds without a write; wrong-drive and missing-name dirty close return `FFh`. Deleted, end-marker, empty-basename, missing-name, wrong-extension and selector cases remain. The full parent guest source at `47e134bb051db62112998b43c3400d563e01dc3d` fails the close assertion with exit 74 because unfiltered lookup picks the hidden entry; changed source passes. This host harness does not prove physical media behavior, guest execution, linking or runtime stack fit.

The FCB-open fixture also exercises reserved `NUL.TXT` with disk files of the same name and `NUL1.TXT` in the synthetic root. Normal and extended OPEN call extracted `device_id` and `open_device`; the fixture checks NUL's device id, zero size, record size 128, date/time adapter values, preserved FCB cursor/guard fields, and zero directory/FAT reads and writes. Normal CLOSE and extended AH=10h CLOSE return success without sector I/O. `NU?.TXT` and `NUL1.TXT` open disk entries, proving that wildcard and near-name lookups do not take the exact-device route. Disabling only extracted `device_id` in a scratch source makes the fixture fail at the device-field assertion. Pinned source evidence: `DEVNAME` (`MSDOS.ASM:516-543`), `FINDNAME` (`580-606`), `DOOPEN`/`OPENDEV` (`867-929`) and `CLOSE` (`1013-1041`). This is host-extracted code with synthetic storage, not guest execution, physical I/O, linking or runtime stack-fit evidence.


The dispatch through `fcb_search1112` in `src/main.and` resolves an AH=12h call's
saved `DRVBP` by comparing it with initialized DPB offsets before selecting
the drive. A default-drive FCB resumes on the volume where AH=11h began even
after the current drive changes. The saved numeric offset is compared without
dereferencing the FCB-provided value. If no initialized DPB matches, the
service returns `FFh`, stores `FFFFh` in the saved entry cursor and leaves DTA
untouched. The ASM-main host harness uses distinct A:/B: DPB offsets and
separate roots, starts wildcard searches on both drives, changes the default
to B:, resumes A: to its second match, and checks invalid-DPB rejection, DTA
guards, unchanged wildcard bytes and zero disk writes. The full parent at
`127e8cb8ed90720a238d4ce6b8334bc20543bc02` fails the updated ASM-main harness
at assertion 582; the changed source passes. This is extracted-host evidence
with synthetic media, not a complete guest or physical-media run. Fresh
linking and runtime stack fit remain open.

## Fragmented ASM source host fixture

`tools/test-asm-main-host.sh` also extracts the actual AH=11h/AH=12h dispatch
branch and `fcb_search1112` before compilation. Following each production
close, it clears caches and searches the same persisted synthetic volume at
65,664, 65,537, 65,536 and 65,408 bytes. `TEST????.ASM` matches live
`TEST.ASM` and `TEST1234.ASM`; a deleted `TEST.ASM`, `TEST.TXT` and `OTHER.ASM`
are skipped. SEARCH FIRST/NEXT checks both returned 33-byte normal-FCB DTA
records, including exact names, clusters and all four raw size bytes, and the
saved entry cursor after each hit. The caller wildcard pattern remains
unchanged. Guard bytes at both DTA boundaries are checked on successful
results, exhaustion and a repeated exhausted NEXT; after exhaustion the saved
cursor is `FFFFh` and all 33 DTA bytes remain intact. The directory, FAT and
data sectors are not reseeded across the size changes. The integrated ASM-main
harness also starts a separate exact `TEST1234.ASM` search through a second
caller FCB while the wildcard caller is paused after `TEST.ASM`. The second
search exhausts, leaves its own `FFFFh` cursor and DTA guards intact, and does
not alter the first caller's pattern, cursor or DTA. The first caller then
resumes through AH=12h and returns `TEST1234.ASM`. Pinned
`MSDOS.ASM:2494-2570` traces `SRCHFRST` through `GETFILE` to `SAVPLCE`, which
saves `FILDIRENT`/`DRVBP` and copies the drive byte plus raw entry to DTA.
`SRCHNEXT` restores those fields and continues at the next entry;
`FINDNAME` skips deleted and nonmatching entries at 580-628. `KILLSRCH` and
`KILLSRCH1` set the saved cursor to `FFFFh` on failure and keep subsequent
NEXT calls from changing DTA. This is extracted-host production code with
synthetic I/O, not guest execution, physical media or stack-fit evidence.

`tools/test-asm-main-host.sh` now extracts the kernel `fat_get` and
`cluster_sector` functions along with `fcb_read_seq_far` and
`fcb_load`; FAT loading, directory metadata and sector storage remain
synthetic adapters. The fragmented 1,052-byte ASM source uses FAT12 entries
2 -> 5 -> 7 -> EOC and must read LBA sectors 20, 23 and 25. Intervening data
sectors contain `A5` decoys. The test checks every loaded source byte, the FCB
record cursor, which finishes at record 2 with the fixture's 1,024-byte record
size, both production assembler passes and exact Intel HEX
`:02010000A55AFE\r\n:0000000000\r\n` plus its Ctrl-Z terminator.

The parity reference is `MSDOS.ASM` `UNPACK` at lines 448-481. It checks the
cluster against `MAXCLUS`, forms the word at `FAT + cluster + cluster/2`,
shifts odd entries right four bits and masks to 12 bits. The extracted kernel
`fat_get` uses the equivalent little-endian word formula. The test remains a
host extraction with synthetic I/O; it does not execute ASM.COM, prove fresh
linking or establish runtime stack fit. Directory lookup, FAT loading, and
physical sector I/O remain adapters.


#### Full-root output creation on C: and D:

Two additional fixtures run the extracted production `main`, `fcb_create`,
`fcb_close`, `fcb_delete`, FAT allocator and sector paths against separate
synthetic C: and D: media. When all C: root entries are occupied, HEX creation
returns exact FCB status `FFh` on drive 3; the source is closed, no D: create
is attempted, no output writes or deletes occur, and the complete C: directory
remains byte-for-byte unchanged. The console capture checks exactly
`Cannot create output file` plus CRLF. When D: is full, C: HEX creation
succeeds and D: PRN creation returns `FFh` on drive 4. The operation trace is
source close followed by C: HEX delete; D: PRN is never opened, and no output
payload is written. Cache-cleared production opens reject both outputs. The
full D: root remains byte-for-byte unchanged, C: FAT bytes match their
pre-create snapshot after cleanup, no D: sector writes occur, and the B: source
remains intact. This validates allocator reclamation against the synthetic
FAT image and directory adapter, not real media writes. It does not establish
ASM.COM linking, guest execution, or runtime stack fit.

The same host harness also replaces an existing `MIXED.HEX` when all 16 C:
root entries are occupied. The directory entry in slot 5 points to old FAT12
chain `20 -> 21 -> 22 -> 23 -> 24 -> 25 -> 26 -> 27 -> FFFh`, with old size
4,096. `ASM.ASM`'s production `main` creates and closes the new file through
the production kernel `fcb_create` path. The replacement keeps slot 5 and
size 1,619. The new chain is `20 -> 21 -> 22 -> 23 -> FFFh`; old clusters
24-27 are free, while every other allocated cluster remains reserved. Both
C: FAT mirrors are compared entry by entry for clusters 2-80, and all 15
unrelated root entries remain byte-for-byte intact. After clearing FAT,
sector and directory caches, production FCB open and sequential read match
all 1,619 bytes against the independent HEX oracle. The original full-root
new-file rejection fixture still passes. This follows pinned `MSDOS.ASM`
`EXISTENT` at lines 1148-1160: an existing regular file releases
its chain before `FREESPOT`, then `DOOPEN` initializes the FCB; `RELEASE` is
at 2452-2473. Guest `fcb_create` in `src/main.and` releases
its chain before rewriting the same directory entry. The run uses synthetic
in-memory sectors and does not establish physical-media behavior, linked COM
execution or runtime stack fit.


`tools/test-fcb-rename-host.sh` extracts production `fcb_rename` before
compilation and checks exact and wildcard source matching, per-byte destination
`?` substitution, multiple matches, hidden/system filtering, volume/directory
attribute bits, all-attribute collision against a matching source, no-match
status, unchanged directory bytes on collision, preserved metadata and
unchanged FAT bytes. Its partial-collision case renames `ALPHA` to `ZLPHA`,
then finds an existing volume-attributed `ZETA` while processing `BETA`. It
asserts `FFh`, one successful directory write, the first renamed record, the
untouched colliding and later records, and unchanged metadata/FAT. The first
source is at the end of sector 4 and the collision is in sector 5; the
synthetic adapter reloads and commits these sectors independently.

Its pinned reference path is `MSDOS.ASM:580-628,744-802`: ordinary `MOVNAME`
uses attribute mask zero, `FOUND` checks only hidden/system bits, and `RENFIL`
substitutes with `NEWNAM`, saves/restores `LASTENT` around the destination
search, and calls `CHKDIRWRITE` before returning `FFh` on collision. The full
source from `2922573` fails the synthetic wildcard case at assertion 6 because
it rejects directory-attributed entries; the full branch parent
`6546615fe84efb537ed33d73053a876bef1b9d89` passes. The dispatcher fixture
also stages both normal-FCB drive bytes correctly, and checks exact
`NUL.TXT` device rejection before directory I/O, wildcard `NU?.TXT` disk
lookup, the `NUL1.TXT` near-name control, and literal and wildcard-derived
reserved destinations. Its initial wildcard failure was an invalid second
FCB drive byte left from seeded caller memory; a later near-name failure was
a destination already created by the wildcard case. Both were fixture defects
and no production source changed. The device rules follow pinned
`MSDOS.ASM:516-543,580-606,744-802`: source `FINDNAME` checks `DEVNAME`
before directory search and `RENFIL` checks the substituted destination.
This test uses in-memory directory sectors and the extracted guest functions;
it does not exercise physical I/O, fresh linking or runtime stack fit. Rename
does not access FAT.


`tools/test-fcb-create-extended-host.sh` extracts production AH=16h FCB
creation and dispatch before compiling a host harness. It supplies full 44-byte
extended FCBs with nonzero reserved header bytes through the caller staging
boundary, then checks the original header, returned status, directory attribute
and slot, FAT12 neighbor preservation, and released old chains. Its pinned
comparison is `MSDOS.ASM:804-855,1123-1186` (`MOVNAME`, `FINDNAME`, `CREATE`,
`EXISTENT`, `FREESPOT` and `DOOPEN`). The parent kernel source fails the
allowed-hidden replacement case; the current guest passes. The fixture also
extracts `device_id`, `open_device`, and `fcb_close_matching` for normal and
extended `NUL.TXT` CREATE/CLOSE against a live same-name disk entry. Device
CREATE initializes NUL's DEVID and returns success; CLOSE returns success
without directory reads/writes or FAT writes. The complete root sector and FAT
snapshot remain unchanged. The same focused CREATE fixture now seeds live
`NUL1.TXT` on that root with a distinct size and a two-cluster chain, then calls
production AH=16h CREATE and AH=10h CLOSE without reseeding. It verifies the
ordinary disk result, slot-1
replacement with zero size/cluster, release in both persisted FAT copies,
packed neighbor preservation, and unchanged reserved `NUL.TXT`, payload and
root guards. A scratch build using only a three-character NUL prefix fails at
the direct NUL1 CREATE assertion. The FILESIZE fixture separately routes
`NUL1.TXT` through production disk matching. These follow `DEVNAME`
(`MSDOS.ASM:516-543`), CREATE replacement/release (`1123-1186`), `OPENDEV`
(`867-929`) and the device return in CLOSE (`1013-1053`). Synthetic sectors
and the host staging adapter do not establish guest execution, physical disk
I/O, linking or runtime stack fit.

`tools/test-fcb-file-size-host.sh` extracts the guest AH=23h FILESIZE helper,
FCB staging and drive decode, plus production FCB open dispatch. Directory
matching, entry metadata, FAT loading and far-memory copies are synthetic
adapters. The fixture checks empty and partial lengths, zero record size,
63/64-byte record boundaries, a 32-bit maximum, normal and extended FCB
hidden/system attribute handling, named devices, invalid drives, failed open
status and RR/caller-field preservation. The guest branch line is recorded in
`services.txt`. The parent kernel at the branch base fails the extended
hidden/system allow case because FILESIZE opens with attribute zero. This
executes extracted guest code on the host; it does not invoke INT 21h or
establish physical media behavior, linking or runtime stack fit.

The integrated ASM-main host harness also invokes the extracted AH=23h
branch on its persisted three-byte `RENAMED.DAT` after the sequential and
random-read controls, without reseeding. RECSIZ 1, 2, 3, 63, 64 and 128
returns exact RR bytes `03 00 00 00`, `02 00 00 00`, `01 00 00 00`,
`01 00 00 00`, `01 00 00 D4` and `01 00 00 D4`; RR4 is overwritten below
64 and preserved at 64 and above. It checks status, all non-RR caller bytes, guards,
and unchanged directory/FAT write counters. This is synthetic host evidence,
not physical I/O, guest execution, linking or runtime stack-fit evidence.

`tools/test-fcb-random-read-host.sh` extracts production `rnd_work`,
`fcb_read_random_far`, `fcb_read_random_block27`,
`fcb_read_block_far`, `fcb_load`, `fat_get`, `fat_set`,
`cluster_sector`, and the FCB/DTA staging helpers before compilation. The
harness exercises the single-record AH=21h route and the AH=27h block
workhorse over fragmented FAT12 sectors. Checks cover exact bytes and LBAs,
repeat-at-same-RR behavior, partial-record zero padding, untouched DTA suffix,
EOF status and cursor, CX=0 with no disk reads, full-block returned count and
status, and RR 127/128 advancement across NR/extent. AH=27h boundary cases
request two records at FF80h with 128-byte records and at FF81h with 64-byte
records; each transfers one record, returns AL=2 and CX=1, verifies cursor and
payload, and preserves offset zero against wrap. AH=21h single-record cases
start at RR 4/5/6 and DTA offsets FF7Fh/FF80h/FF81h. They return AL=0/2/2,
copy exact 128-byte payloads for the first two with RR/NR kept at 4 and 5, and
leave DTA sentinels unchanged on no-fit, where RR, NR and EXTENT become zero.
PARTSEG leaves DX:AX zero and FINRND stores it. Caller-memory and physical-sector reads are adapters.
This does not execute the complete interrupt handler, real disk I/O, linked
kernel or stack-fit behavior. The reference traces and limits are in
[PARITY.md](../PARITY.md#ah-21h-fcb-single-record-random-read) and
[PARITY.md](../PARITY.md#ah-27h-fcb-random-block-read).


`tools/test-fcb-random-write-host.sh` extracts production `rnd_work`,
`fcb_write_random_far`, `fcb_store`, `allocate`,
FAT12 accessors, `cluster_sector` and FCB/DTA staging helpers.
It runs the actual AH=22h workhorse and write path against synthetic sectors
and checks first allocation, exact flushed bytes, repeated overwrite without
size growth, RR 127/128 cursor and file-size transitions, and a full-FAT
failure that leaves size and cursor unchanged. The new single-record boundary
controls start at RR 1/2/3 and DTA offsets FF7Fh/FF80h/FF81h. Returned AL is
0/2/2; RR/NR remains 1 and 2, then resets to zero for the no-fit case, and
EXTENT is zero throughout. The first two writes
persist exact 128-byte payloads and grow file size to 256/384 bytes. At FF81h,
no sector write or
FAT change occurs, the file size remains 384, and the offset-zero sentinel
survives.

AH=28h boundary checks transfer one 128-byte record exactly through FFFFh
from FF80h, return AL=2 and CX=1, and preserve offset zero. A 64-byte record
from FFC1h has only 63 bytes left, so complete-record trim returns AL=2 and
CX=0 without changing cursor, size, DTA, FAT or sector data. Disk operations
and segmented memory copies are adapters. The focused harness passed after
these additions. It does not execute the full interrupt handler, physical
media or a linked kernel, and does not establish runtime stack fit. The pinned
RNDWRT/GETRRPOS1/STORE/FINRND comparison and limits are in
[PARITY.md](../PARITY.md#ah-22h-fcb-single-record-random-write).

The AH=27h/28h host fixtures also use RR 130 with deliberately stale NR and
EXTENT and a nonzero request trimmed to CX=0 by `PARTSEG`. Both return status
2 and zero completed records, reset RR, NR and EXTENT to zero, and leave the
DTA and disk/file state unchanged. `PARTSEG` leaves DX:AX zero, `FINBLK`
(`MSDOS.ASM:1428-1451`) skips the increment, and `FINRND` stores the result.
The original kernel passes the guest boundary fixture's AH=21h check of this
reset; the AH=27h/28h cases rest on the shared source path. The fixtures check it, and the read fixture also checks a one-record `PARTSEG` trim from
RR 127 to RR 128 across the 127/128 extent boundary. AH=28h CX=0 remains a
separate WRTEOF test, not a zero-completion trim. These are host-extracted
guest routines with synthetic sectors and memory, not complete INT 21h,
physical-media or runtime stack-fit evidence.

The focused random-write harness now covers AH=28h CX=0 truncation on the
production block-write workhorse. A fragmented FAT12 chain `2 -> 5 -> 7 -> 8 ->
FFFh` is truncated at byte 4, at the exact 512-byte boundary, and at RR zero.
It checks EOC at the retained cluster, release of the tail, FIRCLUS clearing
for zero, and preservation of adjacent packed entry 3. This maps to pinned
`MSDOS.ASM` `BLKWRT`/`FINBLK` (`1425-1451`), `WRTEOF` (`2189-2225`) and
`RELEASE` (`2452-2474`). The harness calls extracted production
`fcb_write_random_block28`, `fcb_write_block_far`, `store_eof`
and FAT12 accessors with synthetic memory. It does not yet exercise CLOSE,
write both persistent FAT mirrors or clear caches and reopen the truncated
file; those remain unverified.

The failed-extension fixture retries the one-free-cluster case on the same
file after the failed `RR=2049` write is closed and FCB/FAT/sector caches are
cleared. Production reopen is followed by an explicit `RECSIZ=1` reset, then
`AH=28h`, `CX=0`, `RR=1537` through production dispatch without reseeding.
Assertions require success, zero completed records, unchanged DTA and caller
cursor, exactly one cluster consumed (`2 -> 5 -> 7 -> 8 -> FFFh`), persisted
size 1,537, unchanged unrelated directory bytes, and matching FAT entries in
the image and both mirrors. After another cache clear, production open/read
checks each original byte of the 1,052-byte prefix and EOF at 1,537. The
pinned reference routes are `WRTEOF` (`MSDOS.ASM:2189-2225`), `ALLOCATE`
(`2362-2440`) and `CLOSE` (`1013-1098`). The test uses synthetic sectors and
segment-memory adapters; linked runtime stack fit remains untested.

The ASM-main harness also probes AH=28h with `CX=0` and `RECSIZ=128` on its
fragmented 1,052-byte file: RR 4 and RR 5 persist 512- and 640-byte truncations,
and RR 13 persists a 1,664-byte extension. It checks status/count, the caller
cursor, nonzero RR3 sentinel preservation for record sizes at least 64, DTA,
close, byte-sized directory metadata, both FAT mirrors, and cache-cleared
prefix/EOF readback. Gap bytes are not asserted. The pinned flow is
`GETRRPOS`/`FINBLK` (`MSDOS.ASM:1425-1470`), `STORE`/`WRTEOF`
(`2067-2225`) and `CLOSE` (`1013-1098`). These are extracted guest routines
with synthetic I/O adapters, not live guest execution or stack-fit evidence.


The ASM-main harness also covers AH=28h `CX=0`, `RECSIZ=128` at RR 512 and
513, which produce byte targets 65,536 and 65,664. Both exceed this synthetic
volume's maximum cluster count. The extracted production dispatch must return
status 1 with zero completed records, preserve RR and the RR3 sentinel, and
leave the DTA unchanged. Production close retains the 1,052-byte directory
size and fragmented `2 -> 5 -> 7 -> FFFh` chain in both FAT mirrors. After
FCB/FAT/sector cache clearing, production open/read verifies all 1,052 bytes
and EOF. The pinned arithmetic is `GETRRPOS`/`SETUP` and its two-word
record-to-byte multiplication (`MSDOS.ASM:1453-1581`), followed by `STORE`,
`WRTEOF`, `WRTERRJ` and `FINBLK` (`2067-2225,1425-1451`). The guest used
`FFh` for an out-of-volume target; it now returns 1, matching allocation's
disk-full result. The complete branch parent fails the new status assertion.
This is host-extracted production code with synthetic sectors and memory, not
live INT 21h, physical media or runtime stack-fit evidence.


The same bounded-volume case now continues after the successful 65,664-byte
extension. On that existing synthetic volume, close/cache-clear/reopen precedes
`CX=0`, `RECSIZ=128` truncations at RR 512 and then RR 511, with no reseeding.
The first commits raw directory size words `0001:0000h`, keeps the first cluster,
retains 128 clusters and releases the 129th. The second commits `0000:FF80h`
and keeps those 128 clusters because 65,408 bytes still occupy part of the
last 512-byte cluster. Each dispatch checks success, zero count, RR/RR3 and DTA
preservation; each close checks the first cluster, exact EOC and released tail
in the in-memory FAT and both mirror sectors. After another cache-cleared open,
the raw size is checked, all 1,052 original bytes match, the final requested
record is readable and the next call reports EOF without changing the DTA.
The test does not inspect extension-gap bytes. This remains extracted guest
code with synthetic sector and segment adapters, not live INT 21h, physical
media or runtime stack-fit evidence.
The same-volume test now inserts a production AH=28h truncation from 65,664
to 65,537 bytes before the 65,536- and 65,408-byte stages. It closes, clears
caches and reopens between stages without reseeding or modifying directory
metadata directly. At 65,537 bytes, production AH=27h with RR=511 and CX=2
returns AL=3/CX=2, verifies retained C7h and 127 zero padding bytes, cursor
and DTA boundaries, then immediate EOF. `PARITY.md` records the observed
sequence and reference paths; `areas.txt` and `services.txt` map it to K07.


The ASM-main host harness also checks extended 44-byte FCB CREATE using
hidden (`02h`) and system (`04h`) masks. It calls the extracted production
AH=16h, AH=28h `CX=0`, AH=10h and AH=0Fh paths; each run binds drive byte zero
to A:, switches the default to B: before extension/close, checks the seven-
byte header and external caller guards, and verifies A: attributes, directory
size and both FAT mirrors while the same-name B: entry and FAT remain unchanged.
Cache-cleared masked reopen finds the created A: entry. The reference flow is
`MOVNAME` (`MSDOS.ASM:804-833`), `CREATE` (`1123-1175`), `WRTEOF`
(`2189-2225`) and `CLOSE` (`1013-1054`). These are extracted host routines
with synthetic memory and sector adapters, not guest interrupt execution,
physical media, fresh linking or runtime stack-fit evidence.
The ASM-main host harness now also follows default-drive CREATE into the
production sequential-write service. AH=16h receives a normal FCB with drive
zero on current A:, creates the file and stages drive byte 1. The caller
initializes RECSIZ=128 and NR/extent=0, switches current drive to B:, and
enters extracted AH=15h with DMA `1234:5600`. The production `SEQWRT` route
returns status 0, writes 128 deterministic bytes and advances NR to 1.
Production AH=10h CLOSE persists the A: directory entry and both FAT copies.
After clearing FAT and sector caches, production FCB open/read matches the
exact payload and returns EOF; B:'s same-name entry and FAT are unchanged.
The route is traced to `CREATE`/`DOOPEN` (`MSDOS.ASM:1123-1193,867-906`),
`SEQWRT`/`GETREC`/`STORE`/`FINSEQ` (`1396-1408,2048-2184,2335-2356`) and
`CLOSE` (`1013-1098`). Caller/segment staging, DMA backing memory, directory
sectors, FAT and physical I/O are in-memory adapters. This is extracted guest
code, not a live interrupt, physical-media test, fresh link or runtime
stack-fit result.


The ASM-main host fixture additionally extracts the AH=21h/AH=22h dispatch branch and `rnd_work`. It opens a same-name file on default A:, switches the default to B:, repeats AH=21h at RR=1 and verifies the caller stays bound to A:, the read trace selects A: sector 20, RR/NR do not advance, and the 128-byte DTA is bounded by intact guards. AH=22h overwrites the complete RR=1 record; production CLOSE and cache-cleared reopen/readback verify the persisted record, original prefix and unchanged B: directory/data. The pinned route is RNDRD/RNDWRT -> GETRRPOS1 -> LOAD/STORE -> FINRND (`MSDOS.ASM:1410-1418,1434-1463`), with CLOSE at 1013-1101. This confirms host-extracted behavior; it found no production discrepancy. The test uses synthetic caller memory and media adapters and is not a live interrupt, physical-media, fresh-link or runtime-stack-fit check.

The same fixture now carries the persisted 516-byte A: `RENAMED.DAT` through
AH=24h, AH=22h, production CLOSE, cache clear and reopen. It passes the FCB
returned by SETRNDREC directly to AH=22h: EXTENT=2/NR=1 yields RR=257 and
`E7 F8` replaces only that record. The caller cursor is unchanged, the file
remains 516 bytes, both FAT copies and the chain stay unchanged, and B:'s
same-name file is untouched. After reopening, RR=256 returns `A1 B2`, RR=257
returns `E7 F8`, and RR=258 returns EOF. The reopened SETRNDREC result is
`02 01 00 00`; the EOF path preserves it. Guards and the poisoned EOF buffer
remain unchanged. This remains extracted host evidence with synthetic caller,
directory, FAT and sector adapters, not physical-media, live-handler or
runtime-stack-fit evidence. The reference trace is SETRNDREC/GETREC, RNDWRT,
FINRND and CLOSE at `MSDOS.ASM:1013-1101,1415-1463,2335-2356,2688-2696` and
the parity details are in `PARITY.md`.


The ASM-main fixture now continues its AH=17h rename volume into production
AH=13h DELETE without reseeding. It checks `AX=1300h`, caller FCB preservation
outside the search cursor, the `E5h` A: directory marker, freed cluster 2 in
both A: FAT mirrors, packed FAT neighbors, surrounding directory records, and
the same-name B: file and both B: FAT copies. Cache-cleared A: OPEN fails while
B: OPEN returns its original cluster and size. Repeating DELETE returns
`13FFh` without changing directory, FAT or payload bytes. The comparison uses
pinned `MSDOS.ASM:704-742` (`DELETE`/`FINDNAME`), `580-628` (`FINDNAME`), and
`2452-2474` (`RELEASE`). B: cluster 3 is seeded with its file in the original
fixture setup. This is extracted host code with in-memory media and a caller
segment adapter, not a live guest or physical-media check. Fresh linking,
runtime stack fit and C01 remain open.


The same fixture now follows DELETE with caller-memory AH=16h CREATE on A:,
checks all 11 bytes in reused slot 0 and zero cluster/size metadata, then runs
AH=15h for one 128-byte record. The actual caller FCB is staged at MEMORY
5200h; the returned AH=15h NR at FCB offset 32 is 1. Production AH=10h CLOSE
persists size 128 and cluster 2, which is EOC in both FAT mirrors. Packed FAT
neighbors, surrounding directory bytes, and B:'s same-name entry and FAT stay
unchanged. Without reseeding or an artificial flush, cache-cleared production
OPEN/READ returns the exact payload and then EOF. Pinned CREATE/DOOPEN,
ALLOCATE and CLOSE paths are `MSDOS.ASM:1123-1193,867-906,2362-2440,
1013-1098`; sequential write follows `SEQWRT`/`GETREC`/`STORE`/`FINSEQ` at
`1396-1408,2048-2184,2335-2356`. Caller memory, directories, FAT and sector I/O
remain adapters, so this is not live INT 21h or physical-media evidence.


The replacement extension retains the prior same-volume sequence and every
assertion that its re-created file persisted: all 128 payload bytes, both FAT
copies, packed neighbors, B: metadata and cache-cleared readback followed by
EOF. It then creates over that live 128-byte `RENAMED.DAT` in A: slot 0 via
the production AH=16h dispatch and immediately calls production AH=10h CLOSE,
without a sequential write or fixture reseed. It checks zero first-cluster and
size metadata, cluster 2 free in both A: FAT copies, packed FAT neighbors,
other A: entries/FAT bytes and B: unchanged. Following cache clear, OPEN
returns the empty entry and sequential READ returns EOF with every DTA byte
unchanged. Pinned `CREATE`/`EXISTENT` (`MSDOS.ASM:1123-1168`) releases the
existing chain with `RELEASE` (`2452-2474`) before `FREESPOT` clears its
metadata; `CLOSE` (`1013-1098`) and `DOOPEN` (`867-906`) provide the persisted
and reopened state. This checks extracted production code with in-memory
caller, segment, directory, FAT and sector adapters, not real disk I/O, a
linked ASM.COM, or runtime stack fit.


The final empty-replacement case in `test-asm-main-host.sh` also exercises
production AH=21h and AH=27h dispatch after cache-cleared OPEN on the same A:
volume, with no reseed. At RR 0 and 130, it checks EOF, AH=27h CX=0, caller
RR/NR/EXTENT, the fourth RR byte, all 256 DTA bytes and adjacent guards, zero
media I/O, and no return of the previously released cluster's bytes. The
source comparison is RNDRD/GETRRPOS1/LOAD/FINRND and BLKRD/GETRRPOS/LOAD/FINBLK
(`MSDOS.ASM:1410-1451`), with EOF in LOAD (`1865-1904`). This is host-extracted
dispatch evidence with synthetic storage and segment adapters, not a live
DOS/media result or runtime stack-fit check.

The ASM-main host test also covers a three-byte sequential write followed by
production CLOSE, cache-cleared OPEN and sequential read on the same synthetic
A: volume. It checks size 3, the allocated first cluster and both FAT mirrors;
cluster 2 had been freed by the preceding replacement and is reallocated by
this write. It preserves packed FAT neighbors, directory neighbors and the
same-name B: volume. The reopened FCB has the reference's 128-byte default
record size. Before the status-3 read, all 128 DTA bytes are poisoned, with
PSP guards at `63FFh` and `6480h`; the expected result is `D1 E2 F3`, 125 zero
bytes, one cursor advance and intact guards. A separate full-DTA poison before
the following read verifies status 1 leaves the DTA, guards and cursor
unchanged. Reference paths are `DOOPEN` (`MSDOS.ASM:867-906`),
`SEQWRT`/`STORE` (`1396-1410,2067-2095`), `CLOSE` (`1013-1053`), and
`SEQRD`/`LOAD`/`FINSEQ` (`1396-1410,1865-1930`). The dispatch branches,
FCB routines and close are extracted production code; sectors, caller memory
and DMA are adapters. It is not ASM.COM, a live guest, physical-media, fresh
link or runtime stack-fit evidence.

The same persisted three-byte `RENAMED.DAT` now compares AH=23h and AH=27h
with `RECSIZ=2`: FILESIZE returns two records; BLKRD starts at `RR=0`,
`CX=3`, and returns `AL=3/CX=2` with `D1 E2 F3 00`. The third record and
caller guards stay unchanged. The four-byte RR becomes 2, with `NR=2` and
extent zero; the following block call returns EOF without changing RR,
cursor or buffer. The pinned flow is `BLKRD` -> `GETRRPOS` -> `LOAD` ->
`FINBLK` (`MSDOS.ASM:1420-1451`), with record and EOF handling in
`LOAD` (`1865-1930`) and record rounding in `FILESIZE` (`2573-2604`). The
host fixture does not seed between the prior write/close and these reads.

The ASM-main host fixture also compares exact and over-requested AH=27h reads
on the persisted three-byte `RENAMED.DAT`, without reseeding. At RR zero,
`RECSIZ=1` with `CX=3/4` returns `AL=0/CX=3` and `AL=1/CX=3`; `RECSIZ=3`
with `CX=1/2` returns `AL=0/CX=1` and `AL=1/CX=1`. It checks the four RR
bytes, NR/EXTENT, `D1 E2 F3`, untouched surplus and guards, then a following
EOF read with no cursor/buffer changes or media writes. The reference route is
pinned `MSDOS.ASM:1420-1451` (`BLKRD`, `LOAD`, `FINBLK`). The production
dispatch is extracted; caller memory, DMA and sectors are synthetic adapters.
Linking and runtime stack fit remain open.

The same persisted file checks `RECSIZ=2`, `CX=2` at offsets `FFFBh`,
`FFFCh`, `FFFDh` and `FFFFh`. Pinned `SETUP` applies `PARTSEG` before `LOAD`
(`MSDOS.ASM:1540-1582,1865-1930`): the transfer counts become 2, 2, 1 and
0. At the first two positions, `LOAD` sees a three-byte remainder, copies a
one-byte partial second record, and returns status 3/CX=2, which takes
precedence over the segment trim. At `FFFDh`, `LOAD` completes one record and
`FINBLK` returns segment status 2/CX=1. At `FFFFh`, the zero-count `SETUP`
return reaches `FINBLK`, which stores RR=0 and reports status 2/CX=0. The
production dispatcher measures `(AL,CX)` as `(3,2)`, `(3,2)`, `(2,1)` and
`(2,0)`. Assertions check exact payload/padding, bytes at the segment end,
no writes to offset zero, RR/NR/extent and unchanged media-write counters.
Caller segmented memory and media remain adapters; physical I/O, fresh linking
and runtime stack fit are not established.

The persisted `RENAMED.DAT` harness now applies the same distinction to a
2-byte file at `RR=257`, `RECSIZ=2`, DMA `0000:FFFFh`. With `CX=1`, segment
fitting trims the request to zero but returns `AL=2/CX=0`; production CLOSE
keeps size 2 and cluster 2 at EOC, with RR/NR/EXTENT, guards and write counters
checked. With RR restored to 257, explicit `CX=0` enters WRTEOF,
allocates cluster 3 and closes a 514-byte file with chain `2 -> 3 -> FFFh`.
Both FAT copies, packed neighbors, directory size, cache-cleared OPEN, the
`D1 D2` prefix and EOF are checked. No extension-gap contents are assumed.
The comparison follows `SETUP`/`PARTSEG`/`NOROOM` (`MSDOS.ASM:1540-1585`),
`STORE` (`2067-2090`), `WRTEOF` (`2189-2225`), `ALLOCATE` (`2362-2440`),
`FINBLK` (`1428-1451`) and `CLOSE` (`1013-1098`). The test still uses
synthetic caller memory, DMA and sector adapters, and does not establish live
media behavior, fresh linking or runtime stack fit.


The `asm-main-host` K07 fixture now continues the persisted `RENAMED.DAT`
extension at 514 bytes (`2 -> 3 -> FFFh`). At `RR=256`, `RECSIZ=2`, DMA
`0000:FFFFh`, and `CX=1`, the production AH=28h dispatch trims the transfer
to zero records (`AL=2/CX=0`); CLOSE preserves size 514 and both clusters.
With RR restored to 256, explicit `CX=0` enters WRTEOF and CLOSE persists
512 bytes, retaining cluster 2 as EOC and freeing cluster 3 in both FAT copies.
The harness checks the returned cursor (zero after the trim; `RR=256`, `NR=0`,
`EXTENT=2` after WRTEOF), DMA
and offset-zero guards, packed FAT neighbors, cache-cleared OPEN/read,
`D1 D2`, and exact EOF. It makes no assertion about gap data and does not
force a flush. The pinned paths are `SETUP`/`PARTSEG`/`NOROOM`
(`MSDOS.ASM:1540-1585`), `STORE` (`2067-2090`), `FINBLK` (`1428-1451`),
`WRTEOF` (`2189-2225`), and `CLOSE` (`1013-1098`). Sector, FCB and DMA
storage are synthetic adapters; fresh linking and runtime stack fit remain
open.


The ASM-main host fixture also checks a two-record AH=28h append on the
persisted 512-byte `RENAMED.DAT`, after the earlier truncation and without
reseeding. At `RR=256`, `RECSIZ=2`, `CX=2` and DMA `FFFDh`, one whole record
fits; the call returns `AL=2/CX=1`, with `RR=257`, `NR=1`, `EXTENT=1` and
size 514. A safe-DMA retry uses the returned caller FCB cursor, not a restored
RR, and writes the second distinct record, returning `AL=0/CX=1` and size
516. Production CLOSE persists the size and cluster 3 allocation in both FAT
copies; packed neighbors are unchanged. Cache-cleared OPEN verifies `D1 D2`,
AH=27h reads the four appended bytes at offsets 512-515, and the next read is
EOF without changing a poisoned DTA. Gap bytes remain unchecked. The pinned
`SETUP`/`PARTSEG`, `BLKWRT`/`STORE`, `FINBLK`, `ALLOCATE` and `CLOSE` paths are
`MSDOS.ASM:1471-1590,1420-1451,2067-2184,1428-1451,2362-2440,1013-1098`.
Caller memory, DMA, FAT and sector I/O are synthetic adapters; this is not
live guest or physical-media evidence, and it does not establish runtime stack
fit.

The ASM-main host fixture also links the extracted AH=23h FILESIZE helper to
AH=22h random-write dispatch without reseeding the returned RR. Its persisted
516-byte `RENAMED.DAT` case uses `RECSIZ=5`, writes five bytes at offset 520,
closes through production FCB dispatch, clears caches, and checks size 525,
record 105 EOF, bytes at 512 and 520..524, both FAT mirrors, and unchanged B:
state. Caller-segment copies, drive geometry, sector I/O and disk persistence
are synthetic adapters; the test is not live interrupt or guest COM coverage.
See the matching FILESIZE/random-write trace and limits in [PARITY.md](../PARITY.md).


The ASM-main K07 fixture now continues the persisted 525-byte `RENAMED.DAT`
through extracted AH=23h FILESIZE and AH=28h `CX=0` calls without reseeding.
With `RECSIZ=4`, FILESIZE returns RR=132. The fixture snapshots the returned
FCB and passes it unchanged to WRTEOF; production CLOSE persists 528 bytes,
and cache-cleared OPEN/read verifies `C1 C2 C3 C4 C5` at bytes 520..524 and
EOF at 528. A following `RR=131`, `CX=0` call truncates to 524; CLOSE and
cache-cleared OPEN/read verify `C1 C2 C3 C4` and EOF. It checks status, zero
completed records, FCB fields and surrounding guards, both FAT mirrors, and
unchanged B: state. Bytes 516..519 and extension-gap contents are not asserted.
The pinned paths are `FILESIZE` (`MSDOS.ASM:2573-2604`), `BLKWRT`/`FINBLK`/
`WRTEOF` (`1425-1451,2189-2225`) and `CLOSE` (`1013-1098`). Dispatch, FCB,
allocation and close logic are extracted production code. Caller memory, DMA,
directory and FAT metadata, and sector I/O remain in-memory adapters; physical
media, a fresh link and runtime stack fit remain open.

The expanded DIR fixture includes exact mixed-case pattern and switch cases
for separated and attached `/W` and `/P`, explicit drive selection, combined
switches, an unknown switch before `/W`, and reset on the next command. Case
103 also reseeds its `FOO.TXT` root entry after the preceding wildcard test
reuses that slot. The scanner correction follows `COMMAND.ASM:814-835` by
continuing through switch letters and inspecting attached slash bytes rather
than skipping the complete pattern token. The root search is the extracted
guest `fcb_search` with synthetic sectors; no guest COM or stack-fit claim is
made.

A further cancellation case starts with `OLD` at column 5, enters `A`, physical
LF and `B`, then uses ESC/E. The next key is observed at column 5, not zero;
Tab reaches column 8, Backspace erases it, and `X` plus ESC/U saves `XLD\r`.
The exact echo is 28 bytes: `41 0D 0A 42 5C 0D 0A`, eight spaces, three
`08 20 08` sequences, then `58 4C 44 0D`. All 11 keys are consumed and caller,
output and keyboard sentinels are checked. Pinned `NEWLIN` saves STARTPOS
(`MSDOS.ASM:2724-2731`), `PHYCRLF` preserves it while returning to GETCH
(`2799-2801`), and KILNEW pads to it before restarting through NEWLIN
(`2803-2811,3100-3108`). This is extracted host code only, not guest execution
or runtime stack-fit evidence; #80 guest verification still needs to connect
runtime stack fit, and C01 remains open.

The NUL sequential host fixture also runs actual production OPEN and `rnd_work`
for AH=22h on AUX. RR 127 sends `00 80 1A` from `00 80 1A 99`, proving the
terminator is transmitted before the loop stops; RR 128 sends `FF 00 81 7F`.
Both preserve caller RR, derive NR/EXTENT at the 127/128 boundary, retain FCB
and DTA guards, and leave disk/FAT/directory/console counters unchanged. The
pinned `STORE` device branch is `MSDOS.ASM:2067-2084`; WRTDEV's AUX selection,
`AUXOUT`-then-Ctrl-Z check, and `ENDWRDEV` return are `2011-2045`. AH=04h
PUNCH separately calls `BIOSAUXOUT` at `438-445`. The output endpoint is a
capture adapter, so this establishes extracted host behavior only, not serial
hardware or guest execution. No production difference was confirmed. #80
guest verification still needs to connect runtime stack fit, and C01 remains
open.
