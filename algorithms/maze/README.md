# Fewest steps or lowest cost?

First draw the breadth-first route. Run Dijkstra with a binary heap on the same arena graph and check agreement at unit cost. Then flood the marked interior cells, charging four per entry.

## Try it

Compare the step count with the final cost. Lower the water cost to one in both the assignment and the cost report. The disconnected test distinguishes an unreachable goal from a zero-length walk.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/maze > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 11_maze example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/11_maze.goose. Independent implementation from acoliver/andlang tests/maturity/graph_bfs/main.and, blob 7a3fd62142bdb7109ff8dc4ba8c5cf17715d0c77; no Goose code copied.
