# big integers

Base-10^9 arbitrary precision addition and multiplication by a small integer; factorial and Fibonacci.

Inspired by Goose's 08_bignum sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/08_bignum.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift.
