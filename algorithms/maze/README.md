# maze

BFS maze with typed arena handles; weighted Dijkstra is a remaining extension.

Inspired by Goose's 11_maze example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/11_maze.goose. Independent implementation from acoliver/andlang tests/maturity/graph_bfs/main.and, blob 7a3fd62142bdb7109ff8dc4ba8c5cf17715d0c77; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/maze > target/actual.out &&
  diff -u expected.out target/actual.out
```
