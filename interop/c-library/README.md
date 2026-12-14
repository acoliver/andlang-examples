# Calling C through narrow adapters

Pass slices as pointer and length, use C math and a by-value div result, and sort records with Andlang callbacks. The memchr adapter returns an index, keeping the temporary pointer inside the function.

## Try it

Search beyond an embedded zero byte. Then shorten the slice and see the match disappear. The comparator also handles the minimum signed integer. This example requires a compatible host C ABI and a native build.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/c_library > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 24_call_c example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/24_call_c.goose. Independent implementation from acoliver/andlang tests/maturity/call_c/main.and, blob ad2cfb02a7740dd45a15216193ae9355e98320b0; no Goose code copied.
