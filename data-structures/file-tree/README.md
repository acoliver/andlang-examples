# file tree

In-memory directory tree with arena ownership, checked moves and recursive removal. Reusable slot/range pools tracked in acoliver/andlang#138; no filesystem mutation.

Inspired by Goose's 26_file_tree sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/26_file_tree.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/file_tree > target/actual.out &&
  diff -u expected.out target/actual.out
```
