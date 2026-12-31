# Sudoku with constrained search

Parse 81 clues, reject contradictory givens, track row, column and box masks and branch on the cell with the fewest candidates. A separate scan checks the completed grid.

## Try it

Try the second puzzle in the tests. A failed guess toggles its three digit bits back before the next branch. Dots and zeros both represent empty cells.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/sudoku > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 10_sudoku sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/10_sudoku.goose. Independently written Andlang; no Goose code copied.
