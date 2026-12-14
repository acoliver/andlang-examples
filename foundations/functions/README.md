# Functions as selection policies

Compare a generic maximum with a caller-supplied ranking policy. Pass a named function and a closure capturing a price weight, visit adjacent elements with a mutable capture and stop a search at the first match.

## Try it

Increase the price weight from 1 to 2. The slower route wins. The callback returns a decision and the enclosing search performs the early return.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/functions > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 06_functions sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/06_functions.goose. Independently written Andlang; no Goose code copied.
