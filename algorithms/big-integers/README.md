# Arithmetic beyond machine integers

Use base 10⁹ limbs for addition, schoolbook multiplication, small-divisor long division and exponentiation by squaring. Print 100!, Fibonacci(500) and 2^1000 in decimal.

## Try it

Follow the carry in (10⁹ + 1)². Long division walks the limbs in reverse. Compare the final remainder with pow(2, 1000, 97) in Python.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/big_integers > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 08_bignum sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/08_bignum.goose. Independently written Andlang; no Goose code copied.
