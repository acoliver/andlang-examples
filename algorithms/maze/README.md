# maze

BFS maze with typed arena handles; weighted Dijkstra is a remaining extension.

Inspired by Goose's 11_maze example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/11_maze.goose. Independent implementation from acoliver/andlang tests/maturity/graph_bfs/main.and, blob 7a3fd62142bdb7109ff8dc4ba8c5cf17715d0c77; no Goose code copied.

Build from this directory with `andlang build --release` using [andlang-build](https://github.com/acoliver/andlang-build). Run the executable and compare stdout with expected.out. The golden output comes from the compiler maturity corpus. Package build and comparison still need CI verification.
