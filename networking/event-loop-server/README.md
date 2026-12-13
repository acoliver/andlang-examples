# A readiness-driven line server

Run four scripted clients through a simulated transport. Each connection tracks a partial line, a pending reply and a write cursor. Poll only resumes ready or expired handlers. Completed slots can accept later clients.

## Try it

Compare the slow reader with the client that hangs up and the one that leaves a half-written command. The server accepts ASCII lines up to 128 bytes, keeps local and shared totals, and flushes a final reply before closing. The transport is deterministic and uses no sockets. Explicit states model the coroutine protocol tracked in acoliver/andlang#141.

## Run and check

Use the [Andlang toolchain](https://github.com/acoliver/andlang-build) from this directory. Compare the program with [expected.out](expected.out) and run the tests in [the source](src/main.and).

```sh
andlang build --locked --release &&
  ./target/andl/release/event_loop_server > target/actual.out &&
  diff -u expected.out target/actual.out &&
  andlang test --locked
```

## Credit

Inspired by Goose's 35_coro_server sample by Wouter van Oortmerssen and contributors: https://github.com/aardappel/goose/blob/master/samples/35_coro_server.goose. Independently written Andlang; no Goose code copied.
