# Huffman coding from bytes to bits

Combine the lightest two subtrees in a min-heap, cache prefix codes and pack them most-significant bit first. Decode directly against the source bytes, including UTF-8 and single-symbol inputs.

## Try it

Compare the payload size with the original. The report excludes the codebook. This in-memory exercise limits codes to 64 bits and leaves the tree available to the decoder.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/huffman > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 12_huffman sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/12_huffman.goose. Independently written Andlang; no Goose code copied.
