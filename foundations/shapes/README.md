# Geometry with tagged values

Match circles, rectangles, triangles and points exhaustively. Scale dimensions and count sides, then use a flat UTF-8 label buffer with indexed ranges alongside fixed-size shape values.

## Try it

Change the scale factor. Areas grow with its square. The order of the four index lookups is independent of the order in which labels were appended.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/shapes > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 05_shapes sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/05_shapes.goose. Independently written Andlang; no Goose code copied.
