# GW-BASIC in Andlang: feasibility spike

Date: 2026-12-07. Scope: can Andlang (stage0) express a working GW-BASIC
interpreter, validated against golden output captured from real GW-BASIC?
Every claim about the toolchain below was verified against the stage0
source in `andlang/stage0/` and the self-hosted compiler in
`andlang/compiler/src/`, not against docs alone.

## 1. Source material

`github.com/microsoft/GW-BASIC` (archived Nov 2023, MIT, read-only) holds
the 1983 8086/Z80 macro-assembly source and the manual. No build scripts,
no binaries; it is a reference for semantics, not a build target. ~40
`.ASM` files. Machine-dependent work is isolated in the `GIO*`/`SCN*`
layers (GIOKYB keyboard, GIOSCN screen, GIOTBL tables, ...), with the
language itself in GWEVAL (evaluator), GWMAIN, GWRAM (variables),
GWSTS (statements), GWDATA (DATA), MATH1/MATH2 (numeric routines),
BISTRS (strings). That layering maps cleanly onto an interpreter: the
terminal-dependent parts are exactly the parts we would replace with a
plain text backend.

## 2. Command surface to implement (from the manual and GWSTS/GWEVAL)

Grouped by phase; this is the corpus scope, roughly 150 keywords.

- Program control: RUN, LIST, LLIST, EDIT, NEW, LOAD, SAVE, MERGE, AUTO,
  SYSTEM, END, STOP, CHAIN, COMMON
- Flow: GOTO, GOSUB, RETURN, ON..GOTO, ON..GOSUB, ON ERROR/GOTO/CONTINUE
- Assignment and math: LET, arithmetic (+ - * / \ ^ MOD), comparison
  (= <> < > <= >=), logical (AND OR XOR EQV IMP), parentheses precedence
- Input/output: PRINT (with ; , TAB( SPC( USING), INPUT, LINE INPUT,
  READ, DATA, RESTORE, WRITE
- String functions: LEN, MID$, LEFT$, RIGHT$, STR$, VAL, ASC, CHR$, SPACE$,
  STRING$, INSTR, STRING comparison, string concatenation, string arrays
- Numeric functions: ABS, INT, SGN, SQR, RND, SIN, COS, TAN, ATN, EXP,
  LOG, FIX, CINT, CSNG, CDBL, HEX$, OCT$, TAB
- Arrays: DIM, REDIM (GW-BASIC: only DIM, no REDIM), numeric and string,
  up to 60 dims, default/bound OPTION BASE
- Files: OPEN, CLOSE, PRINT#, INPUT#, LINE INPUT#, WRITE#, GET#, PUT#,
  FIELD, LSET/RSET, MKI$, MKS$, MKD$, CVI, CVS, EOF, LOC, LOF, FILEATTR,
  KILL, NAME, FILES
- Screen/graphics (phase 5, candidate for deferral): CLS, LOCATE, COLOR,
  PRINT@, WIDTH, KEY, ON KEY, SCREEN, PSET, PRESET, LINE, CIRCLE, DRAW,
  GET (screen), PUT (screen), POINT, POS, CSRLIN, STICK, STRIG, PEN,
  PADDLE, VIEW, WINDOW (stubs in GW-BASIC anyway)
- Sound/music (phase 5): BEEP, SOUND, PLAY (macro language: notes,
  accidentals, N/O/P/T/L/X meta commands; GWSTS.ASM has the full spec
  including the NOTTAB frequency table)
- Time/date: DATE$, TIME$, TIMER (TIMER/ERDEV are error stubs)
- Misc: REM, BEEP, CALL, CALLS, CALLI, DEFINT, DEFSTR, DEFSNG, DEFDBL,
  DEFLNG/DEFSNG etc. (type-defining chars % ! # & @ and DEFxxx), CLEAR,
  DEF FNR (user functions), SWAP, BLOAD/BSAVE, COM, SYSTEM

## 3. Feature-to-Andlang mapping

Andlang features that exist and are verified:

| GW-BASIC need | Andlang mechanism |
|---|---|
| Program lines, sorted by number | `List[Line]` + `sort_by((a,b) => ...)` with `Ord` |
| Variables, arrays, symbol table | `Map[String, Value]`, `entry_or_insert`, `get_mut` |
| Values (int/float/string/array) | A `Value` enum; `compiler/src/value.and` is a working template (`Int/Float/Bool/Str/Agg/Variant`) |
| Interpreter state | A state struct threaded through `mut` params. `static mut` does NOT parse in stage0 (`parser/items.rs:835` rejects it) and there is no `Cell`/`RefCell` in core. `compiler/src/interp.and` already does exactly this threading for the Andlang VM; copy that architecture |
| Tokenizer | `str.byte_at`, `byte` slicing, `chars()` (for-loops only, E0200 otherwise), `find`, manual scanning. Keyword tables via `match` on uppercased words (`to_upper` is real Unicode, ASCII fast path in `and_char_to_upper`) |
| Integer wraparound (% ! # & types) | `wrapping_add/_sub/_mul/_neg` etc.; plain `+ - *` panic on overflow (checked at every width), so all BASIC arithmetic goes through wrapping or explicit `i32` with intent |
| Single precision (SINGLE, `!`, f32-ish) | `f32` exists; `%` on floats lowers to C `fmod`/`fmodf` (verified in `emit_c/block.rs`) |
| Float formatting for PRINT | `to_string()` uses shortest-round-trip digits, never exponent form for normal ranges (`and_write_float_digits`). NOT GW-BASIC's format (space-lead, trailing space, `E+nn` thresholds). A custom `print_float` in Andlang is needed and is straightforward: it's ~30 lines over string methods |
| PRINT tab/SPC/;/, zones | Pure string building; `String.push_str`, interpolation `"{x}"` |
| INPUT / LINE INPUT | `io.stdin().read_line(mut String)`; note `print`/`println` do not flush: interactive prompts need `io.stdout().write_str` + `flush` |
| SAVE/LOAD text programs | `fs.read_to_string` / `fs.write_file` (whole file, UTF-8 enforced: `EILSEQ` otherwise; fine for ASCII .BAS) |
| RUN a .BAS from args | `env.args()`, `fs`, `process.exit` |
| Test harness | Follow `tests/run` conventions: `// spec:` + `// since:` + `// stdout-file:` headers, `.out` siblings; driven by `stage0/tests/conformance.rs`. A standalone repo instead uses `@test` functions via `andlang test`, or its own runner script |
| CI | `.github/workflows` model exists (`stage0.yml`): build, run corpus, diff |

### The libm gap and its fix (verified viable)

Stage0's float builtins are only: sqrt, abs, floor, ceil, round, trunc,
min, max, is_nan, is_finite. No sin/cos/tan/atan/log/exp/pow. But:

- `extern "C"` works in stage0 (Pong declared `isatty`),
- `@link("m")` on an extern block is parsed (`parser/attrs.rs:76`) and the
  driver turns collected libraries into `-l<m>` flags on the cc command
  (`driver.rs:476`),
- so a `math.and` module wrapping `sin/cos/tan/atan/exp/log/log10/sqrt/
  pow/fmod` (all `@safe fn` since libm is total on its domain modulo the
  usual IEEE special values) covers SIN/COS/TAN/ATN/EXP/LOG/ABS and `^`.

Caveat found in the checker: `call.rs:796` explicitly rejects `powi`,
`powf`, `parse` with "not yet supported by stage0". Those must be
hand-rolled or FFI'd (`pow` via FFI; integer powers by loop).

## 4. Gaps that need work beyond FFI

Ranked by how much they block:

1. **No string-to-number parsing.** `VAL`, `INPUT #`, `READ` of numbers,
   and literal-to-Value conversion all need it. Either FFI `strtod`/
   `strtol` per module (works, same pattern as libm) or a hand-rolled
   parser (GW-BASIC's VAL has quirks: ignores leading spaces, stops at
   first bad char, accepts `E` notation; hand-rolling may actually match
   golden output better than libc). Decision needed.
2. **No RNG.** RND must be hand-rolled. Bigger issue: GW-BASIC's RND is
   an LCG with a specific 64-bit-ish state and a documented sequence
   (`RND(x)` forms: seed, next, reseed, 0 = same). Exact golden-output
   matching of RND sequences means replicating GWSTS/MATH's algorithm
   bit-for-bit, which the ASM source gives us. Otherwise treat RND as
   "in range, not byte-exact" in the corpus. Decision needed.
3. **No file handles / no readdir / no seek / no binary I/O.** `std.fs`
   is whole-file text only (`fs.and` has 8 functions, all path-based).
   Sequential `PRINT#/INPUT#` can be faked by reading whole files, but
   random-access `GET#/PUT#/FIELD` and `BLOAD/BSAVE` need either FFI to
   `fopen/fread/fseek/fwrite` or new std work. FFI is proven; new std
   work means touching the andlang repo (allowed: that's compiler work,
   not example code, but it expands scope). Decision needed. Phase 4
   only; phases 1-3 are unblocked.
4. **Float PRINT formatting fidelity.** Andlang's `to_string` differs
   from GW-BASIC's PRINT formatting (leading space for positive, trailing
   space, `E+xx`/`E-xx` at different thresholds, 7-digit single vs
   17-digit double display). Not a compiler gap: a ~30-line formatter in
   the interpreter, but it is on the critical path for every golden test
   involving numbers.
5. **No mutable globals.** Solved architecturally (state struct threading,
   as `interp.and` demonstrates), not a compiler gap. Worth noting since
   it shapes the whole codebase.
6. **Mixed-type arithmetic.** No implicit promotion; `1 + 2.0` is E0401.
   BASIC's type-coercion rules (integer op float promotes; `\` and MOD
   round operands to int first) must be explicit at every eval site.
   Mechanical, but a source of silent divergence if missed.
7. **`chars()/split()` are for-loop-only** (E0200). Tokenizer must scan
   by index or use for-loops. Fine, just a style constraint.

Not gaps (checked and dismissed): `String`/`List`/`Map`/`Set`/`Arena` are
all rich enough; `match` with guards covers the evaluator's dispatch;
`defer` helps with GOSUB bookkeeping; enums with payloads cover Value and
token kinds; `Option`/`Result` cover error paths; `@derive(Clone, Debug,
PartialEq)` works for test assertions.

## 5. Scale estimate

The self-hosted Andlang compiler is 144 files / ~44k lines of Andlang and
includes a full lexer, parser, checker, C emitter and interpreter. A
phased GW-BASIC interpreter (phases 1-3, text-only) is plausibly a
fraction of that: tokenizer ~500, parser/lines ~800, evaluator+statements
~3000, string/numeric functions ~800, PRINT formatter ~300, harness and
corpus ~500. Order-of-magnitude: 5-8k lines across ~10 modules. (No
time estimate; this is size only.)

## 6. Golden-output strategy: RESOLVED, verified working

**PC-BASIC** (robhagemans/pcbasic, GPL-3, Python, `pip install pcbasic`)
is a bug-for-bug GW-BASIC/BASICA interpreter that runs headless on this
machine. This beats DOSBox + real GW-BASIC on every axis that matters
for a corpus: no DOS image or licensing question, no tty requirement,
scriptable from Python, and it implements Microsoft Binary Format so it
can even read/write GW-BASIC binary data files (phase 4 relevance).
DOSBox remains the fallback if PC-BASIC is ever found wrong on a
specific feature; the 1983 ASM source is the tiebreaker there.

Verified end-to-end this session (2026-12-07):

- Installed into a venv at `/tmp/pcbenv` (PEP 668 blocks system pip).
- Headless capture works via the Python API: `Session(video='cga',
  devices={'a': dir})`, then `execute('LOAD "X.BAS"')` and
  `execute('RUN', as_type=bytes)`. The CLI's text/cli interfaces need a
  tty and fail under a pipe; the API does not.
- Captured output is the raw byte stream: CRLF endings, GW-BASIC's exact
  PRINT formatting. Sample from a real capture:
  ` .3333334 
 2.5E+08 
AB 1  2 
` — note the leading space for
  positive numbers, the trailing space, `E+08` exponent form, and
  `MID$("HELLO",2,3)` = `ELL` (1-based). These are exactly the quirks
  the interpreter must reproduce.
- `INT(-2.7)` = `-3` (floor, not trunc), `7 \ 2` = `3`, `SQR(2)` printed
  as `1.414213` (6 digits), `0.1+0.2` prints as `.3` (rounded display).
- **RND is deterministic across processes** (fixed default seed): three
  runs of the same program in separate processes produced byte-identical
  golden files. `RND(1)` with no RANDOMIZE gives a fixed sequence
  (`.1213501 .651861 .8688611`), so RND sequences CAN be golden-tested
  byte-exactly. Caveat: `RANDOMIZE` with no argument reads the clock and
  is nondeterministic; corpus programs must use `RANDOMIZE <expr>` or
  none at all. One observed hazard: a `RANDOMIZE`-with-no-arg program
  hung the session (it waits for input or clock behavior differs); avoid
  bare RANDOMIZE in the corpus.
- Capture script: `golden-capture.py` in the workspace root. Takes a
  directory of .BAS files, writes `<name>.golden` per program.
- **INPUT works headless** via `Session.press_keys("7")` from a thread
  while RUN blocks. Verified: prompt `5+3=` then `? 7` echoed, output
  ` 8 `. So INPUT/LINE INPUT programs are golden-testable too; the
  capture script needs a keystroke-feed sidecar (a `.keys` file per
  program, fed before RUN).
- Feature coverage verified against PC-BASIC this session (all produced
  correct golden bytes): PRINT with `;` and `,` zones, TAB, SPC, USING
  (`###.##` rounds 12.3456 to ` 12.35`; `$####.##` gives `$   7.50`),
  integer division `` and MOD, SQR/INT/ABS, MID$/LEN/ASC/CHR$/VAL/STR$,
  SWAP, DEF FN, ON ERROR GOTO/RESUME (ERR = 11 for divide by zero),
  IF/THEN/GOTO/GOSUB/RETURN, FOR/NEXT, DATA/READ/RESTORE (RESTORE
  rewinds to the first DATA in the whole program, not the nearest),
  DIM with OPTION BASE 1, multi-dimensional arrays, string arrays,
  sequential file I/O (PRINT#/INPUT# with comma separators; note
  `INPUT #` on a `PRINT #`-written semicolon file fails with "Input past
  end" because PRINT# with `;` writes no delimiters — WRITE# quotes
  strings and round-trips cleanly), and random-access FIELD/LSET/PUT/GET
  with LEN= records.
- Known PC-BASIC quirks found while probing: bare `RANDOMIZE` (no
  argument) hangs the headless session; `OPTION BASE` after a DIM is a
  "Duplicate Definition" error (must precede); error messages print as
  `<message> in <line>?` on the output stream, so error-path programs
  golden-test the message text too.

Remaining golden-platform decisions are now narrow: (a) confirm PC-BASIC
matches real GW-BASIC on the features we care about by spot-checking a
handful of programs against the manual's documented examples, and (b)
decide whether phase 5 screen features get golden tests via PC-BASIC's
screen API (`get_chars`) or are explicitly terminal-adapted.

## 7. Open decisions (blocking scaffold)

1. **Repo home.** Own repo (recommendation: `gw-basic` or `andlang-gwbasic`
   under `acoliver/`, sibling to andlang and andlang-examples) vs. a
   subdirectory of andlang-examples. The examples-only rule was about
   example code; an interpreter is a different class of artifact, so an
   own repo is the cleaner reading, but it's your call.
2. **VAL/INPUT parsing:** FFI `strtod` vs hand-rolled. Recommendation:
   hand-rolled, because GW-BASIC's quirks (trailing-garbage tolerance,
   `?` for E in some versions) are exactly the kind of thing libc will
   disagree with, and the golden corpus will expose every difference.
3. **RND:** exact LCG emulation (byte-golden sequences possible, since
   the ASM gives the algorithm) vs "correct range only". Recommendation:
   exact emulation; it's a small function and it removes a whole class of
   corpus nondeterminism.
4. **Phase 4 file I/O:** FFI `fopen` family now vs. defer until phases
   1-3 pass. Recommendation: defer; phases 1-3 need nothing from it.
5. ~~DOSBox verification~~ RESOLVED: golden output comes from PC-BASIC
   (see section 6), verified working headless on this machine. DOSBox is
   the fallback only.