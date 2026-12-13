# Word frequencies from UTF-8 files

Pass a path to the executable or run without arguments for the embedded passage. Lowercase the text, count owned keys, rank ties by insertion order and handle a final word with no trailing newline.

## Try it

Try a file containing only Café café with no newline. Both tokens count, the letter summary accepts fewer than five letters and absent lookup keys report zero. Apostrophes are treated as word characters.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/word_frequency > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 15_word_freq example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/15_word_freq.goose. Independent implementation from acoliver/andlang tests/maturity/word_frequency/main.and, blob 4a810fed9e002b668a1f921053597c7d4916800f; no Goose code copied.
