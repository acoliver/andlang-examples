# A tour of Andlang

Calibrate a sensor window using fixed-width scalars, a mutable slice and a growable history. A tuple returns both extrema. A generic comparison, an optional search and an enum turn those readings into an alarm.

## Try it

Change the threshold from 25 to 26. A strict comparison now produces Missing. Check that the two guard cells outside the borrowed slice stay zero.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/language_tour > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 01_tour sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/01_tour.goose. Independently written Andlang; no Goose code copied.
