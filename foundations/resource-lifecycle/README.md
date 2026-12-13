# resource lifecycle

Move-only connection owns a buffer; demonstrate cleanup on normal, early and explicit consuming exits. Strict must-consume obligations remain acoliver/andlang#140.

Inspired by Goose's 33_linear_handles sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/33_linear_handles.goose. Independently written Andlang; no Goose code copied.

Run `andlang build --release` from this directory using [andlang-build](https://github.com/acoliver/andlang-build); run the executable and compare stdout to expected.out. Golden output is hand-derived, not yet executed. Reviewer should run andlang test/build and correct any compiler dialect drift. This is a focused demonstration, not a production library.
