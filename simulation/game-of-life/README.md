# game of life

Double buffered toroidal grid with a blinker regression.

Inspired by Goose's 20_life sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/20_life.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/game_of_life > target/actual.out &&
  diff -u expected.out target/actual.out
```
