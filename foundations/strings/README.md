# Strings for a departure board

Follow a station name from an input line to a platform sign. In Andlang, a `String` owns UTF-8 text, a `str` borrows a view of it, and a `char` represents one Unicode scalar. The [runnable tour](src/main.and) shows when each is useful.

The topics come from [Goose sample 03](https://github.com/aardappel/goose/blob/a8de9df3d36157418a26f452685d1fafa400ff59/samples/03_strings.goose) by Wouter van Oortmerssen and contributors. This independent Andlang example uses a fictional departure board.

## Run the example

With [andlang-build](https://github.com/acoliver/andlang-build) installed, run these commands from this directory.

```sh
andlang build --locked --release
./target/andl/release/strings
```

Run `./check.sh` for the complete exercise. It compares debug, release and interpreted output with [expected.out](expected.out), runs the five tests in all three modes and checks both intentional errors below.

## Follow the text

| Section | Try it | What to notice |
|---|---|---|
| 1. Building and formatting | Change the line code from 42 to 255. | The same number prints as `00FF` and `11111111`. The interpolated message survives clearing its builder. |
| 2. Searching and slicing | Try `destino = A=B`. | `field` finds the first separator, trims both sides and returns two views in a `scoped` record. The second equals sign belongs to the value. |
| 3. Splitting and joining | Inspect the two adjacent separators in `Retiro\|12\|\|Tigre`. | The empty column counts. Station names become owned strings so they can be joined after the row is cleared. The banner streams words directly into its output. |
| 4. Parsing | Compare `unsigned("2a", 16)` and `unsigned("2a", 10)`. | The first returns `Some(42)`. The second returns `None`. A valid zero remains distinguishable from a failure. |
| 5. Sorting | Read the sorted index beside the original first departure. | The comparator borrows the names and reorders only their integer positions. It uses string order without locale-specific collation. |
| 6. Replacement and case | Change the replacement or try `Straße` in uppercase. | Joining borrowed spans replaces non-overlapping matches. One scalar, `ß`, becomes two letters, `SS`. |
| 7. UTF-8 | Compare the byte dump with the character loop. | `café` has five bytes and four scalars. The final `é` starts at byte 3 and occupies `C3 A9`. |
| 8. Inline text and display | Give the second sign a different platform. | The record copies eight inline character slots and a length. Its `Display` implementation builds a temporary string to render the occupied slots. |

## Two mistakes to try

**Changing an owner while its view is live.** In [mutate_borrowed.and](mistakes/mutate_borrowed.and) the program keeps a slice, appends to its owner and uses the slice again. The compiler reports E0601. Move the print before the append in an inner scope, or make an owned copy if you need the old text afterward.

```sh
andlang check --error-format=short mistakes/mutate_borrowed.and
```

**Cutting a character in half.** In [split_scalar.and](mistakes/split_scalar.and) the program compiles, then panics because byte 4 falls inside `é`. Try `word[..3]` for `caf` or `word[..5]` for the whole word. Use `char_indices()` to find boundaries in unfamiliar text.

```sh
andlang run --error-format=short mistakes/split_scalar.and
```

## Limits of the examples

The two helpers in [numbers.and](src/numbers.and) are local to this package. `unsigned` checks each digit and arithmetic operation for bases 2 through 36 and rejects values above `u32.MAX`. `decimal` accepts an optional sign, an integer part, an optional decimal fraction and an optional signed exponent introduced by `e` or `E`. A decimal point needs digits on both sides. The significand is limited to nine digits including leading zeros, and the exponent ranges from −9 through 9. Calculations use ordinary `f64` rounding.

The sign capacity counts scalars. A precomposed `é` uses one slot. An `e` followed by a combining acute accent uses two, even when they look identical. The test suite checks both forms.
