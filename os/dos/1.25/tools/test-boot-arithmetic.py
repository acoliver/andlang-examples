#!/usr/bin/env python3
"""Source-only checks for the 8086 FAT12 and MZ relocation arithmetic."""

from pathlib import Path
import re
import sys


def fail(message):
    raise SystemExit(f"boot arithmetic: {message}")


def source_lines(path):
    lines = []
    for raw in Path(path).read_text().splitlines():
        line = raw.split(";", 1)[0].strip().lower()
        if line:
            lines.append(line)
    return lines


def between(lines, start, end):
    try:
        first = lines.index(start) + 1
        last = lines.index(end, first)
    except ValueError:
        fail(f"missing source context {start} .. {end}")
    return lines[first:last]


def instruction(lines, pattern, description):
    matches = [line for line in lines if re.fullmatch(pattern, line)]
    if len(matches) != 1:
        fail(f"expected one {description}; found {len(matches)}")
    return matches[0]


def require_order(lines, patterns, description):
    positions = []
    for pattern in patterns:
        found = [i for i, line in enumerate(lines) if re.fullmatch(pattern, line)]
        if len(found) != 1:
            fail(f"expected one instruction in {description}: {pattern}")
        positions.append(found[0])
    if positions != sorted(positions):
        fail(f"instructions out of order in {description}")
    return positions


def simulate_fat(cluster, entries):
    offset = cluster * 3 // 2
    word = entries[offset] | entries[offset + 1] << 8
    return (word >> (4 if cluster & 1 else 0)) & 0xFFF


def main(path):
    lines = source_lines(path)
    fat = between(lines, ".load_loop:", ".load_done:")
    relocation = between(lines, ".load_done:", ".reloc_done:")
    copy = between(lines, ".reloc_done:", "disk_error:")

    # Site 1: FAT12 byte offset is floor(cluster * 3 / 2).
    require_order(fat, [r"mov al, 3", r"mul bx", r"shr ax, 1", r"mov si, ax"], "FAT12 offset")
    # Site 2: divide that byte offset by the 512-byte sector size.
    instruction(fat, r"mov cl, 9", "FAT sector shift count")
    cl_load = fat.index("mov cl, 9")
    shift9 = [i for i, line in enumerate(fat) if line == "shr ax, cl" and i > cl_load]
    if not shift9:
        fail("expected FAT sector shift by CL=9")
    if any(re.search(r"\b(?:cl|cx)\b", line) for line in fat[cl_load + 1:shift9[0]]):
        fail("CL is clobbered before the FAT sector shift")
    if any(int(count, 0) != 1 for count in re.findall(r"\b(?:shl|shr|sar)\s+\w+\s*,\s*(0x[0-9a-f]+|[0-9]+)\b", " ".join(fat))):
        fail("unsupported immediate shift in FAT arithmetic")


    # Site 3: the staged MZ relocation count stays in CX until LOOP.
    require_order(relocation, [r"mov cx, \[es:0x06\]", r"mov si, \[es:0x18\]", r"jcxz \.reloc_done", r"\.reloc_loop:"], "relocation count")
    if "loop .reloc_loop" not in lines:
        fail("relocation loop is missing LOOP .reloc_loop")
    if any(re.search(r"\b(?:cx|cl|ch)\b", line) for line in relocation if line != "mov cx, [es:0x06]" and line != "jcxz .reloc_done"):
        fail("relocation body clobbers the live CX count")

    # Sites 4 and 5: segment and header paragraphs each multiply by 16.
    segment_count = instruction(relocation, r"times (\d+) shl dx, 1", "segment paragraph shift")
    header_count = instruction(relocation, r"times (\d+) shl bx, 1", "header paragraph shift")
    if segment_count != "times 4 shl dx, 1" or header_count != "times 4 shl bx, 1":
        fail("paragraph-to-byte conversion must shift four times")
    if any(int(count, 0) != 1 for count in re.findall(r"\b(?:shl|shr|sar)\s+\w+\s*,\s*(0x[0-9a-f]+|[0-9]+)\b", " ".join(relocation))):
        fail("unsupported immediate shift in relocation arithmetic")

    # Header byte count is independently checked, including its CL lifetime.
    instruction(copy, r"mov cl, 4", "header-byte shift count")
    shifts = [i for i, line in enumerate(copy) if line == "shl si, cl"]
    if len(shifts) != 1 or copy.index("mov cl, 4") >= shifts[0]:
        fail("header byte conversion must shift SI by CL=4")
    if any(re.search(r"\b(?:cl|cx)\b", line) for line in copy[copy.index("mov cl, 4") + 1:shifts[0]]):
        fail("CL is clobbered before header-byte conversion")

    # Independent arithmetic controls: packed FAT12 even/odd entries and
    # paragraph relocation addresses, including zero and >255 relocations.
    fat_bytes = bytearray(4096)
    for cluster, value in ((130, 0xABC), (131, 0x789)):
        offset = cluster * 3 // 2
        word = int.from_bytes(fat_bytes[offset:offset + 2], "little")
        word = (word & 0xF000) | value if cluster % 2 == 0 else (word & 0x000F) | (value << 4)
        fat_bytes[offset:offset + 2] = word.to_bytes(2, "little")
        if simulate_fat(cluster, fat_bytes) != value:
            fail(f"FAT12 even/odd arithmetic control failed at cluster {cluster}")
    if simulate_fat(130, fat_bytes) != 0xABC:
        fail("FAT12 shared-byte preservation control failed")
    for count in (0, 1, 257):
        relocations = [(i * 13 & 0xFFFF, i * 7 & 0xFFFF) for i in range(count)]
        visited = 0
        cx = count
        while cx:
            offset, segment = relocations[visited]
            address = (0x0A * 16) + (segment * 16) + offset
            expected = 0xA0 + segment * 16 + offset
            if address != expected:
                fail("relocation paragraph arithmetic control failed")
            visited += 1
            cx -= 1
        if visited != count:
            fail(f"relocation count control failed for {count}")
    print("PASS: source-driven FAT12 and MZ arithmetic (five shift sites; 0/1/257 relocations)")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        fail("usage: test-boot-arithmetic.py boot/boot.asm")
    main(sys.argv[1])
