# json

Existing Andlang integer-only JSON parser, independent owned tree and malformed-input rejection; full JSON numeric support and pretty printer remain extensions.

Inspired by Goose's 18_json example by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/18_json.goose. Independent Andlang implementation; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift.
