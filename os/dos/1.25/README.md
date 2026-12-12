# MS-DOS 1.25 in Andlang

A from-scratch reimplementation of the MS-DOS 1.25 kernel, written in
[Andlang](https://github.com/acoliver/andlang) and compiled freestanding to
16-bit real-mode x86 machine code. The spec is Tim Paterson's original
MS-DOS 1.25 assembly listing (4030 lines); this is a behavioral port, not a
line-by-line translation.

The kernel is a hosted DOS program: it installs its own INT 20h / INT 21h
vectors, talks to the BIOS through INT 13h and port I/O, and implements the
FAT12 disk layer and the FCB file-management API that MS-DOS 1.x exposed.
`build.sh` also assembles a real FAT12 boot sector (`boot/boot.asm`) that
locates `DOS125.COM` in the root directory, follows its cluster chain, loads
it at `0000:0100`, and jumps to it, so the floppy image is genuinely
bootable rather than a cosmetic banner.

## What it implements

- **INT 20h / INT 21h dispatch** — program terminate, console input/output,
  auxiliary I/O, printer output, floppy boot-strap load, and the FCB API.
- **Disk layer** — BIOS port I/O, INT 13h read/write (CHS and LBA), drive
  geometry query, BPB parsing, FAT12 decode/encode, cluster-chain read/write,
  cluster allocation.
- **FCB file management** — open, create, close, delete, rename,
  find-first/find-next, sequential record I/O, random record I/O.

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

The kernel writes a set of `*.TXT` probe files to the mounted drive recording
the result of each disk and FCB operation, so a crash is pinpointed to a
specific stage. `K125.TXT` = `OK`, `DSTAT.TXT` = int 13h status plus the
boot sector bytes, `ROOTENT.TXT` = the `DOS125  COM` directory entry, and
`RBK.TXT` = `HELLO DOS` confirm the disk, directory, FAT, and FCB layers all
work against the image's own filesystem.

## Status

This is a work in progress. The disk layer and the core FCB pipeline
(open/create/sequential-read/random-read/close/read-back) are validated
end-to-end under DOSBox. The wildcard find-first/next path has a known bug.
See the source comments for details.

## Spec

The reference is the MS-DOS 1.25 source listing. The INT 21h dispatch table
and the FAT12/FCB routines were ported from it. Program loading is out of
scope: MS-DOS 1.25 has no INT 21h function 4Bh (EXEC) — that arrived in DOS
2.0, and loading programs was the shell's job, so there is no loader here.