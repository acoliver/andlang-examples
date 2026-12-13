# event loop server

Deterministic simulated nonblocking line server with explicit connection states and partial reads/writes; native async and typed resumable frames remain v0.8 and acoliver/andlang#141.

Inspired by Goose's 35_coro_server sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/35_coro_server.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/event_loop_server > target/actual.out &&
  diff -u expected.out target/actual.out
```
