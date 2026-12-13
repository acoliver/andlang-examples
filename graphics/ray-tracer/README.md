# ray tracer

Orthographic primary rays against a sphere with Lambert-like shading; portable PPM output. More shapes and reflections are follow-ups; no SIMD or GPU dependency.

Inspired by Goose's 21_raytrace sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/21_raytrace.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
