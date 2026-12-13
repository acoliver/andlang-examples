# c library

Native C ABI example; existing libm and libc declarations, scoped unsafe.

Inspired by Goose's 24_call_c example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/24_call_c.goose. Independent implementation from acoliver/andlang tests/maturity/call_c/main.and, blob ad2cfb02a7740dd45a15216193ae9355e98320b0; no Goose code copied.

Build from this directory with `andlang build --release` using [andlang-build](https://github.com/acoliver/andlang-build). Run the executable and compare stdout with expected.out. The golden output comes from the compiler maturity corpus. Package build and comparison still need CI verification.
