# order records

Owned variable-length order records and item lists with per-customer totals; no dependence on packed variable-size structs.

Inspired by Goose's 16_records sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/16_records.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
