# linked list

Doubly linked list with fixed-capacity reusable slots, explicit indices and checked removal; generic slot pools tracked in acoliver/andlang#138.

Inspired by Goose's 13_linked_list sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/13_linked_list.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
