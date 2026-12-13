# image filters

Scalar 3x3 box blur and Sobel horizontal gradient over slices; contracts on kernel bounds and deterministic values.

Inspired by Goose's 22_image_filters sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/22_image_filters.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
