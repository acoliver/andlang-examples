# A stack machine with branches

Disassemble a program, then execute an iterative factorial and countdown using a program counter, two registers, conditional and backward jumps, checked arithmetic and a step budget.

## Try it

Follow instruction 5 to the exit at 15. An infinite jump to itself exhausts the budget even though the program counter never increases. Try 21! to exercise overflow handling.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/bytecode_vm > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 19_vm example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/19_vm.goose. Independent Andlang implementation; no Goose code copied.
