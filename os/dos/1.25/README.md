# MS-DOS 1.25 in Andlang

A from-scratch reimplementation of the MS-DOS 1.25 kernel, written in
[Andlang](https://github.com/acoliver/andlang) and compiled freestanding to
16-bit real-mode x86 machine code. The spec is Tim Paterson's original
MS-DOS 1.25 assembly listing (4030 lines); this is a behavioral port, not a
line-by-line translation.

The kernel is a hosted DOS program: it installs its own INT 20h / INT 21h
vectors, talks to the BIOS through INT 13h and port I/O, and implements the
FAT12 disk layer and the FCB file-management API that MS-DOS 1.x exposed. It
runs under DOSBox and boots from a floppy image built by `build.sh`.

## What it implements

- **INT 20h / INT 21h dispatch** — program terminate, console input/output,
  auxiliary I/O, printer output, floppy boot-strap load, and the FCB API.
- **Disk layer** — BIOS port I/O, INT 13h read/write (CHS and LBA), drive
  geometry query, BPB parsing, FAT12 decode/encode, cluster-chain read/write,
  cluster allocation.
- **FCB file management** — open, create, close, delete, rename,
  find-first/find-next, sequential record I/O, random record I/O.

## Files

- `src/main.and` — the kernel, in Andlang (~1900 lines).
- `andlang.toml` — package manifest.
- `build.sh` — emit the kernel C, compile it with OpenWatcom, and construct a
  bootable FAT12 floppy image.
- `tools/mkboot.py` — lays out the FAT12 image from scratch (BPB, boot code,
  FATs, root directory, data). The image is never stored in the repo; it is
  rebuilt on every run.

## Build

Requires the Andlang compiler, OpenWatcom (`wcc`/`wlink`, 16-bit DOS target),
and Python 3. OpenWatcom is a Linux x86 toolchain, so the build runs it under
Docker with `--platform linux/amd64`.

```sh
./build.sh                 # builds build/dos125.exe and build/dos125.img
```

Set `ANDLANG` to the compiler binary and `OW` to a directory containing the
OpenWatcom distribution if they are not on the default paths.

## Run

The kernel runs as a hosted program under DOSBox, or boots from the floppy
image:

```sh
# Run as a hosted program (writes probe output files to the mounted dir):
dosbox            # then: mount c <dir>, c:, dos125.exe

# Boot the floppy image:
dosbox build/dos125.img
```

On first boot the kernel writes a set of `*.TXT` probe files to the mounted
drive recording the result of each disk and FCB operation, so a crash is
pinpointed to a specific stage.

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