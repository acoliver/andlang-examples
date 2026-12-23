# Source-built comparison baseline

Status: **blocked before assembly**. There is no reference executable or
behavioural comparison result in this record. Do not use the source-rewriting
`tools/build-reference-kernel.sh` or `tools/build-reference-command.sh`
experiments as an MSVER baseline: they transform the assembly input and the
kernel script's `pc` mode changes the STDDOS switches.

## Pinned inputs

The source checkout is `msdos-ref` at commit
`2d04cacc5322951f187bb17e017c12920ac8ebe2`; its `v1.25/source` tree is
`47a0729616c1e9b5280968ca44d657d1e63a8adb`. The checkout was clean for
`v1.25/source`. The audit verifier reproduced the pinned inventory:

| Input | SHA-256 |
| --- | --- |
| `STDDOS.ASM` | `fccc3509ffac1e3bf9d363fc8b33db947fece172ebb2e69f4bcb3c2793424e9f` |
| `MSDOS.ASM` | `a89742e6549854cf64b5d8f4644f076034b7693c7051feb348d5b2d6157fa7ec` |
| `IO.ASM` | `9fdd708eea4373c94ccf91ac3590fc0e73426e90518eef29700b5f6eb34897fd` |
| `COMMAND.ASM` | `9f72c977dc3a3f8d34b0ea51d91617de72a3266a5cbe9661ba86c0fc68243617` |

`STDDOS.ASM` selects `MSVER=TRUE`, `IBM=FALSE`, `HIGHMEM=FALSE` and
includes `MSDOS.ASM`. It does not include the board-specific `IO.ASM`; that
file's SCP I/O ABI cannot be treated as PC BIOS support. The required
independent PC BIOS shim and source-built caller have not yet been supplied.

## Reproduction of the build blocker

From the pyland workspace root, with Docker and the local `dos-port` OpenWatcom
tree available, run the direct assembler invocation below. The source mount
is read-only, and output is confined to the disposable container:

```sh
docker run --rm --platform linux/amd64 \
  -v "$PWD/dos-port:/ow:ro" \
  -v "$PWD/msdos-ref/v1.25/source:/src:ro" \
  -w /tmp ubuntu:22.04 bash -ec '
    export WATCOM=/ow PATH=/ow/binl:$PATH
    wasm -0 -zcm=masm -zq -fo=kernel.obj /src/STDDOS.ASM
  '
```

Observed result: the direct OpenWatcom `wasm` build exits 1. Its diagnostics
include `MSDOS.ASM(175) E204` (segment definition changed), `(193) E207`
(ending an unopened segment), `(208) E225` (data emitted without a segment),
CPU/operand errors at 284, 609, 775, 776 and 967, and invalid operands at
1780, 1801, 1855, 1952, 2040, 2159, 2733, 2764, 2768, followed by the
assembler's too-many-errors stop. `wasm` also reports the `/src/STDDOS.ASM`
include chain. These diagnostics establish incompatibility with this
assembler invocation, not incompatibility with all MASM assemblers.

No generated source, binary patch, alternative switch build, or reference
image was used to turn this failure into a result. The pinned checks can be
rerun independently from the project directory:

```sh
perl -c os/dos/1.25/audit/verify.pl
perl os/dos/1.25/audit/verify.pl "$PWD/msdos-ref/v1.25/source"
```

## Port-only control

The AndLang build and a separate standalone guest test did pass. This is an
independent port result, not a comparison with the original. From
`andlang-examples/os/dos/1.25`:

```sh
sh build.sh
bash tools/test-command.sh standalone
sha256sum build/dos125.com build/dos125.img build/command/COMMAND.COM
```

The test booted the generated image under QEMU, observed the kernel and
COMMAND banners, two complete five-file DIR listings, TYPE output for
`CONFIG.SYS`, and the final `A>` prompt. The built artifacts were:

| Artifact | SHA-256 |
| --- | --- |
| `build/dos125.com` | `ddc938cf0ca0bcc9cd6546a29b1a3afac30ae2b704b7e35ffa7506a032caee75` |
| `build/dos125.img` | `e3336800151f4af26633ff9f9921966765137318167ce479cddded4c365ec043` |
| `build/command/COMMAND.COM` | `cec3a3bebf422e75d87bc5845e8e06cd6ce3a8f0ebc27d698952f5bf9367f97e` |

## Gate not yet entered

Before a differential run can be claimed, supply and pin a source-built
assembler/linker that accepts the unchanged 1.25 source, validate its
segment/group/relocation output against listings and maps, and implement an
independent minimal PC BIOS shim for the original kernel's I/O boundary.
Then build the original MSVER configuration and its COMMAND counterpart in a
separate output tree. Derive a caller and test cases from the audit contracts,
run identical inputs and schedules on the reference and AndLang port, and
retain raw outputs and image hashes. Until those prerequisites pass, all
reference comparisons remain blocked; the standalone port tests are not
substitutes for those results.
