# bytecode vm

Stack VM with tagged opcodes, checked stack and instruction budget, two programs.

Inspired by Goose's 19_vm example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/19_vm.goose. Independent Andlang implementation; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift.
