# Search trees with typed handles

Insert unique keys, traverse in order, search iteratively, find both extrema and compute tree height recursively. Arena IDs link the nodes across storage growth.

## Try it

Compare the balanced seven-node example with ascending insertion in the test. The tree has no balancing step, so the worst-case recursive depth grows linearly.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/binary_search_tree > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 14_bst sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/14_bst.goose. Independently written Andlang; no Goose code copied.
