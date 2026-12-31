# A calculator with persistent variables

Read one expression or assignment per line. A lookahead token carries the source span for an identifier. Parse floating-point arithmetic, parentheses, unary minus and right-associative powers. Store the assignment only after full evaluation succeeds.

## Try it

Try x = 2.5 followed by x = 1/0 and then x. Errors in an assignment use byte offsets relative to its right side. Unary minus binds before ^. Literals accept decimal digits and an optional decimal point. No scientific notation is used.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/calculator < input.txt > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 17_calc example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/17_calc.goose. Independent Andlang implementation; no Goose code copied.
