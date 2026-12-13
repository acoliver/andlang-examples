# image filters

Scalar 3x3 box blur and Sobel horizontal gradient over slices; contracts on kernel bounds and deterministic values.

Inspired by Goose's 22_image_filters sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/22_image_filters.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/image_filters > target/actual.out &&
  diff -u expected.out target/actual.out
```
