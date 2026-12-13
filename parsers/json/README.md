# json

Existing Andlang integer-only JSON parser, independent owned tree and malformed-input rejection; full JSON numeric support and pretty printer remain extensions.

Inspired by Goose's 18_json example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/18_json.goose. Independent Andlang implementation; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/json > target/actual.out &&
  diff -u expected.out target/actual.out
```
