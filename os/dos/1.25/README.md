# DOS 1.25 in AndLang

Boot `build/work.img` to edit, translate, assemble and run a program on a
DOS floppy. The [build](build.sh) produces the boot sector, kernel, shell
and [four guest programs](tools/build-work.sh) from source. It needs no
installed DOS, donor disk or original DOS executable. The compiler and
linker run on the host. The guest tools can build small programs like the
one below. They cannot rebuild the operating system.

## Build and boot

Run these commands from `andlang-examples/os/dos/1.25`. The default layout
has `andlang`, `andlang-examples` and `dos-port` under the same parent.
You need an AndLang compiler with `emit-c --kernel` and `run`, its matching
standard library and runtime, and a 16-bit OpenWatcom installation. Install
NASM, Bash, Perl and `sha256sum` on the host. For an interactive boot,
install QEMU with `qemu-system-i386` and a graphical display.

[build.sh](build.sh) looks for `../../../../andlang/target/debug/andlang`,
then `andlang` on `PATH`. It defaults to `../../../../andlang/stage0/std`
and `../../../../andlang/stage0/runtime`. For a different layout, export
`ANDLANG`, `ANDLANG_STD_DIR`, `ANDLANG_RUNTIME_DIR` and `OW` as absolute
paths. `ANDLANG` names the executable. `OW` names the Watcom directory
containing `h` and `lib286/dos`.

Use either a configured native Watcom environment (`wcc`, `wasm` and
`wlink` on `PATH`, `WATCOM` and `OW` pointing to the same tree), or Docker
with Linux amd64 support and the Linux tools in `$OW/binl`. The [shell
build](tools/build-command.sh) and kernel build mount that tree in
`ubuntu:22.04`. Install NASM locally to avoid the separate `qemutest:x86`
image used when `nasm` is missing.

The [build script](build.sh) strips the hosted probes from the kernel
source, emits C and links the kernel with its own startup code. NASM builds
the boot sector. [mkboot.and](tools/mkboot.and) creates a 1.44 MB FAT12
floppy from those outputs and the guest programs.

```sh
sh build.sh
cp build/work.img build/session.img
qemu-system-i386 -m 4 -boot a -nic none -no-reboot \
  -drive file=build/session.img,if=floppy,format=raw
```

The [boot sector](boot/boot.asm) follows the FAT12 chain for `DOS125.COM`.
Despite the suffix, the kernel has an MZ header. The boot sector applies
its relocations and jumps to [kernel startup](src/kernel_startup.asm).
The [kernel](src/main.and) loads `COMMAND.COM`. On the work disk,
[AUTOEXEC.BAT](tools/mkboot.and) runs `REM AndLang DOS 1.25` and `DIR`.
The recorded directory contains `DOS125.COM`,
`COMMAND.COM`, `AUTOEXEC.BAT`, `EDLIN.COM`, `TRANS.COM`, `ASM.COM` and
`HEX2BIN.COM`, followed by the `A>` prompt.

Keep `session.img` for your files. To reopen it, exit QEMU at the DOS
prompt and repeat only the `qemu-system-i386` command. Copying `work.img`
again replaces your changes.

## Make a program on the floppy

Start with a fresh copy. At `A>` type `edlin proof.z80`. At the editor's
`*` prompt type `i` and press Enter. Type these four lines, pressing Enter
after each:

```asm
org 100h
ld e,41h
db 0b4h,02h,0cdh,21h,0cdh,20h
end
```

Press Enter on the empty `5:` line to finish inserting. At `*` type `w`
to write the file, then `e` to exit. Back at `A>`, enter:

```text
trans proof
type proof.asm
asm proof
type proof.hex
hex2bin proof
proof
copy proof.z80 saved.txt
```

[TRANS](trans/src/main.and) translates `LD E,41H` to `MOV DL,41H`.
The `DB` line supplies the other six bytes: select character output, call
INT 21h and exit through INT 20h. [ASM](asm/src/main.and) writes
`PROOF.PRN` and `PROOF.HEX`. The recorded HEX
is:

```text
:08010000B241B402CD21CD2073
:00000001FF
```

[HEX2BIN](hex2bin/src/main.and) turns that into `PROOF.COM`. The program
prints `A` without a newline, so the next prompt looks like `AA>`. Quit
QEMU, boot **the same `session.img`** again, then type `type saved.txt`
and `proof`. The second boot shows the
source and `AA>` again. [PARITY.md](PARITY.md) explains what the disk
checks establish and where the implementation differs from DOS 1.25.

To repeat the recorded procedure automatically, run
`bash tools/test-work.sh` after building. The [script](tools/test-work.sh)
requires Docker with `qemutest:x86` and host Perl. It prints its working
directory under `build/` and keeps the copy as `saved.img` there. The
interactive QEMU command above needs no container.

## Commands at `A>`

[COMMAND.COM](command/src/main.and) uses drive letters and 8.3 filenames in
the root directory. Put a space between a command and its switches. Use
`B:` only if you attached a second floppy.

| Command | Use |
| --- | --- |
| `DIR`, `DIR *.COM /W`, `DIR /P` | List files, use wide columns or pause by page. |
| `TYPE PROOF.ASM` | Display text up to end of file or Ctrl-Z. |
| `COPY PROOF.Z80 SAVED.TXT`, `COPY A.TXT+B.TXT ALL.TXT` | Copy or concatenate. `/A` selects text, `/B` binary and `/V` requests write verification. Wildcards and drive-only destinations are supported. |
| `REN SAVED.TXT OLD.TXT`, `DEL OLD.TXT` | Rename or delete. `RENAME` and `ERASE` are aliases. Use a copy of your disk for wildcard deletes. |
| `DATE`, `TIME` | Display the current value and prompt for a replacement. Press Enter to keep it. |
| `A:`, `B:` | Select the default drive. A prefix such as `B:FILE.TXT` selects a drive for one name. |
| `REM text`, `PAUSE` | Comment on a batch step or wait for input. |

For an external command the [loader](command/src/main.and#L1259-L1341)
tries the same stem with `.COM`, `.EXE`, then `.BAT`, even when you type
an extension. A second batch file replaces the first. [Batch lines](command/src/main.and#L1035-L1118)
expand `%0` to the command word, `%1` through `%9` to arguments and `%%`
to a percent sign. There are no subdirectories, pipes or DOS 2.x handle
services.

The work disk includes these separate programs:

| Invocation | What to expect |
| --- | --- |
| [`EDLIN NOTE.TXT`](edlin/src/main.and) | `H` or `?` lists commands. `I` inserts, `A` appends, `L` lists, `R` replaces lines and `D` deletes. `W` writes, `E` ends and `Q` quits with a prompt if changed. Saving an existing file attempts a `.BAK` rename first. |
| [`TRANS NAME`](trans/src/main.and) | Reads `NAME.Z80` and writes `NAME.ASM`. Inspect warnings and translated operands before assembling. |
| [`ASM NAME`](asm/src/main.and) | Assembles `NAME.ASM` in two passes. Inspect the `.PRN` listing and diagnostics before converting `.HEX`. |
| [`HEX2BIN NAME`](hex2bin/src/main.and) | Reads `NAME.HEX` and writes `NAME.COM`, subtracting `100h` from record addresses. The guest also accepts `HEX2BIN input output adjustment`, with a signed hexadecimal adjustment. An error can leave partial output. |

Keep sources small. [EDLIN](edlin/src/main.and#L370-L375) holds at most
511 lines and 16,383 text bytes. [TRANS](trans/src/main.and#L1425-L1448)
rejects input over 8,191 bytes. [ASM](asm/src/main.and) implements
a subset of the SCP dialect. Keep the originals when editing or converting
files near any of the [tool limits](PARITY.md#guest-tools).

## Other build outputs

[build.sh](build.sh) also makes two floppies for development. Their
[contents](tools/mkboot.and) explain why they start differently:

| File | Purpose |
| --- | --- |
| `build/dos125.img` | Standalone kernel and COMMAND with `CONFIG.SYS`, `STARTUP.BAT` and `HELLO.COM`. Without `AUTOEXEC.BAT`, COMMAND prompts for date and time. Press Enter twice, then try `STARTUP *.COM CONFIG.SYS`. `CONFIG.SYS` is sample text. |
| `build/dos125_qemu.img` | Empty `COMMAND.COM` exercises the [resident fallback](src/main.and), limited to `DIR` and COM loading. |
| `build/dos125.exe` | Separate hosted probe. The boot sector never loads it. |

After changing only a guest utility, `bash tools/build-work.sh` rebuilds
the four utilities and repacks the existing kernel, boot sector and shell.
It [checks the disk layout](tools/test-image-layout.sh) before replacing
`build/work.img`. Use `sh build.sh` after kernel, boot or shell changes.
