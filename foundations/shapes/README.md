# shapes

Look up a shape by its owned label and calculate its area with an exhaustive match on a tagged enum.

Inspired by Goose's 05_shapes sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/05_shapes.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/shapes > target/actual.out &&
  diff -u expected.out target/actual.out
```
