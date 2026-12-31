# Conway’s Life on a torus

Follow a blinker and a glider through alternating buffers. Count live cells and render every fourth glider generation, including its wrap across both edges.

## Try it

After twenty steps all 25 cells should match the initial board. The test also places a blinker astride the left and right edges.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/game_of_life > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 20_life sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/20_life.goose. Independently written Andlang; no Goose code copied.
