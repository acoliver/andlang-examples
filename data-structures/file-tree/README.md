# file tree

In-memory directory tree with arena ownership, checked moves and recursive removal. Reusable slot/range pools tracked in acoliver/andlang#138; no filesystem mutation.

Inspired by Goose's 26_file_tree sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/26_file_tree.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
