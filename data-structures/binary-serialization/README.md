# Relocatable word indexes

Start with a count and little-endian u32 values. Then pack a word-frequency map into variable-length records addressed by self-relative offsets. Check every link and the exact end of the image before querying the bytes in place.

## Try it

Run `./target/andl/release/binary_serialization --save` to write and reload `target/words.idx`. The compact example uses lowercase ASCII words separated by spaces and seven-bit fields so the UTF-8 writer can save its bytes unchanged. Arbitrary binary writes are tracked in acoliver/andlang#25. The verifier checks framing and record contents. It does not check uniqueness of keys.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/binary_serialization > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 25_serialize sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/25_serialize.goose. Independently written Andlang; no Goose code copied.
