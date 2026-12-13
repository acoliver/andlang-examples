# ray tracer

Orthographic primary rays against a sphere with Lambert-like shading; portable PPM output. More shapes and reflections are follow-ups; no SIMD or GPU dependency.

Inspired by Goose's 21_raytrace sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/21_raytrace.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/ray_tracer > target/actual.out &&
  diff -u expected.out target/actual.out
```
