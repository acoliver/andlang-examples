# Checkpoint and replay a patrol

Two guards follow separate routes, pause, raise alerts, pursue the last known position and return. Each script receives a Sense and yields an Act. Only the world applies movement. A checkpoint copies both scripts along with the map state.

## Try it

Watch the same checkpoint lead to different alerts when the intruder turns west or east. The asterisk marks a guard sharing a cell with the intruder. The test also restores a chase in progress. These explicit state machines illustrate the protocol for resumable frames tracked in acoliver/andlang#141.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/patrol_replay > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 34_coro_patrol sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/34_coro_patrol.goose. Independently written Andlang; no Goose code copied.
