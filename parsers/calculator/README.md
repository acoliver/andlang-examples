# calculator

Interactive recursive-descent calculator, typed errors and stdin. Uses existing Andlang lexer/parser.

Inspired by Goose's 17_calc example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/17_calc.goose. Independent Andlang implementation; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/calculator < input.txt > target/actual.out &&
  diff -u expected.out target/actual.out
```
