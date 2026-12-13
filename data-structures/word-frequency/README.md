# word frequency

Owned Map keys rather than stored borrowed slices.

Inspired by Goose's 15_word_freq example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/15_word_freq.goose. Independent implementation from acoliver/andlang tests/maturity/word_frequency/main.and, blob 4a810fed9e002b668a1f921053597c7d4916800f; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/word_frequency > target/actual.out &&
  diff -u expected.out target/actual.out
```
