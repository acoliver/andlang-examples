# event loop server

Deterministic simulated nonblocking line server with explicit connection states and partial reads/writes; native async and typed resumable frames remain v0.8 and acoliver/andlang#141.

Inspired by Goose's 35_coro_server sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/35_coro_server.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
