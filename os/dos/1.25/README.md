# DOS 1.25 in AndLang

This is a PC port of the MS-DOS 1.25 kernel and command processor, written
in AndLang. Boot `build/work.img` and you can edit, translate, assemble and
run a small program on a DOS floppy.

[build.sh](build.sh) builds the boot sector, kernel, `COMMAND.COM` and four
guest programs from source. You need no installed DOS, donor disk or
original DOS executable. The compiler and linker run on the host. The guest
tools can build small programs like the one below, but they cannot rebuild
the operating system.

The port has partial parity with DOS 1.25. [PARITY.md](PARITY.md) lists
what has been checked, where behaviour differs and how to close each gap.
The [source audit](audit/README.md) maps the seven original listings to
the guest code and links each open area to a [validation plan](audit/plan.md).

## Build and boot

After preparing the compiler below, run these commands from `andlang-examples/os/dos/1.25`:

```sh
sh build.sh
cp build/work.img build/session.img
qemu-system-i386 -m 4 -boot a -nic none -no-reboot \
  -drive file=build/session.img,if=floppy,format=raw
```

The disk boots, runs `AUTOEXEC.BAT` (`REM AndLang DOS 1.25`, then `DIR`)
and stops at the `A:` prompt. `DIR` lists these files:

```text
DOS125.COM 36976
COMMAND.COM 17536
AUTOEXEC.BAT 27
EDLIN.COM 9180
TRANS.COM 8262
ASM.COM 27920
HEX2BIN.COM 2976
7 File(s)
```

The sizes come from the 2027-01-02 build. They change when the source or
toolchain changes. For the linked sizes, source counts and program space
on both kernels, run `bash tools/size-report.sh` after building. It needs the
reference sources described below. See [the memory comparison](PARITY.md#command-memory)
for the BIOS settings and what the probe measures.

To include the 640 KiB 8088 boot, point `VIRTUALXT_ROOT` at a local clone
of [VirtualXT](https://github.com/eduautomatiza/virtual-xt). The report
uses a pinned revision and its bundled BIOS. It needs Git and a C99 compiler.

```sh
git clone https://github.com/eduautomatiza/virtual-xt.git /path/to/virtual-xt
export VIRTUALXT_ROOT=/path/to/virtual-xt
bash tools/size-report.sh
```

With that variable set, `bash tools/full-suite.sh` includes the paired
VirtualXT boot as its final step.

Keep `session.img` for your own files. To reopen it, quit QEMU at the DOS
prompt and repeat only the `qemu-system-i386` command. Copying `work.img`
over it again discards your changes.

### What you need

- A C11 host compiler, Rust 2021 compiler for the standalone Watcom
  converter, Git and Python 3 for the host tests
- A 16-bit OpenWatcom installation, NASM, Bash, Perl and sha256sum
- qemu-system-i386 for guest testing

### Prepare the experimental compiler

Use the exact revision of acoliver/andlang recorded in
[tools/andlang.rev](tools/andlang.rev). It includes the self-hosted 8086
emitter and checked runtime from [Andlang #101](https://github.com/acoliver/andlang/pull/101).
The converter only adapts the emitted C for Watcom. There is no dependency
on the old stage0 compiler for these builds.

With sibling checkouts named andlang and andlang-examples, run this from
os/dos/1.25. The worktree leaves ongoing compiler development untouched.
If the revision already exists locally, the fetch is unnecessary.

~~~sh
repo=$(cd ../../../../andlang && pwd)
git -C "$repo" fetch origin dos-kernel
export ANDLANG_ROOT="$repo-dos-125"
git -C "$repo" worktree add --detach "$ANDLANG_ROOT" "$(cat tools/andlang.rev)"
sh tools/prepare-compiler.sh
sh tools/test-self-hosted.sh
~~~

Keep ANDLANG_ROOT set for subsequent builds. Reuse the worktree on later
runs. The preparation step builds from the C seed, verifies the compiler
fixed point and records the revision in build/toolchain. On Linux, run
the compiler's arithmetic and trap tests with
~~~sh
ANDLANG="$PWD/build/toolchain/andlang2" sh "$ANDLANG_ROOT/tools/dos/check.sh"
~~~

For development only, setting both ANDLANG and ANDLANG_WATCOM to absolute
executable paths bypasses the revision guard. Set ANDLANG_ROOT to the
matching source checkout. ANDLANG_STD_DIR and ANDLANG_RUNTIME_DIR default
to std and runtime in that checkout. OW defaults to the sibling dos-port.

The combined host test emits the bare kernel, hosted probe, shell and
four tools. It checks C syntax with target assembly removed from temporary
copies, runs the new source-level regressions and decodes synthetic floppy
images. It cannot establish a 16-bit link, stack fit, interrupt ABI or boot.
Historical host harnesses that refer to the old target/debug compiler or
use mutable statics in ordinary hosted mode still need their original
experimental compiler. The asm, trans and hex2bin host tools in
tools/scp build with the pinned compiler.

Watcom can run natively or in Docker. For native use, put `wcc`, `wasm`
and `wlink` on `PATH` and set `WATCOM` and `OW` to the same tree. Otherwise
the build mounts `$OW` in an `ubuntu:22.04` amd64 container and uses the
Linux tools in `$OW/binl`. If `nasm` is missing, the build also needs a
local `qemutest:x86` Docker image.

### Guest ASM footprint check

`bash tools/check-asm-footprint.sh` emits current guest assembler C under
`$TMPDIR/dos125` and reports a source-level static-storage estimate, generated
C size and hash. The estimate includes recognized integer arrays and mutable
integer scalars. It is not a COM-size measurement: uninitialized BSS does not
occupy bytes in the on-disk COM file, and source declarations do not establish
what the compiler and linker emit. The source-only check succeeds when
emission succeeds and explicitly leaves link size and runtime segment/stack
fit unverified.

`asm/build.sh` runs the linked-map checker immediately after linking ASM.COM,
so an invalid map or image fails the guest build before the artifact is
reported. To check another fresh link, use
`bash tools/check-asm-footprint.sh --linked path/to/ASM.COM path/to/ASM.map`.
The checker parses the OpenWatcom 16-bit segment table, checks the map image
name and freshness, validates the PSP entry and DGROUP layout, and checks the
loaded file and BSS against the startup stack start. Keep the pair from one
link invocation: modification times reject an older map, but cannot prove
that independently copied files came from the same link.

The on-disk cap is distinct from runtime memory use. DOS places the 256-byte
PSP at `0000h` through `00ffh`, loads the COM at `0100h`, and
`startup.asm` initializes SP to `fffeh`. The checker reports static BSS-to-
stack headroom. It does not measure dynamic stack use or establish a safe
high-water mark; that remains unverified until a guest runtime check measures
stack consumption.

For a NASM-independent check of the boot source's FAT12 and MZ arithmetic,
run `perl tools/test-boot-arithmetic.pl boot/boot.asm` from this directory.
`sh tools/test-boot-8086.sh` runs that check first, then assembles and validates
the 512-byte sector when NASM is available.

`bash tools/test-boot-track.sh` boots the image with a BIOS that refuses
transfers running past the end of a track, as a PC BIOS does and SeaBIOS does not.

`sh tools/test-asm-footprint-host.sh` exercises the linked-map checker with
synthetic OpenWatcom layouts, including the exact 28,672-byte file cap,
overflow, malformed and truncated maps, overlap, wrong origin, and BSS
crossing the stack start. It does not link or execute the guest.


## Make a program on the floppy

Start with a fresh copy of the disk. At `A:`, type `edlin proof.z80`. At
the editor's `*` prompt, type `i` and press Enter. Type these five lines,
pressing Enter after each. Start each with a space, because `TRANS` reads a word
in the first column as a label:

```asm
 org 100h
 ld e,41h
 ld c,2
 call 5
 ret
```

Press Enter on the empty `6:` line to finish inserting. Type `w` to write
the file, then `e` to exit. Back at `A:`, enter:

```text
trans proof
type proof.asm
asm proof
type proof.hex
hex2bin proof
proof
copy proof.z80 saved.txt
```

`TRANS` turns the two `LD` instructions into `MOV DL,41H` and `MOV CL,2`.
`CALL 5` uses DOS function 2 to print the character in `DL`. `RET` returns
through the program segment prefix. `ASM` writes `PROOF.PRN` and `PROOF.HEX`:

```text
:08010000B241B102E8FEFEC3AA
:0000000000
```
The terminating line is ten zeroes, followed in the file by CRLF and Ctrl-Z.


`HEX2BIN` turns that into `PROOF.COM`. The program prints `A`, and
`COMMAND` starts a new line before its next prompt. Quit QEMU, boot the same
`session.img`, then run `type saved.txt` and `proof`. You see the source
and `A` again.

To run this whole procedure automatically, use
`bash tools/test-work.sh` after building. It needs Docker with
`qemutest:x86` and host Perl. It prints its working directory under
`build/` and leaves the resulting disk there as `saved.img`.

## Commands at `A:`

`COMMAND.COM` uses 8.3 filenames in the root directory. Put a space between
a command and its switches. `B:` works if you attached a second floppy.

| Command | What it does |
| --- | --- |
| `DIR`, `DIR *.COM /W`, `DIR /P` | Lists files, in wide columns (`/W`) or a page at a time (`/P`). |
| `TYPE PROOF.ASM` | Shows a file up to its end or the first Ctrl-Z. |
| `COPY PROOF.Z80 SAVED.TXT` | Copies one file. |
| `COPY A.TXT+B.TXT ALL.TXT` | Joins files. |
| `COPY *.TXT *.BAK` | Copies each match to its own destination. |
| `REN SAVED.TXT OLD.TXT` | Renames. `RENAME` also works. |
| `DEL OLD.TXT` | Deletes. `ERASE` also works. `*.*` asks for confirmation. |
| `DATE`, `TIME` | Shows the value and asks for a new one. Press Enter to keep it. |
| `A:`, `B:` | Changes the default drive. |
| `REM text`, `PAUSE` | Comments a batch step or waits for a key. |

### COPY switches and limits

`/A` treats a file as text, ending at Ctrl-Z. `/B` copies every byte. `/V`
reads back each written sector.

`COPY CON NOTE.TXT` reads lines from the keyboard. Press Ctrl-Z at the
start of a new line, then Enter, to finish. Text that does not fit in
free memory is written in parts. Ctrl-C before the first part is written
leaves the disk unchanged. After that it leaves an empty file.

`COPY *.TXT ALL.OUT` joins matching files in directory order. The
[large-join test](tools/test-copy-many.sh) checks 20 and 218 inputs.
`COPY A.TXT *.BAK` is rejected. Name the destination in full.

**Back up an existing destination before overwriting it.** If the disk fills,
COPY reports `Insufficient disk space` and deletes the incomplete file. It
cannot restore an overwritten destination. An append checks space first.
A full directory or a protected destination can cause `File creation error`.

See [COPY differences](PARITY.md#copy) for the full list.

### Programs and batch files

For an external command, the shell tries `.COM`, `.EXE`, then `.BAT` with
the same name, even if you typed an extension.

Batch lines expand `%0` to the command word, `%1` through `%9` to arguments
and `%%` to `%`. Starting a second batch file replaces the first. Leave the
disk holding the batch file in its drive until the job ends, because the
shell keeps one file control block open and never asks for the disk again.
Ctrl-C asks `Terminate batch job (Y/N)?`.

There are no subdirectories, pipes or DOS 2.x file handles.

### Disk errors

When a disk operation fails, the shell names the error, the operation and the
drive:

```text
Write protect error writing drive A
Abort, Retry, Ignore?
```

| Key | Result |
| --- | --- |
| `A` | Abandons the operation and returns control through the abort path. |
| `R` | Tries again from the sector that failed. |
| `I` | Gives up on the rest of that transfer and continues. Data may be wrong or missing. |

A damaged file allocation table prints `File allocation table bad` with the
drive, and the operation is abandoned without a prompt.

You can change floppies at the `A:` prompt. If a program replaces the disk
before its data is written, that data is dropped and the new disk is left
alone.

A large program can overwrite part of `COMMAND` in memory. The shell reads that
part back when the program ends. If you see `Insert DOS disk in default drive`,
put back the disk that holds `COMMAND.COM` and press a key.

## Guest programs

| Command | What to expect |
| --- | --- |
| `EDLIN NOTE.TXT` | `H` or `?` lists commands. `I` inserts, `A` appends, `L` lists, `R` replaces and `D` deletes. `W` writes, `E` ends and `Q` quits, asking first if the text changed. Saving over a file first tries to rename it to `.BAK`. |
| `TRANS NAME` | Reads `NAME.Z80` and writes `NAME.ASM`. Labels start in the first column and opcodes after a space or tab. Check the warnings and operands before assembling. |
| `ASM NAME [/S]` | Assembles `NAME.ASM` into `.PRN` and `.HEX`. The original DOS command parser's symbol selector is honored, and `/S` remains a guest command-tail extension; either requests the alphabetically ordered symbol table in `.PRN`. `NAME.ASM` keeps the ordinary invocation. The reference drive selectors can be supplied as a three-letter extension: first letter selects the source drive, second selects HEX output, and third selects PRN output. A through O select drives; Z suppresses that output; for PRN, X sends all listing rows to the console, Y sends error listing rows to the console, and P sends the listing to the printer. Error diagnostics always go to the console. Suppressed outputs are left untouched. Read the diagnostics before converting. |
| `HEX2BIN NAME` | Reads `NAME.HEX` and writes `NAME.COM`, subtracting `100h` from addresses. `HEX2BIN NAME adjustment` adds a signed hexadecimal number instead, for example `-200`. The output is always `NAME.COM` and can be up to 65,520 bytes. Record checksums are not checked, and an error can leave partial output. |

`TRANS`, `ASM` and `HEX2BIN` implement parts of the Seattle Computer
Products tools. `EDLIN` is a new AndLang program, because the released
source has no listing for it.

`EDLIN` rejects files over 511 lines, 16,383 bytes of text or 255 characters
on a line. You can type up to 254 characters per line. A failed `T` leaves
the active buffer and save target unchanged. Save your edits before using
`T` because a successful transfer replaces the buffer without asking.

`ASM` rejects source over 28,671
bytes and holds 512 symbols. See [guest tool limits](PARITY.md#guest-tools).

## Run the test suite

For a quick check of the kernel and COMMAND while a guest tool is under
development, run `bash tools/check-standalone.sh --core`. It rebuilds the
two base images and runs 11 checks including startup, batch execution,
COM and EXE loading, and file operations. The reboot test types a note,
copies a COM program, starts a second QEMU process on the same floppy,
reads the note and runs the copy. Both boots use a disposable image.

Core mode leaves any previous `build/work.img` untouched. It cannot
validate the guest development tools. For the full build and suite run:

```sh
bash tools/check-standalone.sh
```

The script rebuilds, records hashes of the built images, runs an explicit
list of standalone tests and checks that the images are unchanged. The
`batch-reopen` test replaces the active BAT file, advances its cursor past 128
bytes and checks that `%1` still reaches `DIR`. Logs and a `results` file go to
a new `build/standalone.*` directory. It exits non-zero if a test fails.
Tests that need reference or OEM files are not on the list.

`bash tools/full-suite.sh` runs every test, including the comparisons with the
original source. It needs the `msdos-ref` checkout and a host `andlang` build.
The comment at the top of the script lists its settings.

You need the build requirements above, plus Docker with `ubuntu:22.04` and
a local `qemutest:x86` image. Some tests call `md5 -q`, which is the macOS
form. See [test status](PARITY.md#test-status) for results.

## Other build outputs

| File | Purpose |
| --- | --- |
| `build/work.img` | The working disk described above. |
| `build/dos125.img` | Kernel and `COMMAND.COM` with `CONFIG.SYS`, `STARTUP.BAT` and `HELLO.COM`. With no `AUTOEXEC.BAT`, the shell asks for date and time. Press Enter twice. `CONFIG.SYS` is sample text that nothing reads. |
| `build/dos125_qemu.img` | Has an empty `COMMAND.COM`, which starts the kernel's small fallback shell (`DIR` and COM loading only). |
| `build/dos125.exe` | A separate hosted probe. The boot sector never loads it. |

After changing only a guest program, run `bash tools/build-work.sh`. It
rebuilds the four programs, repacks the existing kernel, boot sector and
shell, and checks the disk layout before replacing `build/work.img`. Run
`sh build.sh` after kernel, boot or shell changes.

### A note on the COMMAND build warnings

The shell build prints three Watcom `W1019` segment relocation warnings.
They come from the generated prologues of its Ctrl-C, stay-resident and
disk error handlers. Each handler sets `DS=CS` before touching data.
[build-command.sh](tools/build-command.sh) fails if the count is anything
other than three.
