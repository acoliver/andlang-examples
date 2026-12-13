# linked list

Doubly linked list with fixed-capacity reusable slots, explicit indices and checked removal; generic slot pools tracked in acoliver/andlang#138.

Inspired by Goose's 13_linked_list sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/13_linked_list.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/linked_list > target/actual.out &&
  diff -u expected.out target/actual.out
```
