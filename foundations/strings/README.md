# strings

Split owned text into words, join them again and iterate over the characters of `café`. The final count measures UTF-8 bytes.

Inspired by Goose's 03_strings sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/03_strings.goose. Independently written Andlang; no Goose code copied.

From this directory, use [andlang-build](https://github.com/acoliver/andlang-build) to build and compare the program’s output byte for byte.

```sh
andlang build --release &&
  ./target/andl/release/strings > target/actual.out &&
  diff -u expected.out target/actual.out
```
