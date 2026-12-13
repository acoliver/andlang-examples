# andlang-examples

Example programs written in [Andlang](https://github.com/acoliver/andlang), a systems programming language targeting Rust-class performance and Go-class build times.

Andlang is pre-alpha. Each example is an independent native package where practical, arranged by problem domain rather than the tool that renders its output.

## Build and validate

Install the [Andlang project toolchain](https://github.com/acoliver/andlang-build) following its installation guide. From an example directory containing `andlang.toml`:

```sh
andlang build --release
```

Use the installed dispatcher, not stage0, Cargo, or direct C compilation. Run the resulting program and compare its stdout against `expected.out` where provided. Redirect `input.txt` to stdin for examples that specify it. Existing examples may have their own larger corpus or special platform requirements. Run `andlang test` when a package includes native tests. Never claim a build or golden test passed without running it.

## Existing examples

| Directory | Description |
|---|---|
| [console/pong](console/pong) | Console Pong |
| [console/gwbasic](console/gwbasic) | GW-BASIC interpreter with a PC-BASIC golden corpus |
| [console/webserver](console/webserver) | Web server |
| [console/codegen-probe](console/codegen-probe) | Code-generation probe |

The [DOS kernel example PR](https://github.com/acoliver/andlang-examples/pull/3) belongs under `os/dos/`.

## Application catalog

The following independently implemented examples take inspiration from the application topics in [Goose's sample catalog](https://github.com/aardappel/goose/tree/master/samples), by Wouter van Oortmerssen and contributors. We credit upstream per package but use Andlang's own idioms, ownership, contracts and build system. Goose source and third-party assets are not copied. Existing Andlang maturity code may be reused with its provenance recorded.

The table records the initial tracked PR/issue, not a claim that all packages have merged or passed CI. Deferred entries await native capabilities; no placeholder source is necessary.

| Package path | Issue | Initial implementation |
|---|---|---|
| `foundations/language-tour` | [#23](https://github.com/acoliver/andlang-examples/issues/23) | [Draft #27](https://github.com/acoliver/andlang-examples/pull/27) |
| `foundations/ownership` | [#24](https://github.com/acoliver/andlang-examples/issues/24) | [Draft #28](https://github.com/acoliver/andlang-examples/pull/28) |
| `foundations/strings` | [#25](https://github.com/acoliver/andlang-examples/issues/25) | [Draft #29](https://github.com/acoliver/andlang-examples/pull/29) |
| `foundations/errors` | [#13](https://github.com/acoliver/andlang-examples/issues/13) | [Draft #19](https://github.com/acoliver/andlang-examples/pull/19) |
| `foundations/shapes` | [#26](https://github.com/acoliver/andlang-examples/issues/26) | [Draft #30](https://github.com/acoliver/andlang-examples/pull/30) |
| `foundations/functions` | [#31](https://github.com/acoliver/andlang-examples/issues/31) | [Draft #35](https://github.com/acoliver/andlang-examples/pull/35) |
| `foundations/resource-lifecycle` | [#61](https://github.com/acoliver/andlang-examples/issues/61) | [Draft #64](https://github.com/acoliver/andlang-examples/pull/64) |
| `algorithms/prime-sieve` | [#11](https://github.com/acoliver/andlang-examples/issues/11) | [Draft #18](https://github.com/acoliver/andlang-examples/pull/18) |
| `algorithms/big-integers` | [#32](https://github.com/acoliver/andlang-examples/issues/32) | [Draft #36](https://github.com/acoliver/andlang-examples/pull/36) |
| `algorithms/sorting` | [#12](https://github.com/acoliver/andlang-examples/issues/12) | [Draft #17](https://github.com/acoliver/andlang-examples/pull/17) |
| `algorithms/sudoku` | [#33](https://github.com/acoliver/andlang-examples/issues/33) | [Draft #37](https://github.com/acoliver/andlang-examples/pull/37) |
| `algorithms/maze` | [#16](https://github.com/acoliver/andlang-examples/issues/16) | [Draft #21](https://github.com/acoliver/andlang-examples/pull/21) |
| `algorithms/huffman` | [#39](https://github.com/acoliver/andlang-examples/issues/39) | [Draft #43](https://github.com/acoliver/andlang-examples/pull/43) |
| `data-structures/linked-list` | [#40](https://github.com/acoliver/andlang-examples/issues/40) | [Draft #44](https://github.com/acoliver/andlang-examples/pull/44) |
| `data-structures/binary-search-tree` | [#41](https://github.com/acoliver/andlang-examples/issues/41) | [Draft #45](https://github.com/acoliver/andlang-examples/pull/45) |
| `data-structures/word-frequency` | [#14](https://github.com/acoliver/andlang-examples/issues/14) | [Draft #22](https://github.com/acoliver/andlang-examples/pull/22) |
| `data-structures/order-records` | [#42](https://github.com/acoliver/andlang-examples/issues/42) | [Draft #46](https://github.com/acoliver/andlang-examples/pull/46) |
| `data-structures/binary-serialization` | [#55](https://github.com/acoliver/andlang-examples/issues/55) | [Draft #59](https://github.com/acoliver/andlang-examples/pull/59) |
| `data-structures/file-tree` | [#56](https://github.com/acoliver/andlang-examples/issues/56) | [Draft #60](https://github.com/acoliver/andlang-examples/pull/60) |
| `parsers/calculator` | [#48](https://github.com/acoliver/andlang-examples/issues/48) | [Draft #51](https://github.com/acoliver/andlang-examples/pull/51) |
| `parsers/json` | [#49](https://github.com/acoliver/andlang-examples/issues/49) | [Draft #52](https://github.com/acoliver/andlang-examples/pull/52) |
| `interpreters/bytecode-vm` | [#47](https://github.com/acoliver/andlang-examples/issues/47) | [Draft #50](https://github.com/acoliver/andlang-examples/pull/50) |
| `simulation/game-of-life` | [#34](https://github.com/acoliver/andlang-examples/issues/34) | [Draft #38](https://github.com/acoliver/andlang-examples/pull/38) |
| `simulation/patrol-replay` | [#62](https://github.com/acoliver/andlang-examples/issues/62) | [Draft #65](https://github.com/acoliver/andlang-examples/pull/65) |
| `graphics/ray-tracer` | [#53](https://github.com/acoliver/andlang-examples/issues/53) | [Draft #57](https://github.com/acoliver/andlang-examples/pull/57) |
| `graphics/image-filters` | [#54](https://github.com/acoliver/andlang-examples/issues/54) | [Draft #58](https://github.com/acoliver/andlang-examples/pull/58) |
| `graphics/gpu-cube` | [#5](https://github.com/acoliver/andlang-examples/issues/5) | Deferred |
| `graphics/physics-boxes` | [#6](https://github.com/acoliver/andlang-examples/issues/6) | Deferred |
| `interop/c-library` | [#15](https://github.com/acoliver/andlang-examples/issues/15) | [Draft #20](https://github.com/acoliver/andlang-examples/pull/20) |
| `networking/event-loop-server` | [#63](https://github.com/acoliver/andlang-examples/issues/63) | [Draft #66](https://github.com/acoliver/andlang-examples/pull/66) |
| `concurrency/mandelbrot-workers` | [#4](https://github.com/acoliver/andlang-examples/issues/4) | Deferred |
| `concurrency/pool-snapshots` | [#10](https://github.com/acoliver/andlang-examples/issues/10) | Deferred |
| `gui/todo` | [#7](https://github.com/acoliver/andlang-examples/issues/7) | Deferred |
| `games/voxel-world` | [#8](https://github.com/acoliver/andlang-examples/issues/8) | Deferred |
| `games/doom-like` | [#9](https://github.com/acoliver/andlang-examples/issues/9) | Deferred |

## Acceptance

Each implementation should build with the native package driver, run deterministically, validate its expected output or artifact, and document remaining functionality. Add contracts and later checked proofs where useful, but do not weaken ownership, remove checks without proof, or impose new compiler milestone gates just to land a demo.

Unscheduled capability investigations: [reusable pools](https://github.com/acoliver/andlang/issues/138), [packed data](https://github.com/acoliver/andlang/issues/139), [linear obligations](https://github.com/acoliver/andlang/issues/140), [resumable frames](https://github.com/acoliver/andlang/issues/141), [window/input/audio](https://github.com/acoliver/andlang/issues/142). Existing [binary I/O issue](https://github.com/acoliver/andlang/issues/25) and the compiler roadmap remain authoritative.
