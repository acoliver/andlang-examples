# Andlang Webserver

A minimal static-file HTTP server written in Andlang, validated
byte-for-byte against a golden request/response corpus.

## Status

Phase 2 complete: 7/7 golden tests pass byte-exact; accept loop serves multiple connections.

| Scenario | Status |
|----------|--------|
| GET /index.html (200, text/html) | PASS |
| GET /about.txt (200, text/plain) | PASS |
| GET /style.css (200, text/css) | PASS |
| GET /missing.html (404) | PASS |
| POST /index.html (405) | PASS |
| GET /../secret.txt (400, traversal rejected) | PASS |
| Malformed request line (400) | PASS |

## Build and run

```sh
ANDLANG=/path/to/andlang ./build.sh
./webserver [port] [docroot]     # defaults: 8080 www
```

Phase 2 adds the accept loop: the server keeps running and serves
multiple connections. Each connection is independent (Connection:
close), so the golden corpus remains one-request-per-server.

## Test

```sh
./tools/run-golden
```

For each `corpus/*.request`, the runner starts the server on a fresh
port, sends the request bytes over a raw socket, and compares the
response against `golden/<name>.response` byte-for-byte.

## Layout

- `src/main.and` — socket setup, accept, dispatch
- `src/http.and` — request read/parse, response write, connection finish
- `src/serve.and` — path safety, MIME table, response formatting
- `corpus/` — raw HTTP request bytes (one file per scenario)
- `golden/` — expected response bytes (recorded from verified runs)
- `www/` — static files served by the corpus
- `tools/` — `run-golden` harness + `send-request.py` client

## Known limitations (Phase 1 scope)

- GET only; POST/PUT return 405.
- No Date/Server headers (kept deterministic for goldens).
- No percent-decoding of URL paths.
- Headers in the request are ignored (request line only).
- HTTP/1.0 response framing with Connection: close.

## Notable implementation details

- Sockets via `extern "C"` (socket/bind/listen/accept/htons) with a
  `@repr(C) copy struct SockAddrIn`. Stage0 has no std networking.
- `finish_connection` does `shutdown(SHUT_WR)` + non-blocking drain
  before close. Without it, closing with unread request bytes sends an
  RST that destroys the in-flight response (observed live).
- `read_to_string` must be called as `fs.read_to_string(...)` after
  `import std.fs`; the fully-qualified `std.fs.read_to_string(...)`
  form trips stage0's E0200.
