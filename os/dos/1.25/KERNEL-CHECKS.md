# Kernel arithmetic checks

The kernel has 83 `@unchecked` functions. In them integer `+ - *`, negation and shifts do not panic on overflow or an out-of-range shift count; arithmetic wraps and shift counts are masked. Array bounds checks and the divide-by-zero check stay on. The annotations remain so the one-drive kernel fits its memory budget.

Each row below gives the bytes added by restoring checks in that one function, and the bound or deliberate wrap that the bare code relies on. These bounds come from reading [src/main.and](src/main.and). They are not machine proofs, and some paths have [open questions](#limits-of-the-arithmetic-review).

## Size budget

| Build | Linked `dos125.com` bytes | Resident bytes |
| --- | ---: | ---: |
| Current, 83 bare functions | 36,876 | 59,680 |
| All 83 checked | 41,922 (+5,046) | 64,720 |
| Limit | | 60,000 |

The resident figure is the DGROUP offset from the kernel load address, plus 0x4800 bytes for kernel data and stack, plus one 4,608-byte FAT image. [tools/kernel-stack.pl](tools/kernel-stack.pl) fails [build.sh](build.sh) above 60,000, leaving 320 bytes of headroom today. Restoring every check adds 5,046 linked bytes and 5,040 resident bytes. To reproduce that reservation, remove the standalone `@unchecked` lines from `src/main.and` in a disposable checkout and run `sh build.sh --core`. The map check reports 64,720 bytes and stops the build.

Single-function costs range from +16 to +208 linked bytes. The cost script does not run the resident check, so run `sh build.sh` before restoring any check. **Do not add the deltas.** Each was linked independently, and code generation and alignment make combinations differ from sums. Measure a proposed group as one build.

## Reproduce the measurements

You need the compiler checkout at the revision in [tools/andlang.rev](tools/andlang.rev), and Open Watcom. The build uses `wcc`, `wasm` and `wlink` from `PATH`, or runs them in Docker from the `OW` directory. See [README.md](README.md) for setup.

From `os/dos/1.25`:

```sh
export ANDLANG_ROOT=/absolute/path/to/andlang
export ANDLANG_DOS_TOOLS=/absolute/path/to/toolchain
export OW=/absolute/path/to/openwatcom
sh tools/prepare-compiler.sh

# baseline, all-checked and all 83 functions
bash tools/kernel-check-cost.sh

# baseline plus selected functions, each measured alone
bash tools/kernel-check-cost.sh fat_get fat_set find_cluster
```

[The script](tools/kernel-check-cost.sh) removes annotations in a temporary copy, links with the production flags and prints `function linked-bytes delta`. It stops before the resident check, so its over-budget outputs are for measurement only and must not be booted. It does not edit the source tree. A full run on 2027-01-02 took a little over 5 minutes and reproduced every value in this document.

A size result says nothing about whether a checked variant runs correctly. `find_cluster`, `allocate`, `setmem`, `parse29` and `int27_release` depend on wrapping, and restoring their checks for real would require explicit `wrapping_*` operations first.

## Functions

Deltas are linked bytes against the 36,876-byte baseline. Function names link to the source.

### Line editor

A DOS input buffer stores its capacity in one byte, so the line limit `dl` is at most 254 and `INBUF` holds 255 bytes. The editor keeps `dh <= dl` (output length) and `bh <= bl` (template position).

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`backstep`](src/main.and#L764) | +138 | `dh - 1` runs only when `dh > 0`, and `bh - 1` only when `bh > 0`. The column scan is at most 255 + 253 * 8. Tab erase computes `CARPOS + 1 - erase_from` from a column counter that wraps at 256. See [unresolved item 2](#limits-of-the-arithmetic-review). |
| [`copy_each`](src/main.and#L787) | +80 | The count is clamped to `dl - dh` and `bl - bh`, so both advanced cursors stay at or below 254 and fit their packed bytes. The template offset wraps within its 16-bit segment. |
| [`store_line`](src/main.and#L812) | +20 | `dh <= 254`, so `dh + 1 <= 255` and the terminator stays inside `INBUF`. Caller offsets `off + 1` and `off + 2` wrap within the segment. |
| [`find_old`](src/main.and#L823) | +34 | `bl - bh` relies on `bh <= bl`. The search index stays below `bl`, and the returned distance is `i - bh`. |
| [`esc_copy`](src/main.and#L838) | +22 | `hit` is smaller than `bl - bh`, so `bh + hit` is below `bl`. Copies go through the clamps in `copy_each`. |
| [`buffered_input`](src/main.and#L856) | +88 | `capacity` is 1..255 after the zero test, `dl = capacity - 1`, and appends require `dh < dl`. |

### Clock and calendar

RTC BCD fields pass `bcd_digits_ok` before conversion, and SETDATE and SETTIME reject out-of-range fields.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`bcd_to_bin`](src/main.and#L991) | +122 | Any byte gives at most 15 * 10 + 15 = 165, so `u8` cannot overflow. Validated RTC input gives at most 99. |
| [`bin_to_bcd`](src/main.and#L1003) | +66 | For any `u8`, division is by 10 and `%` gives 0..9. There is no add or multiply. Callers pass at most 99, so the high digit fits four bits. |
| [`read_rtc_date`](src/main.and#L1014) | +66 | `century * 100 + year2` is at most 9999. The code subtracts 1980 only after requiring 1980..2099, giving 0..119. |
| [`compute_weekday`](src/main.and#L1047) | +50 | Its only caller passes year offsets 0..119 (1980..2099). The whole range has 43,830 days, so the day count and the `+ 2` before `% 7` fit `u16`. |
| [`dos_time`](src/main.and#L1089) | +42 | The base is at most 86,399 s, or 8,639,900 hundredths. Adding at most 99 and less than one day of elapsed hundredths fits `u32`. The tick subtraction assumes BIOS ticks stay below 1,573,040. |
| [`readtime`](src/main.and#L1110) | +74 | Hours, minutes and seconds are at most 23, 59 and 59 and occupy separate bytes of a `u32`. |
| [`set_rtc_time`](src/main.and#L1159) | +38 | Inputs are at most 23, 59, 59 and 99. Seconds since midnight are computed in `u32` and are at most 86,399. |
| [`set_date_work`](src/main.and#L1182) | +28 | `year - 1980` runs after the 1980..2099 test, and the month and day are validated. |
| [`set_time_work`](src/main.and#L1204) | +30 | Only shifts by 8 extract fields, followed by the 23/59/59/99 tests. |
| [`date16`](src/main.and#L1222) | +72 | `YEAR` is 0..119, so the packed FAT date is below 65,536 and the time fits its 16 bits. Both are joined in a `u32`. |

### FAT12 and geometry

`bpb_data` accepts a FAT of at most 9 sectors and rejects a layout when `last * 3 / 2 + 2 > size * 512`, checking the cluster count against the actual FAT size. `load_fat` rejects `fatsiz > 9`. An accepted `maxclus` is therefore at most 3071.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`fat_get`](src/main.and#L1254) | +110 | For a cluster up to `maxclus`, `clus * 3` is at most 9213 in 16-bit `usize`, and both bytes lie inside the FAT. Range checks belong to the callers; see [unresolved item 3](#limits-of-the-arithmetic-review). |
| [`fat_set`](src/main.and#L1278) | +144 | Same offset bound. `val` is masked to 12 bits and the neighboring nibble is kept. |
| [`cluster_sector`](src/main.and#L1302) | +52 | For clusters 2..`maxclus`, `firrec + (clus - 2) * spc` is inside the BPB total. Clusters 0 and 1 wrap and are not rejected here. |
| [`clushift`](src/main.and#L1311) | +80 | A byte can be halved at most seven times before it reaches 1. |
| [`init_drive_nobpb`](src/main.and#L1965) | +70 | At FAT size 1..9, `firrec` is at most 23. Subtraction follows `firrec < bios_sectors`, the FAT byte count uses `u32`, and the recursive retry stops once the sector count falls below 320. |
| [`get_geometry`](src/main.and#L1500) | +56 | Shifts and masks split the BIOS `CX` and `DX` fields. |
| [`bios_layout`](src/main.and#L1554) | +18 | Assumes floppy geometry: `GEOM_HEADS + 1` fits `u8` and cylinders * heads * sectors fits `u16`. |
| [`track_run`](src/main.and#L1615) | +48 | `lba - cyl * per_cyl` and `rem - head * spt` are division remainders. `sec0 + 1 <= spt <= 63`. Geometry is nonzero because it comes from the BIOS, and `bpb_geometry` replaces it only with nonzero values no larger than the BIOS ones. |

### Sector I/O

Drive numbers that reach a shift are 0..3. A track run is at most 63 sectors.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`split_dma`](src/main.and#L1396) | +44 | `count` is at most one track here, so `i << 9` and `sec + i` fit. One of the two 512-byte halves of `scratch` avoids the DMA boundary. |
| [`int13_transfer`](src/main.and#L1419) | +108 | `attempt` stops at 3. The `CX` packing drops cylinder bits above 7, which is valid for cylinders below 256. |
| [`note_disk_change`](src/main.and#L1464) | +44 | `1 << drv` uses drive 0..3. |
| [`try_read_lba`](src/main.and#L1632) | +42 | `done < count`, and each run is at most `count - done`, so `done` cannot pass `count`. `lba + done` is compared with the disk sector count. |
| [`disk_read_run`](src/main.and#L1788) | +50 | The failed LBA lies inside the request, so `failed - lba` is below `count`. |
| [`disk_write_run`](src/main.and#L1813) | +40 | `done + chunk <= count`. A failed multi-sector chunk retries one sector at a time. |
| [`verify_lba`](src/main.and#L1852) | +46 | `i < count` and a chunk is at most 63 sectors, so `i * 512 + j` is at most 32,255. |
| [`fatal_error`](src/main.and#L1714) | +34 | Shifts by 8 pack the drive and class bytes into `AX`. |
| [`critical_error`](src/main.and#L1764) | +80 | `class` is 0..3, so `(class << 1) \| 1` is at most 7. |
| [`drop_changed_disk`](src/main.and#L2011) | +40 | The mask shift uses drive 0..3 and `bit ^ 0xFF` is the byte complement. |
| [`search_dpb`](src/main.and#L2051) | +34 | A null DPB returns before the drive mask matters, otherwise the drive is 0..3. |
| [`read_fat`](src/main.and#L2125) | +40 | `attempt` is at most `fatcnt` (a byte). Each request is `fatsiz` sectors, up to 9, into the 4608-byte `DTASTAGE`. FAT copy addresses precede the root directory. |
| [`write_fat`](src/main.and#L2217) | +20 | Writes the actual `fatsiz` sectors (up to 9) in one request per copy, with `fat_index < fatcnt`. There is no four-sector staging here. |
| [`abs_disk_work`](src/main.and#L4977) | +58 | `BX + CX * 512 <= 65536` is tested in `u32`, so `CX <= 128` and `BX + (i << 9)` fits. `DX` and `CX` are tested against the disk size before `DX + i`. |

### Directory and FCB names

Accepted layouts use 512-byte sectors, giving 16 directory entries per sector.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`find_file_matching`](src/main.and#L2288) | +120 | Slot offsets are at most 480 and the index is tested against `maxent`. `maxent + 16 - 1` needs `maxent <= 65519` to avoid intermediate wrap; see [unresolved item 4](#limits-of-the-arithmetic-review). |
| [`fcb_search`](src/main.and#L2352) | +186 | A saved index of 0x8000 or more is rejected before `+ 1`. Per-sector offsets are at most 480 and DTA offsets at most 32. |
| [`fcb_delete`](src/main.and#L2482) | +48 | Quotient and remainder locate an index returned by `fcb_search`. The stored cluster is compared with `maxclus` before release. |
| [`fcb_rename`](src/main.and#L2542) | +154 | `- 0x20` applies only to `a`..`z`. Name offsets are below 11 and directory indexes below `maxent`. |
| [`fcb_create`](src/main.and#L2677) | +204 | Indexes are `sec * 16 + slot`, with the same `maxent <= 65519` assumption. The cluster is compared with `maxclus` before release. |
| [`open_ent`](src/main.and#L2777) | +114 | Division by 16 selects the sector and slot. The other offsets are constants or small loop indexes. |
| [`fcb_close_matching`](src/main.and#L2868) | +28 | Finds the entry by quotient and remainder, then copies FCB bytes straight into the directory entry. `drv + 1` is at most 4. |
| [`fcb_search1112`](src/main.and#L4629) | +168 | `i + 7` runs for `i` from 32 down to 0, inside the 40-byte DTA. Drive scans stop at `drive_count()`, and `drive_byte - 1` runs only for a nonzero byte. |
| [`parse29`](src/main.and#L4746) | +166 | The copy reads at most 127 bytes. Segment offsets and `SI + POS` wrap in 16 bits. `c0 - 0x40` also wraps so bytes below `@` fail the drive test. |
| [`parse29_field`](src/main.and#L4863) | +74 | `remaining` is decremented only when positive. Name and extension writes end before FCB offset 12. |
| [`shell_dir`](src/main.and#L5171) | +128 | `idx < maxent`, entry offsets are at most 480, and size bytes are assembled into a `u32`. |

### FCB records and positions

FCB fields are read at their stored widths: extent and record size are 16 bits, NR is 8, cluster and position are 16, file size and random record are 32. When `fcb_setup` accepts a request, the starting byte position is below 32 MiB.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`fcb_store_rr`](src/main.and#L2919) | +54 | Shifts serialize the `u32`, `/ 128` and `% 128` cannot fail, and extent keeps 16 bits. Every caller passes record size 0, so byte 36 is written only when the record exceeds 0xFFFFFF. |
| [`fcb_read_seq_far`](src/main.and#L2989) | +50 | Extent and masked NR form at most a 23-bit position, so `last + 1` fits `u32`. |
| [`fcb_write_seq_far`](src/main.and#L2999) | +50 | Same 23-bit position bound for the one-record write. |
| [`fcb_read_block_far`](src/main.and#L3018) | +58 | When the returned count is nonzero, `last` is below 33,554,432 + 65,536, so adding 1 fits. Requests rejected by `fcb_setup` return count 0 and `last` is not incremented. |
| [`fcb_random_position`](src/main.and#L3027) | +56 | Reads all four random-record bytes into the exact little-endian `u32`; the largest shift is 24. |
| [`fcb_write_block_far`](src/main.and#L3048) | +58 | Same bound on `last + 1` as the block read. |
| [`fcb_set_size`](src/main.and#L3282) | +36 | Shifts by 8, 16 and 24 serialize all four size bytes. |
| [`fcb_get_size`](src/main.and#L3393) | +56 | Assembles all four size bytes into a `u32`. |
| [`fcb_set_random_record`](src/main.and#L3662) | +44 | Reads the full NR byte without a 7-bit mask. The maximum, 65,535 * 128 + 255, fits `u32`. |
| [`fcb_file_size`](src/main.and#L4135) | +76 | A zero record size becomes 128. Records are `size / width`, plus 1 only for a remainder, then stored as four bytes. Caller offsets use explicit wrapping adds. |

### File allocation and transfer

A transfer length is a `u16`, so it contains at most 127 whole sectors.

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`skip_clusters`](src/main.and#L3086) | +22 | At most `count` steps run. Callers choose `pos + count` to reach a `u16` cluster index. |
| [`find_cluster`](src/main.and#L3105) | +78 | For an empty chain, `pos - 1` wraps 0 to the 0xFFFF sentinel. `index + 1` also wraps when index is 0xFFFF; see [unresolved item 1](#limits-of-the-arithmetic-review). |
| [`allocate`](src/main.and#L3121) | +68 | `pos + 1` wraps the empty-file sentinel back to 0, and the sector count is a 16-bit DOS value. `sectors - low` runs only when positive. The starting cluster is covered by [unresolved item 3](#limits-of-the-arithmetic-review). |
| [`next_sector`](src/main.and#L3175) | +16 | `sec` increments only below `clumask`. Position is a 16-bit field. |
| [`sector_run`](src/main.and#L3229) | +76 | `need <= 127` and clusters are at most 128 sectors, so `total` stays small. The remainder correction is below one cluster. |
| [`disk_write_far`](src/main.and#L3254) | +74 | At most four sectors per step and 127 in all, so `done << 9` fits. Segment offsets wrap in 16 bits. |
| [`store_eof`](src/main.and#L3293) | +30 | `bytepos - 1` runs only for nonzero positions. The cluster index can reach 0xFFFF; see [unresolved item 1](#limits-of-the-arithmetic-review). |
| [`fcb_setup`](src/main.and#L3334) | +108 | Record * size is split into 16-bit halves, and both partial sums fit `u32`. Positions from 32 MiB are rejected. DTA trimming keeps `records * size <= 65535`. Disk capacity is not checked here. |
| [`fcb_store`](src/main.and#L3407) | +208 | Length splits into head, whole and tail without underflow. It does not cap the request by disk capacity. `last_index` truncates to `u16`; see [unresolved item 5](#limits-of-the-arithmetic-review). |
| [`disk_read_far`](src/main.and#L3518) | +62 | At most four sectors per step, and `got << 9` is at most 2048. |
| [`load_sectors`](src/main.and#L3535) | +58 | The buffered-sector offset is below `run << 9`, at most 65,024. The next DTA offset wraps in 16 bits. |
| [`load_device`](src/main.and#L3574) | +38 | Each request is at most 2048 bytes and `done` advances by the returned count, so it cannot pass `count`. |
| [`zero_far`](src/main.and#L3591) | +38 | The staging fill stops at 2048 bytes and each output part is at most `count - done`. |
| [`fcb_load`](src/main.and#L3611) | +120 | `file_size - bytepos` follows the EOF test. `next - offset` recovers the moved count modulo 65,536, and `size - rest` runs only for a nonzero remainder. |

### Devices, processes and boot

| Function | Bytes | Why the bare arithmetic is used |
| --- | ---: | --- |
| [`device_id`](src/main.and#L3693) | +42 | Reads eight name bytes. The suffix index runs from 4 to 7. |
| [`open_device`](src/main.and#L3726) | +56 | Clears FCB offsets 13..24 and shifts the date and time into bytes. |
| [`read_con_record`](src/main.and#L3782) | +46 | The 128-byte console request gives a line below 128 bytes, so line cursors stay inside the 131-byte `CONBUF`. `filled < count` bounds the output. |
| [`pack_dpb`](src/main.and#L4399) | +90 | Shifts by 8 split 16-bit fields into the fixed 20-byte DOS block. |
| [`setmem`](src/main.and#L3932) | +34 | The paragraph count is clamped to 0x0FFF before `<< 4`. `0x0C - diff` deliberately wraps to form the CALL 5 segment. PSP and TPA segments are 16-bit. |
| [`newbase26`](src/main.and#L3971) | +28 | `limit - dst` follows `limit > dst`. The copy covers PSP bytes 22..255. |
| [`load_com`](src/main.and#L3998) | +104 | File size is at most 0xEF00, so the image needs at most 0x1000 paragraphs and `loaded + 128` fits. The end of memory test uses `u32`. The cast of a 0x10000-byte stack top gives SP = 0. |
| [`int27_release`](src/main.and#L5060) | +22 | Rounding uses `u32`. `TSR_PSP + keep` may wrap, and the following `next < TSR_PSP` test relies on that. |
| [`abort_to_shell`](src/main.and#L5097) | +26 | Shifts by 8 assemble the saved offset and segment. The function has no add, subtract or multiply. |
| [`boot`](src/main.and#L6261) | +52 | `SHELL_SP >> 4` is 0x480 and `drive_count()` FAT slots of 0x120 paragraphs add at most another 0x480. BIOS KiB shift left by 6 into paragraphs. The banner loop stops at 28. |

## Limits of the arithmetic review

Source inspection left five questions about existing behavior. These cases need guest tests before drawing conclusions:

1. Empty-file allocation and truncation at the maximum 16-bit cluster index.
2. Tab erasure after the byte column counter wraps.
3. Whether caller-modified cluster fields always stay within the active FAT.
4. Directory sector rounding for unusually large BPB root entry counts.
5. The last cluster index for a transfer crossing the 32 MiB file-position boundary.

The geometry bounds also trust the BIOS to report floppy values (nonzero heads and sectors, fewer than 256 cylinders, a total that fits `u16`), and the clock bounds trust the BIOS tick counter to stay within one day. The kernel does not validate either.
