# Ownership and memory in Andlang

Start with [the runnable tour](src/main.and). Follow a reading from a local variable into a collection, borrow it, then see what happens when the owner grows or leaves scope. Five small [rejected programs](compile_fail/) let you try the mistakes separately.

This example credits [Goose’s memory tour](https://github.com/aardappel/goose/blob/a8de9df3d36157418a26f452685d1fafa400ff59/samples/02_memory.goose) by Wouter van Oortmerssen and contributors for the topics. The code is an independent Andlang implementation.

## Run it

Use the installed [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory.

```sh
andlang build --locked --release
./target/andl/release/ownership
```

Run `./check.sh` to compare debug, release and interpreter output against [expected.out](expected.out). It also checks that the compiler rejects each deliberately invalid program with the expected error code. The script writes output and diagnostic logs under `target/`.

## What to look for

| Section | Experiment | What the output shows |
|---|---|---|
| 1. Transfers | Copy a small record, clone a list, move a string with `take`. | Changing the copy and growing the clone leave the originals alone. The callee receives the string. |
| 2. Views | Return a prefix slice, put it in a `scoped` window and read through a second shared reference. Then use `mut ref`. | The writer changes 10 to 15. The list grows only after the writer finishes. |
| 3. Handles | Save a typed ID, grow an arena, then follow a child’s parent ID. | The first node is still reachable among 1,002 nodes. Its value changes through a fresh lookup. |
| 4. Scratch space | Fill a new list and a reused list with the same bytes each round. | Both contain 16, 32 and 48 bytes in successive rounds. `clear()` retains reserved space in the current `List` implementation. |
| 5. Inline storage | Append to a fixed array with a logical length. | A view shows two initialized readings out of three available cells. The contract bounds the write and relates the new length to the old one. |
| 6. Packed text | Store words in one string with offsets into its UTF-8 bytes. | `café` occupies bytes 3 through 7. Its four characters use five bytes. The offsets count payload bytes, excluding the offset table and spare capacity. |
| 7. Pop | Take the last owned string out of a stack and clear the rest. | The popped string survives. Popping the empty list returns `None`. |
| 8. Slot reuse | Remove an entry, reject a second removal, then reuse the index. | Slot 0 advances from generation 0 to 1. The old key can neither read nor delete its replacement. |
| 9. Cleanup | Run the same scope to completion and with an early return. | Only the first run prints `finished`. Both run defers last-in-first-out, drop the pair before its fields, then drop the older local. |

### A reference, an arena ID or a slot key?

Use a **reference** for temporary access. Growing a `List` can relocate its storage. A reference to an element must be finished before that growth.

Use an **arena ID** to find a node again as the arena grows. The arena owns the nodes and frees them together. An ID records how to look up an element. It promises no fixed memory address. Always use it with the arena that issued it.

Use a **slot key** when individual entries come and go. The example implements a free list with a generation counter in ordinary Andlang. Every successful removal invalidates the old key. A slot at the maximum generation retires on removal. Keys are local to a single pool and do not detect use with another pool.

## Try the rejected programs

Each file is independent. For example, run the following command to see why the exclusive reference in section 2 ends before the next push.

```sh
andlang check --error-format=short compile_fail/grow_during_borrow.and
```

| Program | Expected error | Repair to try |
|---|---|---|
| [Use after move](compile_fail/use_after_move.and) | E0505 | Print the name before transferring it, or pass a clone if both owners need a string. |
| [Growth during a borrow](compile_fail/grow_during_borrow.and) | E0601 | Finish updating `first` in an inner block before calling `push`. |
| [Overlapping views](compile_fail/overlapping_views.and) | E0603 | Read the shared slice in an inner block, then update the original array. |
| [Escaping a local](compile_fail/escape_local.and) | E0613 | Return the owned list or borrow from a caller-supplied slice as `prefix` does. |
| [Moving from an index](compile_fail/move_from_index.and) | E0530 | Use `ref first = names[0]` to read in place or `names.remove(0)` to take ownership. |

The checker enforces the borrow and move rules illustrated here. The slot generation check runs at runtime. The contracts document and check conditions on the exercises. This example makes no formal proof or allocation-count claim.
