# word frequency

Owned Map keys rather than stored borrowed slices.

Inspired by Goose's 15_word_freq example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/15_word_freq.goose. Independent implementation from acoliver/andlang tests/maturity/word_frequency/main.and, blob 4a810fed9e002b668a1f921053597c7d4916800f; no Goose code copied.

Build from this directory with `andlang build --release` using [andlang-build](https://github.com/acoliver/andlang-build). Run the executable and compare stdout with expected.out. The golden output comes from the compiler maturity corpus. Package build and comparison still need CI verification.
