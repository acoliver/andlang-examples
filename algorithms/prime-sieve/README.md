# prime sieve

Inspired by Goose's 07_sieve example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/07_sieve.goose. Independent implementation from acoliver/andlang tests/maturity/primes_sieve/main.and, blob cd7d121c72f49f1d31326e4899373f6f7366383c; no Goose code copied.

The expected output comes from the Andlang compiler maturity suite.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/prime_sieve > target/actual.out &&
  diff -u expected.out target/actual.out
```
