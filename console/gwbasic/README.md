# gwbasic

A GW-BASIC interpreter written in Andlang, validated against a
golden-output corpus captured from real GW-BASIC semantics.

## Layout

- `*.bas` — the golden corpus: small GW-BASIC programs covering PRINT
  formatting, math, strings, control flow, loops, DATA/READ, arrays,
  functions, type-declaration characters, sequential and random file
  I/O, and error handling.
- `golden/*.golden` — expected output, captured from PC-BASIC
  (robhagemans/pcbasic, a bug-for-bug GW-BASIC interpreter). Raw byte
  streams: CRLF endings, GW-BASIC's exact PRINT formatting (leading
  space for positive numbers, trailing space, `E+nn` exponents).
- `*.keys` — keystrokes to inject for programs that use INPUT (fed via
  PC-BASIC's `press_keys` while RUN blocks).
- `tools/golden-capture.py` — re-captures the golden files. Needs a
  Python environment with `pcbasic` installed (`pip install pcbasic`).
  Usage: `python tools/golden-capture.py . golden` from this directory.
- `gw-basic-feasibility.md` — the feasibility spike: command inventory,
  feature-to-Andlang mapping, and the language gaps that need FFI or
  hand-rolled code (no transcendental math builtins, no string-to-number
  parse, no RNG, no file handles in std).

## Regenerating golden output

```sh
python3 -m venv /tmp/pcbenv
/tmp/pcbenv/bin/pip install pcbasic
/tmp/pcbenv/bin/python tools/golden-capture.py . golden
```

Programs with INPUT need a keys file (`<name>.keys`) and the
keystroke-injection path documented in `gw-basic-feasibility.md`
section 6; `golden-capture.py` handles the non-INPUT programs.