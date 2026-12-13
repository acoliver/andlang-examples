# Tracing light through a scene

Trace perspective rays against three colored spheres and a checkerboard floor. Nearest-hit selection handles occlusion. Secondary rays produce hard shadows and two levels of mirror reflection.

## Try it

Run without arguments for a text preview. Use `./target/andl/release/ray_tracer --ppm > scene.ppm` for the 320×200 color image in plain PPM format. Set the depth in main to zero to see only direct light and ambient shading.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/ray_tracer > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 21_raytrace sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/21_raytrace.goose. Independently written Andlang; no Goose code copied.
