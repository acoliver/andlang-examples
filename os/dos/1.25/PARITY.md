### INT 21h AH=21h/22h random FCB device host fixture

Pinned `MSDOS.ASM:1410-1418` routes AH=21h/RNDRD and AH=22h/RNDWRT through `GETRRPOS1`, LOAD/STORE and `FINRND`; device reads enter `READDEV` (`1817-1828`), and device writes enter `WRTDEV` (`2011-2045`). `READCON` emits the leading Ctrl-Z as the final byte and `ENDRDDEV` clears DEVID bit 40h (`1808-1859`); `WRTDEV` restores that bit before dispatch, so an EOF-latched CON FCB still writes through `WRTCON`/`OUT` (`2020-2044`). `FINRND` preserves the caller's RR while deriving NR and extent from it (`1434-1443`).

`tools/test-fcb-nul-sequential-host.sh` extracts production OPEN, `rnd_work`, the AH=21h/22h single-record bridge, random read/write routines and device endpoints before compilation; only BIOS and segmented-memory adapters are supplied. One opened PRN FCB is used without CLOSE/OPEN or an intervening cursor reset. AH=21h at RR 127 and 128 returns EOF, leaves each poisoned 128-byte DTA untouched, preserves DEVID and RR, and derives NR/extent as 127/0 and 0/1. On that same FCB, AH=22h at RR 127 and 128 returns success, emits exactly `41 09 42` from `41 09 42 1A 59` (raw TAB, Ctrl-Z excluded, no later byte), and preserves RR while deriving the same NR/extent pairs.
### INT 21h AH=28h AUX block-write DMA boundary host fixture

Pinned `MSDOS.ASM:1425-1444` routes AH=28h through `GETRRPOS`, `STORE` and `FINBLK`; `STORE` calls `SETUP` before device dispatch, and `SETUP`'s `PARTSEG` computes only whole records from the remaining segment bytes (`1471-1590`, especially `1566-1578`). `WRTDEV` sends AUX bytes through `WRTAUX`; AUX sends Ctrl-Z itself and stops the remaining request, while `ENDWRDEV` restores the full requested record count before `FINBLK` derives the returned RR, NR and extent (`2011-2045`).

`tools/test-fcb-nul-sequential-host.sh` extracts production `fcb_write_random_block28`, `fcb_write_block_far`, `fcb_store`, `write_device`, `fcb_fit_count` and `fcb_fit_trims`, along with the production OPEN/device paths. With one AUX FCB already carrying the EOF-latched `BEh` DEVID, `RECSIZ=4`, `RR=127`, and `CX=2`, DMA `FFFDh` fits no whole record: status `AL=2`, actual `CX=0`, RR/NR/extent reset to `0/0/0`, AUX output stays empty, the DTA bytes and offset-zero sentinel stay unchanged, and the queued AUX input remains untouched. With RR restored to 127, one record fits at DMA `FFFCh`: status `AL=2`, actual `CX=1`, the returned cursor is `RR=128`, `NR=0`, extent `1`, and capture is exactly `41 42 43 44`. The test stages that returned FCB unchanged for a one-record retry at safe DMA `6E00h`; status is `AL=0`, actual `CX=1`, RR/NR/extent become `129/1/1`, and uninterrupted capture is exactly `41 42 43 44 45 46 47 48`. It checks DEVID, RR high bytes, extent, segment and offset-zero guards, and unchanged disk, FAT, directory, console and AUX-read counts. No production discrepancy was confirmed, so production source did not change. A targeted scratch negative forces one record to fit only for the `FFFDh`/four-byte AH=28h case; the new no-room assertion fails because the fixture observes one transferred record. This is host-extracted production code with scripted endpoints, not guest INT 21h execution, a live UART, or runtime stack-fit evidence. #80 guest verification must still link runtime stack fit; C01 remains open.

### INT 21h AH=28h CON block-write DMA boundary host fixture

Pinned `MSDOS.ASM:1425-1444` routes AH=28h through `BLKWRT`, `STORE` and `FINBLK`; `SETUP`/`PARTSEG` trims to whole records and sets DSKERR=2 when the DMA request crosses the segment end (`1471-1590`). Device writes route to `WRTCON`, which stops before Ctrl-Z and calls `OUT`; `OUT` sends ordinary bytes to BIOSOUT and, when PFLAG is set, BIOSPRINT, while `TAB` expands to the next eight-column stop (`2011-2045,3017-3110`). `ENDWRDEV` restores RECCNT for FINBLK, so the returned count includes requested records even when device output stops on Ctrl-Z.

`tools/test-fcb-nul-sequential-host.sh` extracts production OPEN, `fcb_write_random_block28`, device write and `con_out`; only BIOS and segmented-memory endpoints are adapters. An already opened, EOF-latched CON FCB uses `RECSIZ=4`, `RR=127`, PFLAG enabled, and column 5. `CX=2` at DMA `FFFDh` returns `AL=2`, `CX=0`, resets `RR/NR/extent` to `0/0/0`, and leaves display, printer, column, and the guarded DMA bytes untouched. With RR restored to 127, one `ABCD` record fits at `FFFCh` and writes exactly `41 42 43 44` to both display and printer, ending at column 9; status/count are `2/1` and the cursor is `128/0/1`. The returned FCB is retried unchanged with `CX=1` at `7000h`; the record begins with TAB and then `ZCD`, producing exactly `41 42 43 44` + seven `20h` bytes + `5A 43 44` on both endpoints, ending at column 19 with status/count `0/1` and cursor `129/1/1`. Guards include offset zero and both sides of each DMA region; disk, FAT, directory and AUX request counters do not change. Source comparison found no production discrepancy. A scratch-only negative that suppresses TAB expansion only when the retry begins at column 9 fails the new exact-output assertion (380). This is host-extracted evidence with BIOS and segmented-memory adapters, not guest INT 21h execution or runtime stack-fit evidence. #80 guest verification still needs to link runtime stack fit; C01 remains open.

### INT 21h AH=28h PRN block-write DMA boundary host fixture

Pinned `MSDOS.ASM:1425-1444` routes AH=28h through `BLKWRT`, `STORE` and `FINBLK`. `SETUP`/`PARTSEG` at `1471-1590` limits transfers to complete records before `WRTDEV`; PRN/LST bytes take `WRTLST`/`LISTOUT` (`2011-2045,3163-3170`), which sends each byte to BIOSPRINT without CON tab expansion or AUX I/O.

`tools/test-fcb-nul-sequential-host.sh` extracts production OPEN, AH=28h block-write workhorse and device output code before compiling; BIOS and segmented-memory endpoints are adapters. With the opened PRN FCB at `RECSIZ=4`, `RR=127`, and `CX=2`, DMA `FFFDh` fits zero records and returns `AL/CX=2/0`, resets RR/NR/extent to `0/0/0`, emits no printer bytes, and preserves DMA guards including offset zero. With RR restored to 127, one record fits at `FFFCh` and returns `2/1`, advancing RR/NR/extent to `128/0/1`; printer capture is exactly `41 09 42 09`, retaining both raw TAB bytes. The returned FCB is retried unchanged at safe DMA `7000h` for `CX=1`; it returns `0/1`, reaches `129/1/1`, and capture continues exactly once with `43 09 44 09`. CON/AUX output and request counters, disk/FAT/directory counts and guards remain unchanged. Source comparison found no production discrepancy. A scratch-only negative forces the FFFDh request to fit one record and fails the no-room check. This is extracted-host evidence, not guest INT 21h execution, physical printer behavior or runtime stack-fit evidence. #80 guest verification still needs to link runtime stack fit; C01 remains open.


The same fixture opens CON, reads a leading Ctrl-Z as a partial 128-byte record (`1Ah` plus zero fill, status 3), observes DEVID `FFh` to `BFh`, then exercises AH=22h at RR 127 and 128 on the still-open FCB. Both writes return success, preserve RR, derive NR/extent as 127/0 and 0/1, route `41 09 42 1A 59` through CON as exact console bytes `41` + seven spaces + `42`, and exclude Ctrl-Z and the following `59`. The latch and RR remain; a following AH=21h returns EOF without another input request or DTA change. CLOSE/OPEN restores `FFh`. DTA boundary guards and zero disk, FAT and directory effects are checked. Pinned behavior matches production's existing `id | 40h` normalization at the `write_device` call sites; no production source change was needed. The fixture runs extracted host code with synthetic memory and endpoints; it is not live INT 21h, guest execution or runtime stack-fit evidence. The exact parent source passes this complete fixture. A targeted scratch negative that blocks the CON branch while the EOF latch is set fails the exact CON output assertion. #80 guest verification still needs to link runtime stack fit; C01 remains open.

### INT 21h AH=03h READER consecutive AUX input host fixture

Pinned `MSDOS.ASM:432-437` routes READER through `STATCHK` and then `BIOSAUXIN`; `STATCHK` at `3033-3075` consumes Ctrl-S and its resume key before the read. The reference establishes the DOS call ordering and byte returned by the BIOS endpoint. It does not establish UART port configuration or BIOS timeout status behavior. INT 14h AH=02h receive reports error/timeout in AH bit 7; the production `aux_in` retries while that bit is set, restores AH=02h before every retry, and uses port DX=0. AH values such as 7Eh and 7Ch are not timeout indications, and AH bit 0 is not the success test.

`tools/test-con-buffered-host.sh` extracts production `dispatch21`, `aux_in`, `statchk` and the AH=03h branch. The AUX adapter rejects any BIOS selector other than AH=02h receive or AH=01h transmit with exit 97, checks every receive uses port 0, and exits 98 when the scripted receive queue is exhausted. Consecutive receive responses are raw AX values `8041h` and `E000h` (errors), then `60E1h` (success although AH bit 0 is clear); the first call returns AX `03E1h` after exactly three AH=02h requests. Without resetting the input script, the next AH=03h returns `5Ah` from `605Ah` as AX `035Ah` on the fourth request. Independent tests include `6000h` as a successful NUL. Status/peek/AUX-read traces are exactly `1,4,6,6,6` then `1,4,6`; BIOS status polls total 2 and keyboard reads total 0. Pending `B`,`C`, display/printer sentinels, cursor column 6 and PFLAG remain unchanged. Existing AH=03h printable, NUL, high-bit, retry, Ctrl-S/P/N and response-exhaustion controls remain. This is host-extracted production code with scripted BIOS responses, not guest INT 21h execution or a claim about physical UART behavior. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

### INT 21h AH=04h PUNCH auxiliary output host fixture

Pinned `MSDOS.ASM:438-445` moves DL to AL, calls `STATCHK`, restores AX, and calls `BIOSAUXOUT` directly. `STATCHK` at `3033-3075` polls BIOSSTAT; Ctrl-S consumes the resume key and Ctrl-P/N updates PFLAG before PUNCH restores the character and writes it. `LEAVE` at `324-343` returns the handler's AL in the saved caller frame while retaining the caller's AH. The BIOS AUX endpoint is declared at `MSDOS.ASM:183`; the source call establishes the byte passed to AUX, not firmware-specific status bits.

`tools/test-con-buffered-host.sh` extracts the production AH=04h branch, `aux_out`, and `statchk`. Its only AUX endpoint adapter records the BIOS register byte; status, peek and keyboard reads use the existing scripted BIOS adapters. With PFLAG clear and set, DL=41h, 09h and E1h each produces exactly one matching AUX byte, returns AX=0441h, 0409h or 04E1h, polls once, leaves a queued ordinary `A` untouched, and does not change display output, printer output or cursor column. Ctrl-S followed by Ctrl-P or Ctrl-N consumes exactly those two keys and then writes E2h once; the observed order is status, peek, read, read, AUX write, with two BIOS reads at the write. PFLAG ends set for Ctrl-P and clear for Ctrl-N; display, printer and cursor remain unchanged. A full run against parent `35a70f1fd39d7b2bbe35b02915940c21b15db8f5` fails the first exact AX check because the parent omits STATCHK and returns zero instead of DL. This is host-extracted source evidence, not guest INT 21h execution or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

### INT 21h AH=05h LIST printer output host fixture

Pinned `MSDOS.ASM:3163-3170` implements LIST as `AL=DL`, calls `STATCHK`, restores AX, then calls `BIOSPRINT` directly. It does not route through `OUT`, and `PFLAG` does not gate this service. `STATCHK` at `3033-3075` polls BIOSSTAT and may process Ctrl-S/P/N; `BIOSPRINT` is the printer entry declared at `181`. By contrast, AH=02h routes DL through `OUT` (`3017-3030`): printable bytes update the cursor and go to BIOSOUT, and BIOSPRINT is called only when PFLAG is set; TAB expands through spaces via `OUT` (`3100-3110`). `LEAVE` at `324-343` restores the caller register frame and substitutes the returned AL, so this fixture asserts only that caller AH remains 05h; the pinned BIOSPRINT call does not establish an AL contract.

`tools/test-con-buffered-host.sh` extracts the production AH=05h dispatch branch and production `statchk`, with BIOS status, console and printer adapters only. DL=41h and DL=09h each produce one exact printer byte under PFLAG both clear and set; TAB is a raw 09h printer byte, not expanded spaces. For each, the fixture checks the console-output sentinel, cursor column 6, queued `A`/`B`, zero BIOS reads and one status poll. A Ctrl-S fixture queues Ctrl-P then sentinel `B`, prints raw DL=E1h exactly once, records `BIOS_READ_COUNT=2` at the printer write, preserves caller AH=05h, and leaves display, column 6 and `B` unchanged. A parallel Ctrl-N case prints raw DL=E2h once and clears PFLAG. A following AH=02h `Z` is printer-echoed only after Ctrl-P; after Ctrl-N it reaches the console without printer output. For comparison, AH=02h at column 6 expands TAB to two console spaces and advances to column 8; PFLAG controls whether those spaces reach the printer. The production branch already calls STATCHK before BIOSPRINT, matching pinned `MSDOS.ASM:3163-3170`; no production change was needed. A scratch-only source ordering control moved BIOSPRINT before STATCHK and failed check 252 because the write observed zero BIOS reads rather than two. This is host-extracted evidence, not guest INT 21h execution or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

### INT 21h AH=0Bh CONSTAT host fixture

`tools/test-con-buffered-host.sh` now extracts the production AH=0Bh dispatch branch and its `bios_stat` adapter alongside the existing console checks. With one scripted pending `A`, two polls each return `AX=0BFFh` and leave the key queued; `BIOS_POLL_COUNT=2`, `BIOS_READ_COUNT=0`, output remains empty, and the starting cursor column remains 6. A direct AH=08h read returns `AX=0841h` and consumes the key once. The final poll returns `AX=0B00h`; totals are three polls and one read, with no echo, no cursor change, and output guards intact. Pinned `MSDOS.ASM:3122-3126` calls `STATCHK`, sets AL to zero, then sets AL to FFh when ready. `LEAVE` at 324-343 restores the caller's AX and replaces saved AL. These checks run production-extracted host code with scripted BIOS input/status and in-memory output, not the guest interrupt path or runtime stack fit. #80 guest verification still needs to link runtime stack fit; C01 remains open.

### INT 21h AH=06h output and AH=0Ch console redispatch host fixture

`tools/test-con-buffered-host.sh` extracts the production AH=0Ch flush branch,
the production AH=06h dispatch branch, `raw_console`, and console
input/editing routines. Pinned `MSDOS.ASM:412-427` saves AX across BIOSFLUSH,
then redispatches AL values 01h, 06h, 07h, 08h and 0Ah. `MSDOS.ASM:3143-3160`
sets AL from DL; DL other than FFh takes RAWOUT directly to BIOSOUT, while
DL=FFh uses BIOSSTAT and BIOSIN. `LEAVE` at `MSDOS.ASM:324-343` restores the
caller's AX and replaces only saved AL. The host fixture checks exact `0641h`
and `0609h` results for direct printable-A and tab output, plus `0C5Ah` and
`0C09h` through AH=0Ch/AL=06h. A and tab each produce one exact BIOS byte,
leave a starting cursor column of five unchanged, and preserve the output
sentinel. Direct calls leave queued keys untouched; AH=0Ch drains stale keys,
then output does not consume another key. A scratch negative source that
routes raw output through `con_out` fails at the cursor assertion. The fixture
also retains DL=FFh ready/empty tests, stale-key redispatch to AH=01h/07h/08h,
exact AX and echo
checks, and AH=0Ah caller-buffer, guard and invalid-selector controls. It uses
host-extracted production code with BIOS and segmented-memory adapters, not
guest execution or runtime stack-fit evidence. Guest verification remains open
under #80, including stack fit; C01 remains open.

For AH=02h, pinned `MSDOS.ASM:3015-3030` loads DL into AL and calls `OUT`;
`TAB` at 3100-3110 expands spaces through `OUT`. `LEAVE` at 324-343 restores
AX and replaces only saved AL. The host fixture now extracts the production
AH=02h dispatch branch and `con_out`: printable `G` writes one byte, returns
`0247h` with AH preserved and advances column 4 to 5; TAB from column 5 writes
three spaces, returns `0220h` and advances to column 8; CR writes CR and
resets the column; LF writes LF without changing the column; BS writes BS and
decrements a nonzero column. With printer echo enabled, the TAB case also
checks all three spaces reach BIOSPRINT and the printer-output guard remains
intact. Each case checks exact console output, the trailing output guard and
that queued keyboard bytes were not polled. The complete parent
source fails the printable AX assertion; updated source passes. The prior
AH=06h and AH=0Ch checks remain intact. This is host-extracted code, not guest
execution or runtime stack-fit evidence. Guest verification remains open under
#80, including stack fit; C01 remains open.

For AH=09h, pinned `MSDOS.ASM:3172-3182` loads from DS:DX until the first `$`, calling `OUT` for each preceding byte. Embedded NUL is therefore output data; TAB expands to the next 8-column stop through `OUT`, and bytes after the first dollar are not consumed. `LEAVE` at `MSDOS.ASM:324-343` restores the caller's AX and substitutes the final AL, `$` (`24h`). The fixture extracts production `dispatch21`'s AH=09h behavior, `str_out` and `con_out`, using only BIOS and segmented-memory adapters. With caller DS `1234h`, DX `0080h`, guarded bytes `41 00 09 0D 0A 42 24 43`, and starting column 5, output is exactly `41 00 20 20 0D 0A 42`; the NUL does not stop output, TAB expands from column 6, CR resets the column and LF leaves it at zero. It checks AX `0924h`, the final cursor column 1, untouched caller bytes and sentinels, console guards, and matching printer echo when enabled versus no printer output when disabled. An empty `$` returns `0924h`, writes no output and leaves column 6 unchanged. This is extracted host evidence, not guest INT 21h execution or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

### ASM production main host harness

For replacement attributes, pinned `MSDOS.ASM:619-628` rejects a match only
when the existing hidden/system bits are not included in the FCB's requested
attributes. `MSDOS.ASM:1123-1168` returns `FFh` on that mismatch before
`RELEASE`; otherwise it releases the old chain, writes the requested attribute
byte and reuses the matching directory slot. Read-only, directory and archive
bits do not affect replacement eligibility. The guest now applies that same
hidden/system test and writes the full requested attribute byte. The full-root
ASM-main harness replaces a read-only-plus-archive `MIXED.HEX` in place, then
runs ASM main against a hidden version of that entry and checks the create
status, `Cannot create output file` diagnostic and no output writes. A
system-attribute direct FCB-create probe also checks `FFh`. Both rejection
cases preserve directory bytes, both FAT mirrors and the original payload
bytes. It runs on synthetic sectors and does not establish physical-media
behavior or runtime stack fit.

`tools/test-fcb-create-extended-host.sh` extracts production `fcb_seq_work`,
`fcb_create` and FAT12 accessors. Its caller is a 44-byte extended FCB passed
through the AH=16h dispatch; the seven-byte header has nonzero reserved bytes
and is checked after staging back out. Synthetic sectors check exact status,
attribute byte, reused directory slot, released two-cluster chain and
preservation of neighboring FAT entries for normal, read-only, archive,
hidden/system mismatch, and explicitly allowed hidden/system replacement
cases. The complete parent kernel source fails the allowed-hidden replacement
case with status `FFh`; the updated source succeeds with status `00h`. This is
host-extracted code with in-memory sector adapters, not guest execution or
physical disk I/O, and does not establish linking or runtime stack fit.

The same fixture extracts `fcb_seq_work`, `device_id`, `open_device`, and
`fcb_close_matching` for normal and extended `NUL.TXT` CREATE/CLOSE. A live
same-name disk entry has a nonzero cluster and size. CREATE returns the NUL
DEVID and initializes the device fields; CLOSE returns success. Both routes
leave every root-sector byte and both FAT snapshots unchanged and perform no
root reads or writes or FAT writes. The extended caller's header and trailing
guards remain intact. This follows `CREATE` (`MSDOS.ASM:1123-1168`),
`DEVNAME` (`516-543`), `OPENDEV` (`867-929`) and `CLOSE` (`1013-1053`). The
host fixture does not execute device data I/O or physical media. Production
FILESIZE host coverage separately routes `NUL1.TXT` through disk lookup, the
near-name control for `NUL.TXT`.


The full-root control now also covers replacement of an existing output. A
full synthetic C: root has `MIXED.HEX` in slot 5 with an eight-cluster chain
(20 through 27), while all other C: clusters are occupied. Production ASM main
creates and closes a new `MIXED.HEX` in that same slot. Its four-cluster chain
reuses 20 through 23; 24 through 27 become free. After clearing FAT, sector and
directory caches, production FCB open/read returns exactly 1,619 independently
constructed HEX bytes and the recorded size is 1,619. Both FAT copies agree,
all unrelated allocated clusters and 15 other root entries remain unchanged,
and the earlier new-file/full-root rejection control remains in the harness.
The guest ASM and kernel FCB routines run against synthetic in-memory sectors;
this does not establish physical-media behavior, linked COM execution or
runtime stack fit.
`tools/test-asm-main-host.sh` extracts ASM's production `main` body, the
kernel AH=29h parser and `find_file`/`fcb_open`, plus
`fcb_read_seq_far`/`fcb_load` and their fit/cursor helpers. The
harness adapts synthetic directory metadata, FAT loading and sector I/O;
it extracts the kernel's production `fat_get`, `cluster_sector`,
`fcb_read_seq_far` and `fcb_load`. The fragmented 1,052-byte source
uses packed FAT12 chain 2 -> 5 -> 7 -> EOC and must read sectors 20, 23, 25;
decoy sectors hold different bytes. Assertions cover source bytes, FCB cursor,
which finishes at record 2 for the 1,024-byte record size, both production ASM
passes and exact HEX `:02010000A55AFE\r\n:0000000000\r\n`.
Source bytes travel through the production sequential-read path into ASM's DTA
and `load_source`, then through both production passes. The fixture keeps the
deleted, wildcard-first, exact-second, wrong-extension and end-marker cases,
with the previous device, failure, output-suppression and close-count controls.
It checks the exact original Intel HEX and PRN stream. A second source places
CR at byte 127 and LF at byte 128, ends on a partial 128-byte FCB record, includes
Ctrl-Z followed by ignored assembly, and checks zero padding, FCB cursor
advance and exact HEX `:0101000001FD\r\n:0000000000\r\n` followed by Ctrl-Z.
The late disk-full case now runs a second `TEST.AAZ` assembly on the same
synthetic sectors after the production cleanup deletes both partial outputs.
It does not reseed the directory, FAT or data sectors. Cleanup frees every
cluster needed by the retry while clusters 16-80 remain reserved. The second
run uses production `fcb_create`, `find_file`, `fcb_open`, FAT allocation,
sequential writes, close, reopen and readback. It reuses deleted directory
slot 6 (`E5h`) and allocates the exact reclaimed chain
`3 -> 4 -> 6 -> 8 -> FFFh`; PRN stays suppressed. After clearing caches, all
1,619 HEX bytes match the independent expectation, and each output FAT link
matches both mirrors. Focused output reports the reused slot and chain.
Directory-sector and physical sector I/O remain in-memory adapters; source
seeding and the first failure's output creation are harness setup paths, not
DOS media execution. This is not
ASM.COM or real DOS file I/O, and it does not establish fresh linking or
runtime stack fit.

The separate `b:MiXeD.bCd` fixture uses production ASM `main` with independent
synthetic B, C and D volumes. It checks the parsed source drive B, HEX drive C
and PRN drive D, and requires zero B writes. After clearing FAT, sector and
directory caches, production FCB open/read reopens `MIXED.ASM`, `MIXED.HEX`
and `MIXED.PRN` on B, C and D and compares all bytes; opening `MIXED.HEX` on
B fails. Both FAT copies agree on C and D. The harness supplies distinct DPB
objects and 512-byte geometry, directory-sector routing and backing stores;
those are adapters, while ASM parsing, output creation, FAT allocation, FCB
open/read/write and close are production code. `TEST.BDE` remains a separate
selector-only case: D is supported and E is rejected without destination writes.
The opposite disk-full case uses the same production ASM main with `b:MiXeD.bCd`, a full C: FAT in both copies and writable D:. HEX fails with status 1 after PRN has written exactly 130 bytes. Before either delete, the test checks `MIXED.PRN`'s directory size and cluster and compares those 130 persisted bytes with the production PRN capture. It then checks both closes precede cleanup, both directory entries become `E5h`, the D: PRN allocation is reclaimed in both FATs, C: remains full, the B: source is unchanged with zero writes, and both deleted output names fail production open after cache clearing. The D-full control remains in the same harness. This is synthetic host evidence, not real media I/O or guest COM execution.

This is host integration evidence, not physical disk I/O, ASM.COM execution,
linking or runtime stack-fit evidence.

The same host harness extracts the production AH=11h/AH=12h dispatch branch
and `fcb_search1112`. After each production close and cache clear, SEARCH FIRST
and SEARCH NEXT run on the same persisted synthetic volume at byte lengths
65,664, 65,537, 65,536 and 65,408. A fixed-width `TEST????.ASM` pattern matches
both live `TEST.ASM` and `TEST1234.ASM`; a deleted `TEST.ASM`, live `TEST.TXT`
and `OTHER.ASM` are skipped. The test checks each 33-byte normal-FCB DTA
record, including drive, all 11 name/extension bytes, cluster and all four raw
size bytes. It checks the saved directory-entry cursor after each hit, that
the wildcard pattern remains unchanged, and the two guard bytes bracketing the
DTA result. Once NEXT exhausts the search, the returned `FFh`, saved `FFFFh`
cursor, untouched DTA and repeat-exhaustion behavior are checked. The backing
entries, FAT and data volume are not reseeded between the four size changes.
On that same volume, a separate `TEST????.ASM` caller starts at `TEST.ASM`,
then a second FCB starts exact `TEST1234.ASM` search and exhausts independently.
The first caller's pattern, cursor and DTA remain unchanged during the second
search; its NEXT then resumes at `TEST1234.ASM`. Both DTA buffers retain their
guard bytes, and the second caller's exhausted cursor is `FFFFh`.
Pinned `MSDOS.ASM:2494-2570` traces `SRCHFRST` through `GETFILE` to `SAVPLCE`,
which saves `FILDIRENT`/`DRVBP` and copies the drive and raw directory entry
to the DTA. `SRCHNEXT` restores the cursor and resumes through `CONTSRCH`;
`FINDNAME` skips deleted and nonmatching entries at 580-628. `KILLSRCH` and
`KILLSRCH1` set the cursor to `FFFFh` on failure and prevent another NEXT
from modifying the DTA. These are host-extracted production routines with
synthetic I/O, not guest execution, physical disk I/O or runtime stack-fit
proof.

For AH=12h with an FCB drive byte of zero, `fcb_search1112` resolves the saved
`DRVBP` against the initialized drive DPBs before choosing the directory for
NEXT; it does not use a changed current-drive default. The integrated host
harness uses separate A:/B: roots and distinct saved DPB offsets. It pauses an
A: wildcard search, starts and interleaves a B: search, switches the current
drive to B:, then verifies that A's next hit comes from A's root. A made-up
saved DPB is rejected with `FFh`, cursor `FFFFh`, and an untouched guarded DTA;
the wildcard, FCB pattern, no-write counters and earlier two-caller controls
remain checked. The reference path is `SRCHNXT` restoring `DRVBP` before
`CONTSRCH` (`MSDOS.ASM:2554-2570`), with `SAVPLCE` recording the pointer
(`2507-2524`). The extended-FCB case uses a default-drive A: caller with the
hidden attribute enabled and an explicit B: caller with the system attribute
enabled. Separate roots each contain the matching hidden/system entry followed
by an ordinary entry. After AH=11h on both drives, the current drive changes
to B: before AH=12h resumes A:, then changes back to A: before B: resumes.
The test verifies both saved FCB cursors and DPBs, that each drive returns its
second entry, and that the other 44-byte caller FCB remains unchanged. Both
40-byte extended DTA results are checked with guards before
and after the destination; output records include the `FFh` prefix, attribute
byte, drive, raw directory entry and size metadata. This exposed that the
extended-FCB branch recomputed default drive on AH=12h rather than resolving
its saved DPB. It now resolves only against initialized DPBs, matching the
normal-FCB path and the reference's restored `DRVBP`; an unmatched saved DPB
returns `FFh`, stores `FFFFh` in the normal FCB cursor and leaves DTA untouched.
The pinned source flow is `MOVNAME` (`804-833`), `SAVPLCE` (`2496-2533`) and
`SRCHNXT` (`2554-2570`). The integrated DIR host harness now calls the actual
extracted `fcb_search1112` from production `do_dir`. Separate A:/B: DPBs and
roots return exact A: rows for an unqualified `*.txt` search when current drive
changes from A: to B: between AH=11h and first AH=12h; the cursor reaches
`FFFFh`. A fresh unqualified command then returns B:'s exact rows. A
scratch-only control using the former adapter, which resolves current drive
on NEXT, fails the A: rows assertion. These are extracted production routines
with synthetic media and segment adapters; they do not establish
physical-media behavior, guest execution, a fresh link or runtime stack fit.


### ASM loader-to-driver host integration

`tools/test-asm-driver-host.sh` extracts production `load_source` and feeds
its FCB/DTA-stubbed result directly into both production `run_pass` calls,
without reseeding `SRCBUF`. CR and LF fall on opposite sides of the fixture's
127/128 byte boundary. Pass one resolves `TARGET=0103H`; pass two emits
`EB 01 90 90` at 0100H, 0102H and 0103H. The same loaded data then goes through
the production record flush and EOF writer. The exact HEX text is the record
`:04010000EB019090EF`, then the ten-zero terminator, each CRLF-terminated,
followed by Ctrl-Z. The fixture also loads a Ctrl-Z followed by ignored source bytes and checks its emitted record,
and forces an FCB read failure after a complete first record to confirm the
loader reports an error before pass or HEX output work. Only FCB/DTA output
endpoints are stubbed. This is host-extracted guest source, not ASM.COM
execution or real DOS file I/O. Linking and runtime stack fit remain open.

# DOS 1.25 source comparison

**Partial parity.** The guest boots its own kernel and `COMMAND.COM`, and
files written on the guest disk survive a cold boot. The source audit remains
open; the status below records the checks run for this change, not full DOS
1.25 equivalence.

## Test status

On 2027-01-01, `bash tools/full-suite.sh` ran the build, every host and QEMU
test and the five reference comparisons. 90 of its 92 steps passed. The other
two passed when run again on the same build:

- `copy-omitted` expected a wildcard COPY to miss the files it creates. Its
  expected results now match those of COMMAND built from `COMMAND.ASM`.
- `boot-8086` needs NASM, which the host lacked. The script now runs it in the
  test container.

The generated `COMMAND.COM` was 18,176 bytes, SHA-256
`320d823fbeef3a78b122f1b700243e047e3648ea977d7f53be721698acb37c74`.

On 2026-12-31, `bash tools/check-standalone.sh` passed all 50 checks,
including `drive`, `disk-errors`, `crit-media`, `message-bounds` and
`largest-program`. The run built the standalone media and verified its
recorded output checksums. The generated `COMMAND.COM` was 18,816 bytes, of
which 4,640 bytes of memory stay resident, SHA-256
`2cd21f91af694039bbafd97da63e28731b677510c8261c2713937ce534c8852e`.

`bash tools/ref125/compare.sh` passed on the same build. It assembles the
kernel from the pinned MSVER source, then compares source-built and AndLang kernels on shared
FCB boundary/reopen and AH=29h fixtures. A separate disposable-disk shell
comparison on 2026-12-24, before the COMMAND split, ran the source-built COMMAND on the generated AndLang kernel. It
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
| Boot and loading | `image-layout`, `boot`, `startup`, `hello`, `loader`, `exe`, `tsr`, `largest-program` |
| Kernel interfaces | `interrupts`, `absolute`, `call5`, `clockset`, `diskpt`, `drive`, `devices`, `auxprn` |
| File control blocks (FCBs) | `boundary`, `rndwrt`, `xfcb`, `mutate` |
| Disk formats and errors | `drive-geometry`, `fat-recovery`, `critical`, `crit-media`, `shell-critical`, `disk-errors`, `message-bounds` |
| COPY limits and failures | `copy-full`, `copy-many`, `copy-con`, `copy-con-large` |
| Shell | `batch`, `batch-args`, `datetime`, `dir`, `dir-switches`, `type`, `copy`, `copy-concat`, `copy-modes`, `copy-omitted`, `copy-wild`, `copy-live` |
| Guest programs | `editor`, `hex2bin-guest`, `work`, `scp-guest` |
| Host builds of `tools/scp/` | `asm`, `trans`, `hex2bin` |

The last row compiles separate host programs. It says nothing about the
guest `ASM.COM`, `TRANS.COM` or `HEX2BIN.COM`. In this list, guest `ASM`
and `TRANS` run on the small example in `work` and on the focused probes in
`scp-guest`. [compare-trans](tools/ref125/compare-trans.sh) and
[compare-hex2bin](tools/ref125/compare-hex2bin.sh) compare guest `TRANS` and
`HEX2BIN` with the originals.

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

[command-screen-compare](tools/test-command-screen-compare.sh) types the same
commands into COMMAND built from `COMMAND.ASM` and into the port, and compares
every screen. It covers `DIR /P` over several pages, `COPY /V` when the disk
stores a wrong byte, a source read error during an append, and reloading
COMMAND from a disk that holds a different `COMMAND.COM`.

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
| No whole record fits | Nothing moves, status 2. Sequential calls reset the cursor to record 0. Random and block calls store RR, NR and EXTENT as zero, because `PARTSEG` leaves DX:AX zero and `NOROOM` returns it to `FINRND`. The original kernel, built with `tools/ref125/build.sh`, passes step 19 of `tools/tests/boundary.asm`, which checks this for AH=21h. |
| A record ends exactly at the segment end | It moves, status 2. |
| 512 records of 128 bytes at offset 0 | 511 move, status 2. |

EOF and disk status take precedence over the trim status. A block call that
starts with `CX=0` remains a separate case: a write with `CX=0` sets the
file length. [boundary.asm](tools/tests/boundary.asm) is the fixture for
these rules.

### Sequential FCB reads on synthetic disk sectors

`tools/test-fcb-sequential-host.sh` extracts production `fcb_open`,
`fcb_read_seq_far` and `fcb_load` before compiling the host harness.
Its in-memory disk-sector adapter supplies a 16,517-byte file across a
sequential cluster chain. The test verifies 129 complete 128-byte records,
partial-record zero padding, physical EOF, record-number advancement, and
extent rollover from record 127 to record 128. The production open wrapper
and read paths run; directory lookup, `open_ent`, FAT lookup and sector reads
are adapters. This does not execute the guest kernel or establish disk-driver,
linked-size or runtime stack behavior. The kernel read path was compared with
pinned `MSDOS.ASM` `SETUP`/`PARTSEG` and `LOAD` (`1471-1590,1865-1930`);
no production discrepancy was found. The harness also checks 128-byte AH=14h
transfers at DTA offsets `FF7Fh`, `FF80h` and `FF81h`. `FF7Fh` copies one
record through `FFFEh` with status 0; the `FF7Eh` sentinel is preserved and
NR advances to 1. `FF80h` ends exactly at `FFFFh`, returns status 2 because
the two-record request was trimmed, and advances NR to 1. At `FF81h`, no
record fits, status 2 leaves NR/EXTENT at zero and sentinels at `FF81h`,
`FFFFh` and offset zero unchanged. Successful destinations match the
synthetic payload. These cases follow pinned `SETUP`/`PARTSEG` whole-record
fitting (`MSDOS.ASM:1471-1590`).

### Sequential FCB writes on synthetic disk sectors

`tools/test-fcb-sequential-write-host.sh` extracts the production
`fcb_write_seq_far`, `fcb_store`, FAT12 allocation and sector
mapping code before compiling the host harness. In-memory sector read/write,
directory lookup, date/time and FAT-load endpoints are adapters. The fixture
starts at byte 511 of a 511-byte file with a one-byte FCB record size, writes
three records across sectors, and checks the actual FCB next-record/extent
cursor and file size after each call. It checks preservation of the original
bytes on the partially overwritten first sector, untouched trailing bytes on
the next sector, FAT allocation, dirty-sector flush, and sector read-back.
One-byte records exercise the size used by ASM's HEX output writes. This is
host-extracted guest source with synthetic I/O, not guest-kernel or real disk
I/O evidence, and does not establish linking or runtime stack fit. The
synthetic harness also checks 128-byte AH=15h writes at `FF7Fh`, `FF80h` and
`FF81h`. The first two transfer full records, advance NR to 1 and grow file
size to 128 bytes, with statuses 0 and 2 respectively. At `FF81h`, only 127
bytes fit: status 2 leaves cursor, size, FAT and dirty-sector state unchanged.
Successful cases compare all 128 bytes and preserve the byte after the record
and the offset-zero sentinel. This follows pinned `SETUP`/`PARTSEG`
(`MSDOS.ASM:1471-1590`); media and segmented-memory operations remain adapters.

`tools/test-asm-main-host.sh` sends ASM's actual HEX and PRN byte writes
through the production `fcb_write_seq_far`/`fcb_store` routines and
flushes them into synthetic sectors. Its create shim starts each output FCB
with cluster zero, and production `allocate` then runs against the same FAT12
image used by the fragmented source fixture. The first free clusters are 3 and
4: PRN receives cluster 3 and HEX cluster 4; both entries read back as
FFFh. The source chain remains 2 -> 5 -> 7 -> FFFh, while neighboring packed
entry 6 remains free, checking preservation of shared FAT nibbles. The
original small case compares every persisted HEX and PRN byte with separate
output-boundary captures, verifies FCB sizes of 31 and 155 bytes,
requires five successful sector writes and checks that no dirty sector
remains. The expanded case assembles a 935-byte source through the same
production path and requires 1,619 HEX bytes and 3,944 PRN bytes. The HEX
length is independently accounted as 25 records carrying 640 data bytes
(`25 * 13` framing bytes, `640 * 2` data digits, and the 14-byte EOF record).
The source has 40 DB lines of 16 bytes each. The production PRN writer emits
seven-byte listing chunks; its 3,944-byte count is asserted separately from
persisted-byte comparisons. Output chains are
HEX `4 -> 9 -> 12 -> 16 -> FFFh` and PRN
`3 -> 6 -> 8 -> 10 -> 11 -> 13 -> 14 -> 15 -> FFFh`; both are distinct from
the source chain `2 -> 5 -> 7 -> FFFh`. Both FAT mirrors are checked at every
output cluster. The harness clears FAT, DTA, sector and FCB caches before
reopening and comparing all 1,619 HEX bytes and 3,944 PRN bytes through production FCB
readback. Independent fixture-derived expectations are built from the 640-byte
payload: HEX records, addresses, checksums, CRLF and EOF, plus PRN addresses,
seven-byte listing rows, source text, summary and Ctrl-Z. The HEX assertion
checks the oracle rather than the earlier output capture; PRN checks both.
The late disk-full run uses production `fcb_create` with 3, 4, 6 and 8-15
available. Immediately before the first cleanup delete, it identifies the
actual `TEST.HEX` and `TEST.PRN` directory names and checks their first clusters
and sizes: HEX is 1,536 bytes at cluster 4, with chain
`4 -> 9 -> 12 -> FFFh`; PRN is 3,786 bytes at cluster 3, with chain
`3 -> 6 -> 8 -> 10 -> 11 -> 13 -> 14 -> 15 -> FFFh`. The failed HEX write
is the attempt to grow beyond its third cluster. The case records one failed
write and no later write, closes source and both outputs before deleting both
outputs, then reloads FAT and verifies both mirrors, deleted output names, and
all 935 source bytes through production FCB readback.
A separate early PRN-full case leaves only clusters 3 and 4 free. Its 245-byte
source emits 195 HEX bytes on cluster 4 and fills PRN to 512 bytes on cluster
3 before one failed PRN write. It checks no later writes, both output closes
before both deletes, reclaimed output clusters in both FAT mirrors after
cache reload, and production readback of the preserved source. These tests use
in-memory sectors and do not establish physical-media behavior.
Separate negative controls changed only the expected first HEX checksum byte
and first PRN byte, and failed at the corresponding readback comparisons after
successful compilation. Directory-sector persistence, physical disk I/O and
DOS device endpoints remain in-memory adapters; this does not run ASM.COM,
validate a linked build or measure runtime stack fit.

### Open keeps the caller's record position

`open_ent` follows the `MSVER` `DOOPEN` path. It keeps the low byte of the
current block, the next record (NR) and RR. It clears the high block byte
and sets the record size to 128. A program that reopens an FCB and wants to
start at the beginning must reset these fields itself.

`tools/test-asm-main-host.sh` extracts the guest AH=0Fh and AH=10h dispatch
branches, `fcb_open15` and `fcb_seq_work`, then drives them with FCBs staged
through caller-segment adapters. A normal FCB with drive byte zero opens on
A: and returns drive byte 1. After the current drive changes to B:, dirty
CLOSE updates only A:'s same-name entry. A cache-cleared reopen reads distinct
A: and B: metadata. The extended-FCB case checks the seven-byte header, caller
drive, result fields and four trailing guards while using the same AH paths.
Pinned `MOVNAME` and `DOOPEN` (`MSDOS.ASM:804-833,867-906`) establish the
selected drive and initialize the normal FCB; `CLOSE` (`1013-1041`) calls
`GETFILE` from its caller's FCB and persists its metadata. No production
kernel discrepancy was confirmed, so this extends host coverage only. The
register dispatch branches and staging routines are extracted guest code;
synthetic directory, sector and segmented-memory adapters remain. It does not
execute the full interrupt handler or physical media, or establish linking
and runtime stack fit.


The same ASM-main harness now calls the extracted production AH=0Fh OPEN and
AH=14h sequential-read dispatch branches. It creates distinct `SAME.DAT`
entries on synthetic A: and B: volumes, with payload bytes `10h..92h` (131
bytes) on A: and `80h..00h` (129 bytes) on B:. The normal FCB starts with
drive byte zero and is opened while A: is current; production OPEN returns
drive byte 1 and the A: size and first cluster. The harness then switches the
current drive to B:, sets DMA to `0000:6000`, and issues AH=14h. The first
128-byte record returns status 0, copies A:'s `10h..8Fh`, and advances NR to
1. The second call returns status 3, copies the final `90h,91h,92h` bytes,
zero-pads through byte 127, and advances NR to 2. The next call returns EOF
status 1 without changing the DTA or cursor. It checks guards at `5FFFh` and
`6080h`, unchanged directory and FAT snapshots for both volumes, and zero
sector writes. Instrumented sector reads show both reads used drive A: and
sector 20 despite B: becoming current. The extracted branches and production
FCB routines are exercised; volume geometry, directory lookup, FAT loading,
sector storage, caller memory and DMA are host adapters. This does not run a
live guest or physical disk driver and does not establish linking or runtime
stack fit. The pinned comparison follows `DOOPEN` (`MSDOS.ASM:867-906`),
`SEQRD`/`FINSEQ` (`1396-1451`), `LOAD` (`1865-1930`), and `GETREC`
(`2335-2356`): OPEN resolves and retains the selected drive in the FCB, while
SEQRD uses the FCB cursor and LOAD obtains the requested record before
FINSEQ updates the cursor and returns status.
### Short sequential read after close and reopen

The ASM-main host fixture writes one three-byte record (`D1 E2 F3`) to an
empty `RENAMED.DAT` through extracted AH=15h and production
`fcb_write_seq_far`, then closes through AH=10h. It checks the persisted size
of 3, first cluster, both FAT mirrors, packed neighboring entries, neighboring
directory entries and unchanged same-name B: data. The earlier replacement
released cluster 2 in both FATs; this write allocates it again. No media is
reseeded between write, CLOSE, cache clear, reopen and read. After cache-cleared
AH=0Fh OPEN resets RECSIZ to 128, the harness poisons all 128 DTA bytes, places
guards at PSP `63FFh` and `6480h`, and calls extracted AH=14h. It requires
`D1 E2 F3`, 125 zero padding bytes, status 3, one-record cursor advance and
both guards intact. A separate full-DTA poison precedes the next call; status
1 must leave every DTA byte, both guards and the cursor unchanged. Pinned
`DOOPEN` (`MSDOS.ASM:867-906`) supplies the default record size;
`SEQWRT`/`STORE` (`1396-1410,2067-2095`) define write and size behavior;
`CLOSE` (`1013-1053`) persists metadata; and `SEQRD`/`LOAD`/`FINSEQ`
(`1396-1410,1865-1930`) define padded final-record status and cursor updates.
The harness uses host-extracted production code with synthetic sectors, caller
memory and DMA adapters. It does not run ASM.COM, a live guest or physical
disk I/O, and does not establish fresh linking or runtime stack fit.

### INT 21h AH=24h SETRNDREC

The guest derives the random record as `extent * 128 + NR`, writes RR0-RR2,
and writes RR3 only when the record size is below 64. The pinned
`MSDOS.ASM:2335-2356,2688-2695` derives the same 24-bit record in `GETREC`
and applies the same RR3 threshold in `SETRNDREC`.
`tools/test-fcb-set-random-record-host.sh` extracts the production conversion
helper and checks record sizes 63, 64, 127 and 128, the highest extent/NR
cursor, normal and extended FCB offsets, an RR3 sentinel and byte-for-byte
preservation of the other fields. No conversion discrepancy was found.
`tools/test-asm-main-host.sh` also extracts the production AH=24h branch and
`fcb_set_random_record`, then uses the returned caller FCB for AH=21h and AH=14h
on the same persisted 516-byte synthetic `RENAMED.DAT`. It checks RR 256/257
return `A1 B2`/`C3 D4` without cursor advance, AH=14h advances to RR 258 and
then returns EOF, and checks RR, caller-FCB, DTA and guard bytes plus unchanged
write count. The pinned `MSDOS.ASM:2335-2356,2688-2695` uses `GETREC` to derive
the same 24-bit record and preserves RR3 for record sizes at least 64.
`RNDRD` at 1410-1413 calls `GETRRPOS1` and `LOAD`, then enters `FINRND`
without the block-read increment; `FINRND` writes RR and derives NR/EXTENT.
The fixture's AH=21h results therefore retain RR 256/257, while AH=14h
sequential reads advance through the caller FCB. The integration extracts guest
service branches; directory/FAT/sector storage, segmented caller memory and
DMA are host adapters. It does not execute a live INT 21h handler, guest COM,
physical media, or establish fresh linking or runtime stack fit.

### INT 21h AH=23h FILESIZE

Pinned `MSDOS.ASM:804-842` (`MOVNAME`) reads the extended-FCB attribute byte
and defaulting it to zero for a normal FCB. `FINDNAME` at lines 580-628
filters only hidden/system attributes against that requested mask. The
`FILESIZE` service at lines 2573-2604 gets the file through `GETFILE`, uses a
record size of 128 when the field is zero, divides the 32-bit byte length by
the 16-bit record size, rounds a nonzero remainder upward, and writes three
RR bytes unless the effective record size is below 64, when it writes RR3 as
well. Named devices return a zero RR without a disk lookup. A failed lookup
returns AL=FFh and does not publish RR.

The guest's `fcb_file_size` helper forwards extended-FCB attributes into
production `fcb_open_matching`; normal FCBs search with attribute zero.
`tools/test-fcb-file-size-host.sh` extracts `device_id`, `fcb_file_size`,
`fcb_stage_in`, `fcb_drive`, and `fcb_open_matching`, and extracts the AH=23h
branch line from `dispatch21`. For the NUL/device, wildcard and near-name cases
it also uses production `find_file_matching` against a synthetic directory
sector. Normal and extended `NUL.TXT` return zero RR without opening the
same-name disk entry or reading the directory. `NU?.TXT` and `NUL1.TXT` use
the directory path and verify the rounded RR result, caller record-size and
fourth-byte sentinel, status, and one directory read. The remaining width,
size, hidden/system, invalid-drive and failure controls use a focused adapter
for open metadata, FAT load, and segmented caller memory. This is extracted
host coverage, not full INT 21h execution, physical disk I/O, fresh linking,
or runtime stack-fit evidence.


### INT 24h return values

| `AL` | Action |
| --- | --- |
| 0 | Ignore |
| 1 | Retry |
| 2 | Abort |

The kernel passes region and read/write bits in `AH`, the drive in `AL`, the
failed sector in `DX` and the DOS error code in `DI`. The codes are the even
numbers in the original BIOS's `ERRTAB`: 0 write protect, 2 not ready, 4 data,
6 seek, 8 sector not found, 10 write fault and 12 any other error. When a
multi-sector transfer fails, the kernel finds the failed sector, and Retry
resumes there. Any reply other than Retry or Abort abandons the rest of that
transfer without an error, as `DREAD` and `DWRITE` do.

A cluster link past the end of the disk raises INT 24h with `AH` bit 7 set.
The shell prints `File allocation table bad, drive B` and aborts, as the
reference does. INT 25h/26h do not raise INT 24h. They return the DOS code in
`AL` and the BIOS status in `AH`. [disk-errors](tools/test-disk-errors.sh)
injects INT 13h faults to check the codes, the failed sector, Retry, Ignore
and the bad-FAT report.

The default handler returns 2. The shell installs `crit24_handler`, which
prompts through INT 10h and INT 16h so that it does not re-enter INT 21h. A
program can install its own handler.

On a write-protected floppy, [the shell test](tools/test-shell-critical.sh)
retries the failed directory write, aborts on the second prompt and runs
`DIR`. [The child probe](tools/tests/critmedia.asm) retries twice, ignores
with carry clear and aborts on another write. Interactive Ignore and nested
recovery still need separate tests.

An INT 24h handler may call INT 21h functions 1 to 12. They run on their own
stack, like the reference's `IOSTACK`, so they do not overwrite the disk call
that raised the error. [disk-errors](tools/test-disk-errors.sh) makes such calls
from its handler.

A DOS call uses at most 18 bytes of the caller's stack.
[compare-stack](tools/ref125/compare-stack.sh) checks that seven calls use no
more than they do in the reference.

## Remaining differences

### Disk errors and media

If every FAT read fails and the INT 24h handler answers Ignore, the operation
continues with the last FAT read from that drive, plus any sectors that did
read, as in the reference. The reference keeps a FAT buffer for each drive. The
port keeps one in its data segment and saves each drive's last FAT above the
kernel stack, which takes 4,608 bytes of program memory per drive.
[compare-writes](tools/ref125/compare-writes.sh) fails both FATs of B: during
open, read, create, write, close and delete, then compares the results of the
calls that follow.

Some drives have no usable change line. The kernel detects this when the signal
stays active after a successful read. On such a drive, each operation that
starts a directory search reads the boot sector again and rebuilds the disk
parameters, unless the drive has unwritten data. It also rereads the FAT and
any sector with no unwritten data.

If such a drive's disk is swapped while a file has unwritten data, `CLOSE`
differs. The reference finds the file in the directory sector it still holds,
writes that sector and the old FAT over the new disk's, and returns 00h. The
port reads the new directory, returns FFh and leaves the new disk's directory
and FATs alone. Both write the pending data sector to the new disk. The port
keeps its behavior because the reference's destroys the new disk's files.
[compare-dirty-swap](tools/ref125/compare-dirty-swap.sh) checks both results,
and that the two match if the program resets the disk after the swap.

The kernel reads the floppy controller's change line through a private INT
2Bh, because SeaBIOS reports a change on every INT 13h AH=16h call. After a
swap it rebuilds the drive's parameters, rereads the FAT and directory, and
drops unwritten data that belonged to the old disk. [drive](tools/test-drive.sh)
swaps two disks of the same format while a sector and FAT are waiting to be
written, then checks that the new disk's files and FATs are intact. It also
swaps disks with nothing unwritten, with a working change line and with one
that always reports a change, and checks that the new disk's file is read. The
last case swaps disks that share a media byte but have different BIOS parameter
blocks, on a drive with no usable change line.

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

### NUL sequential FCB reads and writes

`tools/test-fcb-nul-sequential-host.sh` extracts production device lookup,
`fcb_open`/`open_device`, `read_device`, `write_device`, sequential read/write
bridges and piece engines, and CLOSE. It opens `NUL.TXT`, performs three AH=14h
EOF reads, then two successful AH=15h writes on the same FCB and another AH=14h
EOF read. Assertions cover each returned status, the NR/extent cursor after
each write and the final EOF, DEVID `FDh`, poisoned/guarded DTA bytes, and zero
directory/FAT/data-sector or console output. CLOSE succeeds without I/O.
`NUL1.TXT` remains a disk-lookup control. The fixture uses synthetic caller
memory, segmented-memory transfer and physical-I/O/output endpoints; device
routing and the production sequential bridge/piece routines run in the host
harness. It does not run the complete INT 21h handler or establish guest
execution, fresh linking or runtime stack fit.

The same fixture now extracts production `aux_in` and replaces only its INT 14h
endpoint with a bounded response queue. It opens `AUX.TXT` through production
`fcb_open`/`open_device`, then reads two four-byte records through
`fcb_read_seq_far`, `fcb_load` and `read_device`, without reseeding
between records. The first response has timeout status `8041h`; its `41h`
payload is discarded. The retry request is again AH=02h on port zero and
returns NUL, `E1h`, `F2h`, and `80h` as a full successful record. The next read
uses the same queue for `B7h D1h C3h 44h`. Both reads return status zero; DTA
bytes, guards, DEVID, cursor and exact request/response counts are checked, as
are zero disk, FAT, directory and console operations. Pinned `MSDOS.ASM:433-437`
shows AUXIN calling STATCHK then BIOSAUXIN, and `1817-1828` shows READDEV
storing each AUXIN byte through Ctrl-Z or the record count. DOS source does not
specify INT 14h bit-7 timeout interpretation; that retry policy is specific to
the port's BIOS adapter. A second queue tests Ctrl-Z at byte 0, byte 1, and the
last byte of a four-byte record. The first two reads return status 3 with the
marker retained and the remaining DTA bytes zeroed; the final-slot marker
returns status 0. In every case, READDEV clears AUX DEVID bit 40h at the marker.
A following sequential read returns EOF without another BIOS receive, does not
change the DTA, and leaves NR/extent unchanged. CLOSE then OPEN restores
DEVID `FEh`; a new scripted read proves that the reopened FCB can consume input.
OPEN itself consumes no input. The pre-latch source fails assertion 228 against
the complete parent kernel from `2f04226202dccd6130b7d8f4793e01773e3aa9ee`.
Pinned `MSDOS.ASM:1817-1828` has READDEV's `LOOPNZ` exit on Ctrl-Z and
ENDRDDEV clear bit 40h; `SETFCB` at `1955-1980` classifies partial records and
zero-fills their DTA tail. `DEVNAME`/`OPENDEV` at `516-543` and `909-929` set
AUX DEVID, while `SEQRD`/`FINSEQ` at `1396-1451` own cursor advancement. The
port now preserves the marker, pads short records, and latches EOF on the FCB.
These checks use extracted host code, not physical UART or guest INT 21h
execution. #80 guest verification still needs to connect runtime stack fit;
C01 remains open.

The independent AH=27h case starts with RR=127, RECSIZ=4 and CX=2. A marker in
the last byte of record 128 completes that record, then the latched EOF ends the
request: AL/CX is 1/1, RR/NR/extent is 128/0/1, and only four BIOS receives
occur. All four DTA bytes are checked, along with the untouched tail and guards.
The fixture then closes/reopens the FCB, scripts `A,Ctrl-Z`, and requests one
record: AL/CX is 3/1, RR/NR/extent is 128/0/1, and the DTA contains `A,1Ah,0,0`.
A repeated block read returns AL/CX 1/0 without another receive or DTA change.
The caller FCB retains `BEh` through EOF and changes back to `FEh` only on
reopen. These results follow BLKRD/FINBLK (`MSDOS.ASM:1420-1451`), READDEV
(`1817-1828`) and SETFCB (`1955-1980`). The fixture uses scripted BIOS and
segmented-memory adapters, not guest execution or runtime stack-fit evidence.
#80 guest verification still needs to connect runtime stack fit; C01 remains
open.

The fixture also extracts `rnd_work`, the production AH=21h/AH=22h single-
record bridge, plus `fcb_read_random_far`, `fcb_write_random_far`, RR staging
and DTA staging. It invokes the same opened NUL FCB at RR 127 and 128, performs
two repeated random reads per RR followed by one write, and checks EOF/success
status, unchanged RR, NR/extent derived from the original RR, the `FDh` DEVID,
caller-FCB sentinels and guarded DTA bytes. NUL reads leave the poisoned DTA
unchanged and writes do not consume its bytes. Disk reads/writes, FAT loads,
directory reads and console output remain zero. Pinned `MSDOS.ASM:1410-1418`
shows RNDRD/RNDWRT calling `GETRRPOS1`, which sets `CX=1`; both reach
`FINRND` without the block-transfer increment. `FINRND` writes RR and derives
NR/extent (`1434-1463`). `LOAD` routes device reads (`1865-1878`), and `WRTDEV`
returns immediately for NUL (`2008-2022`). This adds host-extracted workhorse
evidence only, not complete handler or guest execution, fresh linking or
runtime stack-fit evidence.

The same fixture exercises AH=21h through production `fcb_open` and `rnd_work`
with an AUX FCB, `RECSIZ=4`, a scripted BIOS queue and guarded segmented DTA.
At RR=127, `A,Ctrl-Z` returns status 3 with `A,1Ah,0,0`, preserves RR=127,
sets NR/extent to 127/0, and changes DEVID from `FEh` to `BEh`. Repeating the
random read returns EOF without another BIOS request and leaves the poisoned
DTA unchanged. CLOSE/OPEN resets DEVID to `FEh`; the next AH=21h at RR=128
consumes the queued bytes, returns a complete four-byte record, preserves
RR=128 and derives NR/extent 0/1. Both DTA guards remain unchanged. This
exposed that the device branch delegated to the sequential piece reader without
positioning its cursor from RR or applying FINRND's final RR/NR/extent update.
The fix brackets that device read with `fcb_store_rr`. Pinned `RNDRD` and
`FINRND` at `MSDOS.ASM:1410-1463` establish the single-record call and cursor
rules; `READDEV`, `ENDRDDEV` and `SETFCB` at `1817-1828` and `1955-1980`
establish Ctrl-Z, EOF latch, partial status and zero padding. The complete
parent source from `dff3c972a6b98786a3d86f1cbd4faee94e88dc8e` fails the new
random cursor check; the current source passes. This is extracted host evidence
with scripted BIOS and segmented-memory adapters, not guest execution, physical
UART behavior or runtime stack-fit evidence. #80 guest verification still
needs to connect runtime stack fit; C01 remains open.

The same NUL fixture now extracts the production AH=27h and AH=28h block
workhorses and their FCB/DTA staging. Starting from the same opened NUL FCB at
`RR=127`, AH=27h with `CX=2` returns EOF (`AL=1`) and completed count zero;
RR remains 127 and NR/extent remain 127/0. AH=28h with `CX=2` succeeds with
two completed records, advancing RR to 129 and deriving NR/extent 1/1. A
following AH=27h returns EOF and zero completed records at RR 129. The test
checks `DEVID=FDh`, all 256 guarded DMA bytes unchanged, and zero disk, FAT,
directory or console operations. The pinned `BLKRD`/`BLKWRT`/`FINBLK` path
(`MSDOS.ASM:1420-1451`) saves completed CX and adds it to RR only when nonzero;
`LOAD` routes device reads to `READDEV` (`1865-1879`) and `WRTDEV` returns for
NUL (`2011-2045`). A scratch-only off-by-one completed-count control reports
three for the accepted two-record write and fails the runtime count assertion.
The same workhorses now check `RECSIZ=128`, `CX=2`, `RR=127` at DMA offsets
`FEFFh`, `FF00h`, `FF80h` and `FF81h`. AH=27h returns `AL/CX=1/0` at the
first three offsets because the NUL device reports EOF; that EOF status
outranks the segment-trim status at `FF80h`. At `FF81h`, no whole record fits,
so AH=27h returns `2/0` without calling the device. AH=28h returns `0/2` at
`FEFFh`, `2/2` at the exact-end `FF00h`, `2/1` at `FF80h`, and `2/0` at
`FF81h`. The caller FCB retains `DEVID=FDh`; RR, NR and extent become
`129/1/1`, `129/1/1`, `128/0/1` and `0/0/0`, respectively. Offset-zero
and end-of-segment guards plus the DMA bytes are unchanged, with zero disk,
FAT, directory or console operations. These outcomes follow `SETUP`'s
`ADD`/carry and `PARTSEG` whole-record division (`MSDOS.ASM:1471-1570`), then
`FINBLK`'s completed-count and cursor updates (`1428-1451`); they are host
observations, not complete INT 21h execution, guest execution, physical-media
behavior, linking or runtime stack-fit evidence. The fixture also compares
AH=27h explicit `CX=0` with `CX=2` at ordinary DMA `6200h` and segment-end
DMA `FF81h`, with RR 129 and deliberately stale NR/extent. `CX=0` returns
`AL/CX=0/0` at both offsets, leaves RR at 129 and derives NR/extent 1/1.
`CX=2` returns `1/0` at `6200h` because NUL reports EOF, and `2/0` at `FF81h`
because no whole record fits. The first retains RR 129 and derives NR/extent
1/1; the second resets RR, NR and extent to zero.
All 130 guarded DMA bytes and FCB metadata sentinels remain unchanged, DEVID
stays `FDh`, and disk, FAT, directory and console counters stay zero. The
branch order matters: `SETUP` does record-size setup and segment fitting before
`LOAD` checks DEVID (`MSDOS.ASM:1471-1590,1865-1879`), so explicit zero skips
PARTSEG trimming but still reaches READDEV; a positive request at `FF81h`
returns the trim status before READDEV. `READDEV` for NUL reaches `ENDRDDEV`
without writing DMA or clearing DEVID (`MSDOS.ASM:1865-1930`), and `FINBLK`
rederives NR/extent from the unchanged RR (`1428-1463`). The extracted-host
fixture checks the actual AH=27h workhorse and these return values. It does not
run the complete interrupt handler, guest kernel, physical media or establish
linking or runtime stack fit. The same fixture now compares explicit
`CX=0` at ordinary DMA `6200h` and DMA `FF81h` against the existing
`CX=2`/`FF81h` request trimmed to zero. The explicit-zero NUL calls return
`AL/CX=0/0`; the trimmed nonzero call returns `2/0`. For both explicit-zero
calls the NUL FCB retains `DEVID=FDh`, RR 127, NR 0, extent 0, RECSIZ 128,
size `56781234h`, date/time `12345678h`, and first cluster zero; all DMA bytes
remain `CCh`. Disk/FAT/directory/console counters remain zero. This follows
pinned `SETUP`/`PARTSEG` (`1471-1585`): `CX=0` bypasses PARTSEG, while a
nonzero request at `FF81h` has fewer than one whole record and sets the trim
status. `STORE` (`2067-2095`) routes the NUL DEVID through `WRTDEV` before its
`JCXZ WRTEOFJ`; `WRTDEV` (`2011-2045`) returns `RECCNT` without device output
for NUL, and `FINBLK` (`1428-1451`) reports the resulting status/count and
cursor. The guest's `fcb_store` also takes its device branch before the
zero-count `store_eof` path. A continuation case now starts the same opened NUL
FCB at `RR=127`, `RECSIZ=128`, `CX=2`, and DMA `FF80h`. AH=28h returns
`AL/CX=2/1`, with `RR=128`, `NR=0`, `EXTENT=1`; all DMA bytes and guards
remain unchanged. The harness stages that returned FCB without rewriting RR,
retries one record at safe DMA `6300h`, and gets `AL/CX=0/1`, `RR=129`,
`NR=1`, `EXTENT=1`. AH=27h on that returned FCB then reports EOF with
`AL/CX=1/0` and leaves RR and guarded DMA unchanged. It checks `DEVID=FDh`,
RECSIZ, size/date/time/first-cluster metadata and zero disk, FAT, directory,
or console I/O. A scratch caller control resets RR to 127 before retry and
observes RR 128 rather than the expected 129. Pinned `PARTSEG` derives the
accepted count from the segment room (`MSDOS.ASM:1542-1557`); `FINBLK` adds
only completed CX to RR (`1428-1451`), and `WRTDEV` returns the accepted count
without NUL output (`2011-2045`). These are extracted-host observations, not
complete INT 21h or guest execution. #80 guest verification still needs to
connect runtime stack fit, and C01 remains open.

Pinned `MSDOS.ASM:867-929` routes the recognized device name through OPENDEV,
which initializes FCB offsets 13-24 and stores the device ID. `LOAD` branches
to READDEV for a device at `MSDOS.ASM:1865-1879`; for NUL, the two `INC BL`
steps reach `ENDRDDEV` without writing the DTA or clearing DEVID. In the write
path, `STORE` selects WRTDEV at `MSDOS.ASM:2067-2095`; WRTDEV reaches
`ENDWRDEV` and restores `CX` from `RECCNT` at `MSDOS.ASM:2011-2045`, then
enters `ADDREC` (`MSDOS.ASM:1990-2004`), advancing the caller's record cursor even though NUL
discarded the data. The focused fixture confirms two writes advance NR twice,
then a further NUL read returns EOF without advancing it or changing the DTA.
A scratch-only negative control that bypasses the write cursor update fails the
NR assertion, so the fixture detects that regression. The clear at
`MSDOS.ASM:1840` is reached from the console-input path, not generic device
EOF. NUL remains `FDh` because its immediate EOF does not clear DEVID. CON
clears bit 40h on leading Ctrl-Z, and AUX clears it when READDEV sees Ctrl-Z;
this makes repeated reads return EOF without another input operation.

The expanded host fixture now executes the production `read_con_record`,
`read_device`, sequential FCB read and OPEN paths with only `buffered_input`,
segmented memory and media endpoints adapted. It injects a one-character
leading Ctrl-Z line, then a sentinel line. The first read returns status 3,
places `1Ah` plus zero padding in the DTA, advances NR once, and changes CON's
DEVID from `FFh` to `BFh`. A repeated read on that FCB returns status 1 without
changing the guarded DTA or requesting more input. Reopening runs OPENDEV,
restores `FFh`, and consumes the sentinel line on the next read. The parent
source from `3de1d6a` fails the DEVID-latch assertion: it leaves `FFh` after
consuming Ctrl-Z. The port records a leading Ctrl-Z at the read boundary, clears only CON's EOF
bit, and marks that line consumed so reopening fetches the following line.
The extended sequence checks records `A,1Ah,B,LF` and `NEXT,LF`; embedded Ctrl-Z
is ordinary data, while a leading Ctrl-Z yields one partial record and latches
EOF. It checks exact zero padding, the FCB NR cursor and DEVID, guarded DTA
bytes, no input request on repeated EOF, CLOSE, and reopen to `AFTER,LF`.
The kernel's buffered input endpoint reports text length without the CR and
leaves CR at `CONBUF+2+length` (`buffered_input` in `src/main.and`). The
reference `READCON` enters `TRANBUF` at `MSDOS.ASM:1831-1852`; `TRANBUF` copies
CR to the destination, writes LF into the following buffer byte, then resets SI and fetches another buffered line when CX remains nonzero
(`1791-1807`). CR is retained. The host fixture executes production
`read_con_record`, `read_device`, sequential FCB read and OPEN, while its
`buffered_input` endpoint supplies text, length and CR as above. With four-byte records it checks an empty line followed by text, split CR/LF, a line longer than the record, and a fresh buffered line after exact-boundary LF. AH=27h controls verify two complete buffered lines fill a two-record request; a partial record ends that block without padding or consuming the next buffered line. Checks assert exact DTA bytes and surplus, guards, status/count, DEVID, NR and input-call count, along with leading Ctrl-Z EOF, repeated EOF and no disk, FAT or directory I/O. The complete parent source at `a4c64852e58ad46f618700382f642b8377c99b7c` fails the updated sequential assertion 128; production source passes. This is host-extracted evidence with synthetic keyboard and media endpoints, not full INT 21h or guest execution. The harness models the line editor's `BUFOUT`/`OUT` echo as text (control-Z appears as `^Z`) followed by CR, separately from the CON read path's LF output. Exact output assertions require CR-only when a record ends after CR, then exactly one LF when a later record consumes LF; they also check `^Z followed by CR and LF` for leading Ctrl-Z and unchanged output on repeated EOF. The complete parent at `c5cda5e8dc256b9bc6fef29343335c5990d5f7f4` fails assertion 203 because its CON FCB path omits READCON's LF output. The updated guest output matches `TRANBUF`'s `CALL OUT` after LF and READCON's leading-Ctrl-Z `CALL OUT` (`MSDOS.ASM:1791-1857`); BUFIN echoes the entered text and CR (`2705-2790`), while OUT sends one character to BIOS (`3017-3040`). In contrast, NUL opens as `FDh`; the
`LOAD`/`READDEV` increments reach `ENDRDDEV` without clearing its EOF bit,
touching DTA or consuming console input. The same fixture preserves repeated
NUL reads, writes, random and block controls, CLOSE, zero disk/FAT/directory/
console output, and the `NUL1.TXT` disk lookup. This is host-extracted evidence
with synthetic console, segment and media boundaries, not full INT 21h or guest
execution. #80 guest
verification still needs to connect runtime stack fit, and C01 remains open.

The AH=27h CON case also requests two four-byte records across RR 127. Input
`AB` is returned as `41 42 0D 0A`; the next buffered line begins `1A` and has
trailing `XY`, which READCON must ignore after testing the first byte. The
block returns `AL/CX=3/2`, with the second record `1A 00 00 00`, RR=129,
NR=1, extent=1, and DEVID `BFh`. Both DTA guards and the untouched tail are
checked. A repeated block read returns `AL/CX=1/0` with no further keyboard
input or DTA writes. CLOSE/OPEN restores `FFh`, and the pending `P` line is
then returned as `50 0D 0A`. The parent source at
`c3da4d78e602e85622d7c55b3a8ecc97121a58a1` fails the new block assertion
because it only recognizes a Ctrl-Z line when its length is exactly one;
pinned `READCON` tests the first buffered byte (`MSDOS.ASM:1831-1857`).
`BLKRD` calls `LOAD` then `FINBLK` (`1420-1432`); `LOAD` reaches `READDEV`,
`ENDRDDEV` and `SETFCB` (`1808-1815`, `1817-1857`, `1955-1980`), and
`FINBLK` credits completed records while deriving NR/extent from RR
(`1428-1443`). This is host-extracted production code with scripted keyboard
and segmented-memory endpoints, not guest execution or runtime stack-fit evidence. #80 still needs
the runtime stack-fit link; C01 remains open.

The focused fixture also separates AH=27h request counts 1 and 2 at RR=127.
With RECSIZ=4, a fresh opened CON FCB reads the buffered line `A` as
`41 0D 0A`, then takes Ctrl-Z from the first byte of the next line, whose
trailing `XY` is ignored. The marker is byte four of the record, so the
returned DTA is `41 0D 0A 1A` with no padding; DEVID becomes `BFh` and RR
advances to 128 (NR=0, extent=1). With requested CX=1 the result is AL/CX=0/1;
with CX=2 it is 1/1. The status difference follows `SETFCB`: when the full
record count equals requested RECCNT, DSKERR stays clear; for the two-record
request, one full record is transferred, DSKERR becomes 1, and a zero remainder
branches to FULLREC (`MSDOS.ASM:1955-1982`). In both cases the next read is
AL/CX=1/0 without keyboard input or DTA writes. CLOSE/OPEN clears the latch;
the queued `P` line is then read as a three-byte complete record with
RECSIZ=3. Guards cover the byte before the DTA, the byte after the requested
record, and the unchanged suffix. This uses extracted production OPEN,
`fcb_read_random_block27`, `read_device` and `read_con_record`, with synthetic
keyboard and segmented-memory adapters. It does not establish guest execution
or runtime stack fit; #80 guest verification and C01 remain open.

A second focused case uses one buffered edited line `ABCD,1Ah,X` followed by
CR/LF at `RECSIZ=4`, starting at RR=127. Its two records are exactly
`41 42 43 44` and `1A 58 0D 0A`; Ctrl-Z at the first byte of record two is data
because it is not the first byte of a new input line. A single AH=27h
`CX=2` call returns `AL/CX=0/2`, RR/NR/extent `129/1/1`, DEVID `FFh`, and one
input fetch. Two successive `CX=1` calls without resetting line state return
`0/1` each, advance through RR 128 then 129, and keep input fetches at one.
Both forms then read the next fresh `Q` line as `51 0D 0A` with RECSIZ=3,
RR=130 and exactly one additional input fetch. The fixture checks the DTA
sentinels and untouched suffix. Pinned `READCON` tests the first byte only
when fetching a line and `TRANBUF` carries the buffered bytes through CR/LF
(`MSDOS.ASM:1791-1857`); `BLKRD` and `FINBLK` account complete records and
cursor fields (`1420-1451`). This uses extracted production FCB/device code
with scripted input and segmented-memory adapters, not guest execution. #80
still needs the runtime stack-fit link; C01 remains open.

The DMA-limit case uses production OPEN and the extracted AH=27h workhorse on
one CON FCB with `RECSIZ=4`, two buffered lines `AB` and `CD`, and guarded
segment memory. At `DMA=0000:FFFD`, two requested records trim to zero: the
workhorse returns `AL/CX=2/0`, performs zero input fetches, preserves `DEVID=FFh`,
resets `RR/NR/extent` to `0/0/0`, and leaves bytes at `FFFBh..FFFFh` plus offset
zero unchanged. With RR restored to 127, a retry at `FFFC` fits one whole record and
returns `AL/CX=2/1`, `RR/NR/extent=128/0/1`, and exact `AB CR LF` at
`FFFC..FFFF`, with the `FFFBh` and offset-zero sentinels intact. A safe-DMA
retry through the returned FCB with `CX=1` consumes the still-buffered `CD`
line, returns `AL/CX=0/1`, and reaches `RR/NR/extent=129/1/1`; both DTA guards and suffix bytes
remain unchanged. Input fetch counts are exactly 0, 1, then 2, with no input
reset between the successful reads. Pinned `SETUP`/`PARTSEG` computes whole
record room by `NEG DMAADD`, division by `RECSIZ`, and sets `DSKERR=2`
(`MSDOS.ASM:1471-1585`); `BLKRD`/`FINBLK` return completed CX and cursor
(`1420-1451`). `READCON`/`TRANBUF` fetch the buffered line and preserve its
CR/LF stream (`1791-1857`). This is host-extracted code with scripted input and
segmented-memory adapters, not guest execution or runtime stack-fit evidence.
#80 guest verification still needs the runtime stack-fit link; C01 remains
open.

A separate overlapping-DMA case first runs AH=27h with `RECSIZ=4`, `RR=127`,
`CX=2` and `DMA=FFFC`. It returns `AL/CX=2/1`, writes `ABCD` at
`FFFC..FFFF`, and advances the caller FCB to `RR=128`, `NR=0`, extent 1. The
next request uses `DMA=FFFD`; it returns `AL/CX=2/0`, leaves all four prior
`ABCD` bytes unchanged, resets the cursor to zero, preserves DEVID, and makes no
new CON input fetch. With RR restored to 128, a safe-DMA retry with `CX=1` writes
`EF CR LF` as the next complete four-byte record without fetching another
line. A following record read proves the next fresh line `QRST` is fetched
once and returned intact. The fixture checks DTA guards on both sides of the
segment boundary and at safe DMA offset zero, plus status, RR/NR/extent and
`FFh` DEVID throughout. Pinned `BLKRD`/`FINBLK` (`MSDOS.ASM:1420-1451`),
`PARTSEG`/`SETUP` (`1471-1585`) and `READCON`/`TRANBUF` (`1791-1857`) support
the no-fit trim, whole-record transfer, cursor and buffered-line expectations.
A targeted scratch negative that discards the pending CON suffix fails the
`EF CR LF` retry assertion. This is extracted production code with scripted
input and segmented-memory adapters, not guest execution or runtime stack-fit
evidence; #80 stack-fit verification and C01 remain open.

Pinned `MSDOS.ASM:2011-2045` routes the IBM `PRN ` device to `LISTOUT`, which sends each byte through `BIOSPRINT`; `LISTOUT` (`3163-3170`) calls `STATCHK` and prints the byte directly, so TAB remains `09h`. The IBM `IONAME` table at `3638-3643` identifies `PRN ` as the printer name and `LPT1` as its alias. `WRTDEV` checks Ctrl-Z before output for PRN/LST, unlike AUX, which transmits Ctrl-Z before stopping. `ENDWRDEV` returns the request's original record count to `ADDREC`.

The same extracted fixture now opens `PRN.TXT` through production `device_id` and `fcb_open`, and routes sequential and AH=28h writes through production `write_device`/`fcb_write_random_block28`. Sequential writes check the raw tab byte and exclude the first Ctrl-Z and following bytes. The AH=28h case puts Ctrl-Z at the start of the second record after one complete record; output stops at that record boundary while AL/CX and RR/NR still report the complete three-record request. A marker-free subsequent request writes its entire record, confirming stop state is request-local. Assertions compare exact printer bytes, record cursor/counts, output guards, and zero console/AUX/disk/FAT/directory effects. A targeted scratch misroute from printer to console fails at the first printer-byte assertion (314). This is host-extracted production code with BIOS and segmented-memory endpoints, not guest execution or physical printer evidence; #80 guest verification still needs to connect runtime stack fit, and C01 remains open.

`tools/test-con-buffered-host.sh` separately extracts production
`buffered_input` and `read_con_record` before compilation. Its only substituted
endpoints are `bios_in` and `bios_out`; it does not implement the line editor's
echo. The appended Ctrl-F cases follow pinned `GETCH` (`MSDOS.ASM:2732-2735`):
physical Ctrl-F is consumed before ESC, backspace, line-end or capacity logic.
Ctrl-F before and after ESC/P preserves insert mode and template position; X
plus ESC/U stores `XABC
` from template `ABC`, with exact echo, consumed keys,
cursor and guards. At maximum text length, Ctrl-F on either side of the last
accepted character is consumed without echo or BEL, and the final bytes and
guards remain exact. Separately, the ESC/T test supplies Ctrl-F to `FINDOLD`
(`MSDOS.ASM:2917-2940`), whose direct `IN` call bypasses GETCH filtering. It
matches the literal template delimiter, copies the two bytes preceding it,
leaves Ctrl-F at the template cursor, and checks exact storage, echo, keyboard
consumption and cursor. No production discrepancy was found; this is extracted
host evidence, not guest execution or stack-fit verification.

The buffered-CON fixture extracts the production AH=0Ch FLUSHKB branch and
its actual AH=0Ah redispatch branch from `dispatch21`, together with
`buffered_input` and its editor helpers. It supplies a distinct caller segment
and nonzero `DX=0080h` over segmented-memory adapters. A valid `ABC\r` template
is recalled through ESC/U and stored unchanged; typed `XY\r` replaces it with
exact length 2 and a CR, leaving the old suffix and adjacent sentinels
untouched. The fixture first drains stale queued bytes, then supplies a fresh
ESC/U/CR sequence, checking exact echo, consumed keys, caller bytes and guards.
The internal AH=0Ah selector is not returned: pinned `FLUSHKB` saves AX before
`BIOSFLUSH`, restores it, changes AH only for redispatch, and the INT 21h
`LEAVE` writes the service result to saved AL. Therefore caller AX is `0C24h`
for this port's AL=`24h` result, not `0A24h`; invalid selectors return `0C00h`
with AL cleared. The fixture checks both values and confirms an invalid selector
drains pending keys without entering an unrelated service. Capacity zero returns
without reading a queued key or changing the caller bytes, cursor or echo. A
scratch wrong-offset control changes caller `DX` by one and fails the expected
stored template/content assertion. This is extracted host evidence with
segmented-memory and BIOS adapters, not live INT 21h execution, guest execution
or runtime stack-fit proof; #80 guest verification still needs to connect
runtime stack fit, and C01 remains open.

The same fixture now checks template state across consecutive production
`read_con_record` calls. Typing `ABC` plus CR returns `ABC\r`; the following
one-byte call returns and echoes LF without consuming another keyboard byte.
The next line uses ESC/U without resetting `CONBUF`, appends `D`, and stores
`ABCD\r`; after its split LF continuation, a further ESC/U recalls `ABCD\r`.
Each call checks exact DTA bytes and guards, return status, editor template at
the first key, output bytes, and keyboard position. The source path is
`READCON` saving/restoring `CONTPOS` around `TRANBUF` and entering `BUFIN`
only when the pending CR/LF is consumed (`MSDOS.ASM:1791-1807,1831-1852`);
`BUFIN` derives the prior template from `CONBUF` and ESC/U copies it
(`2705-2790`). The host fixture passes against extracted production routines;
there is no confirmed production discrepancy. It does not establish guest
execution or runtime stack fit. #80 guest verification must connect runtime
stack fit, and C01 remains open.

With a four-byte request, `ABC` plus CR returns exactly `ABC
`, leaves
LF for the next one-byte request, then returns and emits exactly one LF. It
checks that the first call consumed four of five scripted input bytes, the
second consumes the buffered LF while keyboard position stays at four and the
fifth scripted keyboard byte remains a sentinel; output sentinels remain unchanged. A leading Ctrl-Z plus CR returns `1Ah` plus
zero padding and produces `^Z` followed by CR and LF, again with guarded output and exact input consumption.
Three earlier cases drive the production editor: backspace at the start
leaves the next character intact and emits no erase; `AB`, backspace, `C`, CR
stores `AC` plus CR and echoes `41 42 08 20 08 43 0D 0A`; and Ctrl-Z,
backspace, `X`, CR stores `X` plus CR and echoes
`5E 5A 08 20 08 08 20 08 58 0D 0A`. Each checks consumed input, line length,
stored text, record guards and output sentinels. Pinned
`MSDOS.ASM:2813-2874` has `BACKSP` call `BACKUP` when `DH` is nonzero;
`BACKUP` decrements `DH` and `DI` and falls through to `BACKMES`, which emits
`08 20 08`. For non-tab control bytes, `BACKSP` calls `BACKMES` a second time.
`BAKTAB` derives its repeat count from `STARTPOS`, `DH` and the preceding
buffer, then loops through `BACKMES`. Tab cases start at columns 0, 3 and 7,
follow a prior tab, and follow a caret-echoed control. The column-zero case
uses Ctrl-A, not leading Ctrl-Z: the control's caret echo occupies two cells,
the tab emits six spaces, and deletion is six exact `08 20 08` triplets (the
initial `BACKUP` erase plus five `TABBAK` calls). With printable `A` before
embedded Ctrl-Z, the tab emits five spaces and deletion is five triplets.
Assertions check exact output, stored control bytes, input position, line
length, final column, guards and the deferred LF where the record fills before
LF. `BUFIN` stores the Ctrl-Z byte in these cases; that is distinct from a
line beginning with Ctrl-Z, which `READCON` returns as `1Ah` and latches as EOF.
Escape checks start at column 5 and distinguish the actual keys. The active
MSVER configuration is `NOT IBM`: `ESCCH=1Bh`, `CANCEL='X'-'@'` (Ctrl-X), and
`TOGLINS=FALSE` (`MSDOS.ASM:42-61`). The non-IBM `ESCTAB` maps `E` to
`KILNEW`, `J` to `REEDIT`, and `R` to `TWOESC`; plain ESC is not a command
without a following key (`221-252,2767-2776,2874-2876,2939-2971`). With
`OLD`, ESC/`E`, ESC/`J`, `NEW`, CR, production stores length 3 and
`4E 45 57 0D`, consumes eleven keys, and emits exactly 23 bytes:
`4F 4C 44 5C 0D 0A`, five `20` bytes, `40 0D 0A`, five `20` bytes, and
`4E 45 57 0D`. Guards remain intact. This corrects the prior fixture's missing
`5C`, six-space padding, and confusion between byte count and the emitted
sequence. `KILNEW` emits backslash, carries the original five-cell
`STARTPOS` through CR/LF padding, then restarts at `NEWLIN`; `NEWLIN` saves
`CARPOS` as the next `STARTPOS` (`2803-2811,2724-2733`). `REEDIT` stores the
current line as the new template, emits `@`, and restarts through `PUTNEW`,
which uses the original `STARTPOS` (`2942-2954`). Further cases verify that
ESC/`U` reuses the `OLD` template after ESC/`J`, ESC/`E` clears the edit
without changing that template, and Ctrl-X on an empty line emits the same
backslash/CRLF/five-space sequence before accepting `X`. ESC/`R` is tested as
the alternate literal-ESC path and echoes `5E 5B 0D`. The BIOS adapter records
column 5 at the next keyboard read, and each case checks exact bytes, length,
stored data, input sentinel, and final column.

The regression changes the tab erase start to the visual column after
scanning the prefix, so caret-echoed controls before the tab do not get erased
again. `BUFIN`/`BUFOUT` are at `2705-2800,2992-3014`, `READCON`/`TRANBUF` at
`1791-1857`, and `OUT` at `3017-3040`. The full parent source at
`d9d2771cd2a1d642cd12d5a5fd68873cbb99e89b` fails the new column-zero
assertion 43; current source passes. This is host-extracted evidence, not a
complete INT 21h or guest run. The broader
sequential FCB fixture separately covers NUL and CON; #80 guest verification
still needs to connect runtime stack fit, and C01 remains open.


The same fixture now calls extracted production `buffered_input` with explicit
CON buffer capacities 0, 1 and 3. Pinned BUFIN reads the maximum at
`MSDOS.ASM:2705-2723`: zero returns without input, while a positive capacity
reserves its last byte for CR (`DL = AL - 1`). `SAVCH` rejects when `DH >= DL`
and `BUFFUL` emits BEL through `OUT`, then returns to `GETCH`
(`2748-2765`). CR is stored separately by `ENDLIN` even when no text slot
remains (`2778-2783`). For capacity 3, scripted `A B C BS D CR` stores exactly
`A D CR`; `C` is rejected with BEL, backspace frees the slot, and `D` is
accepted. The captured echo is `41 42 07 08 20 08 44 0D`, the six input bytes
are consumed, and the post-CR column is zero. Capacity 1 consumes `A CR`,
stores length zero and CR, and echoes BEL then CR. Capacity 0 leaves `A`
unconsumed and emits nothing. Each case checks buffer and output guards. These
small-capacity calls exercise the line editor directly because `read_con_record`
uses its fixed 128-byte CON buffer. The checks establish host-extracted editor
behavior only, not guest execution or runtime stack fit.

The same production editor now checks a physical LF (10) inside a pending line from starting column 5. The scripted sequence advances the template cursor twice, enters insert mode, types `X`, receives LF, types `Y`, copies the remaining template with ESC/U, then ends with CR. The retained record is length 4, `X Y C D CR`; BIOS output is exactly `X CR LF Y C D CR`. LF is read at column 6 and the next key at column 0; all 12 keys are consumed, insert mode and template position survive the LF, the final CR resets the column, and caller/output guards are unchanged. This matches pinned `GETCH` dispatching AL=10 to `PHYCRLF`, which calls `CRLF` (OUT 0Dh then 0Ah) and jumps back to `GETCH` without changing the edit registers (`MSDOS.ASM:2732-2747,2793-2801`). The pinned source is configured with `MSVER` in `STDDOS.ASM`; active ESC entries include ENTERINS, EXITINS and COPYLIN at `MSDOS.ASM:2970-2983`. This remains host-extracted editor evidence, not guest execution or stack-fit verification; #80 guest verification must connect runtime stack fit, and C01 remains open.
The same fixture exercises active MSVER `ESC/T` (copy to character) and
`ESC/W` (skip to character) with production `buffered_input`, the prior
caller-buffer template, and scripted BIOS input/output. For template
`A B A C`, the isolated ESC/T case reads four keys (ESC, `T`, `A`, CR),
returns length 2 and stores `A B CR`; exact echo is `A B CR`. It checks caller
and output guards, keyboard sentinel, consumed input count and BIOS cursor.
This distinguishes the expected prefix from a search that incorrectly tests
the current character. The separate ESC/T then ESC/U case reads six keys,
returns length 4 and stores `A B A C CR`; the later repeated `A` is matched
because `FINDOLD` starts beyond the current cursor. ESC/U copies from that
cursor, proving the match was retained, and exact echo is `A B A C CR`. For
template `A B C B D`, ESC/W with
`B` leaves the first matching `B` at the template cursor; ESC/U then copies
`B C B D`, proving the skipped delimiter is retained and a repeated later
`B` is not selected. It reads six keys, stores length 4 plus CR, and echoes
exactly `B C B D CR`. A missing `X` delimiter against `A B C` reads all four
keys, copies no template text, stores length zero and CR, and echoes CR only;
the original caller bytes after the written CR and both output guards remain
unchanged. Pinned `FINDOLD` reads the delimiter, scans from `SI+1` through
`BL-1`, rejects no match, and returns the distance to the first match
(`MSDOS.ASM:2939-2971`). `COPYSTR`/`COPYONE` copy only the preceding bytes,
while `SKIPSTR` advances by that distance, so the found delimiter remains at
`SI` (`2874-2937`). `ESCTAB` dispatches `T` and `W` at `221-252,2767-2776`.
These are host-extracted production routines with scripted BIOS endpoints,
not guest execution or runtime stack-fit evidence.


The zero- and one-byte remainder cases now check delimiter consumption when no
search candidate can follow the current template cursor. In the one-byte case,
`AB` are skipped from template `ABC`, ESC/T reads `C` as its suffix, and ESC/U
then copies the still-current `C`; the stored line and echo are `C CR`, with 10
keyboard bytes consumed. In the exhausted case, three ESC/V commands move past
`ABC`, ESC/W consumes distinctive suffix `X`, typed `Y` is retained, and a
following ESC/U copies nothing; the result and echo are `Y CR`, with 13 bytes
consumed. Both cases assert caller-buffer and output sentinels, template-copy
results and BIOS cursor columns.

The pinned path is `BUFIN`'s `ESC` (`MSDOS.ASM:2767-2776`), which reads the
suffix before `ESCTAB` selects ESC/T or ESC/W (`221-252`). ESC/T dispatches to
`COPYSTR` and ESC/W to `SKIPSTR` (`2970-2983`); both call `FINDOLD`
(`2874-2876`). `FINDOLD` calls `IN` for the delimiter before calculating
`BL-BH`, and returns not-found when that remainder is zero or one
(`2939-2971`). For longer remainders it searches from `SI+1`, so the current
template byte is excluded. The extracted guest follows that order: the
`in_()` delimiter argument is evaluated before `find_old` checks its range.
The measured cases match the reference. No production change was indicated.
This is host-extracted guest code with BIOS endpoints, not guest execution or
runtime stack-fit evidence. #80 guest verification still needs to connect
runtime stack fit, and C01 remains open.

The production-extracted fixture checks the insert-mode transitions in the
pinned `ESCTAB` (`MSDOS.ASM:221-252`): `S`/`COPYONE`, `V`/`SKIPONE`,
`T`/`COPYSTR` and `W`/`SKIPSTR`. `COPYEACH` clears AH before its checks
(`2878-2897`), so ESC/S, successful ESC/T and ESC/U leave insert mode.
`SKIPONE`, `SKIPSTR` and failed `FINDOLD` do not write AH (`2904-2971`), so
ESC/V, ESC/W and ESC/T with no delimiter preserve it. `ENTERINS` sets AH to
-1, while `SAVCH` advances SI/BH only when AH is zero (`2748-2765`). Typed
input therefore advances the template after copy-reset commands, but not
after skips or a failed delimiter.

Starting in insert mode with template `ABAC\\r`, the fixture types `X` after
each command and recalls the remainder with ESC/U. ESC/S and successful ESC/T
store and echo `AXAC\\r`; ESC/V and ESC/W produce `XBAC\\r`; missing ESC/T for
`Z` produces `XABAC\\r`. It checks bytes and length, BIOS output, cursor
columns, consumed keys and caller/output/keyboard guards. The guest now clears
AH in `esc_copy` only for S/U and a found T delimiter. The complete parent
source at `643cfd0b34dfaaadd7cb4ba95de18ba7d3a99c12` fails assertion 181 in
the same fixture: after ESC/U, Backspace plus ESC/S copies `D` instead of `C`
because insert mode was retained. This is host-extracted source evidence, not
guest execution or runtime stack-fit evidence. #80 still needs guest
verification that connects runtime stack fit, and C01 remains open.


The fixture now covers the active MSVER insert switch as well. `MSDOS.ASM:42-61`
sets `TOGLINS=FALSE`; the non-IBM `ESCTAB` maps `P` and `Q` to `ENTERINS` and
`EXITINS` (`221-252,2956-2976`). `ENTERINS` sets AH to -1 and `EXITINS` clears
it. In `SAVCH`, the reference writes through DI in either mode, but advances
SI/BH only when AH is zero (`2748-2765`). That preserves a separate template
cursor while typed bytes occupy the output position. The guest previously
shifted bytes in `INBUF` on insert-mode input, so after template `ABCD`, ESC/V,
ESC/P, `X`, ESC/Q and ESC/U it returned `XABC` instead of the reference's
`XBCD`. The full parent guest source fails this case in
`tools/test-con-buffered-host.sh`; the guest no longer shifts the template.
The fixture checks the exact four-byte stored text, CR, 5-byte BIOS echo,
keyboard consumption and output/caller guards. It also checks repeated ESC/P,
ESC/Q, insert-mode and overwrite-mode backspace, including the exact output
sequences. These results are host-extracted source evidence, not a live guest
run or runtime stack-fit evidence. #80 guest verification still needs to
connect runtime stack fit, and C01 remains open.


A tight-capacity follow-up exercises those template paths after inserted text.
With capacity 5, the valid `ABCD\r` template and ESC/P, `X`, ESC/U, ESC/S,
Backspace, ESC/S, CR, the first ESC/U copies only `ABC` into the remaining
space. ESC/S at full text capacity emits no BEL; Backspace erases `C`, then
ESC/S copies the remaining template `C`. ESC/U reset insert mode, so Backspace
moves the template cursor before ESC/S. The result is exactly `XABC\r`.
With capacity 4, `X`, `Y`, ESC/S copies one template byte `A` into the final
text slot and produces `XYA\r` without BEL. Guards, CR reservation, output,
column and consumed keyboard bytes are asserted. Pinned BUFIN keeps SI on the
caller's template while DI writes `INBUF` (`MSDOS.ASM:2711-2747`); COPYEACH
stops when `DH=DL` and advances SI/BH only for copied bytes
(`2874-2897`), while only typed SAVCH overflow reaches BUFFUL's BEL
(`2748-2765`). The old host implementation read template bytes from the edited
INBUF itself, so inserted text could overwrite the template before ESC/U or
ESC/S copied it. Production copy now reads from the caller's template offset
and preserves its source. The exact branch parent passes the case-131 scenario;
a targeted scratch regression that reads the template from edited INBUF fails
at case 131. This is host-extracted evidence, not a guest run or runtime
stack-fit proof.

Zero-byte copies now have separate mode-transition checks. In a capacity-7
`ABCDE\r` case, ESC/V establishes a nonzero template position, ESC/P enables
insert mode, and `XABCDE` fills the text area. ESC/S transfers zero bytes at
full capacity; Backspace and ESC/U then store `XABCDA\r`, showing that ESC/S
cleared insert mode before COPYEACH stopped. Another case skips to the end of
the template first, fills the line in insert mode, then exercises zero-byte
ESC/U, Backspace and ESC/U; it stores `XABCDE\r`, showing the same reset when
the template is exhausted. The no-copy ESC/V control leaves insert mode set;
Backspace and ESC/U copy `C`, yielding `XABCDC\r`. The fixture checks exact
BIOS echo, no BEL, length and caller bytes, 16/24/16 consumed keys, cursor
observations and guards. Pinned COPYONE/COPYLIN enter COPYEACH, whose `MOV AH,0`
precedes the capacity and template-end checks; SKIPONE changes BH/SI without
changing AH (`MSDOS.ASM:2874-2906`). A targeted scratch mutation that suppresses
the zero-byte reset fails assertion 242. No production change was indicated.
These remain host-extracted results, not guest or stack-fit evidence; #80 guest
verification still needs to connect runtime stack fit, and C01 remains open.

The template-byte coverage now copies a tab and Ctrl-F from a valid prior
`A<TAB><Ctrl-F>B\\r` template. Starting at column 3, ESC/V positions the
source cursor at the tab; ESC/S copies the tab and Backspace erases it through
BAKTAB, then ESC/S recopies the tab and copies Ctrl-F. A second Backspace
erases the caret-echoed Ctrl-F, and ESC/U recalls Ctrl-F plus `B`. The final
caller buffer contains raw bytes `09 06 42 0D` with length 3, not the five
display spaces emitted for the tab. Captured output is five `20` bytes, five
`08 20 08` triplets, five `20` bytes, `5E 46`, two `08 20 08` triplets, then
`5E 46 42 0D`. `READ_COL` checks columns 3, 8, 3, 8, 10, 8 and 11 at the
corresponding keyboard reads. The fixture checks all thirteen consumed keys,
the untouched keyboard sentinel, caller and output guards, and CR reset to
column zero. Pinned `COPYONE`/`COPYEACH` reads and stores source bytes before
`BUFOUT` expands them, `BAKTAB` computes the tab erase span from STARTPOS, and
`BACKSP`/`BACKUP`/`BACKMES` handles control-byte erase
(`MSDOS.ASM:2813-2874,2874-2906,2992-3014`). This confirms host-extracted
behavior without a production change; it is not guest or runtime stack-fit
evidence. #80 guest verification still needs to connect runtime stack fit, and
C01 remains open.
The same extraction now checks REEDIT against the caller-buffer template.
Starting at column 5, `OLD`, ESC/P, `X`, ESC/U, ESC/J, `Z`, ESC/E, ESC/U, CR
stores four bytes `XOLD\r`: ESC/J saves the inserted text plus the copied old
suffix as the new template, ESC/E discards `Z`, and ESC/U recalls the latest
saved text. It consumes all 13 scripted keys and checks the BIOS echo byte for
byte, including `@`, backslash and both five-space restart pads. A second case
starts with `ABCDE`, copies it, deletes `E`, saves the shorter `ABCD` with
ESC/J, then cancels `Z` and recalls only `ABCD`; the stored length is 4, the
stale `E` suffix is not emitted, and the exact 26-byte echo, guards, input
position and column-3 restarts are checked. Pinned `BUFIN` retains caller
`SI` as the template source while `DI` writes `INBUF` (`MSDOS.ASM:2711-2765`);
`ENDLIN` and `COPYNEW` publish the current line and length (`2778-2800`).
`REEDIT` emits `@`, calls `COPYNEW`, sets `BL=DH` and enters `PUTNEW`; `PUTNEW`
uses the saved `STARTPOS` before `NEWLIN` captures the restarted column
(`MSDOS.ASM:2724-2733,2942-2954`). `KILNEW` emits backslash and also restarts
through `PUTNEW` (`2803-2811`). This is host-extracted production code, not a
guest run or runtime stack-fit proof. #80 guest verification still needs to
connect runtime stack fit, and C01 remains open.
The fixture now checks the unmatched `ESCTAB` route directly. With caller template `ABC\r`, `ESC/?`, lowercase `ESC/s`, then recognized `ESC/S`, the unknown suffixes produce no echo and leave the template cursor unchanged; `ESC/S` therefore copies `A`. The stored line is length 1, `A\r`, captured output is exactly `41 0D`, seven keyboard bytes are consumed, and caller/output guards remain unchanged. A separate `ESC/ESC`, then `ESC/S` case confirms the second ESC is consumed as the unmatched suffix, while the later command still copies `A`. Pinned `ESCTAB` has the active `S,V,T,W,U,E,J,D,P,Q,R,R` table (`MSDOS.ASM:220-252`). `ESC` searches it with `REPNE SCASB` and scales the remaining count into `ESCFUNC` (`2767-2776`); the first `R` dispatches to `TWOESC` (`2970-2983,2874-2876`), which sends ESC through `SAVCH`. `SAVCH` always writes and echoes literal ESC when below capacity, but advances `SI`/`BH` only in overwrite mode (`AH=0`); in insert mode (`AH=-1`) the template cursor stays put (`2732-2765`). With template `ABC` followed by CR, `ESC/R` then `ESC/S` therefore stores `1B 42 0D` and echoes `5E 5B 42 0D`, not `1B 41 0D`: the literal ESC consumes template position A and ESC/S copies B. The old expectation was invalid. `ESC/R`, `ESC/U` confirms the same rule: overwrite mode stores `1B 42 43 0D`, while insert mode stores `1B 41 42 43 0D`. At capacity `SAVCH` takes `BUFFUL` without writing or moving the cursor; the fixture fills the final text slot with literal ESC, backspaces it, and verifies ESC/U copies the correct template byte with exact BEL/backspace/caret echo, consumed input, and guards. The guest had omitted SAVCH's overwrite cursor advance and full-capacity BEL; both are corrected. These are host-extracted production routines with scripted BIOS input/output, not guest execution. The other `ESCTAB` paths and printer echo have not been compared key by key; #80 guest verification still needs to connect runtime stack fit, and C01 remains open.

The pinned `MSVER` flow resets insert mode at each `NEWLIN`: `BUFIN` initializes
`CH` to zero at `MSDOS.ASM:2709`, then `NEWLIN` executes `MOV AH,CH`, `MOV BH,CH`
and `MOV DH,CH` at 2724-2731. `KILNEW` reaches `PUTNEW` (`2803-2811`), and
`REEDIT` publishes the edited line then reaches `PUTNEW` (`2942-2954`); both
therefore restart with insert mode off. The guest now clears `AH` for ESC/E,
Ctrl-X and ESC/J restarts. The host fixture starts at column 2, enters insert
mode and types `X` before ESC/E or Ctrl-X, then types `X` before ESC/U. Both
save exactly `XBCD\r` (length 4), emit `58 5C 0D 0A 20 20 58 42 43 44 0D`,
and consume 9 and 8 keys. The ESC/J case edits the original template to `NEW`,
then types `X` and ESC/U after restart; it stores `XEW\r` (length 3), emits
`4E 45 57 40 0D 0A 20 20 58 45 57 0D`, and consumes 11 keys. All restart
reads occur at column 2, and caller, output and keyboard guards are checked.
The complete parent source fails these exact saved-line assertions because it
retains insert mode across all three restarts. This is host-extracted evidence,
not guest execution or runtime stack-fit verification. #80 guest verification
still needs to connect runtime stack fit, and C01 remains open.

A nonzero-column comparison starts with caller template `OLD`, types `A`,
backspaces to an empty edit, and sends ESC/J. Before the following ESC/U,
the BIOS adapter observes caller length zero, CR at the first template byte,
and the old `L`,`D` bytes still beyond that zero-length template. ESC/U emits
none of those stale bytes; typing `NEW` then stores exactly length 3 and
`NEW\\r`. This case consumes 10 keys and emits 15 bytes:
`41 08 20 08 40 0D 0A`, four spaces, `4E 45 57 0D`. The paired ESC/E case
performs the same typed-and-erased edit, then ESC/U echoes and stores the
unchanged `OLD\\r` template. It consumes 7 keys and emits 15 bytes:
`41 08 20 08 5C 0D 0A`, four spaces, `4F 4C 44 0D`. Both cases check exact
input consumption, the restart-column read, caller/output/keyboard guards and
final stored bytes. Pinned `ENDLIN`/`COPYNEW` (`MSDOS.ASM:2778-2792`)
sets the zero length and copies only the CR for an empty ESC/J edit;
`REEDIT` enters `PUTNEW` (`2942-2954`), while ESC/E uses `KILNEW` and leaves
the caller template unchanged (`2803-2811`). This is host-extracted evidence,
not guest execution or runtime stack-fit proof; #80 guest verification still
must connect runtime stack fit, and C01 remains open.

A separate capacity-5 case begins at column 3 with a valid `ABCD\r` template. ESC/V establishes a template cursor, ESC/P enters insert mode, and `WXYZ` fills all four text slots. ESC/E then emits exactly `5C 0D 0A 20 20 20`, with no BEL, restores the restart column to 3, and leaves the original template available. Typing `X` after restart followed by ESC/U stores `XBCD\r` (length 4): the `B` suffix proves ESC/E reset insert mode and the original `ABCD` template was still the source. The full echo is `57 58 59 5A 5C 0D 0A 20 20 20 58 42 43 44 0D`; all 14 input bytes are consumed, the cancel key is read at column 7, the replacement starts at column 3, and caller/output/keyboard guards remain intact. Pinned `SAVCH`/`BUFFUL` rejects at `DH >= DL` with BEL (`MSDOS.ASM:2748-2765`); `KILNEW`/`PUTNEW` emits backslash, CR/LF, tabs to `STARTPOS`, then enters `NEWLIN` (`2803-2811,2724-2731`), which resets `AH/BH/DH`. The extracted production path matches, so no production change was indicated. This remains host-extracted evidence, not guest execution or runtime stack-fit proof; #80 guest verification must connect runtime stack fit, and C01 remains open.

The direct `DEL` byte (`7Fh`) and BS (`08h`) both reach `BACKSP` from `GETCH` without consuming an Escape suffix. ESC/`D` follows a distinct route: `ESC` reads the next byte, `REPNE SCASB` finds `D` at active `ESCTAB` index 7, and the scaled index dispatches through `ESCFUNC` to `BACKSP` (`MSDOS.ASM:220-252,2732-2741,2767-2776,2813-2826,2970-2983`). The fixture seeds template `ABCD`, advances to `B` with ESC/`V`, types `X`, then tests raw DEL, BS, or ESC/`D` before ESC/`U`. Each path stores `BCD
`, emits exactly `58 08 20 08 42 43 44 0D`, consumes 7, 7, or 8 keyboard bytes, preserves guards, and reads the later ESC/`U` at column 3. The extra byte in the ESC/`D` case is the D command suffix. No production behavior difference was found, so this is a host-extracted regression comparison rather than a production fix. #80 guest verification still needs to connect runtime stack fit, and C01 remains open.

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
| When the disk fills while text typed at `CON` is being appended to a file, the reference deletes that file. The port keeps its original bytes. | None. The difference is intended, and [copy-con-large](tools/test-copy-con-large.sh) checks it. |
| After INT 27h the port's COMMAND returns straight to its prompt code. The reference jumps to INT 20h, so the exit addresses in the segment that CS holds are used. A program that changes them and stays resident returns to a different place. | End INT 27h through INT 20h in [resident.and](command/src/resident.and), then run [exitseg.asm](tools/tests/exitseg.asm) with `CASE=2` under both shells. |

A source that does not exist is skipped wherever it appears in a `+` list, so
`COPY ALPHA.TXT+NONE.TXT` leaves `ALPHA.TXT` unchanged and counts one copy, and
`COPY NONE.TXT+TWO.TXT OUT.TXT` copies `TWO.TXT`. A copy that reads no data
creates no file and counts zero, as in `CLOSEFIL` (`COMMAND.ASM:1651-1683`).
Only the first operand can make the copy an append. Otherwise a source that is
also the destination is lost, with the reference's message.

Reading `CON` through an FCB keeps both CR and LF.
[compare-con](tools/ref125/compare-con.sh) types the same lines into the kernel
built from `MSDOS.ASM` and into this kernel. Status, count, record bytes and
FCB position match in 23 cases, with records that end before, on and after the
CR and LF. The cases cover AH=14h and AH=27h.

A wildcard COPY searches for the next source after it writes each destination,
as the reference does, so it can find files the same command created.
[copy-live](tools/test-copy-live.sh) compares screens, files and FATs with the
reference when the output matches the source pattern and when 240 files match.
It also compares missing and empty sources, `COPY CON` with and without `/A`,
a 127-character line, and `CON` inside a `+` list.

COPY collects file data in the free memory of its segment and writes when that
buffer fills or the destination is complete, as `READIN` and `FLSHFIL` do. If a
source read fails after the first write of an append, Abort leaves the original
bytes and directory entry unchanged. Ignore continues, and the destination gets
the full length. After the failed sector it holds what the buffer had from the
previous read. [command-screen-compare](tools/test-command-screen-compare.sh)
checks that all 101,000 bytes match the reference.

`COPY CON` uses the same buffer, so typed text can be larger than memory.
[copy-con-large](tools/test-copy-con-large.sh) types up to 71,400 bytes into
COMMAND built from `COMMAND.ASM` and into this one. Screens and files match
with and without `/A`, when the text and its final Ctrl-Z fill the buffer
exactly, in a `+` list, in an append, with Ctrl-Z inside a line, after Ctrl-C
and on a full disk. Ctrl-C after the first part has been written leaves an
empty file in both.

The durable QEMU checks are [test-copy-wild.sh](tools/test-copy-wild.sh) and
[test-copy-concat.sh](tools/test-copy-concat.sh). They check screen messages,
counts and destination bytes on disposable copies of the generated image.

### COMMAND memory

[The size report](tools/size-report.sh) runs the same COM probe under both kernels.
It prints CS, PSP:2 and the INT 12h result. With `VIRTUALXT_ROOT` set as in
[the build instructions](README.md), the report boots both disks on the
[VirtualXT 8088](https://github.com/eduautomatiza/virtual-xt/tree/11635c6d5fa1b3797768d4ee392ae805511fa399).
Both programs reported A000h and 0280h (640 KiB). The [runner](tools/tests/virtualxt.c)
checks the port's COMMAND banner and AUTOEXEC command in CGA memory and reads
the reference console on port E9h. [Track padding](tools/virtualxt.sh) keeps
the reference's eight sectors at their original CHS addresses on an 18-sector
track. The port boots its ordinary 1.44 MB image with the probe and batch file.

| Bytes at 640 KiB | Reference | AndLang |
| --- | ---: | ---: |
| Below kernel | 4,096 | 1,536 |
| Kernel, stack, buffers and FATs | 9,360 | 59,792 |
| Resident COMMAND | 1,120 | 4,416 |
| Available to a program, including PSP | 640,784 | 589,616 |
| After the PSP | 640,528 | 589,360 |

The reference test BIOS uses small disks and sizes its FAT buffers accordingly.
It starts the probe directly at 0349h. The script subtracts the paragraph-rounded
CODERES and DATARES sizes to estimate original COMMAND residency. The port
runs the probe through COMMAND at 100Dh. At QEMU's 639 KiB ceiling (9FC0h),
the same comparison gives 639,760 and 588,592 bytes including the PSP.
The port gained 75,568 bytes since `3036fce`, including 64,000 from loading
at 0060h. [The QEMU loader test](tools/test-largest-program.sh) ran a
65,278-byte COM and a 569,344-byte EXE module. The report's 570,368-byte
EXE limit at 640 KiB is calculated. The reference EXE loader is untested.

The one-drive kernel reservation fell from 65,840 to 59,792 bytes. The
[linker map check](tools/kernel-stack.pl) enforces a 60,000-byte budget.
The kernel stages 44 bytes for extended FCBs. Only hosted probes need the
3,002-byte payload array. Each drive has one live 4,608-byte FAT above the
stack. FAT refreshes borrow the transfer buffer until the read succeeds or
the caller chooses Ignore. Abort preserves the previous FAT. BSS fell from
14,498 to 9,490 bytes. The linked image grew from 36,874 to 36,976 bytes.

[Startup](src/kernel_startup.asm) marks DS:2800h through 47FFh before its
first push. DGROUP ends at offset 25A2h. The [two-drive recovery test](tools/test-fat-recovery.sh)
touched 2,616 of 8,192 marked bytes through boot and INT 24h recovery.
That sample does not bound all interrupt paths or measure the separate
console and entry stacks. An experimental SP of 4000h failed the two-drive
Abort test, so this build uses 4800h.

The 125 remaining kernel `@unchecked` annotations keep the one-drive build
within the resident budget. Removing the annotation lines in `src/main.and`
in a scratch checkout and running `sh build.sh --core` links 42,852 bytes.
DGROUP starts at paragraph 0A68h relative to the kernel, giving 65,664
resident bytes and failing the budget. Restoring checks just in the 22
functions whose only arithmetic is a constant shift, including `bcd_digits_ok`,
raised residency to 60,688 bytes. The other 103 annotations cover word and
segment arithmetic, bounded buffer offsets, disk geometry and record counts.
These are group measurements. The 46-cluster boot limit is unchanged.

`COMMAND.COM` has a resident part and a transient part. The resident part is
4,416 bytes in the 2027-01-02 build, including its PSP and two 512-byte stacks. It holds the Ctrl-C,
INT 24h and INT 27h handlers, the batch state and the reload code. The
transient part holds the commands and program loader at the end of memory,
where a program may overwrite it. When a program ends, the resident part sums
the transient part and reads it again from `COMMAND.COM` if the sum changed.
If the file cannot be read, it asks for the DOS disk.
[build-command.sh](tools/build-command.sh) checks the size limit of 5,120 bytes.

The [transient shell](command/src/main.and) reserves 18,608 bytes. The
[resident shell](command/src/resident.and) uses checked arithmetic except
for the explicit segment wrap in INT 27h. The transient retains 23
`@unchecked` functions for size. To reproduce the aggregate cost in a
scratch checkout, remove the `@unchecked` lines from `command/src/main.and`
and run `bash tools/build-command.sh`. With the pinned toolchain, the file
grows from 17,536 to 18,816 bytes and the transient reservation from 18,608
to 19,968. The resident size stays at 4,416 bytes. The file includes padding
to the 128-byte records used for reload.

[largest-program](tools/test-largest-program.sh) runs the largest COM and EXE
that fit from a batch file and has each check its own bytes. It confirms that
a COM one byte larger and an EXE one paragraph larger are refused, then swaps
the DOS disk for a blank one to check the reload prompt.

### Batch files and the rest of the shell

| Difference | How to address it |
| --- | --- |
| `DIR`'s normal line did not follow the reference's fixed columns. | `SHONAME` (`COMMAND.ASM:1155-1164`) emits eight raw name bytes, one space and three extension bytes; `DISP32BITS` (`1178-1237`) shifts the 32-bit value MSB-first through eight packed-decimal positions. `CONVWRD` doubles each digit with decimal adjustment; after all eight positions, `ADC AL,0` adds only the outgoing carry to AL. The ninth output position is therefore the count of carries, not the ordinary decimal quotient: the independent Perl 32-iteration model gives `100000000` for 200000000, `299999999` for 999999999, `394967295` for FFFFFFFF, and blanked zero positions plus `0` for zero. The extracted production `do_dir` host test checks the 23-byte SHONAME/size layout and CRLF with DTA size `12345678h`, plus exact full date/time rows and `/W`. The date trace follows CATALOG (`1061-1125`) into OUT2 (`2007-2022`): `COMMAND.ASM:1082` and `1119-1120` set BH to `"0"-" "` before the month and hour OUT2 calls; OUT2 clears BH on return. Single-digit month and hour are space-padded, while day/year/minute are zero-padded. Exact row checks cover columns 24-31 date, 32-33 spaces and 34-39 time, including zero date, absent time, month 6/day 7/year 24, 1:05a, noon and 1:05p. Parent source `dea3c9c4f3cc83dc1b901a6af7b61046aca2a949` fails the updated formatter fixture at the `999999999` top digit. This is extracted host evidence, not guest COM or stack-fit verification. |

`tools/test-command-dir-host.sh` asserts zero-, one- and two-result output through extracted production `do_dir`. Its adapter resets the result cursor at AH=11h and returns AH=12h success only while the configured result count remains; the successful runs terminate at `FFh`. Zero matches emit exactly `File not found` with no CR/LF: `CHKCNT` branches to `ERROR`, whose AH=09h print and jump back to `COMMAND` add no newline. `DISP32BITS` at C1003-1027 emits the count in nine right-aligned positions, then `MESSAGE` at C167 appends ` File(s)$` without a newline. The existing row already ends with CR/LF, so the one- and two-result outputs are 42 and 67 bytes (25-byte rows plus 17-byte count text), with no extra CR/LF after `File(s)`. `ENDDIR` adds CR/LF only for an incomplete wide row; `/W` keeps its tab before that line ending. The extracted production `do_dir` host harness now checks 4, 5 and 6 wide entries: the first two counts fit one row, while the sixth entry starts a second row; byte lengths, tab counts, CR/LF counts and final count text are asserted. For `/P`, normal output does not pause after 22 entries and pauses after 23 completed lines. Combined `/W /P` does not pause after 22 rows (110 entries), pauses after 23 completed rows (115 entries), prints the pinned `Strike a key when ready . . . ` text before the key boundary, then emits CR/LF and resumes through the next search, including a partial sixth entry after the first wide page. The reference flow is `COMMAND.ASM:26-28` (`LINPERPAG=23`, `WIDEPERLIN=5`), `1029-1059` (`CATALOG`/`SETSWT`), and `1128-1153` (`NEXENT`, `NEXLIN`, `FULLSCR`, `PAUSMES`, `SAMLIN`). No production source correction was indicated by these host checks. This is host evidence; guest COMMAND execution and runtime stack fit remain open.

### Guest tools

`MOV` now follows the pinned `GRP1` route: ordinary register/memory forms use the destination direction in ModR/M, while accumulator direct-memory forms use `A0`-`A3`. Segment-register transfers use `8C`/`8E` for register and memory operands, permit CS as a source, and reject CS as a destination. Immediate-to-memory chooses `C6 /0` for byte and `C7 /0` for word; unqualified memory immediates default to word. Byte immediates accept values whose high byte is `00` or `FF` (-256 through 255). A known out-of-range immediate reports `Value out of range` after emitting the opcode and, for memory, the ModR/M and displacement; it skips the immediate and ends the line. A forward out-of-range fixup keeps the low byte and reports `Value out of range (forward)` in pass two; an unresolved field is zeroed, including its addend. Word immediates retain both bytes without this byte-range check. The two-pass CRLF host driver checks exact bytes and source locations for byte/word register direction (`88 D8`, `89 DA`), direct accumulator loads/stores, non-accumulator direct memory, segment-register combinations, indexed and BP addressing, byte/word immediates, and exact `Invalid operands` diagnostics for CS destination and width conflicts. MOV byte range fixtures check register and memory forms, -256, 255, 256, -257, forward 257, unresolved `MISSING+3`, word controls, labels after invalid lines and exact pass diagnostics. Pinned evidence: `ASM.ASM:1505-1525` routes MOV immediate forms to `PUTBYT`; `ASM.ASM:1617-1660` checks known range before writing the immediate and stores the low byte for deferred fixups; `FIXUP`/`DEFBYT` at `2391-2430` zero unresolved fields and check the resolved byte range. Source evidence is `ASM.ASM:269-373` (GETOP/GRP1) and `ASM.ASM:1505-1524` (immediate width), with `MOV` routed to GRP1 at `ASM.ASM:3311-3317`. The two-pass CRLF driver checks INT byte encoding against the pinned `ASM.ASM:2158-2176` `GRP18` and `PUTBYT` at `1617-1636`. Only a resolved full value of 3 uses `CC`; every other accepted vector uses `CD` and its low byte. `PUTBYT` accepts high byte `00` or `FF`, so -256, -1, 255 and `0FF03H` encode as `CD 00`, `CD FF`, `CD FF` and `CD 03`. Known 256 and -257 report error 31 after emitting `CD`; forward 256 reports error 101 and retains `CD 00`. Isolated forward-symbol fixtures now cover -256, -1, 255, -257 and 257, with exact bytes, pass-two diagnostics, source address and proof that the later EQU was entered in the symbol table. The -1 fixture exposed that `find_sym` used `0xFFFF` both as a valid symbol value and as its missing-symbol sentinel; lookup now reports presence separately so `FFFFH` resolves as a defined symbol. A prior `EQU 3` uses `CC`, while an unresolved vector reports its pass-2 error and retains `CD 00`. The test checks CRLF input, both passes, exact bytes and source addresses. It exercises extracted guest code on the host, not ASM.COM. Fresh linking and guest COM execution remain open; runtime stack fit is not measured by this test.

The source programs named here are SCP tools. Each guest version covers a
subset of its original.

For ASM source loading, pinned `ASM.ASM` sets `BUFSIZ` to 1024 and `NEXTCHR`
(`ASM.ASM:224-253`) refills the source buffer with FCB sequential reads. DOS
read status 1 is EOF without a record or a cluster chain that ends before the
file size, status 3 is the partial final record,
status 2 means the full record did not fit in the DTA segment, and `FFh` is a
read failure in this kernel's FCB bridge. The guest accepts status 0 and the
zero-padded status-3 record, stops at Ctrl-Z, and rejects other statuses
instead of assembling an incomplete prefix. It reads 512-byte records, and on
status 1 it reports a source read error unless the bytes loaded equal the file
size in the FCB. The 28,671-byte usable source
limit remains unchanged. The guest closes an opened FCB exactly once on EOF,
Ctrl-Z, capacity overflow and read failure; an open failure returns without a
read or close. Unlike the pinned assembler, which does not close its source
FCB and treats every read status 1 as the EOF sentinel, the guest treats a nonzero
close status as a source read error. This is a defensive guest policy: it
prevents the main path from assembling or creating outputs after a failed
close. `tools/test-asm-source-load-host.sh` extracts production `load_source`
and stubs FCB/DTA calls; it checks the open-failure call counts, clean EOF,
partial records, statuses 2 and `FFh`, Ctrl-Z, a late read error, capacity
failure, a short cluster chain and failed close. These host checks do not run ASM.COM or establish
real guest file-I/O behavior.

[test-tool-short-chain.sh](tools/test-tool-short-chain.sh) runs `ASM`, `TRANS`
and `HEX2BIN` in QEMU on intact files and on files whose cluster chain ends
before the recorded size. `ASM` prints `Source read error`, `TRANS` prints
`File read error` and `HEX2BIN` prints `Error in HEX file--conversion aborted`.

| Tool | Difference | How to address it |
| --- | --- | --- |
| `TRANS` | The comparison covers 58 of the 59 spellings in `OPTAB`. The guest accepts the other, `ENDIF`, which the original rejects because it is longer than four letters. The guest also tries `.Z80` when a name without an extension does not open, refuses an `.ASM` input, reports a cluster chain that ends early, and prints an unknown opcode once. The header of [main.and](trans/src/main.and) lists every intended difference. | [compare-trans](tools/ref125/compare-trans.sh) matches complete output files, including the final Ctrl-Z bytes. It moves the original's 50-byte stack, which a QEMU BIOS interrupt overflows. Operand combinations outside its inputs, a full disk and running the translated programs are not compared. |
| `ASM` | Input and output drive selectors are read from the parsed FCB extension as in ASM.ASM: the first character selects the source drive, the second the HEX drive, and the third the PRN destination. A-O select drives, Z suppresses the corresponding file, and PRN additionally accepts X (console), Y (errors only) and P (printer). The ordinary `.ASM` invocation remains available. Suppressed output does not create, close or delete its old file. | `test-command-asm-host.sh` uses COMMAND's parsed FCB and checks drive fields, invalid selectors and suppressed write calls. `test-asm-creation-host.sh` extracts the production output-pass sequence and checks that HEX creation failure stops before PRN creation, that PRN failure cleans up only the successfully created HEX file, exact diagnostics, suppressed/device routing and pass-one rejection. Console and printer routes remain host-stubbed; guest COM execution remains unverified. |
| `ASM` | `ORG` and `PUT` use separate guest logical and output counters. The reference changes PC for ORG (ASM.ASM:1849-59), changes HEXADD for PUT (1822-24, 2506-08), advances both for DS (2492-2505), and initializes HEXADD to OBJECT=100H (ASM.ASM:34, 2375). | Host coverage checks ORG with the default output address, PUT then ORG, ORG then PUT, forward and backward relative references, logical line addresses, physical HEX addresses, checksums and missing/malformed operands. Forward-label ORG/DS and undefined PUT operands are rejected on pass 2. Prior ordinary labels are valid constants: the driver accepts `DS $-BACK`, `ORG BACK+4` and `PUT BACK` in both passes, with logical/output locations and exact HEX records `:0101000011ED` and `:0101000022DC`. Invalid directives do not change either counter; the later labels remain at 0100H and output is `:020100001122CA`. Exact diagnostic CRLF and record checksums are checked by the two-pass CRLF source driver. Guest COM execution remains unverified. |
| `ASM` | SCP ASM 2.44 supports `IF` and `ENDIF`, not an `ELSE` directive. `GRP5` routes `IF` to the source `IF` handler (ASM.ASM:1814-1823, 2288-2332). A zero expression skips nested blocks without evaluating their expressions or defining their labels; nonzero values assemble until matching `ENDIF`. EOF does not report an unmatched opening `IF`, while `ENDIF` without an active `IF` uses error 36. `END` terminates without an open-IF diagnostic. | The source-line driver checks both CRLF passes, exact emitted bytes and locations, nested false blocks, skipped label and undefined-expression side effects, zero/nonzero expression truth, EOF with true and false open IF blocks, unmatched ENDIF diagnostic bytes, `END` termination, and `ELSE` as an ordinary label. The reference dispatches `END` directly to its pass-finalization label (`ASM.ASM:3103,2343-2352`) without parsing operands; any text after it is ignored, and later source lines are not assembled. The guest now ignores the whole operand tail too. The CRLF fixture proves `END MISSING + BAD` adds no diagnostic, preserves the preceding byte and location, omits the following `TAIL` label and yields exact Intel HEX record `:0101000011ED` with checksum `ED`, then the ten-zero type-00 record `:0000000000`, both CRLF-terminated, followed by Ctrl-Z (`1A`). Separate two-pass cases cover a final physical line without CRLF and Ctrl-Z truncation as performed by `load_source`. Checks use extracted guest code on the host; ASM.COM execution and linking remain open. |
| `ASM` | The GRP23 parser follows the pinned data modes: DB=1, DW=0 and DM=2. DB/DM emit bytes; DW emits words; DM ORs bit 7 into only the final value's constant portion before a resolved forward-symbol fixup is added. An unresolved symbol clears its entire fixup field, including literal addends and DM's marker. | The two-pass CRLF host driver checks quoted separators and doubled delimiters, empty and unterminated quoted constants, final-character arithmetic retained at 16 bits, and exact DB/DW/DM output: DB/DM accept -256 through 255; a known out-of-range value reports `Value out of range`, emits no byte, and ends that source line; an out-of-range forward fixup keeps its low byte, continues, and reports `Value out of range (forward)` in pass two; DW emits low byte first. Empty and unterminated strings report `Zero-length string illegal` and `End of string not found`. It also checks multiple elements, numeric byte limits, empty DB/DM lists, trailing commas, ALIGN, listing locations, 26-byte Intel HEX records, the ten-zero type-00 terminator and Ctrl-Z. The formatter checks record addresses and checksums across a 26+1-byte boundary. A 36-byte listing fixture checks seven-byte continuation rows, each row address, source text only on the first row, a no-byte source line, exact CRLF and the complete two-record HEX output. Forward DM asserts `01 00 81`; unresolved DB/DW/DM entries emit zeroed fields and pass-2 errors. Guest COM execution remains unverified. |

| `ASM` | Numeric parsing consumes the full source token. Decimal, H-suffixed hexadecimal, B-suffixed binary and the guest's `0x` extension retain 16-bit wraparound; bare `0x` and malformed suffixes or digits are rejected. A malformed data operand ends its source line: already emitted fields remain, the failing and subsequent fields are suppressed, and the next line uses the retained location counter. | The two-pass host driver checks long leading-zero and nonzero values, numeric suffixes beyond the old cap, valid wrapping controls, and invalid decimal, binary and hexadecimal fields in first and later DB/DW positions. It checks exact `Bad number` diagnostics, bytes and labels after each line. Guest COM execution remains unverified. |
| `ASM` | Guest spellings for `SEG`, `LODB` and `STOW` are present; the host driver checks the byte/word string aliases and `SEG` prefix route. | Keep this coverage tied to the host assertions; guest COM execution remains unverified. |
| `ASM` | Expression parsing follows SCP's `EXPRESSION` / `TERM` / `FACTOR` order: `*` and `/` bind before `+` and `-`, operators at each level associate left to right, and parentheses recurse. A leading sign applies to the completed first term, including its multiplication or division, while a sign inside parentheses applies to that parenthesized expression. Signs after a binary operator or immediately after `*` or `/` are invalid. SCP `PLSMNS` stores a leading sign in CL; `OPERATE` calls `TERM` before negating BX (ASM.ASM:525-627). Thus `-1/256` emits `00`, while `(-1)/256` emits `FF` under unsigned 16-bit division. SCP TERM detects a zero divisor, sets error 29H and jumps through ERR2 to ERROR and ENDLIN (ASM.ASM:585-604, 647; ERROR at 224). GRP23 calls VAL1 for each field and saves completed comma-separated fields before parsing the next (ASM.ASM:2263-2280). A zero divisor therefore abandons the rest of that source line: bytes from earlier fields remain, the failing field and later fields on that line are not emitted, and the next source line proceeds at the retained location counter. The guest reports `Divide by zero` and follows that recovery behavior. An unresolved divisor stays an undefined-symbol case and does not add a divide-by-zero diagnostic. | The CRLF two-pass driver checks precedence, grouping, left associativity, unary binding and invalid signs, with exact bytes and source locations. It checks `-1/256` versus `(-1)/256`, `-7/2` versus `(-7)/2`, and `8/2/2` as exact DW words, plus unresolved and zero divisors. First-field DB and later-field DW zero-divisor cases check retained earlier bytes, skipped failing and trailing fields, the following label and valid next-line output, both-pass diagnostics and locations. The reference is pinned at `ASM.ASM:525-627`; factor strings are at `683-732`. Existing guest numeric and `OFFSET` syntax is retained. These checks execute extracted guest source on the host, not ASM.COM; linking and runtime stack fit remain open. |

| `ASM` | INC and DEC use the 8086 short opcodes for word registers (`40`-`47` and `48`-`4F`), `FE /0` and `/1` for byte registers, and `FE`/`FF` group forms for byte/word memory. Unflagged memory is word-sized; B/W flags select its size. Register width comes from the register even when a B/W flag is present. Segment registers and bare constants are rejected. | The two-pass CRLF host fixture checks every byte and word register, B/W-flagged register controls, unflagged/direct/indexed/B/W memory forms, exact addresses and two-pass errors for DS and `1234H`. The mnemonic table routes INC with `41H` to GRP8 at `ASM.ASM:3128-3132` and DEC with `49H` to GRP8 at `3071-3074`; GRP8/ONEOP/ROP at `1884-1928` packs word-register opcodes as `40H`/`48H` plus the register number and byte registers as `FE C0`-`FE CF`. MOP takes memory width from `[FLAG] & 1` at `1912-1920`; GETLAB initializes the flag to `-1`, meaning no size flag, at `1196-1200`. Guest COM execution remains unverified. |
| `ASM` | Unary NOT/NEG use F6/F7 group encodings. The guest also retains its accepted one-operand MUL/IMUL/DIV/IDIV extension, using F6 for byte operands and F7 for word operands; the original GRP10 syntax takes two operands. | The two-pass CRLF fixture checks unary and one-operand register and memory forms, direct and indexed memory including BP, explicit B/W controls, exact bytes/locations and errors. The new two-operand case checks `MUL AL,CL`, `IMUL AX,CX`, `DIV AL,[BP+4]` and `IDIV AX,[1234H]`, with bytes `F6 E1 F7 E9 F6 76 04 F7 3E 34 12`, addresses `0800H`, `0802H`, `0804H`, `0807H`, plus rejection of `MUL BX,CX` and its exact `Invalid operands` CRLF diagnostic. In pinned `ASM.ASM:1929-1950`, GRP10 calls GETOP first, requires the first operand class to be AL/AX, then calls GETOP for the second; `ASM.ASM:3144-3148` routes MUL/DIV to GRP10, and `3316-3317` plus `3075-3076` route IMUL/IDIV there. Register operands and memory width are determined by the accumulator operand. This host regression does not execute ASM.COM. |
| `ASM` | Shift/rotate groups cover ROL, ROR, RCL, RCR, SHL, SAL, SHR and SAR. The pinned GRP12 syntax uses an omitted count for one position or an explicit CL count; the guest preserves its explicit `,1` extension and rejects other immediate counts. B/W flags select memory width, unflagged memory remains word-sized, and register width comes from the register even when a B/W flag disagrees. | The two-pass CRLF source driver checks omitted, `1`, `CL` and rejected `2` counts, every mnemonic group, direct and indexed BP memory, byte/word memory flags, conflicting B/W register controls, exact bytes and source locations, and exact diagnostics for an invalid count register and memory count. It checks `D1 C0 D1 CB D3 D1 D0 26 34 12 D1 66 00 D2 6E 04 D1 7A 08 D1 E0 D2 F8` at `0900H`, `0902H`, `0904H`, `0906H`, `090AH`, `090DH`, `0910H`, `0913H` and `0915H`. The pinned table routes ROL/ROR/RCL/RCR and SHL/SAL/SHR/SAR to GRP12 at ASM.ASM:3388-3456; GRP12 at 1955-1975 accepts omitted count or CL. This is host evidence, not ASM.COM execution. |
| `ASM` | The guest accepts `/S` to append the symbol table to PRN. Symbols are kept in case-sensitive alphabetical order and emitted after the second pass; the existing 512-symbol ceiling remains. Host source-line coverage checks label and EQU values, selected and suppressed output, the empty table heading, exact CRLF PRN bytes, and unchanged HEX bytes. This does not execute ASM.COM or verify the DOS command-tail/Fcb path. | Compare `/S` command-tail behavior and full table wrapping with the pinned SCP executable in a guest. |
| `ASM` | Direct near `JMP` and `CALL` fixups use rel16 bytes for resolved targets; for an undefined target, the reference sets error 100 and clears both displacement bytes, including the relative adjustment and literal addends. Indirect register forms remain `FF /4` and `FF /2`; indirect memory uses `FF /4` and `FF /2` for near transfers, and `FF /5` and `FF /3` with the `L` flag for far transfers. | The real two-pass host driver checks exact addresses and bytes for resolved forward/backward near targets and register-indirect forms, then checks zeroed unresolved `JMP`/`CALL` displacements, including `MISSING+3` and `CALL 3+MISSING`, one pass-2 diagnostic per line and exact Y-listing rows. New cases check direct far pointers and near/far indirect memory, including BP-indexed and forward/backward symbolic displacements, plus rejection of byte and segment-register operands. Guest COM execution remains unverified. |
| `ASM` | `INT 3` uses the one-byte `CC` form only for the literal constant 3; symbolic operands use `CD ib`, and values are emitted as an 8-bit vector. `INTO` and `IRET` are fixed `CE` and `CF`. `RET` accepts an optional 16-bit stack adjustment; reference far return uses the `L` flag form, while the guest also accepts `RETF`. | The two-pass CRLF host driver checks exact locations, bytes and lengths for `INT 3`, `INT 4`, `INT 256`, INTO, IRET, omitted and explicit zero/nonzero near/far return adjustments, including reference `RET L` syntax. A forward symbol resolving to 3 remains `CD 03`; undefined INT and RET operands emit zero fields and exact `Undefined label` diagnostics. Missing operands, register operands and extra return operands are rejected without bytes with exact `Invalid operands` diagnostics. Reference routes are GRP18/GRP16 at `ASM.ASM:2068-2170`, with `INT`/`INTO`/`IRET` table entries at `3138-3154`. This is host evidence; ASM.COM linking and guest execution remain open. |
| `HEX2BIN` | No difference is known in the compared cases. The output segment starts after the program, so on a machine with little memory the output limit depends on the size of the program, which is not the same as the original's. The original's stack lies inside its output segment and can change output that reaches it. The port's stack does not. | [compare-hex2bin](tools/ref125/compare-hex2bin.sh) runs 70 commands with `HEX2BIN.ASM` and the port on the same kernel. Every screen and output file matches, over adjustments, malformed records, names, positions up to the end of the segment, a full directory and a full disk. For this the original's stack is moved below the segment. The unchanged original also runs, and its files differ only where output reaches its stack. Machines with little memory are not compared. |
The pass-two data-fixup path keeps one pending DB/DW/DM fixup diagnostic per source line, matching the pinned intermediate-code reader: `FIXLINE` clears `ERR` at `ASM.ASM:2370-2375`, unresolved `FIXUP` writes 100 at `2391-2402`, and `RNGERR` overwrites it with 101 at `2428-2429`. `REPERR` at `2810-2840` prints `***** ERROR:  ` followed by the selected message and CRLF; error 100 is `Undefined label` at `3929-3933`. The final fixup determines whether the pass-two text is `Undefined label` or `Value out of range (forward)`. The guest now uses that message, the reference prefix and two spaces, with no line number in the diagnostic. The CRLF host driver checks `DB MISSING,FWD` and the reversed order with `FWD EQU 257`, repeated unresolved/range fields, a valid following DB, one pass-two diagnostic, exact console bytes, Y-listing bytes and unchanged HEX bytes. The driver executes extracted guest code on the host. ASM.COM linking, runtime stack fit and guest execution remain open.


The source-line driver also checks the PRN listing against the pinned SCP
`OUTLIN`, `OUT10`, `STRTLIN` and `LIST` routines (`ASM.ASM:2511-2537,
2554-2585,2587-2618`). `STRTLIN` emits the four-digit PC. `OUTLIN` writes a
five-character decimal line field: `OUT10` leaves the ten-thousands position
blank below 10000, while its remaining four positions retain leading zeroes.
It copies the original source line only on the first object row. Continuation
rows retain the listing columns and omit repeated source text. The 16-byte DB
and 10-byte DW fixture verifies seven-byte line breaks, continuation spacing,
all row addresses and byte continuity, the next label at `013DH`, long source
text, and exact CRLF output. Expected rows include `0123 01 02 03 04 05 06 07
 0002 BYTES: DB ...`, `     08 09 0A 0B 0C 0D 0E `, `     0F 10 `,
`0133 34 12 78 56 BC 9A F0  0003 WORDS: DW ...`, `     DE 57 13 ` and
`013D AA                    0004 NEXT: DB 0AAH`. A separate CRLF two-pass
fixture includes blank lines, tab-indented and full-line comments, and source
lines 9, 10, 99 and 100. It checks their exact PRN rows, raw comment text,
source columns and numbering transitions. The existing errors-only listing
still checks missing JP, JPE and LOOP targets while preserving HEX output. The
full parent guest from `git show 835aa61480e252e07a10df8eeb3df4bb398c3781`
fails the updated unresolved-near listing assertion. Host extraction does not
establish ASM.COM execution, link fit or guest stack fit.

The additional HEX boundary fixture feeds CRLF source through both guest passes. A 26-byte record crosses from `DB "ABCDEFGHIJKLMNOPQRSTUVWXY"` into the following `DB "Z!"`; it is followed by a partial record, then discontinuities from `DS` and `PUT`. Exact records and checksums are `:1A0100004142434445464748494A4B4C4D4E4F505152535455565758595A06`, `:03011A0021AABB5C`, `:01011F00CC13` and `:01030000DD1F`. The fixture confirms that `ORG` moves the logical PC while output continues at the prior HEX address, `DS` advances both, and `PUT` relocates output only. It checks CRLF after every data and type-00 record and the trailing Ctrl-Z. In pinned `ASM.ASM:2863-2921`, the HEX buffer count begins at -5, reaches zero after count/address/type, and flushes at 26 data bytes; `DORG`, `DDS` and `DPUT` are at 2492-2508. The test executes extracted guest source on the host, not ASM.COM. Linking and runtime stack remain open.

#### ASM 8087 evidence and limits

The pinned `ASM.ASM` has 70 8087 table descriptors (lines 3523-3720).
`audit/verify.pl` finds 69 guest lookup spellings and records `FOP` as an
intentional rejection. A lookup hit alone does not establish parsing or bytes.
The guest dispatches the 8087 groups from `dispatch` in `asm/src/main.and`.
`tools/test-asm-driver-host.sh` runs those guest functions in a host harness
with embedded CRLF source cases. It checks exact host-captured bytes and
locations for fixed operations, stack-register operations, real arithmetic,
integer-memory operations, real-memory operations, comparisons, control
operations and the nine memory-only operations. Its fixture checks `WAIT`
as `9B`, `FNWAIT` as invalid, and `FN` spellings without the usual `9B`
prefix. `FNOP` is the exception: both the source route (`ASM.ASM:1348-1364`)
and guest test produce `9B D9 D0`; `FOP` is rejected by the reference and
guest. The integer-memory fixture checks `FILD L [1234H]` as `9B DF /5`
and `FISTP L [BP]` as `9B DF /7` (the ModR/M byte follows the addressing
mode); these are distinct from real S/L/T formats.

The [reference parser](https://github.com/microsoft/MS-DOS/blob/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source/ASM.ASM#L1292-L1331)
reads `F`, skips an optional `N`, then uses the next letter to select a group
in `NDPTAB` (`ASM.ASM:3866-3894`). It compares the remaining characters with
the group's `DM` strings. For a no-wait spelling, replace the initial `F`
with `FN` and keep the group letter and suffix. For example, `FN` + `F` +
`"ree"` gives `FNFREE`, and `FN` + `X` + `"ch"` gives `FNXCH`. The `N`
suppresses the usual `9B` (`ASM.ASM:1366-1372`).

These reference spellings have no entry in the [guest lookup](asm/src/main.and).
The last column shows where the guest accepts a different spelling.

| `ASM.ASM` line | Group + literal `DM` suffix | Reference | Guest |
| --- | --- | --- | --- |
| 3552 | `C` + `"ompp"` | `FNCOMPP` | `FNCOMPP` |
| 3554 | `C` + `"lex"` | `FNCLEX` | `FNCLEX`, `FNFCLEX` |
| 3579 | `F` + `"ree"` | `FNFREE` | `FNFREE` |
| 3613 | `L` + `"d"` | `FNLD` | `FNLD`, `FNFLD` |
| 3629 | `L` + `"dcw"` | `FNLDCW` | `FNLDCW` |
| 3631 | `L` + `"denv"` | `FNLDENV` | `FNLDENV` |
| 3648 | `N` + `"op"` | `FNNOP` | `FNNOP` |
| 3664 | `R` + `"stor"` | `FNRSTOR` | `FNRSTOR` |
| 3669 | `S` + `"t"` | `FNST` | `FNST`, `FNFST` |
| 3671 | `S` + `"tp"` | `FNSTP` | `FNSTP`, `FNFSTP` |
| 3696 | `T` + `"st"` | `FNTST` | `FNTST`, `FNFTST` |
| 3706 | `X` + `"ch"` | `FNXCH` | `FNXCH` |

The [host driver](tools/test-asm-driver-host.sh) uses the guest spellings
in `mnemonic_id`. `FNNOP` takes the `N` group above. `FNOP`
takes the `O` group plus `"p"` and the special handling at
`ASM.ASM:3641-3649,1348-1359`.

`FFREE` and `FNFREE` require a register. Bare `ST` means `ST(0)`
(`ASM.ASM:931-957,3577-3580`). `FXCH` and `FNXCH` have `ONEREG` without
`NEEDOP`. With no operand the reference keeps the descriptor's `C9h`,
which selects `ST(1)` (`ASM.ASM:3704-3707,1428-1446`). The guest accepts
operandless `FXCH` and `FNXCH`, emitting `9B D9 C9` and `D9 C9`, and accepts
`FNFREE ST(n)`. The host fixture checks those forms, explicit register
forms, all ten no-wait table spellings, and the existing legacy aliases in
both passes with exact locations and bytes. The pinned source composes
`FN` + the group letter + the literal `DM` suffix (for example `FN` + `X` +
`"ch"` is `FNXCH`); the lookup now follows that spelling without removing
`FNFCLEX`, `FNFLD`, `FNFST`, `FNFSTP` or `FNFTST`. Invalid suffix near misses,
missing operands and out-of-range registers remain covered. The source-line
host fixture also checks omitted operands for FADD, FMUL, FSUB, FSUBR, FDIV,
FDIVR, FCOM and FCOMP. Their default encodings use ST(1); subtraction and
division follow the reference's reverse-direction bit. The corresponding
no-wait spellings omit 9B. Pop forms still require explicit valid operands.

The reference rejects `FLD W [SI]` and `FSTP W [BX]`. `FLD` and `FSTP`
share their register and memory descriptors (`ASM.ASM:3613-3614,3671-3672`).
Both set `REAL+EXTENDED` (`28h+10h`, lines 53-59). Lines 3538-3542 describe
`FBLD` and `FBSTP` in the `B` group.

[GETFORMAT](https://github.com/microsoft/MS-DOS/blob/2d04cacc5322951f187bb17e017c12920ac8ebe2/v1.25/source/ASM.ASM#L1465-L1503)
masks the descriptor with `F9h`, shifts right once and masks with `0Ch`.
That gives 12 for both `FLD` (`F9h`) and `FSTP` (`FFh`). It then ORs in
`FLAG - 1` (`ASM.ASM:747-748`). Each cell gives the decimal `FORMATTAB`
index and its value. `80h` sends the operand to `BADFLAG`.

| Real memory operand | W | S | L | T |
| --- | --- | --- | --- | --- |
| `FLD`, `FSTP` | 12: `80h` | 13: `0` | 14: `4` | 15: `2Bh` |
| `FST` (`ASM.ASM:3669-3670`) | 4: `80h` | 5: `0` | 6: `4` | 7: `80h` |

The [guest](asm/src/main.and) rejects W for real `FLD` and `FSTP` with the
reference's message, `Missing or illegal operand size flag`. The same message
covers a missing flag and every other size the 8087 instruction does not allow.
`FILD W` and `FISTP W` remain valid. Operations with one memory format, such as
`FLDCW` and `FBLD`, ignore a size flag, as `MEMOP` does.
[compare-asm](tools/ref125/compare-asm.sh) assembles the same sources with the
original, built from `ASM.ASM`, and with the guest, and compares the order of
the messages. It treats the guest's `Invalid operands` as the reference's
`Invalid operand`. The [host fixture](tools/test-asm-driver-host.sh) checks the
rejects and the encoded bytes in both passes.

For `POP`, pinned `ASM.ASM:2248-2262` dispatches memory operands to `PMEM`, 16-bit registers to `PXREG`, and segment registers through `PACKREG`; its `GETOP` permits B/W flags because `MAXFLG` is 1. The guest host driver checks direct memory, indexed displacement, BP+0, all eight word registers, ES/CS/SS/DS, and B/W-flagged memory in both CRLF passes. Exact bytes are `8F 06 34 12`, `8F 47 04`, `8F 46 00`, `58`-`5F`, `07 0F 17 1F`, and `8F 07` for each B/W `[BX]`; locations end at `051A`. `POP AL` and bare `POP 1234H` each report one error per pass and emit no bytes. Comparison exposed two guest differences: bare constants had been accepted as direct memory, and B/W flags were treated as address expressions. `do_pop` now rejects constants and consumes the reference flags before parsing the operand. `POP CS` is included because the pinned segment-register path accepts SREG without excluding CS. This is host evidence, not ASM.COM execution.

PUSH coverage compares `do_push` with the pinned `GRP2` path in
`ASM.ASM:1700-1713` and `PUTADD` at 1663-1692. Both-pass CRLF checks cover
all eight word registers and ES/CS/SS/DS, direct memory, `[BX+4]`, `[BP]`,
and B/W-flagged `[BX]`. Exact memory bytes are `FF 36 34 12`, `FF 77 04`,
`FF 76 00`, and `FF 37` for either flag. Bare constant `PUSH 1234H` and
`PUSH AL` each report `Invalid operands` and emit no bytes. The fix consumes
B/W flags before parsing the memory operand and prevents a bare constant from
being encoded as direct memory. Linking and guest COM execution remain open.

The source-line branch checks now compare `DEFBYT` range behavior at
ASM.ASM:2407-2430. Forward targets at +127, +128, +255 and +256 retain their
low displacement byte; only +127 is accepted. Backward cases cover -128,
-129, -256 and -257. Resolved forward symbols use the pinned
`Value out of range (forward)` diagnostic, while known targets use
`Value out of range`. The unresolved JP/JPE/LOOP cases still emit zero
placeholders with `Undefined label`. Exact Y listing rows are checked for
both kinds of range failures. This is host evidence only, not ASM.COM
execution.

Other operand forms not covered by a host assertion remain unverified, even
where a mnemonic lookup exists. The host test does not run `ASM.COM` or
prove equivalence of the complete guest path.

`load_source` rejects input when `SRC_LEN >= 28671`, and `add_sym` returns
silently at 512 symbols. These
are source limits, not linked-image measurements. The declared buffers and
other mutable statics are BSS/storage estimates, not COM file bytes.
`tools/check-asm-footprint.sh` without `--linked` emits current DOS C and
reports recognized source statics, but does not establish a Watcom link.
Its `--linked` mode checks the actual file against the 28,672-byte on-disk
cap and parses a supplied WLINK map for PSP origin, DGROUP segment bounds,
BSS placement and static distance to SP=FFFEh. The historical local pair
(ASM.COM 19,844 bytes and ASM.map dated 2026-12-24) is not a fresh link and
is not evidence for the current source. See [the fresh link](#arithmetic-checks-and-utility-size) below and
[the guest comparison](tools/ref125/compare-asm.sh). The map check does
not measure dynamic stack use. The repeatable
host regression covers the exact file cap, overflow, malformed and truncated
maps, overlap, wrong origin and BSS crossing the stack start. C01 remains
open in the [source audit](audit/gaps.md); it concerns COMMAND's transient
region, not ASM, and this host harness does not exercise that guest path.

[The TRANS host test](tools/test-trans-directives-host.sh) runs the guest
translation loop with in-memory input and output. It checks quoted delimiters,
`ENDIF`, partial opcode matches and diagnostics after a bad opcode character.
The translation buffers now live in a local struct. The linker map therefore
shows less BSS, but the buffers still take space on the COM stack.

`EDLIN` is an additional AndLang editor. [test-editor.sh](tools/test-editor.sh)
checks edits and backups, a 254-character insert, exact-limit loads, and
rejection of oversized files and a short cluster chain. A failed `T` keeps
the previous text and save target. Successful transfers replace unsaved
edits without confirmation. Test existing `.BAK` collisions and replacements
that fill the buffer before relying on them.

[The range parser test](tools/test-editor-range-host.sh) checks command
offsets, malformed ranges and 16-bit decimal wrap. In the guest, `65538`
selects line 2. A reversed delete such as `4-2D` now reports `End of file`
before subtracting the endpoints. The previous subtraction could wrap and
corrupt the line table.

#### Arithmetic checks and utility size

[The size report](tools/size-report.sh) measures COM file bytes. For this
change the budgets are the sizes at `5090443`. EDLIN must also fit the
[existing nine-cluster fixture](tools/tests/inject-edlin.sh) of 9,216 bytes.

| Program | Before | With all arithmetic checks enabled | Shipped |
| --- | ---: | ---: | ---: |
| TRANS | 8,266 | 8,864 | 8,262 |
| EDLIN | 9,196 | 10,656 | 9,180 |

To reproduce the middle column, in a disposable checkout remove the lines
matching `^[[:space:]]*@unchecked$` from `trans/src/main.and` and
`edlin/src/main.and` and run `bash trans/build.sh` and `bash edlin/build.sh`.
This leaves explicit wrapping operations in place. The remaining annotations
save space in bounded calculations. They do not disable array bounds checks.
Neither utility stays resident after exit.

[ASM](asm/src/main.and) went from 27,936 bytes to 27,920. Removing all 72
remaining `@unchecked` lines in a scratch checkout and running
`bash asm/build.sh` produces a 31,262-byte COM. The [footprint check](tools/check-asm-footprint.sh)
rejects it at the existing 28,672-byte cap. The annotations retain compact
arithmetic in expression parsing, instruction encoding, record output and
fixed-buffer scans. Explicit wrapping covers multiplication, location counters
and relative displacements. [Branch tests](tools/test-asm-branches-host.sh)
and the [driver](tools/test-asm-driver-host.sh) exercise rollover at FFFFh.

The parser constructs an operand locally and copies it into shared snapshots.
Passing the record by value at memory-encoding call sites grew the image to
28,682 bytes. The shipped layout leaves 23,798 bytes between BSS and the
initial stack pointer. This is a static gap, not a stack high-water measurement.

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

### LEA, LDS and LES operands

The pinned SCP `ASM.ASM` GETOP/GETOP2 parser distinguishes memory operands
from immediate values, and GRP6 accepts a 16-bit register destination with a
memory source (ASM.ASM:391-478, 1860). Its lookup table routes LEA, LDS and
LES to GRP6 (3261-3272, 3740-3755). The guest had also treated an unbracketed
constant as a direct address, so `LDS AX, 1234H` emitted bytes instead of an
operand diagnostic. The guest now rejects that form and accepts the original
B/W size flag before the destination.
`test-asm-driver-host.sh` checks both passes with CRLF source, exact bytes and
addresses for direct, indexed, BP-based and signed-displacement operands,
including -128, +127 and +128, and forward/backward direct-address symbol
fixups. It checks that byte-register destinations, register sources, and
memory destinations report invalid operands without emitted bytes. The test
executes extracted guest functions on the host; guest COM execution remains
unverified.

### XCHG operand order and classes

The pinned ASM table routes XCHG to GRP3 with base opcode 86H (ASM.ASM:3505-3513). GRP3 accepts two operands and sends matching byte or word registers through RR/RR1 (291-315, 168-178). For non-AX register pairs, the first operand occupies ModR/M reg and the second occupies r/m. For example, `XCHG BX,CX` emits `87 D9` and the reverse emits `87 CB`. If either word register is AX, both source orders use the 90H+reg accumulator encoding; for example, both `XCHG AX,BX` and `XCHG BX,AX` emit `93`. Its memory path emits the same 86H/87H register-memory form regardless of operand order, while bare constants, segment registers, mixed widths and memory-memory pairs are errors.

The guest emitted ModR/M forms for AX pairs, reversed the non-AX register field order, and did not consume B/W flags before parsing its operands. `do_xchg` now emits the 90H+reg accumulator form in either AX operand order, uses the pinned first-reg/second-r/m ModR/M order for other register pairs, and consumes the accepted size flag. The two-pass CRLF driver checks `XCHG AX,BX` and its reverse (`93`), `XCHG AX,AX` (`90`), non-AX ModR/M order (`87 D9` and `87 CB`), byte-register order (`86 C1` and `86 C8`), both direct-memory orders, BP zero displacement, indexed addressing, B/W flags, and six invalid operand pairs with exact diagnostics and locations. The host harness exercises extracted guest code; linking and ASM.COM execution remain open.

### TEST operand forms

The pinned mnemonic table routes TEST to GRP20 with base opcode 84H (ASM.ASM:3490-3495). GRP20 uses MROPS for register/register and register/memory forms, then IMMED/AIMM for immediate operands (1986-1999). The accumulator-immediate encodings are A8 for AL and A9 for AX; other register and memory immediate forms use F6/F7 group /0. Memory defaults to word width; the B/W flag chooses byte or word. Register width governs register forms, and a conflicting flag is invalid. Both memory/register operand orders are accepted, with the register in ModR/M reg and memory in r/m. Undefined immediate symbols retain zero-filled output bytes and report `Undefined label`.

The full two-pass CRLF source driver checks register order, both memory/register operand orders, AL/AX immediate forms, non-accumulator register immediates, byte and default-word memory immediates, B/W sizes, direct, indexed and BP displacements, exact bytes and source locations. It rejects mixed-width registers, a contradictory B/W register flag, segment registers and memory/memory operands. An unresolved immediate is checked for its zero word, output location and exact diagnostic. The parent handler fails this fixture with five operand errors and stops at 0C19H rather than 0C27H. These are host assertions over extracted guest code; linking and ASM.COM execution remain open.

Undefined-symbol expressions now clear the complete immediate or effective
address, including literal addends, while a defined forward symbol retains
its addend and the 16-bit displacement selected in pass 1. The two-pass CRLF
driver checks `MOV AX,MISSING+3`, `MOV AL,1+MISSING`, direct and indexed
memory addends, memory destinations with defined immediates and unresolved
immediates, ALU and TEST immediates, resolved-symbol controls, exact bytes,
instruction locations and one `Undefined label` diagnostic per erroneous
line. This follows pinned `ASM.ASM` `GETVAL` (473-529), `PUTWOR`/`PUTBYT`
(1607-1660), `PUTADD` (1674 onward), and `FIXUP` (2391-2411), where an
undefined fixup clears AX after adding the constant. It is host evidence;
linking, stack fit and guest COM execution remain open.

### ALU immediate forms

The pinned mnemonic table routes `ADD`, `ADC`, `CMP`, `SUB`, `SBB` and the `SBC` alias through `GRP7`; `AND`, `OR` and `XOR` use `GRP13`. Their group fields are 0, 2, 7, 5, 3, 3, 4, 1 and 6 respectively (`ASM.ASM:1527-1560,1866-1883,1977-1997,2985-2992,3013-3014,3426-3433,3507-3508`). In GRP7, a resolved literal from -128 through 127 uses opcode 83H and one signed immediate byte for non-accumulator word registers and word memory; AL/AX keep their accumulator opcodes. Forward symbols and literals outside that range retain 81H and a word. GRP13 does not use 83H. The host driver checks accumulator AL/AX encodings for all nine operations, signed word-register and memory boundaries, byte-width forms, small forward-symbol word immediates, and GRP13 controls. It rejects immediate destinations and memory immediates without an explicit B/W width. Tests run both passes over CRLF input and compare emitted bytes and final locations. These assertions run extracted guest code on the host; linking, stack fit and ASM.COM execution remain open.

The `INB`, `INW`, `OUTB` and `OUTW` aliases follow the pinned `GRP4` route
and `PUTBYT` (`ASM.ASM:1779-1800,1617-1660`). Immediate ports accept the
same signed byte range, -256 through 255. Known 256, 257 and -257 report
`Value out of range` and leave only their E4/E5 opcode. A forward value
resolving to 257 keeps its low byte and reports `Value out of range
(forward)` in pass two. An unresolved `MISSING+3` emits zero and reports
`Undefined label`, because `FIXUP` clears the unresolved addend
(`ASM.ASM:2391-2430`). DX ports emit EC/ED/EE/EF for the four aliases.
Invalid register and memory operands report `Invalid operands` with no bytes.
The real two-pass CRLF host fixture checks these diagnostics, exact bytes,
source locations and the following `NEXT` label at 02CBH. This compares
extracted guest source; it does not execute ASM.COM or establish linking or
runtime stack fit.
Byte ALU and TEST immediates use the reference `PUTBYT` path as well. GRP7
and GRP13 reach `FINIMM`/`PUTBJ`, while GRP20 reaches `AIMM`; both route byte
values through `PUTBYT` (`ASM.ASM:1538-1551,1617-1660,1866-1883,1977-1997,
2227-2234`). Known values outside -256..255 jump to `ERROR` before the
immediate is appended, preserving opcode and ModR/M/displacement bytes and
ending that line. A forward value outside the range keeps its low byte and
reports `Value out of range (forward)`; `FIXUP` clears an unresolved field
and literal addend (`2391-2430`). The guest now applies this behavior to byte
register, accumulator and indexed-memory ALU/TEST immediates. The two-pass
CRLF fixture checks -256, 255, 256, -257, two forward 257 references,
unresolved `MISSING+3`, labels after known-range errors, exact source
locations and diagnostics. Word ALU and TEST immediates remain two-byte
controls. The fixture's complete output is `04 00 80 C3 00 80 47 04 00 04
01 A8 00 F6 47 04 00 F6 07 01 A8 00 05 00 01 80 07 FF A9 00 01 F7 07 00
01 04 00 A8 FF`; its 19 listing addresses run from `0D00H` through `0D25H`,
and final LC is `0D27H`. These are host-extracted source checks; linking, stack fit and
ASM.COM execution remain open.

The non-immediate ALU comparison follows `MROPS`/`RR` at pinned
`ASM.ASM:259-375`. The first operand is the destination: for register pairs,
the reference puts it in ModR/M `reg`, the second operand in `r/m`, and uses
the register-destination opcode direction (`+2` for byte, `+3` for word).
The guest had emitted the opposite direction and reversed fields, so
`ADD AL,BL` encoded as `00 C8` rather than `02 C3`. `do_alu` now emits the
reference direction and field order. The two-pass CRLF fixture checks both
widths for all nine operations, reversed register order, both memory/register
directions, BP and indexed displacements, exact bytes and each source-line
address. Expected bytes are `02 C3 03 D9 12 C3 13 D9 2A C3 2B D9 1A C3 1B

D9 1A C3 1B D9 22 C3 23 D9 0A C3 0B D9 32 C3 33 D9 3A C3 3B D9 02 D8 03
CB 02 07 00 07 13 4E 04 29 56 04 03 40 04 29 4A 80`, at `0740H` through
`0775H`; the final location is `0778H`. This check does not establish linked
size, stack fit or ASM.COM execution.

The same driver rejects immediate destinations, memory/immediate forms without
a width flag, mixed byte/word registers, memory-to-memory and segment-register
pairs. Both passes check the unchanged `0780H` location, zero emitted bytes,
and five exact `Invalid operands` CRLF diagnostics. Running the new positive
fixture against parent `299c53f` failed at the byte assertion (`00 D8` versus
`02 C3` for `ADD AL,BL`), while the corrected guest passes.

### ESC selector and operand classes

The pinned `ASM.ASM` GRP19 handler at lines 2178-2233 requires operand one to be
an immediate with no unresolved label (`DLABEL` must be zero) and a value in
0..63. It emits `D8h | selector>>3` before parsing operand two. Operand two may
be a memory form or a resolved immediate in 0..7. A register operand is not
accepted. Unresolved selector or second-immediate expressions use the undefined
symbol diagnostic; out-of-range values use `Value out of range`; non-immediate,
non-memory operand classes use `Invalid operands`. The guest emits the opcode
before operand two and now avoids reporting the same unresolved expression twice.

The two-pass CRLF driver checks selectors 0 and 63, immediate fields 0 and 7,
valid earlier EQU symbols, forward and missing selectors, missing second
immediates, register rejection, 64 and -1/8 bounds, indexed and BP-relative
memory, a forward indexed displacement, retained bytes, next-label locations,
and exact diagnostics. The original valid fixture emits `D8 C0 DF FF D9 40 04
DA 4E 04 D8 88 0E 02 00`, with locations `0200H 0202H 0204H 0207H 020AH
020EH` and final LC `020FH`. The new missing-selector and missing-immediate
cases each report one undefined-symbol diagnostic in each pass; forward selector
and immediate labels each report one diagnostic on their own source line in
both passes. Host extraction does not establish linking, runtime stack fit or
ASM.COM execution.

## EQU symbol resolution

The guest assembler accepts bare and colon-prefixed `EQU` forms only when every
symbol dependency was defined earlier in pass 1. Forward and missing dependencies
are rejected in pass 1; pass 2 does not backfill an EQU value. Duplicate names
retain the first definition. `tools/test-asm-driver-host.sh` checks both CRLF
passes, exact symbol values, emitted bytes and diagnostics, including those cases.
This is host-extracted source evidence, not a guest COM run.


### Forward arithmetic in ASM expressions

The guest follows the pinned `EXPRESSION`/`TERM`/`FACTOR` restriction for
unresolved names: `1-FWD`, `FWD*2`, `FWD/2` and `FWD+ALT` produce the exact
`Syntax error` diagnostic rather than combining unresolved terms. `FWD-1`
and `FWD+2*3` remain supported, as do already-resolved names and separate
forward expressions in comma operands. The CRLF source-line host driver runs
these cases through both passes and checks emitted bytes, diagnostics and
source addresses. Reference: `ASM.ASM:525-627,673-680`. This does not run
ASM.COM; linking and runtime stack fit remain open.


### DB and DM byte-range recovery

`PUTBYT` in the pinned ASM 2.44 distinguishes defined values from deferred
fixups. With `DLABEL` zero, an out-of-range byte jumps through `ERROR` to
`ENDLIN` before `PUTBW` and `OBJBT`: it emits no byte and ends that source
line. For a forward `DLABEL`, the fixup path stores the low byte and continues,
then reports `Value out of range (forward)` in pass two. `GRP23` marks the
final DM value before this path. The guest now follows both routes. Two-pass
CRLF checks cover valid -256, -1, 0 and 255 boundaries; known
`DB 17,256,34` retains only `11` and stops; forward DB and DM cases retain the
low byte and continue; and DM's marker is applied before forward addition.
They assert exact bytes, diagnostics, locations and following labels.
Unresolved fields remain zero. This is host-extracted guest-source evidence,
not ASM.COM execution.


### SEG segment-prefix operands

The pinned `ASM.ASM` GRP21 path calls `GETOP`, requires operand class
`SREG`, and packs the register number onto `26H` (`ASM.ASM:2235-2247`).
`GETOP` accepts the ordinary B/W flags before an operand because ASMLIN sets
`MAXFLG=1` (`ASM.ASM:391-478,1226-1238`). The guest now uses its size-aware
single-operand parser for SEG, so `SEG B CS` and `SEG W,SS` emit the same
prefixes as unqualified forms. It also reports a missing operand rather than
silently emitting nothing. The two-pass CRLF driver checks ES/CS/SS/DS bytes
`26 2E 36 3E`, both flag spellings, an extra operand's retained first prefix,
invalid general-register, constant and memory operands, exact diagnostics,
retained output, and a following label. This is host execution of extracted
guest source; it does not establish linking, stack fit or ASM.COM execution.


The two-pass CRLF source-line driver now asserts the full PRN rows and HEX
record for `EQU`, `ORG`, `PUT`, `DS` and label-only source lines. In the pinned
`ASM.ASM`, pass two calls `STRTLIN` before `OUTLIN` and before dispatching
`DORG`, `DDS` or `DPUT` (`EMARK`/`SPCFUN`/`DORG`/`DDS`/`DPUT`, lines
2443-2508). The address column is therefore the logical PC at line start for
all five cases: `ORG` prints its old PC and changes the next line, `PUT` and
`DS` print the current PC, and a label-only line prints its label value. `DS`
advances both PCs; the fixture checks a byte after `PUT 300H` and `DS 2` at
HEX address `0302H`, record `:01030200AA50`. The test also checks decimal
line fields, spaces, source text and CRLF exactly. This confirms the existing
guest behavior; no production change was needed. Host extraction does not
establish ASM.COM linking, runtime stack fit or guest execution.


The PRN Y route now matches the pinned `EMARK`/`OUTLIN`/`REPERR` ordering
(`ASM.ASM:2438-2470,2596-2616,2810-2840`). A late error can be discovered
only after a seven-byte listing row has already flushed. The guest suppresses
the first pass-two listing for an erroneous DB, DW or DM line, then replays
only that data line through the listing formatter after its error is known.
Replay does not call DOS or write object bytes. This preserves the entire first
row and all continuation rows once, with `REPERR` after the source listing.
The two-pass CRLF driver asserts DB errors after 7 and 14 emitted bytes, a
labeled DW undefined-symbol error after 14 bytes, and a labeled DM forward
range error after 14 bytes. Each capture includes the exact Y diagnostic and
complete listing rows. The DW and DM fixtures include a following JPE and
assert its emitted bytes and the next label data. Normal PRN and HEX captures
remain checked; the complete parent guest fails with the first seven-byte
row absent. This is extracted host-source evidence, not ASM.COM execution.
Linking and runtime stack fit remain open.

### ASM final error count and output routes

Pinned SCP `FINI` at `ASM.ASM:2646-2657` enables console output, calls
`PRTCNT`, and reports `ERRCNT` with the `ERCNTM` label. `OUT10` at
`ASM.ASM:2554-2585` prints five columns: the ten-thousands column is a space
below 10,000 and the remaining four are zero-filled. `LIST` at
`ASM.ASM:2587-2618` independently routes each byte to console, printer and
listing file according to `LSTDEV`; `REPERR` at `ASM.ASM:2810-2840` writes
`***** ERROR:  ` and the selected error-table message before CRLF. The guest
now emits the final count as `\r\n\r\nError Count = ` plus the five-column
count and CRLF on both pass-one error exits and completed pass two. Console
is always selected for the summary, with the normal PRN-file and printer
routes retained. The source-line host driver exercises CRLF input in both
passes. Its separate output-boundary harness seeds the production formatter
with zero, one and two errors and captures the exact console, PRN-file and
printer bytes. This validates the formatter and output dispatch in the host
harness; ASM.COM
linking, runtime stack fit and execution remain open.

The same harness now drives the production PRN byte writer with 127, 128 and
129 bytes. It checks each emitted byte and confirms one successful FCB call
per byte because the guest sets the FCB record size to one. Suppressed output
produces no FCB, console or printer writes. The reference's separate 128-byte
listing buffer flush is not modeled as a DOS device-level record in this host
test; DOS sector and FCB behavior remain unverified.

The parent source was extracted in full with `git show` to an external scratch
file (4,404 lines, SHA-256
`9aa4cfc2e536550df5371ee52648e08dd2a406143f08f3bb500e53336e8f9541`). It has
no final-count routine; its pass-one and pass-two exits print only
`Assembly errors` or `Assembly complete`. Running the updated host test with
that exact source failed to compile at the summary assertions because
`report_error_count` was undefined. This confirms the prior missing summary
path, not a captured DOS executable output comparison.


### ASM output finalization

`tools/test-asm-prn-finalization-host.sh` extracts `final_count_char`,
`report_error_count`, `write_eof` and the output-finalization statements from
the production guest before compiling the harness. DOS calls and output sinks
are the only stubs. With PRN set to a file, the captured summary follows the
HEX Ctrl-Z and precedes PRN close. The test confirms the final PRN bytes are
CR/LF, not Ctrl-Z, and rejects writes after close. The pass-one error path
returns before output FCB creation, so it does not assume that either output
was opened.

The pinned reference `ASM.ASM:2646-2717` writes the error, symbol-size and
free-space summary through `LIST` before finishing HEX output; it writes Ctrl-Z
to HEX, closes HEX, emits any symbol table, then writes Ctrl-Z to the PRN file,
flushes and closes it. The guest writes its error-count summary before HEX termination, then emits
HEX Ctrl-Z and closes HEX before appending PRN Ctrl-Z and closing PRN. On
ordinary pass-two assembly errors, both completed output files remain in place
and the guest reports `Assembly errors`. A detected output-write failure keeps
the separate `File write error` status and deletes the outputs that were
opened. Suppressed and device routes are not closed or deleted. The host
finalization harness checks an injected nonzero pass-two error count, event
ordering, retained ordinary-error outputs, no FCB calls after close, the
write-failure cleanup/status branch, and the pass-one no-create path. The
source-line driver separately checks explicit pass-two diagnostics and HEX
bytes. DOS FCB record padding, linking, runtime stack fit and ASM.COM execution
remain unverified.


### ASM output finalization

Guest ASM finalization follows the pinned SCP ASM 2.44 `FINI` sequence
(`ASM.ASM:2646-2717`): print the error-count summary, write the ten-zero HEX
record and its Ctrl-Z, close HEX, append one Ctrl-Z to an opened PRN file, then
close PRN. Console and printer routes receive no file marker, and suppressed
HEX/PRN outputs are neither written nor closed. Pass-one errors return before
output files are created. `tools/test-asm-prn-finalization-host.sh` extracts
the guest finalization statements and asserts that ordering, exactly one PRN
marker, file-only termination, non-file/suppressed routes, output retention
for a nonzero pass-two count, the separate I/O-error cleanup/message branch,
no file operations after ordinary close and the pass-one no-create path. The
complete parent guest source from `c37032cf` fails this retention assertion
(exit 19). The source-line host driver separately checks explicit pass-two
error fixtures. This is host-extracted source evidence, not ASM.COM execution;
linking and runtime stack fit remain open.


### ASM output finalization

The guest now treats a nonzero result from either output FCB close as an output
failure, just as it does a nonzero sequential-write result. It closes the HEX
file after the type-00 terminator and Ctrl-Z, then writes the PRN Ctrl-Z and
closes PRN. Only after both closes does a failed output path delete the created
HEX and PRN files and print `Error writing output`; ordinary pass-two assembly
errors still close and retain both files, then print `Assembly errors`.

The pinned SCP source writes the HEX terminator and closes HEX at
`ASM.ASM:2669-2685`; it writes the listing Ctrl-Z, flushes PRN and closes it at
`2704-2714`. `WRTHEX` and `FLUSHBUF` use sequential FCB write at `2924-2955`.
The DOS 1.25 `CLOSE` service returns AL=0 on success and AL=FFh on its
`BADCLOSE` path (`MSDOS.ASM:1013-1101`); sequential write returns the recorded
`DSKERR` status (`1401-1450`). The host finalization harness extracts the
production finalizer and write routines, injects HEX and PRN write failures and
HEX and PRN close failures independently, and checks both close calls precede
any delete, the output-error diagnostic, successful completion, and retained
output for ordinary assembly errors. It does not execute ASM.COM or perform
real DOS file I/O.


### ASM production-main host harness

`tools/test-asm-main-host.sh` extracts production ASM `main`, the kernel parser,
`find_file`/`fcb_open`, FAT12 allocation, `write_fat`, `read_fat`/`load_fat`,
`fcb_close` and the sequential FCB read/write engines into its host harness.
Directory metadata, synthetic sector I/O and output/device endpoints are
adapters. The success case checks exact HEX `:020100000102FA\r\n:0000000000\r\n`
plus Ctrl-Z, exact PRN summary bytes, the completion summary, two creates and
three closes. Synthetic root-directory sector 4 persists both output entries;
production close writes the data, both FAT copies at sectors 10 and 11, then the
directory metadata. The test confirms packed source/output entries in both FAT
copies, independent output chains 3 and 4, directory sizes 31 and 155, and all
31 HEX and 155 PRN bytes against their independent output captures. It clears
the FAT image, FCB staging, sector buffer and DTA before reopening; production
`load_fat` reloads from sector 10 and kernel FCB reads match both output byte
streams, including PRN's complete 128-byte record and partial final record.
Ten sector writes are observed across data, FAT and directory updates. The
fragmented source chain remains 2 -> 5 -> 7 -> FFFh and its 1,052 input bytes
remain unchanged. The second input fixture splits CRLF at offsets 127/128,
checks zero-filled DTA bytes and cursor state, and places Ctrl-Z before ignored
source. It asserts exact HEX `:0101000001FD\r\n:0000000000\r\n` plus Ctrl-Z.
The injected read failure and X/Y/P/Z, wildcard, missing-file and wrong-
extension checks remain. The late disk-full case keeps source FAT entries
2 -> 5 -> 7, leaves 3, 4, 6 and 8-15 free, and reserves 16 and up. Both
output chains grow before the first HEX write returns status 1. A snapshot
before cleanup asserts HEX `3 -> 9 -> 12 -> FFFh` and PRN
`4 -> 6 -> 8 -> 10 -> 11 -> 13 -> 14 -> 15 -> FFFh`, plus unchanged source
and unrelated packed entries in both FAT mirrors. The guest reports
`Error writing output` once, issues no later output writes, closes both output
FCBs before either cleanup delete, and issues no pre-failure deletes. The AH=13
adapter calls extracted production `fcb_delete`, `fcb_search`, `load_fat` and
`write_fat` against synthetic in-memory sectors. Both output directory entries
are marked `E5h`; every allocated output cluster is free in both FAT mirrors.
After cache clearing, production open rejects both removed outputs, while
production FCB open/read rereads and compares all 935 source bytes. The source
chain `2 -> 5 -> 7 -> FFFh` remains unchanged. This matches the deletion and
chain release paths in pinned `MSDOS.ASM:704-742,2452-2474`; it is synthetic
I/O evidence, not ASM.COM execution, physical DOS deletion, a fresh link or
runtime stack-fit evidence.




The production-main harness calls the extracted guest AH=29h parser for `*`,
`?` and `NAME.*`. It checks question-mark expansion and ambiguity return,
then passes `TEST*.ASM` through `main` against a synthetic directory with
`TEST.ASM` in slot 1 and `TEST1234.ASM` in slot 2. The actual extracted
`open_ent` copies directory metadata into `OPEN_ENT` and updates FCB metadata,
but does not replace the wildcard name and extension. This matches pinned
`MSDOS.ASM:867-906` (`DOOPEN` writes drive, extent, record size, size, date,
time and cluster fields without rewriting name bytes). The test adapter no
longer copies the matched name. Consequently the source FCB remains
`TEST????.ASM`, `main` reaches one output-create attempt, closes the opened
source, and emits no HEX or PRN bytes. Exact-name `TEST1234.ASM` remains a
separate successful selection case. Empty input and `B:` follow SCP `BEGIN`:
they reach the DOS open boundary with a blank basename and produce `No file`,
without creating HEX or PRN output. The pinned `ASM.ASM:72-108` reads the
source drive from the parsed FCB and calls `OPEN` without a basename precheck;
`MSDOS.ASM:3220-3262` accepts no drive token as no basename, and
`MSDOS.ASM:560-606` describes wildcard matching. The synthetic directory and
sector adapters do not establish physical DOS search behavior. Selector cases
retain the drive and suppression checks. Linking, ASM.COM execution, and
runtime stack fit remain open.


### FCB SEARCH FIRST and SEARCH NEXT

Pinned `MSDOS.ASM:580-628` compares all 11 FCB name bytes, treats each `?` as a one-byte wildcard, skips deleted `E5h` entries, and stops at the zero end marker. `FOUND` filters only hidden and system attributes using `(~ATTRIB & entry.attribute) & 06h`; read-only entries remain searchable. `SRCHFRST` and `SRCHNXT` save the matched directory-entry index in `FILSIZ` and DPB base in `DRVBP` (`MSDOS.ASM:2494-2559`). On a match, `SAVPLCE` writes the drive byte followed by the raw 32-byte directory entry to the DTA; for an extended FCB it prefixes the 7-byte extended-FCB header (`MSDOS.ASM:2503-2530`). Exhaustion marks the saved entry index `FFFFh` and returns `FFh` (`MSDOS.ASM:2529-2533`).

The guest `fcb_search` follows those rules with `fcb_find_first`/`fcb_find_next` wrappers in `src/main.and`; INT 21h dispatch reaches `fcb_search1112`. `tools/test-fcb-search-host.sh` extracts production `device_id`, `fcb_search`, the wrappers, drive selection and AH=11h/AH=12h workhorse before compilation. Two in-memory 512-byte directory sectors check exact and wildcard searches past deleted, hidden and system entries, a read-only match, sector-boundary continuation, saved index/DPB bytes, and the normal 33-byte DTA record. Extended FCB tests check the seven-byte `FFh,0,0,0,0,0,attribute` prefix plus all 33 result bytes. Reserved-device tests use the extracted production lookup for `NUL.TXT`: normal FCB search returns exactly 33 bytes, extended search returns exactly 40, including guards around both destination lengths; both preserve the caller name and extension and record the device cursor. Repeated SEARCH NEXT returns `FFh`, changes the cursor to `FFFFh`, leaves the complete DTA unchanged and performs no directory reads; SEARCH FIRST restarts, while `NUX.TXT` reads the directory and misses. This follows `DEVNAME` name-field matching (`MSDOS.ASM:516-543`), `SRCHFRST`/`SAVPLCE` and `SRCHDEV` (`2494-2552`), and `SRCHNXT`/`KILLSRCH` (`2554-2570`). Invalid normal and extended drive bytes 5 and 11h still return `FFh`, set the saved normal-FCB index to `FFFFh`, and perform no directory reads, following `MOVNAME` (`804-833`). The separate `tools/test-command-dir-host.sh` case checks directory dispatch and drive interleaving. These are extracted-host tests with synthetic media; they do not establish physical-media behavior, fresh linking or runtime stack fit.


### FCB directory matching and OPEN attributes

Pinned `MSDOS.ASM:580-628` compares all 11 FCB name/extension bytes, lets `?` in the requested FCB match one byte, skips deleted `E5h` entries, stops at the first zero end marker, and returns the first name-and-attribute match. `MOVNAME` initializes `ATTRIB` to zero for an ordinary FCB; for an extended FCB it reads the search byte at offset 6 and advances seven bytes to the normal FCB (`MSDOS.ASM:817-833`). `FOUND` computes `(~ATTRIB & entry.attribute) & 06h`; a mismatch in hidden or system bits goes to `NEXTENT` when `CREATING` is zero (`MSDOS.ASM:619-628`). `OPEN` calls `GETFILE` before `DOOPEN` (`MSDOS.ASM:867-870`).

The guest `find_file_matching` applies the same mask. Ordinary `fcb_open` and dirty `fcb_close` search with attributes zero. The AH=0Fh wrapper now reads the extended byte from staged offset 6 and passes it to OPEN; the AH=10h wrapper passes that same byte to CLOSE. Read-only (`01h`) never filters, and a set hidden (`02h`) or system (`04h`) search bit permits entries carrying that bit. CREATE retains its separate replacement-attribute check. CLOSE calls `GETFILE` again rather than retaining a directory slot from OPEN. DOOPEN stores size, time/date, first cluster, last cluster and cluster-position cursors in the FCB, but no directory slot; CLOSE resolves by name and the extended attribute mask.

`tools/test-fcb-open-host.sh` extracts the production AH=0Fh and AH=10h wrappers as well as the parser, matching, OPEN and CLOSE functions. Synthetic 44-byte extended FCBs carry nonzero reserved header bytes; the checks verify those bytes and the search byte survive staging. Exact and wildcard OPEN cases cover masks 0, 2, 4 and 6, hidden/system duplicates, rejection when the mask is zero, and matching an explicitly named hidden file when permitted. Extended dirty CLOSE runs through the production AH=10h dispatch and checks that size metadata reaches the hidden or system directory entry selected by the mask. The ordinary exact/wildcard, deleted/end-marker, missing-name, wrong-extension, blank-name and selector cases remain. A new collision fixture extracts production `device_id` and `open_device`, places a disk `NUL.TXT` beside `NUL1.TXT`, and checks that normal and extended `NUL.TXT` OPEN return the NUL device fields, preserve caller cursors and guard bytes, and perform no directory/FAT reads or writes. Normal CLOSE and extended AH=10h CLOSE both return success without directory reads or writes. `NU?.TXT` and `NUL1.TXT` remain disk controls and open their root entries. A scratch source with only `device_id` disabled fails at the device field assertion. The pinned reference path is `DEVNAME` (`MSDOS.ASM:516-543`), `FINDNAME` (`580-606`), `DOOPEN`/`OPENDEV` (`867-929`), and `CLOSE` (`1013-1041`). Directory reads, ordinary open completion, FAT loading, flushing and disk writes are adapters. The harness uses synthetic sectors and does not establish physical-media behavior, guest execution, linking or runtime stack fit.


### FCB DELETE attributes and release

Pinned `MSDOS.ASM:704-742` runs `FINDNAME`, marks each match deleted, releases its cluster chain and resumes the search until `NEXTENTRY` reports no more matches. The ordinary and extended FCB attribute mask reaches `FOUND`, which filters only hidden and system bits (`MSDOS.ASM:619-628`). DELETE does not reject read-only entries and does not add a volume/directory attribute test. For `*.*` with both hidden and system bits enabled, it sets `DELALL` to zero, so matching entries receive a zero first byte and the search continues past them; other DELETE patterns use the `E5h` deleted marker. No match returns `FFh`; after one or more matches, the routine writes the FAT and directory state and returns zero. Each chain is walked by `RELEASE` at `2452-2474`.

The guest had rejected read-only matches and skipped volume/directory attribute entries. Its delete loop now relies on the same hidden/system filter as `fcb_search` and processes each returned match. When all 11 name bytes are `?` and both attribute bits are enabled, it uses the zero marker for `*.*` and continues from the saved entry index. `tools/test-fcb-delete-host.sh` extracts the production guest search, delete, FAT12, mutation and AH=13h dispatcher functions before compilation and uses only synthetic in-memory directory and FAT sectors. A narrow segment-copy adapter supplies a caller-owned 44-byte extended FCB with nonzero reserved bytes to the real shared dispatcher; exact AX success/no-match results and unchanged caller bytes are asserted. The harness separately checks exact and wildcard matches with volume bit `08h` and directory bit `10h` individually, plus hidden/system combinations (`0Ah` and `14h`) with both search-mask controls. It now extracts the production `device_id` as well: normal and extended AH=13h calls for exact `NUL.TXT` return `13FFh` before FAT loads or directory/FAT writes even with a live same-name root entry; `NU?.TXT` and `NUL1.TXT` remain disk deletions and release their chains. The disk fixture checks exact root-directory markers, both FAT copies, and packed neighbors after each disk delete. This follows `DEVNAME` at `MSDOS.ASM:516-543`, which checks the four-byte device spelling and requires the remaining four base-name bytes to be blanks while ignoring the extension. Assertions also cover `E5h` bytes, skipped-entry preservation, zero-marker `*.*`, no-match `FFh`, write counts, chain release and unrelated packed FAT links. The test is attribute-bit and synthetic-storage coverage only: it does not create, enumerate or manage actual subdirectories or volume labels. Running the test against the complete parent source from `e9b32c0` fails with status `FFh` when the wildcard reaches the read-only entry. The changed source passes. This is host evidence on synthetic memory, not guest COM or physical disk execution. Fresh linking, runtime stack fit and C01 remain open.


The production ASM main harness also selects `B:MIXED.ASM` with outputs on
`C:MIXED.HEX` and `D:MIXED.PRN`, then pre-fills every allocatable D: FAT12
cluster in both mirrors while leaving C: free. The first output write is the
PRN FCB write and returns status 1; there are no later write calls. The C HEX
payload before cleanup is 0 bytes, measured independently from directory/FAT
metadata writes. Both output FCBs close before their entries are deleted; both
entries show `E5h`, and cache-cleared production opens fail on C: and D:. The
C: data clusters remain free in both mirrors, the full D: allocation remains
unchanged in both mirrors, B: records no writes, and the source bytes on B:
remain intact. This exercises the actual extracted ASM main and kernel FCB
routines with synthetic in-memory sectors, not physical media or ASM.COM.


The same harness now exercises full root directories on both output drives.
With every C: root slot occupied, production `fcb_create` returns `FFh` for
HEX on FCB drive 3 (C:) after the source close. ASM makes no PRN create, write,
or delete call; no data or FAT sector write occurs. The exact console diagnostic
is `Cannot create output file` followed by CRLF. With C: writable and every
D: root slot occupied, HEX creation on drive 3 succeeds and PRN creation on
drive 4 returns `FFh`. ASM closes the source, then deletes only C: HEX; the
failed D: PRN is never opened, and no output payload write occurs. The harness
checks the full occupied root-directory bytes and both FAT mirrors remain
unchanged, verifies the exact create diagnostic, clears FAT/sector caches, and
confirms neither output is openable. These checks use extracted production
ASM and kernel FCB routines with synthetic in-memory drives; they do not prove
physical media behavior, a fresh ASM.COM link, or runtime stack fit.


### FCB RENAME search attributes and wildcard replacement

Pinned `MSDOS.ASM:744-802` runs `MOVNAME`, parses the destination with
`LODNAME`, then uses `FINDNAME` for each source match. `MOVNAME` sets ordinary
FCB `ATTRIB` to zero and reads extended-FCB attribute byte 6 (`817-833`);
`FOUND` filters only hidden/system bits with
`(~ATTRIB & entry.attribute) & 06h` (`619-628`). Volume-label and directory
bits do not filter RENAME. `RENFIL` substitutes each destination `?` with the
matched source byte, rejects device names, and searches again with attribute
mask 6 so collisions of any attribute fail before that source record changes
(`759-802`). It repeats through all matching sources. The name bytes change;
attribute, timestamps, cluster and size remain unchanged. No source match and
a duplicate return `FFh`.

The guest previously excluded volume/directory bits and did not apply the
reference hidden/system search filter. The production rename predicate now
uses `(entry.attribute & !search_attr & 6) == 0`. Ordinary FCB calls pass a
zero mask; an extended FCB passes its attribute byte from offset 6, as
`MOVNAME` does. Volume and directory bits remain outside this filter.
`tools/test-fcb-rename-host.sh` extracts production `fcb_rename`,
`fcb_normalize`, `mutate_fcb` and `dispatch_fcb_mutation` before compilation.
The INT 21h dispatcher routes AH=13h/AH=17h through that helper. The extended
FCB test calls the actual helper with AH=17h and DS:DX fixture registers; its
staging adapter copies the caller bytes but does not replace the guest
mutation logic. A 44-byte extended FCB with nonzero reserved bytes passes
through the helper and mutation path; its byte-6 hidden-attribute mask selects
a hidden source, and caller bytes outside the normal FCB payload remain
unchanged. The fixture also checks an exact ordinary rename, `?` destination
substitution across multiple source matches, hidden-entry skipping for the
ordinary mask, a directory-attributed match, unchanged metadata,
all-attribute collision detection against a matching source, no-match status,
unchanged directory bytes on collision, and unchanged FAT bytes. Its partial
wildcard-collision case renames `ALPHA` to `ZLPHA`, then hits the existing
volume-attributed `ZETA` while attempting to rename `BETA`. It expects status
`FFh`, exactly one directory-sector write, the first name change and metadata
preservation, with `BETA`, `ZETA` and the later record untouched. The fixture
places the successful source at the end of directory sector 4 and the later
collision in sector 5. Its synthetic adapter reloads and commits sectors
independently, covering cross-sector saved-position behavior without claiming
physical-media behavior. The dispatcher cases also stage the normal FCB's
second drive byte at offset 16 as zero, distinct from the first name's drive
byte at offset 0. Normal and extended `NUL.TXT` are tested against a seeded
same-name disk entry and must return `17FFh` before directory reads or writes;
`NU?.TXT` and `NUL1.TXT` take the disk path and rename to distinct
non-device destinations. Literal `NUL.TXT` and wildcard substitution that
forms `NUL.TXT` as a destination are rejected, with reserved disk entries and
FAT unchanged. The test initially left the second drive byte as seeded `T`
after staging the extended FCB, so `NU?.TXT` returned `17FFh` before any
search. Once corrected, the near-name case exposed a fixture destination
collision because `DELTA.DAT` already existed from the wildcard case; the
control now uses `OMEGA.DAT`. These were fixture errors; no kernel change was
needed.

This follows `DEVNAME` (`MSDOS.ASM:516-543`), which compares the first four
base-name bytes and requires the remaining base-name bytes to be spaces while
ignoring the extension. `FINDNAME` checks `DEVNAME` before `STARTSRCH`
(`580-606`); `RENAME` calls `FINDNAME` on the source before `RENFIL` checks a
substituted destination (`744-802`). The harness uses synthetic directory
sectors and an extracted dispatcher; it does not establish guest execution,
physical-media behavior, fresh linking or runtime stack fit.

The parent source at `b3894fea0c12b71f00555e25b61e1ff3341a1006` was extracted
in full with `git show`. The baseline harness used its old three-argument
`fcb_rename`, `mutate_fcb` and the original inline AH=17h dispatch block from
`dispatch21`, rather than the new helper. With an extended FCB whose byte-6
mask is `02h` and whose source has the hidden bit, the parent returned `17FFh`
(status `FFh`); the assertion expected `1700h` (status `00h`). The baseline
failed at that behavioral assertion, not compilation. The updated production
path passes the same fixture.

The reference pattern is `MOVNAME`/`FINDNAME`/`RENFIL`/`NEWNAM` at the ranges
above. `RENFIL` saves `LASTENT`, clears it for the destination search, and
restores it before `GETENT`; on collision it calls `CHKDIRWRITE` before
returning `FFh`. Synthetic directory adapters do not exercise physical media,
device-name recognition, multi-sector I/O, fresh linking, guest execution or
runtime stack fit. FAT is not touched by rename; the harness's production
rename path contains no FAT call. Fresh linking, runtime stack fit and C01
remain open.

`test-asm-main-host.sh` adds an independent two-volume integration fixture
around extracted production `dispatch_fcb_mutation`, `mutate_fcb` and
`fcb_rename`. Its normal 37-byte caller FCB has drive byte zero, so AH=17h
resolves against the current A: DPB. The same destination name exists on B:,
along with a same-name source entry there; neither blocks A:'s rename. The
fixture checks `AX=1700h`, that A:'s source name is gone, and that destination
metadata and all 19 payload bytes remain available after clearing directory,
FAT and sector caches, reopening and reading to EOF. Neighboring A: records,
all four A: FAT copies, B:'s entries, FAT copies and payload are compared with
snapshots. This adds dispatch and independent-volume coverage to the focused
rename helper test, but still uses synthetic directory/FAT/data sectors and a
segmented-memory adapter. It does not execute a live INT 21h handler, physical
disk I/O or a linked guest; runtime stack fit remains open.

Immediately after that AH=17h rename, the same persisted A:/B: volume now
passes the renamed A: FCB through extracted production AH=13h
`dispatch_fcb_mutation`, `mutate_fcb` and `fcb_delete`. It returns `AX=1300h`,
marks only A's renamed directory entry `E5h`, releases A's cluster 2 in both
persisted FAT copies, and preserves the packed neighboring FAT entries,
surrounding directory records, B's same-name file and all B: FAT bytes.
Caller FCB fields other than the search cursor and the caller-memory guard
bytes are unchanged. After clearing FAT and directory caches, A: OPEN fails
and B: OPEN succeeds with its original cluster and size. A second AH=13h
returns `13FFh`; directory, FAT and data snapshots remain unchanged. B's
cluster 3 is allocated in the original fixture setup, not reseeded for this
delete. Pinned `MSDOS.ASM:704-742` runs `DELETE` through `FINDNAME`, marks the
entry, calls `RELEASE` for the chain and writes FAT/directory state; `FINDNAME`
filters only hidden/system attributes at `580-628`, and `RELEASE` walks the
FAT chain at `2452-2474`. This is extracted host code with synthetic sectors
and segmented-memory adapters, not guest execution or physical-media I/O.
Fresh linking, runtime stack fit and C01 remain open.

### AH=21h FCB single-record random read

Pinned `MSDOS.ASM:1410-1412` implements RNDRD as `GETRRPOS1`, `LOAD`, then
`FINRND`. `GETRRPOS1` sets `CX=1` and `GETRRPOS` reads RR from the normal FCB
or skips the seven-byte extended-FCB header (`1453-1463`). Unlike the
sequential path at `1396-1404` and block path at `1420-1436`, RNDRD does not
increment AX:DX before `FINRND`. `FINRND` writes that unchanged position back
to RR, derives NR from its low seven bits, and derives EXTENT from the
remaining record-position bits (`1434-1451`). `SETUP` defaults a zero RECSIZ
to 128 (`1471-1495`); its record-position and partial-transfer logic feeds
`LOAD` and its EOF/padding result back through `DSKERR`.

The guest AH=21h dispatch routes through `rnd_work` to
`fcb_read_random_far` and `fcb_load`, the routine sequential reads use. The
single-record bridge preserves the requested RR, maps the 127/128 boundary
through NR/EXTENT, publishes a partial final record with zero padding, and
leaves DTA and RR unchanged when the next request is at EOF. Unlike the block
path, a successful single read does not advance RR. For devices it stages
NR/EXTENT from RR before invoking the sequential device reader and restores
the RR-derived cursor afterward, so AUX's sequential cursor does not replace
the random position. `tools/test-fcb-random-read-host.sh` extracts and executes
production `rnd_work`, `fcb_read_random_far`, `fcb_load`, `fat_get`, `fat_set`, `cluster_sector`, and the FCB/DTA
staging helpers before compiling them.
In-memory caller memory and physical-sector read adapters are the only I/O
substitutions. The FAT12 fixture uses the fragmented chain
`2 -> 5 -> 7 -> 9 ... -> 67 -> FFFh`; decoy sectors distinguish the selected
LBA from adjacent-sector reads. Assertions compare exact bytes and selected
sectors, repeat RR 1 without advancing it, read RR 4 on cluster 5, cross NR
127 to extent/NR 1/0 without changing RR, and cover a padded partial record,
EOF preservation, and the AH=21h `rnd_work` path with a 7-byte extended-FCB
header. The expanded single-record controls also call the production bridge at DTA
offsets `FF7Fh`, `FF80h` and `FF81h`, with initial RR values 4, 5 and 6.
`FF7Fh` transfers 128 exact bytes through `FFFEh`, returns 0 and leaves RR/NR
at 4. `FF80h` transfers 128 bytes through `FFFFh`, returns trim status 2,
and leaves RR/NR at 5. `FF81h` has only 127 bytes available, returns 2,
leaves the destination and offset-zero sentinel untouched, and resets RR, NR
and EXTENT to zero. `PARTSEG` leaves DX:AX zero when no record fits, and
`FINRND` stores that value.
These are host-extracted AndLang routines with synthetic memory and sector
adapters; they do not execute a full INT 21h handler, real media, a linked
kernel or measure runtime stack fit.

The same `tools/test-fcb-nul-sequential-host.sh` fixture now exercises AUX
through production `fcb_open` and `rnd_work` for AH=21h. At RR=127, a scripted
four-byte read ends at Ctrl-Z after `A`, returns status 3, and publishes
`A 1A 00 00`. It changes DEVID from FEh to BEh and leaves
RR=127/NR=127/EXTENT=0. A
repeated random read returns EOF without another BIOS request and leaves the
poisoned DTA and guards untouched. CLOSE/OPEN restores FEh; with the same
pending scripted response queue, RR=128 consumes the next record and returns
status 0 with RR=128/NR=0/EXTENT=1. Pinned `MSDOS.ASM:1410-1412` and
`1434-1451` require RNDRD to preserve RR and derive NR/EXTENT in FINRND;
`ENDRDDEV` (`1805-1815`), `READDEV` (`1817-1828`) and `SETFCB`
(`1955-1980`) establish AUX Ctrl-Z, EOF latching and partial-record padding.
The complete parent source at `dff3c972a6b98786a3d86f1cbd4faee94e88dc8e`
failed this fixture's check 260, which asserts the RR=127 cursor after the
first random read. This evidence uses scripted BIOS and segmented-memory
adapters, not UART or guest execution; runtime stack fit remains open.


### AH=27h FCB random block read

Pinned `MSDOS.ASM:1420-1436` implements BLKRD with `GETRRPOS`, `LOAD`, and
`FINBLK`. Unlike RNDRD, `FINBLK` saves the completed record count in the
caller's CX slot, skips RR advancement only for an input CX of zero, and
otherwise adds the completed count to DX:AX before `FINRND` writes RR, NR and
EXTENT (`1434-1451`). `SETUP` defaults RECSIZ to 128 and trims to whole records
that fit the caller's segment, setting DSKERR=2 for a trim; `LOAD` can instead
return EOF (1), a partial final record (3), or a transfer error. Transfer
status takes precedence over the segment-trim status.

The guest `fcb_read_random_block27` in `src/main.and` stages the FCB,
applies whole-record segment fitting, transfers through the production
random-read and sector/FAT routines, writes the completed count to
`BLOCK27_ACTUAL`, and returns status in `BLOCK27_STATUS`. The expanded
`tools/test-fcb-random-read-host.sh` compiles this production workhorse with
the production random and sequential read helpers, FAT12 mapping and staging
code. Synthetic caller memory and fragmented physical-sector adapters supply
the FCB/DTA and disk. It checks exact count/status on a full block, count zero
without I/O, EOF without changing the DTA, the final full record followed by a
zero-padded partial final record with following DTA bytes untouched, and RR/NR/EXTENT advancement across
records 127/128. It also checks exact data from the fragmented chain. Existing
AH=21h single-record controls remain in the harness. The segment-boundary
controls request two records at DTA offset FF80h with 128-byte records: one
record ends exactly at FFFFh, AL is 2, CX is 1, and the cursor advances by one;
the next record is not written at offset zero. A second case starts at FF81h
with 64-byte records, leaving 127 bytes: one complete record transfers, AL is
2, CX is 1, and the final 63 bytes are not written. Both cases compare the
payload, RR-derived cursor and offset-zero sentinel. These exercise the
reference `SETUP`/`PARTSEG` whole-record trim, including exact-fit and
one-byte-over boundaries. A further nonzero request starts at RR 130 with
intentionally stale NR/EXTENT and DTA offset FF81h. It returns AL=2 and CX=0,
performs no sector read, leaves the DTA unchanged, and resets RR, NR and EXTENT
to zero. Pinned `FINBLK` (`MSDOS.ASM:1428-1451`) skips the RR addition when
completed CX is zero, and `FINRND` stores the zero DX:AX left by `PARTSEG`.
A separate one-record trim starts at RR 127, copies only that
record through FF80h, reports AL=2/CX=1, and advances to RR 128 with
NR=0/EXTENT=1. This verifies completed-record cursor advance across the extent
boundary. This is extracted host evidence, not full interrupt-handler,
physical-media, linked-kernel or runtime stack-fit evidence.


`tools/test-asm-main-host.sh` now carries its existing two-record AH=28h
write at `RR=511` through the extracted production AH=27h dispatcher after
clearing FCB, FAT and sector caches and reopening the file. The two records
start at byte 65,408 and are compared byte-for-byte with the independent DMA
write fixture; AL=0, CX=2, RR becomes 513, and NR/current-block are 1/4. Production
AH=28h `CX=0` truncation then creates 65,536-byte and 65,408-byte variants.
With the same two-record AH=27h request at RR=511, the 65,536-byte file
returns AL=1/CX=1, advances RR to 512, and leaves the second DTA record
untouched; the 65,408-byte file returns AL=1/CX=0, preserves RR=511 and leaves
both DTA records untouched. All transferred bytes match the independent
fixture and no EOF transfer alters caller memory. This traces `BLKRD` through
`GETRRPOS`, `LOAD` and `FINBLK` at pinned `MSDOS.ASM:1420-1451`; it is
extracted guest code with in-memory sector and segmented-memory adapters, not
full guest execution, physical I/O, linking or runtime stack-fit evidence.

The same ASM-main fixture then keeps the completed AH=28h append persisted at
516 bytes and reopens `RENAMED.DAT` without reseeding. It sets `RR=256`,
`RECSIZ=2`, and requests two AH=27h records at DMA `0000:FFFD`. Whole-record
segment fitting returns `AL=2`, `CX=1`; the record is exactly `A1 B2`, as
specified by the independent append input, and caller RR advances to 257 with
`NR=1`, `EXTENT=2`. Guards at `FFFC`, `FFFF`, and offset zero remain intact.
A second AH=27h call uses the returned caller FCB cursor without restaging RR,
with safe DMA `0000:7100` and `CX=1`; it returns `AL=0`, `CX=1`, reads exactly
`C3 D4`, and leaves `RR=258`, `NR=2`, `EXTENT=2`. The following EOF returns
`AL=1`, `CX=0` without changing the caller cursor or poisoned DTA bytes. The
caller FCB stays open through these reads, and the disk-write counter is
unchanged. This remains extracted production dispatch/workhorse code with
synthetic sector and segmented-memory adapters, not full guest execution,
physical-media evidence, linking or runtime stack-fit evidence.

### AH=22h FCB single-record random write

Pinned `MSDOS.ASM:1415-1418` implements RNDWRT as `GETRRPOS1`, `STORE`, then
`FINRND`. `GETRRPOS1` sets `CX=1` and reads the four-byte RR after skipping the
seven-byte extended-FCB header when present (`1453-1463`). `STORE` calculates
the record byte position, allocates the required chain, writes the data, and
updates the file size (`2067-2155` and its continuation); `FINRND` writes the
position back without the block-write increment and derives NR and EXTENT
(`1434-1451`). Thus a successful AH=22h write leaves RR unchanged, while a
write at RR 127 or 128 maps NR/EXTENT to 127/0 or 0/1.

The same-open-FCB AUX case first calls AH=21h at RR 127 with scripted `A`,
Ctrl-Z and a pending `B`. It returns status 3, stores `A`, Ctrl-Z and two zero
bytes in guarded DMA, leaves RR/NR/extent at 127/127/0, and latches DEVID
`BEh`. AH=22h then sends `P`, `Q`, Ctrl-Z from `P Q Ctrl-Z R` exactly, returns
status 0, and preserves DEVID `BEh` and the random cursor. The pinned `STORE`
path ORs BL with `40h` before `WRTDEV` (`MSDOS.ASM:2067-2090`), but branches to
`WRTDEV` before storing BL back into the FCB; `WRTAUX` sends the Ctrl-Z byte
before stopping (`2011-2045`). The guest now passes `devid | 40h` to the
production device writer, matching that local STORE normalization. A following
AH=21h returns EOF without changing guarded DMA or consuming the pending `B`.
CLOSE/OPEN restores `FEh`; a subsequent read consumes `B` and Ctrl-Z and
latches `BEh` again. The whole parent source
at `e8c453e76464dd02e5da8370b1b8f76cb667af02` fails check 292 because its
writer treats the latched `BEh` as printer output rather than AUX. The fixture
uses production OPEN, `rnd_work`, random read/write and device helpers with
scripted BIOS AUX and segmented-memory adapters; it does not run guest INT 21h
or physical serial I/O.

The guest INT 21h dispatch routes AH=22h through `rnd_work`,
`fcb_write_random_far` and `fcb_store`, the routine sequential writes use.
`tools/test-fcb-random-write-host.sh` extracts those production routines,
`allocate`, FAT12 accessors, `cluster_sector` and
the FCB/DTA staging helpers. Synthetic disk reads/writes and segmented memory
copies are adapters; the test runs the real AH=22h workhorse, random-write
bridge, `fcb_store`, allocation and FAT logic. It checks first allocation and
flushed payload bytes, a repeated overwrite at the same RR without file-size
growth, RR 127/128 cursor and file-size transitions, and full-FAT failure with
unchanged size and cursor. The harness exercises AH=22h controls and AH=28h through the production
`fcb_write_random_block28` helper. The block-write cases check three complete
512-byte records across the allocated chain `2 -> 3 -> 4 -> FFFh`, the exact
1,536-byte payload, file size, returned CX count, and RR/NR/extent. With only
cluster 2 free, a two-record request returns AL=1 and CX=1, commits exactly
one 512-byte record, leaves RR/NR at 1 and EXTENT at 0, and retains the
occupied FAT links. The fixture starts with a zero-byte file at RR 0 and
checks the entire flushed record, including the zero-filled tail. CX=0 checks
WRTEOF truncation to RR*RECSIZ, release of the prior chain, zero completed
records and unchanged RR.

This matches pinned `MSDOS.ASM:1425-1451` (`BLKWRT`, `FINBLK`, `GETRRPOS`),
`2067-2184` (`STORE`) and `2189-2225` (`WRTEOF`). `FINBLK` saves the actual
record count in CX, advances RR only when CX is nonzero, then derives NR and
EXTENT from the resulting RR. `STORE` uses byte positions, so the one-record
partial-disk case has FILSIZ 512 bytes, not one record; RR is still one. The
zero-count branch enters WRTEOF at RR*RECSIZ and is not an empty block transfer.

The fixture also runs the full host-extracted harness twice with identical
PASS output. For AH=28h, a two-record 128-byte request at DTA offset FF80h
transfers one record ending at FFFFh, reports AL=2 and CX=1, advances the
cursor and file size by one record, persists the exact payload, and leaves the
offset-zero sentinel untouched. A one-record 64-byte request at FFC1h has 63
bytes available, so it is trimmed to zero records: AL=2, CX=0, the RR/NR/
extent cursor and file size remain zero, the DTA sentinels remain unchanged,
and neither FAT nor sector data changes. A separate nonzero AH=28h request
uses RR 130, stale NR/EXTENT, a 128-byte record and DTA offset FF81h. It
returns AL=2 and CX=0 without a sector write or file-size/FAT/DTA change;
RR, NR and EXTENT become zero: `PARTSEG` leaves DX:AX zero, `FINBLK`
(`MSDOS.ASM:1428-1451`) skips the increment, and `FINRND` stores the result.
AH=28h CX=0 remains separately tested as WRTEOF, truncating the zero-RR file
to zero and releasing its chain, with AL=0 and CX=0. The host regression now
also seeds the production AH=28h workhorse with the fragmented chain
`2 -> 5 -> 7 -> 8 -> FFFh`. It truncates at byte 4, at the exact 512-byte
cluster boundary, and at RR zero. The first two retain cluster 2 as EOC and
free 5, 7 and 8; zero frees the entire chain and clears FIRCLUS. A packed
neighbor entry 3 (`456h`) remains unchanged in each case. These three cases
execute extracted production `fcb_write_random_block28`,
`fcb_write_block_far`, `store_eof` and FAT12 accessors on
synthetic memory. They do not exercise production `CLOSE`, persisted FAT
mirrors, cache-cleared reopen or physical media. The AH=22h single-record
controls
now use initial RR 1, 2 and 3 at DTA offsets FF7Fh, FF80h and FF81h. They
return AL=0, 2 and 2. RR/NR remain 1 and 2 for the first two and reset to zero
for the third; EXTENT is zero throughout. The
first two persist exact 128-byte payloads and extend file size to 256 and 384
bytes. At FF81h, the
127-byte available space is rejected without a sector write, dirty buffer,
FAT change or file-size change, and the offset-zero DTA sentinel remains
unchanged. These cases match `SETUP`/`PARTSEG` whole-record fitting and
verify no segment wrap. The test does not execute the full interrupt handler
or physical media, and does not establish fresh linking or runtime stack fit.

`tools/test-asm-main-host.sh` adds a persistence case using the original
1,052-byte fragmented source fixture (`2 -> 5 -> 7 -> FFFh`). The host harness
extracts the guest `dispatch21` AH=28h branch and `fcb_write_random_block28`,
then calls that branch with an INT 21h register frame and synthetic DS:DX,
CX, SS:BP and DMA state. This runs the extracted dispatch branch, not the live
interrupt handler. The `CX=0`, RR=513 request returns the helper's status with
AL=0 and zero completed records. The test checks the untouched DTA sentinel,
unchanged FCB record cursor, then closes the FCB and verifies the directory
size is 513 bytes, FAT mirrors retain `2 -> 5 -> FFFh` and release cluster 7.
After clearing FCB, FAT and sector caches, production open/read returns the
original fixture's first 512 bytes, then reports a one-byte partial record
whose first byte is original byte 512 and whose remaining byte is zero; the
next read reports EOF. Sector I/O and segmented memory are synthetic adapters.
This does not execute the complete interrupt handler or real media, and does
not establish fresh linking or runtime stack fit.
The adapter boundary remains explicit.
The same extracted AH=28h dispatch branch truncates the original 1,052-byte
fragmented source to exactly 512 bytes with `CX=0`, `RR=512` and
`RECSIZ=1`. The returned status and cursor remain successful and at RR 512;
the DTA sentinel remains unchanged. Production close persists first cluster 2
and directory size 512. Both FAT mirrors retain cluster 2 as EOC and release
clusters 5 and 7; neighboring packed entries 3, 4 and 6 match their pre-write
values. After clearing the FCB, FAT and sector caches, production open reads
the first 512 bytes against the independent source fixture in four 128-byte
records, then returns immediate EOF without changing the DTA sentinel. This
checks the exact cluster boundary separately from the preserved 513-byte
partial-record case and the RR=0 release case. Pinned `MSDOS.ASM:2189-2225`
computes the last retained cluster from the requested byte position and calls
`RELEASE` (`2452-2474`); `CLOSE` (`1013-1098`) persists directory fields and
dirty FAT copies. Sector I/O and segmented memory remain synthetic adapters.
This does not execute the complete interrupt handler or physical media, and
does not establish linking or runtime stack fit.
The same extracted AH=28h dispatch case now also truncates the original
1,052-byte fragmented source to RR=0 at one-byte record size. It checks AL=0,
CX=0, DTA preservation and the returned FCB cursor derived from RR zero.
Production close then persists directory size and first cluster as zero and
flushes FAT releases for all clusters `2 -> 5 -> 7` to both mirrors; unrelated
packed entries 3, 4 and 6 remain unchanged. After clearing FCB, FAT and sector
caches, production open succeeds and sequential read returns immediate EOF
without changing the DTA sentinel. Pinned `MSDOS.ASM:2189-2225` routes a zero
requested size through `KILLFIL`, which clears `FIRCLUS` and calls `RELEASE`;
`RELEASE` at `2452-2474` walks and frees the full chain. Production `CLOSE`
at `1013-1098` writes the directory metadata and dirty FAT copies. The
513-byte partial-record case remains intact. Sector I/O and segment copies are
synthetic adapters; this does not execute the complete interrupt handler or
physical media, and does not establish linking or runtime stack fit.

The same extracted AH=28h path now checks extension as well as truncation on the 1,052-byte fragmented fixture. With `CX=0`, `RR=1100` extends within the existing three-cluster chain; `RR=1537` crosses its allocated end and requires a fourth cluster. Both calls return success and zero completed records, preserve the DTA, and leave RR/derived cursor at the requested byte position. Production close persists the requested directory size. The second case links a newly allocated cluster after the original `2 -> 5 -> 7` chain; the allocated entry and EOC match in both FAT mirrors. After clearing FCB, FAT and sector caches, production open/read preserves all 1,052 original bytes and returns EOF after the requested new size in both cases. No assertion is made about bytes in the extension gap: pinned `WRTEOF` computes the last cluster from the target byte position and allocates as needed (`MSDOS.ASM:2189-2225,2362-2440`), but does not initialize intervening data. `STORE` routes `CX=0` to this path (`2067-2090`), and `CLOSE` persists directory fields and dirty FAT copies (`1013-1098`). This is extracted host code with synthetic sector and segment adapters, not live guest I/O or runtime stack-fit evidence.

The ASM-main harness also starts from a zero-length directory entry with
`FIRCLUS=0` and calls extracted production AH=28h with `CX=0`, `RECSIZ=1`
and `RR=1537`. The call succeeds with zero completed records and leaves the
DTA sentinel and requested FCB cursor intact. Production close persists size
1,537 and the exact newly allocated chain `3 -> 4 -> 6 -> 8 -> FFFh`, while
the independent pre-existing chain `2 -> 5 -> 7 -> FFFh` remains unchanged.
Both FAT mirrors agree for the allocated and preserved entries, including
packed even/odd neighbors. After FCB, FAT and sector caches are cleared,
production open/read returns twelve complete 128-byte records and a thirteenth
partial record with zero padding, then immediate EOF without changing the DTA
sentinel. A separate all-clusters-occupied case starts from `FIRCLUS=0` and
size zero; extension returns disk-full status 1/CX=0, and production close
retains the zero first cluster and size without modifying either FAT mirror.
No contents are required for the extension gap: pinned `WRTEOF`
(`MSDOS.ASM:2189-2225`) allocates to the target cluster but does not initialize
intervening bytes. This remains extracted host code with synthetic sector and
segment-memory adapters, not live guest I/O or runtime stack-fit evidence.

The same host harness checks failed extension at `RR=2049`, `RECSIZ=1`, beyond
the original 1,052-byte chain. With zero free clusters and with exactly one,
the AH=28h `CX=0` call returns AL=1 and CX=0. The caller RR remains 2049 and
NR/EXTENT are rederived from that RR; the DTA sentinel, source FCB cursor,
size, first cluster, original payload and directory entry remain unchanged.
After close and cache-cleared reopen, the file remains 1,052 bytes, its
original `2 -> 5 -> 7 -> FFFh` chain is unchanged, and read returns EOF at the
original size. Every cluster entry in both FAT mirrors matches the seeded
state, including the single free cluster in the one-free case, so allocation
is not leaked. This follows the insufficient-space carry path from `WRTEOF`
into `WRTERRJ` (`MSDOS.ASM:2189-2225`), then `BLKWRT`/`FINBLK` return the
`DSKERR` value after preserving the actual count and deriving the cursor
(`1425-1451`). The previous guest status `FFh` is not the disk-write status
from this path; it now returns status 1 only when the requested extension
cannot be allocated. The harness still uses synthetic sectors and memory, not
live DOS I/O or runtime stack-fit evidence.

The one-free-cluster case also retries the same synthetic file after the failed
`RR=2049` extension has been closed and its FCB, FAT and sector caches cleared.
After production reopen, the test sets `RECSIZ=1` explicitly and invokes the
production INT 21h dispatch with `AH=28h`, `CX=0`, and `RR=1537`. It returns
success with zero completed records, preserves caller CX=0 and the DTA
sentinel, and leaves exactly one free cluster before the retry. Production
close persists size 1,537 and chain `2 -> 5 -> 7 -> 8 -> FFFh`; all other
cluster entries remain in their seeded state in both FAT mirrors, and all
unrelated directory bytes remain unchanged. A second cache-cleared open
independently reads the original 1,052-byte prefix and reaches EOF at 1,537.
The pinned `WRTEOF`, `ALLOCATE`, and `CLOSE` paths are at
`MSDOS.ASM:2189-2225,2362-2440,1013-1098`. This remains extracted production
code with synthetic sectors and segment-memory adapters.

The ASM-main harness now covers non-unit FCB record sizes on the same
fragmented 1,052-byte file through the extracted AH=28h dispatch with `CX=0`.
At `RECSIZ=128`, RR 4 truncates to 512 bytes and RR 5 to 640 bytes; RR 13
extends to 1,664 bytes. Each call returns status 0 and count 0, preserves the
DTA, RR and a nonzero RR3 sentinel (ignored because the record size is at
least 64), then production CLOSE persists the byte size. Both FAT mirrors
match, the truncation cases release only the suffix, and the extension case
allocates its required fourth cluster. After clearing FCB/FAT/sector caches,
production open/read verifies the original prefix and EOF at the new boundary.
No extension-gap bytes are asserted. This follows pinned `GETRRPOS` and
`FINBLK` (`MSDOS.ASM:1425-1470`), `STORE`'s `CX=0` route and byte-position
handling (`2067-2090`), `WRTEOF` (`2189-2225`), and `CLOSE` (`1013-1098`).
The check is extracted host production code with synthetic sector and segment
adapters, not live guest I/O or runtime stack-fit evidence.

The same `tools/test-fcb-nul-sequential-host.sh` now opens `AUX.TXT` through
production OPEN and sends two records through extracted AH=22h `rnd_work`,
random-write bridge and device routines. At RR 127, `00 80 1A 99` transmits
exactly `00 80 1A`: NUL and the high-bit byte pass through, Ctrl-Z is sent
before WRTDEV stops, and the trailing `99` is not sent. At RR 128, `FF 00 81
7F` transmits all four bytes. Both calls return success, preserve caller RR,
derive NR/EXTENT as 127/0 and 0/1, retain RECSIZ and FCB guard bytes, and
leave DTA guards and payload unchanged. Disk, FAT, directory and console
counters do not change. `STORE` routes an FCB with the device bit set to
`WRTDEV` before disk allocation (`MSDOS.ASM:2067-2084`); `WRTDEV` reaches
`WRTAUX` only for AUX's `FEh` DEVID, calls `AUXOUT` before testing AL for
`1Ah`, and returns `RECCNT` through `ENDWRDEV` (`2011-2045`). `PUNCH` is a
separate AH=04h path through `BIOSAUXOUT` (`438-445`), not the FCB write
route. This host fixture uses scripted output capture and segmented-memory
adapters, not physical serial I/O, complete interrupt-handler execution or
guest execution. A follow-up on that same open FCB first reads `A 1A` to
latch DEVID as BEh, then writes `a b 1A c` through production AH=15h. AUX
receives exactly `a b 1A`, DEVID remains BEh, and the sequential cursor moves
to NR=0/EXTENT=1. Production AH=28h then writes two 4-byte records from RR 127. The first
contains `P Q S 1A`; AUX receives exactly `P Q S 1A`, including the marker, and
none of the second record is sent. The call still returns AL/CX=0/2 with
RR=129, NR=1/EXTENT=1, and leaves DEVID BEh. A separate following AH=28h
request with marker-free `X Y Z W` sends all four bytes, proving the stop state
is request-local. The next AH=21h returns EOF without consuming the queued AUX
response or changing guarded DTA bytes. No printer, console, disk, FAT or
directory output occurs. Pinned source proves this is request-wide, not per-record: `BLKWRT` calls
`STORE` once (`MSDOS.ASM:1425-1429`); `SETUP` computes bytes as record-count
× RECSIZ and returns that full trimmed byte count in CX (`1471-1585`); and
`WRTDEV` loads SI from DMA once (`2011-2014`). `WRTAUX` transmits each byte,
then `LOOPNZ` exits on the first Ctrl-Z (`2029-2035`). `ENDWRDEV` restores
`CX=[RECCNT]` before `ADDREC` (`2042-2046,1990-2002`), so all trimmed records
remain credited and RR/NR/extent advances by the full completed count. CON and
LST compare Ctrl-Z before output; AUX sends it before testing. The guest's
block loop had called the one-record write engine repeatedly, so an explicit
latch now carries the marker stop across the whole AH=28h request while each
accepted record still updates its cursor. The complete parent source fails the first block-output assertion
because it sends bytes from the second record. The updated routine passes.
The fixture also runs the same two-record marker case through CON: it outputs
only `A` before Ctrl-Z, retains the full credited count and cursor, and a
separate marker-free request outputs all bytes. This uses scripted device and
memory adapters, not physical serial I/O or guest execution.
#80 guest verification still needs to connect runtime stack fit, and C01
remains open.


### AH=28h WRTEOF record-to-byte targets beyond 64 KiB

The ASM-main host harness keeps the extracted production INT 21h AH=28h
`CX=0`, `RECSIZ=128`, RR 512 and 513 disk-full controls. Their targets are
65,536 and 65,664 bytes, beyond the small fixture's maximum cluster count. Each
returns DOS disk-full status 1 and zero completed records; RR and its derived
cursor remain unchanged, RR3 stays `A5h`, and DTA sentinels are untouched.
Production CLOSE retains the original 1,052-byte directory size and chain
`2 -> 5 -> 7 -> FFFh`; both FAT mirrors agree. After cache clear, reopen/read
matches the full original prefix and returns EOF at its original end.

A separate bounded synthetic volume accepts the 65,664-byte target.
Production AH=28h dispatch with `CX=2`, `RR=511`, and `RECSIZ=128` writes two distinct deterministic records at bytes 65,408 through 65,663. It returns success with count two and cursor RR=513. CLOSE persists size 65,664 and a 129-cluster EOC chain in the image and both FAT mirrors. After clearing FCB, FAT and sector caches, OPEN recovers the stored size; production sequential reads verify the full original 1,052-byte prefix and all 256 new bytes without an offset-zero alias. The following record reports EOF. The same volume also accepts `CX=0`, `RR=513`, and `RECSIZ=128`, returns
success with zero completed records, and leaves the requested cursor in the
FCB. Production CLOSE persists both size words (`0001:0080h`) and a 129-cluster
chain ending at `FFFh`, identical in the image and both FAT mirrors. Following
FCB/FAT/sector cache clear, production OPEN returns the persisted high and low
size words. Sequential FCB reads verify the original 1,052-byte prefix, access
the final record, then report EOF. Extension-gap contents are not asserted.

Before those truncations, the same file is truncated to 65,537 bytes with
production AH=28h `CX=0`, `RR=65537` and `RECSIZ=1`. CLOSE persists the
65,537-byte size and retains the 129th cluster containing byte 65,536; both
FAT copies agree. After clearing caches and reopening, production AH=27h at
`RR=511`, `CX=2`, `RECSIZ=128` returns `AL=3`, `CX=2`. The first record's
128 bytes match its independent pattern; the second begins with retained byte
`C7h` and its remaining 127 bytes are zero padding. The FCB cursor advances
to RR=513 with expected NR and block fields. A following AH=27h call reports
immediate EOF without changing the DTA. The next production AH=28h
close/reopen cycle starts from this persisted 65,537-byte state, so the
observed sequence on one volume is 65,664 -> 65,537 -> 65,536 -> 65,408,
with no reseed or direct directory-size assignment.

### AH=27h/28h default-drive cross-volume block I/O

The ASM-main host harness opens `SAME.DAT` on default A: through extracted
production AH=0Fh dispatch, then changes the current drive to B:. It calls
production AH=27h and AH=28h dispatch with `RR=3`, `CX=2`, and
`RECSIZ=128`; both operations transfer exactly bytes 384..639 across sectors
20 and 21. It checks returned AL and completed CX, updated caller FCB cursor,
DTA guards, and all 256 read/write bytes. AH=28h's updated FCB is copied back
to caller memory and passed to production AH=10h CLOSE without an artificial
flush. CLOSE persists A: sector 21 with first byte `F2h` while preserving
A:'s 768-byte size and first cluster. The test then clears the FAT, sector
and FCB caches, opens the file and reads both written records back through
AH=27h. It verifies the full B: data area, root directory sector and both FAT
copies remain unchanged. This exercises extracted production dispatch,
transfer and CLOSE routines against host adapters for caller segmentation,
DPBs and sectors. It is not live DOS execution or physical-media evidence.

Pinned `BLKRD`/`BLKWRT` (`MSDOS.ASM:1420-1427`) obtain the random-record
position, call `LOAD`/`STORE`, and enter `FINBLK` (`1428-1451`). `FINBLK`
saves completed CX through `SPSAVE` before deriving RR, NR and EXTENT.
`CLOSE` (`1013-1053`) calls `GETFILE` from the caller FCB and writes the
resolved cluster and size to the directory entry. These paths match the
fixture's caller-state and persistence checks; root/FAT routing, segmented
memory and physical sector transfers remain adapters. Linking, runtime stack
fit and live interrupt-handler behavior remain open.

On that same volume, the test now closes and cache-clears before each of two
further truncations, without reseeding sectors or FAT state. `RR=512` changes
size to `0001:0000h` (65,536 bytes), retains 128 clusters, and releases the
129th cluster. `RR=511` then changes size to `0000:FF80h` (65,408 bytes) while
retaining the same 128-cluster chain because the target ends inside its last
512-byte cluster. Both calls use the extracted production AH=28h dispatch with
`CX=0` and `RECSIZ=128`; the test checks success, zero completed records,
unchanged RR/RR3 and DTA, the original first cluster, each chain's exact length
and EOC, released clusters, and agreement across both FAT mirrors. After each
close, cache-cleared OPEN checks the raw persisted size. The original 1,052-byte
prefix matches, a read from the final requested record succeeds, and the next
read returns EOF without changing the DTA sentinel. No gap bytes are checked.

Pinned `GETRRPOS` reads the three-byte RR for record sizes at least 64
(`MSDOS.ASM:1453-1470`); `SETUP` ignores RR's high byte in that case and
multiplies the 32-bit record position by RECSIZ using two 16-bit MUL steps,
retaining the high product and carry (`1471-1581`). `STORE` calls `SETUP` and
routes zero CX to `WRTEOF` (`2067-2090`). `WRTEOF` uses `ALLOCATE` to extend
through the destination cluster (`2189-2225,2362-2440`), while `FINBLK` returns
`DSKERR` for the small-volume failure cases (`1425-1451`). `CLOSE` persists the
size and FAT copies (`1013-1098`). The host harness extracts guest routines
and uses bounded synthetic sectors and segment-memory adapters. It does not
exercise live INT 21h, physical media, linked size or runtime stack fit.


### AH=23h FILESIZE at the 64 KiB boundary

The ASM-main host harness now extracts the production AH=23h dispatch branch and `fcb_file_size` before compiling its driver. It runs FILESIZE against the same persisted synthetic file and volume used by the AH=27h/28h controls, after close and cache clearing at each state in the sequence 65,664 -> 65,537 -> 65,536 -> 65,408 bytes. At `RECSIZ=1`, the four RR bytes are checked exactly against those byte sizes. At `RECSIZ=128`, the rounded record counts are 513, 513, 512 and 511. The 128-byte cases also require the caller's fourth RR byte to remain unchanged; every case checks the status and caller record-size and cursor sentinels. Existing AH=27h reads and AH=28h writes remain in the same fixture without reseeding the volume or assigning directory sizes directly.

Pinned `MSDOS.ASM:2573-2595` `FILESIZE` calls `GETFILE`, returns `AL=FFh` on failure, defaults a zero RECSIZ to 128, and divides the full 32-bit directory size by the record size. The two DIV instructions preserve the high quotient in DX:AX; a nonzero low-word remainder increments the result, and the RR write begins at FCB offset 33. Named devices take `DEVSIZ`, which zeroes RR. This host test follows the production `dispatch21` AH=23 branch and FCB staging path but retains synthetic directory metadata, sectors and segmented-memory adapters. It does not execute a complete guest kernel, physical media, or establish fresh linking and runtime stack fit.

The same ASM-main run now checks FILESIZE on the previously persisted three-byte `RENAMED.DAT`, after sequential and random-read controls, without reseeding its directory entry, FAT or data. With RR initialized to `A1 B2 C3 D4`, RECSIZ 1, 2, 3, 63, 64 and 128 returns exact RR bytes `03 00 00 00`, `02 00 00 00`, `01 00 00 00`, `01 00 00 00`, `01 00 00 D4` and `01 00 00 D4`. For sizes below 64, RR4 is written as zero; for 64 and 128 it remains `D4`. The status is zero, all caller FCB bytes outside RR and the surrounding guards remain unchanged, and directory/FAT write counters do not advance. This is extracted production dispatch/helper code with synthetic memory and sector adapters, not live DOS I/O or runtime stack-fit evidence.

### AH=12h SEARCH NEXT after persisted-size SEARCH FIRST

After each successful production AH=11h SEARCH FIRST on the same persisted
synthetic `TEST.ASM` and caller FCB, the ASM-main host harness now invokes the
extracted production AH=12h dispatch immediately, without reseeding directory,
FAT or data state. At 65,664, 65,537, 65,536 and 65,408 bytes, SEARCH NEXT
returns `FFh` when no later entry matches, writes `FFFFh` to the caller FCB's
saved entry cursor, and leaves all 33 prior DTA result bytes and both guard
bytes unchanged. A repeated exhausted SEARCH NEXT retains `FFFFh` and the full
DTA/guard contents. SEARCH FIRST on that same FCB restarts successfully and
returns the persisted record again.

Pinned `MSDOS.ASM` `SRCHNEXT` (`2554-2570`) calls `MOVNAME`, restores
`DRVBP`/`FILDIRENT`, rejects an `FFFFh` cursor through `KILLSRCH1`, and resumes
at `CONTSRCH` for a valid cursor. It falls through to `SAVPLCE` for result
copying; `KILLSRCH` (`2496-2533`) stores `FFFFh` and returns `AL=FFh` without
writing the DTA. The test therefore distinguishes successful SEARCH FIRST's
raw DTA result and cursor from exhausted SEARCH NEXT's preservation behavior.
The complete parent kernel from
`6585b2893c36ff9f3699e46c5e4913526e254553` passes these added assertions too,
so this work records coverage and does not claim a guest discrepancy or change
kernel behavior. These are extracted-host production dispatch checks with
synthetic directory, FAT, sector and segmented-memory adapters, not a complete
guest-kernel or physical-media run; fresh linking and runtime stack fit remain
open.


### Default-drive FCB CREATE remains bound through WRTEOF and CLOSE

`tools/test-asm-main-host.sh` now extracts the production AH=16h CREATE,
AH=28h block write with `CX=0`, AH=10h CLOSE, and production FCB reopen/read
paths. The caller starts with normal-FCB drive byte zero while A: is current;
CREATE returns drive byte 1. A same-name entry and a distinct allocated FAT
chain are seeded on B:. After the caller switches the current drive to B:,
AH=28h with `RECSIZ=1` and `RR=1` extends the new A: file to one byte, then
CLOSE persists its directory metadata and FAT allocation on A:. The fixture
checks the returned function statuses, the normal-FCB drive byte, caller guard
bytes, A: first cluster and exact size, both A: FAT mirrors, and byte-for-byte
unchanged B: entry and FAT. It clears the FAT and buffer caches, explicitly
reopens the A: name through production FCB open, and checks its one-byte size
and first cluster. The recorded fixture allocation is cluster 2; B:'s matching
name remains at cluster 3 and its FAT bytes remain unchanged.

The reference path is `MOVNAME` and `GETTHISDRV` (`MSDOS.ASM:804-855`) followed
by `DOOPEN` (`867-906`), which stores `THISDRV+1` in the FCB. `WRTEOF`
(`2189-2225`) allocates/retains the cluster for the requested byte and updates
file size. `CLOSE` (`1013-1098`) decodes the FCB's physical drive, resolves the
entry with `GETFILE`, writes directory metadata and writes dirty FAT copies
for that drive. The host test calls extracted production code through its
AH=16h/AH=28h/AH=10h dispatch boundaries; memory staging, disk sectors,
directory routing and physical I/O are synthetic adapters. It does not run a
live guest interrupt or ASM.COM and does not establish fresh linking or runtime
stack fit.

The same harness also exercises extended 44-byte FCBs through extracted AH=16h
CREATE, AH=28h with `CX=0`, AH=10h CLOSE and cache-cleared AH=0Fh reopen. Two
separate runs create `HIDDEN.DAT` with mask `02h` and `SYSTEM.DAT` with mask
`04h` on default A:, then switch the current drive to B: before extending and
closing. Each run checks drive byte 1, the exact seven-byte extended header,
caller guard bytes, the created directory attribute and one-byte size, and
both A: FAT mirrors. The same-name B: entry and its FAT bytes remain unchanged.
After FAT and sector-cache clearing, production open finds the A: entry using
the same hidden/system mask and returns the expected metadata. The reference
route is `MOVNAME` reading the extended FCB's attribute and drive
(`MSDOS.ASM:804-833`), `CREATE` filtering existing names and writing `ATTRIB`
(`1123-1175`), `WRTEOF` (`2189-2225`) and `CLOSE` (`1013-1054`). This confirms
host-extracted production behavior with synthetic adapters; it does not run a
live guest interrupt or establish physical-media behavior, fresh linking or
runtime stack fit.

The focused `tools/test-fcb-create-extended-host.sh` also keeps a reserved
`NUL.TXT` entry beside a live `NUL1.TXT` disk entry on the same synthetic root.
The latter has a distinct 32-bit size and a two-cluster chain. Production
AH=16h CREATE must choose slot 1 as an ordinary disk file, zero its size and
first cluster, release both FAT entries in both persisted mirrors, preserve
the packed cluster-5 neighbor, and leave slot 0's `NUL.TXT`, payload and sector
guards intact. AH=10h CLOSE then runs without reseeding and the persisted root
and FAT snapshots are checked again. A scratch build that changes NUL matching
to a three-character prefix fails at the ordinary-file CREATE assertion. The
pinned comparison is `DEVNAME` (`MSDOS.ASM:516-543`) for exact name-field
matching, `CREATE` (`1123-1186`) for existing-entry replacement and chain
release, and `CLOSE` (`1013-1053`) for the clean FCB return. This remains
extracted host code with synthetic media, not guest execution or physical I/O.

The same ASM-main host harness now covers the caller's sequential write route.
It passes a normal FCB with drive byte zero through production AH=16h CREATE
while A: is current and verifies that CREATE stores drive byte 1. The caller
seeds an independent same-name file and FAT on B:, switches the current drive
to B:, initializes the new FCB's record size to 128 and NR/extent to zero, and
calls the extracted production AH=15h branch with DMA `1234:5600`. The write
returns status 0, copies all 128 deterministic bytes through the production
sequential-write engine, and advances NR to 1. Production AH=10h CLOSE then
persists A:'s entry and both FAT mirrors. After clearing FAT and sector caches,
production OPEN and sequential READ return the exact 128-byte payload and EOF;
B:'s same-name entry and FAT remain byte-for-byte unchanged.

The reference route is `CREATE`/`DOOPEN` (`MSDOS.ASM:1123-1193,867-906`),
`SEQWRT` calling `GETREC` and `STORE`, followed by `FINSEQ`
(`1396-1408,2048-2184,2335-2356`), then `CLOSE`
(`1013-1098`). The test extracts the guest AH=16h, AH=15h and AH=10h dispatch
branches and production FCB/create/write/close/open/read routines. Caller
segment staging, DMA backing memory, directory sectors, FAT and disk I/O are
in-memory adapters; this does not execute a live INT 21h handler or establish
physical-media behavior, fresh linking or runtime stack fit.

The same production-main fixture now follows AH=13h DELETE with an independent
AH=16h CREATE of the deleted A: name. It stages the caller FCB at `MEMORY`
address 5200h and passes the actual far pointer in DX; it does not pass the
host-local FCB directly to dispatch. Before the first write, all 11 name bytes
match in the reused slot 0 and its initial cluster and size are zero. It then
writes one deterministic 128-byte record through AH=15h. The caller FCB's
record count at offset 32 is 1 and the return status is zero. Production
AH=10h CLOSE persists slot 0, size 128, first cluster 2, and EOC for cluster 2
in both FAT mirrors. The packed neighboring FAT entry 3, surrounding directory
bytes and B:'s same-name entry and FAT are unchanged. With no reseeding, and
after clearing directory, FAT and sector caches, production OPEN and
sequential READ return all 128 expected bytes and then EOF. No explicit flush
substitutes for CLOSE. Pinned `CREATE`/`DOOPEN`, `SEQWRT`/`GETREC`/`STORE` and
`CLOSE` references are above. The segment, directory, FAT and sector adapters
remain synthetic; this is extracted host code, not real DOS I/O or a linked
ASM.COM runtime test.


### AH=21h/22h random FCB dispatch on the production ASM-main fixture

`tools/test-asm-main-host.sh` now extracts the production AH=21h/22h dispatch branch and `rnd_work`, in addition to the random-read/write bridges. It opens `SAME.DAT` through AH=0Fh on default A:, verifies the caller FCB is bound to A:, changes the current drive to B:, and performs repeated AH=21h reads at RR=1. The test checks successful status, unchanged RR/NR, A: sector 20 in the instrumented read trace, the exact 128-byte DTA payload, and guards at `5FFFh` and `6010h`. AH=22h then overwrites exactly the record at RR=1 from the same DTA; production AH=10h CLOSE persists the entry and data. After clearing caches, production OPEN and random-read dispatch return the overwritten A: record, retain the original first 128 bytes and size, and leave the same-name B: entry and all 256 B: payload bytes unchanged.

The read-only reference trace is `RNDRD`/`RNDWRT` -> `GETRRPOS1` -> `LOAD`/`STORE` -> `FINRND` (`MSDOS.ASM:1410-1418,1434-1463`); both services use `CX=1`, and `FINRND` writes back the unadvanced RR while deriving NR and EXTENT. `CLOSE` resolves the drive from the FCB and persists the file metadata (`MSDOS.ASM:1013-1101`). No production discrepancy was found, so the kernel source was not changed. The harness invokes extracted dispatch and production FCB code, not a live INT 21h handler. Caller-segment copies, DTA backing memory, DPBs, directory/FAT routing and physical sector I/O remain host adapters; this does not establish physical-media behavior, fresh linking, guest execution or runtime stack fit.

The persisted 516-byte `RENAMED.DAT` case also uses the production AH=24h
SETRNDREC result unchanged as the caller FCB for AH=22h. With EXTENT=2 and
NR=1, SETRNDREC creates RR=257 (`01 01 00 00`); AH=22h writes `E7 F8` to that
record and preserves the caller cursor. Production CLOSE then persists the
existing 516-byte file without changing its chain or either FAT mirror. After
clearing caches and reopening, the fixture confirms RR=256 still reads `A1 B2`,
RR=257 reads `E7 F8`, and RR=258 is EOF. On this reopened path, SETRNDREC with
NR=2 makes RR=258 (`02 01 00 00`); the EOF read leaves that RR, NR=2 and
EXTENT=2 intact. DTA and adjacent guards and the same-name B: file remain
unchanged. The read-only `GETREC`/`SETRNDREC`/`GETRRPOS1`/`RNDWRT`/`FINRND`/
`CLOSE` trace is in `MSDOS.ASM:1013-1101,1415-1463,2335-2356,2688-2696`.
These assertions use extracted production code and host memory/sector adapters,
not complete INT 21h execution, physical media, a fresh link or runtime stack-fit
evidence.
The new size-to-write regression starts from the cache-cleared 516-byte
`RENAMED.DAT` produced by the prior close. Extracted AH=23h FILESIZE with
`RECSIZ=5` returns the rounded random record 104 to the caller FCB; that same
FCB is then passed directly to extracted AH=22h without resetting RR. The
five-byte `C1 C2 C3 C4 C5` write lands at byte 520, leaves RR=104, NR=104 and
EXTENT=0, and preserves the caller's FCB controls and DTA guards. Production
AH=10h CLOSE persists size 525; cache-cleared OPEN and AH=23h report 525 bytes
and 105 records. AH=21h verifies `A1 B2 E7 F8` at byte 512, the five new bytes
at 520..524, and EOF at record 105. The chain remains `2 -> 3 -> FFFh` in both
FAT mirrors, and the same-name B: entry, FAT and data stay unchanged. Bytes
516..519 are intentionally unchecked. Pinned `FILESIZE` (`MSDOS.ASM:2573-2604`)
rounds byte size by RECSIZ; `RNDWRT`/`GETRRPOS1`/`STORE`/`FINRND` and `CLOSE`
(`1415-1418,1434-1463,1013-1098`) consume that caller cursor and persist data.
This is extracted guest code with synthetic caller-memory, sector and drive
adapters, not complete INT 21h or guest COM execution; fresh linking and
runtime stack fit remain open.
The same persisted file now continues through AH=23h FILESIZE and AH=28h
WRTEOF without reseeding. After production CLOSE and cache-cleared OPEN at 525
bytes, `RECSIZ=4` FILESIZE returns RR=132. A snapshot of the returned caller
FCB is passed unchanged to AH=28h with `CX=0`; CLOSE persists size 528, and
cache-cleared OPEN plus sequential reads verify the existing `C1 C2 C3 C4 C5`
at bytes 520..524 and EOF at 528. Then `RR=131`, `CX=0` truncates to 524;
production CLOSE and cache-cleared OPEN verify `C1 C2 C3 C4` and EOF at 524.
The fixture checks status, zero completed records, returned/current FCB fields,
bytes surrounding the FCB, both FAT mirrors, and unchanged B: state. It makes
no assertion about bytes 516..519 or any extension gap. Pinned `FILESIZE`
(`MSDOS.ASM:2573-2604`), `BLKWRT`/`FINBLK`/`WRTEOF` (`1425-1451,2189-2225`)
and `CLOSE` (`1013-1098`) are the comparison paths. Dispatch and FCB routines
are extracted production code; caller-memory, DMA, directory, FAT and sector
operations remain synthetic adapters. Fresh linking and runtime stack fit
remain open.



The replacement case now follows the complete prior delete/reuse/write/reopen
assertions, including comparison of all 128 deterministic payload bytes and
EOF before replacement. It then uses caller-memory AH=16h CREATE to replace
the live 128-byte `RENAMED.DAT` in A: slot 0 and immediately calls AH=10h
CLOSE. There is no AH=15h write or reseed between those calls. It checks zero
first-cluster and size fields, cluster 2 released in both A: FAT copies,
packed FAT neighbors preserved, all other A: entries and FAT bytes unchanged,
and B:'s same-name entry unchanged. After clearing directory, FAT and sector
caches, production OPEN succeeds with zero cluster/size, then sequential READ
returns EOF while preserving all 128 DTA bytes. The pinned reference route is
`CREATE`/`EXISTENT` (`MSDOS.ASM:1123-1168`), where EXISTENT calls `RELEASE`
(`2452-2474`) for a live file before `FREESPOT` clears metadata, followed by
`CLOSE` (`1013-1098`) and `DOOPEN` (`867-906`) for the reopened empty file.
Assertions call extracted production dispatch and FCB routines; caller memory,
segment copies, directory/FAT cache and sector I/O remain synthetic adapters.
This does not test physical media, linked ASM.COM, or runtime stack fit.

On the same synthetic A: volume and without reseeding, production AH=11h
SEARCH FIRST and AH=23h FILESIZE now run immediately after the repeat AH=13h
DELETE. Both return `FFh` for absent `RENAMED.DAT`; SEARCH FIRST leaves all
35 DTA bytes intact, FILESIZE leaves all four RR bytes intact, and neither
increments the media-write counter. After the no-write AH=16h replacement and
AH=10h CLOSE, SEARCH FIRST succeeds and its raw DTA entry reports size zero
and first cluster zero. FILESIZE succeeds with RR zero for record sizes 1 and
128. The test checks the fourth RR byte remains unchanged at 128, plus the
caller record-size/cursor fields, DTA guards and media-write count. Pinned
`SRCHFRST`/`SAVPLCE`/`KILLSRCH` (`MSDOS.ASM:2494-2533`) and `FILESIZE`
(`2573-2604`) define these success and failure results. This extends host
dispatch evidence only; drive, DMA and physical sector I/O remain adapters.


The same synthetic A: fixture now continues after the live empty replacement
and its cache-cleared OPEN. The harness stages that opened FCB through the
existing extracted AH=21h and AH=27h dispatch paths, then tests RR=0 and
RR=130 without reseeding. Both calls return EOF; AH=27h reports AL=1/CX=0.
The caller RR stays at the requested value, NR is derived as 0 or 2, and
EXTENT as 0 or 1. The fourth RR byte, the 256-byte DTA, and guards on both
sides remain unchanged. Read/write counters do not advance, so no released
cluster payload can be observed. The pinned reference routes are RNDRD ->
GETRRPOS1 -> LOAD -> FINRND (`MSDOS.ASM:1410-1418,1434-1451`) and BLKRD ->
GETRRPOS -> LOAD -> FINBLK (`1420-1431`) with EOF handled by LOAD
(`1865-1904`). The harness calls extracted production dispatch and read code;
caller memory, DTA segment copies, synthetic sectors and DPBs remain adapters.
No production source change was indicated. This is not a live DOS or physical
media test, and linking/runtime stack fit remain open.


### AH=21h and AH=27h read of the persisted short record

After writing `D1 E2 F3` to `RENAMED.DAT`, production CLOSE persists size 3
and cluster 2. Cache-cleared OPEN defaults `RECSIZ` to 128. Two extracted
AH=21h calls at `RR=0` each return status 3 with the same padded record and
retain RR. The subsequent AH=27h call uses `DS:DX=0000:5900`, DMA
`0000:6500`, and `CX=2`. Its dispatch-entry FCB is staged from the harness's
`MEMORY` caller backing, not `PSP`: drive byte 1 resolves to A:, `FILSIZ=3`,
first cluster 2, `RECSIZ=128`, and `RR=0`. It returns `AL=3/CX=1`, copies
`D1 E2 F3` followed by 125 zeroes, advances RR/NR to 1, leaves the second
record and both DTA guards unchanged, and performs no writes. A later AH=21h
and AH=27h each report EOF without changing the poisoned DTA or RR/cursor.

The prior assertion failure was in the host adapter. This fixture stored its
caller FCB in `MEMORY`, but the extracted AH=27h workhorse's generic staging
shim read `PSP`; that shim therefore supplied an empty FCB and reported EOF
(`AL=1/CX=0`). The test now selects the `MEMORY` caller adapter for this
fixture while preserving the PSP adapter used by earlier tests. It does not
change kernel code or weaken the assertion. The reference flow is
`RNDRD`/`BLKRD` -> `GETRRPOS1`/`GETRRPOS` -> `LOAD` -> `FINRND`/`FINBLK`
(`MSDOS.ASM:1410-1451`), with `LOAD` handling the short final record and EOF
(`1865-1930`). These are host-extracted production routines with synthetic
caller/sector adapters, not live DOS or physical-media evidence. Linking and
runtime stack fit remain open.

### AH=23h FILESIZE and AH=27h block read at RECSIZ=2

On the same persisted three-byte `RENAMED.DAT`, the extracted AH=23h dispatch
reports RR=2 at RECSIZ=2. Without reseeding or writing, extracted AH=27h starts
at RR=0 with CX=3 and returns AL=3/CX=2. The caller buffer is `D1 E2 F3 00`;
the third two-byte record remains untouched, and both guards remain intact.
The FCB returns the exact four-byte RR value 2, NR=2 and extent zero. A
following block read returns EOF with CX=0 and preserves RR, cursor and the
poisoned buffer. No media writes occur. This exercises extracted guest
routines with synthetic caller-memory, DMA and sector adapters. Pinned
`MSDOS.ASM:1420-1451` routes BLKRD through GETRRPOS, LOAD and FINBLK;
`LOAD` (`1865-1930`) distinguishes full, short and absent records, while
`FILESIZE` (`2573-2604`) divides the persisted byte size by RECSIZ and rounds
up. This is host evidence, not live DOS or physical-media behavior; linking
and runtime stack fit remain open.


The same persisted three-byte file is then read at `RR=0` with exact and
excess whole-record requests. `RECSIZ=1`, `CX=3` returns `AL=0/CX=3`; `CX=4`
returns `AL=1/CX=3`. `RECSIZ=3`, `CX=1` returns `AL=0/CX=1`; `CX=2` returns
`AL=1/CX=1`. Each case verifies all four RR bytes, NR/EXTENT, `D1 E2 F3`,
the untouched DTA suffix and guards. A following AH=27h at EOF returns
`AL=1/CX=0` without changing the cursor, poisoned buffer or write counters.
This runs the extracted production AH=27h dispatch against the same
`RENAMED.DAT` without reseeding. The expected status follows pinned
`MSDOS.ASM:1420-1451` (`BLKRD`, `LOAD`, `FINBLK`); caller memory, DMA and
sectors remain synthetic adapters. This is not live DOS/media, linking or
runtime stack-fit evidence.

The same persisted three-byte file exercises the competing segment and EOF
limits with `RECSIZ=2`, `CX=2`, and DMA offsets `FFFBh`, `FFFCh`, `FFFDh` and
`FFFFh`. `SETUP` applies `PARTSEG` first, reducing the record count to two,
two, one and zero (`MSDOS.ASM:1540-1582`). `LOAD` then sees three remaining
file bytes: at the first two offsets it transfers the full first record and
a one-byte partial second record, returning status 3 with `CX=2`; at `FFFDh`
it transfers only the first two-byte record and `FINBLK` returns the earlier
segment-trim status 2 with `CX=1`; at `FFFFh`, `SETUP` returns `CX=0`, and
`FINBLK` stores `RR=0`, returns status 2 and reports zero records. The
measured `(AL,CX)` pairs are `(3,2)`, `(3,2)`, `(2,1)` and `(2,0)`. The test
checks the exact payload and zero padding for transferred bytes, sentinels at
the segment end and offset zero, RR/NR/extent, and unchanged media-write
counters. This is extracted production code with synthetic segmented memory
and media adapters; it does not establish physical-media behavior, fresh
linking or runtime stack fit.


### AH=28h segment-end DMA writes on the persisted FCB fixture

The ASM-main host harness extends its real-dispatch, persisted `RENAMED.DAT`
fixture. The existing AH=15h path creates a three-byte file (`D1 E2 F3`),
then the test sets `RECSIZ=2`, `RR=0`, and `CX=2` and invokes the extracted
guest INT 21h AH=28h dispatch branch for DMA offsets `FFFFh`, `FFFDh`,
`FFFCh`, and `FFFBh`. These offsets expose one, three, four, and five bytes
through the end of the 64-KiB segment. The observed return status/count pairs
are AL/CX `2/0`, `2/1`, `2/2`, and `0/2`. Each case checks caller RR, NR and
EXTENT, preserves offset-zero sentinels, closes with the updated caller FCB,
and checks the resulting directory size: 3, 3, 4, and 4 bytes. After clearing
FCB, directory, FAT and sector caches without reseeding the volume, production
OPEN and sequential READ verify exact persisted payload bytes and zero padding;
the DTA guards and both complete 256-byte FAT copies are also compared. The
existing AH=27h segment-end read controls remain in the same fixture.

The pinned reference path is `BLKWRT` -> `GETRRPOS` -> `STORE` -> `SETUP` /
`PARTSEG` -> `FINBLK` (`MSDOS.ASM:1425-1451,1471-1581,2067-2184`). `SETUP`
trims to complete records fitting before offset wrap, `STORE` transfers the
accepted byte count, and `FINBLK` returns that count and advances RR only for
completed records before deriving NR and EXTENT. `CLOSE` persists directory
metadata and dirty FAT copies (`1013-1098`). The test invokes extracted
production dispatch and FCB routines on the host. DMA segment backing, caller
segment copies, DPBs, directory/FAT routing and physical sector operations are
adapters; it does not execute the complete interrupt handler, physical media,
a newly linked kernel, or establish runtime stack fit.

### AH=28h segment-trim versus explicit zero-count WRTEOF

On the same un-reseeded four-byte `RENAMED.DAT` fixture, `RECSIZ=2` and
`RR=1`, AH=28h with `CX=1` and DMA `0000:FFFFh` returns `AL=2`, `CX=0`.
`SETUP`/`PARTSEG` cannot fit one full two-byte record; this is a segment trim,
not a request to truncate. The test checks the saved cursor and RR bytes,
offset `FFFFh` and offset-zero guards, and unchanged media-write counters.
Production CLOSE leaves size four and cluster two; both A: FAT copies keep
cluster two at EOC. After clearing FCB, directory, FAT and sector caches, a
production OPEN and sequential reads return the original `D1 D2 D3 D4` bytes
without reseeding. A subsequent explicit `CX=0` call at the same `RR=1`
returns `AL=0`, `CX=0`, the distinct `WRTEOF` case. Production CLOSE records
size two, retains cluster two as EOC in both FAT copies, and cache-cleared
reopen returns `D1 D2`, zero-pads the rest of the record, then returns EOF
without changing the DTA or cursor; boundary guards remain intact.

The pinned source trace is `BLKWRT` -> `GETRRPOS` -> `STORE` -> `SETUP` /
`PARTSEG` -> `NOROOM` / `FINBLK` (`MSDOS.ASM:1425-1451,1471-1585,
2067-2184`), then `WRTEOF` (`2189-2225`) and `CLOSE` (`1013-1098`).
`PARTSEG` sets `DSKERR=2` and zeroes CX when no complete record fits;
`FINBLK` reports that status and derives the caller cursor. By contrast,
`STORE` reaches `WRTEOF` only when the requested CX itself is zero. This is
host execution of extracted production dispatch and FCB routines. Caller
memory, DMA, DPBs, FAT/directory caches and sector I/O are synthetic adapters;
the test does not run the complete interrupt handler or physical media, and
does not establish a fresh link or runtime stack fit.

The same harness now applies the distinction to a two-byte `RENAMED.DAT`.
With `RECSIZ=2`, `RR=257`, DMA `0000:FFFFh` and `CX=1`, the segment-trimmed
call returns `AL=2/CX=0`, retains size two and cluster 2, leaves media-write
counters and DMA-wrap guards unchanged, and resets RR/NR/EXTENT to zero. A
production CLOSE preserves that size and EOC chain. With RR restored to 257,
the same FCB and DMA offset then receive explicit `CX=0`; WRTEOF extends the file
to 514 bytes and allocates cluster 3 (`2 -> 3 -> FFFh`). Production CLOSE
persists the 32-bit directory size and both FAT mirrors. The test snapshots
packed neighboring entries, checks guards and cursor fields, clears FCB/FAT/
sector caches, and uses production OPEN plus sequential reads to verify the
`D1 D2` prefix and the EOF position. It deliberately makes no assertion about
the newly allocated gap bytes. Pinned `SETUP`/`PARTSEG`/`NOROOM`
(`MSDOS.ASM:1540-1585`) set the segment-trim result; `STORE` (`2067-2090`)
reaches `WRTEOF` only for an incoming zero CX; `WRTEOF` (`2189-2225`) locates
and allocates the target chain through `ALLOCATE` (`2362-2440`); `FINBLK`
(`1428-1451`) returns the final status/count and cursor, and `CLOSE`
(`1013-1098`) persists the directory and FAT state. This remains extracted
host code with synthetic memory and disk adapters, not live guest or physical
media evidence; fresh linking and runtime stack fit remain open.

A second comparison now starts from that same persisted 514-byte
`RENAMED.DAT`, with `RECSIZ=2`, `RR=256`, and DMA `0000:FFFFh`. `CX=1`
trims to zero whole records and returns `AL=2/CX=0`; production CLOSE retains
the 514-byte size and chain `2 -> 3 -> FFFh` in both FAT mirrors. The caller
RR, NR and EXTENT reset to zero; the segment-end and offset-zero
guards remain unchanged. After CLOSE, RR is restored to 256 and an explicit
`CX=0` enters WRTEOF and truncates to exactly 512 bytes. CLOSE then
persists cluster 2 as EOC and releases cluster 3 in both A: FAT copies. The
test captures packed neighbors, clears FAT/FCB/sector caches, reopens through
production OPEN, reads four full 128-byte records, checks the `D1 D2` prefix,
and verifies immediate EOF with DTA guards intact. It does not assert gap
contents or force a flush. Pinned `SETUP`/`PARTSEG`/`NOROOM`
(`MSDOS.ASM:1540-1585`) derives the trim result; `STORE`
(`2067-2090`) jumps to WRTEOF only for explicit zero CX; `FINBLK`
(`1428-1451`) writes RR, NR and EXTENT; `WRTEOF` (`2189-2225`) releases the
suffix; and `CLOSE` (`1013-1098`) commits directory and FAT state. This is
still host-extracted guest logic with synthetic caller memory, DMA and disk
sectors, not guest or physical-media execution. Fresh linking and runtime
stack fit remain open.


The same persisted 512-byte `RENAMED.DAT` now exercises a nonzero AH=28h
append without reseeding. With `RECSIZ=2`, `RR=256`, `CX=2` and DMA
`0000:FFFDh`, `SETUP`/`PARTSEG` permits one record and reports `AL=2/CX=1`.
`FINBLK` returns `RR=257`, `NR=1`, `EXTENT=1`; the FCB size becomes 514
bytes. The test checks the in-segment payload and guards at `FFFC`, `FFFF` and
wrapped offset zero. It retries the remaining record at safe DMA using the
staged-out caller FCB cursor, without resetting RR. That call returns
`AL=0/CX=1`, advances the cursor to `RR=258`, and grows the FCB size to 516.
Production CLOSE persists the directory size and chain `2 -> 3 -> FFFh`;
cluster 3, freed by the preceding truncation, is reallocated in both FAT
copies, and packed neighboring entries remain unchanged. After clearing FAT,
FCB and sector caches, production OPEN verifies the `D1 D2` prefix, then AH=27h
reads exactly the four distinct appended bytes at offsets 512-515 and the next
read returns EOF with a poisoned DTA unchanged. No contents are assumed for
bytes between the old EOF and the appended records. Pinned `SETUP`/`PARTSEG`
(`MSDOS.ASM:1471-1590`), `BLKWRT`/`STORE` (`1420-1451,2067-2184`),
`FINBLK` (`1428-1451`), `ALLOCATE` (`2362-2440`) and `CLOSE`
(`1013-1098`) define the path. This exercises extracted production guest
routines with synthetic DMA, caller memory and disk sectors, not guest
execution, physical media or runtime stack fit.

### DIR parser and root search integration

`tools/test-command-dir-host.sh` runs the extracted kernel AH=29h parser from
production `src/main.and` through production `do_dir` in `command/src/main.and`.
It first checks exact 12-byte drive/name/extension patterns for empty, `B:`,
`foo`, `foo.`, `foo.txt`, `*.TXT` and `ab?c.??t` arguments. The integrated
fixture then sends the resulting saved FCB through production `fcb_search` and
`fcb_find_first`/`fcb_find_next` against a synthetic root sector. Entries
include extensionless `FOO` (size 1), hidden `FOO.HID`, `OTHER.BIN`,
`FOO.TXT` (size 17), deleted `GONE.TXT`, `OTHER.TXT` (size 6), an end marker,
and a matching entry after that marker. Exact `do_dir` output checks `foo`
selecting `FOO` then `FOO.TXT`, `foo.` selecting only `FOO`, and `*.txt`
selecting `FOO.TXT` then `OTHER.TXT`; `missing` emits exactly `File not found`.
The fixture therefore checks the parser, actual saved search cursor, root
matching, DTA results, hidden/deleted filtering and end-marker stop together.
The existing formatter, exact-byte date/time rows, normal mode, `/W`, and `/P`
boundary controls remain. Directory-sector reads are synthetic adapters; this
is host-extracted guest source, not physical disk I/O, guest COM execution,
The integrated fixture now routes AH=11h/12h host calls through extracted production `fcb_drive` and `fcb_search`, replacing the former drive-zero-only adapter. Separate A: and B: DPBs use root sectors 4 and 10. Their matching `FOO.TXT` entries have distinct sizes 17 and 29 bytes; B: also has `BAR.TXT` at 31 bytes. Exact output checks unqualified lowercase `foo.txt` on default A:, `B:foo.txt`, lowercase `b:foo.txt`, and drive-only `B:` listing only the two B: files. The fixture retains the previous matching, parser, end-marker and formatter cases. Pinned `MSDOS.ASM:2494-2524` has SRCHFRST call GETFILE and SAVPLCE save the drive pointer and entry before copying the root result to DTA; `2554-2570` has SRCHNXT restore DRVBP and the saved cursor before continuing. `COMMAND.ASM:1029-1059,1128-1153` parses the default `*.*` pattern and routes each CATALOG result through SRCHFRST/NEXT. Drive changes occur between DIR calls here; independent saved-DPB interleaving remains covered by `test-asm-main-host.sh`. This is synthetic host evidence, not physical-media or guest execution.

fresh linking or runtime stack-fit evidence.
A separate full-root fixture fills all 32 entries across two 512-byte sectors
with no zero end marker. Its only `LAST.BIN` is slot 31; exact DIR output, one
listed file, cursor 31 followed by `FFFFh`, and both sector bounds are checked
through `do_dir`, the production AH=29h parser, and production
`fcb_search1112`. A deliberate negative control sets the DPB `maxent` to 31
and confirms the last slot is excluded; a full-root no-match case reaches
`FFFFh` after scanning both sectors. The read adapter fails on any sector
outside the two-sector root. The read-only reference check follows
`MSDOS.ASM:648-683` (`MAXENT` limits `GETENTRY`/`NEXTENTRY`) and
`COMMAND.ASM:1029-1153` (`CATALOG`, `SRCHFRST`/`SRCHNXT`). These are synthetic
host checks, not physical disk I/O or guest execution. Guest COMMAND execution,
runtime stack fit, and C01/#80 guest verification remain open.
The attribute fixture now checks exact normal and wide DIR output over seven
matching records. Read-only (`01h`) and archive (`20h`) bits do not hide a
match; hidden (`02h`), system (`04h`) and combined (`06h`) entries are omitted
for an ordinary FCB. Exact `HID.BIN` and `SYS.BIN` queries return `File not
found` and save `FFFFh`. Four visible matches produce saved cursor trace
`0,1,2,3,FFFFh` in both output modes. The host trace capacity is eight and its
count resets with each fixture command, so the final exhaustion cursor is not
lost behind earlier searches. Extended AH=11h/12h search with mask `06h`
returns all seven entries, checks each entry attribute and saved cursor, and
finishes at `FFFFh`. Its DTA attribute is byte 19: SAVPLCE writes the drive
byte first, then copies the raw 32-byte directory entry. A scratch negative
control marks the first visible record hidden. Both normal and wide DIR then
omit it, while the extended mask still returns it. Pinned
`MSDOS.ASM:580-628` compares name bytes and filters only hidden/system bits;
`2494-2570` saves and resumes the entry cursor and copies the result to DTA.
These checks use extracted guest routines and synthetic root sectors; they do
not verify guest COMMAND execution or runtime stack fit.



The trailing-dot result follows the pinned source rather than a special-case
assumption. `COMMAND.ASM:1031-1040` seeds all eleven name/extension bytes with
`?` and calls INT 33h function 41h with `AL=0Dh`. In `MSDOS.ASM:3190-3228`,
`NAMBIT` and `EXTBIT` select preserved defaults; both bits are set in `0Dh`.
For `foo`, no dot means MAKEFCB never replaces the seeded extension, so first
search receives `???`. For `foo.`, MAKEFCB consumes the dot and calls
`MUSTGETWORD`; `GETLET` sees the terminator and `FILLNAM` writes three spaces.
The AndLang parser now clears the extension to spaces when the explicit dot
opens an empty extension field. The exact first-search bytes therefore differ:
`foo` has drive 0, name `FOO` plus five spaces, extension `???`; `foo.` has
drive 0, the same name, and extension three spaces. The source path is
`MSDOS.ASM:3249-3279` (`GETWORD`, `MUSTGETWORD`, `FILLNAM`).

The switch regressions now exercise exact root-search output for `foo.txt /W`,
`foo.txt/w`, `foo.txt /P`, `foo.txt/p`, `foo.txt/Q/W` and
`b:fOo.TxT /p /w`, then issue a plain DIR and verify the switch state resets.
The fixture restores `FOO.TXT` after its earlier wildcard/end-marker case had
replaced that root slot with `OTHER.TXT`; case 103's initial `File not found`
was therefore a fixture-order failure. Cases 105 and 106 then exposed scanner
behavior: the post-pattern scan skipped over a slash inside a token and stopped
at an unknown switch instead of continuing to a later recognized switch. The
scanner now advances through every argument byte, collects `/W` and `/P`
case-insensitively, and ignores other switch letters while continuing. This
matches pinned `COMMAND.ASM:814-835` `SWITCH`, which consumes switch letters
and continues after an unrecognized letter, and `CATALOG`'s `/W` and `/P`
checks at 1045-1053 and 1128-1153. The extracted host fixture runs the parser,
production `do_dir`, `fcb_search` and synthetic root sectors; it does not
establish guest COM execution, fresh linking or runtime stack fit.

### DIR reserved-device search

The integrated `tools/test-command-dir-host.sh` now extracts production
`device_id` and its device constants before compilation instead of stubbing
lookup. Exact output checks cover `NUL`, `CON.TXT` and `NUL.*`; `NUL`'s returned
33-byte DTA is checked byte-for-byte, its AH=12h call exhausts to `FFFFh`, and
all three searches must perform zero directory-sector reads. `NUL1.TXT` is a
near-name control: it returns `File not found` only after the production root
search reads a directory sector.

Pinned `MSDOS.ASM:516-543` (`DEVNAME`) compares a four-byte device name and
checks only the remaining four bytes of the eight-byte FCB name for spaces;
the extension is not part of the device check. `SRCHFRST`/`SAVPLCE`
(`2494-2533`) route the device result through `SRCHDEV` (`2535-2550`), which
writes the zero drive byte, device spelling, blank remainder and zeroed
metadata. `SRCHNXT` (`2554-2570`) sees the negative device cursor and exhausts
through `KILLSRCH1`. `COMMAND.ASM:1029-1059,1128-1153` (`CATALOG`,
`SHOWDIR`, `SCROLL`) consumes that first result and next-search exhaustion.
The parent kernel at `abde5301664ff837a159e9ffb21d0c6c17450e56` fails the new
NUL output assertion with a 14-byte `File not found` result instead of the
42-byte device listing. The guest now matches the reference by ignoring the
extension during device recognition, emitting a blank extension in the DTA,
and marking the saved device cursor for AH=12h exhaustion. This is extracted
host evidence with synthetic roots, not guest COMMAND execution, physical
media, fresh guest linking or runtime stack-fit evidence. C01 and #80 guest
verification remain open.

The synthetic root now contains both `NUL.TXT` (disk size 73) and `NUL1.TXT`
(size 91). The production `do_dir` -> AH=29h parser -> AH=11h/AH=12h search
path asserts exact rows and cursor order for `NUL.TXT`, `NUL.*`, `NU?.TXT`,
`*.TXT`, `NUL1.TXT` and `NUL?.TXT`. Exact `NUL.TXT` and `NUL.*` return the
zero-size device row without directory reads; wildcard and near-name patterns
return disk rows with positive reads, including size 73 for wildcard `NUL.TXT`.
Search results exhaust to `FFFFh` in directory order. The size-73 fixture is
also a negative control: changing only that disk size to 74 in a scratch copy
leaves the device result intact and fails the wildcard row assertion. Running
the complete host suite with both sources checked out from parent
`740847045a9ef60f2165465d94f6b15fae98ca4f` produces the same passing results,
so no production change is indicated by this collision case.


BUFIN template validation now runs through extracted production `buffered_input`
with BIOS adapters. For capacity 8, a length-7 template ending in CR is reused
by ESC/U and stores `ABCDEFG\r`; the fixture checks exact echo, three consumed
keys, zero final cursor and caller/output guards. Length 3 with no CR at the
length offset, CR misplaced one byte later, length equal to capacity (8),
length above capacity (FFh), and zero length with CR are each exercised through
ESC/U. Invalid templates are not copied; zero length is accepted as an empty
template. Capacity zero remains a no-input return. This matches pinned BUFIN:
`AL=0` returns at `MSDOS.ASM:2711-2712`; template reuse is enabled only when
`AL > BL` and `[BX+SI]` is CR (`2713-2718`), then `DL=AL-1` reserves CR
(`2720-2723`). These tests check storage, echo, input consumption, cursor and
guards using host-extracted source; they do not establish guest execution or
stack fit. #80 guest verification still needs to connect runtime stack fit,
and C01 remains open.

The full-buffer template test now checks a rejected typed byte in insert and
overwrite mode after moving the template cursor off zero. Each run starts with
capacity 8 and template `ABCDEFG\r`, advances with ESC/V, enters insert mode,
and types `1234567` to fill the seven text positions while template bytes remain.
The rejected `X` produces BEL without echo or input loss; Backspace frees one
slot and ESC/U exposes the retained cursor by copying `B`. The insert case uses
ESC/V once; the overwrite case starts at template position two, exits insert
mode before the rejected byte, then Backspace moves the accepted cursor back to
position one. Both store length 7, `123456B\r`, consume 16 and 20 scripted
bytes, and emit exactly `31 32 33 34 35 36 37 07 08 20 08 42 0D` from column 4,
ending at column zero. Caller bytes after CR and output sentinels remain intact.
Pinned `SAVCH` compares `DH` with `DL` before `STOSB` or advancing `SI/BH`
(`MSDOS.ASM:2748-2760`); `BUFFUL` emits BEL and returns to `GETCH` without
changing the template position (`2762-2765`). These production-function tests
also include a targeted negative that advances the cursor on overflow and fails
on the expected `B` after recall. They exercise host-extracted routines, not
guest execution or runtime stack fit. #80 guest verification still needs to
connect runtime stack fit, and C01 remains open.
Physical-newline cancellation now checks `STARTPOS` across `PHYCRLF` and the
`KILNEW` restart. Starting at column 5 with template `OLD`, the fixture enters
`A`, LF, `B`, ESC/E, then reads Tab at column 5, reaches column 8, backspaces
the tab, enters `X`, and uses ESC/U. The final buffer is length 3, `XLD\r`,
showing that cancellation reset the template cursor without changing the
original template. The captured 28 bytes are `41 0D 0A 42 5C 0D 0A`, eight
spaces, three `08 20 08` erase sequences, and `58 4C 44 0D`. It consumes all
11 input bytes, reads LF-following `B` at column 0, reads the first key after
ESC/E at column 5, and checks the Tab/backspace columns 8/5 plus input, output
and caller-buffer sentinels. Pinned `NEWLIN` saves `STARTPOS` (`MSDOS.ASM:2724-2731`);
`PHYCRLF` emits CR/LF and returns to `GETCH` without resetting it (`2799-2801`);
`KILNEW` calls CRLF, pads with `STARTPOS` through TAB, then enters NEWLIN
(`2803-2811,3100-3108`). This is extracted host production code, not guest
execution or runtime stack-fit evidence. #80 guest verification still needs
to connect runtime stack fit, and C01 remains open.

The AH=0Bh and AH=02h controls follow pinned `STATCHK`, `OUT` and `CONSTAT`
(`MSDOS.ASM:3017-3042,3122-3126`). Both status and output call `STATCHK`.
With Ctrl-S, it consumes Ctrl-S and one resume byte; AH=0Bh then reports
`AX=0BFFh`, while AH=02h emits its pending character afterward. The active configuration selects `TOGLPRN` false (`MSDOS.ASM:58`; the IBM
branch selects true at line 51). `INCHK` (`3039-3075`) sets PFLAG on Ctrl-P
and clears it on Ctrl-N. A Ctrl-P resume enables printer echo; a Ctrl-N resume
disables it, so pending `Z` is not sent to the printer. The fixture leaves its following `B` sentinel
queued after each resume. An ordinary `B` at the queue head remains untouched
by status and output. It checks the exact AX results, BIOS poll/peek/read/output
order, output bytes, cursor, printer bytes and guards. With no resume key
queued, pinned `INCHK` calls blocking `BIOSIN` again; the host adapter exits on
an unexpected empty read rather than modeling a keyboard wait.

The same fixture now extracts the production AH=01h, AH=07h and AH=08h
branches with the input/output helpers. For AH=01h, Ctrl-P then `A` returns
`0141h`, consumes two keys, echoes `A`, and prints `A`; two Ctrl-P bytes leave
PFLAG on, and the following `A` is also printer-echoed while `B` remains
queued. Ctrl-N then `A` returns `0141h`, clears PFLAG, echoes `A` without
printer output, and leaves `B` queued. For AH=08h, Ctrl-P then `A` returns
`0841h` and sets PFLAG without display or printer output; Ctrl-N then `A`
returns `0841h`, clears PFLAG, and leaves `B` queued. Raw AH=07h returns Ctrl-P
as `0710h` or Ctrl-N as `070Eh`, changes no PFLAG, emits no bytes, and leaves
the following `A` queued. Pinned `CONIN` (`MSDOS.ASM:3129-3133`) calls `IN`
then `OUT`; `IN` (`3138-3141`) loops through `INCHK`, while `RAWINP`
(`3156-3158`) calls BIOSIN directly. `LEAVE` (`324-343`) restores the caller's
AH and returns the service result in AL. Each case checks the remaining queue,
output sentinels and exact AX. A targeted external-scratch variant that
incorrectly toggles PFLAG on Ctrl-P fails assertion 215 on the second Ctrl-P. The complete parent source
at `8209383` matches the pinned active configuration for these cases. These
are host-extracted routines and dispatch branches with BIOS and machine-memory
boundaries only, not guest execution or runtime stack-fit evidence. #80 guest verification still needs to connect runtime
stack fit, and C01 remains open.


INT 21h AH=03h follows pinned `READER` (`MSDOS.ASM:432-436`): `STATCHK` runs before `BIOSAUXIN`. With one ordinary keyboard byte pending, the observed host-adapter trace is `[BIOSSTAT, BIOSPEEK, BIOSAUXIN]` (`[1,4,6]`); BIOSSTAT reports ready, BIOSPEEK sees the ordinary byte, and STATCHK leaves it queued. Ctrl-S resume traces `[1,4,2,2,6]`: status, peek Ctrl-S, consume Ctrl-S, consume Ctrl-P or Ctrl-N, then read AUX. Printable `41h`, NUL `00h`, and high-bit `E1h` results return `AX=03xxh`, preserve pending ordinary keys and leave PFLAG, cursor, console output and printer output unchanged. Two retry controls return BIOS words `8041h` then `6000h`, and `E000h` then `60E1h`; AH bit 7 marks each first response as an error, and its payload is ignored. `6000h` proves that a successful NUL is accepted even with AH bit 0 clear. Each case observes `[1,4,6,6]`: one STATCHK poll, one keyboard peek, and two INT 14h AUX reads. AH=03h returns the second word's AL, preserves AH, consumes no keyboard input and changes no output state. The AUX adapter bounds scripted reads and exits with status 98 on exhaustion. The pinned DOS source specifies the `STATCHK` then `BIOSAUXIN` order, but not firmware timeout/status behavior. The AndLang adapter retries BIOS INT 14h AH=02h while AH bit 7 is set and restores that function number before each call because returned AH replaces it. The parent-source negative control with bit-7 error responses fails because it accepts the first raw AL instead of retrying. This is source-extracted host evidence, not guest INT 21h or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.


### AH=28h FCB CON/PRN block-write output host fixture

The pinned `MSDOS.ASM:2011-2045` `WRTDEV` path loads the DMA once for a block request. `WRTCON` compares each byte with Ctrl-Z before calling `OUT`; `WRTLST` similarly checks before `LISTOUT`, while AUX calls `AUXOUT` before its Ctrl-Z test. `ENDWRDEV` restores the saved `RECCNT` into CX (`2042-2046`), so stopping device output does not reduce the number of records credited to the FCB. `OUT` and its control-character path (`3017-3030,3100-3110`) update the column, expand TAB to the next eight-column stop, poll `STATCHK`, and echo each resulting byte to BIOSPRINT only when PFLAG is set.

`tools/test-fcb-nul-sequential-host.sh` extracts production OPEN, AH=28h block write, `write_device`, `con_out` and `statchk`. Only BIOS output/status and segmented-memory endpoints are adapters. For CON, an eight-byte/two-record request starts at column 5 with `A`, TAB, `B`, Ctrl-Z, then marker-following data. Both PFLAG-off and PFLAG-on requests emit display bytes `41 20 20 42`, expand TAB from column 6 to column 8, and finish at column 9. Printer output is empty with PFLAG off and exactly `41 20 20 42` with PFLAG on. Ctrl-Z and later bytes do not appear; each call still returns AL/CX `00h/2`, RR=2, NR=2, extent=0. A marker-free follow-up outputs its complete four-byte request. The fixture checks DMA sentinels, input bytes, BIOS polls/reads, and zero disk/FAT/directory I/O. For PRN, production sequential and block writes check raw TAB, first-Ctrl-Z exclusion across records, and a following marker-free request; output bytes are compared directly with the captured payload.



### AH=27h AUX block read at the segment boundary

The focused NUL/AUX fixture opens AUX through production `fcb_open` and calls the extracted AH=27h workhorse. With `RECSIZ=4`, `RR=127`, `CX=2` and DMA offset `FFFDh`, pinned `SETUP`/`PARTSEG` (`MSDOS.ASM:1471-1585`) trims the transfer to zero whole records. The result is status 2/count 0, with RR, NR and extent reset to zero and DEVID and every DTA guard unchanged; AUX request and response positions remain zero. With RR restored to 127, the same two-record request at `FFFCh` fits one record and consumes exactly four scripted AUX bytes (`41 42 43 44`), returning status 2/count 1 and advancing the same FCB to RR=128, NR=0, extent=1. Without resetting the AUX script, the returned FCB retries the remaining record at safe DMA offset `7000h` with `CX=1`, receives `E1 F2 17 28`, and returns status 0/count 1 at RR=129, NR=1, extent=1. The script supplies raw AX words `6041h,6042h,6043h,6044h,60E1h,60F2h,6017h,6028h`; each call uses selector AH=02h and DX=0. Request totals are 0, 4 and 8. An initial test attempt requested two records on the final safe-DMA retry, causing the adapter to reject request 9 (exit 249) with selector AH=02h, port 0, responses used/available 8/8, and no ninth response word; changing only that retry to `CX=1` matches the one outstanding record. This is extracted production host evidence with scripted BIOS and segmented-memory adapters, not guest execution, UART behavior or runtime stack-fit evidence. #80 guest verification still needs to connect runtime stack fit; C01 remains open.

The same fixture checks PRN input separately from AUX and NUL. Pinned `OPENDEV` (`MSDOS.ASM:909-930`) stores PRN's device ID, while `READDEV` (`1817-1829`) routes PRN to `ENDRDDEV` without calling `AUXIN`; `ENDRDDEV` (`1808-1815`) leaves the device ID active on the ordinary EOF path. Three sequential reads return status 1, preserve the poisoned 128-byte DTA and guard bytes, retain PRN DEVID and the seeded extent/NR cursor, and issue no disk, FAT, directory, console, AUX or printer output. An AH=27h request for two records returns status 1 and actual count 0, leaves the DTA untouched, and derives NR/extent from the supplied RR as FINBLK does. The same opened PRN FCB is then reset and used by the existing sequential and block write cases, which check raw TAB, Ctrl-Z exclusion, exact printer bytes and cursor/count results. NUL's same-name disk control and AUX's scripted input checks remain separate. This is extracted host evidence with BIOS and segmented-memory adapters, not physical printer or guest execution. #80 guest verification still needs to connect runtime stack fit, and C01 remains open.
