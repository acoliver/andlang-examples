# Sorting and searching slices

Add stable insertion sort over a subrange and a binary lower bound to the generic quicksort, mergesort and standard sort comparison. The lower bound is relative to the slice.

## Try it

Find 2 and insert 7 in the sorted middle. The guard values 99 and 0 should stay in place. Deterministic comparisons replace timing claims.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/sorting > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 09_sorting example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/09_sorting.goose. Independent implementation from acoliver/andlang tests/maturity/generic_sort/main.and, blob ac6e1b85d2b51b94921a4247412e4d48a6b2aba7; no Goose code copied.
