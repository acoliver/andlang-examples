# A flat order book

Parse buyer|sku:quantity@cents,... records. One shared list owns the line items and each order stores a range. Invalid rows roll back. Checked arithmetic and integer cents keep totals exact.

## Try it

Give the second item zero quantity. The test checks that no partial order survives. SKUs are owned strings and the list is append-only. No packed ABI is assumed.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/order_records > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 16_records sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/16_records.goose. Independently written Andlang; no Goose code copied.
