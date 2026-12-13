# patrol replay

Explicit typed NPC state machine with checkpoint/replay; no coroutine lowering or suspended borrows. Native resumable frames tracked in acoliver/andlang#141.

Inspired by Goose's 34_coro_patrol sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/34_coro_patrol.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/patrol_replay > target/actual.out &&
  diff -u expected.out target/actual.out
```
