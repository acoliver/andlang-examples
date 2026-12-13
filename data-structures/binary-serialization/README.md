# binary serialization

Explicit little-endian length-framed byte encoding and checked decoding. Binary file writing depends on existing acoliver/andlang#25; this version tests byte buffers, not disk persistence.

Inspired by Goose's 25_serialize sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/25_serialize.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
