# Owning a table of connections

Each move-only connection owns its unread bytes. Assemble fragmented ASCII lines, reverse complete requests, and consume a connection on explicit close or a protocol error. Removing a middle entry moves the last peer without losing its pending input.

## Try it

Count the buffer releases in the transcript, including the cancellation path. Drop handles cleanup when the table goes out of scope. Andlang does not require every path to call close explicitly. Strict linear obligations are tracked in acoliver/andlang#140.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/resource_lifecycle > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 33_linear_handles sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/33_linear_handles.goose. Independently written Andlang; no Goose code copied.
