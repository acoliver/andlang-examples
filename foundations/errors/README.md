# Errors, absence and propagation

Carry a row number through a record import with Result and ?. Lookups return Option because an absent account is expected. Keep the arithmetic example for division, overflow and nested error conversion.

## Try it

Put an invalid age on the second line. The importer returns the failing row and discards the partial list. Compare that with a successful load and a missing name.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/errors > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 04_errors example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/04_errors.goose. Independent implementation from acoliver/andlang tests/maturity/safe_divide/main.and, blob 11a5a2cdef794e3f681b1839418327750a9a5cb4; no Goose code copied.
