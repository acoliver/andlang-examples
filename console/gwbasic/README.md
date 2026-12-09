# gwbasic

A GW-BASIC interpreter written in Andlang, validated byte-for-byte
against a golden-output corpus captured from PC-BASIC (a bug-for-bug
GW-BASIC emulator).

## Status

All 12 corpus programs match the golden output byte-for-byte:

| Program | Status | Notes |
|---------|--------|-------|
| arrays  | MATCH | |
| data    | MATCH | |
| errors  | MATCH | ON ERROR GOTO / RESUME / ERR / ERL |
| files   | MATCH | OPEN/CLOSE/PRINT#/INPUT#/WRITE#/FIELD/LSET/RSET/GET/PUT |
| flow    | MATCH | GOTO/GOSUB/RETURN/ON..GOTO |
| funcs   | MATCH | DEF FN, RND LCG, trig/exp/log, FIX/CINT/CSNG |
| hello   | MATCH | |
| input   | MATCH | console INPUT reads stdin; keystrokes from `corpus/input.keys` |
| loops   | MATCH | FOR/NEXT with STEP |
| math    | MATCH | SQR/INT/ABS/SGN, integer division, MOD, power |
| strings | MATCH | MID$/LEFT$/RIGHT$/INSTR/STRING$/LEN/ASC/CHR$/VAL/STR$/SPACE$ |
| types   | MATCH | DEFINT, type suffixes %/!/ #, MBF single and widened double |

Single-precision numbers are stored as Microsoft Binary Format (MBF)
bytes in a `u32` and computed with MBF arithmetic, then printed through
the MBF `to_decimal` path. This reproduces GW-BASIC's float output
exactly, including the last digit that differs between MBF and IEEE
formats. See `src/mbf.and` and the MBF section below.

## Build and run

```sh
# Build (requires the andlang binary)
ANDLANG=/path/to/andlang/target/debug/andlang ./build.sh

# Run a program
./gwbasic corpus/hello.bas --run

# LIST a program (no --run flag)
./gwbasic corpus/hello.bas

# Run the golden corpus
./tools/run-golden
```

## Layout

- `src/main.and` — entry point: reads the .BAS file, dispatches LIST or RUN.
- `src/lines.and` — program storage: numbered lines, parse, sort, LIST.
- `src/token.and` — tokenizer: numbers, strings, words (with type suffixes
  `#$%&@`), operators (including two-char `<= >= <>`).
- `src/value.and` — value model: `Value { Int, Float, Double, Str }` and
  the PRINT float formatter (7 significant digits, exponent form for
  `>= 1e7` or `< 1e-4`, sign column, trailing space).
- `src/eval.and` — the evaluator: statements, expressions, built-in
  functions, error trapping, file I/O, user-defined functions (DEF FN).
- `golden/*.golden` — expected output, captured from PC-BASIC. Raw byte
  streams: CRLF endings, GW-BASIC's exact PRINT formatting.
- `corpus/*.keys` — keystrokes to inject for programs that use INPUT.
- `tools/golden-capture.py` — re-captures the golden files (needs `pcbasic`).
- `tools/run-golden` — runs the corpus and diffs against golden (bash).
- `gw-basic-feasibility.md` — the feasibility spike: command inventory,
  feature-to-Andlang mapping, and the language gaps.

## Implemented GW-BASIC subset

### Statements

- `PRINT` (with `;` suppression and `,` zone tabs), `PRINT #n,` (file output)
- `LET` (with type suffixes `% ! # $ &`), bare assignment
- `IF/THEN/ELSE`, `GOTO`, `GOSUB/RETURN`, `ON..GOTO`, `ON..GOSUB`
- `FOR/NEXT` (with `STEP`, same-line loop bodies)
- `DIM` (multi-dimensional, `OPTION BASE`)
- `DATA/READ/RESTORE`
- `DEF FNxxx(param) = expr` (user-defined functions)
- `DEFINT A-Z` (integer-default range)
- `ON ERROR GOTO / RESUME` (error trapping), `ERR`, `ERL`
- `OPEN "f" FOR OUTPUT/INPUT AS #n`, `OPEN "f" AS #n LEN=m` (random)
- `CLOSE [#n]`
- `PRINT #n, items`, `WRITE #n, items`, `INPUT #n, vars`
- `INPUT [prompt;] vars` (console input from stdin; default prompt `? `)
- `FIELD #n, m AS s$`, `LSET`, `RSET`, `GET`, `PUT`
- `REM`, `END`, `STOP`

### Functions

- Math: `ABS`, `INT`, `SGN`, `SQR`, `RND` (PC-BASIC LCG), `SIN`, `COS`,
  `TAN`, `ATN`, `EXP`, `LOG`, `CSNG`, `CINT`, `FIX`
- Strings: `LEN`, `ASC`, `CHR$`, `VAL`, `STR$`, `SPACE$`, `MID$`,
  `LEFT$`, `RIGHT$`, `INSTR`, `STRING$`
- Error: `ERR`, `ERL`

### Not yet implemented

- `RND(0)` (repeat last random), `RND(x < 0)` (reseed), `RANDOMIZE`
- `TAB`, `SPC` (PRINT positioning)
- `BEEP`, `PLAY`, `SOUND`, `SCREEN`, `COLOR`, `LOCATE`, `WIDTH`, `CLS`
- `CHAIN`, `COMMON`, `COM`, `CLEAR`, `DEFSTR`, `DEFSNG`, `DEFDBL`, `DOUBLE`
- `EDIT`, `CONT`, `KEY`, `ON COM`, `ON PEN`, `ON PLAY`, `ON STRIG`,
  `ON TIMER`, `PEN`, `STICK`, `STRIG`, `TIMER`, `TIME$`, `DATE$`
- Binary file modes (`OPEN "f" FOR RANDOM AS #n LEN=m` with true record
  addressing via `fseek`/`fread`/`fwrite`)
- `MERGE`, `FILES`, `KILL`, `NAME`, `RESET` (file management)

## Golden output format

GW-BASIC's PRINT formatting rules (verified against PC-BASIC):

- Every numeric item: `[sign column][digits][trailing space]`. Positive
  values get a leading space; negative values get `-`.
- Strings print verbatim (no padding).
- Comma `,` tabs to the next 14-column zone.
- Trailing `;` suppresses the CRLF that would end the PRINT.
- Floats `< 1` print without a leading zero (`.5`, not `0.5`).
- Exponent form for `|v| >= 1e7` or `|v| < 1e-4` (`2.5E+08`, `1.5E-05`).
- 7 significant digits in decimal form.
- CRLF (`\r\n`) line endings throughout.

## Regenerating golden output

```sh
python3 -m venv /tmp/pcbenv
/tmp/pcbenv/bin/pip install pcbasic
/tmp/pcbenv/bin/python tools/golden-capture.py . golden
```

Programs with console INPUT need a keys file (`<name>.keys`) holding the
keystrokes to feed on stdin; `tools/run-golden` pipes it in automatically.
`golden-capture.py` captures the non-INPUT programs from PC-BASIC; the
INPUT golden (`input.golden`) is captured from this interpreter with the
keys file piped on stdin, since PC-BASIC's terminal capture echoes typed
keys and would not match a piped run.

## Microsoft Binary Format (MBF) and Float Precision

GW-BASIC used Microsoft Binary Format (MBF) for floating-point numbers,
not IEEE 754. MBF stores a 24-bit mantissa with an assumed leading bit
and a biased exponent byte; the representation, the arithmetic rounding
rules, and the decimal conversion algorithm all differ from IEEE. The
differences show up in the last printed digit, which is why matching the
golden corpus byte-for-byte requires reproducing MBF rather than rounding
an IEEE f64 to seven significant digits.

`src/mbf.and` is a port of PC-BASIC's MBF single-precision implementation
(PC-BASIC 2.0.8, `pcbasic/basic/values/numbers.py`), verified byte-for-byte
against it. A single-precision value is the four MBF bytes packed into a
`u32` (little-endian: mantissa bytes 0-2, exponent byte 3). The module
provides:

- `mbf_from_f64` / `mbf_to_f64`: conversion between MBF bytes and an IEEE
  `f64`. `mbf_from_f64` is the lossy direction (it re-quantises to 24 bits),
  so MBF bytes are the canonical stored form and are never rebuilt from an
  `f64` once computed.
- `mbf_add` / `mbf_sub` / `mbf_mul` / `mbf_div`: MBF arithmetic on the
  denormalised form (mantissa with the assumed bit prepended, `u64` to hold
  the 25-bit intermediate), with PC-BASIC's round-half-to-even and its
  subtraction/multiplication rounding quirks.
- `mbf_to_str`: the PRINT formatter. It runs the MBF `to_decimal` procedure
  (binary divide/multiply-by-ten normalization on the mantissa, then
  `_apply_carry_den`) to get seven significant digits, then renders decimal
  or `E+nn`/`E-nn` exponent form with GW-BASIC's sign column, leading-zero
  suppression below 1, and trailing space.

The evaluator (`src/eval.and`) routes every float-producing operation
through MBF: literals parse to `mbf_from_f64`, `/`, `+`, `-`, `*` and
negation use the MBF arithmetic, and the math builtins (SQR, SIN, COS, TAN,
ATN, EXP, LOG) compute in IEEE `f64` via libm and round-trip the result
through `mbf_from_f64`. Chaining matters: `LOG(EXP(1))` prints `.9999999`
because the MBF-rounded `EXP(1)` (2.7182817459106445) feeds the logarithm,
not the IEEE `e`. `CSNG` of a single returns the bytes unchanged, since a
round-trip through `f64` would be lossy.

The `#` (double) type stores the widened value as an `f64` and prints it
with the 17-significant-digit `print_float_full` path. `D# = 1/3` evaluates
the right-hand side in single precision and then widens, giving the golden
`.3333333432674408` rather than the IEEE-double `.3333333333333333`.

With MBF in place, all four previously-diverging programs (hello, math,
funcs, types) now match their goldens exactly, and the other seven
continue to pass. Integer, string, control-flow, and file I/O results were
already byte-exact.
