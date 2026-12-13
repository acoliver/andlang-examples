# order records

Owned variable-length order records and item lists with per-customer totals; no dependence on packed variable-size structs.

Inspired by Goose's 16_records sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/16_records.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/order_records > target/actual.out &&
  diff -u expected.out target/actual.out
```
