# Moving and reclaiming directory trees

Keep parent links and per-directory child lists in an arena. Reject cycles before unlinking a subtree. Return deleted slots in postorder and check generations when reusing them.

## Try it

Watch main.and survive the removal of tmp. The next directory takes the same slot, but the stale key cannot remove it. Keys belong to one tree. This in-memory model allocates child lists normally. Pooled variable-length runs are tracked in acoliver/andlang#138.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/file_tree > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 26_file_tree sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/26_file_tree.goose. Independently written Andlang; no Goose code copied.
