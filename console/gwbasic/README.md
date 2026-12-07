# gwbasic

A GW-BASIC interpreter written in Andlang, validated byte-for-byte
against a golden-output corpus captured from PC-BASIC (a bug-for-bug
GW-BASIC emulator).

## Status

7 of 11 corpus programs match the golden output exactly:

| Program | Status | Notes |
|---------|--------|-------|
| arrays  | MATCH | |
| data    | MATCH | |
| errors  | MATCH | ON ERROR GOTO / RESUME / ERR / ERL |
| files   | MATCH | OPEN/CLOSE/PRINT#/INPUT#/WRITE#/FIELD/LSET/RSET/GET/PUT |
| flow    | MATCH | GOTO/GOSUB/RETURN/ON..GOTO |
| loops   | MATCH | FOR/NEXT with STEP |
| strings | MATCH | MID$/LEFT$/RIGHT$/INSTR/STRING$/LEN/ASC/CHR$/VAL/STR$/SPACE$ |
| funcs   | DIFF  | Float last digit only (MBF single-precision gap) |
| hello   | DIFF  | Float last digit only |
| math    | DIFF  | Float last digit only |
| types   | DIFF  | Float last digit only |
| input   | SKIP  | No golden file yet (needs keystroke injection) |

The four DIFF programs differ only in the last digit of floating-point
output. GW-BASIC's default numeric type is single precision (Microsoft
Binary Format, MBF), which rounds differently from IEEE single and from
the f64 used here. Reproducing MBF byte-for-byte would require
implementing the exact MBF dtoa conversion; the current f64 + 7-significant-digit
formatter matches GW-BASIC on integer, string, and control-flow results
exactly, and on floats except for last-digit rounding.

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

Programs with INPUT need a keys file (`<name>.keys`) and the
keystroke-injection path documented in `gw-basic-feasibility.md`
section 6; `golden-capture.py` handles the non-INPUT programs.