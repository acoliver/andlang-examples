## Direct random FCB I/O

`fcb_read_random` and `fcb_write_random` read the requested record number from RR and leave NR and extent identifying that record, without applying the block-I/O increment. `RNDWRT` and `RNDRD` call `GETRRPOS1` and enter `FINRND` directly; `FINBLK` alone increments AX:DX for a nonzero block count. A zero-count block write follows `STORE` to `WRTEOF`: it sets size to RR*RECSIZ, keeps the cluster containing the final byte, releases later clusters, releases the whole chain at RR zero, or allocates through the target cluster when extending. Extension allocates clusters but does not zero-fill the intervening bytes, matching `ALLOCATE`/`WRTEOF`; this port supports only the FAT12 cluster range and 32-bit byte positions representable by its FCB. RR remains at the request, NR and extent derive from RR, actual count is zero, and the caller's DTA is untouched. The operation updates the file date/time and dirty state. `SETUP` ignores RR's high byte when RECSIZ is 64 or greater. Nonzero random writes support record sizes 1 through 600, reject positions beyond EOF rather than creating gaps, permit writing exactly at EOF, and retain allocation and dirty state when a later flush or close fails. The caller must provide writable FCB storage through byte 36 and a DTA at least RECSIZ bytes long for nonzero transfers. `fcb_read_random_block` and `fcb_write_random_block` are direct APIs with caller-supplied DTA capacity; they are not wired to INT 21h dispatch. Segmented large-address translation and DTA segment-boundary handling are not implemented.

# MS-DOS 1.25 in Andlang

A from-scratch reimplementation of the MS-DOS 1.25 kernel, written in
[Andlang](https://github.com/acoliver/andlang) and compiled freestanding to
16-bit real-mode x86 machine code. The spec is Tim Paterson's original
MS-DOS 1.25 assembly listing (4030 lines); this is a behavioral port, not a
line-by-line translation.

The hosted probe runs as a program under DOS and accesses BIOS drive 0 through
INT 13h. It does not install INT 20h or INT 21h vectors. The source contains
primitive implementations for BIOS access, BPB parsing, FAT12 operations,
root-directory scanning, FCB initialization, and cluster allocation, but the
port is incomplete and those helpers are not equivalent to a complete DOS
kernel. `build.sh` also assembles a FAT12 boot sector (`boot/boot.asm`) that
loads `DOS125.COM`; booting that image with the ported kernel is not currently
validated.

## Implemented primitives

- BIOS drive geometry and sector access through INT 13h.
- BPB-derived drive geometry and FAT12 entry decoding/encoding.
- Root-directory name search and FCB initialization from a directory entry.
- Direct-call FCB open, regular-file create/truncate, sequential reads, and sequential record writes using the FCB record size, with an explicit caller-owned DTA.
- Writable FCB close with buffered sector, directory metadata, and FAT-copy updates.
- In-memory FAT cluster allocation.

## Files

- `src/main.and` — the kernel, in Andlang (~1800 lines).
- `boot/boot.asm` — 8086 boot sector (NASM): BPB parse, root-directory
  scan for `DOS125  COM`, FAT12 chain walk, cluster load to `0000:0100`,
  jump to the kernel.
- `andlang.toml` — package manifest.
- `build.sh` — emit the kernel C, compile it with OpenWatcom (EXE for hosted
  runs, COM for the boot sector), assemble the boot sector with NASM, and
  construct the bootable FAT12 floppy image.
- `tools/mkboot.and` — lays out the FAT12 image from scratch in Andlang
  (BPB patched into the assembled boot sector, FATs, root directory, data).
  Uses `std.fs.read_bytes` / `std.fs.push_byte` for binary I/O. The image is
  never stored in the repo; it is rebuilt on every run.

## Build

Requires the Andlang compiler, OpenWatcom (`wcc`/`wlink`, 16-bit DOS target),
and NASM. OpenWatcom is a Linux x86 toolchain, so the build runs it under
Docker with `--platform linux/amd64` (NASM likewise, installed in the same
container).

```sh
./build.sh                 # builds build/dos125.exe, dos125.com, and dos125.img
```

Set `ANDLANG` to the compiler binary and `OW` to a directory containing the
OpenWatcom distribution if they are not on the default paths.

## Run

The kernel runs as a hosted program under DOSBox. The floppy image carries a
real boot sector, but DOSBox Staging's `imgmount` does not execute boot
sectors from a mounted image (its `boot` command only re-boots an already
running DOS), so the hosted path is what is validated here:

```sh
# Hosted run (writes probe output files to the mounted dir):
dosbox            # then: mount c <dir>, c:, dos125.exe
```

The checked-in hosted validation runner builds a fresh executable, mounts a
disposable copy of `dos-port/fdrun.img` as BIOS drive 0 (A:) and a separate
small directory as C:, then checks the result file plus before- and after-program markers:

```sh
python3 tools/validate-hosted.py
```

This is a hosted regression suite, not a recovered historical specification.
It checks primitive probes P00-P13, including drive geometry, BPB, FAT12,
root-directory access, FCB initialization, allocation, and invalid-drive
status. Direct-call FCB probes check missing-file open and preservation of all
37 FCB bytes, 64/128/600-byte reads, partial-record zero fill, EOF, and NR 127
extent rollover. Separate disposable images exercise premature chain end,
out-of-volume links, 128-byte overwrite, 600-byte writes across sector and
cluster boundaries, append exactly at EOF with cluster allocation, and a
read-only disk write failure. The writer cases extract the resulting file by
following each FAT copy independently and compare complete bytes, directory
size, cursor, status, and DTA guards. Zero-count block-write cases cover
truncation inside and at a cluster boundary, empty and unchanged lengths,
extension beyond EOF without zero-fill assumptions, read-only media, malformed
chains, and allocation exhaustion. They compare the complete FAT mirrors,
retained/released clusters, surviving contents, unrelated files, caller memory,
and the source image hash. The runner records the source image SHA-256; each
run stores its executable, fixtures, DOSBox configuration, and outputs under a
unique `build/` subdirectory. The original floppy image is read-only input.

The suite validates only these primitives and the hosted execution path. It
does not establish a faithful or complete DOS 1.25 port.

## Direct FCB operations

`fcb_open` accepts an eleven-byte space-padded root filename in the FCB and
uses `find_file`/`open_ent` to populate the DOS 1.25 FCB fields. It retains the
name, initializes the 128-byte record size and file position fields, and loads
the drive FAT. The reference `DOOPEN` routine initializes those same fields
from the directory entry (`MSDOS.ASM`, `OPEN`/`DOOPEN`, lines 871-905).

`fcb_read_seq` reads one record of the size recorded in RECSIZ to the
caller-supplied DTA, advances NR and EXTENT, and traverses the FAT chain from
FIRCLUS. It returns 0 for a full record, 3 for a final partial record
(zero-padding unused bytes), 1 at EOF, and 0xFF for disk or malformed-chain
failure. This follows the reference `SEQRD`, `LOAD`, `EOFERR`, and `SETNREX`
paths in `MSDOS.ASM` (lines 1396-1451 and 1521-1586). The reader bounds cluster
walks using the drive's maximum cluster and validates every required link
before copying record bytes into the DTA. This keeps a chain error from
partially modifying the caller's buffer.

Hosted direct-call probes check independent data and cursor expectations for
64-, 128-, and 600-byte records, including a 17,000-byte noncontiguous fixture,
the NR 127 to NR 0 transition, two subsequent reads, partial-record zero fill,
EOF, premature chain termination, out-of-range links, and DTA sentinels.
`fcb_write_seq` writes one caller-supplied record at the current sequential
position and advances NR/EXTENT. It currently accepts RECSIZ values 1 through
600 as an implementation limit, not a DOS 1.25 limit. Positions beyond EOF
are rejected; writing at exact EOF is supported. The DTA is a raw pointer, so
the caller must provide at least RECSIZ readable bytes. The hosted writer
probes allocate a RECSIZ-sized payload between guard bytes. Writes may remain
buffered until another sector is needed or `fcb_close` runs. The observed
read-only disk case returns success from the buffered write, then fails close
while retaining dirty buffer state and the advanced FCB cursor; the runner
checks the image remains unchanged. A write failure is therefore not required
to occur at the write call itself.

`fcb_close` returns success immediately for a clean FCB. For dirty files it
flushes the sector, writes dirty FAT copies, then updates the directory entry.
A failed FAT write leaves the dirty FCB and FAT cache available for retry; a
failed directory write leaves the FCB dirty so close can be retried after the
FAT commit.

`fcb_create` accepts a direct, standard 37-byte FCB for a root-directory
regular file. It rejects extended FCB markers, wildcard characters, invalid
drives, and existing read-only, hidden, system, volume-label, or directory
entries. It initializes a new entry with archive attributes, zero size and cluster,
and a timestamp from `date16()`, then fills the caller's FCB using the same
initialization as open. Creating an existing regular file truncates it: the
FAT chain is checked for valid, bounded links and released before the zero-size
entry is written. Malformed, cyclic, prematurely terminated, or out-of-range
chains fail rather than being freed. Directory exhaustion and disk errors are
returned as failures. Device names/extended FCB handling are not implemented.

Hosted isolated guest cases exercise create-new -> write -> close -> reopen ->
read and create/truncate -> write -> close -> reopen/read. The host independently
checks directory metadata, both FAT copies, released clusters, and file bytes.
The writer currently accepts RECSIZ values 1 through 600 and positions at or
before EOF only; it does not create sparse gaps. A write failure can be deferred
to close when data is buffered. `fcb_write_random_block` accepts a requested
record count, DTA capacity, and actual-count output; it writes sequential records
starting at RR and returns the number of complete records accepted before an
error. Its guest probe checks multi-record overwrite, independent full-file and
FAT-copy comparisons, neighbor preservation, guards, capacity rejection, RR/NR
advance, and close. Separate guest cases append across a cluster boundary,
check new chain allocation and both FAT copies, verify RR/extent/NR rollover,
and reject a read-only target without changing the image. A write-protected-media
guest confirms completed records can be buffered before close reports failure,
with the image unchanged. Partial allocation exhaustion is not yet covered.

DOS 1.25 `STORE` routes a zero count to `WRTEOF`, which sets file size to the
byte position represented by RR and releases clusters after that point. The
block-write API explicitly returns 0xFF for zero count and leaves the file and
cursor unchanged; chain truncation is not implemented. These direct-call
operations are not integrated INT 21h services. Device reads remain out of
scope. This work does not claim full DOS compatibility. Direct-call `fcb_rename`
accepts two standard FCBs for the source pattern and destination template. It
supports `?` source matching and destination substitution by the matching
source byte at the same 8.3 position, checks the full root for collisions, and
changes only the eleven directory name bytes. This follows DOS 1.25
`RENAME`/`MOVNAME`/`NEWNAM` (MSDOS.ASM lines 759-845): the second name begins
at input-FCB offset 6 because `MOVNAME` has already advanced SI past the drive
byte before `RENAME` adds five. This direct-call API uses a separate normal
FCB for that name instead of the interrupt ABI's overlapping offset-6 layout.
Extended FCBs, drive-qualified paths, device sources/targets, and subdirectories
are rejected or unsupported. Root directory entries with volume-label or
directory attributes are skipped as sources; read-only regular files can be
renamed. Disk read/write status is returned unchanged. Wildcard processing is
not atomic if a later directory write fails. Hosted isolated tests cover exact
rename, wildcard substitution across sectors, collisions, missing sources,
invalid/device names, read-only file attributes, and write-protected media.
Direct-call `fcb_delete` deletes exact or `?`-wildcard matches from the root directory,
using the search attribute rules for hidden/system entries and excluding
volume labels and directories. Extended FCBs and DOS device names are rejected.
Each regular-file chain is bounded and validated before it is released. Matches
are committed in directory-search order, so a later directory/FAT write error
can leave earlier matches deleted; deletion is not atomic. A missing match and
malformed chain return failure. Direct-call `fcb_find_first` and
`fcb_find_next` implement the regular
37-byte FCB root-directory path corresponding to DOS 1.25 INT 21h functions
11h and 12h (17 and 18 decimal in the assembly dispatch table). They accept
an explicit 33-byte DTA pointer. Success writes the drive byte followed by
the complete 32-byte directory entry. The FCB's FILSIZ
word (offset 16) records the matching root-entry index; DRVBP (offset 18)
records the DPB offset. Each FCB therefore carries an independent continuation.
Find-next resumes after that entry. A missing first match or exhausted
continuation returns 0xFF and sets FILSIZ to 0xFFFF; failure leaves the DTA
untouched. Caller fields outside these search-state words are preserved.

Search compares all eleven padded name bytes, with `?` matching one byte.
Deleted entries (0xE5) are skipped. A zero first byte terminates the scan even
if later root slots contain data. Attribute filtering follows the reference
FINDNAME check for hidden/system bits 1 and 2: those entries are eligible only
when the corresponding bit is included in the search attribute mask. Other
attribute bits do not filter. The implementation covers root-directory regular
FCBs only. Extended FCB device expansion and the reference's named-device
search result layout are unsupported; it does not emulate modern handle-based
function 4Eh. Real-mode segment:offset DTA mapping and the interrupt dispatcher
remain unvalidated. Hosted search cases independently check full DTA bytes,
FCB continuation state, sector-boundary traversal, filtering, deleted entries,
the end marker, and exhaustion. Other status behavior remains validated only
for the listed cases, not as full DOS 1.25 error/status equivalence.

This remains a work in progress, not a whole-kernel or DOS conformance test.
The bootable image has not been validated by booting the ported kernel;
hosted probes deliberately leave INT 20h and INT 21h vectors uninstalled.

## Spec

The reference is the MS-DOS 1.25 source listing. The INT 21h dispatch table
and the FAT12/FCB routines were ported from it. Program loading is out of
scope: MS-DOS 1.25 has no INT 21h function 4Bh (EXEC) — that arrived in DOS
2.0, and loading programs was the shell's job, so there is no loader here.