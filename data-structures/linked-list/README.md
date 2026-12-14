# A doubly linked deque

Use eight reusable slots, explicit end markers and two endpoint indices. Splice into the middle, walk backwards, remove a tail and drain the front.

## Try it

Removing a middle node repairs both adjacent links. Slot indices are valid only until removal. This bounded example panics when full and deliberately makes the eight-slot search visible.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/linked_list > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 13_linked_list sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/13_linked_list.goose. Independently written Andlang; no Goose code copied.
