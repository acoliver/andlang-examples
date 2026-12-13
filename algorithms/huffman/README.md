# huffman

Build a prefix tree, pack encoded bits, decode and check the round trip; deterministic fixed input.

Inspired by Goose's 12_huffman sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/12_huffman.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/huffman > target/actual.out &&
  diff -u expected.out target/actual.out
```
