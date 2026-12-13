# big integers

Base-10^9 arbitrary precision addition and multiplication by a small integer; factorial and Fibonacci.

Inspired by Goose's 08_bignum sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/08_bignum.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/big_integers > target/actual.out &&
  diff -u expected.out target/actual.out
```
