# sudoku

Backtracking with row, column and box checks. Validate a solved puzzle independently.

Inspired by Goose's 10_sudoku sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/10_sudoku.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift.
