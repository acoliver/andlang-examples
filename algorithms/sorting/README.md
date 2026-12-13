# sorting

Inspired by Goose's 09_sorting example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/09_sorting.goose. Independent implementation from acoliver/andlang tests/maturity/generic_sort/main.and, blob ac6e1b85d2b51b94921a4247412e4d48a6b2aba7; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/sorting > target/actual.out &&
  diff -u expected.out target/actual.out
```
