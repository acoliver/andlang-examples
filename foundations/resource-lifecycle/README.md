# resource lifecycle

Move-only connection owns a buffer; demonstrate cleanup on normal, early and explicit consuming exits. Strict must-consume obligations remain acoliver/andlang#140.

Inspired by Goose's 33_linear_handles sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/33_linear_handles.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/resource_lifecycle > target/actual.out &&
  diff -u expected.out target/actual.out
```
