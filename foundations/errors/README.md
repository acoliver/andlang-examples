# errors

Inspired by Goose's 04_errors example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/04_errors.goose. Independent implementation from acoliver/andlang tests/maturity/safe_divide/main.and, blob 11a5a2cdef794e3f681b1839418327750a9a5cb4; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/errors > target/actual.out &&
  diff -u expected.out target/actual.out
```
