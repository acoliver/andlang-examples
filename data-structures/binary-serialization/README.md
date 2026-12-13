# binary serialization

Explicit little-endian length-framed byte encoding and checked decoding. Binary file writing depends on existing acoliver/andlang#25; this version tests byte buffers, not disk persistence.

Inspired by Goose's 25_serialize sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/25_serialize.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/binary_serialization > target/actual.out &&
  diff -u expected.out target/actual.out
```
