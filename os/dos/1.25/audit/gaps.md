# DOS 1.25 gaps

Start with the disk error contract. Both the kernel and COMMAND use it. Changing the prompt without changing the code that supplies the error would leave applications with the wrong status. For the tools, fix instruction selection before trusting programs assembled in the guest.

These are findings from source at [cbfddfd](https://github.com/acoliver/andlang-examples/tree/cbfddfd3f76dfdd29b56c0e39a4b55e03fb7f8c2/os/dos/1.25). The [ledger](ledger.tsv) gives the complete scope of each ID. **D** means a difference visible in source, **M** a missing path, **A** a platform or implementation substitution, **U** a comparison still needed. A finding applies to the cited path. All other paths under that ID remain unverified. P0 means possible wrong writes, wrong execution or loss of control, P1 a missing contract or unsupported configuration, P2 presentation or a narrower compatibility question. Severity describes impact if exercised, not observed failures.

Original line numbers refer to the [pinned source](https://github.com/microsoft/MS-DOS/tree/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source). M is MSDOS.ASM, I is IO.ASM and C is COMMAND.ASM. K is [src/main.and](../src/main.and), S is [command/src/main.and](../command/src/main.and). Each tool uses its own `src/main.and`.

## Boot, storage and services

| ID | Priority | Evidence and impact |
| --- | --- | --- |
| K02 | P0 D | M1239-1289 advances by completed sectors. I870-894 and C101-122,359-430 use an even error index. K1655-1754 passes BIOS status in DI and can advance by a track run on Ignore. K5195-5241 also needs an absolute I/O status contract. S792-873 formats a different prompt. A write-protect result of 3 in [critmedia](../tools/tests/critmedia.asm) describes the port, not DOS index 0. Retry can repeat good sectors. |
| K04 | P0 A/D | M932-1012,2620-2655,3755-3903 and I689-796 distinguish physical devices, drivers and media. K1827-1954,2031-2082,4409-4429 use PC geometry, a shared FAT, a nine-sector limit and a descriptor comparison. Dirty same-drive access returns before rereading. A same-format swap can leave the wrong geometry or owner. A returned pointer can outlive its contents. |
| K05 | P0 D/M | M448-515 signals HURTFAT. K1303-1350 and the class construction at K1655-1678 lack that bad-link interrupt path. M2390-2430 searches both sides of a link; K3962-3987 starts at 2. Even successful writes can produce different chains. M1055-1094,1660-1796,2656-2682 require dirty ordering. K2005-2030 rejects total FAT failure on Ignore, K4396-4400 discards reset flush status. Do not expose stale bytes to make a trace match. |
| K01 | P0 A/U | M266-347 saves a user frame, CALL 5 reshapes it, M1356-1395 restores exit state. [Startup](../src/kernel_startup.asm#L46) calls INT 21h then RETF. K4232-4265 stages global registers and switches stacks. K5316-5355 returns through the shell. Flags, nested handlers and PSP vector ownership can affect the next call. Unassigned AH values fall through at K4481. The four zero services in M398-405 are intentional. |
| K07 | P0 U | M1396-1659,1865-2010,2048-2361 shares SETUP and cursor arithmetic. K2909-3146,3548-3722,4522-4896 splits sequential, random and block work. Boundary and random probes do not settle all record widths, crossed extents, device returns, partial allocation or zero-record EOF changes. Compare count, bytes and metadata together. |
| K06 | P1 U | M545-931,1013-1054,1123-1193,2494-2572,3189-3341 share name and directory state. K2201-2737,4011-4069,4897-5156 stages and copies records. The 00 terminator is the change in M31. Deletion, replacement at a sector boundary, stale close, wildcard collisions and all parser defaults need byte and continuation checks. |
| K03 | P1 D/U | M220-252,2705-2987 dispatch template editing; K850-973 needs a key comparison. M3033-3075 consumes stop at status check and repeats after INT 23h IRET. K4387-4389 uses BIOS status directly, K729-749 sets an abort flag. M3638-3644 separates device lists; K3754-3786 accepts IBM aliases too. A filename can become a device. Check residual CR handling at K3834-3923. |
| K08 | P1 A/U | M3412-3618 derives calendar state from elapsed days. I268-349 uses the board clock. K1053-1302,4450-4469 mixes PC RTC and tick calculations. The GETDATE path reads RTC directly. Validate rollover, unavailable RTC, hundredths and stored timestamps together. |
| B01 | P1 A/M | STDDOS:9-21 selects MSVER, low memory and no debug stack. M3904-4030 also has relocation and memory limits. [Boot](../boot/boot.asm#L80) compares eight bytes and loads the project layout; K6471-6569 installs vectors and launches COMMAND. No equivalent switch build matrix identified. A same-stem file can be mistaken for the kernel. |

## Board support

[IO.ASM](https://github.com/microsoft/MS-DOS/blob/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source/IO.ASM#L112) has fifteen jump slots. [tables.tsv](tables.tsv) gives PC counterparts by byte offset. The PC functions do not implement the board ABI. A PC-only result cannot close the following rows for a full source port.

| ID | Priority | Evidence and impact |
| --- | --- | --- |
| I01 | P1 A/M | I1-267,1929-1933 defines board switches, register addresses, a jump table, interrupt and timer setup, COMMAND loading and DOS offsets. M168-193 expects far slots. K6471-6569 and PC startup replace this whole boundary, including MAPDEV. An SCP caller cannot use the same interface. |
| I02 | P1 A/M | I350-618 includes polled and interrupt-driven input, full queues, print buffering, parallel and serial ready loops. K590-685 uses BIOS calls. An AUX or printer probe does not establish queue order, overrun, flush or busy timing. |
| I03 | P1 A/M | I619-816,955-1928 covers SCP, Tarbell SD/DD, Cromemco 4/16, WD variants, motors, track history, fast seek, double sides and old-format aliases. K1475-1633 and K1902-1954 issue PC CHS transfers. Missing physical state affects change detection, retry and direct reads. |

## COMMAND

The eleven COMTAB entries at C181-203 are in [tables.tsv](tables.tsv), including the two pairs of aliases. S2438-2558 dispatches by word and also handles a drive change or falls through to external search. The kernel fallback at K5368-5546 cannot stand in for this program.

| ID | Priority | Evidence and impact |
| --- | --- | --- |
| C01 | P0 D/M | C321-358,431-636 checksums and reloads a transient region. S597-652,874-909,1467-1609 retain the shell. C2041-2050 rounds the header to pages. S1346-1372 uses paragraphs directly. This changes available memory and can select different program bytes. [build-command.sh](../tools/build-command.sh#L93) counts three W1019 warnings without establishing their locations. |
| C04 | P0 D/U | C1322-1494,1531-1598,1651-1742 searches, substitutes, counts and closes destinations. The source-built QEMU comparison checks literal, repeated-source, wildcard and missing-source COPY commands on separate copies of the generated AndLang-kernel disk. A literal missing source yields zero copies without a `File not found` message; the port's previous extra message is removed. The independent wildcard regression retains this case. S2324-2396 substitutes before ambiguity and counts one fixed destination; S2277-2307 prints each multiple-destination source, stops on self-copy and reports zero. Remaining: S2108-2125 snapshots matches before writes and excludes same-command-created matches; S1797-2108 needs a fault check after writing an append. See [PARITY.md COPY](../PARITY.md#copy) and [reference-baseline.md](reference-baseline.md#command-copy-differential). |
| C03 | P1 D | C661-748,905-952,1743-1761 saves a position, reopens and prompts for media. S1243-1327 keeps the open batch state. Replacement media, nested BAT, Ctrl-C and parameter overflow can change the next command. |
| C02 | P2 D/U | C30-38 selects colon for MSVER. S896 uses `>`. C1029-1240 and S910-1193 differ in name and size columns. Compare paging, switch rejection, drive syntax and counts. C1241-1321,1779-1785 versus S1194-1237,1610-1644,2429-2437 still need all confirmation, TYPE and PAUSE exits. |
| C05 | P2 U | C1790-2027 versus S2559-2928: compare no-AUTOEXEC startup, empty responses, separator and numeric overflow, year bias, invalid retry and clock output. A successful leap-day set does not settle parsing. |

## Guest tools

The token comparisons below come from source expressions. A missing exact spelling means there is no matching entry in the inspected guest lookup. A matching spelling can still select the wrong handler. See [tables.tsv](tables.tsv) for each descriptor and [areas.txt](areas.txt) for the corresponding parser, generator and output routines.

| ID | Priority | Evidence and impact |
| --- | --- | --- |
| A03 | P0 D/M | ASM.ASM:3158-3160 assigns JP to EBh, 3226-3228 assigns JPE to 7Ah. [Guest ASM](../asm/src/main.and#L553) now maps JP to EBh and JPE to 7Ah; [test-scp-guest](../tools/test-scp-guest.sh) assembles both and checks the exact Intel HEX bytes. JP P/M are also checked as JNS/JS with their operands. JMPS, SEG and the SCP string spellings remain open, as do the other untested mnemonic routes. |
| A02 | P0 D/U | ASM.ASM:1800-1859,2489-2510 distinguishes locations; guest ASM:510-511,2174-2176 sets one LC for ORG and PUT. Compare DM, ALIGN, IF nesting, relative fixes, identifiers, expression precedence, register sizes and addressing. Lines 2200-2210 ignore some declarations and reject INCLUDE. MASM directives in STDDOS do not establish an SCP assembler requirement. |
| A01 | P1 D/M | ASM.ASM:72-145,2343-2974 handles output selection, fixups, listing, symbol dump and disk errors. Guest ASM:673 silently returns at 512 symbols, 2448 limits input to 28671 bytes, 2486-2602 runs passes without the original dump. ASM.ASM itself is 59776 bytes. |
| A04 | P1 M | ASM.ASM:931-958,1292-1504,3523-3720,3866-3897 has a separate floating parser, formats, wait and stack variants. Guest ASM:436-566,2116-2210 has no corresponding 8087 table. |
| T02 | P0 D/U | TRANS.ASM:934,954,1076 and the surrounding tables select BIT, DJNZ and SET families. Guest TRANS now recognizes BIT, DJNZ and SET; the guest test checks full output instructions and operands (`TEST B,[BX],08H`, `DEC CH`, `JNZ LOOP`, and `OR B,[BX],20H`). It also checks JP P/M as `JNS POS` and `JS NEG`. The packed-word comparison defects and repeated DJNZ value are fixed. The remaining TRANS scope is open: other aliases, DM's PSEUDO route, warning text, register preservation and the remaining table routes need focused coverage. IF and ENDIF are recognized as source pass-through directives. DM is now recognized and uses the same source pass-through path; exact guest parity for PSEUDO operand handling remains unverified. |
| T01 | P1 D | TRANS.ASM:69-115,139-206 refills and pads records. Guest TRANS:259-270,1456-1526 limits input to 8191 and output to 16383 bytes and writes the used length. Expansion can lose output. |
| H01 | P1 D/U | HEX2BIN.ASM:18-72,85-195 derives COM, takes adjustment from the second argument, ignores type and can fall through SHOWERR to DONE. [Guest HEX2BIN](../hex2bin/src/main.and#L368) bounds destinations below 32767, uses sequential output and parses an output name before adjustment at 459-514. Check partial files, EOF, address wrap and errors rather than assuming strict Intel HEX rules. |

The [plan](plan.md) gives the order and exit conditions. [PARITY](../PARITY.md) records earlier checks. None of the differences here establishes the behaviour of another release.
