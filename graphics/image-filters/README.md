# Filtering grayscale images by row

Generate a disk on a checkerboard. Alternate two buffers for eight box blurs, then combine horizontal and vertical Sobel gradients with saturation. Print eight histogram bins and the count above 128 for each image.

## Try it

Run `./target/andl/release/image_filters --blur > blurred.pgm` or `./target/andl/release/image_filters --edges > edges.pgm` to view each result in plain PGM format. The outermost pixels retain their values during blur and become black in the edge map.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/image_filters > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 22_image_filters sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/22_image_filters.goose. Independently written Andlang; no Goose code copied.
