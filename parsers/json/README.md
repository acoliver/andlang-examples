# Parse, query and pretty-print JSON

Validate the JSON number grammar and retain each numeric token as text, including trailing zeros and exponents. Query an array in an object by key and position. Print the owned tree with indentation and escaped control characters.

## Try it

Try a large integer or -0. Parsing and formatting preserve spelling without converting through floating point. The parser caps nesting at 256 and reports errors by byte offset. The round-trip test checks that a second formatting pass is identical.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/json > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 18_json example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/18_json.goose. Independent Andlang implementation; no Goose code copied.
