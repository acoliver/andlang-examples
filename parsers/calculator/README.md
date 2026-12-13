# calculator

Interactive recursive-descent calculator, typed errors and stdin. Uses existing Andlang lexer/parser.

Inspired by Goose's 17_calc example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/17_calc.goose. Independent Andlang implementation; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable with stdin redirected from input.txt and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift.
