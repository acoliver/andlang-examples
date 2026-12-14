# Sieve of Eratosthenes

Mark composites starting at the square of each prime, then scan once for twin primes, final-digit counts and a wrapping checksum. Empty and singleton slices are valid.

## Try it

The upper bound is exclusive. Compare lengths 2 and 3. The only primes ending in 2 and 5 are the digits themselves. The checksum wraps intentionally. No bounds-check elimination is assumed.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/prime_sieve > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 07_sieve example (Wouter van Oortmerssen and contributors): https://github.com/aardappel/goose/blob/master/samples/07_sieve.goose. Independent implementation from acoliver/andlang tests/maturity/primes_sieve/main.and, blob cd7d121c72f49f1d31326e4899373f6f7366383c; no Goose code copied.
