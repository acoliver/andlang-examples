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
and block read/write. NUL reads report EOF without changing the DTA; sequential
EOF clears the device's no-more-data bit without advancing its record cursor.
Random EOF still applies FINRND's derived extent/NR cursor, and successful
random writes restore the caller's RR after the sequential device path. Block
reads report zero records at EOF, while block writes accept the requested
record count. The reference and rebuilt port both pass these assertions while
retaining the original marker, `KABCDEFGHIJKL MNOPQRSTUVWXYZ0123`.

`MSDOS.ASM` OPENDEV instead starts at offset 13 and writes through offset 24;
this leaves NR/RR and other later FCB bytes alone. The K07 sentinels make the
previous implementation fail on NR/RR and the unchanged post-DEVID fields.
The fix narrows clearing to offsets 13 through 24, matching OPENDEV's field
range, and the generated code then explicitly supplies the same record size,
file size, date/time, and device id.

Observed final comparison: the source-built reference printed
`KABCDEFGHIJKL MNOPQRSTUVWXYZ0123`; the AndLang port printed the same marker,
and `tools/ref125/compare.sh` ended with
`PASS: source-built reference and AndLang port produced identical FCB
boundary/reopen marker`. The reference run printed the K07 marker before the
existing FCB marker sequence, establishing expected behavior from the pinned
source-built kernel. The source build emitted OpenWatcom warnings W249, W1014,
and W1023 (missing end directive, stack segment, and start address); QEMU
exited by the harness timeout as expected for the idle reference BIOS harness.
Each run used a newly created reference disk and a disposable copy of the port
image. The port runner injected fixtures only into that disposable copy.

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
