# bytecode vm

Run a stack machine with tagged opcodes. Check an arithmetic result, stack underflow and a budget that expires just before the halt instruction.

Inspired by Goose's 19_vm example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/19_vm.goose. Independent Andlang implementation; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/bytecode_vm > target/actual.out &&
  diff -u expected.out target/actual.out
```
