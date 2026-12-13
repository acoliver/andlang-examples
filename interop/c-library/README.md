# c library

Native C ABI example; existing libm and libc declarations, scoped unsafe.

Inspired by Goose's 24_call_c example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/24_call_c.goose. Independent implementation from acoliver/andlang tests/maturity/call_c/main.and, blob ad2cfb02a7740dd45a15216193ae9355e98320b0; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/c_library > target/actual.out &&
  diff -u expected.out target/actual.out
```
